defmodule SesameDvr.Retention.PathDeleteBlockState do
  @moduledoc false

  alias SesameDvr.RuntimeEnv

  @table :sesame_dvr_retention_path_delete_block_state
  @default_pending_ttl_ms 6 * 60 * 60 * 1_000
  @default_deleted_ttl_ms 60 * 60 * 1_000
  @default_failed_ttl_ms 5 * 60 * 1_000
  @default_max_entries 500_000
  @blocking_statuses [:delete_queued, :delete_active, :deleted]

  def mark_delete_queued(task_or_tasks, opts \\ []),
    do: mark(task_or_tasks, :delete_queued, nil, opts)

  def mark_delete_active(task_or_tasks, opts \\ []),
    do: mark(task_or_tasks, :delete_active, nil, opts)

  def mark_delete_done(task_or_tasks, opts \\ []),
    do: mark(task_or_tasks, :deleted, nil, opts)

  def mark_delete_failed(task_or_tasks, reason, opts \\ []),
    do: mark(task_or_tasks, :delete_failed, reason, opts)

  def forget(task_or_tasks) do
    table = ensure_table()

    task_or_tasks
    |> List.wrap()
    |> Enum.each(fn task ->
      case task_key(task) do
        nil -> :ok
        key -> :ets.delete(table, key)
      end
    end)

    :ok
  end

  def delete_blocked?(task, opts \\ []) do
    case blocking_entry(task, opts) do
      %{status: status} when status in @blocking_statuses -> true
      _entry -> false
    end
  end

  def blocking_status(task, opts \\ []) do
    case blocking_entry(task, opts) do
      %{status: status} when status in @blocking_statuses -> status
      _entry -> nil
    end
  end

  def stats(opts \\ []) do
    table = ensure_table()
    now_ms = Keyword.get_lazy(opts, :now_ms, &now_ms/0)
    prune_expired(table, now_ms, max_entries(opts))

    initial = %{
      running: true,
      entries: 0,
      hourEntries: 0,
      cameraEntries: 0,
      deleteQueued: 0,
      deleteActive: 0,
      deleted: 0,
      deleteFailed: 0,
      deleteQueuedFiles: 0,
      deleteActiveFiles: 0,
      oldestChangeAgeMs: nil,
      ttlMs: %{
        pending: pending_ttl_ms(opts),
        deleted: deleted_ttl_ms(opts),
        failed: failed_ttl_ms(opts)
      },
      hour_keys: MapSet.new(),
      camera_keys: MapSet.new()
    }

    stats =
      table
      |> :ets.tab2list()
      |> Enum.reduce(initial, fn {_key, entry}, acc ->
        age_ms =
          case Map.get(entry, :updated_ms) do
            updated_ms when is_integer(updated_ms) -> max(now_ms - updated_ms, 0)
            _other -> nil
          end

        acc
        |> Map.update!(:entries, &(&1 + 1))
        |> put_hour_key(entry)
        |> put_camera_key(entry)
        |> increment_status_count(Map.get(entry, :status))
        |> increment_file_status_count(entry)
        |> update_oldest_age(age_ms)
      end)

    stats
    |> Map.put(:hourEntries, MapSet.size(stats.hour_keys))
    |> Map.put(:cameraEntries, MapSet.size(stats.camera_keys))
    |> Map.delete(:hour_keys)
    |> Map.delete(:camera_keys)
  end

  def clear do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  defp mark(task_or_tasks, status, reason, opts) do
    table = ensure_table()
    now_ms = Keyword.get_lazy(opts, :now_ms, &now_ms/0)
    expires_ms = now_ms + ttl_for_status(status, opts)

    task_or_tasks
    |> List.wrap()
    |> Enum.each(fn task ->
      case task_key(task) do
        nil ->
          :ok

        key ->
          entry =
            task
            |> task_entry(status, now_ms, expires_ms, reason)
            |> Map.put(:key, key)

          :ets.insert(table, {key, entry})
      end
    end)

    prune_expired(table, now_ms, max_entries(opts))
    :ok
  end

  defp blocking_entry(task, opts) do
    table = ensure_table()
    now_ms = Keyword.get_lazy(opts, :now_ms, &now_ms/0)

    task
    |> lookup_keys()
    |> Enum.find_value(fn key ->
      case :ets.lookup(table, key) do
        [{^key, %{expires_ms: expires_ms} = entry}]
        when is_integer(expires_ms) and expires_ms > now_ms ->
          entry

        [{^key, _entry}] ->
          :ets.delete(table, key)
          nil

        [] ->
          nil
      end
    end)
  end

  defp task_entry(task, status, now_ms, expires_ms, reason) do
    %{
      status: status,
      type: task_type(task),
      path: task_path(task),
      volume_id: task_volume_id(task),
      camera: task_camera(task),
      source: task_source(task),
      metric: task_metric(task),
      hour_key: task_hour_key(task),
      hour_path: task_hour_path(task),
      updated_ms: now_ms,
      expires_ms: expires_ms
    }
    |> maybe_put_reason(reason)
  end

  defp maybe_put_reason(entry, nil), do: entry
  defp maybe_put_reason(entry, reason), do: Map.put(entry, :reason, inspect(reason))

  defp lookup_keys(%{type: :file, path: path}) when is_binary(path) do
    [{:file, expanded_path(path)} | covering_dir_keys(path)]
  end

  defp lookup_keys(%{type: type, path: path})
       when type in [:dir, :empty_dir, :indexed_dir] and is_binary(path) do
    dir_key = {:dir, expanded_path(path)}

    if type == :empty_dir do
      [dir_key, {:empty_dir, elem(dir_key, 1)}]
    else
      [dir_key]
    end
  end

  defp lookup_keys(path) when is_binary(path),
    do: [{:file, expanded_path(path)} | covering_dir_keys(path)]

  defp lookup_keys(_task), do: []

  defp task_key(%{type: :file, path: path}) when is_binary(path), do: {:file, expanded_path(path)}

  defp task_key(%{type: type, path: path})
       when type in [:dir, :indexed_dir] and is_binary(path),
       do: {:dir, expanded_path(path)}

  defp task_key(%{type: :empty_dir, path: path}) when is_binary(path),
    do: {:empty_dir, expanded_path(path)}

  defp task_key(path) when is_binary(path), do: {:file, expanded_path(path)}
  defp task_key(_task), do: nil

  defp covering_dir_keys(path) when is_binary(path) do
    path
    |> expanded_path()
    |> Path.dirname()
    |> Stream.iterate(&Path.dirname/1)
    |> Enum.reduce_while([], fn
      "/", acc -> {:halt, [{:dir, "/"} | acc]}
      ".", acc -> {:halt, acc}
      dir, acc -> {:cont, [{:dir, dir} | acc]}
    end)
    |> Enum.reverse()
  end

  defp task_type(%{type: type}), do: type
  defp task_type(_task), do: nil

  defp task_path(%{path: path}) when is_binary(path), do: expanded_path(path)
  defp task_path(path) when is_binary(path), do: expanded_path(path)
  defp task_path(_task), do: nil

  defp task_source(%{source: source}), do: source
  defp task_source(_task), do: nil

  defp task_metric(%{metric: metric}), do: metric
  defp task_metric(_task), do: nil

  defp task_volume_id(%{volume_id: volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{volumeId: volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{"volume_id" => volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{"volumeId" => volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(_task), do: nil

  defp task_camera(%{camera: camera}) when is_binary(camera), do: camera
  defp task_camera(%{camera_name: camera}) when is_binary(camera), do: camera
  defp task_camera(%{cameraName: camera}) when is_binary(camera), do: camera
  defp task_camera(%{"camera" => camera}) when is_binary(camera), do: camera
  defp task_camera(%{"camera_name" => camera}) when is_binary(camera), do: camera
  defp task_camera(%{"cameraName" => camera}) when is_binary(camera), do: camera
  defp task_camera(_task), do: nil

  defp task_hour_key(%{hour_key: hour_key}), do: hour_key
  defp task_hour_key(%{hourKey: hour_key}), do: hour_key
  defp task_hour_key(%{"hour_key" => hour_key}), do: hour_key
  defp task_hour_key(%{"hourKey" => hour_key}), do: hour_key
  defp task_hour_key(_task), do: nil

  defp task_hour_path(%{hour_path: hour_path}) when is_binary(hour_path),
    do: expanded_path(hour_path)

  defp task_hour_path(%{hourPath: hour_path}) when is_binary(hour_path),
    do: expanded_path(hour_path)

  defp task_hour_path(%{"hour_path" => hour_path}) when is_binary(hour_path),
    do: expanded_path(hour_path)

  defp task_hour_path(%{"hourPath" => hour_path}) when is_binary(hour_path),
    do: expanded_path(hour_path)

  defp task_hour_path(%{type: type, path: path})
       when type in [:dir, :indexed_dir] and is_binary(path),
       do: expanded_path(path)

  defp task_hour_path(_task), do: nil

  defp expanded_path(path) when is_binary(path) do
    if absolute_clean_path?(path), do: path, else: Path.expand(path)
  end

  defp absolute_clean_path?("/"), do: true

  defp absolute_clean_path?(path) when is_binary(path) do
    String.starts_with?(path, "/") and
      not String.contains?(path, "//") and
      not String.contains?(path, "/./") and
      not String.contains?(path, "/../") and
      not String.ends_with?(path, "/.") and
      not String.ends_with?(path, "/..")
  end

  defp ttl_for_status(status, opts) when status in [:delete_queued, :delete_active],
    do: pending_ttl_ms(opts)

  defp ttl_for_status(:deleted, opts), do: deleted_ttl_ms(opts)
  defp ttl_for_status(:delete_failed, opts), do: failed_ttl_ms(opts)
  defp ttl_for_status(_status, opts), do: pending_ttl_ms(opts)

  defp pending_ttl_ms(opts) do
    ttl_ms(
      opts,
      :pending_ttl_ms,
      :retention_path_delete_block_pending_ttl_ms,
      @default_pending_ttl_ms
    )
  end

  defp deleted_ttl_ms(opts) do
    ttl_ms(
      opts,
      :deleted_ttl_ms,
      :retention_path_delete_block_deleted_ttl_ms,
      @default_deleted_ttl_ms
    )
  end

  defp failed_ttl_ms(opts) do
    ttl_ms(
      opts,
      :failed_ttl_ms,
      :retention_path_delete_block_failed_ttl_ms,
      @default_failed_ttl_ms
    )
  end

  defp ttl_ms(opts, opt_key, env_key, default) do
    opts
    |> Keyword.get_lazy(opt_key, fn -> RuntimeEnv.app_env_int(env_key, default, 0) end)
    |> normalize_int(default, 0)
  end

  defp max_entries(opts) do
    opts
    |> Keyword.get_lazy(:max_entries, fn ->
      RuntimeEnv.app_env_int(:retention_path_delete_block_max_entries, @default_max_entries, 0)
    end)
    |> normalize_int(@default_max_entries, 0)
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> max(int, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp prune_expired(table, now_ms, max_entries) do
    :ets.select_delete(table, [
      {{:_, %{expires_ms: :"$1"}}, [{:"=<", :"$1", now_ms}], [true]}
    ])

    if max_entries > 0 do
      trim_over_limit(table, max_entries)
    else
      :ok
    end
  end

  defp trim_over_limit(table, max_entries) do
    size = :ets.info(table, :size) || 0

    if size > max_entries do
      table
      |> :ets.tab2list()
      |> Enum.sort_by(fn {_key, entry} -> Map.get(entry, :updated_ms, 0) end)
      |> Enum.take(size - max_entries)
      |> Enum.each(fn {key, _entry} -> :ets.delete(table, key) end)
    end
  end

  defp increment_status_count(acc, :delete_queued),
    do: Map.update!(acc, :deleteQueued, &(&1 + 1))

  defp increment_status_count(acc, :delete_active),
    do: Map.update!(acc, :deleteActive, &(&1 + 1))

  defp increment_status_count(acc, :deleted), do: Map.update!(acc, :deleted, &(&1 + 1))

  defp increment_status_count(acc, :delete_failed),
    do: Map.update!(acc, :deleteFailed, &(&1 + 1))

  defp increment_status_count(acc, _status), do: acc

  defp increment_file_status_count(acc, %{type: :file, status: :delete_queued}),
    do: Map.update!(acc, :deleteQueuedFiles, &(&1 + 1))

  defp increment_file_status_count(acc, %{type: :file, status: :delete_active}),
    do: Map.update!(acc, :deleteActiveFiles, &(&1 + 1))

  defp increment_file_status_count(acc, _entry), do: acc

  defp put_hour_key(acc, entry) when is_map(entry) do
    case hour_identity(entry) do
      nil -> acc
      key -> Map.update!(acc, :hour_keys, &MapSet.put(&1, key))
    end
  end

  defp put_camera_key(acc, entry) when is_map(entry) do
    case camera_identity(entry) do
      nil -> acc
      key -> Map.update!(acc, :camera_keys, &MapSet.put(&1, key))
    end
  end

  defp hour_identity(%{volume_id: volume_id, camera: camera, hour_key: hour_key})
       when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key),
       do: {volume_id, camera, hour_key}

  defp hour_identity(%{hour_path: hour_path}) when is_binary(hour_path), do: {:path, hour_path}

  defp hour_identity(%{path: path, type: type}) when type in [:dir, :indexed_dir],
    do: {:path, path}

  defp hour_identity(_entry), do: nil

  defp camera_identity(%{volume_id: volume_id, camera: camera})
       when is_binary(volume_id) and is_binary(camera),
       do: {volume_id, camera}

  defp camera_identity(_entry), do: nil

  defp update_oldest_age(acc, nil), do: acc

  defp update_oldest_age(%{oldestChangeAgeMs: nil} = acc, age_ms),
    do: %{acc | oldestChangeAgeMs: age_ms}

  defp update_oldest_age(acc, age_ms) do
    Map.update!(acc, :oldestChangeAgeMs, &max(&1, age_ms))
  end

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [:named_table, :public, :set, {:read_concurrency, true}])
        rescue
          ArgumentError ->
            case :ets.whereis(@table) do
              :undefined -> reraise ArgumentError, __STACKTRACE__
              table -> table
            end
        end

      table ->
        table
    end
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
