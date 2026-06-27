defmodule SesameDvr.Ingest.FileContract do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeManager

  @hidx_actual_ingest_read_ttl_ms 5 * 60 * 1_000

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

  def archive_segment_target(
        %Config{} = config,
        %Camera{name: camera_name} = camera,
        unix_ms,
        opts \\ []
      )
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    opts = maybe_put_live_buffer_volume(config, camera, opts)

    with {:ok, target_parts} <- StorageLayout.archive_fmp4_target_parts_for_unix_ms(unix_ms),
         {:ok, %Volume{} = volume} <- write_volume(config, camera_name, opts) do
      archive_segment_target_for_volume(
        :archive_fmp4,
        camera_name,
        unix_ms,
        volume,
        target_parts,
        opts
      )
    else
      {:error, _reason} = error -> error
      _other -> {:error, :archive_target_failed}
    end
  end

  def hls_passthrough_segment_target(
        %Config{} = config,
        %Camera{name: camera_name} = camera,
        unix_ms,
        opts \\ []
      )
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    opts = maybe_put_live_buffer_volume(config, camera, opts)

    with {:ok, target_parts} <- StorageLayout.hls_passthrough_target_parts_for_unix_ms(unix_ms),
         {:ok, %Volume{} = volume} <- write_volume(config, camera_name, opts) do
      archive_segment_target_for_volume(
        :hls_passthrough,
        camera_name,
        unix_ms,
        volume,
        target_parts,
        opts
      )
    else
      {:error, _reason} = error -> error
      _other -> {:error, :archive_target_failed}
    end
  end

  defp maybe_put_live_buffer_volume(
         %Config{} = config,
         %Camera{archive_enabled: false} = camera,
         opts
       ) do
    cond do
      Camera.static_image?(camera) ->
        opts

      LiveBuffer.memory_mode?() ->
        Keyword.put(opts, :volume, LiveBuffer.memory_volume(config))

      match?(%Volume{id: id} when is_binary(id), Keyword.get(opts, :volume)) and
          LiveBuffer.disk_volume?(Keyword.fetch!(opts, :volume).id) ->
        opts

      true ->
        case live_buffer_base_volume(config, camera, opts) do
          {:ok, %Volume{} = volume} -> Keyword.put(opts, :volume, LiveBuffer.disk_volume(volume))
          {:error, _reason} -> opts
        end
    end
  end

  defp maybe_put_live_buffer_volume(_config, _camera, opts), do: opts

  defp live_buffer_base_volume(%Config{} = config, %Camera{} = camera, opts) do
    case Keyword.get(opts, :volume) do
      %Volume{} = volume -> {:ok, volume}
      _other -> write_volume(config, camera.name, opts)
    end
  end

  defp live_buffer_base_volume(_config, _camera, opts) do
    case Keyword.get(opts, :volume) do
      %Volume{} = volume -> {:ok, volume}
      _other -> :error
    end
  end

  defp archive_segment_target_for_volume(
         layout,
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
       layout: layout,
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
    with :ok <- ensure_target_directory(target, :archive_segment_commit_mkdir),
         :ok <-
           RawFileIO.rename_noreplace(target.tmp_path, target.segment_path,
             source: :archive_segment_commit_rename
           ),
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
    with :ok <- ensure_target_directory(target, :archive_segment_tmp_mkdir),
         :ok <- RawFileIO.write(target.tmp_path, data, source: :archive_segment_tmp_write),
         {:ok, _target} = ok <- commit_archive_segment(target, opts) do
      ok
    else
      {:error, _reason} = error ->
        _ = File.rm(target.tmp_path)
        error
    end
  end

  def write_archive_segment_direct(target, data, opts \\ [])
      when is_map(target) and is_binary(data) do
    with :ok <- ensure_target_directory(target, :archive_segment_direct_mkdir),
         :ok <- ensure_target_absent(target, :archive_segment_direct_absent_check),
         :ok <-
           RawFileIO.write(
             target.segment_path,
             data,
             raw_io_opts(opts, :archive_segment_direct_write)
           ),
         :ok <- record_committed_archive_segment(target),
         :ok <- maybe_register_archive_segment(target, opts) do
      {:ok, target}
    else
      {:error, _reason} = error -> error
    end
  end

  def copy_archive_segment(target, source_path, opts \\ [])
      when is_map(target) and is_binary(source_path) do
    with :ok <- ensure_target_directory(target, :archive_segment_copy_mkdir),
         :ok <- ensure_target_absent(target, :archive_segment_copy_absent_check),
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
    with :ok <- ensure_target_directory(target, :archive_segment_move_mkdir),
         :ok <- ensure_target_absent(target, :archive_segment_move_absent_check),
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
    {:ok, _stats} = flush_archive_catalog_updates_with_stats(catalog_updates)
    :ok
  end

  def flush_archive_catalog_updates_with_stats(catalog_updates) when is_list(catalog_updates) do
    {:ok, archive_hierarchy_cache_stats(catalog_updates)}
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
      volume_index_skipped: 0,
      cache_updated_cameras: 0,
      cache_updated_hours: 0,
      materializer_enqueued_cameras: 0,
      materializer_enqueued_hours: 0
    }
  end

  defp archive_hierarchy_cache_stats(catalog_updates) when is_list(catalog_updates) do
    camera_count =
      catalog_updates
      |> Enum.map(&catalog_update_camera_key/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> length()

    %{
      empty_archive_hierarchy_stats()
      | upserted_hours: length(catalog_updates),
        cache_updated_cameras: camera_count,
        cache_updated_hours: length(catalog_updates)
    }
  end

  defp catalog_update_camera_key(%{target: %{volume_id: volume_id, camera: camera}})
       when is_binary(volume_id) and is_binary(camera),
       do: {volume_id, camera}

  defp catalog_update_camera_key(_update), do: nil

  defp register_archive_segment_groups(grouped) when is_map(grouped) do
    Enum.reduce_while(grouped, {:ok, []}, fn {_key, registrations}, {:ok, catalog_updates} ->
      case register_archive_segment_group(registrations) do
        {:ok, catalog_update} -> {:cont, {:ok, [catalog_update | catalog_updates]}}
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :archive_index_failed}}
      end
    end)
  end

  defp register_archive_segment_group(
         [%{target: %{volume: %Volume{} = volume} = target} | _] =
           registrations
       ) do
    opts = index_opts(registrations)
    segment_duration = Keyword.get(opts, :segment_duration, 4)

    index_opts =
      opts
      |> Keyword.put_new(:assume_index_dir_exists, true)
      |> Keyword.put_new(:cache_loaded_index, true)
      |> Keyword.put_new(:compression_level, 0)
      |> Keyword.put_new(:clear_reader_cache, false)
      |> Keyword.put_new(:fast_summary_append, true)
      |> Keyword.put_new(:fingerprint_dir_stat, false)
      |> Keyword.put_new(:fingerprint_samples, false)
      |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))
      |> Keyword.put_new(:io_lane, :archive_index_hour)
      |> Keyword.put_new(:io_volume, volume)
      |> Keyword.put_new(:load_writer_only, true)
      |> Keyword.put(:segment_duration, segment_duration)
      |> Keyword.put_new(:validate_loaded_placements, false)
      |> Keyword.put_new(:validate_loaded_segments, false)

    mark_actual_segments_committed(registrations)

    with {:ok, hour_index} <-
           native_or_actual_hour_index(target, registrations, index_opts) do
      index_opts = maybe_put_native_cidx_already_enqueued(index_opts, hour_index)

      {:ok, %{target: target, hour_index: catalog_hour_index(hour_index), opts: index_opts}}
    else
      {:error, _reason} = error -> error
      :error -> {:error, :archive_index_failed}
    end
  end

  defp native_or_actual_hour_index(target, registrations, index_opts) do
    case native_hour_index_for_registrations(registrations, target) do
      {:ok, hour_index} ->
        HourIndex.invalidate_writer_cache(target.hour_path, index_opts)
        ack_native_hidx_materialized(target, hour_index)
        {:ok, hour_index}

      :fallback ->
        actual_hour_index_from_state(target)
    end
  end

  defp actual_hour_index_from_state(%{
         volume: %Volume{} = volume,
         camera: camera,
         hour_key: hour_key,
         hour_path: hour_path
       })
       when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    case ActualIndexState.hidx_hour_snapshot(
           volume,
           camera,
           hour_key,
           hour_path,
           hidx_actual_ttl_ms: @hidx_actual_ingest_read_ttl_ms
         ) do
      {:ok, %{hour_index: hour_index}} when is_map(hour_index) -> {:ok, hour_index}
      {:deleted, _info} -> {:error, :actual_hour_deleted}
      _other -> {:error, :native_actual_hour_index_missing}
    end
  end

  defp actual_hour_index_from_state(_target), do: {:error, :native_actual_hour_index_missing}

  defp mark_actual_segments_committed(registrations) when is_list(registrations) do
    Enum.each(registrations, fn
      %{target: %{volume: %Volume{} = volume} = target, segment_metadata: metadata} ->
        metadata =
          metadata
          |> Map.put_new(:unix_ms, Map.get(target, :unix_ms))
          |> Map.put_new(:duration, Map.get(target, :duration))

        ActualIndexState.segment_committed(
          volume,
          target.camera,
          target.hour_key,
          target.hour_path,
          target.segment_path,
          metadata,
          loaded_from: :ingest
        )

      _other ->
        :ok
    end)
  end

  defp native_hour_index_for_registrations(registrations, target) do
    native_indexes =
      registrations
      |> Enum.map(&get_in(&1, [:segment_metadata, :native_hour_index]))
      |> Enum.filter(&is_map/1)
      |> Enum.map(&normalize_native_hour_index/1)
      |> Enum.filter(&valid_native_hour_index?(&1, target))

    if length(native_indexes) == length(registrations) and native_indexes != [] do
      {:ok, Enum.max_by(native_indexes, &Map.get(&1, :generation, 0))}
    else
      :fallback
    end
  end

  defp normalize_native_hour_index(index) when is_map(index) do
    summary =
      index
      |> map_get(:summary, %{})
      |> normalize_native_summary()

    %{
      version: map_get(index, :version, 1),
      camera: map_get(index, :camera),
      hour_key: map_get(index, :hour_key),
      layout: normalize_native_layout(map_get(index, :layout)),
      generation: map_get(index, :generation),
      created_at_unix: map_get(index, :created_at_unix),
      updated_at_unix: map_get(index, :updated_at_unix),
      native_hidx_header: map_get(index, :native_hidx_header),
      native_cidx_enqueued?: map_get(index, :native_cidx_enqueued) == true,
      folder_fingerprint: normalize_native_fingerprint(map_get(index, :folder_fingerprint, %{})),
      summary: summary
    }
  end

  defp maybe_put_native_cidx_already_enqueued(opts, %{native_cidx_enqueued?: true}),
    do: Keyword.put(opts, :native_cidx_already_enqueued, true)

  defp maybe_put_native_cidx_already_enqueued(opts, _hour_index), do: opts

  defp ack_native_hidx_materialized(
         %{volume: %Volume{} = volume, camera: camera, hour_key: hour_key},
         %{generation: generation} = hour_index
       )
       when is_binary(camera) and is_binary(hour_key) and is_integer(generation) and
              generation > 0 do
    ActualIndexState.hidx_ack_materialized(
      volume.id,
      camera,
      hour_key,
      generation,
      Map.get(hour_index, :native_hidx_header)
    )

    :ok
  end

  defp ack_native_hidx_materialized(_target, _hour_index), do: :ok

  defp normalize_native_summary(summary) when is_map(summary) do
    %{
      count: map_get(summary, :count, 0),
      from_unix_ms: map_get(summary, :from_unix_ms),
      to_unix_ms: map_get(summary, :to_unix_ms),
      ranges:
        summary
        |> map_get(:ranges, [])
        |> normalize_native_ranges(),
      bytes: map_get(summary, :bytes, 0)
    }
  end

  defp normalize_native_summary(_summary),
    do: %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}

  defp normalize_native_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      %{from: from, duration: duration}
      when is_integer(from) and is_number(duration) and duration > 0 ->
        [%{from: from, duration: duration}]

      %{"from" => from, "duration" => duration}
      when is_integer(from) and is_number(duration) and duration > 0 ->
        [%{from: from, duration: duration}]

      _other ->
        []
    end)
  end

  defp normalize_native_ranges(_ranges), do: []

  defp normalize_native_fingerprint(fingerprint) when is_map(fingerprint) do
    %{
      mtime: map_get(fingerprint, :mtime),
      size: map_get(fingerprint, :size),
      file_count: map_get(fingerprint, :file_count, 0),
      samples: map_get(fingerprint, :samples, [])
    }
  end

  defp normalize_native_fingerprint(_fingerprint),
    do: %{mtime: nil, size: nil, file_count: 0, samples: []}

  defp normalize_native_layout(:archive_fmp4), do: :archive_fmp4
  defp normalize_native_layout("archive_fmp4"), do: :archive_fmp4
  defp normalize_native_layout(_layout), do: nil

  defp valid_native_hour_index?(hour_index, target) do
    hour_index.camera == target.camera and
      hour_index.hour_key == target.hour_key and
      is_integer(hour_index.generation) and
      is_map(hour_index.summary)
  end

  defp map_get(map, key, default \\ nil) when is_map(map) and is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key), default))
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
          |> maybe_put_mp4_info(:fragment_count, Map.get(info, :fragment_count))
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

  defp ensure_target_directory(%{segment_path: segment_path}, source)
       when is_binary(segment_path) do
    RawFileIO.mkdir_p(Path.dirname(segment_path), source: source)
  end

  defp ensure_target_absent(%{segment_path: segment_path}, source)
       when is_binary(segment_path) do
    case RawFileIO.stat_optional(segment_path, source: source) do
      {:ok, _stat} -> {:error, :target_exists}
      :missing -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp raw_io_opts(opts, source) do
    opts
    |> Keyword.put_new(:source, source)
  end

  defp tmp_path(hour_path, filename, opts) do
    suffix =
      Keyword.get_lazy(opts, :tmp_suffix, fn ->
        "#{System.os_time(:nanosecond)}-#{System.unique_integer([:positive])}"
      end)

    Path.join(hour_path, ".#{filename}.#{suffix}.tmp")
  end

  defp stage_archive_source(source_path, tmp_path) do
    case RawFileIO.rename(source_path, tmp_path, source: :archive_stage_source_rename) do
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
    if RawFileIO.exists?(tmp_path, source: :archive_stage_cleanup_tmp_exists) and
         not RawFileIO.exists?(source_path, source: :archive_stage_cleanup_source_exists) do
      _ = RawFileIO.rename(tmp_path, source_path, source: :archive_stage_cleanup_restore)
    end

    _ = RawFileIO.rm(tmp_path, source: :archive_stage_cleanup_tmp_rm)
    :ok
  end
end
