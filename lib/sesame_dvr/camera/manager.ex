defmodule SesameDvr.Camera.Manager do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Camera.AsyncStopper
  alias SesameDvr.Camera.FFmpegRunner
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Storage.ArchiveStorage

  @runtime_supervisor_stop_timeout_ms 15_000
  @runtime_start_already_present_retry_ms 50
  @runtime_start_already_present_retries 20

  def ensure_started(%Camera{} = camera) do
    :ok = ensure_camera_dir(camera.name)

    cond do
      not RuntimeState.runtime_enabled?(camera.name, camera.enabled) ->
        :ok

      true ->
        with :ok <- LicenseGuard.require_valid() do
          :ok = ensure_segment_index_started(camera)
          maybe_notify_legacy_archive_changed(camera.name, :runtime_start)
          ensure_runtime_started(camera)
        end
    end
  end

  def start_runtime(%Camera{} = camera) do
    with :ok <- LicenseGuard.require_valid() do
      :ok = ensure_camera_dir(camera.name)
      :ok = ensure_segment_index_started(camera)
      maybe_notify_legacy_archive_changed(camera.name, :runtime_start)
      ensure_runtime_started(camera)
    end
  end

  defp ensure_runtime_started(%Camera{} = camera) do
    ensure_runtime_started(camera, @runtime_start_already_present_retries)
  end

  defp ensure_runtime_started(%Camera{} = camera, retries_left) do
    child_spec = runtime_child_spec(camera)

    case DynamicSupervisor.start_child(SesameDvr.CameraDynamicSupervisor, child_spec) do
      {:ok, _pid} ->
        EventLogStore.append(:info, "Camera runtime started: #{camera.name}", %{
          source: "manager",
          event: "camera_supervisor_started",
          camera: camera.name,
          processModel: Atom.to_string(SesameDvr.camera_runtime_process_model())
        })

        :ok

      {:error, {:already_started, _pid}} ->
        :ok

      {:error, :already_present} when retries_left > 0 ->
        Process.sleep(@runtime_start_already_present_retry_ms)
        ensure_runtime_started(camera, retries_left - 1)

      {:error, :already_present} ->
        {:error, :already_present}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp runtime_child_spec(%Camera{} = camera) do
    if SesameDvr.camera_runtime_direct?() do
      {SesameDvr.Camera.FFmpegRunner, camera}
    else
      {SesameDvr.Camera.Supervisor, camera}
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
    case runtime_pid(camera_name) do
      {:ok, pid, type} ->
        case stop_runtime_process(pid, type) do
          :ok ->
            mark_runtime_stopped(camera_name)

          {:error, reason} ->
            {:error, reason}
        end

      [] ->
        mark_runtime_stopped(camera_name, log_event?: false)
    end
  end

  def request_stop_runtime(camera_name) when is_binary(camera_name) do
    RuntimeState.set(camera_name, :stopped)

    case runtime_pid(camera_name) do
      {:ok, _pid, :runner} ->
        _ = FFmpegRunner.request_stop(camera_name)
        enqueue_async_stop(camera_name)

      {:ok, _pid, :supervisor} ->
        enqueue_async_stop(camera_name)

      [] ->
        mark_runtime_stopped(camera_name, log_event?: false)
    end
  end

  defp runtime_pid(camera_name) do
    case Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera_name}) do
      [{pid, _value}] ->
        {:ok, pid, :supervisor}

      [] ->
        case Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera_name}) do
          [{pid, _value}] -> {:ok, pid, :runner}
          [] -> []
        end
    end
  end

  defp stop_runtime_process(pid, :supervisor), do: stop_runtime_supervisor(pid)
  defp stop_runtime_process(pid, :runner), do: stop_runtime_runner(pid)

  defp stop_runtime_supervisor(pid) when is_pid(pid) do
    Supervisor.stop(pid, :normal, @runtime_supervisor_stop_timeout_ms)
  catch
    :exit, {:noproc, _reason} -> :ok
    :exit, {:shutdown, _reason} -> :ok
    :exit, reason -> {:error, reason}
  end

  defp stop_runtime_runner(pid) when is_pid(pid) do
    case DynamicSupervisor.terminate_child(SesameDvr.CameraDynamicSupervisor, pid) do
      :ok -> :ok
      {:error, :not_found} -> stop_unowned_runtime_runner(pid)
      {:error, reason} -> {:error, reason}
    end
  catch
    :exit, {:noproc, _reason} -> :ok
    :exit, {:shutdown, _reason} -> :ok
    :exit, reason -> {:error, reason}
  end

  defp stop_unowned_runtime_runner(pid) when is_pid(pid) do
    if Process.alive?(pid) do
      GenServer.stop(pid, :normal, @runtime_supervisor_stop_timeout_ms)
    else
      :ok
    end
  catch
    :exit, {:noproc, _reason} -> :ok
    :exit, {:shutdown, _reason} -> :ok
    :exit, reason -> {:error, reason}
  end

  defp enqueue_async_stop(camera_name) do
    case AsyncStopper.request(camera_name) do
      :ok -> :ok
      {:error, :not_started} -> stop_runtime(camera_name)
      {:error, reason} -> {:error, reason}
    end
  end

  defp mark_runtime_stopped(camera_name, opts \\ []) do
    RuntimeState.clear_status(camera_name)
    SegmentIndex.runtime_stopped(camera_name)

    if Keyword.get(opts, :log_event?, true) do
      EventLogStore.append(:info, "Camera runtime stopped: #{camera_name}", %{
        source: "manager",
        event: "camera_supervisor_stopped",
        camera: camera_name
      })
    end

    :ok
  end

  def ensure_segment_index_started(%Camera{} = camera) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndex.ensure_started(camera)
      |> log_segment_index_start_result(camera.name)
    else
      child_spec = {SegmentIndex, camera}

      SesameDvr.SegmentIndexDynamicSupervisor
      |> DynamicSupervisor.start_child(child_spec)
      |> log_segment_index_start_result(camera.name)
    end
  end

  defp log_segment_index_start_result({:ok, _pid}, camera_name),
    do: log_segment_index_started(camera_name)

  defp log_segment_index_start_result(:ok, camera_name),
    do: log_segment_index_started(camera_name)

  defp log_segment_index_start_result({:error, {:already_started, _pid}}, _camera_name), do: :ok
  defp log_segment_index_start_result({:error, :already_present}, _camera_name), do: :ok
  defp log_segment_index_start_result({:error, reason}, _camera_name), do: {:error, reason}

  defp maybe_notify_legacy_archive_changed(camera_name, reason) when is_binary(camera_name) do
    case Store.get() do
      %Config{storage: nil} -> SegmentIndex.archive_changed(camera_name, reason)
      _config -> :ok
    end
  end

  # Per-camera segment-index lifecycle events are too noisy on large installs:
  # a bulk start/stop of 1000+ streams used to flood EventLogStore and show up
  # as Metrics/logs BEAM reductions. Runtime state already exposes the useful
  # aggregate signal, so keep this path silent.
  defp log_segment_index_started(_camera_name), do: :ok

  defp stop_segment_index(camera_name) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndex.stop(camera_name)
      |> log_segment_index_stop_result(camera_name)
    else
      case Registry.lookup(SesameDvr.Registry, {:segment_index, camera_name}) do
        [{pid, _value}] ->
          SesameDvr.SegmentIndexDynamicSupervisor
          |> DynamicSupervisor.terminate_child(pid)
          |> log_segment_index_stop_result(camera_name)

        [] ->
          :ok
      end
    end
  end

  defp log_segment_index_stop_result(:ok, camera_name), do: log_segment_index_stopped(camera_name)
  defp log_segment_index_stop_result({:error, :not_found}, _camera_name), do: :ok
  defp log_segment_index_stop_result({:error, reason}, _camera_name), do: {:error, reason}

  defp log_segment_index_stopped(_camera_name), do: :ok

  def supervisor_running?(camera_name) when is_binary(camera_name) do
    match?({:ok, _pid, _type}, runtime_pid(camera_name))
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
    ArchiveStorage.ensure_camera_dirs(config, camera_name)
  end
end
