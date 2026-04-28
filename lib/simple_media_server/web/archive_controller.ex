defmodule SimpleMediaServer.Web.ArchiveController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Archive.Export
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.PlaylistBuilder
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.HLSSessionStore
  alias SimpleMediaServer.Web.PlaybackAuth

  def playlist_from_query(conn, camera_name, params) do
    case {Map.get(params, "start"), Map.get(params, "end")} do
      {nil, _end_at} ->
        send_resp(conn, 400, "start and end required")

      {_start_at, nil} ->
        send_resp(conn, 400, "start and end required")

      {start_at, end_at} ->
        with {:ok, start_unix} <- Timestamps.parse_request_time(start_at),
             {:ok, end_unix} <- Timestamps.parse_request_time(end_at) do
          playlist(conn, camera_name, start_unix, end_unix)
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
            playlist(conn, camera_name, from, from + duration)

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

  defp playlist(conn, camera_name, start_unix, end_unix) do
    Profiling.span(
      "web.archive_controller.playlist",
      %{camera: camera_name, from_unix: start_unix, to_unix: end_unix},
      fn ->
        case ControllerHelpers.fetch_camera(camera_name) do
          {:ok, config, camera} ->
            with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", true) do
              send_playlist(conn, config, camera_name, start_unix, end_unix)
            else
              {:error, conn, status, body} -> send_resp(conn, status, body)
            end

          :error ->
            send_resp(conn, 404, "Camera not found")
        end
      end
    )
  end

  defp send_playlist(conn, config, camera_name, start_unix, end_unix) do
    selected_entries = SegmentIndex.entries_in_range(camera_name, start_unix, end_unix)
    init_resolver = InitMap.resolver(Config.segments_root(config), camera_name)

    playlist_entries =
      Enum.map(selected_entries, fn %{relative: relative, unix: unix} = entry ->
        %{
          segment_uri: "/dvr/#{camera_name}/#{relative}",
          init_uri: init_uri_for_entry(entry, init_resolver, unix),
          duration: Map.get(entry, :duration)
        }
      end)

    playlist =
      PlaylistBuilder.build_entries(
        playlist_entries,
        :vod,
        config.segment_duration
      )

    HLSSessionStore.track(conn, camera_name, "archive-playlist")

    conn
    |> put_resp_content_type("application/vnd.apple.mpegurl")
    |> send_resp(200, playlist)
  end

  defp do_export_mp4(conn, camera_name, from, duration) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, _camera} ->
        task =
          Task.Supervisor.async_nolink(SimpleMediaServer.ArchiveTaskSupervisor, fn ->
            Export.create(camera_name, from, duration, SimpleMediaServer.archive_base_url())
          end)

        case Task.await(task, :infinity) do
          {:ok, tmp_file} ->
            with {:ok, stats} <- File.stat(tmp_file) do
              conn =
                conn
                |> put_resp_content_type("video/mp4")
                |> put_resp_header(
                  "content-disposition",
                  ~s(attachment; filename="#{camera_name}-#{from}-#{duration}.mp4")
                )
                |> put_resp_header("content-length", Integer.to_string(stats.size))
                |> send_file(200, tmp_file)

              Task.start(fn ->
                Process.sleep(1_000)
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

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp init_uri_for_entry(entry, init_resolver, unix) do
    if StorageLayout.self_initializing?(entry) do
      nil
    else
      InitMap.init_uri_for_segment(init_resolver, unix)
    end
  end
end
