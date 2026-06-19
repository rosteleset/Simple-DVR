defmodule SesameDvr.Storage.RawFileIOTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Storage.RawFileIO

  setup do
    RawFileIO.reset_stats()

    on_exit(fn ->
      RawFileIO.reset_stats()
    end)

    :ok
  end

  test "records raw file operation metrics by operation type" do
    root =
      Path.join(System.tmp_dir!(), "sms_raw_file_metrics_#{System.unique_integer([:positive])}")

    path = Path.join(root, "sample.term")

    File.mkdir_p!(root)

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :ok = RawFileIO.write(path, "payload")
    assert {:ok, "payload"} = RawFileIO.read(path)
    assert {:ok, %{type: :regular}} = RawFileIO.stat(path)
    assert {:ok, entries} = RawFileIO.ls(root)
    assert "sample.term" in entries
    assert :ok = RawFileIO.rm(path)

    stats = RawFileIO.stats()
    operations = Map.new(stats.operations, &{&1.operation, &1})

    assert operations["write"].calls == 1
    assert operations["write"].bytes == 7
    assert operations["read"].calls == 1
    assert operations["read"].bytes == 7
    assert operations["stat"].calls == 1
    assert operations["ls"].calls == 1
    assert operations["rm"].calls == 1
    assert stats.totals.calls >= 5
    assert stats.totals.errors == 0
  end

  test "reads byte ranges without loading the whole file" do
    root =
      Path.join(System.tmp_dir!(), "sms_raw_file_range_#{System.unique_integer([:positive])}")

    path = Path.join(root, "sample.mp4")

    File.mkdir_p!(root)
    File.write!(path, "0123456789")

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert {:ok, "345"} = RawFileIO.read_range(path, 3, 3)
    assert {:error, :short_read} = RawFileIO.read_range(path, 8, 8)

    operations = RawFileIO.stats().operations |> Map.new(&{&1.operation, &1})

    assert operations["read_range"].calls == 2
    assert operations["read_range"].bytes == 11
    assert operations["read_range"].errors == 1
  end

  test "records raw file error breakdown by operation reason and path class" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_raw_file_error_metrics_#{System.unique_integer([:positive])}"
      )

    path = Path.join([root, "segments", "cam1", "2026", "06", "10", "12", ".hour_index.term"])

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert {:error, :enoent} = RawFileIO.read(path)

    stats = RawFileIO.stats()

    assert %{
             operation: "read",
             reason: "enoent",
             pathClass: "hour_index",
             errors: 1
           } in stats.errorBreakdown
  end

  test "optional read treats missing files as missing without error breakdown" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_raw_file_optional_read_#{System.unique_integer([:positive])}"
      )

    path = Path.join([root, "timelapse", "cam1", ".timelapse_manifest.m3u8"])

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :missing = RawFileIO.read_optional(path)

    stats = RawFileIO.stats()
    operations = Map.new(stats.operations, &{&1.operation, &1})

    assert operations["read_optional"].calls == 1
    assert operations["read_optional"].ok == 1
    assert operations["read_optional"].errors == 0
    assert stats.totals.errors == 0

    refute Enum.any?(stats.errorBreakdown, fn row ->
             row.operation == "read_optional" and row.pathClass == "timelapse" and
               row.reason == "enoent"
           end)
  end

  test "optional ls treats missing directories as empty without error breakdown" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_raw_file_optional_ls_#{System.unique_integer([:positive])}"
      )

    path = Path.join([root, "segments", "cam1", "2026", "06", "10", "12"])

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert {:ok, []} = RawFileIO.ls_optional(path)

    stats = RawFileIO.stats()
    operations = Map.new(stats.operations, &{&1.operation, &1})

    assert operations["ls"].calls == 1
    assert operations["ls"].errors == 0

    refute Enum.any?(stats.errorBreakdown, fn row ->
             row.operation == "ls" and row.pathClass == "archive" and row.reason == "enoent"
           end)
  end

  test "optional stat treats missing paths as missing without error breakdown" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_raw_file_optional_stat_#{System.unique_integer([:positive])}"
      )

    path = Path.join([root, "segments", "cam1", "2026", "06", "10", "12"])

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :missing = RawFileIO.stat_optional(path)

    stats = RawFileIO.stats()
    operations = Map.new(stats.operations, &{&1.operation, &1})

    assert operations["stat"].calls == 1
    assert operations["stat"].errors == 0

    refute Enum.any?(stats.errorBreakdown, fn row ->
             row.operation == "stat" and row.pathClass == "archive" and row.reason == "enoent"
           end)
  end

  test "optional io lane records raw write and rename through disk scheduler" do
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")
    root = Path.join(System.tmp_dir!(), "sms_raw_file_io_#{System.unique_integer([:positive])}")
    source = Path.join(root, "index.tmp")
    target = Path.join(root, "index.term")
    volume = {:volume, "raw-file-io"}
    opts = [io_lane: :catalog_camera_index, io_volume: volume]

    start_supervised!({DiskIoScheduler, name: name})
    File.mkdir_p!(root)

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :ok = RawFileIO.write(source, "payload", Keyword.put(opts, :scheduler, name))
    assert :ok = RawFileIO.rename(source, target, Keyword.put(opts, :scheduler, name))
    assert {:ok, "payload"} = RawFileIO.read(target)

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      lane = Enum.find(stats.lanes, &(&1.lane == "catalog_camera_index"))

      assert lane.completed == 2
      assert lane.files == 2
      assert lane.ops == 2
      assert lane.bytes == 7
    end)
  end

  test "optional io lane records directory preparation through disk scheduler" do
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    root =
      Path.join(System.tmp_dir!(), "sms_raw_file_mkdir_#{System.unique_integer([:positive])}")

    dir = Path.join([root, "a", "b"])
    volume = {:volume, "raw-file-io"}

    start_supervised!({DiskIoScheduler, name: name})

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :ok =
             RawFileIO.mkdir_p(dir,
               scheduler: name,
               io_lane: :onvif_event_log,
               io_volume: volume
             )

    assert File.dir?(dir)

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      lane = Enum.find(stats.lanes, &(&1.lane == "onvif_event_log"))

      assert lane.completed == 1
      assert lane.dirs == 1
      assert lane.ops == 1
    end)
  end

  test "optional io lane records low-level unlink and directory delete operations" do
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    root =
      Path.join(System.tmp_dir!(), "sms_raw_file_delete_#{System.unique_integer([:positive])}")

    file_path = Path.join(root, "stale.fmp4")
    empty_dir = Path.join(root, "empty-hour")
    tree_dir = Path.join(root, "tree-hour")
    volume = {:volume, "raw-file-delete"}

    start_supervised!({DiskIoScheduler, name: name})
    File.mkdir_p!(Path.join(tree_dir, "nested"))
    File.mkdir_p!(empty_dir)
    File.write!(file_path, "old-segment")
    File.write!(Path.join(tree_dir, "nested/index.term"), "index")

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :ok =
             RawFileIO.rm(file_path,
               scheduler: name,
               io_lane: :delete_file,
               io_volume: volume
             )

    assert :ok =
             RawFileIO.rmdir(empty_dir,
               scheduler: name,
               io_lane: :delete_dir,
               io_volume: volume
             )

    assert :ok =
             RawFileIO.rm_rf(tree_dir,
               scheduler: name,
               io_lane: :delete_dir,
               io_volume: volume
             )

    refute File.exists?(file_path)
    refute File.exists?(empty_dir)
    refute File.exists?(tree_dir)

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      file_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))
      dir_lane = Enum.find(stats.lanes, &(&1.lane == "delete_dir"))

      assert file_lane.completed == 1
      assert file_lane.files == 1
      assert file_lane.ops == 1

      assert dir_lane.completed == 2
      assert dir_lane.dirs == 2
      assert dir_lane.ops == 2
    end)
  end

  test "native file ops backend keeps raw file operation contract" do
    name = Module.concat(__MODULE__, "Native#{System.unique_integer([:positive])}")

    root =
      Path.join(System.tmp_dir!(), "sms_raw_file_native_#{System.unique_integer([:positive])}")

    source = Path.join(root, "index.tmp")
    target = Path.join(root, "index.term")
    extra = Path.join(root, "extra.term")
    batch_a = Path.join(root, "batch-a.term")
    batch_b = Path.join(root, "batch-b.term")
    tree_dir = Path.join(root, "tree")
    volume = {:volume, "raw-file-native"}
    opts = [scheduler: name, io_lane: :catalog_camera_index, io_volume: volume]

    start_supervised!({DiskIoScheduler, name: name})
    File.mkdir_p!(Path.join(tree_dir, "nested"))

    on_exit(fn ->
      File.rm_rf(root)
    end)

    assert :ok = RawFileIO.write(source, "pay", opts)
    assert :ok = RawFileIO.append(source, "load", opts)
    assert :ok = RawFileIO.rename(source, target, opts)
    assert {:ok, "payload"} = RawFileIO.read(target)
    assert :ok = RawFileIO.pwrite(target, [{0, "PAY"}, {3, "LOAD"}], opts)
    assert {:ok, "PAYLOAD"} = RawFileIO.read(target)

    assert :ok = RawFileIO.write(batch_a, "aaaaaa", opts)
    assert :ok = RawFileIO.write(batch_b, "bbbbbb", opts)

    assert :ok =
             RawFileIO.pwrite_batch(
               [
                 {batch_a, [{1, "AA"}, {4, "A"}]},
                 {batch_b, [{0, "B"}, {3, "BB"}]}
               ],
               opts
             )

    assert {:ok, "aAAaAa"} = RawFileIO.read(batch_a)
    assert {:ok, "BbbBBb"} = RawFileIO.read(batch_b)

    assert :ok = RawFileIO.write(extra, "x", opts)
    assert :ok = RawFileIO.rm(extra, scheduler: name, io_lane: :delete_file, io_volume: volume)
    refute File.exists?(extra)

    File.write!(Path.join(tree_dir, "nested/index.term"), "index")

    assert :ok =
             RawFileIO.rm_rf(tree_dir, scheduler: name, io_lane: :delete_dir, io_volume: volume)

    refute File.exists?(tree_dir)

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      index_lane = Enum.find(stats.lanes, &(&1.lane == "catalog_camera_index"))
      delete_file_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))
      delete_dir_lane = Enum.find(stats.lanes, &(&1.lane == "delete_dir"))

      assert index_lane.completed == 8
      assert index_lane.bytes == 33
      assert delete_file_lane.completed == 1
      assert delete_dir_lane.completed == 1
    end)

    operations = RawFileIO.stats().operations |> Map.new(&{&1.operation, &1})
    assert operations["pwrite_batch"].calls >= 1
  end

  defp assert_wait_until(fun, timeout_ms \\ 1_000) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    assert_wait_until(fun, deadline, nil)
  end

  defp assert_wait_until(fun, deadline, _last_error) do
    try do
      fun.()
      :ok
    rescue
      error ->
        if System.monotonic_time(:millisecond) >= deadline do
          reraise error, __STACKTRACE__
        else
          Process.sleep(10)
          assert_wait_until(fun, deadline, error)
        end
    end
  end
end
