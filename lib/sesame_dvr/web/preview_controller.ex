defmodule SesameDvr.Web.PreviewController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Previews.MemoryCache
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  @timestamp_jpeg_resource_regex ~r/^(\d+)-preview\.jpg$/
  @preview_lookup_window_seconds 10 * 60

  def show(conn, camera_name, year, month, day, hour, minute, resource) do
    with {:ok, config, camera} <- fetch_camera_config(camera_name),
         {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
         {:ok, second, format} <- parse_preview_resource(resource),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, requested_unix} <-
           preview_unix_from_utc_parts(year, month, day, hour, minute, second) do
      case date_based_preview_path(config, camera, camera_name, requested_unix, format) do
        {:ok, preview_path} ->
          serve_preview(conn, preview_path, format)

        {:error, _reason} ->
          send_resp(conn, 404, "Preview not found")
      end
    else
      {:error, conn, status, body} -> send_resp(conn, status, body)
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  def latest_jpeg(conn, camera_name) do
    Profiling.span("web.preview_controller.latest_jpeg", %{camera: camera_name}, fn ->
      with {:ok, config, camera} <- fetch_camera_config(camera_name),
           {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
           {:ok, preview} <-
             latest_preview_path(config, camera, camera_name, :jpg) do
        serve_preview(conn, preview, :jpg)
      else
        {:error, conn, status, body} -> send_resp(conn, status, body)
        :error -> send_resp(conn, 404, "Camera not found")
        {:error, _reason} -> send_resp(conn, 404, "Preview not found")
        _other -> send_resp(conn, 404, "Preview not found")
      end
    end)
  end

  def timestamp_jpeg(conn, camera_name, resource) do
    with {:ok, unix} <- parse_timestamp_jpeg_resource(resource),
         {:ok, config, camera} <- fetch_camera_config(camera_name),
         {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
         {:ok, preview_path} <- timestamp_jpeg_preview_path(config, camera, camera.name, unix) do
      serve_preview(conn, preview_path, :jpg)
    else
      {:error, conn, status, body} -> send_resp(conn, status, body)
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  def latest(conn, camera_name) do
    Profiling.span("web.preview_controller.latest", %{camera: camera_name}, fn ->
      with {:ok, config, camera} <- fetch_camera_config(camera_name),
           {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
           {:ok, preview} <-
             latest_preview_path(config, camera, camera_name, :mp4) do
        serve_preview(conn, preview, :mp4)
      else
        {:error, conn, status, body} -> send_resp(conn, status, body)
        :error -> send_resp(conn, 404, "Camera not found")
        {:error, _reason} -> send_resp(conn, 404, "Preview not found")
        _other -> send_resp(conn, 404, "Preview not found")
      end
    end)
  end

  defp latest_preview_path(%Config{} = config, camera, camera_name, format)
       when format in [:mp4, :jpg] do
    with {:error, _reason} <- latest_memory_preview_path(camera, camera_name, format) do
      actual_preview_lookup(fn ->
        PreviewActualIndex.latest_preview_path(config, camera_name, format,
          include_live_buffer: live_buffer_preview_camera?(camera)
        )
      end)
    end
  end

  defp latest_memory_preview_path(%{archive_enabled: false}, camera_name, format)
       when format in [:mp4, :jpg] do
    case MemoryCache.get_latest(camera_name, format) do
      {:ok, preview} -> {:ok, {:memory, preview}}
      {:error, _reason} -> {:error, :preview_not_found}
    end
  end

  defp latest_memory_preview_path(_camera, _camera_name, _format),
    do: {:error, :preview_not_found}

  defp preview_unix_from_utc_parts(year, month, day, hour, minute, second) do
    with {:ok, date} <- Date.new(year, month, day),
         {:ok, time} <- Time.new(hour, minute, second),
         {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
      {:ok, DateTime.to_unix(datetime)}
    else
      _other -> {:error, :bad_preview_datetime}
    end
  end

  defp date_based_preview_path(%Config{} = config, camera, camera_name, unix, format)
       when is_integer(unix) and format in [:mp4, :jpg] do
    actual_preview_lookup(fn ->
      PreviewActualIndex.nearest_preview_path(config, camera_name, unix, format,
        window_seconds: @preview_lookup_window_seconds,
        include_live_buffer: live_buffer_preview_camera?(camera)
      )
    end)
  end

  defp actual_preview_lookup(fun) when is_function(fun, 0) do
    fun.()
  rescue
    _error -> {:error, :preview_not_found}
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp fetch_camera_config(camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} -> {:ok, config, camera}
      :error -> :error
    end
  end

  defp parse_preview_resource(resource) do
    case Regex.run(~r/^(\d{2})-preview\.(mp4|jpg)$/, resource, capture: :all_but_first) do
      [second, "mp4"] ->
        parse_preview_second(second, :mp4)

      [second, "jpg"] ->
        parse_preview_second(second, :jpg)

      _other ->
        {:error, :bad_preview_resource}
    end
  end

  defp parse_preview_second(second, format) do
    case Integer.parse(second) do
      {second, ""} -> {:ok, second, format}
      _other -> {:error, :bad_second}
    end
  end

  defp parse_timestamp_jpeg_resource(resource) do
    case Regex.run(@timestamp_jpeg_resource_regex, resource, capture: :all_but_first) do
      [unix] ->
        case Integer.parse(unix) do
          {unix, ""} when unix >= 0 -> {:ok, unix}
          _other -> {:error, :bad_preview_unix}
        end

      _other ->
        {:error, :bad_preview_resource}
    end
  end

  defp timestamp_jpeg_preview_path(config, camera, camera_name, unix) when is_integer(unix) do
    timestamp_preview_path(config, camera, camera_name, unix, :jpg)
  end

  defp timestamp_preview_path(%Config{} = config, camera, camera_name, unix, format)
       when is_integer(unix) and format in [:mp4, :jpg] do
    actual_preview_lookup(fn ->
      PreviewActualIndex.nearest_preview_path(config, camera_name, unix, format,
        window_seconds: @preview_lookup_window_seconds,
        include_live_buffer: live_buffer_preview_camera?(camera)
      )
    end)
  end

  defp live_buffer_preview_camera?(%{archive_enabled: false}), do: true
  defp live_buffer_preview_camera?(_camera), do: false

  defp content_type(:mp4), do: "video/mp4"
  defp content_type(:jpg), do: "image/jpeg"

  defp serve_preview(conn, preview_path, format) when is_binary(preview_path) do
    with {:ok, %{size: size}} <-
           RawFileIO.stat(preview_path, source: :preview_controller_preview_stat) do
      conn
      |> put_resp_header("accept-ranges", "bytes")
      |> put_resp_header("content-type", content_type(format))
      |> send_preview_file(preview_path, size)
    else
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
    end
  end

  defp serve_preview(conn, {:memory, %{payload: payload}}, format) when is_binary(payload) do
    size = byte_size(payload)

    conn
    |> put_resp_header("accept-ranges", "bytes")
    |> put_resp_header("content-type", content_type(format))
    |> put_resp_header("cache-control", "no-store")
    |> send_preview_binary(payload, size)
  end

  defp serve_preview(conn, {:memory, _preview}, _format),
    do: send_resp(conn, 404, "Preview not found")

  defp send_preview_binary(conn, payload, size) do
    case preview_range(conn, size) do
      :full ->
        conn
        |> put_resp_header("content-length", Integer.to_string(size))
        |> send_resp(200, payload)

      {:ok, offset, length, content_range} ->
        conn
        |> put_resp_header("content-range", content_range)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_resp(206, binary_part(payload, offset, length))

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_preview_file(conn, preview_path, size) do
    case preview_range(conn, size) do
      :full ->
        send_file(conn, 200, preview_path)

      {:ok, offset, length, content_range} ->
        conn
        |> put_resp_header("content-range", content_range)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(206, preview_path, offset, length)

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp preview_range(conn, size) do
    case get_req_header(conn, "range") do
      [] ->
        :full

      [range_header | _rest] ->
        parse_range_header(range_header, size)
    end
  end

  defp parse_range_header("bytes=" <> spec, size) do
    case String.split(spec, "-", parts: 2) do
      [start_part, end_part] ->
        build_range(start_part, end_part, size)

      _other ->
        :invalid
    end
  end

  defp parse_range_header(_other, _size), do: :invalid

  defp build_range("", "", _size), do: :invalid

  defp build_range("", end_part, size) do
    with {suffix_length, ""} <- Integer.parse(end_part),
         true <- suffix_length > 0 do
      length = min(suffix_length, size)
      offset = size - length
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, "", size) do
    with {offset, ""} <- Integer.parse(start_part),
         true <- offset < size do
      length = size - offset
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, end_part, size) do
    with {offset, ""} <- Integer.parse(start_part),
         {requested_end, ""} <- Integer.parse(end_part),
         true <- offset <= requested_end and offset < size do
      final_end = min(requested_end, size - 1)
      length = final_end - offset + 1
      {:ok, offset, length, "bytes #{offset}-#{final_end}/#{size}"}
    else
      _other -> :invalid
    end
  end
end
