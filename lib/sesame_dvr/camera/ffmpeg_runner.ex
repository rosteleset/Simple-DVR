defmodule SesameDvr.Camera.FFmpegRunner do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFmpegStartGate
  alias SesameDvr.Camera.FFprobe
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.Ingest.Producer
  alias SesameDvr.Ingest.SourceCandidates
  alias SesameDvr.LogRedactor
  alias SesameDvr.Names

  @signal_poll_ms 100
  @health_check_ms 10_000
  @max_partial_log_bytes 4_000
  @hibernate_after_ms 5_000
  @max_last_args 80
  @max_arg_bytes 512
  @max_logged_args 24
  @max_logged_arg_bytes 160
  @restart_backoff_max_ms 5 * 60_000
  @restart_jitter_max_ms 30_000
  @restart_success_reset_seconds 120
  @startup_start_jitter_max_ms 15_000
  @startup_fast_restart_window_ms 10 * 60_000
  @startup_restart_base_delay_ms 5_000
  @startup_restart_backoff_max_ms 20_000
  @startup_restart_jitter_max_ms 5_000
  @start_gate_release_check_ms 1_000
  @start_gate_max_hold_ms 10_000
  @compact_memory_threshold_bytes 1_000_000
  @metadata_persist_retry_ms 60_000
  @supervisor_shutdown_ms 15_000
  @source_recovery_probe_ms 60_000
  @source_recovery_probe_timeout_ms 10_000
  @startup_ffprobe_timeout_ms 15_000
  @startup_ffprobe_retry_ms 5_000
  @default_source_failover_input_absent_ms 10_000
  @default_source_failover_video_absent_ms 20_000

  def child_spec(%Camera{} = camera) do
    %{
      id: {__MODULE__, camera.name},
      start: {__MODULE__, :start_link, [camera]},
      restart: :permanent,
      shutdown: @supervisor_shutdown_ms,
      type: :worker
    }
  end

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera,
      name: Names.ffmpeg_runner(camera.name),
      hibernate_after: @hibernate_after_ms
    )
  end

  def status(camera_name) when is_binary(camera_name) do
    try do
      case Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera_name}) do
        [{pid, _value}] -> {:ok, GenServer.call(pid, :status, 500)}
        [] -> {:error, :not_found}
      end
    catch
      :exit, reason -> {:error, reason}
    end
  end

  def restart(camera_name, reason) when is_binary(camera_name) do
    case Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera_name}) do
      [{pid, _value}] -> GenServer.cast(pid, {:restart, reason})
      [] -> {:error, :not_found}
    end
  end

  def request_stop(camera_name) when is_binary(camera_name) do
    case Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera_name}) do
      [{pid, _value}] ->
        GenServer.cast(pid, :request_stop)
        :ok

      [] ->
        {:error, :not_found}
    end
  end

  @impl true
  def init(%Camera{} = camera) do
    Process.flag(:trap_exit, true)
    Process.flag(:fullsweep_after, 10)

    config = Store.get()
    recording_enabled = RuntimeState.runtime_enabled?(camera.name, camera.enabled)
    runner_started_at_ms = System.monotonic_time(:millisecond)

    startup_timer =
      if recording_enabled do
        Process.send_after(self(), :start_ffmpeg, startup_start_jitter_ms(camera))
      end

    schedule_health_check()

    state = %{
      camera: camera,
      recording_enabled: recording_enabled,
      producer_module: Producer.module(config, camera),
      producer_handle: nil,
      port: nil,
      os_pid: nil,
      ffmpeg_started_at_unix: nil,
      runner_started_at_ms: runner_started_at_ms,
      restart_timer: startup_timer,
      start_gate_ref: nil,
      start_gate_granted_at_ms: nil,
      start_gate_release_timer: nil,
      restart_failures: 0,
      restart_delay_ms: config.ffmpeg_restart_delay_ms,
      camera_stop_timeout_ms: config.camera_stop_timeout_ms,
      stopping_for_restart: false,
      stop_requested: false,
      last_args: [],
      last_producer_failure_reason: nil,
      last_producer_failure_at_unix: nil,
      log_partial: "",
      metadata_persisted: false,
      metadata_persist_attempt_ms: nil,
      source_failover_index: 0,
      last_source_failover_reason: nil,
      last_source_failover_at_unix: nil,
      source_recovery_probe_ref: nil,
      source_recovery_probe_started_at_ms: nil,
      last_source_recovery_probe_at_ms: nil,
      startup_ffprobe_ref: nil,
      startup_ffprobe_source_key: nil,
      startup_ffprobe_started_at_ms: nil,
      startup_ffprobe_completed_sources: MapSet.new(),
      source_health: initial_source_health(0)
    }

    publish_runtime_status(state)
    {:ok, state, :hibernate}
  end

  @impl true
  def handle_call(:status, _from, state) do
    status = runtime_status(state)
    publish_runtime_status(state, status)
    reply_status(status, state)
  end

  @impl true
  def handle_info(:start_ffmpeg, state) do
    maybe_start_ffmpeg(state, :reserve_start_slot)
  end

  @impl true
  def handle_info({:ffmpeg_start_gate_granted, ref}, %{start_gate_ref: ref} = state) do
    state =
      state
      |> Map.put(:start_gate_granted_at_ms, System.monotonic_time(:millisecond))
      |> Map.put(:start_gate_release_timer, nil)

    maybe_start_ffmpeg(state, {:reserved_start_slot, ref})
  end

  def handle_info({:ffmpeg_start_gate_granted, ref}, state) do
    FFmpegStartGate.release(ref)
    {:noreply, state}
  end

  @impl true
  def handle_info({:ffmpeg_start_gate_release_check, ref}, %{start_gate_ref: ref} = state) do
    state = %{state | start_gate_release_timer: nil}

    if start_gate_release_ready?(state) do
      noreply(release_start_gate(state), :hibernate)
    else
      noreply(schedule_start_gate_release_check(state))
    end
  end

  def handle_info({:ffmpeg_start_gate_release_check, _ref}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:health_check, state) do
    state =
      state
      |> refresh_runtime_state()
      |> maybe_failover_unhealthy_source()
      |> recover_missing_ffmpeg()
      |> maybe_probe_primary_recovery()
      |> maybe_persist_runtime_metadata()

    schedule_health_check()
    noreply(state)
  end

  @impl true
  def handle_info({ref, {:source_recovery_probe, result}}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])

    state =
      state
      |> Map.put(:source_recovery_probe_ref, nil)
      |> Map.put(:source_recovery_probe_started_at_ms, nil)
      |> maybe_switch_to_recovered_source(result)

    {:noreply, state}
  end

  @impl true
  def handle_info({ref, {:startup_ffprobe, result}}, %{startup_ffprobe_ref: ref} = state)
      when is_reference(ref) do
    Process.demonitor(ref, [:flush])

    state =
      state
      |> Map.put(:startup_ffprobe_ref, nil)
      |> Map.put(:startup_ffprobe_started_at_ms, nil)

    state =
      if ffprobe_ok?(result) do
        state
        |> mark_startup_ffprobe_complete()
        |> put_producer_failure(nil)
      else
        reason = startup_ffprobe_failure_reason(result)

        state
        |> put_producer_failure("ffprobe preflight failed: #{reason}")
        |> schedule_restart_after_source_failure("ffprobe preflight failed: #{reason}")
      end

    if ffprobe_ok?(result), do: send(self(), :start_ffmpeg)
    noreply(state, :hibernate)
  end

  def handle_info({ref, {:startup_ffprobe, _result}}, state) when is_reference(ref) do
    {:noreply, state}
  end

  @impl true
  def handle_info(
        {:DOWN, ref, :process, _pid, _reason},
        %{startup_ffprobe_ref: ref} = state
      ) do
    state =
      state
      |> Map.put(:startup_ffprobe_ref, nil)
      |> Map.put(:startup_ffprobe_started_at_ms, nil)
      |> put_producer_failure("ffprobe preflight task stopped")
      |> schedule_restart_after_source_failure("ffprobe preflight task stopped")

    noreply(state, :hibernate)
  end

  def handle_info(
        {:DOWN, ref, :process, _pid, _reason},
        %{source_recovery_probe_ref: ref} = state
      ) do
    {:noreply,
     state
     |> Map.put(:source_recovery_probe_ref, nil)
     |> Map.put(:source_recovery_probe_started_at_ms, nil)}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  @impl true
  def handle_info({port, {:data, data}}, %{port: port} = state) do
    {:noreply, capture_ffmpeg_output(data, state)}
  end

  @impl true
  def handle_info({_port, {:data, _data}}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    noreply(restart_after_exit(state, "exit status #{status}"))
  end

  @impl true
  def handle_info({_port, {:exit_status, _status}}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:EXIT, port, reason}, %{port: port} = state) do
    noreply(restart_after_exit(state, "port exit #{inspect(reason)}"))
  end

  @impl true
  def handle_info({:EXIT, _port, _reason}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({[:alias | _ref], :dropped}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  defp maybe_start_ffmpeg(state, start_slot) do
    state = refresh_runtime_state(state)
    config = Store.get()

    cond do
      not state.recording_enabled ->
        noreply(
          state
          |> release_start_gate()
          |> Map.put(:restart_timer, nil)
          |> Map.put(:stopping_for_restart, false)
          |> Map.delete(:silent_looped_video_file_restart)
        )

      Map.get(state, :stopping_for_restart) == true and producer_alive?(state) ->
        timer = Process.send_after(self(), :start_ffmpeg, @signal_poll_ms)

        state
        |> release_start_gate()
        |> Map.put(:restart_timer, timer)
        |> noreply()

      producer_alive?(state) ->
        state
        |> release_start_gate()
        |> Map.put(:restart_timer, nil)
        |> Map.delete(:silent_looped_video_file_restart)
        |> noreply()

      true ->
        state = Map.put(state, :stopping_for_restart, false)

        case maybe_startup_ffprobe(state) do
          {:ready, state} ->
            maybe_reserve_start_slot(config, state, start_slot)

          {:wait, state} ->
            state
            |> release_start_gate()
            |> noreply(:hibernate)
        end
    end
  end

  defp maybe_startup_ffprobe(state) do
    camera = active_source_camera(state)
    source_key = startup_ffprobe_source_key(camera)

    cond do
      not startup_ffprobe_probeable?(camera) ->
        {:ready, mark_startup_ffprobe_complete(state, source_key)}

      startup_ffprobe_complete?(state, source_key) ->
        {:ready, state}

      is_reference(Map.get(state, :startup_ffprobe_ref)) ->
        {:wait, state}

      true ->
        start_startup_ffprobe(state, camera, source_key)
    end
  end

  defp start_startup_ffprobe(state, %Camera{} = camera, source_key) do
    opts = [timeout_ms: @startup_ffprobe_timeout_ms, min_interval_ms: 0]

    case startup_ffprobe_start(camera, opts) do
      {:ok, ref} when is_reference(ref) ->
        if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

        {:wait,
         state
         |> Map.put(:startup_ffprobe_ref, ref)
         |> Map.put(:startup_ffprobe_source_key, source_key)
         |> Map.put(:startup_ffprobe_started_at_ms, System.monotonic_time(:millisecond))
         |> Map.put(:restart_timer, nil)}

      {:skip, reason} when reason in [:running, :busy] ->
        if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

        timer =
          Process.send_after(
            self(),
            :start_ffmpeg,
            startup_ffprobe_retry_delay_ms(state, reason)
          )

        {:wait,
         state
         |> Map.put(:restart_timer, timer)
         |> put_producer_failure("ffprobe preflight #{reason}")}

      {:skip, :recent} ->
        {:ready, mark_startup_ffprobe_complete(state, source_key)}

      {:skip, reason} ->
        reason = "ffprobe preflight #{reason}"

        {:wait,
         state
         |> put_producer_failure(reason)
         |> schedule_restart_after_source_failure(reason)}
    end
  end

  defp startup_ffprobe_start(%Camera{} = camera, opts) do
    case Application.get_env(:sesame_dvr, :startup_ffprobe_start_fun) do
      fun when is_function(fun, 2) -> fun.(camera, opts)
      _other -> FFprobe.start_result_task(camera, opts, :startup_ffprobe)
    end
  end

  defp startup_ffprobe_retry_delay_ms(state, reason) do
    base_ms =
      case reason do
        :busy -> @startup_ffprobe_retry_ms
        :running -> div(@startup_ffprobe_retry_ms, 2)
        _other -> @startup_ffprobe_retry_ms
      end

    base_ms + rem(:erlang.phash2({state.camera.name, System.monotonic_time()}), base_ms)
  end

  defp startup_ffprobe_probeable?(%Camera{source_type: source_type})
       when source_type in ["push", "image", "multi_bitrate_hls"],
       do: false

  defp startup_ffprobe_probeable?(%Camera{source: source})
       when is_binary(source) and source != "",
       do: true

  defp startup_ffprobe_probeable?(%Camera{}), do: false

  defp startup_ffprobe_source_key(%Camera{source_type: source_type, source: source}) do
    {source_type || "unknown", source}
  end

  defp startup_ffprobe_complete?(state, source_key) do
    state
    |> Map.get(:startup_ffprobe_completed_sources, MapSet.new())
    |> MapSet.member?(source_key)
  end

  defp mark_startup_ffprobe_complete(state) do
    case Map.get(state, :startup_ffprobe_source_key) do
      nil -> state
      source_key -> mark_startup_ffprobe_complete(state, source_key)
    end
  end

  defp mark_startup_ffprobe_complete(state, source_key) do
    completed =
      state
      |> Map.get(:startup_ffprobe_completed_sources, MapSet.new())
      |> MapSet.put(source_key)

    state
    |> Map.put(:startup_ffprobe_completed_sources, completed)
    |> Map.put(:startup_ffprobe_source_key, source_key)
  end

  defp startup_ffprobe_failure_reason(%{error: error}) when is_binary(error), do: error
  defp startup_ffprobe_failure_reason(%{"error" => error}) when is_binary(error), do: error
  defp startup_ffprobe_failure_reason(result), do: inspect(result)

  defp maybe_reserve_start_slot(_config, state, :reserve_start_slot) do
    case Map.get(state, :start_gate_ref) do
      ref when is_reference(ref) ->
        noreply(state)

      _other ->
        ref = FFmpegStartGate.request(state.camera.name)

        state
        |> Map.put(:start_gate_ref, ref)
        |> Map.put(:start_gate_granted_at_ms, nil)
        |> Map.put(:restart_timer, nil)
        |> noreply()
    end
  end

  defp maybe_reserve_start_slot(config, state, {:reserved_start_slot, ref}) do
    do_start_ffmpeg(config, state, ref)
  end

  defp do_start_ffmpeg(config, state, start_gate_ref) do
    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    camera = active_source_camera(state)
    producer_module = Producer.module(config, camera)
    start_unix = System.system_time(:second)
    silent_loop_restart? = looped_video_file_restart_silent?(state)

    case producer_module.start(config, camera, start_unix) do
      {:ok, producer_handle} ->
        %{port: port, os_pid: os_pid, args: args, started_at_unix: started_at_unix} =
          producer_module.runtime_info(producer_handle)

        last_args = compact_args(args)
        logged_args = logged_args_text(last_args)

        unless silent_loop_restart? do
          Logger.info("Starting #{producer_module.name()} for #{state.camera.name}")
          Logger.debug("Args: #{logged_args}")

          log_event(
            state.camera.name,
            :info,
            "Starting #{producer_module.name()}#{source_failover_log_suffix(state)}"
          )

          log_event(state.camera.name, :debug, "Args: #{logged_args}")
        end

        next_state =
          Map.merge(state, %{
            producer_module: producer_module,
            producer_handle: compact_producer_handle(producer_handle, last_args),
            port: port,
            os_pid: os_pid,
            ffmpeg_started_at_unix: started_at_unix,
            restart_timer: nil,
            stopping_for_restart: false,
            restart_delay_ms: config.ffmpeg_restart_delay_ms,
            camera_stop_timeout_ms: config.camera_stop_timeout_ms,
            last_args: last_args,
            last_producer_failure_reason: nil,
            last_producer_failure_at_unix: nil,
            log_partial: "",
            metadata_persisted: false,
            metadata_persist_attempt_ms: nil,
            source_health: source_health_on_start(state)
          })
          |> Map.delete(:silent_looped_video_file_restart)
          |> maybe_hold_start_gate(start_gate_ref)

        noreply(next_state, :hibernate)

      {:error, :executable_not_found} ->
        Logger.error("#{producer_module.name()} executable not found for #{state.camera.name}")
        log_event(state.camera.name, :error, "#{producer_module.name()} executable not found")

        next_state =
          state
          |> Map.delete(:silent_looped_video_file_restart)
          |> Map.merge(%{
            producer_module: producer_module,
            restart_delay_ms: config.ffmpeg_restart_delay_ms,
            camera_stop_timeout_ms: config.camera_stop_timeout_ms,
            last_producer_failure_reason: "start_failed: executable_not_found",
            last_producer_failure_at_unix: System.system_time(:second)
          })
          |> schedule_restart_after_source_failure("start_failed: executable_not_found")
          |> release_start_gate()

        noreply(next_state, :hibernate)

      {:error, reason} ->
        reason_text = reason |> inspect() |> LogRedactor.redact_text()

        Logger.error(
          "failed to start #{producer_module.name()} producer for #{state.camera.name}: #{reason_text}"
        )

        log_event(
          state.camera.name,
          :error,
          "failed to start #{producer_module.name()} producer: #{reason_text}"
        )

        next_state =
          state
          |> Map.delete(:silent_looped_video_file_restart)
          |> Map.merge(%{
            producer_module: producer_module,
            restart_delay_ms: config.ffmpeg_restart_delay_ms,
            camera_stop_timeout_ms: config.camera_stop_timeout_ms,
            last_producer_failure_reason: "start_failed: #{reason_text}",
            last_producer_failure_at_unix: System.system_time(:second)
          })
          |> schedule_restart_after_source_failure("start_failed: #{reason_text}")
          |> release_start_gate()

        noreply(next_state, :hibernate)
    end
  end

  @impl true
  def handle_cast({:restart, reason}, state) do
    state = refresh_runtime_state(state)

    if state.recording_enabled do
      reason = redacted_reason(reason)
      Logger.warning("#{state.camera.name} ingest producer restart requested: #{reason}")
      log_event(state.camera.name, :warning, "ingest producer restart requested: #{reason}")

      if state.restart_timer, do: Process.cancel_timer(state.restart_timer)
      state = release_start_gate(state)

      next_state =
        case stop_ffmpeg(state) do
          :ok ->
            send(self(), :start_ffmpeg)

            state
            |> Map.put(:port, nil)
            |> Map.put(:os_pid, nil)
            |> Map.put(:producer_handle, nil)
            |> Map.put(:ffmpeg_started_at_unix, nil)
            |> Map.put(:restart_timer, nil)
            |> Map.put(:start_gate_ref, nil)
            |> Map.put(:start_gate_granted_at_ms, nil)
            |> Map.put(:start_gate_release_timer, nil)
            |> Map.put(:stopping_for_restart, false)
            |> Map.put(:metadata_persisted, false)
            |> Map.put(:metadata_persist_attempt_ms, nil)

          {:error, stop_reason} ->
            stop_reason = redacted_reason(stop_reason)

            Logger.warning(
              "#{state.camera.name} ingest producer stop still pending: #{stop_reason}"
            )

            log_event(
              state.camera.name,
              :warning,
              "ingest producer stop still pending: #{stop_reason}"
            )

            timer = Process.send_after(self(), :start_ffmpeg, @signal_poll_ms)

            state
            |> Map.put(:restart_timer, timer)
            |> Map.put(:start_gate_ref, nil)
            |> Map.put(:start_gate_granted_at_ms, nil)
            |> Map.put(:start_gate_release_timer, nil)
            |> Map.put(:stopping_for_restart, true)
            |> Map.put(:metadata_persisted, false)
            |> Map.put(:metadata_persist_attempt_ms, nil)
        end

      noreply(next_state, :hibernate)
    else
      Logger.info("#{state.camera.name} ingest producer restart ignored: recording disabled")
      log_event(state.camera.name, :info, "ingest producer restart ignored: recording disabled")
      noreply(state)
    end
  end

  @impl true
  def handle_cast(:request_stop, state) do
    state =
      state
      |> refresh_runtime_state()
      |> release_start_gate()

    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    _ = request_stop_ffmpeg(state)

    noreply(
      Map.merge(state, %{
        recording_enabled: false,
        restart_timer: nil,
        start_gate_ref: nil,
        start_gate_granted_at_ms: nil,
        start_gate_release_timer: nil,
        stopping_for_restart: false,
        stop_requested: true
      })
    )
  end

  @impl true
  def terminate(_reason, state) do
    release_start_gate(state)
    stop_ffmpeg(state)
    RuntimeState.clear_status(state.camera.name)
    :ok
  end

  defp schedule_restart(state) do
    state = release_start_gate(state)

    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    restart_failures = restart_failures(state) + 1
    DiskFlowMetrics.record_input_retry(state.camera.name)
    backoff_delay_ms = restart_backoff_ms(state, restart_failures)
    jitter_ms = restart_jitter_ms(state, restart_failures, backoff_delay_ms)
    scheduled_delay_ms = backoff_delay_ms + jitter_ms
    timer = Process.send_after(self(), :start_ffmpeg, scheduled_delay_ms)

    if backoff_delay_ms > restart_delay_ms(state) do
      log_event(
        state.camera.name,
        :warning,
        "ingest producer restart backoff: #{scheduled_delay_ms}ms after #{restart_failures} failures (base=#{backoff_delay_ms}ms jitter=#{jitter_ms}ms)"
      )
    end

    state
    |> Map.put(:restart_timer, timer)
    |> Map.put(:restart_failures, restart_failures)
    |> Map.put(:stopping_for_restart, false)
    |> Map.delete(:silent_looped_video_file_restart)
  end

  defp schedule_restart_after_source_failure(state, reason) do
    if looped_video_file_eof?(state, reason) do
      schedule_looped_video_file_restart(state)
    else
      state
      |> note_source_input_absent()
      |> schedule_restart()
    end
  end

  defp schedule_looped_video_file_restart(state) do
    state = release_start_gate(state)

    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    timer = Process.send_after(self(), :start_ffmpeg, 0)

    state
    |> Map.put(:restart_timer, timer)
    |> Map.put(:restart_failures, 0)
    |> Map.put(:stopping_for_restart, false)
    |> Map.put(:last_producer_failure_reason, nil)
    |> Map.put(:last_producer_failure_at_unix, nil)
    |> Map.put(:silent_looped_video_file_restart, true)
  end

  defp advance_source_after_failure(state, reason) do
    current_index = source_failover_index(state)
    next_index = SourceCandidates.next_index(state.camera, current_index)

    if next_index > current_index do
      reason = redacted_reason(reason)
      status = SourceCandidates.candidate_status(state.camera, next_index)
      camera = SourceCandidates.camera_for_index(state.camera, next_index)

      log_event(
        state.camera.name,
        :warning,
        "switching source to #{status.activeLabel} after current source failure: #{reason}"
      )

      {true,
       state
       |> Map.put(:source_failover_index, next_index)
       |> Map.put(:producer_module, Producer.module(Store.get(), camera))
       |> Map.put(:last_source_failover_reason, reason)
       |> Map.put(:last_source_failover_at_unix, System.system_time(:second))}
    else
      {false, state}
    end
  end

  defp maybe_failover_unhealthy_source(state) do
    current_index = source_failover_index(state)
    next_index = SourceCandidates.next_index(state.camera, current_index)

    cond do
      not state.recording_enabled ->
        state

      next_index <= current_index ->
        state

      true ->
        thresholds = source_failover_thresholds(state.camera, next_index)
        {state, reason} = source_health_failure_reason(state, thresholds)

        case reason do
          nil -> state
          reason -> switch_source_after_health_failure(state, reason)
        end
    end
  end

  defp source_health_failure_reason(state, thresholds) do
    if producer_alive?(state) do
      runtime_info = producer_runtime_info(state, persist_metadata: false)
      stats = Map.get(runtime_info, :ingest_stats, %{})
      now_ms = System.monotonic_time(:millisecond)
      now_unix_ms = System.system_time(:millisecond)
      state = update_source_health_from_stats(state, stats, now_ms, now_unix_ms, thresholds)
      health = source_health(state)
      input_absent_ms = input_absent_ms(state, stats, health, now_ms, now_unix_ms)
      video_absent_ms = video_absent_ms(state, stats, health, now_ms, now_unix_ms)

      cond do
        input_absent_ms >= thresholds.input_absent_ms ->
          {state, "no input packets for #{div(input_absent_ms, 1_000)}s"}

        video_absent_ms >= thresholds.video_absent_ms ->
          {state, "no video packets for #{div(video_absent_ms, 1_000)}s"}

        true ->
          {state, nil}
      end
    else
      health = source_health(state)

      case Map.get(health, :input_absent_since_ms) do
        nil ->
          {state, nil}

        _since_ms ->
          state = note_source_input_absent(state)
          health = source_health(state)
          absent_ms = monotonic_elapsed_ms(Map.get(health, :input_absent_since_ms))

          if absent_ms >= thresholds.input_absent_ms do
            {state, "no running input producer for #{div(absent_ms, 1_000)}s"}
          else
            {state, nil}
          end
      end
    end
  end

  defp source_failover_thresholds(%Camera{} = camera, target_index) do
    status = SourceCandidates.candidate_status(camera, target_index)

    %{
      input_absent_ms:
        positive_seconds_to_ms(
          Map.get(status, :switchAfterInputAbsentSec),
          @default_source_failover_input_absent_ms
        ),
      video_absent_ms:
        positive_seconds_to_ms(
          Map.get(status, :switchAfterVideoAbsentSec),
          @default_source_failover_video_absent_ms
        )
    }
  end

  defp positive_seconds_to_ms(value, _default_ms) when is_integer(value) and value > 0,
    do: value * 1_000

  defp positive_seconds_to_ms(value, _default_ms) when is_float(value) and value > 0,
    do: trunc(value * 1_000)

  defp positive_seconds_to_ms(value, default_ms) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {seconds, ""} when seconds > 0 -> seconds * 1_000
      _other -> default_ms
    end
  end

  defp positive_seconds_to_ms(_value, default_ms), do: default_ms

  defp switch_source_after_health_failure(state, reason) do
    case advance_source_after_failure(state, reason) do
      {true, state} ->
        if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

        state = release_start_gate(state)

        case stop_ffmpeg(state) do
          :ok ->
            timer = Process.send_after(self(), :start_ffmpeg, 0)

            state
            |> Map.put(:port, nil)
            |> Map.put(:os_pid, nil)
            |> Map.put(:producer_handle, nil)
            |> Map.put(:ffmpeg_started_at_unix, nil)
            |> Map.put(:restart_timer, timer)
            |> Map.put(:stopping_for_restart, false)
            |> Map.put(:metadata_persisted, false)
            |> Map.put(:metadata_persist_attempt_ms, nil)
            |> reset_source_health()

          {:error, stop_reason} ->
            stop_reason = redacted_reason(stop_reason)

            log_event(
              state.camera.name,
              :warning,
              "source failover switch stop pending: #{stop_reason}"
            )

            timer = Process.send_after(self(), :start_ffmpeg, @signal_poll_ms)

            state
            |> Map.put(:restart_timer, timer)
            |> Map.put(:stopping_for_restart, true)
            |> Map.put(:metadata_persisted, false)
            |> Map.put(:metadata_persist_attempt_ms, nil)
            |> reset_source_health()
        end

      {false, state} ->
        state
    end
  end

  defp maybe_probe_primary_recovery(state) do
    cond do
      not state.recording_enabled ->
        state

      source_failover_index(state) <= 0 ->
        state

      is_reference(Map.get(state, :source_recovery_probe_ref)) ->
        state

      not source_recovery_probe_due?(state) ->
        state

      true ->
        current_index = source_failover_index(state)
        camera = state.camera

        task =
          Task.Supervisor.async_nolink(SesameDvr.FFprobeTaskSupervisor, fn ->
            {:source_recovery_probe, probe_recovery_sources(camera, current_index)}
          end)

        now_ms = System.monotonic_time(:millisecond)

        state
        |> Map.put(:source_recovery_probe_ref, task.ref)
        |> Map.put(:source_recovery_probe_started_at_ms, now_ms)
        |> Map.put(:last_source_recovery_probe_at_ms, now_ms)
    end
  end

  defp source_recovery_probe_due?(state) do
    case Map.get(state, :last_source_recovery_probe_at_ms) do
      value when is_integer(value) ->
        System.monotonic_time(:millisecond) - value >= @source_recovery_probe_ms

      _other ->
        true
    end
  end

  defp probe_recovery_sources(camera, current_index) do
    probe_fun = source_recovery_probe_fun()

    current_index
    |> SourceCandidates.higher_priority_indices()
    |> Enum.find_value(fn index ->
      candidate_camera = SourceCandidates.camera_for_index(camera, index)

      if probeable_source?(candidate_camera) do
        result = probe_fun.(candidate_camera, timeout_ms: @source_recovery_probe_timeout_ms)

        if ffprobe_ok?(result) do
          {index, result}
        else
          nil
        end
      end
    end)
  end

  defp probeable_source?(%Camera{source_type: "push"}), do: false
  defp probeable_source?(%Camera{source_type: "multi_bitrate_hls"}), do: false

  defp probeable_source?(%Camera{source: source}) when is_binary(source) and source != "",
    do: true

  defp probeable_source?(%Camera{source_type: "image"}), do: false
  defp probeable_source?(%Camera{}), do: false

  defp ffprobe_ok?(%{status: "ok"}), do: true
  defp ffprobe_ok?(%{"status" => "ok"}), do: true
  defp ffprobe_ok?(_result), do: false

  defp source_recovery_probe_fun do
    case Application.get_env(:sesame_dvr, :source_recovery_probe_fun) do
      fun when is_function(fun, 2) -> fun
      _other -> &FFprobe.run/2
    end
  end

  defp maybe_switch_to_recovered_source(state, {target_index, _result})
       when is_integer(target_index) do
    current_index = source_failover_index(state)

    if state.recording_enabled and target_index < current_index do
      status = SourceCandidates.candidate_status(state.camera, target_index)
      camera = SourceCandidates.camera_for_index(state.camera, target_index)

      log_event(
        state.camera.name,
        :info,
        "switching source back to #{status.activeLabel} after recovery probe"
      )

      if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

      state =
        state
        |> release_start_gate()
        |> Map.put(:last_source_failover_reason, "recovered #{status.activeLabel}")
        |> Map.put(:last_source_failover_at_unix, System.system_time(:second))
        |> Map.put(:metadata_persisted, false)
        |> Map.put(:metadata_persist_attempt_ms, nil)

      case stop_ffmpeg(state) do
        :ok ->
          send(self(), :start_ffmpeg)

          state
          |> Map.put(:source_failover_index, target_index)
          |> Map.put(:producer_module, Producer.module(Store.get(), camera))
          |> Map.put(:port, nil)
          |> Map.put(:os_pid, nil)
          |> Map.put(:producer_handle, nil)
          |> Map.put(:ffmpeg_started_at_unix, nil)
          |> Map.put(:restart_timer, nil)
          |> Map.put(:stopping_for_restart, false)

        {:error, reason} ->
          reason = redacted_reason(reason)
          log_event(state.camera.name, :warning, "source recovery switch stop pending: #{reason}")
          timer = Process.send_after(self(), :start_ffmpeg, @signal_poll_ms)

          state
          |> Map.put(:source_failover_index, target_index)
          |> Map.put(:restart_timer, timer)
          |> Map.put(:stopping_for_restart, true)
      end
    else
      state
    end
  end

  defp maybe_switch_to_recovered_source(state, _result), do: state

  defp schedule_health_check do
    Process.send_after(self(), :health_check, @health_check_ms)
  end

  defp recover_missing_ffmpeg(%{recording_enabled: false} = state) do
    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)
    state = release_start_gate(state)

    if producer_alive?(state) do
      log_event(state.camera.name, :info, "ingest producer health check stopped disabled runtime")
      stop_ffmpeg(state)

      Map.merge(state, %{
        port: nil,
        os_pid: nil,
        producer_handle: nil,
        ffmpeg_started_at_unix: nil,
        restart_timer: nil,
        start_gate_ref: nil,
        start_gate_granted_at_ms: nil,
        start_gate_release_timer: nil,
        stopping_for_restart: false,
        restart_failures: 0,
        log_partial: "",
        metadata_persisted: false,
        metadata_persist_attempt_ms: nil
      })
    else
      Map.merge(state, %{
        port: nil,
        os_pid: nil,
        producer_handle: nil,
        ffmpeg_started_at_unix: nil,
        restart_timer: nil,
        start_gate_ref: nil,
        start_gate_granted_at_ms: nil,
        start_gate_release_timer: nil,
        stopping_for_restart: false,
        restart_failures: 0,
        metadata_persisted: false,
        metadata_persist_attempt_ms: nil
      })
    end
  end

  defp recover_missing_ffmpeg(state) do
    cond do
      producer_alive?(state) ->
        maybe_reset_restart_backoff(state)

      state.restart_timer ->
        state
        |> Map.put(:port, nil)
        |> Map.put(:os_pid, nil)
        |> Map.put(:producer_handle, nil)
        |> Map.put(:ffmpeg_started_at_unix, nil)
        |> Map.put(:stopping_for_restart, false)

      true ->
        reason = producer_failure_reason(state)

        message =
          case reason do
            reason when is_binary(reason) and reason != "" ->
              reason = LogRedactor.redact_text(reason)
              "ingest producer exited (#{reason}), restarting"

            _other ->
              "ingest producer health check found no process and no scheduled restart"
          end

        loop_restart? = looped_video_file_eof?(state, reason)

        cleanup_managed_producer_handle(state, log?: not loop_restart?)

        state =
          state
          |> Map.put(:port, nil)
          |> Map.put(:os_pid, nil)
          |> Map.put(:producer_handle, nil)
          |> Map.put(:ffmpeg_started_at_unix, nil)
          |> Map.put(:stopping_for_restart, false)
          |> Map.put(:log_partial, "")
          |> Map.put(:metadata_persisted, false)
          |> Map.put(:metadata_persist_attempt_ms, nil)

        if loop_restart? do
          schedule_looped_video_file_restart(state)
        else
          log_event(state.camera.name, :warning, message)

          state
          |> put_producer_failure(message)
          |> schedule_restart_after_source_failure(message)
        end
    end
  end

  defp restart_after_exit(state, reason) do
    reason = redacted_reason(reason)
    Logger.warning("#{state.camera.name} ingest producer exited (#{reason}), restarting...")
    log_event(state.camera.name, :warning, "ingest producer exited (#{reason}), restarting")

    state =
      state
      |> tap(&cleanup_managed_producer_handle/1)
      |> put_producer_failure("ingest producer exited (#{reason})")
      |> Map.put(:port, nil)
      |> Map.put(:os_pid, nil)
      |> Map.put(:producer_handle, nil)
      |> Map.put(:ffmpeg_started_at_unix, nil)
      |> Map.put(:stopping_for_restart, false)
      |> Map.put(:log_partial, "")
      |> Map.put(:metadata_persisted, false)
      |> Map.put(:metadata_persist_attempt_ms, nil)
      |> release_start_gate()

    if state.recording_enabled do
      schedule_restart_after_source_failure(state, "ingest producer exited (#{reason})")
    else
      state
    end
  end

  defp stop_ffmpeg(state, opts \\ [])

  defp stop_ffmpeg(%{camera: camera} = state, opts) do
    case producer_handle(state) do
      nil ->
        :ok

      handle ->
        module = producer_module(state)

        if Keyword.get(opts, :log?, true) do
          Logger.info("Stopping #{module.name()} for #{camera.name}")
          log_event(camera.name, :info, "Stopping #{module.name()}")
        end

        case module.stop(handle, camera_stop_timeout_ms(state), @signal_poll_ms) do
          :ok -> :ok
          {:error, reason} -> {:error, reason}
          other -> {:error, {:unexpected_stop_result, other}}
        end
    end
  end

  defp stop_ffmpeg(_state, _opts), do: :ok

  defp request_stop_ffmpeg(state) do
    case producer_handle(state) do
      nil ->
        :ok

      handle ->
        module = producer_module(state)

        if function_exported?(module, :request_stop, 1) do
          module.request_stop(handle)
        else
          :ok
        end
    end
  end

  defp cleanup_managed_producer_handle(state, opts \\ [])

  defp cleanup_managed_producer_handle(%{producer_handle: handle} = state, opts)
       when is_map(handle) do
    _ = stop_ffmpeg(state, opts)
    :ok
  end

  defp cleanup_managed_producer_handle(_state, _opts), do: :ok

  defp producer_alive?(state) do
    state
    |> producer_module()
    |> then(fn module -> module.alive?(producer_handle(state)) end)
  end

  defp producer_failure_reason(state) do
    module = producer_module(state)

    if function_exported?(module, :failure_reason, 1) do
      module.failure_reason(producer_handle(state))
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp put_producer_failure(state, reason) when is_binary(reason) and reason != "" do
    state
    |> Map.put(:last_producer_failure_reason, LogRedactor.redact_text(reason))
    |> Map.put(:last_producer_failure_at_unix, System.system_time(:second))
  end

  defp put_producer_failure(state, _reason), do: state

  defp looped_video_file_eof?(state, reason) when is_binary(reason) do
    Camera.video_file?(active_source_camera(state)) and String.contains?(reason, "video_file_eof")
  end

  defp looped_video_file_eof?(_state, _reason), do: false

  defp looped_video_file_restart_silent?(state) do
    Map.get(state, :silent_looped_video_file_restart) == true
  end

  defp redacted_reason(reason) when is_binary(reason), do: LogRedactor.redact_text(reason)
  defp redacted_reason(reason), do: reason |> inspect() |> LogRedactor.redact_text()

  defp producer_runtime_info(state, opts) do
    module = producer_module(state)
    handle = producer_handle(state)

    if function_exported?(module, :runtime_info, 2) do
      module.runtime_info(handle, opts)
    else
      module.runtime_info(handle)
    end
  rescue
    _error -> empty_runtime_info()
  catch
    :exit, _reason -> empty_runtime_info()
  end

  defp empty_runtime_info do
    %{
      native_thread_id: nil,
      native_thread_name: nil,
      metadata_persist_result: :skipped,
      ingest_stats: %{}
    }
  end

  defp maybe_hold_start_gate(state, ref) when is_reference(ref) do
    state =
      state
      |> Map.put(:start_gate_ref, ref)
      |> Map.put(
        :start_gate_granted_at_ms,
        Map.get(state, :start_gate_granted_at_ms) || System.monotonic_time(:millisecond)
      )

    if start_gate_release_ready?(state) do
      release_start_gate(state)
    else
      schedule_start_gate_release_check(state)
    end
  end

  defp maybe_hold_start_gate(state, _ref), do: state

  defp release_start_gate(state) do
    case Map.get(state, :start_gate_release_timer) do
      timer when is_reference(timer) -> Process.cancel_timer(timer)
      _other -> :ok
    end

    case Map.get(state, :start_gate_ref) do
      ref when is_reference(ref) -> FFmpegStartGate.release(ref)
      _other -> :ok
    end

    state
    |> Map.put(:start_gate_ref, nil)
    |> Map.put(:start_gate_granted_at_ms, nil)
    |> Map.put(:start_gate_release_timer, nil)
  end

  defp schedule_start_gate_release_check(state) do
    case Map.get(state, :start_gate_ref) do
      ref when is_reference(ref) ->
        case Map.get(state, :start_gate_release_timer) do
          timer when is_reference(timer) -> Process.cancel_timer(timer)
          _other -> :ok
        end

        timer =
          Process.send_after(
            self(),
            {:ffmpeg_start_gate_release_check, ref},
            @start_gate_release_check_ms
          )

        Map.put(state, :start_gate_release_timer, timer)

      _other ->
        state
    end
  end

  defp start_gate_release_ready?(state) do
    not producer_alive?(state) or producer_has_input?(state) or start_gate_hold_expired?(state)
  end

  defp start_gate_hold_expired?(state) do
    case Map.get(state, :start_gate_granted_at_ms) do
      granted_at_ms when is_integer(granted_at_ms) ->
        System.monotonic_time(:millisecond) - granted_at_ms >= @start_gate_max_hold_ms

      _other ->
        true
    end
  end

  defp producer_has_input?(state) do
    if producer_alive?(state) do
      runtime_info = producer_runtime_info(state, persist_metadata: false)
      stats = Map.get(runtime_info, :ingest_stats, %{})

      Enum.any?([:lastPacketUnixMs, :packetsTotal, :bytesIn, :writePacketNs], fn key ->
        stat_int(stats, key) > 0
      end)
    else
      false
    end
  end

  defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> 0
    end
  end

  defp stat_int(_stats, _key), do: 0

  defp source_health(state) do
    index = source_failover_index(state)

    case Map.get(state, :source_health) do
      %{index: ^index} = health -> health
      _other -> initial_source_health(index)
    end
  end

  defp initial_source_health(index) do
    now_ms = System.monotonic_time(:millisecond)

    %{
      index: index,
      input_absent_since_ms: nil,
      input_progressed: false,
      last_input_packets: 0,
      last_audio_packets: 0,
      last_bytes_in: 0,
      last_packet_unix_ms: 0,
      last_video_packets: 0,
      last_video_seen_at_ms: now_ms
    }
  end

  defp source_health_on_start(state) do
    now_ms = System.monotonic_time(:millisecond)

    %{
      index: source_failover_index(state),
      input_absent_since_ms: now_ms,
      input_progressed: false,
      last_input_packets: 0,
      last_audio_packets: 0,
      last_bytes_in: 0,
      last_packet_unix_ms: 0,
      last_video_packets: 0,
      last_video_seen_at_ms: now_ms
    }
  end

  defp reset_source_health(state) do
    Map.put(state, :source_health, initial_source_health(source_failover_index(state)))
  end

  defp note_source_input_absent(state) do
    health = source_health(state)

    health =
      Map.update(
        health,
        :input_absent_since_ms,
        System.monotonic_time(:millisecond),
        &(&1 || System.monotonic_time(:millisecond))
      )

    Map.put(state, :source_health, health)
  end

  defp update_source_health_from_stats(state, stats, now_ms, now_unix_ms, thresholds) do
    health = source_health(state)
    video_packets = stat_int(stats, :videoPackets)
    input_progressed = input_progressed?(stats, health)

    health =
      if input_progressed or input_recent?(stats, now_unix_ms, thresholds.input_absent_ms) do
        Map.put(health, :input_absent_since_ms, nil)
      else
        Map.update(health, :input_absent_since_ms, now_ms, &(&1 || now_ms))
      end

    health =
      if video_packets > (Map.get(health, :last_video_packets) || 0) do
        health
        |> Map.put(:last_video_packets, video_packets)
        |> Map.put(:last_video_seen_at_ms, now_ms)
      else
        health
      end

    health =
      health
      |> Map.put(:input_progressed, input_progressed)
      |> Map.put(:last_input_packets, stat_int(stats, :packetsTotal))
      |> Map.put(:last_audio_packets, stat_int(stats, :audioPackets))
      |> Map.put(:last_bytes_in, stat_int(stats, :bytesIn))
      |> Map.put(:last_packet_unix_ms, stat_int(stats, :lastPacketUnixMs))

    Map.put(state, :source_health, health)
  end

  defp input_recent?(stats, now_unix_ms, threshold_ms) do
    case stat_int(stats, :lastPacketUnixMs) do
      last_packet_ms when last_packet_ms > 0 ->
        max(now_unix_ms - last_packet_ms, 0) < threshold_ms

      _other ->
        false
    end
  end

  defp input_absent_ms(state, stats, health, now_ms, now_unix_ms) do
    case stat_int(stats, :lastPacketUnixMs) do
      last_packet_ms when last_packet_ms > 0 ->
        now_unix_ms
        |> Kernel.-(last_packet_ms)
        |> max(0)
        |> clamp_to_producer_uptime_ms(state, now_unix_ms)

      _other ->
        health
        |> Map.get(:input_absent_since_ms)
        |> monotonic_elapsed_ms(now_ms)
        |> clamp_to_producer_uptime_ms(state, now_unix_ms)
    end
  end

  defp video_absent_ms(state, stats, health, now_ms, now_unix_ms) do
    if Map.get(health, :input_progressed, false) and
         input_seen?(stats) and
         stat_int(stats, :videoPackets) <= (Map.get(health, :last_video_packets) || 0) do
      health
      |> Map.get(:last_video_seen_at_ms)
      |> monotonic_elapsed_ms(now_ms)
      |> clamp_to_producer_uptime_ms(state, now_unix_ms)
    else
      0
    end
  end

  defp clamp_to_producer_uptime_ms(value_ms, state, now_unix_ms) when is_integer(value_ms) do
    case producer_uptime_ms(state, now_unix_ms) do
      uptime_ms when is_integer(uptime_ms) -> min(value_ms, uptime_ms)
      _unknown -> value_ms
    end
  end

  defp producer_uptime_ms(%{ffmpeg_started_at_unix: started_at_unix}, now_unix_ms)
       when is_integer(started_at_unix) and started_at_unix > 0 and is_integer(now_unix_ms) do
    max(now_unix_ms - started_at_unix * 1_000, 0)
  end

  defp producer_uptime_ms(_state, _now_unix_ms), do: nil

  defp input_seen?(stats) do
    Enum.any?([:lastPacketUnixMs, :packetsTotal, :bytesIn, :audioPackets], fn key ->
      stat_int(stats, key) > 0
    end)
  end

  defp input_progressed?(stats, health) do
    stat_int(stats, :lastPacketUnixMs) > (Map.get(health, :last_packet_unix_ms) || 0) or
      stat_int(stats, :packetsTotal) > (Map.get(health, :last_input_packets) || 0) or
      stat_int(stats, :audioPackets) > (Map.get(health, :last_audio_packets) || 0) or
      stat_int(stats, :bytesIn) > (Map.get(health, :last_bytes_in) || 0)
  end

  defp monotonic_elapsed_ms(since_ms) do
    monotonic_elapsed_ms(since_ms, System.monotonic_time(:millisecond))
  end

  defp monotonic_elapsed_ms(since_ms, now_ms) when is_integer(since_ms) do
    max(now_ms - since_ms, 0)
  end

  defp monotonic_elapsed_ms(_since_ms, _now_ms), do: 0

  defp producer_module(%{producer_module: producer_module}) when is_atom(producer_module) do
    producer_module
  end

  defp producer_module(_state), do: FFmpegNifProducer

  defp active_source_camera(%{camera: %Camera{} = camera} = state) do
    SourceCandidates.camera_for_index(camera, source_failover_index(state))
  end

  defp source_failover_index(%{source_failover_index: index})
       when is_integer(index) and index >= 0,
       do: index

  defp source_failover_index(_state), do: 0

  defp source_failover_status(%{camera: %Camera{} = camera} = state) do
    camera
    |> SourceCandidates.candidate_status(source_failover_index(state))
    |> Map.merge(%{
      lastReason: Map.get(state, :last_source_failover_reason),
      lastSwitchedAt: Map.get(state, :last_source_failover_at_unix)
    })
  end

  defp source_failover_status(_state), do: nil

  defp source_failover_log_suffix(state) do
    status = source_failover_status(state)

    if is_map(status) and status.activeIndex > 0 do
      " via #{status.activeLabel} (#{status.activeSourceType})"
    else
      ""
    end
  end

  defp producer_module_for_state(_config, _camera, %{producer_handle: producer_handle} = state)
       when is_map(producer_handle) do
    producer_module(state)
  end

  defp producer_module_for_state(config, camera, _state) do
    Producer.module(config, camera)
  end

  defp producer_handle(%{producer_handle: producer_handle}) when is_map(producer_handle) do
    producer_handle
  end

  defp producer_handle(%{port: port} = state) when not is_nil(port) do
    %{
      port: port,
      os_pid: Map.get(state, :os_pid),
      args: Map.get(state, :last_args, []),
      started_at_unix: Map.get(state, :ffmpeg_started_at_unix)
    }
  end

  defp producer_handle(_state), do: nil

  defp ffmpeg_uptime_seconds(true, started_at_unix) when is_integer(started_at_unix) do
    max(System.system_time(:second) - started_at_unix, 0)
  end

  defp ffmpeg_uptime_seconds(_running, _started_at_unix), do: nil

  defp runtime_status(state) do
    running = producer_alive?(state)
    started_at_unix = if running, do: Map.get(state, :ffmpeg_started_at_unix)
    module = producer_module(state)

    runtime_info =
      if running, do: producer_runtime_info(state, persist_metadata: false), else: %{}

    %{
      enabled: Map.get(state, :recording_enabled, false),
      running: running,
      stopping:
        running and
          (Map.get(state, :stop_requested) == true or Map.get(state, :recording_enabled) == false),
      restarting:
        not running and
          (not is_nil(Map.get(state, :restart_timer)) or
             not is_nil(Map.get(state, :start_gate_ref))),
      restart_failures: restart_failures(state),
      os_pid: Map.get(state, :os_pid),
      ffmpeg_started_at_unix: started_at_unix,
      ffmpeg_uptime_seconds: ffmpeg_uptime_seconds(running, started_at_unix),
      last_args: Map.get(state, :last_args, []),
      ingest_producer: module.name(),
      native_thread_id: Map.get(runtime_info, :native_thread_id),
      native_thread_name: Map.get(runtime_info, :native_thread_name),
      ingest_stats: Map.get(runtime_info, :ingest_stats, %{}),
      source_failover: source_failover_status(state),
      last_producer_failure_reason: Map.get(state, :last_producer_failure_reason),
      last_producer_failure_at_unix: Map.get(state, :last_producer_failure_at_unix),
      runner_pid: self()
    }
  end

  defp maybe_persist_runtime_metadata(%{metadata_persisted: true} = state), do: state

  defp maybe_persist_runtime_metadata(state) do
    cond do
      not producer_alive?(state) ->
        state

      not metadata_persist_due?(state) ->
        state

      true ->
        runtime_info = producer_runtime_info(state, persist_metadata: true)
        result = Map.get(runtime_info, :metadata_persist_result)

        %{
          state
          | metadata_persisted: result in [:stored, :current],
            metadata_persist_attempt_ms: System.monotonic_time(:millisecond)
        }
    end
  end

  defp metadata_persist_due?(state) do
    case Map.get(state, :metadata_persist_attempt_ms) do
      nil -> true
      attempt_ms -> System.monotonic_time(:millisecond) - attempt_ms >= @metadata_persist_retry_ms
    end
  end

  defp publish_runtime_status(%{camera: %Camera{name: camera_name}} = state) do
    RuntimeState.put_status(camera_name, runtime_status(state))
  end

  defp publish_runtime_status(_state), do: :ok

  defp publish_runtime_status(%{camera: %Camera{name: camera_name}}, status)
       when is_map(status) do
    RuntimeState.put_status(camera_name, status)
  end

  defp publish_runtime_status(_state, _status), do: :ok

  defp noreply(state) do
    publish_runtime_status(state)

    if large_process_heap?() do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp noreply(state, timeout) do
    publish_runtime_status(state)
    {:noreply, state, timeout}
  end

  defp reply_status(status, state) do
    if large_process_heap?() do
      {:reply, status, state, :hibernate}
    else
      {:reply, status, state}
    end
  end

  defp large_process_heap? do
    case Process.info(self(), :memory) do
      {:memory, bytes} when bytes >= @compact_memory_threshold_bytes -> true
      _other -> false
    end
  end

  defp refresh_runtime_state(state) do
    config = Store.get()

    case Store.fetch_camera(state.camera.name) do
      {:ok, camera} ->
        source_failover_index =
          min(source_failover_index(state), max(SourceCandidates.count(camera) - 1, 0))

        source_camera = SourceCandidates.camera_for_index(camera, source_failover_index)

        Map.merge(state, %{
          camera: camera,
          source_failover_index: source_failover_index,
          producer_module: producer_module_for_state(config, source_camera, state),
          recording_enabled: RuntimeState.runtime_enabled?(camera.name, camera.enabled),
          restart_delay_ms: config.ffmpeg_restart_delay_ms,
          camera_stop_timeout_ms: config.camera_stop_timeout_ms
        })

      :error ->
        %{
          state
          | recording_enabled: false,
            restart_delay_ms: config.ffmpeg_restart_delay_ms,
            camera_stop_timeout_ms: config.camera_stop_timeout_ms
        }
    end
  end

  defp capture_ffmpeg_output(data, state) do
    text = state.log_partial <> safe_text(data)
    {lines, partial} = split_log_lines(text)

    entries =
      lines
      |> Enum.map(&sanitize_log_line/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.map(fn line -> %{level: classify_log_line(line), message: line} end)

    FFmpegLogStore.append_many(state.camera.name, entries, %{
      source: producer_module(state).log_source(),
      osPid: state.os_pid
    })

    %{state | log_partial: truncate_partial(partial)}
  end

  defp safe_text(data) when is_binary(data) do
    if String.valid?(data) do
      data
    else
      data |> :binary.bin_to_list() |> List.to_string()
    end
  end

  defp split_log_lines(text) do
    parts = String.split(text, ~r/\r\n|\n|\r/, trim: false)

    if String.ends_with?(text, "\n") or String.ends_with?(text, "\r") do
      {parts, ""}
    else
      {Enum.drop(parts, -1), List.last(parts) || ""}
    end
  end

  defp sanitize_log_line(line) do
    line
    |> String.replace(~r/\e\[[0-9;]*[A-Za-z]/, "")
    |> String.trim()
    |> LogRedactor.redact_text()
  end

  defp classify_log_line(line) do
    downcased = String.downcase(line)

    cond do
      String.contains?(downcased, ["error", "failed", "invalid", "not found"]) -> :error
      String.contains?(downcased, ["warning", "deprecated"]) -> :warning
      true -> :info
    end
  end

  defp truncate_partial(partial) when byte_size(partial) <= @max_partial_log_bytes, do: partial

  defp truncate_partial(partial) do
    binary_part(partial, byte_size(partial) - @max_partial_log_bytes, @max_partial_log_bytes)
  rescue
    ArgumentError -> String.slice(partial, -@max_partial_log_bytes, @max_partial_log_bytes)
  end

  defp restart_delay_ms(%{restart_delay_ms: delay_ms}) when is_integer(delay_ms) do
    max(delay_ms, 0)
  end

  defp restart_delay_ms(%{config: %{ffmpeg_restart_delay_ms: delay_ms}})
       when is_integer(delay_ms) do
    max(delay_ms, 0)
  end

  defp restart_delay_ms(_state), do: 5_000

  defp restart_failures(%{restart_failures: failures}) when is_integer(failures) and failures > 0,
    do: failures

  defp restart_failures(_state), do: 0

  defp restart_backoff_ms(state, restart_failures) do
    base_delay_ms = restart_base_delay_ms(state)
    exponent = restart_failures |> max(1) |> Kernel.-(1) |> min(10)
    factor = Integer.pow(2, exponent)

    min(base_delay_ms * factor, restart_backoff_max_ms(state))
  end

  defp restart_base_delay_ms(state) do
    configured_delay_ms = max(restart_delay_ms(state), 1)

    if startup_fast_restart?(state) do
      # During a full service start many cameras can fail transiently before
      # routes, NAT tables, or upstream RTSP services settle. The start gate
      # still limits concurrent attempts, so cap the per-runner backoff here
      # instead of inheriting a large steady-state reconnect delay and leaving
      # hundreds of streams idle for minutes after deploy.
      min(configured_delay_ms, @startup_restart_base_delay_ms)
    else
      configured_delay_ms
    end
  end

  defp restart_backoff_max_ms(state) do
    if startup_fast_restart?(state) do
      min(@restart_backoff_max_ms, @startup_restart_backoff_max_ms)
    else
      @restart_backoff_max_ms
    end
  end

  defp startup_fast_restart?(%{runner_started_at_ms: started_at_ms})
       when is_integer(started_at_ms) do
    elapsed_ms = System.monotonic_time(:millisecond) - started_at_ms
    elapsed_ms >= 0 and elapsed_ms <= @startup_fast_restart_window_ms
  end

  defp startup_fast_restart?(_state), do: false

  defp restart_jitter_ms(_state, _restart_failures, delay_ms) when delay_ms <= 0, do: 0

  defp restart_jitter_ms(state, restart_failures, delay_ms) do
    jitter_window_ms =
      delay_ms
      |> div(2)
      |> max(1_000)
      |> min(restart_jitter_max_ms(state))

    :erlang.phash2({restart_jitter_key(state), restart_failures}, jitter_window_ms + 1)
  end

  defp restart_jitter_max_ms(state) do
    if startup_fast_restart?(state),
      do: @startup_restart_jitter_max_ms,
      else: @restart_jitter_max_ms
  end

  defp restart_jitter_key(%{camera: %{name: name}}) when is_binary(name) and name != "",
    do: name

  defp restart_jitter_key(%{camera: %{source: source}}) when is_binary(source) and source != "",
    do: source

  defp restart_jitter_key(_state), do: :unknown

  defp startup_start_jitter_ms(%Camera{} = camera) do
    :erlang.phash2(
      {:startup_start, restart_jitter_key(%{camera: camera})},
      @startup_start_jitter_max_ms + 1
    )
  end

  defp maybe_reset_restart_backoff(state) do
    if restart_failures(state) > 0 and stable_uptime?(state) do
      Map.put(state, :restart_failures, 0)
    else
      state
    end
  end

  defp stable_uptime?(state) do
    case runtime_status(state).ffmpeg_uptime_seconds do
      seconds when is_integer(seconds) and seconds >= @restart_success_reset_seconds -> true
      _other -> false
    end
  end

  defp camera_stop_timeout_ms(%{camera_stop_timeout_ms: timeout_ms})
       when is_integer(timeout_ms) do
    max(timeout_ms, 0)
  end

  defp camera_stop_timeout_ms(%{config: %{camera_stop_timeout_ms: timeout_ms}})
       when is_integer(timeout_ms) do
    max(timeout_ms, 0)
  end

  defp camera_stop_timeout_ms(_state), do: 3_000

  defp compact_args(args) when is_list(args) do
    args
    |> Enum.take(@max_last_args)
    |> Enum.map(&compact_arg/1)
  end

  defp compact_args(_args), do: []

  defp compact_arg(arg) when is_binary(arg) and byte_size(arg) > @max_arg_bytes do
    arg
    |> LogRedactor.redact_text()
    |> truncate_arg()
  end

  defp compact_arg(arg) when is_binary(arg) do
    LogRedactor.redact_text(arg)
  end

  defp compact_arg(arg) do
    arg
    |> inspect()
    |> LogRedactor.redact_text()
    |> truncate_arg()
  end

  defp truncate_arg(arg) when is_binary(arg) and byte_size(arg) > @max_arg_bytes do
    binary_part(arg, 0, @max_arg_bytes) <> "..."
  rescue
    ArgumentError -> String.slice(arg, 0, @max_arg_bytes) <> "..."
  end

  defp truncate_arg(arg), do: arg

  defp logged_args_text(args) when is_list(args) do
    total = length(args)

    text =
      args
      |> Enum.take(@max_logged_args)
      |> Enum.map(&compact_logged_arg/1)
      |> Enum.join(" ")

    suffix =
      if total > @max_logged_args do
        " ... (+#{total - @max_logged_args} args)"
      else
        ""
      end

    LogRedactor.redact_text(text <> suffix)
  end

  defp logged_args_text(_args), do: ""

  defp compact_logged_arg(arg) when is_binary(arg) do
    arg
    |> LogRedactor.redact_text()
    |> truncate_logged_arg()
  end

  defp compact_logged_arg(arg) do
    arg
    |> inspect()
    |> LogRedactor.redact_text()
    |> truncate_logged_arg()
  end

  defp truncate_logged_arg(arg)
       when is_binary(arg) and byte_size(arg) > @max_logged_arg_bytes do
    binary_part(arg, 0, @max_logged_arg_bytes) <> "..."
  rescue
    ArgumentError -> String.slice(arg, 0, @max_logged_arg_bytes) <> "..."
  end

  defp truncate_logged_arg(arg), do: arg

  defp compact_producer_handle(handle, last_args) when is_map(handle) do
    handle
    |> Map.drop([:executable, :args])
    |> Map.put(:args, last_args)
  end

  defp compact_producer_handle(handle, _last_args), do: handle

  defp log_event(camera_name, level, message) do
    message = LogRedactor.redact_text(message)

    FFmpegLogStore.append(camera_name, level, message, %{source: "runner"})

    unless String.starts_with?(message, "Args:") do
      EventLogStore.append(level, "#{camera_name}: #{message}", %{
        source: "ingest_runner",
        event: "ingest_producer",
        camera: camera_name
      })
    end
  end
end
