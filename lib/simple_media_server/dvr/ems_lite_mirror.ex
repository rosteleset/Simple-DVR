defmodule SimpleMediaServer.DVR.EmsLiteMirror do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.MP4SegmentInfo
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.Ingest.FileContract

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
    archive_camera_path = FileContract.archive_camera_path(config, camera)

    with {:ok, %{entry: %{unix: unix}, root: init_root}} <-
           FileContract.legacy_input_segment(config, camera, full_path),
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

  defp write_self_initializing_segment(init_path, media_path, output_path) do
    cond do
      valid_self_initializing_segment?(output_path) ->
        :ok

      true ->
        if File.regular?(output_path), do: File.rm(output_path)

        tmp_path =
          Path.join(
            Path.dirname(output_path),
            ".#{Path.basename(output_path)}.#{System.unique_integer([:positive])}.tmp"
          )

        with :ok <- File.mkdir_p(Path.dirname(output_path)),
             {:ok, init} <- File.read(init_path),
             {:ok, media} <- File.read(media_path),
             :ok <- File.write(tmp_path, [init, media]),
             {:ok, _info} <- MP4SegmentInfo.for_file(tmp_path),
             :ok <- File.rename(tmp_path, output_path) do
          :ok
        else
          {:error, _reason} = error ->
            _ = File.rm(tmp_path)
            error
        end
    end
  end

  defp valid_self_initializing_segment?(path) do
    File.regular?(path) and match?({:ok, _info}, MP4SegmentInfo.for_file(path))
  end
end
