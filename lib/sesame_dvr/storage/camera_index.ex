defmodule SesameDvr.Storage.CameraIndex do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.ActualDeleteState
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.RecordingStatusCache
  alias SesameDvr.Storage.VolumeIndex

  @version 1
  @filename ".camera_index.term"
  @filename_prefix ".camera_index."
  @filename_suffix ".term"
  @default_progress_interval_ms 5_000

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> Path.join(filename(opts))
  end

  def paths(%Volume{} = volume, camera_name) when is_binary(camera_name) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> index_paths([])
  end

  def load(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    case load_actual_index_camera(volume, camera_name, opts) do
      {:ok, index} -> {:ok, index}
      :error -> maybe_load_legacy_camera_index(volume, camera_name, opts)
    end
  end

  defp maybe_load_legacy_camera_index(%Volume{} = volume, camera_name, opts) do
    if legacy_camera_index_read_allowed?(opts),
      do: load_legacy_camera_index(volume, camera_name, opts),
      else: :error
  end

  defp load_legacy_camera_index(%Volume{} = volume, camera_name, opts)
       when is_binary(camera_name) do
    note_actual_index_legacy_direct_read(opts)

    camera_path = ArchiveStorage.camera_path(volume, camera_name)

    camera_path
    |> index_paths(volume, camera_name, opts)
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, volume.id, camera_name, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] ->
        :error

      [{_path, index}] ->
        index =
          index
          |> normalize_loaded_index(volume, opts)
          |> maybe_repair_missing_hour_generations(volume, camera_name, opts)

        {:ok, index}

      loaded_indexes ->
        index =
          volume
          |> merge_loaded_indexes(camera_name, loaded_indexes, opts)
          |> maybe_repair_missing_hour_generations(volume, camera_name, opts)

        {:ok, index}
    end
  end

  defp load_actual_index_camera(%Volume{} = volume, camera_name, opts)
       when is_binary(camera_name) do
    if actual_index_camera_read_enabled?(opts) do
      case ActualIndexState.cidx_camera_snapshot(volume, camera_name, opts) do
        {:ok, %{status: :present} = snapshot} ->
          {:ok, camera_index_from_actual_snapshot(volume, camera_name, snapshot, opts)}

        _other ->
          :error
      end
    else
      :error
    end
  end

  defp actual_index_camera_read_enabled?(opts) do
    not legacy_camera_index_read_allowed?(opts) and
      Keyword.get(opts, :read_from_actual_index?, true) != false and
      Keyword.get(opts, :legacy_camera_index_read?, false) != true
  end

  defp legacy_camera_index_read_allowed?(opts) do
    Keyword.get(opts, :actual_index_internal?, false) == true or
      Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_camera_index_read?, false) == true
  end

  defp legacy_camera_index_write_allowed?(opts) do
    Keyword.get(opts, :actual_index_internal?, false) == true or
      Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_camera_index_write?, false) == true
  end

  defp legacy_camera_index_batch_write_disabled?(%{opts: opts}) when is_list(opts),
    do: not legacy_camera_index_write_allowed?(opts)

  defp legacy_camera_index_batch_write_disabled?(%{original_opts: opts}) when is_list(opts),
    do: not legacy_camera_index_write_allowed?(opts)

  defp legacy_camera_index_batch_write_disabled?(_request), do: true

  defp camera_index_from_actual_snapshot(%Volume{} = volume, camera_name, snapshot, opts) do
    index_writer_id = writer_id(volume, opts)
    hour_writer_id = hour_index_writer_id(volume, opts)

    hours =
      snapshot
      |> Map.get(:hours, %{})
      |> Enum.reduce(%{}, fn {hour_key, hour}, acc ->
        case actual_snapshot_hour_placement(
               volume,
               hour_key,
               hour,
               index_writer_id,
               hour_writer_id
             ) do
          nil -> acc
          placement -> Map.put(acc, hour_key, [placement])
        end
      end)

    volume
    |> empty_index(camera_name, index_writer_id)
    |> Map.put(:generation, Map.get(snapshot, :generation))
    |> Map.put(:disk_generation, Map.get(snapshot, :disk_generation))
    |> Map.put(:dirty_cidx?, Map.get(snapshot, :dirty_cidx?))
    |> put_camera_totals(hours)
  end

  defp actual_snapshot_hour_placement(
         %Volume{} = volume,
         hour_key,
         %{hour_path: hour_path, hour_index: hour_index},
         _index_writer_id,
         hour_writer_id
       )
       when is_binary(hour_key) and is_binary(hour_path) and is_map(hour_index) do
    hour_placement(volume, hour_key, hour_path, hour_index, nil, hour_writer_id)
  end

  defp actual_snapshot_hour_placement(
         _volume,
         _hour_key,
         _hour,
         _index_writer_id,
         _hour_writer_id
       ),
       do: nil

  def load_logical(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    load(volume, camera_name, opts)
  end

  def load_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
      when is_binary(camera_name) do
    note_actual_index_legacy_direct_read(opts)

    hour_keys =
      hour_keys
      |> hour_key_set()
      |> MapSet.to_list()

    if hour_keys == [] do
      {:ok, %{}}
    else
      case load_cidx_hours(volume, camera_name, hour_keys, opts) do
        {:ok, hours} ->
          {:ok, hours}

        :error ->
          load_hours_from_index(volume, camera_name, hour_keys, opts)
      end
    end
  end

  def retention_candidate_hours(%Volume{} = volume, camera_name, cutoff_ms, opts \\ [])
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    with {:ok, relative} <- StorageLayout.archive_fmp4_relative_for_unix_ms(cutoff_ms),
         cutoff_hour_key <- Path.dirname(relative),
         true <- StorageLayout.valid_hour_key?(cutoff_hour_key),
         writer_id <- writer_id(volume, opts),
         index_path <- path(volume, camera_name, writer_id: writer_id),
         cidx_path <- CameraIndexCidx.path_for_term_path(index_path),
         {:ok, entries} <-
           CameraIndexCidx.retention_candidate_entries(cidx_path, cutoff_hour_key, opts) do
      {:ok,
       Map.new(entries, fn {hour_key, entry} ->
         {hour_key, [retention_candidate_placement(volume, camera_name, hour_key, entry)]}
       end)}
    else
      _other -> :error
    end
  end

  def save(%Volume{} = volume, camera_name, index, opts \\ [])
      when is_binary(camera_name) and is_map(index) do
    if legacy_camera_index_write_allowed?(opts) do
      case save_with_stats(volume, camera_name, index, opts) do
        {:ok, index, _stats} -> {:ok, index}
        {:error, _reason} = error -> error
        :error -> :error
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  defp save_with_stats(%Volume{} = volume, camera_name, index, opts)
       when is_binary(camera_name) and is_map(index) do
    writer_id = writer_id(volume, opts)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:volume_id, volume.id)
      |> Map.put(:writer_id, writer_id)
      |> Map.put(:camera, camera_name)
      |> Map.put_new(:updated_at_unix, System.system_time(:second))

    save_cidx_with_stats(
      volume,
      camera_name,
      index,
      opts_with_camera_cidx_retention(camera_name, opts)
    )
  end

  defp save_cidx_with_stats(%Volume{} = volume, camera_name, index, opts) do
    writer_id = writer_id(volume, opts)
    index_path = path(volume, camera_name, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)
    legacy_term_exists? = RawFileIO.exists?(index_path, source: :camera_index_legacy_term_exists)

    case CameraIndexCidx.rewrite(cidx_path, index, opts) do
      {:ok, %{index: index, bytes: bytes, encode_ms: encode_ms, write_ms: write_ms}} ->
        {:ok, cache_ms} =
          timed_ok(fn ->
            with :ok <- maybe_clear_reader_cache(opts) do
              CameraIndexCache.put(index_path, {:ok, index}, opts)
              CameraIndexCache.invalidate_dir(Path.dirname(index_path))
              :ok
            end
          end)

        maybe_enqueue_legacy_term_delete(index_path, legacy_term_exists?)

        {:ok, index,
         %{
           camera_index_encode_last_ms: encode_ms,
           camera_index_write_last_ms: write_ms,
           camera_index_rename_last_ms: 0,
           camera_index_cache_last_ms: cache_ms,
           camera_index_write_bytes: bytes
         }}

      {:error, _reason} = error ->
        error

      :error ->
        :error
    end
  end

  defp maybe_enqueue_legacy_term_delete(_index_path, false), do: :ok

  defp maybe_enqueue_legacy_term_delete(index_path, true) when is_binary(index_path) do
    case DeleteQueue.enqueue_file(index_path, :unknown, bypass_queue_limits?: true) do
      :ok -> :ok
      {:error, _reason} -> :ok
      _other -> :ok
    end
  catch
    :exit, _reason -> :ok
  end

  defp opts_with_camera_cidx_retention(camera_name, opts) when is_binary(camera_name) do
    if Keyword.has_key?(opts, :camera_index_cidx_retention_hours) do
      opts
    else
      case camera_cidx_retention_hours(camera_name) do
        hours when is_integer(hours) and hours > 0 ->
          Keyword.put(opts, :camera_index_cidx_retention_hours, hours)

        _other ->
          opts
      end
    end
  end

  defp camera_cidx_retention_hours(camera_name) when is_binary(camera_name) do
    with {:ok, %Config.Camera{retention_days: retention_days}} <-
           Config.Store.fetch_camera(camera_name),
         days when is_number(days) and days > 0 <-
           Config.RetentionDuration.to_days(retention_days) do
      retention_hours = days * 24
      retention_hours |> :math.ceil() |> trunc() |> max(1)
    else
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp persist_camera_index_with_stats(volume, camera_name, index, opts, changed_hour_keys) do
    writer_id = writer_id(volume, opts)
    index_path = path(volume, camera_name, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)
    opts = opts_with_camera_cidx_retention(camera_name, opts)

    if empty_hour_keys?(changed_hour_keys) do
      persist_camera_index_noop_or_save(
        volume,
        camera_name,
        index,
        opts,
        index_path,
        cidx_path,
        writer_id
      )
    else
      # Do not stat the .cidx before patching. Missing/corrupt files are handled
      # by CameraIndexCidx itself, while the normal hot path avoids an extra IO.
      case CameraIndexCidx.patch_hours(cidx_path, index, changed_hour_keys, opts) do
        {:ok, result} ->
          persist_camera_index_patch_result(index_path, opts, result)

        {:error, _reason} = error ->
          error

        :error ->
          :error
      end
    end
  end

  defp persist_camera_index_noop_or_save(
         volume,
         camera_name,
         index,
         opts,
         index_path,
         cidx_path,
         writer_id
       ) do
    # Empty change sets are rare but may happen during rebuild/control paths.
    # Load is used as the existence probe here so the hot non-empty patch path
    # stays free of a preflight stat.
    case CameraIndexCidx.load(cidx_path, volume.id, camera_name, writer_id, opts) do
      {:ok, _existing} ->
        persist_camera_index_patch_result(index_path, opts, %{
          index: index,
          bytes: 0,
          encode_ms: 0,
          write_ms: 0
        })

      :error ->
        save_with_stats(volume, camera_name, index, opts)
    end
  end

  defp persist_camera_index_patch_result(index_path, opts, %{
         index: index,
         bytes: bytes,
         encode_ms: encode_ms,
         write_ms: write_ms
       }) do
    {:ok, cache_ms} =
      timed_ok(fn ->
        with :ok <- maybe_clear_reader_cache(opts) do
          CameraIndexCache.put(index_path, {:ok, index}, opts)
          CameraIndexCache.invalidate_dir(Path.dirname(index_path))
          :ok
        end
      end)

    {:ok, index,
     %{
       camera_index_encode_last_ms: encode_ms,
       camera_index_write_last_ms: write_ms,
       camera_index_rename_last_ms: 0,
       camera_index_cache_last_ms: cache_ms,
       camera_index_write_bytes: bytes
     }}
  end

  defp empty_hour_keys?(%MapSet{} = hour_keys), do: MapSet.size(hour_keys) == 0
  defp empty_hour_keys?(hour_keys) when is_list(hour_keys), do: hour_keys == []
  defp empty_hour_keys?(_hour_keys), do: false

  defp timed_ok(fun) when is_function(fun, 0) do
    started_ms = monotonic_ms()

    case fun.() do
      :ok -> {:ok, elapsed_ms(started_ms)}
      {:error, _reason} = error -> error
      :error -> :error
    end
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)

  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)

  def build(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    camera_path = ArchiveStorage.camera_path(volume, camera_name)
    writer_id = writer_id(volume, opts)
    progress = Keyword.get(opts, :camera_index_progress)

    hour_dirs = StorageLayout.list_hour_dirs(camera_path)
    hours_total = length(hour_dirs)

    {hours, totals} =
      hour_dirs
      |> Enum.with_index()
      |> Enum.reduce({%{}, %{hours: 0, segments: 0, bytes: 0, retention_pending: 0}}, fn {%{
                                                                                            hour_key:
                                                                                              hour_key,
                                                                                            path:
                                                                                              hour_path
                                                                                          },
                                                                                          hour_index},
                                                                                         {hours,
                                                                                          totals} ->
        hour_opts =
          opts
          |> Keyword.put_new(:hour_index_writer_id, writer_id)
          |> Keyword.put(
            :hour_index_progress,
            hour_index_progress(
              progress,
              camera_name,
              hour_key,
              hour_index,
              hours_total,
              totals
            )
          )

        case load_or_ensure_hour_index(volume, camera_name, hour_key, hour_path, hour_opts) do
          {:ok, hour_index} ->
            placement =
              hour_placement(volume, hour_key, hour_path, hour_index, writer_id, writer_id)

            segment_count = get_in(placement, [:summary, :count]) || 0

            totals = %{
              hours: totals.hours + 1,
              segments: totals.segments + segment_count,
              bytes: totals.bytes + hour_index_bytes(hour_index),
              retention_pending:
                totals.retention_pending +
                  if(Map.get(placement, :retention_pending), do: 1, else: 0)
            }

            emit_camera_progress(progress, %{
              phase: "hour_done",
              cameraName: camera_name,
              currentHour: hour_key,
              cameraHoursDone: totals.hours,
              cameraHoursTotal: hours_total,
              hours: totals.hours,
              segments: totals.segments,
              retentionPending: totals.retention_pending
            })

            {
              Map.update(hours, hour_key, [placement], &[placement | &1]),
              totals
            }

          _other ->
            {hours, totals}
        end
      end)

    hours = Map.new(hours, fn {hour_key, placements} -> {hour_key, Enum.reverse(placements)} end)

    %{
      version: @version,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera_name,
      updated_at_unix: System.system_time(:second),
      hour_count: totals.hours,
      segment_count: totals.segments,
      bytes: totals.bytes,
      retention_pending_count: totals.retention_pending,
      from_unix_ms: hours_from_unix_ms(hours),
      to_unix_ms: hours_to_unix_ms(hours),
      latest_segment_unix_ms: hours_latest_segment_unix_ms(hours),
      hours: hours
    }
  end

  def rebuild(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    if legacy_camera_index_write_allowed?(opts) do
      index = build(volume, camera_name, opts)

      with {:ok, index} <- save(volume, camera_name, index, opts),
           {:ok, _stats} <- maybe_repair_rebuilt_writer_indexes(volume, camera_name, index, opts) do
        {:ok, index}
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def repair_writer_placement_bytes(%Volume{} = volume, camera_name, source_index, opts \\ [])
      when is_binary(camera_name) and is_map(source_index) do
    source_bytes = placement_byte_lookup(source_index)

    if map_size(source_bytes) == 0 do
      {:ok, empty_repair_stats()}
    else
      volume
      |> paths(camera_name)
      |> Enum.reduce_while({:ok, empty_repair_stats()}, fn index_path, {:ok, stats} ->
        case repair_writer_index_path(volume, camera_name, index_path, source_bytes, opts) do
          {:ok, path_stats} ->
            {:cont, {:ok, merge_repair_stats(stats, path_stats)}}

          {:error, _reason} = error ->
            {:halt, error}
        end
      end)
      |> case do
        {:ok, stats} ->
          _ = maybe_clear_reader_cache_after_repair(stats, opts)
          {:ok, stats}

        {:error, _reason} = error ->
          error
      end
    end
  end

  def upsert_hours(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
    if legacy_camera_index_write_allowed?(opts) do
      updates = normalize_hour_updates(updates)

      if updates == [] do
        {:ok, %{}}
      else
        case upsert_hours_with_stats(volume, updates, opts) do
          {:ok, %{indexes: indexes}} -> {:ok, indexes}
          {:error, _reason} = error -> error
          :error -> :error
        end
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def upsert_hours_with_stats(%Volume{} = volume, updates, opts \\ []) when is_list(updates) do
    if legacy_camera_index_write_allowed?(opts) do
      updates = normalize_hour_updates(updates)

      if updates == [] do
        {:ok, %{indexes: %{}, stats: empty_upsert_stats()}}
      else
        updates
        |> Enum.group_by(& &1.camera)
        |> Enum.reduce_while({:ok, %{indexes: %{}, stats: empty_upsert_stats()}}, fn {camera_name,
                                                                                      camera_updates},
                                                                                     {:ok, acc} ->
          case upsert_camera_hours_with_stats(volume, camera_name, camera_updates, opts) do
            {:ok, index, stats} ->
              {:cont,
               {:ok,
                %{
                  indexes: Map.put(acc.indexes, camera_name, index),
                  stats: merge_upsert_stats(acc.stats, stats)
                }}}

            {:error, _reason} = error ->
              {:halt, error}

            :error ->
              {:halt, {:error, :camera_index_failed}}
          end
        end)
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def apply_hour_changes_with_stats(
        %Volume{} = volume,
        camera_name,
        deleted_hour_keys,
        updates,
        opts \\ []
      )
      when is_binary(camera_name) and is_list(updates) do
    if legacy_camera_index_write_allowed?(opts) do
      deleted_hour_keys = hour_key_set(deleted_hour_keys)

      updates =
        if Keyword.get(opts, :trusted_single_camera_updates?, false) do
          updates
        else
          updates
          |> normalize_hour_updates()
          |> Enum.filter(&(&1.camera == camera_name))
        end

      if MapSet.size(deleted_hour_keys) == 0 and updates == [] do
        case load(volume, camera_name, opts) do
          {:ok, index} ->
            {:ok, index, Map.put(empty_upsert_stats(), :deleted_hours, 0)}

          :error ->
            {:ok, empty_index(volume, camera_name, writer_id(volume, opts)),
             Map.put(empty_upsert_stats(), :deleted_hours, 0)}
        end
      else
        apply_camera_hour_changes_with_stats(
          volume,
          camera_name,
          deleted_hour_keys,
          updates,
          opts
        )
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def apply_hour_changes_fast_with_stats(
        %Volume{} = volume,
        camera_name,
        deleted_hour_keys,
        updates,
        opts \\ []
      )
      when is_binary(camera_name) and is_list(updates) do
    if legacy_camera_index_write_allowed?(opts) do
      note_actual_index_legacy_direct_write(opts)

      deleted_hour_keys = hour_key_set(deleted_hour_keys)

      updates =
        if Keyword.get(opts, :trusted_single_camera_updates?, false) do
          updates
        else
          updates
          |> normalize_hour_updates()
          |> Enum.filter(&(&1.camera == camera_name))
        end

      if MapSet.size(deleted_hour_keys) == 0 and updates == [] do
        apply_hour_changes_with_stats(volume, camera_name, deleted_hour_keys, updates, opts)
      else
        case apply_camera_hour_changes_cidx_fast_with_stats(
               volume,
               camera_name,
               deleted_hour_keys,
               updates,
               opts
             ) do
          {:ok, _index, _stats} = ok ->
            ok

          :error ->
            apply_camera_hour_changes_with_stats(
              volume,
              camera_name,
              deleted_hour_keys,
              updates,
              opts
            )
        end
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def apply_hour_changes_fast_batch_with_stats(requests) when is_list(requests) do
    if Enum.any?(requests, &legacy_camera_index_batch_write_disabled?/1) do
      List.duplicate({:error, :legacy_camera_index_write_disabled}, length(requests))
    else
      prepared =
        requests
        |> Enum.map(&prepare_fast_batch_request/1)

      batch =
        prepared
        |> Enum.flat_map(fn
          {:ok, request} -> [request]
          _other -> []
        end)

      case apply_prepared_fast_batch(batch) do
        {:ok, patch_results} ->
          Enum.map(prepared, fn
            {:ok, request} ->
              result = Map.fetch!(patch_results, request.key)
              finish_fast_batch_request(request, result)

            {:fallback, volume, camera_name, deleted_hour_keys, updates, opts} ->
              apply_hour_changes_fast_with_stats(
                volume,
                camera_name,
                deleted_hour_keys,
                updates,
                opts
              )

            {:error, reason} ->
              {:error, reason}
          end)

        {:error, _reason} ->
          Enum.map(prepared, fn
            {:ok, request} ->
              apply_hour_changes_fast_with_stats(
                request.volume,
                request.camera,
                request.deleted_hour_keys,
                request.updates,
                request.original_opts
              )

            {:fallback, volume, camera_name, deleted_hour_keys, updates, opts} ->
              apply_hour_changes_fast_with_stats(
                volume,
                camera_name,
                deleted_hour_keys,
                updates,
                opts
              )

            {:error, reason} ->
              {:error, reason}
          end)
      end
    end
  end

  def delete_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
      when is_binary(camera_name) and is_list(hour_keys) do
    if legacy_camera_index_write_allowed?(opts) do
      hour_key_set = hour_keys |> Enum.filter(&is_binary/1) |> MapSet.new()

      if MapSet.size(hour_key_set) == 0 do
        :ok
      else
        volume
        |> paths(camera_name)
        |> Enum.reduce_while(:ok, fn index_path, :ok ->
          case delete_hours_from_index_path(volume, camera_name, index_path, hour_key_set, opts) do
            :ok -> {:cont, :ok}
            {:error, _reason} = error -> {:halt, error}
          end
        end)
        |> case do
          :ok ->
            maybe_clear_reader_cache(opts)

          {:error, _reason} = error ->
            error
        end
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def tombstone_hours(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
      when is_binary(camera_name) and is_list(hour_keys) do
    if legacy_camera_index_write_allowed?(opts) do
      case tombstone_hours_with_index(volume, camera_name, hour_keys, opts) do
        {:ok, _index} -> :ok
        {:error, _reason} = error -> error
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def tombstone_hours_with_index(%Volume{} = volume, camera_name, hour_keys, opts \\ [])
      when is_binary(camera_name) and is_list(hour_keys) do
    if legacy_camera_index_write_allowed?(opts) do
      hour_key_set = hour_keys |> Enum.filter(&is_binary/1) |> MapSet.new()

      if MapSet.size(hour_key_set) == 0 do
        case load(volume, camera_name, opts) do
          {:ok, index} -> {:ok, index}
          :error -> {:ok, empty_index(volume, camera_name, writer_id(volume, opts))}
        end
      else
        opts =
          opts
          |> Keyword.put(:load_writer_only, true)
          |> Keyword.put(:validate_loaded_placements, false)

        index =
          case load(volume, camera_name, opts) do
            {:ok, index} -> index
            :error -> empty_index(volume, camera_name, writer_id(volume, opts))
          end

        deleted = MapSet.union(deleted_hour_keys(index), hour_key_set)

        hours =
          index
          |> Map.get(:hours, %{})
          |> Map.drop(MapSet.to_list(deleted))

        index =
          index
          |> Map.put(:deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
          |> put_camera_totals(hours)

        case save(volume, camera_name, index, opts) do
          {:ok, index} -> {:ok, index}
          {:error, _reason} = error -> error
        end
      end
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  defp delete_hours_from_index_path(volume, camera_name, index_path, hour_key_set, opts) do
    case load_index_path(index_path, volume.id, camera_name, opts) do
      {:ok, %{hours: hours} = index} when is_map(hours) ->
        remaining_hours = Map.drop(hours, MapSet.to_list(hour_key_set))

        cond do
          map_size(remaining_hours) == map_size(hours) ->
            :ok

          map_size(remaining_hours) == 0 ->
            delete_index_path(index_path, opts)

          true ->
            writer_opts = Keyword.put(opts, :writer_id, Map.get(index, :writer_id))

            index
            |> put_camera_totals(remaining_hours)
            |> then(fn index -> save(volume, camera_name, index, writer_opts) end)
            |> case do
              {:ok, _index} -> :ok
              {:error, _reason} = error -> error
            end
        end

      _error ->
        :ok
    end
  end

  defp delete_index_path(index_path, opts) do
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)
    term_result = rm_optional(index_path, opts)
    cidx_result = rm_optional(cidx_path, opts)

    case {term_result, cidx_result} do
      {{:error, _reason} = error, _other} -> error
      {_other, {:error, _reason} = error} -> error
      _ok -> :ok
    end
    |> tap(fn
      :ok ->
        CameraIndexCache.invalidate(index_path)
        CameraIndexCache.invalidate_layout(cidx_path)
        CameraIndexCache.invalidate_dir(Path.dirname(index_path))

      _error ->
        :ok
    end)
  end

  defp rm_optional(path, opts) do
    case RawFileIO.rm(path, opts) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, _reason} = error -> error
    end
  end

  def delete_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    if legacy_camera_index_write_allowed?(opts) do
      volume
      |> paths(camera_name)
      |> Enum.each(fn index_path ->
        _ = delete_index_path(index_path, opts)
      end)

      volume
      |> ArchiveStorage.camera_path(camera_name)
      |> CameraIndexCache.invalidate_dir()

      RecordingStatusCache.invalidate(camera_name)
      maybe_clear_reader_cache(opts)
    else
      {:error, :legacy_camera_index_write_disabled}
    end
  end

  def ranges(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    indexes_for_config(config, camera_name, opts)
    |> Enum.flat_map(fn {_volume, index} -> index_ranges(index) end)
    |> merge_ranges(config.segment_duration)
  end

  def ranges_with_actual_overlay(%Config{} = config, camera_name, opts \\ [])
      when is_binary(camera_name) do
    durable_pairs = indexes_for_config(config, camera_name, opts)
    actual_deltas = actual_delta_overlays(config, camera_name, opts)

    durable_volume_ids =
      durable_pairs
      |> Enum.map(fn {volume, _index} -> volume.id end)
      |> MapSet.new()

    overlaid_pairs =
      Enum.map(durable_pairs, fn {volume, index} ->
        {volume,
         apply_actual_delta_overlay(
           index,
           volume,
           get_in(actual_deltas, [volume.id, :delta]),
           opts
         )}
      end)

    actual_only_pairs =
      actual_deltas
      |> Enum.reject(fn {volume_id, _delta} -> MapSet.member?(durable_volume_ids, volume_id) end)
      |> Enum.map(fn {_volume_id, %{volume: volume, delta: delta}} ->
        index = empty_index(volume, camera_name, writer_id(volume, opts))
        {volume, apply_actual_delta_overlay(index, volume, delta, opts)}
      end)

    (overlaid_pairs ++ actual_only_pairs)
    |> Enum.flat_map(fn {volume, index} ->
      index
      |> index_ranges()
      |> overlay_actual_delete_ranges(volume, camera_name, config.segment_duration, opts)
    end)
    |> merge_ranges(config.segment_duration)
  end

  def overlay_actual_ranges(config, camera_name, ranges, opts \\ [])

  def overlay_actual_ranges(%Config{} = config, camera_name, ranges, opts)
      when is_binary(camera_name) and is_list(ranges) do
    actual_ranges =
      config
      |> actual_delta_overlays(camera_name, opts)
      |> Enum.flat_map(fn {_volume_id, %{delta: %{entries: entries}}} ->
        Enum.flat_map(entries, &actual_delta_present_ranges/1)
      end)

    ranges =
      ranges
      |> Enum.flat_map(&normalize_index_range/1)
      |> Kernel.++(actual_ranges)
      |> merge_ranges(config.segment_duration)

    config
    |> Config.storage_volumes()
    |> Enum.reduce(ranges, fn volume, acc ->
      overlay_actual_delete_ranges(acc, volume, camera_name, config.segment_duration, opts)
    end)
    |> merge_ranges(config.segment_duration)
  end

  def overlay_actual_ranges(_config, _camera_name, ranges, _opts), do: ranges

  def entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts \\ [])
      when is_binary(camera_name) and is_integer(from_unix) and is_integer(to_unix) do
    segment_duration = Keyword.get(opts, :segment_duration, config.segment_duration)

    entries =
      if Keyword.get(opts, :direct_hour_index_lookup, false) == true do
        entries_in_range_from_hour_indexes(
          config,
          camera_name,
          from_unix,
          to_unix,
          segment_duration,
          opts
        )
      else
        entries_in_range_from_camera_indexes(
          config,
          camera_name,
          from_unix,
          to_unix,
          segment_duration,
          opts
        )
      end

    entries
    |> Enum.filter(&entry_intersects?(&1, from_unix, to_unix, segment_duration))
    |> dedupe_entries(camera_name, opts)
    |> Enum.sort_by(&{Map.get(&1, :unix_ms, &1.unix * 1_000), &1.relative, &1.volume_id})
  end

  defp entries_in_range_from_camera_indexes(
         %Config{} = config,
         camera_name,
         from_unix,
         to_unix,
         segment_duration,
         opts
       ) do
    indexes_for_config(config, camera_name, opts)
    |> Enum.flat_map(fn {volume, index} ->
      index.hours
      |> Enum.flat_map(fn {_hour_key, placements} ->
        placements
        |> List.wrap()
        |> Enum.filter(&placement_intersects?(&1, from_unix, to_unix))
        |> Enum.flat_map(fn placement ->
          placement_entries_in_range(
            volume,
            camera_name,
            placement,
            from_unix,
            to_unix,
            segment_duration,
            opts
          )
        end)
      end)
    end)
  end

  defp entries_in_range_from_hour_indexes(
         %Config{} = config,
         camera_name,
         from_unix,
         to_unix,
         segment_duration,
         opts
       ) do
    # Archive playback usually asks for a narrow time window. Loading the whole
    # camera index on every volume just to discover one or two hour placements
    # turns long-retention cameras into multi-megabyte reads. The volume index is
    # enough to pick candidate volumes; then we read only the hour indexes that
    # can intersect the requested range.
    hour_keys = hour_keys_for_range(from_unix, to_unix, segment_duration)

    config
    |> online_storage_volumes(opts)
    |> Enum.flat_map(fn volume ->
      Enum.flat_map(hour_keys, fn hour_key ->
        direct_hour_entries_in_range(
          volume,
          camera_name,
          hour_key,
          from_unix,
          to_unix,
          segment_duration,
          opts
        )
      end)
    end)
  end

  defp online_storage_volumes(%Config{} = config, opts) do
    online_ids = online_volume_ids(Keyword.get(opts, :status_snapshot))

    # Direct hour lookup already probes a bounded set of deterministic
    # volume/hour paths. Loading the volume index just to prove a camera may be
    # present turns cold playback reads into multi-megabyte index reads, which
    # is exactly the hot-path work this mode is meant to avoid.
    config
    |> Config.storage_volumes()
    |> Enum.filter(fn volume ->
      volume.enabled != false and (is_nil(online_ids) or MapSet.member?(online_ids, volume.id))
    end)
  end

  defp direct_hour_entries_in_range(
         %Volume{} = volume,
         camera_name,
         hour_key,
         from_unix,
         to_unix,
         segment_duration,
         opts
       ) do
    hour_path = ArchiveStorage.hour_path(volume, camera_name, hour_key)

    result =
      if actual_index_hour_read_enabled?(opts) do
        case ActualIndexState.hidx_hour_snapshot(volume, camera_name, hour_key, hour_path, opts) do
          {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
          _other -> :error
        end
      else
        HourIndex.load(hour_path, opts)
      end

    case result do
      {:ok, index} ->
        index
        |> index_segments()
        |> Enum.filter(&segment_intersects?(&1, from_unix, to_unix, segment_duration))
        |> Enum.map(&segment_entry(index, volume, &1))

      _other ->
        []
    end
  end

  defp hour_keys_for_range(from_unix, to_unix, segment_duration) do
    segment_duration_ms = segment_duration_ms(segment_duration)
    start_ms = max(from_unix * 1_000 - segment_duration_ms, 0)
    end_ms = max(to_unix * 1_000 - 1, start_ms)
    first_hour_ms = div(start_ms, 3_600_000) * 3_600_000
    last_hour_ms = div(end_ms, 3_600_000) * 3_600_000

    first_hour_ms
    |> Stream.iterate(&(&1 + 3_600_000))
    |> Enum.take_while(&(&1 <= last_hour_ms))
    |> Enum.map(&hour_key_from_unix_ms/1)
    |> Enum.reject(&is_nil/1)
  end

  defp segment_duration_ms(segment_duration) when is_number(segment_duration) do
    segment_duration
    |> Kernel.*(1_000)
    |> ceil()
    |> max(0)
  end

  defp segment_duration_ms(_segment_duration), do: 0

  defp hour_key_from_unix_ms(unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
    case DateTime.from_unix(unix_ms, :millisecond) do
      {:ok, datetime} ->
        Path.join([
          pad_datetime_part(datetime.year, 4),
          pad_datetime_part(datetime.month, 2),
          pad_datetime_part(datetime.day, 2),
          pad_datetime_part(datetime.hour, 2)
        ])

      {:error, _reason} ->
        nil
    end
  end

  defp hour_key_from_unix_ms(_unix_ms), do: nil

  defp pad_datetime_part(value, width) when is_integer(value) do
    value
    |> Integer.to_string()
    |> String.pad_leading(width, "0")
  end

  def live_entries(%Config{} = config, camera_name, window, opts \\ [])
      when is_binary(camera_name) and is_integer(window) and window >= 0 do
    placements =
      indexes_for_config(config, camera_name, opts)
      |> Enum.flat_map(fn {volume, index} ->
        index.hours
        |> Map.values()
        |> List.flatten()
        |> Enum.map(&{volume, &1})
      end)

    total_count =
      placements
      |> Enum.map(fn {_volume, placement} -> placement_count(placement) end)
      |> Enum.sum()

    entries =
      if window == 0 do
        []
      else
        placements
        |> Enum.sort_by(fn {_volume, placement} -> placement_latest_ms(placement) end, :desc)
        |> Enum.reduce_while({[], 0}, fn {volume, placement}, {acc, count} ->
          remaining = max(window - count, 0)
          entries = placement_recent_entries(volume, camera_name, placement, remaining, opts)
          count = count + length(entries)
          acc = entries ++ acc

          if count >= window, do: {:halt, {acc, count}}, else: {:cont, {acc, count}}
        end)
        |> elem(0)
        |> dedupe_entries(camera_name, opts)
        |> Enum.sort_by(&{Map.get(&1, :unix_ms, &1.unix * 1_000), &1.relative, &1.volume_id})
        |> take_recent(window)
      end

    %{entries: entries, total_count: total_count}
  end

  def latest_entry(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    indexes_for_config(config, camera_name, opts)
    |> Enum.flat_map(fn {volume, index} ->
      index.hours
      |> Map.values()
      |> List.flatten()
      |> Enum.map(&{volume, &1})
    end)
    |> Enum.sort_by(fn {_volume, placement} -> placement_latest_ms(placement) end, :desc)
    |> Enum.find_value(fn {volume, placement} ->
      placement_latest_entry(volume, camera_name, placement, opts)
    end)
  end

  def latest_summary_entry(%Config{} = config, camera_name, opts \\ [])
      when is_binary(camera_name) do
    indexes_for_config(config, camera_name, opts)
    |> Enum.map(fn {volume, index} ->
      %{
        unix_ms: Map.get(index, :latest_segment_unix_ms),
        volume_id: volume.id
      }
    end)
    |> Enum.filter(fn entry -> is_integer(Map.get(entry, :unix_ms)) end)
    |> Enum.max_by(& &1.unix_ms, fn -> nil end)
    |> case do
      %{unix_ms: unix_ms} = entry ->
        entry
        |> Map.put(:unix, div(unix_ms, 1_000))
        |> drop_nil_values()

      nil ->
        nil
    end
  end

  def camera_summary(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    case load_cidx_camera_summary(volume, camera_name, opts) do
      {:ok, summary} ->
        {:ok, summary}

      :error ->
        case load(volume, camera_name, opts) do
          {:ok, index} -> {:ok, summary(index)}
          :error -> :error
        end
    end
  end

  defp load_cidx_camera_summary(%Volume{} = volume, camera_name, opts) do
    if Keyword.get(opts, :load_writer_only, false) do
      index_path = path(volume, camera_name, writer_id: writer_id(volume, opts))
      cidx_path = CameraIndexCidx.path_for_term_path(index_path)

      # Writer-only summary reads are used by materializers; try the .cidx
      # directly and let :error fall back to the legacy/full load path.
      CameraIndexCidx.summary(
        cidx_path,
        volume.id,
        camera_name,
        writer_id_from_index_path(index_path),
        opts
      )
    else
      :error
    end
  end

  defp load_cidx_hours(%Volume{} = volume, camera_name, hour_keys, opts) do
    writer_id = writer_id(volume, opts)
    index_path = path(volume, camera_name, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)

    CameraIndexCidx.hours(cidx_path, volume.id, camera_name, writer_id, hour_keys, opts)
  end

  defp load_hours_from_index(%Volume{} = volume, camera_name, hour_keys, opts) do
    case load(volume, camera_name, opts) do
      {:ok, %{hours: hours}} when is_map(hours) ->
        {:ok, Map.take(hours, hour_keys)}

      _other ->
        :error
    end
  end

  defp retention_candidate_placement(%Volume{} = volume, camera_name, hour_key, entry) do
    summary =
      %{
        count: Map.get(entry, :segment_count, 0),
        bytes: Map.get(entry, :bytes, 0),
        from_unix_ms: Map.get(entry, :from_unix_ms),
        to_unix_ms: Map.get(entry, :to_unix_ms),
        ranges: retention_candidate_ranges(entry)
      }
      |> drop_nil_values()

    %{
      hour_key: hour_key,
      hour_path: ArchiveStorage.hour_path(volume, camera_name, hour_key),
      generation: Map.get(entry, :hour_generation, 0),
      from_unix_ms: Map.get(entry, :from_unix_ms),
      to_unix_ms: Map.get(entry, :to_unix_ms),
      latest_segment_unix_ms: Map.get(entry, :latest_segment_unix_ms),
      segment_count: Map.get(entry, :segment_count, 0),
      bytes: Map.get(entry, :bytes, 0),
      retention_pending: Map.get(entry, :retention_pending) == true,
      summary: summary
    }
    |> drop_nil_values()
  end

  defp retention_candidate_ranges(entry) do
    from_ms = Map.get(entry, :from_unix_ms)
    to_ms = Map.get(entry, :to_unix_ms)

    if is_integer(from_ms) and is_integer(to_ms) do
      [%{from_unix_ms: from_ms, to_unix_ms: to_ms, count: Map.get(entry, :segment_count, 0)}]
    else
      []
    end
  end

  defp upsert_camera_hours_with_stats(volume, camera_name, updates, opts) do
    started_ms = System.monotonic_time(:millisecond)

    load_started_ms = monotonic_ms()

    index =
      case load(volume, camera_name, opts) do
        {:ok, index} -> index
        :error -> empty_index(volume, camera_name, writer_id(volume, opts))
      end

    load_ms = elapsed_ms(load_started_ms)

    update_hour_keys =
      updates
      |> Enum.map(& &1.hour_key)
      |> MapSet.new()

    compact_started_ms = monotonic_ms()

    index =
      maybe_compact_retention_tombstones(
        index,
        volume,
        camera_name,
        update_hour_keys,
        opts
      )

    compact_ms = elapsed_ms(compact_started_ms)
    build_started_ms = monotonic_ms()

    existing_hour_keys =
      index
      |> Map.get(:hours, %{})
      |> Map.keys()
      |> MapSet.new()

    index_writer_id = writer_id(volume, opts)
    hour_writer_id = hour_index_writer_id(volume, opts)

    hours =
      Enum.reduce(updates, Map.get(index, :hours, %{}), fn update, hours ->
        placement =
          hour_placement(
            volume,
            update.hour_key,
            update.hour_path,
            update.hour_index,
            index_writer_id,
            hour_writer_id
          )

        Map.put(hours, update.hour_key, [placement])
      end)

    deleted =
      index
      |> deleted_hour_keys()
      |> MapSet.difference(update_hour_keys)

    index = put_camera_totals(index, hours)

    index =
      if MapSet.size(deleted) == 0 do
        Map.delete(index, :deleted_hours)
      else
        Map.put(index, :deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
      end

    stats = %{
      added_hours: update_hour_keys |> MapSet.difference(existing_hour_keys) |> MapSet.size(),
      updated_hours: update_hour_keys |> MapSet.intersection(existing_hour_keys) |> MapSet.size(),
      upserted_hours: MapSet.size(update_hour_keys),
      camera_index_load_last_ms: load_ms,
      camera_index_compact_last_ms: compact_ms,
      camera_index_build_last_ms: elapsed_ms(build_started_ms)
    }

    case persist_camera_index_with_stats(volume, camera_name, index, opts, update_hour_keys) do
      {:ok, index, save_stats} ->
        {:ok, index, stats |> Map.merge(save_stats) |> put_upsert_timing(started_ms)}

      {:error, _reason} = error ->
        error

      :error ->
        :error
    end
  end

  defp apply_camera_hour_changes_with_stats(volume, camera_name, deleted_hour_keys, updates, opts) do
    started_ms = System.monotonic_time(:millisecond)
    load_started_ms = monotonic_ms()

    index =
      case load(volume, camera_name, opts) do
        {:ok, index} -> index
        :error -> empty_index(volume, camera_name, writer_id(volume, opts))
      end

    load_ms = elapsed_ms(load_started_ms)
    build_started_ms = monotonic_ms()

    update_hour_keys =
      updates
      |> Enum.map(& &1.hour_key)
      |> MapSet.new()

    existing_hour_keys =
      index
      |> Map.get(:hours, %{})
      |> Map.keys()
      |> MapSet.new()

    index_writer_id = writer_id(volume, opts)
    hour_writer_id = hour_index_writer_id(volume, opts)

    hours =
      index
      |> Map.get(:hours, %{})
      |> Map.drop(MapSet.to_list(deleted_hour_keys))

    hours =
      Enum.reduce(updates, hours, fn update, hours ->
        placement =
          hour_placement(
            volume,
            update.hour_key,
            update.hour_path,
            update.hour_index,
            index_writer_id,
            hour_writer_id
          )

        Map.put(hours, update.hour_key, [placement])
      end)

    deleted =
      index
      |> deleted_hour_keys()
      |> MapSet.union(deleted_hour_keys)
      |> MapSet.difference(update_hour_keys)

    index = put_camera_totals(index, hours)

    index =
      if MapSet.size(deleted) == 0 do
        Map.delete(index, :deleted_hours)
      else
        Map.put(index, :deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
      end

    stats = %{
      added_hours: update_hour_keys |> MapSet.difference(existing_hour_keys) |> MapSet.size(),
      updated_hours: update_hour_keys |> MapSet.intersection(existing_hour_keys) |> MapSet.size(),
      upserted_hours: MapSet.size(update_hour_keys),
      deleted_hours: MapSet.size(deleted_hour_keys),
      camera_index_load_last_ms: load_ms,
      camera_index_compact_last_ms: 0,
      camera_index_build_last_ms: elapsed_ms(build_started_ms)
    }

    changed_hour_keys = MapSet.union(update_hour_keys, deleted_hour_keys)

    case persist_camera_index_with_stats(volume, camera_name, index, opts, changed_hour_keys) do
      {:ok, index, save_stats} ->
        {:ok, index, stats |> Map.merge(save_stats) |> put_upsert_timing(started_ms)}

      {:error, _reason} = error ->
        error

      :error ->
        :error
    end
  end

  defp apply_camera_hour_changes_cidx_fast_with_stats(
         %Volume{} = volume,
         camera_name,
         deleted_hour_keys,
         updates,
         opts
       ) do
    writer_id = writer_id(volume, opts)
    index_path = path(volume, camera_name, writer_id: writer_id)
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)
    opts = opts_with_camera_cidx_retention(camera_name, opts)
    started_ms = monotonic_ms()

    # Fast materialization probes the .cidx by opening it. Missing/corrupt
    # files return :error and the caller rebuilds through the slower path.
    case CameraIndexCidx.patch_hour_changes(
           cidx_path,
           volume.id,
           camera_name,
           writer_id,
           deleted_hour_keys,
           updates,
           opts
         ) do
      {:ok, result} ->
        {:ok, cache_ms} =
          timed_ok(fn ->
            CameraIndexCache.invalidate(index_path)
            CameraIndexCache.invalidate_dir(Path.dirname(index_path))
            :ok
          end)

        stats =
          %{
            added_hours: Map.get(result, :added_hours, 0),
            updated_hours: Map.get(result, :updated_hours, 0),
            upserted_hours: Map.get(result, :upserted_hours, 0),
            deleted_hours: MapSet.size(deleted_hour_keys),
            camera_index_load_last_ms: Map.get(result, :read_ms, 0),
            camera_index_compact_last_ms: 0,
            camera_index_build_last_ms: 0,
            camera_index_encode_last_ms: Map.get(result, :encode_ms, 0),
            camera_index_write_last_ms: Map.get(result, :write_ms, 0),
            camera_index_rename_last_ms: 0,
            camera_index_cache_last_ms: cache_ms,
            camera_index_write_bytes: Map.get(result, :bytes, 0),
            camera_summary: Map.get(result, :summary)
          }

        {:ok, Map.fetch!(result, :index), stats |> put_upsert_timing(started_ms)}

      _other ->
        :error
    end
  end

  defp prepare_fast_batch_request(%{
         volume: %Volume{} = volume,
         camera: camera_name,
         deleted_hour_keys: deleted_hour_keys,
         updates: updates,
         opts: opts
       })
       when is_binary(camera_name) and is_list(updates) and is_list(opts) do
    deleted_hour_keys = hour_key_set(deleted_hour_keys)

    updates =
      updates
      |> normalize_hour_updates()
      |> Enum.filter(&(&1.camera == camera_name))

    if MapSet.size(deleted_hour_keys) == 0 and updates == [] do
      {:fallback, volume, camera_name, deleted_hour_keys, updates, opts}
    else
      writer_id = writer_id(volume, opts)
      index_path = path(volume, camera_name, writer_id: writer_id)
      cidx_path = CameraIndexCidx.path_for_term_path(index_path)
      cidx_opts = opts_with_camera_cidx_retention(camera_name, opts)

      {:ok,
       %{
         key: {volume.id, camera_name},
         volume: volume,
         camera: camera_name,
         writer_id: writer_id,
         index_path: index_path,
         cidx_path: cidx_path,
         deleted_hour_keys: deleted_hour_keys,
         updates: updates,
         original_opts: opts,
         cidx_opts: cidx_opts,
         started_ms: monotonic_ms()
       }}
    end
  end

  defp prepare_fast_batch_request(_request), do: {:error, :invalid_request}

  defp apply_prepared_fast_batch([]), do: {:ok, %{}}

  defp apply_prepared_fast_batch(requests) do
    requests
    |> Enum.group_by(& &1.volume.id)
    |> Enum.reduce_while({:ok, %{}}, fn {_volume_id, volume_requests}, {:ok, acc} ->
      [%{volume: volume, cidx_opts: opts} | _] = volume_requests

      cidx_requests =
        Enum.map(volume_requests, fn request ->
          %{
            path: request.cidx_path,
            volume_id: volume.id,
            camera: request.camera,
            writer_id: request.writer_id,
            deleted_hour_keys: request.deleted_hour_keys,
            updates: request.updates,
            trusted_updates?:
              Keyword.get(request.cidx_opts, :trusted_single_camera_updates?, false),
            opts: request.cidx_opts
          }
        end)

      batch_opts =
        opts
        |> Keyword.put(:io_lane, :camera_index_materializer)
        |> Keyword.put(:io_volume, volume)

      case CameraIndexCidx.patch_hour_changes_batch(cidx_requests, batch_opts) do
        {:ok, results} ->
          results =
            volume_requests
            |> Enum.zip(results)
            |> Map.new(fn {request, result} -> {request.key, result} end)

          {:cont, {:ok, Map.merge(acc, results)}}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp finish_fast_batch_request(request, {:ok, result}) do
    {:ok, cache_ms} =
      timed_ok(fn ->
        CameraIndexCache.invalidate(request.index_path)
        CameraIndexCache.invalidate_dir(Path.dirname(request.index_path))
        :ok
      end)

    stats =
      %{
        added_hours: Map.get(result, :added_hours, 0),
        updated_hours: Map.get(result, :updated_hours, 0),
        upserted_hours: Map.get(result, :upserted_hours, 0),
        deleted_hours: MapSet.size(request.deleted_hour_keys),
        camera_index_load_last_ms: Map.get(result, :read_ms, 0),
        camera_index_compact_last_ms: 0,
        camera_index_build_last_ms: 0,
        camera_index_encode_last_ms: Map.get(result, :encode_ms, 0),
        camera_index_write_last_ms: Map.get(result, :write_ms, 0),
        camera_index_rename_last_ms: 0,
        camera_index_cache_last_ms: cache_ms,
        camera_index_write_bytes: Map.get(result, :bytes, 0),
        camera_summary: Map.get(result, :summary)
      }

    {:ok, Map.fetch!(result, :index), stats |> put_upsert_timing(request.started_ms)}
  end

  defp finish_fast_batch_request(request, {:error, _reason}) do
    apply_hour_changes_fast_with_stats(
      request.volume,
      request.camera,
      request.deleted_hour_keys,
      request.updates,
      request.original_opts
    )
  end

  defp empty_upsert_stats do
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
      camera_index_cache_ms_total: 0
    }
  end

  defp put_upsert_timing(stats, started_ms) do
    elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)

    stats
    |> Map.put(:camera_index_flushes, 1)
    |> Map.put(:camera_index_last_ms, elapsed_ms)
    |> Map.put(:camera_index_max_ms, elapsed_ms)
    |> Map.put(:camera_index_ms_total, elapsed_ms)
    |> put_single_timing_total(:camera_index_load)
    |> put_single_timing_total(:camera_index_compact)
    |> put_single_timing_total(:camera_index_build)
    |> put_single_timing_total(:camera_index_encode)
    |> put_single_timing_total(:camera_index_write)
    |> put_single_timing_total(:camera_index_rename)
    |> put_single_timing_total(:camera_index_cache)
  end

  defp put_single_timing_total(stats, prefix) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"
    elapsed_ms = int_stat(stats, last_key)

    stats
    |> Map.put(max_key, elapsed_ms)
    |> Map.put(total_key, elapsed_ms)
  end

  defp maybe_repair_rebuilt_writer_indexes(volume, camera_name, index, opts) do
    if Keyword.get(opts, :repair_writer_placement_bytes, true) do
      repair_writer_placement_bytes(volume, camera_name, index, opts)
    else
      {:ok, empty_repair_stats()}
    end
  end

  defp empty_repair_stats do
    %{
      writer_indexes: 0,
      changed_placements: 0,
      unresolved_placements: 0,
      saved_indexes: 0,
      skipped_indexes: 0,
      load_errors: 0
    }
  end

  defp merge_repair_stats(left, right) do
    %{
      writer_indexes: Map.get(left, :writer_indexes, 0) + Map.get(right, :writer_indexes, 0),
      changed_placements:
        Map.get(left, :changed_placements, 0) + Map.get(right, :changed_placements, 0),
      unresolved_placements:
        Map.get(left, :unresolved_placements, 0) + Map.get(right, :unresolved_placements, 0),
      saved_indexes: Map.get(left, :saved_indexes, 0) + Map.get(right, :saved_indexes, 0),
      skipped_indexes: Map.get(left, :skipped_indexes, 0) + Map.get(right, :skipped_indexes, 0),
      load_errors: Map.get(left, :load_errors, 0) + Map.get(right, :load_errors, 0)
    }
  end

  defp maybe_clear_reader_cache_after_repair(%{saved_indexes: saved}, opts) when saved > 0,
    do: maybe_clear_reader_cache(opts)

  defp maybe_clear_reader_cache_after_repair(_stats, _opts), do: :ok

  defp repair_writer_index_path(volume, camera_name, index_path, source_bytes, opts) do
    repair_opts =
      opts
      |> Keyword.put(:camera_index_cache, false)
      |> Keyword.put(:validate_loaded_placements, false)
      |> Keyword.put(:validate_loaded_segments, false)

    case load_index_path(index_path, volume.id, camera_name, repair_opts) do
      {:ok, index} ->
        {index, repair_stats} = repair_index_placement_bytes(index, source_bytes)

        if repair_stats.changed_placements == 0 do
          {:ok, Map.update!(repair_stats, :skipped_indexes, &(&1 + 1))}
        else
          writer_opts =
            repair_opts
            |> Keyword.put(:writer_id, writer_id_from_index_path(index_path))
            |> Keyword.put(:clear_reader_cache, false)

          case save(volume, camera_name, index, writer_opts) do
            {:ok, _index} ->
              CameraIndexCache.invalidate(index_path)
              {:ok, Map.update!(repair_stats, :saved_indexes, &(&1 + 1))}

            {:error, _reason} = error ->
              error

            :error ->
              {:error, :camera_index_repair_failed}
          end
        end

      :error ->
        {:ok, %{empty_repair_stats() | load_errors: 1}}
    end
  end

  defp repair_index_placement_bytes(%{hours: hours} = index, source_bytes) when is_map(hours) do
    {hours, stats} =
      Enum.reduce(hours, {%{}, empty_repair_stats()}, fn {hour_key, placements}, {acc, stats} ->
        {placements, placement_stats} =
          repair_hour_placement_bytes(hour_key, List.wrap(placements), source_bytes)

        {Map.put(acc, hour_key, placements), merge_repair_stats(stats, placement_stats)}
      end)

    index = put_camera_totals(index, hours)

    {index, %{stats | writer_indexes: 1}}
  end

  defp repair_index_placement_bytes(index, _source_bytes),
    do: {index, %{empty_repair_stats() | writer_indexes: 1}}

  defp repair_hour_placement_bytes(hour_key, placements, source_bytes) do
    {placements, stats} =
      Enum.map_reduce(placements, empty_repair_stats(), fn placement, stats ->
        case Map.get(source_bytes, placement_identity(placement, hour_key)) do
          bytes when is_integer(bytes) and bytes > 0 ->
            changed? = placement_bytes_repair_needed?(placement, bytes)
            placement = put_placement_bytes(placement, bytes)

            stats =
              if changed?,
                do: Map.update!(stats, :changed_placements, &(&1 + 1)),
                else: stats

            {placement, stats}

          _missing ->
            stats =
              if unknown_placement_bytes?(placement),
                do: Map.update!(stats, :unresolved_placements, &(&1 + 1)),
                else: stats

            {placement, stats}
        end
      end)

    {placements, stats}
  end

  defp placement_byte_lookup(%{hours: hours}) when is_map(hours) do
    hours
    |> Enum.flat_map(fn {hour_key, placements} ->
      placements
      |> List.wrap()
      |> Enum.flat_map(fn placement ->
        case placement_bytes(placement) do
          bytes when is_integer(bytes) and bytes > 0 ->
            [{placement_identity(placement, hour_key), bytes}]

          _other ->
            []
        end
      end)
    end)
    |> Map.new()
  end

  defp placement_byte_lookup(_index), do: %{}

  defp placement_bytes_repair_needed?(placement, bytes) do
    summary = Map.get(placement, :summary)

    Map.get(placement, :bytes) != bytes or
      (is_map(summary) and Map.get(summary, :bytes) != bytes)
  end

  defp unknown_placement_bytes?(placement) do
    case Map.get(placement, :bytes) do
      bytes when is_integer(bytes) and bytes > 0 -> false
      0 -> placement_count(placement) > 0
      _other -> true
    end
  end

  defp put_placement_bytes(placement, bytes) do
    placement = Map.put(placement, :bytes, bytes)

    case Map.get(placement, :summary) do
      summary when is_map(summary) ->
        Map.put(placement, :summary, Map.put(summary, :bytes, bytes))

      _other ->
        placement
    end
  end

  defp merge_upsert_stats(left, right) do
    %{
      added_hours: sum_stat(left, right, :added_hours),
      updated_hours: sum_stat(left, right, :updated_hours),
      upserted_hours: sum_stat(left, right, :upserted_hours),
      camera_index_flushes: sum_stat(left, right, :camera_index_flushes),
      camera_index_last_ms: last_stat(left, right, :camera_index_last_ms, :camera_index_flushes),
      camera_index_max_ms: max_stat(left, right, :camera_index_max_ms),
      camera_index_ms_total: sum_stat(left, right, :camera_index_ms_total)
    }
    |> merge_timing_stats(left, right, :camera_index_load)
    |> merge_timing_stats(left, right, :camera_index_compact)
    |> merge_timing_stats(left, right, :camera_index_build)
    |> merge_timing_stats(left, right, :camera_index_encode)
    |> merge_timing_stats(left, right, :camera_index_write)
    |> merge_timing_stats(left, right, :camera_index_rename)
    |> merge_timing_stats(left, right, :camera_index_cache)
  end

  defp merge_timing_stats(acc, left, right, prefix) do
    last_key = :"#{prefix}_last_ms"
    max_key = :"#{prefix}_max_ms"
    total_key = :"#{prefix}_ms_total"

    acc
    |> Map.put(last_key, last_stat(left, right, last_key, :camera_index_flushes))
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

  defp put_camera_totals(index, hours) do
    totals = hour_totals(hours)

    index
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:hour_count, totals.hours)
    |> Map.put(:segment_count, totals.segments)
    |> Map.put(:bytes, totals.bytes)
    |> Map.put(:from_unix_ms, hours_from_unix_ms(hours))
    |> Map.put(:to_unix_ms, hours_to_unix_ms(hours))
    |> Map.put(:latest_segment_unix_ms, hours_latest_segment_unix_ms(hours))
    |> Map.put(:hours, hours)
  end

  defp empty_index(%Volume{id: volume_id}, camera_name, writer_id) do
    %{
      version: @version,
      volume_id: volume_id,
      writer_id: writer_id,
      camera: camera_name,
      updated_at_unix: System.system_time(:second),
      hour_count: 0,
      segment_count: 0,
      bytes: 0,
      retention_pending_count: 0,
      hours: %{}
    }
  end

  def summary(index) do
    %{
      camera: index.camera,
      from_unix_ms: Map.get(index, :from_unix_ms),
      to_unix_ms: Map.get(index, :to_unix_ms),
      latest_segment_unix_ms: Map.get(index, :latest_segment_unix_ms),
      hour_count: Map.get(index, :hour_count, 0),
      segment_count: Map.get(index, :segment_count, 0),
      bytes: Map.get(index, :bytes, 0),
      retention_pending_count: Map.get(index, :retention_pending_count, 0),
      updated_at_unix: Map.get(index, :updated_at_unix),
      generation: Map.get(index, :generation),
      fingerprint: Map.get(index, :fingerprint)
    }
    |> drop_nil_values()
  end

  defp indexes_for_config(%Config{} = config, camera_name, opts) do
    config
    |> storage_volumes(camera_name, opts)
    |> Enum.flat_map(fn volume ->
      case load_or_build_readonly(volume, camera_name, opts) do
        {:ok, index} -> [{volume, index}]
        :error -> []
      end
    end)
  end

  defp load_or_build_readonly(volume, camera_name, opts) do
    case load(volume, camera_name, opts) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        if rebuild_missing_camera_index?(opts) do
          index =
            build(
              volume,
              camera_name,
              opts
              |> Keyword.put(:write, false)
              |> Keyword.put(:read_only_indexes, true)
            )

          if map_size(index.hours) == 0 do
            :error
          else
            {:ok, index}
          end
        else
          :error
        end
    end
  end

  defp rebuild_missing_camera_index?(opts) do
    Keyword.get(opts, :rebuild_missing_camera_index, true) != false
  end

  defp storage_volumes(%Config{} = config, camera_name, opts) do
    online_ids = online_volume_ids(Keyword.get(opts, :status_snapshot))

    config
    |> Config.storage_volumes()
    |> Enum.filter(fn volume ->
      volume.enabled != false and (is_nil(online_ids) or MapSet.member?(online_ids, volume.id))
    end)
    |> Enum.filter(&volume_may_have_camera?(&1, camera_name, opts))
  end

  defp volume_may_have_camera?(volume, camera_name, opts) do
    if Keyword.get(opts, :use_volume_index, true) == false do
      true
    else
      case load_volume_index_for_read(volume, camera_name, opts) do
        {:ok, %{cameras: cameras}} when is_map(cameras) ->
          Map.has_key?(cameras, camera_name) or
            RawFileIO.dir?(ArchiveStorage.camera_path(volume, camera_name),
              source: :camera_index_volume_camera_dir
            )

        :error ->
          true
      end
    end
  end

  defp load_volume_index_for_read(volume, _camera_name, opts) do
    VolumeIndex.load(volume, opts)
  end

  defp actual_delta_overlays(%Config{} = config, camera_name, opts) do
    online_ids = online_volume_ids(Keyword.get(opts, :status_snapshot))
    delta_opts = actual_delta_overlay_opts(opts)

    config
    |> Config.storage_volumes()
    |> Enum.filter(fn volume ->
      volume.enabled != false and (is_nil(online_ids) or MapSet.member?(online_ids, volume.id))
    end)
    |> Enum.reduce(%{}, fn volume, acc ->
      case HourIndexCache.camera_delta(volume.id, camera_name, delta_opts) do
        %{entries: entries} = delta when is_list(entries) and entries != [] ->
          Map.put(acc, volume.id, %{volume: volume, delta: delta})

        _empty ->
          acc
      end
    end)
  end

  defp actual_delta_overlay_opts(opts) do
    opts
    |> Keyword.put(:include_applied?, true)
    |> Keyword.delete(:materializable_only?)
  end

  defp apply_actual_delta_overlay(index, _volume, nil, _opts), do: index

  defp apply_actual_delta_overlay(index, %Volume{} = volume, %{entries: entries}, opts)
       when is_map(index) and is_list(entries) do
    writer_id = writer_id(volume, opts)
    hour_writer_id = hour_index_writer_id(volume, opts)

    hours =
      Enum.reduce(entries, Map.get(index, :hours, %{}), fn entry, hours ->
        apply_actual_delta_entry(hours, volume, entry, writer_id, hour_writer_id)
      end)

    put_camera_totals(index, hours)
  end

  defp apply_actual_delta_overlay(index, _volume, _delta, _opts), do: index

  defp actual_delta_present_ranges(%{state: :present, hour_index: hour_index})
       when is_map(hour_index) do
    hour_index
    |> Map.get(:summary)
    |> summary_ranges()
    |> Enum.flat_map(&normalize_index_range/1)
  end

  defp actual_delta_present_ranges(_entry), do: []

  defp apply_actual_delta_entry(
         hours,
         %Volume{} = volume,
         %{state: :present} = entry,
         writer_id,
         hour_writer_id
       )
       when is_map(hours) do
    with hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         hour_path when is_binary(hour_path) <- Map.get(entry, :hour_path),
         hour_index when is_map(hour_index) <- Map.get(entry, :hour_index),
         true <- actual_delta_fresher_or_same?(hours, hour_key, hour_index) do
      placement =
        hour_placement(volume, hour_key, hour_path, hour_index, writer_id, hour_writer_id)

      Map.put(hours, hour_key, [placement])
    else
      _other -> hours
    end
  end

  defp apply_actual_delta_entry(
         hours,
         _volume,
         %{state: :deleted, hour_key: hour_key},
         _writer_id,
         _hour_writer_id
       )
       when is_map(hours) and is_binary(hour_key) do
    Map.delete(hours, hour_key)
  end

  defp apply_actual_delta_entry(hours, _volume, _entry, _writer_id, _hour_writer_id), do: hours

  defp actual_delta_fresher_or_same?(hours, hour_key, hour_index) do
    actual_generation = Map.get(hour_index, :generation)
    durable_generation = durable_hour_generation(hours, hour_key)

    not is_integer(actual_generation) or not is_integer(durable_generation) or
      actual_generation >= durable_generation
  end

  defp durable_hour_generation(hours, hour_key) when is_map(hours) and is_binary(hour_key) do
    hours
    |> Map.get(hour_key, [])
    |> List.wrap()
    |> Enum.map(&Map.get(&1, :generation))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> MapSet.new(& &1.id)
  end

  defp online_volume_ids(_status_snapshot), do: nil

  defp placement_entries_in_range(
         volume,
         camera_name,
         placement,
         from_unix,
         to_unix,
         segment_duration,
         opts
       ) do
    with {:ok, index} <- load_placement_hour_index(volume, camera_name, placement, opts) do
      index
      |> index_segments()
      |> Enum.filter(&segment_intersects?(&1, from_unix, to_unix, segment_duration))
      |> Enum.map(&segment_entry(index, volume, &1))
    else
      _other -> []
    end
  end

  defp placement_recent_entries(_volume, _camera_name, _placement, 0, _opts), do: []

  defp placement_recent_entries(volume, camera_name, placement, limit, opts)
       when is_integer(limit) and limit > 0 do
    with {:ok, index} <- load_placement_hour_index(volume, camera_name, placement, opts) do
      index
      |> index_segments()
      |> Enum.take(-limit)
      |> Enum.map(&segment_entry(index, volume, &1))
    else
      _other -> []
    end
  end

  defp placement_latest_entry(volume, camera_name, placement, opts) do
    with {:ok, index} <- load_placement_hour_index(volume, camera_name, placement, opts),
         segment when is_map(segment) <- index_segments(index) |> List.last() do
      segment_entry(index, volume, segment)
    else
      _other -> nil
    end
  end

  defp load_placement_hour_index(%Volume{} = volume, camera_name, placement, opts) do
    with hour_path when is_binary(hour_path) <- Map.get(placement, :hour_path) do
      full_path = Path.join(volume.root, hour_path)
      generation = Map.get(placement, :generation)

      opts =
        opts
        |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))
        |> Keyword.put_new(:hour_index_cache_volume_id, volume.id)

      cond do
        actual_index_hour_read_enabled?(opts) ->
          hour_key = Map.get(placement, :hour_key) || hour_path_to_key(hour_path, camera_name)

          case ActualIndexState.hidx_hour_snapshot(volume, camera_name, hour_key, full_path, opts) do
            {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
            _other -> :error
          end

        Keyword.get(opts, :ensure_indexes, false) ->
          hour_key = Map.get(placement, :hour_key) || hour_path_to_key(hour_path, camera_name)

          case HourIndex.ensure(camera_name, hour_key, full_path, opts) do
            {:ok, index} -> {:ok, index}
            :error -> :error
          end

        true ->
          case HourIndexCache.get_or_load(
                 volume.id,
                 hour_path,
                 generation,
                 fn -> HourIndex.load(full_path, opts) end,
                 opts
               ) do
            {:ok, index} -> {:ok, index}
            :error -> :error
          end
      end
    else
      _other -> :error
    end
  end

  defp hour_path_to_key(hour_path, camera_name) do
    hour_path
    |> String.split("/", trim: true)
    |> case do
      ["segments", ^camera_name | parts] -> Path.join(parts)
      parts -> Path.join(parts)
    end
  end

  defp actual_index_hour_read_enabled?(opts) do
    not Keyword.get(opts, :actual_index_internal?, false) and
      Keyword.get(opts, :read_from_actual_index?, true) != false
  end

  defp index_segments(%{segments: segments}) when is_list(segments), do: segments
  defp index_segments(_index), do: []

  defp segment_entry(index, %Volume{} = volume, segment) do
    relative = Path.join(index.hour_key, segment.filename)

    %{
      relative: relative,
      unix: segment.unix,
      unix_ms: Map.get(segment, :unix_ms, segment.unix * 1_000),
      hour_key: index.hour_key,
      duration: Map.get(segment, :duration),
      duration_exact: Map.get(segment, :duration_exact),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time),
      layout: Map.get(segment, :layout) || index.layout,
      size: Map.get(segment, :size),
      volume_id: volume.id,
      full_path: ArchiveStorage.segment_path(volume, index.camera, relative)
    }
    |> drop_nil_values()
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

  defp load_or_ensure_hour_index(volume, camera_name, hour_key, hour_path, opts) do
    cond do
      actual_index_hour_read_enabled?(opts) ->
        load_actual_hour_index(volume, camera_name, hour_key, hour_path, opts)

      prefer_existing_hour_indexes?(opts) ->
        hour_opts = Keyword.put(opts, :validate_loaded_segments, false)

        result =
          if Keyword.get(opts, :repair_existing_hour_index_summaries, false) do
            HourIndex.repair_summary_from_segments(hour_path, hour_opts)
          else
            HourIndex.load_summary(hour_path, hour_opts)
          end

        case result do
          {:ok, _index} = ok ->
            ok

          :error ->
            if Keyword.get(opts, :strict_existing_hour_indexes, false) do
              :error
            else
              ensure_rebuild_or_build_hour_index(camera_name, hour_key, hour_path, opts)
            end
        end

      Keyword.get(opts, :write, true) == false or Keyword.get(opts, :read_only_indexes, false) ->
        case HourIndex.load_summary(hour_path, opts) do
          {:ok, _index} = ok ->
            ok

          :error ->
            {:ok, camera_name |> HourIndex.build(hour_key, hour_path, opts) |> hour_summary()}
        end

      true ->
        HourIndex.ensure_summary(camera_name, hour_key, hour_path, opts)
    end
  end

  defp ensure_rebuild_or_build_hour_index(camera_name, hour_key, hour_path, opts) do
    if Keyword.get(opts, :write, true) == false or Keyword.get(opts, :read_only_indexes, false) do
      {:ok, camera_name |> HourIndex.build(hour_key, hour_path, opts) |> hour_summary()}
    else
      with {:ok, index} <- HourIndex.rebuild(camera_name, hour_key, hour_path, opts) do
        {:ok, hour_summary(index)}
      end
    end
  end

  defp load_actual_hour_index(%Volume{} = volume, camera_name, hour_key, hour_path, opts) do
    case ActualIndexState.hidx_hour_snapshot(volume, camera_name, hour_key, hour_path, opts) do
      {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
      _other -> :error
    end
  end

  defp hour_summary(index) when is_map(index) do
    Map.drop(index, [:segments])
  end

  defp prefer_existing_hour_indexes?(opts) do
    Keyword.get(opts, :prefer_existing_hour_indexes, false) and
      not Keyword.get(opts, :rebuild_hour_indexes, false) and
      not Keyword.get(opts, :force_hour_index_rebuild, false)
  end

  defp hour_index_progress(progress, _camera_name, _hour_key, _hour_index, _hours_total, _totals)
       when not is_function(progress, 1),
       do: nil

  defp hour_index_progress(progress, camera_name, hour_key, hour_index, hours_total, totals) do
    fn update ->
      hour_segments = Map.get(update, :hourSegmentsIndexed, 0)

      emit_camera_progress(progress, %{
        phase: Map.get(update, :phase, "hour_progress"),
        cameraName: camera_name,
        currentHour: hour_key,
        cameraHoursDone: hour_index,
        cameraHoursTotal: hours_total,
        cameraHourSegmentsDone: Map.get(update, :hourSegmentsDone),
        cameraHourSegmentsTotal: Map.get(update, :hourSegmentsTotal),
        hours: totals.hours,
        segments: totals.segments + hour_segments,
        retentionPending: totals.retention_pending
      })
    end
  end

  defp emit_camera_progress(progress, update) when is_function(progress, 1) do
    key = {__MODULE__, :camera_index_progress}
    now = System.monotonic_time(:millisecond)
    last = Process.get(key)
    interval = progress_interval_ms()

    if is_nil(last) or now - last >= interval do
      Process.put(key, now)
      progress.(update)
    end
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp emit_camera_progress(_progress, _update), do: :ok

  defp progress_interval_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_catalog_camera_progress_interval_ms,
      @default_progress_interval_ms
    )
    |> normalize_progress_interval_ms()
  end

  defp normalize_progress_interval_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_progress_interval_ms(_value), do: @default_progress_interval_ms

  defp hour_placement(%Volume{root: root}, hour_key, hour_path, index, _writer_id, hour_writer_id) do
    %{
      hour_key: hour_key,
      hour_path: Path.relative_to(hour_path, root),
      index_file: HourIndex.filename(hour_index_writer_id: hour_writer_id),
      from_unix_ms: get_in(index, [:summary, :from_unix_ms]),
      to_unix_ms: get_in(index, [:summary, :to_unix_ms]),
      segment_count: get_in(index, [:summary, :count]) || 0,
      bytes: hour_index_bytes(index),
      latest_segment_unix_ms: get_in(index, [:summary, :to_unix_ms]),
      generation: Map.get(index, :generation),
      status: :online,
      retention_pending: false,
      fingerprint: Map.get(index, :folder_fingerprint),
      summary: Map.get(index, :summary)
    }
    |> drop_nil_values()
  end

  defp index_ranges(%{hours: hours}) when is_map(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.flat_map(&summary_ranges/1)
  end

  defp index_ranges(_index), do: []

  defp summary_ranges(%{summary: %{ranges: ranges}}) when is_list(ranges), do: ranges
  defp summary_ranges(%{ranges: ranges}) when is_list(ranges), do: ranges
  defp summary_ranges(_placement), do: []

  defp normalize_index_range(%{from: from, duration: duration})
       when is_number(from) and is_number(duration) and duration > 0 do
    [%{from: from, duration: duration}]
  end

  defp normalize_index_range(%{"from" => from, "duration" => duration})
       when is_number(from) and is_number(duration) and duration > 0 do
    [%{from: from, duration: duration}]
  end

  defp normalize_index_range(_range), do: []

  defp overlay_actual_delete_ranges(
         ranges,
         %Volume{} = volume,
         camera_name,
         segment_duration,
         opts
       )
       when is_list(ranges) and is_binary(camera_name) do
    if Keyword.get(opts, :actual_delete_overlay, true) do
      case ActualDeleteState.hidden_ranges(volume, camera_name, segment_duration, opts) do
        [] -> ranges
        hidden_ranges -> subtract_ranges(ranges, hidden_ranges)
      end
    else
      ranges
    end
  end

  defp overlay_actual_delete_ranges(ranges, _volume, _camera_name, _segment_duration, _opts),
    do: ranges

  defp subtract_ranges(ranges, hidden_ranges) do
    hidden_ranges =
      hidden_ranges
      |> Enum.flat_map(&normalize_index_range/1)
      |> Enum.sort_by(& &1.from)

    ranges
    |> Enum.flat_map(&normalize_index_range/1)
    |> Enum.flat_map(fn range ->
      Enum.reduce(hidden_ranges, [range], fn hidden, visible ->
        Enum.flat_map(visible, &subtract_range(&1, hidden))
      end)
    end)
  end

  defp subtract_range(%{from: from, duration: duration} = range, %{
         from: hidden_from,
         duration: hidden_duration
       })
       when is_number(from) and is_number(duration) and is_number(hidden_from) and
              is_number(hidden_duration) do
    range_to = from + duration
    hidden_to = hidden_from + hidden_duration

    cond do
      hidden_to <= from or hidden_from >= range_to ->
        [range]

      true ->
        [
          maybe_range(from, hidden_from - from),
          maybe_range(hidden_to, range_to - hidden_to)
        ]
        |> Enum.reject(&is_nil/1)
    end
  end

  defp subtract_range(range, _hidden), do: [range]

  defp maybe_range(_from, duration) when not is_number(duration) or duration <= 0, do: nil
  defp maybe_range(from, duration), do: %{from: from, duration: duration}

  defp merge_ranges([], _segment_duration), do: []

  defp merge_ranges(ranges, segment_duration) do
    ranges
    |> Enum.sort_by(& &1.from)
    |> Enum.reduce([], &merge_range(&2, &1, segment_duration))
    |> Enum.reverse()
  end

  defp merge_range([], range, _segment_duration), do: [range]

  defp merge_range([current | rest], range, segment_duration) do
    current_end = current.from + current.duration
    range_end = range.from + range.duration
    allowed_gap = max(segment_duration * 0.5, 1)

    if range.from <= current_end + allowed_gap do
      [%{from: current.from, duration: max(current_end, range_end) - current.from} | rest]
    else
      [range, current | rest]
    end
  end

  defp placement_intersects?(placement, from_unix, to_unix) do
    placement
    |> summary_ranges()
    |> Enum.any?(&range_intersects?(&1, from_unix, to_unix))
  end

  defp range_intersects?(%{from: range_from, duration: duration}, from_unix, to_unix)
       when is_number(range_from) and is_number(duration) do
    range_to = range_from + duration
    range_from < to_unix and range_to > from_unix
  end

  defp range_intersects?(_range, _from_unix, _to_unix), do: false

  defp segment_intersects?(%{unix: segment_from} = segment, from_unix, to_unix, segment_duration)
       when is_number(segment_from) do
    segment_to = segment_from + (Map.get(segment, :duration) || segment_duration)
    segment_from < to_unix and segment_to > from_unix
  end

  defp segment_intersects?(_segment, _from_unix, _to_unix, _segment_duration), do: false

  defp entry_intersects?(entry, from_unix, to_unix, segment_duration) do
    entry_from = entry.unix
    entry_to = entry_from + Map.get(entry, :duration, segment_duration)
    entry_from < to_unix and entry_to > from_unix
  end

  defp dedupe_entries(entries, camera_name, opts) do
    entries
    |> Enum.group_by(&entry_identity/1)
    |> Enum.map(fn {_identity, group} ->
      dedupe_group(group, camera_name, opts)
    end)
  end

  defp entry_identity(entry) do
    {Map.get(entry, :unix_ms, entry.unix * 1_000), Path.basename(entry.relative)}
  end

  defp dedupe_group([entry], _camera_name, _opts), do: entry

  defp dedupe_group(entries, camera_name, opts) do
    sorted = Enum.sort_by(entries, &{Map.get(&1, :volume_id, ""), Map.get(&1, :full_path, "")})
    sizes = sorted |> Enum.map(&Map.get(&1, :size)) |> Enum.uniq()
    selected = List.first(sorted)

    cond do
      length(sizes) > 1 ->
        conflict_entry(selected, sorted, camera_name, opts)

      true ->
        checked = checksum_duplicate_entries(sorted)
        checksums = checked |> Enum.map(&Map.get(&1, :checksum)) |> Enum.uniq()

        if length(checksums) > 1 do
          conflict_entry(selected, checked, camera_name, opts)
        else
          selected
        end
    end
  end

  defp conflict_entry(selected, alternatives, camera_name, opts) do
    maybe_log_conflict(camera_name, alternatives, opts)

    selected
    |> Map.put(:conflict, true)
    |> Map.put(:conflict_alternatives, Enum.map(alternatives, &conflict_alternative/1))
  end

  defp checksum_duplicate_entries(entries) do
    Enum.map(entries, fn entry ->
      case entry |> Map.get(:full_path) |> file_sha256() do
        {:ok, checksum} ->
          Map.put(entry, :checksum, checksum)

        {:error, reason} ->
          entry
          |> Map.put(:checksum, "unavailable")
          |> Map.put(:checksum_error, reason)
      end
    end)
  end

  defp file_sha256(path) when is_binary(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      try do
        {:ok, sha256_stream(file)}
      after
        _ = :file.close(file)
      end
    else
      {:error, reason} -> {:error, Atom.to_string(reason)}
    end
  end

  defp file_sha256(_path), do: {:error, "missing_path"}

  defp sha256_stream(io) do
    io
    |> sha256_stream(:crypto.hash_init(:sha256))
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end

  defp sha256_stream(io, context) do
    case IO.binread(io, 1_048_576) do
      data when is_binary(data) -> sha256_stream(io, :crypto.hash_update(context, data))
      :eof -> context
    end
  end

  defp maybe_log_conflict(camera_name, entries, opts) do
    if Keyword.get(opts, :log_conflicts, true) do
      EventLogStore.append(:warning, "Storage catalog segment conflict: #{camera_name}", %{
        source: "storage",
        event: "storage_catalog_segment_conflict",
        camera: camera_name,
        unixMs: entries |> List.first() |> Map.get(:unix_ms),
        alternatives: Enum.map(entries, &conflict_alternative/1)
      })
    end
  end

  defp conflict_alternative(entry) do
    entry
    |> Map.take([:volume_id, :relative, :full_path, :size, :checksum, :checksum_error])
    |> drop_nil_values()
  end

  defp placement_latest_ms(%{latest_segment_unix_ms: unix_ms}) when is_integer(unix_ms),
    do: unix_ms

  defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms),
    do: unix_ms

  defp placement_latest_ms(%{summary: %{ranges: ranges}}) when is_list(ranges) do
    ranges
    |> Enum.map(fn
      %{from: from, duration: duration} when is_number(from) and is_number(duration) ->
        round((from + duration) * 1_000)

      _range ->
        0
    end)
    |> Enum.max(fn -> 0 end)
  end

  defp placement_latest_ms(_placement), do: 0

  defp placement_count(%{segment_count: count}) when is_integer(count), do: count
  defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
  defp placement_count(_placement), do: 0

  defp placement_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes >= 0, do: bytes

  defp placement_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0,
    do: bytes

  defp placement_bytes(_placement), do: 0

  defp take_recent(_entries, 0), do: []

  defp take_recent(entries, window) do
    entries
    |> Enum.reverse()
    |> Enum.take(window)
    |> Enum.reverse()
  end

  defp hour_totals(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(%{hours: 0, segments: 0, bytes: 0, retention_pending: 0}, fn placement, acc ->
      %{
        hours: acc.hours + 1,
        segments: acc.segments + placement_count(placement),
        bytes: acc.bytes + placement_bytes(placement),
        retention_pending:
          acc.retention_pending + if(Map.get(placement, :retention_pending), do: 1, else: 0)
      }
    end)
  end

  defp hour_index_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0,
    do: bytes

  defp hour_index_bytes(%{segments: segments}) when is_list(segments) do
    Enum.reduce(segments, 0, fn segment, acc ->
      case Map.get(segment, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _other -> acc
      end
    end)
  end

  defp hour_index_bytes(_index), do: 0

  defp hours_from_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&(Map.get(&1, :from_unix_ms) || get_in(&1, [:summary, :from_unix_ms])))
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> nil end)
  end

  defp hours_to_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&(Map.get(&1, :to_unix_ms) || get_in(&1, [:summary, :to_unix_ms])))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp hours_latest_segment_unix_ms(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.map(&placement_latest_ms/1)
    |> Enum.filter(&(&1 > 0))
    |> Enum.max(fn -> nil end)
  end

  defp merge_loaded_indexes(volume, camera_name, loaded_indexes, opts) do
    indexes =
      loaded_indexes
      |> Enum.map(fn {_path, index} -> index end)
      |> Enum.filter(fn
        %{camera: ^camera_name, hours: hours} when is_map(hours) -> true
        _other -> false
      end)

    deleted = deleted_hour_keys(indexes)

    hours =
      Enum.reduce(indexes, %{}, fn %{hours: hours}, acc ->
        Map.merge(acc, hours, fn _hour_key, left, right ->
          List.wrap(left) ++ List.wrap(right)
        end)
      end)
      |> dedupe_hour_placements()
      |> maybe_drop_empty_disk_placements(volume, opts)
      |> Map.drop(MapSet.to_list(deleted))

    writer_ids =
      indexes
      |> Enum.map(&Map.get(&1, :writer_id))
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()

    empty_index(volume, camera_name, Enum.join(writer_ids, "+"))
    |> Map.put(:deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
    |> put_camera_totals(hours)
  end

  defp normalize_loaded_index(%{hours: hours} = index, volume, opts) when is_map(hours) do
    hours = dedupe_hour_placements(hours)
    hours = maybe_drop_empty_disk_placements(hours, volume, opts)
    hours = Map.drop(hours, MapSet.to_list(deleted_hour_keys(index)))
    put_camera_totals(index, hours)
  end

  defp normalize_loaded_index(index, _volume, _opts), do: index

  defp maybe_repair_missing_hour_generations(index, %Volume{} = volume, camera_name, opts)
       when is_map(index) and is_binary(camera_name) do
    if Keyword.get(opts, :read_repair_missing_generation, true) do
      {index, changed?} = repair_missing_hour_generations(index, volume, opts)

      if changed? and camera_index_read_repair_write_enabled?(opts) do
        case save(volume, camera_name, index, opts) do
          {:ok, saved_index} -> saved_index
          _error -> index
        end
      else
        index
      end
    else
      index
    end
  end

  defp maybe_repair_missing_hour_generations(index, _volume, _camera_name, _opts), do: index

  defp repair_missing_hour_generations(%{hours: hours} = index, %Volume{} = volume, opts)
       when is_map(hours) do
    {hours, changed?} =
      Enum.map_reduce(hours, false, fn {hour_key, placements}, changed? ->
        {placements, placement_changed?} =
          placements
          |> List.wrap()
          |> Enum.map_reduce(false, fn placement, placement_changed? ->
            {placement, changed?} = repair_missing_hour_generation(placement, volume, opts)
            {placement, placement_changed? or changed?}
          end)

        {{hour_key, placements}, changed? or placement_changed?}
      end)

    if changed? do
      {put_camera_totals(index, Map.new(hours)), true}
    else
      {index, false}
    end
  end

  defp repair_missing_hour_generations(index, _volume, _opts), do: {index, false}

  defp repair_missing_hour_generation(%{generation: generation} = placement, _volume, _opts)
       when is_integer(generation),
       do: {placement, false}

  defp repair_missing_hour_generation(placement, %Volume{} = volume, opts)
       when is_map(placement) do
    with hour_path when is_binary(hour_path) <- Map.get(placement, :hour_path),
         full_path <- camera_index_placement_full_hour_path(volume, hour_path),
         hour_opts <-
           Keyword.put_new(opts, :hour_index_writer_id, HourIndex.writer_id_for_volume(volume)),
         {:ok, %{generation: generation} = hour_index} <-
           HourIndex.load_summary(full_path, hour_opts),
         true <- is_integer(generation) do
      placement =
        placement
        |> Map.put(:generation, generation)
        |> put_non_nil(:summary, Map.get(hour_index, :summary))
        |> put_non_nil(:from_unix_ms, get_in(hour_index, [:summary, :from_unix_ms]))
        |> put_non_nil(:to_unix_ms, get_in(hour_index, [:summary, :to_unix_ms]))
        |> put_non_nil(:segment_count, get_in(hour_index, [:summary, :count]))
        |> put_non_nil(:bytes, hour_index_bytes(hour_index))
        |> put_non_nil(:latest_segment_unix_ms, get_in(hour_index, [:summary, :to_unix_ms]))
        |> put_non_nil(:fingerprint, Map.get(hour_index, :folder_fingerprint))

      {placement, true}
    else
      _other -> {placement, false}
    end
  end

  defp repair_missing_hour_generation(placement, _volume, _opts), do: {placement, false}

  defp camera_index_placement_full_hour_path(%Volume{root: root}, hour_path)
       when is_binary(root) and is_binary(hour_path) do
    if Path.type(hour_path) == :absolute, do: hour_path, else: Path.join(root, hour_path)
  end

  defp camera_index_read_repair_write_enabled?(opts) do
    Keyword.get(opts, :write, true) != false and not Keyword.get(opts, :read_only_indexes, false)
  end

  defp deleted_hour_keys(indexes) when is_list(indexes) do
    Enum.reduce(indexes, MapSet.new(), fn index, acc ->
      MapSet.union(acc, deleted_hour_keys(index))
    end)
  end

  defp deleted_hour_keys(%{deleted_hours: hour_keys}) when is_list(hour_keys) do
    hour_keys
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp deleted_hour_keys(%{deleted_hours: %MapSet{} = hour_keys}), do: hour_keys
  defp deleted_hour_keys(_index), do: MapSet.new()

  defp hour_key_set(%MapSet{} = hour_keys) do
    hour_keys
    |> MapSet.to_list()
    |> hour_key_set()
  end

  defp hour_key_set(hour_keys) when is_list(hour_keys) do
    hour_keys
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp hour_key_set(hour_key) when is_binary(hour_key), do: MapSet.new([hour_key])
  defp hour_key_set(_hour_keys), do: MapSet.new()

  defp maybe_drop_empty_disk_placements(hours, volume, opts) do
    if validate_loaded_placements?(opts) do
      drop_empty_disk_placements(hours, volume)
    else
      hours
    end
  end

  defp validate_loaded_placements?(opts) do
    case Keyword.fetch(opts, :validate_loaded_placements) do
      {:ok, value} ->
        value not in [false, nil]

      :error ->
        # CameraIndex reads follow the same trust boundary as retention lookup:
        # ordinary reads trust the index state and do not use per-hour directory
        # scans unless a repair caller opts in explicitly.
        false
    end
  end

  defp dedupe_hour_placements(hours) when is_map(hours) do
    Map.new(hours, fn {hour_key, placements} ->
      placements =
        placements
        |> List.wrap()
        |> Enum.filter(&is_map/1)
        |> Enum.group_by(&placement_identity(&1, hour_key))
        |> Enum.map(fn {_identity, grouped} -> Enum.max_by(grouped, &placement_rank/1) end)

      {hour_key, placements}
    end)
    |> Enum.reject(fn {_hour_key, placements} -> placements == [] end)
    |> Map.new()
  end

  defp drop_empty_disk_placements(hours, %Volume{} = volume) when is_map(hours) do
    hours
    |> Map.new(fn {hour_key, placements} ->
      placements =
        placements
        |> List.wrap()
        |> Enum.filter(&placement_has_backing_files?(volume, &1))

      {hour_key, placements}
    end)
    |> Enum.reject(fn {_hour_key, placements} -> placements == [] end)
    |> Map.new()
  end

  defp placement_has_backing_files?(%Volume{root: root}, placement) when is_map(placement) do
    cond do
      placement_count(placement) <= 0 ->
        true

      not is_binary(Map.get(placement, :hour_path)) ->
        true

      true ->
        root
        |> Path.join(placement.hour_path)
        |> hour_has_segment_files?()
    end
  end

  defp placement_has_backing_files?(_volume, _placement), do: false

  defp hour_has_segment_files?(hour_path) do
    case RawFileIO.ls_optional(hour_path, source: :camera_index_hour_segment_files_ls) do
      {:ok, entries} ->
        Enum.any?(entries, fn entry ->
          String.ends_with?(entry, [".fmp4", ".mp4", ".m4s"])
        end)

      {:error, _reason} ->
        false
    end
  end

  defp maybe_compact_retention_tombstones(index, volume, camera_name, protected_hour_keys, opts) do
    if Keyword.get(opts, :compact_retention_tombstones, false) do
      volume
      |> retention_tombstone_hour_keys(camera_name, opts)
      |> MapSet.difference(protected_hour_keys)
      |> compact_tombstoned_hours(index)
    else
      index
    end
  end

  defp retention_tombstone_hour_keys(%Volume{} = volume, camera_name, opts) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> retention_tombstone_index_paths()
    |> Enum.reduce(MapSet.new(), fn index_path, acc ->
      read_retention_tombstone_hours(index_path, volume, camera_name, opts)
      |> MapSet.union(acc)
    end)
  end

  defp retention_tombstone_index_paths(camera_path) do
    camera_path
    |> safe_ls()
    |> Enum.map(&Path.join(camera_path, &1))
    |> Enum.map(&canonical_camera_index_path/1)
    |> Enum.filter(&camera_index_term_path?/1)
    |> Enum.filter(&retention_tombstone_index_path?/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp canonical_camera_index_path(path) do
    if camera_index_cidx_path?(path) do
      CameraIndexCidx.term_path_for_cidx_path(path)
    else
      path
    end
  end

  defp read_retention_tombstone_hours(index_path, volume, camera_name, opts) do
    opts =
      opts
      |> Keyword.put(:camera_index_cache, false)
      |> Keyword.put(:validate_loaded_placements, false)

    case load_index_path(index_path, volume.id, camera_name, opts) do
      {:ok, index} -> deleted_hour_keys(index)
      :error -> MapSet.new()
    end
  end

  defp compact_tombstoned_hours(deleted_hour_keys, index) do
    hours =
      index
      |> Map.get(:hours, %{})
      |> Map.drop(MapSet.to_list(deleted_hour_keys))
      |> compact_hour_placements()

    Map.put(index, :hours, hours)
  end

  defp compact_hour_placements(hours) when is_map(hours) do
    Map.new(hours, fn {hour_key, placements} ->
      {hour_key, placements |> List.wrap() |> Enum.map(&compact_hour_placement/1)}
    end)
  end

  defp compact_hour_placements(_hours), do: %{}

  defp compact_hour_placement(placement) when is_map(placement),
    do: Map.delete(placement, :ranges)

  defp compact_hour_placement(placement), do: placement

  defp placement_identity(placement, hour_key) do
    Map.get(placement, :hour_path) || Map.get(placement, :hour_key) || hour_key
  end

  defp placement_rank(placement) do
    {
      Map.get(placement, :generation, 0),
      Map.get(placement, :segment_count) || get_in(placement, [:summary, :count]) || 0,
      Map.get(placement, :latest_segment_unix_ms) || get_in(placement, [:summary, :to_unix_ms]) ||
        0
    }
  end

  defp index_paths(camera_path, volume, camera_name, opts) do
    if Keyword.get(opts, :load_writer_only, false) do
      [path(volume, camera_name, writer_id: writer_id(volume, opts))]
    else
      index_paths(camera_path, opts)
    end
  end

  defp index_paths(camera_path, opts) do
    CameraIndexCache.get_or_list_paths(
      :camera_index_paths,
      camera_path,
      fn ->
        entries = safe_ls(camera_path)

        term_paths =
          entries
          |> Enum.map(&Path.join(camera_path, &1))
          |> Enum.filter(&camera_index_term_path?/1)

        cidx_paths =
          entries
          |> Enum.map(&Path.join(camera_path, &1))
          |> Enum.filter(&camera_index_cidx_path?/1)
          |> Enum.map(&CameraIndexCidx.term_path_for_cidx_path/1)
          |> Enum.filter(&camera_index_term_path?/1)

        (term_paths ++ cidx_paths)
        |> Enum.uniq()
        |> reject_shadowed_legacy_shard_paths()
        |> Enum.sort_by(&index_path_sort_key/1)
      end,
      opts
    )
  end

  defp camera_index_term_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp camera_index_cidx_path?(path) do
    path
    |> Path.basename()
    |> String.ends_with?(".cidx")
  end

  defp retention_tombstone_index_path?(path) do
    name = Path.basename(path)

    String.starts_with?(name, @filename_prefix) and
      String.contains?(name, "-retention-shard-") and
      String.ends_with?(name, @filename_suffix)
  end

  defp reject_shadowed_legacy_shard_paths(paths) when is_list(paths) do
    primary_writer_ids =
      paths
      |> Enum.map(&writer_id_from_index_path/1)
      |> Enum.reject(&(is_nil(&1) or legacy_shard_base_writer_id(&1)))
      |> MapSet.new()

    Enum.reject(paths, fn path ->
      case path |> writer_id_from_index_path() |> legacy_shard_base_writer_id() do
        base_writer_id when is_binary(base_writer_id) ->
          MapSet.member?(primary_writer_ids, base_writer_id)

        _other ->
          false
      end
    end)
  end

  defp legacy_shard_base_writer_id(writer_id) when is_binary(writer_id) do
    Enum.find_value(["-catalog-shard-", "-retention-shard-"], fn marker ->
      case :binary.split(writer_id, marker) do
        [base_writer_id, _suffix] when base_writer_id != "" -> base_writer_id
        _other -> nil
      end
    end)
  end

  defp legacy_shard_base_writer_id(_writer_id), do: nil

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :camera_index_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp index_path_sort_key(path) do
    case Path.basename(path) do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp writer_id_from_index_path(index_path) do
    case Path.basename(index_path) do
      @filename ->
        nil

      name ->
        if String.starts_with?(name, @filename_prefix) and
             String.ends_with?(name, @filename_suffix) do
          name
          |> String.replace_prefix(@filename_prefix, "")
          |> String.replace_suffix(@filename_suffix, "")
        else
          nil
        end
    end
  end

  defp load_index_path(index_path, volume_id, camera_name, opts) do
    # Camera indexes can be hundreds of KB each on long-retention systems.
    # Keep them in the shared ETS cache, which has a byte cap, instead of a
    # writer process dictionary; otherwise long-lived ingest shards retain large
    # process heaps and RSS stays high even after the hot entry changes.
    with {:ok, index} <-
           CameraIndexCache.get_or_load(
             index_path,
             fn ->
               load_cidx_or_term_index_path(index_path, volume_id, camera_name, opts)
             end,
             opts
           ),
         :ok <- validate(index, volume_id, camera_name) do
      {:ok, index}
    else
      _other -> :error
    end
  end

  defp validate(%{camera: camera_name, hours: hours}, _volume_id, camera_name)
       when is_map(hours),
       do: :ok

  defp validate(_index, _volume_id, _camera_name), do: :error

  defp load_cidx_or_term_index_path(index_path, volume_id, camera_name, opts) do
    cidx_path = CameraIndexCidx.path_for_term_path(index_path)
    writer_id = writer_id_from_index_path(index_path)

    # Prefer .cidx without a preflight stat; old .term files remain the fallback
    # for legacy indexes and corrupt/missing runtime migration cases.
    case CameraIndexCidx.load(cidx_path, volume_id, camera_name, writer_id, opts) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        load_term_index_path(index_path, volume_id, camera_name, opts)
    end
  end

  defp load_term_index_path(index_path, volume_id, camera_name, opts) do
    with {:ok, body} <- RawFileIO.read(index_path, source: :camera_index_term_load),
         {:ok, index} <- decode(body),
         :ok <- validate(index, volume_id, camera_name) do
      {:ok, maybe_migrate_legacy_term_to_cidx(index_path, index, camera_name, opts)}
    else
      _other -> :error
    end
  end

  defp maybe_migrate_legacy_term_to_cidx(index_path, index, camera_name, opts) do
    if legacy_migration_allowed?(opts) do
      cidx_path = CameraIndexCidx.path_for_term_path(index_path)
      cidx_opts = opts_with_camera_cidx_retention(camera_name, opts)

      case CameraIndexCidx.rewrite(cidx_path, index, cidx_opts) do
        {:ok, %{index: migrated_index}} ->
          CameraIndexCache.put(index_path, {:ok, migrated_index}, opts)
          CameraIndexCache.invalidate_dir(Path.dirname(index_path))
          maybe_enqueue_legacy_term_delete(index_path, true)
          migrated_index

        _other ->
          index
      end
    else
      index
    end
  rescue
    _error -> index
  catch
    :exit, _reason -> index
  end

  defp legacy_migration_allowed?(opts) do
    Keyword.get(opts, :write, true) != false and
      not Keyword.get(opts, :read_only_indexes, false)
  end

  defp writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp hour_index_writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :hour_index_writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp decode(body) do
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp maybe_clear_reader_cache(opts) do
    if Keyword.get(opts, :clear_reader_cache, true) do
      SesameDvr.Storage.CatalogReader.clear_cache()
    end

    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp put_non_nil(map, _key, nil) when is_map(map), do: map
  defp put_non_nil(map, key, value) when is_map(map), do: Map.put(map, key, value)

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)

  defp note_actual_index_legacy_direct_read(opts) do
    unless Keyword.get(opts, :actual_index_internal?, false) do
      SesameDvr.Storage.ActualIndexState.note_legacy_camera_read()
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp note_actual_index_legacy_direct_write(opts) do
    unless Keyword.get(opts, :actual_index_internal?, false) do
      SesameDvr.Storage.ActualIndexState.note_legacy_camera_write()
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end
end
