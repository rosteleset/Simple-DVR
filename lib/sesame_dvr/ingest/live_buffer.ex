defmodule SesameDvr.Ingest.LiveBuffer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.RuntimeEnv

  @memory_volume_id "live-buffer-memory"
  @default_mode "disk"
  @default_tmpfs_root "/run/sesame-dvr/live-buffer"
  @default_segment_duration_ms 0
  @default_segment_count 0

  def memory_volume_id, do: @memory_volume_id

  def mode do
    :live_buffer_mode
    |> RuntimeEnv.app_or_system_env(@default_mode)
    |> normalize_mode()
  end

  def memory_mode?, do: mode() == "memory"

  def tmpfs_root do
    :live_buffer_tmpfs_root
    |> RuntimeEnv.app_or_system_env(@default_tmpfs_root)
    |> normalize_path(@default_tmpfs_root)
  end

  def memory_volume(%Config{}) do
    %Volume{
      id: @memory_volume_id,
      root: tmpfs_root(),
      enabled: true,
      writable: true,
      weight: 1,
      role: "live_buffer"
    }
  end

  def volume(%Config{} = config, @memory_volume_id) do
    if memory_mode?(), do: memory_volume(config), else: nil
  end

  def volume(_config, _volume_id), do: nil

  def memory_target?(%Config{}, %Camera{} = camera, output_mode)
      when is_binary(output_mode) do
    memory_mode?() and live_only_camera?(camera) and output_mode == "archive_fmp4_live_buffer" and
      not Camera.static_image?(camera)
  end

  def memory_target?(_config, _camera, _output_mode), do: false

  def segment_duration(%Config{} = config, %Camera{} = camera) do
    if live_only_media_camera?(camera) do
      case segment_duration_ms() do
        ms when is_integer(ms) and ms > 0 -> ms / 1_000
        _other -> config.segment_duration
      end
    else
      config.segment_duration
    end
  end

  def segment_count(%Config{} = config, %Camera{} = camera) do
    if live_only_media_camera?(camera) do
      case segment_count() do
        count when is_integer(count) and count > 0 -> count
        _other -> config.live_window
      end
    else
      config.live_window
    end
  end

  def segment_duration_ms do
    RuntimeEnv.app_env_int(:live_buffer_segment_duration_ms, @default_segment_duration_ms, 0)
  end

  def segment_count do
    RuntimeEnv.app_env_int(:live_buffer_segment_count, @default_segment_count, 0)
  end

  defp live_only_media_camera?(%Camera{} = camera) do
    live_only_camera?(camera) and not Camera.static_image?(camera)
  end

  defp live_only_camera?(%Camera{archive_enabled: false}), do: true
  defp live_only_camera?(_camera), do: false

  defp normalize_mode(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "memory" -> "memory"
      "mem" -> "memory"
      "tmpfs" -> "memory"
      "ram" -> "memory"
      "disk" -> "disk"
      "fs" -> "disk"
      _other -> @default_mode
    end
  end

  defp normalize_mode(_value), do: @default_mode

  defp normalize_path(value, default) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> default
      path -> Path.expand(path)
    end
  end

  defp normalize_path(_value, default), do: default
end
