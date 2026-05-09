defmodule SesameDvr.Storage.ArchiveStorage do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume

  def volumes(%Config{} = config), do: Config.storage_volumes(config)

  def volume(%Config{} = config, volume_id) when is_binary(volume_id) do
    Config.storage_volume(config, volume_id)
  end

  def volume!(%Config{} = config, volume_id) when is_binary(volume_id) do
    case volume(config, volume_id) do
      %Volume{} = volume -> volume
      nil -> raise ArgumentError, "unknown storage volume: #{volume_id}"
    end
  end

  def default_write_volume(%Config{} = config) do
    config
    |> Config.storage()
    |> Map.fetch!(:write_policy)
    |> case do
      %{volume_id: volume_id} when is_binary(volume_id) -> volume(config, volume_id)
      _other -> config |> volumes() |> List.first()
    end
  end

  def segments_root(%Volume{root: root}) when is_binary(root), do: Path.join(root, "segments")

  def segments_root(%Config{} = config) do
    case default_write_volume(config) do
      %Volume{} = volume -> segments_root(volume)
      nil -> Config.segments_root(config)
    end
  end

  def camera_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    Path.join(segments_root(volume), camera_name)
  end

  def camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    case default_write_volume(config) do
      %Volume{} = volume -> camera_path(volume, camera_name)
      nil -> Config.segment_camera_path(config, camera_name)
    end
  end

  def hour_path(%Volume{} = volume, camera_name, hour_key)
      when is_binary(camera_name) and is_binary(hour_key) do
    Path.join([camera_path(volume, camera_name) | String.split(hour_key, "/", trim: true)])
  end

  def preview_dir_for_hour(hour_path) when is_binary(hour_path) do
    Path.join(hour_path, ".previews")
  end

  def preview_path_for_entry(
        %Volume{} = volume,
        camera_name,
        %{hour_key: hour_key} = entry,
        format
      )
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    with filename when is_binary(filename) <- preview_filename(entry, format) do
      volume
      |> hour_path(camera_name, hour_key)
      |> preview_dir_for_hour()
      |> Path.join(filename)
    end
  end

  def preview_path_for_entry(_volume, _camera_name, _entry, _format), do: nil

  def segment_path(%Volume{} = volume, camera_name, relative)
      when is_binary(camera_name) and is_binary(relative) do
    safe_join(camera_path(volume, camera_name), relative)
  end

  def volume_media_url(%Volume{id: volume_id}, camera_name, relative)
      when is_binary(camera_name) and is_binary(relative) do
    "/dvr/v/#{URI.encode_www_form(volume_id)}/#{URI.encode_www_form(camera_name)}/#{relative}"
  end

  def safe_join(root, relative) when is_binary(root) and is_binary(relative) do
    expanded_root = Path.expand(root)
    expanded_path = Path.expand(Path.join(expanded_root, relative))

    if expanded_path == expanded_root or String.starts_with?(expanded_path, expanded_root <> "/") do
      expanded_path
    else
      nil
    end
  end

  defp preview_filename(%{unix_ms: unix_ms}, format) when is_integer(unix_ms) do
    "#{unix_ms}_preview.#{format}"
  end

  defp preview_filename(%{unix: unix}, format) when is_integer(unix) do
    "#{unix * 1_000}_preview.#{format}"
  end

  defp preview_filename(_entry, _format), do: nil
end
