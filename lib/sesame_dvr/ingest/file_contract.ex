defmodule SesameDvr.Ingest.FileContract do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ArchiveIndexWriter
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeManager

  @wal_catalog_bypass_env "SESAME_DVR_INDEX_WAL_CATALOG_BYPASS"
  @wal_ingest_append_env "SESAME_DVR_INDEX_WAL_INGEST_APPEND"
  @wal_ingest_index_env "SESAME_DVR_INDEX_WAL_INGEST_INDEX"
  @wal_enabled_env "SESAME_DVR_INDEX_WAL_ENABLED"
  @wal_compactor_enabled_env "SESAME_DVR_INDEX_WAL_COMPACTOR_ENABLED"
  @wal_read_overlay_env "SESAME_DVR_INDEX_WAL_READ_OVERLAY"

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
      cond do
        Keyword.get(opts, :defer_global_catalog, false) ->
          {:ok, catalog_updates}

        wal_catalog_bypass_enabled?(opts) ->
          :ok

        true ->
          flush_archive_catalog_updates(catalog_updates)
      end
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
    %{added_hours: 0, updated_hours: 0, upserted_hours: 0}
  end

  defp merge_archive_hierarchy_stats(left, right) do
    %{
      added_hours: Map.get(left, :added_hours, 0) + Map.get(right, :added_hours, 0),
      updated_hours: Map.get(left, :updated_hours, 0) + Map.get(right, :updated_hours, 0),
      upserted_hours: Map.get(left, :upserted_hours, 0) + Map.get(right, :upserted_hours, 0)
    }
  end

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
      |> Keyword.put_new(:load_writer_only, true)
      |> Keyword.put(:segment_duration, segment_duration)
      |> Keyword.put_new(:validate_loaded_placements, false)
      |> Keyword.put_new(:validate_loaded_segments, false)

    case archive_segment_index_mode(index_opts) do
      :wal_only ->
        register_archive_segment_group_wal_only(volume, target, segment_metadata, index_opts)

      :snapshot ->
        with {:ok, hour_index} <-
               HourIndex.upsert_segments(
                 target.camera,
                 target.hour_key,
                 target.hour_path,
                 segment_metadata,
                 index_opts
               ),
             :ok <-
               mirror_archive_segment_wal(
                 volume,
                 target,
                 segment_metadata,
                 hour_index,
                 index_opts
               ) do
          {:ok, %{target: target, hour_index: catalog_hour_index(hour_index), opts: index_opts}}
        else
          {:error, _reason} = error -> error
          :error -> {:error, :archive_index_failed}
        end
    end
  end

  defp register_archive_segment_group_wal_only(volume, target, segment_metadata, opts) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    generation = generation_now()

    with :ok <- append_archive_segment_wal(volume, target, segment_metadata, generation, opts) do
      hour_index =
        wal_only_catalog_hour_index(target, segment_metadata, generation, segment_duration)

      {:ok, %{target: target, hour_index: catalog_hour_index(hour_index), opts: opts}}
    end
  end

  defp catalog_hour_index(hour_index) when is_map(hour_index) do
    # The durable hour index keeps the full segment list on disk. The hierarchy
    # queue only needs summary/generation to update CameraIndex/VolumeIndex; if
    # we enqueue all segments for every 4-second append, 800-1000 streams keep
    # thousands of large current-hour maps on BEAM heaps between catalog flushes.
    Map.take(hour_index, [:generation, :summary, :folder_fingerprint])
  end

  defp mirror_archive_segment_wal(%Volume{} = volume, target, segment_metadata, hour_index, opts) do
    generation = Map.get(hour_index, :generation, 0)

    mutations =
      segment_metadata
      |> Enum.flat_map(&archive_segment_added_wal_mutation(volume, target, &1, generation))
      |> Kernel.++([archive_hour_summary_wal_mutation(volume, target, hour_index, generation)])

    append_archive_segment_wal_mutations(mutations, opts)
  end

  defp append_archive_segment_wal(%Volume{} = volume, target, segment_metadata, generation, opts) do
    mutations =
      Enum.flat_map(
        segment_metadata,
        &archive_segment_added_wal_mutation(volume, target, &1, generation)
      )

    append_archive_segment_wal_mutations(mutations, opts)
  end

  defp append_archive_segment_wal_mutations(mutations, opts) do
    case archive_segment_wal_append_mode(opts) do
      :required ->
        case IndexWal.append_required(mutations, index_wal_append_opts(opts)) do
          {:ok, _result} -> :ok
          {:error, _reason} = error -> error
        end

      :best_effort ->
        IndexWal.append_best_effort(mutations, index_wal_append_opts(opts))

      :disabled ->
        :ok
    end
  end

  defp archive_segment_added_wal_mutation(%Volume{} = volume, target, metadata, generation)
       when is_map(metadata) do
    filename = Map.get(metadata, :filename) || metadata["filename"]
    unix_ms = Map.get(metadata, :unix_ms) || metadata["unix_ms"] || Map.get(target, :unix_ms)

    if is_binary(filename) do
      [
        %{
          type: :segment_added,
          volume_id: volume.id,
          camera_name: target.camera,
          hour_key: target.hour_key,
          filename: filename,
          generation: generation,
          unix_ms: unix_ms,
          segment: metadata,
          metadata: %{
            source: :ingest,
            hour_path: target.hour_path,
            volume_root: volume.root
          }
        }
      ]
    else
      []
    end
  end

  defp archive_segment_added_wal_mutation(_volume, _target, _metadata, _generation), do: []

  defp archive_hour_summary_wal_mutation(%Volume{} = volume, target, hour_index, generation) do
    %{
      type: :hour_summary_upsert,
      volume_id: volume.id,
      camera_name: target.camera,
      hour_key: target.hour_key,
      generation: generation,
      summary: Map.get(hour_index, :summary, %{}),
      metadata: %{
        source: :ingest,
        hour_path: target.hour_path,
        volume_root: volume.root,
        folder_fingerprint: Map.get(hour_index, :folder_fingerprint)
      }
    }
  end

  defp wal_only_catalog_hour_index(target, segment_metadata, generation, segment_duration) do
    segments =
      segment_metadata
      |> Enum.map(
        &Map.put_new(&1, :unix, div(Map.get(&1, :unix_ms, Map.get(target, :unix_ms)), 1_000))
      )
      |> Enum.sort_by(fn segment ->
        {Map.get(segment, :unix_ms, 0), Map.get(segment, :filename, "")}
      end)

    %{
      camera: target.camera,
      hour_key: target.hour_key,
      generation: generation,
      folder_fingerprint: nil,
      summary: wal_only_summary(target.hour_key, segments, segment_duration),
      segments: segments
    }
  end

  defp wal_only_summary(_hour_key, [], _segment_duration) do
    %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}
  end

  defp wal_only_summary(hour_key, segments, segment_duration) do
    entries = Enum.map(segments, &wal_only_segment_entry(hour_key, &1))

    %{
      count: length(segments),
      from_unix_ms: segments |> List.first() |> Map.get(:unix_ms),
      to_unix_ms: segments |> List.last() |> Map.get(:unix_ms),
      ranges: RangeBuilder.from_entries(entries, segment_duration) || [],
      bytes: wal_only_segments_bytes(segments)
    }
  end

  defp wal_only_segment_entry(hour_key, segment) do
    %{
      relative: Path.join(hour_key, Map.fetch!(segment, :filename)),
      unix: Map.get(segment, :unix),
      unix_ms: Map.get(segment, :unix_ms),
      hour_key: hour_key,
      duration: Map.get(segment, :duration),
      layout: Map.get(segment, :layout),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time)
    }
    |> drop_nil_values()
  end

  defp wal_only_segments_bytes(segments) do
    Enum.reduce(segments, 0, fn segment, acc ->
      case Map.get(segment, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _missing -> acc
      end
    end)
  end

  defp archive_segment_wal_append_mode(opts) do
    configured = Keyword.get(opts, :index_wal_append, System.get_env(@wal_ingest_append_env))

    case normalize_wal_append_mode(configured, :default) do
      :default ->
        default_archive_segment_wal_append_mode(opts)

      mode ->
        mode
    end
  end

  defp default_archive_segment_wal_append_mode(opts) do
    case archive_segment_index_mode(opts) do
      :wal_only ->
        :required

      :snapshot ->
        if wal_catalog_bypass_auto?(opts), do: :disabled, else: :best_effort
    end
  end

  defp normalize_wal_append_mode(value, _default)
       when value in [true, :required, "required", "sync", "strict"],
       do: :required

  defp normalize_wal_append_mode(value, _default)
       when value in [:best_effort, "best_effort", "best-effort", "mirror"],
       do: :best_effort

  defp normalize_wal_append_mode(value, _default)
       when value in [false, :disabled, :off, "0", "false", "off", "disabled", "none"],
       do: :disabled

  defp normalize_wal_append_mode(value, _default)
       when value in [nil, :default, "default", "auto"],
       do: :default

  defp normalize_wal_append_mode(_value, default), do: default

  defp archive_segment_index_mode(opts) do
    opts
    |> Keyword.get(:index_wal_ingest_index, System.get_env(@wal_ingest_index_env))
    |> normalize_wal_index_mode(:default)
    |> case do
      :default ->
        if wal_catalog_bypass_enabled?(opts), do: :wal_only, else: :snapshot

      mode ->
        mode
    end
  end

  defp normalize_wal_index_mode(value, _default)
       when value in [:wal_only, "wal_only", "wal-only", "wal"],
       do: :wal_only

  defp normalize_wal_index_mode(value, _default)
       when value in [:snapshot, "snapshot", "index", "legacy"],
       do: :snapshot

  defp normalize_wal_index_mode(value, _default) when value in [nil, :default, "default", "auto"],
    do: :default

  defp normalize_wal_index_mode(_value, default), do: default

  defp wal_catalog_bypass_enabled?(opts) when is_list(opts) do
    case Keyword.get(opts, :index_wal_catalog_bypass, System.get_env(@wal_catalog_bypass_env)) do
      nil -> false
      value when is_binary(value) and value in ["auto", "AUTO"] -> wal_first_catalog_mode_ready?()
      :auto -> wal_first_catalog_mode_ready?()
      value -> normalize_bool(value, false)
    end
  end

  defp wal_catalog_bypass_auto?(opts) when is_list(opts) do
    case Keyword.get(opts, :index_wal_catalog_bypass, System.get_env(@wal_catalog_bypass_env)) do
      :auto -> true
      value when is_binary(value) -> String.downcase(value) == "auto"
      _other -> false
    end
  end

  defp wal_first_catalog_mode_ready? do
    app_or_env_flag?(:index_wal_enabled, @wal_enabled_env) and
      app_or_env_flag?(:index_wal_compactor_enabled, @wal_compactor_enabled_env) and
      app_or_env_flag?(:index_wal_read_overlay, @wal_read_overlay_env) and
      IndexWal.overlay_ready?()
  end

  defp app_or_env_flag?(app_key, env_name) do
    Application.get_env(:sesame_dvr, app_key, false) == true or
      normalize_bool(System.get_env(env_name), false)
  end

  defp normalize_bool(value, _default)
       when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
       do: true

  defp normalize_bool(value, _default)
       when value in [false, 0, "0", "false", "FALSE", "no", "NO", "off", "OFF"],
       do: false

  defp normalize_bool(_value, default), do: default

  defp index_wal_append_opts(opts) do
    [
      name: Keyword.get(opts, :index_wal_name, IndexWal),
      timeout: Keyword.get(opts, :index_wal_append_timeout, 30_000)
    ]
  end

  defp generation_now do
    System.system_time(:millisecond) * 1_000_000 +
      System.unique_integer([:positive, :monotonic])
  end

  defp drop_nil_values(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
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
