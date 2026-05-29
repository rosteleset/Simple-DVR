defmodule SesameDvr.Storage.PreviewIndexCache do
  @moduledoc false

  @table :sesame_dvr_storage_preview_index_cache
  @default_max_size 2048
  @default_ttl_ms 60_000

  def get_or_load(index_path, loader, opts \\ [])
      when is_binary(index_path) and is_function(loader, 0) do
    if cache_enabled?(opts) do
      get_or_load_cached(index_path, loader, opts)
    else
      loader.()
    end
  end

  def clear do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  def invalidate(index_path) when is_binary(index_path) do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> drop_old_fingerprints(table, index_path)
    end
  end

  def size do
    case :ets.whereis(@table) do
      :undefined -> 0
      table -> :ets.info(table, :size)
    end
  end

  defp get_or_load_cached(index_path, loader, opts) do
    with {:ok, fingerprint} <- index_fingerprint(index_path) do
      table = ensure_table()
      key = {index_path, fingerprint}
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      case :ets.lookup(table, key) do
        [{^key, result, inserted_at_ms}] when now_ms - inserted_at_ms <= ttl_ms ->
          result

        _miss_or_expired ->
          :ets.delete(table, key)

          case loader.() do
            {:ok, _index} = result ->
              drop_old_fingerprints(table, index_path)
              :ets.insert(table, {key, result, now_ms})
              prune_expired(table, now_ms, ttl_ms)
              prune_to_max_size(table, max_size(opts))
              result

            other ->
              other
          end
      end
    else
      _other -> loader.()
    end
  end

  defp index_fingerprint(index_path) do
    case File.stat(index_path) do
      {:ok, stat} -> {:ok, {stat.size, stat.mtime}}
      {:error, _reason} = error -> error
    end
  end

  defp cache_enabled?(opts) do
    Keyword.get(opts, :preview_index_cache, true) and max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp max_size(opts) do
    opts
    |> Keyword.get_lazy(:preview_index_cache_max_size, fn ->
      Application.get_env(:sesame_dvr, :storage_preview_index_cache_max_size, @default_max_size)
    end)
    |> normalize_max_size()
  end

  defp normalize_max_size(value) when is_integer(value), do: value
  defp normalize_max_size(_value), do: @default_max_size

  defp ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:preview_index_cache_ttl_ms, fn ->
      Application.get_env(:sesame_dvr, :storage_preview_index_cache_ttl_ms, @default_ttl_ms)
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

  defp drop_old_fingerprints(table, index_path) do
    :ets.match_delete(table, {{index_path, :_}, :_, :_})
  end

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
    :ets.select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end
end
