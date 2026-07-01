defmodule SesameDvr.Web.StatusController do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Onvif
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.RecordingStatusCache
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Storage.TimelapseSegmentsCache
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  @timeline_ranges_max_exact 2_000
  @timeline_ranges_max_bucket 4_000
  @timeline_direct_cache_table __MODULE__.TimelineDirectCache
  @timeline_direct_cache_stats_table __MODULE__.TimelineDirectCacheStats
  @timeline_direct_cache_ttl_ms 10_000
  @timeline_direct_cache_max_entries 4_096
  @timeline_direct_fallback_max_window_seconds 2 * 60 * 60
  @hidx_actual_timeline_ttl_ms 2 * 60 * 1_000
  @recording_status_stale_ttl_ms 30 * 60 * 1_000
  @timelapse_segments_default_window_seconds 24 * 60 * 60
  @timelapse_segments_max_window_seconds 7 * 24 * 60 * 60

  def show(conn, camera_name) do
    Profiling.span("web.status_controller.show", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            conn = Plug.Conn.fetch_query_params(conn)

            case archive_status(config, camera_name, camera, conn.params) do
              nil ->
                conn
                |> no_store()
                |> Plug.Conn.send_resp(404, "No segments")

              status ->
                send_no_store_json(conn, 200, [status])
            end
          else
            {:error, conn, status, body} ->
              conn
              |> no_store()
              |> Plug.Conn.send_resp(status, body)
          end

        :error ->
          send_no_store_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp archive_status(config, camera_name, camera, params \\ %{})

  defp archive_status(_config, camera_name, %{archive_enabled: false}, _params) do
    archive_disabled_status(camera_name)
  end

  defp archive_status(%Config{storage: %Config.Storage{}} = config, camera_name, _camera, params) do
    status_snapshot = storage_status_snapshot(config)
    unavailable_volumes = storage_unavailable_volumes(config, status_snapshot)

    %{
      stream: camera_name,
      archiveEnabled: true,
      ranges: storage_archive_ranges_for_response(config, camera_name, status_snapshot, params),
      gapReasons: storage_gap_reasons(unavailable_volumes, camera_name),
      unavailableVolumes: unavailable_volumes
    }
  rescue
    _error -> storage_archive_status_fallback(camera_name)
  catch
    :exit, _reason -> storage_archive_status_fallback(camera_name)
  end

  defp archive_status(_config, camera_name, _camera, params),
    do: legacy_archive_status(camera_name, params)

  defp storage_status_snapshot(%Config{} = config) do
    {snapshot, _source} =
      VolumeManager.target_snapshot(config, include_catalog_counts: false, active_writes: false)

    snapshot
  rescue
    _error -> VolumeManager.configured_target_snapshot(config)
  catch
    :exit, _reason -> VolumeManager.configured_target_snapshot(config)
  end

  defp send_no_store_json(conn, status, body) do
    conn
    |> no_store()
    |> ControllerHelpers.send_json(status, body)
  end

  defp no_store(conn) do
    Plug.Conn.put_resp_header(conn, "cache-control", "no-store")
  end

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

  defp legacy_archive_status(camera_name, params) do
    case runtime_archive_ranges(camera_name) do
      ranges when is_list(ranges) ->
        %{
          stream: camera_name,
          archiveEnabled: true,
          ranges:
            ranges
            |> maybe_clip_ranges(explicit_window(params))
            |> normalize_ranges_for_response(),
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

  @doc false
  def timeline_direct_cache_stats do
    hits = direct_timeline_cache_counter(:hits)
    misses = direct_timeline_cache_counter(:misses)
    sync_builds = direct_timeline_cache_counter(:syncBuilds)
    sync_build_ms_total = direct_timeline_cache_counter(:syncBuildMsTotal)

    %{
      running: :ets.whereis(@timeline_direct_cache_table) != :undefined,
      cacheEntries: ets_table_size(@timeline_direct_cache_table),
      memoryBytes: ets_table_memory_bytes(@timeline_direct_cache_table),
      ttlMs: @timeline_direct_cache_ttl_ms,
      maxEntries: @timeline_direct_cache_max_entries,
      hits: hits,
      misses: misses,
      expired: direct_timeline_cache_counter(:expired),
      writes: direct_timeline_cache_counter(:writes),
      lookups: hits + misses,
      syncBuilds: sync_builds,
      syncBuildMsLast: direct_timeline_cache_optional_counter(:syncBuildMsLast),
      syncBuildMsMin: direct_timeline_cache_optional_counter(:syncBuildMsMin),
      syncBuildMsAvg: average_ms(sync_build_ms_total, sync_builds),
      syncBuildMsMax: direct_timeline_cache_optional_counter(:syncBuildMsMax),
      syncBuildMsTotal: sync_build_ms_total,
      failures: direct_timeline_cache_counter(:failures)
    }
  end

  defp storage_archive_ranges_for_response(
         %Config{} = config,
         camera_name,
         status_snapshot,
         params
       ) do
    window = explicit_window(params)
    cached_ranges = storage_archive_ranges(config, camera_name, status_snapshot)
    base_ranges = merge_ranges(cached_ranges, [])

    storage_ranges =
      case window do
        {:ok, window_from, window_to} ->
          if single_utc_hour_window?(window_from, window_to) do
            case direct_archive_ranges(config, camera_name, window_from, window_to) do
              {:ok, ranges} -> merge_ranges(ranges, [])
              :error -> base_ranges
            end
          else
            base_ranges
          end

        :none ->
          base_ranges
      end

    storage_ranges
    |> maybe_clip_ranges(window)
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
    RecordingStatusCache.ranges(config, camera_name,
      status_snapshot: status_snapshot,
      use_volume_index: true,
      recording_status_cache_stale_while_revalidate: true,
      recording_status_cache_stale_ttl_ms: @recording_status_stale_ttl_ms,
      # Timeline/status polling is a UI hot path. The storage indexes already
      # encode the archive ranges. VolumeIndex is used only as a conservative
      # volume prefilter; CameraIndex still owns exact ranges.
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
              nil -> send_no_store_json(conn, 200, empty_timeline_ranges(camera_name))
              status -> send_no_store_json(conn, 200, status)
            end
          else
            {:error, conn, status, body} ->
              conn
              |> no_store()
              |> Plug.Conn.send_resp(status, body)
          end

        :error ->
          send_no_store_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp timeline_archive_status(%Config{}, camera_name, %{archive_enabled: false}, _params) do
    empty_timeline_ranges(camera_name, false)
  end

  defp timeline_archive_status(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         _camera,
         params
       ) do
    status_snapshot = storage_status_snapshot(config)
    unavailable_volumes = storage_unavailable_volumes(config, status_snapshot)
    window = explicit_window(params)
    response_bounds = storage_timeline_response_bounds(config, camera_name, window)
    {archive_start, archive_end} = archive_bounds(response_bounds)

    {window_from, window_to} =
      case window do
        {:ok, from, to} -> {from, to}
        :none -> timeline_window(params, archive_start, archive_end)
      end

    requested_bucket = non_negative_integer_param(params, "bucket")
    bucket = timeline_bucket_seconds(response_bounds, window_from, window_to, requested_bucket)

    %{
      stream: camera_name,
      archiveEnabled: true,
      ranges:
        timeline_ranges_for_response(
          response_bounds,
          window_from,
          window_to,
          bucket,
          config.segment_duration
        ),
      archiveStart: archive_start,
      archiveEnd: archive_end,
      rangeCount: length(response_bounds),
      bucketSeconds: bucket,
      gapReasons: storage_gap_reasons(unavailable_volumes, camera_name),
      unavailableVolumes: unavailable_volumes
    }
  rescue
    _error -> empty_timeline_ranges(camera_name)
  catch
    :exit, _reason -> empty_timeline_ranges(camera_name)
  end

  defp timeline_archive_status(%Config{} = config, camera_name, camera, params) do
    case archive_status(config, camera_name, camera) do
      nil ->
        nil

      %{ranges: ranges} = status ->
        bounds = normalized_range_bounds(ranges)
        {archive_start, archive_end} = archive_bounds(bounds)
        window = explicit_window(params)

        {window_from, window_to} =
          case window do
            {:ok, from, to} -> {from, to}
            :none -> timeline_window(params, archive_start, archive_end)
          end

        requested_bucket = non_negative_integer_param(params, "bucket")

        response_bounds =
          timeline_response_bounds(config, camera_name, window, bounds, window_from, window_to)

        {archive_start, archive_end} =
          if match?({:ok, _from, _to}, window) do
            archive_bounds(response_bounds)
          else
            {response_start, response_end} = archive_bounds(response_bounds)

            {
              min_present_archive_bound(archive_start, response_start),
              max_present_archive_bound(archive_end, response_end)
            }
          end

        bucket =
          timeline_bucket_seconds(response_bounds, window_from, window_to, requested_bucket)

        %{
          stream: camera_name,
          archiveEnabled: Map.get(status, :archiveEnabled, true),
          ranges:
            timeline_ranges_for_response(
              response_bounds,
              window_from,
              window_to,
              bucket,
              config.segment_duration
            ),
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
         {:ok, window_from, window_to},
         bounds,
         window_from,
         window_to
       )
       when is_integer(window_from) and is_integer(window_to) and window_to > window_from do
    case actual_timeline_range_bounds(config, camera_name, window_from, window_to) do
      {:ok, actual_bounds} ->
        maybe_direct_timeline_range_bounds(
          config,
          camera_name,
          actual_bounds,
          window_from,
          window_to
        )

      :error ->
        maybe_direct_timeline_range_bounds(config, camera_name, bounds, window_from, window_to)
    end
  end

  defp timeline_response_bounds(_config, _camera_name, _params, bounds, _window_from, _window_to),
    do: bounds

  defp storage_timeline_response_bounds(
         %Config{} = config,
         camera_name,
         {:ok, window_from, window_to}
       )
       when is_integer(window_from) and is_integer(window_to) and window_to > window_from do
    if single_utc_hour_window?(window_from, window_to) do
      case direct_timeline_range_bounds_uncached(config, camera_name, window_from, window_to) do
        {:ok, bounds} -> bounds
        :error -> cidx_timeline_range_bounds(config, camera_name, window_from, window_to)
      end
    else
      cidx_timeline_range_bounds(config, camera_name, window_from, window_to)
    end
  end

  defp storage_timeline_response_bounds(%Config{} = config, camera_name, _window),
    do: cidx_timeline_range_bounds(config, camera_name)

  defp single_utc_hour_window?(window_from, window_to)
       when is_integer(window_from) and is_integer(window_to) and window_to > window_from do
    div(window_from, 3_600) == div(window_to - 1, 3_600)
  end

  defp cidx_timeline_range_bounds(%Config{} = config, camera_name) do
    config
    |> CatalogReader.ranges(camera_name, timeline_actual_reader_opts())
    |> normalized_range_bounds()
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp cidx_timeline_range_bounds(%Config{} = config, camera_name, window_from, window_to) do
    config
    |> cidx_timeline_range_bounds(camera_name)
    |> clip_range_bounds(window_from, window_to)
  end

  defp maybe_direct_timeline_range_bounds(config, camera_name, bounds, window_from, window_to) do
    if direct_timeline_fallback?(bounds, window_from, window_to) do
      case direct_timeline_range_bounds(config, camera_name, window_from, window_to) do
        {:ok, direct_bounds} -> direct_bounds
        :error -> bounds
      end
    else
      bounds
    end
  end

  defp direct_timeline_fallback?(bounds, window_from, window_to)
       when is_list(bounds) and is_integer(window_from) and is_integer(window_to) and
              window_to > window_from do
    cond do
      window_to - window_from > @timeline_direct_fallback_max_window_seconds ->
        false

      clipped_range_count(bounds, window_from, window_to) == 0 ->
        true

      true ->
        Enum.any?(bounds, fn {from, to} ->
          (from > window_from and from < window_to) or (to > window_from and to < window_to)
        end)
    end
  end

  defp direct_timeline_fallback?(_bounds, _window_from, _window_to), do: false

  defp actual_timeline_range_bounds(%Config{} = config, camera_name, window_from, window_to) do
    config
    |> CatalogReader.ranges(camera_name, timeline_actual_reader_opts())
    |> normalized_range_bounds()
    |> clip_range_bounds(window_from, window_to)
    |> then(&{:ok, &1})
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp clip_range_bounds(bounds, window_from, window_to) when is_list(bounds) do
    bounds
    |> Enum.flat_map(fn {from, to} ->
      start = max(from, window_from)
      finish = min(to, window_to)

      if finish > start, do: [{start, finish}], else: []
    end)
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], &merge_range_bounds/2)
    |> Enum.reverse()
  end

  defp direct_timeline_range_bounds(%Config{} = config, camera_name, window_from, window_to) do
    cache_key = direct_timeline_cache_key(config, camera_name, window_from, window_to)

    case direct_timeline_cache_get(cache_key) do
      {:ok, bounds} ->
        {:ok, bounds}

      :miss ->
        started_at = System.monotonic_time(:millisecond)

        result =
          direct_timeline_range_bounds_uncached(config, camera_name, window_from, window_to)

        elapsed_ms = max(0, System.monotonic_time(:millisecond) - started_at)

        case result do
          {:ok, bounds} ->
            direct_timeline_cache_record_build_ms(elapsed_ms)
            direct_timeline_cache_put(cache_key, bounds)
            result

          :error ->
            direct_timeline_cache_bump(:failures)
            :error
        end
    end
  end

  defp direct_timeline_range_bounds_uncached(
         %Config{} = config,
         camera_name,
         window_from,
         window_to
       ) do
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

  defp direct_timeline_cache_key(%Config{} = config, camera_name, window_from, window_to) do
    {
      camera_name,
      window_from,
      window_to,
      config.segment_duration,
      :erlang.phash2(Config.storage_volumes(config))
    }
  end

  defp direct_timeline_cache_get(key) do
    now_ms = System.monotonic_time(:millisecond)

    case :ets.whereis(@timeline_direct_cache_table) do
      :undefined ->
        direct_timeline_cache_bump(:misses)
        :miss

      table ->
        case :ets.lookup(table, key) do
          [{^key, %{cached_at_ms: cached_at_ms, bounds: bounds}}]
          when now_ms - cached_at_ms <= @timeline_direct_cache_ttl_ms ->
            direct_timeline_cache_bump(:hits)
            {:ok, bounds}

          [{^key, _value}] ->
            :ets.delete(table, key)
            direct_timeline_cache_bump(:expired)
            direct_timeline_cache_bump(:misses)
            :miss

          [] ->
            direct_timeline_cache_bump(:misses)
            :miss
        end
    end
  end

  defp direct_timeline_cache_put(key, bounds) when is_list(bounds) do
    now_ms = System.monotonic_time(:millisecond)

    case ensure_direct_timeline_cache_table() do
      :undefined ->
        :ok

      table ->
        if :ets.info(table, :size) >= @timeline_direct_cache_max_entries do
          :ets.delete_all_objects(table)
        end

        :ets.insert(table, {key, %{cached_at_ms: now_ms, bounds: bounds}})
        direct_timeline_cache_bump(:writes)
    end

    bounds
  end

  defp ensure_direct_timeline_cache_table do
    case :ets.whereis(@timeline_direct_cache_table) do
      :undefined ->
        try do
          :ets.new(@timeline_direct_cache_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> :ets.whereis(@timeline_direct_cache_table)
        end

      table ->
        table
    end
  end

  defp ensure_direct_timeline_cache_stats_table do
    case :ets.whereis(@timeline_direct_cache_stats_table) do
      :undefined ->
        try do
          :ets.new(@timeline_direct_cache_stats_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> :ets.whereis(@timeline_direct_cache_stats_table)
        end

      table ->
        table
    end
  end

  defp direct_timeline_cache_bump(key, amount \\ 1) when is_atom(key) and is_integer(amount) do
    case ensure_direct_timeline_cache_stats_table() do
      :undefined -> :ok
      table -> :ets.update_counter(table, key, amount, {key, 0})
    end

    :ok
  end

  defp direct_timeline_cache_record_build_ms(elapsed_ms) when is_integer(elapsed_ms) do
    direct_timeline_cache_bump(:syncBuilds)
    direct_timeline_cache_bump(:syncBuildMsTotal, elapsed_ms)

    case ensure_direct_timeline_cache_stats_table() do
      :undefined ->
        :ok

      table ->
        :ets.insert(table, {:syncBuildMsLast, elapsed_ms})
        direct_timeline_cache_update_min(table, :syncBuildMsMin, elapsed_ms)
        direct_timeline_cache_update_max(table, :syncBuildMsMax, elapsed_ms)
    end

    :ok
  end

  defp direct_timeline_cache_update_min(table, key, value) do
    case :ets.lookup(table, key) do
      [] -> :ets.insert(table, {key, value})
      [{^key, current}] when value < current -> :ets.insert(table, {key, value})
      _other -> :ok
    end
  end

  defp direct_timeline_cache_update_max(table, key, value) do
    case :ets.lookup(table, key) do
      [] -> :ets.insert(table, {key, value})
      [{^key, current}] when value > current -> :ets.insert(table, {key, value})
      _other -> :ok
    end
  end

  defp direct_timeline_cache_counter(key) do
    case :ets.whereis(@timeline_direct_cache_stats_table) do
      :undefined ->
        0

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] when is_integer(value) -> value
          _other -> 0
        end
    end
  end

  defp direct_timeline_cache_optional_counter(key) do
    case :ets.whereis(@timeline_direct_cache_stats_table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] when is_integer(value) -> value
          _other -> nil
        end
    end
  end

  defp ets_table_size(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      table -> :ets.info(table, :size) || 0
    end
  end

  defp ets_table_memory_bytes(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        0

      table ->
        (:ets.info(table, :memory) || 0) * :erlang.system_info(:wordsize)
    end
  end

  defp average_ms(_total, builds) when builds in [nil, 0], do: nil
  defp average_ms(total, builds), do: round(total / builds)

  defp direct_archive_ranges(%Config{} = config, camera_name, window_from, window_to) do
    case direct_timeline_range_bounds(config, camera_name, window_from, window_to) do
      {:ok, bounds} -> {:ok, bounds_to_ranges(bounds)}
      :error -> :error
    end
  end

  defp bounds_to_ranges(bounds) when is_list(bounds) do
    Enum.map(bounds, fn {from, to} -> %{from: from, duration: max(0, to - from)} end)
  end

  defp timeline_actual_reader_opts do
    [
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      rebuild_missing_camera_index: false,
      use_volume_index: true,
      log_conflicts: false
    ]
    |> maybe_put_status_snapshot(timeline_status_snapshot())
  end

  defp timeline_catalog_reader_opts do
    [
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      direct_hour_index_lookup: true,
      hidx_actual_ttl_ms: @hidx_actual_timeline_ttl_ms,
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

  defp explicit_window(params) when is_map(params) do
    from = integer_param(params, "from")
    to = integer_param(params, "to")

    if is_integer(from) and is_integer(to) and to > from do
      {:ok, from, to}
    else
      :none
    end
  end

  defp explicit_window(_params), do: :none

  defp maybe_clip_ranges(ranges, {:ok, window_from, window_to}) when is_list(ranges) do
    ranges
    |> Enum.flat_map(&range_bounds/1)
    |> Enum.flat_map(fn {from, to} ->
      start = max(from, window_from)
      finish = min(to, window_to)

      if finish > start, do: [{start, finish}], else: []
    end)
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], &merge_range_bounds/2)
    |> Enum.reverse()
    |> bounds_to_ranges()
  end

  defp maybe_clip_ranges(ranges, _window), do: ranges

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

  defp timeline_ranges_for_response(_bounds, nil, nil, _bucket, _segment_duration), do: []

  defp timeline_ranges_for_response(bounds, window_from, window_to, bucket, segment_duration) do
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
    |> merge_timeline_visual_gaps(segment_duration)
    |> maybe_bucket_ranges(bucket, window_from, window_to)
    |> Enum.map(fn {from, to} -> %{from: from, duration: max(0, to - from)} end)
  end

  defp merge_timeline_visual_gaps(bounds, segment_duration) do
    gap_seconds = timeline_visual_gap_seconds(segment_duration)

    bounds
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], &merge_range_bounds(&1, &2, gap_seconds))
    |> Enum.reverse()
  end

  defp timeline_visual_gap_seconds(segment_duration)
       when is_number(segment_duration) and segment_duration > 0 do
    max(1, ceil(segment_duration * 2) + 2)
  end

  defp timeline_visual_gap_seconds(_segment_duration), do: 1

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

  defp merge_range_bounds({from, to}, acc, gap_seconds) do
    case acc do
      [] ->
        [{from, to}]

      [{current_from, current_to} | rest] when from <= current_to + gap_seconds ->
        [{current_from, max(current_to, to)} | rest]

      _other ->
        [{from, to} | acc]
    end
  end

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

  def timelapse_segments(conn, camera_name) do
    Profiling.span("web.status_controller.timelapse_segments", %{camera: camera_name}, fn ->
      case ControllerHelpers.fetch_camera(camera_name) do
        {:ok, config, camera} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
            conn = Plug.Conn.fetch_query_params(conn)

            send_no_store_json(
              conn,
              200,
              timelapse_segments_status(config, camera_name, camera, conn.params)
            )
          else
            {:error, conn, status, body} ->
              conn
              |> no_store()
              |> Plug.Conn.send_resp(status, body)
          end

        :error ->
          send_no_store_json(conn, 404, %{error: "Camera not found"})
      end
    end)
  end

  defp timelapse_segments_status(config, camera_name, camera, params) do
    {from_unix, to_unix} = timelapse_segments_window(params)

    TimelapseSegmentsCache.get(camera_name, from_unix, to_unix, fn ->
      build_timelapse_segments_status(config, camera_name, camera, from_unix, to_unix)
    end)
  end

  defp build_timelapse_segments_status(config, camera_name, camera, from_unix, to_unix) do
    base = %{
      stream: camera_name,
      timelapseEnabled: TimelapseGenerator.enabled?(camera),
      from: from_unix,
      to: to_unix,
      chunks: [],
      raw: [],
      chunkCount: 0,
      rawCount: 0,
      rawPendingCount: 0,
      scanComplete: false,
      framesPerHour: TimelapseGenerator.frames_per_hour(config, camera),
      playbackFps: TimelapseGenerator.playback_fps(camera),
      chunkFrameCount: timelapse_chunk_frame_count(config, camera)
    }

    cond do
      not TimelapseGenerator.enabled?(camera) ->
        base

      not is_integer(from_unix) or not is_integer(to_unix) or to_unix <= from_unix ->
        base

      true ->
        start_ms = from_unix * 1_000
        end_ms = to_unix * 1_000
        slot_duration_ms = timelapse_slot_duration_ms(config, camera)

        case timelapse_index_entries(config, camera_name, start_ms, end_ms) do
          {:ok, entries, scan_complete?} ->
            chunk_entries = Enum.filter(entries, &(timelapse_entry_kind(&1) == :chunk))
            raw_entries = Enum.filter(entries, &(timelapse_entry_kind(&1) == :raw))

            chunk_ranges =
              chunk_entries
              |> Enum.flat_map(&timelapse_chunk_range_ms/1)
              |> merge_timelapse_ranges(1)

            raw_ranges =
              raw_entries
              |> Enum.flat_map(&timelapse_raw_range_ms(&1, slot_duration_ms))
              |> Enum.reject(&timelapse_raw_covered_by_chunks?(&1, chunk_ranges))
              |> merge_timelapse_ranges(1)

            base
            |> Map.put(:chunks, Enum.map(chunk_ranges, &timelapse_range_response/1))
            |> Map.put(:raw, Enum.map(raw_ranges, &timelapse_range_response/1))
            |> Map.put(:chunkCount, length(chunk_entries))
            |> Map.put(:rawCount, length(raw_entries))
            |> Map.put(:rawPendingCount, Enum.reduce(raw_ranges, 0, &(&1.frames + &2)))
            |> Map.put(:scanComplete, scan_complete?)

          :error ->
            base
        end
    end
  end

  defp timelapse_segments_window(params) do
    now = System.system_time(:second)
    requested_from = integer_param(params, "from") || integer_param(params, "start")
    requested_to = integer_param(params, "to") || integer_param(params, "end")
    to_unix = requested_to || now
    from_unix = requested_from || max(0, to_unix - @timelapse_segments_default_window_seconds)

    if to_unix - from_unix > @timelapse_segments_max_window_seconds do
      {to_unix - @timelapse_segments_max_window_seconds, to_unix}
    else
      {from_unix, to_unix}
    end
  end

  defp timelapse_index_entries(config, camera_name, start_ms, end_ms) do
    case TimelapseCameraIndex.indexed_entries_with_meta(
           config,
           camera_name,
           start_ms,
           end_ms,
           read_only_indexes: true,
           validate_index_files: false
         ) do
      {:ok, %{entries: entries, scan_complete: scan_complete?}} ->
        {:ok, entries, scan_complete?}

      _other ->
        :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp timelapse_entry_kind(entry) when is_map(entry) do
    case Map.get(entry, :kind) || Map.get(entry, "kind") do
      :chunk -> :chunk
      "chunk" -> :chunk
      _other -> :raw
    end
  end

  defp timelapse_chunk_range_ms(entry) do
    with start_ms when is_integer(start_ms) <-
           Map.get(entry, :start_unix_ms) || Map.get(entry, "startUnixMs"),
         end_ms when is_integer(end_ms) <-
           Map.get(entry, :end_unix_ms) || Map.get(entry, "endUnixMs"),
         true <- end_ms > start_ms do
      [
        %{
          from_ms: start_ms,
          to_ms: end_ms,
          frames: max(integer_value(entry, :frame_count, "frameCount") || 1, 1)
        }
      ]
    else
      _other -> []
    end
  end

  defp timelapse_raw_range_ms(entry, slot_duration_ms) do
    with start_ms when is_integer(start_ms) <-
           Map.get(entry, :slot_unix_ms) || Map.get(entry, :unix_ms) ||
             Map.get(entry, "slotUnixMs") || Map.get(entry, "unixMs"),
         duration_ms when is_integer(duration_ms) and duration_ms > 0 <- slot_duration_ms do
      [%{from_ms: start_ms, to_ms: start_ms + duration_ms, frames: 1}]
    else
      _other -> []
    end
  end

  defp timelapse_raw_covered_by_chunks?(raw, chunk_ranges) do
    raw_start = raw.from_ms

    Enum.any?(chunk_ranges, fn chunk ->
      raw_start >= chunk.from_ms and raw_start < chunk.to_ms
    end)
  end

  defp merge_timelapse_ranges(ranges, max_gap_ms) do
    ranges
    |> Enum.sort_by(&{&1.from_ms, &1.to_ms})
    |> Enum.reduce([], fn range, acc ->
      case acc do
        [] ->
          [range]

        [current | rest] ->
          if range.from_ms <= current.to_ms + max(max_gap_ms, 0) do
            [
              %{
                current
                | to_ms: max(current.to_ms, range.to_ms),
                  frames: current.frames + range.frames
              }
              | rest
            ]
          else
            [range | acc]
          end
      end
    end)
    |> Enum.reverse()
  end

  defp timelapse_range_response(%{from_ms: from_ms, to_ms: to_ms, frames: frames}) do
    %{
      from: div(from_ms, 1_000),
      duration: max(1, ceil_div(max(to_ms - from_ms, 1), 1_000)),
      frames: frames
    }
  end

  defp timelapse_chunk_frame_count(config, camera) do
    max(1, round(timelapse_segment_duration(config) * TimelapseGenerator.playback_fps(camera)))
  end

  defp timelapse_segment_duration(%Config{segment_duration: duration})
       when is_number(duration) and duration > 0,
       do: duration

  defp timelapse_segment_duration(_config), do: struct(Config).segment_duration

  defp timelapse_slot_duration_ms(config, camera) do
    frames_per_hour = max(TimelapseGenerator.frames_per_hour(config, camera), 1)
    max(div(3_600_000, frames_per_hour), 1)
  end

  defp integer_value(map, atom_key, string_key) do
    case Map.get(map, atom_key) || Map.get(map, string_key) do
      value when is_integer(value) -> value
      value when is_binary(value) -> integer_param(%{"value" => value}, "value")
      _other -> nil
    end
  end
end
