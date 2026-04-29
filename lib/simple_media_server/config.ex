defmodule SimpleMediaServer.Config do
  @moduledoc false

  alias __MODULE__.Camera

  defstruct dvr_root: "/var/dvr",
            ffmpeg_restart_delay_ms: 5_000,
            camera_stop_timeout_ms: 3_000,
            preview_enabled: true,
            preview_duration: 0.2,
            preview_check_interval: 15_000,
            preview_max_concurrency: 1,
            preview_min_interval_ms: 60_000,
            segment_duration: 4,
            live_window: 6,
            ingest_producer: "ffmpeg_nif",
            membrane_storage: "archive",
            membrane_h265_repeat_parameter_sets: true,
            ems_lite_mirror_enabled: false,
            ems_lite_prune_mirrored_legacy_enabled: false,
            ems_lite_prune_mirrored_legacy_min_age_seconds: 3_600,
            cleanup_interval_minutes: 5,
            archive_stale_restart_enabled: true,
            archive_stale_restart_after_seconds: 300,
            auth_backend_url: nil,
            srs_api_url: "http://127.0.0.1:1985",
            srs_stream_monitor_enabled: false,
            srs_stream_monitor_initial_delay_ms: 30_000,
            srs_stream_monitor_interval_ms: 15_000,
            srs_stream_monitor_missing_threshold: 3,
            srs_stream_monitor_request_timeout_ms: 2_000,
            srs_stream_monitor_restart_grace_ms: 300_000,
            cameras: []

  defmodule Camera do
    @moduledoc false

    defstruct name: nil,
              source: nil,
              enabled: true,
              retention_days: nil,
              disable_audio: false,
              audio_args: [],
              ffmpeg_input_args: [],
              ffmpeg_args: [],
              rtmp_push_url: nil,
              ingest_producer: nil,
              membrane_storage: nil,
              membrane_h265_repeat_parameter_sets: nil,
              ems_lite_mirror_enabled: nil,
              auth_mode: "none",
              auth_token: nil
  end

  def fetch_camera(%__MODULE__{cameras: cameras}, name) when is_binary(name) do
    case Enum.find(cameras, &(&1.name == name)) do
      nil -> :error
      camera -> {:ok, camera}
    end
  end

  def camera_names(%__MODULE__{cameras: cameras}) do
    Enum.map(cameras, & &1.name)
  end

  def segments_root(%__MODULE__{dvr_root: dvr_root}), do: segments_root(dvr_root)

  def segments_root(dvr_root) when is_binary(dvr_root) do
    Path.join(dvr_root, "segments")
  end

  def previews_root(%__MODULE__{dvr_root: dvr_root}), do: previews_root(dvr_root)

  def previews_root(dvr_root) when is_binary(dvr_root) do
    Path.join(dvr_root, "previews")
  end

  def segment_camera_path(%__MODULE__{} = config, camera_name) when is_binary(camera_name) do
    Path.join(segments_root(config), camera_name)
  end

  def preview_camera_path(%__MODULE__{} = config, camera_name) when is_binary(camera_name) do
    Path.join(previews_root(config), camera_name)
  end

  def ems_lite_mirror_enabled?(%__MODULE__{} = config, %Camera{} = camera) do
    case camera.ems_lite_mirror_enabled do
      value when is_boolean(value) -> value
      _other -> config.ems_lite_mirror_enabled == true
    end
  end

  def membrane_h265_repeat_parameter_sets?(%__MODULE__{} = config, %Camera{} = camera) do
    case camera.membrane_h265_repeat_parameter_sets do
      value when is_boolean(value) -> value
      _other -> config.membrane_h265_repeat_parameter_sets != false
    end
  end

  def membrane_storage_mode(%__MODULE__{} = config, %Camera{} = camera) do
    case camera.membrane_storage do
      value when value in ["archive", "blackhole"] -> value
      _other -> normalize_membrane_storage(config.membrane_storage)
    end
  end

  defp normalize_membrane_storage(value) when value in ["archive", "blackhole"], do: value
  defp normalize_membrane_storage(_value), do: "archive"
end
