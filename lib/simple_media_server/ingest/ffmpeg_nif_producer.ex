defmodule SimpleMediaServer.Ingest.FFmpegNifProducer do
  @moduledoc false

  @behaviour SimpleMediaServer.Ingest.Producer

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.FileContract
  alias SimpleMediaServer.Native.FFmpegIngest

  @impl true
  def name, do: "ffmpeg_nif"

  @impl true
  def log_source, do: "ffmpeg_nif"

  def compatible?(%Camera{} = camera), do: compatible?(%Config{}, camera)

  def compatible?(%Config{} = config, %Camera{} = camera) do
    camera.ffmpeg_input_args == [] and
      supported_ffmpeg_args?(config, camera) and
      supported_audio_args?(camera) and
      supported_rtmp_audio?(config, camera)
  end

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) when is_integer(start_unix) do
    cond do
      not compatible?(config, camera) ->
        {:error, :unsupported_camera_options}

      not FFmpegIngest.available?() ->
        start_ffmpeg_fallback(config, camera, start_unix)

      true ->
        with producer_root = FileContract.producer_root(config, camera),
             output_dir = FileContract.producer_camera_path(config, camera),
             {:ok, %{init_filename: init_filename}} <-
               InitMap.start_epoch(producer_root, camera.name, start_unix),
             opts = ingest_opts(config, camera, output_dir, init_filename),
             {:ok, ref} <- FFmpegIngest.start(opts) do
          {:ok,
           %{
             producer: :ffmpeg_nif,
             ref: ref,
             camera_name: camera.name,
             source: camera.source,
             ffmpeg_input_args: camera.ffmpeg_input_args,
             args: compact_args(opts),
             started_at_unix: start_unix
           }}
        end
    end
  end

  @impl true
  def stop(nil, _timeout_ms, _signal_poll_ms), do: :ok

  def stop(%{producer: :ffmpeg, handle: handle}, timeout_ms, signal_poll_ms) do
    FFmpegProducer.stop(handle, timeout_ms, signal_poll_ms)
  end

  def stop(%{ref: ref}, _timeout_ms, _signal_poll_ms) do
    _ = FFmpegIngest.stop(ref)
    :ok
  end

  def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

  @impl true
  def alive?(%{producer: :ffmpeg, handle: handle}) do
    FFmpegProducer.alive?(handle)
  end

  def alive?(%{ref: ref}) do
    FFmpegIngest.alive?(ref)
  rescue
    _error -> false
  end

  def alive?(_handle), do: false

  def failure_reason(%{ref: ref}) do
    case FFmpegIngest.status(ref) do
      {:failed, reason} when is_binary(reason) and reason != "" -> reason
      _other -> nil
    end
  rescue
    _error -> nil
  end

  def failure_reason(_handle), do: nil

  @impl true
  def runtime_info(%{producer: :ffmpeg, handle: handle}) do
    FFmpegProducer.runtime_info(handle)
  end

  def runtime_info(%{ref: ref, args: args, started_at_unix: started_at_unix} = handle) do
    stats = ingest_stats(ref)
    persist_runtime_metadata(stats, handle)

    %{
      port: nil,
      os_pid: nil,
      args: args,
      started_at_unix: started_at_unix,
      native_thread_id: Map.get(stats, :nativeThreadId),
      native_thread_name: Map.get(stats, :nativeThreadName),
      ingest_stats: stats
    }
  end

  def runtime_info(_handle) do
    %{
      port: nil,
      os_pid: nil,
      args: [],
      started_at_unix: nil,
      native_thread_id: nil,
      native_thread_name: nil,
      ingest_stats: %{}
    }
  end

  defp start_ffmpeg_fallback(%Config{} = config, %Camera{} = camera, start_unix) do
    with {:ok, handle} <- FFmpegProducer.start(config, camera, start_unix) do
      {:ok, %{producer: :ffmpeg, handle: handle}}
    end
  end

  defp ingest_opts(%Config{} = config, %Camera{} = camera, output_dir, init_filename) do
    %{
      camera_name: camera.name,
      source: camera.source,
      playlist_path: Path.join(output_dir, "index.m3u8"),
      segment_pattern: Path.join(output_dir, "%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s"),
      init_filename: init_filename,
      segment_duration: config.segment_duration,
      rtsp_transport_tcp: rtsp_source?(camera.source),
      copy_audio: copy_audio?(camera),
      rtmp_url: rtmp_url(config, camera)
    }
  end

  defp ingest_stats(ref) do
    FFmpegIngest.stats(ref)
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp persist_runtime_metadata(
         %{metadata: %{streams: streams} = metadata},
         %{camera_name: name, source: source, ffmpeg_input_args: ffmpeg_input_args}
       )
       when is_binary(name) and is_binary(source) and is_list(ffmpeg_input_args) and
              is_list(streams) and streams != [] do
    FFprobeStore.put_runtime_metadata(name, source, ffmpeg_input_args, metadata)
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp persist_runtime_metadata(_stats, _handle), do: :ok

  defp compact_args(opts) do
    args = [
      "ffmpeg_nif",
      "--source",
      redact_url(Map.fetch!(opts, :source)),
      "--hls-time",
      to_string(Map.fetch!(opts, :segment_duration)),
      "--hls-segment-filename",
      Map.fetch!(opts, :segment_pattern),
      Map.fetch!(opts, :playlist_path)
    ]

    case Map.get(opts, :rtmp_url) do
      url when is_binary(url) and url != "" -> args ++ ["--rtmp", redact_url(url)]
      _other -> args
    end
  end

  defp redact_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{userinfo: userinfo} = uri when is_binary(userinfo) ->
        URI.to_string(%URI{uri | userinfo: "<redacted>"})

      _other ->
        url
    end
  end

  defp copy_audio?(%Camera{disable_audio: true}), do: false
  defp copy_audio?(%Camera{audio_args: ["-an"]}), do: false
  defp copy_audio?(_camera), do: true

  defp supported_audio_args?(%Camera{audio_args: []}), do: true
  defp supported_audio_args?(%Camera{audio_args: ["-an"]}), do: true
  defp supported_audio_args?(_camera), do: false

  defp supported_rtmp_audio?(%Config{} = config, %Camera{} = camera) do
    not effective_rtmp_push?(config, camera) or not copy_audio?(camera) or
      rtmp_copy_audio?(camera)
  end

  defp rtmp_copy_audio?(%Camera{} = camera) do
    case ffprobe_summary(camera) do
      %{audioCodec: nil} -> true
      %{audioCodec: codec} when is_binary(codec) -> String.downcase(codec) == "aac"
      _summary -> false
    end
  end

  defp ffprobe_summary(%Camera{} = camera) do
    FFprobeStore.summary_current(camera)
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp supported_ffmpeg_args?(%Config{} = config, %Camera{} = camera) do
    args = camera.ffmpeg_args

    cond do
      args == [] ->
        true

      not effective_rtmp_push?(config, camera) ->
        args in legacy_rtmp_ffmpeg_args() or
          (args == hevc_hls_ffmpeg_args() and hevc_video?(camera))

      args in legacy_rtmp_ffmpeg_args() ->
        true

      true ->
        false
    end
  end

  defp effective_rtmp_push?(%Config{rtmp_push_enabled: true}, %Camera{rtmp_push_url: url})
       when is_binary(url) do
    not rtmp_push_blank?(url)
  end

  defp effective_rtmp_push?(%Config{}, %Camera{}), do: false

  defp legacy_rtmp_ffmpeg_args do
    [
      ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"],
      ["-bsf:v", "dump_extra", "-tag:v", "7", "-max_interleave_delta", "0"]
    ]
  end

  defp hevc_hls_ffmpeg_args, do: ["-tag:v", "hvc1"]

  defp hevc_video?(%Camera{} = camera) do
    case ffprobe_summary(camera) do
      %{videoCodec: codec} when is_binary(codec) ->
        String.downcase(codec) in ["hevc", "h265"]

      _summary ->
        false
    end
  end

  defp rtmp_url(%Config{rtmp_push_enabled: true}, %Camera{rtmp_push_url: url})
       when is_binary(url) do
    if rtmp_push_blank?(url), do: nil, else: String.trim(url)
  end

  defp rtmp_url(%Config{}, %Camera{}), do: nil

  defp rtmp_push_blank?(nil), do: true
  defp rtmp_push_blank?(""), do: true
  defp rtmp_push_blank?(url) when is_binary(url), do: String.trim(url) == ""
  defp rtmp_push_blank?(_url), do: true

  defp rtsp_source?(source) when is_binary(source), do: String.match?(source, ~r/^rtsps?:\/\//i)
  defp rtsp_source?(_source), do: false
end
