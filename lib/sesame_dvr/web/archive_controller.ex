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
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  @mp4_export_cleanup_delay_ms :timer.minutes(30)

  def playlist_from_query(conn, camera_name, params) do
    case {Map.get(params, "start"), Map.get(params, "end")} do
      {nil, _end_at} ->
        send_resp(conn, 400, "start and end required")

      {_start_at, nil} ->
        send_resp(conn, 400, "start and end required")

      {start_at, end_at} ->
        with {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
             {:ok, end_unix} <- Timestamps.parse_request_time(end_at) do
          playlist(conn, camera_name, start_unix, end_unix, "dvr.m3u8")
        else
          {:error, _reason} -> send_resp(conn, 400, "Invalid timestamp")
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

  defp send_playlist(conn, config, camera, camera_name, start_unix, end_unix, resource) do
    if HLSMasterPlaylist.master_request?(conn, resource) do
      child_uri = HLSMasterPlaylist.media_playlist_uri(conn, camera_name, resource)

      case HLSMasterPlaylist.build(camera, child_uri, at_unix: start_unix) do
        {:ok, playlist} -> send_master_playlist(conn, camera_name, playlist)
        :error -> send_media_playlist(conn, config, camera_name, start_unix, end_unix)
      end
    else
      send_media_playlist(conn, config, camera_name, start_unix, end_unix)
    end
  end

  defp send_master_playlist(conn, camera_name, playlist) do
    HLSSessionStore.track(conn, camera_name, "archive-master-playlist")

    ControllerHelpers.send_hls_playlist(conn, playlist)
  end

  defp send_media_playlist(conn, config, camera_name, start_unix, end_unix) do
    case build_media_playlist_from_catalog(config, camera_name, start_unix, end_unix) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist)

      :unavailable ->
        send_media_playlist_from_segment_index(conn, config, camera_name, start_unix, end_unix)

      {:error, reason} ->
        send_archive_playlist_error(conn, reason)
    end
  end

  defp send_media_playlist_from_segment_index(conn, config, camera_name, start_unix, end_unix) do
    case safe_segment_index_archive_playlist(camera_name, start_unix, end_unix) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "archive-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist)

      :error ->
        maybe_send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix)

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

  defp maybe_send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix)
    else
      ControllerHelpers.send_license_error(
        conn,
        "segment_index_native_archive_playlist_unavailable",
        500
      )
    end
  end

  defp send_media_playlist_from_entries(conn, config, camera_name, start_unix, end_unix) do
    with {:ok, selected_entries} <-
           safe_segment_index_entries_in_range(camera_name, start_unix, end_unix),
         playlist_entries <- PlaylistEntries.build(config, camera_name, selected_entries),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(playlist_entries, :vod, config.segment_duration) do
      HLSSessionStore.track(conn, camera_name, "archive-playlist")
      ControllerHelpers.send_hls_playlist(conn, playlist)
    else
      {:error, reason} ->
        send_archive_playlist_error(conn, reason)
    end
  end

  defp build_media_playlist_from_catalog(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         start_unix,
         end_unix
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
           PlaylistBuilder.build_entries_checked(playlist_entries, :vod, config.segment_duration) do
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

  defp build_media_playlist_from_catalog(_config, _camera_name, _start_unix, _end_unix),
    do: :unavailable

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

  defp safe_segment_index_archive_playlist(camera_name, start_unix, end_unix) do
    SegmentIndex.archive_playlist(camera_name, start_unix, end_unix)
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
