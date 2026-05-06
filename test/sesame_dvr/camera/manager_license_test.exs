defmodule SesameDvr.Camera.ManagerLicenseTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.LicenseGuard

  @now ~U[2026-04-28 12:00:00Z]
  @version_info %{
    buildId: "build-20260428",
    channel: "bootstrap-customer-specific",
    commitSha: "abcdef1234567890",
    protected: true,
    target: %{os: "linux", arch: "amd64"}
  }

  setup do
    unique = System.unique_integer([:positive])
    dvr_root = Path.join(System.tmp_dir!(), "sms_manager_license_#{unique}")

    camera = %Camera{
      name: "license_blocked_cam_#{unique}",
      source: Path.join(dvr_root, "missing-input.mp4"),
      enabled: true
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    old_config = :sys.get_state(Store)
    old_guard = :sys.get_state(LicenseGuard)

    :sys.replace_state(Store, fn _old_state -> config end)
    RuntimeState.clear(camera.name)

    on_exit(fn ->
      Manager.stop(camera.name)
      RuntimeState.clear(camera.name)
      :sys.replace_state(Store, fn _old_state -> old_config end)

      :sys.replace_state(LicenseGuard, fn state ->
        %{
          state
          | status_opts: old_guard.status_opts,
            lease_opts: old_guard.lease_opts,
            renewal_opts: old_guard.renewal_opts,
            blocked_runtime: old_guard.blocked_runtime,
            refresh_interval_ms: old_guard.refresh_interval_ms
        }
      end)

      LicenseGuard.refresh()
      File.rm_rf(dvr_root)
    end)

    {:ok, camera: camera}
  end

  test "does not start camera runtime when effective license is invalid", %{camera: camera} do
    configure_missing_required_license!()

    assert Manager.start_runtime(camera) == {:error, "missing_license"}
    refute Manager.supervisor_running?(camera.name)
    refute RuntimeState.runtime_status(camera).supervisor_running
  end

  defp configure_missing_required_license! do
    missing_path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_manager_license_#{System.unique_integer([:positive])}.json"
      )

    :sys.replace_state(LicenseGuard, fn state ->
      %{
        state
        | status_opts: [
            path: missing_path,
            required: true,
            fingerprint: "host-fp",
            now: @now,
            version_info: @version_info
          ],
          lease_opts: [],
          renewal_opts: [],
          refresh_interval_ms: 0
      }
    end)

    LicenseGuard.refresh()
  end
end
