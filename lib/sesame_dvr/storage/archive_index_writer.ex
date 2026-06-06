defmodule SesameDvr.Storage.ArchiveIndexWriter do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.VolumeIndex

  def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
    case upsert_hours_with_stats(volume, updates, opts) do
      {:ok, _stats} -> :ok
      {:error, _reason} = error -> error
      :error -> {:error, :archive_index_failed}
    end
  end

  def upsert_hours_with_stats(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
    updates = normalize_hour_updates(updates)

    if updates == [] do
      {:ok, empty_hierarchy_stats()}
    else
      case DiskIoScheduler.run(
             :catalog_camera_index,
             volume,
             fn ->
               CameraIndex.upsert_hours_with_stats(
                 volume,
                 updates,
                 raw_io_opts(opts, :catalog_camera_index, volume)
               )
             end,
             metrics: &camera_index_metrics/1
           ) do
        {:ok, %{indexes: camera_indexes, stats: camera_stats}} ->
          volume_started_ms = monotonic_ms()

          with {:ok, volume_stats} <- maybe_upsert_volume_index(volume, camera_indexes, opts),
               :ok <-
                 maybe_upsert_legacy_global_catalog(
                   volume,
                   updates,
                   raw_io_opts(opts, :catalog_volume_index, volume)
                 ) do
            {:ok,
             merge_hierarchy_stats(
               camera_stats,
               put_volume_index_timing(volume_stats, volume_started_ms)
             )}
          else
            {:error, _reason} = error -> error
            :error -> {:error, :archive_index_failed}
          end

        {:error, _reason} = error ->
          error

        :error ->
          {:error, :archive_index_failed}
      end
    end
  end

  def apply_retention_changes(%Volume{} = volume, deletes_by_camera, hour_updates, opts \\ [])
      when is_map(deletes_by_camera) and is_list(hour_updates) do
    deletes_by_camera = normalize_delete_hours_by_camera(deletes_by_camera)
    hour_updates = normalize_hour_updates(hour_updates)

    affected_cameras =
      deletes_by_camera
      |> Map.keys()
      |> Kernel.++(Enum.map(hour_updates, & &1.camera))
      |> Enum.uniq()

    with :ok <- apply_camera_deletes(volume, deletes_by_camera, opts),
         {:ok, upserted_camera_indexes} <- CameraIndex.upsert_hours(volume, hour_updates, opts),
         :ok <- sync_volume_index(volume, affected_cameras, upserted_camera_indexes, opts),
         :ok <-
           maybe_apply_legacy_retention_changes(
             volume,
             deletes_by_camera,
             hour_updates,
             raw_io_opts(opts, :retention_index, volume)
           ) do
      :ok
    else
      {:error, _reason} = error -> error
      :error -> {:error, :archive_index_failed}
    end
  end

  defp apply_camera_deletes(volume, deletes_by_camera, opts) do
    Enum.reduce_while(deletes_by_camera, :ok, fn {camera_name, hour_keys}, :ok ->
      case CameraIndex.delete_hours(volume, camera_name, MapSet.to_list(hour_keys), opts) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp sync_volume_index(volume, affected_cameras, upserted_camera_indexes, opts) do
    if Keyword.get(opts, :skip_volume_index, false) == true do
      :ok
    else
      affected_cameras
      |> Enum.reduce_while(:ok, fn camera_name, :ok ->
        case Map.fetch(upserted_camera_indexes, camera_name) do
          {:ok, camera_index} ->
            case VolumeIndex.upsert_cameras(volume, %{camera_name => camera_index}, opts) do
              {:ok, _volume_index} -> {:cont, :ok}
              {:error, _reason} = error -> {:halt, error}
            end

          :error ->
            case CameraIndex.load(volume, camera_name, opts) do
              {:ok, camera_index} ->
                case VolumeIndex.upsert_cameras(volume, %{camera_name => camera_index}, opts) do
                  {:ok, _volume_index} -> {:cont, :ok}
                  {:error, _reason} = error -> {:halt, error}
                end

              :error ->
                case VolumeIndex.delete_camera(volume, camera_name, opts) do
                  :ok -> {:cont, :ok}
                  {:error, _reason} = error -> {:halt, error}
                end
            end
        end
      end)
    end
  end

  defp normalize_hour_updates(updates) do
    updates
    |> List.flatten()
    |> Enum.flat_map(fn
      %{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index}
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(hour_index) ->
        [%{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index}]

      _other ->
        []
    end)
  end

  defp normalize_delete_hours_by_camera(deletes_by_camera) do
    Enum.reduce(deletes_by_camera, %{}, fn
      {camera_name, hour_keys}, acc when is_binary(camera_name) ->
        hour_key_set =
          hour_keys
          |> normalize_delete_hour_keys()
          |> Enum.filter(&is_binary/1)
          |> MapSet.new()

        if MapSet.size(hour_key_set) == 0 do
          acc
        else
          Map.put(acc, camera_name, hour_key_set)
        end

      _other, acc ->
        acc
    end)
  end

  defp normalize_delete_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
  defp normalize_delete_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
  defp normalize_delete_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
  defp normalize_delete_hour_keys(_other), do: []

  defp maybe_upsert_volume_index(volume, camera_indexes, opts) do
    if Keyword.get(opts, :skip_volume_index, false) == true do
      {:ok, %{volume_index_skipped: 1}}
    else
      DiskIoScheduler.run(
        :catalog_volume_index,
        volume,
        fn ->
          do_upsert_volume_index(
            volume,
            camera_indexes,
            opts |> volume_index_opts() |> raw_io_opts(:catalog_volume_index, volume)
          )
        end,
        metrics: &volume_index_metrics/1
      )
    end
  end

  defp do_upsert_volume_index(volume, camera_indexes, opts) do
    case VolumeIndex.upsert_cameras(volume, camera_indexes, opts) do
      {:ok, _volume_index} -> {:ok, %{volume_index_flushes: 1}}
      {:error, _reason} = error -> error
      :error -> {:error, :archive_index_failed}
    end
  end

  defp put_volume_index_timing(%{volume_index_flushes: flushes} = stats, started_ms)
       when is_integer(flushes) and flushes > 0 do
    elapsed_ms = elapsed_ms(started_ms)

    stats
    |> Map.put(:volume_index_last_ms, elapsed_ms)
    |> Map.put(:volume_index_max_ms, elapsed_ms)
    |> Map.put(:volume_index_ms_total, elapsed_ms)
  end

  defp put_volume_index_timing(stats, _started_ms), do: stats

  defp empty_hierarchy_stats do
    %{
      added_hours: 0,
      updated_hours: 0,
      upserted_hours: 0,
      camera_index_flushes: 0,
      camera_index_last_ms: 0,
      camera_index_max_ms: 0,
      camera_index_ms_total: 0,
      camera_index_load_last_ms: 0,
      camera_index_load_max_ms: 0,
      camera_index_load_ms_total: 0,
      camera_index_compact_last_ms: 0,
      camera_index_compact_max_ms: 0,
      camera_index_compact_ms_total: 0,
      camera_index_build_last_ms: 0,
      camera_index_build_max_ms: 0,
      camera_index_build_ms_total: 0,
      camera_index_encode_last_ms: 0,
      camera_index_encode_max_ms: 0,
      camera_index_encode_ms_total: 0,
      camera_index_write_last_ms: 0,
      camera_index_write_max_ms: 0,
      camera_index_write_ms_total: 0,
      camera_index_rename_last_ms: 0,
      camera_index_rename_max_ms: 0,
      camera_index_rename_ms_total: 0,
      camera_index_cache_last_ms: 0,
      camera_index_cache_max_ms: 0,
      camera_index_cache_ms_total: 0,
      volume_index_flushes: 0,
      volume_index_last_ms: 0,
      volume_index_max_ms: 0,
      volume_index_ms_total: 0,
      volume_index_skipped: 0
    }
  end

  defp merge_hierarchy_stats(left, right) do
    %{
      added_hours: sum_stat(left, right, :added_hours),
      updated_hours: sum_stat(left, right, :updated_hours),
      upserted_hours: sum_stat(left, right, :upserted_hours),
      camera_index_flushes: sum_stat(left, right, :camera_index_flushes),
      camera_index_last_ms: last_stat(left, right, :camera_index_last_ms, :camera_index_flushes),
      camera_index_max_ms: max_stat(left, right, :camera_index_max_ms),
      camera_index_ms_total: sum_stat(left, right, :camera_index_ms_total),
      volume_index_flushes: sum_stat(left, right, :volume_index_flushes),
      volume_index_last_ms: last_stat(left, right, :volume_index_last_ms, :volume_index_flushes),
      volume_index_max_ms: max_stat(left, right, :volume_index_max_ms),
      volume_index_ms_total: sum_stat(left, right, :volume_index_ms_total),
      volume_index_skipped: sum_stat(left, right, :volume_index_skipped)
    }
    |> merge_timing_stats(left, right, :camera_index_load, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_compact, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_build, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_encode, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_write, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_rename, :camera_index_flushes)
    |> merge_timing_stats(left, right, :camera_index_cache, :camera_index_flushes)
  end

  defp merge_timing_stats(acc, left, right, prefix, count_key) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"

    acc
    |> Map.put(last_key, last_stat(left, right, last_key, count_key))
    |> Map.put(max_key, max_stat(left, right, max_key))
    |> Map.put(total_key, sum_stat(left, right, total_key))
  end

  defp sum_stat(left, right, key), do: int_stat(left, key) + int_stat(right, key)

  defp max_stat(left, right, key), do: max(int_stat(left, key), int_stat(right, key))

  defp last_stat(left, right, key, count_key) do
    if int_stat(right, count_key) > 0 do
      int_stat(right, key)
    else
      int_stat(left, key)
    end
  end

  defp int_stat(stats, key) when is_map(stats) do
    case Map.get(stats, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_stat(_stats, _key), do: 0

  defp camera_index_metrics({:ok, %{stats: stats}}) when is_map(stats) do
    %{
      files: int_stat(stats, :camera_index_flushes),
      ops: int_stat(stats, :upserted_hours)
    }
  end

  defp camera_index_metrics(_result), do: %{}

  defp volume_index_metrics({:ok, stats}) when is_map(stats) do
    %{
      files: int_stat(stats, :volume_index_flushes),
      ops: int_stat(stats, :volume_index_flushes)
    }
  end

  defp volume_index_metrics(_result), do: %{}

  defp monotonic_ms, do: System.monotonic_time(:millisecond)

  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)

  defp volume_index_opts(opts) do
    case Keyword.get(opts, :volume_index_writer_id) do
      writer_id when is_binary(writer_id) and byte_size(writer_id) > 0 ->
        opts
        |> Keyword.put(:writer_id, writer_id)
        # The compact VolumeIndex writer must merge the existing shard summary
        # files on its first write; after it exists, VolumeIndex.load ignores
        # the superseded shard files. Keeping load_writer_only=true here would
        # publish only this shard's cameras and make retention think the rest of
        # the volume is empty.
        |> Keyword.put(:load_writer_only, false)

      _other ->
        opts
    end
  end

  defp raw_io_opts(opts, lane, volume) do
    opts
    |> Keyword.put_new(:io_lane, lane)
    |> Keyword.put_new(:io_volume, volume)
  end

  defp maybe_upsert_legacy_global_catalog(volume, updates, opts) do
    if legacy_global_catalog_updates_enabled?(opts) do
      case GlobalCatalog.upsert_hours(volume, updates, opts) do
        {:ok, _catalog} -> :ok
        {:error, _reason} = error -> error
        :error -> {:error, :archive_index_failed}
      end
    else
      :ok
    end
  end

  defp maybe_apply_legacy_retention_changes(volume, deletes_by_camera, hour_updates, opts) do
    if legacy_global_catalog_updates_enabled?(opts) do
      GlobalCatalog.apply_retention_changes(volume, deletes_by_camera, hour_updates, opts)
    else
      :ok
    end
  end

  defp legacy_global_catalog_updates_enabled?(opts) do
    Keyword.get(opts, :legacy_global_catalog_updates, false) == true or
      Application.get_env(:sesame_dvr, :legacy_global_catalog_hot_updates, false) == true or
      System.get_env("SESAME_DVR_LEGACY_GLOBAL_CATALOG_HOT_UPDATES") in [
        "1",
        "true",
        "TRUE",
        "yes",
        "YES"
      ]
  end
end
