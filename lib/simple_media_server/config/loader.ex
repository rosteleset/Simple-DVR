defmodule SimpleMediaServer.Config.Loader do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.RetentionDuration
  alias SimpleMediaServer.SRS.StreamName

  def load(path \\ SimpleMediaServer.config_path()) do
    with {:ok, raw} <- File.read(path),
         {:ok, decoded} <- Jason.decode(raw),
         {:ok, config} <- build_config(decoded) do
      {:ok, config}
    else
      {:error, _reason} = error -> error
      other -> {:error, other}
    end
  end

  def load!(path \\ SimpleMediaServer.config_path()) do
    case load(path) do
      {:ok, config} -> config
      {:error, reason} -> raise "failed to load config #{path}: #{inspect(reason)}"
    end
  end

  def from_map(%{} = raw), do: build_config(raw)
  def from_map(_raw), do: {:error, :invalid_config_format}

  defp build_config(%{} = raw) do
    with {:ok, cameras} <- build_cameras(Map.get(raw, "cameras", [])) do
      {:ok,
       %Config{
         dvr_root: string_value(raw, "dvrRoot", "/var/dvr"),
         ffmpeg_restart_delay_ms: integer_value(raw, "ffmpegRestartDelayMs", 5_000),
         camera_stop_timeout_ms: integer_value(raw, "cameraStopTimeoutMs", 3_000),
         preview_enabled: boolean_value(raw, "previewEnabled", true),
         preview_duration: float_value(raw, "previewDuration", 0.2),
         preview_check_interval: integer_value(raw, "previewCheckInterval", 15_000),
         preview_max_concurrency: integer_value(raw, "previewMaxConcurrency", 1),
         preview_min_interval_ms: integer_value(raw, "previewMinIntervalMs", 60_000),
         segment_duration: number_value(raw, "segmentDuration", 4),
         live_window: integer_value(raw, "liveWindow", 6),
         ingest_producer: ingest_producer_value(raw, "ingestProducer", "ffmpeg_nif"),
         membrane_storage: membrane_storage_value(raw, "membraneStorage", "archive"),
         membrane_h265_repeat_parameter_sets:
           boolean_value(raw, "membraneH265RepeatParameterSets", true),
         ems_lite_mirror_enabled: boolean_value(raw, "emsLiteMirrorEnabled", false),
         ems_lite_prune_mirrored_legacy_enabled:
           boolean_value(raw, "emsLitePruneMirroredLegacyEnabled", false),
         ems_lite_prune_mirrored_legacy_min_age_seconds:
           integer_value(raw, "emsLitePruneMirroredLegacyMinAgeSeconds", 3_600),
         cleanup_interval_minutes: integer_value(raw, "cleanupIntervalMinutes", 5),
         archive_stale_restart_enabled: boolean_value(raw, "archiveStaleRestartEnabled", true),
         archive_stale_restart_after_seconds:
           integer_value(raw, "archiveStaleRestartAfterSeconds", 300),
         auth_backend_url: optional_string(raw, "authBackendUrl"),
         srs_api_url: string_value(raw, "srsApiUrl", "http://127.0.0.1:1985"),
         srs_stream_monitor_enabled: boolean_value(raw, "srsStreamMonitorEnabled", false),
         srs_stream_monitor_initial_delay_ms:
           integer_value(raw, "srsStreamMonitorInitialDelayMs", 30_000),
         srs_stream_monitor_interval_ms: integer_value(raw, "srsStreamMonitorIntervalMs", 15_000),
         srs_stream_monitor_missing_threshold:
           integer_value(raw, "srsStreamMonitorMissingThreshold", 3),
         srs_stream_monitor_request_timeout_ms:
           integer_value(raw, "srsStreamMonitorRequestTimeoutMs", 2_000),
         srs_stream_monitor_restart_grace_ms:
           integer_value(raw, "srsStreamMonitorRestartGraceMs", 300_000),
         cameras: cameras
       }}
    end
  end

  defp build_config(_raw), do: {:error, :invalid_config_format}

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
    source = source_value(raw)

    cond do
      is_nil(name) ->
        {:error, :missing_name}

      invalid_camera_name?(name) ->
        {:error, :invalid_name}

      is_nil(source) ->
        {:error, :missing_source}

      true ->
        with {:ok, retention_days} <- retention_days_value(raw) do
          {ffmpeg_input_args, ffmpeg_args} =
            normalize_ffmpeg_args(
              string_list_value(raw, "ffmpegInputArgs"),
              string_list_value(raw, "ffmpegArgs")
            )

          {:ok,
           %Camera{
             name: name,
             source: source,
             enabled: boolean_value(raw, "enabled", true),
             retention_days: retention_days,
             disable_audio: Map.get(raw, "disableAudio", false) == true,
             audio_args: string_list_value(raw, "audioArgs"),
             ffmpeg_input_args: ffmpeg_input_args,
             ffmpeg_args: ffmpeg_args,
             rtmp_push_url: rtmp_push_url_value(raw, name),
             ingest_producer: optional_ingest_producer(raw, "ingestProducer"),
             membrane_storage: optional_membrane_storage(raw, "membraneStorage"),
             membrane_h265_repeat_parameter_sets:
               optional_boolean(raw, "membraneH265RepeatParameterSets"),
             ems_lite_mirror_enabled: optional_boolean(raw, "emsLiteMirrorEnabled"),
             auth_mode: auth_mode_value(raw),
             auth_token: optional_string(raw, "authToken")
           }}
        end
    end
  end

  def build_camera(_raw), do: {:error, :invalid_camera_format}

  defp normalize_ffmpeg_args(input_args, ffmpeg_args) when is_list(input_args) and is_list(ffmpeg_args) do
    cond do
      ffmpeg_args == [] and legacy_input_arg_bundle?(input_args) ->
        {[], input_args}

      true ->
        {input_args, ffmpeg_args}
    end
  end

  defp legacy_input_arg_bundle?(["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]), do: true

  defp legacy_input_arg_bundle?([
         "-bsf:v",
         "dump_extra",
         "-tag:v",
         "7",
         "-max_interleave_delta",
         "0"
       ]),
       do: true

  defp legacy_input_arg_bundle?(_), do: false

  defp invalid_camera_name?(name) do
    String.contains?(name, "/") or name in [".", ".."]
  end

  defp source_value(raw) do
    optional_string(raw, "source") || optional_string(raw, "rtsp")
  end

  defp retention_days_value(raw) do
    raw
    |> Map.get("retentionDays", Map.get(raw, "retensionDays"))
    |> RetentionDuration.parse()
  end

  defp rtmp_push_url_value(raw, name) do
    raw
    |> optional_string("rtmpPushUrl")
    |> StreamName.normalize_rtmp_push_url(name)
  end

  defp auth_mode_value(raw) do
    raw
    |> optional_string("authMode")
    |> normalize_auth_mode()
  end

  defp normalize_auth_mode(nil), do: "none"

  defp normalize_auth_mode(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "static" -> "static"
      "authbackend" -> "authBackend"
      "backend" -> "authBackend"
      _other -> "none"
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

  defp normalize_optional_ingest_producer(nil), do: nil
  defp normalize_optional_ingest_producer(value), do: normalize_ingest_producer(value, nil)

  defp normalize_ingest_producer(nil, default), do: default

  defp normalize_ingest_producer(value, default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "membrane" -> "membrane"
      "ffmpeg" -> "ffmpeg"
      "ffmpegcli" -> "ffmpeg"
      "ffmpegnif" -> "ffmpeg_nif"
      _other -> default
    end
  end

  defp membrane_storage_value(raw, key, default) do
    raw
    |> optional_string(key)
    |> normalize_membrane_storage(default)
  end

  defp optional_membrane_storage(raw, key) do
    raw
    |> optional_string(key)
    |> normalize_optional_membrane_storage()
  end

  defp normalize_optional_membrane_storage(nil), do: nil
  defp normalize_optional_membrane_storage(value), do: normalize_membrane_storage(value, nil)

  defp normalize_membrane_storage(nil, default), do: default

  defp normalize_membrane_storage(value, default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s_-]+/, "") do
      "archive" -> "archive"
      "default" -> "archive"
      "blackhole" -> "blackhole"
      "discard" -> "blackhole"
      _other -> default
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

  defp integer_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> default
    end
  end

  defp boolean_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_boolean(value) -> value
      _other -> default
    end
  end

  defp optional_boolean(raw, key) do
    case Map.get(raw, key) do
      value when is_boolean(value) -> value
      _other -> nil
    end
  end

  defp float_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value / 1
      value when is_float(value) -> value
      _other -> default
    end
  end

  defp number_value(raw, key, default) do
    case Map.get(raw, key) do
      value when is_integer(value) -> value
      value when is_float(value) -> value
      _other -> default
    end
  end
end
