defmodule SesameDvr.Config.Writer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Agent
  alias SesameDvr.Config.AgentCamera
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Camera.Push
  alias SesameDvr.Config.Camera.SourceFallback
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant, as: MultiBitrateVariant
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
      "previewMp4CacheEnabled" => config.preview_mp4_cache_enabled,
      "previewDuration" => config.preview_duration,
      "previewJpegEnabled" => config.preview_jpeg_enabled,
      "previewJpegScale" => config.preview_jpeg_scale,
      "previewCheckInterval" => config.preview_check_interval,
      "previewMaxConcurrency" => config.preview_max_concurrency,
      "previewMaxCandidatesPerScan" => config.preview_max_candidates_per_scan,
      "previewMinIntervalMs" => config.preview_min_interval_ms,
      "ffprobeMaxConcurrency" => config.ffprobe_max_concurrency,
      "onvifEventPullIntervalMs" => config.onvif_event_pull_interval_ms,
      "eventArchivePaddingBeforeMs" => config.event_archive_padding_before_ms,
      "eventArchivePaddingAfterMs" => config.event_archive_padding_after_ms,
      "segmentDuration" => config.segment_duration,
      "liveWindow" => config.live_window,
      "ingestProducer" => config.ingest_producer,
      "cleanupIntervalMinutes" => config.cleanup_interval_minutes,
      "archiveStaleRestartEnabled" => config.archive_stale_restart_enabled,
      "archiveStaleRestartAfterSeconds" => config.archive_stale_restart_after_seconds,
      "cameras" => Enum.map(config.cameras, &camera_to_map/1),
      "multiBitrateStreams" =>
        Enum.map(config.multi_bitrate_streams, &multi_bitrate_stream_to_map/1),
      "onvifDevices" => Enum.map(config.onvif_devices, &onvif_device_to_map/1),
      "agents" => Enum.map(config.agents, &agent_to_map/1),
      "agentCameras" => Enum.map(config.agent_cameras, &agent_camera_to_map/1)
    }
    |> put_optional("adminUiPasswordHash", config.admin_ui_password_hash)
    |> put_optional("managementTokenHash", config.management_token_hash)
    |> put_optional("metricsAuthMode", config.metrics_auth_mode)
    |> put_optional("metricsBearerTokenHash", config.metrics_bearer_token_hash)
    |> put_optional("metricsBasicUsername", config.metrics_basic_username)
    |> put_optional("metricsBasicPasswordHash", config.metrics_basic_password_hash)
    |> put_optional("authBackendUrl", config.auth_backend_url)
    |> put_optional("whepExternalBaseUrl", config.whep_external_base_url)
    |> put_optional(
      "webrtcUdpPortRange",
      Config.udp_port_range_to_string(config.webrtc_udp_port_range)
    )
    |> put_storage(config)
  end

  def global_to_map(%Config{} = config) do
    config
    |> to_map()
    |> maybe_delete_default_storage(config)
    |> Map.delete("adminUiPasswordHash")
    |> Map.delete("managementTokenHash")
    |> Map.delete("metricsBearerTokenHash")
    |> Map.delete("metricsBasicPasswordHash")
    |> Map.delete("cameras")
    |> Map.delete("multiBitrateStreams")
    |> Map.delete("onvifDevices")
    |> Map.delete("agents")
    |> Map.delete("agentCameras")
    |> Map.put("authBackendUrl", config.auth_backend_url)
    |> Map.put("whepExternalBaseUrl", config.whep_external_base_url)
    |> Map.put(
      "webrtcUdpPortRange",
      Config.udp_port_range_to_string(config.webrtc_udp_port_range)
    )
    |> Map.put("adminUiPasswordConfigured", true)
    |> Map.put("adminUiPasswordChangeRequired", not admin_password_configured?(config))
    |> Map.put("managementTokenConfigured", management_token_configured?(config))
    |> Map.put("managementTokenSource", management_token_source(config))
    |> Map.put("metricsBasicUsername", config.metrics_basic_username)
    |> Map.put("metricsBearerTokenConfigured", configured_hash?(config.metrics_bearer_token_hash))
    |> Map.put(
      "metricsBasicPasswordConfigured",
      configured_hash?(config.metrics_basic_password_hash)
    )
    |> Map.put("supportedInterfaceLanguages", Config.supported_interface_languages())
  end

  def camera_to_map(%Camera{} = camera) do
    %{
      "name" => camera.name,
      "source" => camera.source,
      "sourceType" => camera.source_type,
      "enabled" => camera.enabled,
      "archiveEnabled" => camera.archive_enabled,
      "disableAudio" => camera.disable_audio,
      "webrtcFastStart" => camera.webrtc_fast_start
    }
    |> put_optional("displayName", camera.display_name)
    |> put_source_fallbacks(camera)
    |> put_optional("push", push_to_map(camera.push))
    |> put_optional("retentionDays", camera.retention_days)
    |> Map.put("eventArchiveRetentionEnabled", camera.event_archive_retention_enabled)
    |> put_optional("eventArchiveMaxBytes", camera.event_archive_max_bytes)
    |> put_optional("eventArchiveMaxDuration", camera.event_archive_max_duration)
    |> put_optional("eventArchiveMaxAge", camera.event_archive_max_age)
    |> put_optional("eventArchivePaddingBeforeMs", camera.event_archive_padding_before_ms)
    |> put_optional("eventArchivePaddingAfterMs", camera.event_archive_padding_after_ms)
    |> Map.put("timelapseEnabled", camera.timelapse_enabled)
    |> put_optional("timelapseFramesPerHour", camera.timelapse_frames_per_hour)
    |> put_optional("timelapseRetentionDays", camera.timelapse_retention_days)
    |> put_optional("timelapsePlaybackFps", camera.timelapse_playback_fps)
    |> put_optional("audioCodec", camera.audio_codec)
    |> put_optional(
      "directArchiveVideoTimelineRepairMode",
      camera.direct_archive_video_timeline_repair_mode
    )
    |> put_optional("ingestProducer", camera.ingest_producer)
    |> put_failover(camera.failover)
    |> put_optional("authMode", camera.auth_mode)
    |> put_optional("authToken", camera.auth_token)
  end

  defp put_source_fallbacks(map, %Camera{fallback_sources: [_ | _] = fallbacks}) do
    Map.put(map, "fallbackSources", Enum.map(fallbacks, &source_fallback_to_map/1))
  end

  defp put_source_fallbacks(map, %Camera{fallback_source: fallback_source}) do
    put_optional(map, "fallbackSource", fallback_source)
  end

  defp source_fallback_to_map(%SourceFallback{} = fallback) do
    %{
      "sourceType" => fallback.source_type,
      "source" => fallback.source
    }
    |> put_optional("id", fallback.id)
    |> put_optional("label", fallback.label)
    |> put_optional("push", push_to_map(fallback.push))
    |> put_optional("switchAfterInputAbsentSec", fallback.switch_after_input_absent_sec)
    |> put_optional("switchAfterVideoAbsentSec", fallback.switch_after_video_absent_sec)
  end

  defp put_failover(map, %Failover{mode: "none"} = failover) do
    if empty_failover?(failover) do
      map
    else
      Map.put(map, "failover", failover_to_map(failover))
    end
  end

  defp put_failover(map, %Failover{} = failover),
    do: Map.put(map, "failover", failover_to_map(failover))

  defp put_failover(map, _failover), do: map

  defp empty_failover?(%Failover{} = failover) do
    failover == %Failover{}
  end

  defp failover_to_map(%Failover{} = failover) do
    %{
      "mode" => failover.mode
    }
    |> put_optional("peerUrl", failover.peer_url)
    |> put_optional("repair", repair_to_map(failover))
    |> put_optional("pollIntervalSec", failover.poll_interval_sec)
    |> put_optional("failureThreshold", failover.failure_threshold)
    |> put_optional("recoveryThreshold", failover.recovery_threshold)
    |> put_optional("recoveryMinStableSec", failover.stable_recovery_duration_sec)
    |> put_optional("masterFreshSegmentMaxAgeSec", failover.master_fresh_segment_max_age_sec)
    |> put_optional("failoverStartCooldownSec", failover.failover_start_cooldown_sec)
    |> put_optional("failoverStopDelaySec", failover.failover_stop_delay_sec)
    |> put_optional("backupRetentionMaxBytes", failover.backup_retention_max_bytes)
    |> put_optional("hotBuffer", hot_buffer_to_map(failover))
  end

  defp repair_to_map(%Failover{mode: "master"} = failover) do
    %{
      "enabled" => failover.repair_enabled,
      "pollIntervalSec" => failover.repair_poll_interval_sec,
      "lookbackHours" => failover.repair_lookback_hours,
      "maxBandwidthBytesPerSec" => failover.repair_max_bandwidth_bytes_per_sec,
      "maxConcurrentDownloads" => failover.max_repair_concurrency,
      "deleteOnBackup" => failover.repair_delete_on_backup,
      "deleteGraceSec" => failover.repair_delete_grace_sec
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp repair_to_map(_failover), do: nil

  defp hot_buffer_to_map(%Failover{mode: "backup"} = failover) do
    %{
      "enabled" => failover.hot_buffer_enabled,
      "durationSec" => failover.hot_buffer_duration_sec,
      "maxBytes" => failover.hot_buffer_max_bytes
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp hot_buffer_to_map(_failover), do: nil

  def multi_bitrate_stream_to_map(%MultiBitrateStream{} = stream) do
    %{
      "name" => stream.name,
      "enabled" => stream.enabled,
      "variants" => Enum.map(stream.variants, &multi_bitrate_variant_to_map/1)
    }
    |> put_optional("displayName", stream.display_name)
    |> put_optional("authMode", stream.auth_mode)
    |> put_optional("authToken", stream.auth_token)
  end

  defp multi_bitrate_variant_to_map(%MultiBitrateVariant{} = variant) do
    %{
      "name" => variant.name,
      "streamName" => variant.stream_name
    }
    |> put_optional("bandwidth", variant.bandwidth)
    |> put_optional("averageBandwidth", variant.average_bandwidth)
    |> put_optional("resolution", variant.resolution)
    |> put_optional("frameRate", variant.frame_rate)
    |> put_optional("codecs", variant.codecs)
  end

  def agent_to_map(%Agent{} = agent) do
    %{
      "id" => agent.id,
      "name" => agent.name,
      "enabled" => agent.enabled,
      "capabilities" => agent.capabilities,
      "status" => agent.status
    }
    |> put_optional("passwordHash", agent.password_hash)
    |> put_optional("secretHash", agent.secret_hash)
    |> put_optional("createdAt", agent.created_at)
    |> put_optional("lastSeenAt", agent.last_seen_at)
    |> put_optional("version", agent.version)
  end

  def agent_camera_to_map(%AgentCamera{} = camera) do
    %{
      "agentId" => camera.agent_id,
      "agentCameraId" => camera.agent_camera_id
    }
    |> put_optional("name", camera.name)
    |> put_optional("sourceKind", camera.source_kind)
    |> put_optional("rtspUrlRedacted", camera.rtsp_url_redacted)
    |> put_optional("snapshotUrlRedacted", camera.snapshot_url_redacted)
    |> put_optional("rtmpTimestampRewriteFps", camera.rtmp_timestamp_rewrite_fps)
    |> put_optional("onvifStatus", camera.onvif_status)
    |> put_optional("mediaStatus", camera.media_status)
    |> put_optional("lastSeenAt", camera.last_seen_at)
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

  defp push_to_map(nil), do: nil

  defp push_to_map(%Push{} = push) do
    %{
      "transport" => push.transport,
      "publisherKind" => push.publisher_kind,
      "streamName" => push.stream_name,
      "requested" => push.requested,
      "onvifEventsRequested" => push.onvif_events_requested
    }
    |> put_optional("tokenHash", push.token_hash)
    |> put_optional("agentId", push.agent_id)
    |> put_optional("agentCameraId", push.agent_camera_id)
  end

  defp put_optional(map, _key, nil), do: map
  defp put_optional(map, key, value), do: Map.put(map, key, value)

  defp put_storage(map, %Config{} = config) do
    Map.put(map, "storage", storage_to_map(Config.storage(config)))
  end

  defp maybe_delete_default_storage(map, %Config{} = config) do
    if Config.default_storage?(config), do: Map.delete(map, "storage"), else: map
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

  defp configured_hash?(hash) when is_binary(hash) and hash != "", do: true
  defp configured_hash?(_hash), do: false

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
