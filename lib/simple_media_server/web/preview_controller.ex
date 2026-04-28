defmodule SimpleMediaServer.Web.PreviewController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Web.ControllerHelpers

  @preview_filename_regex ~r/^(\d{8}_\d{4})_preview\.mp4$/
  @preview_fallback_window_minutes 10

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
      case resolve_preview_path(Config.previews_root(config), camera_name, preview_parts) do
        {:ok, preview_path} ->
          serve_preview(conn, preview_path)

        :error ->
          send_resp(conn, 404, "Preview not found")
      end
    else
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  def latest(conn, camera_name) do
    Profiling.span("web.preview_controller.latest", %{camera: camera_name}, fn ->
      with {:ok, config, _camera} <- fetch_camera_config(camera_name),
           {:ok, preview_path} <- latest_preview_path(Config.previews_root(config), camera_name) do
        serve_preview(conn, preview_path)
      else
        :error -> send_resp(conn, 404, "Camera not found")
        {:error, _reason} -> send_resp(conn, 404, "Preview not found")
        _other -> send_resp(conn, 404, "Preview not found")
      end
    end)
  end

  defp latest_preview_path(dvr_root, camera_name) do
    case latest_preview_path_from_index(dvr_root, camera_name) do
      {:ok, _preview_path} = ok -> ok
      {:error, _reason} -> latest_preview_path_from_filesystem(dvr_root, camera_name)
    end
  end

  defp latest_preview_path_from_index(dvr_root, camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        {:error, :preview_not_found}

      %{unix: unix} ->
        preview_parts = preview_parts_from_unix(unix)

        case resolve_preview_path(dvr_root, camera_name, preview_parts) do
          {:ok, _preview_path} = ok -> ok
          :error -> {:error, :preview_not_found}
        end
    end
  catch
    :exit, _reason ->
      {:error, :preview_not_found}
  end

  defp latest_preview_path_from_filesystem(dvr_root, camera_name) do
    camera_path = Path.join(dvr_root, camera_name)

    if File.dir?(camera_path) do
      camera_path
      |> descending_ls()
      |> Enum.reduce_while({:error, :preview_not_found}, fn day_dir, _acc ->
        day_path = Path.join(camera_path, day_dir)

        if File.dir?(day_path) do
          case latest_preview_in_day(day_path) do
            {:ok, _preview_path} = ok -> {:halt, ok}
            :error -> {:cont, {:error, :preview_not_found}}
          end
        else
          {:cont, {:error, :preview_not_found}}
        end
      end)
    else
      {:error, :preview_not_found}
    end
  end

  defp latest_preview_in_day(day_path) do
    day_path
    |> descending_ls()
    |> Enum.reduce_while(:error, fn hour_dir, _acc ->
      hour_path = Path.join(day_path, hour_dir)

      if File.dir?(hour_path) do
        case latest_preview_in_dir(hour_path) do
          {:ok, _preview_path} = ok -> {:halt, ok}
          :error -> {:cont, :error}
        end
      else
        {:cont, :error}
      end
    end)
  end

  defp latest_preview_in_dir(preview_dir) do
    preview_dir
    |> list_preview_candidates()
    |> Enum.max_by(fn {minute_key, _path} -> minute_key end, fn -> nil end)
    |> case do
      nil -> :error
      {_minute_key, preview_path} -> {:ok, preview_path}
    end
  end

  defp preview_parts_from_unix(unix) do
    datetime = DateTime.from_unix!(unix)

    {:ok, preview_parts} =
      Timestamps.preview_local_from_utc_parts(
        datetime.year,
        datetime.month,
        datetime.day,
        datetime.hour,
        datetime.minute,
        datetime.second
      )

    preview_parts
  end

  defp resolve_preview_path(dvr_root, camera_name, preview_parts) do
    preview_dir =
      Path.join([
        dvr_root,
        camera_name,
        preview_parts.day_dir,
        preview_parts.hour_dir
      ])

    preview_path = Path.join(preview_dir, "#{preview_parts.minute_key}_preview.mp4")

    cond do
      File.exists?(preview_path) ->
        {:ok, preview_path}

      true ->
        nearest_preview_path(preview_dir, preview_parts.minute_key)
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

  defp nearest_preview_path(preview_dir, requested_minute_key) do
    requested_minute = requested_minute(requested_minute_key)

    preview_dir
    |> list_preview_candidates()
    |> Enum.min_by(
      fn {minute_key, _path} -> abs(requested_minute(minute_key) - requested_minute) end,
      fn -> nil end
    )
    |> case do
      nil ->
        :error

      {minute_key, preview_path} ->
        if abs(requested_minute(minute_key) - requested_minute) <=
             @preview_fallback_window_minutes do
          {:ok, preview_path}
        else
          :error
        end
    end
  end

  defp list_preview_candidates(preview_dir) do
    case File.ls(preview_dir) do
      {:ok, entries} ->
        Enum.reduce(entries, [], fn entry, acc ->
          case Regex.run(@preview_filename_regex, entry, capture: :all_but_first) do
            [minute_key] -> [{minute_key, Path.join(preview_dir, entry)} | acc]
            _other -> acc
          end
        end)

      {:error, _reason} ->
        []
    end
  end

  defp descending_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> Enum.sort(entries, :desc)
      {:error, _reason} -> []
    end
  end

  defp requested_minute(minute_key) do
    minute_key
    |> String.slice(-2, 2)
    |> String.to_integer()
  end

  defp serve_preview(conn, preview_path) do
    with {:ok, %{size: size}} <- File.stat(preview_path) do
      conn
      |> put_resp_header("accept-ranges", "bytes")
      |> put_resp_header("content-type", "video/mp4")
      |> send_preview_file(preview_path, size)
    else
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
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
