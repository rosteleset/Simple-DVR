defmodule SesameDvr.Storage.HourIndexCache do
  @moduledoc false

  @table :sesame_dvr_storage_hour_index_cache
  @default_max_size 128
  @default_ttl_ms 60_000

  def get_or_load(volume_id, hour_path, generation, loader, opts \\ [])
      when is_binary(volume_id) and is_binary(hour_path) and is_function(loader, 0) do
    if cache_enabled?(generation, opts) do
      get_or_load_cached(volume_id, hour_path, generation, loader, opts)
    else
      loader.()
    end
  end

  def put_latest(volume_id, hour_path, hour_index, opts \\ [])

  def put_latest(volume_id, hour_path, hour_index, opts)
      when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) do
    if latest_cache_enabled?(opts) do
      table = ensure_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      maybe_insert_latest(table, volume_id, hour_path, hour_index, now_ms)
      prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
    end

    :ok
  end

  def put_latest(_volume_id, _hour_path, _hour_index, _opts), do: :ok

  def mark_latest_deleted(volume_id, hour_path, opts \\ [])

  def mark_latest_deleted(volume_id, hour_path, opts)
      when is_binary(volume_id) and is_binary(hour_path) do
    if latest_cache_enabled?(opts) do
      table = ensure_table()
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      drop_old_generations(table, volume_id, hour_path)
      :ets.insert(table, {latest_key(volume_id, hour_path), :deleted, now_ms})
      prune_if_over_size(table, now_ms, ttl_ms, max_size(opts))
    end

    :ok
  end

  def mark_latest_deleted(_volume_id, _hour_path, _opts), do: :ok

  def latest_state(volume_id, hour_path, opts \\ [])

  def latest_state(volume_id, hour_path, opts)
      when is_binary(volume_id) and is_binary(hour_path) do
    if latest_cache_enabled?(opts) do
      table = ensure_table()
      now_ms = System.monotonic_time(:millisecond)
      key = latest_key(volume_id, hour_path)
      ttl_ms = ttl_ms(opts)

      case :ets.lookup(table, key) do
        [{^key, {:present, hour_index}, inserted_at_ms}]
        when now_ms - inserted_at_ms <= ttl_ms ->
          {:present, hour_index}

        [{^key, :deleted, inserted_at_ms}] when now_ms - inserted_at_ms <= ttl_ms ->
          :deleted

        _miss_or_expired ->
          :ets.delete(table, key)
          :miss
      end
    else
      :miss
    end
  end

  def latest_state(_volume_id, _hour_path, _opts), do: :miss

  def clear do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  def size do
    case :ets.whereis(@table) do
      :undefined -> 0
      table -> :ets.info(table, :size)
    end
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

  defp latest_cache_enabled?(opts) do
    Keyword.get(opts, :hour_index_cache, true) and max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp latest_key(volume_id, hour_path), do: {:latest, volume_id, hour_path}

  defp maybe_insert_latest(table, volume_id, hour_path, hour_index, now_ms) do
    key = latest_key(volume_id, hour_path)

    if latest_newer?(table, key, hour_index) do
      :ok
    else
      :ets.insert(table, {key, {:present, hour_index}, now_ms})
    end
  end

  defp latest_newer?(table, key, hour_index) do
    case :ets.lookup(table, key) do
      [{^key, {:present, existing}, _inserted_at_ms}] ->
        newer_generation?(existing, hour_index)

      _miss_or_deleted ->
        false
    end
  end

  defp newer_generation?(existing, incoming) when is_map(existing) and is_map(incoming) do
    existing_generation = Map.get(existing, :generation)
    incoming_generation = Map.get(incoming, :generation)

    is_integer(existing_generation) and
      (not is_integer(incoming_generation) or existing_generation > incoming_generation)
  end

  defp max_size(opts) do
    opts
    |> Keyword.get_lazy(:hour_index_cache_max_size, fn ->
      Application.get_env(:sesame_dvr, :storage_hour_index_cache_max_size, @default_max_size)
    end)
    |> normalize_max_size()
  end

  defp normalize_max_size(value) when is_integer(value), do: value
  defp normalize_max_size(_value), do: @default_max_size

  defp ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:hour_index_cache_ttl_ms, fn ->
      Application.get_env(:sesame_dvr, :storage_hour_index_cache_ttl_ms, @default_ttl_ms)
    end)
    |> normalize_ttl_ms()
  end

  defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_ttl_ms(_value), do: @default_ttl_ms

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @table
        end

      table ->
        table
    end
  end

  defp drop_old_generations(table, volume_id, hour_path) do
    :ets.match_delete(table, {{volume_id, hour_path, :_}, :_, :_})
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

  defp cached_keys_with_inserted_at(table) do
    # Avoid :ets.tab2list/1 here: hour index values can be large, and copying them
    # on every insert made catalog lookups allocate gigabytes under many cameras.
    :ets.select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end
end
