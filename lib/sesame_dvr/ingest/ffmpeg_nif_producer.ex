defmodule SesameDvr.Ingest.FFmpegNifProducer do
  @moduledoc false

  @behaviour SesameDvr.Ingest.Producer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.DVR.InitMap
  alias SesameDvr.Ingest.FFmpegProducer
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LogRedactor
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Version

  @impl true
  def name, do: "ffmpeg_nif"

  @impl true
  def log_source, do: "ffmpeg_nif"

  def compatible?(%Camera{} = camera), do: compatible?(%Config{}, camera)

  def compatible?(%Config{}, %Camera{}), do: true

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) when is_integer(start_unix) do
    with :ok <- LicenseGuard.require_any_feature(["ffmpeg_nif", "ffmpeg_ingest"]),
         :ok <- require_stream_capacity(config) do
      cond do
        not native_available?() ->
          start_native_unavailable(config, camera, start_unix)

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
    else
      {:error, reason} -> {:error, reason}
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

  def runtime_info(%{producer: :ffmpeg, handle: handle}, _opts) do
    FFmpegProducer.runtime_info(handle)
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
      metadata_persist_result: metadata_result,
      ingest_stats: stats
    }
  end

  def runtime_info(handle, _opts), do: runtime_info(handle)

  defp start_ffmpeg_fallback(%Config{} = config, %Camera{} = camera, start_unix) do
    with {:ok, handle} <- FFmpegProducer.start(config, camera, start_unix) do
      {:ok, %{producer: :ffmpeg, handle: handle}}
    end
  end

  defp start_native_unavailable(%Config{} = config, %Camera{} = camera, start_unix) do
    if Version.protected?() do
      {:error, :ffmpeg_nif_unavailable}
    else
      start_ffmpeg_fallback(config, camera, start_unix)
    end
  end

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

  defp ingest_opts(%Config{} = config, %Camera{} = camera, output_dir, init_filename) do
    %{
      camera_name: camera.name,
      source: camera.source,
      playlist_path: Path.join(output_dir, "index.m3u8"),
      segment_pattern: Path.join(output_dir, "%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s"),
      init_filename: init_filename,
      segment_duration: config.segment_duration,
      rtsp_transport_tcp: rtsp_source?(camera.source),
      copy_audio: copy_audio?(camera)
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
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp persist_runtime_metadata(_stats, _handle), do: :unavailable

  defp compact_args(opts) do
    args = [
      "ffmpeg_nif",
      "--source",
      LogRedactor.redact_url(Map.fetch!(opts, :source)),
      "--hls-time",
      to_string(Map.fetch!(opts, :segment_duration)),
      "--hls-segment-filename",
      Map.fetch!(opts, :segment_pattern),
      Map.fetch!(opts, :playlist_path)
    ]

    args
  end

  defp copy_audio?(%Camera{disable_audio: true}), do: false
  defp copy_audio?(_camera), do: true

  defp rtsp_source?(source) when is_binary(source), do: String.match?(source, ~r/^rtsps?:\/\//i)
  defp rtsp_source?(_source), do: false
end
