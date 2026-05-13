defmodule SesameDvr.Storage.GlobalCatalogTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

  test "builds per-volume catalog and merges placements across volumes" do
    root = tmp_dir()
    volume_a = %Volume{id: "archive-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "archive-b", root: Path.join(root, "b")}

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000

    write_segment(volume_a.root, "cam1", "2026/05/09/12", first_ms)
    write_segment(volume_b.root, "cam1", "2026/05/09/12", second_ms)

    assert {:ok, catalog_a} = GlobalCatalog.rebuild(volume_a)
    assert {:ok, catalog_b} = GlobalCatalog.rebuild(volume_b)
    assert File.regular?(Path.join(volume_a.root, ".sesame-dvr/global_segment_catalog.term"))

    merged = GlobalCatalog.merge([catalog_a, catalog_b])
    placements = merged.cameras["cam1"]["2026/05/09/12"]

    assert Enum.map(placements, & &1.volume_id) == ["archive-a", "archive-b"]
    assert Enum.all?(placements, &(&1.status == :online))
    assert Enum.all?(placements, &(&1.hour_path == "segments/cam1/2026/05/09/12"))
    assert Enum.map(placements, & &1.summary.count) == [1, 1]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuild can scan independent cameras concurrently" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)
    {:ok, progress} = Agent.start(fn -> [] end)

    write_segment(volume.root, "cam1", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam1", "2026/05/09/13", second_ms)
    write_segment(volume.root, "cam2", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam2", "2026/05/09/13", second_ms)

    assert {:ok, catalog} =
             GlobalCatalog.rebuild(volume,
               catalog_camera_concurrency: 2,
               progress: fn update -> Agent.update(progress, &[update | &1]) end
             )

    assert Map.keys(catalog.cameras) |> Enum.sort() == ["cam1", "cam2"]
    assert Enum.all?(Map.values(catalog.cameras), &(map_size(&1) == 2))

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrency) == 2))
    assert Enum.any?(updates, &(Map.get(&1, :phase) == "camera_done"))

    on_exit(fn ->
      Agent.stop(progress)
      File.rm_rf(root)
    end)
  end

  test "rebuild camera concurrency can be tuned from environment" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    previous = System.get_env("SESAME_DVR_CATALOG_REBUILD_CONCURRENCY")
    System.put_env("SESAME_DVR_CATALOG_REBUILD_CONCURRENCY", "3")
    {:ok, progress} = Agent.start(fn -> [] end)

    write_segment(volume.root, "cam1", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam2", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam3", "2026/05/09/12", first_ms)

    assert {:ok, _catalog} =
             GlobalCatalog.rebuild(volume,
               progress: fn update -> Agent.update(progress, &[update | &1]) end
             )

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrency) == 3))

    on_exit(fn ->
      restore_env("SESAME_DVR_CATALOG_REBUILD_CONCURRENCY", previous)
      Agent.stop(progress)
      File.rm_rf(root)
    end)
  end

  test "rebuild camera concurrency can be changed while job is running" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    target_concurrency = min(2, GlobalCatalog.concurrency_limits(3).max)
    {:ok, progress} = Agent.start(fn -> [] end)
    {:ok, concurrency} = Agent.start(fn -> 1 end)

    write_segment(volume.root, "cam1", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam2", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam3", "2026/05/09/12", first_ms)

    progress_fun = fn update ->
      if Map.get(update, :phase) == "camera_done" and Map.get(update, :camerasDone) == 1 do
        Agent.update(concurrency, fn _value -> target_concurrency end)
      end

      Agent.update(progress, &[update | &1])
    end

    assert {:ok, catalog} =
             GlobalCatalog.rebuild(volume,
               catalog_camera_concurrency: 1,
               catalog_camera_concurrency_provider: fn -> Agent.get(concurrency, & &1) end,
               progress: progress_fun
             )

    assert Map.keys(catalog.cameras) |> Enum.sort() == ["cam1", "cam2", "cam3"]

    updates = Agent.get(progress, & &1)
    assert Enum.any?(updates, &(Map.get(&1, :catalogConcurrency) == target_concurrency))
    assert Enum.any?(updates, &(Map.get(&1, :camerasDone) == 1))

    on_exit(fn ->
      Agent.stop(progress)
      Agent.stop(concurrency)
      File.rm_rf(root)
    end)
  end

  test "upserts a single hour without rebuilding the whole catalog" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000

    hour_path = write_segment(volume.root, "cam1", "2026/05/09/12", first_ms)
    assert {:ok, hour_index} = HourIndex.ensure("cam1", "2026/05/09/12", hour_path)

    assert {:ok, catalog} =
             GlobalCatalog.upsert_hour(volume, "cam1", "2026/05/09/12", hour_path, hour_index)

    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"]["2026/05/09/12"]

    write_segment(volume.root, "cam1", "2026/05/09/12", second_ms)
    assert {:ok, hour_index} = HourIndex.ensure("cam1", "2026/05/09/12", hour_path)

    assert {:ok, catalog} =
             GlobalCatalog.upsert_hour(volume, "cam1", "2026/05/09/12", hour_path, hour_index)

    assert [%{summary: %{count: 2}, hour_path: "segments/cam1/2026/05/09/12"}] =
             catalog.cameras["cam1"]["2026/05/09/12"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "deletes catalog hours without rebuilding the whole volume" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)

    write_segment(volume.root, "cam1", "2026/05/09/12", first_ms)
    write_segment(volume.root, "cam1", "2026/05/09/13", second_ms)
    assert {:ok, _catalog} = GlobalCatalog.rebuild(volume)

    assert :ok = GlobalCatalog.delete_hours(volume, "cam1", ["2026/05/09/12"])

    assert {:ok, catalog} = GlobalCatalog.load(volume)
    refute Map.has_key?(catalog.cameras["cam1"], "2026/05/09/12")
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"]["2026/05/09/13"]

    assert :ok = GlobalCatalog.delete_hours(volume, "cam1", ["2026/05/09/13"])
    assert {:ok, catalog} = GlobalCatalog.load(volume)
    refute Map.has_key?(catalog.cameras, "cam1")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "does not include centralized ONVIF event storage in the volume catalog" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    event_dir = Path.join(volume.root, "onvif-events/dev1")
    File.mkdir_p!(event_dir)
    File.write!(Path.join(event_dir, "2026-05-09.jsonl"), ~s({"motion":true}\n))

    assert {:ok, catalog} = GlobalCatalog.rebuild(volume)
    assert catalog.cameras == %{}

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
    hour_path
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_global_catalog_#{System.unique_integer([:positive])}")
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
