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

  @timeline_ranges_max_exact 2_000
  @timeline_ranges_max_bucket 4_000

  def show(conn, camera_name) do
    Profiling.span("web.status_controller.show", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            case archive_status(config, camera_name, camera) do
              nil ->
                Plug.Conn.send_resp(conn, 404, "No segments")

              status ->
                ControllerHelpers.send_json(conn, 200, [status])
            end
          else
            {:error, conn, status, body} -> Plug.Conn.send_resp(conn, status, body)
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp archive_status(_config, camera_name, %{archive_enabled: false}) do
    archive_disabled_status(camera_name)
  end

  defp archive_status(%Config{storage: %Config.Storage{}} = config, camera_name, _camera) do
    status_snapshot = VolumeManager.snapshot(include_catalog_counts: false)
    unavailable_volumes = storage_unavailable_volumes(config, status_snapshot)

    %{
      stream: camera_name,
      archiveEnabled: true,
      ranges: storage_archive_ranges_for_response(config, camera_name, status_snapshot),
      gapReasons: storage_gap_reasons(unavailable_volumes, camera_name),
      unavailableVolumes: unavailable_volumes
    }
  rescue
    _error -> storage_archive_status_fallback(camera_name)
  catch
    :exit, _reason -> storage_archive_status_fallback(camera_name)
  end

  defp archive_status(_config, camera_name, _camera), do: legacy_archive_status(camera_name)

  defp archive_disabled_status(camera_name) do
    %{
      stream: camera_name,
      archiveEnabled: false,
      ranges: [],
      gapReasons: [],
      unavailableVolumes: []
    }
  end

  defp storage_archive_status_fallback(camera_name) do
    %{
      stream: camera_name,
      archiveEnabled: true,
      ranges: [],
      gapReasons: [],
      unavailableVolumes: []
    }
  end

  defp legacy_archive_status(camera_name) do
    case runtime_archive_ranges(camera_name) do
      ranges when is_list(ranges) ->
        %{
          stream: camera_name,
          archiveEnabled: true,
          ranges: normalize_ranges_for_response(ranges),
          gapReasons: []
        }

      _other ->
        nil
    end
  end

  @doc false
  def normalize_ranges_for_response(ranges) when is_list(ranges) do
    Enum.map(ranges, &normalize_range/1)
  end

  def normalize_ranges_for_response(ranges), do: ranges

  defp storage_archive_ranges_for_response(%Config{} = config, camera_name, status_snapshot) do
    storage_ranges = storage_archive_ranges(config, camera_name, status_snapshot)
    hot_ranges = hot_archive_ranges(camera_name) || []

    storage_ranges
    |> merge_ranges(hot_ranges)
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

  defp hot_archive_ranges(camera_name) do
    case SegmentIndex.hot_ranges(camera_name) do
      ranges when is_list(ranges) -> ranges
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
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

  defp storage_archive_ranges(%Config{} = config, camera_name, status_snapshot) do
    CatalogReader.ranges(config, camera_name,
      status_snapshot: status_snapshot,
      use_volume_index: false,
      # Timeline/status polling is a UI hot path. The storage indexes already
      # encode the archive ranges, while validating every indexed hour against
      # files on disk would make each poll compete with ingest/retention for
      # metadata I/O on large multi-volume servers.
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      log_conflicts: false
    )
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp storage_unavailable_volumes(%Config{} = config, status_snapshot) do
    online_ids = storage_online_volume_ids(status_snapshot)
    statuses_by_id = storage_statuses_by_id(status_snapshot)

    config
    |> Config.storage_volumes()
    |> Enum.reject(&MapSet.member?(online_ids, &1.id))
    |> Enum.map(fn volume ->
      status = Map.get(statuses_by_id, volume.id, %{})

      %{
        id: volume.id,
        root: volume.root,
        state: Map.get(status, :state, "offline"),
        reason: Map.get(status, :lastError) || Map.get(status, :state, "offline")
      }
      |> drop_nil_values()
    end)
  end

  defp storage_gap_reasons(unavailable_volumes, camera_name) do
    Enum.map(unavailable_volumes, fn volume ->
      reason =
        if Map.get(volume, :state) == "disabled", do: "volume_disabled", else: "volume_offline"

      %{
        reason: reason,
        camera: camera_name,
        volumeId: Map.get(volume, :id),
        root: Map.get(volume, :root),
        state: Map.get(volume, :state),
        detail: Map.get(volume, :reason)
      }
      |> drop_nil_values()
    end)
  end

  defp storage_online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> MapSet.new(& &1.id)
  end

  defp storage_online_volume_ids(_status_snapshot), do: MapSet.new()

  defp storage_statuses_by_id(%{volumes: volumes}) when is_list(volumes) do
    Map.new(volumes, &{&1.id, &1})
  end

  defp storage_statuses_by_id(_status_snapshot), do: %{}

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)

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

  def timeline_ranges(conn, camera_name) do
    Profiling.span("web.status_controller.timeline_ranges", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            conn = Plug.Conn.fetch_query_params(conn)

            case timeline_archive_status(config, camera_name, camera, conn.params) do
              nil -> ControllerHelpers.send_json(conn, 200, empty_timeline_ranges(camera_name))
              status -> ControllerHelpers.send_json(conn, 200, status)
            end
          else
            {:error, conn, status, body} -> Plug.Conn.send_resp(conn, status, body)
          end

        :error ->
          ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp timeline_archive_status(%Config{}, camera_name, %{archive_enabled: false}, _params) do
    empty_timeline_ranges(camera_name, false)
  end

  defp timeline_archive_status(%Config{} = config, camera_name, camera, params) do
    case archive_status(config, camera_name, camera) do
      nil ->
        nil

      %{ranges: ranges} = status ->
        bounds = normalized_range_bounds(ranges)
        {archive_start, archive_end} = archive_bounds(bounds)
        {window_from, window_to} = timeline_window(params, archive_start, archive_end)
        requested_bucket = non_negative_integer_param(params, "bucket")

        response_bounds =
          timeline_response_bounds(config, camera_name, params, bounds, window_from, window_to)

        {response_start, response_end} = archive_bounds(response_bounds)
        archive_start = min_present_archive_bound(archive_start, response_start)
        archive_end = max_present_archive_bound(archive_end, response_end)

        bucket =
          timeline_bucket_seconds(response_bounds, window_from, window_to, requested_bucket)

        %{
          stream: camera_name,
          archiveEnabled: Map.get(status, :archiveEnabled, true),
          ranges: timeline_ranges_for_response(response_bounds, window_from, window_to, bucket),
          archiveStart: archive_start,
          archiveEnd: archive_end,
          rangeCount: length(bounds),
          bucketSeconds: bucket,
          gapReasons: Map.get(status, :gapReasons, []),
          unavailableVolumes: Map.get(status, :unavailableVolumes, [])
        }
    end
  end

  defp empty_timeline_ranges(camera_name, archive_enabled \\ true) do
    %{
      stream: camera_name,
      archiveEnabled: archive_enabled,
      ranges: [],
      archiveStart: nil,
      archiveEnd: nil,
      rangeCount: 0,
      bucketSeconds: 0,
      gapReasons: [],
      unavailableVolumes: []
    }
  end

  defp normalized_range_bounds(ranges) when is_list(ranges) do
    ranges
    |> Enum.flat_map(&range_bounds/1)
    |> Enum.map(fn {from, to} -> {floor(from), max(floor(from), ceil(to))} end)
    |> Enum.filter(fn {from, to} -> to > from end)
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], &merge_range_bounds/2)
    |> Enum.reverse()
  end

  defp normalized_range_bounds(_ranges), do: []

  defp archive_bounds([]), do: {nil, nil}

  defp archive_bounds([{first_from, _first_to} | _rest] = bounds) do
    {_last_from, last_to} = List.last(bounds)
    {first_from, last_to}
  end

  defp min_present_archive_bound(nil, value), do: value
  defp min_present_archive_bound(value, nil), do: value
  defp min_present_archive_bound(left, right), do: min(left, right)

  defp max_present_archive_bound(nil, value), do: value
  defp max_present_archive_bound(value, nil), do: value
  defp max_present_archive_bound(left, right), do: max(left, right)

  defp timeline_response_bounds(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         params,
         bounds,
         window_from,
         window_to
       )
       when is_integer(window_from) and is_integer(window_to) and window_to > window_from do
    if Map.has_key?(params, "from") and Map.has_key?(params, "to") do
      case direct_timeline_range_bounds(config, camera_name, window_from, window_to) do
        {:ok, direct_bounds} -> direct_bounds
        :error -> bounds
      end
    else
      bounds
    end
  end

  defp timeline_response_bounds(_config, _camera_name, _params, bounds, _window_from, _window_to),
    do: bounds

  defp direct_timeline_range_bounds(%Config{} = config, camera_name, window_from, window_to) do
    entries =
      CatalogReader.entries_in_range(
        config,
        camera_name,
        window_from,
        window_to,
        timeline_catalog_reader_opts()
      )

    entries
    |> Enum.map(&entry_range(&1, config.segment_duration))
    |> normalized_range_bounds()
    |> then(&{:ok, &1})
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp timeline_catalog_reader_opts do
    [
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      direct_hour_index_lookup: true,
      log_conflicts: false
    ]
    |> maybe_put_status_snapshot(timeline_status_snapshot())
  end

  defp timeline_status_snapshot do
    VolumeManager.snapshot(include_catalog_counts: false)
  catch
    :exit, _reason -> nil
  end

  defp maybe_put_status_snapshot(opts, nil), do: opts

  defp maybe_put_status_snapshot(opts, snapshot),
    do: Keyword.put(opts, :status_snapshot, snapshot)

  defp entry_range(entry, segment_duration) when is_map(entry) do
    %{
      from: Map.get(entry, :unix),
      duration: entry_duration(entry, segment_duration)
    }
  end

  defp entry_duration(entry, segment_duration) do
    case Map.get(entry, :duration) do
      duration when is_number(duration) and duration > 0 -> duration
      _other -> segment_duration
    end
  end

  defp timeline_window(_params, nil, nil), do: {nil, nil}

  defp timeline_window(params, archive_start, archive_end) do
    from_param = integer_param(params, "from")
    to_param = integer_param(params, "to")

    case {from_param, to_param} do
      {from, to} when is_integer(from) and is_integer(to) ->
        {from, max(from, to)}

      _other ->
        from = from_param || archive_start
        to = to_param || archive_end
        {max(archive_start, from), min(archive_end, max(from, to))}
    end
  end

  defp timeline_bucket_seconds(_bounds, nil, nil, _requested_bucket), do: 0

  defp timeline_bucket_seconds(bounds, window_from, window_to, requested_bucket) do
    clipped_count = clipped_range_count(bounds, window_from, window_to)

    cond do
      requested_bucket > 0 ->
        requested_bucket

      clipped_count <= @timeline_ranges_max_exact ->
        0

      window_to > window_from ->
        max(1, ceil((window_to - window_from) / @timeline_ranges_max_bucket))

      true ->
        0
    end
  end

  defp clipped_range_count(bounds, window_from, window_to) do
    Enum.count(bounds, fn {from, to} -> to > window_from and from < window_to end)
  end

  defp timeline_ranges_for_response(_bounds, nil, nil, _bucket), do: []

  defp timeline_ranges_for_response(bounds, window_from, window_to, bucket) do
    bounds
    |> Enum.flat_map(fn {from, to} ->
      start = max(from, window_from)
      finish = min(to, window_to)

      if finish > start do
        [{start, finish}]
      else
        []
      end
    end)
    |> maybe_bucket_ranges(bucket, window_from, window_to)
    |> Enum.map(fn {from, to} -> %{from: from, duration: max(0, to - from)} end)
  end

  defp maybe_bucket_ranges(bounds, bucket, window_from, window_to)
       when is_integer(bucket) and bucket > 0 do
    bounds
    |> Enum.map(fn {from, to} ->
      {
        max(window_from, div(from, bucket) * bucket),
        min(window_to, ceil_div(to, bucket) * bucket)
      }
    end)
    |> Enum.filter(fn {from, to} -> to > from end)
    |> Enum.reduce([], &merge_range_bounds/2)
    |> Enum.reverse()
  end

  defp maybe_bucket_ranges(bounds, _bucket, _window_from, _window_to), do: bounds

  defp ceil_div(value, divisor) when divisor > 0 do
    div(value + divisor - 1, divisor)
  end

  defp integer_param(params, key) do
    case Map.get(params, key) do
      value when is_integer(value) ->
        value

      value when is_binary(value) ->
        case Float.parse(value) do
          {number, ""} -> floor(number)
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp non_negative_integer_param(params, key) do
    max(0, integer_param(params, key) || 0)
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
