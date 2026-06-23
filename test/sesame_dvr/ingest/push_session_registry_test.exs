defmodule SesameDvr.Ingest.PushSessionRegistryTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Push
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.LicenseGuard

  setup do
    old_store_state = :sys.get_state(Store)
    old_guard_state = :sys.get_state(LicenseGuard)
    old_push_session_state = :sys.get_state(PushSessionRegistry)

    :sys.replace_state(PushSessionRegistry, fn _state ->
      %{sessions: %{}, stream_index: %{}, auth_failures: []}
    end)

    with_license_features(["edge_agent"])

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      :sys.replace_state(LicenseGuard, fn _state -> old_guard_state end)
      :sys.replace_state(PushSessionRegistry, fn _state -> old_push_session_state end)
    end)

    :ok
  end

  test "trusted publisher can connect to push fallback source" do
    :sys.replace_state(Store, fn _state ->
      %Config{
        cameras: [
          %Camera{
            name: "primary-cam",
            source: "rtsp://primary.example.invalid/stream",
            fallback_sources: [
              %SourceFallback{
                source_type: "push",
                source: "push://fallback-push",
                push: %Push{publisher_kind: "external", stream_name: "fallback-push"}
              }
            ]
          }
        ]
      }
    end)

    assert {:ok, session} = PushSessionRegistry.trusted_connect("fallback-push")

    assert %{
             cameraName: "primary-cam",
             streamName: "fallback-push",
             publisherKind: "external",
             status: "active"
           } = session
  end

  defp with_license_features(features) do
    old_state = :sys.get_state(LicenseGuard)
    cancel_guard_timer(old_state.timer)

    fake_status = %{
      status: "valid",
      valid: true,
      license: %{features: features, limits: %{}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)
  end

  defp cancel_guard_timer(timer) when is_reference(timer), do: Process.cancel_timer(timer)
  defp cancel_guard_timer(_timer), do: :ok
end
