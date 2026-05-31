defmodule SesameDvr.LicenseBlockedRuntime do
  @moduledoc false

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Onvif

  def apply(status) when is_map(status) do
    reason = blocked_reason(status)

    with true <- runtime_available?(),
         %{cameras: cameras} <- Store.get() do
      EventLogStore.append(
        :warning,
        "License invalid; stopping camera ingest runtime",
        %{
          source: "license_guard",
          event: "license_blocked_runtime",
          reason: reason,
          cameras: length(cameras)
        }
      )

      Enum.each(cameras, &stop_camera(&1.name, reason))
    else
      _other -> :ok
    end

    :ok
  end

  def apply(_status), do: :ok

  def apply_disabled_feature(status, "onvif") when is_map(status) do
    with true <- onvif_runtime_available?() do
      EventLogStore.append(:warning, "ONVIF feature disabled; stopping event collectors", %{
        source: "license_guard",
        event: "license_feature_disabled_runtime",
        feature: "onvif",
        reason: blocked_reason(status)
      })

      _ = Onvif.stop_all_event_collectors(:license_feature_disabled)
    end

    :ok
  end

  def apply_disabled_feature(status, "dvr_failover") when is_map(status) do
    with true <- runtime_available?(),
         %{cameras: cameras} <- Store.get() do
      backup_cameras = Enum.filter(cameras, &failover_backup_camera?/1)

      EventLogStore.append(:warning, "Failover feature disabled; stopping backup runtimes", %{
        source: "license_guard",
        event: "license_feature_disabled_runtime",
        feature: "dvr_failover",
        reason: blocked_reason(status),
        cameras: length(backup_cameras)
      })

      Enum.each(backup_cameras, fn camera ->
        stop_camera(camera.name, blocked_reason(status))
        RuntimeState.clear(camera.name)
      end)
    end

    :ok
  end

  def apply_disabled_feature(_status, _feature), do: :ok

  defp stop_camera(camera_name, reason) when is_binary(camera_name) do
    case Manager.stop_runtime(camera_name) do
      :ok ->
        :ok

      {:error, stop_reason} ->
        EventLogStore.append(
          :warning,
          "Failed to stop camera ingest runtime after license block: #{camera_name}",
          %{
            source: "license_guard",
            event: "license_blocked_runtime_stop_failed",
            camera: camera_name,
            reason: reason,
            stopReason: inspect(stop_reason)
          }
        )
    end
  end

  defp stop_camera(_camera_name, _reason), do: :ok

  defp runtime_available? do
    Process.whereis(SesameDvr.Config.Store) != nil and
      Process.whereis(SesameDvr.Registry) != nil and
      Process.whereis(SesameDvr.CameraDynamicSupervisor) != nil
  end

  defp onvif_runtime_available? do
    Process.whereis(SesameDvr.Config.Store) != nil and
      Process.whereis(SesameDvr.Registry) != nil and
      Process.whereis(SesameDvr.OnvifEventDynamicSupervisor) != nil
  end

  defp failover_backup_camera?(%{failover: %{mode: "backup"}}), do: true
  defp failover_backup_camera?(_camera), do: false

  defp blocked_reason(status) do
    get_in(status, [:effective, :reason]) ||
      get_in(status, [:error, :reason]) ||
      "license_invalid"
  end
end
