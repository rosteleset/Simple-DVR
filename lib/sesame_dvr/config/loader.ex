defmodule SesameDvr.Config.Loader do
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
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy

  @source_types ~w(direct push image video_file udp_multicast hls_passthrough udp_multicast_passthrough)
  @source_required_types ~w(direct image video_file udp_multicast hls_passthrough udp_multicast_passthrough)
  @non_push_source_types ~w(direct image video_file udp_multicast hls_passthrough udp_multicast_passthrough)
  @failover_modes ~w(none master backup)

  def load(path \\ SesameDvr.config_path()) do
    with {:ok, raw} <- File.read(path),
         {:ok, decoded} <- Jason.decode(raw),
         {:ok, config} <- build_config(decoded) do
      {:ok, config}
    else
      {:error, _reason} = error -> error
      other -> {:error, other}
    end
  end

  def load!(path \\ SesameDvr.config_path()) do
    case load(path) do
      {:ok, config} -> config
      {:error, reason} -> raise "failed to load config #{path}: #{inspect(reason)}"
    end
  end

  def from_map(%{} = raw), do: build_config(raw)
  def from_map(_raw), do: {:error, :invalid_config_format}

  defp build_config(%{} = raw) do
    dvr_root = string_value(raw, "dvrRoot", "/var/dvr")

    with {:ok, cameras} <- build_cameras(Map.get(raw, "cameras", [])),
         {:ok, multi_bitrate_streams} <-
           build_multi_bitrate_streams(Map.get(raw, "multiBitrateStreams", [])),
         :ok <- validate_playback_namespace(cameras, multi_bitrate_streams),
         :ok <- validate_multi_bitrate_stream_references(cameras, multi_bitrate_streams),
         {:ok, onvif_devices} <- build_onvif_devices(Map.get(raw, "onvifDevices", [])),
         {:ok, agents} <- build_agents(Map.get(raw, "agents", [])),
         {:ok, agent_cameras} <- build_agent_cameras(Map.get(raw, "agentCameras", [])),
         {:ok, ingest_producer} <- ingest_producer_value(raw, "ingestProducer", "ffmpeg_nif"),
         {:ok, webrtc_udp_port_range} <- webrtc_udp_port_range_value(raw),
         {:ok, event_archive_padding_before_ms} <-
           non_negative_int_value(
             raw,
             "eventArchivePaddingBeforeMs",
             5_000,
             :invalid_event_archive_padding_before_ms
           ),
         {:ok, event_archive_padding_after_ms} <-
           non_negative_int_value(
             raw,
             "eventArchivePaddingAfterMs",
             5_000,
             :invalid_event_archive_padding_after_ms
           ),
         {:ok, storage} <- storage_value(raw, dvr_root) do
      {:ok,
       %Config{
         dvr_root: dvr_root,
         ffmpeg_restart_delay_ms: integer_value(raw, "ffmpegRestartDelayMs", 5_000),
         camera_stop_timeout_ms: integer_value(raw, "cameraStopTimeoutMs", 3_000),
         interface_language: interface_language_value(raw, "interfaceLanguage", "ru"),
         admin_ui_password_hash: optional_string(raw, "adminUiPasswordHash"),
         management_token_hash: optional_string(raw, "managementTokenHash"),
         metrics_auth_mode: metrics_auth_mode_value(raw, "metricsAuthMode", "none"),
         metrics_bearer_token_hash:
           secret_hash_value(raw, "metricsBearerTokenHash", "metricsBearerToken", :token),
         metrics_basic_username: optional_string(raw, "metricsBasicUsername"),
         metrics_basic_password_hash:
           secret_hash_value(raw, "metricsBasicPasswordHash", "metricsBasicPassword", :password),
         preview_enabled: boolean_value(raw, "previewEnabled", true),
         preview_mp4_cache_enabled: boolean_value(raw, "previewMp4CacheEnabled", true),
         preview_duration: float_value(raw, "previewDuration", 0.2),
         preview_jpeg_enabled: boolean_value(raw, "previewJpegEnabled", false),
         preview_jpeg_scale: preview_jpeg_scale_value(raw, "previewJpegScale", "320p"),
         preview_check_interval: integer_value(raw, "previewCheckInterval", 15_000),
         preview_max_concurrency: integer_value(raw, "previewMaxConcurrency", 1),
         preview_max_candidates_per_scan: integer_value(raw, "previewMaxCandidatesPerScan", 50),
         preview_min_interval_ms: integer_value(raw, "previewMinIntervalMs", 60_000),
         ffprobe_max_concurrency: integer_value(raw, "ffprobeMaxConcurrency", 3),
         onvif_event_pull_interval_ms: integer_value(raw, "onvifEventPullIntervalMs", 10_000),
         event_archive_padding_before_ms: event_archive_padding_before_ms,
         event_archive_padding_after_ms: event_archive_padding_after_ms,
         segment_duration: number_value(raw, "segmentDuration", 4),
         live_window: integer_value(raw, "liveWindow", 6),
         ingest_producer: ingest_producer,
         cleanup_interval_minutes: integer_value(raw, "cleanupIntervalMinutes", 5),
         archive_stale_restart_enabled: boolean_value(raw, "archiveStaleRestartEnabled", true),
         archive_stale_restart_after_seconds:
           integer_value(raw, "archiveStaleRestartAfterSeconds", 300),
         auth_backend_url: optional_string(raw, "authBackendUrl"),
         whep_external_base_url: optional_string(raw, "whepExternalBaseUrl"),
         webrtc_udp_port_range: webrtc_udp_port_range,
         storage: storage,
         cameras: cameras,
         multi_bitrate_streams: multi_bitrate_streams,
         onvif_devices: onvif_devices,
         agents: agents,
         agent_cameras: agent_cameras
       }}
    end
  end

  defp build_config(_raw), do: {:error, :invalid_config_format}

  defp metrics_auth_mode_value(raw, key, default) do
    value = string_value(raw, key, default)

    if value in Config.metrics_auth_modes(), do: value, else: default
  end

  defp secret_hash_value(raw, hash_key, plain_key, kind) do
    optional_string(raw, hash_key) ||
      maybe_hash_plain_secret(optional_string(raw, plain_key), kind)
  end

  defp maybe_hash_plain_secret(secret, :token) when is_binary(secret) and secret != "" do
    SesameDvr.Web.ManagementToken.hash_token(secret)
  end

  defp maybe_hash_plain_secret(secret, :password) when is_binary(secret) and secret != "" do
    SesameDvr.Web.AdminPassword.hash_password(secret)
  end

  defp maybe_hash_plain_secret(_secret, _kind), do: nil

  defp build_cameras(cameras) when is_list(cameras) do
    cameras
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {camera, index}, {:ok, acc} ->
      case build_camera(camera) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_camera, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> {:ok, Enum.reverse(built)}
      {:error, _reason} = error -> error
    end
  end

  defp build_cameras(_other), do: {:error, :invalid_cameras}

  def build_camera(%{} = raw) do
    name = required_string(raw, "name")
    source_type = source_type_value(raw)
    raw_source = source_value(raw)
    fallback_source = fallback_source_value(raw)

    cond do
      is_nil(name) ->
        {:error, :missing_name}

      invalid_camera_name?(name) ->
        {:error, :invalid_name}

      source_type in @source_required_types and is_nil(raw_source) ->
        {:error, :missing_source}

      true ->
        with {:ok, retention_days} <- retention_days_value(raw),
             {:ok, event_archive_max_bytes} <- event_archive_max_bytes_value(raw),
             {:ok, event_archive_max_duration} <- event_archive_max_duration_value(raw),
             {:ok, event_archive_max_age} <- event_archive_max_age_value(raw),
             {:ok, event_archive_padding_before_ms} <-
               event_archive_padding_before_ms_value(raw),
             {:ok, event_archive_padding_after_ms} <-
               event_archive_padding_after_ms_value(raw),
             {:ok, timelapse_retention_days} <- timelapse_retention_days_value(raw),
             {:ok, timelapse_frames_per_hour} <-
               positive_int_value(
                 raw,
                 "timelapseFramesPerHour",
                 60,
                 :invalid_timelapse_frames_per_hour
               ),
             {:ok, timelapse_playback_fps} <-
               positive_int_value(
                 raw,
                 "timelapsePlaybackFps",
                 25,
                 :invalid_timelapse_playback_fps
               ),
             {:ok, auth_mode} <- auth_mode_value(raw),
             {:ok, ingest_producer} <- optional_ingest_producer(raw, "ingestProducer"),
             {:ok, audio_codec} <- optional_audio_codec(raw),
             {:ok, direct_archive_video_timeline_repair_mode} <-
               optional_direct_archive_video_timeline_repair_mode(raw),
             {:ok, failover} <- failover_value(raw, name, boolean_value(raw, "enabled", true)),
             :ok <- validate_source_value(source_type, raw_source),
             {:ok, fallback_sources} <-
               fallback_sources_value(raw, source_type, fallback_source),
             {:ok, push} <- push_value(raw, source_type) do
          source = raw_source || push_source(push)

          {:ok,
           %Camera{
             name: name,
             display_name: display_name(raw),
             source: source,
             fallback_source: fallback_source,
             fallback_sources: fallback_sources,
             source_type: source_type,
             push: push,
             enabled: boolean_value(raw, "enabled", true),
             archive_enabled:
               source_type not in ["image", "video_file"] and
                 boolean_value(raw, "archiveEnabled", true),
             retention_days: retention_days,
             event_archive_retention_enabled:
               source_type not in ["image", "video_file"] and
                 source_type != "hls_passthrough" and
                 source_type != "udp_multicast_passthrough" and
                 boolean_value(raw, "eventArchiveRetentionEnabled", false),
             event_archive_max_bytes: event_archive_max_bytes,
             event_archive_max_duration: event_archive_max_duration,
             event_archive_max_age: event_archive_max_age,
             event_archive_padding_before_ms: event_archive_padding_before_ms,
             event_archive_padding_after_ms: event_archive_padding_after_ms,
             timelapse_enabled:
               source_type not in ["image", "video_file"] and
                 source_type != "multi_bitrate_hls" and
                 source_type != "hls_passthrough" and
                 source_type != "udp_multicast_passthrough" and
                 boolean_value(raw, "timelapseEnabled", false),
             timelapse_frames_per_hour: timelapse_frames_per_hour,
             timelapse_retention_days: timelapse_retention_days,
             timelapse_playback_fps: timelapse_playback_fps,
             disable_audio: Map.get(raw, "disableAudio", false) == true,
             webrtc_fast_start: Map.get(raw, "webrtcFastStart", false) == true,
             audio_codec: audio_codec,
             direct_archive_video_timeline_repair_mode: direct_archive_video_timeline_repair_mode,
             ingest_producer: ingest_producer,
             failover: failover,
             auth_mode: auth_mode,
             auth_token: optional_string(raw, "authToken")
           }}
        end
    end
  end

  def build_camera(_raw), do: {:error, :invalid_camera_format}

  def build_multi_bitrate_stream(%{} = raw) do
    name = required_string(raw, "name")

    cond do
      is_nil(name) ->
        {:error, :missing_name}

      invalid_camera_name?(name) ->
        {:error, :invalid_name}

      true ->
        with {:ok, auth_mode} <- auth_mode_value(raw),
             {:ok, variants} <- build_multi_bitrate_variants(Map.get(raw, "variants", [])) do
          {:ok,
           %MultiBitrateStream{
             name: name,
             display_name: display_name(raw),
             enabled: boolean_value(raw, "enabled", true),
             auth_mode: auth_mode,
             auth_token: optional_string(raw, "authToken"),
             variants: variants
           }}
        end
    end
  end

  def build_multi_bitrate_stream(_raw), do: {:error, :invalid_multi_bitrate_stream_format}

  def build_agent(%{} = raw) do
    name = required_string(raw, "name")
    id = optional_string(raw, "id")

    cond do
      is_nil(name) ->
        {:error, :missing_name}

      not is_nil(id) and invalid_agent_id?(id) ->
        {:error, :invalid_id}

      true ->
        {:ok,
         %Agent{
           id: id || agent_id(name),
           name: name,
           enabled: boolean_value(raw, "enabled", true),
           password_hash: optional_string(raw, "passwordHash"),
           secret_hash: optional_string(raw, "secretHash"),
           created_at: optional_string(raw, "createdAt"),
           last_seen_at: optional_string(raw, "lastSeenAt"),
           version: optional_string(raw, "version"),
           capabilities: string_list_value(raw, "capabilities"),
           status: agent_status_value(raw)
         }}
    end
  end

  def build_agent(_raw), do: {:error, :invalid_agent_format}

  def build_agent_camera(%{} = raw) do
    agent_id = required_string(raw, "agentId")
    agent_camera_id = required_string(raw, "agentCameraId") || required_string(raw, "id")

    cond do
      is_nil(agent_id) ->
        {:error, :missing_agent_id}

      invalid_agent_id?(agent_id) ->
        {:error, :invalid_agent_id}

      is_nil(agent_camera_id) ->
        {:error, :missing_agent_camera_id}

      invalid_agent_camera_id?(agent_camera_id) ->
        {:error, :invalid_agent_camera_id}

      true ->
        {:ok,
         %AgentCamera{
           agent_id: agent_id,
           agent_camera_id: agent_camera_id,
           name: optional_string(raw, "name"),
           source_kind: optional_string(raw, "sourceKind"),
           rtsp_url_redacted:
             optional_string(raw, "rtspUrlRedacted") || optional_string(raw, "rtspUrl"),
           snapshot_url_redacted:
             optional_string(raw, "snapshotUrlRedacted") || optional_string(raw, "snapshotUrl"),
           rtmp_timestamp_rewrite_fps: optional_float(raw, "rtmpTimestampRewriteFps"),
           onvif_status: optional_string(raw, "onvifStatus"),
           media_status: optional_string(raw, "mediaStatus"),
           last_seen_at: optional_string(raw, "lastSeenAt")
         }}
    end
  end

  def build_agent_camera(_raw), do: {:error, :invalid_agent_camera_format}

  def build_onvif_device(%{} = raw) do
    host = optional_string(raw, "host")
    port = port_value(raw, "port", 80)
    path = onvif_path_value(raw, "path", "/onvif/device_service")
    username = optional_string(raw, "username")

    cond do
      is_nil(host) ->
        {:error, :missing_host}

      invalid_onvif_host?(host) ->
        {:error, :invalid_host}

      not is_integer(port) or port < 1 or port > 65_535 ->
        {:error, :invalid_port}

      true ->
        with {:ok, events_retention_days} <- onvif_events_retention_days_value(raw),
             {:ok, events_pull_interval_ms} <- onvif_events_pull_interval_ms_value(raw) do
          device = %OnvifDevice{
            id: optional_string(raw, "id"),
            name: optional_string(raw, "name"),
            host: normalize_onvif_host(host),
            port: port,
            path: path,
            username: username,
            password: optional_string(raw, "password"),
            enabled: boolean_value(raw, "enabled", true),
            manufacturer: optional_string(raw, "manufacturer"),
            model: optional_string(raw, "model"),
            firmware_version: optional_string(raw, "firmwareVersion"),
            serial_number: optional_string(raw, "serialNumber"),
            hardware_id: optional_string(raw, "hardwareId"),
            last_status: optional_string(raw, "lastStatus"),
            last_error: optional_string(raw, "lastError"),
            last_checked_at: optional_string(raw, "lastCheckedAt"),
            capabilities: map_value(raw, "capabilities"),
            capabilities_status: optional_string(raw, "capabilitiesStatus"),
            capabilities_error: optional_string(raw, "capabilitiesError"),
            capabilities_checked_at: optional_string(raw, "capabilitiesCheckedAt"),
            events_enabled: boolean_value(raw, "eventsEnabled", false),
            events_retention_days: events_retention_days,
            events_pull_interval_ms: events_pull_interval_ms,
            source_streams: string_list_value(raw, "sourceStreams")
          }

          {:ok, %{device | id: device.id || onvif_device_id(device)}}
        end
    end
  end

  def build_onvif_device(_raw), do: {:error, :invalid_onvif_device_format}

  defp invalid_camera_name?(name) do
    # Config files from already installed customers may contain Unicode stream
    # names. Keep them loadable; runtime/admin writes enforce Config.valid_stream_name?/1.
    not Config.legacy_valid_stream_name?(name)
  end

  defp build_multi_bitrate_streams(streams) when is_list(streams) do
    streams
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {stream, index}, {:ok, acc} ->
      case build_multi_bitrate_stream(stream) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_multi_bitrate_stream, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> validate_multi_bitrate_streams(Enum.reverse(built))
      {:error, _reason} = error -> error
    end
  end

  defp build_multi_bitrate_streams(_other), do: {:error, :invalid_multi_bitrate_streams}

  defp validate_multi_bitrate_streams(streams) do
    names = Enum.map(streams, & &1.name)

    if length(names) == length(Enum.uniq(names)) do
      {:ok, streams}
    else
      {:error, :duplicate_multi_bitrate_stream_name}
    end
  end

  defp build_multi_bitrate_variants(variants) when is_list(variants) and variants != [] do
    variants
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {variant, index}, {:ok, acc} ->
      case build_multi_bitrate_variant(variant, index) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_variant, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> validate_multi_bitrate_variants(Enum.reverse(built))
      {:error, _reason} = error -> error
    end
  end

  defp build_multi_bitrate_variants([]), do: {:error, :missing_variants}
  defp build_multi_bitrate_variants(_other), do: {:error, :invalid_variants}

  defp build_multi_bitrate_variant(%{} = raw, index) do
    stream_name = required_string(raw, "streamName") || required_string(raw, "stream")
    name = optional_string(raw, "name") || optional_string(raw, "label") || stream_name

    cond do
      is_nil(stream_name) ->
        {:error, :missing_stream_name}

      invalid_camera_name?(stream_name) ->
        {:error, :invalid_stream_name}

      is_nil(name) ->
        {:error, :missing_name}

      not Config.legacy_valid_stream_name?(name) ->
        {:error, :invalid_name}

      true ->
        with {:ok, bandwidth} <- optional_positive_int(raw, "bandwidth", :invalid_bandwidth),
             {:ok, average_bandwidth} <-
               optional_positive_int(raw, "averageBandwidth", :invalid_average_bandwidth),
             {:ok, resolution} <- optional_resolution(raw),
             {:ok, frame_rate} <- optional_positive_float(raw, "frameRate", :invalid_frame_rate) do
          {:ok,
           %MultiBitrateVariant{
             name: name || "variant-#{index + 1}",
             stream_name: stream_name,
             bandwidth: bandwidth,
             average_bandwidth: average_bandwidth,
             resolution: resolution,
             frame_rate: frame_rate,
             codecs: optional_string(raw, "codecs")
           }}
        end
    end
  end

  defp build_multi_bitrate_variant(_raw, _index), do: {:error, :invalid_variant_format}

  defp validate_multi_bitrate_variants(variants) do
    names = Enum.map(variants, & &1.name)

    if length(names) == length(Enum.uniq(names)) do
      {:ok, variants}
    else
      {:error, :duplicate_variant_name}
    end
  end

  defp validate_playback_namespace(cameras, multi_bitrate_streams) do
    camera_names = Enum.map(cameras, & &1.name)
    multi_names = Enum.map(multi_bitrate_streams, & &1.name)

    cond do
      length(camera_names) != length(Enum.uniq(camera_names)) ->
        {:error, :duplicate_camera_name}

      length(multi_names) != length(Enum.uniq(multi_names)) ->
        {:error, :duplicate_multi_bitrate_stream_name}

      MapSet.disjoint?(MapSet.new(camera_names), MapSet.new(multi_names)) ->
        :ok

      true ->
        {:error, :duplicate_playback_stream_name}
    end
  end

  defp validate_multi_bitrate_stream_references(cameras, multi_bitrate_streams) do
    camera_names = cameras |> Enum.map(& &1.name) |> MapSet.new()

    multi_bitrate_streams
    |> Enum.flat_map(fn stream ->
      Enum.map(stream.variants, &{stream.name, &1.stream_name})
    end)
    |> Enum.find(fn {_stream_name, variant_stream_name} ->
      not MapSet.member?(camera_names, variant_stream_name)
    end)
    |> case do
      nil ->
        :ok

      {stream_name, variant_stream_name} ->
        {:error, {:unknown_variant_stream, stream_name, variant_stream_name}}
    end
  end

  defp build_agents(agents) when is_list(agents) do
    agents
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {agent, index}, {:ok, acc} ->
      case build_agent(agent) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_agent, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> validate_agents(Enum.reverse(built))
      {:error, _reason} = error -> error
    end
  end

  defp build_agents(_other), do: {:error, :invalid_agents}

  defp validate_agents(agents) do
    ids = Enum.map(agents, & &1.id)

    if length(ids) == length(Enum.uniq(ids)) do
      {:ok, agents}
    else
      {:error, :duplicate_agent_id}
    end
  end

  defp build_agent_cameras(cameras) when is_list(cameras) do
    cameras
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {camera, index}, {:ok, acc} ->
      case build_agent_camera(camera) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_agent_camera, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> validate_agent_cameras(Enum.reverse(built))
      {:error, _reason} = error -> error
    end
  end

  defp build_agent_cameras(_other), do: {:error, :invalid_agent_cameras}

  defp validate_agent_cameras(cameras) do
    keys = Enum.map(cameras, &Config.agent_camera_key/1)

    if length(keys) == length(Enum.uniq(keys)) do
      {:ok, cameras}
    else
      {:error, :duplicate_agent_camera_id}
    end
  end

  defp build_onvif_devices(devices) when is_list(devices) do
    devices
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {device, index}, {:ok, acc} ->
      case build_onvif_device(device) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_onvif_device, index, reason}}}
      end
    end)
    |> case do
      {:ok, built} -> {:ok, built |> Enum.reverse() |> uniq_onvif_devices()}
      {:error, _reason} = error -> error
    end
  end

  defp build_onvif_devices(_other), do: {:error, :invalid_onvif_devices}

  defp uniq_onvif_devices(devices) do
    devices
    |> Enum.reduce({MapSet.new(), []}, fn device, {seen, acc} ->
      key = Config.onvif_device_key(device)

      if MapSet.member?(seen, key) do
        {seen, acc}
      else
        {MapSet.put(seen, key), [device | acc]}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp source_value(raw) do
    raw
    |> optional_string("source")
    |> normalize_hls_source_alias()
  end

  defp fallback_source_value(raw) do
    raw
    |> optional_string("fallbackSource")
    |> normalize_hls_source_alias()
  end

  defp fallback_sources_value(raw, primary_source_type, legacy_fallback_source) do
    case Map.get(raw, "fallbackSources") do
      nil ->
        legacy_fallback_sources(primary_source_type, legacy_fallback_source)

      sources when is_list(sources) ->
        build_fallback_sources(sources)

      _other ->
        {:error, :invalid_fallback_sources}
    end
  end

  defp legacy_fallback_sources(_primary_source_type, nil), do: {:ok, []}

  defp legacy_fallback_sources(primary_source_type, legacy_fallback_source) do
    build_fallback_sources([
      %{
        "sourceType" => primary_source_type,
        "source" => legacy_fallback_source
      }
    ])
  end

  defp build_fallback_sources(sources) do
    sources
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {source, index}, {:ok, acc} ->
      case build_fallback_source(source) do
        {:ok, fallback} -> {:cont, {:ok, [fallback | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_fallback_source, index, reason}}}
      end
    end)
    |> case do
      {:ok, fallbacks} -> {:ok, Enum.reverse(fallbacks)}
      {:error, _reason} = error -> error
    end
  end

  defp build_fallback_source(%{} = raw) do
    source_type = source_type_value(raw)
    raw_source = source_value(raw)

    with :ok <- validate_fallback_candidate_source(source_type, raw_source),
         {:ok, push} <- fallback_push_value(raw, source_type, raw_source),
         {:ok, switch_after_input_absent_sec} <-
           positive_int_value(
             raw,
             "switchAfterInputAbsentSec",
             10,
             :invalid_fallback_switch_after_input_absent_sec
           ),
         {:ok, switch_after_video_absent_sec} <-
           positive_int_value(
             raw,
             "switchAfterVideoAbsentSec",
             20,
             :invalid_fallback_switch_after_video_absent_sec
           ) do
      {:ok,
       %SourceFallback{
         id: optional_string(raw, "id"),
         label: optional_string(raw, "label"),
         source: raw_source || push_source(push),
         source_type: source_type,
         push: push,
         switch_after_input_absent_sec: switch_after_input_absent_sec,
         switch_after_video_absent_sec: switch_after_video_absent_sec
       }}
    end
  end

  defp build_fallback_source(_raw), do: {:error, :invalid_fallback_source_format}

  defp validate_fallback_candidate_source(source_type, source)
       when source_type in @source_required_types do
    validate_source_value(source_type, source)
  end

  defp validate_fallback_candidate_source("push", _source), do: :ok

  defp validate_fallback_candidate_source(_source_type, _source),
    do: {:error, :invalid_source_type}

  defp fallback_push_value(raw, "push", raw_source) do
    case push_value(raw, "push") do
      {:ok, push} ->
        {:ok, push}

      {:error, :missing_push} ->
        build_push_from_source(raw_source)

      {:error, _reason} = error ->
        error
    end
  end

  defp fallback_push_value(raw, source_type, _raw_source), do: push_value(raw, source_type)

  defp build_push_from_source("push://" <> stream_name) do
    stream_name = String.trim(stream_name)

    cond do
      stream_name == "" -> {:error, :missing_push_stream_name}
      invalid_push_stream_name?(stream_name) -> {:error, :invalid_push_stream_name}
      true -> {:ok, %Push{publisher_kind: "external", stream_name: stream_name}}
    end
  end

  defp build_push_from_source(_source), do: {:error, :missing_push}

  defp source_type_value(raw) do
    default =
      if map_value(raw, "push") do
        "push"
      else
        "direct"
      end

    raw
    |> optional_string("sourceType")
    |> normalize_token(default)
    |> case do
      value when value in @source_types ->
        value

      value when value in ["udp", "multicast", "udpmulticast"] ->
        "udp_multicast"

      value
      when value in [
             "udp_passthrough",
             "udppassthrough",
             "udp_multicast_passthrough",
             "udpmulticastpassthrough",
             "udp_ts_passthrough",
             "udptspassthrough"
           ] ->
        "udp_multicast_passthrough"

      value when value in ["hls", "hls_passthrough", "hlspassthrough"] ->
        "hls_passthrough"

      value when value in ["video", "video_file", "videofile", "loop_video", "loopvideo"] ->
        "video_file"

      _other ->
        default
    end
  end

  defp validate_source_value("hls_passthrough", source) do
    if http_hls_source?(source) do
      :ok
    else
      {:error, :invalid_hls_passthrough_source}
    end
  end

  defp validate_source_value("udp_multicast", source) do
    if udp_multicast_source?(source) do
      :ok
    else
      {:error, :invalid_udp_multicast_source}
    end
  end

  defp validate_source_value("udp_multicast_passthrough", source) do
    if udp_multicast_source?(source) do
      :ok
    else
      {:error, :invalid_udp_multicast_passthrough_source}
    end
  end

  defp validate_source_value(_source_type, _source), do: :ok

  defp http_hls_source?(source) when is_binary(source) do
    case URI.parse(source).scheme do
      scheme when scheme in ["http", "https", "hls"] -> true
      _other -> false
    end
  end

  defp http_hls_source?(_source), do: false

  defp normalize_hls_source_alias("hls://" <> rest) when rest != "" do
    "https://" <> rest
  end

  defp normalize_hls_source_alias("HLS://" <> rest) when rest != "" do
    "https://" <> rest
  end

  defp normalize_hls_source_alias(source), do: source

  defp udp_multicast_source?(source) when is_binary(source) do
    uri = URI.parse(source)

    uri.scheme == "udp" and valid_udp_port?(uri.port) and multicast_address?(uri.host)
  end

  defp udp_multicast_source?(_source), do: false

  defp valid_udp_port?(port), do: is_integer(port) and port > 0 and port <= 65_535

  defp multicast_address?(host) when is_binary(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, {first, _second, _third, _fourth}} when first in 224..239 ->
        true

      {:ok, {first, _b, _c, _d, _e, _f, _g, _h}} when first >= 0xFF00 and first <= 0xFFFF ->
        true

      _other ->
        false
    end
  end

  defp multicast_address?(_host), do: false

  defp push_value(raw, source_type) when source_type in @non_push_source_types do
    case map_value(raw, "push") do
      nil -> {:ok, nil}
      _push -> {:error, :push_requires_push_source_type}
    end
  end

  defp push_value(raw, "push") do
    case map_value(raw, "push") do
      nil -> {:error, :missing_push}
      push -> build_push(push)
    end
  end

  defp build_push(%{} = raw) do
    transport = push_transport_value(raw)
    publisher_kind = push_publisher_kind_value(raw)
    stream_name = required_string(raw, "streamName")
    agent_id = optional_string(raw, "agentId")
    agent_camera_id = optional_string(raw, "agentCameraId")

    cond do
      transport not in ["rtmp", "srt"] ->
        {:error, :invalid_push_transport}

      publisher_kind not in ["external", "agent"] ->
        {:error, :invalid_push_publisher_kind}

      is_nil(stream_name) ->
        {:error, :missing_push_stream_name}

      invalid_push_stream_name?(stream_name) ->
        {:error, :invalid_push_stream_name}

      publisher_kind == "agent" and is_nil(agent_id) ->
        {:error, :missing_push_agent_id}

      publisher_kind == "agent" and invalid_agent_id?(agent_id) ->
        {:error, :invalid_push_agent_id}

      publisher_kind == "agent" and is_nil(agent_camera_id) ->
        {:error, :missing_push_agent_camera_id}

      publisher_kind == "agent" and invalid_agent_camera_id?(agent_camera_id) ->
        {:error, :invalid_push_agent_camera_id}

      true ->
        {:ok,
         %Push{
           transport: transport,
           publisher_kind: publisher_kind,
           stream_name: stream_name,
           token_hash: optional_string(raw, "tokenHash"),
           agent_id: agent_id,
           agent_camera_id: agent_camera_id,
           requested: boolean_value(raw, "requested", false),
           onvif_events_requested: boolean_value(raw, "onvifEventsRequested", false)
         }}
    end
  end

  defp push_source(%Push{stream_name: stream_name}) when is_binary(stream_name) do
    "push://#{stream_name}"
  end

  defp push_transport_value(raw) do
    raw
    |> optional_string("transport")
    |> normalize_token("rtmp")
  end

  defp push_publisher_kind_value(raw) do
    raw
    |> optional_string("publisherKind")
    |> normalize_token("external")
  end

  defp interface_language_value(raw, key, default) do
    value =
      raw
      |> optional_string(key)
      |> case do
        nil -> default
        language -> language |> String.trim() |> String.downcase()
      end

    if value in Config.supported_interface_languages(), do: value, else: default
  end

  defp preview_jpeg_scale_value(raw, key, default) do
    value =
      raw
      |> optional_string(key)
      |> case do
        nil -> default
        scale -> scale |> String.trim() |> String.downcase()
      end

    if value in Config.preview_jpeg_scales(), do: value, else: default
  end

  defp normalize_onvif_host(host) do
    host
    |> String.trim()
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> String.downcase()
  end

  defp invalid_onvif_host?(host) do
    String.contains?(host, ["/", "\\", "?", "#"])
  end

  defp onvif_path_value(raw, key, default) do
    case optional_string(raw, key) do
      nil -> default
      "/" <> _rest = path -> path
      path -> "/" <> path
    end
  end

  defp port_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {port, ""} -> port
          _other -> default
        end

      _other ->
        default
    end
  end

  defp webrtc_udp_port_range_value(raw) do
    case Map.get(raw, "webrtcUdpPortRange") do
      nil ->
        {:ok, nil}

      value when is_binary(value) ->
        parse_webrtc_udp_port_range(String.trim(value))

      _other ->
        {:error, :invalid_webrtc_udp_port_range}
    end
  end

  defp parse_webrtc_udp_port_range("") do
    {:ok, nil}
  end

  defp parse_webrtc_udp_port_range(value) do
    case String.split(value, "-", parts: 2) do
      [min_string, max_string] ->
        with {min, ""} <- Integer.parse(String.trim(min_string)),
             {max, ""} <- Integer.parse(String.trim(max_string)),
             true <- Config.valid_udp_port_range?({min, max}) do
          {:ok, {min, max}}
        else
          _other -> {:error, :invalid_webrtc_udp_port_range}
        end

      _other ->
        {:error, :invalid_webrtc_udp_port_range}
    end
  end

  defp retention_days_value(raw) do
    raw
    |> Map.get("retentionDays")
    |> RetentionDuration.normalize_value()
  end

  defp event_archive_max_bytes_value(raw) do
    optional_non_negative_int(raw, "eventArchiveMaxBytes", :invalid_event_archive_max_bytes)
  end

  defp event_archive_max_duration_value(raw) do
    raw
    |> Map.get("eventArchiveMaxDuration")
    |> RetentionDuration.normalize_value()
  end

  defp event_archive_max_age_value(raw) do
    raw
    |> Map.get("eventArchiveMaxAge")
    |> RetentionDuration.normalize_value()
  end

  defp event_archive_padding_before_ms_value(raw) do
    optional_non_negative_int(
      raw,
      "eventArchivePaddingBeforeMs",
      :invalid_event_archive_padding_before_ms
    )
  end

  defp event_archive_padding_after_ms_value(raw) do
    optional_non_negative_int(
      raw,
      "eventArchivePaddingAfterMs",
      :invalid_event_archive_padding_after_ms
    )
  end

  defp timelapse_retention_days_value(raw) do
    raw
    |> Map.get("timelapseRetentionDays")
    |> RetentionDuration.normalize_value()
  end

  defp failover_value(raw, camera_name, camera_enabled) do
    failover_raw = map_value(raw, "failover") || %{}

    with {:ok, mode} <- failover_mode_value(failover_raw),
         {:ok, peer_url} <- failover_peer_url_value(failover_raw, mode, camera_name),
         {:ok, repair_poll_interval_sec} <-
           positive_int_value(
             repair_raw(failover_raw),
             "pollIntervalSec",
             300,
             :invalid_failover_repair_poll_interval_sec
           ),
         {:ok, repair_lookback_hours} <-
           positive_int_value(
             repair_raw(failover_raw),
             "lookbackHours",
             24,
             :invalid_failover_repair_lookback_hours
           ),
         {:ok, repair_max_bandwidth_bytes_per_sec} <-
           optional_non_negative_int(
             repair_raw(failover_raw),
             "maxBandwidthBytesPerSec",
             :invalid_failover_repair_max_bandwidth_bytes_per_sec
           ),
         {:ok, repair_delete_grace_sec} <-
           positive_int_value(
             repair_raw(failover_raw),
             "deleteGraceSec",
             3_600,
             :invalid_failover_repair_delete_grace_sec
           ),
         {:ok, max_repair_concurrency} <-
           positive_int_value(
             repair_raw(failover_raw),
             repair_concurrency_key(repair_raw(failover_raw)),
             1,
             :invalid_failover_repair_concurrency
           ),
         {:ok, poll_interval_sec} <-
           positive_int_value(
             failover_raw,
             "pollIntervalSec",
             10,
             :invalid_failover_poll_interval_sec
           ),
         {:ok, failure_threshold} <-
           positive_int_value(
             failover_raw,
             "failureThreshold",
             3,
             :invalid_failover_failure_threshold
           ),
         {:ok, recovery_threshold} <-
           positive_int_value(
             failover_raw,
             "recoveryThreshold",
             12,
             :invalid_failover_recovery_threshold
           ),
         {:ok, stable_recovery_duration_sec} <-
           positive_int_value(
             failover_raw,
             recovery_min_stable_key(failover_raw),
             120,
             :invalid_failover_stable_recovery_duration_sec
           ),
         {:ok, master_fresh_segment_max_age_sec} <-
           positive_int_value(
             failover_raw,
             "masterFreshSegmentMaxAgeSec",
             20,
             :invalid_failover_master_fresh_segment_max_age_sec
           ),
         {:ok, failover_start_cooldown_sec} <-
           positive_int_value(
             failover_raw,
             "failoverStartCooldownSec",
             60,
             :invalid_failover_start_cooldown_sec
           ),
         {:ok, failover_stop_delay_sec} <-
           positive_int_value(
             failover_raw,
             "failoverStopDelaySec",
             180,
             :invalid_failover_stop_delay_sec
           ),
         {:ok, backup_retention_max_bytes} <-
           optional_non_negative_int(
             failover_raw,
             "backupRetentionMaxBytes",
             :invalid_failover_backup_retention_max_bytes
           ),
         {:ok, hot_buffer_duration_sec} <-
           positive_int_value(
             hot_buffer_raw(failover_raw),
             "durationSec",
             300,
             :invalid_failover_hot_buffer_duration_sec
           ),
         {:ok, hot_buffer_max_bytes} <-
           optional_non_negative_int(
             hot_buffer_raw(failover_raw),
             "maxBytes",
             :invalid_failover_hot_buffer_max_bytes
           ) do
      failover = %Failover{
        mode: mode,
        peer_url: peer_url,
        repair_enabled:
          mode == "master" and boolean_value(repair_raw(failover_raw), "enabled", false),
        repair_poll_interval_sec: repair_poll_interval_sec,
        repair_lookback_hours: repair_lookback_hours,
        repair_max_bandwidth_bytes_per_sec: repair_max_bandwidth_bytes_per_sec,
        repair_delete_grace_sec: repair_delete_grace_sec,
        max_repair_concurrency: max_repair_concurrency,
        repair_delete_on_backup:
          mode == "master" and boolean_value(repair_raw(failover_raw), "deleteOnBackup", false),
        poll_interval_sec: poll_interval_sec,
        failure_threshold: failure_threshold,
        recovery_threshold: recovery_threshold,
        stable_recovery_duration_sec: stable_recovery_duration_sec,
        master_fresh_segment_max_age_sec: master_fresh_segment_max_age_sec,
        failover_start_cooldown_sec: failover_start_cooldown_sec,
        failover_stop_delay_sec: failover_stop_delay_sec,
        backup_retention_max_bytes: backup_retention_max_bytes,
        hot_buffer_enabled:
          mode == "backup" and boolean_value(hot_buffer_raw(failover_raw), "enabled", false),
        hot_buffer_duration_sec: hot_buffer_duration_sec,
        hot_buffer_max_bytes: hot_buffer_max_bytes
      }

      validate_failover_standby(failover, camera_enabled)
    end
  end

  defp failover_mode_value(raw) do
    mode =
      raw
      |> optional_string("mode")
      |> normalize_token("none")

    if mode in @failover_modes, do: {:ok, mode}, else: {:error, :invalid_failover_mode}
  end

  defp failover_peer_url_value(_raw, "none", _camera_name), do: {:ok, nil}

  defp failover_peer_url_value(raw, _mode, camera_name) do
    with peer_url when is_binary(peer_url) <-
           optional_string(raw, "peerUrl") ||
             optional_string(raw, "peerURL"),
         {:ok, peer} <- SesameDvr.Failover.PeerUrl.parse(peer_url),
         :ok <- validate_failover_peer_stream(peer, camera_name) do
      {:ok, peer_url}
    else
      nil -> {:error, :missing_failover_peer_url}
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_failover_peer_stream(%{stream_name: stream_name}, camera_name)
       when is_binary(stream_name) and is_binary(camera_name) do
    if stream_name == camera_name do
      {:error, :failover_peer_stream_self_reference}
    else
      :ok
    end
  end

  defp validate_failover_peer_stream(_peer, _camera_name),
    do: {:error, :invalid_failover_peer_url}

  defp validate_failover_standby(%Failover{mode: "backup", hot_buffer_enabled: false}, true) do
    {:error, :failover_backup_requires_disabled_stream_when_hot_buffer_off}
  end

  defp validate_failover_standby(%Failover{} = failover, _camera_enabled), do: {:ok, failover}

  defp repair_raw(raw), do: map_value(raw, "repair") || %{}
  defp hot_buffer_raw(raw), do: map_value(raw, "hotBuffer") || %{}

  defp repair_concurrency_key(raw) do
    if Map.has_key?(raw, "maxConcurrentDownloads"),
      do: "maxConcurrentDownloads",
      else: "maxConcurrency"
  end

  defp recovery_min_stable_key(raw) do
    if Map.has_key?(raw, "recoveryMinStableSec"),
      do: "recoveryMinStableSec",
      else: "stableRecoveryDurationSec"
  end

  defp onvif_events_retention_days_value(raw) do
    raw
    |> Map.get("eventsRetentionDays", Map.get(raw, "retentionDays"))
    |> RetentionDuration.parse()
  end

  defp onvif_events_pull_interval_ms_value(raw) do
    raw
    |> Map.get("eventsPullIntervalMs")
    |> optional_positive_integer()
  end

  defp optional_positive_integer(nil), do: {:ok, nil}

  defp optional_positive_integer(value) do
    case integer_parse(value) do
      integer when is_integer(integer) and integer > 0 -> {:ok, integer}
      _other -> {:error, :invalid_events_pull_interval_ms}
    end
  end

  defp optional_positive_int(raw, key, error_reason) do
    case integer_parse(Map.get(raw, key)) do
      nil -> {:ok, nil}
      integer when is_integer(integer) and integer > 0 -> {:ok, integer}
      _other -> {:error, error_reason}
    end
  end

  defp optional_non_negative_int(raw, key, error_reason) do
    case integer_parse(Map.get(raw, key)) do
      nil -> {:ok, nil}
      integer when is_integer(integer) and integer >= 0 -> {:ok, integer}
      _other -> {:error, error_reason}
    end
  end

  defp positive_int_value(raw, key, default, error_reason) do
    case optional_positive_int(raw, key, error_reason) do
      {:ok, nil} -> {:ok, default}
      other -> other
    end
  end

  defp non_negative_int_value(raw, key, default, error_reason) do
    case optional_non_negative_int(raw, key, error_reason) do
      {:ok, nil} -> {:ok, default}
      other -> other
    end
  end

  defp optional_positive_float(raw, key, error_reason) do
    case float_parse(Map.get(raw, key)) do
      nil -> {:ok, nil}
      value when is_float(value) and value > 0 -> {:ok, value}
      _other -> {:error, error_reason}
    end
  end

  defp optional_resolution(raw) do
    case optional_string(raw, "resolution") do
      nil ->
        {:ok, nil}

      resolution ->
        if String.match?(resolution, ~r/^\d+x\d+$/) do
          {:ok, resolution}
        else
          {:error, :invalid_resolution}
        end
    end
  end

  defp auth_mode_value(raw) do
    raw
    |> optional_string("authMode")
    |> normalize_auth_mode()
  end

  defp normalize_auth_mode(nil), do: {:ok, "none"}

  defp normalize_auth_mode(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "" -> {:ok, "none"}
      "none" -> {:ok, "none"}
      "static" -> {:ok, "static"}
      "authbackend" -> {:ok, "authBackend"}
      "backend" -> {:ok, "authBackend"}
      _other -> {:error, :invalid_auth_mode}
    end
  end

  defp ingest_producer_value(raw, key, default) do
    raw
    |> optional_string(key)
    |> normalize_ingest_producer(default)
  end

  defp optional_ingest_producer(raw, key) do
    raw
    |> optional_string(key)
    |> normalize_optional_ingest_producer()
  end

  defp normalize_optional_ingest_producer(nil), do: {:ok, nil}
  defp normalize_optional_ingest_producer(value), do: normalize_ingest_producer(value, nil)

  defp normalize_ingest_producer(nil, default), do: {:ok, default}

  defp normalize_ingest_producer(value, _default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s-]+/, "_") do
      "ffmpeg_nif" -> {:ok, "ffmpeg_nif"}
      _other -> {:error, :invalid_ingest_producer}
    end
  end

  defp optional_audio_codec(raw) do
    raw
    |> optional_string("audioCodec")
    |> normalize_optional_audio_codec()
  end

  defp normalize_optional_audio_codec(nil), do: {:ok, nil}

  defp normalize_optional_audio_codec(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "" -> {:ok, nil}
      "copy" -> {:ok, "copy"}
      "source" -> {:ok, "copy"}
      "passthrough" -> {:ok, "copy"}
      "aac" -> {:ok, "aac"}
      _other -> {:error, :invalid_audio_codec}
    end
  end

  defp optional_direct_archive_video_timeline_repair_mode(raw) do
    raw
    |> optional_string("directArchiveVideoTimelineRepairMode")
    |> normalize_optional_direct_archive_video_timeline_repair_mode()
  end

  defp normalize_optional_direct_archive_video_timeline_repair_mode(nil), do: {:ok, nil}

  defp normalize_optional_direct_archive_video_timeline_repair_mode(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "" -> {:ok, nil}
      "default" -> {:ok, nil}
      "global" -> {:ok, nil}
      "auto" -> {:ok, "auto"}
      "always" -> {:ok, "always"}
      "on" -> {:ok, "always"}
      "true" -> {:ok, "always"}
      "1" -> {:ok, "always"}
      "off" -> {:ok, "off"}
      "false" -> {:ok, "off"}
      "0" -> {:ok, "off"}
      "disabled" -> {:ok, "off"}
      _other -> {:error, :invalid_direct_archive_video_timeline_repair_mode}
    end
  end

  defp storage_value(raw, dvr_root) do
    case Map.get(raw, "storage") do
      nil -> {:ok, Config.default_storage(dvr_root)}
      storage when is_map(storage) -> build_storage(storage, dvr_root)
      _other -> {:error, :invalid_storage}
    end
  end

  defp build_storage(%{} = raw, dvr_root) do
    with {:ok, volumes} <- storage_volumes_value(raw, dvr_root),
         {:ok, write_policy} <- write_policy_value(raw, volumes) do
      {:ok,
       %Storage{
         mode: storage_mode_value(raw, "mode", "single_volume"),
         require_mountpoints: boolean_value(raw, "requireMountpoints", false),
         volumes: volumes,
         write_policy: write_policy
       }}
    end
  end

  defp storage_volumes_value(raw, dvr_root) do
    case Map.get(raw, "volumes") do
      nil ->
        dvr_root
        |> Config.default_storage()
        |> Map.fetch!(:volumes)
        |> validate_storage_volumes(raw)

      volumes when is_list(volumes) ->
        volumes
        |> Enum.with_index()
        |> Enum.reduce_while({:ok, []}, fn {volume, index}, {:ok, acc} ->
          case build_storage_volume(volume) do
            {:ok, built} -> {:cont, {:ok, [built | acc]}}
            {:error, reason} -> {:halt, {:error, {:invalid_storage_volume, index, reason}}}
          end
        end)
        |> case do
          {:ok, built} -> validate_storage_volumes(Enum.reverse(built), raw)
          {:error, _reason} = error -> error
        end

      _other ->
        {:error, :invalid_storage_volumes}
    end
  end

  defp build_storage_volume(%{} = raw) do
    id = optional_string(raw, "id")
    root = optional_string(raw, "root")

    cond do
      is_nil(id) ->
        {:error, :missing_id}

      invalid_volume_id?(id) ->
        {:error, :invalid_id}

      is_nil(root) ->
        {:error, :missing_root}

      Path.type(root) != :absolute ->
        {:error, :invalid_root}

      true ->
        {:ok,
         %Volume{
           id: id,
           root: root,
           enabled: boolean_value(raw, "enabled", true),
           writable: boolean_value(raw, "writable", true),
           weight: positive_integer_value(raw, "weight", 1),
           min_free_bytes: optional_non_negative_integer(raw, "minFreeBytes"),
           max_usage_percent: optional_percent(raw, "maxUsagePercent"),
           role: optional_string(raw, "role")
         }}
    end
  end

  defp build_storage_volume(_raw), do: {:error, :invalid_volume}

  defp validate_storage_volumes([], _raw), do: {:error, :storage_volumes_required}

  defp validate_storage_volumes(volumes, raw) do
    ids = Enum.map(volumes, & &1.id)

    cond do
      length(ids) != length(Enum.uniq(ids)) -> {:error, :duplicate_storage_volume_id}
      not unsafe_storage_roots_allowed?(raw) -> validate_storage_volume_safety(volumes)
      true -> {:ok, volumes}
    end
  end

  defp unsafe_storage_roots_allowed?(raw) do
    boolean_value(raw, "allowUnsafeRoots", false) or
      System.get_env("SESAME_DVR_ALLOW_UNSAFE_STORAGE_ROOTS") in ["1", "true", "yes"]
  end

  defp validate_storage_volume_safety(volumes) do
    roots = Enum.map(volumes, &Path.expand(&1.root))
    config_dir = SesameDvr.config_path() |> Path.expand() |> Path.dirname()

    cond do
      Enum.any?(roots, &dangerous_storage_root?(&1, config_dir)) ->
        {:error, :unsafe_storage_volume_root}

      overlapping_roots?(roots) ->
        {:error, :overlapping_storage_volume_roots}

      true ->
        {:ok, volumes}
    end
  end

  defp dangerous_storage_root?("/", _config_dir), do: true
  defp dangerous_storage_root?("/var", _config_dir), do: true

  defp dangerous_storage_root?(root, config_dir) do
    root == config_dir or path_contains?(root, config_dir) or path_contains?(config_dir, root)
  end

  defp overlapping_roots?(roots) do
    roots
    |> Enum.with_index()
    |> Enum.any?(fn {root, index} ->
      roots
      |> Enum.with_index()
      |> Enum.any?(fn {other, other_index} ->
        index != other_index and (root == other or path_contains?(root, other))
      end)
    end)
  end

  defp path_contains?(parent, child) do
    parent = Path.expand(parent)
    child = Path.expand(child)
    String.starts_with?(child, parent <> "/")
  end

  defp write_policy_value(raw, volumes) do
    policy = map_value(raw, "writePolicy") || %{}
    default_volume_id = volumes |> List.first() |> Map.fetch!(:id)
    volume_id = optional_string(policy, "volumeId") || optional_string(policy, "volume_id")

    write_policy = %WritePolicy{
      type: storage_policy_type_value(policy, "type", "single"),
      scope: storage_policy_scope_value(policy, "scope", "camera"),
      volume_id: volume_id || default_volume_id,
      fallback: optional_string(policy, "fallback")
    }

    if write_policy.volume_id in Enum.map(volumes, & &1.id) do
      {:ok, write_policy}
    else
      {:error, :invalid_storage_write_policy_volume}
    end
  end

  defp storage_mode_value(raw, key, default) do
    raw
    |> optional_string(key)
    |> normalize_token(default)
    |> case do
      value when value in ["single_volume", "multi_volume", "hybrid"] -> value
      _other -> default
    end
  end

  defp storage_policy_type_value(raw, key, default) do
    raw
    |> optional_string(key)
    |> normalize_token(default)
    |> case do
      value when value in ["single", "round_robin", "weighted_round_robin", "least_used"] ->
        value

      _other ->
        default
    end
  end

  defp storage_policy_scope_value(raw, key, default) do
    raw
    |> optional_string(key)
    |> normalize_token(default)
    |> case do
      value when value in ["global", "camera", "camera_segment"] -> value
      _other -> default
    end
  end

  defp normalize_token(nil, default), do: default

  defp normalize_token(value, _default) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  defp invalid_volume_id?(id) do
    not String.match?(id, ~r/^[A-Za-z0-9_.-]+$/)
  end

  defp invalid_agent_id?(id) do
    not String.match?(id, ~r/^[A-Za-z0-9_.:-]+$/)
  end

  defp invalid_agent_camera_id?(id), do: invalid_agent_id?(id)

  defp invalid_push_stream_name?(name) do
    not String.match?(name, ~r/^[A-Za-z0-9_.:-]+$/)
  end

  defp agent_status_value(raw) do
    raw
    |> optional_string("status")
    |> normalize_token("offline")
    |> case do
      value when value in ["offline", "online", "disabled", "unknown"] -> value
      _other -> "offline"
    end
  end

  defp agent_id(name) when is_binary(name) do
    slug =
      name
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9_.:-]+/u, "-")
      |> String.trim("-")
      |> case do
        "" -> "agent"
        value -> value
      end

    digest =
      :crypto.hash(:sha256, name)
      |> Base.encode16(case: :lower)
      |> binary_part(0, 8)

    "agt-#{slug}-#{digest}"
  end

  defp positive_integer_value(raw, key, default) do
    case integer_parse(Map.get(raw, key)) do
      value when is_integer(value) and value > 0 -> value
      _other -> default
    end
  end

  defp optional_non_negative_integer(raw, key) do
    case integer_parse(Map.get(raw, key)) do
      value when is_integer(value) and value >= 0 -> value
      _other -> nil
    end
  end

  defp optional_percent(raw, key) do
    case integer_parse(Map.get(raw, key)) do
      value when is_integer(value) and value >= 0 and value <= 100 -> value
      _other -> nil
    end
  end

  defp required_string(raw, key) do
    case optional_string(raw, key) do
      nil -> nil
      value -> value
    end
  end

  defp optional_string(raw, key) do
    case Map.get(raw, key) do
      value when is_binary(value) ->
        trimmed = String.trim(value)
        if trimmed == "", do: nil, else: trimmed

      _other ->
        nil
    end
  end

  defp display_name(raw) do
    optional_string(raw, "displayName") || optional_string(raw, "title")
  end

  defp string_value(raw, key, default) do
    optional_string(raw, key) || default
  end

  defp string_list_value(raw, key) do
    case Map.get(raw, key) do
      list when is_list(list) ->
        list
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      _other ->
        []
    end
  end

  defp map_value(raw, key) do
    case Map.get(raw, key) do
      value when is_map(value) -> value
      _other -> nil
    end
  end

  defp integer_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> default
    end
  end

  defp integer_parse(value) when is_integer(value), do: value
  defp integer_parse(value) when is_float(value), do: trunc(value)

  defp integer_parse(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp integer_parse(_value), do: nil

  defp float_parse(value) when is_integer(value), do: value / 1
  defp float_parse(value) when is_float(value), do: value

  defp float_parse(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp float_parse(_value), do: nil

  defp boolean_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_boolean(value) -> value
      _other -> default
    end
  end

  defp float_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value / 1
      value when is_float(value) -> value
      _other -> default
    end
  end

  defp optional_float(raw, key) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value / 1
      value when is_float(value) -> value
      _other -> nil
    end
  end

  defp number_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value
      value when is_float(value) -> value
      _other -> default
    end
  end

  defp onvif_device_id(%OnvifDevice{} = device) do
    device
    |> Config.onvif_device_key()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
    |> binary_part(0, 16)
  end
end
