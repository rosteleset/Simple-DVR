defmodule SesameDvr.Storage.RecordingStatusCache do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.VolumeManager

  @cache_table __MODULE__.Cache
  @watched_table __MODULE__.Watched
  @dirty_table __MODULE__.Dirty
  @stats_table __MODULE__.Stats
  @stats_key :latest

  @default_idle_delay_ms 15_000
  @default_slice_delay_ms 500
  @default_max_cameras_per_slice 25
  @default_cache_ttl_ms 300_000
  @default_stale_dirty_ms 60_000
  @default_max_entries 4_096

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def ranges(config, camera_name, opts \\ [])

  def ranges(%Config{} = config, camera_name, opts) when is_binary(camera_name) do
    if cache_enabled?(opts) do
      cached_ranges(config, camera_name, opts)
    else
      build_ranges(config, camera_name, opts)
    end
  end

  def ranges(_config, _camera_name, _opts), do: []

  def mark_dirty(camera_name, opts \\ [])

  def mark_dirty(camera_name, opts) when is_binary(camera_name) do
    if cache_enabled?(opts) and watched?(camera_name) do
      table = ensure_dirty_table()
      now_ms = monotonic_ms()

      case :ets.lookup(table, camera_name) do
        [{^camera_name, generation, queued_ms, _updated_ms}] ->
          :ets.insert(table, {camera_name, generation + 1, queued_ms, now_ms})

        _miss ->
          :ets.insert(table, {camera_name, 1, now_ms, now_ms})
      end

      notify_materializer()
    end

    :ok
  end

  def mark_dirty(_camera_name, _opts), do: :ok

  def invalidate(camera_name) when is_binary(camera_name) do
    delete_camera_cache(camera_name)

    case :ets.whereis(@watched_table) do
      :undefined -> :ok
      _table -> :ets.delete(@watched_table, camera_name)
    end

    case :ets.whereis(@dirty_table) do
      :undefined -> :ok
      _table -> :ets.delete(@dirty_table, camera_name)
    end

    :ok
  end

  def invalidate(_camera_name), do: :ok

  def clear do
    clear_table(@cache_table)
    clear_table(@watched_table)
    clear_table(@dirty_table)
    clear_table(@stats_table)
  end

  def flush(timeout_or_opts \\ 60_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    flush(timeout)
  end

  def flush(timeout) do
    case pid() do
      nil -> :ok
      _pid -> GenServer.call(__MODULE__, :flush, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
  end

  def stats(_timeout \\ 5_000) do
    base =
      cached_stats() ||
        %{
          running: not is_nil(pid())
        }

    base
    |> Map.put(:pending, dirty_size())
    |> Map.put(:cacheEntries, cache_size())
    |> Map.put(:memoryBytes, table_memory_bytes(@cache_table))
    |> Map.put(:watchedCameras, watched_size())
    |> Map.put(:ttlMinMs, cache_ttl_ms([]))
    |> Map.put(:ttlMaxMs, cache_ttl_ms([]))
    |> Map.put(:maxEntries, max_entries([]))
    |> Map.put(:runtime, %{
      recordingStatusCacheTtlMs: cache_ttl_ms([]),
      recordingStatusCacheMaxEntries: max_entries([]),
      recordingStatusCacheStaleDirtyMs: stale_dirty_ms([])
    })
    |> merge_counter_stats(counter_stats())
  end

  def pid, do: Process.whereis(__MODULE__)

  @impl true
  def init(opts) do
    ensure_tables()

    state = %{
      timer_ref: nil,
      idle_delay_ms:
        option_int(
          opts,
          :idle_delay_ms,
          RuntimeEnv.app_env_int(:recording_status_cache_idle_ms, @default_idle_delay_ms, 0),
          0
        ),
      slice_delay_ms:
        option_int(
          opts,
          :slice_delay_ms,
          RuntimeEnv.app_env_int(
            :recording_status_cache_slice_delay_ms,
            @default_slice_delay_ms,
            0
          ),
          0
        ),
      max_cameras_per_slice:
        option_int(
          opts,
          :max_cameras_per_slice,
          RuntimeEnv.app_env_int(
            :recording_status_cache_max_cameras_per_slice,
            @default_max_cameras_per_slice,
            1
          ),
          1
        ),
      flushes: 0,
      failures: 0,
      materialized_cameras: 0,
      last_flush_ms: 0,
      max_flush_ms: 0,
      flush_ms_total: 0,
      last_lag_ms: 0,
      max_lag_ms: 0,
      lag_ms_total: 0,
      last_range_count: 0,
      max_range_count: 0,
      range_count_total: 0,
      last_slice_size: 0,
      last_slice_remaining: 0,
      last_cursor: nil
    }

    {:ok, state |> write_cached_stats() |> schedule_materialize(0)}
  end

  @impl true
  def handle_call(:flush, _from, state) do
    {reply, state} = state |> cancel_timer() |> flush_until_empty()
    {:reply, reply, schedule_next(state)}
  end

  @impl true
  def handle_info(:dirty, state) do
    {:noreply, state |> cancel_timer() |> schedule_materialize(0)}
  end

  def handle_info(:materialize, state) do
    state = %{state | timer_ref: nil}

    case materialize_slice(state) do
      {:ok, state} ->
        {:noreply, schedule_next(state)}
    end
  end

  defp cached_ranges(%Config{} = config, camera_name, opts) do
    key = cache_key(camera_name, Keyword.get(opts, :status_snapshot))

    case cache_lookup(camera_name, key, opts) do
      {:ok, ranges, freshness} ->
        bump_counter(counter_key(freshness))
        ranges

      :miss ->
        started_ms = monotonic_ms()
        ranges = build_ranges(config, camera_name, opts)
        elapsed_ms = elapsed_ms(started_ms)
        generation = dirty_generation(camera_name)

        put_cache(key, camera_name, ranges, generation, opts)
        bump_counter(:misses)
        bump_counter(:sync_builds)
        bump_counter(:sync_build_ms_total, elapsed_ms)
        ranges
    end
  rescue
    _error ->
      bump_counter(:failures)
      build_ranges(config, camera_name, opts)
  catch
    :exit, _reason ->
      bump_counter(:failures)
      build_ranges(config, camera_name, opts)
  end

  defp cache_lookup(camera_name, key, opts) do
    table = ensure_cache_table()
    now_ms = monotonic_ms()
    ttl_ms = cache_ttl_ms(opts)

    case :ets.lookup(table, key) do
      [{^key, entry, inserted_at_ms}] ->
        if now_ms - inserted_at_ms <= ttl_ms do
          case dirty_info(camera_name) do
            %{generation: generation, queued_ms: queued_ms}
            when generation > entry.generation ->
              if now_ms - queued_ms <= stale_dirty_ms(opts) do
                {:ok, entry.ranges, :stale_hit}
              else
                :miss
              end

            _clean_or_current ->
              {:ok, entry.ranges, :hit}
          end
        else
          :ets.delete(table, key)
          bump_counter(:expired)
          :miss
        end

      _miss ->
        :miss
    end
  end

  defp put_cache(key, camera_name, ranges, generation, opts) do
    table = ensure_cache_table()
    now_ms = monotonic_ms()

    entry = %{
      camera: camera_name,
      ranges: ranges,
      range_count: length(ranges),
      generation: generation,
      updated_ms: now_ms,
      online_volume_ids: elem(key, 1)
    }

    :ets.insert(table, {key, entry, now_ms})
    bump_counter(:writes)
    :ets.insert(ensure_watched_table(), {camera_name, now_ms})
    prune_cache(table, max_entries(opts))
    entry
  end

  defp build_ranges(%Config{} = config, camera_name, opts) do
    CameraIndex.ranges(config, camera_name, recording_status_reader_opts(opts))
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp recording_status_reader_opts(opts) do
    opts
    |> Keyword.put(:use_volume_index, true)
    |> Keyword.put(:validate_loaded_placements, false)
    |> Keyword.put(:validate_loaded_segments, false)
    |> Keyword.put(:rebuild_missing_camera_index, false)
    |> Keyword.put(:log_conflicts, false)
  end

  defp materialize_slice(state) do
    dirty = dirty_rows()
    {batch, remaining} = Enum.split(dirty, state.max_cameras_per_slice)
    started_ms = monotonic_ms()

    if batch == [] do
      {:ok,
       state
       |> Map.put(:last_slice_size, 0)
       |> Map.put(:last_slice_remaining, 0)
       |> Map.put(:last_cursor, nil)
       |> write_cached_stats()}
    else
      materialize_batch(state, batch, remaining, started_ms)
    end
  end

  defp materialize_batch(state, batch, remaining, started_ms) do
    config = Store.get()
    status_snapshot = VolumeManager.snapshot(include_catalog_counts: false)

    stats =
      Enum.reduce(batch, %{cameras: 0, range_count: 0, max_range_count: 0, lag_ms: 0}, fn
        {camera, generation, queued_ms, _updated_ms}, acc ->
          opts = [status_snapshot: status_snapshot]
          ranges = build_ranges(config, camera, opts)
          key = cache_key(camera, status_snapshot)
          entry = put_cache(key, camera, ranges, generation, opts)
          ack_dirty(camera, generation)

          range_count = entry.range_count

          %{
            cameras: acc.cameras + 1,
            range_count: acc.range_count + range_count,
            max_range_count: max(acc.max_range_count, range_count),
            lag_ms: max(acc.lag_ms, max(started_ms - queued_ms, 0))
          }
      end)

    state =
      state
      |> record_flush_stats(stats, elapsed_ms(started_ms))
      |> Map.put(:last_slice_size, length(batch))
      |> Map.put(:last_slice_remaining, length(remaining))
      |> Map.put(:last_cursor, last_cursor(batch))
      |> write_cached_stats()

    {:ok, state}
  end

  defp flush_until_empty(state) do
    case materialize_slice(state) do
      {:ok, %{last_slice_remaining: 0} = state} -> {:ok, state}
      {:ok, state} -> flush_until_empty(state)
    end
  end

  defp record_flush_stats(state, stats, elapsed_ms) do
    state
    |> Map.update!(:flushes, &(&1 + 1))
    |> Map.update!(:materialized_cameras, &(&1 + stats.cameras))
    |> Map.put(:last_flush_ms, elapsed_ms)
    |> Map.update!(:max_flush_ms, &max(&1, elapsed_ms))
    |> Map.update!(:flush_ms_total, &(&1 + elapsed_ms))
    |> Map.put(:last_lag_ms, stats.lag_ms)
    |> Map.update!(:max_lag_ms, &max(&1, stats.lag_ms))
    |> Map.update!(:lag_ms_total, &(&1 + stats.lag_ms))
    |> Map.put(:last_range_count, stats.range_count)
    |> Map.update!(:max_range_count, &max(&1, stats.max_range_count))
    |> Map.update!(:range_count_total, &(&1 + stats.range_count))
  end

  defp ack_dirty(camera, generation) do
    table = ensure_dirty_table()

    case :ets.lookup(table, camera) do
      [{^camera, current_generation, _queued_ms, _updated_ms}]
      when current_generation <= generation ->
        :ets.delete(table, camera)

      _newer_or_missing ->
        :ok
    end
  end

  defp dirty_rows do
    ensure_dirty_table()
    |> :ets.tab2list()
    |> Enum.sort_by(fn {camera, _generation, queued_ms, _updated_ms} -> {queued_ms, camera} end)
  end

  defp dirty_info(camera) do
    case :ets.lookup(ensure_dirty_table(), camera) do
      [{^camera, generation, queued_ms, updated_ms}] ->
        %{generation: generation, queued_ms: queued_ms, updated_ms: updated_ms}

      _miss ->
        nil
    end
  end

  defp dirty_generation(camera) do
    case dirty_info(camera) do
      %{generation: generation} -> generation
      _missing -> 0
    end
  end

  defp watched?(camera) do
    case :ets.lookup(ensure_watched_table(), camera) do
      [{^camera, _watched_ms}] -> true
      _miss -> false
    end
  end

  defp cache_key(camera_name, status_snapshot) do
    {camera_name, online_volume_ids(status_snapshot)}
  end

  defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> Enum.map(& &1.id)
    |> Enum.sort()
  end

  defp online_volume_ids(_status_snapshot), do: :unknown

  defp counter_key(:hit), do: :hits
  defp counter_key(:stale_hit), do: :stale_hits

  defp notify_materializer do
    case pid() do
      nil -> :ok
      pid -> send(pid, :dirty)
    end
  end

  defp schedule_next(%{last_slice_remaining: remaining} = state) when remaining > 0 do
    schedule_materialize(state, state.slice_delay_ms)
  end

  defp schedule_next(state), do: schedule_materialize(state, state.idle_delay_ms)

  defp schedule_materialize(%{timer_ref: timer_ref} = state, _delay_ms)
       when not is_nil(timer_ref),
       do: state

  defp schedule_materialize(state, delay_ms) do
    %{state | timer_ref: Process.send_after(self(), :materialize, max(delay_ms, 0))}
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp last_cursor([]), do: nil
  defp last_cursor(batch), do: batch |> List.last() |> elem(0)

  defp cache_enabled?(opts) do
    Keyword.get(opts, :recording_status_cache, true) and cache_ttl_ms(opts) > 0
  end

  defp cache_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_ttl_ms, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_ttl_ms, @default_cache_ttl_ms, 0)
    end)
    |> option_int(@default_cache_ttl_ms, 0)
  end

  defp stale_dirty_ms(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_stale_dirty_ms, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_stale_dirty_ms, @default_stale_dirty_ms, 0)
    end)
    |> option_int(@default_stale_dirty_ms, 0)
  end

  defp max_entries(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_max_entries, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_max_entries, @default_max_entries, 1)
    end)
    |> option_int(@default_max_entries, 1)
  end

  defp option_int(opts, key, default, min) when is_list(opts) do
    opts
    |> Keyword.get(key, default)
    |> option_int(default, min)
  end

  defp option_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp option_int(_value, default, min), do: max(default, min)

  defp write_cached_stats(state) do
    stats = %{
      running: true,
      pending: dirty_size(),
      cacheEntries: cache_size(),
      watchedCameras: watched_size(),
      idleDelayMs: state.idle_delay_ms,
      sliceDelayMs: state.slice_delay_ms,
      maxCamerasPerSlice: state.max_cameras_per_slice,
      flushes: state.flushes,
      failures: state.failures,
      materializedCameras: state.materialized_cameras,
      lastFlushMs: state.last_flush_ms,
      maxFlushMs: state.max_flush_ms,
      flushMsTotal: state.flush_ms_total,
      lastLagMs: state.last_lag_ms,
      maxLagMs: state.max_lag_ms,
      lagMsTotal: state.lag_ms_total,
      lastRangeCount: state.last_range_count,
      maxRangeCount: state.max_range_count,
      rangeCountTotal: state.range_count_total,
      lastSliceSize: state.last_slice_size,
      lastSliceRemaining: state.last_slice_remaining,
      lastCursor: state.last_cursor
    }

    :ets.insert(ensure_stats_table(), {@stats_key, stats})
    state
  end

  defp cached_stats do
    case :ets.lookup(ensure_stats_table(), @stats_key) do
      [{@stats_key, stats}] -> stats
      _missing -> nil
    end
  end

  defp counter_stats do
    table = ensure_stats_table()

    %{
      hits: counter_value(table, :hits),
      staleHits: counter_value(table, :stale_hits),
      misses: counter_value(table, :misses),
      expired: counter_value(table, :expired),
      writes: counter_value(table, :writes),
      updates: counter_value(table, :writes),
      syncBuilds: counter_value(table, :sync_builds),
      syncBuildMsTotal: counter_value(table, :sync_build_ms_total),
      failures: counter_value(table, :failures)
    }
  end

  defp merge_counter_stats(base, counters) do
    Map.merge(base, counters, fn
      :failures, left, right -> left + right
      _key, _left, right -> right
    end)
  end

  defp counter_value(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _missing -> 0
    end
  end

  defp bump_counter(key, increment \\ 1) do
    :ets.update_counter(ensure_stats_table(), key, {2, increment}, {key, 0})
    :ok
  end

  defp prune_cache(table, max_entries) do
    if :ets.info(table, :size) > max_entries do
      table
      |> :ets.tab2list()
      |> Enum.sort_by(fn {_key, _entry, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(max(:ets.info(table, :size) - max_entries, 0))
      |> Enum.each(fn {key, _entry, _inserted_at_ms} -> :ets.delete(table, key) end)
    end
  end

  defp delete_camera_cache(camera_name) do
    case :ets.whereis(@cache_table) do
      :undefined ->
        :ok

      _table ->
        @cache_table
        |> :ets.tab2list()
        |> Enum.each(fn
          {{^camera_name, _online_ids} = key, _entry, _inserted_at_ms} ->
            :ets.delete(@cache_table, key)

          _other ->
            :ok
        end)
    end
  end

  defp cache_size, do: table_size(@cache_table)
  defp watched_size, do: table_size(@watched_table)
  defp dirty_size, do: table_size(@dirty_table)

  defp table_size(table) do
    case :ets.whereis(table) do
      :undefined -> 0
      _table -> :ets.info(table, :size) || 0
    end
  end

  defp clear_table(table) do
    case :ets.whereis(table) do
      :undefined -> :ok
      _table -> :ets.delete_all_objects(table)
    end
  end

  defp ensure_tables do
    ensure_cache_table()
    ensure_watched_table()
    ensure_dirty_table()
    ensure_stats_table()
    :ok
  end

  defp ensure_cache_table,
    do: ensure_table(@cache_table, [:named_table, :public, :set, read_concurrency: true])

  defp ensure_watched_table,
    do: ensure_table(@watched_table, [:named_table, :public, :set, read_concurrency: true])

  defp ensure_dirty_table,
    do:
      ensure_table(@dirty_table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])

  defp ensure_stats_table,
    do:
      ensure_table(@stats_table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])

  defp ensure_table(name, opts) do
    case :ets.whereis(name) do
      :undefined ->
        try do
          :ets.new(name, opts)
        rescue
          ArgumentError -> name
        end

      table ->
        table
    end
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)

  defp table_memory_bytes(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      table -> (:ets.info(table, :memory) || 0) * :erlang.system_info(:wordsize)
    end
  end
end
