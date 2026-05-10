defmodule SesameDvr.Web.StatusController do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Onvif
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  def show(conn, camera_name) do
    Profiling.span("web.status_controller.show", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, _camera} ->
          case archive_status(config, camera_name) do
            nil ->
              Plug.Conn.send_resp(conn, 404, "No segments")

            status ->
              ControllerHelpers.send_json(conn, 200, [status])
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp archive_status(%Config{storage: %Config.Storage{}} = config, camera_name) do
    view =
      CatalogReader.load(config,
        status_snapshot: VolumeManager.snapshot(include_catalog_counts: false)
      )

    %{
      stream: camera_name,
      ranges: CatalogReader.ranges(config, camera_name, view: view),
      gapReasons: CatalogReader.gap_reasons(config, camera_name, view: view),
      unavailableVolumes: view.unavailableVolumes
    }
  rescue
    _error -> legacy_archive_status(camera_name)
  catch
    :exit, _reason -> legacy_archive_status(camera_name)
  end

  defp archive_status(_config, camera_name), do: legacy_archive_status(camera_name)

  defp legacy_archive_status(camera_name) do
    case SegmentIndex.ranges(camera_name) do
      nil -> nil
      ranges -> %{stream: camera_name, ranges: ranges, gapReasons: []}
    end
  end

  def motion_events(conn, camera_name) do
    Profiling.span("web.status_controller.motion_events", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, _config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            conn =
              Plug.Conn.fetch_query_params(conn)

            ControllerHelpers.send_json(
              conn,
              200,
              Onvif.motion_timeline_for_stream(camera_name, conn.params)
            )
          else
            {:error, conn, status, body} -> Plug.Conn.send_resp(conn, status, body)
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end
end
