defmodule SesameDvr.Storage.CameraIndexActualStateCache do
  @moduledoc false

  alias SesameDvr.Storage.HourIndexCache

  def pending_keys(opts \\ []), do: HourIndexCache.camera_delta_keys(opts)

  def pending_key_age_stats(keys, opts \\ []),
    do: HourIndexCache.camera_delta_key_age_stats(keys, opts)

  def delta(volume_id, camera, opts \\ []),
    do: HourIndexCache.camera_delta(volume_id, camera, opts)

  def deltas(keys, opts \\ []), do: HourIndexCache.camera_deltas(keys, opts)

  def stats(opts \\ []), do: HourIndexCache.camera_delta_stats(opts)

  def ack_delta(volume_id, camera, generation, opts \\ []),
    do: HourIndexCache.ack_camera_delta(volume_id, camera, generation, opts)
end
