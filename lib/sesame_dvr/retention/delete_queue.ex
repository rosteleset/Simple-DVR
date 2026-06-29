defmodule SesameDvr.Retention.DeleteQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Retention.PathDeleteBlockState
  alias SesameDvr.Retention.DeletePendingJournal
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO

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
  @default_max_drain_ms 2_000
  @default_max_workers 1
  @default_max_tasks_per_worker 256
  @default_max_dirs_per_worker 16
  @default_max_active_tasks @default_max_tasks_per_worker
  @default_max_active_dirs 1
  @default_max_active_dirs_per_volume 1
  @default_fast_drain_pending 5_000
  @default_fast_drain_interval_ms 3_000
  @default_max_queued_files 0
  @default_max_queued_dirs 0
  @default_volume_refresh_interval_ms 5_000
  @default_completed_cache_ttl_ms 60 * 60 * 1_000
  @default_completed_cache_max 200_000
  @stats_cache_table :sesame_dvr_retention_delete_queue_stats_cache
  @stats_volume_queue_limit 32

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def pid, do: Process.whereis(__MODULE__)

  def enqueue_file(path, bytes \\ :unknown, opts \\ []) when is_binary(path) do
    enqueue(%{type: :file, path: path, bytes: bytes}, opts)
  end

  def enqueue_dir(path, bytes \\ :unknown, opts \\ []) when is_binary(path) do
    enqueue(%{type: :dir, path: path, bytes: bytes}, opts)
  end

  def enqueue_empty_dir(path, stop_path \\ nil, opts \\ []) when is_binary(path) do
    task =
      %{type: :empty_dir, path: path, bytes: 0}
      |> maybe_put_stop_path(stop_path)

    enqueue(task, opts)
  end

  def enqueue(%{path: path} = task, opts \\ []) when is_binary(path) do
    case pid() do
      nil ->
        {:error, :not_running}

      pid ->
        GenServer.cast(pid, {:enqueue, normalize_task(task), enqueue_opts(opts)})
        :ok
    end
  end

  def enqueue_many(tasks, timeout_or_opts \\ 60_000)

  def enqueue_many(tasks, opts) when is_list(tasks) and is_list(opts) do
    enqueue_many(tasks, opts, 60_000)
  end

  def enqueue_many(tasks, timeout) when is_list(tasks) and is_integer(timeout) do
    enqueue_many(tasks, [], timeout)
  end

  def enqueue_many(tasks, opts, timeout) when is_list(tasks) and is_list(opts) do
    tasks = Enum.filter(tasks, &valid_task?/1)

    case {tasks, pid()} do
      {[], _pid} ->
        :ok

      {_tasks, nil} ->
        {:error, :not_running}

      {tasks, pid} ->
        GenServer.call(pid, {:enqueue_many, tasks, enqueue_opts(opts)}, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
  end

  def enqueue_many_async(tasks, opts \\ []) when is_list(tasks) do
    tasks = Enum.filter(tasks, &valid_task?/1)

    case {tasks, pid()} do
      {[], _pid} ->
        :ok

      {_tasks, nil} ->
        {:error, :not_running}

      {tasks, pid} ->
        GenServer.cast(pid, {:enqueue_many, tasks, enqueue_opts(opts)})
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

  def light_stats(name \\ __MODULE__) when is_atom(name) do
    cache_key = stats_cache_key(name)

    case get_cached_stats(cache_key) do
      %{} = stats ->
        if is_pid(Process.whereis(name)) do
          stats
        else
          stats
          |> Map.put(:running, false)
          |> Map.put(:stale, true)
          |> Map.put(:error, :not_running)
        end

      nil ->
        running? = is_pid(Process.whereis(name))

        cached_or_unavailable_stats(
          name,
          if(running?, do: :cache_miss, else: :not_running),
          running?
        )
    end
  end

  def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
    case pid() do
      nil -> {:error, :not_running}
      pid -> GenServer.call(pid, {:update_runtime, updates}, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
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
        volume_task_counts: %{},
        queued_file_count: 0,
        queued_dir_count: 0,
        timer_ref: nil,
        timer_mode: nil,
        enabled:
          option_bool(
            opts,
            :enabled,
            :retention_delete_queue_enabled,
            true
          ),
        drain_budget: nil,
        inflight: %{},
        worker_monitors: %{},
        flush_waiters: [],
        delete_fun: Keyword.get(opts, :delete_fun, &delete_task/1),
        completed_keys: %{},
        completed_order: :queue.new(),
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
        max_dirs_per_worker:
          option_int(
            opts,
            :max_dirs_per_worker,
            :retention_delete_queue_max_dirs_per_worker,
            @default_max_dirs_per_worker,
            1
          ),
        max_active_tasks:
          option_int(
            opts,
            :max_active_tasks,
            :retention_delete_queue_max_active_tasks,
            @default_max_active_tasks,
            0
          ),
        max_active_dirs:
          option_int(
            opts,
            :max_active_dirs,
            :retention_delete_queue_max_active_dirs,
            @default_max_active_dirs,
            0
          ),
        max_active_dirs_per_volume:
          option_int(
            opts,
            :max_active_dirs_per_volume,
            :retention_delete_queue_max_active_dirs_per_volume,
            @default_max_active_dirs_per_volume,
            0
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
        max_queued_files:
          option_int(
            opts,
            :max_queued_files,
            :retention_delete_queue_max_queued_files,
            @default_max_queued_files,
            0
          ),
        max_queued_dirs:
          option_int(
            opts,
            :max_queued_dirs,
            :retention_delete_queue_max_queued_dirs,
            @default_max_queued_dirs,
            0
          ),
        deleted_files: 0,
        deleted_dirs: 0,
        deleted_bytes_unknown_dirs: 0,
        deleted_hours: 0,
        deleted_bytes: 0,
        missing_files: 0,
        missing_dirs: 0,
        enqueued_files: 0,
        enqueued_dirs: 0,
        enqueued_bytes: 0,
        rejected_files: 0,
        rejected_dirs: 0,
        skipped_completed: 0,
        skipped_covered_files: 0,
        path_delete_block_skips: 0,
        delete_pending_journal_replay: empty_delete_pending_journal_replay(),
        retries: 0,
        failures: 0,
        stats_cache_key: name
      }

    state = restore_delete_pending_journal(state, opts)

    put_cached_light_stats(state)

    {:ok, state}
  end

  @impl true
  def handle_cast({:enqueue, task}, state) do
    state = state |> prune_completed_cache() |> enqueue_task(task) |> schedule_drain()
    put_cached_light_stats(state)
    {:noreply, state}
  end

  def handle_cast({:enqueue, task, opts}, state) do
    state = state |> prune_completed_cache() |> enqueue_task(task, opts) |> schedule_drain()
    put_cached_light_stats(state)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:enqueue_many, tasks}, state) when is_list(tasks) do
    {state, _report} = enqueue_many_tasks(state, tasks)
    state = schedule_drain(state)
    put_cached_light_stats(state)
    {:noreply, state}
  end

  def handle_cast({:enqueue_many, tasks, opts}, state) when is_list(tasks) do
    {state, _report} = enqueue_many_tasks(state, tasks, opts)
    state = schedule_drain(state)
    put_cached_light_stats(state)
    {:noreply, state}
  end

  @impl true
  def handle_call({:enqueue_many, tasks}, _from, state) when is_list(tasks) do
    {state, report} = enqueue_many_tasks(state, tasks)
    put_cached_light_stats(state)
    {:reply, enqueue_many_reply(report), state}
  end

  def handle_call({:enqueue_many, tasks, opts}, _from, state) when is_list(tasks) do
    {state, report} = enqueue_many_tasks(state, tasks, opts)
    put_cached_light_stats(state)
    {:reply, enqueue_many_reply(report, opts), state}
  end

  def handle_call(:flush, from, state) do
    if state.enabled do
      state =
        state
        |> cancel_timer()
        |> Map.put(:drain_budget, flush_drain_budget(state))
        |> dispatch_workers()

      cond do
        map_size(state.tasks) == 0 and map_size(state.inflight) == 0 ->
          put_cached_light_stats(state)
          {:reply, :ok, state}

        true ->
          put_cached_light_stats(state)
          {:noreply, %{state | flush_waiters: [from | state.flush_waiters]}}
      end
    else
      state = cancel_timer(state)
      put_cached_light_stats(state)
      {:reply, :ok, state}
    end
  end

  def handle_call(:stats, _from, state) do
    state = refresh_storage_volume_limits(state)
    stats = stats_snapshot(state)
    put_cached_stats(state, stats)
    {:reply, stats, state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    state =
      updates
      |> Enum.reduce(state, fn
        {:max_workers, value}, acc when is_integer(value) ->
          %{acc | max_workers: value, max_workers_source: :runtime}

        {:max_workers_source, value}, acc when is_atom(value) ->
          %{acc | max_workers_source: value}

        {:enabled, value}, acc when is_boolean(value) ->
          %{acc | enabled: value}

        {key, value}, acc when is_atom(key) and is_integer(value) ->
          if Map.has_key?(acc, key), do: Map.put(acc, key, value), else: acc

        _other, acc ->
          acc
      end)
      |> apply_runtime_enabled()

    put_cached_light_stats(state)
    {:reply, :ok, state}
  end

  defp enqueue_many_tasks(state, tasks, opts \\ []) when is_list(tasks) do
    server_started_us = monotonic_us()

    enqueue_opts =
      opts
      |> pending_journal_enqueue_opts()
      |> Keyword.put(:defer_actual_index_mark?, true)
      |> Keyword.put(:trace_enabled?, TraceRegistry.enabled?())

    if indexed_retention_enqueue_many?(tasks) do
      enqueue_many_indexed_retention_tasks(state, tasks, enqueue_opts, server_started_us)
    else
      enqueue_many_generic_tasks(state, tasks, opts, enqueue_opts, server_started_us)
    end
  end

  defp enqueue_many_generic_tasks(state, tasks, opts, enqueue_opts, server_started_us) do
    reduce_started_us = monotonic_us()

    {state, report, pending_journal_entries, actual_index_mark_entries} =
      state
      |> prune_completed_cache()
      |> then(fn state ->
        Enum.reduce(tasks, {state, empty_enqueue_report(), [], []}, fn task,
                                                                       {state, report,
                                                                        pending_journal_entries,
                                                                        actual_index_mark_entries} ->
          task = normalize_task(task)
          {state, result} = enqueue_task_result(state, task, enqueue_opts)

          {
            state,
            put_enqueue_report_result(report, result, task),
            collect_pending_journal_entry(result, pending_journal_entries),
            collect_actual_index_mark_entry(result, actual_index_mark_entries)
          }
        end)
      end)

    reduce_us = elapsed_us(reduce_started_us)

    {actual_index_mark_result, actual_index_mark_us} =
      timed_us(fn -> flush_actual_index_mark_entries(actual_index_mark_entries) end)

    :ok = actual_index_mark_result

    {flush_result, pending_journal_flush_us} =
      timed_us(fn -> flush_pending_journal_entries(pending_journal_entries, state, opts) end)

    :ok = flush_result

    report =
      report
      |> Map.update!(:enqueueTaskReduceUs, &(&1 + reduce_us))
      |> Map.update!(:actualMarkDeleteQueuedUs, &(&1 + actual_index_mark_us))
      |> Map.update!(
        :actualMarkDeleteQueuedCount,
        &(&1 + length(actual_index_mark_entries))
      )
      |> Map.update!(:pendingJournalFlushUs, &(&1 + pending_journal_flush_us))
      |> Map.update!(:pendingJournalFlushCount, &(&1 + length(pending_journal_entries)))
      |> Map.put(:enqueueServerUs, elapsed_us(server_started_us))
      |> finalize_enqueue_report_timings()

    {schedule_drain(state), report}
  end

  defp enqueue_many_indexed_retention_tasks(state, tasks, enqueue_opts, server_started_us) do
    reduce_started_us = monotonic_us()

    {state, report, actual_index_mark_entries, preview_actual_pending_entries} =
      state
      |> prune_completed_cache()
      |> then(fn state ->
        Enum.reduce(tasks, {state, empty_enqueue_report(), [], []}, fn task,
                                                                       {state, report,
                                                                        actual_index_mark_entries,
                                                                        preview_actual_pending_entries} ->
          task = normalize_task(task)

          {state, result, actual_index_mark_entry, preview_actual_pending_entry} =
            enqueue_indexed_retention_task_result(state, task, enqueue_opts)

          {
            state,
            put_enqueue_report_result(report, result, task),
            collect_actual_index_mark_entry(
              {:accepted, %{actual_index_mark: actual_index_mark_entry}},
              actual_index_mark_entries
            ),
            collect_preview_actual_pending_entry(
              preview_actual_pending_entry,
              preview_actual_pending_entries
            )
          }
        end)
      end)

    reduce_us = elapsed_us(reduce_started_us)

    {actual_index_mark_result, actual_index_mark_us} =
      timed_us(fn -> flush_actual_index_mark_entries(actual_index_mark_entries) end)

    :ok = actual_index_mark_result

    {preview_actual_pending_result, preview_actual_pending_us} =
      timed_us(fn ->
        flush_preview_actual_pending_entries(preview_actual_pending_entries, state)
      end)

    :ok = preview_actual_pending_result

    report =
      report
      |> Map.update!(:enqueueTaskReduceUs, &(&1 + reduce_us))
      |> Map.update!(
        :actualMarkDeleteQueuedUs,
        &(&1 + actual_index_mark_us + preview_actual_pending_us)
      )
      |> Map.update!(
        :actualMarkDeleteQueuedCount,
        &(&1 + length(actual_index_mark_entries) + length(preview_actual_pending_entries))
      )
      |> Map.put(:enqueueServerUs, elapsed_us(server_started_us))
      |> finalize_enqueue_report_timings()

    {schedule_drain(state), report}
  end

  defp pending_journal_enqueue_opts(opts) when is_list(opts) do
    if pending_journal_batch?(opts) do
      opts
      |> Keyword.put(:journal?, false)
      |> Keyword.put(:collect_pending_journal?, true)
    else
      opts
    end
  end

  defp pending_journal_enqueue_opts(opts), do: opts

  defp pending_journal_batch?(opts) when is_list(opts),
    do: Keyword.get(opts, :journal?, true)

  defp pending_journal_batch?(_opts), do: true

  defp indexed_retention_enqueue_many?([]), do: false

  defp indexed_retention_enqueue_many?(tasks) when is_list(tasks) do
    Enum.all?(tasks, &indexed_retention_delete_task?/1)
  end

  defp indexed_retention_delete_task?(%{type: type, path: path} = task)
       when type in [:file, :dir, :indexed_dir] and is_binary(path) do
    not ephemeral_delete_task?(task) and
      ((pidx_actual_delete_task?(task) and not is_nil(pidx_actual_delete_task_entry(task, false))) or
         actual_index_delete_task(task) != :ignore)
  end

  defp indexed_retention_delete_task?(_task), do: false

  defp enqueue_indexed_retention_task_result(state, %{type: type, path: path} = task, opts)
       when type in [:file, :dir, :indexed_dir] and is_binary(path) do
    key = task_key(type, path)
    task = Map.put(task, :path, elem(key, 1))
    count_metrics? = Keyword.get(opts, :count_metrics?, true)
    actual_index_mark = actual_index_delete_task(task)

    cond do
      completed_key?(state, key) ->
        {Map.update!(state, :skipped_completed, &(&1 + 1)), :accepted, nil, nil}

      Map.has_key?(state.tasks, key) ->
        existing = Map.fetch!(state.tasks, key)
        merged = merge_task(existing, task)
        metrics_delta = merged_task_metrics_delta(existing, merged)
        tasks = Map.put(state.tasks, key, merged)

        state =
          if count_metrics? do
            apply_enqueue_metrics(%{state | tasks: tasks}, type, metrics_delta)
          else
            %{state | tasks: tasks}
          end

        trace_delete_queue_enqueued(type, task, key, opts)
        {state, :accepted, nil, nil}

      enforce_queue_limits?(opts) and queued_type_limit_exhausted?(state, type) ->
        {increment_rejected_task(state, type), :rejected, nil, nil}

      true ->
        state =
          if count_metrics? do
            apply_enqueue_metrics(
              %{state | tasks: Map.put(state.tasks, key, task)},
              type,
              task_bytes(task)
            )
          else
            %{state | tasks: Map.put(state.tasks, key, task)}
          end

        {state, actual_index_mark_entry} =
          if MapSet.member?(state.queued_keys, key) do
            {state, nil}
          else
            volume_key = volume_key(task, state)

            state =
              %{
                state
                | queued_keys: MapSet.put(state.queued_keys, key),
                  task_volumes: Map.put(state.task_volumes, key, volume_key)
              }
              |> increment_queued_task_counts(key, volume_key)
              |> enqueue_volume_task(volume_key, key, :back)

            {state, actual_index_mark_entry(actual_index_mark)}
          end

        trace_delete_queue_enqueued(type, task, key, opts)
        {state, :accepted, actual_index_mark_entry, preview_actual_pending_entry(task)}
    end
  end

  defp collect_pending_journal_entry(
         {:accepted, {:pending_journal, task, volume_key, _timings}},
         pending_journal_entries
       ),
       do: [{task, volume_key} | pending_journal_entries]

  defp collect_pending_journal_entry(
         {:accepted, %{pending_journal: {task, volume_key}}},
         pending_journal_entries
       ),
       do: [{task, volume_key} | pending_journal_entries]

  defp collect_pending_journal_entry(_result, pending_journal_entries),
    do: pending_journal_entries

  defp collect_actual_index_mark_entry(
         {:accepted, %{actual_index_mark: actual_index_mark}},
         actual_index_mark_entries
       )
       when is_map(actual_index_mark),
       do: [actual_index_mark | actual_index_mark_entries]

  defp collect_actual_index_mark_entry(_result, actual_index_mark_entries),
    do: actual_index_mark_entries

  defp collect_preview_actual_pending_entry(%{} = task, entries), do: [task | entries]
  defp collect_preview_actual_pending_entry(_task, entries), do: entries

  defp flush_actual_index_mark_entries([]), do: :ok

  defp flush_actual_index_mark_entries(actual_index_mark_entries) do
    actual_index_mark_entries
    |> Enum.reverse()
    |> ActualIndexState.mark_delete_queued_batch()

    :ok
  end

  defp flush_preview_actual_pending_entries([], _state), do: :ok

  defp flush_preview_actual_pending_entries(entries, state) do
    entries
    |> Enum.reverse()
    |> mark_preview_actual_delete_pending(state)

    :ok
  end

  defp flush_pending_journal_entries([], _state, _opts), do: :ok

  defp flush_pending_journal_entries(pending_journal_entries, state, opts) do
    if pending_journal_batch?(opts) do
      pending_journal_entries
      |> Enum.reverse()
      |> Enum.group_by(fn {_task, volume_key} -> volume_key end, fn {task, _volume_key} ->
        task
      end)
      |> Enum.each(fn {volume_key, tasks} ->
        DeletePendingJournal.put_pending(tasks, volume_key, state.volume_roots, opts)
      end)
    end

    :ok
  end

  defp empty_enqueue_report do
    %{
      accepted: 0,
      acceptedFiles: 0,
      acceptedDirs: 0,
      rejected: [],
      rejectedFiles: 0,
      rejectedDirs: 0,
      enqueueServerUs: 0,
      enqueueTaskReduceUs: 0,
      actualMarkDeleteQueuedUs: 0,
      actualMarkDeleteQueuedCount: 0,
      pendingJournalFlushUs: 0,
      pendingJournalFlushCount: 0
    }
  end

  defp put_enqueue_report_result(report, :rejected, %{type: :file} = task) do
    report
    |> Map.update!(:rejected, &[task | &1])
    |> Map.update!(:rejectedFiles, &(&1 + 1))
  end

  defp put_enqueue_report_result(report, :rejected, %{type: type} = task)
       when type in [:dir, :empty_dir, :indexed_dir] do
    report
    |> Map.update!(:rejected, &[task | &1])
    |> Map.update!(:rejectedDirs, &(&1 + 1))
  end

  defp put_enqueue_report_result(report, result, %{type: :file}) do
    report
    |> Map.update!(:accepted, &(&1 + 1))
    |> Map.update!(:acceptedFiles, &(&1 + 1))
    |> put_enqueue_result_timings(result)
  end

  defp put_enqueue_report_result(report, result, %{type: type})
       when type in [:dir, :empty_dir, :indexed_dir] do
    report
    |> Map.update!(:accepted, &(&1 + 1))
    |> Map.update!(:acceptedDirs, &(&1 + 1))
    |> put_enqueue_result_timings(result)
  end

  defp put_enqueue_report_result(report, result, _task),
    do: put_enqueue_result_timings(report, result)

  defp put_enqueue_result_timings(report, result) do
    case enqueue_result_timings(result) do
      %{actualMarkDeleteQueuedUs: mark_us, actualMarkDeleteQueuedCount: mark_count} ->
        report
        |> Map.update!(:actualMarkDeleteQueuedUs, &(&1 + mark_us))
        |> Map.update!(:actualMarkDeleteQueuedCount, &(&1 + mark_count))

      _other ->
        report
    end
  end

  defp enqueue_result_timings({:accepted, {:pending_journal, _task, _volume_key, timings}}),
    do: timings

  defp enqueue_result_timings({:accepted, %{timings: timings}}), do: timings

  defp enqueue_result_timings({:accepted, {:timings, timings}}), do: timings
  defp enqueue_result_timings(_result), do: %{}

  defp finalize_enqueue_report_timings(report) do
    report
    |> Map.put(:enqueueServerMs, us_to_ms(Map.get(report, :enqueueServerUs, 0)))
    |> Map.put(:enqueueTaskReduceMs, us_to_ms(Map.get(report, :enqueueTaskReduceUs, 0)))
    |> Map.put(
      :actualMarkDeleteQueuedMs,
      us_to_ms(Map.get(report, :actualMarkDeleteQueuedUs, 0))
    )
    |> Map.put(
      :pendingJournalFlushMs,
      us_to_ms(Map.get(report, :pendingJournalFlushUs, 0))
    )
    |> Map.drop([
      :enqueueServerUs,
      :enqueueTaskReduceUs,
      :actualMarkDeleteQueuedUs,
      :pendingJournalFlushUs
    ])
  end

  defp enqueue_many_reply(report), do: enqueue_many_reply(report, [])

  defp enqueue_many_reply(%{rejectedFiles: 0, rejectedDirs: 0} = report, opts) do
    if Keyword.get(opts, :report?, false), do: {:ok, report}, else: :ok
  end

  defp enqueue_many_reply(report, _opts) do
    {:limited, %{report | rejected: Enum.reverse(report.rejected)}}
  end

  defp restore_delete_pending_journal(state, opts) do
    replay = DeletePendingJournal.replay_volume_roots(state.volume_roots, opts)

    {state, restored} =
      replay
      |> Map.get(:tasks, [])
      |> Enum.reduce({state, 0}, fn task, {state, count} ->
        {state, result} =
          enqueue_task_result(state, normalize_task(task),
            bypass_path_delete_block_state?: true,
            bypass_queue_limits?: true,
            count_metrics?: false,
            journal?: false
          )

        if enqueue_accepted?(result) do
          {state, count + 1}
        else
          {state, count}
        end
      end)

    completed_tasks = Map.get(replay, :completedTasks, [])
    :ok = mark_path_delete_block_state_done(completed_tasks)

    replay =
      replay
      |> Map.put(:restoredQueueTasks, restored)
      |> Map.put(:restoredCompletedTasks, length(completed_tasks))

    state = if restored > 0, do: schedule_drain(state), else: state

    %{state | delete_pending_journal_replay: replay}
  end

  defp enqueue_accepted?(:accepted), do: true
  defp enqueue_accepted?({:accepted, _metadata}), do: true
  defp enqueue_accepted?(_result), do: false

  defp empty_delete_pending_journal_replay do
    %{
      enabled: true,
      volumes: 0,
      records: 0,
      recoveredTasks: 0,
      recoveredCompletedTasks: 0,
      restoredQueueTasks: 0,
      restoredCompletedTasks: 0,
      compacted: 0,
      errors: 0,
      tasks: [],
      completedTasks: []
    }
  end

  defp stats_snapshot(state) do
    queued_dirs = queued_dir_count(state)
    queued_files = queued_file_count(state)
    queued = queued_dirs + queued_files
    active_workers = map_size(state.inflight)
    active_tasks = inflight_task_count(state)
    active_dirs = inflight_dir_task_count(state)
    active_files = max(active_tasks - active_dirs, 0)
    active_volume_count = state |> inflight_volume_keys() |> MapSet.size()
    queued_volume_count = map_size(state.volume_queues)
    volume_queues = volume_queue_stats(state)
    queued_by_source = queued_task_counts_by_source(state)
    active_by_source = inflight_task_counts_by_source(state)
    pending_by_source = merge_source_counts(queued_by_source, active_by_source)

    %{
      running: true,
      stale: false,
      enabled: state.enabled,
      pending: queued + active_tasks,
      plannerDeleteBacklogPending: planner_delete_backlog_pending(pending_by_source),
      pendingBySource: pending_by_source,
      queuedBySource: queued_by_source,
      activeBySource: active_by_source,
      pendingFileDeletes: queued_files + active_files,
      pendingDirDeletes: queued_dirs + active_dirs,
      drainIntervalMs: state.drain_interval_ms,
      fastDrainPending: state.fast_drain_pending,
      fastDrainIntervalMs: state.fast_drain_interval_ms,
      maxQueuedFiles: state.max_queued_files,
      maxQueuedDirs: state.max_queued_dirs,
      maxOpsPerDrain: state.max_ops_per_drain,
      maxDirsPerDrain: state.max_dirs_per_drain,
      maxDrainMs: state.max_drain_ms,
      maxWorkers: state.max_workers,
      maxWorkersSource: Atom.to_string(state.max_workers_source),
      maxTasksPerWorker: state.max_tasks_per_worker,
      maxDirsPerWorker: state.max_dirs_per_worker,
      maxActiveDeleteTasks: state.max_active_tasks,
      effectiveMaxOpsPerDrain: effective_max_ops_per_drain(state),
      maxActiveDirDeletes: state.max_active_dirs,
      maxActiveDirDeletesPerVolume: state.max_active_dirs_per_volume,
      effectiveMaxDirsPerDrain: effective_max_dirs_per_drain(state),
      volumeRefreshIntervalMs: state.volume_refresh_interval_ms,
      activeDeletes: active_workers,
      activeDeleteTasks: active_tasks,
      activeFileDeletes: active_files,
      activeDirDeletes: active_dirs,
      activeVolumeCount: active_volume_count,
      queuedVolumeCount: queued_volume_count,
      pendingVolumeCount: pending_volume_count(state),
      volumeQueues: volume_queues,
      volumeQueuesLimit: @stats_volume_queue_limit,
      volumeQueuesTruncated: max(pending_volume_count(state) - length(volume_queues), 0),
      queuedDeletes: queued,
      queuedFileDeletes: queued_files,
      queuedDirDeletes: queued_dirs,
      enqueuedFiles: state.enqueued_files,
      enqueuedDirs: state.enqueued_dirs,
      enqueuedBytes: state.enqueued_bytes,
      rejectedFiles: state.rejected_files,
      rejectedDirs: state.rejected_dirs,
      deletedFiles: state.deleted_files,
      deletedDirs: state.deleted_dirs,
      deletedBytesUnknownDirs: state.deleted_bytes_unknown_dirs,
      deletedHours: state.deleted_hours,
      deletedBytes: state.deleted_bytes,
      missingFiles: state.missing_files,
      missingDirs: state.missing_dirs,
      skippedCompleted: state.skipped_completed,
      skippedCoveredFiles: state.skipped_covered_files,
      pathDeleteBlockSkips: state.path_delete_block_skips,
      pathDeleteBlockState: PathDeleteBlockState.stats(),
      deletePendingJournal:
        Map.drop(state.delete_pending_journal_replay, [:tasks, :completedTasks]),
      completedCacheSize: map_size(state.completed_keys),
      completedCacheTtlMs: state.completed_cache_ttl_ms,
      completedCacheMax: state.completed_cache_max,
      retries: state.retries,
      failures: state.failures,
      cachedAtUnixMs: System.system_time(:millisecond)
    }
  end

  defp light_stats_snapshot(state) do
    queued_dirs = queued_dir_count(state)
    queued_files = queued_file_count(state)
    queued = queued_dirs + queued_files
    active_workers = map_size(state.inflight)
    active_tasks = inflight_task_count(state)
    active_dirs = inflight_dir_task_count(state)
    active_files = max(active_tasks - active_dirs, 0)
    pending = queued + active_tasks
    pending_by_source = light_pending_by_source(pending)

    %{
      running: true,
      stale: false,
      enabled: state.enabled,
      pending: pending,
      plannerDeleteBacklogPending: pending,
      pendingBySource: pending_by_source,
      queuedBySource: light_pending_by_source(queued),
      activeBySource: light_pending_by_source(active_tasks),
      pendingFileDeletes: queued_files + active_files,
      pendingDirDeletes: queued_dirs + active_dirs,
      drainIntervalMs: state.drain_interval_ms,
      fastDrainPending: state.fast_drain_pending,
      fastDrainIntervalMs: state.fast_drain_interval_ms,
      maxQueuedFiles: state.max_queued_files,
      maxQueuedDirs: state.max_queued_dirs,
      maxOpsPerDrain: state.max_ops_per_drain,
      maxDirsPerDrain: state.max_dirs_per_drain,
      maxDrainMs: state.max_drain_ms,
      maxWorkers: state.max_workers,
      maxWorkersSource: Atom.to_string(state.max_workers_source),
      maxTasksPerWorker: state.max_tasks_per_worker,
      maxDirsPerWorker: state.max_dirs_per_worker,
      maxActiveDeleteTasks: state.max_active_tasks,
      effectiveMaxOpsPerDrain: effective_max_ops_per_drain(state),
      maxActiveDirDeletes: state.max_active_dirs,
      maxActiveDirDeletesPerVolume: state.max_active_dirs_per_volume,
      effectiveMaxDirsPerDrain: effective_max_dirs_per_drain(state),
      volumeRefreshIntervalMs: state.volume_refresh_interval_ms,
      activeDeletes: active_workers,
      activeDeleteTasks: active_tasks,
      activeFileDeletes: active_files,
      activeDirDeletes: active_dirs,
      activeVolumeCount: light_active_volume_count(state),
      queuedVolumeCount: map_size(state.volume_queues),
      pendingVolumeCount: light_pending_volume_count(state),
      volumeQueues: [],
      volumeQueuesLimit: @stats_volume_queue_limit,
      volumeQueuesTruncated: 0,
      queuedDeletes: queued,
      queuedFileDeletes: queued_files,
      queuedDirDeletes: queued_dirs,
      enqueuedFiles: state.enqueued_files,
      enqueuedDirs: state.enqueued_dirs,
      enqueuedBytes: state.enqueued_bytes,
      rejectedFiles: state.rejected_files,
      rejectedDirs: state.rejected_dirs,
      deletedFiles: state.deleted_files,
      deletedDirs: state.deleted_dirs,
      deletedBytesUnknownDirs: state.deleted_bytes_unknown_dirs,
      deletedHours: state.deleted_hours,
      deletedBytes: state.deleted_bytes,
      missingFiles: state.missing_files,
      missingDirs: state.missing_dirs,
      skippedCompleted: state.skipped_completed,
      skippedCoveredFiles: state.skipped_covered_files,
      pathDeleteBlockSkips: state.path_delete_block_skips,
      pathDeleteBlockState: light_path_delete_block_state(),
      deletePendingJournal:
        Map.drop(state.delete_pending_journal_replay, [:tasks, :completedTasks]),
      completedCacheSize: map_size(state.completed_keys),
      completedCacheTtlMs: state.completed_cache_ttl_ms,
      completedCacheMax: state.completed_cache_max,
      retries: state.retries,
      failures: state.failures,
      cachedAtUnixMs: System.system_time(:millisecond)
    }
  end

  defp light_pending_by_source(0), do: %{}
  defp light_pending_by_source(count), do: %{"retention" => count}

  defp light_active_volume_count(%{inflight: inflight}) when map_size(inflight) == 0, do: 0
  defp light_active_volume_count(state), do: state |> inflight_volume_keys() |> MapSet.size()

  defp light_pending_volume_count(%{volume_queues: volume_queues, inflight: inflight})
       when map_size(inflight) == 0,
       do: map_size(volume_queues)

  defp light_pending_volume_count(state), do: pending_volume_count(state)

  defp light_path_delete_block_state do
    %{
      running: true,
      sampled: false,
      entries: 0,
      hourEntries: 0,
      cameraEntries: 0,
      deleteQueued: 0,
      deleteActive: 0,
      deleted: 0,
      deleteFailed: 0,
      deleteQueuedFiles: 0,
      deleteActiveFiles: 0,
      oldestChangeAgeMs: nil
    }
  end

  defp volume_queue_stats(state) do
    queued_counts = queued_task_counts_by_volume(state)
    inflight_counts = inflight_task_counts_by_volume(state)

    volume_keys =
      queued_counts
      |> Map.keys()
      |> MapSet.new()
      |> MapSet.union(MapSet.new(Map.keys(inflight_counts)))

    dispatch_snapshot = dispatch_block_snapshot(state)

    volume_keys
    |> Enum.map(fn volume_key ->
      queued = Map.get(queued_counts, volume_key, empty_volume_task_counts())
      inflight = Map.get(inflight_counts, volume_key, empty_volume_task_counts())
      head_type = volume_head_type(queued)
      head_source = volume_head_source(state, volume_key)
      blocked_reasons = volume_blocked_reasons(state, volume_key, head_type, dispatch_snapshot)

      %{
        volumeKey: volume_key_to_string(volume_key),
        queued: queued.files + queued.dirs,
        queuedFiles: queued.files,
        queuedDirs: queued.dirs,
        headType: head_type_to_string(head_type),
        headSource: source_to_string(head_source),
        inflightWorkers: inflight.workers,
        inflightTasks: inflight.files + inflight.dirs,
        inflightFiles: inflight.files,
        inflightDirs: inflight.dirs,
        inflightFileWorkers: inflight.file_workers,
        inflightDirWorkers: inflight.dir_workers,
        blockedReason: List.first(blocked_reasons),
        blockedReasons: blocked_reasons
      }
    end)
    |> Enum.sort_by(fn row -> {-row.queued, -row.inflightTasks, row.volumeKey} end)
    |> Enum.take(@stats_volume_queue_limit)
  end

  defp queued_task_counts_by_volume(state) do
    Map.get(state, :volume_task_counts, %{})
  end

  defp inflight_task_counts_by_volume(state) do
    Enum.reduce(state.inflight, %{}, fn {_ref, {tasks, _monitor_ref}}, acc ->
      tasks = List.wrap(tasks)

      tasks
      |> Enum.group_by(&volume_key(&1, state))
      |> Enum.reduce(acc, fn {volume_key, volume_tasks}, acc ->
        files = Enum.count(volume_tasks, &match?(%{type: :file}, &1))
        dirs = Enum.count(volume_tasks, &dir_task?/1)

        acc
        |> update_volume_task_counts(volume_key, :files, files)
        |> update_volume_task_counts(volume_key, :dirs, dirs)
        |> update_volume_task_counts(volume_key, :workers, 1)
        |> update_volume_task_counts(volume_key, :file_workers, if(files > 0, do: 1, else: 0))
        |> update_volume_task_counts(volume_key, :dir_workers, if(dirs > 0, do: 1, else: 0))
      end)
    end)
  end

  defp update_volume_task_counts(acc, _volume_key, _field, 0), do: acc

  defp update_volume_task_counts(acc, volume_key, field, value) do
    Map.update(acc, volume_key, Map.update!(empty_volume_task_counts(), field, &(&1 + value)), fn
      counts -> Map.update!(counts, field, &(&1 + value))
    end)
  end

  defp increment_queued_task_counts(state, {:file, _path}, volume_key) do
    state
    |> Map.update(:queued_file_count, 1, &(&1 + 1))
    |> update_in([:volume_task_counts], fn counts ->
      update_volume_task_counts(counts || %{}, volume_key, :files, 1)
    end)
  end

  defp increment_queued_task_counts(state, {type, _path}, volume_key)
       when type in [:dir, :empty_dir, :indexed_dir] do
    state
    |> Map.update(:queued_dir_count, 1, &(&1 + 1))
    |> update_in([:volume_task_counts], fn counts ->
      update_volume_task_counts(counts || %{}, volume_key, :dirs, 1)
    end)
  end

  defp decrement_queued_task_counts(state, key) do
    case Map.get(state.task_volumes, key) do
      nil ->
        state

      volume_key ->
        state
        |> decrement_queued_type_count(key)
        |> update_in([:volume_task_counts], fn counts ->
          counts
          |> decrement_volume_task_count(volume_key, key)
          |> drop_empty_volume_task_counts(volume_key)
        end)
    end
  end

  defp decrement_queued_type_count(state, {:file, _path}) do
    Map.update(state, :queued_file_count, 0, &max(&1 - 1, 0))
  end

  defp decrement_queued_type_count(state, {type, _path})
       when type in [:dir, :empty_dir, :indexed_dir] do
    Map.update(state, :queued_dir_count, 0, &max(&1 - 1, 0))
  end

  defp decrement_volume_task_count(counts, _volume_key, _key) when not is_map(counts), do: %{}

  defp decrement_volume_task_count(counts, volume_key, {:file, _path}) do
    update_volume_task_counts(counts, volume_key, :files, -1)
  end

  defp decrement_volume_task_count(counts, volume_key, {type, _path})
       when type in [:dir, :empty_dir, :indexed_dir] do
    update_volume_task_counts(counts, volume_key, :dirs, -1)
  end

  defp drop_empty_volume_task_counts(counts, volume_key) do
    case Map.get(counts, volume_key) do
      %{files: files, dirs: dirs} when files <= 0 and dirs <= 0 -> Map.delete(counts, volume_key)
      _counts -> counts
    end
  end

  defp queued_file_count(state), do: Map.get(state, :queued_file_count, 0)
  defp queued_dir_count(state), do: Map.get(state, :queued_dir_count, 0)

  defp empty_volume_task_counts do
    %{files: 0, dirs: 0, workers: 0, file_workers: 0, dir_workers: 0}
  end

  defp queued_task_counts_by_source(state) do
    state.tasks
    |> Map.values()
    |> task_counts_by_source()
  end

  defp inflight_task_counts_by_source(state) do
    state.inflight
    |> Enum.flat_map(fn {_ref, {tasks, _monitor_ref}} -> List.wrap(tasks) end)
    |> task_counts_by_source()
  end

  defp task_counts_by_source(tasks) do
    Enum.reduce(tasks, %{}, fn task, acc ->
      Map.update(acc, task_source_key(task), 1, &(&1 + 1))
    end)
  end

  defp task_source_key(%{} = task), do: source_key(Map.get(task, :source))
  defp task_source_key(_task), do: "retention"

  defp source_key(nil), do: "retention"
  defp source_key(value) when is_atom(value), do: Atom.to_string(value)
  defp source_key(value) when is_binary(value), do: value
  defp source_key(value), do: to_string(value)

  defp merge_source_counts(left, right) do
    Map.merge(left, right, fn _source, left_count, right_count -> left_count + right_count end)
  end

  defp planner_delete_backlog_pending(pending_by_source) do
    pending_by_source
    |> Enum.reject(fn {source, _count} -> source == "live_buffer" end)
    |> Enum.reduce(0, fn {_source, count}, acc -> acc + count end)
  end

  defp volume_head_type(%{dirs: dirs}) when dirs > 0, do: :dir
  defp volume_head_type(%{files: files}) when files > 0, do: :file
  defp volume_head_type(_counts), do: nil

  defp head_type_to_string(nil), do: nil
  defp head_type_to_string(value) when is_atom(value), do: Atom.to_string(value)

  defp volume_head_source(state, volume_key) do
    with %{dirs: dirs, files: files} <- Map.get(state.volume_queues, volume_key),
         key when not is_nil(key) <- queue_head_key(dirs) || queue_head_key(files),
         %{} = task <- Map.get(state.tasks, key) do
      Map.get(task, :source)
    else
      _other -> nil
    end
  end

  defp queue_head_key(queue) do
    case :queue.peek(queue) do
      {:value, key} -> key
      :empty -> nil
    end
  end

  defp source_to_string(nil), do: nil
  defp source_to_string(value) when is_atom(value), do: Atom.to_string(value)
  defp source_to_string(value), do: to_string(value)

  defp dispatch_block_snapshot(state) do
    dir_volume_counts = inflight_dir_volume_counts(state)

    %{
      available_workers: max(state.max_workers - map_size(state.inflight), 0),
      active_task_slots: active_task_slots(state),
      dir_slots: active_dir_slots(state),
      busy_file_volumes: inflight_file_volume_keys(state),
      dir_busy_volumes: dir_volume_keys_at_limit(state, dir_volume_counts),
      budget: state.drain_budget || new_drain_budget(state)
    }
  end

  defp volume_blocked_reasons(%{enabled: false}, _volume_key, _head_type, _snapshot),
    do: ["disabled"]

  defp volume_blocked_reasons(_state, _volume_key, nil, _snapshot), do: []

  defp volume_blocked_reasons(_state, volume_key, head_type, snapshot) do
    dir_head_dispatchable? = dir_head_dispatchable?(volume_key, head_type, snapshot)

    []
    |> maybe_add_block_reason(snapshot.available_workers <= 0, "worker_limit")
    |> maybe_add_block_reason(
      active_task_slots_exhausted?(snapshot.active_task_slots),
      "active_task_limit"
    )
    |> maybe_add_block_reason(
      MapSet.member?(snapshot.busy_file_volumes, volume_key) and not dir_head_dispatchable?,
      "file_volume_busy"
    )
    |> maybe_add_dir_block_reasons(volume_key, head_type, snapshot)
    |> dispatchable_if_unblocked()
  end

  defp dir_head_dispatchable?(volume_key, :dir, snapshot) do
    not dir_budget_exhausted?(%{type: :dir}, snapshot.budget) and
      not active_dir_slots_exhausted?(%{type: :dir}, snapshot.dir_slots) and
      not MapSet.member?(snapshot.dir_busy_volumes, volume_key)
  end

  defp dir_head_dispatchable?(_volume_key, _head_type, _snapshot), do: false

  defp maybe_add_dir_block_reasons(reasons, volume_key, :dir, snapshot) do
    reasons
    |> maybe_add_block_reason(
      dir_budget_exhausted?(%{type: :dir}, snapshot.budget),
      "dir_budget_exhausted"
    )
    |> maybe_add_block_reason(
      active_dir_slots_exhausted?(%{type: :dir}, snapshot.dir_slots),
      "dir_active_limit"
    )
    |> maybe_add_block_reason(
      MapSet.member?(snapshot.dir_busy_volumes, volume_key),
      "dir_volume_limit"
    )
  end

  defp maybe_add_dir_block_reasons(reasons, _volume_key, _head_type, _snapshot), do: reasons

  defp active_task_slots_exhausted?(0), do: true
  defp active_task_slots_exhausted?(_slots), do: false

  defp maybe_add_block_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_add_block_reason(reasons, false, _reason), do: reasons

  defp dispatchable_if_unblocked([]), do: ["dispatchable"]
  defp dispatchable_if_unblocked(reasons), do: Enum.reverse(reasons)

  defp volume_key_to_string({:volume, id}), do: "volume:#{id}"
  defp volume_key_to_string({:path, path}), do: "path:#{path}"
  defp volume_key_to_string(value) when is_binary(value), do: value
  defp volume_key_to_string(value), do: inspect(value)

  defp put_cached_light_stats(%{stats_cache_key: _cache_key} = state) do
    put_cached_stats(state, light_stats_snapshot(state))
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
          plannerDeleteBacklogPending: 0,
          pendingBySource: %{},
          queuedBySource: %{},
          activeBySource: %{},
          pendingFileDeletes: 0,
          pendingDirDeletes: 0,
          queuedDeletes: 0,
          queuedFileDeletes: 0,
          queuedDirDeletes: 0,
          activeDeletes: 0,
          activeDeleteTasks: 0,
          activeFileDeletes: 0,
          activeDirDeletes: 0,
          deletedBytesUnknownDirs: 0,
          deletedHours: 0,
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
  def handle_info(:drain, %{enabled: false} = state) do
    state = %{state | timer_ref: nil, timer_mode: nil, drain_budget: nil}
    put_cached_light_stats(state)
    {:noreply, state, :hibernate}
  end

  def handle_info(:drain, state) do
    state =
      state
      |> refresh_storage_volume_limits()
      |> Map.merge(%{timer_ref: nil, timer_mode: nil, drain_budget: new_drain_budget(state)})
      |> dispatch_workers()

    put_cached_light_stats(state)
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

    put_cached_light_stats(state)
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

          :ok = mark_delete_failed(tasks, reason, state)

          state
          |> Map.update!(:failures, &(&1 + 1))
          |> enqueue_failed_tasks(tasks)
          |> maybe_reply_flush_waiters()
          |> after_worker_action(:retry_later)
      end

    put_cached_light_stats(state)
    {:noreply, state}
  end

  defp enqueue_task(state, task, opts \\ [])

  defp enqueue_task(state, task, opts) do
    {state, _result} = enqueue_task_result(state, task, opts)
    state
  end

  defp enqueue_task_result(state, task, opts)

  defp enqueue_task_result(state, %{type: type, path: path} = task, opts)
       when type in [:file, :dir, :empty_dir, :indexed_dir] do
    key = task_key(type, path)
    task = Map.put(task, :path, elem(key, 1))
    count_metrics? = Keyword.get(opts, :count_metrics?, true)
    actual_index_mark = actual_index_delete_task(task)
    actual_index_task? = actual_index_mark != :ignore

    cond do
      completed_key?(state, key) ->
        {Map.update!(state, :skipped_completed, &(&1 + 1)), :accepted}

      type == :file and file_covered_by_dir_delete?(state, elem(key, 1), expanded?: true) ->
        {Map.update!(state, :skipped_covered_files, &(&1 + 1)), :accepted}

      Map.has_key?(state.tasks, key) ->
        existing = Map.fetch!(state.tasks, key)
        merged = merge_task(existing, task)
        metrics_delta = merged_task_metrics_delta(existing, merged)
        tasks = Map.put(state.tasks, key, merged)

        state =
          if count_metrics? do
            apply_enqueue_metrics(%{state | tasks: tasks}, type, metrics_delta)
          else
            %{state | tasks: tasks}
          end
          |> put_task_indexes(key)

        trace_delete_queue_enqueued(type, task, key, opts)
        {state, :accepted}

      not actual_index_task? and
        not ephemeral_delete_task?(task) and
        not bypass_path_delete_block_state?(opts) and
          PathDeleteBlockState.delete_blocked?(task) ->
        {Map.update!(state, :path_delete_block_skips, &(&1 + 1)), :accepted}

      true ->
        {tasks, metrics_delta} =
          if enforce_queue_limits?(opts) and queued_type_limit_exhausted?(state, type) do
            {:rejected, 0}
          else
            {Map.put(state.tasks, key, task), new_task_metrics_delta(task)}
          end

        if tasks == :rejected do
          {increment_rejected_task(state, type), :rejected}
        else
          state =
            if count_metrics? do
              apply_enqueue_metrics(%{state | tasks: tasks}, type, metrics_delta)
            else
              %{state | tasks: tasks}
            end
            |> put_task_indexes(key)

          {state, mark_timings, actual_index_mark_entry} =
            if MapSet.member?(state.queued_keys, key) do
              {state, %{}, nil}
            else
              volume_key = volume_key(task, state)

              {{:ok, deferred_actual_index_mark}, mark_us} =
                timed_us(fn ->
                  mark_delete_queued(task, actual_index_mark, volume_key, state, opts)
                end)

              actual_index_mark_entry =
                if Keyword.get(opts, :defer_actual_index_mark?, false),
                  do: deferred_actual_index_mark,
                  else: nil

              state =
                %{
                  state
                  | queued_keys: MapSet.put(state.queued_keys, key),
                    task_volumes: Map.put(state.task_volumes, key, volume_key)
                }
                |> increment_queued_task_counts(key, volume_key)
                |> enqueue_volume_task(volume_key, key, :back)

              mark_timings =
                if is_map(actual_index_mark_entry) do
                  %{}
                else
                  %{
                    actualMarkDeleteQueuedUs: mark_us,
                    actualMarkDeleteQueuedCount: 1
                  }
                end

              {state, mark_timings, actual_index_mark_entry}
            end

          trace_delete_queue_enqueued(type, task, key, opts)

          result =
            enqueue_accept_result(
              task,
              state,
              key,
              opts,
              mark_timings,
              actual_index_mark_entry
            )

          if type == :dir do
            {drop_child_file_tasks(state, elem(key, 1), expanded?: true), result}
          else
            {state, result}
          end
        end
    end
  end

  defp enqueue_accept_result(task, state, key, opts, timings, actual_index_mark_entry) do
    data =
      %{}
      |> maybe_put_pending_journal_result(task, state, key, opts)
      |> maybe_put_enqueue_timings(timings)
      |> maybe_put_actual_index_mark_result(actual_index_mark_entry)

    if map_size(data) == 0 do
      :accepted
    else
      {:accepted, data}
    end
  end

  defp maybe_put_pending_journal_result(data, task, state, key, opts) do
    if Keyword.get(opts, :collect_pending_journal?, false) and
         Map.has_key?(state.task_volumes, key) and journal_delete_task?(task) do
      Map.put(data, :pending_journal, {task, Map.fetch!(state.task_volumes, key)})
    else
      data
    end
  end

  defp maybe_put_enqueue_timings(data, timings) when is_map(timings) and map_size(timings) > 0,
    do: Map.put(data, :timings, timings)

  defp maybe_put_enqueue_timings(data, _timings), do: data

  defp maybe_put_actual_index_mark_result(data, actual_index_mark_entry)
       when is_map(actual_index_mark_entry),
       do: Map.put(data, :actual_index_mark, actual_index_mark_entry)

  defp maybe_put_actual_index_mark_result(data, _actual_index_mark_entry), do: data

  defp timed_us(fun) when is_function(fun, 0) do
    started_us = monotonic_us()
    {fun.(), elapsed_us(started_us)}
  end

  defp monotonic_us, do: System.monotonic_time(:microsecond)

  defp elapsed_us(started_us) when is_integer(started_us) do
    max(System.monotonic_time(:microsecond) - started_us, 0)
  end

  defp us_to_ms(us) when is_integer(us), do: div(max(us, 0) + 999, 1000)
  defp us_to_ms(_us), do: 0

  defp queued_type_limit_exhausted?(state, :file),
    do: positive_limit_reached?(state.max_queued_files, queued_file_count(state))

  defp queued_type_limit_exhausted?(state, :dir),
    do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))

  defp queued_type_limit_exhausted?(state, :empty_dir),
    do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))

  defp queued_type_limit_exhausted?(state, :indexed_dir),
    do: positive_limit_reached?(state.max_queued_dirs, queued_dir_count(state))

  defp positive_limit_reached?(limit, count)
       when is_integer(limit) and limit > 0 and is_integer(count),
       do: count >= limit

  defp positive_limit_reached?(_limit, _count), do: false

  defp enqueue_opts(opts) when is_list(opts) do
    [
      bypass_queue_limits?: Keyword.get(opts, :bypass_queue_limits?, false),
      report?: Keyword.get(opts, :report?, false)
    ]
  end

  defp enqueue_opts(_opts), do: []

  defp enforce_queue_limits?(opts), do: not Keyword.get(opts, :bypass_queue_limits?, false)

  defp increment_rejected_task(state, :file), do: Map.update!(state, :rejected_files, &(&1 + 1))
  defp increment_rejected_task(state, :dir), do: Map.update!(state, :rejected_dirs, &(&1 + 1))

  defp increment_rejected_task(state, :empty_dir),
    do: Map.update!(state, :rejected_dirs, &(&1 + 1))

  defp increment_rejected_task(state, :indexed_dir),
    do: Map.update!(state, :rejected_dirs, &(&1 + 1))

  defp merge_task(existing, task) do
    merged =
      Map.merge(existing, task, fn
        :bytes, left, right -> merge_bytes(left, right)
        :source, left, right -> merge_task_source(left, right)
        _key, _left, right -> right
      end)

    Map.put(
      merged,
      :source,
      merge_task_source(Map.get(existing, :source), Map.get(task, :source))
    )
  end

  defp merge_task_source(left, right) do
    cond do
      live_buffer_source?(left) and live_buffer_source?(right) -> :live_buffer
      live_buffer_source?(left) -> right
      live_buffer_source?(right) -> left
      is_nil(right) -> left
      true -> right
    end
  end

  defp live_buffer_source?(:live_buffer), do: true
  defp live_buffer_source?("live_buffer"), do: true
  defp live_buffer_source?(_source), do: false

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
  defp enqueue_count_key(:empty_dir), do: :enqueued_dirs
  defp enqueue_count_key(:indexed_dir), do: :enqueued_dirs

  defp file_covered_by_dir_delete?(state, path, opts) when is_binary(path) do
    path
    |> file_covering_dirs(opts)
    |> Enum.any?(fn dir_path ->
      dir_key = {:dir, dir_path}
      completed_key?(state, dir_key) or Map.has_key?(state.tasks, dir_key)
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
    dir_path =
      if Keyword.get(opts, :expanded?, false), do: dir_path, else: expanded_path(dir_path)

    keys = Map.get(state.file_keys_by_parent_dir, dir_path, MapSet.new())

    Enum.reduce(keys, state, fn key, state ->
      if Map.has_key?(state.tasks, key) do
        task = Map.fetch!(state.tasks, key)
        :ok = forget_delete_task(task, state, opts)

        state
        |> remove_queued_task_key(key)
        |> Map.update!(:skipped_covered_files, &(&1 + 1))
      else
        remove_task_indexes(state, key)
      end
    end)
  end

  defp remove_queued_task_key(state, key) do
    state
    |> decrement_queued_task_counts(key)
    |> then(fn state ->
      %{
        state
        | tasks: Map.delete(state.tasks, key),
          queued_keys: MapSet.delete(state.queued_keys, key),
          task_volumes: Map.delete(state.task_volumes, key)
      }
    end)
    |> remove_task_indexes(key)
  end

  defp pop_queued_task(state, key) do
    {Map.get(state.tasks, key), remove_queued_task_key(state, key)}
  end

  defp mark_delete_queued(task, actual_index_mark, volume_key, state, opts) do
    deferred_actual_index_mark =
      case actual_index_mark do
        :ignore ->
          :ok = PathDeleteBlockState.mark_delete_queued(task)
          nil

        actual_index_mark ->
          if Keyword.get(opts, :defer_actual_index_mark?, false) do
            actual_index_mark_entry(actual_index_mark)
          else
            :ok = mark_actual_index_delete_queued(actual_index_mark)
            nil
          end
      end

    if Keyword.get(opts, :journal?, true) and journal_delete_task?(task) do
      DeletePendingJournal.put_pending(task, volume_key, state.volume_roots, opts)
    end

    :ok = mark_preview_actual_delete_pending(task, state)

    {:ok, deferred_actual_index_mark}
  end

  defp mark_delete_active(task_or_tasks, volume_key, state) do
    :ok = mark_path_delete_block_state_active(task_or_tasks)

    DeletePendingJournal.put_active(
      journal_delete_tasks(task_or_tasks),
      volume_key,
      state.volume_roots
    )
  end

  defp mark_delete_done(task_or_tasks, state) do
    :ok = mark_path_delete_block_state_done(task_or_tasks)
    :ok = mark_actual_index_delete_done(task_or_tasks)
    :ok = mark_preview_actual_delete_done(task_or_tasks, state)
    DeletePendingJournal.put_done(journal_delete_tasks(task_or_tasks), state.volume_roots)
  end

  defp mark_delete_failed(task_or_tasks, reason, state) do
    :ok = mark_path_delete_block_state_failed(task_or_tasks, reason)
    :ok = mark_actual_index_delete_failed(task_or_tasks)

    DeletePendingJournal.put_failed(
      journal_delete_tasks(task_or_tasks),
      reason,
      state.volume_roots
    )
  end

  defp mark_actual_index_delete_queued(actual_index_mark) do
    case actual_index_mark do
      {:ok, volume_id, camera, hour_key, segment_id, delete_task_id} ->
        _marked =
          ActualIndexState.mark_delete_queued(
            volume_id,
            camera,
            hour_key,
            [segment_id],
            delete_task_id
          )

        :ok

      {:ok_hour, volume_id, camera, hour_key, delete_task_id} ->
        _marked =
          ActualIndexState.mark_hour_delete_queued(
            volume_id,
            camera,
            hour_key,
            delete_task_id
          )

        :ok

      :ignore ->
        :ok
    end
  end

  defp actual_index_mark_entry({:ok, volume_id, camera, hour_key, segment_id, delete_task_id}) do
    %{
      kind: "segment",
      volume_id: volume_id,
      camera: camera,
      hour_key: hour_key,
      segment_id: segment_id,
      delete_task_id: delete_task_id
    }
  end

  defp actual_index_mark_entry({:ok_hour, volume_id, camera, hour_key, delete_task_id}) do
    %{
      kind: "hour",
      volume_id: volume_id,
      camera: camera,
      hour_key: hour_key,
      segment_id: "",
      delete_task_id: delete_task_id
    }
  end

  defp actual_index_mark_entry(:ignore), do: nil

  defp mark_path_delete_block_state_active(task_or_tasks) do
    task_or_tasks
    |> path_delete_block_state_tasks()
    |> mark_path_delete_block_state(:delete_active)
  end

  defp mark_path_delete_block_state_done(task_or_tasks) do
    task_or_tasks
    |> path_delete_block_state_tasks()
    |> mark_path_delete_block_state(:deleted)
  end

  defp mark_path_delete_block_state_failed(task_or_tasks, reason) do
    task_or_tasks
    |> path_delete_block_state_tasks()
    |> mark_path_delete_block_state({:delete_failed, reason})
  end

  defp mark_path_delete_block_state([], _status), do: :ok

  defp mark_path_delete_block_state(tasks, :delete_active),
    do: PathDeleteBlockState.mark_delete_active(tasks)

  defp mark_path_delete_block_state(tasks, :deleted),
    do: PathDeleteBlockState.mark_delete_done(tasks)

  defp mark_path_delete_block_state(tasks, {:delete_failed, reason}),
    do: PathDeleteBlockState.mark_delete_failed(tasks, reason)

  defp path_delete_block_state_tasks(task_or_tasks) do
    task_or_tasks
    |> List.wrap()
    |> Enum.filter(&journal_delete_task?/1)
  end

  defp journal_delete_tasks(task_or_tasks) do
    task_or_tasks
    |> List.wrap()
    |> Enum.filter(&journal_delete_task?/1)
  end

  defp journal_delete_task?(%{source: source})
       when source in [
              :actual_retention_plan,
              "actual_retention_plan",
              :pidx_actual_retention_plan,
              "pidx_actual_retention_plan"
            ],
       do: false

  defp journal_delete_task?(%{"source" => source})
       when source in [
              :actual_retention_plan,
              "actual_retention_plan",
              :pidx_actual_retention_plan,
              "pidx_actual_retention_plan"
            ],
       do: false

  defp journal_delete_task?(task) do
    actual_index_delete_task(task) == :ignore and not pidx_actual_delete_task?(task) and
      not ephemeral_delete_task?(task)
  end

  defp ephemeral_delete_task?(%{source: source}) when source in [:live_buffer, "live_buffer"],
    do: true

  defp ephemeral_delete_task?(%{"source" => source}) when source in [:live_buffer, "live_buffer"],
    do: true

  defp ephemeral_delete_task?(%{metric: metric}) when metric in [:live_buffer, "live_buffer"],
    do: true

  defp ephemeral_delete_task?(%{"metric" => metric}) when metric in [:live_buffer, "live_buffer"],
    do: true

  defp ephemeral_delete_task?(_task), do: false

  defp bypass_path_delete_block_state?(opts) do
    Keyword.get(opts, :bypass_path_delete_block_state?, false)
  end

  defp mark_actual_index_delete_done(task_or_tasks) do
    Enum.each(List.wrap(task_or_tasks), fn task ->
      unless pidx_actual_delete_task?(task) do
        task
        |> actual_index_delete_task_id()
        |> maybe_mark_actual_index_delete_done()

        maybe_mark_actual_index_hour_deleted(task)
      end
    end)
  end

  defp mark_preview_actual_delete_done(task_or_tasks, state) do
    Enum.each(List.wrap(task_or_tasks), &maybe_mark_preview_actual_status(&1, state, :done))
    :ok
  end

  defp mark_preview_actual_delete_pending(task_or_tasks, state) do
    Enum.each(List.wrap(task_or_tasks), &maybe_mark_preview_actual_status(&1, state, :pending))
    :ok
  end

  defp maybe_mark_preview_actual_status(task, state, status) do
    with true <- pidx_actual_delete_task?(task),
         path when is_binary(path) <- task_path(task),
         volume_id when is_binary(volume_id) <- task_volume_id(task),
         volume_root when is_binary(volume_root) <- task_volume_root(task, state),
         writer_id when is_binary(writer_id) <- task_writer_id(task),
         camera when is_binary(camera) <- task_camera_name(task),
         hour_key when is_binary(hour_key) <- task_hour_key(task) do
      _ =
        mark_preview_actual_status(
          status,
          volume_id,
          volume_root,
          writer_id,
          camera,
          hour_key,
          path
        )

      :ok
    else
      _missing -> :ok
    end
  end

  defp mark_preview_actual_status(
         :pending,
         volume_id,
         volume_root,
         writer_id,
         camera,
         hour_key,
         path
       ) do
    PreviewActualIndex.preview_delete_pending(
      volume_id,
      volume_root,
      writer_id,
      camera,
      hour_key,
      path,
      []
    )
  end

  defp mark_preview_actual_status(
         :done,
         volume_id,
         volume_root,
         writer_id,
         camera,
         hour_key,
         path
       ) do
    PreviewActualIndex.preview_delete_done(
      volume_id,
      volume_root,
      writer_id,
      camera,
      hour_key,
      path,
      []
    )
  end

  defp mark_actual_index_delete_failed(task_or_tasks) do
    Enum.each(List.wrap(task_or_tasks), fn task ->
      unless pidx_actual_delete_task?(task) do
        task
        |> actual_index_delete_task_id()
        |> maybe_mark_actual_index_delete_failed()
      end
    end)
  end

  defp maybe_mark_actual_index_delete_done(delete_task_id) when is_binary(delete_task_id) do
    _marked = ActualIndexState.mark_delete_done(delete_task_id)
    :ok
  end

  defp maybe_mark_actual_index_delete_done(_delete_task_id), do: :ok

  defp maybe_mark_actual_index_delete_failed(delete_task_id) when is_binary(delete_task_id) do
    _marked = ActualIndexState.mark_delete_failed(delete_task_id)
    :ok
  end

  defp maybe_mark_actual_index_delete_failed(_delete_task_id), do: :ok

  defp maybe_mark_actual_index_hour_deleted(%{type: type} = task)
       when type in [:dir, :indexed_dir] do
    with volume_id when is_binary(volume_id) <- task_volume_id(task),
         camera when is_binary(camera) <- task_camera_name(task),
         hour_key when is_binary(hour_key) <- task_hour_key(task) do
      _marked = ActualIndexState.mark_hour_deleted(volume_id, camera, hour_key)
      :ok
    else
      _missing -> :ok
    end
  end

  defp maybe_mark_actual_index_hour_deleted(_task), do: :ok

  defp actual_index_delete_task(%{type: :file, path: path} = task) when is_binary(path) do
    with false <- pidx_actual_delete_task?(task),
         volume_id when is_binary(volume_id) <- task_volume_id(task),
         camera when is_binary(camera) <- task_camera_name(task),
         hour_key when is_binary(hour_key) <- task_hour_key(task),
         segment_id when is_binary(segment_id) <- actual_index_segment_id(task),
         delete_task_id when is_binary(delete_task_id) <- actual_index_delete_task_id(task) do
      {:ok, volume_id, camera, hour_key, segment_id, delete_task_id}
    else
      _missing -> :ignore
    end
  end

  defp actual_index_delete_task(%{type: type, path: path} = task)
       when type in [:dir, :indexed_dir] and is_binary(path) do
    with volume_id when is_binary(volume_id) <- task_volume_id(task),
         camera when is_binary(camera) <- task_camera_name(task),
         hour_key when is_binary(hour_key) <- task_hour_key(task),
         delete_task_id when is_binary(delete_task_id) <- actual_index_delete_task_id(task) do
      {:ok_hour, volume_id, camera, hour_key, delete_task_id}
    else
      _missing -> :ignore
    end
  end

  defp actual_index_delete_task(_task), do: :ignore

  defp pidx_actual_delete_task_entry(%{type: :file, path: path} = task, recursive?)
       when is_binary(path) do
    with true <- pidx_actual_delete_task?(task),
         volume_id when is_binary(volume_id) <- task_volume_id(task),
         volume_root when is_binary(volume_root) <- task_volume_root(task, %{}),
         writer_id when is_binary(writer_id) <- task_writer_id(task),
         camera when is_binary(camera) <- task_camera_name(task),
         hour_key when is_binary(hour_key) <- task_hour_key(task) do
      %{
        kind: "preview",
        path: expanded_path(path),
        recursive: recursive?,
        volume_id: volume_id,
        volume_root: volume_root,
        writer_id: writer_id,
        camera: camera,
        hour_key: hour_key,
        segment_id: "",
        delete_task_id: pidx_actual_delete_task_id(task, path),
        preview_format: task_preview_format(task)
      }
    else
      _missing -> nil
    end
  end

  defp pidx_actual_delete_task_entry(_task, _recursive?), do: nil

  defp preview_actual_pending_entry(%{} = task) do
    if pidx_actual_delete_task?(task), do: task, else: nil
  end

  defp preview_actual_pending_entry(_task), do: nil

  defp actual_index_segment_id(%{segment_id: segment_id})
       when is_binary(segment_id) and segment_id != "",
       do: segment_id

  defp actual_index_segment_id(%{segmentId: segment_id})
       when is_binary(segment_id) and segment_id != "",
       do: segment_id

  defp actual_index_segment_id(%{"segment_id" => segment_id})
       when is_binary(segment_id) and segment_id != "",
       do: segment_id

  defp actual_index_segment_id(%{"segmentId" => segment_id})
       when is_binary(segment_id) and segment_id != "",
       do: segment_id

  defp actual_index_segment_id(%{path: path}) when is_binary(path), do: Path.basename(path)
  defp actual_index_segment_id(_task), do: nil

  defp actual_index_delete_task_id(%{actual_index_delete_task_id: id})
       when is_binary(id) and id != "",
       do: id

  defp actual_index_delete_task_id(%{actualIndexDeleteTaskId: id})
       when is_binary(id) and id != "",
       do: id

  defp actual_index_delete_task_id(%{"actual_index_delete_task_id" => id})
       when is_binary(id) and id != "",
       do: id

  defp actual_index_delete_task_id(%{"actualIndexDeleteTaskId" => id})
       when is_binary(id) and id != "",
       do: id

  defp actual_index_delete_task_id(%{path: path}) when is_binary(path), do: path
  defp actual_index_delete_task_id(_task), do: nil

  defp forget_delete_task(task, state, opts) do
    :ok = PathDeleteBlockState.forget(task)

    if Keyword.get(opts, :journal?, true) and journal_delete_task?(task) do
      DeletePendingJournal.put_done(task, state.volume_roots)
    end

    :ok
  end

  defp file_covering_dirs(path, opts) when is_binary(path) do
    path = if Keyword.get(opts, :expanded?, false), do: path, else: expanded_path(path)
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

  defp flush_drain_budget(state) do
    # Flush must not delete files synchronously inside this GenServer. Doing so
    # blocks :delete_done messages from already-running workers and can leave an
    # update drain waiting on stale active tasks. Give the normal async workers
    # enough budget for the current backlog and reply from maybe_reply_flush_waiters/1.
    %{
      ops: max(map_size(state.tasks), 1),
      dirs: max(pending_dir_count(state), 1)
    }
  end

  defp dispatch_workers(state) do
    if state.enabled do
      state = refresh_storage_volume_limits(state)
      available = max(state.max_workers - map_size(state.inflight), 0)
      active_slots = active_task_slots(state)
      dir_slots = active_dir_slots(state)
      dir_volume_counts = inflight_dir_volume_counts(state)

      state
      |> dispatch_next(available, active_slots, dir_slots, dir_volume_counts)
      |> finish_drain_batch()
    else
      %{state | drain_budget: nil}
    end
  end

  defp dispatch_next(state, available, _active_slots, _dir_slots, _dir_volume_counts)
       when available <= 0,
       do: state

  defp dispatch_next(state, _available, 0, _dir_slots, _dir_volume_counts), do: state

  defp dispatch_next(
         %{drain_budget: nil} = state,
         _available,
         _active_slots,
         _dir_slots,
         _dir_volume_counts
       ),
       do: state

  defp dispatch_next(
         %{drain_budget: %{ops: remaining}} = state,
         _available,
         _active_slots,
         _dir_slots,
         _dir_volume_counts
       )
       when remaining <= 0,
       do: state

  defp dispatch_next(
         %{drain_budget: budget} = state,
         available,
         active_slots,
         dir_slots,
         dir_volume_counts
       ) do
    busy_file_volume_keys = inflight_file_volume_keys(state)
    dir_busy_volume_keys = dir_volume_keys_at_limit(state, dir_volume_counts)

    case pop_dispatchable_task(
           state,
           busy_file_volume_keys,
           budget,
           dir_slots,
           dir_busy_volume_keys
         ) do
      {:empty, state} ->
        state

      {:blocked, state} ->
        state

      {task, state} ->
        if dir_budget_exhausted?(task, budget) or active_dir_slots_exhausted?(task, dir_slots) do
          state
          |> put_front_task(task)
          |> exhaust_drain_budget()
        else
          task_volume_key = volume_key(task, state)
          budget = consume_budget(task, state.drain_budget)

          batch_limit =
            worker_batch_limit(state, task, active_slots, dir_slots, available, budget)

          {tasks, state, budget} =
            pop_worker_batch(state, [task], budget, task_volume_key, batch_limit)

          tasks = Enum.map(tasks, &Map.put(&1, :io_volume_key, task_volume_key))
          state = enqueue_volume_if_pending(state, task_volume_key)

          case start_delete_worker(tasks, state.delete_fun) do
            {:ok, ref, _pid, monitor_ref} ->
              :ok = mark_delete_active(tasks, task_volume_key, state)

              dir_volume_counts =
                consume_dir_volume_counts(dir_volume_counts, tasks, task_volume_key)

              state =
                %{
                  state
                  | drain_budget: budget,
                    inflight: Map.put(state.inflight, ref, {tasks, monitor_ref}),
                    worker_monitors: Map.put(state.worker_monitors, monitor_ref, ref)
                }

              dispatch_next(
                state,
                available - 1,
                consume_active_task_slots(active_slots, tasks),
                consume_active_dir_slots(dir_slots, tasks),
                dir_volume_counts
              )

            {:error, reason} ->
              Logger.warning(
                "retention delete queue failed to start worker tasks=#{length(tasks)} reason=#{inspect(reason)}"
              )

              :ok = mark_delete_failed(tasks, reason, state)

              state
              |> Map.update!(:failures, &(&1 + 1))
              |> enqueue_failed_tasks(tasks)
              |> exhaust_drain_budget()
          end
        end
    end
  end

  defp new_drain_budget(state) do
    %{ops: effective_max_ops_per_drain(state), dirs: effective_max_dirs_per_drain(state)}
  end

  defp exhaust_drain_budget(%{drain_budget: nil} = state), do: state

  defp exhaust_drain_budget(%{drain_budget: budget} = state) do
    %{state | drain_budget: %{budget | ops: 0}}
  end

  defp finish_drain_batch(state) do
    cond do
      map_size(state.tasks) == 0 and map_size(state.inflight) == 0 ->
        %{state | drain_budget: nil}

      map_size(state.tasks) > 0 and drain_batch_blocked?(state) and
          blocked_drain_should_reschedule?(state) ->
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

  defp drain_batch_blocked?(state) do
    drain_budget_exhausted?(state) or
      dir_only_queue_with_exhausted_dir_budget?(state)
  end

  defp blocked_drain_should_reschedule?(state) do
    map_size(state.inflight) == 0 or dir_only_backlog_can_use_freed_dir_slot?(state)
  end

  defp dir_only_backlog_can_use_freed_dir_slot?(state) do
    dir_only_queue_with_exhausted_dir_budget?(state) and active_dir_slot_available?(state)
  end

  defp active_dir_slot_available?(state) do
    case active_dir_slots(state) do
      :unbounded -> true
      slots when is_integer(slots) -> slots > 0
      _other -> false
    end
  end

  defp dir_only_queue_with_exhausted_dir_budget?(%{drain_budget: %{dirs: dirs}} = state)
       when dirs <= 0 do
    not pending_file_tasks?(state)
  end

  defp dir_only_queue_with_exhausted_dir_budget?(_state), do: false

  defp pending_file_tasks?(state) do
    queued_file_count(state) > 0
  end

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
    cond do
      default_delete_fun?(delete_fun) and batch_file_tasks?(tasks) ->
        delete_file_tasks_batch(tasks)

      default_delete_fun?(delete_fun) and batch_dir_tasks?(tasks) ->
        delete_dir_tasks_batch(tasks)

      true ->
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

  defp batch_dir_tasks?(tasks) when is_list(tasks) do
    Enum.all?(tasks, &match?(%{type: :dir, path: path} when is_binary(path), &1))
  end

  defp delete_file_tasks_batch(tasks) do
    DiskIoScheduler.run(
      delete_lane(:delete_file, tasks),
      task_io_volume_key(tasks),
      fn ->
        do_delete_file_tasks_batch(tasks)
      end,
      metrics: &delete_batch_metrics/1
    )
  end

  defp do_delete_file_tasks_batch(tasks) do
    case rm_files_without_listing(tasks) do
      {:indexed_ok, counters, failed_results} ->
        {:indexed_file_batch, counters, failed_results}

      {:ok, counters} ->
        {:file_batch, counters}

      {:error, _reason} ->
        delete_file_tasks_individually(tasks)
    end
  end

  defp delete_file_tasks_individually(tasks) do
    {:batch,
     Enum.map(tasks, fn task ->
       result =
         try do
           do_delete_file_task(task)
         catch
           kind, reason -> {:error, {kind, reason}}
         end

       {task, result}
     end)}
  end

  defp delete_dir_tasks_batch(tasks) do
    DiskIoScheduler.run(
      delete_lane(:delete_dir, tasks),
      task_io_volume_key(tasks),
      fn ->
        do_delete_dir_tasks_batch(tasks)
      end,
      metrics: &delete_batch_metrics/1
    )
  end

  defp do_delete_dir_tasks_batch(tasks) do
    case rm_dirs_without_listing(tasks) do
      {:indexed_ok, results} ->
        {:indexed_batch, results}

      {:ok, counters_by_path} ->
        {:batch, Enum.map(tasks, &{&1, {:ok, Map.fetch!(counters_by_path, &1.path)}})}

      {:error, _reason} ->
        delete_dir_tasks_individually(tasks)
    end
  end

  defp delete_dir_tasks_individually(tasks) do
    {:batch,
     Enum.map(tasks, fn task ->
       result =
         try do
           do_delete_dir_task(task)
         catch
           kind, reason -> {:error, {kind, reason}}
         end

       {task, result}
     end)}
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
    :ok = mark_delete_done(task, state)

    {apply_successful_delete(state, task, counters, trace_enabled?: TraceRegistry.enabled?()),
     :dispatch}
  end

  defp apply_worker_result(state, tasks, {:file_batch, counters}) when is_map(counters) do
    :ok = mark_delete_done(tasks, state)
    state = apply_successful_file_batch_delete(state, counters)
    action = if map_size(state.tasks) == 0, do: :retry_later, else: :dispatch

    {state, action}
  end

  defp apply_worker_result(state, _tasks, {:indexed_file_batch, counters, failed_results})
       when is_map(counters) and is_list(failed_results) do
    state = apply_successful_file_batch_delete(state, counters)
    {state, failed_count} = apply_failed_delete_results(state, failed_results)
    action = worker_batch_action(state, failed_count)

    {state, action}
  end

  defp apply_worker_result(state, _tasks, {:indexed_batch, results}) do
    apply_batch_worker_results(state, results,
      actual_committed?: true,
      trace_enabled?: TraceRegistry.enabled?()
    )
  end

  defp apply_worker_result(state, _tasks, {:batch, results}) do
    apply_batch_worker_results(state, results,
      actual_committed?: false,
      trace_enabled?: TraceRegistry.enabled?()
    )
  end

  defp apply_worker_result(state, task, {:error, reason}) do
    Logger.warning("retention delete queue failed path=#{task.path} reason=#{inspect(reason)}")

    trace_delete_queue_failed(task, reason)
    :ok = mark_delete_failed(task, reason, state)

    state =
      state
      |> Map.update!(:failures, &(&1 + 1))
      |> enqueue_failed_task(task)

    action = if map_size(state.tasks) > 1, do: :dispatch, else: :retry_later
    {state, action}
  end

  defp apply_batch_worker_results(state, results, opts) do
    actual_committed? = Keyword.get(opts, :actual_committed?, false)

    {state, failed_count, done_tasks} =
      Enum.reduce(results, {state, 0, []}, fn
        {task, {:ok, counters}}, {state, failed_count, done_tasks} ->
          {
            apply_successful_delete(state, task, counters, opts),
            failed_count,
            [task | done_tasks]
          }

        {task, {:error, reason}}, {state, failed_count, done_tasks} ->
          Logger.warning(
            "retention delete queue failed path=#{task.path} reason=#{inspect(reason)}"
          )

          trace_delete_queue_failed(task, reason)
          :ok = mark_delete_failed(task, reason, state)

          {
            state
            |> Map.update!(:failures, &(&1 + 1))
            |> enqueue_failed_task(task),
            failed_count + 1,
            done_tasks
          }
      end)

    unless actual_committed? do
      :ok = mark_delete_done(Enum.reverse(done_tasks), state)
    end

    action = worker_batch_action(state, failed_count)

    {state, action}
  end

  defp enqueue_failed_task(state, task) do
    state
    |> Map.update!(:retries, &(&1 + 1))
    |> enqueue_task(task, count_metrics?: false)
  end

  defp enqueue_failed_tasks(state, tasks) when is_list(tasks) do
    Enum.reduce(tasks, state, &enqueue_failed_task(&2, &1))
  end

  defp apply_failed_delete_results(state, results) when is_list(results) do
    Enum.reduce(results, {state, 0}, fn
      {task, {:error, reason}}, {state, failed_count} ->
        Logger.warning(
          "retention delete queue failed path=#{task.path} reason=#{inspect(reason)}"
        )

        trace_delete_queue_failed(task, reason)
        :ok = mark_delete_failed(task, reason, state)

        state =
          state
          |> Map.update!(:failures, &(&1 + 1))
          |> enqueue_failed_task(task)

        {state, failed_count + 1}

      _result, acc ->
        acc
    end)
  end

  defp worker_batch_action(state, failed_count) do
    cond do
      map_size(state.tasks) == 0 ->
        :retry_later

      failed_count > 0 and map_size(state.tasks) <= failed_count ->
        :retry_later

      true ->
        :dispatch
    end
  end

  defp apply_runtime_enabled(%{enabled: false} = state) do
    state
    |> cancel_timer()
    |> Map.put(:drain_budget, nil)
  end

  defp apply_runtime_enabled(%{enabled: true} = state) do
    if map_size(state.tasks) > 0 and map_size(state.inflight) == 0 do
      schedule_drain(state)
    else
      state
    end
  end

  defp task_key(type, path), do: {type, expanded_path(path)}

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

  defp dir_budget_exhausted?(%{type: type}, %{dirs: remaining})
       when type in [:dir, :empty_dir, :indexed_dir] and remaining <= 0,
       do: true

  defp dir_budget_exhausted?(_task, _budget), do: false

  defp active_dir_slots_exhausted?(%{type: type}, 0)
       when type in [:dir, :empty_dir, :indexed_dir],
       do: true

  defp active_dir_slots_exhausted?(_task, _dir_slots), do: false

  defp consume_budget(%{type: type}, budget) when type in [:dir, :empty_dir, :indexed_dir] do
    %{budget | ops: budget.ops - 1, dirs: budget.dirs - 1}
  end

  defp consume_budget(_task, budget), do: %{budget | ops: budget.ops - 1}

  defp pop_worker_batch(state, [%{type: type} | _rest] = tasks, budget, volume_key, batch_limit)
       when type in [:dir, :empty_dir, :indexed_dir] do
    cond do
      length(tasks) >= batch_limit ->
        {Enum.reverse(tasks), state, budget}

      budget.ops <= 0 or budget.dirs <= 0 ->
        {Enum.reverse(tasks), state, budget}

      true ->
        case pop_same_volume_dir_task(state, volume_key, budget) do
          {:empty, state} ->
            {Enum.reverse(tasks), state, budget}

          {:blocked, state} ->
            {Enum.reverse(tasks), state, budget}

          {task, state} ->
            pop_worker_batch(
              state,
              [task | tasks],
              consume_budget(task, budget),
              volume_key,
              batch_limit
            )
        end
    end
  end

  defp pop_worker_batch(state, tasks, budget, volume_key, batch_limit) do
    cond do
      length(tasks) >= batch_limit ->
        {Enum.reverse(tasks), state, budget}

      budget.ops <= 0 ->
        {Enum.reverse(tasks), state, budget}

      true ->
        case pop_same_volume_task(state, volume_key, budget) do
          {:empty, state} ->
            {Enum.reverse(tasks), state, budget}

          {:blocked, state} ->
            {Enum.reverse(tasks), state, budget}

          {%{type: type} = task, state} when type in [:dir, :empty_dir, :indexed_dir] ->
            {Enum.reverse(tasks), put_front_task(state, task), budget}

          {task, state} ->
            pop_worker_batch(
              state,
              [task | tasks],
              consume_budget(task, budget),
              volume_key,
              batch_limit
            )
        end
    end
  end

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

  defp pop_same_volume_dir_task(state, volume_key, budget) do
    volume_queue = Map.get(state.volume_queues, volume_key, new_volume_queue())

    case :queue.out(volume_queue.dirs) do
      {:empty, _dirs} ->
        {:empty, state}

      {{:value, key}, dirs} ->
        task = Map.get(state.tasks, key)
        volume_queue = %{volume_queue | dirs: dirs}

        cond do
          is_nil(task) ->
            state =
              state
              |> put_volume_queue(volume_key, volume_queue)
              |> remove_queued_task_key(key)

            pop_same_volume_dir_task(state, volume_key, budget)

          dir_budget_exhausted?(task, budget) ->
            volume_queue = %{volume_queue | dirs: :queue.in_r(key, dirs)}
            {:blocked, put_volume_queue(state, volume_key, volume_queue)}

          true ->
            state =
              state
              |> put_volume_queue(volume_key, volume_queue)
              |> remove_queued_task_key(key)

            {task, state}
        end
    end
  end

  defp pop_dispatchable_task(
         state,
         busy_file_volume_keys,
         budget,
         dir_slots,
         dir_busy_volume_keys
       ) do
    pop_dispatchable_task(
      state,
      busy_file_volume_keys,
      budget,
      dir_slots,
      dir_busy_volume_keys,
      :queue.len(state.volume_order)
    )
  end

  defp pop_dispatchable_task(
         state,
         _busy_file_volume_keys,
         _budget,
         _dir_slots,
         _dir_busy_volume_keys,
         remaining
       )
       when remaining <= 0,
       do: {:blocked, state}

  defp pop_dispatchable_task(
         state,
         busy_file_volume_keys,
         budget,
         dir_slots,
         dir_busy_volume_keys,
         remaining
       ) do
    case pop_volume_key(state) do
      {:empty, state} ->
        {:empty, state}

      {:blocked, state} ->
        {:blocked, state}

      {volume_key, state} ->
        case pop_dispatchable_task_from_volume(
               state,
               volume_key,
               budget,
               dir_slots,
               dir_busy_volume_keys,
               busy_file_volume_keys
             ) do
          result when elem(result, 0) in [:empty, :blocked] ->
            {_status, state} = result

            state
            |> enqueue_volume_if_pending(volume_key)
            |> pop_dispatchable_task(
              busy_file_volume_keys,
              budget,
              dir_slots,
              dir_busy_volume_keys,
              remaining - 1
            )

          {task, state} ->
            {task, state}
        end
    end
  end

  defp pop_dispatchable_task_from_volume(
         state,
         volume_key,
         budget,
         dir_slots,
         dir_busy_volume_keys,
         busy_file_volume_keys
       ) do
    if dir_dispatch_available?(budget, dir_slots, volume_key, dir_busy_volume_keys) do
      # A long file unlink must not serialize a whole volume when expired hour
      # directories are queued behind it. Directory deletes have their own
      # global/per-volume caps and are the fastest way to relieve retention
      # pressure, so only block additional file tasks on a file-busy volume.
      case pop_same_volume_dir_task(state, volume_key, budget) do
        {:empty, state} ->
          pop_file_task_from_volume(state, volume_key, busy_file_volume_keys)

        {:blocked, state} ->
          pop_file_task_from_volume(state, volume_key, busy_file_volume_keys)

        {%{type: type} = task, state} when type in [:dir, :empty_dir, :indexed_dir] ->
          {task, state}
      end
    else
      pop_file_task_from_volume(state, volume_key, busy_file_volume_keys)
    end
  end

  defp dir_dispatch_available?(budget, dir_slots, volume_key, dir_busy_volume_keys) do
    not dir_budget_exhausted?(%{type: :dir}, budget) and
      not active_dir_slots_exhausted?(%{type: :dir}, dir_slots) and
      not MapSet.member?(dir_busy_volume_keys, volume_key)
  end

  defp pop_file_task_from_volume(state, volume_key, busy_file_volume_keys) do
    if MapSet.member?(busy_file_volume_keys, volume_key) do
      {:blocked, state}
    else
      pop_file_task_from_volume(state, volume_key)
    end
  end

  defp pop_volume_key(state) do
    pop_volume_key(state, :queue.len(state.volume_order))
  end

  defp pop_volume_key(state, remaining) when remaining <= 0,
    do: {:blocked, state}

  defp pop_volume_key(%{volume_order: volume_order} = state, remaining) do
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
            pop_volume_key(state, remaining - 1)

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

        case pop_queued_task(state, key) do
          {nil, state} ->
            pop_task_from_volume(state, volume_key)

          {task, tasks} ->
            {task, tasks}
        end
    end
  end

  defp pop_file_task_from_volume(state, volume_key) do
    volume_queue = Map.get(state.volume_queues, volume_key, new_volume_queue())

    case :queue.out(volume_queue.files) do
      {:empty, _files} ->
        {:empty, state}

      {{:value, key}, files} ->
        volume_queue = %{volume_queue | files: files}
        state = put_volume_queue(state, volume_key, volume_queue)

        case pop_queued_task(state, key) do
          {nil, state} ->
            pop_file_task_from_volume(state, volume_key)

          {task, tasks} ->
            {task, tasks}
        end
    end
  end

  defp put_front_task(state, %{type: type, path: path} = task)
       when type in [:file, :dir, :empty_dir, :indexed_dir] do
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
      |> increment_queued_task_counts(key, volume_key)
      |> put_task_indexes(key)
      |> enqueue_volume_task(volume_key, key, :front)
    end
  end

  defp enqueue_volume_task(state, volume_key, key, direction) do
    volume_queue = Map.get(state.volume_queues, volume_key, new_volume_queue())

    # Directory tasks delete whole expired hour directories and are the
    # pressure-relief path for dense retention backlogs. Keep a per-volume
    # priority queue so dirs are drained ahead of per-segment files without
    # reversing FIFO order among dirs. maxDirsPerDrain still bounds recursive
    # rm work; file tasks left behind by a successful dir delete become cheap
    # enoent no-ops.
    volume_queue =
      Map.update!(volume_queue, volume_queue_bucket(key), fn queue ->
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
    %{dirs: :queue.new(), files: :queue.new()}
  end

  defp volume_queue_bucket({type, _path}) when type in [:dir, :empty_dir, :indexed_dir],
    do: :dirs

  defp volume_queue_bucket({:file, _path}), do: :files

  defp pop_volume_queue_key(volume_queue) do
    case :queue.out(volume_queue.dirs) do
      {{:value, _key} = value, dirs} ->
        {value, %{volume_queue | dirs: dirs}}

      {:empty, _dirs} ->
        case :queue.out(volume_queue.files) do
          {{:value, _key} = value, files} -> {value, %{volume_queue | files: files}}
          {:empty, _files} -> {:empty, volume_queue}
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
    :queue.is_empty(volume_queue.dirs) and :queue.is_empty(volume_queue.files)
  end

  defp pending_dir_count(state) do
    queued_dir_count(state)
  end

  defp inflight_volume_keys(state) do
    state.inflight
    |> Enum.reduce(MapSet.new(), fn {_ref, {task, _monitor_ref}}, acc ->
      task
      |> List.wrap()
      |> Enum.reduce(acc, &MapSet.put(&2, volume_key(&1, state)))
    end)
  end

  defp inflight_file_volume_keys(state) do
    state.inflight
    |> Enum.reduce(MapSet.new(), fn {_ref, {tasks, _monitor_ref}}, acc ->
      tasks = List.wrap(tasks)

      if Enum.any?(tasks, &match?(%{type: :file}, &1)) do
        Enum.reduce(tasks, acc, &MapSet.put(&2, volume_key(&1, state)))
      else
        acc
      end
    end)
  end

  defp inflight_task_count(state) do
    Enum.reduce(state.inflight, 0, fn {_ref, {tasks, _monitor_ref}}, acc ->
      acc + length(List.wrap(tasks))
    end)
  end

  defp inflight_dir_task_count(state) do
    Enum.reduce(state.inflight, 0, fn {_ref, {tasks, _monitor_ref}}, acc ->
      acc + Enum.count(List.wrap(tasks), &dir_task?/1)
    end)
  end

  defp inflight_dir_worker_count(state) do
    Enum.count(state.inflight, fn {_ref, {tasks, _monitor_ref}} ->
      Enum.any?(List.wrap(tasks), &dir_task?/1)
    end)
  end

  defp inflight_dir_volume_counts(state) do
    Enum.reduce(state.inflight, %{}, fn {_ref, {tasks, _monitor_ref}}, acc ->
      case Enum.find(List.wrap(tasks), &dir_task?/1) do
        %{type: type} = task when type in [:dir, :empty_dir, :indexed_dir] ->
          Map.update(acc, volume_key(task, state), 1, &(&1 + 1))

        _task ->
          acc
      end
    end)
  end

  defp active_task_slots(%{max_active_tasks: max_active_tasks} = state)
       when is_integer(max_active_tasks) and max_active_tasks > 0 do
    max(max_active_tasks - inflight_task_count(state), 0)
  end

  defp active_task_slots(_state), do: :unbounded

  defp worker_batch_limit(state, %{type: type}, active_slots, dir_slots, available, budget)
       when type in [:dir, :empty_dir, :indexed_dir] do
    fair_dir_limit =
      budget
      |> current_worker_dir_budget()
      |> ceil_div(max(available_dir_workers(available, dir_slots), 1))

    [
      state.max_tasks_per_worker,
      max_dirs_per_worker_for_dispatch(state),
      active_slots,
      fair_dir_limit
    ]
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> 1 end)
    |> max(1)
  end

  defp worker_batch_limit(state, _task, :unbounded, _dir_slots, _available, _budget),
    do: state.max_tasks_per_worker

  defp worker_batch_limit(state, _task, active_slots, _dir_slots, _available, _budget)
       when is_integer(active_slots) do
    min(state.max_tasks_per_worker, max(active_slots, 1))
  end

  defp current_worker_dir_budget(%{dirs: dirs}) when is_integer(dirs) and dirs >= 0, do: dirs + 1
  defp current_worker_dir_budget(_budget), do: 1

  defp max_dirs_per_worker_for_dispatch(%{max_active_dirs_per_volume: max_active_dirs_per_volume})
       when is_integer(max_active_dirs_per_volume) and max_active_dirs_per_volume > 1,
       do: 1

  defp max_dirs_per_worker_for_dispatch(state), do: state.max_dirs_per_worker

  defp available_dir_workers(available, dir_slots) when is_integer(available) and available > 0 do
    case dir_slots do
      slots when is_integer(slots) and slots > 0 -> min(available, slots)
      _other -> available
    end
  end

  defp available_dir_workers(_available, dir_slots) when is_integer(dir_slots) and dir_slots > 0,
    do: dir_slots

  defp available_dir_workers(_available, _dir_slots), do: 1

  defp ceil_div(value, divisor) when is_integer(value) and is_integer(divisor) and divisor > 0 do
    div(max(value, 1) + divisor - 1, divisor)
  end

  defp consume_active_task_slots(:unbounded, _tasks), do: :unbounded

  defp consume_active_task_slots(active_slots, tasks) when is_integer(active_slots) do
    max(active_slots - length(tasks), 0)
  end

  defp active_dir_slots(%{max_active_dirs: max_active_dirs} = state)
       when is_integer(max_active_dirs) and max_active_dirs > 0 do
    max(max_active_dirs - inflight_dir_worker_count(state), 0)
  end

  defp active_dir_slots(_state), do: :unbounded

  defp consume_active_dir_slots(:unbounded, _tasks), do: :unbounded

  defp consume_active_dir_slots(dir_slots, tasks) when is_integer(dir_slots) do
    decrement = if Enum.any?(List.wrap(tasks), &dir_task?/1), do: 1, else: 0
    max(dir_slots - decrement, 0)
  end

  defp consume_dir_volume_counts(dir_volume_counts, tasks, volume_key) do
    if Enum.any?(List.wrap(tasks), &dir_task?/1) do
      Map.update(dir_volume_counts, volume_key, 1, &(&1 + 1))
    else
      dir_volume_counts
    end
  end

  defp dir_volume_keys_at_limit(
         %{max_active_dirs_per_volume: max_active_dirs_per_volume},
         dir_volume_counts
       )
       when is_integer(max_active_dirs_per_volume) and max_active_dirs_per_volume > 0 do
    # A recursive hour-directory delete can occupy the same filesystem metadata
    # path that archive writers need for fresh segments. The global dir cap
    # limits total pressure; this per-volume cap prevents one busy volume from
    # consuming the whole allowance and stalling writes on that disk.
    dir_volume_counts
    |> Enum.flat_map(fn {volume_key, count} ->
      if count >= max_active_dirs_per_volume, do: [volume_key], else: []
    end)
    |> MapSet.new()
  end

  defp dir_volume_keys_at_limit(_state, _dir_volume_counts), do: MapSet.new()

  defp effective_max_ops_per_drain(%{max_active_tasks: max_active_tasks} = state)
       when is_integer(max_active_tasks) and max_active_tasks > 0 do
    min(state.max_ops_per_drain, max_active_tasks)
  end

  defp effective_max_ops_per_drain(state), do: state.max_ops_per_drain

  defp effective_max_dirs_per_drain(%{max_active_dirs: max_active_dirs} = state)
       when is_integer(max_active_dirs) and max_active_dirs > 0 do
    min(
      state.max_dirs_per_drain,
      max_active_dirs * max(max_dirs_per_worker_for_dispatch(state), 1)
    )
  end

  defp effective_max_dirs_per_drain(state), do: state.max_dirs_per_drain

  defp pending_volume_count(state) do
    state.volume_queues
    |> Map.keys()
    |> MapSet.new()
    |> MapSet.union(inflight_volume_keys(state))
    |> MapSet.size()
  end

  defp volume_key(%{volume_id: volume_id}, _state) when is_binary(volume_id) and volume_id != "",
    do: {:volume, volume_id}

  defp volume_key(%{volumeId: volume_id}, _state) when is_binary(volume_id) and volume_id != "",
    do: {:volume, volume_id}

  defp volume_key(%{"volume_id" => volume_id}, _state)
       when is_binary(volume_id) and volume_id != "",
       do: {:volume, volume_id}

  defp volume_key(%{"volumeId" => volume_id}, _state)
       when is_binary(volume_id) and volume_id != "",
       do: {:volume, volume_id}

  defp volume_key(%{path: path}, %{volume_roots: volume_roots}) do
    expanded_path = expanded_path(path)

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
    cond do
      Enum.any?(tasks, &unsafe_rm_rf_path?(expanded_path(&1.path))) ->
        {:error, :unsafe_path}

      true ->
        case rm_indexed_tasks_without_listing(tasks, false) do
          {:ok, successful_tasks, failed_results} ->
            {:indexed_ok, delete_file_batch_counters(successful_tasks), failed_results}

          :ignore ->
            rm_files_without_listing_generic(tasks)

          :unavailable ->
            rm_files_without_listing_generic(tasks)

          {:error, _reason} = error ->
            error
        end
    end
  end

  defp rm_dirs_without_listing(tasks) when is_list(tasks) do
    cond do
      Enum.any?(tasks, &unsafe_rm_rf_path?(expanded_path(&1.path))) ->
        {:error, :unsafe_path}

      true ->
        case rm_indexed_tasks_without_listing(tasks, true) do
          {:ok, successful_tasks, failed_results} ->
            counters_by_path = delete_dir_batch_counters(successful_tasks)

            results =
              indexed_dir_batch_results(tasks, counters_by_path, failed_results)

            {:indexed_ok, results}

          :ignore ->
            rm_dirs_without_listing_generic(tasks)

          :unavailable ->
            rm_dirs_without_listing_generic(tasks)

          {:error, _reason} = error ->
            error
        end
    end
  end

  defp rm_files_without_listing_generic(tasks) do
    paths = Enum.map(tasks, &expanded_path(&1.path))

    case RawFileIO.rm_batch(paths, false, delete_io_opts(:delete_file, tasks)) do
      :ok ->
        {:ok, delete_file_batch_counters(tasks)}

      {:error, reason} when reason in [:disabled, :unavailable] ->
        rm_files_system(paths, tasks)

      {:error, {path, reason}} ->
        {:error, {:rm_files_failed, path, reason}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp rm_dirs_without_listing_generic(tasks) do
    paths = Enum.map(tasks, &expanded_path(&1.path))

    case RawFileIO.rm_batch(paths, true, delete_io_opts(:delete_dir, tasks)) do
      :ok ->
        {:ok, delete_dir_batch_counters(tasks)}

      {:error, reason} when reason in [:disabled, :unavailable] ->
        rm_dirs_system(paths, tasks)

      {:error, {path, reason}} ->
        {:error, {:rm_dirs_failed, path, reason}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp rm_indexed_tasks_without_listing(tasks, recursive?) do
    with {:ok, entries} <- indexed_retention_delete_entries(tasks, recursive?),
         {:ok, %{failures: failures}} <- ActualIndexState.retention_delete_batch(entries) do
      failed_by_path = failed_delete_results_by_path(failures)

      successful_tasks =
        Enum.reject(tasks, fn task ->
          Map.has_key?(failed_by_path, expanded_path(task.path))
        end)

      failed_results =
        tasks
        |> Enum.flat_map(fn task ->
          path = expanded_path(task.path)

          case Map.fetch(failed_by_path, path) do
            {:ok, reason} -> [{task, {:error, reason}}]
            :error -> []
          end
        end)

      {:ok, successful_tasks, failed_results}
    else
      :ignore -> :ignore
      :unavailable -> :unavailable
      {:error, _reason} = error -> error
      _other -> :unavailable
    end
  end

  defp indexed_retention_delete_entries(tasks, recursive?) do
    tasks
    |> Enum.reduce_while([], fn task, entries ->
      path = expanded_path(task.path)

      case pidx_actual_delete_task_entry(task, recursive?) || actual_index_delete_task(task) do
        %{kind: "preview"} = entry ->
          {:cont, [entry | entries]}

        {:ok, volume_id, camera, hour_key, segment_id, delete_task_id} ->
          {:cont,
           [
             %{
               kind: "segment",
               path: path,
               recursive: recursive?,
               volume_id: volume_id,
               volume_root: task_volume_root(task, %{}) || "",
               writer_id: task_writer_id(task),
               camera: camera,
               hour_key: hour_key,
               segment_id: segment_id,
               delete_task_id: delete_task_id,
               preview_format: ""
             }
             | entries
           ]}

        {:ok_hour, volume_id, camera, hour_key, delete_task_id} ->
          {:cont,
           [
             %{
               kind: "hour",
               path: path,
               recursive: recursive?,
               volume_id: volume_id,
               volume_root: task_volume_root(task, %{}) || "",
               writer_id: task_writer_id(task),
               camera: camera,
               hour_key: hour_key,
               segment_id: "",
               delete_task_id: delete_task_id,
               preview_format: ""
             }
             | entries
           ]}

        :ignore ->
          {:halt, :ignore}
      end
    end)
    |> case do
      :ignore -> :ignore
      [] -> :ignore
      entries -> {:ok, Enum.reverse(entries)}
    end
  end

  defp failed_delete_results_by_path(failures) when is_list(failures) do
    failures
    |> Enum.flat_map(fn
      {path, reason} when is_binary(path) -> [{path, reason}]
      _other -> []
    end)
    |> Map.new()
  end

  defp failed_delete_results_by_path(_failures), do: %{}

  defp indexed_dir_batch_results(tasks, counters_by_path, failed_results) do
    failed_by_path =
      failed_results
      |> Enum.map(fn {task, {:error, reason}} -> {expanded_path(task.path), reason} end)
      |> Map.new()

    Enum.map(tasks, fn task ->
      path = expanded_path(task.path)

      case Map.fetch(failed_by_path, path) do
        {:ok, reason} -> {task, {:error, reason}}
        :error -> {task, {:ok, Map.fetch!(counters_by_path, task.path)}}
      end
    end)
  end

  defp rm_files_system(paths, tasks) do
    case System.find_executable("rm") do
      nil ->
        {:error, :missing_rm}

      rm ->
        case System.cmd(rm, ["-f", "--" | paths], stderr_to_stdout: true) do
          {_output, 0} -> {:ok, delete_file_batch_counters(tasks)}
          {output, status} -> {:error, {:rm_files_failed, status, String.slice(output, 0, 500)}}
        end
    end
  end

  defp rm_dirs_system(paths, tasks) do
    case System.find_executable("rm") do
      nil ->
        {:error, :missing_rm}

      rm ->
        case System.cmd(rm, ["-rf", "--" | paths], stderr_to_stdout: true) do
          {_output, 0} -> {:ok, delete_dir_batch_counters(tasks)}
          {output, status} -> {:error, {:rm_dirs_failed, status, String.slice(output, 0, 500)}}
        end
    end
  end

  defp delete_file_batch_counters(tasks) do
    Enum.reduce(tasks, %{files: 0, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 0}, fn
      task, acc ->
        bytes = file_bytes(task.path, Map.get(task, :bytes))

        %{acc | files: acc.files + 1, bytes: acc.bytes + bytes}
    end)
  end

  defp delete_dir_batch_counters(tasks) do
    tasks
    |> Enum.map(fn task ->
      bytes = file_bytes(task.path, Map.get(task, :bytes))

      # A batched `rm -rf` only reports success for the whole batch. It does
      # not tell us which paths actually existed, so index estimates must not
      # be counted as confirmed physical delete throughput unless this task was
      # produced from a catalog-confirmed whole-hour summary.
      counters =
        successful_dir_delete_counters(bytes,
          physical_bytes: dir_physical_bytes(task, bytes),
          files: dir_files_estimate(task)
        )

      {task.path, maybe_prune_empty_hour_parent_dirs(counters, task)}
    end)
    |> Map.new()
  end

  defp delete_task(%{type: :file} = task) do
    DiskIoScheduler.run(
      delete_lane(:delete_file, task),
      task_io_volume_key(task),
      fn ->
        do_delete_file_task(task)
      end,
      metrics: &delete_task_metrics/1
    )
  end

  defp delete_task(%{type: :dir} = task) do
    DiskIoScheduler.run(
      delete_lane(:delete_dir, task),
      task_io_volume_key(task),
      fn -> do_delete_dir_task(task) end,
      metrics: &delete_task_metrics/1
    )
  end

  defp delete_task(%{type: :empty_dir} = task) do
    DiskIoScheduler.run(
      delete_lane(:delete_dir, task),
      task_io_volume_key(task),
      fn -> do_delete_empty_dir_task(task) end,
      metrics: &delete_task_metrics/1
    )
  end

  defp delete_task(%{type: :indexed_dir} = task) do
    DiskIoScheduler.run(
      delete_lane(:delete_dir, task),
      task_io_volume_key(task),
      fn -> do_delete_indexed_dir_task(task) end,
      metrics: &delete_task_metrics/1
    )
  end

  defp do_delete_file_task(%{type: :file, path: path, bytes: bytes} = task) do
    bytes = file_bytes(path, bytes)

    case RawFileIO.rm(path, delete_io_opts(:delete_file, task)) do
      :ok ->
        {:ok, %{files: 1, dirs: 0, bytes: bytes, missing_files: 0, missing_dirs: 0}}

      {:error, :enoent} ->
        {:ok, %{files: 0, dirs: 0, bytes: 0, missing_files: 1, missing_dirs: 0}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp do_delete_dir_task(%{type: :dir, path: path, bytes: bytes} = task) do
    bytes = if is_integer(bytes) and bytes > 0, do: bytes, else: 0

    case RawFileIO.rm_rf(path, delete_io_opts(:delete_dir, task)) do
      :missing ->
        {:ok, %{files: 0, dirs: 0, bytes: 0, missing_files: 0, missing_dirs: 1}}

      :ok ->
        counters =
          bytes
          |> successful_dir_delete_counters(
            physical_bytes: dir_physical_bytes(task, bytes),
            files: dir_files_estimate(task)
          )
          |> maybe_prune_empty_hour_parent_dirs(task)

        {:ok, counters}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp do_delete_empty_dir_task(%{type: :empty_dir, path: path} = task) do
    case RawFileIO.rmdir(path, delete_io_opts(:delete_dir, task)) do
      :ok ->
        parent_dirs = prune_empty_dir_parents(task)

        {:ok,
         %{
           files: 0,
           dirs: 1,
           bytes: 0,
           physical_bytes: 0,
           missing_files: 0,
           missing_dirs: 0,
           parent_dirs: parent_dirs
         }}

      {:error, reason} when reason in [:enoent, :enotdir] ->
        {:ok,
         %{files: 0, dirs: 0, bytes: 0, physical_bytes: 0, missing_files: 0, missing_dirs: 1}}

      {:error, reason} when reason in [:enotempty, :eexist] ->
        {:ok,
         %{files: 0, dirs: 0, bytes: 0, physical_bytes: 0, missing_files: 0, missing_dirs: 0}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp do_delete_indexed_dir_task(%{type: :indexed_dir, path: path} = task) do
    with {:ok, counters} <- delete_indexed_dir_files(task),
         counters <- delete_indexed_dir_cleanup_dirs(task, counters) do
      case RawFileIO.rmdir(path, delete_io_opts(:delete_dir, task)) do
        :ok ->
          parent_dirs = prune_empty_dir_parents(task)

          {:ok,
           counters
           |> Map.update!(:dirs, &(&1 + 1))
           |> Map.put(:parent_dirs, parent_dirs)}

        {:error, reason} when reason in [:enoent, :enotdir] ->
          {:ok, Map.update!(counters, :missing_dirs, &(&1 + 1))}

        {:error, reason} when reason in [:enotempty, :eexist] ->
          delete_nonempty_indexed_dir_remainder(path, task, counters, reason)

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp delete_indexed_dir_files(%{files: files} = task) when is_list(files) do
    Enum.reduce_while(files, {:ok, empty_indexed_dir_counters()}, fn file, {:ok, counters} ->
      path = indexed_dir_file_path(file)
      bytes = indexed_dir_file_bytes(file)

      case RawFileIO.rm(path, delete_io_opts(:delete_file, task)) do
        :ok ->
          counters =
            counters
            |> Map.update!(:files, &(&1 + 1))
            |> Map.update!(:bytes, &(&1 + bytes))
            |> Map.update!(:physical_bytes, &(&1 + bytes))

          {:cont, {:ok, counters}}

        {:error, :enoent} ->
          {:cont, {:ok, Map.update!(counters, :missing_files, &(&1 + 1))}}

        {:error, reason} ->
          {:halt, {:error, {:indexed_dir_file_delete_failed, path, reason}}}
      end
    end)
  end

  defp delete_indexed_dir_files(task) do
    delete_indexed_dir_files(Map.put(task, :files, []))
  end

  defp delete_indexed_dir_cleanup_dirs(%{cleanup_dirs: dirs} = task, counters)
       when is_list(dirs) do
    Enum.reduce(dirs, counters, fn dir, counters ->
      case RawFileIO.rmdir(dir, delete_io_opts(:delete_dir, task)) do
        :ok -> Map.update!(counters, :dirs, &(&1 + 1))
        {:error, reason} when reason in [:enoent, :enotdir, :enotempty, :eexist] -> counters
        {:error, _reason} -> counters
      end
    end)
  end

  defp delete_indexed_dir_cleanup_dirs(_task, counters), do: counters

  defp delete_nonempty_indexed_dir_remainder(path, task, counters, reason) do
    log_nonempty_indexed_dir_delete(task, reason)

    case RawFileIO.rm_rf(path, delete_io_opts(:delete_dir, task)) do
      :ok ->
        parent_dirs = prune_empty_dir_parents(task)

        {:ok,
         counters
         |> Map.update!(:dirs, &(&1 + 1))
         |> Map.put(:parent_dirs, parent_dirs)}

      :missing ->
        {:ok, Map.update!(counters, :missing_dirs, &(&1 + 1))}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp empty_indexed_dir_counters do
    %{
      files: 0,
      dirs: 0,
      bytes: 0,
      physical_bytes: 0,
      missing_files: 0,
      missing_dirs: 0
    }
  end

  defp indexed_dir_file_path(%{path: path}) when is_binary(path), do: path
  defp indexed_dir_file_path(path) when is_binary(path), do: path

  defp indexed_dir_file_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp indexed_dir_file_bytes(_file), do: 0

  defp log_nonempty_indexed_dir_delete(
         %{path: path, volume: %Config.Storage.Volume{} = volume, camera_name: camera_name} = task,
         reason
       )
       when is_binary(camera_name) do
    hour_key = Map.get(task, :hour_key)

    Logger.warning(
      "retention indexed hour dir not empty after indexed file deletes; removing unindexed remainder camera=#{camera_name} volume=#{inspect(volume.id)} hour=#{inspect(hour_key)} path=#{path} reason=#{inspect(reason)}"
    )
  end

  defp log_nonempty_indexed_dir_delete(%{path: path} = task, reason) do
    Logger.warning(
      "retention indexed hour dir not empty after indexed file deletes; removing unindexed remainder camera=#{inspect(Map.get(task, :camera_name))} volume=#{inspect(Map.get(task, :volume_id))} hour=#{inspect(Map.get(task, :hour_key))} path=#{path} reason=#{inspect(reason)}"
    )
  end

  defp task_io_volume_key([task | _tasks]), do: task_io_volume_key(task)
  defp task_io_volume_key(%{io_volume_key: volume_key}), do: volume_key
  defp task_io_volume_key(%{path: path}) when is_binary(path), do: {:path, expanded_path(path)}
  defp task_io_volume_key(_task), do: :unknown

  defp delete_io_opts(lane, task) do
    # Physical deletes already hold a DiskIoScheduler permit in delete_task/1 or
    # delete_file_tasks_batch/1. Passing the same lane+volume into RawFileIO
    # keeps the final unlink/rm_rf operation on the shared low-level contract;
    # DiskIoScheduler's reentrant guard prevents a nested self-wait when the
    # volume limit is one.
    [
      io_lane: delete_lane(lane, task),
      io_volume: task_io_volume_key(task),
      source: delete_io_source(lane, task)
    ]
  end

  defp delete_io_source(:delete_file, tasks) when is_list(tasks), do: :delete_queue_file_batch
  defp delete_io_source(:delete_dir, tasks) when is_list(tasks), do: :delete_queue_dir_batch
  defp delete_io_source(:delete_file, %{type: :indexed_dir}), do: :delete_queue_indexed_dir_file
  defp delete_io_source(:delete_file, _task), do: :delete_queue_file
  defp delete_io_source(:delete_dir, %{type: :empty_dir}), do: :delete_queue_empty_dir
  defp delete_io_source(:delete_dir, %{type: :indexed_dir}), do: :delete_queue_indexed_dir
  defp delete_io_source(:delete_dir, _task), do: :delete_queue_dir
  defp delete_io_source(lane, _task), do: lane

  defp delete_lane(:delete_file, task_or_tasks) do
    if live_buffer_delete_task?(task_or_tasks), do: :live_buffer_delete_file, else: :delete_file
  end

  defp delete_lane(:delete_dir, task_or_tasks) do
    if live_buffer_delete_task?(task_or_tasks), do: :live_buffer_delete_dir, else: :delete_dir
  end

  defp delete_lane(lane, _task_or_tasks), do: lane

  defp live_buffer_delete_task?(tasks) when is_list(tasks) and tasks != [] do
    Enum.all?(tasks, &live_buffer_delete_task?/1)
  end

  defp live_buffer_delete_task?(%{source: source}), do: live_buffer_source?(source)
  defp live_buffer_delete_task?(_task_or_tasks), do: false

  defp successful_dir_delete_counters(bytes, opts) do
    physical_bytes = Keyword.get(opts, :physical_bytes, bytes)
    files = Keyword.get(opts, :files, 0)

    %{
      files: files,
      dirs: 1,
      bytes: bytes,
      physical_bytes: physical_bytes,
      missing_files: 0,
      missing_dirs: 0
    }
  end

  defp dir_files_estimate(%{files_estimate: files}) when is_integer(files) and files > 0,
    do: files

  defp dir_files_estimate(_task), do: 0

  defp dir_physical_bytes(%{physical_bytes_estimate?: true}, bytes)
       when is_integer(bytes) and bytes > 0,
       do: bytes

  defp dir_physical_bytes(_task, _bytes), do: 0

  defp maybe_prune_empty_hour_parent_dirs(counters, %{type: :dir} = task) do
    pruned = prune_empty_hour_parent_dirs(task)

    if pruned > 0 do
      Map.put(counters, :parent_dirs, pruned)
    else
      counters
    end
  end

  defp maybe_prune_empty_hour_parent_dirs(counters, _task), do: counters

  defp prune_empty_dir_parents(%{path: path, stop_path: stop_path} = task)
       when is_binary(path) and is_binary(stop_path) do
    parent_cleanup_paths(Path.dirname(expanded_path(path)), expanded_path(stop_path))
    |> prune_empty_parent_paths(task)
  end

  defp prune_empty_dir_parents(_task), do: 0

  defp prune_empty_parent_paths(paths, task) do
    opts = delete_io_opts(:delete_dir, task)

    Enum.reduce_while(paths, 0, fn parent_path, count ->
      case RawFileIO.rmdir(parent_path, opts) do
        :ok -> {:cont, count + 1}
        {:error, reason} when reason in [:enoent, :enotdir] -> {:cont, count}
        {:error, _reason} -> {:halt, count}
      end
    end)
  end

  defp prune_empty_hour_parent_dirs(%{path: path, hour_key: hour_key} = task)
       when is_binary(path) and is_binary(hour_key) do
    with true <- hour_dir_delete_task?(task),
         {:ok, cleanup_paths} <- hour_parent_cleanup_paths(path, hour_key) do
      prune_empty_parent_paths(cleanup_paths, task)
    else
      _other -> 0
    end
  end

  defp prune_empty_hour_parent_dirs(_task), do: 0

  defp hour_dir_delete_task?(%{metric: metric}) when metric in [:hour_dir, "hour_dir"], do: true
  defp hour_dir_delete_task?(_task), do: false

  defp hour_parent_cleanup_paths(path, hour_key) do
    hour_parts = String.split(hour_key, "/", trim: true)
    expanded = expanded_path(path)
    parts = Path.split(expanded)

    cond do
      not valid_hour_key_parts?(hour_parts) ->
        :ignore

      Enum.take(parts, -4) != hour_parts ->
        :ignore

      length(parts) <= 4 ->
        :ignore

      true ->
        camera_root =
          parts
          |> Enum.drop(-4)
          |> Path.join()

        {:ok, parent_cleanup_paths(Path.dirname(expanded), camera_root)}
    end
  end

  defp parent_cleanup_paths(path, stop_dir) do
    expanded_stop = expanded_path(stop_dir)

    path
    |> Stream.iterate(&Path.dirname/1)
    |> Enum.take_while(fn parent_path ->
      expanded = expanded_path(parent_path)
      expanded != expanded_stop and String.starts_with?(expanded, expanded_stop <> "/")
    end)
  end

  defp delete_batch_metrics({:batch, results}) when is_list(results) do
    Enum.reduce(results, %{bytes: 0, files: 0, dirs: 0, ops: 0}, fn
      {_task, {:ok, counters}}, acc -> merge_delete_counters(acc, counters)
      _result, acc -> acc
    end)
  end

  defp delete_batch_metrics({:file_batch, counters}) when is_map(counters) do
    merge_delete_counters(%{bytes: 0, files: 0, dirs: 0, ops: 0}, counters)
  end

  defp delete_batch_metrics(_result), do: %{}

  defp delete_task_metrics({:ok, counters}) when is_map(counters) do
    merge_delete_counters(%{bytes: 0, files: 0, dirs: 0, ops: 0}, counters)
  end

  defp delete_task_metrics(_result), do: %{}

  defp merge_delete_counters(acc, counters) when is_map(counters) do
    files = int_counter(counters, :files)
    dirs = int_counter(counters, :dirs)

    %{
      bytes: acc.bytes + int_counter(counters, :bytes),
      files: acc.files + files,
      dirs: acc.dirs + dirs,
      ops: acc.ops + files + dirs
    }
  end

  defp int_counter(counters, key) do
    case Map.get(counters, key, 0) do
      value when is_integer(value) and value > 0 -> value
      _other -> 0
    end
  end

  defp unsafe_rm_rf_path?("/"), do: true
  defp unsafe_rm_rf_path?(path) when path in ["", ".", ".."], do: true
  defp unsafe_rm_rf_path?(_path), do: false

  defp expanded_path(path) when is_binary(path) do
    # DeleteQueue receives normal archive paths already rooted under /dvr/...
    # Avoid Path.expand/1 for that hot path: it spends most of its reductions in
    # Path.expand_dot/2. Dirty/relative paths still go through the standard
    # normalizer before they can be used as queue keys or rm targets.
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

  defp apply_successful_delete(state, task, counters, opts) do
    trace_delete_queue_deleted(task, counters, opts)

    state
    |> maybe_drop_child_file_tasks_after_dir_delete(task, counters)
    |> apply_delete_counters(task, counters)
    |> put_completed_key(task)
  end

  defp apply_successful_file_batch_delete(state, counters) do
    # Successful file batches do not need per-path feedback: file tasks are not
    # completed-cached and never enqueue index tombstones. Keep DeleteQueue's
    # GenServer work proportional to the number of batches, not segments.
    apply_delete_counters(state, %{type: :file, bytes: Map.get(counters, :bytes, 0)}, counters)
  end

  defp maybe_drop_child_file_tasks_after_dir_delete(
         state,
         %{type: type, path: path},
         counters
       )
       when type in [:dir, :indexed_dir] do
    if Map.get(counters, :dirs, 0) > 0 or Map.get(counters, :missing_dirs, 0) > 0 do
      drop_child_file_tasks(state, path, expanded?: true)
    else
      state
    end
  end

  defp maybe_drop_child_file_tasks_after_dir_delete(state, _task, _counters), do: state

  defp valid_hour_key_parts?([year, month, day, hour]) do
    fixed_digits?(year, 4) and fixed_digits?(month, 2) and fixed_digits?(day, 2) and
      fixed_digits?(hour, 2)
  end

  defp valid_hour_key_parts?(_parts), do: false

  defp fixed_digits?(value, count) when is_binary(value) do
    String.length(value) == count and String.match?(value, ~r/^\d+$/)
  end

  defp fixed_digits?(_value, _count), do: false

  defp task_volume_id(%{volume_id: volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{volumeId: volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{"volume_id" => volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(%{"volumeId" => volume_id}) when is_binary(volume_id), do: volume_id
  defp task_volume_id(_task), do: nil

  defp task_camera_name(%{camera: camera}) when is_binary(camera), do: camera
  defp task_camera_name(%{camera_name: camera}) when is_binary(camera), do: camera
  defp task_camera_name(%{cameraName: camera}) when is_binary(camera), do: camera
  defp task_camera_name(%{"camera" => camera}) when is_binary(camera), do: camera
  defp task_camera_name(%{"camera_name" => camera}) when is_binary(camera), do: camera
  defp task_camera_name(%{"cameraName" => camera}) when is_binary(camera), do: camera
  defp task_camera_name(_task), do: nil

  defp task_hour_key(%{hour_key: hour_key}) when is_binary(hour_key), do: hour_key
  defp task_hour_key(%{hourKey: hour_key}) when is_binary(hour_key), do: hour_key
  defp task_hour_key(%{"hour_key" => hour_key}) when is_binary(hour_key), do: hour_key
  defp task_hour_key(%{"hourKey" => hour_key}) when is_binary(hour_key), do: hour_key
  defp task_hour_key(_task), do: nil

  defp task_path(%{path: path}) when is_binary(path), do: path
  defp task_path(%{"path" => path}) when is_binary(path), do: path
  defp task_path(_task), do: nil

  defp pidx_actual_delete_task?(%{pidx_actual: true}), do: true
  defp pidx_actual_delete_task?(%{pidxActual: true}), do: true
  defp pidx_actual_delete_task?(%{source: :pidx_actual_retention_plan}), do: true
  defp pidx_actual_delete_task?(%{source: "pidx_actual_retention_plan"}), do: true
  defp pidx_actual_delete_task?(%{"pidx_actual" => true}), do: true
  defp pidx_actual_delete_task?(%{"pidxActual" => true}), do: true
  defp pidx_actual_delete_task?(%{"source" => "pidx_actual_retention_plan"}), do: true
  defp pidx_actual_delete_task?(_task), do: false

  defp pidx_actual_delete_task_id(%{pidx_delete_task_id: id}, _path)
       when is_binary(id) and id != "",
       do: id

  defp pidx_actual_delete_task_id(%{pidxDeleteTaskId: id}, _path)
       when is_binary(id) and id != "",
       do: id

  defp pidx_actual_delete_task_id(%{"pidx_delete_task_id" => id}, _path)
       when is_binary(id) and id != "",
       do: id

  defp pidx_actual_delete_task_id(%{"pidxDeleteTaskId" => id}, _path)
       when is_binary(id) and id != "",
       do: id

  defp pidx_actual_delete_task_id(_task, path), do: path

  defp task_preview_format(%{preview_format: format}) when is_binary(format), do: format
  defp task_preview_format(%{previewFormat: format}) when is_binary(format), do: format
  defp task_preview_format(%{"preview_format" => format}) when is_binary(format), do: format
  defp task_preview_format(%{"previewFormat" => format}) when is_binary(format), do: format
  defp task_preview_format(_task), do: ""

  defp task_writer_id(%{writer_id: writer_id}) when is_binary(writer_id), do: writer_id
  defp task_writer_id(%{writerId: writer_id}) when is_binary(writer_id), do: writer_id
  defp task_writer_id(%{"writer_id" => writer_id}) when is_binary(writer_id), do: writer_id
  defp task_writer_id(%{"writerId" => writer_id}) when is_binary(writer_id), do: writer_id
  defp task_writer_id(_task), do: ""

  defp task_volume_root(%{volume_root: volume_root}, _state) when is_binary(volume_root),
    do: volume_root

  defp task_volume_root(%{volumeRoot: volume_root}, _state) when is_binary(volume_root),
    do: volume_root

  defp task_volume_root(%{"volume_root" => volume_root}, _state) when is_binary(volume_root),
    do: volume_root

  defp task_volume_root(%{"volumeRoot" => volume_root}, _state) when is_binary(volume_root),
    do: volume_root

  defp task_volume_root(task, %{volume_roots: volume_roots}) do
    volume_id = task_volume_id(task)

    Enum.find_value(volume_roots, fn
      {^volume_id, root} when is_binary(root) -> root
      _other -> nil
    end)
  end

  defp task_volume_root(_task, _state), do: nil

  defp apply_delete_counters(state, task, counters) do
    files = Map.get(counters, :files, 0)
    dirs = Map.get(counters, :dirs, 0)
    bytes = Map.get(counters, :bytes, 0)
    physical_bytes = Map.get(counters, :physical_bytes, bytes)
    missing_files = Map.get(counters, :missing_files, 0)
    missing_dirs = Map.get(counters, :missing_dirs, 0)
    unknown_size_dirs = if unknown_size_dir_delete?(task, dirs), do: dirs, else: 0
    deleted_hours = if hour_dir_delete?(task, dirs, state), do: dirs, else: 0

    if files > 0 or dirs > 0 do
      # Physical delete bytes are recorded at result-application time, not in
      # worker helpers. Flush and background drains share this path; centralizing
      # here avoids double-counting batched `rm -f` / `rm -rf` worker results.
      DiskFlowMetrics.record_deleted_bytes(physical_bytes)
    end

    %{
      state
      | deleted_files: state.deleted_files + files,
        deleted_dirs: state.deleted_dirs + dirs,
        deleted_bytes_unknown_dirs: state.deleted_bytes_unknown_dirs + unknown_size_dirs,
        deleted_hours: state.deleted_hours + deleted_hours,
        deleted_bytes: state.deleted_bytes + bytes,
        missing_files: state.missing_files + missing_files,
        missing_dirs: state.missing_dirs + missing_dirs
    }
  end

  defp unknown_size_dir_delete?(%{type: type, bytes: bytes}, dirs)
       when type in [:dir, :indexed_dir] and dirs > 0 do
    not (is_integer(bytes) and bytes > 0)
  end

  defp unknown_size_dir_delete?(_task, _dirs), do: false

  defp hour_dir_delete?(%{type: type, metric: metric}, dirs, _state)
       when type in [:dir, :indexed_dir] and dirs > 0 and metric in [:hour_dir, "hour_dir"],
       do: true

  defp hour_dir_delete?(%{type: type} = task, dirs, _state)
       when type in [:dir, :indexed_dir] and dirs > 0 do
    match?(
      {:ok_hour, _volume_id, _camera, _hour_key, _delete_task_id},
      actual_index_delete_task(task)
    )
  end

  defp hour_dir_delete?(_task, _dirs, _state), do: false

  defp put_completed_key(state, %{type: :file}) do
    # Exact file repeats are cheap with batched `rm -f`, while caching every
    # segment path for an hour makes the DeleteQueue GenServer state grow into
    # hundreds of thousands of keys on dense DVR nodes. Keep completed cache for
    # directories: a completed hour-dir also suppresses child file tasks and is
    # the important stale-index feedback path.
    state
  end

  defp put_completed_key(state, %{type: type} = task) when type in [:dir, :indexed_dir] do
    if indexed_retention_delete_task?(task) do
      # Indexed retention is guarded by HIDX/PIDX Actual statuses
      # (queued/active/deleted). Keeping a duplicate hour-dir tombstone here just
      # grows DeleteQueue state and repeats pruning work.
      state
    else
      put_generic_completed_dir_key(state, task)
    end
  end

  defp put_completed_key(state, _task), do: state

  defp put_generic_completed_dir_key(state, %{path: path}) when is_binary(path) do
    ttl_ms = state.completed_cache_ttl_ms
    max_size = state.completed_cache_max

    if ttl_ms <= 0 or max_size <= 0 do
      state
    else
      # Generic path deletes do not have HIDX/PIDX Actual statuses. Keep a
      # bounded completed cache so stale callers do not keep touching the
      # filesystem for paths we already removed or observed missing.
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

  defp put_generic_completed_dir_key(state, _task), do: state

  defp completed_key?(state, key), do: Map.has_key?(state.completed_keys, key)

  defp prune_completed_cache(state, now_ms \\ System.monotonic_time(:millisecond)) do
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

      {{:value, entry}, completed_order} ->
        %{state | completed_order: :queue.in_r(entry, completed_order)}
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

  defp file_bytes(_path, bytes) when is_integer(bytes) and bytes > 0, do: bytes

  defp file_bytes(_path, _bytes) do
    # Retention already passes known archive segment sizes from indexes. For
    # best-effort side files such as adjacent previews, doing stat before rm
    # doubles metadata I/O on the same disks ingest is writing to. Prefer a
    # slightly conservative deleted-byte metric over reintroducing that hot
    # metadata path.
    0
  end

  defp normalize_task(%{type: type, path: path} = task)
       when type in [:file, :dir, :empty_dir, :indexed_dir] do
    task
    |> Map.put(:path, path)
    |> Map.put_new(:bytes, :unknown)
    |> normalize_stop_path()
  end

  defp valid_task?(%{type: type, path: path})
       when type in [:file, :dir, :empty_dir, :indexed_dir] and is_binary(path),
       do: true

  defp valid_task?(_task), do: false

  defp trace_delete_queue_enqueued(type, task, key, opts) do
    if delete_queue_trace_enabled?(opts) do
      TraceRegistry.capture_or_event(
        delete_trace_kind(type),
        delete_trace_object(task),
        :delete_queue_enqueued,
        %{
          taskType: type,
          key: inspect(key),
          metric: Map.get(task, :metric),
          bytes: Map.get(task, :bytes),
          hourKey: Map.get(task, :hour_key),
          source: Map.get(task, :source)
        }
      )
    end
  end

  defp delete_queue_trace_enabled?(opts) do
    case Keyword.fetch(opts, :trace_enabled?) do
      {:ok, value} -> value == true
      :error -> TraceRegistry.enabled?()
    end
  end

  defp trace_delete_queue_deleted(task, counters, opts) do
    if delete_queue_trace_enabled?(opts) do
      TraceRegistry.event_for_path(Map.get(task, :path), :delete_queue_deleted, %{
        taskType: Map.get(task, :type),
        metric: Map.get(task, :metric),
        bytes: Map.get(task, :bytes),
        counters: counters
      })
    end
  end

  defp trace_delete_queue_failed(task, reason) do
    if TraceRegistry.enabled?() do
      TraceRegistry.event_for_path(Map.get(task, :path), :delete_queue_failed, %{
        taskType: Map.get(task, :type),
        metric: Map.get(task, :metric),
        reason: inspect(reason)
      })
    end
  end

  defp delete_trace_kind(:file), do: :delete_file
  defp delete_trace_kind(:dir), do: :delete_dir
  defp delete_trace_kind(:empty_dir), do: :delete_dir
  defp delete_trace_kind(:indexed_dir), do: :delete_dir
  defp delete_trace_kind(_type), do: :delete_file

  defp delete_trace_object(task) when is_map(task) do
    %{
      path: Map.get(task, :path),
      type: Map.get(task, :type),
      metric: Map.get(task, :metric),
      bytes: Map.get(task, :bytes),
      hourKey: Map.get(task, :hour_key),
      source: Map.get(task, :source)
    }
  end

  defp dir_task?(%{type: type}) when type in [:dir, :empty_dir, :indexed_dir], do: true
  defp dir_task?(_task), do: false

  defp maybe_put_stop_path(task, stop_path) when is_binary(stop_path),
    do: Map.put(task, :stop_path, stop_path)

  defp maybe_put_stop_path(task, _stop_path), do: task

  defp normalize_stop_path(%{stop_path: stop_path} = task) when is_binary(stop_path),
    do: Map.put(task, :stop_path, expanded_path(stop_path))

  defp normalize_stop_path(task), do: task

  defp schedule_drain(state) do
    if state.enabled do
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
    else
      cancel_timer(state)
    end
  end

  defp drain_schedule(state) do
    # Once retention has already found a large physical-delete backlog, holding
    # those task maps for a full minute just grows BEAM memory and delays free
    # space. Use a shorter interval only while the backlog is above the high
    # watermark; the per-drain operation/time caps still bound metadata I/O.
    cond do
      map_size(state.tasks) >= state.fast_drain_pending ->
        {fast_drain_interval_ms(state), :fast}

      dir_only_pending_tasks?(state) ->
        {fast_drain_interval_ms(state), :fast}

      true ->
        {state.drain_interval_ms, :normal}
    end
  end

  defp fast_drain_interval_ms(state) do
    min(state.fast_drain_interval_ms, state.drain_interval_ms)
  end

  defp dir_only_pending_tasks?(state) do
    pending_dir_count(state) > 0 and not pending_file_tasks?(state)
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
    |> Enum.map(&{&1.id, expanded_path(&1.root)})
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

  defp option_bool(opts, key, env_key, default) do
    opts
    |> Keyword.get(key, configured_bool(env_key, default))
    |> normalize_bool(default)
  end

  defp configured_int(env_key, default) do
    case env_int(env_name(env_key)) do
      value when is_integer(value) -> value
      nil -> Application.get_env(:sesame_dvr, env_key, default)
    end
  end

  defp configured_bool(env_key, default) do
    case System.get_env(env_name(env_key)) do
      nil -> Application.get_env(:sesame_dvr, env_key, default)
      value -> normalize_bool(value, default)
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

  defp normalize_bool(value, _default) when is_boolean(value), do: value

  defp normalize_bool(value, _default) when is_binary(value),
    do: value in ["1", "true", "TRUE", "yes", "YES"]

  defp normalize_bool(_value, default), do: default
end
