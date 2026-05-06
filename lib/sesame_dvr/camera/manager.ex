defmodule SesameDvr.Camera.Manager do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard

  def ensure_started(%Camera{} = camera) do
    :ok = ensure_camera_dir(camera.name)
    :ok = ensure_segment_index_started(camera)

    if not camera.enabled do
      :ok
    else
      with :ok <- LicenseGuard.require_valid() do
        SegmentIndex.archive_changed(camera.name, :runtime_start)
        ensure_runtime_started(camera)
      end
    end
  end

  def start_runtime(%Camera{} = camera) do
    with :ok <- LicenseGuard.require_valid() do
      :ok = ensure_camera_dir(camera.name)
      :ok = ensure_segment_index_started(camera)
      SegmentIndex.archive_changed(camera.name, :runtime_start)
      ensure_runtime_started(camera)
    end
  end

  defp ensure_runtime_started(%Camera{} = camera) do
    child_spec = {SesameDvr.Camera.Supervisor, camera}

    case DynamicSupervisor.start_child(SesameDvr.CameraDynamicSupervisor, child_spec) do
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
    case Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera_name}) do
      [{pid, _value}] ->
        case DynamicSupervisor.terminate_child(SesameDvr.CameraDynamicSupervisor, pid) do
          :ok ->
            RuntimeState.clear_status(camera_name)
            SegmentIndex.runtime_stopped(camera_name)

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
        RuntimeState.clear_status(camera_name)
        SegmentIndex.runtime_stopped(camera_name)
        :ok
    end
  end

  def ensure_segment_index_started(%Camera{} = camera) do
    child_spec = {SegmentIndex, camera}

    case DynamicSupervisor.start_child(
           SesameDvr.SegmentIndexDynamicSupervisor,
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
    case Registry.lookup(SesameDvr.Registry, {:segment_index, camera_name}) do
      [{pid, _value}] ->
        case DynamicSupervisor.terminate_child(
               SesameDvr.SegmentIndexDynamicSupervisor,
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
    Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera_name}) != []
  end

  def runtime_status(%Camera{} = camera) do
    runtime = RuntimeState.runtime_status(camera)

    %{
      runtime
      | supervisor_running: runtime.supervisor_running or supervisor_running?(camera.name)
    }
  end

  defp ensure_camera_dir(camera_name) do
    config = Store.get()

    with :ok <- File.mkdir_p(Config.segment_camera_path(config, camera_name)) do
      File.mkdir_p(Config.preview_camera_path(config, camera_name))
    end
  end
end
