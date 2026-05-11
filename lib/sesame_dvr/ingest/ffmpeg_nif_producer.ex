defmodule SesameDvr.Ingest.FFmpegNifProducer do
  @moduledoc false

  @behaviour SesameDvr.Ingest.Producer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.DVR.InitMap
  alias SesameDvr.Ingest.ArchiveFMP4Committer
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.FFmpegProducer
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Ingest.HLSFragmentCommitter
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LogRedactor
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Version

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
               {:ok, %{init_filename: init_filename}} <-
                 InitMap.start_epoch(output.root, camera.name, start_unix),
               opts = ingest_opts(config, camera, output, init_filename),
               {:ok, ref} <- FFmpegIngest.start(opts) do
            case start_archive_committer(config, camera, output, init_filename) do
              {:ok, committer} ->
                {:ok,
                 %{
                   producer: :ffmpeg_nif,
                   ref: ref,
                   committer_pid: Map.get(committer, :pid),
                   committer_module: Map.get(committer, :module),
                   camera_name: camera.name,
                   source: camera.source,
                   ffmpeg_input_args: camera.ffmpeg_input_args,
                   args: compact_args(opts),
                   started_at_unix: start_unix
                 }}

              {:error, reason} ->
                _ = FFmpegIngest.stop(ref, config.camera_stop_timeout_ms)
                {:error, reason}
            end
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
      archive_committer_running: committer_running?(Map.get(handle, :committer_pid)),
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

  defp ingest_opts(%Config{} = config, %Camera{} = camera, output, init_filename) do
    %{
      camera_name: camera.name,
      source: camera.source,
      playlist_path: Map.fetch!(output, :playlist_path),
      segment_pattern: Map.fetch!(output, :segment_pattern),
      init_filename: init_filename,
      segment_duration: config.segment_duration,
      rtsp_transport_tcp: rtsp_source?(camera.source),
      copy_audio: copy_audio?(camera),
      output_mode: Map.fetch!(output, :output_mode),
      target_request_pid: ArchiveTargetBroker.pid()
    }
  end

  defp producer_output(%Config{} = config, %Camera{} = camera) do
    cond do
      archive_fmp4_direct_writer_enabled?(config) ->
        dir = FileContract.producer_staging_camera_path(config, camera)

        %{
          root: FileContract.producer_staging_root(config),
          dir: dir,
          playlist_path: Path.join(dir, "index.m3u8"),
          segment_pattern: Path.join(dir, "%s000.fmp4"),
          output_mode: "archive_fmp4_direct",
          committer: :archive_fmp4_direct
        }

      archive_fmp4_committer_enabled?(config) ->
        dir = FileContract.producer_staging_camera_path(config, camera)

        %{
          root: FileContract.producer_staging_root(config),
          dir: dir,
          playlist_path: Path.join(dir, "index.m3u8"),
          segment_pattern: Path.join(dir, "%s000.fmp4"),
          output_mode: "archive_fmp4_segments",
          committer: :archive_fmp4
        }

      fragment_committer_enabled?(config) ->
        dir = FileContract.producer_staging_camera_path(config, camera)

        %{
          root: FileContract.producer_staging_root(config),
          dir: dir,
          playlist_path: Path.join(dir, "index.m3u8"),
          segment_pattern: Path.join(dir, "%Y-%m-%d/%H/%Y%m%d_%H%M%S_%%05d.m4s"),
          output_mode: "hls_fmp4_fragments",
          committer: :hls_fragment
        }

      true ->
        dir = FileContract.producer_camera_path(config, camera)

        %{
          root: FileContract.producer_root(config, camera),
          dir: dir,
          playlist_path: Path.join(dir, "index.m3u8"),
          segment_pattern: Path.join(dir, "%Y-%m-%d/%H/%Y%m%d_%H%M%S_%%05d.m4s"),
          output_mode: "hls_fmp4_fragments",
          committer: nil
        }
    end
  end

  defp fragment_committer_enabled?(%Config{storage: %Config.Storage{}}), do: true
  defp fragment_committer_enabled?(_config), do: false

  defp archive_fmp4_committer_enabled?(%Config{storage: %Config.Storage{}}) do
    enabled_env?("SESAME_DVR_FFMPEG_NIF_ARCHIVE_WRITER")
  end

  defp archive_fmp4_committer_enabled?(_config), do: false

  defp archive_fmp4_direct_writer_enabled?(%Config{} = config) do
    archive_fmp4_committer_enabled?(config) and
      not disabled_env?("SESAME_DVR_FFMPEG_NIF_ARCHIVE_DIRECT_WRITER")
  end

  defp disabled_env?(name) do
    case System.get_env(name) do
      nil -> false
      value -> String.downcase(String.trim(value)) in ["0", "false", "no", "off"]
    end
  end

  defp start_archive_committer(
         config,
         camera,
         %{committer: :hls_fragment, dir: dir},
         init_filename
       ) do
    with {:ok, pid} <- HLSFragmentCommitter.start_link(config, camera, dir, init_filename) do
      {:ok, %{pid: pid, module: HLSFragmentCommitter}}
    end
  end

  defp start_archive_committer(
         config,
         camera,
         %{committer: :archive_fmp4, dir: dir},
         _init_filename
       ) do
    with {:ok, pid} <- ArchiveFMP4Committer.start_link(config, camera, dir) do
      {:ok, %{pid: pid, module: ArchiveFMP4Committer}}
    end
  end

  defp start_archive_committer(
         _config,
         _camera,
         %{committer: :archive_fmp4_direct},
         _init_filename
       ),
       do: {:ok, %{}}

  defp start_archive_committer(_config, _camera, _output, _init_filename), do: {:ok, %{}}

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
      "--output-mode",
      Map.fetch!(opts, :output_mode),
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

  defp enabled_env?(name) do
    case System.get_env(name) do
      value when value in ["1", "true", "TRUE", "yes", "YES", "on", "ON"] -> true
      _other -> false
    end
  end
end
