defmodule SimpleMediaServer.Ingest.FileContract do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.StorageLayout

  def archive_root(%Config{} = config) do
    Config.segments_root(config)
  end

  def archive_camera_path(%Config{} = config, %Camera{name: camera_name}) do
    archive_camera_path(config, camera_name)
  end

  def archive_camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    Config.segment_camera_path(config, camera_name)
  end

  def producer_root(%Config{} = config, %Camera{}) do
    archive_root(config)
  end

  def producer_camera_path(%Config{} = config, %Camera{} = camera) do
    archive_camera_path(config, camera)
  end

  def archive_segment_path(%Config{} = config, %Camera{} = camera, unix_ms)
      when is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(unix_ms) do
      {:ok, Path.join(archive_camera_path(config, camera), relative)}
    end
  end
end
