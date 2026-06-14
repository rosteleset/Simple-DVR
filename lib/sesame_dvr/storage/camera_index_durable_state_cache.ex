defmodule SesameDvr.Storage.CameraIndexDurableStateCache do
  @moduledoc false

  alias SesameDvr.Storage.CameraIndexCache

  def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ []),
    do: CameraIndexCache.mark_volume_index_pending(volume_id, camera, volume_root, opts)

  def volume_delta_keys(opts \\ []), do: CameraIndexCache.volume_delta_keys(opts)
  def volume_delta_volume_keys(opts \\ []), do: CameraIndexCache.volume_delta_volume_keys(opts)
  def volume_delta_stats(opts \\ []), do: CameraIndexCache.volume_delta_stats(opts)

  def ack_volume_index_delta(volume_id, camera, generation, opts \\ []),
    do: CameraIndexCache.ack_volume_index_delta(volume_id, camera, generation, opts)
end
