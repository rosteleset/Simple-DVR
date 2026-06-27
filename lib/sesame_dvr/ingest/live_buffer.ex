defmodule SesameDvr.Ingest.LiveBuffer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.RawFileIO

  require Logger

  @memory_volume_id "live-buffer-memory"
  @disk_volume_prefix "live-buffer-disk:"
  @disk_root_dir "live-buffer"
  @default_mode "disk"
  @default_tmpfs_root "/run/sesame-dvr/live-buffer"
  @default_segment_duration_ms 0
  @default_segment_count 0

  def memory_volume_id, do: @memory_volume_id
  def disk_root_dir, do: @disk_root_dir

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

  def disk_target?(%Config{}, %Camera{} = camera, output_mode)
      when is_binary(output_mode) do
    mode() == "disk" and live_only_camera?(camera) and output_mode == "archive_fmp4_live_buffer" and
      not Camera.static_image?(camera)
  end

  def disk_target?(_config, _camera, _output_mode), do: false

  def disk_volume_id(%Volume{id: id}) when is_binary(id), do: disk_volume_id(id)

  def disk_volume_id(id) when is_binary(id), do: @disk_volume_prefix <> id

  def disk_volume?(id) when is_binary(id), do: String.starts_with?(id, @disk_volume_prefix)
  def disk_volume?(_id), do: false

  def base_disk_volume_id(id) when is_binary(id) do
    if disk_volume?(id), do: String.replace_prefix(id, @disk_volume_prefix, ""), else: id
  end

  def base_disk_volume_id(id), do: id

  def disk_root(%Volume{root: root}) when is_binary(root) do
    Path.join(root, @disk_root_dir)
  end

  def disk_volume(%Volume{} = volume) do
    %Volume{
      volume
      | id: disk_volume_id(volume),
        root: disk_root(volume),
        role: "live_buffer"
    }
  end

  def volume(%Config{} = config, @memory_volume_id) do
    if memory_mode?(), do: memory_volume(config), else: nil
  end

  def volume(%Config{} = config, volume_id) when is_binary(volume_id) do
    with true <- disk_volume?(volume_id),
         base_id <- base_disk_volume_id(volume_id),
         %Volume{} = base_volume <- Config.storage_volume(config, base_id) do
      disk_volume(base_volume)
    else
      _other -> nil
    end
  end

  def volume(_config, _volume_id), do: nil

  def memory_target?(%Config{}, %Camera{} = camera, output_mode)
      when is_binary(output_mode) do
    memory_mode?() and live_only_camera?(camera) and output_mode == "archive_fmp4_live_buffer" and
      not Camera.static_image?(camera)
  end

  def memory_target?(_config, _camera, _output_mode), do: false

  def cleanup_disk_dirs(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(&cleanup_disk_dir/1)
    |> Enum.find(:ok, fn
      :ok -> false
      :missing -> false
      {:error, _reason} -> true
    end)
    |> case do
      :missing -> :ok
      other -> other
    end
  end

  defp cleanup_disk_dir(%Volume{} = volume) do
    path = disk_root(volume)
    started_ms = monotonic_ms()

    Logger.info(
      "live-buffer disk cleanup volume starting volume_id=#{log_value(volume.id)} path=#{path}"
    )

    result = RawFileIO.rm_rf(path, io_lane: :live_buffer_delete_dir, io_volume: volume)
    elapsed_ms = elapsed_ms(started_ms)

    case result do
      :ok ->
        Logger.info(
          "live-buffer disk cleanup volume completed volume_id=#{log_value(volume.id)} path=#{path} result=deleted elapsed_ms=#{elapsed_ms}"
        )

      :missing ->
        Logger.info(
          "live-buffer disk cleanup volume completed volume_id=#{log_value(volume.id)} path=#{path} result=missing elapsed_ms=#{elapsed_ms}"
        )

      {:error, reason} ->
        Logger.warning(
          "live-buffer disk cleanup volume failed volume_id=#{log_value(volume.id)} path=#{path} elapsed_ms=#{elapsed_ms} reason=#{inspect(reason)}"
        )

      other ->
        Logger.warning(
          "live-buffer disk cleanup volume unexpected_result volume_id=#{log_value(volume.id)} path=#{path} elapsed_ms=#{elapsed_ms} result=#{inspect(other)}"
        )
    end

    result
  end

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

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
  defp log_value(value) when is_binary(value), do: value
  defp log_value(value), do: inspect(value)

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
