defmodule SesameDvr.Storage.VolumeManager do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeStatus
  alias SesameDvr.Storage.VolumeWriteState

  @default_snapshot_ttl_ms 1_000
  @default_cursor_persist_interval_ms 5_000
  # Archive target selection reads this snapshot for every segment without
  # touching mount/df/stat on the commit path. Refresh it in the background, but
  # avoid probing all storage volumes every second on 1000-stream nodes: disk
  # usage changes slowly relative to segment commit cadence, and callers accept
  # snapshots up to @default_target_snapshot_max_stale_ms.
  @default_target_snapshot_refresh_interval_ms 5_000
  @default_target_snapshot_max_stale_ms 30_000
  @snapshot_cache_table :sesame_dvr_volume_snapshot_cache
  @target_snapshot_opts [include_catalog_counts: false, active_writes: false]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def snapshot(opts \\ []) do
    call_or_direct({:snapshot, opts}, fn ->
      Store.get() |> VolumeStatus.snapshot(opts)
    end)
  end

  def refresh(opts \\ []) do
    call_or_direct({:refresh, opts}, fn ->
      Store.get() |> VolumeStatus.snapshot(opts)
    end)
  end

  def cached_snapshot(
        %Config{} = config,
        opts \\ [],
        max_age_ms \\ target_snapshot_max_stale_ms()
      ) do
    with table when table != :undefined <- :ets.whereis(@snapshot_cache_table),
         [{_key, snapshot, cached_at_ms}] <-
           :ets.lookup(table, snapshot_cache_key(config, opts)),
         true <- fresh_snapshot?(cached_at_ms, System.monotonic_time(:millisecond), max_age_ms) do
      {:ok, snapshot}
    else
      _other -> :error
    end
  catch
    :error, :badarg -> :error
  end

  def target_snapshot(
        %Config{} = config,
        opts \\ @target_snapshot_opts,
        max_age_ms \\ target_snapshot_max_stale_ms()
      ) do
    case cached_snapshot(config, opts, max_age_ms) do
      {:ok, snapshot} ->
        {snapshot, :cached}

      :error ->
        case cached_snapshot(config, opts, :infinity) do
          {:ok, snapshot} ->
            {snapshot, :stale_cached}

          :error ->
            {configured_target_snapshot(config), :configured}
        end
    end
  end

  def writable_volumes(opts \\ []) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)

    call_or_direct({:writable_volumes, opts}, fn ->
      config = Store.get()
      status = VolumeStatus.snapshot(config, opts)
      config |> writable_candidates(status) |> Enum.map(&elem(&1, 0))
    end)
  end

  def select_volume(camera_name \\ nil, opts \\ []) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)

    call_or_direct({:select_volume, camera_name, opts}, fn ->
      config = Store.get()
      status = VolumeStatus.snapshot(config, opts)

      config
      |> pick_volume(status, camera_name)
      |> elem(0)
    end)
  end

  def select_volume(%Config{} = config, camera_name, opts) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)

    call_or_direct({:select_volume, config, camera_name, opts}, fn ->
      status = VolumeStatus.snapshot(config, opts)

      config
      |> pick_volume(status, camera_name)
      |> elem(0)
    end)
  end

  def merge_cursors(cursors) when is_map(cursors) do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      pid ->
        GenServer.cast(pid, {:merge_cursors, cursors})
        :ok
    end
  end

  def merge_cursors(_cursors), do: :ok

  def writable_candidates(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
    statuses_by_id = Map.new(statuses, &{&1.id, &1})

    config
    |> Config.storage_volumes()
    |> Enum.flat_map(fn %Volume{id: id} = volume ->
      case Map.get(statuses_by_id, id) do
        %{writable: true} = status -> [{volume, status}]
        _status -> []
      end
    end)
  end

  def writable_candidates(_config, _snapshot), do: []

  def configured_target_snapshot(%Config{} = config) do
    storage = Config.storage(config)
    volumes = Enum.map(storage.volumes, &configured_volume_status/1)

    %{
      mode: storage.mode,
      requireMountpoints: storage.require_mountpoints,
      writePolicy: write_policy_status(storage.write_policy),
      summary: configured_summary(volumes),
      productionReadiness: VolumeStatus.production_readiness(%{volumes: volumes}),
      volumes: volumes
    }
  end

  def pick_volume(%Config{} = config, snapshot, camera_name \\ nil, cursors \\ %{}) do
    config
    |> build_write_picker(snapshot)
    |> pick_volume_from_picker(camera_name, cursors)
  end

  def build_write_picker(%Config{} = config, snapshot) do
    policy = Config.storage(config).write_policy || %WritePolicy{}
    candidates = writable_candidates(config, snapshot)

    ids = Enum.map(candidates, fn {%Volume{id: id}, _status} -> id end)
    weighted_ids = weighted_ids(candidates)

    %{
      policy: policy,
      candidates: candidates,
      candidates_by_id:
        Map.new(candidates, fn {%Volume{id: id} = volume, status} -> {id, {volume, status}} end),
      ids: List.to_tuple(ids),
      ids_count: length(ids),
      weighted_ids: List.to_tuple(weighted_ids),
      weighted_ids_count: length(weighted_ids),
      least_used: least_used_candidate(candidates),
      fallback: fallback_candidate(candidates, policy)
    }
  end

  def pick_volume_from_picker(%{} = picker, camera_name \\ nil, cursors \\ %{}) do
    policy = Map.get(picker, :policy) || %WritePolicy{}
    key = cursor_key(policy, camera_name)

    case choose_candidate_from_picker(picker, policy, key, cursors) do
      {%Volume{} = volume, status, cursor_value} ->
        {{:ok, volume, status}, Map.put(cursors, key, cursor_value)}

      nil ->
        {{:error, :no_writable_volume}, cursors}
    end
  end

  def recover_cursors(%Config{} = config, snapshot, camera_name, cursors \\ %{})
      when is_map(cursors) do
    storage = Config.storage(config)
    policy = storage.write_policy || %WritePolicy{}
    key = cursor_key(policy, camera_name)

    cond do
      Map.has_key?(cursors, key) ->
        cursors

      not is_binary(camera_name) ->
        cursors

      true ->
        recover_cursor_from_latest_entry(config, snapshot, policy, key, camera_name, cursors)
    end
  end

  def volume_transitions(nil, _current), do: []
  def volume_transitions(_previous, nil), do: []

  def volume_transitions(%{volumes: previous}, %{volumes: current})
      when is_list(previous) and is_list(current) do
    previous_by_id = Map.new(previous, &{&1.id, &1})

    current
    |> Enum.flat_map(fn %{id: id} = current_status ->
      case Map.get(previous_by_id, id) do
        nil ->
          []

        previous_status ->
          transition(previous_status, current_status)
      end
    end)
  end

  def volume_transitions(_previous, _current), do: []

  defp configured_volume_status(%Volume{} = volume) do
    writable? = volume.enabled == true and volume.writable == true

    %{
      id: volume.id,
      root: volume.root,
      enabled: volume.enabled,
      configuredWritable: volume.writable,
      writable: writable?,
      mounted: nil,
      exactMountpoint: false,
      mountpoint: nil,
      filesystem: nil,
      online: volume.enabled == true,
      readOnly: false,
      full: false,
      state: configured_volume_state(volume, writable?),
      freeBytes: nil,
      usedBytes: nil,
      totalBytes: nil,
      usedPercent: nil,
      minFreeBytes: volume.min_free_bytes,
      maxUsagePercent: volume.max_usage_percent,
      role: volume.role,
      weight: volume.weight,
      catalogShardCount: 0,
      retentionPendingCount: 0,
      activeWrites: [],
      activeWriteCount: 0,
      lastError: configured_volume_error(volume)
    }
  end

  defp configured_volume_state(%Volume{enabled: false}, _writable?), do: "disabled"
  defp configured_volume_state(%Volume{writable: false}, _writable?), do: "online"
  defp configured_volume_state(_volume, true), do: "configured_writable"
  defp configured_volume_state(_volume, false), do: "online"

  defp configured_volume_error(%Volume{enabled: false}), do: "disabled"
  defp configured_volume_error(%Volume{writable: false}), do: "not_configured_writable"
  defp configured_volume_error(_volume), do: nil

  defp configured_summary(volumes) do
    %{
      total: length(volumes),
      enabled: Enum.count(volumes, & &1.enabled),
      online: Enum.count(volumes, & &1.online),
      writable: Enum.count(volumes, & &1.writable),
      offline: Enum.count(volumes, &(&1.enabled and not &1.online)),
      full: Enum.count(volumes, & &1.full),
      readOnly: Enum.count(volumes, & &1.readOnly),
      retentionPending: 0,
      activeWrites: 0
    }
  end

  defp write_policy_status(%WritePolicy{} = policy) do
    %{
      type: policy.type,
      scope: policy.scope,
      volumeId: policy.volume_id,
      fallback: policy.fallback
    }
  end

  defp write_policy_status(_policy), do: nil

  @impl true
  def init(_opts) do
    Process.flag(:trap_exit, true)
    ensure_snapshot_cache_table()

    state =
      %{
        snapshot: nil,
        snapshot_cached_at_ms: nil,
        snapshot_cache_key: nil,
        target_snapshot: nil,
        target_snapshot_cached_at_ms: nil,
        target_snapshot_timer_ref: nil,
        cursors: %{},
        cursors_loaded?: false,
        cursors_dirty?: false,
        cursor_persist_timer_ref: nil,
        cursor_persist_task_ref: nil,
        cursor_persist_task_pid: nil,
        writer_fallbacks: %{}
      }
      |> schedule_target_snapshot_refresh(0)

    {:ok, state}
  end

  @impl true
  def handle_call({:snapshot, opts}, _from, state) do
    {_config, snapshot, state} = config_snapshot(opts, state)
    {:reply, snapshot, state}
  end

  def handle_call({:refresh, opts}, _from, state) do
    config = Store.get()
    snapshot = VolumeStatus.snapshot(config, opts)
    {:reply, snapshot, put_snapshot(state, config, opts, snapshot)}
  end

  def handle_call({:writable_volumes, opts}, _from, state) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)
    {config, snapshot, state} = config_snapshot(opts, state)
    volumes = config |> writable_candidates(snapshot) |> Enum.map(&elem(&1, 0))
    {:reply, volumes, state}
  end

  def handle_call({:select_volume, camera_name, opts}, _from, state) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)
    {config, snapshot, state} = config_snapshot(opts, state)
    select_volume_reply(config, snapshot, camera_name, state)
  end

  def handle_call({:select_volume, %Config{} = config, camera_name, opts}, _from, state) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)
    {snapshot, state} = config_snapshot(config, opts, state)
    select_volume_reply(config, snapshot, camera_name, state)
  end

  @impl true
  def handle_cast({:merge_cursors, cursors}, state) when is_map(cursors) do
    config = Store.get()
    state = maybe_load_cursors(config, state)
    merged = Map.merge(state.cursors, cursors)

    {:noreply, maybe_persist_cursors(merged, state)}
  end

  @impl true
  def handle_info(:persist_cursors, state) do
    {:noreply, state |> Map.put(:cursor_persist_timer_ref, nil) |> flush_cursor_persist()}
  end

  def handle_info({:cursor_persist_done, pid, result}, %{cursor_persist_task_pid: pid} = state) do
    state =
      state
      |> finish_cursor_persist_task()
      |> maybe_log_cursor_persist_result(result)
      |> maybe_schedule_dirty_cursor_persist()

    {:noreply, state}
  end

  def handle_info({:cursor_persist_done, _pid, _result}, state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{cursor_persist_task_ref: ref} = state) do
    state =
      state
      |> clear_cursor_persist_task()
      |> maybe_log_cursor_persist_down(reason)
      |> Map.put(:cursors_dirty?, true)
      |> maybe_schedule_dirty_cursor_persist()

    {:noreply, state}
  end

  def handle_info(:refresh_target_snapshot, state) do
    state =
      state
      |> Map.put(:target_snapshot_timer_ref, nil)
      |> refresh_target_snapshot()
      |> schedule_target_snapshot_refresh()

    {:noreply, state}
  end

  def handle_info({:EXIT, _pid_or_port, :normal}, state), do: {:noreply, state}

  def handle_info({:EXIT, _pid_or_port, :shutdown}, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    _state = flush_cursor_persist(state)
    :ok
  end

  defp config_snapshot(opts, state) do
    config = Store.get()
    {snapshot, state} = config_snapshot(config, opts, state)
    {config, snapshot, state}
  end

  defp config_snapshot(%Config{} = config, opts, state) do
    now_ms = System.monotonic_time(:millisecond)

    case cached_snapshot(state, config, opts, now_ms) do
      {:ok, snapshot} ->
        {snapshot, state}

      :miss ->
        snapshot = VolumeStatus.snapshot(config, opts)
        {snapshot, put_snapshot(state, config, opts, snapshot)}
    end
  end

  defp select_volume_reply(config, snapshot, camera_name, state) do
    state = maybe_load_cursors(config, state)
    state = %{state | cursors: recover_cursors(config, snapshot, camera_name, state.cursors)}
    {result, cursors} = pick_volume(config, snapshot, camera_name, state.cursors)
    state = maybe_log_writer_fallback(config, snapshot, camera_name, result, state)
    state = maybe_persist_cursors(config, snapshot, result, cursors, state)
    {:reply, result, state}
  end

  defp put_snapshot(state, config, opts, snapshot) do
    put_snapshot(state, config, opts, snapshot, System.monotonic_time(:millisecond))
  end

  defp put_snapshot(state, config, opts, snapshot, now_ms) do
    log_volume_transitions(volume_transitions(Map.get(state, :snapshot), snapshot))
    put_cached_snapshot(snapshot_cache_key(config, opts), snapshot, now_ms)

    Map.merge(state, %{
      snapshot: snapshot,
      snapshot_cached_at_ms: now_ms,
      snapshot_cache_key: snapshot_cache_key(config, opts)
    })
  end

  defp cached_snapshot(state, config, opts, now_ms) do
    cond do
      Keyword.get(opts, :force, false) or Keyword.get(opts, :refresh, false) ->
        :miss

      not is_map(state) or is_nil(Map.get(state, :snapshot)) ->
        :miss

      Map.get(state, :snapshot_cache_key) != snapshot_cache_key(config, opts) ->
        :miss

      not fresh_snapshot?(Map.get(state, :snapshot_cached_at_ms), now_ms, snapshot_ttl_ms(opts)) ->
        :miss

      true ->
        {:ok, state.snapshot}
    end
  end

  defp fresh_snapshot?(cached_at_ms, _now_ms, :infinity) when is_integer(cached_at_ms), do: true

  defp fresh_snapshot?(cached_at_ms, now_ms, ttl_ms)
       when is_integer(cached_at_ms) and is_integer(ttl_ms) do
    now_ms - cached_at_ms <= ttl_ms
  end

  defp fresh_snapshot?(_cached_at_ms, _now_ms, _ttl_ms), do: false

  defp put_cached_snapshot(key, snapshot, cached_at_ms) do
    ensure_snapshot_cache_table()
    :ets.insert(@snapshot_cache_table, {key, snapshot, cached_at_ms})
    :ok
  catch
    :error, :badarg -> :ok
  end

  defp ensure_snapshot_cache_table do
    case :ets.whereis(@snapshot_cache_table) do
      :undefined ->
        :ets.new(@snapshot_cache_table, [
          :named_table,
          :protected,
          read_concurrency: true
        ])

      _table ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  defp snapshot_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:snapshot_ttl_ms, fn ->
      Application.get_env(:sesame_dvr, :storage_volume_snapshot_ttl_ms, @default_snapshot_ttl_ms)
    end)
    |> normalize_snapshot_ttl_ms()
  end

  defp normalize_snapshot_ttl_ms(:infinity), do: :infinity

  defp normalize_snapshot_ttl_ms(value) when is_integer(value) do
    max(value, 0)
  end

  defp normalize_snapshot_ttl_ms(_value), do: @default_snapshot_ttl_ms

  defp schedule_target_snapshot_refresh(state, delay_ms \\ target_snapshot_refresh_interval_ms()) do
    if Map.get(state, :target_snapshot_timer_ref) do
      state
    else
      Map.put(
        state,
        :target_snapshot_timer_ref,
        Process.send_after(self(), :refresh_target_snapshot, delay_ms)
      )
    end
  end

  defp refresh_target_snapshot(state) do
    config = Store.get()
    snapshot = VolumeStatus.snapshot(config, @target_snapshot_opts)
    now_ms = System.monotonic_time(:millisecond)

    log_volume_transitions(volume_transitions(Map.get(state, :target_snapshot), snapshot))
    put_cached_snapshot(snapshot_cache_key(config, @target_snapshot_opts), snapshot, now_ms)

    Map.merge(state, %{
      target_snapshot: snapshot,
      target_snapshot_cached_at_ms: now_ms
    })
  rescue
    _error -> state
  catch
    :exit, _reason -> state
  end

  defp target_snapshot_refresh_interval_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_target_snapshot_refresh_interval_ms,
      @default_target_snapshot_refresh_interval_ms
    )
    |> normalize_positive_ms(@default_target_snapshot_refresh_interval_ms)
  end

  defp target_snapshot_max_stale_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_target_snapshot_max_stale_ms,
      @default_target_snapshot_max_stale_ms
    )
    |> normalize_snapshot_ttl_ms()
  end

  defp normalize_positive_ms(value, _default) when is_integer(value) and value > 0, do: value
  defp normalize_positive_ms(_value, default), do: default

  defp snapshot_cache_key(%Config{} = config, opts) do
    {:erlang.phash2(Config.storage(config)), :erlang.phash2(opts)}
  end

  defp transition(previous, current) do
    previous_state = comparable_state(previous)
    current_state = comparable_state(current)

    if previous_state == current_state do
      []
    else
      [
        %{
          id: current.id,
          root: Map.get(current, :root),
          from: Map.get(previous, :state),
          to: Map.get(current, :state),
          online: Map.get(current, :online),
          writable: Map.get(current, :writable),
          readOnly: Map.get(current, :readOnly),
          full: Map.get(current, :full),
          lastError: Map.get(current, :lastError)
        }
      ]
    end
  end

  defp comparable_state(status) do
    Map.take(status, [:online, :writable, :readOnly, :full, :lastError, :state])
  end

  defp log_volume_transitions(transitions) do
    Enum.each(transitions, fn transition ->
      EventLogStore.append(transition_level(transition), "Storage volume state changed", %{
        source: "storage",
        event: "storage_volume_state_changed",
        volumeId: transition.id,
        root: transition.root,
        from: transition.from,
        to: transition.to,
        online: transition.online,
        writable: transition.writable,
        readOnly: transition.readOnly,
        full: transition.full,
        lastError: transition.lastError
      })
    end)
  end

  defp transition_level(%{online: true, writable: true}), do: :info
  defp transition_level(_transition), do: :warning

  defp maybe_log_writer_fallback(
         %Config{} = config,
         snapshot,
         camera_name,
         {:ok, %Volume{id: selected_id} = selected, selected_status},
         state
       ) do
    policy = Config.storage(config).write_policy || %WritePolicy{}

    with %WritePolicy{type: "single", volume_id: requested_id} when is_binary(requested_id) <-
           policy,
         true <- selected_id != requested_id do
      key = {:single, requested_id, camera_name}
      marker = {selected_id, status_state(selected_status)}

      if Map.get(state.writer_fallbacks, key) == marker do
        state
      else
        log_writer_fallback(
          camera_name,
          requested_id,
          selected,
          selected_status,
          requested_status(snapshot, requested_id)
        )

        put_in(state.writer_fallbacks[key], marker)
      end
    else
      _other ->
        clear_writer_fallback(config, camera_name, state)
    end
  end

  defp maybe_log_writer_fallback(%Config{} = config, _snapshot, camera_name, _result, state) do
    clear_writer_fallback(config, camera_name, state)
  end

  defp clear_writer_fallback(%Config{} = config, camera_name, state) do
    case Config.storage(config).write_policy || %WritePolicy{} do
      %WritePolicy{type: "single", volume_id: requested_id} when is_binary(requested_id) ->
        update_in(state.writer_fallbacks, &Map.delete(&1, {:single, requested_id, camera_name}))

      _other ->
        state
    end
  end

  defp log_writer_fallback(camera_name, requested_id, selected, selected_status, requested_status) do
    EventLogStore.append(:warning, "Archive writer selected fallback volume", %{
      source: "storage",
      event: "archive_writer_volume_fallback",
      camera: camera_name,
      requestedVolumeId: requested_id,
      requestedState: status_state(requested_status),
      requestedWritable: status_value(requested_status, :writable),
      requestedOnline: status_value(requested_status, :online),
      requestedReadOnly: status_value(requested_status, :readOnly),
      requestedFull: status_value(requested_status, :full),
      selectedVolumeId: selected.id,
      selectedRoot: selected.root,
      selectedState: status_state(selected_status),
      selectedFreeBytes: status_value(selected_status, :freeBytes)
    })
  end

  defp requested_status(%{volumes: statuses}, requested_id) when is_list(statuses) do
    Enum.find(statuses, &(&1.id == requested_id))
  end

  defp requested_status(_snapshot, _requested_id), do: nil

  defp status_state(status) when is_map(status), do: Map.get(status, :state)
  defp status_state(_status), do: nil

  defp status_value(status, key) when is_map(status), do: Map.get(status, key)
  defp status_value(_status, _key), do: nil

  defp maybe_load_cursors(_config, %{cursors_loaded?: true} = state), do: state

  defp maybe_load_cursors(%Config{} = config, state) do
    case config |> Config.storage_volumes() |> VolumeWriteState.load_latest() do
      {:ok, %{cursors: cursors}} when is_map(cursors) ->
        %{state | cursors: cursors, cursors_loaded?: true}

      _other ->
        %{state | cursors_loaded?: true}
    end
  end

  defp maybe_persist_cursors(_config, _snapshot, {:error, _reason}, cursors, state) do
    %{state | cursors: cursors}
  end

  defp maybe_persist_cursors(_config, _snapshot, {:ok, _volume, _status}, cursors, state) do
    maybe_persist_cursors(cursors, state)
  end

  defp maybe_persist_cursors(cursors, state) do
    if cursors != state.cursors do
      state
      |> Map.merge(%{cursors: cursors, cursors_dirty?: true})
      |> schedule_cursor_persist()
    else
      state
    end
  end

  defp schedule_cursor_persist(state) do
    case cursor_persist_interval_ms() do
      0 ->
        flush_cursor_persist(state)

      delay_ms ->
        case Map.get(state, :cursor_persist_timer_ref) do
          nil ->
            Map.put(
              state,
              :cursor_persist_timer_ref,
              Process.send_after(self(), :persist_cursors, delay_ms)
            )

          _timer_ref ->
            state
        end
    end
  end

  defp flush_cursor_persist(state) do
    state = cancel_cursor_persist_timer(state)

    cond do
      not Map.get(state, :cursors_dirty?, false) ->
        state

      Map.get(state, :cursor_persist_task_ref) ->
        state

      true ->
        start_cursor_persist_task(state)
    end
  end

  defp cursor_persist_context(state) do
    config = Store.get()
    snapshot = Map.get(state, :target_snapshot) || Map.get(state, :snapshot)
    volumes = write_state_volumes(config, snapshot)
    {:ok, volumes, Map.get(state, :cursors, %{})}
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp start_cursor_persist_task(state) do
    case cursor_persist_context(state) do
      {:ok, volumes, cursors} ->
        parent = self()

        # Cursor files are only a restart recovery hint for round-robin state.
        # The GenServer keeps the authoritative in-memory cursor and must not
        # wait on tmp-write/rename when archive disks are under metadata load.
        pid =
          spawn(fn ->
            result = persist_cursors(volumes, cursors)
            send(parent, {:cursor_persist_done, self(), result})
          end)

        Map.merge(state, %{
          cursors_dirty?: false,
          cursor_persist_task_pid: pid,
          cursor_persist_task_ref: Process.monitor(pid)
        })

      :error ->
        state
    end
  end

  defp finish_cursor_persist_task(state) do
    state
    |> cancel_cursor_persist_down()
    |> clear_cursor_persist_task()
  end

  defp clear_cursor_persist_task(state) do
    Map.merge(state, %{cursor_persist_task_pid: nil, cursor_persist_task_ref: nil})
  end

  defp cancel_cursor_persist_down(%{cursor_persist_task_ref: nil} = state), do: state

  defp cancel_cursor_persist_down(state) do
    _ = Process.demonitor(state.cursor_persist_task_ref, [:flush])
    state
  end

  defp maybe_schedule_dirty_cursor_persist(%{cursors_dirty?: true} = state),
    do: schedule_cursor_persist(state)

  defp maybe_schedule_dirty_cursor_persist(state), do: state

  defp maybe_log_cursor_persist_result(state, :ok), do: state

  defp maybe_log_cursor_persist_result(state, {:error, errors}) do
    Logger.warning("Storage write state persist failed: #{inspect(errors)}")
    state
  end

  defp maybe_log_cursor_persist_result(state, other) do
    Logger.warning("Storage write state persist failed: #{inspect(other)}")
    state
  end

  defp maybe_log_cursor_persist_down(state, :normal), do: state

  defp maybe_log_cursor_persist_down(state, reason) do
    Logger.warning("Storage write state persist worker exited: #{inspect(reason)}")
    state
  end

  defp cancel_cursor_persist_timer(state) do
    case Map.get(state, :cursor_persist_timer_ref) do
      nil ->
        state

      timer_ref ->
        _ = Process.cancel_timer(timer_ref)
        Map.put(state, :cursor_persist_timer_ref, nil)
    end
  end

  defp cursor_persist_interval_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_volume_cursor_persist_interval_ms,
      @default_cursor_persist_interval_ms
    )
    |> normalize_cursor_persist_interval_ms()
  end

  defp normalize_cursor_persist_interval_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_cursor_persist_interval_ms(_value), do: @default_cursor_persist_interval_ms

  defp persist_cursors(volumes, cursors) when is_list(volumes) do
    case VolumeWriteState.save_all(volumes, cursors,
           assume_state_dir_exists: true,
           compression_level: 0
         ) do
      :ok ->
        :ok

      {:error, _errors} = error ->
        error
    end
  end

  defp write_state_volumes(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
    statuses_by_id = Map.new(statuses, &{&1.id, &1})

    config
    |> Config.storage_volumes()
    |> Enum.filter(fn %Volume{id: id} ->
      match?(%{writable: true}, Map.get(statuses_by_id, id))
    end)
  end

  defp write_state_volumes(%Config{} = config, _snapshot) do
    config
    |> Config.storage_volumes()
    |> Enum.filter(&(&1.enabled and &1.writable))
  end

  defp recover_cursor_from_latest_entry(config, snapshot, policy, key, camera_name, cursors) do
    with %{volume_id: volume_id} <-
           CatalogReader.latest_entry(config, camera_name, status_snapshot: snapshot),
         cursor when not is_nil(cursor) <-
           cursor_value_for_volume(config, snapshot, policy, volume_id) do
      Map.put(cursors, key, cursor)
    else
      _other -> cursors
    end
  end

  defp cursor_value_for_volume(
         config,
         snapshot,
         %WritePolicy{type: "weighted_round_robin"},
         volume_id
       ) do
    config
    |> writable_candidates(snapshot)
    |> weighted_ids()
    |> Enum.with_index()
    |> Enum.filter(fn {id, _index} -> id == volume_id end)
    |> List.last()
    |> case do
      {_id, index} -> index
      nil -> nil
    end
  end

  defp cursor_value_for_volume(_config, _snapshot, _policy, volume_id), do: volume_id

  defp choose_candidate_from_picker(%{candidates: []}, _policy, _key, _cursors), do: nil

  defp choose_candidate_from_picker(picker, %WritePolicy{type: "single"} = policy, _key, _cursors) do
    candidate_with_cursor(by_id(picker, policy.volume_id) || Map.get(picker, :fallback))
  end

  defp choose_candidate_from_picker(
         picker,
         %WritePolicy{type: "least_used"},
         _key,
         _cursors
       ) do
    candidate_with_cursor(Map.get(picker, :least_used) || Map.get(picker, :fallback))
  end

  defp choose_candidate_from_picker(
         picker,
         %WritePolicy{type: "round_robin"},
         key,
         cursors
       ) do
    candidate_with_cursor(
      round_robin_candidate(picker, key, cursors) || Map.get(picker, :fallback)
    )
  end

  defp choose_candidate_from_picker(
         picker,
         %WritePolicy{type: "weighted_round_robin"} = policy,
         key,
         cursors
       ) do
    weighted_round_robin_candidate(picker, key, cursors) ||
      candidate_with_cursor(Map.get(picker, :fallback) || fallback_candidate([], policy))
  end

  defp choose_candidate_from_picker(picker, _policy, _key, _cursors) do
    candidate_with_cursor(Map.get(picker, :fallback))
  end

  defp fallback_candidate([], _policy), do: nil

  defp fallback_candidate(candidates, %WritePolicy{fallback: "least_used"}),
    do: least_used_candidate(candidates)

  defp fallback_candidate([{_volume, _status} = candidate | _rest], _policy), do: candidate

  defp by_id(%{candidates_by_id: candidates_by_id}, volume_id) when is_binary(volume_id),
    do: Map.get(candidates_by_id, volume_id)

  defp by_id(candidates, volume_id) when is_binary(volume_id) do
    Enum.find(candidates, fn {%Volume{id: id}, _status} -> id == volume_id end)
  end

  defp by_id(_candidates, _volume_id), do: nil

  defp least_used_candidate(candidates) do
    Enum.min_by(
      candidates,
      fn {_volume, status} ->
        {
          status.usedPercent || 0,
          -1 * (status.freeBytes || 0)
        }
      end,
      fn -> nil end
    )
  end

  defp round_robin_candidate(candidates, key, cursors) when is_list(candidates) do
    candidates
    |> Enum.map(fn {%Volume{id: id}, _status} -> id end)
    |> next_id(Map.get(cursors, key))
    |> then(&by_id(candidates, &1))
  end

  defp round_robin_candidate(%{ids: ids, ids_count: count} = picker, key, cursors) do
    with true <- count > 0,
         next_index <- next_cursor_index(ids, count, Map.get(cursors, key)),
         id <- elem(ids, next_index),
         {%Volume{}, _status} = candidate <- by_id(picker, id) do
      candidate
    else
      _other -> nil
    end
  end

  defp weighted_round_robin_candidate(candidates, key, cursors) when is_list(candidates) do
    weighted =
      candidates
      |> weighted_ids()
      |> Enum.with_index()

    case weighted do
      [] ->
        nil

      _weighted ->
        next_index =
          case Map.get(cursors, key) do
            index when is_integer(index) -> rem(index + 1, length(weighted))
            _other -> 0
          end

        {id, ^next_index} = Enum.at(weighted, next_index)

        case by_id(candidates, id) do
          {%Volume{} = volume, status} -> {volume, status, next_index}
          nil -> nil
        end
    end
  end

  defp weighted_round_robin_candidate(
         %{weighted_ids: weighted_ids, weighted_ids_count: count} = picker,
         key,
         cursors
       ) do
    with true <- count > 0,
         next_index <- next_cursor_index(weighted_ids, count, Map.get(cursors, key)),
         id <- elem(weighted_ids, next_index),
         {%Volume{} = volume, status} <- by_id(picker, id) do
      {volume, status, next_index}
    else
      _other -> nil
    end
  end

  defp candidate_with_cursor({%Volume{} = volume, status}), do: {volume, status, volume.id}
  defp candidate_with_cursor(nil), do: nil

  defp weighted_ids(candidates) do
    Enum.flat_map(candidates, fn {%Volume{id: id, weight: weight}, _status} ->
      List.duplicate(id, normalized_weight(weight))
    end)
  end

  defp next_id([], _previous_id), do: nil

  defp next_id(ids, previous_id) do
    case Enum.find_index(ids, &(&1 == previous_id)) do
      nil -> List.first(ids)
      index -> Enum.at(ids, rem(index + 1, length(ids)))
    end
  end

  defp next_cursor_index(ids, count, previous_id) when is_binary(previous_id) do
    0..(count - 1)
    |> Enum.find(&(elem(ids, &1) == previous_id))
    |> case do
      nil -> 0
      index -> rem(index + 1, count)
    end
  end

  defp next_cursor_index(_ids, count, previous_index) when is_integer(previous_index),
    do: rem(previous_index + 1, count)

  defp next_cursor_index(_ids, _count, _previous), do: 0

  defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight
  defp normalized_weight(_weight), do: 1

  defp cursor_key(%WritePolicy{scope: scope}, camera_name)
       when scope in ["camera", "camera_segment"] and is_binary(camera_name) do
    {:camera, camera_name}
  end

  defp cursor_key(_policy, _camera_name), do: :global

  defp call_or_direct(message, fallback) do
    case Process.whereis(__MODULE__) do
      nil -> fallback.()
      pid -> GenServer.call(pid, message)
    end
  catch
    :exit, _reason -> fallback.()
  end
end
