defmodule SimpleMediaServer.Ingest.Membrane.EmsLiteStorageTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.Membrane.EmsLiteStorage

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_membrane_ems_lite_storage_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf!(root) end)

    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}
    config = %Config{dvr_root: root, segment_duration: 4, cameras: [camera]}

    {:ok, root: root, config: config, camera: camera}
  end

  test "writes video segments directly and sends only segment metadata", %{
    root: root,
    config: config,
    camera: camera
  } do
    storage =
      EmsLiteStorage.init(%EmsLiteStorage{
        destination: self(),
        config: config,
        camera: camera
      })

    {:ok, storage} =
      EmsLiteStorage.store(
        "video-track",
        "video_header_video_track_part_0.mp4",
        ["init"],
        %{},
        %{type: :header, mode: :binary},
        storage
      )

    {:ok, _storage} =
      EmsLiteStorage.store(
        "video-track",
        "video_segment_0_video_track.m4s",
        ["media"],
        %{duration: 4, sequence_number: 0, independent?: true, payload: "ignored"},
        %{type: :segment, mode: :binary},
        storage
      )

    assert_receive {EmsLiteStorage, :segment_created, %{path: path} = message}
    refute Map.has_key?(message, :contents)
    assert message.metadata == %{duration: 4, sequence_number: 0, independent?: true}
    assert path =~ Path.join([root, "segments", camera.name])
    assert Path.extname(path) == ".fmp4"
    assert File.read!(path) == "initmedia"
  end

  test "ignores audio segments without writing archive files", %{
    root: root,
    config: config,
    camera: camera
  } do
    storage =
      EmsLiteStorage.init(%EmsLiteStorage{
        destination: self(),
        config: config,
        camera: camera
      })

    {:ok, storage} =
      EmsLiteStorage.store(
        "audio-track",
        "audio_header_audio_track_part_0.mp4",
        "init",
        %{},
        %{type: :header, mode: :binary},
        storage
      )

    {:ok, _storage} =
      EmsLiteStorage.store(
        "audio-track",
        "audio_segment_0_audio_track.m4s",
        "media",
        %{duration: 4},
        %{type: :segment, mode: :binary},
        storage
      )

    refute_receive {EmsLiteStorage, :segment_created, _message}, 20
    refute File.exists?(Path.join([root, "segments", camera.name]))
  end
end
