defmodule SimpleMediaServer.Ingest.MembraneProducer do
  @moduledoc false

  @behaviour SimpleMediaServer.Ingest.Producer

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFmpegLogStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Ingest.Membrane.BlackholeStorage
  alias SimpleMediaServer.Ingest.Membrane.EmsLiteStorage
  alias SimpleMediaServer.Ingest.Membrane.HttpMpegTsRtmpPublishPipeline
  alias SimpleMediaServer.Ingest.Membrane.HttpMpegTsReadPipeline
  alias SimpleMediaServer.Ingest.Membrane.RtmpFailure
  alias SimpleMediaServer.Ingest.Membrane.RtspRtmpPublishPipeline
  alias SimpleMediaServer.Ingest.Membrane.RtspReadPipeline

  @reconnect_base_ms 500
  @reconnect_max_ms 30_000
  @rtmp_failure_reset_ms 10 * 60_000
  @segment_watchdog_ms 15_000
  @segment_stall_ms 90_000
  @no_segment_failure_threshold 3
  @no_segment_reconnect_ms 5 * 60_000
  @hibernate_after_ms 5_000

  @impl true
  def name, do: "membrane"

  @impl true
  def log_source, do: "membrane"

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix)
      when is_integer(start_unix) do
    case GenServer.start_link(__MODULE__, {config, camera, start_unix},
           hibernate_after: @hibernate_after_ms
         ) do
      {:ok, pid} ->
        args = ["membrane", "--#{source_flag(camera.source)}-source", camera.name]
        args = if rtmp_push?(camera.rtmp_push_url), do: args ++ ["--rtmp-push"], else: args
        args = args ++ storage_args(config, camera)
        args = args ++ h265_repeat_parameter_sets_args(config, camera)

        {:ok,
         %{
           pid: pid,
           args: args,
           started_at_unix: start_unix
         }}

      {:error, _reason} = error ->
        error
    end
  end

  @impl true
  def stop(nil, _timeout_ms, _signal_poll_ms), do: :ok

  def stop(%{pid: pid}, timeout_ms, _signal_poll_ms) when is_pid(pid) do
    if Process.alive?(pid) do
      GenServer.stop(pid, :normal, timeout_ms)
    end

    :ok
  catch
    :exit, _reason -> :ok
  end

  def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

  @impl true
  def alive?(%{pid: pid}) when is_pid(pid), do: Process.alive?(pid)
  def alive?(_handle), do: false

  @impl true
  def runtime_info(%{pid: _pid, args: args, started_at_unix: started_at_unix}) do
    %{
      port: nil,
      os_pid: nil,
      args: args,
      started_at_unix: started_at_unix
    }
  end

  def runtime_info(_handle) do
    %{port: nil, os_pid: nil, args: [], started_at_unix: nil}
  end

  @impl true
  def init({%Config{} = config, %Camera{} = camera, start_unix}) do
    Process.flag(:trap_exit, true)
    Process.flag(:fullsweep_after, 10)

    state = %{
      config: runtime_config(config),
      camera: runtime_camera(camera),
      started_at_unix: start_unix,
      pipeline: nil,
      monitor_ref: nil,
      rtmp_pipeline: nil,
      rtmp_monitor_ref: nil,
      rtmp_reconnect_timer: nil,
      reconnect_timer: nil,
      segment_watchdog_ref: schedule_segment_watchdog(),
      pipeline_started_monotonic_ms: nil,
      pipeline_last_segment_monotonic_ms: nil,
      failures: 0,
      rtmp_failures: 0,
      last_rtmp_failure_monotonic_ms: nil,
      last_segment_monotonic_ms: nil,
      last_fingerprint: nil,
      await_recovery_log: false,
      source_kind: source_kind(camera.source),
      audio_mode: audio_mode(camera)
    }

    {:ok, state, {:continue, :start_pipeline}}
  end

  @impl true
  def handle_continue(:start_pipeline, state) do
    {:noreply, start_pipeline(state), :hibernate}
  end

  @impl true
  def handle_info(:reconnect, state) do
    {:noreply, %{state | reconnect_timer: nil} |> start_pipeline(), :hibernate}
  end

  @impl true
  def handle_info(:rtmp_reconnect, state) do
    {:noreply, %{state | rtmp_reconnect_timer: nil} |> start_rtmp_pipeline(), :hibernate}
  end

  @impl true
  def handle_info(:segment_watchdog, state) do
    state = %{state | segment_watchdog_ref: schedule_segment_watchdog()}

    if segment_stalled?(state) do
      log(
        state,
        :warning,
        "Membrane segment watchdog restart: #{segment_watchdog_summary(state)}"
      )

      state =
        state
        |> dismiss_pipeline()
        |> dismiss_rtmp_pipeline()
        |> Map.put(:await_recovery_log, true)

      {:noreply, schedule_reconnect(state), :hibernate}
    else
      {:noreply, state, :hibernate}
    end
  end

  @impl true
  def handle_info({:DOWN, ref, :process, pid, reason}, %{monitor_ref: ref, pipeline: pid} = state) do
    log(
      state,
      :warning,
      "Membrane #{source_label(state)} pipeline exited: #{compact_exit_reason(reason)}"
    )

    state =
      state
      |> dismiss_pipeline()
      |> dismiss_rtmp_pipeline()
      |> Map.put(:await_recovery_log, true)

    {:noreply, schedule_reconnect(state), :hibernate}
  end

  def handle_info(
        {:DOWN, ref, :process, pid, reason},
        %{rtmp_monitor_ref: ref, rtmp_pipeline: pid} = state
      ) do
    log(state, :warning, "Membrane RTMP publisher exited: #{compact_exit_reason(reason)}")

    state = dismiss_rtmp_pipeline(state)

    if normal_exit?(reason) do
      {:noreply, state, :hibernate}
    else
      {:noreply, schedule_rtmp_reconnect(state), :hibernate}
    end
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state), do: {:noreply, state}

  def handle_info({:sms_membrane, :tracks_ready, _stream_id, fingerprint, summaries}, state) do
    state =
      state
      |> detect_codec_change(fingerprint)
      |> maybe_log_recovery(summaries)

    log(
      state,
      :info,
      "Membrane #{source_label(state)} tracks ready: #{inspect(summaries, charlists: :as_lists)}"
    )

    {:noreply, maybe_start_rtmp_pipeline(state, summaries)}
  end

  def handle_info({:sms_membrane, :track_playable, _stream_id}, state) do
    log(state, :info, "Membrane media stream is playable")
    {:noreply, state}
  end

  def handle_info({:sms_membrane, :rtmp_publish_enabled, _stream_id, track_types}, state) do
    log(state, :info, "Membrane RTMP publish enabled: #{inspect(track_types)}")
    {:noreply, state}
  end

  def handle_info({:sms_membrane, :rtmp_publish_skipped, _stream_id, summaries}, state) do
    log(
      state,
      :warning,
      "Membrane RTMP publish skipped: stream has no H264 video track, tracks=#{inspect(summaries, charlists: :as_lists)}"
    )

    {:noreply, state}
  end

  def handle_info({:sms_membrane, :no_supported_tracks, _stream_id}, state) do
    log(state, :warning, "Membrane found no supported #{source_label(state)} tracks")

    state =
      state
      |> dismiss_pipeline()
      |> dismiss_rtmp_pipeline()

    {:noreply, schedule_reconnect(state), :hibernate}
  end

  def handle_info({EmsLiteStorage, :segment_created, %{path: path}}, state) do
    SegmentIndex.segment_created(state.camera.name, path)
    now = System.monotonic_time(:millisecond)

    {:noreply,
     %{
       state
       | failures: 0,
         last_segment_monotonic_ms: now,
         pipeline_last_segment_monotonic_ms: now
     }}
  end

  def handle_info({BlackholeStorage, :segment_discarded, _metadata}, state) do
    now = System.monotonic_time(:millisecond)

    {:noreply,
     %{
       state
       | failures: 0,
         last_segment_monotonic_ms: now,
         pipeline_last_segment_monotonic_ms: now
     }}
  end

  def handle_info({:EXIT, _pid, _reason}, state), do: {:noreply, state, :hibernate}

  def handle_info(other, state) do
    log(state, :info, "Membrane ignored message: #{inspect(other)}")
    {:noreply, state}
  end

  @impl true
  def terminate(_reason, state) do
    stop_pipeline(state.pipeline)
    stop_pipeline(state.rtmp_pipeline)
    :ok
  end

  defp start_pipeline(state) do
    cancel_timer(state.reconnect_timer)

    segment_seconds = state.config.segment_duration |> round() |> max(1)
    chunk_seconds = segment_seconds |> Kernel.*(2) |> max(6) |> min(120)

    opts =
      %{
        parent: self(),
        stream_id: state.camera.name,
        stream_url: state.camera.source,
        rtmp_url: nil,
        config: state.config,
        camera: state.camera,
        audio_mode: state.audio_mode,
        storage_mode: Config.membrane_storage_mode(state.config, state.camera),
        segment_duration: Membrane.Time.seconds(segment_seconds),
        chunk_target_duration: Membrane.Time.seconds(chunk_seconds)
      }
      |> Map.put(
        :h265_repeat_parameter_sets?,
        Config.membrane_h265_repeat_parameter_sets?(state.config, state.camera)
      )

    case pipeline_module(state).start_link(opts) do
      {:ok, pid, _sup_pid} -> pipeline_started(state, pid)
      {:ok, pid} -> pipeline_started(state, pid)
      {:error, reason} -> schedule_reconnect_after_start_error(state, reason)
    end
  end

  defp pipeline_started(state, pid) do
    ref = Process.monitor(pid)
    log(state, :info, "Membrane #{source_label(state)} pipeline started")

    now = System.monotonic_time(:millisecond)

    %{
      state
      | pipeline: pid,
        monitor_ref: ref,
        reconnect_timer: nil,
        pipeline_started_monotonic_ms: now,
        pipeline_last_segment_monotonic_ms: nil
    }
  end

  defp schedule_reconnect_after_start_error(state, reason) do
    log(
      state,
      :error,
      "Membrane #{source_label(state)} pipeline start failed: #{inspect(reason)}"
    )

    schedule_reconnect(%{state | pipeline: nil, monitor_ref: nil})
  end

  defp start_rtmp_pipeline(state) do
    cancel_timer(state.rtmp_reconnect_timer)

    if rtmp_push?(state.camera.rtmp_push_url) do
      opts = %{
        parent: self(),
        stream_id: state.camera.name,
        stream_url: state.camera.source,
        rtmp_url: state.camera.rtmp_push_url,
        audio_mode: state.audio_mode
      }

      case rtmp_pipeline_module(state).start_link(opts) do
        {:ok, pid, _sup_pid} -> rtmp_pipeline_started(state, pid)
        {:ok, pid} -> rtmp_pipeline_started(state, pid)
        {:error, reason} -> schedule_rtmp_reconnect_after_start_error(state, reason)
      end
    else
      %{state | rtmp_reconnect_timer: nil}
    end
  end

  defp rtmp_pipeline_started(state, pid) do
    ref = Process.monitor(pid)
    log(state, :info, "Membrane RTMP publisher pipeline started")

    %{
      state
      | rtmp_pipeline: pid,
        rtmp_monitor_ref: ref,
        rtmp_reconnect_timer: nil
    }
  end

  defp schedule_rtmp_reconnect_after_start_error(state, reason) do
    log(state, :warning, "Membrane RTMP publisher start failed: #{inspect(reason)}")
    schedule_rtmp_reconnect(%{state | rtmp_pipeline: nil, rtmp_monitor_ref: nil})
  end

  defp runtime_config(%Config{} = config) do
    %Config{
      dvr_root: config.dvr_root,
      segment_duration: config.segment_duration,
      membrane_storage: config.membrane_storage,
      membrane_h265_repeat_parameter_sets: config.membrane_h265_repeat_parameter_sets,
      ems_lite_mirror_enabled: config.ems_lite_mirror_enabled
    }
  end

  defp runtime_camera(%Camera{} = camera) do
    %Camera{
      name: camera.name,
      source: camera.source,
      disable_audio: camera.disable_audio,
      audio_args: camera.audio_args,
      rtmp_push_url: camera.rtmp_push_url,
      membrane_storage: camera.membrane_storage,
      membrane_h265_repeat_parameter_sets: camera.membrane_h265_repeat_parameter_sets,
      ems_lite_mirror_enabled: camera.ems_lite_mirror_enabled
    }
  end

  defp dismiss_pipeline(state) do
    if state.monitor_ref do
      Process.demonitor(state.monitor_ref, [:flush])
    end

    stop_pipeline(state.pipeline)

    %{
      state
      | pipeline: nil,
        monitor_ref: nil,
        pipeline_started_monotonic_ms: nil,
        pipeline_last_segment_monotonic_ms: nil
    }
  end

  defp dismiss_rtmp_pipeline(state) do
    cancel_timer(state.rtmp_reconnect_timer)

    if state.rtmp_monitor_ref do
      Process.demonitor(state.rtmp_monitor_ref, [:flush])
    end

    stop_pipeline(state.rtmp_pipeline)

    %{
      state
      | rtmp_pipeline: nil,
        rtmp_monitor_ref: nil,
        rtmp_reconnect_timer: nil
    }
  end

  defp stop_pipeline(nil), do: :ok

  defp stop_pipeline(pid) when is_pid(pid) do
    if Process.alive?(pid) do
      Process.exit(pid, :shutdown)
    end

    :ok
  end

  defp schedule_reconnect(state), do: schedule_reconnect(state, :media)

  defp schedule_rtmp_reconnect(state) do
    cancel_timer(state.rtmp_reconnect_timer)

    now = System.monotonic_time(:millisecond)
    previous_failures = recent_rtmp_failures(state, now)
    failures = previous_failures + 1
    delay = RtmpFailure.reconnect_delay_ms(failures)

    log(state, :warning, "Membrane RTMP reconnect in #{delay}ms")
    ref = Process.send_after(self(), :rtmp_reconnect, delay)

    %{
      state
      | rtmp_reconnect_timer: ref,
        rtmp_failures: failures,
        last_rtmp_failure_monotonic_ms: now
    }
  end

  defp schedule_reconnect(state, _failure_class) do
    cancel_timer(state.reconnect_timer)
    failures = state.failures + 1

    delay =
      if failures >= @no_segment_failure_threshold and no_recent_segments?(state) do
        @no_segment_reconnect_ms
      else
        @reconnect_base_ms
        |> Kernel.*(Bitwise.bsl(1, min(state.failures, 6)))
        |> min(@reconnect_max_ms)
      end

    log(state, :warning, "Membrane reconnect in #{delay}ms")
    ref = Process.send_after(self(), :reconnect, delay)
    %{state | reconnect_timer: ref, failures: failures}
  end

  defp recent_rtmp_failures(%{last_rtmp_failure_monotonic_ms: nil}, _now), do: 0

  defp recent_rtmp_failures(state, now) do
    if now - state.last_rtmp_failure_monotonic_ms <= @rtmp_failure_reset_ms do
      state.rtmp_failures
    else
      0
    end
  end

  defp no_recent_segments?(%{last_segment_monotonic_ms: nil}), do: true

  defp no_recent_segments?(state) do
    System.monotonic_time(:millisecond) - state.last_segment_monotonic_ms >=
      @segment_stall_ms
  end

  defp schedule_segment_watchdog do
    Process.send_after(self(), :segment_watchdog, @segment_watchdog_ms)
  end

  defp segment_stalled?(%{pipeline: nil}), do: false

  defp segment_stalled?(state) do
    case segment_gap_ms(state) do
      nil -> false
      gap_ms -> gap_ms >= @segment_stall_ms
    end
  end

  defp segment_gap_ms(state) do
    started_at = state.pipeline_last_segment_monotonic_ms || state.pipeline_started_monotonic_ms

    if started_at do
      System.monotonic_time(:millisecond) - started_at
    end
  end

  defp segment_watchdog_summary(state) do
    now = System.monotonic_time(:millisecond)

    "no video segment for #{seconds_since(segment_gap_ms(state))}s " <>
      "(pipeline_age=#{seconds_since(monotonic_age_ms(state.pipeline_started_monotonic_ms, now))}s, " <>
      "last_segment=#{last_segment_label(state.last_segment_monotonic_ms, now)}, " <>
      "failures=#{state.failures}, source=#{source_label(state)})"
  end

  defp monotonic_age_ms(nil, _now), do: nil
  defp monotonic_age_ms(monotonic_ms, now), do: now - monotonic_ms

  defp seconds_since(nil), do: 0
  defp seconds_since(ms), do: div(ms, 1_000)

  defp last_segment_label(nil, _now), do: "never"

  defp last_segment_label(monotonic_ms, now) do
    "#{seconds_since(now - monotonic_ms)}s ago"
  end

  defp cancel_timer(nil), do: :ok

  defp cancel_timer(ref) do
    Process.cancel_timer(ref)
    :ok
  end

  defp maybe_start_rtmp_pipeline(state, summaries) do
    cond do
      not rtmp_push?(state.camera.rtmp_push_url) ->
        state

      rtmp_h264_track?(summaries) ->
        if state.rtmp_pipeline != nil or state.rtmp_reconnect_timer != nil do
          state
        else
          start_rtmp_pipeline(state)
        end

      true ->
        log(
          state,
          :warning,
          "Membrane RTMP publish skipped: stream has no H264 video track, tracks=#{inspect(summaries, charlists: :as_lists)}"
        )

        dismiss_rtmp_pipeline(state)
    end
  end

  defp rtmp_h264_track?(summaries) do
    Enum.any?(summaries, fn
      %{type: :video, encoding: encoding} when is_binary(encoding) ->
        String.upcase(encoding) in ["H264", "AVC"]

      %{type: :video, stream_type: :H264_AVC} ->
        true

      _summary ->
        false
    end)
  end

  defp detect_codec_change(state, fingerprint) do
    case state.last_fingerprint do
      nil ->
        %{state | last_fingerprint: fingerprint}

      ^fingerprint ->
        state

      _old ->
        log(state, :warning, "Membrane SDP codec/parameter change detected")
        %{state | last_fingerprint: fingerprint}
    end
  end

  defp maybe_log_recovery(%{await_recovery_log: true} = state, summaries) do
    log(state, :info, "Membrane stream recovered: #{inspect(summaries, charlists: :as_lists)}")
    %{state | await_recovery_log: false}
  end

  defp maybe_log_recovery(state, _summaries), do: state

  defp normal_exit?(:normal), do: true
  defp normal_exit?(:shutdown), do: true
  defp normal_exit?({:shutdown, _reason}), do: true
  defp normal_exit?(_reason), do: false

  defp audio_mode(%Camera{disable_audio: true}), do: :off
  defp audio_mode(%Camera{audio_args: ["-an"]}), do: :off
  defp audio_mode(_camera), do: :asis

  defp rtmp_push?(url) when is_binary(url), do: String.trim(url) != ""
  defp rtmp_push?(_url), do: false

  defp storage_args(config, camera) do
    case Config.membrane_storage_mode(config, camera) do
      "blackhole" -> ["--storage=blackhole"]
      _other -> []
    end
  end

  defp h265_repeat_parameter_sets_args(config, camera) do
    if Config.membrane_h265_repeat_parameter_sets?(config, camera) do
      []
    else
      ["--h265-repeat-parameter-sets=false"]
    end
  end

  defp pipeline_module(%{source_kind: :http_mpeg_ts}), do: HttpMpegTsReadPipeline
  defp pipeline_module(_state), do: RtspReadPipeline

  defp rtmp_pipeline_module(%{source_kind: :http_mpeg_ts}), do: HttpMpegTsRtmpPublishPipeline
  defp rtmp_pipeline_module(_state), do: RtspRtmpPublishPipeline

  defp source_kind(source) when is_binary(source) do
    cond do
      String.match?(source, ~r/^https?:\/\//i) and ts_path?(source) -> :http_mpeg_ts
      true -> :rtsp
    end
  end

  defp source_kind(_source), do: :rtsp

  defp source_flag(source) do
    case source_kind(source) do
      :http_mpeg_ts -> "http-mpeg-ts"
      :rtsp -> "rtsp"
    end
  end

  defp source_label(%{source_kind: :http_mpeg_ts}), do: "HTTP MPEG-TS"
  defp source_label(_state), do: "RTSP"

  defp ts_path?(source) do
    case URI.parse(source) do
      %URI{path: path} when is_binary(path) -> String.match?(path, ~r/\.ts$/i)
      _other -> false
    end
  end

  defp log(state, level, message) do
    Logger.log(level, "#{state.camera.name}: #{message}")
    FFmpegLogStore.append(state.camera.name, level, message, %{source: log_source()})

    EventLogStore.append(level, "#{state.camera.name}: #{message}", %{
      source: "membrane_producer",
      event: "ingest_producer",
      camera: state.camera.name
    })
  end

  defp compact_exit_reason(
         {:membrane_child_crash, child, {%RuntimeError{message: message}, _stack}}
       ) do
    "child #{inspect(child)} crashed: #{message}"
  end

  defp compact_exit_reason({:membrane_child_crash, child, {%module{} = exception, _stack}}) do
    "child #{inspect(child)} crashed: #{Exception.message(exception)} (#{inspect(module)})"
  end

  defp compact_exit_reason({:membrane_child_crash, child, reason}) do
    "child #{inspect(child)} crashed: #{inspect(reason)}"
  end

  defp compact_exit_reason(reason), do: inspect(reason)
end
