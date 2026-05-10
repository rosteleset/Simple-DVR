defmodule SesameDvr.Ingest.ArchiveTargetBrokerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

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

  test "defers committed segment index writes through archive index queue" do
    root = tmp_dir()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    config = %Config{dvr_root: root, cameras: [camera], segment_duration: 4}
    old_config = Store.get()
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:24:00Z], :millisecond)

    on_exit(fn ->
      _ = ArchiveIndexQueue.flush()
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    ensure_archive_target_broker!()
    ensure_archive_index_queue!()
    :ok = ArchiveIndexQueue.flush()
    :sys.replace_state(Store, fn _state -> config end)

    assert {:ok, target} = ArchiveTargetBroker.target_for("cam1", unix_ms)
    File.mkdir_p!(Path.dirname(target.segment_path))
    File.write!(target.segment_path, "segment")

    send(
      ArchiveTargetBroker.pid(),
      {:sesame_dvr_archive_segment_committed, camera.name, target.volume_id, target.segment_path,
       target.relative, target.hour_key, unix_ms, 4.0}
    )

    assert %{pending: 1} = wait_for_queue_pending(1)
    refute File.exists?(HourIndex.path(Path.dirname(target.segment_path)))
    refute File.exists?(GlobalCatalog.path(%Volume{id: target.volume_id, root: root}))
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_archive_target_broker_#{System.unique_integer([:positive])}"
    )
  end

  defp ensure_archive_index_queue! do
    if Process.whereis(ArchiveIndexQueue) do
      :ok
    else
      start_supervised!({ArchiveIndexQueue, first_drain_delay_ms: 60_000})
      :ok
    end
  end

  defp ensure_archive_target_broker! do
    if Process.whereis(ArchiveTargetBroker) do
      :ok
    else
      start_supervised!(ArchiveTargetBroker)
      :ok
    end
  end

  defp wait_for_queue_pending(expected, attempts \\ 20)

  defp wait_for_queue_pending(_expected, 0), do: ArchiveIndexQueue.stats()

  defp wait_for_queue_pending(expected, attempts) do
    stats = ArchiveIndexQueue.stats()

    if Map.get(stats, :pending) == expected do
      stats
    else
      Process.sleep(10)
      wait_for_queue_pending(expected, attempts - 1)
    end
  end
end
