defmodule SesameDvr.Storage.VolumeIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.VolumeIndex

  test "rebuild camera concurrency can be increased while running" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    target_concurrency = min(2, VolumeIndex.concurrency_limits(4).max)
    {:ok, progress} = Agent.start(fn -> [] end)
    {:ok, concurrency} = Agent.start(fn -> 1 end)

    for camera <- ["cam1", "cam2", "cam3", "cam4"] do
      write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    end

    progress_fun = fn update ->
      if Map.get(update, :phase) == "camera_done" and Map.get(update, :camerasDone) == 1 do
        Agent.update(concurrency, fn _value -> target_concurrency end)
      end

      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               catalog_camera_concurrency: 1,
               catalog_camera_concurrency_provider: fn -> Agent.get(concurrency, & &1) end,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert Map.keys(index.cameras) |> Enum.sort() == ["cam1", "cam2", "cam3", "cam4"]

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyTarget) == target_concurrency))
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyActive) == target_concurrency))

    on_exit(fn ->
      Agent.stop(progress)
      Agent.stop(concurrency)
      File.rm_rf(root)
    end)
  end

  test "rebuild camera concurrency can be lowered while running" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    starting_concurrency = min(3, VolumeIndex.concurrency_limits(5).max)
    {:ok, progress} = Agent.start(fn -> [] end)
    {:ok, concurrency} = Agent.start(fn -> starting_concurrency end)

    for camera <- ["cam1", "cam2", "cam3", "cam4", "cam5"] do
      write_segment(volume.root, camera, "2026/05/09/12", first_ms)
    end

    progress_fun = fn update ->
      if Map.get(update, :phase) == "camera_started" and
           Map.get(update, :catalogConcurrencyActive) == starting_concurrency do
        Agent.update(concurrency, fn _value -> 1 end)
      end

      Agent.update(progress, &[update | &1])
    end

    assert {:ok, index} =
             VolumeIndex.rebuild(volume,
               catalog_camera_concurrency: starting_concurrency,
               catalog_camera_concurrency_provider: fn -> Agent.get(concurrency, & &1) end,
               progress: progress_fun,
               rebuild_preview_indexes: false
             )

    assert Map.keys(index.cameras) |> Enum.sort() == ["cam1", "cam2", "cam3", "cam4", "cam5"]

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrencyTarget) == 1))

    assert Enum.any?(
             updates,
             &(Map.get(&1, :phase) == "camera_started" and
                 Map.get(&1, :catalogConcurrencyTarget) == 1 and
                 Map.get(&1, :catalogConcurrencyActive) == 1)
           )

    on_exit(fn ->
      Agent.stop(progress)
      Agent.stop(concurrency)
      File.rm_rf(root)
    end)
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
    hour_path
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_volume_index_#{System.unique_integer([:positive])}")
  end
end
