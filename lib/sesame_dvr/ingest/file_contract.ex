defmodule SesameDvr.Ingest.FileContract do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ArchiveIndexWriter
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeManager

  def archive_root(%Config{} = config) do
    ArchiveStorage.segments_root(config)
  end

  def archive_camera_path(%Config{} = config, %Camera{name: camera_name}) do
    archive_camera_path(config, camera_name)
  end

  def archive_camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
    ArchiveStorage.camera_path(config, camera_name)
  end

  def producer_root(%Config{} = config, %Camera{}) do
    archive_root(config)
  end

  def producer_camera_path(%Config{} = config, %Camera{} = camera) do
    archive_camera_path(config, camera)
  end

  def archive_segment_path(%Config{} = config, %Camera{} = camera, unix_ms)
      when is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(unix_ms) do
      {:ok, Path.join(archive_camera_path(config, camera), relative)}
    end
  end

  def archive_segment_target(%Config{} = config, %Camera{name: camera_name}, unix_ms, opts \\ [])
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    with {:ok, target_parts} <- StorageLayout.archive_fmp4_target_parts_for_unix_ms(unix_ms),
         {:ok, %Volume{} = volume} <- write_volume(config, camera_name, opts) do
      archive_segment_target_for_volume(camera_name, unix_ms, volume, target_parts, opts)
    else
      {:error, _reason} = error -> error
      _other -> {:error, :archive_target_failed}
    end
  end

  defp archive_segment_target_for_volume(
         camera_name,
         unix_ms,
         %Volume{} = volume,
         %{relative: relative, hour_key: hour_key, filename: filename},
         opts
       ) do
    hour_path =
      volume
      |> ArchiveStorage.camera_path(camera_name)
      |> Path.join(hour_key)

    segment_path = Path.join(hour_path, filename)

    {:ok,
     %{
       layout: :archive_fmp4,
       volume_id: volume.id,
       volume: volume,
       camera: camera_name,
       unix_ms: unix_ms,
       relative: relative,
       hour_key: hour_key,
       hour_path: hour_path,
       segment_path: segment_path,
       tmp_path: tmp_path(hour_path, filename, opts),
       preview_dir: ArchiveStorage.preview_dir_for_hour(hour_path)
     }}
  end

  def commit_archive_segment(target, opts \\ []) when is_map(target) do
    # Archive media bytes are intentionally not scheduled from BEAM: this path is
    # used by the native ingest bridge and tests, and segment-level pressure is
    # recorded after commit instead of adding per-packet scheduler calls.
    with :ok <- ensure_target_directory(target),
         :ok <- ensure_target_absent(target),
         :ok <- RawFileIO.rename(target.tmp_path, target.segment_path),
         :ok <- record_committed_archive_segment(target),
         :ok <- maybe_register_archive_segment(target, opts) do
      {:ok, target}
    else
      {:error, _reason} = error -> error
    end
  end

  defp record_committed_archive_segment(%{
         camera: camera_name,
         segment_path: path,
         unix_ms: unix_ms
       })
       when is_binary(camera_name) and is_binary(path) do
    DiskFlowMetrics.record_archive_segment(camera_name, path, unix_ms)
  end

  defp record_committed_archive_segment(_target), do: :ok

  def write_archive_segment(target, data, opts \\ []) when is_map(target) do
    with :ok <- ensure_target_directory(target),
         :ok <- RawFileIO.write(target.tmp_path, data),
         {:ok, _target} = ok <- commit_archive_segment(target, opts) do
      ok
    else
      {:error, _reason} = error ->
        _ = File.rm(target.tmp_path)
        error
    end
  end

  def copy_archive_segment(target, source_path, opts \\ [])
      when is_map(target) and is_binary(source_path) do
    with :ok <- ensure_target_directory(target),
         :ok <- ensure_target_absent(target),
         :ok <- File.cp(source_path, target.tmp_path),
         {:ok, _target} = ok <- commit_archive_segment(target, opts) do
      ok
    else
      {:error, _reason} = error ->
        _ = File.rm(target.tmp_path)
        error
    end
  end

  def move_archive_segment(target, source_path, opts \\ [])
      when is_map(target) and is_binary(source_path) do
    with :ok <- ensure_target_directory(target),
         :ok <- ensure_target_absent(target),
         {:ok, _staged} <- stage_archive_source(source_path, target.tmp_path),
         {:ok, _target} = ok <- commit_archive_segment(target, opts) do
      ok
    else
      {:error, _reason} = error ->
        cleanup_failed_stage(source_path, target.tmp_path)
        error
    end
  end

  def register_archive_segment(%{volume: %Volume{}} = target, opts \\ []) do
    register_archive_segments([{target, opts}], opts)
  end

  def register_archive_segments(registrations, opts \\ []) when is_list(registrations) do
    grouped =
      registrations
      |> Enum.map(&normalize_archive_registration(&1, opts))
      |> Enum.group_by(fn %{target: target} ->
        {target.volume_id, target.camera, target.hour_key, target.hour_path}
      end)

    with {:ok, catalog_updates} <- register_archive_segment_groups(grouped) do
      if Keyword.get(opts, :defer_global_catalog, false),
        do: {:ok, catalog_updates},
        else: flush_archive_catalog_updates(catalog_updates)
    end
  end

  def flush_archive_catalog_updates(catalog_updates) when is_list(catalog_updates) do
    case flush_archive_catalog_updates_with_stats(catalog_updates) do
      {:ok, _stats} -> :ok
      {:error, _reason} = error -> error
      :error -> :error
    end
  end

  def flush_archive_catalog_updates_with_stats(catalog_updates) when is_list(catalog_updates) do
    upsert_archive_hierarchy_indexes(catalog_updates)
  end

  defp register_archive_segment_groups(grouped) when is_map(grouped) do
    Enum.reduce_while(grouped, {:ok, []}, fn {_key, registrations}, {:ok, catalog_updates} ->
      case register_archive_segment_group(registrations) do
        {:ok, catalog_update} -> {:cont, {:ok, [catalog_update | catalog_updates]}}
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :archive_index_failed}}
      end
    end)
  end

  defp upsert_archive_hierarchy_indexes(catalog_updates) when is_list(catalog_updates) do
    catalog_updates
    |> Enum.reverse()
    |> Enum.group_by(fn %{target: target} ->
      {target.volume_id, target.volume.root}
    end)
    |> Enum.reduce_while({:ok, empty_archive_hierarchy_stats()}, fn {_volume_key, updates},
                                                                    {:ok, acc_stats} ->
      [%{target: %{volume: %Volume{} = volume}} | _] = updates

      hour_updates =
        Enum.map(updates, fn %{target: target, hour_index: hour_index} ->
          %{
            camera: target.camera,
            hour_key: target.hour_key,
            hour_path: target.hour_path,
            hour_index: hour_index
          }
        end)

      opts =
        updates
        |> List.first()
        |> Map.get(:opts, [])

      case ArchiveIndexWriter.upsert_hours_with_stats(volume, hour_updates, opts) do
        {:ok, stats} -> {:cont, {:ok, merge_archive_hierarchy_stats(acc_stats, stats)}}
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :archive_index_failed}}
      end
    end)
  end

  defp empty_archive_hierarchy_stats do
    %{
      added_hours: 0,
      updated_hours: 0,
      upserted_hours: 0,
      camera_index_flushes: 0,
      camera_index_last_ms: 0,
      camera_index_max_ms: 0,
      camera_index_ms_total: 0,
      volume_index_flushes: 0,
      volume_index_last_ms: 0,
      volume_index_max_ms: 0,
      volume_index_ms_total: 0,
      volume_index_skipped: 0
    }
  end

  defp merge_archive_hierarchy_stats(left, right) do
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

  defp register_archive_segment_group(
         [%{target: %{volume: %Volume{} = volume} = target} | _] =
           registrations
       ) do
    opts = index_opts(registrations)
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    segment_metadata = Enum.map(registrations, & &1.segment_metadata)

    index_opts =
      opts
      |> Keyword.put_new(:assume_index_dir_exists, true)
      |> Keyword.put_new(:cache_loaded_index, true)
      |> Keyword.put_new(:compression_level, 0)
      |> Keyword.put_new(:clear_reader_cache, false)
      |> Keyword.put_new(:fingerprint_dir_stat, false)
      |> Keyword.put_new(:fingerprint_samples, false)
      |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))
      |> Keyword.put_new(:io_lane, :archive_index_hour)
      |> Keyword.put_new(:io_volume, volume)
      |> Keyword.put_new(:load_writer_only, true)
      |> Keyword.put(:segment_duration, segment_duration)
      |> Keyword.put_new(:validate_loaded_placements, false)
      |> Keyword.put_new(:validate_loaded_segments, false)

    with {:ok, hour_index} <-
           DiskIoScheduler.run(
             :archive_index_hour,
             volume,
             fn ->
               HourIndex.upsert_segments(
                 target.camera,
                 target.hour_key,
                 target.hour_path,
                 segment_metadata,
                 index_opts
               )
             end,
             metrics: %{files: 1, ops: length(segment_metadata)}
           ) do
      HourIndexCache.put_latest(
        volume.id,
        target.hour_path,
        hour_index,
        index_opts
      )

      {:ok, %{target: target, hour_index: catalog_hour_index(hour_index), opts: index_opts}}
    else
      {:error, _reason} = error -> error
      :error -> {:error, :archive_index_failed}
    end
  end

  defp catalog_hour_index(hour_index) when is_map(hour_index) do
    # The durable hour index keeps the full segment list on disk. The hierarchy
    # queue only needs summary/generation to update CameraIndex/VolumeIndex; if
    # we enqueue all segments for every 4-second append, 800-1000 streams keep
    # thousands of large current-hour maps on BEAM heaps between catalog flushes.
    Map.take(hour_index, [:generation, :summary, :folder_fingerprint])
  end

  defp index_opts([registration | _registrations]) do
    registration.opts
  end

  defp normalize_archive_registration({target, target_opts}, opts)
       when is_map(target) and is_list(target_opts) do
    opts = Keyword.merge(opts, target_opts)

    %{
      target: target,
      opts: opts,
      segment_metadata: segment_metadata(target, opts)
    }
  end

  defp normalize_archive_registration(target, opts) when is_map(target) do
    normalize_archive_registration({target, []}, opts)
  end

  defp maybe_register_archive_segment(target, opts) do
    if Keyword.get(opts, :register_index, true) do
      register_archive_segment(target, opts)
    else
      :ok
    end
  end

  defp segment_metadata(target, opts) do
    metadata =
      case Keyword.get(opts, :segment_metadata, %{}) do
        metadata when is_map(metadata) -> metadata
        _other -> %{}
      end

    Map.merge(metadata, %{
      filename: Path.basename(target.segment_path),
      path: target.segment_path,
      unix_ms: target.unix_ms,
      layout: target.layout
    })
    |> maybe_put_self_initializing_mp4_info(target)
  end

  defp maybe_put_self_initializing_mp4_info(%{layout: :archive_fmp4} = metadata, %{
         segment_path: segment_path
       })
       when is_binary(segment_path) do
    if self_initializing_mp4_info_present?(metadata) do
      metadata
    else
      case MP4SegmentInfo.for_file(segment_path) do
        {:ok, info} ->
          metadata
          |> Map.put(:init_byterange, info.init)
          |> Map.put(:segment_byterange, info.media)
          |> maybe_put_mp4_info(:init_signature, Map.get(info, :init_signature))
          |> maybe_put_mp4_info(:base_decode_time, Map.get(info, :base_decode_time))
          |> maybe_put_mp4_duration(info)

        {:error, _reason} ->
          metadata
      end
    end
  end

  defp maybe_put_self_initializing_mp4_info(metadata, _target), do: metadata

  defp self_initializing_mp4_info_present?(%{
         init_byterange: init_byterange,
         segment_byterange: segment_byterange
       })
       when is_map(init_byterange) and is_map(segment_byterange),
       do: true

  defp self_initializing_mp4_info_present?(_metadata), do: false

  defp maybe_put_mp4_info(metadata, _key, nil), do: metadata

  defp maybe_put_mp4_info(metadata, key, value), do: Map.put(metadata, key, value)

  defp maybe_put_mp4_duration(metadata, %{duration: duration})
       when is_number(duration) and duration > 0 do
    metadata
    |> Map.put_new(:duration, duration)
    |> Map.put(:duration_exact, true)
  end

  defp maybe_put_mp4_duration(metadata, _info), do: metadata

  defp write_volume(%Config{} = config, camera_name, opts) do
    cond do
      match?(%Volume{}, Keyword.get(opts, :volume)) ->
        {:ok, Keyword.fetch!(opts, :volume)}

      selector = Keyword.get(opts, :volume_selector) ->
        normalize_volume_result(selector.(config, camera_name))

      multi_volume?(config) ->
        config |> select_runtime_volume(camera_name, opts) |> normalize_volume_result()

      true ->
        normalize_volume_result(ArchiveStorage.default_write_volume(config))
    end
  end

  defp select_runtime_volume(config, camera_name, opts) do
    VolumeManager.select_volume(config, camera_name, opts)
  end

  defp normalize_volume_result(%Volume{} = volume), do: {:ok, volume}
  defp normalize_volume_result({:ok, %Volume{} = volume}), do: {:ok, volume}
  defp normalize_volume_result({:ok, %Volume{} = volume, _status}), do: {:ok, volume}
  defp normalize_volume_result({:error, _reason} = error), do: error
  defp normalize_volume_result(nil), do: {:error, :no_writable_volume}
  defp normalize_volume_result(_other), do: {:error, :no_writable_volume}

  defp multi_volume?(%Config{} = config) do
    Config.storage(config).mode == "multi_volume"
  end

  defp ensure_target_directory(%{segment_path: segment_path}) when is_binary(segment_path) do
    File.mkdir_p(Path.dirname(segment_path))
  end

  defp ensure_target_absent(%{segment_path: segment_path}) when is_binary(segment_path) do
    case RawFileIO.stat(segment_path) do
      {:ok, _stat} -> {:error, :target_exists}
      {:error, :enoent} -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp tmp_path(hour_path, filename, opts) do
    suffix =
      Keyword.get_lazy(opts, :tmp_suffix, fn ->
        "#{System.os_time(:nanosecond)}-#{System.unique_integer([:positive])}"
      end)

    Path.join(hour_path, ".#{filename}.#{suffix}.tmp")
  end

  defp stage_archive_source(source_path, tmp_path) do
    case RawFileIO.rename(source_path, tmp_path) do
      :ok ->
        {:ok, :moved}

      {:error, reason} when reason in [:exdev, :eacces, :eperm] ->
        with :ok <- File.cp(source_path, tmp_path) do
          {:ok, :copied}
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp cleanup_failed_stage(source_path, tmp_path) do
    if File.exists?(tmp_path) and not File.exists?(source_path) do
      _ = RawFileIO.rename(tmp_path, source_path)
    end

    _ = File.rm(tmp_path)
    :ok
  end
end
