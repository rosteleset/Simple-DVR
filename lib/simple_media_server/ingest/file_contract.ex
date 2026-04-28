defmodule SimpleMediaServer.Ingest.FileContract do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.StorageLayout

  @transient_dir "_ingest"

  def transient_dir_name, do: @transient_dir

  def archive_root(%Config{} = config) do
    Config.segments_root(config)
  end

  def archive_camera_path(%Config{} = config, %Camera{name: camera_name}) do
    archive_camera_path(config, camera_name)
  end

  def archive_camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    Config.segment_camera_path(config, camera_name)
  end

  def transient_root(%Config{} = config) do
    Path.join(archive_root(config), @transient_dir)
  end

  def transient_camera_path(%Config{} = config, %Camera{name: camera_name}) do
    transient_camera_path(config, camera_name)
  end

  def transient_camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    Path.join(transient_root(config), camera_name)
  end

  def producer_root(%Config{} = config, %Camera{} = camera) do
    if Config.ems_lite_mirror_enabled?(config, camera) do
      transient_root(config)
    else
      archive_root(config)
    end
  end

  def producer_camera_path(%Config{} = config, %Camera{} = camera) do
    if Config.ems_lite_mirror_enabled?(config, camera) do
      transient_camera_path(config, camera)
    else
      archive_camera_path(config, camera)
    end
  end

  def archive_segment_path(%Config{} = config, %Camera{} = camera, unix_ms)
      when is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, relative} <- StorageLayout.ems_lite_relative_for_unix_ms(unix_ms) do
      {:ok, Path.join(archive_camera_path(config, camera), relative)}
    end
  end

  def legacy_input_roots(%Config{} = config, %Camera{} = camera) do
    [
      {:archive, archive_root(config), archive_camera_path(config, camera)},
      {:transient, transient_root(config), transient_camera_path(config, camera)}
    ]
  end

  def legacy_input_camera_paths(%Config{} = config, %Camera{} = camera) do
    config
    |> legacy_input_roots(camera)
    |> Enum.map(fn {_kind, _root, camera_path} -> camera_path end)
  end

  def legacy_input_segment(%Config{} = config, %Camera{} = camera, full_path)
      when is_binary(full_path) do
    config
    |> legacy_input_roots(camera)
    |> Enum.reduce_while(:ignore, fn {kind, root, camera_path}, _acc ->
      case StorageLayout.segment_entry_from_path(camera_path, full_path) do
        {:ok, %{layout: :legacy_m4s} = entry} ->
          {:halt, {:ok, %{entry: entry, kind: kind, root: root, camera_path: camera_path}}}

        {:ok, %{layout: _other_layout}} ->
          {:halt, :ignore}

        :ignore ->
          {:cont, :ignore}
      end
    end)
  end

  def legacy_input_segment(_config, _camera, _full_path), do: :ignore
end
