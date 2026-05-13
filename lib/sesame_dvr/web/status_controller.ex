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
      ranges: archive_ranges_for_response(config, camera_name, view),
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
      nil ->
        nil

      ranges ->
        %{stream: camera_name, ranges: normalize_ranges_for_response(ranges), gapReasons: []}
    end
  end

  @doc false
  def normalize_ranges_for_response(ranges) when is_list(ranges) do
    Enum.map(ranges, &normalize_range/1)
  end

  def normalize_ranges_for_response(ranges), do: ranges

  defp archive_ranges_for_response(%Config{} = config, camera_name, view) do
    config
    |> CatalogReader.ranges(camera_name, view: view)
    |> freshest_ranges(runtime_archive_ranges(camera_name))
    |> normalize_ranges_for_response()
  end

  defp runtime_archive_ranges(camera_name) do
    case SegmentIndex.ranges(camera_name) do
      ranges when is_list(ranges) -> ranges
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp freshest_ranges(catalog_ranges, runtime_ranges) when not is_list(runtime_ranges),
    do: catalog_ranges

  defp freshest_ranges(catalog_ranges, []), do: catalog_ranges
  defp freshest_ranges([], runtime_ranges), do: runtime_ranges

  defp freshest_ranges(catalog_ranges, runtime_ranges) do
    if ranges_end(runtime_ranges) > ranges_end(catalog_ranges) do
      merge_ranges(catalog_ranges, runtime_ranges)
    else
      catalog_ranges
    end
  end

  defp merge_ranges(left_ranges, right_ranges) do
    (left_ranges ++ right_ranges)
    |> Enum.flat_map(&range_bounds/1)
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], &merge_range_bounds/2)
    |> Enum.reverse()
    |> Enum.map(fn {from, to} -> %{from: from, duration: to - from} end)
  end

  defp merge_range_bounds({from, to}, []), do: [{from, to}]

  defp merge_range_bounds({from, to}, [{current_from, current_to} | rest])
       when from <= current_to + 1 do
    [{current_from, max(current_to, to)} | rest]
  end

  defp merge_range_bounds(range, acc), do: [range | acc]

  defp range_bounds(%{from: from, duration: duration})
       when is_number(from) and is_number(duration) and duration > 0 do
    [{from, from + duration}]
  end

  defp range_bounds(%{"from" => from, "duration" => duration})
       when is_number(from) and is_number(duration) and duration > 0 do
    [{from, from + duration}]
  end

  defp range_bounds(_range), do: []

  defp ranges_end(ranges) when is_list(ranges) do
    ranges
    |> Enum.map(&range_end/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.max(fn -> -1 end)
  end

  defp range_end(%{from: from, duration: duration})
       when is_number(from) and is_number(duration) do
    from + duration
  end

  defp range_end(%{"from" => from, "duration" => duration})
       when is_number(from) and is_number(duration) do
    from + duration
  end

  defp range_end(_range), do: nil

  defp normalize_range(%{from: from, duration: duration} = range) do
    %{range | from: integer_from(from), duration: integer_duration(duration)}
  end

  defp normalize_range(%{"from" => from, "duration" => duration} = range) do
    %{range | "from" => integer_from(from), "duration" => integer_duration(duration)}
  end

  defp normalize_range(range), do: range

  defp integer_from(value) when is_integer(value), do: value
  defp integer_from(value) when is_float(value), do: floor(value)
  defp integer_from(value), do: value

  defp integer_duration(value) when is_integer(value), do: value

  defp integer_duration(value) when is_float(value) and value > 0 do
    max(1, round(value))
  end

  defp integer_duration(value) when is_number(value), do: max(0, round(value))
  defp integer_duration(value), do: value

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
