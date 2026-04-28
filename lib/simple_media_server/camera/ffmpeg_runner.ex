defmodule SimpleMediaServer.Camera.FFmpegRunner do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFmpegArgs
  alias SimpleMediaServer.Camera.FFmpegLogStore
  alias SimpleMediaServer.Camera.FFprobe
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Ingest.FileContract
  alias SimpleMediaServer.Names

  @signal_poll_ms 100
  @health_check_ms 10_000
  @max_partial_log_bytes 4_000

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera, name: Names.ffmpeg_runner(camera.name))
  end

  def status(camera_name) when is_binary(camera_name) do
    try do
      case Registry.lookup(SimpleMediaServer.Registry, {:ffmpeg_runner, camera_name}) do
        [{pid, _value}] -> {:ok, GenServer.call(pid, :status, 500)}
        [] -> {:error, :not_found}
      end
    catch
      :exit, reason -> {:error, reason}
    end
  end

  def restart(camera_name, reason) when is_binary(camera_name) do
    case Registry.lookup(SimpleMediaServer.Registry, {:ffmpeg_runner, camera_name}) do
      [{pid, _value}] -> GenServer.cast(pid, {:restart, reason})
      [] -> {:error, :not_found}
    end
  end

  @impl true
  def init(%Camera{} = camera) do
    Process.flag(:trap_exit, true)

    recording_enabled = RuntimeState.runtime_enabled?(camera.name, camera.enabled)

    if recording_enabled do
      send(self(), :start_ffmpeg)
    end

    schedule_health_check()

    {:ok,
     %{
       camera: camera,
       config: Store.get(),
       recording_enabled: recording_enabled,
       port: nil,
       os_pid: nil,
       ffmpeg_started_at_unix: nil,
       restart_timer: nil,
       last_args: [],
       log_partial: ""
     }}
  end

  @impl true
  def handle_call(:status, _from, state) do
    running = port_alive?(state.port)
    started_at_unix = if running, do: Map.get(state, :ffmpeg_started_at_unix)
    uptime_seconds = ffmpeg_uptime_seconds(running, started_at_unix)

    {:reply,
     %{
       enabled: state.recording_enabled,
       running: running,
       restarting: not is_nil(state.restart_timer),
       os_pid: state.os_pid,
       ffmpeg_started_at_unix: started_at_unix,
       ffmpeg_uptime_seconds: uptime_seconds,
       last_args: state.last_args
     }, state}
  end

  @impl true
  def handle_info(:start_ffmpeg, state) do
    state = refresh_runtime_state(state)
    config = state.config

    if not state.recording_enabled do
      {:noreply, %{state | restart_timer: nil}}
    else
      do_start_ffmpeg(config, state)
    end
  end

  @impl true
  def handle_info(:health_check, state) do
    state =
      state
      |> refresh_runtime_state()
      |> recover_missing_ffmpeg()

    schedule_health_check()
    {:noreply, state}
  end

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
    {:noreply, restart_after_exit(state, "exit status #{status}")}
  end

  @impl true
  def handle_info({_port, {:exit_status, _status}}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:EXIT, port, reason}, %{port: port} = state) do
    {:noreply, restart_after_exit(state, "port exit #{inspect(reason)}")}
  end

  @impl true
  def handle_info({:EXIT, _port, _reason}, state) do
    {:noreply, state}
  end

  defp do_start_ffmpeg(config, state) do
    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    case System.find_executable("ffmpeg") do
      nil ->
        Logger.error("ffmpeg executable not found for #{state.camera.name}")
        log_event(state.camera.name, :error, "ffmpeg executable not found")
        {:noreply, schedule_restart(%{state | config: config})}

      ffmpeg ->
        start_unix = System.system_time(:second)
        producer_root = FileContract.producer_root(config, state.camera)

        with {:ok, %{init_filename: init_filename}} <-
               InitMap.start_epoch(producer_root, state.camera.name, start_unix),
             {:ok, args} <- FFmpegArgs.build(config, state.camera, init_filename) do
          Logger.info("Starting ffmpeg for #{state.camera.name}")
          Logger.info("Args: #{Enum.join(args, " ")}")
          log_event(state.camera.name, :info, "Starting ffmpeg")
          log_event(state.camera.name, :info, "Args: #{Enum.join(args, " ")}")

          port =
            Port.open(
              {:spawn_executable, ffmpeg},
              [:binary, :exit_status, :use_stdio, :stderr_to_stdout, args: args]
            )

          os_pid =
            case Port.info(port, :os_pid) do
              {:os_pid, pid} -> pid
              _other -> nil
            end

          FFprobe.start_async(state.camera)

          {:noreply,
           %{
             state
             | config: config,
               port: port,
               os_pid: os_pid,
               ffmpeg_started_at_unix: start_unix,
               restart_timer: nil,
               last_args: args,
               log_partial: ""
           }}
        else
          {:error, reason} ->
            Logger.error(
              "failed to prepare ffmpeg init epoch for #{state.camera.name}: #{inspect(reason)}"
            )

            log_event(
              state.camera.name,
              :error,
              "failed to prepare ffmpeg init epoch: #{inspect(reason)}"
            )

            {:noreply, schedule_restart(%{state | config: config})}
        end
    end
  end

  @impl true
  def handle_cast({:restart, reason}, state) do
    state = refresh_runtime_state(state)

    if state.recording_enabled do
      Logger.warning("#{state.camera.name} ffmpeg restart requested: #{reason}")
      log_event(state.camera.name, :warning, "ffmpeg restart requested: #{reason}")

      if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

      stop_ffmpeg(state)
      send(self(), :start_ffmpeg)

      {:noreply,
       %{
         state
         | port: nil,
           os_pid: nil,
           ffmpeg_started_at_unix: nil,
           restart_timer: nil
       }}
    else
      Logger.info("#{state.camera.name} ffmpeg restart ignored: recording disabled")
      log_event(state.camera.name, :info, "ffmpeg restart ignored: recording disabled")
      {:noreply, state}
    end
  end

  @impl true
  def terminate(_reason, state) do
    stop_ffmpeg(state)
    :ok
  end

  defp schedule_restart(state) do
    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    timer = Process.send_after(self(), :start_ffmpeg, state.config.ffmpeg_restart_delay_ms)
    %{state | restart_timer: timer}
  end

  defp schedule_health_check do
    Process.send_after(self(), :health_check, @health_check_ms)
  end

  defp recover_missing_ffmpeg(%{recording_enabled: false} = state) do
    if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

    if port_alive?(state.port) do
      log_event(state.camera.name, :info, "ffmpeg health check stopped disabled runtime")
      stop_ffmpeg(state)

      %{
        state
        | port: nil,
          os_pid: nil,
          ffmpeg_started_at_unix: nil,
          restart_timer: nil,
          log_partial: ""
      }
    else
      %{state | port: nil, os_pid: nil, ffmpeg_started_at_unix: nil, restart_timer: nil}
    end
  end

  defp recover_missing_ffmpeg(state) do
    cond do
      port_alive?(state.port) ->
        state

      state.restart_timer ->
        %{state | port: nil, os_pid: nil, ffmpeg_started_at_unix: nil}

      true ->
        log_event(
          state.camera.name,
          :warning,
          "ffmpeg health check found no process and no scheduled restart"
        )

        state
        |> Map.put(:port, nil)
        |> Map.put(:os_pid, nil)
        |> Map.put(:ffmpeg_started_at_unix, nil)
        |> Map.put(:log_partial, "")
        |> schedule_restart()
    end
  end

  defp restart_after_exit(state, reason) do
    Logger.warning("#{state.camera.name} ffmpeg exited (#{reason}), restarting...")
    log_event(state.camera.name, :warning, "ffmpeg exited (#{reason}), restarting")

    state =
      state
      |> Map.put(:port, nil)
      |> Map.put(:os_pid, nil)
      |> Map.put(:ffmpeg_started_at_unix, nil)
      |> Map.put(:log_partial, "")

    if state.recording_enabled do
      schedule_restart(state)
    else
      state
    end
  end

  defp stop_ffmpeg(%{port: nil}), do: :ok

  defp stop_ffmpeg(%{camera: camera, config: config, os_pid: os_pid, port: port}) do
    Logger.info("Stopping ffmpeg for #{camera.name}")
    log_event(camera.name, :info, "Stopping ffmpeg")

    if is_integer(os_pid) do
      _ = System.cmd("kill", ["-TERM", Integer.to_string(os_pid)], stderr_to_stdout: true)
    end

    wait_for_exit(port, config.camera_stop_timeout_ms)

    if port_alive?(port) and is_integer(os_pid) do
      _ = System.cmd("kill", ["-KILL", Integer.to_string(os_pid)], stderr_to_stdout: true)
      wait_for_exit(port, @signal_poll_ms * 5)
    end

    close_port(port)
    :ok
  end

  defp wait_for_exit(_port, timeout_ms) when timeout_ms <= 0, do: :ok

  defp wait_for_exit(port, timeout_ms) do
    if port_alive?(port) do
      Process.sleep(@signal_poll_ms)
      wait_for_exit(port, timeout_ms - @signal_poll_ms)
    else
      :ok
    end
  end

  defp close_port(port) do
    if port_alive?(port) do
      try do
        Port.close(port)
      rescue
        ArgumentError -> :ok
      end
    else
      :ok
    end
  end

  defp port_alive?(port) do
    not is_nil(Port.info(port))
  catch
    :error, :badarg -> false
  end

  defp ffmpeg_uptime_seconds(true, started_at_unix) when is_integer(started_at_unix) do
    max(System.system_time(:second) - started_at_unix, 0)
  end

  defp ffmpeg_uptime_seconds(_running, _started_at_unix), do: nil

  defp refresh_runtime_state(state) do
    config = Store.get()

    case Store.fetch_camera(state.camera.name) do
      {:ok, camera} ->
        %{
          state
          | camera: camera,
            config: config,
            recording_enabled: RuntimeState.runtime_enabled?(camera.name, camera.enabled)
        }

      :error ->
        %{state | config: config, recording_enabled: false}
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
      source: "ffmpeg",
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

  defp log_event(camera_name, level, message) do
    FFmpegLogStore.append(camera_name, level, message, %{source: "runner"})

    unless String.starts_with?(message, "Args:") do
      EventLogStore.append(level, "#{camera_name}: #{message}", %{
        source: "ffmpeg_runner",
        event: "ffmpeg",
        camera: camera_name
      })
    end
  end
end
