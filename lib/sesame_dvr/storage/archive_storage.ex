defmodule SesameDvr.Storage.ArchiveStorage do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.VolumeStatus

  @legacy_init_filename "init.mp4"
  @legacy_init_map_filename "init_map.json"
  @preview_minute_key_regex ~r/^\d{8}_\d{4}$/

  def legacy_init_filename, do: @legacy_init_filename

  def legacy_init_map_filename, do: @legacy_init_map_filename

  def volumes(%Config{} = config), do: Config.storage_volumes(config)

  def ensure_base_dirs(%Config{} = config, opts \\ []) do
    with :ok <- File.mkdir_p(config.dvr_root),
         :ok <- File.mkdir_p(Config.previews_root(config)) do
      config
      |> writable_roots(opts)
      |> Enum.reduce_while(:ok, fn root, :ok ->
        case File.mkdir_p(root) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  def ensure_camera_dirs(%Config{} = config, camera_name, opts \\ [])
      when is_binary(camera_name) do
    with :ok <- ensure_base_dirs(config, opts),
         :ok <- File.mkdir_p(Config.preview_camera_path(config, camera_name)) do
      config
      |> writable_roots(opts)
      |> Enum.map(&Path.join(&1, camera_name))
      |> Enum.reduce_while(:ok, fn path, :ok ->
        case File.mkdir_p(path) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  def volume(%Config{} = config, volume_id) when is_binary(volume_id) do
    Config.storage_volume(config, volume_id)
  end

  def volume!(%Config{} = config, volume_id) when is_binary(volume_id) do
    case volume(config, volume_id) do
      %Volume{} = volume -> volume
      nil -> raise ArgumentError, "unknown storage volume: #{volume_id}"
    end
  end

  defp writable_roots(%Config{storage: nil} = config, _opts) do
    [Config.segments_root(config)]
  end

  defp writable_roots(%Config{} = config, opts) do
    status = VolumeStatus.snapshot(config, opts)
    online_ids = status.volumes |> Enum.filter(& &1.online) |> MapSet.new(& &1.id)

    config
    |> Config.storage_volumes()
    |> Enum.filter(&MapSet.member?(online_ids, &1.id))
    |> Enum.map(&segments_root/1)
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

  def legacy_init_path(storage, camera_name, init_file \\ @legacy_init_filename)

  def legacy_init_path(%Config{} = config, camera_name, init_file)
      when is_binary(camera_name) and is_binary(init_file) do
    legacy_init_path_from_camera_path(camera_path(config, camera_name), init_file)
  end

  def legacy_init_path(%Volume{} = volume, camera_name, init_file)
      when is_binary(camera_name) and is_binary(init_file) do
    legacy_init_path_from_camera_path(camera_path(volume, camera_name), init_file)
  end

  def legacy_init_map_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    Path.join(camera_path(config, camera_name), @legacy_init_map_filename)
  end

  def legacy_init_map_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    Path.join(camera_path(volume, camera_name), @legacy_init_map_filename)
  end

  def legacy_init_uri(camera_name, init_file \\ @legacy_init_filename)
      when is_binary(camera_name) and is_binary(init_file) do
    if safe_legacy_init_filename?(init_file) do
      "/dvr/#{camera_name}/#{init_file}"
    end
  end

  def safe_legacy_init_filename?(value) when is_binary(value) do
    value != "" and Path.basename(value) == value and not String.contains?(value, "/")
  end

  def safe_legacy_init_filename?(_value), do: false

  def preview_path_for_entry(%Config{} = config, camera_name, entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    cond do
      source_shard_preview_entry?(entry) ->
        case volume(config, entry.volume_id) do
          %Volume{} = volume -> preview_path_for_entry(volume, camera_name, entry, format)
          nil -> legacy_preview_path_for_entry(config, camera_name, entry, format)
        end

      true ->
        legacy_preview_path_for_entry(config, camera_name, entry, format)
    end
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

  defp legacy_init_path_from_camera_path(camera_path, init_file) do
    if safe_legacy_init_filename?(init_file) do
      safe_join(camera_path, init_file)
    end
  end

  defp source_shard_preview_entry?(%{volume_id: volume_id, hour_key: hour_key} = entry)
       when is_binary(volume_id) and is_binary(hour_key) do
    StorageLayout.self_initializing?(entry)
  end

  defp source_shard_preview_entry?(_entry), do: false

  defp legacy_preview_path_for_entry(%Config{} = config, camera_name, entry, format) do
    with key when is_binary(key) <- legacy_preview_key(entry) do
      Path.join(Config.preview_camera_path(config, camera_name), "#{key}_preview.#{format}")
    end
  end

  defp legacy_preview_key(%{relative: relative, unix: unix})
       when is_binary(relative) and is_integer(unix) do
    if StorageLayout.self_initializing?(relative) do
      legacy_preview_key_from_unix(unix)
    else
      legacy_preview_key_from_relative(relative)
    end
  end

  defp legacy_preview_key(_entry), do: nil

  defp legacy_preview_key_from_unix(unix) do
    with {:ok, datetime} <- DateTime.from_unix(unix),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(
             datetime.year,
             datetime.month,
             datetime.day,
             datetime.hour,
             datetime.minute,
             datetime.second
           ) do
      Path.join([preview_parts.day_dir, preview_parts.hour_dir, preview_parts.minute_key])
    else
      _other -> nil
    end
  end

  defp legacy_preview_key_from_relative(relative) do
    minute_key =
      relative
      |> Path.basename(".m4s")
      |> String.slice(0, 13)

    if String.match?(minute_key, @preview_minute_key_regex) do
      Path.join(Path.dirname(relative), minute_key)
    end
  end
end
