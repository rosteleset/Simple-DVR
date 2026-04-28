defmodule SimpleMediaServer.DVR.EmsLiteMirror do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.StorageLayout

  def mirror_segment(%Config{} = config, %Camera{} = camera, full_path)
      when is_binary(full_path) do
    if Config.ems_lite_mirror_enabled?(config, camera) do
      do_mirror_segment(config, camera, full_path)
    else
      :disabled
    end
  end

  def mirror_segment(_config, _camera, _full_path), do: :ignore

  defp do_mirror_segment(%Config{} = config, %Camera{} = camera, full_path) do
    archive_camera_path = Config.segment_camera_path(config, camera.name)

    with {:ok, %{unix: unix}, init_root} <- legacy_input_entry(config, camera, full_path),
         init_path = InitMap.init_path_for_segment(init_root, camera.name, unix),
         true <- File.regular?(init_path),
         {:ok, relative} <- StorageLayout.ems_lite_relative_for_unix(unix),
         output_path = Path.join(archive_camera_path, relative),
         :ok <- write_self_initializing_segment(init_path, full_path, output_path) do
      {:ok, output_path}
    else
      false ->
        {:error, :init_not_found}

      :ignore ->
        :ignore

      {:error, _reason} = error ->
        error
    end
  end

  defp legacy_input_entry(%Config{} = config, %Camera{} = camera, full_path) do
    config
    |> input_roots(camera)
    |> Enum.reduce_while(:ignore, fn {input_root, input_camera_path}, _acc ->
      case StorageLayout.segment_entry_from_path(input_camera_path, full_path) do
        {:ok, %{layout: :legacy_m4s} = entry} -> {:halt, {:ok, entry, input_root}}
        {:ok, %{layout: _other_layout}} -> {:halt, :ignore}
        :ignore -> {:cont, :ignore}
      end
    end)
  end

  defp input_roots(%Config{} = config, %Camera{} = camera) do
    [
      {Config.segments_root(config), Config.segment_camera_path(config, camera.name)},
      {Config.ffmpeg_ingest_root(config), Config.ffmpeg_ingest_camera_path(config, camera.name)}
    ]
  end

  defp write_self_initializing_segment(init_path, media_path, output_path) do
    cond do
      File.regular?(output_path) ->
        :ok

      true ->
        tmp_path =
          Path.join(
            Path.dirname(output_path),
            ".#{Path.basename(output_path)}.#{System.unique_integer([:positive])}.tmp"
          )

        with :ok <- File.mkdir_p(Path.dirname(output_path)),
             {:ok, init} <- File.read(init_path),
             {:ok, media} <- File.read(media_path),
             :ok <- File.write(tmp_path, [init, media]),
             :ok <- File.rename(tmp_path, output_path) do
          :ok
        else
          {:error, _reason} = error ->
            _ = File.rm(tmp_path)
            error
        end
    end
  end
end
