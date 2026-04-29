defmodule SimpleMediaServer.Config.Writer do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera

  def write(%Config{} = config, path \\ SimpleMediaServer.config_path()) do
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
      "previewEnabled" => config.preview_enabled,
      "previewDuration" => config.preview_duration,
      "previewCheckInterval" => config.preview_check_interval,
      "previewMaxConcurrency" => config.preview_max_concurrency,
      "previewMinIntervalMs" => config.preview_min_interval_ms,
      "segmentDuration" => config.segment_duration,
      "liveWindow" => config.live_window,
      "ingestProducer" => config.ingest_producer,
      "membraneStorage" => config.membrane_storage,
      "membraneH265RepeatParameterSets" => config.membrane_h265_repeat_parameter_sets,
      "emsLiteMirrorEnabled" => config.ems_lite_mirror_enabled,
      "emsLitePruneMirroredLegacyEnabled" => config.ems_lite_prune_mirrored_legacy_enabled,
      "emsLitePruneMirroredLegacyMinAgeSeconds" =>
        config.ems_lite_prune_mirrored_legacy_min_age_seconds,
      "cleanupIntervalMinutes" => config.cleanup_interval_minutes,
      "archiveStaleRestartEnabled" => config.archive_stale_restart_enabled,
      "archiveStaleRestartAfterSeconds" => config.archive_stale_restart_after_seconds,
      "srsApiUrl" => config.srs_api_url,
      "srsStreamMonitorEnabled" => config.srs_stream_monitor_enabled,
      "srsStreamMonitorInitialDelayMs" => config.srs_stream_monitor_initial_delay_ms,
      "srsStreamMonitorIntervalMs" => config.srs_stream_monitor_interval_ms,
      "srsStreamMonitorMissingThreshold" => config.srs_stream_monitor_missing_threshold,
      "srsStreamMonitorRequestTimeoutMs" => config.srs_stream_monitor_request_timeout_ms,
      "srsStreamMonitorRestartGraceMs" => config.srs_stream_monitor_restart_grace_ms,
      "cameras" => Enum.map(config.cameras, &camera_to_map/1)
    }
    |> put_optional("authBackendUrl", config.auth_backend_url)
  end

  def global_to_map(%Config{} = config) do
    config
    |> to_map()
    |> Map.delete("cameras")
    |> Map.put("authBackendUrl", config.auth_backend_url)
  end

  def camera_to_map(%Camera{} = camera) do
    %{
      "name" => camera.name,
      "source" => camera.source,
      "enabled" => camera.enabled,
      "disableAudio" => camera.disable_audio,
      "audioArgs" => camera.audio_args,
      "ffmpegInputArgs" => camera.ffmpeg_input_args,
      "ffmpegArgs" => camera.ffmpeg_args
    }
    |> put_optional("retentionDays", camera.retention_days)
    |> put_optional("rtmpPushUrl", camera.rtmp_push_url)
    |> put_optional("ingestProducer", camera.ingest_producer)
    |> put_optional("membraneStorage", camera.membrane_storage)
    |> put_optional("membraneH265RepeatParameterSets", camera.membrane_h265_repeat_parameter_sets)
    |> put_optional("emsLiteMirrorEnabled", camera.ems_lite_mirror_enabled)
    |> put_optional("authMode", camera.auth_mode)
    |> put_optional("authToken", camera.auth_token)
  end

  defp put_optional(map, _key, nil), do: map
  defp put_optional(map, key, value), do: Map.put(map, key, value)
end
