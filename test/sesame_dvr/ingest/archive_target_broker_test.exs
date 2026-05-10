defmodule SesameDvr.Ingest.ArchiveTargetBrokerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.ArchiveTargetBroker

  test "resolves an archive segment target through storage policy" do
    root = tmp_dir()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera], segment_duration: 4}
    old_config = Store.get()
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:20:00Z], :millisecond)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    assert {:ok, target} = ArchiveTargetBroker.target_for("cam1", unix_ms)
    assert target.volume_id == "default"
    assert String.ends_with?(target.relative, "2026/05/10/07/#{unix_ms}.fmp4")
    assert String.ends_with?(target.segment_path, target.relative)
    assert String.ends_with?(target.tmp_path, ".tmp")
    assert target.hour_key == "2026/05/10/07"
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_archive_target_broker_#{System.unique_integer([:positive])}"
    )
  end
end
