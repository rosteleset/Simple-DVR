defmodule SimpleMediaServer.Camera.FFmpegRunner do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Camera.FFmpegArgs
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.Names

  @signal_poll_ms 100

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera, name: Names.ffmpeg_runner(camera.name))
  end

  def status(camera_name) when is_binary(camera_name) do
    case Registry.lookup(SimpleMediaServer.Registry, {:ffmpeg_runner, camera_name}) do
      [{pid, _value}] -> {:ok, GenServer.call(pid, :status)}
      [] -> {:error, :not_found}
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

    if camera.enabled do
      send(self(), :start_ffmpeg)
    end

    {:ok,
     %{
       camera: camera,
       config: Store.get(),
       recording_enabled: camera.enabled,
       port: nil,
       os_pid: nil,
       restart_timer: nil,
       last_args: []
     }}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply,
     %{
       enabled: state.recording_enabled,
       running: port_alive?(state.port),
       restarting: not is_nil(state.restart_timer),
       os_pid: state.os_pid,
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
  def handle_info({port, {:data, _data}}, %{port: port} = state) do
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
        {:noreply, schedule_restart(%{state | config: config})}

      ffmpeg ->
        start_unix = System.system_time(:second)

        with {:ok, %{init_filename: init_filename}} <-
               InitMap.start_epoch(config.dvr_root, state.camera.name, start_unix),
             {:ok, args} <- FFmpegArgs.build(config, state.camera, init_filename) do
          Logger.info("Starting ffmpeg for #{state.camera.name}")
          Logger.info("Args: #{Enum.join(args, " ")}")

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

          {:noreply,
           %{
             state
             | config: config,
               port: port,
               os_pid: os_pid,
               restart_timer: nil,
               last_args: args
           }}
        else
          {:error, reason} ->
            Logger.error(
              "failed to prepare ffmpeg init epoch for #{state.camera.name}: #{inspect(reason)}"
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

      if state.restart_timer, do: Process.cancel_timer(state.restart_timer)

      stop_ffmpeg(state)
      send(self(), :start_ffmpeg)

      {:noreply,
       %{
         state
         | port: nil,
           os_pid: nil,
           restart_timer: nil
       }}
    else
      Logger.info("#{state.camera.name} ffmpeg restart ignored: recording disabled")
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

  defp restart_after_exit(state, reason) do
    Logger.warning("#{state.camera.name} ffmpeg exited (#{reason}), restarting...")

    state =
      state
      |> Map.put(:port, nil)
      |> Map.put(:os_pid, nil)

    if state.recording_enabled do
      schedule_restart(state)
    else
      state
    end
  end

  defp stop_ffmpeg(%{port: nil}), do: :ok

  defp stop_ffmpeg(%{camera: camera, config: config, os_pid: os_pid, port: port}) do
    Logger.info("Stopping ffmpeg for #{camera.name}")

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

  defp refresh_runtime_state(state) do
    config = Store.get()

    case Store.fetch_camera(state.camera.name) do
      {:ok, camera} ->
        %{state | camera: camera, config: config, recording_enabled: camera.enabled}

      :error ->
        %{state | config: config, recording_enabled: false}
    end
  end
end
