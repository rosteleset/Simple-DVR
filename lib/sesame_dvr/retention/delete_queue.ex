defmodule SesameDvr.Retention.DeleteQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics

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
  @default_fast_drain_pending 5_000
  @default_fast_drain_interval_ms 3_000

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

  def flush(timeout \\ 60_000) do
    case pid() do
      nil -> :ok
      pid -> GenServer.call(pid, :flush, timeout)
    end
  end

  def stats(timeout \\ 5_000) do
    case pid() do
      nil -> %{running: false, pending: 0}
      pid -> GenServer.call(pid, :stats, timeout)
    end
  catch
    :exit, _reason -> %{running: false, pending: 0, error: :timeout}
  end

  @impl true
  def init(opts) do
    {max_workers, max_workers_source} = max_workers_option(opts)

    {:ok,
     %{
       tasks: %{},
       order: :queue.new(),
       queued_keys: MapSet.new(),
       timer_ref: nil,
       timer_mode: nil,
       drain_budget: nil,
       inflight: %{},
       worker_monitors: %{},
       flush_waiters: [],
       delete_fun: Keyword.get(opts, :delete_fun, &delete_task/1),
       volume_roots: storage_volume_roots(),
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
       failures: 0
     }}
  end

  @impl true
  def handle_cast({:enqueue, task}, state) do
    {:noreply, state |> enqueue_task(task) |> schedule_drain()}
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
    queued = map_size(state.tasks)
    active = map_size(state.inflight)

    {:reply,
     %{
       running: true,
       pending: queued + active,
       drainIntervalMs: state.drain_interval_ms,
       fastDrainPending: state.fast_drain_pending,
       fastDrainIntervalMs: state.fast_drain_interval_ms,
       maxOpsPerDrain: state.max_ops_per_drain,
       maxDirsPerDrain: state.max_dirs_per_drain,
       maxDrainMs: state.max_drain_ms,
       maxWorkers: state.max_workers,
       maxWorkersSource: Atom.to_string(state.max_workers_source),
       activeDeletes: active,
       queuedDeletes: queued,
       deletedFiles: state.deleted_files,
       deletedDirs: state.deleted_dirs,
       deletedBytes: state.deleted_bytes,
       failures: state.failures
     }, state}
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

        {{task, monitor_ref}, state} ->
          Process.demonitor(monitor_ref, [:flush])

          {state, action} = apply_worker_result(state, task, result)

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

        {{task, _monitor_ref}, state} ->
          Logger.warning(
            "retention delete queue worker crashed path=#{task.path} reason=#{inspect(reason)}"
          )

          state
          |> Map.update!(:failures, &(&1 + 1))
          |> enqueue_failed_task(task)
          |> maybe_reply_flush_waiters()
          |> after_worker_action(:retry_later)
      end

    {:noreply, state}
  end

  defp enqueue_task(state, %{type: type, path: path} = task) when type in [:file, :dir] do
    key = {type, Path.expand(path)}
    task = Map.put(task, :path, elem(key, 1))

    tasks = Map.update(state.tasks, key, task, &merge_task(&1, task))

    if MapSet.member?(state.queued_keys, key) do
      %{state | tasks: tasks}
    else
      %{
        state
        | tasks: tasks,
          queued_keys: MapSet.put(state.queued_keys, key),
          order: :queue.in(key, state.order)
      }
    end
  end

  defp merge_task(existing, task) do
    Map.merge(existing, task, fn
      :bytes, left, right -> merge_bytes(left, right)
      _key, _left, right -> right
    end)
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
          case start_delete_worker(task, state.delete_fun) do
            {:ok, ref, _pid, monitor_ref} ->
              state =
                %{
                  state
                  | drain_budget: consume_budget(task, state.drain_budget),
                    inflight: Map.put(state.inflight, ref, {task, monitor_ref}),
                    worker_monitors: Map.put(state.worker_monitors, monitor_ref, ref)
                }

              dispatch_next(state, available - 1)

            {:error, reason} ->
              Logger.warning(
                "retention delete queue failed to start worker path=#{task.path} reason=#{inspect(reason)}"
              )

              state
              |> Map.update!(:failures, &(&1 + 1))
              |> enqueue_task(task)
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

  defp start_delete_worker(task, delete_fun) do
    parent = self()
    ref = make_ref()

    {pid, monitor_ref} =
      spawn_monitor(fn ->
        result =
          try do
            delete_fun.(task)
          catch
            kind, reason -> {:error, {kind, reason}}
          end

        send(parent, {:delete_done, ref, result})
      end)

    {:ok, ref, pid, monitor_ref}
  rescue
    exception -> {:error, exception}
  end

  defp pop_inflight(state, ref, opts \\ []) do
    case Map.pop(state.inflight, ref) do
      {nil, inflight} ->
        {nil, %{state | inflight: inflight}}

      {{_task, monitor_ref} = value, inflight} ->
        worker_monitors =
          if Keyword.get(opts, :demonitor?, true) do
            Map.delete(state.worker_monitors, monitor_ref)
          else
            state.worker_monitors
          end

        {value, %{state | inflight: inflight, worker_monitors: worker_monitors}}
    end
  end

  defp apply_worker_result(state, _task, {:ok, counters}) do
    {apply_delete_counters(state, counters), :dispatch}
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

  defp enqueue_failed_task(state, task), do: enqueue_task(state, task)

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
                state = apply_delete_counters(state, counters)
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

  defp pop_task(%{order: order} = state) do
    case :queue.out(order) do
      {{:value, key}, order} ->
        state = %{state | order: order, queued_keys: MapSet.delete(state.queued_keys, key)}

        case Map.pop(state.tasks, key) do
          {nil, tasks} ->
            pop_task(%{state | tasks: tasks})

          {task, tasks} ->
            {task, %{state | tasks: tasks}}
        end

      {:empty, _order} ->
        {:empty, %{state | order: :queue.new(), queued_keys: MapSet.new()}}
    end
  end

  defp pop_dispatchable_task(state, busy_volume_keys) do
    pop_dispatchable_task(state, busy_volume_keys, :queue.len(state.order))
  end

  defp pop_dispatchable_task(state, _busy_volume_keys, remaining) when remaining <= 0,
    do: {:blocked, state}

  defp pop_dispatchable_task(state, busy_volume_keys, remaining) do
    case pop_task(state) do
      {:empty, state} ->
        {:empty, state}

      {task, state} ->
        if MapSet.member?(busy_volume_keys, volume_key(task, state)) do
          state
          |> enqueue_task(task)
          |> pop_dispatchable_task(busy_volume_keys, remaining - 1)
        else
          {task, state}
        end
    end
  end

  defp put_front_task(state, %{type: type, path: path} = task) when type in [:file, :dir] do
    key = {type, Path.expand(path)}
    task = Map.put(task, :path, elem(key, 1))

    if MapSet.member?(state.queued_keys, key) do
      %{state | tasks: Map.update(state.tasks, key, task, &merge_task(&1, task))}
    else
      %{
        state
        | tasks: Map.put(state.tasks, key, task),
          queued_keys: MapSet.put(state.queued_keys, key),
          order: :queue.in_r(key, state.order)
      }
    end
  end

  defp pending_dir_count(state) do
    Enum.count(state.tasks, fn
      {{:dir, _path}, _task} -> true
      _other -> false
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
      MapSet.put(acc, volume_key(task, state))
    end)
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

  defp refresh_storage_volume_limits(%{max_workers_source: :storage_volumes} = state) do
    {workers, volume_roots} = storage_volume_worker_defaults()
    %{state | max_workers: workers, volume_roots: volume_roots}
  end

  defp refresh_storage_volume_limits(state) do
    %{state | volume_roots: storage_volume_roots()}
  end

  defp delete_task(%{type: :file, path: path, bytes: bytes}) do
    bytes = file_bytes(path, bytes)

    case File.rm(path) do
      :ok ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        {:ok, %{files: 1, dirs: 0, bytes: bytes}}

      {:error, :enoent} ->
        {:ok, %{files: 0, dirs: 0, bytes: 0}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp delete_task(%{type: :dir, path: path, bytes: bytes}) do
    bytes = if is_integer(bytes) and bytes > 0, do: bytes, else: 0

    case File.rm_rf(path) do
      {:ok, []} ->
        {:ok, %{files: 0, dirs: 0, bytes: 0}}

      {:ok, _deleted} ->
        DiskFlowMetrics.record_deleted_bytes(bytes)
        {:ok, %{files: 0, dirs: 1, bytes: bytes}}

      {:error, reason, _path} ->
        {:error, reason}
    end
  end

  defp apply_delete_counters(state, %{files: files, dirs: dirs, bytes: bytes}) do
    %{
      state
      | deleted_files: state.deleted_files + files,
        deleted_dirs: state.deleted_dirs + dirs,
        deleted_bytes: state.deleted_bytes + bytes
    }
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
        {normalize_int(Keyword.get(opts, :max_workers), @default_max_workers, 1), :opts}

      is_integer(env_int(env_name(:retention_delete_queue_max_workers))) ->
        {normalize_int(
           env_int(env_name(:retention_delete_queue_max_workers)),
           @default_max_workers,
           1
         ), :env}

      not is_nil(Application.get_env(:sesame_dvr, :retention_delete_queue_max_workers)) ->
        {normalize_int(
           Application.get_env(:sesame_dvr, :retention_delete_queue_max_workers),
           @default_max_workers,
           1
         ), :app_env}

      true ->
        {workers, _volume_roots} = storage_volume_worker_defaults()
        {workers, :storage_volumes}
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
