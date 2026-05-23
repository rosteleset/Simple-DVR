defmodule SesameDvr.Web.ArchiveController do
  @moduledoc false

  import Plug.Conn

  require Logger

  alias SesameDvr.Archive.Export
  alias SesameDvr.Config
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Onvif
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  @mp4_export_cleanup_delay_ms :timer.minutes(30)
  @archive_sliding_default_window_seconds 900
  @archive_sliding_min_window_seconds 300
  @archive_sliding_max_window_seconds 43_200
  @archive_sliding_safety_seconds 300
  @archive_sliding_min_rate 0.25
  @archive_sliding_max_rate 16.0
  @motion_playlist_padding_seconds 5
  @motion_playlist_merge_gap_seconds 10

  def playlist_from_query(conn, camera_name, params) do
    with start_at when is_binary(start_at) <- Map.get(params, "start"),
         {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
         {:ok, end_unix} <- parse_archive_end(params, start_unix) do
      playlist(conn, camera_name, start_unix, end_unix, "dvr.m3u8")
    else
      nil -> send_resp(conn, 400, "start and end required")
      {:error, :end_required} -> send_resp(conn, 400, "start and end required")
      {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
      _other -> send_resp(conn, 400, "Invalid timestamp")
    end
  end

  def motion_playlist_from_query(conn, camera_name, params) do
    with start_at when is_binary(start_at) <- Map.get(params, "start"),
         {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
         {:ok, end_unix} <- parse_archive_end(params, start_unix) do
      request = archive_playlist_request(params, start_unix, end_unix)
      motion_archive_playlist(conn, camera_name, start_unix, request)
    else
      nil -> send_resp(conn, 400, "start and end required")
      {:error, :end_required} -> send_resp(conn, 400, "start and end required")
      {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
      _other -> send_resp(conn, 400, "Invalid timestamp")
    end
  end

  def motion_map_from_query(conn, camera_name, params) do
    with start_at when is_binary(start_at) <- Map.get(params, "start"),
         {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
         {:ok, end_unix} <- parse_archive_end(params, start_unix) do
      request = archive_playlist_request(params, start_unix, end_unix)
      motion_archive_map(conn, camera_name, start_unix, request)
    else
      nil -> send_resp(conn, 400, "start and end required")
      {:error, :end_required} -> send_resp(conn, 400, "start and end required")
      {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
      _other -> send_resp(conn, 400, "Invalid timestamp")
    end
  end

  def playlist_from_resource(conn, camera_name, resource) do
    case Regex.run(~r/^index-(\d+)-(\d+)(?:\.fmp4)?\.m3u8$/, resource, capture: :all_but_first) do
      [from, duration] ->
        case {Integer.parse(from), Integer.parse(duration)} do
          {{from, ""}, {duration, ""}} ->
            playlist(conn, camera_name, from, from + duration, resource)

          _other ->
            send_resp(conn, 400, "Invalid timestamp")
        end

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  def export_mp4(conn, camera_name, resource) do
    case Regex.run(~r/^archive-(\d+)-(\d+)\.mp4$/, resource, capture: :all_but_first) do
      [from, duration] ->
        case {Integer.parse(from), Integer.parse(duration)} do
          {{from, ""}, {duration, ""}} ->
            do_export_mp4(conn, camera_name, from, duration)

          _other ->
            send_resp(conn, 400, "Invalid parameters")
        end

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp playlist(conn, camera_name, start_unix, end_unix, resource) do
    Profiling.span(
      "web.archive_controller.playlist",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera.name) do
              conn
              |> fetch_query_params()
              |> send_playlist(config, camera, camera_name, start_unix, end_unix, resource)
            else
              {:error, conn, status, body} -> send_resp(conn, status, body)
              {:error, reason} -> ControllerHelpers.send_license_error(conn, reason)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp motion_archive_playlist(conn, camera_name, start_unix, request) do
    end_unix = request.end_unix

    Profiling.span(
      "web.archive_controller.motion_playlist",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera.name),
                 {:ok, %{playlist: playlist}} <-
                   build_motion_archive_playlist(
                     config,
                     camera_name,
                     start_unix,
                     end_unix,
                     request.mode
                   ) do
              HLSSessionStore.track(conn, camera_name, "motion-archive-playlist")
              ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: request.no_cache?)
            else
              {:error, conn, status, body} -> send_resp(conn, status, body)
              {:error, reason} -> send_archive_playlist_error(conn, reason)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp motion_archive_map(conn, camera_name, start_unix, request) do
    end_unix = request.end_unix

    Profiling.span(
      "web.archive_controller.motion_map",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 {:ok, payload} <-
                   build_motion_archive_map(config, camera_name, start_unix, end_unix) do
              conn
              |> put_resp_header("cache-control", "no-store")
              |> ControllerHelpers.send_json(200, payload)
            else
              {:error, conn, status, body} -> send_resp(conn, status, body)
              {:error, reason} -> send_archive_playlist_error(conn, reason)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp send_playlist(conn, config, camera, camera_name, start_unix, end_unix, resource) do
    request = archive_playlist_request(conn.params, start_unix, end_unix)

    if HLSMasterPlaylist.master_request?(conn, resource) do
      child_uri = HLSMasterPlaylist.media_playlist_uri(conn, camera_name, resource)

      case HLSMasterPlaylist.build(camera, child_uri, at_unix: start_unix) do
        {:ok, playlist} -> send_master_playlist(conn, camera_name, playlist, request)
        :error -> send_media_playlist(conn, config, camera_name, start_unix, request)
      end
    else
      send_media_playlist(conn, config, camera_name, start_unix, request)
    end
  end

  defp send_master_playlist(conn, camera_name, playlist, request) do
    HLSSessionStore.track(conn, camera_name, "archive-master-playlist")

    ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: request.no_cache?)
  end

  defp send_media_playlist(conn, config, camera_name, start_unix, request) do
    end_unix = request.end_unix

    case build_media_playlist_from_catalog(
           config,
           camera_name,
           start_unix,
           end_unix,
           request.mode
         ) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: request.no_cache?)

      :unavailable ->
        send_media_playlist_from_segment_index(
          conn,
          config,
          camera_name,
          start_unix,
          end_unix,
          request
        )

      {:error, reason} ->
        send_archive_playlist_error(conn, reason)
    end
  end

  defp send_media_playlist_from_segment_index(
         conn,
         config,
         camera_name,
         start_unix,
         end_unix,
         request
       ) do
    case safe_segment_index_archive_playlist(camera_name, start_unix, end_unix, request.mode) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: request.no_cache?)

      :error ->
        maybe_send_media_playlist_from_entries(
          conn,
          config,
          camera_name,
          start_unix,
          end_unix,
          request
        )

      {:error, reason} ->
        Logger.warning("archive playlist SegmentIndex path failed",
          camera: camera_name,
          from_unix: start_unix,
          to_unix: end_unix,
          reason: inspect(reason)
        )

        send_archive_playlist_error(conn, "archive_playlist_segment_index_unavailable")
    end
  end

  defp maybe_send_media_playlist_from_entries(
         conn,
         config,
         camera_name,
         start_unix,
         end_unix,
         request
       ) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix, request)
    else
      ControllerHelpers.send_license_error(
        conn,
        "segment_index_native_archive_playlist_unavailable",
        500
      )
    end
  end

  defp send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix, request) do
    with {:ok, selected_entries} <-
           safe_segment_index_entries_in_range(camera_name, start_unix, end_unix),
         playlist_entries <- PlaylistEntries.build(config, camera_name, selected_entries),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             request.mode,
             config.segment_duration
           ) do
      HLSSessionStore.track(conn, camera_name, "archive-playlist")
      ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: request.no_cache?)
    else
      {:error, reason} ->
        send_archive_playlist_error(conn, reason)
    end
  end

  defp build_media_playlist_from_catalog(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         start_unix,
         end_unix,
         mode
       ) do
    opts = catalog_reader_opts()

    selected_entries =
      CatalogReader.entries_in_range(config, camera_name, start_unix, end_unix, opts)

    with :ok <- ensure_fast_playlist_metadata(selected_entries),
         playlist_entries <-
           PlaylistEntries.build(config, camera_name, selected_entries,
             hydrate_media_metadata: false
           ),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(playlist_entries, mode, config.segment_duration) do
      {:ok, playlist}
    end
  rescue
    error ->
      Logger.warning("archive playlist catalog path failed",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: Exception.message(error)
      )

      {:error, "archive_playlist_catalog_unavailable"}
  catch
    :exit, reason ->
      Logger.warning("archive playlist catalog path exited",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: inspect(reason)
      )

      {:error, "archive_playlist_catalog_unavailable"}
  end

  defp build_media_playlist_from_catalog(_config, _camera_name, _start_unix, _end_unix, _mode),
    do: :unavailable

  defp build_motion_archive_playlist(config, camera_name, start_unix, end_unix, mode)
       when end_unix > start_unix do
    with {:ok, payload, playlist_entries} <-
           build_motion_archive_payload(config, camera_name, start_unix, end_unix),
         {:ok, playlist} <- build_motion_playlist(playlist_entries, mode, config.segment_duration) do
      {:ok, Map.put(payload, :playlist, playlist)}
    end
  end

  defp build_motion_archive_playlist(_config, _camera_name, _start_unix, _end_unix, _mode),
    do: {:error, "archive_playlist_invalid_range"}

  defp build_motion_archive_map(config, camera_name, start_unix, end_unix)
       when end_unix > start_unix do
    with {:ok, payload, _playlist_entries} <-
           build_motion_archive_payload(config, camera_name, start_unix, end_unix) do
      {:ok, payload}
    end
  end

  defp build_motion_archive_map(_config, _camera_name, _start_unix, _end_unix),
    do: {:error, "archive_playlist_invalid_range"}

  defp build_motion_archive_payload(config, camera_name, start_unix, end_unix) do
    windows = motion_archive_windows(camera_name, start_unix, end_unix)

    with {:ok, selected_entries} <-
           motion_archive_entries(config, camera_name, windows, start_unix, end_unix),
         playlist_entries <-
           config
           |> PlaylistEntries.build(camera_name, selected_entries)
           |> dedupe_motion_playlist_entries() do
      playlist_entries = put_motion_program_date_times(playlist_entries)
      mapping = motion_archive_mapping(playlist_entries, config.segment_duration)

      {:ok,
       %{
         archiveFrom: start_unix,
         archiveTo: end_unix,
         mediaDuration: motion_media_duration(mapping),
         windows: Enum.map(windows, &%{from: &1.from, to: &1.to}),
         segments: mapping
       }, playlist_entries}
    end
  end

  defp motion_archive_windows(camera_name, start_unix, end_unix) do
    camera_name
    |> Onvif.motion_timeline_for_stream(%{"from" => start_unix, "to" => end_unix})
    |> Map.get(:intervals, [])
    |> Enum.filter(&(Map.get(&1, :state) == "motion" or Map.get(&1, "state") == "motion"))
    |> Enum.map(fn interval ->
      from = interval |> Map.get(:from, Map.get(interval, "from")) |> numeric_value()
      to = interval |> Map.get(:to, Map.get(interval, "to")) |> numeric_value()

      %{
        from: max(start_unix, floor(from - @motion_playlist_padding_seconds)),
        to: min(end_unix, ceil(to + @motion_playlist_padding_seconds))
      }
    end)
    |> Enum.filter(&(&1.to > &1.from))
    |> Enum.sort_by(&{&1.from, &1.to})
    |> merge_motion_windows()
  rescue
    error ->
      Logger.warning("motion archive playlist event lookup failed",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: Exception.message(error)
      )

      []
  catch
    :exit, reason ->
      Logger.warning("motion archive playlist event lookup exited",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: inspect(reason)
      )

      []
  end

  defp merge_motion_windows(windows) do
    Enum.reduce(windows, [], fn window, acc ->
      case acc do
        [] ->
          [window]

        [last | rest] ->
          if window.from <= last.to + @motion_playlist_merge_gap_seconds do
            [%{last | to: max(last.to, window.to)} | rest]
          else
            [window | acc]
          end
      end
    end)
    |> Enum.reverse()
  end

  defp motion_archive_entries(_config, _camera_name, [], _start_unix, _end_unix), do: {:ok, []}

  defp motion_archive_entries(config, camera_name, windows, start_unix, end_unix) do
    from_unix = windows |> List.first() |> Map.get(:from, start_unix)
    to_unix = windows |> List.last() |> Map.get(:to, end_unix)

    with {:ok, entries} <- archive_entries_in_range(config, camera_name, from_unix, to_unix) do
      selected =
        entries
        |> Enum.filter(&segment_overlaps_windows?(&1, config.segment_duration, windows))
        |> Enum.sort_by(&(Map.get(&1, :unix) || 0))

      {:ok, selected}
    end
  end

  defp dedupe_motion_playlist_entries(entries) do
    Enum.uniq_by(entries, &motion_playlist_entry_key/1)
  end

  defp motion_playlist_entry_key(entry) do
    {
      Map.get(entry, :segment_uri),
      Map.get(entry, :segment_byterange)
    }
  end

  defp put_motion_program_date_times(entries) do
    Enum.map(entries, fn entry ->
      case motion_program_date_time(entry) do
        nil -> entry
        value -> Map.put(entry, :program_date_time, value)
      end
    end)
  end

  defp motion_program_date_time(%{unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms >= 0 do
    unix_ms
    |> DateTime.from_unix!(:millisecond)
    |> DateTime.to_iso8601()
  end

  defp motion_program_date_time(%{unix: unix}) when is_number(unix) and unix >= 0 do
    unix
    |> floor()
    |> DateTime.from_unix!()
    |> DateTime.to_iso8601()
  end

  defp motion_program_date_time(_entry), do: nil

  defp archive_entries_in_range(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         start_unix,
         end_unix
       ) do
    opts = catalog_reader_opts()
    {:ok, CatalogReader.entries_in_range(config, camera_name, start_unix, end_unix, opts)}
  rescue
    error ->
      Logger.warning("motion archive playlist catalog entries failed",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: Exception.message(error)
      )

      safe_segment_index_entries_in_range(camera_name, start_unix, end_unix)
  catch
    :exit, reason ->
      Logger.warning("motion archive playlist catalog entries exited",
        camera: camera_name,
        from_unix: start_unix,
        to_unix: end_unix,
        reason: inspect(reason)
      )

      safe_segment_index_entries_in_range(camera_name, start_unix, end_unix)
  end

  defp archive_entries_in_range(_config, camera_name, start_unix, end_unix) do
    safe_segment_index_entries_in_range(camera_name, start_unix, end_unix)
  end

  defp segment_overlaps_windows?(entry, segment_duration, windows) do
    start_unix = Map.get(entry, :unix)

    if is_number(start_unix) do
      end_unix = start_unix + entry_duration(entry, segment_duration)
      Enum.any?(windows, &(start_unix < &1.to and end_unix > &1.from))
    else
      false
    end
  end

  defp build_motion_playlist([], :event, segment_duration) do
    {:ok,
     IO.iodata_to_binary([
       "#EXTM3U\n",
       "#EXT-X-VERSION:7\n",
       "#EXT-X-TARGETDURATION:",
       segment_duration |> target_duration() |> Integer.to_string(),
       "\n",
       "#EXT-X-PLAYLIST-TYPE:EVENT\n",
       "#EXT-X-MEDIA-SEQUENCE:0\n"
     ])}
  end

  defp build_motion_playlist([], _mode, segment_duration) do
    {:ok,
     IO.iodata_to_binary([
       "#EXTM3U\n",
       "#EXT-X-VERSION:7\n",
       "#EXT-X-TARGETDURATION:",
       segment_duration |> target_duration() |> Integer.to_string(),
       "\n",
       "#EXT-X-PLAYLIST-TYPE:VOD\n",
       "#EXT-X-ENDLIST"
     ])}
  end

  defp build_motion_playlist(playlist_entries, mode, segment_duration) do
    PlaylistBuilder.build_entries_checked(playlist_entries, mode, segment_duration)
  end

  defp motion_archive_mapping(playlist_entries, segment_duration) do
    {mapping, _cursor} =
      Enum.map_reduce(playlist_entries, 0.0, fn entry, media_from ->
        duration = entry_duration(entry, segment_duration)
        media_to = media_from + duration
        archive_from = numeric_value(Map.get(entry, :unix))
        archive_to = archive_from + duration

        item = %{
          mediaFrom: round_media_time(media_from),
          mediaTo: round_media_time(media_to),
          archiveFrom: archive_from,
          archiveTo: round_media_time(archive_to),
          duration: round_media_time(duration),
          discontinuity: Map.get(entry, :discontinuity) == true,
          uri: Map.get(entry, :segment_uri),
          byterange: Map.get(entry, :segment_byterange)
        }

        {item, media_to}
      end)

    mapping
  end

  defp motion_media_duration([]), do: 0

  defp motion_media_duration(mapping) do
    mapping
    |> List.last()
    |> Map.get(:mediaTo, 0)
  end

  defp entry_duration(%{duration: duration}, _segment_duration)
       when is_number(duration) and duration > 0,
       do: duration

  defp entry_duration(_entry, segment_duration)
       when is_number(segment_duration) and segment_duration > 0,
       do: segment_duration

  defp entry_duration(_entry, _segment_duration), do: 1

  defp target_duration(segment_duration)
       when is_number(segment_duration) and segment_duration > 0 do
    segment_duration
    |> Float.ceil()
    |> trunc()
    |> max(1)
  end

  defp target_duration(_segment_duration), do: 1

  defp numeric_value(value) when is_integer(value), do: value
  defp numeric_value(value) when is_float(value), do: value
  defp numeric_value(_value), do: 0

  defp round_media_time(value) when is_number(value) do
    Float.round(value * 1.0, 3)
  end

  defp parse_archive_end(params, start_unix) do
    case Map.get(params, "end") do
      end_at when is_binary(end_at) ->
        Timestamps.parse_request_time(end_at)

      _other ->
        if archive_sliding_request?(params) do
          {:ok, start_unix + @archive_sliding_default_window_seconds}
        else
          {:error, :end_required}
        end
    end
  end

  defp archive_playlist_request(params, start_unix, requested_end_unix) do
    if archive_sliding_request?(params) do
      %{
        mode: :event,
        end_unix: archive_sliding_end_unix(params, start_unix, requested_end_unix),
        no_cache?: true
      }
    else
      %{mode: :vod, end_unix: requested_end_unix, no_cache?: false}
    end
  end

  defp archive_sliding_request?(params) when is_map(params) do
    truthy?(Map.get(params, "sliding")) or truthy?(Map.get(params, "archive_sliding"))
  end

  defp archive_sliding_request?(_params), do: false

  defp archive_sliding_end_unix(params, start_unix, requested_end_unix) do
    now_ms = System.system_time(:millisecond)

    window =
      bounded_integer(
        Map.get(params, "window"),
        @archive_sliding_default_window_seconds,
        @archive_sliding_min_window_seconds,
        @archive_sliding_max_window_seconds
      )

    rate =
      params
      |> Map.get("rate")
      |> bounded_float(1.0, @archive_sliding_min_rate, @archive_sliding_max_rate)

    elapsed_seconds =
      params
      |> Map.get("clientStartedMs")
      |> integer_value()
      |> case do
        nil -> 0
        started_ms -> max(0, now_ms - started_ms) / 1000
      end

    dynamic_end =
      start_unix + window + @archive_sliding_safety_seconds + ceil(elapsed_seconds * rate)

    hard_end = start_unix + @archive_sliding_max_window_seconds

    max_end =
      params
      |> Map.get("maxEnd")
      |> parse_optional_request_time()

    cap_end = min(hard_end, max_end || hard_end)
    requested_end = min(requested_end_unix, cap_end)

    dynamic_end
    |> min(cap_end)
    |> max(requested_end)
    |> max(start_unix + 1)
  end

  defp parse_optional_request_time(value) when is_binary(value) do
    case Timestamps.parse_request_time(value) do
      {:ok, unix} -> unix
      {:error, _reason} -> nil
    end
  end

  defp parse_optional_request_time(_value), do: nil

  defp truthy?(value) when is_binary(value) do
    value = value |> String.trim() |> String.downcase()
    value in ["1", "true", "yes", "on"]
  end

  defp truthy?(true), do: true
  defp truthy?(_value), do: false

  defp bounded_integer(value, default, min_value, max_value) do
    value
    |> integer_value()
    |> case do
      nil -> default
      parsed -> parsed
    end
    |> min(max_value)
    |> max(min_value)
  end

  defp integer_value(value) when is_integer(value), do: value

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> nil
    end
  end

  defp integer_value(_value), do: nil

  defp bounded_float(value, default, min_value, max_value) do
    parsed =
      cond do
        is_number(value) ->
          value * 1.0

        is_binary(value) ->
          case Float.parse(value) do
            {parsed, ""} -> parsed
            _other -> default
          end

        true ->
          default
      end

    parsed
    |> min(max_value)
    |> max(min_value)
  end

  defp ensure_fast_playlist_metadata(entries) do
    if Enum.any?(entries, &missing_self_initializing_metadata?/1) do
      {:error, "archive_playlist_missing_fmp4_byte_ranges"}
    else
      :ok
    end
  end

  defp missing_self_initializing_metadata?(entry) do
    StorageLayout.self_initializing?(entry) and
      not (is_map(Map.get(entry, :init_byterange)) and
             is_map(Map.get(entry, :segment_byterange)))
  end

  defp catalog_reader_opts do
    [status_snapshot: VolumeManager.snapshot(include_catalog_counts: false)]
  catch
    :exit, _reason -> []
  end

  defp safe_segment_index_archive_playlist(camera_name, start_unix, end_unix, mode) do
    SegmentIndex.archive_playlist(camera_name, start_unix, end_unix, mode)
  catch
    :exit, {:timeout, _call} -> {:error, :segment_index_timeout}
    :exit, reason -> {:error, reason}
  end

  defp safe_segment_index_entries_in_range(camera_name, start_unix, end_unix) do
    {:ok, SegmentIndex.entries_in_range(camera_name, start_unix, end_unix)}
  catch
    :exit, {:timeout, _call} -> {:error, "archive_playlist_segment_index_timeout"}
    :exit, _reason -> {:error, "archive_playlist_segment_index_unavailable"}
  end

  defp send_archive_playlist_error(conn, "archive_playlist_missing_fmp4_byte_ranges") do
    send_resp(
      conn,
      503,
      "Archive playlist unavailable: rebuild storage catalog to add fMP4 byte ranges"
    )
  end

  defp send_archive_playlist_error(conn, "archive_playlist_catalog_unavailable") do
    send_resp(conn, 503, "Archive playlist unavailable: storage catalog unavailable")
  end

  defp send_archive_playlist_error(conn, "archive_playlist_segment_index_" <> _reason) do
    send_resp(conn, 503, "Archive playlist unavailable: segment index unavailable")
  end

  defp send_archive_playlist_error(conn, reason) do
    ControllerHelpers.send_license_error(conn, reason)
  end

  defp do_export_mp4(conn, camera_name, from, duration) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
             {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["mp4_export", "archive"]) do
          send_mp4_export(conn, camera_name, from, duration)
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp send_mp4_export(conn, camera_name, from, duration) do
    query_string = conn.query_string

    task =
      Task.Supervisor.async_nolink(SesameDvr.ArchiveTaskSupervisor, fn ->
        Export.create(
          camera_name,
          from,
          duration,
          SesameDvr.archive_base_url(),
          query_string
        )
      end)

    case Task.await(task, :infinity) do
      {:ok, tmp_file} ->
        with {:ok, stats} <- File.stat(tmp_file) do
          conn =
            conn
            |> put_resp_content_type("video/mp4", nil)
            |> put_resp_header(
              "content-disposition",
              ~s(attachment; filename="#{camera_name}-#{from}-#{duration}.mp4")
            )
            |> put_resp_header("content-length", Integer.to_string(stats.size))
            |> send_file(200, tmp_file)

          Task.start(fn ->
            Process.sleep(@mp4_export_cleanup_delay_ms)
            _ = File.rm(tmp_file)
          end)

          conn
        else
          {:error, _reason} ->
            send_resp(conn, 500, "Error")
        end

      {:error, _reason} ->
        send_resp(conn, 500, "Error")
    end
  end
end
