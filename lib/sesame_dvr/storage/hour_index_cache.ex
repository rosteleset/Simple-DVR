defmodule SesameDvr.Storage.HourIndexCache do
  @moduledoc false

  use GenServer

  alias SesameDvr.RuntimeEnv

  @table :sesame_dvr_storage_hour_index_cache
  @delta_table :sesame_dvr_storage_hour_index_cache_camera_delta
  @volume_delta_table :sesame_dvr_storage_hour_index_cache_volume_delta
  @tables [@table, @delta_table, @volume_delta_table]
  @default_max_size 4_096
  @default_delta_max_size 65_536
  @default_ttl_ms 3_600_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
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
    if cache_enabled?(generation, opts) do
      get_or_load_cached(volume_id, hour_path, generation, loader, opts)
    else
      loader.()
    end
  end

  def put_loaded(volume_id, hour_path, generation, hour_index, opts \\ [])

  def put_loaded(volume_id, hour_path, generation, hour_index, opts)
      when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
    if cache_enabled?(generation, opts) do
      table = ensure_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      drop_old_generations(table, volume_id, hour_path)
      :ets.insert(table, {{volume_id, hour_path, generation}, hour_index, now_ms})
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
    if delta_cache_enabled?(opts) do
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      put_present_delta(volume_id, hour_path, hour_index, now_ms, ttl_ms, opts)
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
          entries = pending_delta_entries(delta, include_applied?)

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
                entries = pending_delta_entries(delta, include_applied?)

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
            empty_delta(volume_id, camera)
          else
            public_delta(volume_id, camera, delta, include_applied?)
          end

        _miss ->
          empty_delta(volume_id, camera)
      end
    else
      empty_delta(volume_id, camera)
    end
  end

  def camera_delta(_volume_id, _camera, _opts), do: empty_delta(nil, nil)

  def ack_camera_delta(volume_id, camera, generation, opts \\ [])

  def ack_camera_delta(volume_id, camera, generation, opts)
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
    if delta_cache_enabled?(opts) do
      table = ensure_delta_table()
      key = camera_delta_key(volume_id, camera)

      case :ets.lookup(table, key) do
        [{^key, delta, inserted_at_ms}] ->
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

  def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ [])

  def mark_volume_index_pending(volume_id, camera, volume_root, opts)
      when is_binary(volume_id) and is_binary(camera) do
    if delta_cache_enabled?(opts) do
      table = ensure_volume_delta_table()
      key = volume_delta_key(volume_id, camera)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      delta =
        case :ets.lookup(table, key) do
          [{^key, existing, inserted_at_ms}] ->
            if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
              new_volume_delta(
                volume_id,
                camera,
                volume_root,
                1,
                now_ms,
                volume_delta_summary(opts)
              )
            else
              generation = Map.get(existing, :generation, 0) + 1
              queued_ms = Map.get(existing, :queued_ms, now_ms)

              new_volume_delta(
                volume_id,
                camera,
                volume_root,
                generation,
                queued_ms,
                volume_delta_summary(opts, existing)
              )
            end

          _miss_or_expired ->
            new_volume_delta(
              volume_id,
              camera,
              volume_root,
              1,
              now_ms,
              volume_delta_summary(opts)
            )
        end

      :ets.insert(table, {key, delta, now_ms})
      prune_if_over_size(table, now_ms, ttl_ms, delta_max_size(opts))
    end

    :ok
  end

  def mark_volume_index_pending(_volume_id, _camera, _volume_root, _opts), do: :ok

  def volume_delta_keys(opts \\ []) do
    if delta_cache_enabled?(opts) do
      table = ensure_volume_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      order = Keyword.get(opts, :order, :key)

      table
      |> volume_delta_rows()
      |> Enum.flat_map(fn {key, delta, inserted_at_ms} ->
        if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
          :ets.delete(table, key)
          []
        else
          case public_volume_delta(delta) do
            nil -> []
            public -> [{volume_delta_sort_key(order, public, inserted_at_ms), public}]
          end
        end
      end)
      |> Enum.sort_by(fn {sort_key, public} -> {sort_key, public} end)
      |> Enum.map(fn {_sort_key, public} -> public end)
    else
      []
    end
  end

  def ack_volume_index_delta(volume_id, camera, generation, opts \\ [])

  def ack_volume_index_delta(volume_id, camera, generation, opts)
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
    if delta_cache_enabled?(opts) do
      table = ensure_volume_delta_table()
      key = volume_delta_key(volume_id, camera)

      case :ets.lookup(table, key) do
        [{^key, delta, _inserted_at_ms}] ->
          if Map.get(delta, :generation, 0) <= generation do
            :ets.delete(table, key)
          end

        _miss ->
          :ok
      end
    end

    :ok
  end

  def ack_volume_index_delta(_volume_id, _camera, _generation, _opts), do: :ok

  def volume_delta_stats(opts \\ []) do
    if delta_cache_enabled?(opts) do
      table = ensure_volume_delta_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      table
      |> volume_delta_rows()
      |> Enum.reduce(
        %{
          pending_cameras: 0,
          pending_volumes: MapSet.new(),
          oldest_pending_age_ms: 0
        },
        fn {key, delta, inserted_at_ms}, acc ->
          if delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            :ets.delete(table, key)
            acc
          else
            volumes =
              case Map.get(delta, :volume_id) do
                volume_id when is_binary(volume_id) -> MapSet.put(acc.pending_volumes, volume_id)
                _other -> acc.pending_volumes
              end

            queued_ms = Map.get(delta, :queued_ms, inserted_at_ms)

            %{
              pending_cameras: acc.pending_cameras + 1,
              pending_volumes: volumes,
              oldest_pending_age_ms: max(acc.oldest_pending_age_ms, now_ms - queued_ms)
            }
          end
        end
      )
      |> finalize_volume_delta_stats()
    else
      %{
        pending_cameras: 0,
        pending_volumes: 0,
        oldest_pending_age_ms: 0
      }
    end
  end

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
            entries = pending_delta_entries(delta, false)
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

    case :ets.whereis(@volume_delta_table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  def size do
    table_size(@table) + table_size(@delta_table) + table_size(@volume_delta_table)
  end

  defp get_or_load_cached(volume_id, hour_path, generation, loader, opts) do
    table = ensure_table()
    key = {volume_id, hour_path, generation}
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case :ets.lookup(table, key) do
      [{^key, index, inserted_at_ms}] when now_ms - inserted_at_ms <= ttl_ms ->
        {:ok, index}

      _miss_or_expired ->
        :ets.delete(table, key)

        case loader.() do
          {:ok, index} = result ->
            table = ensure_table()
            drop_old_generations(table, volume_id, hour_path)
            :ets.insert(table, {key, index, now_ms})
            prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
            result

          other ->
            other
        end
    end
  end

  defp cache_enabled?(nil, _opts), do: false

  defp cache_enabled?(_generation, opts) do
    Keyword.get(opts, :hour_index_cache, true) and max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp delta_cache_enabled?(opts) do
    Keyword.get(opts, :hour_index_cache, true) and delta_max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp newer_generation?(existing, incoming) when is_map(existing) and is_map(incoming) do
    existing_generation = Map.get(existing, :generation)
    incoming_generation = Map.get(incoming, :generation)

    is_integer(existing_generation) and
      (not is_integer(incoming_generation) or existing_generation > incoming_generation)
  end

  defp newer_generation?(_existing, _incoming), do: false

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

  defp ensure_volume_delta_table do
    ensure_named_table(@volume_delta_table)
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
          queued_ms: now_ms
        }
        |> maybe_put_delta_hour_index(hour_index)

      put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts)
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
        queued_ms: now_ms
      }

      put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts)
    else
      _missing_metadata -> :ok
    end
  end

  defp put_delta_entry(volume_id, camera, hour_key, entry, now_ms, ttl_ms, opts) do
    table = ensure_delta_table()
    key = camera_delta_key(volume_id, camera)

    case delta_for_entry(table, key, hour_key, entry, now_ms, ttl_ms) do
      {:ok, delta} ->
        :ets.insert(table, {key, delta, now_ms})
        prune_if_over_size(table, now_ms, ttl_ms, delta_max_size(opts))

      :skip ->
        :ok
    end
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
            if newer_pending_entry?(existing, hour_key, entry) do
              :skip
            else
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
      :skip -> :skip
      delta -> {:ok, delta}
    end
  end

  defp newer_pending_entry?(delta, hour_key, entry) do
    existing_entry =
      delta
      |> delta_entries()
      |> Map.get(hour_key)

    newer_generation?(Map.get(existing_entry || %{}, :hour_index), Map.get(entry, :hour_index))
  end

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

  defp volume_delta_key(volume_id, camera), do: {:volume_delta, volume_id, camera}

  defp volume_delta_sort_key(
         :oldest,
         {_volume_id, _root, _camera, _generation, queued_ms, _camera_summary},
         inserted_at_ms
       ),
       do: volume_delta_queued_ms(queued_ms, inserted_at_ms)

  defp volume_delta_sort_key(_order, public, _inserted_at_ms), do: public

  defp volume_delta_queued_ms(queued_ms, _inserted_at_ms) when is_integer(queued_ms),
    do: queued_ms

  defp volume_delta_queued_ms(_queued_ms, inserted_at_ms), do: inserted_at_ms

  defp new_volume_delta(volume_id, camera, volume_root, generation, queued_ms, camera_summary) do
    delta = %{
      volume_id: volume_id,
      volume_root: volume_root,
      camera: camera,
      generation: generation,
      queued_ms: queued_ms
    }

    case camera_summary do
      summary when is_map(summary) -> Map.put(delta, :camera_summary, summary)
      _missing -> delta
    end
  end

  defp public_volume_delta(
         %{
           volume_id: volume_id,
           volume_root: volume_root,
           camera: camera,
           generation: generation,
           queued_ms: queued_ms
         } = delta
       )
       when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
    {volume_id, volume_root, camera, generation, queued_ms, Map.get(delta, :camera_summary)}
  end

  defp public_volume_delta(_delta), do: nil

  defp volume_delta_summary(opts, existing \\ nil) do
    case Keyword.get(opts, :camera_summary) do
      summary when is_map(summary) -> summary
      _missing -> if(is_map(existing), do: Map.get(existing, :camera_summary), else: nil)
    end
  end

  defp volume_root(opts) do
    case Keyword.get(opts, :io_volume) do
      %{root: root} when is_binary(root) -> root
      _other -> nil
    end
  end

  defp delta_rows(table) do
    :ets.tab2list(table)
  end

  defp volume_delta_rows(table) do
    :ets.tab2list(table)
  end

  defp finalize_volume_delta_stats(%{pending_volumes: pending_volumes} = stats) do
    %{stats | pending_volumes: MapSet.size(pending_volumes)}
  end

  defp public_delta(volume_id, camera, delta, include_applied?) do
    %{
      volume_id: volume_id,
      camera: camera,
      generation: delta_generation(delta),
      applied_generation: delta_applied_generation(delta),
      entries: pending_delta_entries(delta, include_applied?)
    }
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

  defp cached_keys_with_inserted_at(table) do
    # Avoid :ets.tab2list/1 here: hour index values can be large, and copying them
    # on every insert made catalog lookups allocate gigabytes under many cameras.
    :ets.select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end
end
