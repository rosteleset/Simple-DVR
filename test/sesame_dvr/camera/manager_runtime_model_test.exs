defmodule SesameDvr.Camera.ManagerRuntimeModelTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store

  setup do
    unique = System.unique_integer([:positive])
    dvr_root = Path.join(System.tmp_dir!(), "sms_manager_runtime_model_#{unique}")

    camera = %Camera{
      name: "runtime_model_cam_#{unique}",
      source: Path.join(dvr_root, "missing-input.mp4"),
      enabled: false
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    old_config = :sys.get_state(Store)
    old_model = Application.fetch_env(:sesame_dvr, :camera_runtime_process_model)
    old_model_env = System.get_env("SESAME_DVR_CAMERA_RUNTIME_PROCESS_MODEL")

    System.delete_env("SESAME_DVR_CAMERA_RUNTIME_PROCESS_MODEL")
    :sys.replace_state(Store, fn _old_state -> config end)
    RuntimeState.clear(camera.name)
    RuntimeState.clear_status(camera.name)

    on_exit(fn ->
      Manager.stop(camera.name)
      RuntimeState.clear(camera.name)
      RuntimeState.clear_status(camera.name)
      restore_app_env(:camera_runtime_process_model, old_model)
      restore_env("SESAME_DVR_CAMERA_RUNTIME_PROCESS_MODEL", old_model_env)
      :sys.replace_state(Store, fn _old_state -> old_config end)
      File.rm_rf(dvr_root)
    end)

    {:ok, camera: camera}
  end

  test "direct runtime model starts one FFmpegRunner process without per-camera supervisor", %{
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :camera_runtime_process_model, :direct)

    assert :ok = Manager.start_runtime(camera)

    assert [{runner_pid, _value}] =
             Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera.name})

    assert Process.alive?(runner_pid)
    assert Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera.name}) == []
    assert Manager.supervisor_running?(camera.name)

    runtime = Manager.runtime_status(camera)
    assert runtime.supervisor_running == true
    assert runtime.running == false

    assert :ok = Manager.stop(camera.name)
    refute Manager.supervisor_running?(camera.name)
    assert Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera.name}) == []
  end

  test "legacy supervisor runtime model remains available", %{camera: camera} do
    Application.put_env(:sesame_dvr, :camera_runtime_process_model, :supervisor)

    assert :ok = Manager.start_runtime(camera)

    assert [{supervisor_pid, _value}] =
             Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera.name})

    assert [{runner_pid, _value}] =
             Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera.name})

    assert Process.alive?(supervisor_pid)
    assert Process.alive?(runner_pid)
    assert Manager.supervisor_running?(camera.name)

    assert :ok = Manager.stop(camera.name)
    refute Manager.supervisor_running?(camera.name)
    assert Registry.lookup(SesameDvr.Registry, {:camera_supervisor, camera.name}) == []
    assert Registry.lookup(SesameDvr.Registry, {:ffmpeg_runner, camera.name}) == []
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
