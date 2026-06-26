defmodule SesameDvr.Storage.CameraIndexCache do
  @moduledoc false

  use GenServer

  @table :sesame_dvr_storage_camera_index_cache
  @path_table :sesame_dvr_storage_camera_index_path_cache
  @layout_table :sesame_dvr_storage_camera_index_layout_cache
  @volume_delta_table :sesame_dvr_storage_camera_index_cache_volume_delta
  @tables [@table, @path_table, @layout_table, @volume_delta_table]
  @stats_key {__MODULE__, :stats_counters}
  @stats_counters [
    index_hit: 1,
    index_miss: 2,
    index_expired: 3,
    index_write: 4,
    path_hit: 5,
    path_miss: 6,
    path_expired: 7,
    path_write: 8,
    volume_delta_read: 9,
    volume_delta_expired: 10,
    volume_delta_write: 11,
    volume_delta_ack: 12
  ]
  @stats_counter_count length(@stats_counters)
  @default_max_size 25_000
  @default_max_bytes 512 * 1024 * 1024
  @default_delta_max_size 65_536
  @default_ttl_ms 3_600_000

  alias SesameDvr.RuntimeEnv

  def start_link(opts) do
    if legacy_cache_allowed?(opts) or layout_cache_allowed?(opts) do
      case GenServer.start_link(__MODULE__, opts, name: __MODULE__) do
        {:error, {:already_started, pid}} -> {:ok, pid}
        other -> other
      end
    else
      :ignore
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

  def put(index_path, result, opts \\ []) when is_binary(index_path) do
    if cache_enabled?(opts) and cacheable_camera_index_result?(result) do
      table = ensure_table(@table)
      now_ms = System.monotonic_time(:millisecond)

      ets_insert(table, {index_path, result, now_ms})
      increment_counter(:index_write)

      prune_if_over_limits(
        table,
        now_ms,
        ttl_ms(opts),
        max_size(opts),
        max_bytes(opts),
        index_path
      )
    end

    :ok
  end

  def clear do
    clear_table(@table)
    clear_table(@path_table)
    clear_table(@layout_table)
    clear_table(@volume_delta_table)
    :persistent_term.put(@stats_key, new_counters())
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

  def clear_layout_cache do
    clear_table(@layout_table)
  end

  def get_layout(path, opts \\ []) when is_binary(path) do
    if layout_cache_allowed?(opts) do
      ttl_ms = Keyword.get(opts, :ttl_ms)
      now_ms = System.monotonic_time(:millisecond)

      case ets_lookup(ensure_table(@layout_table), path) do
        [{^path, layout, inserted_at_ms}] when is_integer(inserted_at_ms) ->
          if layout_expired?(now_ms, inserted_at_ms, ttl_ms) do
            ets_delete(@layout_table, path)
            :expired
          else
            {:ok, layout}
          end

        [{^path, layout}] ->
          ets_insert(@layout_table, {path, layout, now_ms})
          {:ok, layout}

        _other ->
          :miss
      end
    else
      :miss
    end
  end

  def put_layout(path, layout, opts \\ [])

  def put_layout(path, %{header: header, table_entries: table_entries} = layout, opts)
      when is_binary(path) and is_map(header) and is_list(table_entries) do
    if layout_cache_allowed?(opts),
      do: do_put_layout(path, layout, opts),
      else: {:ok, %{expired: 0, overLimit: 0}}
  end

  def put_layout(path, layout, opts) when is_binary(path) and is_tuple(layout) do
    if layout_cache_allowed?(opts),
      do: do_put_layout(path, layout, opts),
      else: {:ok, %{expired: 0, overLimit: 0}}
  end

  def put_layout(_path, _layout, _opts), do: {:ok, %{expired: 0, overLimit: 0}}

  defp do_put_layout(path, layout, opts) do
    table = ensure_table(@layout_table)
    now_ms = System.monotonic_time(:millisecond)

    ets_insert(table, {path, layout, now_ms})
    layout_prune(table, now_ms, opts, path)
  end

  def invalidate_layout(path) when is_binary(path) do
    if layout_cache_allowed?([]) do
      case :ets.whereis(@layout_table) do
        :undefined -> :ok
        _table -> ets_delete(@layout_table, path)
      end
    else
      :ok
    end
  end

  def size do
    table_size(@table) + table_size(@path_table)
  end

  def memory_bytes do
    table_memory_bytes(@table) + table_memory_bytes(@path_table)
  end

  def stats(opts \\ []) do
    if legacy_cache_allowed?(opts) do
      ttl = ttl_ms(opts)
      max_entries = max_size(opts)
      max_bytes = max_bytes(opts)
      volume_delta_max_entries = volume_delta_max_size(opts)

      %{
        running:
          :ets.whereis(@table) != :undefined or :ets.whereis(@path_table) != :undefined or
            :ets.whereis(@layout_table) != :undefined or
            :ets.whereis(@volume_delta_table) != :undefined,
        index: %{
          entries: table_size(@table),
          memoryBytes: table_memory_bytes(@table),
          hits: counter_value(:index_hit),
          misses: counter_value(:index_miss),
          expired: counter_value(:index_expired),
          writes: counter_value(:index_write),
          updates: counter_value(:index_write),
          ttlMinMs: ttl,
          ttlMaxMs: ttl,
          maxEntries: max_entries,
          maxBytes: max_bytes,
          runtime: %{
            storageCameraIndexCacheTtlMs: ttl,
            storageCameraIndexCacheMaxSize: max_entries,
            storageCameraIndexCacheMaxBytes: max_bytes
          }
        },
        paths: %{
          entries: table_size(@path_table),
          memoryBytes: table_memory_bytes(@path_table),
          hits: counter_value(:path_hit),
          misses: counter_value(:path_miss),
          expired: counter_value(:path_expired),
          writes: counter_value(:path_write),
          updates: counter_value(:path_write),
          ttlMinMs: ttl,
          ttlMaxMs: ttl,
          maxEntries: max_entries,
          maxBytes: max_bytes,
          runtime: %{
            storageCameraIndexCacheTtlMs: ttl,
            storageCameraIndexCacheMaxSize: max_entries,
            storageCameraIndexCacheMaxBytes: max_bytes
          }
        },
        layout: layout_cache_stats(opts),
        volumeDelta: %{
          entries: table_size(@volume_delta_table),
          memoryBytes: table_memory_bytes(@volume_delta_table),
          hits: counter_value(:volume_delta_read),
          misses: 0,
          expired: counter_value(:volume_delta_expired),
          writes: counter_value(:volume_delta_write),
          updates: counter_value(:volume_delta_write) + counter_value(:volume_delta_ack),
          acks: counter_value(:volume_delta_ack),
          ttlMinMs: ttl,
          ttlMaxMs: ttl,
          maxEntries: volume_delta_max_entries,
          runtime: %{
            storageCameraIndexCacheTtlMs: ttl,
            storageCameraIndexDeltaCacheMaxSize: volume_delta_max_entries
          }
        }
      }
    else
      disabled_stats()
    end
  end

  def layout_cache_stats(opts \\ []) do
    if layout_cache_allowed?(opts),
      do: %{entries: table_size(@layout_table), memoryBytes: table_memory_bytes(@layout_table)},
      else: %{entries: 0, memoryBytes: 0, enabled: false, status: "disabled"}
  end

  defp layout_expired?(_now_ms, _inserted_at_ms, ttl_ms)
       when not is_integer(ttl_ms) or ttl_ms <= 0,
       do: false

  defp layout_expired?(now_ms, inserted_at_ms, ttl_ms),
    do: now_ms - inserted_at_ms > ttl_ms

  defp layout_prune(table, now_ms, opts, keep_path) do
    expired = prune_expired_layout(table, now_ms, Keyword.get(opts, :ttl_ms))
    over_limit = prune_layout_to_max(table, Keyword.get(opts, :max_size), keep_path)
    {:ok, %{expired: expired, overLimit: over_limit}}
  end

  defp prune_expired_layout(table, now_ms, ttl_ms) when is_integer(ttl_ms) and ttl_ms > 0 do
    cutoff_ms = now_ms - ttl_ms

    :ets.select_delete(table, [
      {{:"$1", :_, :"$2"}, [{:<, :"$2", cutoff_ms}], [true]}
    ])
  end

  defp prune_expired_layout(_table, _now_ms, _ttl_ms), do: 0

  defp prune_layout_to_max(table, max_size, keep_path)
       when is_integer(max_size) and max_size > 0 do
    size = table_size(table)

    if size > max_size do
      table
      |> cached_keys_with_inserted_at()
      |> Enum.reject(fn {key, _inserted_at_ms} -> key == keep_path end)
      |> Enum.sort_by(fn {_key, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(size - max_size)
      |> Enum.reduce(0, fn {key, _inserted_at_ms}, acc ->
        ets_delete(table, key)
        acc + 1
      end)
    else
      0
    end
  end

  defp prune_layout_to_max(_table, _max_size, _keep_path), do: 0

  def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ [])

  def mark_volume_index_pending(volume_id, camera, volume_root, opts)
      when is_binary(volume_id) and is_binary(camera) do
    if volume_delta_enabled?(opts) do
      table = ensure_table(@volume_delta_table)
      key = volume_delta_key(volume_id, camera)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)

      delta =
        case ets_lookup(table, key) do
          [{^key, existing, inserted_at_ms}] ->
            if volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
              new_volume_delta(
                volume_id,
                camera,
                volume_root,
                1,
                now_ms,
                volume_delta_action(opts),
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
                volume_delta_action(opts, existing),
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
              volume_delta_action(opts),
              volume_delta_summary(opts)
            )
        end

      ets_insert(table, {key, delta, now_ms})
      increment_counter(:volume_delta_write)
      prune_if_over_limits(table, now_ms, ttl_ms, volume_delta_max_size(opts), 0, key)
    end

    :ok
  end

  def mark_volume_index_pending(_volume_id, _camera, _volume_root, _opts), do: :ok

  def volume_delta_keys(opts \\ []) do
    if volume_delta_enabled?(opts) do
      table = ensure_table(@volume_delta_table)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      increment_counter(:volume_delta_read)
      order = Keyword.get(opts, :order, :key)
      volume_filter = volume_delta_filter(Keyword.get(opts, :volumes, :all))

      table
      |> volume_delta_entries(volume_filter)
      |> Enum.flat_map(fn {key, delta, inserted_at_ms} ->
        if volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
          ets_delete(table, key)
          increment_counter(:volume_delta_expired)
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

  def volume_delta_volume_keys(opts \\ []) do
    if volume_delta_enabled?(opts) do
      table = ensure_table(@volume_delta_table)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      increment_counter(:volume_delta_read)

      table
      |> ets_tab2list()
      |> Enum.flat_map(fn {key, delta, inserted_at_ms} ->
        if volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
          ets_delete(table, key)
          increment_counter(:volume_delta_expired)
          []
        else
          case public_volume_delta(delta) do
            {volume_id, volume_root, _camera, _generation, _queued_ms, _action, _summary} ->
              [{volume_id, volume_root}]

            _missing ->
              []
          end
        end
      end)
      |> Enum.uniq()
      |> Enum.sort()
    else
      []
    end
  end

  def ack_volume_index_delta(volume_id, camera, generation, opts \\ [])

  def ack_volume_index_delta(volume_id, camera, generation, opts)
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) do
    if volume_delta_enabled?(opts) do
      table = ensure_table(@volume_delta_table)
      key = volume_delta_key(volume_id, camera)
      increment_counter(:volume_delta_ack)

      case ets_lookup(table, key) do
        [{^key, delta, _inserted_at_ms}] ->
          if Map.get(delta, :generation, 0) <= generation do
            ets_delete(table, key)
          end

        _miss ->
          :ok
      end
    end

    :ok
  end

  def ack_volume_index_delta(_volume_id, _camera, _generation, _opts), do: :ok

  def volume_delta_stats(opts \\ []) do
    if volume_delta_enabled?(opts) do
      table = ensure_table(@volume_delta_table)
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = ttl_ms(opts)
      increment_counter(:volume_delta_read)

      table
      |> ets_tab2list()
      |> Enum.reduce(
        %{
          pending_cameras: 0,
          pending_volumes: MapSet.new(),
          oldest_pending_age_ms: 0
        },
        fn {key, delta, inserted_at_ms}, acc ->
          if volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms) do
            ets_delete(table, key)
            increment_counter(:volume_delta_expired)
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
      |> then(fn stats -> %{stats | pending_volumes: MapSet.size(stats.pending_volumes)} end)
    else
      %{
        pending_cameras: 0,
        pending_volumes: 0,
        oldest_pending_age_ms: 0
      }
    end
  end

  defp get_or_load_cached(index_path, loader, opts) do
    table = ensure_table(@table)
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case ets_lookup(table, index_path) do
      [{^index_path, result, inserted_at_ms}] ->
        if now_ms - inserted_at_ms <= ttl_ms do
          increment_counter(:index_hit)
          result
        else
          ets_delete(table, index_path)
          increment_counter(:index_expired)
          load_camera_index(index_path, loader, now_ms, ttl_ms, opts)
        end

      _miss ->
        increment_counter(:index_miss)
        load_camera_index(index_path, loader, now_ms, ttl_ms, opts)
    end
  end

  defp load_camera_index(index_path, loader, now_ms, ttl_ms, opts) do
    case loader.() do
      {:ok, _index} = result ->
        if cacheable_camera_index_result?(result) do
          table = ensure_table(@table)
          ets_insert(table, {index_path, result, now_ms})
          increment_counter(:index_write)

          prune_if_over_limits(
            table,
            now_ms,
            ttl_ms,
            max_size(opts),
            max_bytes(opts),
            index_path
          )
        end

        result

      other ->
        other
    end
  end

  defp get_or_list_paths_cached(cache_key, dir_path, loader, opts) do
    table = ensure_table(@path_table)
    key = {cache_key, dir_path}
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = ttl_ms(opts)

    case ets_lookup(table, key) do
      [{^key, paths, inserted_at_ms}] ->
        if now_ms - inserted_at_ms <= ttl_ms do
          increment_counter(:path_hit)
          paths
        else
          ets_delete(table, key)
          increment_counter(:path_expired)
          load_path_list(key, loader, now_ms, ttl_ms, opts)
        end

      _miss ->
        increment_counter(:path_miss)
        load_path_list(key, loader, now_ms, ttl_ms, opts)
    end
  end

  defp load_path_list(key, loader, now_ms, ttl_ms, opts) do
    paths = loader.()
    table = ensure_table(@path_table)
    ets_insert(table, {key, paths, now_ms})
    increment_counter(:path_write)
    prune_if_over_limits(table, now_ms, ttl_ms, max_size(opts), max_bytes(opts), key)
    paths
  end

  defp cache_enabled?(opts) do
    legacy_cache_allowed?(opts) and Keyword.get(opts, :camera_index_cache, true) and
      max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp cacheable_camera_index_result?({:ok, %{hours: hours}}) when is_map(hours) do
    Enum.all?(hours, fn {_hour_key, placements} ->
      placements
      |> List.wrap()
      |> Enum.all?(fn
        %{generation: generation} -> is_integer(generation)
        _placement -> false
      end)
    end)
  end

  defp cacheable_camera_index_result?({:ok, _index}), do: false
  defp cacheable_camera_index_result?(_result), do: true

  defp volume_delta_enabled?(opts) do
    legacy_cache_allowed?(opts) and Keyword.get(opts, :volume_delta_cache, true) and
      volume_delta_max_size(opts) > 0 and ttl_ms(opts) > 0
  end

  defp legacy_cache_allowed?(opts) do
    Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_camera_index_cache?, false) == true
  end

  defp layout_cache_allowed?(opts) do
    legacy_cache_allowed?(opts) or Keyword.get(opts, :legacy_cidx_layout_cache?, false) == true
  end

  defp disabled_stats do
    %{
      running: false,
      status: "disabled",
      reason: "native_actual_index_only",
      index: disabled_bucket(),
      paths: disabled_bucket(),
      layout: %{entries: 0, memoryBytes: 0, enabled: false, status: "disabled"},
      volumeDelta: disabled_bucket()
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
      acks: 0,
      ttlMinMs: 0,
      ttlMaxMs: 0,
      maxEntries: 0,
      maxBytes: 0,
      runtime: %{}
    }
  end

  defp max_size(opts) do
    opts
    |> Keyword.get_lazy(:camera_index_cache_max_size, fn ->
      RuntimeEnv.app_env_int(:storage_camera_index_cache_max_size, @default_max_size, 0)
    end)
    |> normalize_max_size()
  end

  defp normalize_max_size(value) when is_integer(value), do: value
  defp normalize_max_size(_value), do: @default_max_size

  defp max_bytes(opts) do
    opts
    |> Keyword.get_lazy(:camera_index_cache_max_bytes, fn ->
      RuntimeEnv.app_env_int(:storage_camera_index_cache_max_bytes, @default_max_bytes, 0)
    end)
    |> normalize_max_bytes()
  end

  defp normalize_max_bytes(value) when is_integer(value), do: value
  defp normalize_max_bytes(_value), do: @default_max_bytes

  defp volume_delta_max_size(opts) do
    opts
    |> Keyword.get_lazy(:volume_delta_cache_max_size, fn ->
      RuntimeEnv.app_env_int(
        :storage_camera_index_delta_cache_max_size,
        RuntimeEnv.app_env_int(
          :storage_hour_index_cache_delta_max_size,
          @default_delta_max_size,
          0
        ),
        0
      )
    end)
    |> normalize_max_size()
  end

  defp ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:camera_index_cache_ttl_ms, fn ->
      RuntimeEnv.app_env_int(:storage_camera_index_cache_ttl_ms, @default_ttl_ms, 0)
    end)
    |> normalize_ttl_ms()
  end

  defp normalize_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_ttl_ms(_value), do: @default_ttl_ms

  defp clear_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> :ok
      table -> ets_delete_all_objects(table)
    end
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
    Enum.each(@tables, &create_table/1)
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

  defp prune_if_over_limits(table, now_ms, ttl_ms, max_size, max_bytes, protected_key) do
    # Expired entries are rejected on direct lookup. Avoid scanning the whole ETS
    # table on every hot-path cache write; do full pruning only under entry-count
    # or byte pressure.
    if over_size_limit?(table, max_size) or over_byte_limit?(table, max_bytes) do
      prune_expired(table, now_ms, ttl_ms)
      prune_to_max_size(table, max_size, protected_key)
      prune_to_max_bytes(table, max_bytes, protected_key)
    end

    :ok
  end

  defp over_size_limit?(table, max_size) when is_integer(max_size) and max_size > 0,
    do: ets_info(table, :size) > max_size

  defp over_size_limit?(_table, _max_size), do: false

  defp over_byte_limit?(table, max_bytes) when is_integer(max_bytes) and max_bytes > 0,
    do: ets_memory_bytes(table) > max_bytes

  defp over_byte_limit?(_table, _max_bytes), do: false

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

  defp prune_to_max_size(table, max_size, protected_key)
       when is_integer(max_size) and max_size > 0 do
    current_size = ets_info(table, :size)

    if current_size > max_size do
      table
      |> cached_keys_with_inserted_at()
      |> Enum.reject(fn {key, _inserted_at_ms} -> key == protected_key end)
      |> Enum.sort_by(fn {_key, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(current_size - max_size)
      |> Enum.each(fn {key, _inserted_at_ms} -> ets_delete(table, key) end)
    end

    :ok
  end

  defp prune_to_max_size(_table, _max_size, _protected_key), do: :ok

  defp prune_to_max_bytes(table, max_bytes, protected_key)
       when is_integer(max_bytes) and max_bytes > 0 do
    # Camera indexes can be hundreds of KB each on long-retention systems. Count-only
    # limits kept the hot path fast but allowed ~1GB ETS growth on 12-volume/1000-stream
    # hosts, so byte pressure evicts oldest entries while keeping the just-loaded
    # key warm even when several inserts share the same millisecond timestamp.
    if ets_memory_bytes(table) > max_bytes do
      table
      |> cached_keys_with_inserted_at()
      |> Enum.reject(fn {key, _inserted_at_ms} -> key == protected_key end)
      |> Enum.sort_by(fn {_key, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.reduce_while(ets_info(table, :size), fn
        _entry, remaining when remaining <= 1 ->
          {:halt, remaining}

        {key, _inserted_at_ms}, remaining ->
          if ets_memory_bytes(table) <= max_bytes do
            {:halt, remaining}
          else
            ets_delete(table, key)
            {:cont, remaining - 1}
          end
      end)
    end

    :ok
  end

  defp prune_to_max_bytes(_table, _max_bytes, _protected_key), do: :ok

  defp ets_memory_bytes(table) do
    (ets_info(table, :memory) || 0) * :erlang.system_info(:wordsize)
  end

  defp cached_keys_with_inserted_at(table) do
    :ets.select(table, [
      {{:"$1", :_, :"$2"}, [], [{{:"$1", :"$2"}}]}
    ])
  end

  defp volume_delta_filter(:all), do: :all
  defp volume_delta_filter(nil), do: :all

  defp volume_delta_filter(volume_keys) when is_list(volume_keys) do
    volume_keys
    |> Enum.filter(fn
      {volume_id, volume_root} -> is_binary(volume_id) and is_binary(volume_root)
      _other -> false
    end)
    |> Enum.uniq()
  end

  defp volume_delta_filter(_other), do: :all

  defp volume_delta_entries(table, :all), do: ets_tab2list(table)
  defp volume_delta_entries(_table, []), do: []

  defp volume_delta_entries(table, volume_keys) when is_list(volume_keys) do
    volume_keys
    |> Enum.flat_map(fn {volume_id, volume_root} ->
      table
      |> ets_match_object({{:volume_delta, volume_id, :_}, :_, :_})
      |> Enum.filter(fn
        {_key, delta, _inserted_at_ms} -> Map.get(delta, :volume_root) == volume_root
        _other -> false
      end)
    end)
  end

  defp volume_delta_key(volume_id, camera), do: {:volume_delta, volume_id, camera}

  defp volume_delta_sort_key(
         :oldest,
         {_volume_id, _root, _camera, _generation, queued_ms, _action, _camera_summary},
         inserted_at_ms
       ),
       do: volume_delta_queued_ms(queued_ms, inserted_at_ms)

  defp volume_delta_sort_key(_order, public, _inserted_at_ms), do: public

  defp volume_delta_queued_ms(queued_ms, _inserted_at_ms) when is_integer(queued_ms),
    do: queued_ms

  defp volume_delta_queued_ms(_queued_ms, inserted_at_ms), do: inserted_at_ms

  defp new_volume_delta(
         volume_id,
         camera,
         volume_root,
         generation,
         queued_ms,
         action,
         camera_summary
       ) do
    delta = %{
      volume_id: volume_id,
      volume_root: volume_root,
      camera: camera,
      generation: generation,
      queued_ms: queued_ms,
      action: normalize_volume_delta_action(action)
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
    {volume_id, volume_root, camera, generation, queued_ms, Map.get(delta, :action, :unknown),
     Map.get(delta, :camera_summary)}
  end

  defp public_volume_delta(_delta), do: nil

  defp volume_delta_action(opts, existing \\ nil) do
    cond do
      Keyword.has_key?(opts, :action) ->
        opts |> Keyword.get(:action) |> normalize_volume_delta_action()

      Keyword.has_key?(opts, :volume_action) ->
        opts |> Keyword.get(:volume_action) |> normalize_volume_delta_action()

      is_map(Keyword.get(opts, :camera_summary)) ->
        :upsert

      is_map(existing) ->
        Map.get(existing, :action, :unknown) |> normalize_volume_delta_action()

      true ->
        :unknown
    end
  end

  defp normalize_volume_delta_action(action) when action in [:upsert, :delete, :unknown],
    do: action

  defp normalize_volume_delta_action("upsert"), do: :upsert
  defp normalize_volume_delta_action("delete"), do: :delete
  defp normalize_volume_delta_action("unknown"), do: :unknown
  defp normalize_volume_delta_action(_action), do: :unknown

  defp volume_delta_summary(opts, existing \\ nil) do
    case Keyword.get(opts, :camera_summary) do
      summary when is_map(summary) -> summary
      _missing -> if(is_map(existing), do: Map.get(existing, :camera_summary), else: nil)
    end
  end

  defp volume_delta_expired?(now_ms, inserted_at_ms, ttl_ms),
    do: is_integer(ttl_ms) and ttl_ms >= 0 and now_ms - inserted_at_ms > ttl_ms

  defp ets_lookup(table, key), do: retry_missing_table(table, &:ets.lookup(&1, key))
  defp ets_delete(table, key), do: retry_missing_table(table, &:ets.delete(&1, key))
  defp ets_insert(table, entry), do: retry_missing_table(table, &:ets.insert(&1, entry))
  defp ets_delete_all_objects(table), do: retry_missing_table(table, &:ets.delete_all_objects/1)
  defp ets_tab2list(table), do: retry_missing_table(table, &:ets.tab2list/1)

  defp ets_match_object(table, pattern),
    do: retry_missing_table(table, &:ets.match_object(&1, pattern))

  defp ets_match_delete(table, pattern),
    do: retry_missing_table(table, &:ets.match_delete(&1, pattern))

  defp ets_info(table, key), do: retry_missing_table(table, &:ets.info(&1, key))

  defp retry_missing_table(table, fun) do
    fun.(table)
  rescue
    ArgumentError ->
      ensure_owner_tables()
      fun.(table)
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
end
