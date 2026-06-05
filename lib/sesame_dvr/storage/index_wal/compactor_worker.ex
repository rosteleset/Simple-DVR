defmodule SesameDvr.Storage.IndexWal.CompactorWorker do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Retention.DeleteQueue

  @default_interval_ms 60_000
  @default_initial_delay_ms 60_000
  @default_call_timeout_ms 60_000
  @default_pressure_interval_ms 30_000
  @default_max_delete_queue_pending 1_000
  @default_resume_delete_queue_pending 250
  @default_delete_queue_stats_timeout_ms 500
  @default_max_pressure_wal_backlog_bytes 128 * 1024 * 1024
  @default_wal_stats_timeout_ms 500
  @default_refresh_overlay_timeout_ms 60_000
  @default_max_mutations 10_000
  @default_max_hours 5
  @default_max_delete_hours 50
  @default_max_cameras 5
  # Full-load live nodes can block hot WAL appends when restart falls back to
  # broad compaction plus trim. Keep defaults conservative; use env/runtime
  # overrides for explicit maintenance windows.
  @default_max_shards 2
  @materialized_total_fields [
    {:deleted_hours, :deletedHours},
    {:upserted_hours, :upsertedHours},
    {:saved_hour_indexes, :savedHourIndexes},
    {:upserted_cameras, :upsertedCameras},
    {:deleted_cameras, :deletedCameras},
    {:saved_volume_indexes, :savedVolumeIndexes},
    {:snapshot_covered_hour_indexes, :snapshotCoveredHourIndexes},
    {:snapshot_covered_camera_indexes, :snapshotCoveredCameraIndexes},
    {:snapshot_covered_hierarchy_indexes, :snapshotCoveredHierarchyIndexes},
    {:refreshed_preview_hours, :refreshedPreviewHours},
    {:materialized_timelapse_hours, :materializedTimelapseHours},
    {:scan_backed_timelapse_hours, :scanBackedTimelapseHours},
    {:written_bytes, :writtenBytes}
  ]

  def child_spec(opts) do
    %{
      id: Keyword.get(opts, :name, __MODULE__),
      start: {__MODULE__, :start_link, [opts]}
    }
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def stats(server \\ __MODULE__, timeout \\ 5_000) do
    GenServer.call(server, :stats, timeout)
  end

  def run_once(server \\ __MODULE__, timeout \\ @default_call_timeout_ms) do
    GenServer.call(server, :run_once, timeout)
  end

  @impl true
  def init(opts) do
    max_delete_queue_pending =
      option_int(
        opts,
        :max_delete_queue_pending,
        env_int(:max_delete_queue_pending, @default_max_delete_queue_pending)
      )

    resume_delete_queue_pending =
      opts
      |> option_int(
        :resume_delete_queue_pending,
        env_int(:resume_delete_queue_pending, @default_resume_delete_queue_pending)
      )
      |> min(max_delete_queue_pending)

    state = %{
      root: Keyword.get(opts, :root, default_root()),
      interval_ms: option_int(opts, :interval_ms, env_int(:interval_ms, @default_interval_ms)),
      initial_delay_ms:
        option_int(opts, :initial_delay_ms, env_int(:initial_delay_ms, @default_initial_delay_ms)),
      max_mutations:
        option_int(opts, :max_mutations, env_int(:max_mutations, @default_max_mutations)),
      max_hours: option_int(opts, :max_hours, env_int(:max_hours, @default_max_hours)),
      max_delete_hours:
        option_int(
          opts,
          :max_delete_hours,
          env_int(:max_delete_hours, @default_max_delete_hours)
        ),
      max_cameras: option_int(opts, :max_cameras, env_int(:max_cameras, @default_max_cameras)),
      max_shards: option_int(opts, :max_shards, env_int(:max_shards, @default_max_shards)),
      max_wall_ms: option_int(opts, :max_wall_ms, env_int(:max_wall_ms, 0)),
      max_written_bytes: option_int(opts, :max_written_bytes, env_int(:max_written_bytes, 0)),
      max_pressure_wal_backlog_bytes:
        option_int(
          opts,
          :max_pressure_wal_backlog_bytes,
          env_int(
            :max_pressure_wal_backlog_bytes,
            @default_max_pressure_wal_backlog_bytes
          )
        ),
      max_overlay_heap_bytes:
        option_int(opts, :max_overlay_heap_bytes, env_int(:max_overlay_heap_bytes, 0)),
      max_replay_record_bytes:
        option_int(opts, :max_replay_record_bytes, env_int(:max_replay_record_bytes, 0)),
      checkpoint: Keyword.get(opts, :checkpoint, true),
      wal_name: Keyword.get(opts, :wal_name, IndexWal),
      refresh_overlay?: option_bool(opts, :refresh_overlay, env_bool(:refresh_overlay, true)),
      refresh_overlay_timeout_ms:
        option_int(
          opts,
          :refresh_overlay_timeout_ms,
          env_int(:refresh_overlay_timeout_ms, @default_refresh_overlay_timeout_ms)
        ),
      skip_empty?: option_bool(opts, :skip_empty, env_bool(:skip_empty, true)),
      wal_stats_timeout_ms:
        option_int(
          opts,
          :wal_stats_timeout_ms,
          env_int(:wal_stats_timeout_ms, @default_wal_stats_timeout_ms)
        ),
      trim_wal?: option_bool(opts, :trim_wal, env_bool(:trim_wal, false)),
      trim_min_bytes:
        option_int(opts, :trim_min_bytes, env_int(:trim_min_bytes, 64 * 1024 * 1024)),
      trim_timeout_ms: option_int(opts, :trim_timeout_ms, env_int(:trim_timeout_ms, 60_000)),
      pressure_interval_ms:
        option_int(
          opts,
          :pressure_interval_ms,
          env_int(:pressure_interval_ms, @default_pressure_interval_ms)
        ),
      max_delete_queue_pending: max_delete_queue_pending,
      resume_delete_queue_pending: resume_delete_queue_pending,
      delete_queue_stats_timeout_ms:
        option_int(
          opts,
          :delete_queue_stats_timeout_ms,
          env_int(:delete_queue_stats_timeout_ms, @default_delete_queue_stats_timeout_ms)
        ),
      pressure_check_fun: Keyword.get(opts, :pressure_check_fun),
      auto?: Keyword.get(opts, :auto, true),
      running?: false,
      pressure_active?: false,
      current_ref: nil,
      monitor_ref: nil,
      runs: 0,
      failures: 0,
      skipped_ticks: 0,
      empty_skips: 0,
      pressure_skips: 0,
      trim_failures: 0,
      refresh_failures: 0,
      last_result: nil,
      last_trim_result: nil,
      last_refresh_result: nil,
      last_error: nil,
      last_wal_backlog: nil,
      materialized_totals: empty_materialized_totals(),
      last_empty_at_ms: nil,
      last_pressure: nil,
      last_pressure_at_ms: nil,
      last_duration_ms: nil,
      last_started_at_ms: nil,
      last_finished_at_ms: nil
    }

    if state.auto?, do: schedule_tick(state.initial_delay_ms)

    {:ok, state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, stats_payload(state), state}
  end

  def handle_call(:run_once, _from, %{running?: true} = state) do
    {:reply, {:error, :already_running}, state}
  end

  def handle_call(:run_once, _from, state) do
    {reply, state} = run_compaction_sync(state)
    {:reply, reply, state}
  end

  @impl true
  def handle_info(:tick, %{running?: true} = state) do
    schedule_tick(state.interval_ms)
    {:noreply, %{state | skipped_ticks: state.skipped_ticks + 1}}
  end

  def handle_info(:tick, state) do
    case wal_backlog_status(state) do
      {:empty, backlog} ->
        schedule_tick(state.interval_ms)
        {:noreply, mark_empty_skip(state, backlog)}

      {:pending, backlog} ->
        state
        |> Map.put(:last_wal_backlog, backlog)
        |> maybe_start_auto_compaction()

      :unknown ->
        maybe_start_auto_compaction(state)
    end
  end

  def handle_info({:compaction_done, ref, result}, %{current_ref: ref} = state) do
    if state.monitor_ref, do: Process.demonitor(state.monitor_ref, [:flush])

    {:noreply,
     state
     |> Map.merge(%{running?: false, current_ref: nil, monitor_ref: nil})
     |> apply_run_result(result)}
  end

  def handle_info({:compaction_done, _ref, _result}, state), do: {:noreply, state}

  def handle_info(
        {:DOWN, monitor_ref, :process, _pid, reason},
        %{monitor_ref: monitor_ref} = state
      ) do
    state =
      state
      |> Map.merge(%{running?: false, current_ref: nil, monitor_ref: nil})
      |> mark_failure({:task_down, reason}, nil)

    {:noreply, state}
  end

  def handle_info({:DOWN, _monitor_ref, :process, _pid, _reason}, state), do: {:noreply, state}

  defp start_compaction_task(state) do
    parent = self()
    ref = make_ref()
    started_at_ms = System.monotonic_time(:millisecond)

    case Task.start(fn ->
           Process.flag(:priority, :low)
           result = run_compaction(state, started_at_ms)
           send(parent, {:compaction_done, ref, result})
         end) do
      {:ok, pid} ->
        {:ok,
         %{
           state
           | running?: true,
             current_ref: ref,
             monitor_ref: Process.monitor(pid),
             last_started_at_ms: System.system_time(:millisecond)
         }}

      {:error, reason} ->
        {:error, reason, state}
    end
  end

  defp run_compaction_sync(state) do
    started_at_ms = System.monotonic_time(:millisecond)
    state = %{state | last_started_at_ms: System.system_time(:millisecond)}
    result = run_compaction(state, started_at_ms)
    {result_to_reply(result), apply_run_result(state, result)}
  end

  defp run_compaction(state, started_at_ms) do
    result =
      IndexWal.compact_once(state.root,
        max_mutations: state.max_mutations,
        max_hours: state.max_hours,
        max_delete_hours: state.max_delete_hours,
        max_cameras: state.max_cameras,
        max_shards: state.max_shards,
        max_wall_ms: state.max_wall_ms,
        max_written_bytes: state.max_written_bytes,
        max_overlay_heap_bytes: state.max_overlay_heap_bytes,
        max_replay_record_bytes: state.max_replay_record_bytes,
        checkpoint: state.checkpoint
      )
      |> maybe_trim_compacted_wal(state)
      |> maybe_refresh_wal_overlay(state)

    %{result: result, duration_ms: System.monotonic_time(:millisecond) - started_at_ms}
  end

  defp result_to_reply(%{result: result}), do: result

  defp apply_run_result(state, %{result: {:ok, result}, duration_ms: duration_ms}) do
    %{
      state
      | runs: state.runs + 1,
        trim_failures: state.trim_failures + trim_failure_count(result),
        refresh_failures: state.refresh_failures + refresh_failure_count(result),
        last_result: result,
        last_trim_result: Map.get(result, :trim),
        last_refresh_result: Map.get(result, :overlayRefresh),
        last_error: nil,
        materialized_totals:
          merge_materialized_totals(state.materialized_totals, Map.get(result, :materialized)),
        pressure_active?: false,
        last_duration_ms: duration_ms,
        last_finished_at_ms: System.system_time(:millisecond)
    }
  end

  defp apply_run_result(state, %{result: {:error, reason}, duration_ms: duration_ms}) do
    mark_failure(state, reason, duration_ms)
  end

  defp mark_failure(state, reason, duration_ms) do
    %{
      state
      | failures: state.failures + 1,
        last_error: reason,
        last_duration_ms: duration_ms,
        last_finished_at_ms: System.system_time(:millisecond)
    }
  end

  defp stats_payload(state) do
    %{
      running: state.running?,
      root: state.root,
      auto: state.auto?,
      intervalMs: state.interval_ms,
      maxMutations: state.max_mutations,
      maxHours: state.max_hours,
      maxDeleteHours: state.max_delete_hours,
      maxCameras: state.max_cameras,
      maxShards: state.max_shards,
      maxWallMs: state.max_wall_ms,
      maxWrittenBytes: state.max_written_bytes,
      maxOverlayHeapBytes: state.max_overlay_heap_bytes,
      maxReplayRecordBytes: state.max_replay_record_bytes,
      checkpoint: state.checkpoint,
      skipEmpty: state.skip_empty?,
      walStatsTimeoutMs: state.wal_stats_timeout_ms,
      refreshOverlay: state.refresh_overlay?,
      refreshOverlayTimeoutMs: state.refresh_overlay_timeout_ms,
      trimWal: state.trim_wal?,
      trimMinBytes: state.trim_min_bytes,
      trimTimeoutMs: state.trim_timeout_ms,
      runs: state.runs,
      failures: state.failures,
      trimFailures: state.trim_failures,
      refreshFailures: state.refresh_failures,
      skippedTicks: state.skipped_ticks,
      emptySkips: state.empty_skips,
      pressureSkips: state.pressure_skips,
      pressureActive: state.pressure_active?,
      pressureIntervalMs: state.pressure_interval_ms,
      maxDeleteQueuePending: state.max_delete_queue_pending,
      resumeDeleteQueuePending: state.resume_delete_queue_pending,
      maxPressureWalBacklogBytes: state.max_pressure_wal_backlog_bytes,
      deleteQueueStatsTimeoutMs: state.delete_queue_stats_timeout_ms,
      lastResult: json_safe(state.last_result),
      lastTrimResult: json_safe(state.last_trim_result),
      lastRefreshResult: json_safe(state.last_refresh_result),
      lastError: json_safe(state.last_error),
      lastWalBacklog: json_safe(state.last_wal_backlog),
      materializedTotals: state.materialized_totals,
      lastEmptyAtMs: state.last_empty_at_ms,
      lastPressure: state.last_pressure,
      lastPressureAtMs: state.last_pressure_at_ms,
      lastDurationMs: state.last_duration_ms,
      lastStartedAtMs: state.last_started_at_ms,
      lastFinishedAtMs: state.last_finished_at_ms
    }
  end

  defp schedule_tick(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1))
  end

  defp maybe_start_auto_compaction(state) do
    case pressure_status(state) do
      :ok ->
        case start_compaction_task(%{state | pressure_active?: false}) do
          {:ok, state} ->
            schedule_tick(state.interval_ms)
            {:noreply, state}

          {:error, reason, state} ->
            Logger.warning("index WAL compactor failed to start reason=#{inspect(reason)}")
            schedule_tick(state.interval_ms)
            {:noreply, mark_failure(state, {:start_failed, reason}, nil)}
        end

      {:pressure, pressure} ->
        schedule_tick(state.pressure_interval_ms)
        {:noreply, mark_pressure_skip(state, pressure)}
    end
  end

  defp wal_backlog_status(%{skip_empty?: false}), do: :unknown

  defp wal_backlog_status(state) do
    case IndexWal.stats(state.wal_name,
           timeout: state.wal_stats_timeout_ms,
           include_shards: false
         ) do
      %{walBacklog: %{pendingBytes: 0} = backlog} ->
        {:empty, backlog}

      %{walBacklog: %{pendingBytes: pending_bytes} = backlog}
      when is_integer(pending_bytes) and pending_bytes > 0 ->
        {:pending, backlog}

      _other ->
        :unknown
    end
  catch
    :exit, _reason -> :unknown
  end

  defp pressure_status(state), do: pressure_status(state, &DeleteQueue.stats/1)

  defp pressure_status(%{pressure_check_fun: fun} = state, _delete_queue_stats_fun)
       when is_function(fun, 1) do
    state
    |> fun.()
    |> normalize_pressure_status()
  rescue
    error -> {:pressure, %{source: :custom, reason: {:error, Exception.message(error)}}}
  catch
    kind, reason -> {:pressure, %{source: :custom, reason: {kind, reason}}}
  end

  # DeleteQueue pressure protects retention catch-up only while the WAL tail is
  # bounded. Once the tail reaches this cap, compaction must run so we do not
  # trade short CPU relief for unbounded disk growth.
  defp pressure_status(
         %{
           last_wal_backlog: %{pendingBytes: pending_bytes},
           max_pressure_wal_backlog_bytes: max_bytes
         },
         _delete_queue_stats_fun
       )
       when is_integer(pending_bytes) and is_integer(max_bytes) and max_bytes > 0 and
              pending_bytes >= max_bytes,
       do: :ok

  defp pressure_status(%{max_delete_queue_pending: max_pending}, _delete_queue_stats_fun)
       when not is_integer(max_pending) or max_pending <= 0,
       do: :ok

  defp pressure_status(state, delete_queue_stats_fun) do
    state.delete_queue_stats_timeout_ms
    |> delete_queue_stats_fun.()
    |> delete_queue_pressure_status(state)
  end

  defp normalize_pressure_status(:ok), do: :ok
  defp normalize_pressure_status(nil), do: :ok
  defp normalize_pressure_status(false), do: :ok
  defp normalize_pressure_status(true), do: {:pressure, %{source: :custom}}

  defp normalize_pressure_status({:pressure, pressure}) when is_map(pressure),
    do: {:pressure, pressure}

  defp normalize_pressure_status({:pressure, reason}),
    do: {:pressure, %{source: :custom, reason: reason}}

  defp normalize_pressure_status(reason), do: {:pressure, %{source: :custom, reason: reason}}

  defp delete_queue_pressure_status(%{pending: pending} = stats, state)
       when is_integer(pending) do
    cond do
      pending >= state.max_delete_queue_pending ->
        {:pressure, delete_queue_pressure_payload(stats, state, :max_pending)}

      state.pressure_active? and pending > state.resume_delete_queue_pending ->
        {:pressure, delete_queue_pressure_payload(stats, state, :resume_pending)}

      true ->
        :ok
    end
  end

  defp delete_queue_pressure_status(_stats, _state), do: :ok

  defp delete_queue_pressure_payload(stats, state, reason) do
    %{
      source: :delete_queue,
      reason: reason,
      pending: Map.get(stats, :pending),
      running: Map.get(stats, :running),
      stale: Map.get(stats, :stale),
      maxPending: state.max_delete_queue_pending,
      resumePending: state.resume_delete_queue_pending
    }
  end

  defp mark_pressure_skip(state, pressure) do
    %{
      state
      | pressure_active?: true,
        pressure_skips: state.pressure_skips + 1,
        last_pressure: pressure,
        last_pressure_at_ms: System.system_time(:millisecond)
    }
  end

  defp mark_empty_skip(state, backlog) do
    %{
      state
      | pressure_active?: false,
        empty_skips: state.empty_skips + 1,
        last_wal_backlog: backlog,
        last_empty_at_ms: System.system_time(:millisecond)
    }
  end

  if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
    def pressure_status_for_test(state, delete_queue_stats) when is_map(state) do
      pressure_status(state, fn _timeout -> delete_queue_stats end)
    end
  end

  defp default_root do
    Path.join([
      Application.get_env(:sesame_dvr, :dvr_root, "/var/dvr"),
      ".sesame-dvr",
      "index-wal"
    ])
  end

  defp env_int(key, default) do
    env_name =
      key
      |> Atom.to_string()
      |> String.upcase()
      |> then(&"SESAME_DVR_INDEX_WAL_COMPACTOR_#{&1}")

    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, :"index_wal_compactor_#{key}", default)
      value -> value
    end
    |> normalize_int(default)
  end

  defp env_bool(key, default) do
    env_name =
      key
      |> Atom.to_string()
      |> String.upcase()
      |> then(&"SESAME_DVR_INDEX_WAL_COMPACTOR_#{&1}")

    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, :"index_wal_compactor_#{key}", default)
      value -> value
    end
    |> normalize_bool(default)
  end

  defp option_int(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default)
  end

  defp normalize_int(value, _default) when is_integer(value) and value >= 0, do: value

  defp normalize_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed >= 0 -> parsed
      _invalid -> default
    end
  end

  defp normalize_int(_value, default), do: default

  defp option_bool(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_bool(default)
  end

  defp normalize_bool(value, _default)
       when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
       do: true

  defp normalize_bool(value, _default)
       when value in [false, 0, "0", "false", "FALSE", "no", "NO", "off", "OFF"],
       do: false

  defp normalize_bool(_value, default), do: default

  defp empty_materialized_totals do
    Map.new(@materialized_total_fields, fn {_source_key, public_key} -> {public_key, 0} end)
  end

  defp merge_materialized_totals(totals, materialized) when is_map(materialized) do
    Enum.reduce(@materialized_total_fields, totals, fn {source_key, public_key}, acc ->
      delta = non_negative_integer(Map.get(materialized, source_key))
      Map.update(acc, public_key, delta, &(&1 + delta))
    end)
  end

  defp merge_materialized_totals(totals, _materialized), do: totals

  defp non_negative_integer(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_integer(_value), do: 0

  defp maybe_trim_compacted_wal({:ok, %{checkpointed: true} = result}, %{trim_wal?: true} = state) do
    trim_result =
      safe_trim_compacted(state.wal_name,
        min_bytes: state.trim_min_bytes,
        timeout: state.trim_timeout_ms
      )

    {:ok, Map.put(result, :trim, trim_result)}
  end

  defp maybe_trim_compacted_wal(result, _state), do: result

  defp maybe_refresh_wal_overlay(
         {:ok, %{checkpointed: true} = result},
         %{refresh_overlay?: true} = state
       ) do
    refresh_result =
      if truncated_replay?(Map.get(result, :replay)) do
        skipped_overlay_refresh(result.replay)
      else
        safe_refresh_overlay(state.wal_name,
          from_checkpoint: true,
          timeout: state.refresh_overlay_timeout_ms
        )
      end

    {:ok, Map.put(result, :overlayRefresh, refresh_result)}
  end

  defp maybe_refresh_wal_overlay(result, _state), do: result

  defp truncated_replay?(%{truncated: true}), do: true
  defp truncated_replay?(%{compactionKeyBudgetExceeded: true}), do: true
  defp truncated_replay?(_replay), do: false

  defp skipped_overlay_refresh(replay) do
    # Bounded compaction deliberately checkpoints a small WAL prefix. Refreshing the
    # overlay from that checkpoint after every truncated pass replays the full
    # remaining tail inside the WAL GenServer and can block hot-path calls.
    %{
      skipped: true,
      reason: :truncated_replay,
      replay:
        Map.take(replay, [
          :truncated,
          :compactionKeyBudgetExceeded,
          :tailBytes,
          :mutations,
          :bytes,
          :checkpointedShards,
          :compactionHourKeys,
          :compactionCameraKeys,
          :maxCompactionHourKeys,
          :maxCompactionCameraKeys,
          :rejectedCompactionKey
        ])
    }
  end

  defp safe_trim_compacted(wal_name, opts) do
    case IndexWal.trim_compacted(wal_name, opts) do
      {:ok, result} -> result
      {:error, reason} -> safe_error(reason)
    end
  catch
    :exit, reason -> safe_error({:exit, reason})
  end

  defp safe_refresh_overlay(wal_name, opts) do
    case IndexWal.refresh_overlay(wal_name, opts) do
      {:ok, result} -> result
      {:error, reason} -> safe_error(reason)
    end
  catch
    :exit, reason -> safe_error({:exit, reason})
  end

  defp safe_error(reason), do: %{error: inspect(reason)}

  defp json_safe(value) when is_map(value) do
    Map.new(value, fn {key, value} -> {key, json_safe(value)} end)
  end

  defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)
  defp json_safe(value) when is_tuple(value), do: inspect(value)
  defp json_safe(value), do: value

  defp trim_failure_count(%{trim: %{error: _reason}}), do: 1
  defp trim_failure_count(_result), do: 0

  defp refresh_failure_count(%{overlayRefresh: %{error: _reason}}), do: 1
  defp refresh_failure_count(_result), do: 0
end
