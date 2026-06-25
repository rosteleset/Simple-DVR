defmodule SesameDvr.Storage.LegacyGlobalCatalogMigration do
  @moduledoc false

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndex

  def legacy_path(%Volume{} = volume), do: GlobalCatalog.path(volume)

  def legacy_present?(%Volume{} = volume),
    do: RawFileIO.regular?(legacy_path(volume), source: :legacy_global_catalog_present)

  def migrate_volume(%Volume{} = volume, opts \\ []) do
    legacy_path = legacy_path(volume)

    if RawFileIO.regular?(legacy_path, source: :legacy_global_catalog_migrate_present) do
      with {:ok, %{cameras: cameras} = catalog} <- GlobalCatalog.load(volume),
           {:ok, camera_indexes} <- write_camera_indexes(volume, cameras, opts),
           {:ok, _volume_index} <-
             VolumeIndex.upsert_cameras(
               volume,
               camera_indexes,
               Keyword.put_new(opts, :compression_level, 0)
             ),
           :ok <- archive_legacy_catalog(legacy_path) do
        Logger.info(
          "Migrated legacy global segment catalog volume=#{volume.id} cameras=#{map_size(cameras)} path=#{legacy_path}"
        )

        {:ok, volume_index_report(volume, catalog, camera_indexes)}
      else
        {:error, _reason} = error -> error
        :error -> {:error, :legacy_global_catalog_migration_failed}
      end
    else
      :ok
    end
  end

  defp write_camera_indexes(%Volume{} = volume, cameras, opts) when is_map(cameras) do
    writer_id = HourIndex.writer_id_for_volume(volume)

    Enum.reduce_while(cameras, {:ok, %{}}, fn {camera_name, legacy_hours}, {:ok, acc} ->
      camera_index = camera_index_from_legacy(volume, camera_name, legacy_hours, writer_id)

      index_opts =
        opts
        |> Keyword.put(:writer_id, writer_id)
        |> Keyword.put_new(:compression_level, 0)
        |> Keyword.put_new(:clear_reader_cache, false)

      case CameraIndex.save(volume, camera_name, camera_index, index_opts) do
        {:ok, saved_index} -> {:cont, {:ok, Map.put(acc, camera_name, saved_index)}}
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :camera_index_failed}}
      end
    end)
  end

  defp camera_index_from_legacy(%Volume{id: volume_id}, camera_name, legacy_hours, writer_id) do
    hours =
      legacy_hours
      |> normalize_legacy_hours(writer_id)
      |> Map.new(fn {hour_key, placements} -> {hour_key, placements} end)

    %{
      version: 1,
      volume_id: volume_id,
      writer_id: writer_id,
      camera: camera_name,
      updated_at_unix: System.system_time(:second),
      hour_count: camera_hour_count(hours),
      segment_count: camera_segment_count(hours),
      from_unix_ms: hours_from_unix_ms(hours),
      to_unix_ms: hours_to_unix_ms(hours),
      latest_segment_unix_ms: hours_latest_segment_unix_ms(hours),
      hours: hours
    }
    |> drop_nil_values()
  end

  defp normalize_legacy_hours(legacy_hours, writer_id) when is_map(legacy_hours) do
    legacy_hours
    |> Enum.map(fn {hour_key, placements} ->
      placements =
        placements
        |> List.wrap()
        |> Enum.filter(&is_map/1)
        |> Enum.map(&normalize_legacy_placement(&1, hour_key, writer_id))

      {hour_key, placements}
    end)
    |> Enum.reject(fn {_hour_key, placements} -> placements == [] end)
  end

  defp normalize_legacy_hours(_legacy_hours, _writer_id), do: []

  defp normalize_legacy_placement(placement, hour_key, writer_id) do
    summary = Map.get(placement, :summary, %{})

    placement
    |> Map.delete(:volume_id)
    |> Map.put_new(:hour_key, hour_key)
    |> Map.put_new(:index_file, HourIndex.filename(hour_index_writer_id: writer_id))
    |> Map.put_new(:from_unix_ms, Map.get(summary, :from_unix_ms))
    |> Map.put_new(:to_unix_ms, Map.get(summary, :to_unix_ms))
    |> Map.put_new(:segment_count, Map.get(summary, :count, 0))
    |> Map.put_new(:ranges, Map.get(summary, :ranges, []))
    |> Map.put_new(:latest_segment_unix_ms, Map.get(summary, :to_unix_ms))
    |> Map.put_new(:retention_pending, false)
    |> drop_nil_values()
  end

  defp archive_legacy_catalog(legacy_path) do
    target_path = next_archive_path(legacy_path)

    case RawFileIO.rename(legacy_path, target_path) do
      :ok -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp next_archive_path(legacy_path) do
    suffix =
      DateTime.utc_now()
      |> DateTime.to_unix()
      |> Integer.to_string()

    do_next_archive_path("#{legacy_path}.migrated-#{suffix}", 0)
  end

  defp do_next_archive_path(path, 0) do
    if RawFileIO.exists?(path, source: :legacy_global_catalog_archive_exists),
      do: do_next_archive_path(path, 1),
      else: path
  end

  defp do_next_archive_path(path, attempt) do
    candidate = "#{path}.#{attempt}"

    if RawFileIO.exists?(candidate, source: :legacy_global_catalog_archive_exists),
      do: do_next_archive_path(path, attempt + 1),
      else: candidate
  end

  defp volume_index_report(%Volume{} = volume, _catalog, camera_indexes) do
    {hours, segments, retention_pending} =
      camera_indexes
      |> Map.values()
      |> Enum.reduce({0, 0, 0}, fn index, {hours, segments, retention_pending} ->
        {
          hours + Map.get(index, :hour_count, 0),
          segments + Map.get(index, :segment_count, 0),
          retention_pending + retention_pending_count(index)
        }
      end)

    %{
      volume_id: volume.id,
      cameras: map_size(camera_indexes),
      hours: hours,
      segments: segments,
      retention_pending: retention_pending
    }
  end

  defp camera_hour_count(hours) when is_map(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> length()
  end

  defp camera_segment_count(hours) when is_map(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(0, fn placement, acc ->
      acc + placement_count(placement)
    end)
  end

  defp retention_pending_count(%{hours: hours}) when is_map(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.count(&Map.get(&1, :retention_pending, false))
  end

  defp retention_pending_count(_index), do: 0

  defp hours_from_unix_ms(hours),
    do: hours |> hour_values(:from_unix_ms) |> Enum.min(fn -> nil end)

  defp hours_to_unix_ms(hours), do: hours |> hour_values(:to_unix_ms) |> Enum.max(fn -> nil end)

  defp hours_latest_segment_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&placement_latest_ms/1)
    |> Enum.filter(&(&1 > 0))
    |> Enum.max(fn -> nil end)
  end

  defp hour_values(hours, key) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&(Map.get(&1, key) || get_in(&1, [:summary, key])))
    |> Enum.filter(&is_integer/1)
  end

  defp placement_count(%{segment_count: count}) when is_integer(count), do: count
  defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
  defp placement_count(_placement), do: 0

  defp placement_latest_ms(%{latest_segment_unix_ms: unix_ms}) when is_integer(unix_ms),
    do: unix_ms

  defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms),
    do: unix_ms

  defp placement_latest_ms(_placement), do: 0

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
