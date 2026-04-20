defmodule SimpleMediaServer.DVR.InitMapTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.Timestamps

  test "returns default init uri when map is missing" do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_init_map_missing_#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(dvr_root, "cam1"))

    assert InitMap.init_uri_for_segment(dvr_root, "cam1", 100) == "/dvr/cam1/init.mp4"

    assert InitMap.init_path_for_segment(dvr_root, "cam1", 100) ==
             Path.join([dvr_root, "cam1", "init.mp4"])

    File.rm_rf!(dvr_root)
  end

  test "loads init map ranges and resolves matching uri" do
    dvr_root = Path.join(System.tmp_dir!(), "sms_init_map_#{System.unique_integer([:positive])}")
    camera_dir = Path.join(dvr_root, "cam1")
    File.mkdir_p!(camera_dir)

    File.write!(
      Path.join(camera_dir, "init_map.json"),
      Jason.encode!([
        %{"from" => 10, "to" => 19, "init" => "init-legacy.mp4"},
        %{"from" => 20, "init" => "init-20.mp4"}
      ])
    )

    assert InitMap.init_uri_for_segment(dvr_root, "cam1", 15) == "/dvr/cam1/init-legacy.mp4"
    assert InitMap.init_uri_for_segment(dvr_root, "cam1", 25) == "/dvr/cam1/init-20.mp4"
    assert InitMap.init_uri_for_segment(dvr_root, "cam1", 5) == "/dvr/cam1/init.mp4"

    File.rm_rf!(dvr_root)
  end

  test "resolver reuses a loaded init map across segment lookups" do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_init_map_resolver_#{System.unique_integer([:positive])}")

    camera_dir = Path.join(dvr_root, "cam1")
    File.mkdir_p!(camera_dir)

    File.write!(
      Path.join(camera_dir, "init_map.json"),
      Jason.encode!([
        %{"from" => 10, "to" => 19, "init" => "init-legacy.mp4"},
        %{"from" => 20, "init" => "init-20.mp4"}
      ])
    )

    resolver = InitMap.resolver(dvr_root, "cam1")

    assert InitMap.init_uri_for_segment(resolver, 15) == "/dvr/cam1/init-legacy.mp4"

    assert InitMap.init_path_for_segment(resolver, 25) ==
             Path.join([dvr_root, "cam1", "init-20.mp4"])

    File.rm_rf!(dvr_root)
  end

  test "ignores unsafe init filenames" do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_init_map_safe_#{System.unique_integer([:positive])}")

    camera_dir = Path.join(dvr_root, "cam1")
    File.mkdir_p!(camera_dir)

    File.write!(
      Path.join(camera_dir, "init_map.json"),
      Jason.encode!([
        %{"from" => 10, "to" => 19, "init" => "../escape.mp4"}
      ])
    )

    assert InitMap.init_uri_for_segment(dvr_root, "cam1", 15) == "/dvr/cam1/init.mp4"

    File.rm_rf!(dvr_root)
  end

  test "bootstraps existing init file into a persisted legacy epoch" do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_init_map_bootstrap_#{System.unique_integer([:positive])}")

    camera_dir = Path.join(dvr_root, "cam1")
    segment_dir = Path.join([camera_dir, "2024-02-28", "10"])
    File.mkdir_p!(segment_dir)
    File.write!(Path.join(camera_dir, "init.mp4"), "legacy-init")
    File.write!(Path.join(segment_dir, "20240228_100000.m4s"), "segment")

    {:ok, first_unix} = Timestamps.parse_segment_filename("20240228_100000.m4s")
    persisted_init = InitMap.epoch_filename(first_unix)

    assert :ok = InitMap.bootstrap_legacy_epoch(dvr_root, "cam1")
    assert File.read!(Path.join(camera_dir, persisted_init)) == "legacy-init"

    assert Jason.decode!(File.read!(Path.join(camera_dir, "init_map.json"))) == [
             %{"from" => first_unix, "init" => persisted_init}
           ]

    assert :ok = InitMap.bootstrap_legacy_epoch(dvr_root, "cam1")

    File.rm_rf!(dvr_root)
  end

  test "start_epoch closes previous open range and points current init at the new epoch" do
    dvr_root =
      Path.join(System.tmp_dir!(), "sms_init_map_epoch_#{System.unique_integer([:positive])}")

    camera_dir = Path.join(dvr_root, "cam1")
    File.mkdir_p!(camera_dir)

    File.write!(
      Path.join(camera_dir, "init_map.json"),
      Jason.encode!([
        %{"from" => 10, "init" => "init-10.mp4"}
      ])
    )

    assert {:ok, %{from: 20, init_filename: "init-20.mp4"}} =
             InitMap.start_epoch(dvr_root, "cam1", 20)

    assert Jason.decode!(File.read!(Path.join(camera_dir, "init_map.json"))) == [
             %{"from" => 20, "init" => "init-20.mp4"},
             %{"from" => 10, "to" => 19, "init" => "init-10.mp4"}
           ]

    assert {:ok, "init-20.mp4"} = File.read_link(Path.join(camera_dir, "init.mp4"))

    File.rm_rf!(dvr_root)
  end
end
