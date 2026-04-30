defmodule SimpleMediaServer.Ingest.FileContractTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FileContract

  test "keeps producer output in archive" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert FileContract.producer_root(config, camera) == "/var/dvr/segments"
    assert FileContract.producer_camera_path(config, camera) == "/var/dvr/segments/cam1"
  end

  test "builds durable archive fmp4 segment path" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert FileContract.archive_segment_path(config, camera, unix_ms) ==
             {:ok, "/var/dvr/segments/cam1/2024/06/15/14/1718461800000.fmp4"}
  end
end
