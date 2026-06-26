defmodule SesameDvr.Storage.HourIndexCache do
  @moduledoc false

  use GenServer

  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.IndexNaming

  @table :sesame_dvr_storage_hour_index_cache
  @delta_table :sesame_dvr_storage_hour_index_cache_camera_delta
  @tables [@table, @delta_table]
  @stats_key {__MODULE__, :stats_counters}
  @stats_counters [
    full_hit: 1,
    full_miss: 2,
    full_expired: 3,
    full_write: 4,
    delta_hit: 5,
    delta_miss: 6,
    delta_expired: 7,
    delta_write: 8,
    delta_delete: 9,
    delta_ack: 10,
    delta_skip_old_generation: 11,
    delta_skip_covered: 12
  ]
  @stats_counter_count length(@stats_counters)
  @default_max_size 4_096
  @default_delta_max_size 65_536
  @default_ttl_ms 3_600_000

  def start_link(opts \\ []) do
    if legacy_cache_allowed?(opts),
      do: GenServer.start_link(__MODULE__, opts, name: __MODULE__),
      else: :ignore
  end

  @impl true
  def init(_opts) do
    Enum.each(@tables, &create_table/1)
    {:ok, %{}}
  end

  @impl true
  def handle_call({:ensure_table, table_name}, _from, state) when table_name in @tables do
    {:reply, create_table(table_name), state}
  end

  def get_or_load(volume_id, hour_path, generation, loader, opts \\ [])
      when is_binary(volume_id) and is_binary(hour_path) and is_function(loader, 0) do
    cond do
      cache_enabled?(generation, opts) ->
        get_or_load_cached(volume_id, hour_path, generation, loader, opts)

      cache_latest_without_generation?(generation, opts) ->
        get_or_load_latest_cached(volume_id, hour_path, loader, opts)

      true ->
        loader.()
    end
  end

  def put_loaded(volume_id, hour_path, generation, hour_index, opts \\ [])

  def put_loaded(volume_id, hour_path, generation, hour_index, opts)
      when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
    if cache_enabled?(generation, opts) and valid_generation?(hour_index) do
      table = ensure_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      drop_old_generations(table, volume_id, hour_path)
      :ets.insert(table, {{volume_id, hour_path, generation}, hour_index, now_ms})
      increment_counter(:full_write)
      prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
    end

    :ok
  end

  def put_loaded(_volume_id, _hour_path, _generation, _hour_index, _opts), do: :ok

  def drop(volume_id, hour_path) when is_binary(volume_id) and is_binary(hour_path) do
    drop_cached_hour_indexes(volume_id, hour_path)
    :ok
  end

  def drop(_volume_id, _hour_path), do: :ok

  def put_latest(volume_id, hour_path, hour_index, opts \\ [])

  def put_latest(volume_id, hour_path, hour_index, opts)
      when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
    if delta_cache_enabled?(opts) and valid_generation?(hour_index) do
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      put_present_delta(volume_id, hour_path, hour_index, now_ms, ttl_ms, opts)
      increment_counter(:delta_write)
    end

    :ok
  end

  def put_latest(_volume_id, _hour_path, _hour_index, _opts), do: :ok

  def mark_latest_deleted(volume_id, hour_path, opts \\ [])

  def mark_latest_deleted(volume_id, hour_path, opts)
      when is_binary(volume_id) and is_binary(hour_path) do
    drop_cached_hour_indexes(volume_id, hour_path)

    if delta_cache_enabled?(opts) do
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      put_deleted_delta(volume_id, hour_path, now_ms, ttl_ms, opts)
      increment_counter(:delta_delete)
    end

    :ok
  end

  def mark_latest_deleted(_volume_id, _hour_path, _opts), do: :ok

  def camera_delta_keys(opts \\ []) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      include_applied? = Keyword.get(opts, :include_applied?, false)
      order = Keyword.get(opts, :order, :key)

      table
      |> delta_rows()
      |> Enum.flat_map(fn {key, delta, inserted_at_ms} ->
        if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
          :ets.delete(table, key)
          []
        else
          key_tuple = delta_key_tuple(key)

          entries =
            delta
            |> pending_delta_entries(include_applied?)
            |> maybe_filter_materializable_entries(opts)

          cond do
            is_nil(key_tuple) ->
              []

            entries == [] ->
              []

            true ->
              [{camera_delta_sort_key(order, key_tuple, entries, inserted_at_ms), key_tuple}]
          end
        end
      end)
      |> Enum.sort_by(fn {sort_key, key_tuple} -> {sort_key, key_tuple} end)
      |> Enum.map(fn {_sort_key, key_tuple} -> key_tuple end)
    else
      []
    end
  end

  def camera_delta_key_age_stats(keys, opts \\ [])

  def camera_delta_key_age_stats(keys, opts) when is_list(keys) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      include_applied? = Keyword.get(opts, :include_applied?, false)

      keys
      |> Enum.reduce(empty_age_stats(), fn
        {volume_id, camera}, acc when is_binary(volume_id) and is_binary(camera) ->
          key = camera_delta_key(volume_id, camera)

          case :ets.lookup(table, key) do
            [{^key, delta, inserted_at_ms}] ->
              if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
                :ets.delete(table, key)
                acc
              else
                entries =
                  delta
                  |> pending_delta_entries(include_applied?)
                  |> maybe_filter_materializable_entries(opts)

                if entries == [] do
                  acc
                else
                  queued_ms = oldest_entry_queued_ms(entries, inserted_at_ms)
                  record_age(acc, max(now_ms - queued_ms, 0))
                end
              end

            _miss ->
              acc
          end

        _key, acc ->
          acc
      end)
      |> finalize_age_stats()
    else
      finalize_age_stats(empty_age_stats())
    end
  end

  def camera_delta_key_age_stats(_keys, _opts), do: finalize_age_stats(empty_age_stats())

  def camera_delta(volume_id, camera, opts \\ [])

  def camera_delta(volume_id, camera, opts)
      when is_binary(volume_id) and is_binary(camera) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      key = camera_delta_key(volume_id, camera)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      include_applied? = Keyword.get(opts, :include_applied?, false)

      case :ets.lookup(table, key) do
        [{^key, delta, inserted_at_ms}] ->
          if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            :ets.delete(table, key)
            increment_counter(:delta_expired)
            empty_delta(volume_id, camera)
          else
            increment_counter(:delta_hit)
            public_delta(volume_id, camera, delta, include_applied?, opts)
          end

        _miss ->
          increment_counter(:delta_miss)
          empty_delta(volume_id, camera)
      end
    else
      empty_delta(volume_id, camera)
    end
  end

  def camera_delta(_volume_id, _camera, _opts), do: empty_delta(nil, nil)

  def hour_state(volume_id, camera, hour_key, opts \\ [])

  def hour_state(volume_id, camera, hour_key, opts)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      key = camera_delta_key(volume_id, camera)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      case :ets.lookup(table, key) do
        [{^key, delta, inserted_at_ms}] ->
          if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            :ets.delete(table, key)
            increment_counter(:delta_expired)
            :missing
          else
            case Map.get(delta_entries(delta), hour_key) do
              %{state: :present} = entry ->
                increment_counter(:delta_hit)
                {:present, entry}

              %{state: :deleted} = entry ->
                increment_counter(:delta_hit)
                {:deleted, entry}

              _missing ->
                increment_counter(:delta_miss)
                :missing
            end
          end

        _miss ->
          increment_counter(:delta_miss)
          :missing
      end
    else
      :missing
    end
  end

  def hour_state(_volume_id, _camera, _hour_key, _opts), do: :missing

  def camera_deltas(keys, opts \\ [])

  def camera_deltas(keys, opts) when is_list(keys) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      include_applied? = Keyword.get(opts, :include_applied?, false)

      keys
      |> Enum.reduce([], fn
        {volume_id, camera}, acc when is_binary(volume_id) and is_binary(camera) ->
          key = camera_delta_key(volume_id, camera)

          case :ets.lookup(table, key) do
            [{^key, delta, inserted_at_ms}] ->
              if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
                :ets.delete(table, key)
                increment_counter(:delta_expired)
                acc
              else
                public = public_delta(volume_id, camera, delta, include_applied?, opts)

                if public.entries == [] do
                  acc
                else
                  increment_counter(:delta_hit)
                  [public | acc]
                end
              end

            _miss ->
              increment_counter(:delta_miss)
              acc
          end

        _key, acc ->
          acc
      end)
      |> Enum.reverse()
    else
      []
    end
  end

  def camera_deltas(_keys, _opts), do: []

  def ack_camera_delta(volume_id, camera, generation, opts \\ [])

  def ack_camera_delta(volume_id, camera, generation, opts)
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
    if delta_cache_enabled?(opts) do
      increment_counter(:delta_ack)
      table = ensure_delta_table()
      key = camera_delta_key(volume_id, camera)

      case :ets.lookup(table, key) do
        [{^key, delta, inserted_at_ms}] ->
          maybe_ack_dirty_journal(public_delta(volume_id, camera, delta, true), opts)

          applied_generation = max(delta_applied_generation(delta), generation)
          entries = pending_entries_after_ack(delta_entries(delta), applied_generation)

          if map_size(entries) == 0 do
            :ets.delete(table, key)
          else
            :ets.insert(
              table,
              {key, %{delta | applied_generation: applied_generation, entries: entries},
               inserted_at_ms}
            )
          end

        _miss ->
          :ok
      end
    end

    :ok
  end

  def ack_camera_delta(_volume_id, _camera, _generation, _opts), do: :ok

  def restore_camera_delta(volume_id, camera, entries, opts \\ [])

  def restore_camera_delta(volume_id, camera, entries, opts)
      when is_binary(volume_id) and is_binary(camera) and is_list(entries) do
    if delta_cache_enabled?(opts) do
      restored_entries =
        entries
        |> Enum.flat_map(&normalize_restore_entry/1)
        |> Enum.sort_by(&Map.get(&1, :generation, 0))

      if restored_entries != [] do
        table = ensure_delta_table()
        key = camera_delta_key(volume_id, camera)
        now_ms = System.monotonic_time(:millisecond)
        ttl_ms = ttl_ms(opts)

        {existing, inserted_at_ms} =
          case :ets.lookup(table, key) do
            [{^key, delta, inserted_at_ms}] ->
              {delta, inserted_at_ms}

            _miss ->
              {%{generation: 0, applied_generation: 0, entries: %{}}, now_ms}
          end

        applied_generation = delta_applied_generation(existing)

        entries =
          Enum.reduce(restored_entries, delta_entries(existing), fn entry, acc ->
            generation = Map.get(entry, :generation, 0)

            cond do
              generation <= applied_generation ->
                acc

              true ->
                Map.update(acc, entry.hour_key, entry, fn existing_entry ->
                  if Map.get(existing_entry, :generation, 0) <= generation,
                    do: entry,
                    else: existing_entry
                end)
            end
          end)

        if map_size(entries) > 0 do
          generation =
            entries
            |> Map.values()
            |> Enum.reduce(delta_generation(existing), fn entry, acc ->
              max(acc, Map.get(entry, :generation, 0))
            end)

          :ets.insert(
            table,
            {key,
             %{generation: generation, applied_generation: applied_generation, entries: entries},
             inserted_at_ms}
          )

          prune_if_over_size(table, now_ms, ttl_ms, delta_max_size(opts))
        end
      end
    end

    :ok
  end

  def restore_camera_delta(_volume_id, _camera, _entries, _opts), do: :ok

  def camera_delta_stats(opts \\ []) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      table
      |> delta_rows()
      |> Enum.reduce(
        %{
          pending_cameras: 0,
          pending_entries: 0,
          pending_upserts: 0,
          pending_deletes: 0,
          oldest_pending_age_ms: 0
        },
        fn {key, delta, inserted_at_ms}, acc ->
          if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            :ets.delete(table, key)
            acc
          else
            entries =
              delta
              |> pending_delta_entries(false)
              |> maybe_filter_materializable_entries(opts)

            oldest_ms = oldest_entry_age_ms(entries, now_ms)

            %{
              pending_cameras: acc.pending_cameras + if(entries == [], do: 0, else: 1),
              pending_entries: acc.pending_entries + length(entries),
              pending_upserts: acc.pending_upserts + count_delta_state(entries, :present),
              pending_deletes: acc.pending_deletes + count_delta_state(entries, :deleted),
              oldest_pending_age_ms: max(acc.oldest_pending_age_ms, oldest_ms)
            }
          end
        end
      )
    else
      %{
        pending_cameras: 0,
        pending_entries: 0,
        pending_upserts: 0,
        pending_deletes: 0,
        oldest_pending_age_ms: 0
      }
    end
  end

  def clear do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    case :ets.whereis(@delta_table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    :persistent_term.put(@stats_key, new_counters())
  end

  def size do
    table_size(@table) + table_size(@delta_table)
  end

  def stats(opts \\ []) do
    if legacy_cache_allowed?(opts) do
      ttl = ttl_ms(opts)
      full_max_size = max_size(opts)
      delta_max_size = delta_max_size(opts)

      %{
        running: :ets.whereis(@table) != :undefined or :ets.whereis(@delta_table) != :undefined,
        full: %{
          entries: table_size(@table),
          memoryBytes: table_memory_bytes(@table),
          hits: counter_value(:full_hit),
          misses: counter_value(:full_miss),
          expired: counter_value(:full_expired),
          writes: counter_value(:full_write),
          updates: counter_value(:full_write),
          ttlMinMs: ttl,
          ttlMaxMs: ttl,
          maxEntries: full_max_size,
          runtime: %{
            storageHourIndexCacheTtlMs: ttl,
            storageHourIndexCacheMaxSize: full_max_size
          }
        },
        delta: %{
          entries: table_size(@delta_table),
          memoryBytes: table_memory_bytes(@delta_table),
          hits: counter_value(:delta_hit),
          misses: counter_value(:delta_miss),
          expired: counter_value(:delta_expired),
          writes: counter_value(:delta_write) + counter_value(:delta_delete),
          updates:
            counter_value(:delta_write) + counter_value(:delta_delete) + counter_value(:delta_ack),
          deletes: counter_value(:delta_delete),
          acks: counter_value(:delta_ack),
          skippedOldGeneration: counter_value(:delta_skip_old_generation),
          skippedCovered: counter_value(:delta_skip_covered),
          ttlMinMs: ttl,
          ttlMaxMs: ttl,
          maxEntries: delta_max_size,
          runtime: %{
            storageHourIndexCacheTtlMs: ttl,
            storageHourIndexCacheDeltaMaxSize: delta_max_size
          }
        }
      }
    else
      disabled_stats()
    end
  end

  defp get_or_load_cached(volume_id, hour_path, generation, loader, opts) do
    table = ensure_table()
    key = {volume_id, hour_path, generation}
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case :ets.lookup(table, key) do
      [{^key, index, inserted_at_ms}] ->
        if now_ms - inserted_at_ms <= ttl_ms do
          increment_counter(:full_hit)
          {:ok, index}
        else
          :ets.delete(table, key)
          increment_counter(:full_expired)
          load_and_cache(volume_id, hour_path, key, loader, now_ms, ttl_ms, opts)
        end

      _miss ->
        case latest_cached_for_generation_miss(
               table,
               volume_id,
               hour_path,
               generation,
               now_ms,
               ttl_ms,
               opts
             ) do
          {:ok, index} ->
            increment_counter(:full_hit)
            {:ok, index}

          {:expired, expired_generations} ->
            Enum.each(expired_generations, fn expired_generation ->
              :ets.delete(table, {volume_id, hour_path, expired_generation})
            end)

            increment_counter(:full_expired, length(expired_generations))
            increment_counter(:full_miss)
            load_and_cache(volume_id, hour_path, key, loader, now_ms, ttl_ms, opts)

          :missing ->
            increment_counter(:full_miss)
            load_and_cache(volume_id, hour_path, key, loader, now_ms, ttl_ms, opts)
        end
    end
  end

  defp latest_cached_for_generation_miss(
         table,
         volume_id,
         hour_path,
         generation,
         now_ms,
         ttl_ms,
         opts
       ) do
    if Keyword.get(opts, :prefer_latest_on_generation_miss?, false) do
      case latest_cached_hour_index(table, volume_id, hour_path, now_ms, ttl_ms) do
        {:ok, cached_generation, index} when cached_generation > generation ->
          {:ok, index}

        {:ok, _older_generation, _index} ->
          :missing

        other ->
          other
      end
    else
      :missing
    end
  end

  defp get_or_load_latest_cached(volume_id, hour_path, loader, opts) do
    table = ensure_table()
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case latest_cached_hour_index(table, volume_id, hour_path, now_ms, ttl_ms) do
      {:ok, _generation, index} ->
        increment_counter(:full_hit)
        {:ok, index}

      {:expired, expired_generations} ->
        Enum.each(expired_generations, fn generation ->
          :ets.delete(table, {volume_id, hour_path, generation})
        end)

        increment_counter(:full_expired, length(expired_generations))
        increment_counter(:full_miss)
        load_and_cache_latest(volume_id, hour_path, loader, now_ms, ttl_ms, opts)

      :missing ->
        increment_counter(:full_miss)
        load_and_cache_latest(volume_id, hour_path, loader, now_ms, ttl_ms, opts)
    end
  end

  defp latest_cached_hour_index(table, volume_id, hour_path, now_ms, ttl_ms) do
    entries = :ets.match_object(table, {{volume_id, hour_path, :_}, :_, :_})

    Enum.reduce(entries, :missing, fn
      {{^volume_id, ^hour_path, generation}, index, inserted_at_ms}, acc
      when is_integer(generation) and is_integer(inserted_at_ms) ->
        cond do
          now_ms - inserted_at_ms > ttl_ms ->
            add_expired_generation(acc, generation)

          match?({:ok, current_generation, _index} when current_generation >= generation, acc) ->
            acc

          true ->
            {:ok, generation, index}
        end

      _entry, acc ->
        acc
    end)
  end

  defp add_expired_generation({:expired, generations}, generation),
    do: {:expired, [generation | generations]}

  defp add_expired_generation(:missing, generation), do: {:expired, [generation]}

  defp add_expired_generation({:ok, _cached_generation, _index} = acc, _expired_generation),
    do: acc

  defp load_and_cache_latest(volume_id, hour_path, loader, now_ms, ttl_ms, opts) do
    case loader.() do
      {:ok, %{generation: generation} = index} = result when is_integer(generation) ->
        table = ensure_table()
        key = {volume_id, hour_path, generation}
        drop_old_generations(table, volume_id, hour_path)
        :ets.insert(table, {key, index, now_ms})
        increment_counter(:full_write)
        prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
        result

      other ->
        other
    end
  end

  defp load_and_cache(volume_id, hour_path, key, loader, now_ms, ttl_ms, opts) do
    case loader.() do
      {:ok, index} = result ->
        if valid_generation?(index) do
          table = ensure_table()
          drop_old_generations(table, volume_id, hour_path)
          :ets.insert(table, {key, index, now_ms})
          increment_counter(:full_write)
          prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
        end

        result

      other ->
        other
    end
  end

  defp cache_enabled?(nil, _opts), do: false

  defp cache_enabled?(_generation, opts) do
    legacy_cache_allowed?(opts) and Keyword.get(opts, :hour_index_cache, true) and
      max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp cache_latest_without_generation?(nil, opts) do
    Keyword.get(opts, :cache_latest_without_generation?, false) and cache_enabled?(0, opts)
  end

  defp cache_latest_without_generation?(_generation, _opts), do: false

  defp valid_generation?(%{generation: generation}) when is_integer(generation), do: true
  defp valid_generation?(_hour_index), do: false

  defp delta_cache_enabled?(opts) do
    legacy_cache_allowed?(opts) and Keyword.get(opts, :hour_index_cache, true) and
      delta_max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp legacy_cache_allowed?(opts) do
    Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_hour_index_cache?, false) == true
  end

  defp disabled_stats do
    %{
      running: false,
      status: "disabled",
      reason: "native_actual_index_only",
      full: disabled_bucket(),
      delta: disabled_bucket()
    }
  end

  defp disabled_bucket do
    %{
      entries: 0,
      memoryBytes: 0,
      hits: 0,
      misses: 0,
      expired: 0,
      writes: 0,
      updates: 0,
      deletes: 0,
      acks: 0,
      skippedOldGeneration: 0,
      skippedCovered: 0,
      ttlMinMs: 0,
      ttlMaxMs: 0,
      maxEntries: 0,
      runtime: %{}
    }
  end

  defp max_size(opts) do
    opts
    |> Keyword.get_lazy(:hour_index_cache_max_size, fn ->
      RuntimeEnv.app_env_int(:storage_hour_index_cache_max_size, @default_max_size, 0)
    end)
    |> normalize_max_size()
  end

  defp normalize_max_size(value) when is_integer(value), do: value
  defp normalize_max_size(_value), do: @default_max_size

  defp ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:hour_index_cache_ttl_ms, fn ->
      RuntimeEnv.app_env_int(:storage_hour_index_cache_ttl_ms, @default_ttl_ms, 0)
    end)
    |> normalize_ttl_ms()
  end

  defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_ttl_ms(_value), do: @default_ttl_ms

  defp delta_max_size(opts) do
    opts
    |> Keyword.get_lazy(:hour_index_cache_delta_max_size, fn ->
      RuntimeEnv.app_env_int(
        :storage_hour_index_cache_delta_max_size,
        max(max_size(opts), @default_delta_max_size)
      )
    end)
    |> normalize_max_size()
  end

  defp ensure_table do
    ensure_named_table(@table)
  end

  defp ensure_delta_table do
    ensure_named_table(@delta_table)
  end

  defp ensure_named_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        case Process.whereis(__MODULE__) do
          nil ->
            create_table(table_name)

          pid when pid == self() ->
            create_table(table_name)

          _pid ->
            GenServer.call(__MODULE__, {:ensure_table, table_name}, 5_000)
        end

      table ->
        table
    end
  end

  defp create_table(table_name) when table_name in @tables do
    case :ets.whereis(table_name) do
      :undefined -> new_table(table_name)
      table -> table
    end
  end

  defp create_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        raise ArgumentError, "unknown HourIndexCache table #{inspect(table_name)}"

      table ->
        table
    end
  end

  defp new_table(table_name) do
    try do
      :ets.new(table_name, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])
    rescue
      ArgumentError ->
        case :ets.whereis(table_name) do
          :undefined -> new_table(table_name)
          table -> table
        end
    end
  end

  defp drop_old_generations(table, volume_id, hour_path) do
    :ets.match_delete(table, {{volume_id, hour_path, :_}, :_, :_})
  end

  defp drop_cached_hour_indexes(volume_id, hour_path) do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> drop_old_generations(table, volume_id, hour_path)
    end
  end

  defp prune_if_over_size(table, now_ms, ttl_ms, max_size)
       when is_integer(max_size) and max_size > 0 do
    # Direct lookups already reject expired entries. Full-table pruning is kept
    # for size pressure only so archive writers do not scan ETS on every insert.
    if :ets.info(table, :size) > max_size do
      prune_expired(table, now_ms, ttl_ms)
      prune_to_max_size(table, max_size)
    end

    :ok
  end

  defp prune_if_over_size(_table, _now_ms, _ttl_ms, _max_size), do: :ok

  defp prune_expired(table, now_ms, ttl_ms) do
    table
    |> cached_keys_with_inserted_at()
    |> Enum.each(fn
      {key, inserted_at_ms} when now_ms - inserted_at_ms > ttl_ms ->
        :ets.delete(table, key)

      _entry ->
        :ok
    end)
  end

  defp prune_to_max_size(table, max_size) when is_integer(max_size) and max_size > 0 do
    current_size = :ets.info(table, :size)

    if current_size > max_size do
      table
      |> cached_keys_with_inserted_at()
      |> Enum.sort_by(fn {_key, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(current_size - max_size)
      |> Enum.each(fn {key, _inserted_at_ms} -> :ets.delete(table, key) end)
    end

    :ok
  end

  defp prune_to_max_size(_table, _max_size), do: :ok

  defp put_present_delta(volume_id, hour_path, hour_index, now_ms, ttl_ms, opts) do
    with camera when is_binary(camera) <-
           Map.get(hour_index, :camera) || Keyword.get(opts, :camera),
         hour_key when is_binary(hour_key) <-
           Map.get(hour_index, :hour_key) || Keyword.get(opts, :hour_key) do
      entry =
        %{
          state: :present,
          volume_id: volume_id,
          volume_root: volume_root(opts),
          skip_volume_index?: Keyword.get(opts, :skip_volume_index, false),
          camera: camera,
          hour_key: hour_key,
          hour_path: hour_path,
          writer_id: writer_id(opts),
          queued_ms: now_ms
        }
        |> maybe_put_delta_hour_index(hour_index)

      if put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts) == :ok do
        trace_delta_event(entry, :hour_index_delta_cached, %{state: :present})
      end
    else
      _missing_metadata -> :ok
    end
  end

  defp put_deleted_delta(volume_id, hour_path, now_ms, ttl_ms, opts) do
    with camera when is_binary(camera) <- Keyword.get(opts, :camera),
         hour_key when is_binary(hour_key) <- Keyword.get(opts, :hour_key) do
      entry = %{
        state: :deleted,
        volume_id: volume_id,
        volume_root: volume_root(opts),
        skip_volume_index?: Keyword.get(opts, :skip_volume_index, false),
        camera: camera,
        hour_key: hour_key,
        hour_path: hour_path,
        writer_id: writer_id(opts),
        queued_ms: now_ms
      }

      if put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts) == :ok do
        trace_delta_event(entry, :hour_index_delta_cached, %{state: :deleted})
      end
    else
      _missing_metadata -> :ok
    end
  end

  defp put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts) do
    table = ensure_delta_table()
    key = camera_delta_key(volume_id, camera)

    case delta_for_entry(table, key, hour_key, entry, now_ms, ttl_ms) do
      {:ok, delta} ->
        entry = Map.get(delta_entries(delta), hour_key)
        maybe_put_dirty_journal(entry, opts)

        delta =
          case maybe_enqueue_native_cidx_intent(entry, opts) do
            :ok -> mark_native_cidx_enqueued(delta, hour_key)
            _fallback -> delta
          end

        :ets.insert(table, {key, delta, now_ms})
        prune_if_over_size(table, now_ms, ttl_ms, delta_max_size(opts))

      {:skip, :old_generation} ->
        increment_counter(:delta_skip_old_generation)
        :skip

      {:skip, :covered} ->
        increment_counter(:delta_skip_covered)
        :skip
    end
  end

  defp maybe_enqueue_native_cidx_intent(entry, opts) when is_map(entry) do
    cond do
      Keyword.get(opts, :native_cidx_already_enqueued, false) ->
        :ok

      Keyword.get(opts, :native_cidx_materializer, native_cidx_materializer_enabled?()) ->
        CameraIndexCidx.enqueue_native_intent(entry)

      true ->
        :unavailable
    end
  end

  defp maybe_enqueue_native_cidx_intent(_entry, _opts), do: :unavailable

  defp native_cidx_materializer_enabled? do
    Application.get_env(:sesame_dvr, :native_cidx_materializer_enabled, false)
  end

  defp delta_for_entry(table, key, hour_key, entry, now_ms, ttl_ms) do
    delta =
      case :ets.lookup(table, key) do
        [{^key, existing, inserted_at_ms}] ->
          if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            %{
              generation: 1,
              applied_generation: 0,
              entries: %{hour_key => Map.put(entry, :generation, 1)}
            }
          else
            # Delta generation must grow only when the materializable hour state
            # changes; otherwise CameraIndexMaterializer burns a .cidx patch for
            # the same HourIndex generation or the same already-pending delete.
            case pending_entry_skip_reason(existing, hour_key, entry) do
              nil ->
                generation = delta_generation(existing) + 1
                entries = delta_entries(existing)
                entry = merge_delta_entry(existing, entries, hour_key, entry, generation)

                %{
                  existing
                  | generation: generation,
                    entries:
                      Map.put(
                        entries,
                        hour_key,
                        entry
                      )
                }

              reason ->
                {:skip, reason}
            end
          end

        _miss_or_expired ->
          %{
            generation: 1,
            applied_generation: 0,
            entries: %{hour_key => Map.put(entry, :generation, 1)}
          }
      end

    case delta do
      {:skip, _reason} = skip -> skip
      delta -> {:ok, delta}
    end
  end

  defp pending_entry_skip_reason(delta, hour_key, entry) do
    existing_entry =
      delta
      |> delta_entries()
      |> Map.get(hour_key)

    cond do
      duplicate_delete_entry?(existing_entry, entry) ->
        :covered

      older_hour_generation?(existing_entry, entry) ->
        :old_generation

      covered_hour_generation?(existing_entry, entry) ->
        :covered

      true ->
        nil
    end
  end

  defp duplicate_delete_entry?(%{state: :deleted} = existing_entry, %{state: :deleted} = entry) do
    same_delta_context?(existing_entry, entry)
  end

  defp duplicate_delete_entry?(_existing_entry, _entry), do: false

  defp covered_hour_generation?(existing_entry, entry) do
    same_delta_context?(existing_entry, entry) and
      Map.get(existing_entry, :hour_index) == Map.get(entry, :hour_index) and
      compare_hour_generation(existing_entry, entry, &==/2)
  end

  defp older_hour_generation?(existing_entry, entry) do
    same_delta_context?(existing_entry, entry) and
      compare_hour_generation(existing_entry, entry, &>/2)
  end

  defp compare_hour_generation(existing_entry, entry, comparator)
       when is_map(existing_entry) and is_map(entry) and is_function(comparator, 2) do
    existing_generation = get_in(existing_entry, [:hour_index, :generation])
    incoming_generation = get_in(entry, [:hour_index, :generation])

    is_integer(existing_generation) and is_integer(incoming_generation) and
      comparator.(existing_generation, incoming_generation)
  end

  defp compare_hour_generation(_existing_entry, _entry, _comparator), do: false

  defp same_delta_context?(existing_entry, entry) when is_map(existing_entry) and is_map(entry) do
    Enum.all?(
      [:volume_id, :volume_root, :skip_volume_index?, :camera, :hour_key, :hour_path],
      fn key ->
        Map.get(existing_entry, key) == Map.get(entry, key)
      end
    )
  end

  defp same_delta_context?(_existing_entry, _entry), do: false

  defp camera_delta_key(volume_id, camera), do: {:camera_delta, volume_id, camera}

  defp delta_key_tuple({:camera_delta, volume_id, camera}), do: {volume_id, camera}
  defp delta_key_tuple(_key), do: nil

  defp merge_delta_entry(delta, entries, hour_key, entry, generation) do
    existing_entry = Map.get(entries, hour_key, %{})
    applied_generation = delta_applied_generation(delta)

    queued_ms =
      if Map.get(existing_entry, :generation, 0) > applied_generation do
        Map.get(existing_entry, :queued_ms, Map.get(entry, :queued_ms))
      else
        Map.get(entry, :queued_ms)
      end

    entry
    |> Map.put(:generation, generation)
    |> Map.put(:queued_ms, queued_ms)
  end

  defp maybe_put_delta_hour_index(entry, hour_index) when is_map(hour_index) do
    case delta_hour_index(hour_index) do
      hour_index when is_map(hour_index) -> Map.put(entry, :hour_index, hour_index)
      nil -> entry
    end
  end

  defp maybe_put_delta_hour_index(entry, _hour_index), do: entry

  defp trace_delta_event(entry, stage, attrs) when is_map(entry) do
    TraceRegistry.event_for_object(
      %{
        volumeId: Map.get(entry, :volume_id),
        camera: Map.get(entry, :camera),
        hourKey: Map.get(entry, :hour_key),
        hourPath: Map.get(entry, :hour_path)
      },
      stage,
      attrs
    )
  end

  defp trace_delta_event(_entry, _stage, _attrs), do: :ok

  defp delta_hour_index(hour_index) when is_map(hour_index) do
    hour_index
    |> Map.drop([:segments])
    |> case do
      %{summary: summary} = compact when is_map(summary) -> compact
      _missing_summary -> nil
    end
  end

  defp delta_hour_index(_hour_index), do: nil

  defp camera_delta_sort_key(:oldest, key_tuple, entries, inserted_at_ms) do
    {oldest_entry_queued_ms(entries, inserted_at_ms), key_tuple}
  end

  defp camera_delta_sort_key(_order, key_tuple, _entries, _inserted_at_ms), do: key_tuple

  defp volume_root(opts) do
    case Keyword.get(opts, :io_volume) do
      %{root: root} when is_binary(root) -> root
      _other -> nil
    end
  end

  defp writer_id(opts) do
    Keyword.get_lazy(opts, :hour_index_writer_id, fn ->
      case Keyword.get(opts, :io_volume) do
        %{root: root} = volume when is_binary(root) ->
          volume
          |> Map.put_new(:id, "volume")
          |> IndexNaming.writer_id_for_volume()

        %{id: _id} = volume ->
          IndexNaming.writer_id_for_volume(volume)

        _other ->
          ""
      end
    end)
  end

  defp delta_rows(table) do
    :ets.tab2list(table)
  end

  defp public_delta(volume_id, camera, delta, include_applied?, opts \\ []) do
    entries =
      delta
      |> pending_delta_entries(include_applied?)
      |> maybe_filter_materializable_entries(opts)

    %{
      volume_id: volume_id,
      camera: camera,
      generation: public_delta_generation(delta, entries, opts),
      applied_generation: delta_applied_generation(delta),
      entries: entries
    }
  end

  defp public_delta_generation(delta, entries, opts) do
    if Keyword.get(opts, :materializable_only?, false) and entries != [] do
      Enum.reduce(entries, delta_applied_generation(delta), fn entry, acc ->
        max(acc, Map.get(entry, :generation, 0))
      end)
    else
      delta_generation(delta)
    end
  end

  defp empty_delta(volume_id, camera) do
    %{
      volume_id: volume_id,
      camera: camera,
      generation: 0,
      applied_generation: 0,
      entries: []
    }
  end

  defp delta_generation(delta) when is_map(delta), do: Map.get(delta, :generation, 0)
  defp delta_generation(_delta), do: 0

  defp delta_applied_generation(delta) when is_map(delta),
    do: Map.get(delta, :applied_generation, 0)

  defp delta_applied_generation(_delta), do: 0

  defp delta_entries(delta) when is_map(delta), do: Map.get(delta, :entries, %{})
  defp delta_entries(_delta), do: %{}

  defp pending_entries_after_ack(entries, applied_generation) when is_map(entries) do
    entries
    |> Enum.reject(fn {_hour_key, entry} ->
      Map.get(entry, :generation, 0) <= applied_generation
    end)
    |> Map.new()
  end

  defp pending_delta_entries(delta, true) do
    delta
    |> delta_entries()
    |> Map.values()
    |> Enum.sort_by(&{Map.get(&1, :camera), Map.get(&1, :hour_key), Map.get(&1, :hour_path)})
  end

  defp pending_delta_entries(delta, _include_applied?) do
    applied_generation = delta_applied_generation(delta)

    delta
    |> delta_entries()
    |> Map.values()
    |> Enum.filter(&(Map.get(&1, :generation, 0) > applied_generation))
    |> Enum.sort_by(&{Map.get(&1, :camera), Map.get(&1, :hour_key), Map.get(&1, :hour_path)})
  end

  defp maybe_filter_materializable_entries(entries, opts) when is_list(entries) do
    if Keyword.get(opts, :materializable_only?, false) do
      Enum.reject(entries, &Map.get(&1, :native_cidx_enqueued?, false))
    else
      entries
    end
  end

  defp mark_native_cidx_enqueued(delta, hour_key) when is_map(delta) and is_binary(hour_key) do
    update_in(delta, [:entries, hour_key], fn
      entry when is_map(entry) -> Map.put(entry, :native_cidx_enqueued?, true)
      other -> other
    end)
  end

  defp normalize_restore_entry(
         %{
           state: state,
           hour_key: hour_key,
           hour_path: hour_path,
           generation: generation
         } = entry
       )
       when state in [:present, :deleted] and is_binary(hour_key) and is_binary(hour_path) and
              is_integer(generation) do
    [entry]
  end

  defp normalize_restore_entry(_entry), do: []

  defp maybe_put_dirty_journal(entry, opts) when is_map(entry) do
    if Keyword.get(opts, :camera_index_dirty_journal, true) do
      CameraIndexDirtyJournal.put_entry(entry, opts)
    end

    :ok
  end

  defp maybe_put_dirty_journal(_entry, _opts), do: :ok

  defp maybe_ack_dirty_journal(delta, opts) when is_map(delta) do
    if Keyword.get(opts, :camera_index_dirty_journal, true) do
      CameraIndexDirtyJournal.ack_delta(delta, opts)
    end

    :ok
  end

  defp maybe_ack_dirty_journal(_delta, _opts), do: :ok

  defp delta_expired?(_now_ms, _inserted_at_ms, ttl_ms) when ttl_ms <= 0, do: true
  defp delta_expired?(now_ms, inserted_at_ms, ttl_ms), do: now_ms - inserted_at_ms > ttl_ms

  defp count_delta_state(entries, state) do
    Enum.count(entries, &(Map.get(&1, :state) == state))
  end

  defp empty_age_stats do
    %{count: 0, oldest_age_ms: 0, newest_age_ms: nil, age_ms_total: 0}
  end

  defp record_age(stats, age_ms) do
    %{
      stats
      | count: stats.count + 1,
        oldest_age_ms: max(stats.oldest_age_ms, age_ms),
        newest_age_ms: min(stats.newest_age_ms || age_ms, age_ms),
        age_ms_total: stats.age_ms_total + age_ms
    }
  end

  defp finalize_age_stats(%{count: 0}) do
    %{count: 0, oldest_age_ms: 0, newest_age_ms: 0, avg_age_ms: 0}
  end

  defp finalize_age_stats(stats) do
    %{
      count: stats.count,
      oldest_age_ms: stats.oldest_age_ms,
      newest_age_ms: stats.newest_age_ms || 0,
      avg_age_ms: div(stats.age_ms_total, max(stats.count, 1))
    }
  end

  defp oldest_entry_age_ms([], _now_ms), do: 0

  defp oldest_entry_age_ms(entries, now_ms) do
    entries
    |> Enum.map(&Map.get(&1, :queued_ms, now_ms))
    |> Enum.min(fn -> now_ms end)
    |> then(&(now_ms - &1))
    |> max(0)
  end

  defp oldest_entry_queued_ms(entries, fallback_ms) do
    entries
    |> Enum.map(&Map.get(&1, :queued_ms, fallback_ms))
    |> Enum.min(fn -> fallback_ms end)
  end

  defp table_size(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      table -> :ets.info(table, :size)
    end
  end

  defp table_memory_bytes(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      table -> (:ets.info(table, :memory) || 0) * :erlang.system_info(:wordsize)
    end
  end

  defp stats_counters do
    case :persistent_term.get(@stats_key, nil) do
      nil ->
        counters = new_counters()
        :persistent_term.put(@stats_key, counters)
        counters

      counters ->
        counters
    end
  end

  defp new_counters do
    :counters.new(@stats_counter_count, [:write_concurrency])
  end

  defp increment_counter(key, amount \\ 1)
  defp increment_counter(_key, amount) when not is_integer(amount) or amount <= 0, do: :ok

  defp increment_counter(key, amount) do
    :counters.add(stats_counters(), counter_index(key), amount)
  end

  defp counter_value(key) do
    :counters.get(stats_counters(), counter_index(key))
  end

  for {key, index} <- @stats_counters do
    defp counter_index(unquote(key)), do: unquote(index)
  end

  defp cached_keys_with_inserted_at(table) do
    # Avoid :ets.tab2list/1 here: hour index values can be large, and copying them
    # on every insert made catalog lookups allocate gigabytes under many cameras.
    :ets.select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end
end
