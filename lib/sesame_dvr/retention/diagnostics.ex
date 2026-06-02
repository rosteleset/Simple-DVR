defmodule SesameDvr.Retention.Diagnostics do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Storage.VolumeIndex

  def camera_index_totals(config \\ Store.get())

  def camera_index_totals(%Config{} = config) do
    volumes = Config.storage_volumes(config)

    volumes
    |> Enum.map(&volume_index_totals/1)
    |> aggregate_volume_totals(length(volumes))
  end

  def camera_index_totals(_config) do
    %{
      source: "volume_index_summaries",
      status: "unavailable",
      volumes: 0,
      loadedVolumes: 0,
      missingVolumes: 0,
      cameraCount: 0,
      totalHours: 0,
      totalSegments: 0,
      retentionPendingHours: 0
    }
  end

  defp volume_index_totals(volume) do
    case VolumeIndex.load(volume) do
      {:ok, %{cameras: cameras}} when is_map(cameras) ->
        cameras
        |> count_camera_summaries()
        |> Map.merge(%{status: :ok, volumeId: volume.id})

      :error ->
        %{status: :missing, volumeId: volume.id}
    end
  rescue
    error -> %{status: :error, volumeId: Map.get(volume, :id), reason: Exception.message(error)}
  end

  defp count_camera_summaries(cameras) when is_map(cameras) do
    Enum.reduce(
      cameras,
      %{cameraCount: 0, totalHours: 0, totalSegments: 0, retentionPendingHours: 0},
      fn
        {_camera, %{hour_count: hour_count} = summary}, acc when is_integer(hour_count) ->
          %{
            cameraCount: acc.cameraCount + 1,
            totalHours: acc.totalHours + hour_count,
            totalSegments: acc.totalSegments + int_value(summary, :segment_count),
            retentionPendingHours:
              acc.retentionPendingHours + int_value(summary, :retention_pending_count)
          }

        {_camera, hours}, acc when is_map(hours) ->
          totals = count_legacy_hours(hours)

          %{
            cameraCount: acc.cameraCount + 1,
            totalHours: acc.totalHours + totals.totalHours,
            totalSegments: acc.totalSegments + totals.totalSegments,
            retentionPendingHours: acc.retentionPendingHours + totals.retentionPendingHours
          }

        _other, acc ->
          acc
      end
    )
  end

  defp count_legacy_hours(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(%{totalHours: 0, totalSegments: 0, retentionPendingHours: 0}, fn placement,
                                                                                    acc ->
      %{
        totalHours: acc.totalHours + 1,
        totalSegments: acc.totalSegments + placement_count(placement),
        retentionPendingHours:
          acc.retentionPendingHours + if(Map.get(placement, :retention_pending), do: 1, else: 0)
      }
    end)
  end

  defp aggregate_volume_totals(totals, volume_count) do
    loaded = Enum.count(totals, &(&1.status == :ok))
    missing = Enum.count(totals, &(&1.status == :missing))
    errors = Enum.filter(totals, &(&1.status == :error))

    %{
      source: "volume_index_summaries",
      status: if(errors == [], do: "ok", else: "partial"),
      volumes: volume_count,
      loadedVolumes: loaded,
      missingVolumes: missing,
      errorVolumes: length(errors),
      cameraCount: sum_field(totals, :cameraCount),
      totalHours: sum_field(totals, :totalHours),
      totalSegments: sum_field(totals, :totalSegments),
      retentionPendingHours: sum_field(totals, :retentionPendingHours),
      errors: Enum.map(errors, &Map.take(&1, [:volumeId, :reason]))
    }
  end

  defp sum_field(items, key), do: Enum.reduce(items, 0, &(&2 + int_value(&1, key)))

  defp int_value(map, key) when is_map(map) do
    case Map.get(map, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_value(_map, _key), do: 0

  defp placement_count(%{segment_count: count}) when is_integer(count), do: count
  defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
  defp placement_count(_placement), do: 0
end
