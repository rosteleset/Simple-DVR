defmodule SimpleMediaServer.Ingest.FFmpegProducer do
  @moduledoc false

  @behaviour SimpleMediaServer.Ingest.Producer

  alias SimpleMediaServer.Camera.FFmpegArgs
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.Ingest.FileContract

  @impl true
  def name, do: "ffmpeg"

  @impl true
  def log_source, do: "ffmpeg"

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) when is_integer(start_unix) do
    with {:ok, executable} <- executable(),
         producer_root = FileContract.producer_root(config, camera),
         {:ok, %{init_filename: init_filename}} <-
           InitMap.start_epoch(producer_root, camera.name, start_unix),
         {:ok, args} <- FFmpegArgs.build(config, camera, init_filename),
         port <- open_port(executable, args),
         os_pid = os_pid(port) do
      {:ok,
       %{
         executable: executable,
         port: port,
         os_pid: os_pid,
         args: args,
         started_at_unix: start_unix
       }}
    end
  end

  @impl true
  def stop(nil, _timeout_ms, _signal_poll_ms), do: :ok

  def stop(%{port: nil}, _timeout_ms, _signal_poll_ms), do: :ok

  def stop(%{port: port, os_pid: os_pid}, timeout_ms, signal_poll_ms) do
    if is_integer(os_pid) do
      _ = System.cmd("kill", ["-TERM", Integer.to_string(os_pid)], stderr_to_stdout: true)
    end

    wait_for_exit(port, timeout_ms, signal_poll_ms)

    if alive?(%{port: port}) and is_integer(os_pid) do
      _ = System.cmd("kill", ["-KILL", Integer.to_string(os_pid)], stderr_to_stdout: true)
      wait_for_exit(port, signal_poll_ms * 5, signal_poll_ms)
    end

    close_port(port)
    :ok
  end

  @impl true
  def alive?(%{port: port}) do
    not is_nil(Port.info(port))
  catch
    :error, :badarg -> false
  end

  def alive?(_handle), do: false

  @impl true
  def runtime_info(%{port: port, os_pid: os_pid, args: args, started_at_unix: started_at_unix}) do
    %{
      port: port,
      os_pid: os_pid,
      args: args,
      started_at_unix: started_at_unix
    }
  end

  def runtime_info(_handle) do
    %{port: nil, os_pid: nil, args: [], started_at_unix: nil}
  end

  defp executable do
    case System.find_executable(name()) do
      nil -> {:error, :executable_not_found}
      executable -> {:ok, executable}
    end
  end

  defp open_port(executable, args) do
    Port.open(
      {:spawn_executable, executable},
      [:binary, :exit_status, :use_stdio, :stderr_to_stdout, args: args]
    )
  end

  defp os_pid(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, pid} -> pid
      _other -> nil
    end
  end

  defp wait_for_exit(_port, timeout_ms, _signal_poll_ms) when timeout_ms <= 0, do: :ok

  defp wait_for_exit(port, timeout_ms, signal_poll_ms) do
    if alive?(%{port: port}) do
      Process.sleep(signal_poll_ms)
      wait_for_exit(port, timeout_ms - signal_poll_ms, signal_poll_ms)
    else
      :ok
    end
  end

  defp close_port(port) do
    if alive?(%{port: port}) do
      try do
        Port.close(port)
      rescue
        ArgumentError -> :ok
      end
    else
      :ok
    end
  end
end
