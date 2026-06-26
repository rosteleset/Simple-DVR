defmodule SesameDvr.Storage.CameraIndexCidxTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexIntentFlusher
  alias SesameDvr.Storage.RawFileIO

  setup do
    CameraIndexCidx.clear_layout_cache()
    CameraIndexCidx.reset_metrics()
    CameraIndexIntentFlusher.reset_stats()
    RawFileIO.reset_stats()

    on_exit(fn ->
      CameraIndexCidx.clear_layout_cache()
      CameraIndexCidx.reset_metrics()
      CameraIndexIntentFlusher.reset_stats()
      RawFileIO.reset_stats()
    end)

    :ok
  end

  test "cidx batch patch has no BEAM fallback for invalid native requests" do
    assert {:error, :native_cidx_patch_unavailable} =
             CameraIndexCidx.patch_hour_changes_batch([%{path: nil}])

    assert %{
             patch: %{count: 0},
             patchBatch: %{count: 0},
             patchPhases: %{pwrite: %{count: 0}},
             rewrite: %{count: 0}
           } = CameraIndexCidx.stats()
  end

  test "legacy cidx intent flusher stays disabled even when explicitly requested" do
    volume = %Volume{id: "dvr-a", root: tmp_dir()}

    request = %{
      volume: volume,
      camera: "cam1",
      deleted_hour_keys: ["2026/05/09/12"],
      updates: [],
      opts: [camera_index_intent_flusher: true]
    }

    assert :ignore = CameraIndexIntentFlusher.start_link(camera_index_intent_flusher: true)

    assert [{:error, :legacy_camera_index_intent_flusher_disabled}] =
             CameraIndexIntentFlusher.flush_requests([request],
               camera_index_intent_flusher: true,
               timeout: 1_000
             )

    assert %{
             receivedIntents: 0,
             replacedIntents: 0,
             writtenPatches: 0,
             errors: 0,
             running: false
           } = CameraIndexIntentFlusher.stats()

    assert %{patch: %{count: 0}, patchPhases: %{pwrite: %{count: 0}}} =
             CameraIndexCidx.stats()
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "camera_index_cidx_test_#{System.unique_integer([:positive])}")
  end
end
