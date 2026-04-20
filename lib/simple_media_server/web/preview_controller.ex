defmodule SimpleMediaServer.Web.PreviewController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.DVR.Timestamps

  def show(conn, camera_name, year, month, day, hour, minute, resource) do
    with {:ok, config, _camera} <- fetch_camera_config(camera_name),
         {:ok, second} <- parse_preview_resource(resource),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(year, month, day, hour, minute, second) do
      preview_path =
        Path.join([
          config.dvr_root,
          camera_name,
          preview_parts.day_dir,
          preview_parts.hour_dir,
          "#{preview_parts.minute_key}_preview.mp4"
        ])

      if File.exists?(preview_path) do
        conn
        |> put_resp_content_type("video/mp4")
        |> send_file(200, preview_path)
      else
        send_resp(conn, 404, "Preview not found")
      end
    else
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  defp fetch_camera_config(camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} -> {:ok, config, camera}
      :error -> :error
    end
  end

  defp parse_preview_resource(resource) do
    case Regex.run(~r/^(\d{2})-preview\.mp4$/, resource, capture: :all_but_first) do
      [second] ->
        case Integer.parse(second) do
          {second, ""} -> {:ok, second}
          _other -> {:error, :bad_second}
        end

      _other ->
        {:error, :bad_preview_resource}
    end
  end
end
