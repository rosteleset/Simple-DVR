defmodule SesameDvr.Storage.RecordingStatusCache do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndex

  @cache_table __MODULE__.Cache
  @watched_table __MODULE__.Watched
  @stats_table __MODULE__.Stats
  @refresh_table __MODULE__.Refresh
  @stats_key :latest

  @default_cache_ttl_ms 300_000
  @default_stale_ttl_ms 30 * 60 * 1_000
  @default_max_entries 4_096
  @refresh_lock_ttl_ms 5 * 60 * 1_000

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

  def invalidate(camera_name) when is_binary(camera_name) do
    delete_camera_cache(camera_name)

    case :ets.whereis(@watched_table) do
      :undefined -> :ok
      _table -> :ets.delete(@watched_table, camera_name)
    end

    :ok
  end

  def invalidate(_camera_name), do: :ok

  def clear do
    clear_table(@cache_table)
    clear_table(@watched_table)
    clear_table(@stats_table)
    clear_table(@refresh_table)
  end

  def flush(timeout_or_opts \\ 60_000)
  def flush(_timeout_or_opts), do: :ok

  def stats(_timeout \\ 5_000) do
    prune_unwatched(cache_ttl_ms([]))

    base =
      cached_stats() ||
        %{
          running: not is_nil(pid())
        }

    base
    |> Map.put(:pending, refresh_size())
    |> Map.put(:refreshing, refresh_size())
    |> Map.put(:cacheEntries, cache_size())
    |> Map.put(:memoryBytes, table_memory_bytes(@cache_table))
    |> Map.put(:watchedCameras, watched_size())
    |> Map.put(:ttlMinMs, cache_ttl_ms([]))
    |> Map.put(:ttlMaxMs, cache_ttl_ms([]))
    |> Map.put(:staleTtlMs, stale_ttl_ms([]))
    |> Map.put(:maxEntries, max_entries([]))
    |> Map.put(:runtime, %{
      recordingStatusCacheTtlMs: cache_ttl_ms([]),
      recordingStatusCacheStaleTtlMs: stale_ttl_ms([]),
      recordingStatusCacheMaxEntries: max_entries([])
    })
    |> merge_counter_stats(counter_stats())
  end

  def pid, do: Process.whereis(__MODULE__)

  @impl true
  def init(_opts) do
    ensure_tables()

    {:ok, write_cached_stats(%{failures: 0})}
  end

  defp cached_ranges(%Config{} = config, camera_name, opts) do
    key = cache_key(camera_name, Keyword.get(opts, :status_snapshot))

    case cache_lookup(key, opts) do
      {:ok, ranges, freshness} ->
        touch_watched(camera_name)
        bump_counter(counter_key(freshness))

        CameraIndex.overlay_actual_ranges(
          config,
          camera_name,
          ranges,
          recording_status_reader_opts(opts)
        )

      {:stale, ranges} ->
        touch_watched(camera_name)
        bump_counter(:stale_hits)
        maybe_refresh_async(config, camera_name, key, opts)

        CameraIndex.overlay_actual_ranges(
          config,
          camera_name,
          ranges,
          recording_status_reader_opts(opts)
        )

      :miss ->
        started_ms = monotonic_ms()
        ranges = build_ranges(config, camera_name, opts)
        elapsed_ms = elapsed_ms(started_ms)

        put_cache(key, camera_name, ranges, opts)
        bump_counter(:misses)
        record_sync_build_ms(elapsed_ms)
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

  defp cache_lookup(key, opts) do
    table = ensure_cache_table()
    now_ms = monotonic_ms()
    ttl_ms = cache_ttl_ms(opts)

    case :ets.lookup(table, key) do
      [{^key, entry, inserted_at_ms}] ->
        age_ms = now_ms - inserted_at_ms

        cond do
          age_ms <= ttl_ms ->
            {:ok, entry.ranges, :hit}

          stale_while_revalidate?(opts) and age_ms <= ttl_ms + stale_ttl_ms(opts) ->
            {:stale, entry.ranges}

          true ->
            :ets.delete(table, key)
            bump_counter(:expired)
            :miss
        end

      _miss ->
        :miss
    end
  end

  defp put_cache(key, camera_name, ranges, opts) do
    table = ensure_cache_table()
    now_ms = monotonic_ms()

    entry = %{
      camera: camera_name,
      ranges: ranges,
      range_count: length(ranges),
      updated_ms: now_ms,
      online_volume_ids: elem(key, 1)
    }

    :ets.insert(table, {key, entry, now_ms})
    bump_counter(:writes)
    touch_watched(camera_name, now_ms)
    prune_cache(table, max_entries(opts))
    entry
  end

  defp build_ranges(%Config{} = config, camera_name, opts) do
    CameraIndex.ranges_with_actual_overlay(
      config,
      camera_name,
      recording_status_reader_opts(opts)
    )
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

  defp cache_enabled?(opts) do
    Keyword.get(opts, :recording_status_cache, true) and cache_ttl_ms(opts) > 0
  end

  defp stale_while_revalidate?(opts) do
    Keyword.get(opts, :recording_status_cache_stale_while_revalidate, false) == true and
      stale_ttl_ms(opts) > 0
  end

  defp cache_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_ttl_ms, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_ttl_ms, @default_cache_ttl_ms, 0)
    end)
    |> option_int(@default_cache_ttl_ms, 0)
  end

  defp stale_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_stale_ttl_ms, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_stale_ttl_ms, @default_stale_ttl_ms, 0)
    end)
    |> option_int(@default_stale_ttl_ms, 0)
  end

  defp max_entries(opts) do
    opts
    |> Keyword.get_lazy(:recording_status_cache_max_entries, fn ->
      RuntimeEnv.app_env_int(:recording_status_cache_max_entries, @default_max_entries, 1)
    end)
    |> option_int(@default_max_entries, 1)
  end

  defp option_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp option_int(_value, default, min), do: max(default, min)

  defp write_cached_stats(state) do
    stats = %{
      running: true,
      pending: 0,
      cacheEntries: cache_size(),
      watchedCameras: watched_size(),
      failures: Map.get(state, :failures, 0)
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
    sync_builds = counter_value(table, :sync_builds)
    sync_build_ms_total = counter_value(table, :sync_build_ms_total)

    %{
      hits: counter_value(table, :hits),
      misses: counter_value(table, :misses),
      expired: counter_value(table, :expired),
      writes: counter_value(table, :writes),
      updates: counter_value(table, :writes),
      staleHits: counter_value(table, :stale_hits),
      asyncRefreshes: counter_value(table, :async_refreshes),
      asyncRefreshFailures: counter_value(table, :async_refresh_failures),
      syncBuilds: sync_builds,
      syncBuildMsLast: counter_value_or_nil(table, :sync_build_ms_last),
      syncBuildMsMin: counter_value_or_nil(table, :sync_build_ms_min),
      syncBuildMsAvg: average_ms(sync_build_ms_total, sync_builds),
      syncBuildMsMax: counter_value_or_nil(table, :sync_build_ms_max),
      syncBuildMsTotal: sync_build_ms_total,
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

  defp counter_value_or_nil(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _missing -> nil
    end
  end

  defp average_ms(_total, 0), do: nil
  defp average_ms(total, count), do: total / count

  defp bump_counter(key, increment \\ 1) do
    :ets.update_counter(ensure_stats_table(), key, {2, increment}, {key, 0})
    :ok
  end

  defp record_sync_build_ms(elapsed_ms) do
    table = ensure_stats_table()
    :ets.update_counter(table, :sync_builds, {2, 1}, {:sync_builds, 0})
    :ets.update_counter(table, :sync_build_ms_total, {2, elapsed_ms}, {:sync_build_ms_total, 0})
    :ets.insert(table, {:sync_build_ms_last, elapsed_ms})
    update_min(table, :sync_build_ms_min, elapsed_ms)
    update_max(table, :sync_build_ms_max, elapsed_ms)
    :ok
  end

  defp maybe_refresh_async(%Config{} = config, camera_name, key, opts) do
    if mark_refreshing(key) do
      Task.start(fn ->
        started_ms = monotonic_ms()

        try do
          ranges = build_ranges(config, camera_name, opts)
          put_cache(key, camera_name, ranges, opts)
          record_sync_build_ms(elapsed_ms(started_ms))
          bump_counter(:async_refreshes)
        rescue
          _error -> bump_counter(:async_refresh_failures)
        catch
          :exit, _reason -> bump_counter(:async_refresh_failures)
        after
          unmark_refreshing(key)
        end
      end)
    end

    :ok
  end

  defp mark_refreshing(key) do
    table = ensure_refresh_table()
    now_ms = monotonic_ms()

    case :ets.insert_new(table, {key, now_ms}) do
      true ->
        true

      false ->
        case :ets.lookup(table, key) do
          [{^key, started_at_ms}]
          when is_integer(started_at_ms) and now_ms - started_at_ms > @refresh_lock_ttl_ms ->
            :ets.delete(table, key)
            :ets.insert_new(table, {key, now_ms})

          _fresh_or_missing ->
            false
        end
    end
  catch
    :error, :badarg -> false
  end

  defp unmark_refreshing(key) do
    :ets.delete(ensure_refresh_table(), key)
    :ok
  catch
    :error, :badarg -> :ok
  end

  defp update_min(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, current}] when is_integer(current) and current <= value -> :ok
      _missing_or_greater -> :ets.insert(table, {key, value})
    end
  end

  defp update_max(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, current}] when is_integer(current) and current >= value -> :ok
      _missing_or_smaller -> :ets.insert(table, {key, value})
    end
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

  defp touch_watched(camera_name, now_ms \\ monotonic_ms()) do
    :ets.insert(ensure_watched_table(), {camera_name, now_ms})
    :ok
  end

  defp prune_unwatched(ttl_ms) do
    table = ensure_watched_table()
    now_ms = monotonic_ms()

    table
    |> :ets.tab2list()
    |> Enum.each(fn
      {camera_name, watched_ms} when is_binary(camera_name) and now_ms - watched_ms > ttl_ms ->
        forget_camera(camera_name)

      _other ->
        :ok
    end)
  end

  defp forget_camera(camera_name) do
    delete_camera_cache(camera_name)
    :ets.delete(ensure_watched_table(), camera_name)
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
  defp refresh_size, do: table_size(@refresh_table)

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
    ensure_stats_table()
    ensure_refresh_table()
    :ok
  end

  defp ensure_cache_table,
    do: ensure_table(@cache_table, [:named_table, :public, :set, read_concurrency: true])

  defp ensure_watched_table,
    do: ensure_table(@watched_table, [:named_table, :public, :set, read_concurrency: true])

  defp ensure_stats_table,
    do:
      ensure_table(@stats_table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])

  defp ensure_refresh_table,
    do:
      ensure_table(@refresh_table, [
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
