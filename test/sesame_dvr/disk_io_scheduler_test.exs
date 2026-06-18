defmodule SesameDvr.DiskIoSchedulerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler

  test "runs fail-open when the scheduler is not part of the test supervision tree" do
    assert :ok =
             DiskIoScheduler.run(
               :archive_index_hour,
               {:volume, "missing"},
               fn -> :ok end,
               scheduler: Module.concat(__MODULE__, Missing)
             )
  end

  test "routes background archive-volume lanes through the native gateway class" do
    assert DiskIoScheduler.native_gateway_class_for_test(:archive_index_hour) == :index_write
    assert DiskIoScheduler.native_gateway_class_for_test(:delete_file) == :delete_file
    assert DiskIoScheduler.native_gateway_class_for_test(:delete_dir) == :delete_dir
    assert DiskIoScheduler.native_gateway_class_for_test(:live_buffer_delete_file) == :delete_file
    assert DiskIoScheduler.native_gateway_class_for_test(:live_buffer_delete_dir) == :delete_dir

    assert DiskIoScheduler.native_gateway_class_for_test(:onvif_event_log) == :repair_background
    assert DiskIoScheduler.native_gateway_class_for_test(:timelapse) == :repair_background
    assert DiskIoScheduler.native_gateway_class_for_test(:preview) == :repair_background
  end

  test "normalizes path volume keys to the longest configured storage volume root" do
    volumes = [
      %Volume{id: "root", root: "/dvr"},
      %Volume{id: "hdd01", root: "/dvr/hdd01"}
    ]

    assert DiskIoScheduler.path_volume_key_for_test(
             "/dvr/hdd01/timelapse/camera/file.mp4",
             volumes
           ) ==
             {:volume, "hdd01"}

    assert DiskIoScheduler.path_volume_key_for_test("/other/path/file.mp4", volumes) ==
             {:path, "/other/path/file.mp4"}
  end

  test "canonicalizes volume structs and legacy volume triples to the same scheduler key" do
    volume = %Volume{id: "hdd01", root: "/dvr/hdd01"}

    assert DiskIoScheduler.volume_key_for_test(volume) == {:volume, "hdd01"}
    assert DiskIoScheduler.volume_key_for_test({:volume, "hdd01"}) == {:volume, "hdd01"}

    assert DiskIoScheduler.volume_key_for_test({:volume, "hdd01", "/dvr/hdd01"}) ==
             {:volume, "hdd01"}
  end

  test "stats reads the cached production snapshot without calling the scheduler" do
    pid = ensure_default_scheduler_started()

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats()

      assert %{running: true, lanes: lanes, volumes: volumes} = stats
      assert is_list(lanes)
      assert is_list(volumes)
      refute Map.get(stats, :status) == "cache_miss"
    end)

    :ok = :sys.suspend(pid)

    try do
      stats = DiskIoScheduler.stats(1)

      assert %{running: true, lanes: lanes, volumes: volumes} = stats
      assert is_list(lanes)
      assert is_list(volumes)
      refute Map.get(stats, :status) == "cache_miss"
    after
      :sys.resume(pid)
    end
  end

  test "limits active work per lane and volume without buffering work payloads" do
    parent = self()
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!(
      {DiskIoScheduler,
       name: name,
       lane_limits: %{
         archive_index_hour: [max_active: 4, max_per_volume: 1]
       }}
    )

    first =
      Task.async(fn ->
        DiskIoScheduler.run(
          :archive_index_hour,
          {:volume, "default"},
          fn ->
            send(parent, :first_started)

            receive do
              :release_first -> :first_done
            end
          end,
          scheduler: name
        )
      end)

    assert_receive :first_started, 1_000
    assert %{active: 1, queued: 0} = DiskIoScheduler.stats_for(name)

    second =
      Task.async(fn ->
        DiskIoScheduler.run(
          :archive_index_hour,
          {:volume, "default"},
          fn ->
            send(parent, :second_started)
            :second_done
          end,
          scheduler: name
        )
      end)

    assert_wait_until(fn ->
      %{active: 1, queued: 1} = DiskIoScheduler.stats_for(name)
    end)

    refute_receive :second_started, 100
    send(first.pid, :release_first)

    assert Task.await(first) == :first_done
    assert_receive :second_started, 1_000
    assert Task.await(second) == :second_done

    stats = DiskIoScheduler.stats_for(name)
    lane = Enum.find(stats.lanes, &(&1.lane == "archive_index_hour"))

    assert %{active: 0, queued: 0} = stats
    assert lane.ioBackend == "native_io_gateway"
    assert lane.nativeGatewayClass == "index_write"
    assert lane.completed == 2
    assert lane.started == 2
    assert lane.maxWaitMs >= 0
    assert lane.maxRunMs >= 0
  end

  test "weighted lane dispatch lets lower priority work catch up" do
    parent = self()
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!(
      {DiskIoScheduler,
       name: name,
       max_active: 1,
       lane_limits: %{
         archive_index_hour: [priority: 10, max_active: 1, max_per_volume: 1],
         retention_index: [priority: 40, max_active: 1, max_per_volume: 1]
       }}
    )

    first =
      Task.async(fn ->
        DiskIoScheduler.run(
          :archive_index_hour,
          {:volume, "default"},
          fn ->
            send(parent, :first_started)

            receive do
              :release_first -> :first_done
            end
          end,
          scheduler: name
        )
      end)

    assert_receive :first_started, 1_000

    low =
      Task.async(fn ->
        DiskIoScheduler.run(
          :retention_index,
          {:volume, "default"},
          fn ->
            send(parent, :low_started)
            :low_done
          end,
          scheduler: name
        )
      end)

    assert_wait_until(fn ->
      %{active: 1, queued: 1} = DiskIoScheduler.stats_for(name)
    end)

    refute_receive :low_started, 100

    high =
      Task.async(fn ->
        DiskIoScheduler.run(
          :archive_index_hour,
          {:volume, "default"},
          fn ->
            send(parent, :high_started)
            :high_done
          end,
          scheduler: name
        )
      end)

    assert_wait_until(fn ->
      %{active: 1, queued: 2} = DiskIoScheduler.stats_for(name)
    end)

    send(first.pid, :release_first)
    assert Task.await(first) == :first_done
    assert_receive :low_started, 1_000
    assert Task.await(low) == :low_done
    assert_receive :high_started, 1_000
    assert Task.await(high) == :high_done
  end

  test "same process can reenter the same lane and volume under one permit" do
    parent = self()
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!(
      {DiskIoScheduler,
       name: name,
       lane_limits: %{
         catalog_camera_index: [max_active: 1, max_per_volume: 1]
       }}
    )

    task =
      Task.async(fn ->
        DiskIoScheduler.run(
          :catalog_camera_index,
          {:volume, "catalog"},
          fn ->
            DiskIoScheduler.run(
              :catalog_camera_index,
              {:volume, "catalog"},
              fn ->
                send(parent, :nested_started)
                :nested_done
              end,
              scheduler: name
            )
          end,
          scheduler: name
        )
      end)

    assert_receive :nested_started, 1_000
    assert Task.await(task) == :nested_done

    stats = DiskIoScheduler.stats_for(name)
    lane = Enum.find(stats.lanes, &(&1.lane == "catalog_camera_index"))

    assert %{active: 0, queued: 0} = stats
    assert lane.started == 1
    assert lane.completed == 1
  end

  test "records operation counters and external archive write pressure without buffering payloads" do
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!({DiskIoScheduler, name: name, rate_window_ms: 10_000})

    assert {:ok, %{bytes: 4_096}} =
             DiskIoScheduler.run(
               :delete_file,
               {:volume, "vol-a"},
               fn -> {:ok, %{bytes: 4_096, files: 2, dirs: 0}} end,
               scheduler: name,
               metrics: fn
                 {:ok, counters} -> counters
                 _result -> %{}
               end
             )

    :ok =
      DiskIoScheduler.record(:archive_write, {:volume, "vol-a"}, %{bytes: 8_192, files: 1},
        scheduler: name
      )

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      delete_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))
      archive_lane = Enum.find(stats.lanes, &(&1.lane == "archive_write"))

      assert delete_lane.bytes == 4_096
      assert delete_lane.files == 2
      assert delete_lane.ops == 1
      assert delete_lane.bytesPerSecond > 0

      assert archive_lane.bytes == 8_192
      assert archive_lane.files == 1
      assert archive_lane.bytesPerSecond > 0
      assert stats.archiveWritePressure.active == true
      assert stats.archiveWritePressure.volumes == 1
    end)
  end

  test "rate buckets expire from rolling totals" do
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!(
      {DiskIoScheduler,
       name: name, rate_window_ms: 100, rate_bucket_ms: 25, sample_trim_interval_ms: 1}
    )

    :ok =
      DiskIoScheduler.record(:delete_file, {:volume, "vol-a"}, %{bytes: 1_000, files: 1},
        scheduler: name
      )

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      delete_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))

      assert delete_lane.bytes == 1_000
      assert delete_lane.bytesPerSecond > 0
    end)

    Process.sleep(200)

    stats = DiskIoScheduler.stats_for(name)
    delete_lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))

    assert delete_lane.bytes == 1_000
    assert delete_lane.bytesPerSecond == 0
    assert delete_lane.filesPerSecond == 0
  end

  test "archive write pressure throttles delete concurrency only on the pressured volume" do
    parent = self()
    name = Module.concat(__MODULE__, "Scheduler#{System.unique_integer([:positive])}")

    start_supervised!(
      {DiskIoScheduler,
       name: name,
       rate_window_ms: 10_000,
       lane_limits: %{
         delete_file: [
           max_active: 8,
           max_per_volume: 8,
           archive_pressure_max_active: 8,
           archive_pressure_max_per_volume: 1
         ]
       }}
    )

    :ok =
      DiskIoScheduler.record(:archive_write, {:volume, "hot"}, %{bytes: 1, files: 1},
        scheduler: name
      )

    first =
      Task.async(fn ->
        DiskIoScheduler.run(
          :delete_file,
          {:volume, "hot"},
          fn ->
            send(parent, :first_hot_started)

            receive do
              :release_first_hot -> :first_hot_done
            end
          end,
          scheduler: name
        )
      end)

    assert_receive :first_hot_started, 1_000

    second =
      Task.async(fn ->
        DiskIoScheduler.run(
          :delete_file,
          {:volume, "hot"},
          fn ->
            send(parent, :second_hot_started)
            :second_hot_done
          end,
          scheduler: name
        )
      end)

    assert_wait_until(fn ->
      stats = DiskIoScheduler.stats_for(name)
      lane = Enum.find(stats.lanes, &(&1.lane == "delete_file"))

      assert stats.archiveWritePressure.throttled == 1
      assert lane.archivePressureThrottled == 1
      assert lane.archivePressureMaxPerVolume == 1
      assert %{active: 1, queued: 1} = stats
    end)

    refute_receive :second_hot_started, 100

    cold =
      Task.async(fn ->
        DiskIoScheduler.run(
          :delete_file,
          {:volume, "cold"},
          fn ->
            send(parent, :cold_started)
            :cold_done
          end,
          scheduler: name
        )
      end)

    assert_receive :cold_started, 1_000
    assert Task.await(cold) == :cold_done
    refute_receive :second_hot_started, 100

    send(first.pid, :release_first_hot)
    assert Task.await(first) == :first_hot_done
    assert_receive :second_hot_started, 1_000
    assert Task.await(second) == :second_hot_done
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

  defp ensure_default_scheduler_started do
    case Process.whereis(DiskIoScheduler) do
      pid when is_pid(pid) ->
        pid

      nil ->
        start_supervised!({DiskIoScheduler, name: DiskIoScheduler})
        Process.whereis(DiskIoScheduler)
    end
  end
end
