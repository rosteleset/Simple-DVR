defmodule SesameDvr.DiskIoScheduler do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest

  @enabled_env "SESAME_DVR_DISK_IO_SCHEDULER_ENABLED"
  @max_active_env "SESAME_DVR_DISK_IO_MAX_ACTIVE"
  @max_active_per_volume_env "SESAME_DVR_DISK_IO_MAX_ACTIVE_PER_VOLUME"
  @rate_window_env "SESAME_DVR_DISK_IO_RATE_WINDOW_MS"
  @stats_table __MODULE__.Stats
  @default_acquire_timeout :infinity
  @default_rate_window_ms 60_000
  @default_rate_bucket_ms 1_000
  @default_sample_trim_interval_ms 1_000
  @default_stats_cache_interval_ms 1_000

  @native_gateway_index_lanes [
    :archive_index_hour,
    :catalog_camera_index,
    :catalog_volume_index,
    :volume_index_materializer,
    :retention_index
  ]

  @native_gateway_delete_lanes %{
    delete_file: :delete_file,
    delete_dir: :delete_dir,
    live_buffer_delete_file: :delete_file,
    live_buffer_delete_dir: :delete_dir
  }

  @native_gateway_background_lanes [
    :onvif_event_log,
    :timelapse,
    :preview
  ]

  @unthrottled_pressure %{
    archive_pressure_max_active: :infinity,
    archive_pressure_max_per_volume: :infinity
  }

  @lane_defaults [
    archive_write:
      Map.merge(@unthrottled_pressure, %{
        priority: 0,
        max_active: :infinity,
        max_per_volume: :infinity
      }),
    # Index lanes are pressure-SENSITIVE: when recorded segment-write pressure is high,
    # their concurrency halves so index maintenance sheds instead of competing with
    # ingest for the same spindles. (They were pressure-exempt before, which made the
    # archive_pressure knob unable to protect commits from index traffic.)
    archive_index_hour: %{
      priority: 10,
      max_active: 64,
      max_per_volume: 1,
      archive_pressure_max_active: 32,
      archive_pressure_max_per_volume: 1
    },
    catalog_camera_index: %{
      priority: 30,
      max_active: 8,
      max_per_volume: 1,
      archive_pressure_max_active: 4,
      archive_pressure_max_per_volume: 1
    },
    catalog_volume_index: %{
      priority: 35,
      max_active: 4,
      max_per_volume: 1,
      archive_pressure_max_active: 2,
      archive_pressure_max_per_volume: 1
    },
    volume_index_materializer: %{
      priority: 36,
      max_active: 4,
      max_per_volume: 1,
      archive_pressure_max_active: 2,
      archive_pressure_max_per_volume: 1
    },
    retention_index: %{
      priority: 40,
      max_active: 8,
      max_per_volume: 1,
      archive_pressure_max_active: 4,
      archive_pressure_max_per_volume: 1
    },
    delete_file: %{
      priority: 50,
      max_active: 256,
      max_per_volume: 128,
      archive_pressure_max_active: 128,
      archive_pressure_max_per_volume: 16
    },
    delete_dir: %{
      priority: 60,
      max_active: 4,
      max_per_volume: 1,
      archive_pressure_max_active: 2,
      archive_pressure_max_per_volume: 1
    },
    live_buffer_delete_file: %{
      priority: 52,
      max_active: 128,
      max_per_volume: 64,
      archive_pressure_max_active: 64,
      archive_pressure_max_per_volume: 8
    },
    live_buffer_delete_dir: %{
      priority: 62,
      max_active: 2,
      max_per_volume: 1,
      archive_pressure_max_active: 1,
      archive_pressure_max_per_volume: 1
    },
    timelapse:
      Map.merge(@unthrottled_pressure, %{priority: 70, max_active: 2, max_per_volume: 1}),
    onvif_event_log:
      Map.merge(@unthrottled_pressure, %{priority: 75, max_active: 2, max_per_volume: 1}),
    preview: Map.merge(@unthrottled_pressure, %{priority: 80, max_active: 2, max_per_volume: 1})
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def run(lane, volume, fun, opts \\ []) when is_function(fun, 0) do
    scheduler = Keyword.get(opts, :scheduler, __MODULE__)

    case Process.whereis(scheduler) do
      pid when is_pid(pid) ->
        do_run(scheduler, lane, volume, fun, opts)

      nil ->
        # The scheduler is an operational governor, not a durability primitive.
        # Tests and single-purpose tools often start index/delete modules without
        # the full application tree; fail-open keeps those paths correct while
        # production supervision still gets shared IO backpressure.
        fun.()
    end
  end

  def stats(_timeout \\ 5_000) do
    case Process.whereis(__MODULE__) do
      nil ->
        stopped_stats()

      pid when is_pid(pid) ->
        cached_stats(__MODULE__, pid) || cache_miss_stats()
    end
  end

  def stats_for(name, timeout \\ 5_000) when is_atom(name) do
    case Process.whereis(name) do
      nil -> stopped_stats()
      _pid -> GenServer.call(name, :stats, timeout)
    end
  catch
    :exit, _reason ->
      stopped_stats()
  end

  defp stopped_stats do
    %{running: false, enabled: false, queued: 0, active: 0, lanes: [], volumes: []}
  end

  defp cache_miss_stats do
    %{
      running: true,
      enabled: nil,
      queued: nil,
      active: nil,
      lanes: [],
      volumes: [],
      status: "cache_miss"
    }
  end

  defp cached_stats(name, pid) do
    with table when table != :undefined <- :ets.whereis(@stats_table),
         [{^name, cached_pid, stats}] <- :ets.lookup(table, name),
         true <- cached_pid == pid and is_map(stats) do
      stats
    else
      _miss -> nil
    end
  end

  defp write_cached_stats(state, stats \\ nil)

  defp write_cached_stats(%{name: name} = state, stats) do
    table = ensure_stats_table()
    :ets.insert(table, {name, self(), stats || stats_snapshot(state)})
    state
  rescue
    _error -> state
  catch
    _kind, _reason -> state
  end

  defp ensure_stats_table do
    case :ets.whereis(@stats_table) do
      :undefined ->
        :ets.new(@stats_table, [:named_table, :public, :set, read_concurrency: true])

      table ->
        table
    end
  catch
    :error, :badarg ->
      :ets.whereis(@stats_table)
  end

  defp schedule_stats_cache_refresh(%{stats_cache_interval_ms: interval_ms})
       when is_integer(interval_ms) and interval_ms > 0 do
    Process.send_after(self(), :refresh_stats_cache, interval_ms)
    :ok
  end

  defp schedule_stats_cache_refresh(_state), do: :ok

  def record(lane, volume, metrics, opts \\ []) do
    scheduler = Keyword.get(opts, :scheduler, __MODULE__)

    case Process.whereis(scheduler) do
      pid when is_pid(pid) ->
        GenServer.cast(
          scheduler,
          {:record, normalize_lane(lane), volume_key(volume), normalize_metrics(metrics)}
        )

      nil ->
        :ok
    end
  end

  def update_runtime(updates, timeout \\ 2_000) when is_map(updates) do
    case Process.whereis(__MODULE__) do
      nil -> {:error, :disk_io_scheduler_not_running}
      _pid -> GenServer.call(__MODULE__, {:update_runtime, updates}, timeout)
    end
  catch
    :exit, reason -> {:error, reason}
  end

  @impl true
  def init(opts) do
    now_ms = monotonic_ms()

    rate_window_ms =
      scheduler_int(opts, :rate_window_ms, @rate_window_env, @default_rate_window_ms)

    rate_bucket_ms =
      opts
      |> Keyword.get(:rate_bucket_ms, min(@default_rate_bucket_ms, rate_window_ms))
      |> normalize_positive_int(min(@default_rate_bucket_ms, rate_window_ms))
      |> min(rate_window_ms)

    state = %{
      name: Keyword.get(opts, :name, __MODULE__),
      enabled: enabled?(opts),
      max_active: scheduler_limit(opts, :max_active, @max_active_env),
      max_active_per_volume:
        scheduler_limit(opts, :max_active_per_volume, @max_active_per_volume_env),
      rate_window_ms: rate_window_ms,
      rate_bucket_ms: rate_bucket_ms,
      sample_trim_interval_ms:
        opts
        |> Keyword.get(:sample_trim_interval_ms, @default_sample_trim_interval_ms)
        |> normalize_positive_int(@default_sample_trim_interval_ms),
      stats_cache_interval_ms:
        opts
        |> Keyword.get(:stats_cache_interval_ms, @default_stats_cache_interval_ms)
        |> normalize_positive_int(@default_stats_cache_interval_ms),
      last_sample_trim_ms: now_ms,
      lanes: lane_configs(opts),
      waiters: [],
      active: %{},
      sequence: 0,
      lane_grants: %{},
      lane_stats: %{},
      volume_stats: %{},
      rate_buckets: %{},
      rate_totals: empty_rate_totals(),
      archive_pressure_by_volume: %{}
    }

    state = write_cached_stats(state)
    schedule_stats_cache_refresh(state)

    {:ok, state}
  end

  @impl true
  def handle_call({:acquire, _request}, _from, %{enabled: false} = state) do
    {:reply, :disabled, state}
  end

  def handle_call({:acquire, request}, from, state) do
    state = maybe_trim_rate_buckets(state, monotonic_ms())
    waiter = new_waiter(request, from, state.sequence)

    state = %{state | sequence: state.sequence + 1}

    if grantable?(state, waiter) do
      {reply, state} = grant_waiter(state, waiter)
      {:reply, reply, state}
    else
      {:noreply, %{state | waiters: state.waiters ++ [waiter]}}
    end
  end

  def handle_call(:stats, _from, state) do
    state =
      state
      |> force_trim_rate_buckets(monotonic_ms())

    stats = stats_snapshot(state)
    state = write_cached_stats(state, stats)

    {:reply, stats, state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    state =
      state
      |> apply_runtime_updates(updates)
      |> grant_waiters()
      |> write_cached_stats()

    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:record, lane, volume_key, metrics}, state) do
    state =
      state
      |> record_external(lane, volume_key, metrics)
      |> maybe_trim_rate_buckets(monotonic_ms())

    {:noreply, state}
  end

  def handle_cast({:cancel_waiter, request_ref}, state) do
    state =
      state
      |> remove_waiter(request_ref)
      |> maybe_release_active(request_ref, 0, :cancelled, empty_metrics())
      |> grant_waiters()

    {:noreply, state}
  end

  def handle_cast({:release, request_ref, run_ms, status, metrics}, state) do
    state =
      state
      |> maybe_release_active(request_ref, run_ms, status, metrics)
      |> maybe_trim_rate_buckets(monotonic_ms())
      |> grant_waiters()

    {:noreply, state}
  end

  @impl true
  def handle_info({:DOWN, monitor_ref, :process, _pid, _reason}, state) do
    state =
      state
      |> remove_waiter_by_monitor(monitor_ref)
      |> release_active_by_monitor(monitor_ref)
      |> grant_waiters()

    {:noreply, state}
  end

  def handle_info(:refresh_stats_cache, state) do
    state =
      state
      |> force_trim_rate_buckets(monotonic_ms())
      |> write_cached_stats()

    schedule_stats_cache_refresh(state)

    {:noreply, state}
  end

  defp do_run(scheduler, lane, volume, fun, opts) do
    request_ref = make_ref()
    timeout = Keyword.get(opts, :timeout, @default_acquire_timeout)
    metric_spec = Keyword.get(opts, :metrics, Keyword.get(opts, :metric))
    scheduler_pid = Process.whereis(scheduler)
    lane = normalize_lane(lane)
    volume_key = volume_key(volume)

    if reentrant_permit_held?(scheduler_pid, lane, volume_key) do
      # Low-level RawFileIO hooks can run inside a higher-level index/delete
      # lane. Acquiring the same lane+volume again would self-deadlock whenever
      # max_per_volume is 1, so nested calls execute under the outer BEAM permit.
      # RawFileIO still takes a short NativeIoGateway permit around the syscall
      # itself so native HELD does not include index merge/build work.
      run_reentrant(scheduler_pid, lane, volume_key, fun, metric_spec, opts)
    else
      request = %{
        request_ref: request_ref,
        lane: lane,
        volume_key: volume_key,
        enqueued_ms: monotonic_ms()
      }

      case acquire(scheduler, request, timeout) do
        {:ok, token} ->
          run_with_token(token, fun, metric_spec, opts)

        :disabled ->
          fun.()

        {:error, _reason} ->
          # If the scheduler process is wedged or being restarted, the safe
          # failure mode is to keep durability operations moving. The timeout is
          # therefore an escape hatch, not a silent drop of index/delete work.
          fun.()
      end
    end
  end

  defp acquire(scheduler, request, timeout) do
    GenServer.call(scheduler, {:acquire, request}, timeout)
  catch
    :exit, _reason ->
      GenServer.cast(scheduler, {:cancel_waiter, request.request_ref})
      {:error, :acquire_failed}
  end

  defp run_with_token(token, fun, metric_spec, opts) do
    started_ms = monotonic_ms()
    permit_key = permit_key(token.scheduler, token.lane, token.volume_key)
    put_reentrant_permit(permit_key)

    {native_gateway_permit, native_gateway_wait_ms} =
      acquire_native_gateway(token, metric_spec, opts)

    try do
      result = fun.()
      release_native_gateway(native_gateway_permit)

      metrics =
        result
        |> metrics_from_result(metric_spec)
        |> add_native_gateway_metrics(native_gateway_wait_ms)

      release(token, started_ms, result_status(result), metrics)
      result
    catch
      kind, reason ->
        stacktrace = __STACKTRACE__
        release_native_gateway(native_gateway_permit)
        release(token, started_ms, :error, empty_metrics())
        :erlang.raise(kind, reason, stacktrace)
    after
      drop_reentrant_permit(permit_key)
    end
  end

  defp run_reentrant(scheduler_pid, lane, volume_key, fun, metric_spec, opts) do
    if native_gateway_enabled?(opts) do
      token = %{scheduler: scheduler_pid, lane: lane, volume_key: volume_key}

      {native_gateway_permit, _native_gateway_wait_ms} =
        acquire_native_gateway(token, metric_spec, opts)

      try do
        fun.()
      after
        release_native_gateway(native_gateway_permit)
      end
    else
      fun.()
    end
  end

  defp acquire_native_gateway(%{lane: lane, volume_key: volume_key}, metric_spec, opts) do
    with true <- native_gateway_enabled?(opts),
         class when is_atom(class) <- native_gateway_class(lane) do
      # DiskIoScheduler still owns BEAM-side fairness and per-lane priorities.
      # NativeIoGateway is the shared storage-pressure gate with native ingest:
      # BEAM metadata/delete work must not bypass archive-write backpressure.
      started_ms = monotonic_ms()
      volume_id = native_gateway_volume_id(volume_key)
      bytes = native_gateway_bytes(metric_spec, opts)

      case FFmpegIngest.native_io_gateway_acquire(class, volume_id, bytes) do
        {:ok, permit} -> {permit, max(monotonic_ms() - started_ms, 0)}
        _fail_open -> {nil, 0}
      end
    else
      _other ->
        {nil, 0}
    end
  end

  defp native_gateway_enabled?(opts) do
    case Keyword.get(opts, :native_gateway, false) do
      value when value in [true, :raw] -> true
      _other -> false
    end
  end

  defp native_gateway_class(lane) when lane in @native_gateway_index_lanes, do: :index_write
  # Preview and timelapse are low-priority background storage work, but they
  # still touch the same archive volumes. Route them through the shared native
  # gate so they cannot bypass archive-write pressure under full ingest load.
  defp native_gateway_class(lane) when lane in @native_gateway_background_lanes,
    do: :repair_background

  defp native_gateway_class(lane), do: Map.get(@native_gateway_delete_lanes, lane)

  defp lane_io_backend(:archive_write), do: "native_ingest"

  defp lane_io_backend(lane),
    do: if(native_gateway_class(lane), do: "native_io_gateway", else: "beam")

  defp public_native_gateway_class(:archive_write), do: "archive_write"

  defp public_native_gateway_class(lane) do
    case native_gateway_class(lane) do
      class when is_atom(class) -> Atom.to_string(class)
      _other -> nil
    end
  end

  defp native_gateway_volume_id({:volume, id, _root}) when is_binary(id), do: id
  defp native_gateway_volume_id({:volume, id}) when is_binary(id), do: id
  defp native_gateway_volume_id({:path, path}) when is_binary(path), do: "path:" <> path
  defp native_gateway_volume_id(volume_key), do: public_volume_key(volume_key)

  defp native_gateway_bytes(metric_spec, opts) do
    case Keyword.get(opts, :native_gateway_bytes) do
      bytes when is_integer(bytes) and bytes > 0 -> bytes
      _other -> native_gateway_bytes(metric_spec)
    end
  end

  defp native_gateway_bytes(metric_spec) when is_function(metric_spec), do: 1

  defp native_gateway_bytes(metric_spec) do
    metric_spec
    |> normalize_metrics()
    |> Map.get(:bytes, 0)
    |> max(1)
  end

  defp release_native_gateway(nil), do: :ok
  defp release_native_gateway(permit), do: FFmpegIngest.native_io_gateway_release(permit)

  defp add_native_gateway_metrics(metrics, wait_ms) when is_integer(wait_ms) and wait_ms > 0 do
    metrics
    |> Map.update!(:gateway_wait_ms, &(&1 + wait_ms))
    |> Map.update!(:gateway_waits, &(&1 + 1))
  end

  defp add_native_gateway_metrics(metrics, _wait_ms), do: metrics

  defp reentrant_permit_held?(scheduler_pid, lane, volume_key) when is_pid(scheduler_pid) do
    Process.get(permit_key(scheduler_pid, lane, volume_key), 0) > 0
  end

  defp reentrant_permit_held?(_scheduler_pid, _lane, _volume_key), do: false

  defp put_reentrant_permit(key) do
    Process.put(key, Process.get(key, 0) + 1)
  end

  defp drop_reentrant_permit(key) do
    case Process.get(key, 0) do
      count when count > 1 -> Process.put(key, count - 1)
      _count -> Process.delete(key)
    end
  end

  defp permit_key(scheduler_pid, lane, volume_key) do
    {__MODULE__, :permit, scheduler_pid, lane, volume_key}
  end

  defp release(%{scheduler: scheduler, request_ref: request_ref}, started_ms, status, metrics) do
    GenServer.cast(
      scheduler,
      {:release, request_ref, max(monotonic_ms() - started_ms, 0), status, metrics}
    )
  end

  defp result_status({:error, _reason}), do: :error
  defp result_status(:error), do: :error
  defp result_status(_result), do: :ok

  defp new_waiter(
         %{
           request_ref: request_ref,
           lane: lane,
           volume_key: volume_key,
           enqueued_ms: enqueued_ms
         },
         {pid, _tag} = from,
         sequence
       ) do
    %{
      request_ref: request_ref,
      from: from,
      pid: pid,
      monitor_ref: Process.monitor(pid),
      lane: lane,
      volume_key: volume_key,
      enqueued_ms: enqueued_ms,
      sequence: sequence
    }
  end

  defp grant_waiters(state) do
    case pop_next_grantable_waiter(state) do
      {nil, _waiters} ->
        state

      {waiter, waiters} ->
        state = %{state | waiters: waiters}
        {reply, state} = grant_waiter(state, waiter)
        GenServer.reply(waiter.from, reply)
        grant_waiters(state)
    end
  end

  defp grant_waiter(state, waiter) do
    granted_ms = monotonic_ms()
    wait_ms = max(granted_ms - waiter.enqueued_ms, 0)

    active = %{
      lane: waiter.lane,
      volume_key: waiter.volume_key,
      monitor_ref: waiter.monitor_ref,
      granted_ms: granted_ms
    }

    token = %{
      scheduler: self(),
      request_ref: waiter.request_ref,
      lane: waiter.lane,
      volume_key: waiter.volume_key
    }

    state =
      state
      |> put_in([:active, waiter.request_ref], active)
      |> record_lane_grant(waiter.lane)
      |> record_wait(waiter.lane, waiter.volume_key, wait_ms)

    {{:ok, token}, state}
  end

  defp record_lane_grant(state, lane) do
    update_in(state.lane_grants, fn grants ->
      Map.update(grants, lane, 1, &(&1 + 1))
    end)
  end

  defp pop_next_grantable_waiter(%{waiters: []}), do: {nil, []}

  defp pop_next_grantable_waiter(state) do
    # This path runs once per grant/release while index/delete pressure is high.
    # Keep the weighted-fairness semantics from weighted_waiter_sort_key/2, but
    # avoid building a grantable list and sorting it for every permit.
    {best, _best_key, rev_before_best, rev_after_best} =
      Enum.reduce(state.waiters, {nil, nil, [], []}, fn waiter,
                                                        {best, best_key, rev_before_best,
                                                         rev_after_best} ->
        if grantable?(state, waiter) do
          key = weighted_waiter_sort_key(state, waiter)

          cond do
            is_nil(best) ->
              {waiter, key, rev_before_best, rev_after_best}

            key < best_key ->
              # The previous best is now just another waiter before the new
              # winner. Move the already-scanned suffix back in front of it so
              # the remaining waiters keep their original queue order.
              {waiter, key, rev_after_best ++ [best | rev_before_best], []}

            true ->
              {best, best_key, rev_before_best, [waiter | rev_after_best]}
          end
        else
          case best do
            nil -> {best, best_key, [waiter | rev_before_best], rev_after_best}
            _best -> {best, best_key, rev_before_best, [waiter | rev_after_best]}
          end
        end
      end)

    remaining_waiters =
      case best do
        nil -> Enum.reverse(rev_before_best)
        _best -> Enum.reverse(rev_before_best, Enum.reverse(rev_after_best))
      end

    {best, remaining_waiters}
  end

  defp weighted_waiter_sort_key(state, waiter) do
    config = lane_config(state, waiter.lane)

    # DiskIoScheduler used to be strict-priority here. That made a constantly
    # refilled high-priority lane hide lower-priority materializer/delete work
    # before it even reached NativeIoGateway. Priority is now only a tie-breaker;
    # the grant counter below gives each lane a share proportional to its weight.
    {
      weighted_lane_grant_score(state, waiter.lane, config.weight),
      config.priority,
      waiter.sequence
    }
  end

  defp weighted_lane_grant_score(state, lane, weight) do
    Map.get(state.lane_grants, lane, 0) / max(weight, 1)
  end

  defp grantable?(state, waiter) do
    base_grantable?(state, waiter) and archive_pressure_grantable?(state, waiter)
  end

  defp base_grantable?(state, %{lane: lane, volume_key: volume_key}) do
    config = lane_config(state, lane)

    below_limit?(map_size(state.active), state.max_active) and
      below_limit?(active_volume_count(state, volume_key), state.max_active_per_volume) and
      below_limit?(active_lane_count(state, lane), config.max_active) and
      below_limit?(active_lane_volume_count(state, lane, volume_key), config.max_per_volume)
  end

  defp archive_pressure_grantable?(state, %{lane: lane, volume_key: volume_key}) do
    config = lane_config(state, lane)

    if archive_pressure_limited?(state, config, volume_key) do
      below_limit?(
        active_pressure_lane_count(state, lane),
        config.archive_pressure_max_active
      ) and
        below_limit?(
          active_lane_volume_count(state, lane, volume_key),
          config.archive_pressure_max_per_volume
        )
    else
      true
    end
  end

  defp archive_pressure_limited?(state, config, volume_key) do
    archive_pressure_active?(state, volume_key) and pressure_sensitive?(config)
  end

  defp pressure_sensitive?(%{
         archive_pressure_max_active: :infinity,
         archive_pressure_max_per_volume: :infinity
       }),
       do: false

  defp pressure_sensitive?(_config), do: true

  defp archive_pressure_throttled?(state, waiter) do
    base_grantable?(state, waiter) and not archive_pressure_grantable?(state, waiter)
  end

  defp below_limit?(_count, :infinity), do: true
  defp below_limit?(count, limit) when is_integer(limit), do: count < limit
  defp below_limit?(_count, _limit), do: true

  defp maybe_release_active(state, request_ref, run_ms, status, metrics) do
    case Map.pop(state.active, request_ref) do
      {nil, state_active} ->
        %{state | active: state_active}

      {%{lane: lane, volume_key: volume_key, monitor_ref: monitor_ref}, state_active} ->
        Process.demonitor(monitor_ref, [:flush])

        %{state | active: state_active}
        |> record_run(lane, volume_key, run_ms, status, metrics)
    end
  end

  defp release_active_by_monitor(state, monitor_ref) do
    case Enum.find(state.active, fn {_ref, active} -> active.monitor_ref == monitor_ref end) do
      nil ->
        state

      {request_ref, _active} ->
        maybe_release_active(state, request_ref, 0, :error, empty_metrics())
    end
  end

  defp remove_waiter(state, request_ref) do
    {removed, waiters} = pop_waiters(state.waiters, &(&1.request_ref == request_ref))
    Enum.each(removed, &Process.demonitor(&1.monitor_ref, [:flush]))
    %{state | waiters: waiters}
  end

  defp remove_waiter_by_monitor(state, monitor_ref) do
    {_removed, waiters} = pop_waiters(state.waiters, &(&1.monitor_ref == monitor_ref))
    %{state | waiters: waiters}
  end

  defp pop_waiters(waiters, fun) do
    Enum.split_with(waiters, fun)
  end

  defp record_wait(state, lane, volume_key, wait_ms) do
    state
    |> update_lane_stats(lane, &record_wait_stat(&1, wait_ms))
    |> update_volume_stats(volume_key, &record_wait_stat(&1, wait_ms))
  end

  defp record_run(state, lane, volume_key, run_ms, status, metrics) do
    now_ms = monotonic_ms()

    state
    |> update_lane_stats(
      lane,
      &(record_run_stat(&1, run_ms, status) |> record_metric_stat(metrics))
    )
    |> update_volume_stats(
      volume_key,
      &(record_run_stat(&1, run_ms, status) |> record_metric_stat(metrics))
    )
    |> add_rate_sample(lane, volume_key, metrics, now_ms)
    |> maybe_record_archive_pressure(lane, volume_key, metrics, now_ms)
  end

  defp record_external(state, lane, volume_key, metrics) do
    now_ms = monotonic_ms()

    state
    |> update_lane_stats(lane, &(record_external_stat(&1) |> record_metric_stat(metrics)))
    |> update_volume_stats(volume_key, &(record_external_stat(&1) |> record_metric_stat(metrics)))
    |> add_rate_sample(lane, volume_key, metrics, now_ms)
    |> maybe_record_archive_pressure(lane, volume_key, metrics, now_ms)
  end

  defp update_lane_stats(state, lane, fun) do
    update_in(state.lane_stats, fn stats ->
      Map.update(stats, lane, fun.(empty_stats()), fun)
    end)
  end

  defp update_volume_stats(state, volume_key, fun) do
    update_in(state.volume_stats, fn stats ->
      Map.update(stats, volume_key, fun.(empty_stats()), fun)
    end)
  end

  defp record_wait_stat(stats, wait_ms) do
    stats
    |> Map.put(:last_wait_ms, wait_ms)
    |> Map.update!(:max_wait_ms, &max(&1, wait_ms))
    |> Map.update!(:wait_ms_total, &(&1 + wait_ms))
    |> Map.update!(:started, &(&1 + 1))
  end

  defp record_run_stat(stats, run_ms, status) do
    stats
    |> Map.put(:last_run_ms, run_ms)
    |> Map.update!(:max_run_ms, &max(&1, run_ms))
    |> Map.update!(:run_ms_total, &(&1 + run_ms))
    |> Map.update!(:completed, &(&1 + 1))
    |> maybe_record_error(status)
  end

  defp record_external_stat(stats) do
    stats
    |> Map.update!(:started, &(&1 + 1))
    |> Map.update!(:completed, &(&1 + 1))
  end

  defp record_metric_stat(stats, metrics) do
    metrics = normalize_metrics(metrics)

    stats
    |> Map.update!(:bytes, &(&1 + metrics.bytes))
    |> Map.update!(:files, &(&1 + metrics.files))
    |> Map.update!(:dirs, &(&1 + metrics.dirs))
    |> Map.update!(:ops, &(&1 + metrics.ops))
    |> Map.update!(:gateway_waits, &(&1 + metrics.gateway_waits))
    |> Map.update!(:gateway_wait_ms_total, &(&1 + metrics.gateway_wait_ms))
    |> maybe_record_gateway_wait(metrics.gateway_wait_ms)
  end

  defp maybe_record_gateway_wait(stats, wait_ms) when is_integer(wait_ms) and wait_ms > 0 do
    stats
    |> Map.put(:last_gateway_wait_ms, wait_ms)
    |> Map.update!(:max_gateway_wait_ms, &max(&1, wait_ms))
  end

  defp maybe_record_gateway_wait(stats, _wait_ms), do: stats

  defp maybe_record_error(stats, :ok), do: stats
  defp maybe_record_error(stats, _status), do: Map.update!(stats, :errors, &(&1 + 1))

  defp empty_stats do
    %{
      started: 0,
      completed: 0,
      errors: 0,
      last_wait_ms: 0,
      max_wait_ms: 0,
      wait_ms_total: 0,
      last_run_ms: 0,
      max_run_ms: 0,
      run_ms_total: 0,
      bytes: 0,
      files: 0,
      dirs: 0,
      ops: 0,
      gateway_waits: 0,
      last_gateway_wait_ms: 0,
      max_gateway_wait_ms: 0,
      gateway_wait_ms_total: 0
    }
  end

  defp stats_snapshot(state) do
    rates = rate_snapshot(state)
    lanes = lane_stats_snapshot(state, rates.by_lane)
    volumes = volume_stats_snapshot(state, rates.by_volume)

    %{
      running: true,
      enabled: state.enabled,
      queued: length(state.waiters),
      active: map_size(state.active),
      maxActive: public_limit(state.max_active),
      maxActivePerVolume: public_limit(state.max_active_per_volume),
      rateWindowMs: state.rate_window_ms,
      archiveWritePressure: archive_write_pressure_snapshot(state),
      lanes: lanes,
      volumes: volumes
    }
  end

  defp lane_stats_snapshot(state, rates_by_lane) do
    lane_names =
      state.lanes
      |> Map.keys()
      |> Kernel.++(Map.keys(state.lane_stats))
      |> Kernel.++(Enum.map(state.waiters, & &1.lane))
      |> Kernel.++(Enum.map(state.active, fn {_ref, active} -> active.lane end))
      |> Enum.uniq()

    lane_names
    |> Enum.map(fn lane ->
      config = lane_config(state, lane)
      stats = Map.get(state.lane_stats, lane, empty_stats())
      rates = Map.get(rates_by_lane, lane, empty_metrics())

      stats
      |> stats_to_public(rates)
      |> Map.merge(%{
        lane: Atom.to_string(lane),
        ioBackend: lane_io_backend(lane),
        nativeGatewayClass: public_native_gateway_class(lane),
        priority: config.priority,
        weight: config.weight,
        maxActive: public_limit(config.max_active),
        maxPerVolume: public_limit(config.max_per_volume),
        archivePressureMaxActive: public_limit(config.archive_pressure_max_active),
        archivePressureMaxPerVolume: public_limit(config.archive_pressure_max_per_volume),
        archivePressureThrottled: archive_pressure_throttled_lane_count(state, lane),
        queued: queued_lane_count(state, lane),
        active: active_lane_count(state, lane)
      })
    end)
    |> Enum.sort_by(&{&1.priority, &1.lane})
  end

  defp volume_stats_snapshot(state, rates_by_volume) do
    volume_keys =
      state.volume_stats
      |> Map.keys()
      |> Kernel.++(Enum.map(state.waiters, & &1.volume_key))
      |> Kernel.++(Enum.map(state.active, fn {_ref, active} -> active.volume_key end))
      |> Enum.uniq()

    volume_keys
    |> Enum.map(fn volume_key ->
      stats = Map.get(state.volume_stats, volume_key, empty_stats())
      rates = Map.get(rates_by_volume, volume_key, empty_metrics())

      stats
      |> stats_to_public(rates)
      |> Map.merge(%{
        volumeKey: public_volume_key(volume_key),
        archivePressureActive: archive_pressure_active?(state, volume_key),
        archivePressureThrottled: archive_pressure_throttled_volume_count(state, volume_key),
        queued: queued_volume_count(state, volume_key),
        active: active_volume_count(state, volume_key)
      })
    end)
    |> Enum.sort_by(& &1.volumeKey)
  end

  defp stats_to_public(stats, rates) do
    %{
      started: stats.started,
      completed: stats.completed,
      errors: stats.errors,
      bytes: stats.bytes,
      files: stats.files,
      dirs: stats.dirs,
      ops: stats.ops,
      bytesPerSecond: rate_value(rates.bytes),
      filesPerSecond: rate_value(rates.files),
      dirsPerSecond: rate_value(rates.dirs),
      opsPerSecond: rate_value(rates.ops),
      gatewayWaits: stats.gateway_waits,
      lastGatewayWaitMs: stats.last_gateway_wait_ms,
      maxGatewayWaitMs: stats.max_gateway_wait_ms,
      gatewayWaitMsTotal: stats.gateway_wait_ms_total,
      lastWaitMs: stats.last_wait_ms,
      maxWaitMs: stats.max_wait_ms,
      waitMsTotal: stats.wait_ms_total,
      lastRunMs: stats.last_run_ms,
      maxRunMs: stats.max_run_ms,
      runMsTotal: stats.run_ms_total
    }
  end

  defp active_lane_count(state, lane) do
    Enum.count(state.active, fn {_ref, active} -> active.lane == lane end)
  end

  defp active_pressure_lane_count(state, lane) do
    Enum.count(state.active, fn {_ref, active} ->
      active.lane == lane and archive_pressure_active?(state, active.volume_key)
    end)
  end

  defp active_volume_count(state, volume_key) do
    Enum.count(state.active, fn {_ref, active} -> active.volume_key == volume_key end)
  end

  defp active_lane_volume_count(state, lane, volume_key) do
    Enum.count(state.active, fn {_ref, active} ->
      active.lane == lane and active.volume_key == volume_key
    end)
  end

  defp queued_lane_count(state, lane), do: Enum.count(state.waiters, &(&1.lane == lane))

  defp queued_volume_count(state, volume_key),
    do: Enum.count(state.waiters, &(&1.volume_key == volume_key))

  defp archive_pressure_throttled_lane_count(state, lane) do
    Enum.count(state.waiters, fn waiter ->
      waiter.lane == lane and archive_pressure_throttled?(state, waiter)
    end)
  end

  defp archive_pressure_throttled_volume_count(state, volume_key) do
    Enum.count(state.waiters, fn waiter ->
      waiter.volume_key == volume_key and archive_pressure_throttled?(state, waiter)
    end)
  end

  defp lane_config(%{lanes: lanes}, lane) do
    Map.get(
      lanes,
      lane,
      Map.merge(@unthrottled_pressure, %{
        priority: 1_000,
        weight: priority_weight(1_000),
        max_active: :infinity,
        max_per_volume: :infinity
      })
    )
  end

  defp lane_configs(opts) do
    overrides = Keyword.get(opts, :lane_limits, %{})

    @lane_defaults
    |> Enum.map(fn {lane, defaults} ->
      config =
        defaults
        |> Map.merge(env_lane_limits(lane))
        |> Map.merge(Map.new(Map.get(overrides, lane, [])))
        |> normalize_lane_config()

      {lane, config}
    end)
    |> Map.new()
  end

  defp apply_runtime_updates(state, updates) when is_map(updates) do
    state
    |> apply_scheduler_runtime_update(updates, :enabled, &normalize_runtime_enabled/1)
    |> apply_scheduler_runtime_update(updates, :max_active, &normalize_limit/1)
    |> apply_scheduler_runtime_update(updates, :max_active_per_volume, &normalize_limit/1)
    |> apply_lane_runtime_updates(updates)
  end

  defp apply_runtime_updates(state, _updates), do: state

  defp apply_scheduler_runtime_update(state, updates, key, normalize_fun) do
    case Map.fetch(updates, key) do
      {:ok, value} -> Map.put(state, key, normalize_fun.(value))
      :error -> state
    end
  end

  defp apply_lane_runtime_updates(state, %{lane_limits: lane_limits}) when is_map(lane_limits) do
    %{state | lanes: apply_lane_limit_updates(state.lanes, lane_limits)}
  end

  defp apply_lane_runtime_updates(state, _updates), do: state

  defp apply_lane_limit_updates(lanes, lane_limits) do
    Enum.reduce(lane_limits, lanes, fn {lane, updates}, acc ->
      lane = normalize_lane(lane)

      current =
        Map.get(
          acc,
          lane,
          Map.merge(@unthrottled_pressure, %{
            priority: 1_000,
            weight: priority_weight(1_000),
            max_active: :infinity,
            max_per_volume: :infinity
          })
        )

      config =
        current
        |> Map.merge(Map.new(updates))
        |> normalize_lane_config()

      Map.put(acc, lane, config)
    end)
  end

  defp scheduler_limit(opts, key, env_key) do
    opts
    |> Keyword.get(key, env_limit(env_key) || :infinity)
    |> normalize_limit()
  end

  defp scheduler_int(opts, key, env_key, default) do
    opts
    |> Keyword.get(key, env_int(env_key, default))
    |> normalize_positive_int(default)
  end

  defp normalize_lane_config(config) do
    priority = normalize_int(Map.get(config, :priority), 1_000)

    %{
      priority: priority,
      weight: normalize_int(Map.get(config, :weight), priority_weight(priority)),
      max_active: normalize_limit(Map.get(config, :max_active)),
      max_per_volume: normalize_limit(Map.get(config, :max_per_volume)),
      archive_pressure_max_active: normalize_limit(Map.get(config, :archive_pressure_max_active)),
      archive_pressure_max_per_volume:
        normalize_limit(Map.get(config, :archive_pressure_max_per_volume))
    }
  end

  defp priority_weight(priority) do
    priority
    |> normalize_int(1_000)
    |> then(&(101 - &1))
    |> max(1)
  end

  defp env_lane_limits(lane) do
    prefix = "SESAME_DVR_DISK_IO_" <> (lane |> Atom.to_string() |> String.upcase())

    %{
      priority: env_int(prefix <> "_PRIORITY", nil),
      weight: env_int(prefix <> "_WEIGHT", nil),
      max_active: env_limit(prefix <> "_MAX_ACTIVE"),
      max_per_volume: env_limit(prefix <> "_MAX_PER_VOLUME"),
      archive_pressure_max_active: env_limit(prefix <> "_ARCHIVE_PRESSURE_MAX_ACTIVE"),
      archive_pressure_max_per_volume: env_limit(prefix <> "_ARCHIVE_PRESSURE_MAX_PER_VOLUME")
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp env_limit(key) do
    case System.get_env(key) do
      nil -> nil
      value -> parse_limit(value)
    end
  end

  defp env_int(key, default) do
    case System.get_env(key) do
      nil -> default
      value -> normalize_positive_int(value, default)
    end
  end

  defp parse_limit(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> normalize_limit(int)
      _other -> nil
    end
  end

  defp normalize_limit(:infinity), do: :infinity
  defp normalize_limit(value) when is_integer(value) and value > 0, do: value
  defp normalize_limit(_value), do: :infinity

  defp normalize_int(value, _default) when is_integer(value), do: value

  defp normalize_int(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> int
      _other -> default
    end
  end

  defp normalize_int(_value, default), do: default

  defp normalize_runtime_enabled(value) when is_boolean(value), do: value

  defp normalize_runtime_enabled(value) when is_binary(value) do
    String.trim(value) not in ["0", "false", "FALSE", "no", "NO"]
  end

  defp normalize_runtime_enabled(_value), do: true

  defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value

  defp normalize_positive_int(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} when int > 0 -> int
      _other -> default
    end
  end

  defp normalize_positive_int(_value, default), do: default

  defp metrics_from_result(_result, nil), do: empty_metrics()

  defp metrics_from_result(result, fun) when is_function(fun, 1) do
    result
    |> fun.()
    |> normalize_metrics()
  rescue
    _error -> empty_metrics()
  catch
    _kind, _reason -> empty_metrics()
  end

  defp metrics_from_result(_result, fun) when is_function(fun, 0) do
    fun.()
    |> normalize_metrics()
  rescue
    _error -> empty_metrics()
  catch
    _kind, _reason -> empty_metrics()
  end

  defp metrics_from_result(_result, metrics), do: normalize_metrics(metrics)

  defp normalize_metrics(nil), do: empty_metrics()

  defp normalize_metrics(metrics) when is_list(metrics) do
    metrics
    |> Map.new()
    |> normalize_metrics()
  end

  defp normalize_metrics(metrics) when is_map(metrics) do
    bytes = metric_int(metrics, :bytes)
    files = metric_int(metrics, :files)
    dirs = metric_int(metrics, :dirs)
    ops = metric_int(metrics, :ops)
    gateway_wait_ms = metric_int(metrics, :gateway_wait_ms)
    gateway_waits = metric_int(metrics, :gateway_waits)

    %{
      bytes: bytes,
      files: files,
      dirs: dirs,
      ops: inferred_ops(ops, bytes, files, dirs),
      gateway_wait_ms: gateway_wait_ms,
      gateway_waits: gateway_waits
    }
  end

  defp normalize_metrics(_metrics), do: empty_metrics()

  defp empty_metrics,
    do: %{bytes: 0, files: 0, dirs: 0, ops: 0, gateway_wait_ms: 0, gateway_waits: 0}

  defp metric_int(metrics, key) when is_map(metrics) do
    case Map.get(metrics, key) || Map.get(metrics, Atom.to_string(key)) do
      value when is_integer(value) and value > 0 -> value
      value when is_float(value) and value > 0 -> trunc(value)
      _other -> 0
    end
  end

  defp inferred_ops(ops, _bytes, _files, _dirs) when ops > 0, do: ops

  defp inferred_ops(_ops, bytes, files, dirs) do
    if bytes > 0 or files > 0 or dirs > 0, do: 1, else: 0
  end

  defp add_rate_sample(state, lane, volume_key, metrics, now_ms) do
    metrics = normalize_metrics(metrics)

    if positive_metrics?(metrics) do
      bucket_ms = rate_bucket_ms(now_ms, state.rate_bucket_ms)

      %{
        state
        | rate_buckets:
            Map.update(
              state.rate_buckets,
              bucket_ms,
              rate_bucket(lane, volume_key, metrics),
              &add_rate_bucket_sample(&1, lane, volume_key, metrics)
            ),
          rate_totals: add_rate_bucket_sample(state.rate_totals, lane, volume_key, metrics)
      }
    else
      state
    end
  end

  defp empty_rate_totals do
    %{by_lane: %{}, by_volume: %{}}
  end

  defp rate_bucket_ms(now_ms, bucket_ms), do: div(now_ms, bucket_ms) * bucket_ms

  defp rate_bucket(lane, volume_key, metrics) do
    %{
      by_lane: %{lane => metrics},
      by_volume: %{volume_key => metrics}
    }
  end

  defp add_rate_bucket_sample(bucket, lane, volume_key, metrics) do
    bucket
    |> update_in([:by_lane], &merge_rate(&1, lane, metrics))
    |> update_in([:by_volume], &merge_rate(&1, volume_key, metrics))
  end

  defp maybe_record_archive_pressure(state, :archive_write, volume_key, metrics, now_ms) do
    if positive_metrics?(metrics) do
      put_in(state.archive_pressure_by_volume[volume_key], now_ms)
    else
      state
    end
  end

  defp maybe_record_archive_pressure(state, _lane, _volume_key, _metrics, _now_ms), do: state

  defp positive_metrics?(%{bytes: bytes, files: files, dirs: dirs, ops: ops}) do
    bytes > 0 or files > 0 or dirs > 0 or ops > 0
  end

  defp maybe_trim_rate_buckets(state, now_ms) do
    if now_ms - state.last_sample_trim_ms >= state.sample_trim_interval_ms do
      force_trim_rate_buckets(state, now_ms)
    else
      state
    end
  end

  defp force_trim_rate_buckets(state, now_ms) do
    min_sample_ms = now_ms - state.rate_window_ms

    {rate_buckets, rate_totals} = trim_rate_buckets(state, min_sample_ms)

    %{
      state
      | rate_buckets: rate_buckets,
        rate_totals: rate_totals,
        archive_pressure_by_volume:
          trim_archive_pressure(state.archive_pressure_by_volume, min_sample_ms),
        last_sample_trim_ms: now_ms
    }
  end

  defp trim_rate_buckets(state, min_sample_ms) do
    Enum.reduce(state.rate_buckets, {%{}, state.rate_totals}, fn {bucket_ms, bucket},
                                                                 {buckets, totals} ->
      if bucket_ms + state.rate_bucket_ms <= min_sample_ms do
        {buckets, subtract_rate_bucket(totals, bucket)}
      else
        {Map.put(buckets, bucket_ms, bucket), totals}
      end
    end)
  end

  defp trim_archive_pressure(pressure_by_volume, min_sample_ms) do
    pressure_by_volume
    |> Enum.reject(fn {_volume_key, last_ms} -> last_ms < min_sample_ms end)
    |> Map.new()
  end

  defp rate_snapshot(state) do
    seconds = max(state.rate_window_ms / 1_000, 1)

    %{
      by_lane: divide_metrics_map(state.rate_totals.by_lane, seconds),
      by_volume: divide_metrics_map(state.rate_totals.by_volume, seconds)
    }
  end

  defp merge_rate(map, key, metrics) do
    Map.update(map, key, metrics, &sum_metrics(&1, metrics))
  end

  defp divide_metrics_map(map, seconds) do
    Map.new(map, fn {key, metrics} -> {key, divide_metrics(metrics, seconds)} end)
  end

  defp subtract_rate_bucket(totals, bucket) do
    %{
      by_lane: subtract_metrics_map(totals.by_lane, bucket.by_lane),
      by_volume: subtract_metrics_map(totals.by_volume, bucket.by_volume)
    }
  end

  defp subtract_metrics_map(left, right) do
    Enum.reduce(right, left, fn {key, metrics}, acc ->
      case Map.fetch(acc, key) do
        {:ok, current} ->
          remaining = subtract_metrics(current, metrics)

          if positive_metrics?(remaining) do
            Map.put(acc, key, remaining)
          else
            Map.delete(acc, key)
          end

        :error ->
          acc
      end
    end)
  end

  defp sum_metrics(left, right) do
    %{
      bytes: left.bytes + right.bytes,
      files: left.files + right.files,
      dirs: left.dirs + right.dirs,
      ops: left.ops + right.ops
    }
  end

  defp subtract_metrics(left, right) do
    %{
      bytes: max(left.bytes - right.bytes, 0),
      files: max(left.files - right.files, 0),
      dirs: max(left.dirs - right.dirs, 0),
      ops: max(left.ops - right.ops, 0)
    }
  end

  defp divide_metrics(metrics, seconds) do
    %{
      bytes: metrics.bytes / seconds,
      files: metrics.files / seconds,
      dirs: metrics.dirs / seconds,
      ops: metrics.ops / seconds
    }
  end

  defp rate_value(value) when is_float(value), do: Float.round(value, 3)
  defp rate_value(value), do: value

  defp archive_write_pressure_snapshot(state) do
    %{
      active: map_size(state.archive_pressure_by_volume) > 0,
      volumes: map_size(state.archive_pressure_by_volume),
      throttled: archive_pressure_throttled_count(state),
      windowMs: state.rate_window_ms
    }
  end

  defp archive_pressure_throttled_count(state) do
    Enum.count(state.waiters, &archive_pressure_throttled?(state, &1))
  end

  defp archive_pressure_active?(state, volume_key) do
    Map.has_key?(state.archive_pressure_by_volume, volume_key)
  end

  defp public_limit(:infinity), do: "unbounded"
  defp public_limit(limit), do: limit

  defp normalize_lane(lane) when is_atom(lane), do: lane
  defp normalize_lane(lane) when is_binary(lane), do: String.to_atom(lane)
  defp normalize_lane(_lane), do: :unknown

  defp volume_key(%Volume{id: id, root: root}), do: {:volume, id || root || "default"}

  defp volume_key({:volume, _id} = key), do: key
  defp volume_key({:volume, id, root}), do: volume_key(%Volume{id: id, root: root})
  defp volume_key({:path, path}) when is_binary(path), do: path_volume_key(path)
  defp volume_key(path) when is_binary(path), do: path_volume_key(path)
  defp volume_key(_volume), do: :unknown

  defp path_volume_key(path) when is_binary(path) do
    path_volume_key(path, configured_storage_volumes())
  end

  defp path_volume_key(path, volumes) when is_binary(path) and is_list(volumes) do
    expanded = Path.expand(path)

    case volume_for_path(expanded, volumes) do
      %Volume{} = volume -> volume_key(volume)
      nil -> {:path, expanded}
    end
  end

  defp volume_for_path(path, volumes) do
    path
    |> volumes_for_path(volumes)
    |> Enum.max_by(fn %Volume{root: root} -> String.length(Path.expand(root)) end, fn -> nil end)
  end

  defp volumes_for_path(path, volumes) do
    volumes
    |> Enum.filter(fn
      %Volume{root: root} when is_binary(root) and root != "" ->
        root = Path.expand(root)
        path == root or String.starts_with?(path, root <> "/")

      _other ->
        false
    end)
  end

  defp configured_storage_volumes do
    case Process.whereis(Store) do
      pid when is_pid(pid) ->
        Store.get()
        |> Config.storage_volumes()

      nil ->
        []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp public_volume_key({:volume, id, root}), do: "volume:#{id}:#{root}"
  defp public_volume_key({:volume, id}), do: "volume:#{id}"
  defp public_volume_key({:path, path}), do: "path:#{path}"
  defp public_volume_key(key) when is_atom(key), do: Atom.to_string(key)
  defp public_volume_key(key), do: inspect(key)

  defp enabled?(opts) do
    Keyword.get(opts, :enabled, env_enabled?())
  end

  defp env_enabled? do
    System.get_env(@enabled_env) not in ["0", "false", "FALSE", "no", "NO"]
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def native_gateway_class_for_test(lane), do: native_gateway_class(lane)
    def volume_key_for_test(volume), do: volume_key(volume)
    def path_volume_key_for_test(path, volumes), do: path_volume_key(path, volumes)
  end
end
