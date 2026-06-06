defmodule SesameDvr.Ingest.ArchiveTargetBrokerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.ArchiveCommitQueue
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeIndexMaterializer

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

  test "resolves multi-volume camera-segment targets with the archive layout" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    config = %Config{
      dvr_root: root,
      cameras: [camera],
      segment_duration: 4,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera_segment"}
      }
    }

    old_config = Store.get()
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:20:00Z], :millisecond)
    File.mkdir_p!(volume_a.root)
    File.mkdir_p!(volume_b.root)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    ensure_archive_target_broker!()
    :sys.replace_state(Store, fn _state -> config end)
    _ = SesameDvr.Storage.VolumeManager.refresh(include_catalog_counts: false)
    clear_archive_target_broker_cache()

    assert {:ok, target} = ArchiveTargetBroker.target_for("cam1", unix_ms)
    selected_volume = Enum.find([volume_a, volume_b], &(&1.id == target.volume_id))
    assert %Volume{} = selected_volume
    assert target.relative == "2026/05/10/07/#{unix_ms}.fmp4"
    assert target.hour_key == "2026/05/10/07"
    hour_path = Path.join([selected_volume.root, "segments", "cam1", target.hour_key])
    assert target.segment_path == Path.join(hour_path, "#{unix_ms}.fmp4")
    assert String.starts_with?(target.tmp_path, Path.join(hour_path, ".#{unix_ms}.fmp4."))
    assert String.ends_with?(target.tmp_path, ".tmp")
  end

  test "preserves camera-segment weighted rotation" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    config = %Config{
      dvr_root: root,
      cameras: [camera],
      segment_duration: 4,
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume_a, volume_b],
        write_policy: %WritePolicy{type: "weighted_round_robin", scope: "camera_segment"}
      }
    }

    old_config = Store.get()
    base_ms = DateTime.to_unix(~U[2026-05-10 07:20:00Z], :millisecond)
    File.mkdir_p!(volume_a.root)
    File.mkdir_p!(volume_b.root)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    ensure_archive_target_broker!()
    :sys.replace_state(Store, fn _state -> config end)
    _ = SesameDvr.Storage.VolumeManager.refresh(include_catalog_counts: false)
    clear_archive_target_broker_cache()

    assert {:ok, first} = ArchiveTargetBroker.target_for("cam1", base_ms)
    assert {:ok, second} = ArchiveTargetBroker.target_for("cam1", base_ms + 4_000)
    assert {:ok, third} = ArchiveTargetBroker.target_for("cam1", base_ms + 8_000)

    assert second.volume_id != first.volume_id
    assert third.volume_id == first.volume_id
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
    clear_archive_target_broker_cache()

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
    refute File.exists?(VolumeIndex.path(%Volume{id: target.volume_id, root: root}))
  end

  test "keeps a safety live buffer for static image streams" do
    root = tmp_dir()
    image_path = Path.join(root, "static-sources/stub.jpg")
    camera = %Camera{name: "stub", source_type: "image", source: image_path}
    config = %Config{dvr_root: root, cameras: [camera], segment_duration: 4, live_window: 2}
    old_config = Store.get()
    base_unix_ms = DateTime.to_unix(~U[2026-05-10 08:00:00Z], :millisecond)

    on_exit(fn ->
      _ = ArchiveIndexQueue.flush()
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    ensure_archive_target_broker!()
    ensure_archive_index_queue!()
    :ok = ArchiveIndexQueue.flush()
    :sys.replace_state(Store, fn _state -> config end)
    clear_archive_target_broker_cache()

    targets =
      for index <- 0..31 do
        unix_ms = base_unix_ms + index * 4_000
        assert {:ok, target} = ArchiveTargetBroker.target_for(camera.name, unix_ms)
        commit_segment(camera.name, target, unix_ms)
        target
      end

    [first, second | kept_targets] = targets
    latest_target = List.last(targets)

    refute File.exists?(first.segment_path)
    refute File.exists?(second.segment_path)
    assert File.dir?(Path.dirname(first.segment_path))
    assert Enum.all?(kept_targets, &File.exists?(&1.segment_path))
    assert %{pending: 0} = ArchiveIndexQueue.stats()

    assert {:ok, hour_index} = HourIndex.load(Path.dirname(latest_target.segment_path))

    assert length(hour_index.segments) == 30

    assert List.first(hour_index.segments).filename ==
             Path.basename(List.first(kept_targets).segment_path)

    assert List.last(hour_index.segments).filename == Path.basename(latest_target.segment_path)

    flush_materializers()

    assert {:ok, camera_index} =
             CameraIndex.load(%Volume{id: latest_target.volume_id, root: root}, camera.name)

    assert Map.keys(camera_index.hours) == [latest_target.hour_key]
  end

  test "keeps only live window segments when archive is disabled" do
    root = tmp_dir()
    camera = %Camera{name: "live-only", source: "rtsp://example.invalid", archive_enabled: false}
    config = %Config{dvr_root: root, cameras: [camera], segment_duration: 4, live_window: 2}
    old_config = Store.get()
    base_unix_ms = DateTime.to_unix(~U[2026-05-10 07:10:00Z], :millisecond)

    on_exit(fn ->
      _ = ArchiveIndexQueue.flush()
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    ensure_archive_target_broker!()
    ensure_archive_index_queue!()
    :ok = ArchiveIndexQueue.flush()
    :sys.replace_state(Store, fn _state -> config end)
    clear_archive_target_broker_cache()

    targets =
      for index <- 0..3 do
        unix_ms = base_unix_ms + index * 4_000
        assert {:ok, target} = ArchiveTargetBroker.target_for(camera.name, unix_ms)
        commit_segment(camera.name, target, unix_ms)
        target
      end

    [first, second, third, fourth] = targets

    refute File.exists?(first.segment_path)
    refute File.exists?(second.segment_path)
    assert File.exists?(third.segment_path)
    assert File.exists?(fourth.segment_path)
    assert %{pending: 0} = ArchiveIndexQueue.stats()

    assert {:ok, hour_index} = HourIndex.load(Path.dirname(fourth.segment_path))

    assert Enum.map(hour_index.segments, & &1.filename) == [
             Path.basename(third.segment_path),
             Path.basename(fourth.segment_path)
           ]

    flush_materializers()

    assert {:ok, camera_index} =
             CameraIndex.load(%Volume{id: fourth.volume_id, root: root}, camera.name)

    assert Map.keys(camera_index.hours) == [fourth.hour_key]
    assert VolumeIndex.load(%Volume{id: fourth.volume_id, root: root}) == :error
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

  defp clear_archive_target_broker_cache do
    :sys.replace_state(ArchiveTargetBroker, &%{&1 | config_cache: nil})
  end

  defp flush_materializers do
    assert :ok = CameraIndexMaterializer.flush(timeout: 5_000, cascade: true)
    assert :ok = VolumeIndexMaterializer.flush(timeout: 5_000)
  end

  defp commit_segment(camera_name, target, unix_ms) do
    File.mkdir_p!(Path.dirname(target.segment_path))
    File.write!(target.segment_path, "segment")

    send(
      ArchiveTargetBroker.pid(),
      {:sesame_dvr_archive_segment_committed, camera_name, target.volume_id, target.segment_path,
       target.relative, target.hour_key, unix_ms, 4.0}
    )

    :sys.get_state(ArchiveTargetBroker)
    wait_for_commit_queue_idle()
    :ok
  end

  defp wait_for_commit_queue_idle(attempts \\ 20)

  defp wait_for_commit_queue_idle(0), do: ArchiveCommitQueue.stats()

  defp wait_for_commit_queue_idle(attempts) do
    stats = ArchiveCommitQueue.stats()

    if Map.get(stats, :pending) == 0 do
      stats
    else
      Process.sleep(10)
      wait_for_commit_queue_idle(attempts - 1)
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
