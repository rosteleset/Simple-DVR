defmodule SimpleMediaServer.Camera.Manager do
  @moduledoc false

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  def ensure_started(%Camera{} = camera) do
    :ok = ensure_camera_dir(camera.name)
    child_spec = {SimpleMediaServer.Camera.Supervisor, camera}

    case DynamicSupervisor.start_child(SimpleMediaServer.CameraDynamicSupervisor, child_spec) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
      {:error, :already_present} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def restart(%Camera{} = camera) do
    with :ok <- stop(camera.name) do
      ensure_started(camera)
    end
  end

  def stop(camera_name) when is_binary(camera_name) do
    case Registry.lookup(SimpleMediaServer.Registry, {:camera_supervisor, camera_name}) do
      [{pid, _value}] ->
        case DynamicSupervisor.terminate_child(SimpleMediaServer.CameraDynamicSupervisor, pid) do
          :ok -> :ok
          {:error, :not_found} -> :ok
          {:error, reason} -> {:error, reason}
        end

      [] ->
        :ok
    end
  end

  def supervisor_running?(camera_name) when is_binary(camera_name) do
    Registry.lookup(SimpleMediaServer.Registry, {:camera_supervisor, camera_name}) != []
  end

  def runtime_status(%Camera{} = camera) do
    runner_status =
      case FFmpegRunner.status(camera.name) do
        {:ok, status} -> status
        {:error, _reason} -> %{running: false, restarting: false, os_pid: nil, last_args: []}
      end

    Map.merge(
      %{
        supervisor_running: supervisor_running?(camera.name)
      },
      runner_status
    )
  end

  defp ensure_camera_dir(camera_name) do
    Store.get().dvr_root
    |> Path.join(camera_name)
    |> File.mkdir_p()
  end
end
