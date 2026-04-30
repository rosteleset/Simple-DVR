defmodule SimpleMediaServer.DVR.EmsLiteMirrorTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.EmsLiteMirror
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Ingest.FileContract

  test "mirrors a legacy m4s segment into EMS-lite self-initializing fmp4 layout" do
    root = tmp_root()

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ems_lite_mirror_enabled: true
    }

    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)
    legacy_path = Path.join([camera_path, "2024-02-28", "10", "20240228_101530.m4s"])

    File.mkdir_p!(Path.dirname(legacy_path))
    init = init_fragment()
    media = media_fragment()
    File.write!(Path.join(camera_path, "init.mp4"), init)
    File.write!(legacy_path, media)

    assert {:ok, mirrored_path} = EmsLiteMirror.mirror_segment(config, camera, legacy_path)
    assert File.read!(mirrored_path) == IO.iodata_to_binary([init, media])

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(legacy_path))
    assert {:ok, expected_relative} = StorageLayout.ems_lite_relative_for_unix(unix)
    assert mirrored_path == Path.join(camera_path, expected_relative)

    File.rm_rf!(root)
  end

  test "mirrors ffmpeg ingest staging segments into archive fmp4 layout" do
    root = tmp_root()

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ems_lite_mirror_enabled: true
    }

    config = %Config{dvr_root: root, cameras: [camera]}
    ingest_path = FileContract.transient_camera_path(config, camera)
    legacy_path = Path.join([ingest_path, "2024-02-28", "10", "20240228_101530.m4s"])

    File.mkdir_p!(Path.dirname(legacy_path))
    init = init_fragment()
    media = media_fragment()
    File.write!(Path.join(ingest_path, "init.mp4"), init)
    File.write!(legacy_path, media)

    assert {:ok, mirrored_path} = EmsLiteMirror.mirror_segment(config, camera, legacy_path)
    assert File.read!(mirrored_path) == IO.iodata_to_binary([init, media])

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(legacy_path))
    assert {:ok, expected_relative} = StorageLayout.ems_lite_relative_for_unix(unix)

    assert mirrored_path ==
             Path.join(Config.segment_camera_path(config, camera.name), expected_relative)

    File.rm_rf!(root)
  end

  test "does nothing when mirror is disabled" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}

    assert EmsLiteMirror.mirror_segment(config, camera, "/tmp/missing.m4s") == :disabled

    File.rm_rf!(root)
  end

  test "ignores EMS-lite input segments" do
    root = tmp_root()

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ems_lite_mirror_enabled: true
    }

    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)
    fmp4_path = Path.join([camera_path, "2024", "06", "15", "14", "#{unix_ms}.fmp4"])

    File.mkdir_p!(Path.dirname(fmp4_path))
    File.write!(fmp4_path, "fmp4")

    assert EmsLiteMirror.mirror_segment(config, camera, fmp4_path) == :ignore

    File.rm_rf!(root)
  end

  test "rejects init-only media fragments" do
    root = tmp_root()

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ems_lite_mirror_enabled: true
    }

    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)
    legacy_path = Path.join([camera_path, "2024-02-28", "10", "20240228_101530.m4s"])

    File.mkdir_p!(Path.dirname(legacy_path))
    File.write!(Path.join(camera_path, "init.mp4"), init_fragment())
    File.write!(legacy_path, box("styp", "msdh"))

    assert {:error, :missing_media_payload} =
             EmsLiteMirror.mirror_segment(config, camera, legacy_path)

    refute File.exists?(mirrored_path(camera_path, legacy_path))

    File.rm_rf!(root)
  end

  defp tmp_root do
    Path.join(System.tmp_dir!(), "sms_ems_lite_mirror_#{System.unique_integer([:positive])}")
  end

  defp mirrored_path(camera_path, legacy_path) do
    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(legacy_path))
    {:ok, relative} = StorageLayout.ems_lite_relative_for_unix(unix)
    Path.join(camera_path, relative)
  end

  defp init_fragment do
    [box("ftyp", "isom"), box("moov", "metadata")]
  end

  defp media_fragment do
    [
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))),
      box("mdat", "media")
    ]
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
