defmodule SesameDvr.Web.ArchiveController do
  @moduledoc false

  import Plug.Conn

  require Logger

  alias SesameDvr.Archive.Export
  alias SesameDvr.Config
  alias SesameDvr.DVR.FMP4TimelineRewriter
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Onvif
  alias SesameDvr.Profiling
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSLiveRewriteStore
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.SegmentPartCache

  @mp4_export_cleanup_delay_ms :timer.minutes(30)
  @archive_sliding_default_window_seconds 900
  @archive_sliding_min_window_seconds 300
  @archive_sliding_max_window_seconds 43_200
  @archive_sliding_safety_seconds 300
  @archive_sliding_min_rate 0.25
  @archive_sliding_max_rate 16.0
  @motion_archive_min_media_window_seconds 1
  @motion_playlist_padding_seconds 5
  @motion_playlist_merge_gap_seconds 10
  @immutable_cache_control "public, max-age=31536000, immutable"
  @default_video_timescale 90_000
  @hour_ms 3_600_000
  @hidx_actual_playback_ttl_ms 5 * 60 * 1_000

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

  def timelapse_playlist_from_query(conn, camera_name, params) do
    case {Map.get(params, "start"), Map.get(params, "end")} do
      {nil, nil} ->
        timelapse_playlist(conn, camera_name)

      {start_at, _end_at} when is_binary(start_at) ->
        with {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
             {:ok, end_unix} <- parse_archive_end(params, start_unix) do
          timelapse_playlist(conn, camera_name, start_unix, end_unix)
        else
          {:error, :end_required} -> send_resp(conn, 400, "start and end required")
          {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
          _other -> send_resp(conn, 400, "Invalid timestamp")
        end

      _other ->
        send_resp(conn, 400, "Invalid timestamp")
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

  def motion_segment(conn, camera_name, relative_parts) do
    conn = fetch_query_params(conn)

    with {:ok, config, camera} <- fetch_motion_segment_camera(camera_name),
         :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
         {:ok, full_path, relative} <-
           motion_segment_path(config, camera.name, relative_parts, conn.query_params) do
      HLSSessionStore.track(conn, camera.name, "motion-archive-segment")
      send_motion_segment_response(conn, full_path, relative)
    else
      :error ->
        send_resp(conn, 404, "Camera not found")

      {:error, :invalid_path} ->
        send_resp(conn, 404, "Not found")

      {:error, :not_found} ->
        send_resp(conn, 404, "Not found")

      {:error, conn, status, body} ->
        send_resp(conn, status, body)

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end

  def archive_segment(conn, camera_name, relative_parts) do
    conn = fetch_query_params(conn)

    with {:ok, config, camera} <- fetch_motion_segment_camera(camera_name),
         :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
         {:ok, full_path, relative} <-
           motion_segment_path(config, camera.name, relative_parts, conn.query_params) do
      HLSSessionStore.track(conn, camera.name, "archive-segment")
      send_motion_segment_response(conn, full_path, relative)
    else
      :error ->
        send_resp(conn, 404, "Camera not found")

      {:error, :invalid_path} ->
        send_resp(conn, 404, "Not found")

      {:error, :not_found} ->
        send_resp(conn, 404, "Not found")

      {:error, conn, status, body} ->
        send_resp(conn, status, body)

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end

  def segment_part(conn) do
    conn = fetch_query_params(conn)

    with camera_name when is_binary(camera_name) and camera_name != "" <-
           Map.get(conn.query_params, "camera"),
         relative when is_binary(relative) and relative != "" <-
           Map.get(conn.query_params, "relative"),
         {:ok, config, camera} <- fetch_motion_segment_camera(camera_name),
         :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
         {:ok, relative} <- segment_part_relative(relative),
         {:ok, offset, length} <- segment_part_range(conn.query_params) do
      HLSSessionStore.track(conn, camera.name, "archive-segment-part")
      send_segment_part(conn, config, camera.name, relative, offset, length)
    else
      :error ->
        send_resp(conn, 404, "Camera not found")

      {:error, conn, status, body} ->
        send_resp(conn, status, body)

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_segment_part(conn, config, camera_name, relative, offset, length) do
    if Map.get(conn.query_params, "volume") == LiveBuffer.memory_volume_id() do
      with {:ok, %{payload: payload}} when is_binary(payload) <-
             ActualIndexState.live_buffer_memory_payload(
               LiveBuffer.memory_volume(config),
               camera_name,
               relative
             ),
           true <- offset + length <= byte_size(payload) do
        send_memory_segment_part_response(conn, camera_name, payload, relative, offset, length)
      else
        _other -> send_resp(conn, 404, "Not found")
      end
    else
      with {:ok, full_path} <-
             resolve_motion_segment_path(config, camera_name, relative, conn.query_params),
           {:ok, stat = %{size: size}} when offset + length <= size <-
             RawFileIO.stat(full_path, source: :archive_controller_segment_part_stat) do
        send_segment_part_response(conn, camera_name, full_path, relative, offset, length, stat)
      else
        _other -> send_resp(conn, 404, "Not found")
      end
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
    with {:ok, kind, from, duration} <- parse_mp4_export_resource(resource) do
      do_export_mp4(conn, camera_name, from, duration, kind)
    else
      :error -> send_resp(conn, 404, "Not found")
      {:error, :invalid_parameters} -> send_resp(conn, 400, "Invalid parameters")
    end
  end

  defp parse_mp4_export_resource(resource) do
    cond do
      match = Regex.run(~r/^archive-(\d+)-(\d+)\.mp4$/, resource, capture: :all_but_first) ->
        parse_mp4_export_match(:archive, match)

      match = Regex.run(~r/^timelapse-(\d+)-(\d+)\.mp4$/, resource, capture: :all_but_first) ->
        parse_mp4_export_match(:timelapse, match)

      true ->
        :error
    end
  end

  defp parse_mp4_export_match(kind, [from, duration]) do
    case {Integer.parse(from), Integer.parse(duration)} do
      {{from, ""}, {duration, ""}} -> {:ok, kind, from, duration}
      _other -> {:error, :invalid_parameters}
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
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera) do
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
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
                 {:ok, %{playlist: playlist}} <-
                   build_motion_archive_playlist(config, camera_name, start_unix, request) do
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

  defp timelapse_playlist(conn, camera_name, start_unix, end_unix) do
    Profiling.span(
      "web.archive_controller.timelapse_playlist",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
                 {:ok, playlist} <-
                   TimelapseGenerator.playlist(config, camera, start_unix, end_unix) do
              HLSSessionStore.track(conn, camera_name, "timelapse-playlist")
              ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)
            else
              {:error, :timelapse_disabled} -> send_resp(conn, 404, "Timelapse not enabled")
              {:error, :empty_timelapse} -> send_resp(conn, 404, "Timelapse is empty")
              {:error, conn, status, body} -> send_resp(conn, status, body)
              {:error, reason} -> send_archive_playlist_error(conn, reason)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp timelapse_playlist(conn, camera_name) do
    Profiling.span(
      "web.archive_controller.timelapse_playlist_all",
      %{camera: camera_name},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
                 {:ok, conn} <-
                   ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
                 :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
                 {:ok, playlist} <- TimelapseGenerator.playlist(config, camera) do
              HLSSessionStore.track(conn, camera_name, "timelapse-playlist")
              ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)
            else
              {:error, :timelapse_disabled} -> send_resp(conn, 404, "Timelapse not enabled")
              {:error, :empty_timelapse} -> send_resp(conn, 404, "Timelapse is empty")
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
                   build_motion_archive_map(config, camera_name, start_unix, request) do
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
           request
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
    if request.segment_mode == :whole_file do
      maybe_send_media_playlist_from_entries(
        conn,
        config,
        camera_name,
        start_unix,
        end_unix,
        request
      )
    else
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
      FallbackJournal.record(
        :archive_playlist_entries_fallback,
        "Archive playlist entries fallback",
        %{
          camera: camera_name,
          fromUnix: start_unix,
          toUnix: end_unix,
          mode: request.mode,
          component: "archive_playlist"
        },
        key: {__MODULE__, :archive_playlist_entries_fallback, camera_name, request.mode}
      )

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
         playlist_entries <-
           put_archive_segment_proxy_uris(
             playlist_entries,
             camera_name,
             config.segment_duration,
             request.segment_mode
           ),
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
         request
       ) do
    opts = catalog_reader_opts()

    selected_entries =
      CatalogReader.entries_in_range(config, camera_name, start_unix, end_unix, opts)

    with :ok <- ensure_fast_playlist_metadata(selected_entries),
         playlist_entries <-
           PlaylistEntries.build(config, camera_name, selected_entries,
             hydrate_media_metadata: false
           )
           |> put_archive_segment_proxy_uris(
             camera_name,
             config.segment_duration,
             request.segment_mode
           ),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             request.mode,
             config.segment_duration
           ) do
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

  defp build_media_playlist_from_catalog(_config, _camera_name, _start_unix, _end_unix, _request),
    do: :unavailable

  defp build_motion_archive_playlist(config, camera_name, start_unix, request)
       when request.end_unix > start_unix do
    with {:ok, payload, playlist_entries} <-
           build_motion_archive_payload(config, camera_name, start_unix, request),
         {:ok, playlist} <-
           build_motion_playlist(
             motion_hls_playlist_entries(playlist_entries),
             request.mode,
             config.segment_duration
           ) do
      {:ok, Map.put(payload, :playlist, playlist)}
    end
  end

  defp build_motion_archive_playlist(_config, _camera_name, _start_unix, _request),
    do: {:error, "archive_playlist_invalid_range"}

  defp build_motion_archive_map(config, camera_name, start_unix, request)
       when request.end_unix > start_unix do
    with {:ok, payload, _playlist_entries} <-
           build_motion_archive_payload(config, camera_name, start_unix, request) do
      {:ok, payload}
    end
  end

  defp build_motion_archive_map(_config, _camera_name, _start_unix, _request),
    do: {:error, "archive_playlist_invalid_range"}

  defp build_motion_archive_payload(config, camera_name, start_unix, request) do
    end_unix = request.end_unix

    windows =
      camera_name
      |> motion_archive_windows(start_unix, end_unix)
      |> limit_motion_archive_windows(Map.get(request, :motion_media_window))

    with {:ok, selected_entries} <-
           motion_archive_entries(config, camera_name, windows, start_unix, end_unix),
         playlist_entries <-
           config
           |> PlaylistEntries.build(camera_name, selected_entries)
           |> dedupe_motion_playlist_entries() do
      playlist_entries =
        playlist_entries
        |> put_motion_program_date_times()
        |> put_motion_segment_proxy_uris(
          camera_name,
          config.segment_duration,
          request.segment_mode
        )

      mapping = motion_archive_mapping(playlist_entries, config.segment_duration)
      archive_to = motion_archive_payload_to(start_unix, end_unix, windows, mapping, request)

      {:ok,
       %{
         archiveFrom: start_unix,
         archiveTo: archive_to,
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

  defp limit_motion_archive_windows(windows, nil), do: windows
  defp limit_motion_archive_windows([], _media_window), do: []

  defp limit_motion_archive_windows(windows, media_window)
       when is_number(media_window) and media_window > 0 do
    {limited, _duration} =
      Enum.reduce_while(windows, {[], 0.0}, fn window, {acc, duration} ->
        remaining = media_window - duration

        cond do
          remaining <= 0 ->
            {:halt, {acc, duration}}

          window.to <= window.from ->
            {:cont, {acc, duration}}

          window.to - window.from <= remaining ->
            {:cont, {[window | acc], duration + (window.to - window.from)}}

          true ->
            clipped_to = window.from + remaining
            {:halt, {[%{window | to: clipped_to} | acc], media_window}}
        end
      end)

    Enum.reverse(limited)
  end

  defp limit_motion_archive_windows(windows, _media_window), do: windows

  defp motion_archive_payload_to(_start_unix, end_unix, _windows, _mapping, %{
         motion_media_window: nil
       }),
       do: end_unix

  defp motion_archive_payload_to(start_unix, _end_unix, windows, mapping, _request) do
    [
      mapping |> List.last() |> map_numeric_value(:archiveTo),
      windows |> List.last() |> map_numeric_value(:to),
      start_unix
    ]
    |> Enum.filter(&is_number/1)
    |> Enum.max()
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
    from_unix =
      windows |> List.first() |> Map.get(:from, start_unix) |> numeric_value() |> floor()

    to_unix = windows |> List.last() |> Map.get(:to, end_unix) |> numeric_value() |> ceil()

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

  defp motion_hls_playlist_entries(entries) do
    # Motion playback uses a compressed media timeline; the JSON map keeps archive gaps.
    Enum.map(entries, &Map.delete(&1, :discontinuity))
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

  defp put_archive_segment_proxy_uris(entries, camera_name, segment_duration, segment_mode) do
    put_rewritten_segment_proxy_uris(
      entries,
      camera_name,
      segment_duration,
      "archive-segment",
      segment_mode
    )
  end

  defp put_motion_segment_proxy_uris(entries, camera_name, segment_duration, segment_mode) do
    put_rewritten_segment_proxy_uris(
      entries,
      camera_name,
      segment_duration,
      "motion-segment",
      segment_mode
    )
  end

  defp put_rewritten_segment_proxy_uris(
         entries,
         camera_name,
         segment_duration,
         proxy_kind,
         segment_mode
       ) do
    {entries, _media_cursor, _fragment_sequence} =
      Enum.reduce(entries, {[], 0.0, 0}, fn entry, {acc, media_from, fragment_sequence} ->
        duration = entry_duration(entry, segment_duration)

        fragment_count = entry_fragment_count(entry)

        entry =
          put_segment_proxy_uris(
            entry,
            camera_name,
            proxy_kind,
            segment_mode,
            media_from,
            fragment_sequence
          )

        {[entry | acc], media_from + duration, fragment_sequence + fragment_count}
      end)

    Enum.reverse(entries)
  end

  defp put_segment_proxy_uris(
         entry,
         camera_name,
         _proxy_kind,
         :whole_file,
         _media_from,
         _fragment_sequence
       ) do
    if rewritten_segment_proxy_entry?(entry) do
      entry
      |> Map.put(:segment_uri, segment_part_uri(camera_name, entry, :media))
      |> Map.put(:init_uri, segment_part_uri(camera_name, entry, :init))
      |> Map.delete(:segment_byterange)
      |> Map.delete(:init_byterange)
    else
      entry
    end
  end

  defp put_segment_proxy_uris(
         entry,
         camera_name,
         proxy_kind,
         _segment_mode,
         media_from,
         fragment_sequence
       ) do
    proxy_uri =
      rewritten_segment_proxy_uri(
        camera_name,
        proxy_kind,
        entry,
        media_from,
        fragment_sequence
      )

    if rewritten_segment_proxy_entry?(entry) do
      entry
      |> Map.put(:segment_uri, proxy_uri)
      |> put_motion_init_proxy_uri(proxy_uri)
    else
      entry
    end
  end

  defp rewritten_segment_proxy_entry?(entry) do
    is_binary(Map.get(entry, :relative)) and is_map(Map.get(entry, :segment_byterange))
  end

  defp rewritten_segment_proxy_uri(camera_name, proxy_kind, entry, media_from, fragment_sequence) do
    case {Map.get(entry, :relative), Map.get(entry, :segment_byterange)} do
      {relative, segment_byterange}
      when is_binary(relative) and relative != "" and is_map(segment_byterange) ->
        query =
          [
            {"base_us", motion_segment_base_us(media_from)},
            {"frag_seq", fragment_sequence}
          ]
          |> maybe_append_motion_volume_query(Map.get(entry, :volume_id))
          |> URI.encode_query()

        "/" <>
          Enum.join(
            [
              encode_motion_path_segment(camera_name),
              proxy_kind,
              motion_segment_hls_relative(relative)
            ],
            "/"
          ) <> "?" <> query

      _other ->
        Map.get(entry, :segment_uri)
    end
  end

  defp motion_segment_base_us(media_from) when is_number(media_from) do
    media_from
    |> Kernel.*(1_000_000)
    |> round()
  end

  defp motion_segment_base_us(_media_from), do: 0

  defp motion_segment_hls_relative(relative) do
    relative
    |> String.replace_suffix(".fmp4", ".mp4")
    |> Path.split()
    |> Enum.map(&encode_motion_path_segment/1)
    |> Enum.join("/")
  end

  defp encode_motion_path_segment(segment), do: URI.encode(segment, &URI.char_unreserved?/1)

  defp maybe_append_motion_volume_query(query, volume_id)
       when is_binary(volume_id) and volume_id != "" do
    query ++ [{"volume", volume_id}]
  end

  defp maybe_append_motion_volume_query(query, _volume_id), do: query

  defp segment_part_uri(camera_name, entry, part) when part in [:init, :media] do
    byterange =
      case part do
        :init -> Map.get(entry, :init_byterange)
        :media -> Map.get(entry, :segment_byterange)
      end

    query =
      [
        {"camera", camera_name},
        {"relative", Map.get(entry, :relative)},
        {"part", Atom.to_string(part)},
        {"offset", byterange_offset(byterange)},
        {"length", byterange_length(byterange)}
      ]
      |> maybe_append_motion_volume_query(Map.get(entry, :volume_id))
      |> URI.encode_query()

    "/dvr_segment_part?" <> query
  end

  defp byterange_offset(%{offset: offset}) when is_integer(offset) and offset >= 0,
    do: Integer.to_string(offset)

  defp byterange_offset(_byterange), do: "0"

  defp byterange_length(%{length: length}) when is_integer(length) and length > 0,
    do: Integer.to_string(length)

  defp byterange_length(_byterange), do: "0"

  defp put_motion_init_proxy_uri(%{init_uri: init_uri} = entry, proxy_uri)
       when is_binary(init_uri) do
    Map.put(entry, :init_uri, proxy_uri)
  end

  defp put_motion_init_proxy_uri(%{init_byterange: init_byterange} = entry, proxy_uri)
       when is_map(init_byterange) do
    Map.put(entry, :init_uri, proxy_uri)
  end

  defp put_motion_init_proxy_uri(entry, _proxy_uri), do: entry

  defp entry_fragment_count(%{fragment_count: fragment_count})
       when is_integer(fragment_count) and fragment_count > 0,
       do: fragment_count

  defp entry_fragment_count(_entry), do: 1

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
    # Empty motion playlists still need a legal target duration. Config values are
    # often integers, while Float.ceil/1 only accepts floats on current Elixir.
    |> Kernel.ceil()
    |> trunc()
    |> max(1)
  end

  defp target_duration(_segment_duration), do: 1

  defp numeric_value(value) when is_integer(value), do: value
  defp numeric_value(value) when is_float(value), do: value
  defp numeric_value(_value), do: 0

  defp map_numeric_value(nil, _key), do: nil

  defp map_numeric_value(map, key) when is_map(map) do
    case Map.get(map, key) do
      value when is_integer(value) or is_float(value) -> value
      _other -> nil
    end
  end

  defp map_numeric_value(_value, _key), do: nil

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
    motion_media_window = motion_archive_media_window(params)

    cond do
      is_number(motion_media_window) ->
        %{
          mode: if(archive_sliding_request?(params), do: :event, else: :vod),
          end_unix: archive_request_cap_end(params, start_unix, requested_end_unix),
          motion_media_window: motion_media_window,
          no_cache?: archive_sliding_request?(params)
        }

      archive_sliding_request?(params) ->
        %{
          mode: :event,
          end_unix: archive_sliding_end_unix(params, start_unix, requested_end_unix),
          motion_media_window: nil,
          no_cache?: true
        }

      true ->
        %{mode: :vod, end_unix: requested_end_unix, motion_media_window: nil, no_cache?: false}
    end
    |> Map.put(:segment_mode, archive_playlist_segment_mode(params))
  end

  defp archive_playlist_segment_mode(%{"mode" => value}) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "whole-file" -> :whole_file
      "whole_file" -> :whole_file
      _other -> :byterange
    end
  end

  defp archive_playlist_segment_mode(_params), do: :byterange

  defp motion_archive_media_window(params) when is_map(params) do
    params
    |> motion_archive_media_window_value()
    |> case do
      nil ->
        nil

      value ->
        base =
          bounded_integer(
            value,
            @archive_sliding_default_window_seconds,
            @motion_archive_min_media_window_seconds,
            @archive_sliding_max_window_seconds
          )

        if archive_sliding_request?(params) do
          min(archive_dynamic_window_seconds(params, base), @archive_sliding_max_window_seconds)
        else
          base
        end
    end
  end

  defp motion_archive_media_window(_params), do: nil

  defp motion_archive_media_window_value(params) do
    Map.get(params, "motionWindow") ||
      Map.get(params, "motion_window") ||
      Map.get(params, "motionMediaWindow") ||
      Map.get(params, "motion_media_window")
  end

  defp archive_request_cap_end(params, start_unix, requested_end_unix) do
    max_end =
      params
      |> Map.get("maxEnd")
      |> parse_optional_request_time()

    requested_end_unix
    |> min(max_end || requested_end_unix)
    |> max(start_unix + 1)
  end

  defp archive_sliding_request?(params) when is_map(params) do
    truthy?(Map.get(params, "sliding")) or truthy?(Map.get(params, "archive_sliding"))
  end

  defp archive_sliding_request?(_params), do: false

  defp archive_sliding_end_unix(params, start_unix, requested_end_unix) do
    window =
      bounded_integer(
        Map.get(params, "window"),
        @archive_sliding_default_window_seconds,
        @archive_sliding_min_window_seconds,
        @archive_sliding_max_window_seconds
      )

    dynamic_end = start_unix + archive_dynamic_window_seconds(params, window)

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

  defp archive_dynamic_window_seconds(params, window) do
    now_ms = System.system_time(:millisecond)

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

    window + @archive_sliding_safety_seconds + ceil(elapsed_seconds * rate)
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
    [
      status_snapshot: VolumeManager.snapshot(include_catalog_counts: false),
      # Playback requests must trust the durable index layer. Validating camera/hour
      # placements against the filesystem here reintroduces wildcard/stat scans on
      # every archive playlist request, exactly when ingest and retention need the
      # metadata path to stay quiet. Rebuild/audit/orphan flows keep their stricter
      # defaults and are responsible for repairing stale index state.
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      direct_hour_index_lookup: true,
      hidx_actual_ttl_ms: @hidx_actual_playback_ttl_ms,
      log_conflicts: false
    ]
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

  defp fetch_motion_segment_camera(camera_name) do
    ControllerHelpers.fetch_camera(camera_name)
  end

  defp motion_segment_path(config, camera_name, relative_parts, query_params)
       when is_list(relative_parts) do
    with {:ok, relative} <- motion_segment_relative(relative_parts),
         {:ok, full_path} <-
           resolve_motion_segment_path(config, camera_name, relative, query_params) do
      {:ok, full_path, relative}
    else
      {:error, _reason} = error -> error
    end
  end

  defp motion_segment_path(_config, _camera_name, _relative_parts, _query_params),
    do: {:error, :invalid_path}

  defp motion_segment_relative([]), do: {:error, :invalid_path}

  defp motion_segment_relative(relative_parts) do
    if Enum.any?(relative_parts, &(&1 in ["", ".", "..", "_ingest"])) do
      {:error, :invalid_path}
    else
      relative =
        relative_parts
        |> Path.join()
        |> String.replace_suffix(".mp4", ".fmp4")

      {:ok, relative}
    end
  end

  defp segment_part_relative(relative) when is_binary(relative) do
    relative
    |> String.split("/", trim: true)
    |> motion_segment_relative()
  end

  defp segment_part_relative(_relative), do: {:error, :invalid_path}

  defp segment_part_range(params) do
    with offset when is_integer(offset) and offset >= 0 <-
           integer_value(Map.get(params, "offset")),
         length when is_integer(length) and length > 0 <- integer_value(Map.get(params, "length")) do
      {:ok, offset, length}
    else
      _other -> {:error, :invalid_range}
    end
  end

  defp send_segment_part_response(conn, camera_name, full_path, relative, offset, length, stat) do
    cache_control = segment_part_cache_control(conn.query_params)

    if segment_part_media_rewrite?(conn.query_params) do
      send_rewritten_segment_part_media(
        conn,
        camera_name,
        full_path,
        relative,
        offset,
        length,
        cache_control,
        stat
      )
    else
      key = segment_part_cache_key(:raw, full_path, stat, offset, length, conn.query_params)

      case SegmentPartCache.get_or_put(key, segment_part_cache_opts(conn.query_params), fn ->
             RawFileIO.read_range(full_path, offset, length,
               source: :archive_controller_segment_part_read_range
             )
           end) do
        {:ok, body, _freshness} ->
          conn
          |> put_motion_mp4_content_headers()
          |> put_resp_header("cache-control", cache_control)
          |> put_resp_header("content-length", Integer.to_string(byte_size(body)))
          |> send_resp(200, body)

        _error ->
          send_resp(conn, 404, "Not found")
      end
    end
  end

  defp send_memory_segment_part_response(conn, camera_name, payload, _relative, offset, length) do
    cache_control = segment_part_cache_control(conn.query_params)
    chunk = binary_part(payload, offset, length)

    body =
      if segment_part_media_rewrite?(conn.query_params) do
        rewrite_segment_part_media_chunk(conn, camera_name, payload, chunk)
      else
        chunk
      end

    conn
    |> put_motion_mp4_content_headers()
    |> put_resp_header("cache-control", cache_control)
    |> put_resp_header("content-length", Integer.to_string(byte_size(body)))
    |> send_resp(200, body)
  end

  defp send_rewritten_segment_part_media(
         conn,
         camera_name,
         full_path,
         _relative,
         offset,
         length,
         cache_control,
         stat
       ) do
    key = segment_part_cache_key(:rewritten, full_path, stat, offset, length, conn.query_params)

    with {:ok, rewritten, _freshness} <-
           SegmentPartCache.get_or_put(key, segment_part_cache_opts(conn.query_params), fn ->
             with {:ok, data} <-
                    RawFileIO.read(full_path,
                      source: :archive_controller_segment_part_rewrite_read
                    ),
                  true <- offset + length <= byte_size(data),
                  chunk = binary_part(data, offset, length) do
               {:ok, rewrite_segment_part_media_chunk(conn, camera_name, data, chunk)}
             else
               _other -> {:error, :not_found}
             end
           end) do
      conn
      |> put_motion_mp4_content_headers()
      |> put_resp_header("cache-control", cache_control)
      |> put_resp_header("content-length", Integer.to_string(byte_size(rewritten)))
      |> send_resp(200, rewritten)
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp rewrite_segment_part_media_chunk(conn, camera_name, data, chunk) do
    timescale = FMP4TimelineRewriter.first_track_timescale(data) || @default_video_timescale
    track_timescales = FMP4TimelineRewriter.track_timescales(data)

    opts =
      []
      |> maybe_put_segment_part_track_timescales(track_timescales)
      |> maybe_put_segment_part_timeline(camera_name, conn.query_params, timescale)

    case FMP4TimelineRewriter.rewrite_media_timeline(chunk, opts) do
      {:ok, rewritten} -> rewritten
      {:error, _reason} -> chunk
    end
  end

  defp maybe_put_segment_part_track_timescales(opts, track_timescales)
       when is_map(track_timescales) and map_size(track_timescales) > 0 do
    Keyword.put(opts, :track_timescales, track_timescales)
  end

  defp maybe_put_segment_part_track_timescales(opts, _track_timescales), do: opts

  defp maybe_put_segment_part_timeline(opts, camera_name, query_params, timescale)
       when is_integer(timescale) and timescale > 0 do
    with {base_time_us, ""} when base_time_us >= 0 <-
           Integer.parse(Map.get(query_params, "base_us", "")),
         {fragment_sequence, ""} when fragment_sequence >= 0 and fragment_sequence <= 0xFFFFFFFF <-
           Integer.parse(Map.get(query_params, "frag_seq", "")) do
      {base_time_us, fragment_sequence} =
        maybe_rebase_segment_part_live_hls_timeline(
          camera_name,
          query_params,
          base_time_us,
          fragment_sequence
        )

      opts
      |> Keyword.put(:sequence_number, fragment_sequence)
      |> Keyword.put(:base_time_us, base_time_us)
      |> Keyword.put(:base_decode_time, div(base_time_us * timescale, 1_000_000))
    else
      _other -> opts
    end
  end

  defp maybe_put_segment_part_timeline(opts, _camera_name, _query_params, _timescale), do: opts

  defp maybe_rebase_segment_part_live_hls_timeline(
         camera_name,
         %{"hls_session" => session_id},
         base_time_us,
         fragment_sequence
       )
       when is_binary(camera_name) do
    HLSLiveRewriteStore.resolve(camera_name, session_id, base_time_us, fragment_sequence)
  end

  defp maybe_rebase_segment_part_live_hls_timeline(
         _camera_name,
         _query_params,
         base_time_us,
         fragment_sequence
       ),
       do: {base_time_us, fragment_sequence}

  defp segment_part_media_rewrite?(%{"part" => "media"} = params) do
    is_binary(Map.get(params, "base_us")) or is_binary(Map.get(params, "frag_seq"))
  end

  defp segment_part_media_rewrite?(_params), do: false

  defp segment_part_cache_control(%{"cache" => "live"}), do: "no-cache"
  defp segment_part_cache_control(%{"live" => value}) when value in ["1", "true"], do: "no-cache"
  defp segment_part_cache_control(_params), do: @immutable_cache_control

  defp segment_part_cache_opts(%{"cache" => "live"}), do: SegmentPartCache.live_opts()

  defp segment_part_cache_opts(%{"live" => value}) when value in ["1", "true"],
    do: SegmentPartCache.live_opts()

  defp segment_part_cache_opts(_params), do: SegmentPartCache.archive_opts()

  defp segment_part_cache_key(kind, full_path, stat, offset, length, params) do
    rewrite_params =
      params
      |> Map.take(["part", "base_us", "frag_seq", "hls_session"])
      |> Enum.sort()

    {
      kind,
      full_path,
      Map.get(stat, :size),
      Map.get(stat, :mtime),
      offset,
      length,
      rewrite_params
    }
  end

  defp resolve_motion_segment_path(config, camera_name, relative, %{"volume" => volume_id})
       when is_binary(volume_id) and volume_id != "" do
    case ArchiveStorage.volume(config, volume_id) do
      nil ->
        {:error, :not_found}

      volume ->
        case ArchiveStorage.segment_path(volume, camera_name, relative) do
          nil -> {:error, :invalid_path}
          full_path -> {:ok, full_path}
        end
    end
  end

  defp resolve_motion_segment_path(config, camera_name, relative, _query_params) do
    root = Path.join(ArchiveStorage.segments_root(config), camera_name)

    case ArchiveStorage.safe_join(root, relative) do
      nil -> {:error, :invalid_path}
      full_path -> {:ok, full_path}
    end
  end

  defp send_motion_segment_response(conn, full_path, relative) do
    with {:ok, %{size: size}} when size > 0 <-
           RawFileIO.stat(full_path, source: :archive_controller_motion_segment_stat) do
      if motion_hls_init_request?(conn) do
        send_motion_proxy_init_file(conn, full_path)
      else
        send_rewritten_motion_media_file(conn, full_path, relative, size)
      end
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp send_motion_proxy_init_file(conn, full_path) do
    case MP4SegmentInfo.for_file(full_path) do
      {:ok, %{init: %{offset: offset, length: length}}} when length > 0 ->
        conn
        |> put_motion_mp4_content_headers()
        |> put_resp_header("cache-control", @immutable_cache_control)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(200, full_path, offset, length)

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_rewritten_motion_media_file(conn, full_path, relative, size) do
    case ControllerHelpers.range_request(conn, size) do
      :full ->
        send_rewritten_motion_media_range(conn, full_path, relative, 0, size, nil, 200)

      {:ok, offset, length, content_range} ->
        send_rewritten_motion_media_range(
          conn,
          full_path,
          relative,
          offset,
          length,
          content_range,
          206
        )

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_rewritten_motion_media_range(
         conn,
         full_path,
         relative,
         offset,
         length,
         content_range,
         status
       ) do
    with {:ok, data} <-
           RawFileIO.read(full_path, source: :archive_controller_motion_rewrite_read),
         true <- offset + length <= byte_size(data),
         chunk = binary_part(data, offset, length),
         rewritten <- rewrite_motion_media_chunk(conn, data, chunk, relative) do
      conn
      |> put_motion_mp4_content_headers()
      |> put_resp_header("cache-control", @immutable_cache_control)
      |> put_resp_header("accept-ranges", "bytes")
      |> maybe_put_motion_content_range(content_range)
      |> put_resp_header("content-length", Integer.to_string(byte_size(rewritten)))
      |> send_resp(status, rewritten)
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp rewrite_motion_media_chunk(conn, data, chunk, relative) do
    timescale = FMP4TimelineRewriter.first_track_timescale(data) || @default_video_timescale
    track_timescales = FMP4TimelineRewriter.track_timescales(data)

    opts =
      [normalize_decode_timeline: true]
      |> maybe_put_motion_track_timescales(track_timescales)
      |> maybe_put_motion_sequence_number(conn.query_params)
      |> maybe_put_motion_base_decode_time(relative, timescale, conn.query_params)

    case FMP4TimelineRewriter.rewrite_media_timeline(chunk, opts) do
      {:ok, rewritten} -> rewritten
      {:error, _reason} -> chunk
    end
  end

  defp maybe_put_motion_sequence_number(opts, %{"frag_seq" => value}) do
    case Integer.parse(value) do
      {sequence_number, ""} when sequence_number >= 0 and sequence_number <= 0xFFFFFFFF ->
        Keyword.put(opts, :sequence_number, sequence_number)

      _other ->
        opts
    end
  end

  defp maybe_put_motion_sequence_number(opts, _query_params), do: opts

  defp maybe_put_motion_track_timescales(opts, track_timescales)
       when is_map(track_timescales) and map_size(track_timescales) > 0 do
    Keyword.put(opts, :track_timescales, track_timescales)
  end

  defp maybe_put_motion_track_timescales(opts, _track_timescales), do: opts

  defp maybe_put_motion_base_decode_time(opts, _relative, timescale, %{"base_us" => value})
       when is_integer(timescale) and timescale > 0 do
    case Integer.parse(value) do
      {base_time_us, ""} when base_time_us >= 0 ->
        opts
        |> Keyword.put(:base_time_us, base_time_us)
        |> Keyword.put(:base_decode_time, div(base_time_us * timescale, 1_000_000))

      _other ->
        opts
    end
  end

  defp maybe_put_motion_base_decode_time(opts, relative, timescale, _query_params)
       when is_integer(timescale) and timescale > 0 do
    case Timestamps.parse_segment_filename_unix_ms(Path.basename(relative)) do
      {:ok, unix_ms} ->
        base_decode_time =
          unix_ms
          |> rem(@hour_ms)
          |> Kernel.*(timescale)
          |> div(1_000)

        opts
        |> Keyword.put(:base_time_us, rem(unix_ms, @hour_ms) * 1_000)
        |> Keyword.put(:base_decode_time, base_decode_time)

      {:error, _reason} ->
        opts
    end
  end

  defp maybe_put_motion_base_decode_time(opts, _relative, _timescale, _query_params), do: opts

  defp motion_hls_init_request?(conn) do
    Map.get(conn.query_params, "init") in ["1", "true"]
  end

  defp put_motion_mp4_content_headers(conn) do
    conn
    |> put_resp_content_type("video/mp4", nil)
    |> put_resp_header("content-encoding", "identity")
  end

  defp maybe_put_motion_content_range(conn, nil), do: conn

  defp maybe_put_motion_content_range(conn, content_range),
    do: put_resp_header(conn, "content-range", content_range)

  defp do_export_mp4(conn, camera_name, from, duration, kind) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true),
             {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["mp4_export", "archive"]),
             :ok <- ensure_mp4_export_source(kind, camera) do
          send_mp4_export(conn, camera_name, from, duration, kind)
        else
          {:error, :timelapse_disabled} -> send_resp(conn, 404, "Timelapse not enabled")
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp ensure_mp4_export_source(:timelapse, camera) do
    if TimelapseGenerator.enabled?(camera), do: :ok, else: {:error, :timelapse_disabled}
  end

  defp ensure_mp4_export_source(_kind, _camera), do: :ok

  defp send_mp4_export(conn, camera_name, from, duration, kind) do
    query_string = conn.query_string

    task =
      Task.Supervisor.async_nolink(SesameDvr.ArchiveTaskSupervisor, fn ->
        create_mp4_export(kind, camera_name, from, duration, query_string)
      end)

    case Task.await(task, :infinity) do
      {:ok, tmp_file} ->
        with {:ok, stats} <- RawFileIO.stat(tmp_file, source: :archive_controller_mp4_export_stat) do
          conn =
            conn
            |> put_resp_content_type("video/mp4", nil)
            |> put_resp_header(
              "content-disposition",
              ~s(attachment; filename="#{mp4_export_filename(kind, camera_name, from, duration)}")
            )
            |> put_resp_header("content-length", Integer.to_string(stats.size))
            |> send_file(200, tmp_file)

          Task.start(fn ->
            Process.sleep(@mp4_export_cleanup_delay_ms)
            _ = DeleteQueue.enqueue_file(tmp_file, stats.size, bypass_queue_limits?: true)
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

  defp create_mp4_export(:timelapse, camera_name, from, duration, query_string) do
    Export.create_timelapse(
      camera_name,
      from,
      duration,
      SesameDvr.archive_base_url(),
      query_string
    )
  end

  defp create_mp4_export(_kind, camera_name, from, duration, query_string) do
    Export.create(
      camera_name,
      from,
      duration,
      SesameDvr.archive_base_url(),
      query_string
    )
  end

  defp mp4_export_filename(:timelapse, camera_name, from, duration),
    do: "#{camera_name}-timelapse-#{from}-#{duration}.mp4"

  defp mp4_export_filename(_kind, camera_name, from, duration),
    do: "#{camera_name}-#{from}-#{duration}.mp4"
end
