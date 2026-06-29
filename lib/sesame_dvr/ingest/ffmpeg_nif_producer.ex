defmodule SesameDvr.Ingest.FFmpegNifProducer do
  @moduledoc false

  @behaviour SesameDvr.Ingest.Producer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Ingest.ArchiveCommitQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.ArchiveTargetPlan
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Ingest.PushEndpoint
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LogRedactor
  alias SesameDvr.Native.FFmpegIngest

  @direct_archive_init_filename "self-initializing"
  @rtsp_transport_env "SESAME_DVR_FFMPEG_NIF_RTSP_TRANSPORT"
  @archive_output_mode_env "SESAME_DVR_INGEST_ARCHIVE_OUTPUT_MODE"
  @disable_archive_writes_env "SESAME_DVR_DISABLE_ARCHIVE_WRITES"
  @default_rtsp_transport "tcp"
  @archive_fmp4_direct_mode "archive_fmp4_direct"
  @archive_fmp4_live_buffer_mode "archive_fmp4_live_buffer"
  @archive_fmp4_discard_mode "archive_fmp4_discard"
  @archive_fmp4_temp_only_mode "archive_fmp4_temp_only"

  @impl true
  def name, do: "ffmpeg_nif"

  @impl true
  def log_source, do: "ffmpeg_nif"

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) when is_integer(start_unix) do
    with :ok <- LicenseGuard.require_any_feature(["ffmpeg_nif", "ffmpeg_ingest"]),
         :ok <- require_stream_capacity(config) do
      cond do
        not native_available?() ->
          start_native_unavailable(config, camera, start_unix)

        true ->
          with output = producer_output(config, camera),
               source = ingest_source(camera),
               metadata_source = metadata_source(camera, source),
               opts = ingest_opts(config, camera, source, output, @direct_archive_init_filename),
               {:ok, ref} <- FFmpegIngest.start(opts) do
            {:ok,
             %{
               producer: :ffmpeg_nif,
               ref: ref,
               committer_pid: nil,
               committer_module: nil,
               camera_name: camera.name,
               source: source,
               metadata_source: metadata_source,
               args: compact_args(opts),
               started_at_unix: start_unix
             }}
          end
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def stop(nil, _timeout_ms, _signal_poll_ms), do: :ok

  def stop(
        %{ref: ref, committer_pid: committer_pid, committer_module: module},
        timeout_ms,
        _signal_poll_ms
      ) do
    stop_result = FFmpegIngest.stop(ref, timeout_ms)
    committer_result = stop_archive_committer(module, committer_pid)

    case {stop_result, committer_result} do
      {:ok, :ok} ->
        :ok

      {{:error, reason}, :ok} ->
        {:error, reason}

      {:ok, {:error, reason}} ->
        {:error, reason}

      {{:error, ingest_reason}, {:error, committer_reason}} ->
        {:error, {:ingest_stop_failed, ingest_reason, :committer_stop_failed, committer_reason}}
    end
  end

  def stop(%{ref: ref}, timeout_ms, _signal_poll_ms) do
    FFmpegIngest.stop(ref, timeout_ms)
  end

  def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

  @impl true
  def request_stop(nil), do: :ok

  def request_stop(%{ref: ref}) do
    FFmpegIngest.request_stop(ref)
  end

  def request_stop(_handle), do: :ok

  @impl true
  def alive?(%{ref: ref, committer_pid: committer_pid}) do
    ingest_alive?(ref) and committer_alive_or_not_required?(committer_pid)
  end

  def alive?(%{ref: ref}), do: ingest_alive?(ref)

  def alive?(_handle), do: false

  def failure_reason(%{ref: ref, committer_pid: committer_pid}) do
    native_failure_reason(ref) || committer_failure_reason(committer_pid)
  end

  def failure_reason(%{ref: ref}), do: native_failure_reason(ref)
  def failure_reason(_handle), do: nil

  @impl true
  def health(%{ref: ref}) do
    health = FFmpegIngest.health(ref)

    %{
      alive: Map.get(health, :alive) == true,
      status: Map.get(health, :status),
      failure_reason: Map.get(health, :failureReason),
      native_thread_id: Map.get(health, :nativeThreadId),
      native_thread_name: Map.get(health, :nativeThreadName),
      ingest_stats: compact_health_stats(health)
    }
  rescue
    _error -> default_health()
  catch
    :exit, _reason -> default_health()
  end

  def health(_handle), do: default_health()

  defp ingest_alive?(ref) do
    FFmpegIngest.alive?(ref)
  rescue
    _error -> false
  end

  defp native_failure_reason(ref) do
    case FFmpegIngest.status(ref) do
      {:failed, reason} when is_binary(reason) and reason != "" -> reason
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp committer_alive_or_not_required?(pid) when is_pid(pid), do: Process.alive?(pid)
  defp committer_alive_or_not_required?(_pid), do: true

  defp committer_failure_reason(pid) when is_pid(pid) do
    if Process.alive?(pid), do: nil, else: "archive_committer_not_running"
  end

  defp committer_failure_reason(_pid), do: nil

  @impl true
  def runtime_info(%{ref: _ref, args: _args, started_at_unix: _started_at_unix} = handle) do
    runtime_info(handle, persist_metadata: true)
  end

  def runtime_info(_handle) do
    %{
      port: nil,
      os_pid: nil,
      args: [],
      started_at_unix: nil,
      native_thread_id: nil,
      native_thread_name: nil,
      metadata_persist_result: :skipped,
      ingest_stats: %{}
    }
  end

  def runtime_info(%{ref: ref, args: args, started_at_unix: started_at_unix} = handle, opts) do
    stats = ingest_stats(ref)

    metadata_result =
      if Keyword.get(opts, :persist_metadata, true) do
        persist_runtime_metadata(stats, handle)
      else
        :skipped
      end

    %{
      port: nil,
      os_pid: nil,
      args: args,
      started_at_unix: started_at_unix,
      native_thread_id: Map.get(stats, :nativeThreadId),
      native_thread_name: Map.get(stats, :nativeThreadName),
      archive_committer_running: committer_running?(Map.get(handle, :committer_pid)),
      metadata_persist_result: metadata_result,
      ingest_stats: stats
    }
  end

  def runtime_info(handle, _opts), do: runtime_info(handle)

  defp start_native_unavailable(%Config{}, %Camera{}, _start_unix),
    do: {:error, :ffmpeg_nif_unavailable}

  defp native_available? do
    case Application.get_env(:sesame_dvr, :ffmpeg_ingest_available?) do
      available? when is_function(available?, 0) -> available?.()
      _other -> FFmpegIngest.available?()
    end
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  defp require_stream_capacity(%Config{} = config) do
    running =
      config.cameras
      |> RuntimeState.runtime_statuses()
      |> Map.values()
      |> Enum.count(
        &(Map.get(&1, :running) == true and Map.get(&1, :ingest_producer) == "ffmpeg_nif")
      )

    LicenseGuard.require_limit_available("maxStreams", running)
  end

  defp ingest_opts(%Config{} = config, %Camera{} = camera, source, output, init_filename) do
    source = normalize_ingest_source(source)
    fallback_source = camera |> fallback_source() |> normalize_ingest_source()
    output_mode = effective_output_mode(camera, source, Map.fetch!(output, :output_mode))
    archive_target_plan_json = archive_target_plan_json(config, camera, output_mode)

    %{
      camera_name: camera.name,
      source: source,
      source_type: camera.source_type || "direct",
      fallback_source: fallback_source,
      playlist_path: Map.fetch!(output, :playlist_path),
      segment_pattern: Map.fetch!(output, :segment_pattern),
      init_filename: init_filename,
      segment_duration: effective_segment_duration(config, camera, source),
      rtsp_transport: effective_rtsp_transport(source),
      copy_audio: copy_audio?(camera),
      webrtc_fast_start: camera.webrtc_fast_start == true,
      audio_codec: audio_codec(camera),
      direct_archive_video_timeline_repair_mode:
        camera.direct_archive_video_timeline_repair_mode || "default",
      output_mode: output_mode,
      archive_target_plan_json: archive_target_plan_json,
      target_request_pid: archive_target_pid(output_mode, camera, archive_target_plan_json),
      commit_event_pid: archive_commit_pid(output_mode, camera, archive_target_plan_json)
    }
  end

  @doc false
  def effective_segment_duration(%Config{} = config, %Camera{} = camera, _source),
    do: LiveBuffer.segment_duration(config, camera)

  @doc false
  def effective_output_mode(%Camera{} = camera, source, default_mode)
      when is_binary(default_mode) do
    base_mode =
      cond do
        Camera.static_image?(camera, source) and camera.archive_enabled == false ->
          "static_image_live"

        camera.archive_enabled == false and default_mode == @archive_fmp4_direct_mode ->
          @archive_fmp4_live_buffer_mode

        true ->
          default_mode
      end

    archive_output_mode(base_mode)
  end

  defp archive_output_mode(default_mode)
       when default_mode in [@archive_fmp4_direct_mode, @archive_fmp4_live_buffer_mode] do
    cond do
      env_truthy?(System.get_env(@disable_archive_writes_env)) ->
        @archive_fmp4_discard_mode

      true ->
        @archive_output_mode_env
        |> System.get_env()
        |> normalize_archive_output_mode(default_mode)
    end
  end

  defp archive_output_mode(default_mode), do: default_mode

  defp normalize_archive_output_mode(value, default_mode) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "discard" -> @archive_fmp4_discard_mode
      "disabled" -> @archive_fmp4_discard_mode
      "disable" -> @archive_fmp4_discard_mode
      "none" -> @archive_fmp4_discard_mode
      "no_archive" -> @archive_fmp4_discard_mode
      @archive_fmp4_discard_mode -> @archive_fmp4_discard_mode
      "temp" -> @archive_fmp4_temp_only_mode
      "tmp" -> @archive_fmp4_temp_only_mode
      "temp_only" -> @archive_fmp4_temp_only_mode
      "temp-only" -> @archive_fmp4_temp_only_mode
      "tmp_only" -> @archive_fmp4_temp_only_mode
      "tmp-only" -> @archive_fmp4_temp_only_mode
      "write_temp" -> @archive_fmp4_temp_only_mode
      "write-tmp" -> @archive_fmp4_temp_only_mode
      @archive_fmp4_temp_only_mode -> @archive_fmp4_temp_only_mode
      "direct" -> default_mode
      "normal" -> default_mode
      "default" -> default_mode
      @archive_fmp4_direct_mode -> default_mode
      @archive_fmp4_live_buffer_mode -> @archive_fmp4_live_buffer_mode
      "live_buffer" -> @archive_fmp4_live_buffer_mode
      "live-buffer" -> @archive_fmp4_live_buffer_mode
      _other -> default_mode
    end
  end

  defp normalize_archive_output_mode(_value, default_mode), do: default_mode

  defp env_truthy?(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "" -> false
      "0" -> false
      "false" -> false
      "no" -> false
      "off" -> false
      _other -> true
    end
  end

  defp env_truthy?(_value), do: false

  defp archive_target_pid(@archive_fmp4_discard_mode, %Camera{}, _plan_json), do: nil

  defp archive_target_pid(
         @archive_fmp4_live_buffer_mode,
         %Camera{archive_enabled: false},
         plan_json
       )
       when is_binary(plan_json) and plan_json != "",
       do: nil

  defp archive_target_pid(_output_mode, %Camera{} = camera, _plan_json),
    do: ArchiveTargetBroker.pid(camera.name)

  defp archive_target_plan_json(%Config{} = config, %Camera{} = camera, output_mode) do
    case ArchiveTargetPlan.build(config, camera, output_mode) do
      %{} = plan -> Jason.encode!(plan)
      _other -> ""
    end
  rescue
    _error -> ""
  catch
    :exit, _reason -> ""
  end

  defp archive_commit_pid(output_mode, %Camera{}, _plan_json)
       when output_mode in [@archive_fmp4_discard_mode, @archive_fmp4_temp_only_mode],
       do: nil

  defp archive_commit_pid(@archive_fmp4_direct_mode, %Camera{}, plan_json)
       when is_binary(plan_json) and plan_json != "",
       do: nil

  defp archive_commit_pid(_output_mode, %Camera{} = camera, _plan_json),
    do: ArchiveCommitQueue.pid(camera.name)

  @doc false
  def effective_rtsp_transport(source) do
    if rtsp_source?(source) do
      System.get_env(@rtsp_transport_env)
      |> normalize_rtsp_transport()
    else
      @default_rtsp_transport
    end
  end

  @doc false
  def normalize_ingest_source("hls://" <> rest) when rest != "" do
    "https://" <> rest
  end

  def normalize_ingest_source("HLS://" <> rest) when rest != "" do
    "https://" <> rest
  end

  def normalize_ingest_source(source), do: source

  defp normalize_rtsp_transport(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "udp" -> "udp"
      "tcp" -> "tcp"
      _other -> @default_rtsp_transport
    end
  end

  # Keep TCP as the production default: many RTSP cameras and routed networks
  # rely on interleaved TCP. UDP is an explicit live canary for isolating kernel
  # network CPU pressure, not a silent behavior change.
  defp normalize_rtsp_transport(_value), do: @default_rtsp_transport

  defp ingest_source(%Camera{
         source_type: "push",
         push: %{transport: transport, stream_name: stream_name}
       })
       when is_binary(stream_name) do
    PushEndpoint.pull_url(stream_name, transport: transport)
  end

  defp ingest_source(%Camera{source: source}) when is_binary(source), do: source

  defp metadata_source(%Camera{source: source}, _ingest_source) when is_binary(source), do: source
  defp metadata_source(%Camera{}, ingest_source), do: ingest_source

  defp fallback_source(%Camera{source_type: "direct", fallback_source: source})
       when is_binary(source),
       do: source

  defp fallback_source(%Camera{}), do: nil

  defp producer_output(%Config{}, %Camera{}) do
    %{
      playlist_path: "archive_fmp4_direct",
      segment_pattern: "archive_fmp4_direct",
      output_mode: "archive_fmp4_direct"
    }
  end

  defp stop_archive_committer(module, pid) when is_atom(module) and is_pid(pid),
    do: module.stop(pid)

  defp stop_archive_committer(_module, _pid), do: :ok

  defp committer_running?(pid) when is_pid(pid), do: Process.alive?(pid)
  defp committer_running?(_pid), do: false

  defp ingest_stats(ref) do
    FFmpegIngest.stats(ref)
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp compact_health_stats(health) when is_map(health) do
    %{
      packetsTotal: non_negative_int(Map.get(health, :packetsTotal)),
      bytesIn: non_negative_int(Map.get(health, :bytesIn)),
      videoPackets: non_negative_int(Map.get(health, :videoPackets)),
      audioPackets: non_negative_int(Map.get(health, :audioPackets)),
      lastPacketUnixMs: Map.get(health, :lastPacketUnixMs)
    }
  end

  defp default_health do
    %{
      alive: false,
      status: nil,
      failure_reason: nil,
      native_thread_id: nil,
      native_thread_name: nil,
      ingest_stats: %{}
    }
  end

  defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_int(value) when is_float(value) and value >= 0, do: trunc(value)
  defp non_negative_int(_value), do: 0

  defp persist_runtime_metadata(
         %{metadata: %{streams: streams} = metadata},
         %{camera_name: name, metadata_source: source}
       )
       when is_binary(name) and is_binary(source) and is_list(streams) and streams != [] do
    FFprobeStore.put_runtime_metadata(name, source, metadata)
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp persist_runtime_metadata(_stats, _handle), do: :unavailable

  defp compact_args(opts) do
    case Map.fetch!(opts, :output_mode) do
      "archive_fmp4_direct" ->
        [
          "ffmpeg_nif",
          "--output-mode",
          "archive_fmp4_direct",
          "--source",
          LogRedactor.redact_url(Map.fetch!(opts, :source)),
          "--segment-duration",
          to_string(Map.fetch!(opts, :segment_duration))
        ] ++
          compact_fallback_source_args(opts) ++
          compact_rtsp_transport_args(opts) ++
          [
            "--audio-codec",
            Map.get(opts, :audio_codec, "copy"),
            "--archive-target",
            "broker"
          ]

      "archive_fmp4_discard" ->
        [
          "ffmpeg_nif",
          "--output-mode",
          "archive_fmp4_discard",
          "--source",
          LogRedactor.redact_url(Map.fetch!(opts, :source)),
          "--segment-duration",
          to_string(Map.fetch!(opts, :segment_duration))
        ] ++
          compact_fallback_source_args(opts) ++
          compact_rtsp_transport_args(opts) ++
          [
            "--audio-codec",
            Map.get(opts, :audio_codec, "copy"),
            "--archive-target",
            "none"
          ]

      "archive_fmp4_temp_only" ->
        [
          "ffmpeg_nif",
          "--output-mode",
          "archive_fmp4_temp_only",
          "--source",
          LogRedactor.redact_url(Map.fetch!(opts, :source)),
          "--segment-duration",
          to_string(Map.fetch!(opts, :segment_duration))
        ] ++
          compact_fallback_source_args(opts) ++
          compact_rtsp_transport_args(opts) ++
          [
            "--audio-codec",
            Map.get(opts, :audio_codec, "copy"),
            "--archive-target",
            "broker-temp-only"
          ]

      output_mode ->
        [
          "ffmpeg_nif",
          "--output-mode",
          output_mode,
          "--source",
          LogRedactor.redact_url(Map.fetch!(opts, :source)),
          "--hls-time",
          to_string(Map.fetch!(opts, :segment_duration))
        ] ++
          compact_fallback_source_args(opts) ++
          compact_rtsp_transport_args(opts) ++
          [
            "--audio-codec",
            Map.get(opts, :audio_codec, "copy"),
            "--hls-segment-filename",
            Map.fetch!(opts, :segment_pattern),
            Map.fetch!(opts, :playlist_path)
          ]
    end
  end

  defp compact_rtsp_transport_args(opts) do
    if opts |> Map.fetch!(:source) |> rtsp_source?() do
      ["--rtsp-transport", Map.get(opts, :rtsp_transport, @default_rtsp_transport)]
    else
      []
    end
  end

  defp compact_fallback_source_args(opts) do
    case Map.get(opts, :fallback_source) do
      source when is_binary(source) and source != "" ->
        ["--fallback-source", LogRedactor.redact_url(source)]

      _other ->
        []
    end
  end

  defp copy_audio?(%Camera{disable_audio: true}), do: false
  defp copy_audio?(_camera), do: true

  defp audio_codec(%Camera{disable_audio: true}), do: "none"
  defp audio_codec(%Camera{audio_codec: "aac"}), do: "aac"
  defp audio_codec(_camera), do: "copy"

  defp rtsp_source?(source) when is_binary(source), do: String.match?(source, ~r/^rtsps?:\/\//i)
  defp rtsp_source?(_source), do: false
end
