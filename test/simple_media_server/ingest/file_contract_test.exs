defmodule SimpleMediaServer.Ingest.FileContractTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FileContract

  test "keeps producer output in archive when EMS-lite mirror is disabled" do
    config = %Config{dvr_root: "/var/dvr", ems_lite_mirror_enabled: false}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert FileContract.producer_root(config, camera) == "/var/dvr/segments"
    assert FileContract.producer_camera_path(config, camera) == "/var/dvr/segments/cam1"
  end

  test "moves producer output to transient ingest when EMS-lite mirror is enabled" do
    config = %Config{dvr_root: "/var/dvr", ems_lite_mirror_enabled: true}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert FileContract.producer_root(config, camera) == "/var/dvr/segments/_ingest"
    assert FileContract.producer_camera_path(config, camera) == "/var/dvr/segments/_ingest/cam1"
  end

  test "per-camera mirror override controls producer output" do
    config = %Config{dvr_root: "/var/dvr", ems_lite_mirror_enabled: false}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ems_lite_mirror_enabled: true
    }

    assert FileContract.producer_camera_path(config, camera) == "/var/dvr/segments/_ingest/cam1"
  end

  test "resolves legacy input segment roots for archive and transient ingest" do
    root = tmp_root()
    config = %Config{dvr_root: root}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    archive_path = FileContract.archive_camera_path(config, camera)
    transient_path = FileContract.transient_camera_path(config, camera)

    archive_segment = write_segment(archive_path, "20240228_101530.m4s")
    transient_segment = write_segment(transient_path, "20240228_101534.m4s")

    assert {:ok, %{kind: :archive, root: archive_root}} =
             FileContract.legacy_input_segment(config, camera, archive_segment)

    assert archive_root == FileContract.archive_root(config)

    assert {:ok, %{kind: :transient, root: transient_root}} =
             FileContract.legacy_input_segment(config, camera, transient_segment)

    assert transient_root == FileContract.transient_root(config)

    File.rm_rf!(root)
  end

  test "builds durable EMS-lite archive segment path" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert FileContract.archive_segment_path(config, camera, unix_ms) ==
             {:ok, "/var/dvr/segments/cam1/2024/06/15/14/1718461800000.fmp4"}
  end

  defp write_segment(camera_path, filename) do
    path = Path.join([camera_path, "2024-02-28", "10", filename])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "media")
    path
  end

  defp tmp_root do
    Path.join(System.tmp_dir!(), "sms_ingest_contract_#{System.unique_integer([:positive])}")
  end
end
