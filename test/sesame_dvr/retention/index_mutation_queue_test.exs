defmodule SesameDvr.Retention.IndexMutationQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Storage.HourIndexCache

  setup do
    _ = IndexMutationQueue.flush(timeout: 5_000)
    HourIndexCache.clear()

    root =
      Path.join(
        System.tmp_dir!(),
        "sesame_index_mutation_queue_#{System.unique_integer([:positive])}"
      )

    on_exit(fn ->
      _ = IndexMutationQueue.flush(timeout: 5_000)
      HourIndexCache.clear()
      File.rm_rf(root)
    end)

    {:ok, root: root}
  end

  test "coalesces upserts by hour index generation", %{root: root} do
    volume = %Volume{id: "volume-a", root: root}
    camera = "cam-a"
    hour_key = "2026/06/11/07"
    hour_path = Path.join(["segments", camera, hour_key])

    assert :ok =
             IndexMutationQueue.enqueue([
               %{
                 volume: volume,
                 deletes_by_camera: %{},
                 upserts: %{new: hour_update(camera, hour_key, hour_path, 20, 2)}
               }
             ])

    assert :ok =
             IndexMutationQueue.enqueue([
               %{
                 volume: volume,
                 deletes_by_camera: %{},
                 upserts: %{old: hour_update(camera, hour_key, hour_path, 10, 1)}
               }
             ])

    assert :ok = IndexMutationQueue.flush(timeout: 5_000)

    assert %{
             entries: [
               %{
                 hour_key: ^hour_key,
                 hour_path: ^hour_path,
                 hour_index: %{generation: 20, summary: %{count: 2, bytes: 200}}
               }
             ]
           } = HourIndexCache.camera_delta(volume.id, camera)
  end

  defp hour_update(camera, hour_key, hour_path, generation, count) do
    %{
      camera: camera,
      hour_key: hour_key,
      hour_path: hour_path,
      hour_index: %{
        camera: camera,
        hour_key: hour_key,
        hour_path: hour_path,
        generation: generation,
        summary: %{
          count: count,
          bytes: count * 100,
          from_unix_ms: 1_780_000_000_000,
          to_unix_ms: 1_780_000_004_000
        },
        segments: []
      }
    }
  end
end
