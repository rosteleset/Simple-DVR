defmodule SesameDvr.Storage.ArchiveStorage do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeStatus

  @ingest_archive_benchmark_dir "ingest-archive-benchmark"

  def volumes(%Config{} = config), do: Config.storage_volumes(config)

  def ensure_base_dirs(%Config{} = config, opts \\ []) do
    roots = writable_roots_from_opts(config, opts)

    with :ok <- mkdir_p(config.dvr_root) do
      Enum.reduce_while(roots, :ok, fn root, :ok ->
        case mkdir_p(root) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  def ensure_camera_dirs(%Config{} = config, camera_name, opts \\ [])
      when is_binary(camera_name) do
    roots = writable_roots_from_opts(config, opts)

    with :ok <- ensure_base_dirs(config, Keyword.put(opts, :writable_roots, roots)) do
      roots
      |> Enum.map(&Path.join(&1, camera_name))
      |> Enum.reduce_while(:ok, fn path, :ok ->
        case mkdir_p(path) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  def volume(%Config{} = config, volume_id) when is_binary(volume_id) do
    Config.storage_volume(config, volume_id) || LiveBuffer.volume(config, volume_id)
  end

  def volume!(%Config{} = config, volume_id) when is_binary(volume_id) do
    case volume(config, volume_id) do
      %Volume{} = volume -> volume
      nil -> raise ArgumentError, "unknown storage volume: #{volume_id}"
    end
  end

  def writable_roots(%Config{} = config, opts \\ []) do
    status_opts =
      opts
      |> Keyword.delete(:writable_roots)
      |> Keyword.put(:include_catalog_counts, false)
      |> Keyword.put(:active_writes, false)

    status = VolumeStatus.snapshot(config, status_opts)
    online_ids = status.volumes |> Enum.filter(& &1.online) |> MapSet.new(& &1.id)

    config
    |> Config.storage_volumes()
    |> Enum.filter(&MapSet.member?(online_ids, &1.id))
    |> Enum.map(&segments_root/1)
  end

  defp writable_roots_from_opts(%Config{} = config, opts) do
    case Keyword.get(opts, :writable_roots) do
      roots when is_list(roots) -> roots
      _other -> writable_roots_for_config(config, opts)
    end
  end

  defp writable_roots_for_config(%Config{} = config, opts) do
    if Config.storage(config).mode == "single_volume" do
      [segments_root(default_write_volume(config))]
    else
      writable_roots(config, opts)
    end
  end

  defp mkdir_p(path) when is_binary(path) do
    case RawFileIO.mkdir_p(path) do
      :ok -> :ok
      {:error, reason} -> {:error, {:mkdir_failed, path, reason}}
    end
  end

  def default_write_volume(%Config{} = config) do
    storage_volumes = volumes(config)

    case Config.storage(config).write_policy do
      %{volume_id: volume_id} when is_binary(volume_id) ->
        volume(config, volume_id) || List.first(storage_volumes)

      _other ->
        List.first(storage_volumes)
    end
  end

  def segments_root(%Volume{root: root}) when is_binary(root), do: Path.join(root, "segments")

  def segments_root(%Config{} = config) do
    config
    |> default_write_volume()
    |> segments_root()
  end

  def timelapse_root(%Volume{root: root}) when is_binary(root), do: Path.join(root, "timelapse")

  def ingest_archive_benchmark_root(%Volume{root: root}) when is_binary(root) do
    Path.join(root, @ingest_archive_benchmark_dir)
  end

  def ingest_archive_benchmark_tmp_path(
        %Volume{} = volume,
        camera_name,
        hour_key,
        filename
      )
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(filename) do
    Path.join([
      ingest_archive_benchmark_root(volume),
      camera_name | String.split(hour_key, "/", trim: true)
    ])
    |> Path.join(filename)
  end

  def cleanup_ingest_archive_benchmark_dirs(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(&cleanup_ingest_archive_benchmark_dir/1)
    |> Enum.find(:ok, fn
      :ok -> false
      {:error, _reason} -> true
    end)
  end

  defp cleanup_ingest_archive_benchmark_dir(%Volume{} = volume) do
    path = ingest_archive_benchmark_root(volume)

    case File.rm_rf(path) do
      {:ok, _removed} -> :ok
      {:error, reason, failed_path} -> {:error, {reason, failed_path}}
    end
  end

  def camera_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    Path.join(segments_root(volume), camera_name)
  end

  def camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    config
    |> default_write_volume()
    |> camera_path(camera_name)
  end

  def timelapse_camera_path(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    Path.join(timelapse_root(volume), camera_name)
  end

  def timelapse_hour_path(%Volume{} = volume, camera_name, hour_key)
      when is_binary(camera_name) and is_binary(hour_key) do
    Path.join([
      timelapse_camera_path(volume, camera_name) | String.split(hour_key, "/", trim: true)
    ])
  end

  def hour_path(%Volume{} = volume, camera_name, hour_key)
      when is_binary(camera_name) and is_binary(hour_key) do
    Path.join([camera_path(volume, camera_name) | String.split(hour_key, "/", trim: true)])
  end

  def preview_dir_for_hour(hour_path) when is_binary(hour_path) do
    Path.join(hour_path, ".previews")
  end

  def preview_path_for_entry(%Config{} = config, camera_name, entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    cond do
      source_shard_preview_entry?(entry) ->
        case volume(config, entry.volume_id) do
          %Volume{} = volume -> preview_path_for_entry(volume, camera_name, entry, format)
          nil -> nil
        end

      StorageLayout.self_initializing?(entry) ->
        config
        |> default_write_volume()
        |> preview_path_for_entry(camera_name, entry, format)

      true ->
        nil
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

  def timelapse_path(%Volume{} = volume, camera_name, relative)
      when is_binary(camera_name) and is_binary(relative) do
    safe_join(timelapse_camera_path(volume, camera_name), relative)
  end

  def volume_media_url(%Volume{id: volume_id}, camera_name, relative)
      when is_binary(camera_name) and is_binary(relative) do
    "/dvr/v/#{URI.encode_www_form(volume_id)}/#{URI.encode_www_form(camera_name)}/#{relative}"
  end

  def volume_timelapse_url(%Volume{id: volume_id}, camera_name, relative)
      when is_binary(camera_name) and is_binary(relative) do
    "/dvr/t/#{URI.encode_www_form(volume_id)}/#{URI.encode_www_form(camera_name)}/#{relative}"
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

  defp source_shard_preview_entry?(%{volume_id: volume_id, hour_key: hour_key} = entry)
       when is_binary(volume_id) and is_binary(hour_key) do
    StorageLayout.self_initializing?(entry)
  end

  defp source_shard_preview_entry?(_entry), do: false
end
