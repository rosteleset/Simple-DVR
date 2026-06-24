defmodule SesameDvr.Config do
  @moduledoc false

  alias __MODULE__.Camera
  alias __MODULE__.AgentCamera
  alias __MODULE__.OnvifDevice
  alias __MODULE__.Storage
  alias __MODULE__.Storage.Volume
  alias __MODULE__.Storage.WritePolicy

  @supported_interface_languages ~w(ru en de fr es it pt bg pl zh ja ko ar hy)
  @preview_jpeg_scales ~w(240p 320p 480p 720p 1080p original)
  @metrics_auth_modes ~w(disabled none bearer basic)
  # Stream names are URL/path identifiers consumed by nginx, HLS playlists and
  # filesystem indexes. New writes therefore stay ASCII-only; the legacy
  # Unicode validator below is reserved for loading/editing old configs.
  @stream_name_pattern ~r/^[A-Za-z0-9][A-Za-z0-9._-]*$/
  @legacy_stream_name_pattern ~r/^[\p{L}\p{N}][\p{L}\p{N}._-]*$/u
  @stream_name_max_length 128

  defstruct dvr_root: "/var/dvr",
            ffmpeg_restart_delay_ms: 5_000,
            camera_stop_timeout_ms: 3_000,
            interface_language: "ru",
            admin_ui_password_hash: nil,
            management_token_hash: nil,
            metrics_auth_mode: "none",
            metrics_bearer_token_hash: nil,
            metrics_basic_username: nil,
            metrics_basic_password_hash: nil,
            preview_enabled: true,
            preview_mp4_cache_enabled: true,
            preview_duration: 0.2,
            preview_jpeg_enabled: false,
            preview_jpeg_scale: "320p",
            preview_check_interval: 15_000,
            preview_max_concurrency: 1,
            preview_max_candidates_per_scan: 50,
            preview_min_interval_ms: 60_000,
            ffprobe_max_concurrency: 3,
            onvif_event_pull_interval_ms: 10_000,
            segment_duration: 4,
            live_window: 6,
            ingest_producer: "ffmpeg_nif",
            cleanup_interval_minutes: 5,
            archive_stale_restart_enabled: true,
            archive_stale_restart_after_seconds: 300,
            auth_backend_url: nil,
            whep_external_base_url: nil,
            webrtc_udp_port_range: nil,
            storage: nil,
            cameras: [],
            multi_bitrate_streams: [],
            onvif_devices: [],
            agents: [],
            agent_cameras: []

  def supported_interface_languages, do: @supported_interface_languages
  def preview_jpeg_scales, do: @preview_jpeg_scales
  def metrics_auth_modes, do: @metrics_auth_modes
  def stream_name_pattern, do: "^[A-Za-z0-9][A-Za-z0-9._-]*$"
  def stream_name_max_length, do: @stream_name_max_length

  def valid_stream_name?(name) when is_binary(name) do
    name != "" and byte_size(name) <= @stream_name_max_length and
      String.match?(name, @stream_name_pattern)
  end

  def valid_stream_name?(_name), do: false

  def legacy_valid_stream_name?(name) when is_binary(name) do
    name != "" and byte_size(name) <= @stream_name_max_length and
      String.match?(name, @legacy_stream_name_pattern)
  end

  def legacy_valid_stream_name?(_name), do: false

  def valid_udp_port_range?({min, max})
      when is_integer(min) and is_integer(max) and min > 0 and max <= 65_535 and min <= max,
      do: true

  def valid_udp_port_range?(_range), do: false

  def udp_port_range_to_string(nil), do: nil
  def udp_port_range_to_string({min, max}), do: "#{min}-#{max}"

  defmodule Camera.Failover do
    @moduledoc false

    defstruct mode: "none",
              peer_url: nil,
              repair_enabled: false,
              repair_poll_interval_sec: 300,
              repair_lookback_hours: 24,
              repair_max_bandwidth_bytes_per_sec: nil,
              repair_delete_grace_sec: 3_600,
              max_repair_concurrency: 1,
              repair_delete_on_backup: false,
              poll_interval_sec: 10,
              failure_threshold: 3,
              recovery_threshold: 12,
              stable_recovery_duration_sec: 120,
              master_fresh_segment_max_age_sec: 20,
              failover_start_cooldown_sec: 60,
              failover_stop_delay_sec: 180,
              backup_retention_max_bytes: nil,
              hot_buffer_enabled: false,
              hot_buffer_duration_sec: 300,
              hot_buffer_max_bytes: nil
  end

  defmodule Camera do
    @moduledoc false

    defmodule SourceFallback do
      @moduledoc false

      defstruct id: nil,
                label: nil,
                source: nil,
                source_type: "direct",
                push: nil,
                switch_after_input_absent_sec: 10,
                switch_after_video_absent_sec: 20
    end

    defstruct name: nil,
              display_name: nil,
              source: nil,
              fallback_source: nil,
              fallback_sources: [],
              source_type: "direct",
              push: nil,
              enabled: true,
              archive_enabled: true,
              retention_days: nil,
              event_archive_retention_enabled: false,
              event_archive_max_bytes: nil,
              event_archive_max_duration: nil,
              event_archive_max_age: nil,
              timelapse_enabled: false,
              timelapse_frames_per_hour: 60,
              timelapse_retention_days: nil,
              timelapse_playback_fps: 25,
              disable_audio: false,
              webrtc_fast_start: false,
              audio_codec: nil,
              direct_archive_video_timeline_repair_mode: nil,
              ingest_producer: nil,
              failover: %__MODULE__.Failover{},
              auth_mode: "none",
              auth_token: nil

    def static_image?(%__MODULE__{} = camera) do
      static_image?(camera, camera.source)
    end

    def static_image?(%__MODULE__{source_type: "image"}, _source), do: true
    def static_image?(%__MODULE__{}, source), do: static_image_source?(source)
    def static_image?(_camera, source), do: static_image_source?(source)

    def static_image_source?(source) when is_binary(source) do
      source
      |> String.split(["?", "#"], parts: 2)
      |> List.first()
      |> String.downcase()
      |> then(fn source ->
        String.starts_with?(source, "jpeg://") or String.ends_with?(source, ".jpg") or
          String.ends_with?(source, ".jpeg")
      end)
    end

    def static_image_source?(_source), do: false

    def video_file?(%__MODULE__{} = camera) do
      video_file?(camera, camera.source)
    end

    def video_file?(%__MODULE__{source_type: "video_file"}, _source), do: true
    def video_file?(%__MODULE__{}, source), do: video_file_source?(source)
    def video_file?(_camera, source), do: video_file_source?(source)

    def video_file_source?(source) when is_binary(source) do
      source
      |> String.split(["?", "#"], parts: 2)
      |> List.first()
      |> String.downcase()
      |> then(fn source ->
        String.starts_with?(source, "video://") or String.ends_with?(source, ".mp4") or
          String.ends_with?(source, ".m4v") or String.ends_with?(source, ".mov") or
          String.ends_with?(source, ".mkv") or String.ends_with?(source, ".webm")
      end)
    end

    def video_file_source?(_source), do: false

    defmodule Push do
      @moduledoc false

      defstruct transport: "rtmp",
                publisher_kind: "external",
                stream_name: nil,
                token_hash: nil,
                agent_id: nil,
                agent_camera_id: nil,
                requested: false,
                onvif_events_requested: false
    end
  end

  defmodule Agent do
    @moduledoc false

    defstruct id: nil,
              name: nil,
              enabled: true,
              password_hash: nil,
              secret_hash: nil,
              created_at: nil,
              last_seen_at: nil,
              version: nil,
              capabilities: [],
              status: "offline"
  end

  defmodule AgentCamera do
    @moduledoc false

    defstruct agent_id: nil,
              agent_camera_id: nil,
              name: nil,
              source_kind: nil,
              rtsp_url_redacted: nil,
              snapshot_url_redacted: nil,
              rtmp_timestamp_rewrite_fps: nil,
              onvif_status: nil,
              media_status: nil,
              last_seen_at: nil
  end

  defmodule MultiBitrateStream do
    @moduledoc false

    defstruct name: nil,
              display_name: nil,
              enabled: true,
              auth_mode: "none",
              auth_token: nil,
              variants: []

    defmodule Variant do
      @moduledoc false

      defstruct name: nil,
                stream_name: nil,
                bandwidth: nil,
                average_bandwidth: nil,
                resolution: nil,
                frame_rate: nil,
                codecs: nil
    end
  end

  defmodule OnvifDevice do
    @moduledoc false

    defstruct id: nil,
              name: nil,
              host: nil,
              port: 80,
              path: "/onvif/device_service",
              username: nil,
              password: nil,
              enabled: true,
              manufacturer: nil,
              model: nil,
              firmware_version: nil,
              serial_number: nil,
              hardware_id: nil,
              last_status: nil,
              last_error: nil,
              last_checked_at: nil,
              capabilities: nil,
              capabilities_status: nil,
              capabilities_error: nil,
              capabilities_checked_at: nil,
              events_enabled: false,
              events_retention_days: nil,
              events_pull_interval_ms: nil,
              source_streams: []
  end

  defmodule Storage do
    @moduledoc false

    defstruct mode: "single_volume",
              require_mountpoints: false,
              volumes: [],
              write_policy: nil

    defmodule Volume do
      @moduledoc false

      defstruct id: nil,
                root: nil,
                enabled: true,
                writable: true,
                weight: 1,
                min_free_bytes: nil,
                max_usage_percent: nil,
                role: nil
    end

    defmodule WritePolicy do
      @moduledoc false

      defstruct type: "single",
                scope: "camera",
                volume_id: "default",
                fallback: nil
    end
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

  def fetch_multi_bitrate_stream(%__MODULE__{multi_bitrate_streams: streams}, name)
      when is_binary(name) do
    case Enum.find(streams, &(&1.name == name)) do
      nil -> :error
      stream -> {:ok, stream}
    end
  end

  def multi_bitrate_stream_names(%__MODULE__{multi_bitrate_streams: streams}) do
    Enum.map(streams, & &1.name)
  end

  def fetch_agent(%__MODULE__{agents: agents}, id) when is_binary(id) do
    case Enum.find(agents, &(&1.id == id)) do
      nil -> :error
      agent -> {:ok, agent}
    end
  end

  def agent_camera_key(%AgentCamera{} = camera) do
    [camera.agent_id, camera.agent_camera_id]
    |> Enum.map(&to_string/1)
    |> Enum.join("|")
  end

  def onvif_device_key(%OnvifDevice{} = device) do
    [
      device.host |> to_string() |> String.trim() |> String.downcase(),
      device.port,
      device.username |> to_string() |> String.trim(),
      device.path |> to_string() |> String.trim()
    ]
    |> Enum.join("|")
  end

  def segments_root(%__MODULE__{dvr_root: dvr_root}), do: segments_root(dvr_root)

  def segments_root(dvr_root) when is_binary(dvr_root) do
    Path.join(dvr_root, "segments")
  end

  def previews_root(%__MODULE__{dvr_root: dvr_root}), do: previews_root(dvr_root)

  def previews_root(dvr_root) when is_binary(dvr_root) do
    Path.join(dvr_root, "previews")
  end

  def static_sources_root(%__MODULE__{dvr_root: dvr_root}), do: static_sources_root(dvr_root)

  def static_sources_root(dvr_root) when is_binary(dvr_root) do
    Path.join(dvr_root, "static-sources")
  end

  def segment_camera_path(%__MODULE__{} = config, camera_name) when is_binary(camera_name) do
    Path.join(segments_root(config), camera_name)
  end

  def preview_camera_path(%__MODULE__{} = config, camera_name) when is_binary(camera_name) do
    Path.join(previews_root(config), camera_name)
  end

  def storage(%__MODULE__{storage: %Storage{} = storage}), do: storage

  def storage(%__MODULE__{dvr_root: dvr_root}) do
    default_storage(dvr_root)
  end

  def storage_volumes(%__MODULE__{} = config), do: storage(config).volumes

  def storage_volume(%__MODULE__{} = config, volume_id) when is_binary(volume_id) do
    Enum.find(storage_volumes(config), &(&1.id == volume_id))
  end

  def default_storage?(%__MODULE__{} = config) do
    storage(config) == default_storage(config.dvr_root)
  end

  def default_storage(dvr_root) when is_binary(dvr_root) do
    %Storage{
      mode: "single_volume",
      require_mountpoints: false,
      volumes: [
        %Volume{
          id: "default",
          root: dvr_root,
          enabled: true,
          writable: true,
          weight: 1,
          role: "primary"
        }
      ],
      write_policy: %WritePolicy{type: "single", scope: "camera", volume_id: "default"}
    }
  end
end
