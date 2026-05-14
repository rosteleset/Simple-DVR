defmodule SesameDvr.Config do
  @moduledoc false

  alias __MODULE__.Camera
  alias __MODULE__.OnvifDevice
  alias __MODULE__.Storage
  alias __MODULE__.Storage.Volume
  alias __MODULE__.Storage.WritePolicy

  @supported_interface_languages ~w(ru en de fr es it pt bg pl zh ja ko ar hy)
  @preview_jpeg_scales ~w(240p 320p 480p 720p 1080p original)

  defstruct dvr_root: "/var/dvr",
            ffmpeg_restart_delay_ms: 5_000,
            camera_stop_timeout_ms: 3_000,
            interface_language: "ru",
            admin_ui_password_hash: nil,
            management_token_hash: nil,
            preview_enabled: true,
            preview_duration: 0.2,
            preview_jpeg_enabled: false,
            preview_jpeg_scale: "320p",
            preview_check_interval: 15_000,
            preview_max_concurrency: 1,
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
            storage: nil,
            cameras: [],
            onvif_devices: []

  def supported_interface_languages, do: @supported_interface_languages
  def preview_jpeg_scales, do: @preview_jpeg_scales

  defmodule Camera do
    @moduledoc false

    defstruct name: nil,
              source: nil,
              enabled: true,
              retention_days: nil,
              disable_audio: false,
              ffmpeg_input_args: [],
              ffmpeg_args: [],
              ingest_producer: nil,
              auth_mode: "none",
              auth_token: nil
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
