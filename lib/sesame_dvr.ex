defmodule SesameDvr do
  @moduledoc false

  @default_port 3000
  @default_segment_index_refresh_ms 5_000
  @default_segment_index_full_refresh_ms 3_600_000
  @default_profiling_enabled false
  @default_profiling_log_threshold_ms 0
  @default_segment_index_event_driven true
  @default_segment_index_apply_delay_ms 250
  @default_segment_index_reconcile_pause_ms 100
  @default_segment_index_recent_reconciliation_enabled false
  @default_segment_index_reconcile_check_ms 60_000
  @default_segment_index_recent_mtime_grace_ms 2_000
  @default_segment_index_heap_shrink_after_ms 15_000
  @default_segment_index_heap_shrink_threshold_bytes 64 * 1024 * 1024
  @default_segment_index_process_model :per_camera
  @default_segment_index_shards 64
  @default_camera_runtime_process_model :direct
  @default_management_allow_remote false
  @default_dvr_root "/var/dvr"
  @default_state_dir "/var/lib/sesame-dvr"
  @default_onvif_runtime_port 3001
  @default_system_metrics_history_interval_ms 60_000
  @default_system_metrics_history_retention_ms 7 * 24 * 60 * 60 * 1_000
  @default_stream_bitrate_history_interval_ms 60_000
  @default_stream_bitrate_history_retention_ms 7 * 24 * 60 * 60 * 1_000
  @default_stream_bitrate_history_detail_retention_ms 6 * 60 * 60 * 1_000
  @default_stream_bitrate_history_stream_limit 200
  @default_onvif_event_retention_days 7
  @default_onvif_event_pull_interval_ms 10_000
  @default_debug_enabled false
  @default_event_log_store_enabled true
  @default_ffmpeg_log_store_enabled true
  @default_system_metrics_history_snapshot_cache_ttl_ms 1_000
  @default_system_metrics_history_native_cpu_sample_interval_ms 60_000

  def app_port do
    env_int("PORT") || Application.get_env(:sesame_dvr, :port, @default_port)
  end

  def runtime_role do
    raw =
      env_path("SESAME_DVR_ROLE") ||
        Application.get_env(:sesame_dvr, :runtime_role, "all")

    case raw |> to_string() |> String.trim() |> String.downcase() do
      "dvr" -> :dvr
      "onvif" -> :onvif
      "all" -> :all
      _other -> :all
    end
  end

  def onvif_runtime_port do
    env_int("SESAME_DVR_ONVIF_PORT") ||
      Application.get_env(:sesame_dvr, :onvif_runtime_port, @default_onvif_runtime_port)
  end

  def onvif_runtime_url do
    env_path("SESAME_DVR_ONVIF_RUNTIME_URL") ||
      Application.get_env(:sesame_dvr, :onvif_runtime_url)
  end

  def archive_base_url do
    "http://127.0.0.1:#{app_port()}"
  end

  def config_path do
    env_path("SESAME_DVR_CONFIG_PATH") ||
      Application.get_env(
        :sesame_dvr,
        :config_path,
        Path.join(File.cwd!(), "config.json")
      )
  end

  def state_dir do
    env_path("SESAME_DVR_STATE_DIR") ||
      Application.get_env(:sesame_dvr, :state_dir) ||
      default_state_dir()
  end

  def ffprobe_cache_path do
    env_path("SESAME_DVR_FFPROBE_CACHE_PATH") ||
      Application.get_env(
        :sesame_dvr,
        :ffprobe_cache_path,
        Path.join(state_dir(), "ffprobe-cache.json")
      )
  end

  def system_metrics_history_path do
    env_path("SESAME_DVR_SYSTEM_METRICS_HISTORY_PATH") ||
      Application.get_env(
        :sesame_dvr,
        :system_metrics_history_path,
        Path.join(state_dir(), "system-metrics-history.jsonl")
      )
  end

  def system_metrics_history_interval_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_INTERVAL_MS") ||
      Application.get_env(
        :sesame_dvr,
        :system_metrics_history_interval_ms,
        @default_system_metrics_history_interval_ms
      )
  end

  def system_metrics_history_retention_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_RETENTION_MS") ||
      Application.get_env(
        :sesame_dvr,
        :system_metrics_history_retention_ms,
        @default_system_metrics_history_retention_ms
      )
  end

  def system_metrics_history_snapshot_cache_ttl_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_SNAPSHOT_CACHE_TTL_MS") ||
      Application.get_env(
        :sesame_dvr,
        :system_metrics_history_snapshot_cache_ttl_ms,
        @default_system_metrics_history_snapshot_cache_ttl_ms
      )
  end

  def system_metrics_history_native_cpu_sample_interval_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_NATIVE_CPU_SAMPLE_INTERVAL_MS") ||
      Application.get_env(
        :sesame_dvr,
        :system_metrics_history_native_cpu_sample_interval_ms,
        @default_system_metrics_history_native_cpu_sample_interval_ms
      )
  end

  def stream_bitrate_history_path do
    env_path("SESAME_DVR_STREAM_BITRATE_HISTORY_PATH") ||
      Application.get_env(
        :sesame_dvr,
        :stream_bitrate_history_path,
        Path.join(state_dir(), "stream-bitrate-history.jsonl")
      )
  end

  def stream_bitrate_history_interval_ms do
    env_int("SESAME_DVR_STREAM_BITRATE_HISTORY_INTERVAL_MS") ||
      Application.get_env(
        :sesame_dvr,
        :stream_bitrate_history_interval_ms,
        @default_stream_bitrate_history_interval_ms
      )
  end

  def stream_bitrate_history_retention_ms do
    env_int("SESAME_DVR_STREAM_BITRATE_HISTORY_RETENTION_MS") ||
      Application.get_env(
        :sesame_dvr,
        :stream_bitrate_history_retention_ms,
        @default_stream_bitrate_history_retention_ms
      )
  end

  def stream_bitrate_history_detail_retention_ms do
    env_int("SESAME_DVR_STREAM_BITRATE_HISTORY_DETAIL_RETENTION_MS") ||
      Application.get_env(
        :sesame_dvr,
        :stream_bitrate_history_detail_retention_ms,
        @default_stream_bitrate_history_detail_retention_ms
      )
  end

  def stream_bitrate_history_stream_limit do
    env_int("SESAME_DVR_STREAM_BITRATE_HISTORY_STREAM_LIMIT") ||
      Application.get_env(
        :sesame_dvr,
        :stream_bitrate_history_stream_limit,
        @default_stream_bitrate_history_stream_limit
      )
  end

  def onvif_events_dir do
    env_path("SESAME_DVR_ONVIF_EVENTS_DIR") ||
      Application.get_env(:sesame_dvr, :onvif_events_dir) ||
      Path.join(onvif_events_root(), "onvif-events")
  end

  def onvif_event_retention_days do
    env_number("SESAME_DVR_ONVIF_EVENT_RETENTION_DAYS") ||
      Application.get_env(
        :sesame_dvr,
        :onvif_event_retention_days,
        @default_onvif_event_retention_days
      )
  end

  def onvif_event_pull_interval_ms do
    env_int("SESAME_DVR_ONVIF_EVENT_PULL_INTERVAL_MS") ||
      runtime_config_value(:onvif_event_pull_interval_ms) ||
      Application.get_env(
        :sesame_dvr,
        :onvif_event_pull_interval_ms,
        @default_onvif_event_pull_interval_ms
      )
  end

  defp runtime_config_value(key) do
    with pid when is_pid(pid) <- Process.whereis(SesameDvr.Config.Store),
         config <- SesameDvr.Config.Store.get() do
      Map.get(config, key)
    else
      _other -> nil
    end
  rescue
    _error -> nil
  end

  def segment_index_refresh_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_REFRESH_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_refresh_ms,
        @default_segment_index_refresh_ms
      )
  end

  def segment_index_full_refresh_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_FULL_REFRESH_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_full_refresh_ms,
        @default_segment_index_full_refresh_ms
      )
  end

  def profiling_enabled? do
    case env_bool("SESAME_DVR_PROFILING_ENABLED") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :profiling_enabled,
          @default_profiling_enabled
        )

      value ->
        value
    end
  end

  def profiling_log_threshold_ms do
    env_int("SESAME_DVR_PROFILING_LOG_THRESHOLD_MS") ||
      Application.get_env(
        :sesame_dvr,
        :profiling_log_threshold_ms,
        @default_profiling_log_threshold_ms
      )
  end

  def segment_index_event_driven? do
    case env_bool("SESAME_DVR_SEGMENT_INDEX_EVENT_DRIVEN") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :segment_index_event_driven,
          @default_segment_index_event_driven
        )

      value ->
        value
    end
  end

  def segment_index_apply_delay_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_APPLY_DELAY_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_apply_delay_ms,
        @default_segment_index_apply_delay_ms
      )
  end

  def segment_index_reconcile_pause_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECONCILE_PAUSE_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_reconcile_pause_ms,
        @default_segment_index_reconcile_pause_ms
      )
  end

  def segment_index_recent_reconciliation_enabled? do
    case env_bool("SESAME_DVR_SEGMENT_INDEX_RECENT_RECONCILIATION_ENABLED") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :segment_index_recent_reconciliation_enabled,
          @default_segment_index_recent_reconciliation_enabled
        )

      value ->
        value
    end
  end

  def segment_index_reconcile_check_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_reconcile_check_ms,
        @default_segment_index_reconcile_check_ms
      )
  end

  def segment_index_recent_mtime_grace_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS") ||
      Application.get_env(
        :sesame_dvr,
        :segment_index_recent_mtime_grace_ms,
        @default_segment_index_recent_mtime_grace_ms
      )
  end

  def segment_index_heap_shrink_after_ms do
    value =
      env_int("SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_AFTER_MS") ||
        Application.get_env(
          :sesame_dvr,
          :segment_index_heap_shrink_after_ms,
          @default_segment_index_heap_shrink_after_ms
        )

    max(value, 0)
  end

  def segment_index_heap_shrink_threshold_bytes do
    value =
      env_int("SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_THRESHOLD_BYTES") ||
        Application.get_env(
          :sesame_dvr,
          :segment_index_heap_shrink_threshold_bytes,
          @default_segment_index_heap_shrink_threshold_bytes
        )

    max(value, 0)
  end

  def segment_index_native? do
    segment_index_backend() == :native
  end

  def segment_index_backend do
    backend =
      normalize_segment_index_backend(env_path("SESAME_DVR_SEGMENT_INDEX_BACKEND")) ||
        normalize_segment_index_backend(Application.get_env(:sesame_dvr, :segment_index_backend)) ||
        :native

    if protected_runtime_expected?(), do: :native, else: backend
  end

  def segment_index_elixir_fallback_allowed? do
    not protected_runtime_expected?() and not SesameDvr.Version.protected?()
  end

  def segment_index_sharded? do
    segment_index_process_model() == :sharded
  end

  def segment_index_process_model do
    normalize_segment_index_process_model(env_path("SESAME_DVR_SEGMENT_INDEX_PROCESS_MODEL")) ||
      normalize_segment_index_process_model(
        Application.get_env(:sesame_dvr, :segment_index_process_model)
      ) ||
      @default_segment_index_process_model
  end

  def segment_index_shards do
    value =
      env_int("SESAME_DVR_SEGMENT_INDEX_SHARDS") ||
        Application.get_env(:sesame_dvr, :segment_index_shards, @default_segment_index_shards)

    value
    |> normalize_positive_int(@default_segment_index_shards)
    |> min(1024)
  end

  def camera_runtime_direct? do
    camera_runtime_process_model() == :direct
  end

  def camera_runtime_process_model do
    normalize_camera_runtime_process_model(env_path("SESAME_DVR_CAMERA_RUNTIME_PROCESS_MODEL")) ||
      normalize_camera_runtime_process_model(
        Application.get_env(:sesame_dvr, :camera_runtime_process_model)
      ) ||
      @default_camera_runtime_process_model
  end

  defp normalize_segment_index_backend(nil), do: nil
  defp normalize_segment_index_backend(:native), do: :native
  defp normalize_segment_index_backend(:elixir), do: :elixir
  defp normalize_segment_index_backend(true), do: :native
  defp normalize_segment_index_backend(false), do: :elixir

  defp normalize_segment_index_backend(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "native" -> :native
      "elixir" -> :elixir
      "beam" -> :elixir
      _other -> nil
    end
  end

  defp normalize_segment_index_backend(_value), do: nil

  defp normalize_segment_index_process_model(nil), do: nil
  defp normalize_segment_index_process_model(:per_camera), do: :per_camera
  defp normalize_segment_index_process_model(:legacy), do: :per_camera
  defp normalize_segment_index_process_model(:sharded), do: :sharded
  defp normalize_segment_index_process_model(:ets), do: :sharded

  defp normalize_segment_index_process_model(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "per_camera" -> :per_camera
      "per-camera" -> :per_camera
      "legacy" -> :per_camera
      "process" -> :per_camera
      "sharded" -> :sharded
      "shard" -> :sharded
      "ets" -> :sharded
      _other -> nil
    end
  end

  defp normalize_segment_index_process_model(_value), do: nil

  defp normalize_camera_runtime_process_model(nil), do: nil
  defp normalize_camera_runtime_process_model(:direct), do: :direct
  defp normalize_camera_runtime_process_model(:runner), do: :direct
  defp normalize_camera_runtime_process_model(:ffmpeg_runner), do: :direct
  defp normalize_camera_runtime_process_model(:supervisor), do: :supervisor
  defp normalize_camera_runtime_process_model(:legacy), do: :supervisor

  defp normalize_camera_runtime_process_model(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "direct" -> :direct
      "runner" -> :direct
      "ffmpeg_runner" -> :direct
      "ffmpeg-runner" -> :direct
      "supervisor" -> :supervisor
      "legacy" -> :supervisor
      _other -> nil
    end
  end

  defp normalize_camera_runtime_process_model(_value), do: nil

  defp normalize_positive_int(value, _fallback) when is_integer(value) and value > 0, do: value
  defp normalize_positive_int(_value, fallback), do: fallback

  defp protected_runtime_expected? do
    env_bool("SESAME_DVR_PROTECTED_RUNTIME") ||
      Application.get_env(:sesame_dvr, :protected_runtime, false) == true
  end

  def management_allow_remote? do
    case env_bool("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :management_allow_remote,
          @default_management_allow_remote
        )

      value ->
        value
    end
  end

  def management_token do
    env_path("SESAME_DVR_MANAGEMENT_TOKEN") ||
      Application.get_env(:sesame_dvr, :management_token)
  end

  def debug_enabled? do
    case env_bool("SESAME_DVR_DEBUG_ENABLED") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :debug_enabled,
          @default_debug_enabled
        ) == true

      value ->
        value
    end
  end

  def event_log_store_enabled? do
    case env_bool("SESAME_DVR_EVENT_LOG_STORE_ENABLED") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :event_log_store_enabled,
          @default_event_log_store_enabled
        ) == true

      value ->
        value
    end
  end

  def ffmpeg_log_store_enabled? do
    case env_bool("SESAME_DVR_FFMPEG_LOG_STORE_ENABLED") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :ffmpeg_log_store_enabled,
          @default_ffmpeg_log_store_enabled
        ) == true

      value ->
        value
    end
  end

  defp default_state_dir do
    cond do
      File.exists?(@default_state_dir) -> @default_state_dir
      true -> config_path() |> Path.expand() |> Path.dirname()
    end
  end

  defp onvif_events_root do
    runtime_config_value(:dvr_root) ||
      Application.get_env(:sesame_dvr, :dvr_root) ||
      @default_dvr_root
  end

  defp env_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(value) do
          {int, ""} -> int
          _ -> nil
        end
    end
  end

  defp env_number(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Float.parse(String.trim(value)) do
          {number, ""} when number >= 0 ->
            if trunc(number) == number, do: trunc(number), else: number

          _other ->
            nil
        end
    end
  end

  defp env_bool(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case value |> String.trim() |> String.downcase() do
          "1" -> true
          "true" -> true
          "yes" -> true
          "on" -> true
          "0" -> false
          "false" -> false
          "no" -> false
          "off" -> false
          _other -> nil
        end
    end
  end

  defp env_path(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
