defmodule SimpleMediaServer.Camera.Manager do
  @moduledoc false

  alias SimpleMediaServer.Camera.FFmpegRunner
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore

  def ensure_started(%Camera{} = camera) do
    :ok = ensure_camera_dir(camera.name)
    :ok = ensure_segment_index_started(camera)

    if not camera.enabled do
      :ok
    else
      SegmentIndex.archive_changed(camera.name, :runtime_start)
      ensure_runtime_started(camera)
    end
  end

  def start_runtime(%Camera{} = camera) do
    :ok = ensure_camera_dir(camera.name)
    :ok = ensure_segment_index_started(camera)
    SegmentIndex.archive_changed(camera.name, :runtime_start)
    ensure_runtime_started(camera)
  end

  defp ensure_runtime_started(%Camera{} = camera) do
    child_spec = {SimpleMediaServer.Camera.Supervisor, camera}

    case DynamicSupervisor.start_child(SimpleMediaServer.CameraDynamicSupervisor, child_spec) do
      {:ok, _pid} ->
        EventLogStore.append(:info, "Camera runtime supervisor started: #{camera.name}", %{
          source: "manager",
          event: "camera_supervisor_started",
          camera: camera.name
        })

        :ok

      {:error, {:already_started, _pid}} ->
        :ok

      {:error, :already_present} ->
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  def restart(%Camera{} = camera) do
    with :ok <- stop(camera.name) do
      ensure_started(camera)
    end
  end

  def stop(camera_name) when is_binary(camera_name) do
    with :ok <- stop_runtime(camera_name) do
      stop_segment_index(camera_name)
    end
  end

  def stop_runtime(camera_name) when is_binary(camera_name) do
    case Registry.lookup(SimpleMediaServer.Registry, {:camera_supervisor, camera_name}) do
      [{pid, _value}] ->
        case DynamicSupervisor.terminate_child(SimpleMediaServer.CameraDynamicSupervisor, pid) do
          :ok ->
            EventLogStore.append(:info, "Camera runtime supervisor stopped: #{camera_name}", %{
              source: "manager",
              event: "camera_supervisor_stopped",
              camera: camera_name
            })

            :ok

          {:error, :not_found} ->
            :ok

          {:error, reason} ->
            {:error, reason}
        end

      [] ->
        :ok
    end
  end

  def ensure_segment_index_started(%Camera{} = camera) do
    child_spec = {SegmentIndex, camera}

    case DynamicSupervisor.start_child(
           SimpleMediaServer.SegmentIndexDynamicSupervisor,
           child_spec
         ) do
      {:ok, _pid} ->
        EventLogStore.append(:info, "Segment index started: #{camera.name}", %{
          source: "manager",
          event: "segment_index_started",
          camera: camera.name
        })

        :ok

      {:error, {:already_started, _pid}} ->
        :ok

      {:error, :already_present} ->
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp stop_segment_index(camera_name) do
    case Registry.lookup(SimpleMediaServer.Registry, {:segment_index, camera_name}) do
      [{pid, _value}] ->
        case DynamicSupervisor.terminate_child(
               SimpleMediaServer.SegmentIndexDynamicSupervisor,
               pid
             ) do
          :ok ->
            EventLogStore.append(:info, "Segment index stopped: #{camera_name}", %{
              source: "manager",
              event: "segment_index_stopped",
              camera: camera_name
            })

            :ok

          {:error, :not_found} ->
            :ok

          {:error, reason} ->
            {:error, reason}
        end

      [] ->
        :ok
    end
  end

  def supervisor_running?(camera_name) when is_binary(camera_name) do
    Registry.lookup(SimpleMediaServer.Registry, {:camera_supervisor, camera_name}) != []
  end

  def runtime_status(%Camera{} = camera) do
    runtime_override = RuntimeState.get(camera.name)

    runner_status =
      case FFmpegRunner.status(camera.name) do
        {:ok, status} ->
          status

        {:error, _reason} ->
          %{
            running: false,
            restarting: false,
            os_pid: nil,
            ffmpeg_started_at_unix: nil,
            ffmpeg_uptime_seconds: nil,
            last_args: []
          }
      end

    Map.merge(
      %{
        supervisor_running: supervisor_running?(camera.name),
        runtime_desired: RuntimeState.runtime_enabled?(camera.name, camera.enabled),
        runtime_override: runtime_override && Atom.to_string(runtime_override)
      },
      runner_status
    )
  end

  defp ensure_camera_dir(camera_name) do
    config = Store.get()

    with :ok <- File.mkdir_p(Config.segment_camera_path(config, camera_name)) do
      File.mkdir_p(Config.preview_camera_path(config, camera_name))
    end
  end
end
