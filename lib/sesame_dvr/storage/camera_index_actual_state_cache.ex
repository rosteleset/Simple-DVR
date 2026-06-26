defmodule SesameDvr.Storage.CameraIndexActualStateCache do
  @moduledoc false

  alias SesameDvr.Storage.ActualIndexState

  def pending_keys(opts \\ []), do: ActualIndexState.cidx_pending_keys(opts)

  def pending_key_age_stats(keys, opts \\ []),
    do: ActualIndexState.cidx_pending_key_age_stats(keys, opts)

  def delta(volume_id, camera, opts \\ []) do
    case ActualIndexState.cidx_deltas([{volume_id, camera}], opts) do
      [delta | _rest] -> delta
      [] -> empty_delta(volume_id, camera)
    end
  end

  def deltas(keys, opts \\ []), do: ActualIndexState.cidx_deltas(keys, opts)

  def stats(_opts \\ []) do
    case ActualIndexState.stats() do
      %{cidxActual: actual, cidxMaterializer: materializer} ->
        %{
          pending_cameras: Map.get(materializer, :pendingCameras, 0),
          pending_entries: Map.get(materializer, :pendingHours, 0),
          pending_upserts: Map.get(actual, :hourSummaries, 0),
          pending_deletes: Map.get(actual, :deletedHours, 0),
          oldest_pending_age_ms: Map.get(materializer, :lagMs, 0)
        }

      %{"cidxActual" => actual, "cidxMaterializer" => materializer} ->
        %{
          pending_cameras: Map.get(materializer, "pendingCameras", 0),
          pending_entries: Map.get(materializer, "pendingHours", 0),
          pending_upserts: Map.get(actual, "hourSummaries", 0),
          pending_deletes: Map.get(actual, "deletedHours", 0),
          oldest_pending_age_ms: Map.get(materializer, "lagMs", 0)
        }

      _other ->
        empty_stats()
    end
  end

  def ack_delta(volume_id, camera, generation, opts \\ []),
    do: ActualIndexState.cidx_ack_delta(volume_id, camera, generation, opts)

  defp empty_delta(volume_id, camera) do
    %{
      volume_id: volume_id,
      camera: camera,
      generation: 0,
      applied_generation: 0,
      entries: []
    }
  end

  defp empty_stats do
    %{
      pending_cameras: 0,
      pending_entries: 0,
      pending_upserts: 0,
      pending_deletes: 0,
      oldest_pending_age_ms: 0
    }
  end
end
