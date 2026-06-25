defmodule SesameDvr.Storage.PreviewIndexCache do
  @moduledoc false

  use GenServer

  @table :sesame_dvr_storage_preview_index_cache
  @path_table :sesame_dvr_storage_preview_index_path_cache
  @default_max_size 32_000
  @default_ttl_ms 60 * 60 * 1_000
  @default_error_max_size 8_000
  @default_error_ttl_ms 5 * 60 * 1_000

  def start_link(opts) do
    case GenServer.start_link(__MODULE__, opts, name: __MODULE__) do
      {:error, {:already_started, pid}} -> {:ok, pid}
      other -> other
    end
  end

  @impl true
  def init(_opts) do
    ensure_tables_created()
    {:ok, %{}}
  end

  @impl true
  def handle_call(:ensure_tables, _from, state) do
    ensure_tables_created()
    {:reply, :ok, state}
  end

  def get_or_load(index_path, loader, opts \\ [])
      when is_binary(index_path) and is_function(loader, 0) do
    if cache_enabled?(opts) do
      get_or_load_cached(index_path, loader, opts)
    else
      loader.()
    end
  end

  def get_or_list_paths(cache_key, dir_path, loader, opts \\ [])
      when is_atom(cache_key) and is_binary(dir_path) and is_function(loader, 0) do
    if cache_enabled?(opts) do
      get_or_list_paths_cached(cache_key, dir_path, loader, opts)
    else
      loader.()
    end
  end

  def put_loaded(index_path, result, opts \\ [])

  def put_loaded(index_path, {:ok, _index} = result, opts) when is_binary(index_path) do
    if cache_enabled?(opts) do
      table = ensure_table(@table)
      now_ms = System.monotonic_time(:millisecond)

      ets_insert(table, {index_path, result, now_ms})
      prune_index_expired(table, now_ms, opts)
      prune_error_entries_to_max_size(table, error_max_size(opts))
      prune_to_max_size(table, max_size(opts))
    end

    :ok
  end

  def put_loaded(index_path, _result, _opts) when is_binary(index_path), do: :ok

  def remember_listed_path(cache_key, dir_path, index_path, opts \\ [])
      when is_atom(cache_key) and is_binary(dir_path) and is_binary(index_path) do
    if cache_enabled?(opts) do
      table = ensure_table(@path_table)
      key = {cache_key, dir_path}
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      paths =
        case ets_lookup(table, key) do
          [{^key, cached_paths, inserted_at_ms}] when now_ms - inserted_at_ms <= ttl_ms ->
            cached_paths

          _miss_or_expired ->
            []
        end

      paths =
        paths
        |> List.wrap()
        |> Kernel.++([index_path])
        |> Enum.uniq()

      ets_insert(table, {key, paths, now_ms})
      prune_expired(table, now_ms, ttl_ms)
      prune_to_max_size(table, max_size(opts))
    end

    :ok
  end

  def clear do
    clear_table(@table)
    clear_table(@path_table)
  end

  def invalidate(index_path) when is_binary(index_path) do
    case :ets.whereis(@table) do
      :undefined -> :ok
      _table -> ets_delete(@table, index_path)
    end
  end

  def invalidate_dir(dir_path) when is_binary(dir_path) do
    case :ets.whereis(@path_table) do
      :undefined -> :ok
      _table -> ets_match_delete(@path_table, {{:_, dir_path}, :_, :_})
    end
  end

  def size do
    table_size(@table) + table_size(@path_table)
  end

  def stats(opts \\ []) do
    ttl = ttl_ms(opts)
    max_entries = max_size(opts)
    index = index_table_stats()
    paths = path_table_stats()

    %{
      running: :ets.whereis(@table) != :undefined or :ets.whereis(@path_table) != :undefined,
      entries: index.entries + paths.entries,
      memoryBytes: index.memoryBytes + paths.memoryBytes,
      indexEntries: index.entries,
      pathEntries: paths.entries,
      okEntries: index.okEntries,
      errorEntries: index.errorEntries,
      pidxEntries: index.pidxEntries,
      pidxOkEntries: index.pidxOkEntries,
      pidxErrorEntries: index.pidxErrorEntries,
      legacyEntries: index.legacyEntries,
      legacyOkEntries: index.legacyOkEntries,
      legacyErrorEntries: index.legacyErrorEntries,
      otherEntries: index.otherEntries,
      ttlMinMs: ttl,
      ttlMaxMs: ttl,
      maxEntries: max_entries,
      errorTtlMs: error_ttl_ms(opts),
      errorMaxEntries: error_max_size(opts),
      runtime: %{
        storagePreviewIndexCacheTtlMs: ttl,
        storagePreviewIndexCacheMaxSize: max_entries,
        storagePreviewIndexCacheErrorTtlMs: error_ttl_ms(opts),
        storagePreviewIndexCacheErrorMaxSize: error_max_size(opts)
      },
      index: Map.merge(index, cache_limits(ttl, max_entries, opts)),
      paths: Map.merge(paths, cache_limits(ttl, max_entries))
    }
  end

  defp get_or_load_cached(index_path, loader, opts) do
    table = ensure_table(@table)
    now_ms = System.monotonic_time(:millisecond)

    case ets_lookup(table, index_path) do
      [{^index_path, result, inserted_at_ms}] ->
        if now_ms - inserted_at_ms <= entry_ttl_ms(result, opts) do
          result
        else
          ets_delete(table, index_path)
          load_preview_index_entry(table, index_path, loader, opts, now_ms)
        end

      _miss_or_expired ->
        ets_delete(table, index_path)
        load_preview_index_entry(table, index_path, loader, opts, now_ms)
    end
  end

  defp load_preview_index_entry(table, index_path, loader, opts, now_ms) do
    case loader.() do
      {:ok, _index} = result ->
        put_index_cache_entry(table, index_path, result, opts, now_ms)
        result

      :error = result ->
        if Keyword.get(opts, :preview_index_cache_errors, false) do
          put_index_cache_entry(table, index_path, result, opts, now_ms)
        end

        result

      other ->
        other
    end
  end

  defp put_index_cache_entry(table, index_path, result, opts, now_ms) do
    ets_insert(table, {index_path, result, now_ms})
    prune_index_expired(table, now_ms, opts)

    if preview_index_result_status(result) == :error do
      prune_error_entries_to_max_size(table, error_max_size(opts))
    end

    prune_to_max_size(table, max_size(opts))
  end

  defp get_or_list_paths_cached(cache_key, dir_path, loader, opts) do
    table = ensure_table(@path_table)
    key = {cache_key, dir_path}
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case ets_lookup(table, key) do
      [{^key, paths, inserted_at_ms}] when now_ms - inserted_at_ms <= ttl_ms ->
        paths

      _miss_or_expired ->
        ets_delete(table, key)
        paths = loader.()
        ets_insert(table, {key, paths, now_ms})
        prune_expired(table, now_ms, ttl_ms)
        prune_to_max_size(table, max_size(opts))
        paths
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

  defp error_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:preview_index_cache_error_ttl_ms, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_preview_index_cache_error_ttl_ms,
        @default_error_ttl_ms
      )
    end)
    |> normalize_ttl_ms()
  end

  defp error_max_size(opts) do
    opts
    |> Keyword.get_lazy(:preview_index_cache_error_max_size, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_preview_index_cache_error_max_size,
        @default_error_max_size
      )
    end)
    |> normalize_max_size()
  end

  defp entry_ttl_ms(:error, opts), do: error_ttl_ms(opts)
  defp entry_ttl_ms(_result, opts), do: ttl_ms(opts)

  defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_ttl_ms(_value), do: @default_ttl_ms

  defp clear_table(table_name) do
    table_name
    |> ensure_table()
    |> ets_delete_all_objects()
  end

  defp table_size(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      _table -> ets_info(table_name, :size)
    end
  end

  defp table_memory_bytes(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> 0
      _table -> ets_memory_bytes(table_name)
    end
  end

  defp index_table_stats do
    table = ensure_table(@table)

    table
    |> ets_select([{{:"$1", :"$2", :_}, [], [{{:"$1", :"$2"}}]}])
    |> Enum.reduce(
      %{
        entries: table_size(@table),
        memoryBytes: table_memory_bytes(@table),
        okEntries: 0,
        errorEntries: 0,
        pidxEntries: 0,
        pidxOkEntries: 0,
        pidxErrorEntries: 0,
        legacyEntries: 0,
        legacyOkEntries: 0,
        legacyErrorEntries: 0,
        otherEntries: 0
      },
      fn {path, result}, acc -> count_index_entry(acc, path, result) end
    )
  end

  defp path_table_stats do
    %{
      entries: table_size(@path_table),
      memoryBytes: table_memory_bytes(@path_table)
    }
  end

  defp count_index_entry(acc, path, result) do
    kind = preview_index_path_kind(path)
    status = preview_index_result_status(result)

    acc
    |> Map.update!(:okEntries, &(&1 + if(status == :ok, do: 1, else: 0)))
    |> Map.update!(:errorEntries, &(&1 + if(status == :error, do: 1, else: 0)))
    |> count_index_entry_kind(kind, status)
  end

  defp count_index_entry_kind(acc, :pidx, :ok),
    do:
      acc
      |> Map.update!(:pidxEntries, &(&1 + 1))
      |> Map.update!(:pidxOkEntries, &(&1 + 1))

  defp count_index_entry_kind(acc, :pidx, :error),
    do:
      acc
      |> Map.update!(:pidxEntries, &(&1 + 1))
      |> Map.update!(:pidxErrorEntries, &(&1 + 1))

  defp count_index_entry_kind(acc, :legacy, :ok),
    do:
      acc
      |> Map.update!(:legacyEntries, &(&1 + 1))
      |> Map.update!(:legacyOkEntries, &(&1 + 1))

  defp count_index_entry_kind(acc, :legacy, :error),
    do:
      acc
      |> Map.update!(:legacyEntries, &(&1 + 1))
      |> Map.update!(:legacyErrorEntries, &(&1 + 1))

  defp count_index_entry_kind(acc, _kind, _status),
    do: Map.update!(acc, :otherEntries, &(&1 + 1))

  defp preview_index_path_kind(path) when is_binary(path) do
    cond do
      String.ends_with?(path, ".pidx") -> :pidx
      String.ends_with?(path, ".term") -> :legacy
      true -> :other
    end
  end

  defp preview_index_path_kind(_path), do: :other

  defp preview_index_result_status({:ok, _index}), do: :ok
  defp preview_index_result_status(:error), do: :error
  defp preview_index_result_status(_other), do: :other

  defp cache_limits(ttl, max_entries) do
    %{
      ttlMinMs: ttl,
      ttlMaxMs: ttl,
      maxEntries: max_entries,
      runtime: %{
        storagePreviewIndexCacheTtlMs: ttl,
        storagePreviewIndexCacheMaxSize: max_entries
      }
    }
  end

  defp cache_limits(ttl, max_entries, opts) do
    ttl
    |> cache_limits(max_entries)
    |> Map.merge(%{
      errorTtlMs: error_ttl_ms(opts),
      errorMaxEntries: error_max_size(opts)
    })
  end

  defp ensure_table(table_name) do
    if :ets.whereis(table_name) == :undefined do
      ensure_owner_tables()
    end

    table_name
  end

  defp ensure_owner_tables do
    case Process.whereis(__MODULE__) do
      nil ->
        case GenServer.start(__MODULE__, [], name: __MODULE__) do
          {:ok, _pid} -> :ok
          {:error, {:already_started, _pid}} -> :ok
        end

      pid when pid == self() ->
        ensure_tables_created()

      _pid ->
        GenServer.call(__MODULE__, :ensure_tables)
    end
  end

  defp ensure_tables_created do
    create_table(@table)
    create_table(@path_table)
  end

  defp create_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        try do
          :ets.new(table_name, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])

          :ok
        rescue
          ArgumentError -> :ok
        end

      _table ->
        :ok
    end
  end

  defp prune_expired(table, now_ms, ttl_ms) do
    table
    |> cached_keys_with_inserted_at()
    |> Enum.each(fn
      {key, inserted_at_ms} when now_ms - inserted_at_ms > ttl_ms ->
        ets_delete(table, key)

      _entry ->
        :ok
    end)
  end

  defp prune_index_expired(table, now_ms, opts) do
    table
    |> cached_index_entries()
    |> Enum.each(fn {key, result, inserted_at_ms} ->
      if now_ms - inserted_at_ms > entry_ttl_ms(result, opts) do
        ets_delete(table, key)
      end
    end)
  end

  defp prune_error_entries_to_max_size(_table, max_size)
       when not is_integer(max_size) or max_size <= 0,
       do: :ok

  defp prune_error_entries_to_max_size(table, max_size) do
    error_entries =
      table
      |> cached_index_entries()
      |> Enum.filter(fn {_key, result, _inserted_at_ms} ->
        preview_index_result_status(result) == :error
      end)

    oversize = length(error_entries) - max_size

    if oversize > 0 do
      error_entries
      |> Enum.sort_by(fn {_key, _result, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(oversize)
      |> Enum.each(fn {key, _result, _inserted_at_ms} -> ets_delete(table, key) end)
    end

    :ok
  end

  defp prune_to_max_size(table, max_size) when is_integer(max_size) and max_size > 0 do
    current_size = ets_info(table, :size)

    if current_size > max_size do
      table
      |> cached_keys_with_inserted_at()
      |> Enum.sort_by(fn {_key, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(current_size - max_size)
      |> Enum.each(fn {key, _inserted_at_ms} -> ets_delete(table, key) end)
    end

    :ok
  end

  defp prune_to_max_size(_table, _max_size), do: :ok

  defp cached_keys_with_inserted_at(table) do
    ets_select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end

  defp cached_index_entries(table) do
    ets_select(table, [
      {{:"$1", :"$2", :"$3"}, [], [{{:"$1", :"$2", :"$3"}}]}
    ])
  end

  defp ets_lookup(table, key), do: retry_missing_table(table, &:ets.lookup(&1, key))

  defp ets_delete(table, key), do: retry_missing_table(table, &:ets.delete(&1, key))

  defp ets_insert(table, entry), do: retry_missing_table(table, &:ets.insert(&1, entry))

  defp ets_delete_all_objects(table), do: retry_missing_table(table, &:ets.delete_all_objects/1)

  defp ets_match_delete(table, pattern),
    do: retry_missing_table(table, &:ets.match_delete(&1, pattern))

  defp ets_info(table, key), do: retry_missing_table(table, &:ets.info(&1, key))

  defp ets_select(table, spec), do: retry_missing_table(table, &:ets.select(&1, spec))

  defp ets_memory_bytes(table) do
    (ets_info(table, :memory) || 0) * :erlang.system_info(:wordsize)
  end

  defp retry_missing_table(table, fun) do
    fun.(table)
  rescue
    ArgumentError ->
      ensure_owner_tables()
      fun.(table)
  end
end
