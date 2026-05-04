defmodule SimpleMediaServer do
  @moduledoc false

  @default_port 3000
  @default_segment_index_refresh_ms 5_000
  @default_segment_index_full_refresh_ms 3_600_000
  @default_profiling_enabled false
  @default_profiling_log_threshold_ms 0
  @default_segment_index_event_driven true
  @default_segment_watcher_debounce_ms 250
  @default_segment_index_reconcile_pause_ms 100
  @default_segment_index_reconcile_check_ms 10_000
  @default_segment_index_recent_mtime_grace_ms 2_000
  @default_segment_index_snapshot_flush_segments 100
  @default_segment_index_snapshot_compression_level 6
  @default_management_allow_remote false
  @default_state_dir "/var/lib/sesame-dvr"
  @legacy_state_dir "/var/lib/simple-dvr"
  @default_onvif_runtime_port 3001
  @default_system_metrics_history_interval_ms 60_000
  @default_system_metrics_history_retention_ms 7 * 24 * 60 * 60 * 1_000
  @default_onvif_event_retention_days 7
  @default_onvif_event_pull_interval_ms 10_000

  def app_port do
    env_int("PORT") || Application.get_env(:simple_media_server, :port, @default_port)
  end

  def runtime_role do
    raw =
      env_path("SESAME_DVR_ROLE") ||
        env_path("SIMPLE_DVR_ROLE") ||
        env_path("SIMPLE_MEDIA_SERVER_ROLE") ||
        Application.get_env(:simple_media_server, :runtime_role, "all")

    case raw |> to_string() |> String.trim() |> String.downcase() do
      "dvr" -> :dvr
      "onvif" -> :onvif
      "all" -> :all
      _other -> :all
    end
  end

  def onvif_runtime_port do
    env_int("SESAME_DVR_ONVIF_PORT") ||
      env_int("SIMPLE_MEDIA_SERVER_ONVIF_PORT") ||
      env_int("SIMPLE_DVR_ONVIF_PORT") ||
      Application.get_env(:simple_media_server, :onvif_runtime_port, @default_onvif_runtime_port)
  end

  def onvif_runtime_url do
    env_path("SESAME_DVR_ONVIF_RUNTIME_URL") ||
      env_path("SIMPLE_MEDIA_SERVER_ONVIF_RUNTIME_URL") ||
      env_path("SIMPLE_DVR_ONVIF_RUNTIME_URL") ||
      Application.get_env(:simple_media_server, :onvif_runtime_url)
  end

  def archive_base_url do
    "http://127.0.0.1:#{app_port()}"
  end

  def config_path do
    env_path("SESAME_DVR_CONFIG_PATH") ||
      env_path("SIMPLE_MEDIA_SERVER_CONFIG_PATH") ||
      Application.get_env(
        :simple_media_server,
        :config_path,
        Path.join(File.cwd!(), "config.json")
      )
  end

  def state_dir do
    env_path("SESAME_DVR_STATE_DIR") ||
      env_path("SIMPLE_MEDIA_SERVER_STATE_DIR") ||
      Application.get_env(:simple_media_server, :state_dir) ||
      default_state_dir()
  end

  def ffprobe_cache_path do
    env_path("SESAME_DVR_FFPROBE_CACHE_PATH") ||
      env_path("SIMPLE_MEDIA_SERVER_FFPROBE_CACHE_PATH") ||
      Application.get_env(
        :simple_media_server,
        :ffprobe_cache_path,
        Path.join(state_dir(), "ffprobe-cache.json")
      )
  end

  def system_metrics_history_path do
    env_path("SESAME_DVR_SYSTEM_METRICS_HISTORY_PATH") ||
      env_path("SIMPLE_MEDIA_SERVER_SYSTEM_METRICS_HISTORY_PATH") ||
      Application.get_env(
        :simple_media_server,
        :system_metrics_history_path,
        Path.join(state_dir(), "system-metrics-history.jsonl")
      )
  end

  def system_metrics_history_interval_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_INTERVAL_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SYSTEM_METRICS_HISTORY_INTERVAL_MS") ||
      Application.get_env(
        :simple_media_server,
        :system_metrics_history_interval_ms,
        @default_system_metrics_history_interval_ms
      )
  end

  def system_metrics_history_retention_ms do
    env_int("SESAME_DVR_SYSTEM_METRICS_HISTORY_RETENTION_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SYSTEM_METRICS_HISTORY_RETENTION_MS") ||
      Application.get_env(
        :simple_media_server,
        :system_metrics_history_retention_ms,
        @default_system_metrics_history_retention_ms
      )
  end

  def onvif_events_dir do
    env_path("SESAME_DVR_ONVIF_EVENTS_DIR") ||
      env_path("SIMPLE_MEDIA_SERVER_ONVIF_EVENTS_DIR") ||
      Application.get_env(
        :simple_media_server,
        :onvif_events_dir,
        Path.join(state_dir(), "onvif-events")
      )
  end

  def onvif_event_retention_days do
    env_number("SESAME_DVR_ONVIF_EVENT_RETENTION_DAYS") ||
      env_number("SIMPLE_MEDIA_SERVER_ONVIF_EVENT_RETENTION_DAYS") ||
      Application.get_env(
        :simple_media_server,
        :onvif_event_retention_days,
        @default_onvif_event_retention_days
      )
  end

  def onvif_event_pull_interval_ms do
    env_int("SESAME_DVR_ONVIF_EVENT_PULL_INTERVAL_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_ONVIF_EVENT_PULL_INTERVAL_MS") ||
      runtime_config_value(:onvif_event_pull_interval_ms) ||
      Application.get_env(
        :simple_media_server,
        :onvif_event_pull_interval_ms,
        @default_onvif_event_pull_interval_ms
      )
  end

  defp runtime_config_value(key) do
    with pid when is_pid(pid) <- Process.whereis(SimpleMediaServer.Config.Store),
         config <- SimpleMediaServer.Config.Store.get() do
      Map.get(config, key)
    else
      _other -> nil
    end
  rescue
    _error -> nil
  end

  def segment_index_refresh_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_REFRESH_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_REFRESH_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_refresh_ms,
        @default_segment_index_refresh_ms
      )
  end

  def segment_index_full_refresh_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_FULL_REFRESH_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_FULL_REFRESH_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_full_refresh_ms,
        @default_segment_index_full_refresh_ms
      )
  end

  def profiling_enabled? do
    case env_bool_any(["SESAME_DVR_PROFILING_ENABLED", "SIMPLE_MEDIA_SERVER_PROFILING_ENABLED"]) do
      nil ->
        Application.get_env(
          :simple_media_server,
          :profiling_enabled,
          @default_profiling_enabled
        )

      value ->
        value
    end
  end

  def profiling_log_threshold_ms do
    env_int("SESAME_DVR_PROFILING_LOG_THRESHOLD_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_PROFILING_LOG_THRESHOLD_MS") ||
      Application.get_env(
        :simple_media_server,
        :profiling_log_threshold_ms,
        @default_profiling_log_threshold_ms
      )
  end

  def segment_index_event_driven? do
    case env_bool_any([
           "SESAME_DVR_SEGMENT_INDEX_EVENT_DRIVEN",
           "SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_EVENT_DRIVEN"
         ]) do
      nil ->
        Application.get_env(
          :simple_media_server,
          :segment_index_event_driven,
          @default_segment_index_event_driven
        )

      value ->
        value
    end
  end

  def segment_watcher_debounce_ms do
    env_int("SESAME_DVR_SEGMENT_WATCHER_DEBOUNCE_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_WATCHER_DEBOUNCE_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_watcher_debounce_ms,
        @default_segment_watcher_debounce_ms
      )
  end

  def segment_index_reconcile_pause_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECONCILE_PAUSE_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECONCILE_PAUSE_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_reconcile_pause_ms,
        @default_segment_index_reconcile_pause_ms
      )
  end

  def segment_index_reconcile_check_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECONCILE_CHECK_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECONCILE_CHECK_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_reconcile_check_ms,
        @default_segment_index_reconcile_check_ms
      )
  end

  def segment_index_recent_mtime_grace_ms do
    env_int("SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_recent_mtime_grace_ms,
        @default_segment_index_recent_mtime_grace_ms
      )
  end

  def segment_index_snapshot_flush_segments do
    env_int("SESAME_DVR_SEGMENT_INDEX_SNAPSHOT_FLUSH_SEGMENTS") ||
      env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_SNAPSHOT_FLUSH_SEGMENTS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_snapshot_flush_segments,
        @default_segment_index_snapshot_flush_segments
      )
  end

  def segment_index_snapshot_compression_level do
    level =
      env_int("SESAME_DVR_SEGMENT_INDEX_SNAPSHOT_COMPRESSION_LEVEL") ||
        env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_SNAPSHOT_COMPRESSION_LEVEL") ||
        Application.get_env(
          :simple_media_server,
          :segment_index_snapshot_compression_level,
          @default_segment_index_snapshot_compression_level
        )

    level
    |> max(0)
    |> min(9)
  end

  def management_allow_remote? do
    case env_bool_any([
           "SESAME_DVR_MANAGEMENT_ALLOW_REMOTE",
           "SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE"
         ]) do
      nil ->
        Application.get_env(
          :simple_media_server,
          :management_allow_remote,
          @default_management_allow_remote
        )

      value ->
        value
    end
  end

  def management_token do
    env_path("SESAME_DVR_MANAGEMENT_TOKEN") ||
      env_path("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN") ||
      Application.get_env(:simple_media_server, :management_token)
  end

  defp default_state_dir do
    cond do
      File.exists?(@default_state_dir) -> @default_state_dir
      File.exists?(@legacy_state_dir) -> @legacy_state_dir
      true -> config_path() |> Path.expand() |> Path.dirname()
    end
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

  defp env_bool_any(names) do
    Enum.reduce_while(names, nil, fn name, _acc ->
      case env_bool(name) do
        nil -> {:cont, nil}
        value -> {:halt, value}
      end
    end)
  end

  defp env_path(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
