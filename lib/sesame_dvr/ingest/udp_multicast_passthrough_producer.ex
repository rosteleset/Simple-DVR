defmodule SesameDvr.Ingest.UdpMulticastPassthroughProducer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.ArchiveSegmentCommit
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.LogRedactor

  @behaviour SesameDvr.Ingest.Producer

  @scan_ms 500
  @default_segment_duration 4.0
  @tmp_dir_prefix "udp-multicast-passthrough"

  @impl true
  def name, do: "udp_multicast_passthrough"

  @impl true
  def log_source, do: "udp_multicast_passthrough"

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) do
    case GenServer.start_link(__MODULE__, {config, camera, start_unix}) do
      {:ok, pid} ->
        {:ok,
         %{
           pid: pid,
           args: producer_args(camera),
           started_at_unix: start_unix
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  def stop(%{pid: pid}, timeout_ms, _signal_poll_ms) when is_pid(pid) do
    GenServer.stop(pid, :normal, timeout_ms)
  catch
    :exit, _reason -> :ok
  end

  def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

  @impl true
  def request_stop(%{pid: pid}) when is_pid(pid) do
    send(pid, :stop)
    :ok
  end

  def request_stop(_handle), do: :ok

  @impl true
  def alive?(%{pid: pid}) when is_pid(pid), do: Process.alive?(pid)
  def alive?(_handle), do: false

  def failure_reason(%{pid: pid}) when is_pid(pid) do
    if Process.alive?(pid) do
      GenServer.call(pid, :failure_reason, 1_000)
    else
      "udp_multicast_passthrough_not_running"
    end
  catch
    :exit, _reason -> nil
  end

  def failure_reason(_handle), do: nil

  @impl true
  def runtime_info(handle), do: runtime_info(handle, [])

  def runtime_info(%{pid: pid, args: args, started_at_unix: started_at_unix}, _opts)
      when is_pid(pid) do
    stats =
      if Process.alive?(pid) do
        GenServer.call(pid, :stats, 1_000)
      else
        %{}
      end

    %{
      port: nil,
      os_pid: Map.get(stats, :osPid),
      args: args,
      started_at_unix: started_at_unix,
      native_thread_id: nil,
      native_thread_name: nil,
      metadata_persist_result: :skipped,
      ingest_stats: stats
    }
  catch
    :exit, _reason ->
      runtime_info(nil)
  end

  def runtime_info(_handle, _opts) do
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

  @impl true
  def init({%Config{} = config, %Camera{} = camera, start_unix}) do
    with {:ok, source} <- normalize_source(camera.source),
         {:ok, ffmpeg} <- ffmpeg_executable(),
         {:ok, tmp_dir} <- prepare_tmp_dir(config, camera),
         duration <- segment_duration(config, camera),
         {:ok, port, args, os_pid} <- start_ffmpeg(ffmpeg, source, duration, tmp_dir) do
      stats = empty_stats(os_pid, tmp_dir, duration)

      state = %{
        config: config,
        camera: camera,
        source: source,
        segment_commit: ArchiveSegmentCommit.new(config),
        started_at_unix: start_unix,
        segment_duration: duration,
        tmp_dir: tmp_dir,
        port: port,
        ffmpeg_args: args,
        ffmpeg_exited?: false,
        ffmpeg_exit_status: nil,
        generated_unix_ms: nil,
        last_error: nil,
        stats: stats,
        timer_ref: nil,
        log_tail: :queue.new()
      }

      {:ok, schedule_scan(state, 0)}
    else
      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def terminate(_reason, state) do
    close_port(Map.get(state, :port))
    cleanup_tmp_dir(Map.get(state, :tmp_dir))
    :ok
  end

  @impl true
  def handle_call(:stats, _from, state), do: {:reply, state.stats, state}
  def handle_call(:failure_reason, _from, state), do: {:reply, state.last_error, state}

  @impl true
  def handle_info(:scan, state) do
    state =
      state
      |> Map.put(:timer_ref, nil)
      |> process_closed_segments()

    if state.ffmpeg_exited? do
      {:stop, {:ffmpeg_exit, state.ffmpeg_exit_status}, state}
    else
      {:noreply, schedule_scan(state)}
    end
  end

  def handle_info({port, {:data, data}}, %{port: port} = state) do
    {:noreply, append_log(state, data)}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    reason = "ffmpeg_exit_status=#{status}"

    state =
      state
      |> put_error(reason)
      |> put_in([:stats, :ffmpegExitStatus], status)
      |> Map.put(:ffmpeg_exited?, true)
      |> Map.put(:ffmpeg_exit_status, status)

    {:noreply, schedule_scan(state, 0)}
  end

  def handle_info(:stop, state), do: {:stop, :normal, state}
  def handle_info(_message, state), do: {:noreply, state}

  defp producer_args(%Camera{} = camera) do
    ["udp_multicast_passthrough", "--source", camera.source || ""]
  end

  defp normalize_source(source) when is_binary(source) do
    case String.trim(source) do
      "" -> {:error, :missing_udp_multicast_source}
      trimmed -> {:ok, trimmed}
    end
  end

  defp normalize_source(_source), do: {:error, :missing_udp_multicast_source}

  defp ffmpeg_executable do
    case System.find_executable("ffmpeg") do
      path when is_binary(path) -> {:ok, path}
      _other -> {:error, :ffmpeg_executable_not_found}
    end
  end

  defp prepare_tmp_dir(%Config{} = config, %Camera{name: camera_name}) do
    root = Path.join([config.dvr_root || "/var/dvr", "tmp", @tmp_dir_prefix])
    safe_camera = Regex.replace(~r/[^A-Za-z0-9._-]+/, camera_name, "_")
    tmp_dir = Path.join(root, "#{safe_camera}-#{System.unique_integer([:positive])}")

    case File.mkdir_p(tmp_dir) do
      :ok -> {:ok, tmp_dir}
      {:error, reason} -> {:error, {:tmp_dir_failed, reason}}
    end
  end

  defp start_ffmpeg(ffmpeg, source, duration, tmp_dir) do
    output = Path.join(tmp_dir, "segment-%09d.ts")

    args = [
      "-hide_banner",
      "-nostdin",
      "-loglevel",
      "warning",
      "-fflags",
      "+genpts",
      "-i",
      source,
      "-map",
      "0",
      "-c",
      "copy",
      "-f",
      "segment",
      "-segment_time",
      format_duration(duration),
      "-segment_format",
      "mpegts",
      "-reset_timestamps",
      "1",
      output
    ]

    port =
      Port.open({:spawn_executable, ffmpeg}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: args
      ])

    os_pid =
      case Port.info(port, :os_pid) do
        {:os_pid, pid} -> pid
        _other -> nil
      end

    {:ok, port, args, os_pid}
  rescue
    error -> {:error, {:ffmpeg_start_failed, error}}
  end

  defp format_duration(duration) when is_number(duration) and duration > 0 do
    :erlang.float_to_binary(duration * 1.0, decimals: 3)
  end

  defp format_duration(_duration), do: "4.000"

  defp segment_duration(%Config{} = config, %Camera{} = camera) do
    case LiveBuffer.segment_duration(config, camera) do
      value when is_number(value) and value > 0 -> value
      _other -> @default_segment_duration
    end
  end

  defp process_closed_segments(%{tmp_dir: tmp_dir} = state) do
    files = segment_files(tmp_dir)
    closed_files = if state.ffmpeg_exited?, do: files, else: Enum.drop(files, -1)

    state =
      closed_files
      |> Enum.reduce(state, &process_segment_file/2)
      |> put_in([:stats, :tempPendingSegments], max(length(files) - length(closed_files), 0))

    state
  end

  defp segment_files(tmp_dir) when is_binary(tmp_dir) do
    case File.ls(tmp_dir) do
      {:ok, files} ->
        files
        |> Enum.filter(&String.ends_with?(&1, ".ts"))
        |> Enum.sort()
        |> Enum.map(&Path.join(tmp_dir, &1))

      {:error, _reason} ->
        []
    end
  end

  defp segment_files(_tmp_dir), do: []

  defp process_segment_file(path, state) do
    case File.read(path) do
      {:ok, body} ->
        state = write_segment(path, body, state)

        if state.last_error == nil do
          _ = File.rm(path)
        end

        state

      {:error, reason} ->
        put_error(state, "segment_read_failed:#{inspect(reason)}")
    end
  end

  defp write_segment(path, body, state) do
    {unix_ms, state} = segment_unix_ms(state, state.segment_duration)
    duration = state.segment_duration || @default_segment_duration
    started_ns = System.monotonic_time(:nanosecond)

    with {:ok, target} <-
           FileContract.hls_passthrough_segment_target(state.config, state.camera, unix_ms),
         metadata <- hls_segment_metadata(target, body, duration, path),
         :ok <- maybe_write_hls_segment(target, body),
         {:ok, segment_commit} <-
           ArchiveSegmentCommit.register(
             state.segment_commit,
             state.camera,
             target,
             metadata,
             unix_ms,
             Map.get(metadata, :duration, @default_segment_duration)
           ) do
      write_ns = System.monotonic_time(:nanosecond) - started_ns

      state
      |> Map.put(:segment_commit, segment_commit)
      |> update_stats(byte_size(body), unix_ms, write_ns)
      |> clear_error()
    else
      {:error, reason} ->
        put_error(state, "segment_write_failed:#{inspect(reason)}")

      other ->
        put_error(state, "segment_write_failed:#{inspect(other)}")
    end
  end

  defp hls_segment_metadata(target, body, duration, source_path) do
    target
    |> base_hls_segment_metadata(body, duration, source_path)
    |> maybe_put_memory_payload(target, body)
  end

  defp base_hls_segment_metadata(_target, body, duration, source_path) do
    %{
      layout: :hls_passthrough,
      bytes: byte_size(body),
      duration: duration || @default_segment_duration,
      duration_exact: true,
      source_uri: Path.basename(source_path)
    }
  end

  defp maybe_put_memory_payload(metadata, %{volume_id: volume_id}, body) when is_binary(body) do
    if volume_id == LiveBuffer.memory_volume_id() do
      Map.put(metadata, :payload, body)
    else
      metadata
    end
  end

  defp maybe_put_memory_payload(metadata, _target, _body), do: metadata

  defp maybe_write_hls_segment(%{volume_id: volume_id} = target, body) do
    if volume_id == LiveBuffer.memory_volume_id() do
      :ok
    else
      case FileContract.write_archive_segment_direct(target, body,
             register_index: false,
             io_lane: :archive_write,
             io_volume: target.volume
           ) do
        {:ok, _target} -> :ok
        {:error, _reason} = error -> error
      end
    end
  end

  defp segment_unix_ms(state, duration) do
    duration =
      case duration do
        value when is_number(value) and value > 0 -> value
        _other -> @default_segment_duration
      end

    step_ms = max(trunc(duration * 1_000), 1)
    now_ms = System.system_time(:millisecond)
    previous_ms = Map.get(state, :generated_unix_ms)

    unix_ms =
      if is_integer(previous_ms),
        do: max(now_ms, previous_ms + step_ms),
        else: now_ms

    {unix_ms, %{state | generated_unix_ms: unix_ms}}
  end

  defp update_stats(state, bytes, unix_ms, write_ns) do
    update_in(state.stats, fn stats ->
      %{
        stats
        | packetsTotal: stats.packetsTotal + 1,
          bytesIn: stats.bytesIn + bytes,
          writePacketNs: stats.writePacketNs + max(write_ns, 0),
          lastPacketUnixMs: unix_ms
      }
    end)
  end

  defp clear_error(state), do: %{state | last_error: nil}

  defp put_error(state, reason) do
    reason = LogRedactor.redact_text(to_string(reason))
    Logger.debug("udp multicast passthrough producer #{state.camera.name}: #{reason}")
    %{state | last_error: reason}
  end

  defp append_log(state, data) when is_binary(data) do
    line =
      data
      |> LogRedactor.redact_text()
      |> String.trim()

    if line == "" do
      state
    else
      {tail, order} = trim_log(:queue.in(line, state.log_tail), 12)

      state
      |> Map.put(:log_tail, order)
      |> put_in([:stats, :lastLog], tail)
    end
  end

  defp append_log(state, _data), do: state

  defp trim_log(queue, limit) do
    queue = trim_log_queue(queue, limit)
    {queue |> :queue.to_list() |> Enum.join("\n"), queue}
  end

  defp trim_log_queue(queue, limit) do
    if :queue.len(queue) <= limit do
      queue
    else
      case :queue.out(queue) do
        {{:value, _line}, queue} -> trim_log_queue(queue, limit)
        {:empty, queue} -> queue
      end
    end
  end

  defp schedule_scan(state, delay \\ @scan_ms) do
    %{state | timer_ref: Process.send_after(self(), :scan, delay)}
  end

  defp close_port(port) when is_port(port) do
    Port.close(port)
  catch
    :exit, _reason -> :ok
  end

  defp close_port(_port), do: :ok

  defp cleanup_tmp_dir(tmp_dir) when is_binary(tmp_dir), do: File.rm_rf(tmp_dir)
  defp cleanup_tmp_dir(_tmp_dir), do: :ok

  defp empty_stats(os_pid, tmp_dir, duration) do
    %{
      packetsTotal: 0,
      bytesIn: 0,
      writePacketNs: 0,
      lastPacketUnixMs: nil,
      osPid: os_pid,
      tempDir: tmp_dir,
      tempPendingSegments: 0,
      segmentDuration: duration,
      ffmpegExitStatus: nil,
      lastLog: nil,
      sourceFallbackConfigured: false,
      sourceFallbackAttempts: 0,
      sourceFallbackActive: false
    }
  end
end
