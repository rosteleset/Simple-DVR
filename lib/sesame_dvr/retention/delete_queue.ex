defmodule SesameDvr.Retention.DeleteQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Retention.IndexMutationQueue

  # Retention first removes entries from indexes, then this queue removes the
  # physical files. Dense nodes with sub-hour retention can enqueue thousands of
  # already-expired segments in one pass; these defaults keep normal drain work
  # paced while switching to a shorter cadence before the backlog can fill the
  # DVR volume. Directory deletes are capped separately below: one rm_rf(hour)
  # task can touch hundreds of metadata entries, so counting it as one generic
  # op makes retention compete too aggressively with ingest writes.
  @default_drain_interval_ms 15_000
  @default_max_ops_per_drain 5_000
  @default_max_dirs_per_drain 256
  @default_max_dirs_per_worker 16
  @default_max_drain_ms 2_000
  @default_max_workers 1
  @default_max_tasks_per_worker 256
  # A thousand queued deletes on a 1000-stream node is already a full retention
  # backlog, not a small tail. Keep per-drain caps below to protect ingest, but
  # wake up faster so stale/missing hour-dir cleanup does not starve the planner.
  @default_fast_drain_pending 1_000
  @default_fast_drain_interval_ms 3_000
  @default_volume_refresh_interval_ms 5_000
  @default_completed_cache_ttl_ms 60 * 60 * 1_000
  @default_completed_cache_max 200_000
  @default_recent_cache_ttl_ms 5 * 60 * 1_000
  @default_recent_cache_max 300_000
  @stats_cache_table :sesame_dvr_retention_delete_queue_stats_cache

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def pid, do: Process.whereis(__MODULE__)

  def enqueue_file(path, bytes \\ :unknown) when is_binary(path) do
    enqueue(%{type: :file, path: path, bytes: bytes})
  end

  def enqueue_dir(path, bytes \\ :unknown) when is_binary(path) do
    enqueue(%{type: :dir, path: path, bytes: bytes})
  end

  def enqueue(%{path: path} = task) when is_binary(path) do
    case pid() do
      nil ->
        {:error, :not_running}

      pid ->
        GenServer.cast(pid, {:enqueue, normalize_task(task)})
        :ok
    end
  end

  def enqueue_many(tasks) when is_list(tasks) do
    tasks = Enum.filter(tasks, &valid_task?/1)

    case {tasks, pid()} do
      {[], _pid} ->
        :ok

      {_tasks, nil} ->
        {:error, :not_running}

      {tasks, pid} ->
        GenServer.cast(pid, {:enqueue_many, tasks})
        :ok
    end
  end

  def flush(timeout \\ 60_000) do
    case pid() do
      nil -> :ok
      pid -> GenServer.call(pid, :flush, timeout)
    end
  end

  def stats(timeout \\ 5_000), do: stats_for(__MODULE__, timeout)

  def stats_for(name, timeout \\ 5_000) when is_atom(name) do
    case Process.whereis(name) do
      nil -> cached_or_unavailable_stats(name, :not_running, false)
      pid -> GenServer.call(pid, :stats, timeout)
    end
  catch
    :exit, _reason -> cached_or_unavailable_stats(name, :timeout, true)
  end

  @impl true
  def init(opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    {max_workers, max_workers_source, volume_roots} = max_workers_option(opts)
    now_ms = System.monotonic_time(:millisecond)

    state =
      %{
        tasks: %{},
        volume_queues: %{},
        volume_order: :queue.new(),
        queued_volume_keys: MapSet.new(),
        queued_keys: MapSet.new(),
        file_parent_dirs: %{},
        file_keys_by_parent_dir: %{},
        task_volumes: %{},
        timer_ref: nil,
        timer_mode: nil,
        drain_budget: nil,
        inflight: %{},
        worker_monitors: %{},
        flush_waiters: [],
        delete_fun: Keyword.get(opts, :delete_fun, &delete_task/1),
        index_feedback_fun: Keyword.get(opts, :index_feedback_fun, &IndexMutationQueue.enqueue/1),
        completed_keys: %{},
        completed_order: :queue.new(),
        recent_keys: %{},
        recent_order: :queue.new(),
        completed_cache_ttl_ms:
          option_ms(
            opts,
            :completed_cache_ttl_ms,
            :retention_delete_queue_completed_cache_ttl_ms,
            @default_completed_cache_ttl_ms,
            0
          ),
        completed_cache_max:
          option_int(
            opts,
            :completed_cache_max,
            :retention_delete_queue_completed_cache_max,
            @default_completed_cache_max,
            0
          ),
        recent_cache_ttl_ms:
          option_ms(
            opts,
            :recent_cache_ttl_ms,
            :retention_delete_queue_recent_cache_ttl_ms,
            @default_recent_cache_ttl_ms,
            0
          ),
        recent_cache_max:
          option_int(
            opts,
            :recent_cache_max,
            :retention_delete_queue_recent_cache_max,
            @default_recent_cache_max,
            0
          ),
        volume_roots: volume_roots,
        volume_roots_refreshed_ms: now_ms,
        volume_refresh_interval_ms:
          option_ms(
            opts,
            :volume_refresh_interval_ms,
            :retention_delete_queue_volume_refresh_interval_ms,
            @default_volume_refresh_interval_ms,
            0
          ),
        drain_interval_ms:
          option_ms(
            opts,
            :drain_interval_ms,
            :retention_delete_queue_drain_interval_ms,
            @default_drain_interval_ms,
            1
          ),
        max_ops_per_drain:
          option_int(
            opts,
            :max_ops_per_drain,
            :retention_delete_queue_max_ops_per_drain,
            @default_max_ops_per_drain,
            1
          ),
        max_dirs_per_drain:
          option_int(
            opts,
            :max_dirs_per_drain,
            :retention_delete_queue_max_dirs_per_drain,
            @default_max_dirs_per_drain,
            1
          ),
        max_dirs_per_worker:
          option_int(
            opts,
            :max_dirs_per_worker,
            :retention_delete_queue_max_dirs_per_worker,
            @default_max_dirs_per_worker,
            1
          ),
        max_drain_ms:
          option_int(
            opts,
            :max_drain_ms,
            :retention_delete_queue_max_drain_ms,
            @default_max_drain_ms,
            0
          ),
        max_workers: max_workers,
        max_workers_source: max_workers_source,
        max_tasks_per_worker:
          option_int(
            opts,
            :max_tasks_per_worker,
            :retention_delete_queue_max_tasks_per_worker,
            @default_max_tasks_per_worker,
            1
          ),
        fast_drain_pending:
          option_int(
            opts,
            :fast_drain_pending,
            :retention_delete_queue_fast_drain_pending,
            @default_fast_drain_pending,
            1
          ),
        fast_drain_interval_ms:
          option_ms(
            opts,
            :fast_drain_interval_ms,
            :retention_delete_queue_fast_drain_interval_ms,
            @default_fast_drain_interval_ms,
            1
          ),
        deleted_files: 0,
        deleted_dirs: 0,
        deleted_bytes: 0,
        missing_files: 0,
        missing_dirs: 0,
        enqueued_files: 0,
        enqueued_dirs: 0,
        enqueued_bytes: 0,
        skipped_completed: 0,
        skipped_recent: 0,
        skipped_covered_files: 0,
        missing_dir_index_enqueues: 0,
        missing_dir_index_errors: 0,
        missing_dir_index_skipped: 0,
        retries: 0,
        failures: 0,
        stats_cache_key: name
      }

    put_cached_stats(state)

    {:ok, state}
  end

  @impl true
  def handle_cast({:enqueue, task}, state) do
    {:noreply, state |> prune_delete_caches() |> enqueue_task(task) |> schedule_drain()}
  end

  @impl true
  def handle_cast({:enqueue_many, tasks}, state) when is_list(tasks) do
    state =
      state
      |> prune_delete_caches()
      |> then(fn state ->
        Enum.reduce(tasks, state, fn task, state ->
          enqueue_task(state, normalize_task(task))
        end)
      end)

    {:noreply, schedule_drain(state)}
  end

  @impl true
  def handle_call(:flush, from, state) do
    {reply, state} =
      state
      |> cancel_timer()
      |> drain_all()

    cond do
      reply != :ok ->
        {:reply, reply, state}

      map_size(state.inflight) == 0 ->
        {:reply, :ok, state}

      true ->
        {:noreply, %{state | flush_waiters: [from | state.flush_waiters]}}
    end
  end

  def handle_call(:stats, _from, state) do
    state = refresh_storage_volume_limits(state)
    stats = stats_snapshot(state)
    put_cached_stats(state, stats)
    {:reply, stats, state}
  end

  defp stats_snapshot(state) do
    queued = map_size(state.tasks)
    active_workers = map_size(state.inflight)
    active_tasks = inflight_task_count(state)
    active_volume_count = state |> inflight_volume_keys() |> MapSet.size()
    queued_volume_count = map_size(state.volume_queues)
    queued_task_stats = queued_task_stats(state.tasks)

    %{
      running: true,
      stale: false,
      pending: queued + active_tasks,
      drainIntervalMs: state.drain_interval_ms,
      fastDrainPending: state.fast_drain_pending,
      fastDrainIntervalMs: state.fast_drain_interval_ms,
      maxOpsPerDrain: state.max_ops_per_drain,
      maxDirsPerDrain: state.max_dirs_per_drain,
      maxDirsPerWorker: state.max_dirs_per_worker,
      maxDrainMs: state.max_drain_ms,
      maxWorkers: state.max_workers,
      maxWorkersSource: Atom.to_string(state.max_workers_source),
      maxTasksPerWorker: state.max_tasks_per_worker,
      volumeRefreshIntervalMs: state.volume_refresh_interval_ms,
      activeDeletes: active_workers,
      activeDeleteTasks: active_tasks,
      activeVolumeCount: active_volume_count,
      queuedVolumeCount: queued_volume_count,
      pendingVolumeCount: pending_volume_count(state),
      queuedDeletes: queued,
      queuedFiles: queued_task_stats.files,
      queuedDirs: queued_task_stats.dirs,
      queuedUnknownDirs: queued_task_stats.unknown_dirs,
      queuedKnownBytes: queued_task_stats.known_bytes,
      enqueuedFiles: state.enqueued_files,
      enqueuedDirs: state.enqueued_dirs,
      enqueuedBytes: state.enqueued_bytes,
      deletedFiles: state.deleted_files,
      deletedDirs: state.deleted_dirs,
      deletedBytes: state.deleted_bytes,
      missingFiles: state.missing_files,
      missingDirs: state.missing_dirs,
      missingDirIndexEnqueues: state.missing_dir_index_enqueues,
      missingDirIndexErrors: state.missing_dir_index_errors,
      missingDirIndexSkipped: state.missing_dir_index_skipped,
      skippedCompleted: state.skipped_completed,
      skippedRecent: state.skipped_recent,
      skippedCoveredFiles: state.skipped_covered_files,
      completedCacheSize: map_size(state.completed_keys),
      completedCacheTtlMs: state.completed_cache_ttl_ms,
      completedCacheMax: state.completed_cache_max,
      recentCacheSize: map_size(state.recent_keys),
      recentCacheTtlMs: state.recent_cache_ttl_ms,
      recentCacheMax: state.recent_cache_max,
      retries: state.retries,
      failures: state.failures,
      cachedAtUnixMs: System.system_time(:millisecond)
    }
  end

  defp put_cached_stats(%{stats_cache_key: _cache_key} = state) do
    put_cached_stats(state, stats_snapshot(state))
  end

  defp put_cached_stats(%{stats_cache_key: cache_key}, stats) do
    cache_key
    |> stats_cache_key()
    |> put_stats_cache(stats)
  end

  defp cached_or_unavailable_stats(name, reason, running?) do
    case get_cached_stats(stats_cache_key(name)) do
      %{} = stats ->
        stats
        |> Map.put(:running, running?)
        |> Map.put(:stale, true)
        |> Map.put(:error, reason)

      nil ->
        %{
          running: false,
          stale: true,
          pending: 0,
          queuedDeletes: 0,
          activeDeletes: 0,
          activeDeleteTasks: 0,
          error: reason,
          cachedAtUnixMs: System.system_time(:millisecond)
        }
    end
  end

  defp stats_cache_key(name) when is_atom(name), do: name

  defp put_stats_cache(cache_key, stats) do
    table = ensure_stats_cache_table()
    :ets.insert(table, {cache_key, stats})
    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp get_cached_stats(cache_key) do
    table = ensure_stats_cache_table()

    case :ets.lookup(table, cache_key) do
      [{^cache_key, stats}] when is_map(stats) -> stats
      _miss -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp ensure_stats_cache_table do
    case :ets.whereis(@stats_cache_table) do
      :undefined ->
        :ets.new(@stats_cache_table, [
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

      _table ->
        @stats_cache_table
    end
  rescue
    ArgumentError -> @stats_cache_table
  end

  @impl true
  def handle_info(:drain, state) do
    state =
      state
      |> refresh_storage_volume_limits()
      |> Map.merge(%{timer_ref: nil, timer_mode: nil, drain_budget: new_drain_budget(state)})
      |> dispatch_workers()

    {:noreply, state, :hibernate}
  end

  def handle_info({:delete_done, ref, result}, state) do
    state =
      case pop_inflight(state, ref) do
        {nil, state} ->
          state

        {{tasks, monitor_ref}, state} ->
          Process.demonitor(monitor_ref, [:flush])

          {state, action} = apply_worker_result(state, tasks, result)

          state
          |> maybe_reply_flush_waiters()
          |> after_worker_action(action)
      end

    {:noreply, state}
  end

  def handle_info({:DOWN, _monitor_ref, :process, _pid, :normal}, state), do: {:noreply, state}

  def handle_info({:DOWN, monitor_ref, :process, _pid, reason}, state) do
    {ref, worker_monitors} = Map.pop(state.worker_monitors, monitor_ref)
    state = %{state | worker_monitors: worker_monitors}

    state =
      case pop_inflight(state, ref, demonitor?: false) do
        {nil, state} ->
          state

        {{tasks, _monitor_ref}, state} ->
          Logger.warning(
            "retention delete queue worker crashed tasks=#{length(tasks)} reason=#{inspect(reason)}"
          )

          state
          |> Map.update!(:failures, &(&1 + 1))
          |> enqueue_failed_tasks(tasks)
          |> maybe_reply_flush_waiters()
          |> after_worker_action(:retry_later)
      end

    {:noreply, state}
  end

  defp enqueue_task(state, task, opts \\ [])

  defp enqueue_task(state, %{type: type, path: path} = task, opts) when type in [:file, :dir] do
    key = task_key(type, path)
    task = Map.put(task, :path, elem(key, 1))
    count_metrics? = Keyword.get(opts, :count_metrics?, true)
    ignore_recent? = Keyword.get(opts, :ignore_recent?, false)
    existing = Map.get(state.tasks, key)

    cond do
      completed_key?(state, key) ->
        Map.update!(state, :skipped_completed, &(&1 + 1))

      is_nil(existing) and not ignore_recent? and recent_key?(state, key) ->
        Map.update!(state, :skipped_recent, &(&1 + 1))

      type == :file and file_covered_by_dir_delete?(state, elem(key, 1), expanded?: true) ->
        Map.update!(state, :skipped_covered_files, &(&1 + 1))

      true ->
        {tasks, metrics_delta} =
          case existing do
            nil ->
              {Map.put(state.tasks, key, task), new_task_metrics_delta(task)}

            existing ->
              merged = merge_task(existing, task)
              {Map.put(state.tasks, key, merged), merged_task_metrics_delta(existing, merged)}
          end

        state =
          if count_metrics? do
            apply_enqueue_metrics(%{state | tasks: tasks}, type, metrics_delta)
          else
            %{state | tasks: tasks}
          end
          |> maybe_put_recent_key(key, existing)
          |> put_task_indexes(key)

        state =
          if MapSet.member?(state.queued_keys, key) do
            state
          else
            volume_key = volume_key(task, state)

            %{
              state
              | queued_keys: MapSet.put(state.queued_keys, key),
                task_volumes: Map.put(state.task_volumes, key, volume_key)
            }
            |> enqueue_volume_task(volume_key, key, :back)
          end

        if type == :dir,
          do: drop_child_file_tasks(state, elem(key, 1), expanded?: true),
          else: state
    end
  end

  defp merge_task(existing, task) do
    Map.merge(existing, task, fn
      :bytes, left, right -> merge_bytes(left, right)
      _key, _left, right -> right
    end)
  end

  defp new_task_metrics_delta(task), do: task_bytes(task)

  defp merged_task_metrics_delta(existing, merged) do
    {:bytes_only, max(task_bytes(merged) - task_bytes(existing), 0)}
  end

  defp task_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp task_bytes(_task), do: 0

  defp apply_enqueue_metrics(state, _type, {:bytes_only, bytes}) do
    DiskFlowMetrics.record_retention_logical_delete_bytes(bytes)
    Map.update!(state, :enqueued_bytes, &(&1 + bytes))
  end

  defp apply_enqueue_metrics(state, type, bytes) when is_integer(bytes) do
    DiskFlowMetrics.record_retention_logical_delete(bytes)

    state
    |> Map.update!(enqueue_count_key(type), &(&1 + 1))
    |> Map.update!(:enqueued_bytes, &(&1 + bytes))
  end

  defp enqueue_count_key(:file), do: :enqueued_files
  defp enqueue_count_key(:dir), do: :enqueued_dirs

  defp file_covered_by_dir_delete?(state, path, opts) when is_binary(path) do
    path
    |> file_covering_dirs(opts)
    |> Enum.any?(fn dir_path ->
      dir_key = {:dir, dir_path}

      completed_key?(state, dir_key) or recent_key?(state, dir_key) or
        Map.has_key?(state.tasks, dir_key)
    end)
  end

  defp put_task_indexes(state, {:file, path} = key) do
    parent_dirs = file_covering_dirs(path, expanded?: true)

    state
    |> remove_task_indexes(key)
    |> then(fn state ->
      keys_by_parent_dir =
        Enum.reduce(parent_dirs, state.file_keys_by_parent_dir, fn dir_path, acc ->
          Map.update(acc, dir_path, MapSet.new([key]), &MapSet.put(&1, key))
        end)

      %{
        state
        | file_parent_dirs: Map.put(state.file_parent_dirs, key, parent_dirs),
          file_keys_by_parent_dir: keys_by_parent_dir
      }
    end)
  end

  defp put_task_indexes(state, _key), do: state

  defp remove_task_indexes(state, {:file, _path} = key) do
    parent_dirs = Map.get(state.file_parent_dirs, key, [])

    keys_by_parent_dir =
      Enum.reduce(parent_dirs, state.file_keys_by_parent_dir, fn dir_path, acc ->
        case Map.get(acc, dir_path) do
          nil ->
            acc

          keys ->
            keys = MapSet.delete(keys, key)

            if MapSet.size(keys) == 0,
              do: Map.delete(acc, dir_path),
              else: Map.put(acc, dir_path, keys)
        end
      end)

    %{
      state
      | file_parent_dirs: Map.delete(state.file_parent_dirs, key),
        file_keys_by_parent_dir: keys_by_parent_dir
    }
  end

  defp remove_task_indexes(state, _key), do: state

  defp drop_child_file_tasks(state, dir_path, opts) when is_binary(dir_path) do
    dir_path = if Keyword.get(opts, :expanded?, false), do: dir_path, else: Path.expand(dir_path)
    keys = Map.get(state.file_keys_by_parent_dir, dir_path, MapSet.new())

    Enum.reduce(keys, state, fn key, state ->
      if Map.has_key?(state.tasks, key) do
        state
        |> remove_queued_task_key(key)
        |> Map.update!(:skipped_covered_files, &(&1 + 1))
      else
        remove_task_indexes(state, key)
      end
    end)
  end

  defp remove_queued_task_key(state, key) do
    %{
      state
      | tasks: Map.delete(state.tasks, key),
        queued_keys: MapSet.delete(state.queued_keys, key),
        task_volumes: Map.delete(state.task_volumes, key)
    }
    |> remove_task_indexes(key)
  end

  defp file_covering_dirs(path, opts) when is_binary(path) do
    path = if Keyword.get(opts, :expanded?, false), do: path, else: Path.expand(path)
    parent = Path.dirname(path)

    [parent | preview_parent_dirs(parent)]
    |> Enum.reject(&(&1 in ["", ".", path]))
    |> Enum.uniq()
  end

  defp preview_parent_dirs(parent) do
    if Path.basename(parent) == ".previews" do
      [Path.dirname(parent)]
    else
      []
    end
  end

  defp merge_bytes(left, right) when is_integer(left) and left > 0 do
    if is_integer(right) and right > left, do: right, else: left
  end

  defp merge_bytes(_left, right), do: right

  defp drain_all(state) do
    # Synchronous flush is an operator/test escape hatch: it should drain the
    # current backlog regardless of the periodic batch cap, but it must not
    # rewrite the steady-state limit used by background retention drains.
    max_ops_per_drain = state.max_ops_per_drain
    max_dirs_per_drain = state.max_dirs_per_drain

    state = %{
      state
      | max_ops_per_drain: max(map_size(state.tasks), 1),
        max_dirs_per_drain: max(pending_dir_count(state), 1)
    }

    case drain_once(state) do
      {:ok, state} ->
        state = restore_drain_limits(state, max_ops_per_drain, max_dirs_per_drain)

        if map_size(state.tasks) == 0, do: {:ok, state}, else: drain_all(state)

      {{:error, _reason} = error, state} ->
        state = restore_drain_limits(state, max_ops_per_drain, max_dirs_per_drain)
        {error, state}
    end
  end

  defp drain_once(state) do
    drain_next(
      state,
      %{ops: state.max_ops_per_drain, dirs: state.max_dirs_per_drain},
      System.monotonic_time(:millisecond),
      :ok
    )
  end

  defp dispatch_workers(state) do
    state = refresh_storage_volume_limits(state)
    available = max(state.max_workers - map_size(state.inflight), 0)
    state |> dispatch_next(available) |> finish_drain_batch()
  end

  defp dispatch_next(state, available) when available <= 0, do: state
  defp dispatch_next(%{drain_budget: nil} = state, _available), do: state

  defp dispatch_next(%{drain_budget: %{ops: remaining}} = state, _available)
       when remaining <= 0,
       do: state

  defp dispatch_next(%{drain_budget: budget} = state, available) do
    busy_volume_keys = inflight_volume_keys(state)

    case pop_dispatchable_task(state, busy_volume_keys) do
      {:empty, state} ->
        state

      {:blocked, state} ->
        state

      {task, state} ->
        if dir_budget_exhausted?(task, budget) do
          state
          |> put_front_task(task)
          |> exhaust_drain_budget()
        else
          task_volume_key = volume_key(task, state)
          budget = consume_budget(task, state.drain_budget)
          {tasks, state, budget} = pop_worker_batch(state, [task], budget, task_volume_key)
          state = enqueue_volume_if_pending(state, task_volume_key)

          case start_delete_worker(tasks, state.delete_fun) do
            {:ok, ref, _pid, monitor_ref} ->
              state =
                %{
                  state
                  | drain_budget: budget,
                    inflight: Map.put(state.inflight, ref, {tasks, monitor_ref}),
                    worker_monitors: Map.put(state.worker_monitors, monitor_ref, ref)
                }

              dispatch_next(state, available - 1)

            {:error, reason} ->
              Logger.warning(
                "retention delete queue failed to start worker tasks=#{length(tasks)} reason=#{inspect(reason)}"
              )

              state
              |> Map.update!(:failures, &(&1 + 1))
              |> enqueue_failed_tasks(tasks)
              |> exhaust_drain_budget()
          end
        end
    end
  end

  defp new_drain_budget(state) do
    %{ops: state.max_ops_per_drain, dirs: state.max_dirs_per_drain}
  end

  defp exhaust_drain_budget(%{drain_budget: nil} = state), do: state

  defp exhaust_drain_budget(%{drain_budget: budget} = state) do
    %{state | drain_budget: %{budget | ops: 0}}
  end

  defp finish_drain_batch(state) do
    cond do
      map_size(state.tasks) == 0 and map_size(state.inflight) == 0 ->
        %{state | drain_budget: nil}

      map_size(state.tasks) > 0 and map_size(state.inflight) == 0 and
          drain_budget_exhausted?(state) ->
        state
        |> Map.put(:drain_budget, nil)
        |> schedule_drain()

      true ->
        state
    end
  end

  defp drain_budget_exhausted?(%{drain_budget: nil}), do: true
  defp drain_budget_exhausted?(%{drain_budget: %{ops: ops}}) when ops <= 0, do: true
  defp drain_budget_exhausted?(_state), do: false

  defp start_delete_worker(tasks, delete_fun) when is_list(tasks) and tasks != [] do
    parent = self()
    ref = make_ref()

    {pid, monitor_ref} =
      spawn_monitor(fn ->
        send(parent, {:delete_done, ref, delete_tasks(tasks, delete_fun)})
      end)

    {:ok, ref, pid, monitor_ref}
  rescue
    exception -> {:error, exception}
  end

  defp delete_tasks(tasks, delete_fun) do
    if default_delete_fun?(delete_fun) and batch_file_tasks?(tasks) do
      delete_file_tasks_batch(tasks)
    else
      delete_tasks_individually(tasks, delete_fun)
    end
  end

  defp delete_tasks_individually(tasks, delete_fun) do
    {:batch,
     Enum.map(tasks, fn task ->
       result =
         try do
           delete_fun.(task)
         catch
           kind, reason -> {:error, {kind, reason}}
         end

       {task, result}
     end)}
  end

  defp default_delete_fun?(fun) when is_function(fun, 1) do
    info = :erlang.fun_info(fun)

    Keyword.get(info, :module) == __MODULE__ and Keyword.get(info, :name) == :delete_task and
      Keyword.get(info, :arity) == 1
  end

  defp default_delete_fun?(_fun), do: false

  defp batch_file_tasks?(tasks) when is_list(tasks) do
    Enum.all?(tasks, &match?(%{type: :file, path: path} when is_binary(path), &1))
  end

  defp delete_file_tasks_batch(tasks) do
    case rm_files_without_listing(tasks) do
      {:ok, counters_by_path} ->
        {:batch, Enum.map(tasks, &{&1, {:ok, Map.fetch!(counters_by_path, &1.path)}})}

      {:error, _reason} ->
        delete_tasks_individually(tasks, &delete_task/1)
    end
  end

  defp pop_inflight(state, ref, opts \\ []) do
    case Map.pop(state.inflight, ref) do
      {nil, inflight} ->
        {nil, %{state | inflight: inflight}}

      {{_tasks, monitor_ref} = value, inflight} ->
        worker_monitors =
          if Keyword.get(opts, :demonitor?, true) do
            Map.delete(state.worker_monitors, monitor_ref)
          else
            state.worker_monitors
          end

        {value, %{state | inflight: inflight, worker_monitors: worker_monitors}}
    end
  end

  defp apply_worker_result(state, task, {:ok, counters}) do
    {apply_successful_delete(state, task, counters), :dispatch}
  end

  defp apply_worker_result(state, _tasks, {:batch, results}) do
    {state, failed_count} =
      Enum.reduce(results, {state, 0}, fn
        {task, {:ok, counters}}, {state, failed_count} ->
          {apply_successful_delete(state, task, counters), failed_count}

        {task, {:error, reason}}, {state, failed_count} ->
          Logger.warning(
            "retention delete queue failed path=#{task.path} reason=#{inspect(reason)}"
          )

          {
            state
            |> Map.update!(:failures, &(&1 + 1))
            |> enqueue_failed_task(task),
            failed_count + 1
          }
      end)

    action =
      cond do
        map_size(state.tasks) == 0 ->
          :retry_later

        failed_count > 0 and map_size(state.tasks) <= failed_count ->
          :retry_later

        true ->
          :dispatch
      end

    {state, action}
  end

  defp apply_worker_result(state, task, {:error, reason}) do
    Logger.warning("retention delete queue failed path=#{task.path} reason=#{inspect(reason)}")

    state =
      state
      |> Map.update!(:failures, &(&1 + 1))
      |> enqueue_failed_task(task)

    action = if map_size(state.tasks) > 1, do: :dispatch, else: :retry_later
    {state, action}
  end

  defp enqueue_failed_task(state, task) do
    state
    |> Map.update!(:retries, &(&1 + 1))
    |> enqueue_task(task, count_metrics?: false, ignore_recent?: true)
  end

  defp enqueue_failed_tasks(state, tasks) when is_list(tasks) do
    Enum.reduce(tasks, state, &enqueue_failed_task(&2, &1))
  end

  defp task_key(type, path), do: {type, Path.expand(path)}

  defp after_worker_action(state, :dispatch), do: dispatch_workers(state)

  defp after_worker_action(state, :retry_later) do
    if map_size(state.tasks) > 0 and map_size(state.inflight) == 0 do
      state
      |> Map.put(:drain_budget, nil)
      |> schedule_drain()
    else
      state
    end
  end

  defp maybe_reply_flush_waiters(%{flush_waiters: []} = state), do: state

  defp maybe_reply_flush_waiters(state) do
    if map_size(state.tasks) == 0 and map_size(state.inflight) == 0 do
      Enum.each(state.flush_waiters, &GenServer.reply(&1, :ok))
      %{state | flush_waiters: []}
    else
      state
    end
  end

  defp drain_next(state, %{ops: remaining}, _started_ms, reply) when remaining <= 0,
    do: {reply, state}

  defp drain_next(state, budget, started_ms, reply) do
    if drain_time_exhausted?(started_ms, state.max_drain_ms) do
      {reply, state}
    else
      case pop_task(state) do
        {:empty, state} ->
          {reply, state}

        {task, state} ->
          if dir_budget_exhausted?(task, budget) do
            {reply, put_front_task(state, task)}
          else
            case delete_task(task) do
              {:ok, counters} ->
                state = apply_successful_delete(state, task, counters)
                drain_next(state, consume_budget(task, budget), started_ms, :ok)

              {:error, reason} ->
                Logger.warning(
                  "retention delete queue failed path=#{task.path} reason=#{inspect(reason)}"
                )

                state =
                  state
                  |> Map.update!(:failures, &(&1 + 1))
                  |> enqueue_task(task)

                {{:error, reason}, state}
            end
          end
      end
    end
  end

  defp restore_drain_limits(state, max_ops_per_drain, max_dirs_per_drain) do
    %{state | max_ops_per_drain: max_ops_per_drain, max_dirs_per_drain: max_dirs_per_drain}
  end

  defp dir_budget_exhausted?(%{type: :dir}, %{dirs: remaining}) when remaining <= 0, do: true
  defp dir_budget_exhausted?(_task, _budget), do: false

  defp consume_budget(%{type: :dir}, budget) do
    %{budget | ops: budget.ops - 1, dirs: budget.dirs - 1}
  end

  defp consume_budget(_task, budget), do: %{budget | ops: budget.ops - 1}

  defp pop_worker_batch(state, tasks, budget, volume_key) do
    batch_type = worker_batch_type(tasks)

    cond do
      length(tasks) >= state.max_tasks_per_worker ->
        {Enum.reverse(tasks), state, budget}

      batch_type == :dir and length(tasks) >= state.max_dirs_per_worker ->
        {Enum.reverse(tasks), state, budget}

      budget.ops <= 0 ->
        {Enum.reverse(tasks), state, budget}

      true ->
        case pop_same_volume_task(state, volume_key, budget) do
          {:empty, state} ->
            {Enum.reverse(tasks), state, budget}

          {:blocked, state} ->
            {Enum.reverse(tasks), state, budget}

          {%{type: task_type} = task, state} when task_type != batch_type ->
            # Missing indexed hour directories can arrive in long waves after a
            # catalog repair. Batch dirs with dirs to reduce worker/result
            # churn, but never mix dirs and files: directory rm_rf is the
            # pressure-relief path and must stay ahead of segment-level files.
            {Enum.reverse(tasks), put_front_task(state, task), budget}

          {task, state} ->
            pop_worker_batch(state, [task | tasks], consume_budget(task, budget), volume_key)
        end
    end
  end

  defp worker_batch_type([%{type: type} | _tasks]), do: type
  defp worker_batch_type(_tasks), do: nil

  defp pop_same_volume_task(state, volume_key, budget) do
    case pop_task_from_volume(state, volume_key) do
      {:empty, state} ->
        {:empty, state}

      {task, state} ->
        if dir_budget_exhausted?(task, budget) do
          {:blocked, put_front_task(state, task)}
        else
          {task, state}
        end
    end
  end

  defp pop_task(state) do
    case pop_volume_key(state, MapSet.new()) do
      {:empty, state} ->
        {:empty, state}

      {:blocked, state} ->
        {:empty, state}

      {volume_key, state} ->
        case pop_task_from_volume(state, volume_key) do
          {:empty, state} ->
            pop_task(state)

          {task, state} ->
            {task, enqueue_volume_if_pending(state, volume_key)}
        end
    end
  end

  defp pop_dispatchable_task(state, busy_volume_keys) do
    case pop_volume_key(state, busy_volume_keys) do
      {:empty, state} ->
        {:empty, state}

      {:blocked, state} ->
        {:blocked, state}

      {volume_key, state} ->
        case pop_task_from_volume(state, volume_key) do
          {:empty, state} ->
            pop_dispatchable_task(state, busy_volume_keys)

          {task, state} ->
            {task, state}
        end
    end
  end

  defp pop_volume_key(state, busy_volume_keys) do
    pop_volume_key(state, busy_volume_keys, :queue.len(state.volume_order))
  end

  defp pop_volume_key(state, _busy_volume_keys, remaining) when remaining <= 0,
    do: {:blocked, state}

  defp pop_volume_key(%{volume_order: volume_order} = state, busy_volume_keys, remaining) do
    case :queue.out(volume_order) do
      {:empty, _volume_order} ->
        {:empty, %{state | volume_order: :queue.new(), queued_volume_keys: MapSet.new()}}

      {{:value, volume_key}, volume_order} ->
        state = %{
          state
          | volume_order: volume_order,
            queued_volume_keys: MapSet.delete(state.queued_volume_keys, volume_key)
        }

        cond do
          volume_queue_empty?(state, volume_key) ->
            pop_volume_key(state, busy_volume_keys, remaining - 1)

          MapSet.member?(busy_volume_keys, volume_key) ->
            state
            |> enqueue_volume_if_pending(volume_key)
            |> pop_volume_key(busy_volume_keys, remaining - 1)

          true ->
            {volume_key, state}
        end
    end
  end

  defp pop_task_from_volume(state, volume_key) do
    case pop_volume_queue_key(Map.get(state.volume_queues, volume_key, new_volume_queue())) do
      {:empty, _volume_queue} ->
        {:empty, %{state | volume_queues: Map.delete(state.volume_queues, volume_key)}}

      {{:value, key}, volume_queue} ->
        state = put_volume_queue(state, volume_key, volume_queue)

        state =
          %{
            state
            | queued_keys: MapSet.delete(state.queued_keys, key),
              task_volumes: Map.delete(state.task_volumes, key)
          }
          |> remove_task_indexes(key)

        case Map.pop(state.tasks, key) do
          {nil, tasks} ->
            pop_task_from_volume(%{state | tasks: tasks}, volume_key)

          {task, tasks} ->
            {task, %{state | tasks: tasks}}
        end
    end
  end

  defp put_front_task(state, %{type: type, path: path} = task) when type in [:file, :dir] do
    key = task_key(type, path)
    task = Map.put(task, :path, elem(key, 1))

    if MapSet.member?(state.queued_keys, key) do
      %{state | tasks: Map.update(state.tasks, key, task, &merge_task(&1, task))}
      |> put_task_indexes(key)
    else
      volume_key = volume_key(task, state)

      %{
        state
        | tasks: Map.put(state.tasks, key, task),
          queued_keys: MapSet.put(state.queued_keys, key),
          task_volumes: Map.put(state.task_volumes, key, volume_key)
      }
      |> put_task_indexes(key)
      |> enqueue_volume_task(volume_key, key, :front)
    end
  end

  defp enqueue_volume_task(state, volume_key, key, direction) do
    volume_queue = Map.get(state.volume_queues, volume_key, new_volume_queue())

    # Directory tasks with a byte estimate are still the pressure-relief path:
    # one rm_rf(hour) can free much more than per-segment file deletes. Unknown
    # directory tasks are different. They often come from stale/coarse indexes
    # after catalog repair and may only produce :missing feedback, so they must
    # not sit ahead of known file work or retention appears to delete slowly
    # while it is only reconciling old index entries.
    volume_queue =
      Map.update!(volume_queue, volume_queue_bucket(state, key), fn queue ->
        case direction do
          :front -> :queue.in_r(key, queue)
          _back -> :queue.in(key, queue)
        end
      end)

    state
    |> put_volume_queue(volume_key, volume_queue)
    |> enqueue_volume_if_pending(volume_key, direction)
  end

  defp new_volume_queue do
    %{known_dirs: :queue.new(), files: :queue.new(), unknown_dirs: :queue.new()}
  end

  defp volume_queue_bucket(state, {:dir, _path} = key) do
    case Map.get(state.tasks, key) do
      %{bytes: bytes} when is_integer(bytes) and bytes > 0 -> :known_dirs
      _other -> :unknown_dirs
    end
  end

  defp volume_queue_bucket(_state, {:file, _path}), do: :files

  defp pop_volume_queue_key(volume_queue) do
    case :queue.out(volume_queue.known_dirs) do
      {{:value, _key} = value, known_dirs} ->
        {value, %{volume_queue | known_dirs: known_dirs}}

      {:empty, _known_dirs} ->
        case :queue.out(volume_queue.files) do
          {{:value, _key} = value, files} ->
            {value, %{volume_queue | files: files}}

          {:empty, _files} ->
            case :queue.out(volume_queue.unknown_dirs) do
              {{:value, _key} = value, unknown_dirs} ->
                {value, %{volume_queue | unknown_dirs: unknown_dirs}}

              {:empty, _unknown_dirs} ->
                {:empty, volume_queue}
            end
        end
    end
  end

  defp enqueue_volume_if_pending(state, volume_key, direction \\ :back) do
    cond do
      volume_queue_empty?(state, volume_key) ->
        state

      MapSet.member?(state.queued_volume_keys, volume_key) ->
        state

      direction == :front ->
        %{
          state
          | volume_order: :queue.in_r(volume_key, state.volume_order),
            queued_volume_keys: MapSet.put(state.queued_volume_keys, volume_key)
        }

      true ->
        %{
          state
          | volume_order: :queue.in(volume_key, state.volume_order),
            queued_volume_keys: MapSet.put(state.queued_volume_keys, volume_key)
        }
    end
  end

  defp put_volume_queue(state, volume_key, queue) do
    if volume_queue_empty?(queue) do
      %{state | volume_queues: Map.delete(state.volume_queues, volume_key)}
    else
      %{state | volume_queues: Map.put(state.volume_queues, volume_key, queue)}
    end
  end

  defp volume_queue_empty?(state, volume_key) do
    state.volume_queues
    |> Map.get(volume_key, new_volume_queue())
    |> volume_queue_empty?()
  end

  defp volume_queue_empty?(volume_queue) do
    :queue.is_empty(volume_queue.known_dirs) and :queue.is_empty(volume_queue.files) and
      :queue.is_empty(volume_queue.unknown_dirs)
  end

  defp pending_dir_count(state) do
    Enum.count(state.tasks, fn
      {{:dir, _path}, _task} -> true
      _other -> false
    end)
  end

  defp queued_task_stats(tasks) when is_map(tasks) do
    Enum.reduce(tasks, %{files: 0, dirs: 0, unknown_dirs: 0, known_bytes: 0}, fn
      {{:file, _path}, task}, acc ->
        %{acc | files: acc.files + 1, known_bytes: acc.known_bytes + task_bytes(task)}

      {{:dir, _path}, task}, acc ->
        bytes = task_bytes(task)

        %{
          acc
          | dirs: acc.dirs + 1,
            unknown_dirs: acc.unknown_dirs + if(bytes > 0, do: 0, else: 1),
            known_bytes: acc.known_bytes + bytes
        }

      _other, acc ->
        acc
    end)
  end

  defp drain_time_exhausted?(_started_ms, max_drain_ms)
       when not is_integer(max_drain_ms) or max_drain_ms <= 0 do
    false
  end

  defp drain_time_exhausted?(started_ms, max_drain_ms) do
    # Retention may enqueue thousands of physical deletes at once. Cap each
    # background drain window so cleanup frees space steadily without occupying
    # the filesystem metadata path continuously while ingest is writing.
    System.monotonic_time(:millisecond) - started_ms >= max_drain_ms
  end

  defp inflight_volume_keys(state) do
    state.inflight
    |> Enum.reduce(MapSet.new(), fn {_ref, {task, _monitor_ref}}, acc ->
      task
      |> List.wrap()
      |> Enum.reduce(acc, &MapSet.put(&2, volume_key(&1, state)))
    end)
  end

  defp inflight_task_count(state) do
    Enum.reduce(state.inflight, 0, fn {_ref, {tasks, _monitor_ref}}, acc ->
      acc + length(List.wrap(tasks))
    end)
  end

  defp pending_volume_count(state) do
    state.volume_queues
    |> Map.keys()
    |> MapSet.new()
    |> MapSet.union(inflight_volume_keys(state))
    |> MapSet.size()
  end

  defp volume_key(%{path: path}, %{volume_roots: volume_roots}) do
    expanded_path = Path.expand(path)

    Enum.find_value(volume_roots, {:path, Path.dirname(expanded_path)}, fn {id, root} ->
      if path_under_root?(expanded_path, root), do: {:volume, id}, else: nil
    end)
  end

  defp path_under_root?(path, root) do
    path == root or String.starts_with?(path, root <> "/")
  end

  defp refresh_storage_volume_limits(state) do
    now_ms = System.monotonic_time(:millisecond)

    if volume_refresh_due?(state, now_ms) do
      refresh_storage_volume_limits_now(state, now_ms)
    else
      state
    end
  end

  defp volume_refresh_due?(state, now_ms) do
    interval_ms = Map.get(state, :volume_refresh_interval_ms, @default_volume_refresh_interval_ms)
    refreshed_ms = Map.get(state, :volume_roots_refreshed_ms, 0)

    interval_ms <= 0 or now_ms - refreshed_ms >= interval_ms
  end

  defp refresh_storage_volume_limits_now(%{max_workers_source: :storage_volumes} = state, now_ms) do
    # Delete dispatch needs a stable volume snapshot to keep one physical worker
    # per disk, but reading config and expanding volume roots on every worker
    # completion makes the queue's GenServer show up in BEAM reductions on
    # 1000-stream nodes. A short TTL keeps runtime volume changes visible while
    # avoiding that per-dispatch bookkeeping churn.
    {workers, volume_roots} = storage_volume_worker_defaults()

    %{
      state
      | max_workers: workers,
        volume_roots: volume_roots,
        volume_roots_refreshed_ms: now_ms
    }
  end

  defp refresh_storage_volume_limits_now(state, now_ms) do
    %{
      state
      | volume_roots: storage_volume_roots(),
        volume_roots_refreshed_ms: now_ms
    }
  end

  defp rm_files_without_listing(tasks) when is_list(tasks) do
    rm = System.find_executable("rm")

    cond do
      is_nil(rm) ->
        {:error, :missing_rm}

      Enum.any?(tasks, &unsafe_rm_rf_path?(Path.expand(&1.path))) ->
        {:error, :unsafe_path}

      true ->
        paths = Enum.map(tasks, &Path.expand(&1.path))

        case System.cmd(rm, ["-f", "--" | paths], stderr_to_stdout: true) do
          {_output, 0} ->
            counters =
              tasks
              |> Enum.map(fn task ->
                bytes = file_bytes(task.path, Map.get(task, :bytes))

                {task.path, %{files: 1, dirs: 0, bytes: bytes, missing_files: 0, missing_dirs: 0}}
              end)
              |> Map.new()

            tasks
            |> Enum.reduce(0, fn task, acc ->
              acc + file_bytes(task.path, Map.get(task, :bytes))
            end)
            |> DiskFlowMetrics.record_deleted_bytes()

            {:ok, counters}

          {output, status} ->
            {:error, {:rm_files_failed, status, String.slice(output, 0, 500)}}
        end
    end
  end

  defp delete_task(%{type: :file, path: path, bytes: bytes}) do
    bytes = file_bytes(path, bytes)

    case File.rm(path) do
      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        {:ok, %{files: 1, dirs: 0, bytes: bytes, missing_files: 0, missing_dirs: 0}}

      {:error, :enoent} ->
        {:ok, %{files: 0, dirs: 0, bytes: 0, missing_files: 1, missing_dirs: 0}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp delete_task(%{type: :dir, path: path, bytes: bytes}) do
    bytes = if is_integer(bytes) and bytes > 0, do: bytes, else: 0

    case rm_rf_without_listing(path) do
      :missing ->
        {:ok, %{files: 0, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 1}}

      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        {:ok, %{files: 0, dirs: 1, bytes: bytes, missing_files: 0, missing_dirs: 0}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp rm_rf_without_listing(path) when is_binary(path) do
    expanded = Path.expand(path)

    cond do
      unsafe_rm_rf_path?(expanded) ->
        {:error, :unsafe_path}

      not File.exists?(expanded) ->
        :missing

      rm = System.find_executable("rm") ->
        case System.cmd(rm, ["-rf", "--", expanded], stderr_to_stdout: true) do
          {_output, 0} -> :ok
          {output, status} -> {:error, {:rm_rf_failed, status, String.slice(output, 0, 500)}}
        end

      true ->
        case File.rm_rf(expanded) do
          {:ok, []} -> :missing
          {:ok, _deleted} -> :ok
          {:error, reason, _path} -> {:error, reason}
        end
    end
  end

  defp unsafe_rm_rf_path?("/"), do: true
  defp unsafe_rm_rf_path?(path) when path in ["", ".", ".."], do: true
  defp unsafe_rm_rf_path?(_path), do: false

  defp apply_successful_delete(state, task, counters) do
    state
    |> maybe_enqueue_missing_dir_index_tombstone(task, counters)
    |> maybe_drop_child_file_tasks_after_dir_delete(task, counters)
    |> apply_delete_counters(counters)
    |> put_completed_key(task)
  end

  defp maybe_drop_child_file_tasks_after_dir_delete(state, %{type: :dir, path: path}, counters) do
    if Map.get(counters, :dirs, 0) > 0 or Map.get(counters, :missing_dirs, 0) > 0 do
      drop_child_file_tasks(state, path, expanded?: true)
    else
      state
    end
  end

  defp maybe_drop_child_file_tasks_after_dir_delete(state, _task, _counters), do: state

  defp maybe_enqueue_missing_dir_index_tombstone(state, %{type: :dir} = task, counters) do
    if Map.get(counters, :missing_dirs, 0) > 0 do
      case missing_hour_dir_index_change(task, state) do
        {:ok, change} ->
          case state.index_feedback_fun.([change]) do
            :ok ->
              Map.update!(state, :missing_dir_index_enqueues, &(&1 + 1))

            {:error, reason} ->
              Logger.warning(
                "retention delete queue failed to enqueue missing-dir index tombstone path=#{task.path} reason=#{inspect(reason)}"
              )

              Map.update!(state, :missing_dir_index_errors, &(&1 + 1))

            other ->
              Logger.warning(
                "retention delete queue got unexpected missing-dir index tombstone result path=#{task.path} result=#{inspect(other)}"
              )

              Map.update!(state, :missing_dir_index_errors, &(&1 + 1))
          end

        :ignore ->
          Map.update!(state, :missing_dir_index_skipped, &(&1 + 1))
      end
    else
      state
    end
  end

  defp maybe_enqueue_missing_dir_index_tombstone(state, _task, _counters), do: state

  defp missing_hour_dir_index_change(%{path: path}, %{volume_roots: volume_roots})
       when is_binary(path) do
    expanded = Path.expand(path)

    Enum.find_value(volume_roots, :ignore, fn {volume_id, root} ->
      expanded_root = Path.expand(root)
      segments_root = Path.join(expanded_root, "segments")

      if path_under_root?(expanded, segments_root) do
        expanded
        |> Path.relative_to(segments_root)
        |> Path.split()
        |> missing_hour_dir_index_change_for_parts(volume_id, expanded_root)
      else
        nil
      end
    end)
  end

  defp missing_hour_dir_index_change(_task, _state), do: :ignore

  defp missing_hour_dir_index_change_for_parts(parts, volume_id, root) when length(parts) >= 5 do
    {camera_parts, hour_parts} = Enum.split(parts, length(parts) - 4)

    cond do
      camera_parts == [] ->
        :ignore

      not valid_hour_key_parts?(hour_parts) ->
        :ignore

      true ->
        camera = Enum.join(camera_parts, "/")
        hour_key = Enum.join(hour_parts, "/")

        {:ok,
         %{
           volume: %Config.Storage.Volume{id: volume_id, root: root},
           deletes_by_camera: %{camera => [hour_key]},
           upserts: %{}
         }}
    end
  end

  defp missing_hour_dir_index_change_for_parts(_parts, _volume_id, _root), do: :ignore

  defp valid_hour_key_parts?([year, month, day, hour]) do
    fixed_digits?(year, 4) and fixed_digits?(month, 2) and fixed_digits?(day, 2) and
      fixed_digits?(hour, 2)
  end

  defp valid_hour_key_parts?(_parts), do: false

  defp fixed_digits?(value, count) when is_binary(value) do
    String.length(value) == count and String.match?(value, ~r/^\d+$/)
  end

  defp fixed_digits?(_value, _count), do: false

  defp apply_delete_counters(state, counters) do
    files = Map.get(counters, :files, 0)
    dirs = Map.get(counters, :dirs, 0)
    bytes = Map.get(counters, :bytes, 0)
    missing_files = Map.get(counters, :missing_files, 0)
    missing_dirs = Map.get(counters, :missing_dirs, 0)

    %{
      state
      | deleted_files: state.deleted_files + files,
        deleted_dirs: state.deleted_dirs + dirs,
        deleted_bytes: state.deleted_bytes + bytes,
        missing_files: state.missing_files + missing_files,
        missing_dirs: state.missing_dirs + missing_dirs
    }
  end

  defp put_completed_key(state, %{type: :file}) do
    # Exact file repeats are cheap with batched `rm -f`, while caching every
    # segment path for an hour makes the DeleteQueue GenServer state grow into
    # hundreds of thousands of keys on dense DVR nodes. Keep completed cache for
    # directories: a completed hour-dir also suppresses child file tasks and is
    # the important stale-index feedback path.
    state
  end

  defp put_completed_key(state, %{type: :dir, path: path}) do
    ttl_ms = state.completed_cache_ttl_ms
    max_size = state.completed_cache_max

    if ttl_ms <= 0 or max_size <= 0 do
      state
    else
      # Retention indexes are updated before physical deletion. A stale catalog
      # or an old queue backlog can still submit the exact same expired path
      # again; keep a bounded tombstone cache so repeated deletes do not keep
      # touching the filesystem for paths we already removed or observed
      # missing. New archive writes use new hour/segment paths, so this does
      # not mask normal ingest work.
      now_ms = System.monotonic_time(:millisecond)
      key = task_key(:dir, path)
      expires_ms = now_ms + ttl_ms

      state
      |> prune_completed_cache(now_ms)
      |> then(fn state ->
        %{
          state
          | completed_keys: Map.put(state.completed_keys, key, expires_ms),
            completed_order: :queue.in({expires_ms, key}, state.completed_order)
        }
      end)
      |> trim_completed_cache()
    end
  end

  defp put_completed_key(state, _task), do: state

  defp completed_key?(state, key), do: Map.has_key?(state.completed_keys, key)

  defp maybe_put_recent_key(state, key, nil), do: put_recent_key(state, key)
  defp maybe_put_recent_key(state, _key, _existing), do: state

  defp put_recent_key(state, key) do
    ttl_ms = state.recent_cache_ttl_ms
    max_size = state.recent_cache_max

    if ttl_ms <= 0 or max_size <= 0 do
      state
    else
      now_ms = System.monotonic_time(:millisecond)
      expires_ms = now_ms + ttl_ms

      state
      |> prune_recent_cache(now_ms)
      |> then(fn state ->
        %{
          state
          | recent_keys: Map.put(state.recent_keys, key, expires_ms),
            recent_order: :queue.in({expires_ms, key}, state.recent_order)
        }
      end)
      |> trim_recent_cache()
    end
  end

  defp recent_key?(state, key), do: Map.has_key?(state.recent_keys, key)

  defp prune_delete_caches(state) do
    now_ms = System.monotonic_time(:millisecond)

    state
    |> prune_completed_cache(now_ms)
    |> prune_recent_cache(now_ms)
  end

  defp prune_completed_cache(state, now_ms) do
    case :queue.out(state.completed_order) do
      {:empty, _queue} ->
        state

      {{:value, {expires_ms, key}}, completed_order} when expires_ms <= now_ms ->
        completed_keys =
          case Map.get(state.completed_keys, key) do
            ^expires_ms -> Map.delete(state.completed_keys, key)
            _other -> state.completed_keys
          end

        %{state | completed_keys: completed_keys, completed_order: completed_order}
        |> prune_completed_cache(now_ms)

      _other ->
        state
    end
  end

  defp prune_recent_cache(state, now_ms) do
    case :queue.out(state.recent_order) do
      {:empty, _queue} ->
        state

      {{:value, {expires_ms, key}}, recent_order} when expires_ms <= now_ms ->
        recent_keys =
          case Map.get(state.recent_keys, key) do
            ^expires_ms -> Map.delete(state.recent_keys, key)
            _other -> state.recent_keys
          end

        %{state | recent_keys: recent_keys, recent_order: recent_order}
        |> prune_recent_cache(now_ms)

      _other ->
        state
    end
  end

  defp trim_completed_cache(state) do
    if map_size(state.completed_keys) <= state.completed_cache_max do
      state
    else
      case :queue.out(state.completed_order) do
        {:empty, _queue} ->
          state

        {{:value, {expires_ms, key}}, completed_order} ->
          completed_keys =
            case Map.get(state.completed_keys, key) do
              ^expires_ms -> Map.delete(state.completed_keys, key)
              _other -> state.completed_keys
            end

          %{state | completed_keys: completed_keys, completed_order: completed_order}
          |> trim_completed_cache()
      end
    end
  end

  defp trim_recent_cache(state) do
    if map_size(state.recent_keys) <= state.recent_cache_max do
      state
    else
      case :queue.out(state.recent_order) do
        {:empty, _queue} ->
          state

        {{:value, {expires_ms, key}}, recent_order} ->
          recent_keys =
            case Map.get(state.recent_keys, key) do
              ^expires_ms -> Map.delete(state.recent_keys, key)
              _other -> state.recent_keys
            end

          %{state | recent_keys: recent_keys, recent_order: recent_order}
          |> trim_recent_cache()
      end
    end
  end

  defp file_bytes(_path, bytes) when is_integer(bytes) and bytes > 0, do: bytes

  defp file_bytes(_path, _bytes) do
    # Retention already passes known archive segment sizes from indexes. For
    # best-effort side files such as adjacent previews, doing stat before rm
    # doubles metadata I/O on the same disks ingest is writing to. Prefer a
    # slightly conservative deleted-byte metric over reintroducing that hot
    # metadata path.
    0
  end

  defp normalize_task(%{type: type, path: path} = task) when type in [:file, :dir] do
    task
    |> Map.put(:path, path)
    |> Map.put_new(:bytes, :unknown)
  end

  defp valid_task?(%{type: type, path: path}) when type in [:file, :dir] and is_binary(path),
    do: true

  defp valid_task?(_task), do: false

  defp schedule_drain(state) do
    {delay_ms, mode} = drain_schedule(state)

    cond do
      is_nil(state.timer_ref) ->
        put_drain_timer(state, delay_ms, mode)

      mode == :fast and state.timer_mode != :fast ->
        state
        |> cancel_timer()
        |> put_drain_timer(delay_ms, mode)

      true ->
        state
    end
  end

  defp drain_schedule(state) do
    # Once retention has already found a large physical-delete backlog, holding
    # those task maps for a full minute just grows BEAM memory and delays free
    # space. Use a shorter interval only while the backlog is above the high
    # watermark; the per-drain operation/time caps still bound metadata I/O.
    if map_size(state.tasks) >= state.fast_drain_pending do
      {state.fast_drain_interval_ms, :fast}
    else
      {state.drain_interval_ms, :normal}
    end
  end

  defp put_drain_timer(state, delay_ms, mode) do
    %{state | timer_ref: Process.send_after(self(), :drain, delay_ms), timer_mode: mode}
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil, timer_mode: nil}
  end

  defp max_workers_option(opts) do
    cond do
      Keyword.has_key?(opts, :max_workers) ->
        {normalize_int(Keyword.get(opts, :max_workers), @default_max_workers, 1), :opts,
         storage_volume_roots()}

      is_integer(env_int(env_name(:retention_delete_queue_max_workers))) ->
        {normalize_int(
           env_int(env_name(:retention_delete_queue_max_workers)),
           @default_max_workers,
           1
         ), :env, storage_volume_roots()}

      not is_nil(Application.get_env(:sesame_dvr, :retention_delete_queue_max_workers)) ->
        {normalize_int(
           Application.get_env(:sesame_dvr, :retention_delete_queue_max_workers),
           @default_max_workers,
           1
         ), :app_env, storage_volume_roots()}

      true ->
        {workers, volume_roots} = storage_volume_worker_defaults()
        {workers, :storage_volumes, volume_roots}
    end
  end

  defp storage_volume_worker_defaults do
    volume_roots = storage_volume_roots()
    workers = volume_roots |> Enum.count(fn {_id, _root} -> true end) |> max(1)
    {workers, volume_roots}
  end

  defp storage_volume_roots do
    Store.get()
    |> Config.storage_volumes()
    |> Enum.filter(&valid_volume_root?/1)
    |> Enum.map(&{&1.id, Path.expand(&1.root)})
    |> Enum.uniq_by(fn {id, _root} -> id end)
    |> Enum.sort_by(fn {_id, root} -> -String.length(root) end)
  rescue
    _exception -> []
  catch
    :exit, _reason -> []
  end

  defp valid_volume_root?(%{id: id, root: root, enabled: enabled})
       when is_binary(id) and is_binary(root) do
    enabled != false and String.trim(root) != ""
  end

  defp valid_volume_root?(_volume), do: false

  defp option_ms(opts, key, env_key, default, min) do
    opts
    |> Keyword.get(key, configured_int(env_key, default))
    |> normalize_int(default, min)
  end

  defp option_int(opts, key, env_key, default, min) do
    opts
    |> Keyword.get(key, configured_int(env_key, default))
    |> normalize_int(default, min)
  end

  defp configured_int(env_key, default) do
    case env_int(env_name(env_key)) do
      value when is_integer(value) -> value
      nil -> Application.get_env(:sesame_dvr, env_key, default)
    end
  end

  defp env_name(env_key) do
    "SESAME_DVR_" <> (env_key |> Atom.to_string() |> String.upcase())
  end

  defp env_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(String.trim(value)) do
          {int, ""} -> int
          _other -> nil
        end
    end
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> max(parsed, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)
end
