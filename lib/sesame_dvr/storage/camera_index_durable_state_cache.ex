defmodule SesameDvr.Storage.CameraIndexDurableStateCache do
  @moduledoc false

  @disabled_stats %{
    pending_cameras: 0,
    pending_volumes: 0,
    oldest_pending_age_ms: 0
  }

  def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ []),
    do: disabled_ok(volume_id, camera, volume_root, opts)

  def volume_delta_keys(opts \\ []), do: disabled_list(opts)
  def volume_delta_volume_keys(opts \\ []), do: disabled_list(opts)
  def volume_delta_stats(opts \\ []), do: disabled_stats(opts)

  def ack_volume_index_delta(volume_id, camera, generation, opts \\ []),
    do: disabled_ok(volume_id, camera, generation, opts)

  defp disabled_ok(_one, _two, _three, _opts), do: :ok
  defp disabled_list(_opts), do: []
  defp disabled_stats(_opts), do: @disabled_stats
end
