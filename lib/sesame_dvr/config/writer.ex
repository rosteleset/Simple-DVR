defmodule SesameDvr.Config.Writer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy

  def write(%Config{} = config, path \\ SesameDvr.config_path()) do
    path = Path.expand(path)
    dir = Path.dirname(path)
    tmp_path = Path.join(dir, ".#{Path.basename(path)}.#{System.unique_integer([:positive])}.tmp")
    json = Jason.encode!(to_map(config), pretty: true) <> "\n"

    with :ok <- File.mkdir_p(dir),
         :ok <- File.write(tmp_path, json),
         :ok <- File.rename(tmp_path, path) do
      :ok
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        {:error, reason}
    end
  end

  def to_map(%Config{} = config) do
    %{
      "dvrRoot" => config.dvr_root,
      "ffmpegRestartDelayMs" => config.ffmpeg_restart_delay_ms,
      "cameraStopTimeoutMs" => config.camera_stop_timeout_ms,
      "interfaceLanguage" => config.interface_language,
      "previewEnabled" => config.preview_enabled,
      "previewDuration" => config.preview_duration,
      "previewJpegEnabled" => config.preview_jpeg_enabled,
      "previewJpegScale" => config.preview_jpeg_scale,
      "previewCheckInterval" => config.preview_check_interval,
      "previewMaxConcurrency" => config.preview_max_concurrency,
      "previewMinIntervalMs" => config.preview_min_interval_ms,
      "ffprobeMaxConcurrency" => config.ffprobe_max_concurrency,
      "onvifEventPullIntervalMs" => config.onvif_event_pull_interval_ms,
      "segmentDuration" => config.segment_duration,
      "liveWindow" => config.live_window,
      "ingestProducer" => config.ingest_producer,
      "cleanupIntervalMinutes" => config.cleanup_interval_minutes,
      "archiveStaleRestartEnabled" => config.archive_stale_restart_enabled,
      "archiveStaleRestartAfterSeconds" => config.archive_stale_restart_after_seconds,
      "cameras" => Enum.map(config.cameras, &camera_to_map/1),
      "onvifDevices" => Enum.map(config.onvif_devices, &onvif_device_to_map/1)
    }
    |> put_optional("adminUiPasswordHash", config.admin_ui_password_hash)
    |> put_optional("managementTokenHash", config.management_token_hash)
    |> put_optional("authBackendUrl", config.auth_backend_url)
    |> put_storage(config)
  end

  def global_to_map(%Config{} = config) do
    config
    |> to_map()
    |> Map.delete("adminUiPasswordHash")
    |> Map.delete("managementTokenHash")
    |> Map.delete("cameras")
    |> Map.delete("onvifDevices")
    |> Map.put("authBackendUrl", config.auth_backend_url)
    |> Map.put("adminUiPasswordConfigured", true)
    |> Map.put("adminUiPasswordChangeRequired", not admin_password_configured?(config))
    |> Map.put("managementTokenConfigured", management_token_configured?(config))
    |> Map.put("managementTokenSource", management_token_source(config))
    |> Map.put("supportedInterfaceLanguages", Config.supported_interface_languages())
  end

  def camera_to_map(%Camera{} = camera) do
    %{
      "name" => camera.name,
      "source" => camera.source,
      "enabled" => camera.enabled,
      "disableAudio" => camera.disable_audio,
      "ffmpegInputArgs" => camera.ffmpeg_input_args,
      "ffmpegArgs" => camera.ffmpeg_args
    }
    |> put_optional("retentionDays", camera.retention_days)
    |> put_optional("ingestProducer", camera.ingest_producer)
    |> put_optional("authMode", camera.auth_mode)
    |> put_optional("authToken", camera.auth_token)
  end

  def onvif_device_to_map(%OnvifDevice{} = device) do
    %{
      "id" => device.id,
      "host" => device.host,
      "port" => device.port,
      "path" => device.path,
      "enabled" => device.enabled,
      "eventsEnabled" => device.events_enabled,
      "sourceStreams" => device.source_streams
    }
    |> put_optional("name", device.name)
    |> put_optional("username", device.username)
    |> put_optional("password", device.password)
    |> put_optional("manufacturer", device.manufacturer)
    |> put_optional("model", device.model)
    |> put_optional("firmwareVersion", device.firmware_version)
    |> put_optional("serialNumber", device.serial_number)
    |> put_optional("hardwareId", device.hardware_id)
    |> put_optional("lastStatus", device.last_status)
    |> put_optional("lastError", device.last_error)
    |> put_optional("lastCheckedAt", device.last_checked_at)
    |> put_optional("capabilities", device.capabilities)
    |> put_optional("capabilitiesStatus", device.capabilities_status)
    |> put_optional("capabilitiesError", device.capabilities_error)
    |> put_optional("capabilitiesCheckedAt", device.capabilities_checked_at)
    |> put_optional("eventsRetentionDays", device.events_retention_days)
    |> put_optional("eventsPullIntervalMs", device.events_pull_interval_ms)
  end

  defp put_optional(map, _key, nil), do: map
  defp put_optional(map, key, value), do: Map.put(map, key, value)

  defp put_storage(map, %Config{storage: nil}), do: map

  defp put_storage(map, %Config{dvr_root: dvr_root, storage: %Storage{} = storage}) do
    if storage == Config.default_storage(dvr_root) do
      map
    else
      Map.put(map, "storage", storage_to_map(storage))
    end
  end

  defp storage_to_map(%Storage{} = storage) do
    %{
      "mode" => storage.mode,
      "requireMountpoints" => storage.require_mountpoints,
      "volumes" => Enum.map(storage.volumes, &volume_to_map/1)
    }
    |> put_optional("writePolicy", write_policy_to_map(storage.write_policy))
  end

  defp volume_to_map(%Volume{} = volume) do
    %{
      "id" => volume.id,
      "root" => volume.root,
      "enabled" => volume.enabled,
      "writable" => volume.writable,
      "weight" => volume.weight
    }
    |> put_optional("minFreeBytes", volume.min_free_bytes)
    |> put_optional("maxUsagePercent", volume.max_usage_percent)
    |> put_optional("role", volume.role)
  end

  defp write_policy_to_map(nil), do: nil

  defp write_policy_to_map(%WritePolicy{} = policy) do
    %{
      "type" => policy.type,
      "scope" => policy.scope,
      "volumeId" => policy.volume_id
    }
    |> put_optional("fallback", policy.fallback)
  end

  defp management_token_configured?(%Config{management_token_hash: hash})
       when is_binary(hash) and hash != "" do
    true
  end

  defp management_token_configured?(_config) do
    case SesameDvr.management_token() do
      token when is_binary(token) and token != "" -> true
      _other -> false
    end
  end

  defp admin_password_configured?(%Config{admin_ui_password_hash: hash})
       when is_binary(hash) and hash != "" do
    true
  end

  defp admin_password_configured?(_config), do: false

  defp management_token_source(%Config{management_token_hash: hash})
       when is_binary(hash) and hash != "" do
    "config"
  end

  defp management_token_source(_config) do
    case SesameDvr.management_token() do
      token when is_binary(token) and token != "" -> "environment"
      _other -> "local"
    end
  end
end
