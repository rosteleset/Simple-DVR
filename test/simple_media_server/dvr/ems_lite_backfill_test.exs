defmodule SimpleMediaServer.DVR.EmsLiteBackfillTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.EmsLiteBackfill
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps

  test "dry-runs and writes EMS-lite mirror files from legacy archive segments" do
    root = tmp_root()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera]}
    camera_path = Config.segment_camera_path(config, camera.name)

    File.mkdir_p!(camera_path)
    init = init_fragment()
    File.write!(Path.join(camera_path, "init.mp4"), init)

    first = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101530.m4s")
    second = write_legacy_segment(camera_path, "2024-02-28", "10", "20240228_101534.m4s")

    assert %{
             dryRun: true,
             planned: 2,
             mirrored: 0,
             skipped: 0,
             errors: 0
           } = EmsLiteBackfill.run(config)

    refute File.exists?(mirrored_path(camera_path, first))
    refute File.exists?(mirrored_path(camera_path, second))

    assert %{
             dryRun: false,
             planned: 0,
             mirrored: 1,
             skipped: 0,
             errors: 0
           } = EmsLiteBackfill.run(config, dry_run: false, limit: 1)

    assert File.read!(mirrored_path(camera_path, first)) ==
             IO.iodata_to_binary([init, media_fragment()])

    refute File.exists?(mirrored_path(camera_path, second))

    assert %{
             dryRun: true,
             planned: 1,
             mirrored: 0,
             skipped: 1,
             errors: 0
           } = EmsLiteBackfill.run(config)

    File.rm_rf!(root)
  end

  test "limits backfill to selected cameras and time range" do
    root = tmp_root()
    cam1 = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    cam2 = %Camera{name: "cam2", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [cam1, cam2]}

    cam1_path = Config.segment_camera_path(config, cam1.name)
    cam2_path = Config.segment_camera_path(config, cam2.name)

    File.mkdir_p!(cam1_path)
    File.mkdir_p!(cam2_path)
    File.write!(Path.join(cam1_path, "init.mp4"), init_fragment())
    File.write!(Path.join(cam2_path, "init.mp4"), init_fragment())

    old = write_legacy_segment(cam1_path, "2024-02-28", "10", "20240228_101530.m4s")
    selected = write_legacy_segment(cam1_path, "2024-02-28", "10", "20240228_101534.m4s")
    _other_camera = write_legacy_segment(cam2_path, "2024-02-28", "10", "20240228_101534.m4s")

    {:ok, from_unix} = Timestamps.parse_segment_filename(Path.basename(selected))

    assert %{
             dryRun: true,
             planned: 1,
             cameras: %{"cam1" => %{planned: 1}}
           } = EmsLiteBackfill.run(config, cameras: ["cam1"], from_unix: from_unix)

    refute File.exists?(mirrored_path(cam1_path, old))

    File.rm_rf!(root)
  end

  defp write_legacy_segment(camera_path, day, hour, filename) do
    segment_dir = Path.join([camera_path, day, hour])
    File.mkdir_p!(segment_dir)

    path = Path.join(segment_dir, filename)
    File.write!(path, media_fragment())
    path
  end

  defp mirrored_path(camera_path, legacy_path) do
    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(legacy_path))
    {:ok, relative} = StorageLayout.ems_lite_relative_for_unix(unix)
    Path.join(camera_path, relative)
  end

  defp tmp_root do
    Path.join(System.tmp_dir!(), "sms_ems_lite_backfill_#{System.unique_integer([:positive])}")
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
