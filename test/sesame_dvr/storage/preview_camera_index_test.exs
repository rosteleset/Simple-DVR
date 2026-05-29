defmodule SesameDvr.Storage.PreviewCameraIndexTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.VolumeIndex

  test "volume catalog rebuild writes preview camera and hour indexes" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    write_segment(volume.root, camera, hour_key, unix_ms)
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert {:ok, _index} = VolumeIndex.rebuild(volume)
    assert PreviewCameraIndex.paths(volume, camera) != []
    assert PreviewHourIndex.paths(Path.dirname(preview_path)) != []

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "preview lookup does not rebuild whole-camera index on read-path miss" do
    root = tmp_dir()
    volume = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    camera = "cam1"
    hour_key = "2026/05/09/12"
    unix_ms = 1_778_342_400_000
    preview_path = write_adjacent_preview(volume.root, camera, hour_key, unix_ms, "jpg")

    config = %Config{
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:error, :preview_not_found}

    assert PreviewCameraIndex.paths(volume, camera) == []
    assert PreviewHourIndex.paths(Path.dirname(preview_path)) == []

    assert {:ok, _index} = PreviewCameraIndex.rebuild(volume, camera)

    assert PreviewCameraIndex.nearest_preview_path(config, camera, div(unix_ms, 1_000), :jpg) ==
             {:ok, preview_path}

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp write_adjacent_preview(root, camera, hour_key, unix_ms, extension) do
    preview_dir =
      Path.join([root, "segments", camera | String.split(hour_key, "/") ++ [".previews"]])

    File.mkdir_p!(preview_dir)
    path = Path.join(preview_dir, "#{unix_ms}_preview.#{extension}")
    File.write!(path, "preview")
    path
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_camera_index_#{System.unique_integer([:positive])}")
  end
end
