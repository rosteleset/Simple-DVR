defmodule SesameDvr.Retention.DeletePendingJournal do
  @moduledoc false

  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.RawFileIO

  @dir ".sesame-dvr/retention-delete-pending"
  @journal_file "pending.log"
  @tmp_file "pending.compact.tmp"
  @prepared_dirs_table :sesame_dvr_retention_delete_pending_journal_dirs
  @types [:file, :dir, :empty_dir, :indexed_dir]
  @pending_states [:pending, :active]
  @default_completed_ttl_ms 60 * 60 * 1_000

  def put_pending(task_or_tasks, volume_key, volume_roots, opts \\ []),
    do: put_records(:pending, task_or_tasks, volume_key, volume_roots, nil, opts)

  def put_active(task_or_tasks, volume_key, volume_roots, opts \\ []),
    do: put_records(:active, task_or_tasks, volume_key, volume_roots, nil, opts)

  def put_done(task_or_tasks, volume_roots, opts \\ []),
    do: put_records(:done, task_or_tasks, nil, volume_roots, nil, opts)

  def put_failed(task_or_tasks, reason, volume_roots, opts \\ []),
    do: put_records(:failed, task_or_tasks, nil, volume_roots, reason, opts)

  def replay_volume_roots(volume_roots, opts \\ [])

  def replay_volume_roots(volume_roots, opts) when is_list(volume_roots) do
    if enabled?(opts) do
      volume_roots
      |> normalize_volume_roots()
      |> Enum.reduce(empty_replay_stats(true), fn {volume_id, root}, stats ->
        merge_replay_stats(stats, replay_root(volume_id, root, opts))
      end)
    else
      empty_replay_stats(false)
    end
  end

  def replay_volume_roots(_volume_roots, opts), do: empty_replay_stats(enabled?(opts))

  defp put_records(state, task_or_tasks, volume_key, volume_roots, reason, opts)
       when state in [:pending, :active, :done, :failed] do
    if enabled?(opts) do
      task_or_tasks
      |> List.wrap()
      |> Enum.flat_map(&record_for_task(state, &1, volume_key, volume_roots, reason, opts))
      |> Enum.group_by(fn {path, _record} -> path end, fn {_path, record} -> record end)
      |> Enum.each(fn {path, records} -> append_records(path, records, opts) end)
    end

    :ok
  end

  defp record_for_task(state, task, volume_key, volume_roots, reason, opts) do
    with {:ok, task} <- normalize_task(task),
         {:ok, path} <- journal_path(task, volume_key, volume_roots) do
      persisted_task = Map.delete(task, :io_volume_key)

      record = {
        :delete_pending,
        %{
          version: 1,
          state: state,
          key: task_key(persisted_task),
          task: persisted_task,
          reason: reason_text(reason),
          updated_unix_ms: Keyword.get_lazy(opts, :now_unix_ms, &now_unix_ms/0)
        }
      }

      [{path, record}]
    else
      _skip -> []
    end
  end

  defp replay_root(volume_id, root, opts) when is_binary(volume_id) and is_binary(root) do
    paths = journal_paths(root)
    records = Enum.flat_map(paths, &read_records(&1, opts))

    replay =
      records
      |> reduce_records(opts)
      |> finalize_replay(volume_id)

    compacted? =
      if Keyword.get(opts, :compact?, true) do
        compact_root(root, paths, replay.tasks, replay.completedTasks, opts)
      else
        false
      end

    %{
      enabled: true,
      volumes: 1,
      records: length(records),
      recoveredTasks: length(replay.tasks),
      recoveredCompletedTasks: length(replay.completedTasks),
      compacted: if(compacted?, do: 1, else: 0),
      errors: 0,
      tasks: replay.tasks,
      completedTasks: replay.completedTasks
    }
  rescue
    _exception ->
      %{empty_replay_stats(true) | volumes: 1, errors: 1}
  catch
    _kind, _reason ->
      %{empty_replay_stats(true) | volumes: 1, errors: 1}
  end

  defp replay_root(_volume_id, _root, _opts), do: empty_replay_stats(true)

  defp reduce_records(records, opts) when is_list(records) do
    now_unix_ms = Keyword.get_lazy(opts, :now_unix_ms, &now_unix_ms/0)
    completed_ttl_ms = completed_ttl_ms(opts)

    Enum.reduce(records, %{pending: %{}, completed: %{}}, fn
      {:delete_pending, %{state: state, key: key, task: task} = entry}, acc
      when state in @pending_states ->
        case normalize_task(task) do
          {:ok, task} ->
            key = key || task_key(task)

            acc
            |> update_in([:pending], &Map.put(&1, key, %{entry | task: task}))
            |> update_in([:completed], &Map.delete(&1, key))

          :error ->
            acc
        end

      {:delete_pending, %{state: :done, key: key, task: task} = entry}, acc ->
        case normalize_task(task) do
          {:ok, task} ->
            key = key || task_key(task)

            acc =
              update_in(acc, [:pending], &Map.delete(&1, key))

            if completed_record_active?(entry, now_unix_ms, completed_ttl_ms) do
              completed_task = put_completed_unix_ms(task, Map.get(entry, :updated_unix_ms))
              update_in(acc, [:completed], &Map.put(&1, key, %{entry | task: completed_task}))
            else
              update_in(acc, [:completed], &Map.delete(&1, key))
            end

          :error ->
            acc
        end

      {:delete_pending, %{state: :failed, key: key, task: task}}, acc ->
        case normalize_task(task) do
          {:ok, task} ->
            key = key || task_key(task)

            acc
            |> update_in([:pending], &Map.delete(&1, key))
            |> update_in([:completed], &Map.delete(&1, key))

          :error ->
            acc
        end

      _record, acc ->
        acc
    end)
  end

  defp completed_record_active?(_entry, _now_unix_ms, ttl_ms) when ttl_ms <= 0, do: false

  defp completed_record_active?(%{updated_unix_ms: updated_unix_ms}, now_unix_ms, ttl_ms)
       when is_integer(updated_unix_ms) do
    now_unix_ms - updated_unix_ms <= ttl_ms
  end

  defp completed_record_active?(_entry, _now_unix_ms, _ttl_ms), do: true

  defp finalize_replay(%{pending: pending, completed: completed}, volume_id) do
    tasks =
      pending
      |> Map.values()
      |> Enum.map(&Map.fetch!(&1, :task))
      |> Enum.map(&put_missing_volume_id(&1, volume_id))
      |> drop_file_tasks_covered_by_dirs()
      |> sort_replay_tasks()

    completed_tasks =
      completed
      |> Map.values()
      |> Enum.map(&Map.fetch!(&1, :task))
      |> Enum.map(&put_missing_volume_id(&1, volume_id))
      |> drop_file_tasks_covered_by_dirs()
      |> sort_replay_tasks()

    %{tasks: tasks, completedTasks: completed_tasks}
  end

  defp finalize_replay(_replay, _volume_id), do: %{tasks: [], completedTasks: []}

  defp compact_root(_root, [], [], [], _opts), do: false

  defp compact_root(root, paths, tasks, completed_tasks, opts) do
    dir = Path.join(root, @dir)
    tmp_path = Path.join(dir, @tmp_file)
    log_path = Path.join(dir, @journal_file)

    payload =
      [
        compact_records(tasks, :pending, opts),
        compact_records(completed_tasks, :done, opts)
      ]
      |> IO.iodata_to_binary()

    with :ok <- RawFileIO.mkdir_p(dir, io_opts(log_path, opts)),
         :ok <- RawFileIO.write(tmp_path, payload, io_opts(tmp_path, opts)) do
      paths
      |> Enum.reject(&(&1 == tmp_path))
      |> Enum.each(&RawFileIO.rm(&1, io_opts(&1, opts)))

      case RawFileIO.rename(tmp_path, log_path, io_opts(log_path, opts)) do
        :ok -> true
        _error -> false
      end
    else
      _error -> false
    end
  rescue
    _exception -> false
  catch
    _kind, _reason -> false
  end

  defp compact_records(tasks, state, opts) when is_list(tasks) and state in [:pending, :done] do
    Enum.map(tasks, fn task ->
      updated_unix_ms = compact_record_updated_unix_ms(task, state, opts)

      {:delete_pending,
       %{
         version: 1,
         state: state,
         key: task_key(task),
         task: Map.delete(task, :delete_completed_unix_ms),
         reason: nil,
         updated_unix_ms: updated_unix_ms
       }}
      |> encode_frame()
    end)
  end

  defp compact_record_updated_unix_ms(task, :done, opts) do
    case Map.get(task, :delete_completed_unix_ms) do
      value when is_integer(value) -> value
      _other -> Keyword.get_lazy(opts, :now_unix_ms, &now_unix_ms/0)
    end
  end

  defp compact_record_updated_unix_ms(_task, _state, opts),
    do: Keyword.get_lazy(opts, :now_unix_ms, &now_unix_ms/0)

  defp append_records(_path, [], _opts), do: :ok

  defp append_records(path, records, opts) when is_binary(path) and is_list(records) do
    payload =
      records
      |> Enum.map(&encode_frame/1)
      |> IO.iodata_to_binary()

    with :ok <- ensure_journal_dir(path, opts),
         :ok <- append_payload(path, payload, opts) do
      :ok
    else
      _error ->
        reset_journal_dir(path)

        with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(path, opts)),
             :ok <- append_payload(path, payload, opts) do
          :ok
        else
          _error -> :ok
        end
    end
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp ensure_journal_dir(path, opts) do
    dir = Path.dirname(path)

    cond do
      journal_dir_prepared?(dir) ->
        :ok

      true ->
        case RawFileIO.mkdir_p(dir, io_opts(path, opts)) do
          :ok ->
            mark_journal_dir_prepared(dir)
            :ok

          error ->
            error
        end
    end
  end

  defp append_payload(path, payload, opts) do
    RawFileIO.append(path, payload, io_opts(path, opts))
  end

  defp journal_dir_prepared?(dir) do
    ensure_prepared_dirs_table()
    :ets.member(@prepared_dirs_table, dir)
  end

  defp mark_journal_dir_prepared(dir) do
    ensure_prepared_dirs_table()
    :ets.insert(@prepared_dirs_table, {dir, true})
    :ok
  end

  defp reset_journal_dir(path) do
    ensure_prepared_dirs_table()
    :ets.delete(@prepared_dirs_table, Path.dirname(path))
    :ok
  end

  defp ensure_prepared_dirs_table do
    case :ets.whereis(@prepared_dirs_table) do
      :undefined ->
        try do
          :ets.new(@prepared_dirs_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @prepared_dirs_table
        end

      table ->
        table
    end
  end

  defp read_records(path, _opts) do
    case RawFileIO.read_optional(path, source: :retention_delete_pending_journal_read) do
      {:ok, binary} when is_binary(binary) -> decode_frames(binary, [])
      _missing_or_error -> []
    end
  end

  defp encode_frame(record) do
    payload = :erlang.term_to_binary(record)
    <<byte_size(payload)::32, payload::binary>>
  end

  defp decode_frames(<<size::32, rest::binary>>, acc) when byte_size(rest) >= size do
    <<payload::binary-size(size), tail::binary>> = rest
    decode_frames(tail, maybe_cons(decode_payload(payload), acc))
  end

  defp decode_frames(_tail, acc), do: Enum.reverse(acc)

  defp decode_payload(payload) do
    :erlang.binary_to_term(payload)
  rescue
    _exception -> nil
  end

  defp maybe_cons(nil, acc), do: acc
  defp maybe_cons(record, acc), do: [record | acc]

  defp journal_path(task, volume_key, volume_roots) do
    case volume_root(task, volume_key, volume_roots) do
      nil -> :error
      root -> {:ok, Path.join([root, @dir, @journal_file])}
    end
  end

  defp volume_root(task, volume_key, volume_roots) do
    volume_key = volume_key || Map.get(task, :io_volume_key)

    cond do
      match?({:volume, _id}, volume_key) ->
        {:volume, id} = volume_key
        root_for_volume_id(volume_roots, id)

      is_binary(Map.get(task, :volume_id)) ->
        root_for_volume_id(volume_roots, Map.get(task, :volume_id))

      true ->
        volume_roots
        |> normalize_volume_roots()
        |> root_for_path(task.path)
    end
  end

  defp root_for_volume_id(volume_roots, id) when is_binary(id) and is_list(volume_roots) do
    Enum.find_value(volume_roots, fn
      {^id, root} when is_binary(root) -> expanded_path(root)
      %{id: ^id, root: root} when is_binary(root) -> expanded_path(root)
      _other -> nil
    end)
  end

  defp root_for_volume_id(_volume_roots, _id), do: nil

  defp root_for_path(roots, path) when is_binary(path) do
    expanded = expanded_path(path)

    Enum.find_value(roots, fn {_id, root} ->
      if path_under_root?(expanded, root), do: root, else: nil
    end)
  end

  defp root_for_path(_roots, _path), do: nil

  defp normalize_volume_roots(volume_roots) when is_list(volume_roots) do
    volume_roots
    |> Enum.flat_map(fn
      {id, root} when is_binary(id) and is_binary(root) ->
        [{id, expanded_path(root)}]

      %{id: id, root: root} when is_binary(id) and is_binary(root) ->
        [{id, expanded_path(root)}]

      _other ->
        []
    end)
    |> Enum.uniq_by(fn {id, _root} -> id end)
    |> Enum.sort_by(fn {_id, root} -> -String.length(root) end)
  end

  defp normalize_volume_roots(_volume_roots), do: []

  defp journal_paths(root) when is_binary(root) do
    dir = Path.join(root, @dir)

    case RawFileIO.ls_optional(dir, source: :retention_delete_pending_journal_ls) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&String.ends_with?(&1, ".log"))
        |> Enum.map(&Path.join(dir, &1))
        |> Enum.sort()

      _other ->
        []
    end
  end

  defp normalize_task(%{type: type, path: path} = task)
       when type in @types and is_binary(path) do
    {:ok,
     task
     |> Map.put(:path, expanded_path(path))
     |> Map.put_new(:bytes, :unknown)}
  end

  defp normalize_task(_task), do: :error

  defp task_key(%{type: type, path: path}) when type in @types and is_binary(path),
    do: {type, path}

  defp put_missing_volume_id(task, volume_id) when is_binary(volume_id),
    do: Map.put_new(task, :volume_id, volume_id)

  defp put_missing_volume_id(task, _volume_id), do: task

  defp put_completed_unix_ms(task, updated_unix_ms) when is_integer(updated_unix_ms),
    do: Map.put(task, :delete_completed_unix_ms, updated_unix_ms)

  defp put_completed_unix_ms(task, _updated_unix_ms), do: task

  defp drop_file_tasks_covered_by_dirs(tasks) when is_list(tasks) do
    dir_paths =
      tasks
      |> Enum.flat_map(fn
        %{type: :dir, path: path} when is_binary(path) -> [expanded_path(path)]
        _task -> []
      end)
      |> MapSet.new()

    Enum.reject(tasks, fn
      %{type: :file, path: path} when is_binary(path) ->
        path
        |> file_covering_dirs()
        |> Enum.any?(&MapSet.member?(dir_paths, &1))

      _task ->
        false
    end)
  end

  defp sort_replay_tasks(tasks) do
    Enum.sort_by(tasks, fn
      %{type: :dir, path: path} -> {0, path}
      %{type: :indexed_dir, path: path} -> {1, path}
      %{type: :empty_dir, path: path} -> {2, path}
      %{type: :file, path: path} -> {3, path}
      %{path: path} -> {4, path}
      _task -> {5, ""}
    end)
  end

  defp file_covering_dirs(path) when is_binary(path) do
    path
    |> expanded_path()
    |> Path.dirname()
    |> Stream.iterate(&Path.dirname/1)
    |> Enum.reduce_while([], fn
      "/", acc -> {:halt, ["/" | acc]}
      ".", acc -> {:halt, acc}
      dir, acc -> {:cont, [dir | acc]}
    end)
    |> Enum.reverse()
  end

  defp path_under_root?(path, root), do: path == root or String.starts_with?(path, root <> "/")

  defp expanded_path(path) when is_binary(path) do
    if absolute_clean_path?(path), do: path, else: Path.expand(path)
  end

  defp absolute_clean_path?("/"), do: true

  defp absolute_clean_path?(path) do
    String.starts_with?(path, "/") and
      not String.contains?(path, "//") and
      not String.contains?(path, "/./") and
      not String.contains?(path, "/../") and
      not String.ends_with?(path, "/.") and
      not String.ends_with?(path, "/..")
  end

  defp reason_text(nil), do: nil
  defp reason_text(reason), do: inspect(reason)

  defp now_unix_ms, do: System.system_time(:millisecond)

  defp merge_replay_stats(left, right) do
    %{
      left
      | volumes: left.volumes + right.volumes,
        records: left.records + right.records,
        recoveredTasks: left.recoveredTasks + right.recoveredTasks,
        recoveredCompletedTasks: left.recoveredCompletedTasks + right.recoveredCompletedTasks,
        compacted: left.compacted + right.compacted,
        errors: left.errors + right.errors,
        tasks: left.tasks ++ right.tasks,
        completedTasks: left.completedTasks ++ right.completedTasks
    }
  end

  defp empty_replay_stats(enabled?) do
    %{
      enabled: enabled?,
      volumes: 0,
      records: 0,
      recoveredTasks: 0,
      recoveredCompletedTasks: 0,
      compacted: 0,
      errors: 0,
      tasks: [],
      completedTasks: []
    }
  end

  defp enabled?(opts) do
    Keyword.get_lazy(opts, :retention_delete_pending_journal, fn ->
      RuntimeEnv.app_env_bool(:retention_delete_pending_journal_enabled, true)
    end)
  end

  defp completed_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:completed_ttl_ms, fn ->
      RuntimeEnv.app_env_int(
        :retention_delete_pending_journal_completed_ttl_ms,
        @default_completed_ttl_ms,
        0
      )
    end)
    |> normalize_int(@default_completed_ttl_ms, 0)
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> max(int, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp io_opts(path, opts) do
    source = Keyword.get(opts, :source, :retention_delete_pending_journal)
    [source: source, path: path]
  end
end
