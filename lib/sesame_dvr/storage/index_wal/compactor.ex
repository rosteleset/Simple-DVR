defmodule SesameDvr.Storage.IndexWal.Compactor do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.IndexWal
  alias SesameDvr.Storage.IndexWal.Checkpoint
  alias SesameDvr.Storage.IndexWal.LogicalView
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.IndexWal.Overlay
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Storage.VolumeIndex

  @archive_hour_types [:segment_added, :segment_deleted, :hour_deleted, :hour_summary_upsert]
  @preview_hour_types [:preview_added, :preview_deleted]
  @timelapse_hour_types [:timelapse_segment_added, :timelapse_segment_deleted]
  @media_hour_types @preview_hour_types ++ @timelapse_hour_types
  @camera_summary_types [:camera_summary_upsert]
  @supported_types @archive_hour_types ++ @media_hour_types ++ @camera_summary_types
  @default_max_mutations 10_000
  @default_max_hours 1_000
  @default_max_cameras 1_000

  def compact_once(root, opts \\ []) when is_binary(root) and is_list(opts) do
    max_mutations = option_int(opts, :max_mutations, @default_max_mutations)
    max_hours = option_int(opts, :max_hours, @default_max_hours)
    max_cameras = option_int(opts, :max_cameras, @default_max_cameras)
    budget = compaction_budget(opts)
    opts = put_write_budget(opts, budget)
    opts = Keyword.merge(opts, max_hours: max_hours, max_cameras: max_cameras)

    with {:ok, %{mutations: mutations, overlay: overlay, stats: replay_stats}} <-
           IndexWal.replay(root, replay_opts(opts, max_mutations, max_hours, max_cameras)),
         :ok <- validate_replay_tail(replay_stats),
         :ok <- validate_replay_overlay_budget(replay_stats),
         :ok <- validate_budget(mutations, max_mutations),
         :ok <- validate_wall_budget(budget, :replay),
         {:ok, plan} <- build_plan(mutations, overlay, opts),
         :ok <- validate_wall_budget(budget, :plan),
         {:ok, materialized} <- materialize_plan(plan, overlay, opts, budget),
         materialized = put_written_bytes(materialized, budget),
         {:ok, checkpointed_shards} <- maybe_checkpoint(root, replay_stats, materialized, opts) do
      {:ok,
       %{
         mutations: length(mutations),
         hours: length(plan.hours),
         preview_hours: length(plan.preview_hours),
         timelapse_hours: length(plan.timelapse_hours),
         materialized: Map.put(materialized, :checkpointed, checkpointed_shards > 0),
         checkpointed: checkpointed_shards > 0,
         checkpointed_shards: checkpointed_shards,
         replay: replay_stats
       }}
    end
  end

  defp validate_replay_tail(%{invalidRecords: 0}), do: :ok
  defp validate_replay_tail(%{invalidRecords: count}), do: {:error, {:invalid_wal_records, count}}

  defp validate_replay_overlay_budget(%{overlayLimitExceeded: true} = replay_stats) do
    {:error,
     {:overlay_too_large,
      %{
        max_overlay_heap_bytes: Map.get(replay_stats, :maxOverlayHeapBytes, 0),
        rejected_overlay_heap_bytes: Map.get(replay_stats, :rejectedOverlayHeapBytes, 0),
        rejected_overlay_total_entries: Map.get(replay_stats, :rejectedOverlayTotalEntries, 0),
        tail_bytes: Map.get(replay_stats, :tailBytes, 0)
      }}}
  end

  defp validate_replay_overlay_budget(_replay_stats), do: :ok

  defp replay_opts(opts, max_mutations, max_hours, max_cameras) do
    # Hour/camera budgets must stop WAL replay before a mutation enters the overlay.
    # maybe_checkpoint/4 advances shard offsets for the replayed byte prefix, so trimming
    # the plan after replay would be able to checkpoint mutations that were not materialized.
    [
      into: :overlay,
      from_checkpoint: true,
      max_mutations: max_mutations,
      compaction_key_budget: %{max_hours: max_hours, max_cameras: max_cameras}
    ] ++
      Keyword.take(opts, [:max_overlay_heap_bytes, :max_record_bytes, :max_replay_record_bytes])
  end

  defp validate_budget(mutations, max_mutations) do
    if length(mutations) <= max_mutations do
      :ok
    else
      {:error, {:budget_exhausted, %{mutations: length(mutations), max_mutations: max_mutations}}}
    end
  end

  defp build_plan(mutations, %Overlay{} = overlay, opts) do
    with :ok <- validate_supported_mutations(mutations) do
      hour_result =
        mutations
        |> Enum.reduce_while({:ok, %{}}, fn mutation, {:ok, acc} ->
          case hour_plan_entry(mutation, overlay) do
            :skip ->
              {:cont, {:ok, acc}}

            {:ok, entry} ->
              key = {entry.volume.id, entry.camera, entry.hour_key}
              {:cont, {:ok, Map.update(acc, key, entry, &merge_hour_entry(&1, entry))}}

            {:error, _reason} = error ->
              {:halt, error}
          end
        end)

      camera_result =
        mutations
        |> Enum.reduce_while({:ok, %{}}, fn mutation, {:ok, acc} ->
          case camera_summary_plan_entry(mutation, overlay) do
            :skip ->
              {:cont, {:ok, acc}}

            {:ok, entry} ->
              key = {entry.volume.id, entry.camera}

              {:cont, {:ok, Map.update(acc, key, entry, &merge_camera_summary_entry(&1, entry))}}

            {:error, _reason} = error ->
              {:halt, error}
          end
        end)

      media_result =
        mutations
        |> Enum.reduce_while({:ok, %{}}, fn mutation, {:ok, acc} ->
          case media_plan_entry(mutation, overlay) do
            :skip ->
              {:cont, {:ok, acc}}

            {:ok, entry} ->
              key = {entry.namespace, entry.volume.id, entry.camera, entry.hour_key}
              {:cont, {:ok, Map.update(acc, key, entry, &merge_media_entry(&1, entry))}}

            {:error, _reason} = error ->
              {:halt, error}
          end
        end)

      with {:ok, hours_by_key} <- hour_result,
           {:ok, cameras_by_key} <- camera_result,
           {:ok, media_by_key} <- media_result do
        hours =
          hours_by_key
          |> Map.values()
          |> Enum.sort_by(&{&1.volume.id, &1.camera, &1.hour_key})

        media_hours =
          media_by_key
          |> Map.values()
          |> Enum.sort_by(&{Atom.to_string(&1.namespace), &1.volume.id, &1.camera, &1.hour_key})

        preview_hours = Enum.filter(media_hours, &(&1.namespace == :preview))
        timelapse_hours = Enum.filter(media_hours, &(&1.namespace == :timelapse))
        max_hours = option_int(opts, :max_hours, @default_max_hours)
        max_cameras = option_int(opts, :max_cameras, @default_max_cameras)

        camera_summaries =
          cameras_by_key |> Map.values() |> Enum.sort_by(&{&1.volume.id, &1.camera})

        cond do
          length(hours) + length(media_hours) > max_hours ->
            {:error,
             {:budget_exhausted,
              %{hours: length(hours) + length(media_hours), max_hours: max_hours}}}

          length(camera_summaries) > max_cameras ->
            {:error,
             {:budget_exhausted, %{cameras: length(camera_summaries), max_cameras: max_cameras}}}

          true ->
            {:ok,
             %{
               hours: hours,
               camera_summaries: camera_summaries,
               preview_hours: preview_hours,
               timelapse_hours: timelapse_hours
             }}
        end
      end
    end
  end

  defp validate_supported_mutations(mutations) do
    case Enum.find(mutations, &(&1.type not in @supported_types)) do
      nil -> :ok
      %Mutation{} = mutation -> {:error, {:unsupported_mutation, mutation.type}}
    end
  end

  defp hour_plan_entry(%Mutation{type: type} = mutation, %Overlay{} = overlay)
       when type in @archive_hour_types do
    with volume_root when is_binary(volume_root) <- metadata_value(mutation, :volume_root),
         true <- is_binary(mutation.volume_id),
         true <- is_binary(mutation.camera_name),
         true <- is_binary(mutation.hour_key) do
      volume = %Volume{id: mutation.volume_id, root: volume_root}

      {:ok,
       %{
         volume: volume,
         camera: mutation.camera_name,
         hour_key: mutation.hour_key,
         hour_path: hour_path(volume, mutation),
         deleted?:
           Overlay.hour_deleted?(
             overlay,
             mutation.volume_id,
             mutation.camera_name,
             mutation.hour_key
           ),
         generation: mutation.generation,
         has_segment_add?: mutation.type == :segment_added,
         has_segment_delete?: mutation.type == :segment_deleted,
         has_summary?: mutation.type == :hour_summary_upsert
       }}
    else
      _missing_required_field ->
        {:error,
         {:missing_compaction_metadata,
          %{type: mutation.type, volume_id: mutation.volume_id, camera: mutation.camera_name}}}
    end
  end

  defp hour_plan_entry(%Mutation{type: type}, _overlay) when type in @camera_summary_types do
    :skip
  end

  defp hour_plan_entry(%Mutation{type: type}, _overlay) when type in @media_hour_types do
    :skip
  end

  defp hour_plan_entry(_mutation, _overlay), do: {:error, :unsupported_mutation}

  defp merge_hour_entry(left, right) do
    %{
      left
      | deleted?: Map.get(left, :deleted?) or Map.get(right, :deleted?),
        generation: max(left.generation, right.generation),
        has_segment_add?: Map.get(left, :has_segment_add?) or Map.get(right, :has_segment_add?),
        has_segment_delete?:
          Map.get(left, :has_segment_delete?) or Map.get(right, :has_segment_delete?),
        has_summary?: Map.get(left, :has_summary?) or Map.get(right, :has_summary?)
    }
  end

  defp camera_summary_plan_entry(
         %Mutation{type: :camera_summary_upsert} = mutation,
         %Overlay{} = overlay
       ) do
    with volume_root when is_binary(volume_root) <- metadata_value(mutation, :volume_root),
         true <- is_binary(mutation.volume_id),
         true <- is_binary(mutation.camera_name) do
      volume = %Volume{id: mutation.volume_id, root: volume_root}

      summary =
        overlay
        |> Overlay.camera_summary(mutation.volume_id, mutation.camera_name)
        |> case do
          summary when is_map(summary) -> summary
          _missing -> mutation.summary
        end
        |> normalize_camera_summary(mutation)

      {:ok,
       %{
         volume: volume,
         camera: mutation.camera_name,
         generation: mutation.generation,
         summary: summary
       }}
    else
      _missing_required_field ->
        {:error,
         {:missing_compaction_metadata,
          %{type: mutation.type, volume_id: mutation.volume_id, camera: mutation.camera_name}}}
    end
  end

  defp camera_summary_plan_entry(%Mutation{type: type}, _overlay)
       when type in @archive_hour_types do
    :skip
  end

  defp camera_summary_plan_entry(%Mutation{type: type}, _overlay)
       when type in @media_hour_types do
    :skip
  end

  defp camera_summary_plan_entry(_mutation, _overlay), do: {:error, :unsupported_mutation}

  defp media_plan_entry(%Mutation{type: type} = mutation, _overlay)
       when type in @preview_hour_types do
    with volume_root when is_binary(volume_root) <- metadata_value(mutation, :volume_root),
         true <- is_binary(mutation.volume_id),
         true <- is_binary(mutation.camera_name),
         true <- is_binary(mutation.hour_key) do
      volume = %Volume{id: mutation.volume_id, root: volume_root}

      {:ok,
       %{
         namespace: :preview,
         volume: volume,
         camera: mutation.camera_name,
         hour_key: mutation.hour_key,
         preview_dir: preview_dir(volume, mutation),
         generation: mutation.generation,
         has_add?: mutation.type == :preview_added,
         has_delete?: mutation.type == :preview_deleted
       }}
    else
      _missing_required_field ->
        {:error,
         {:missing_compaction_metadata,
          %{type: mutation.type, volume_id: mutation.volume_id, camera: mutation.camera_name}}}
    end
  end

  defp media_plan_entry(%Mutation{type: type} = mutation, _overlay)
       when type in @timelapse_hour_types do
    with volume_root when is_binary(volume_root) <- metadata_value(mutation, :volume_root),
         true <- is_binary(mutation.volume_id),
         true <- is_binary(mutation.camera_name),
         true <- is_binary(mutation.hour_key) do
      volume = %Volume{id: mutation.volume_id, root: volume_root}

      {:ok,
       %{
         namespace: :timelapse,
         volume: volume,
         camera: mutation.camera_name,
         hour_key: mutation.hour_key,
         hour_path: timelapse_hour_path(volume, mutation),
         generation: mutation.generation,
         has_add?: mutation.type == :timelapse_segment_added,
         has_delete?: mutation.type == :timelapse_segment_deleted,
         mutations: [mutation]
       }}
    else
      _missing_required_field ->
        {:error,
         {:missing_compaction_metadata,
          %{type: mutation.type, volume_id: mutation.volume_id, camera: mutation.camera_name}}}
    end
  end

  defp media_plan_entry(%Mutation{type: type}, _overlay)
       when type in @archive_hour_types or type in @camera_summary_types do
    :skip
  end

  defp media_plan_entry(_mutation, _overlay), do: {:error, :unsupported_mutation}

  defp merge_media_entry(left, right) do
    %{
      left
      | generation: max(left.generation, right.generation),
        has_add?: Map.get(left, :has_add?) or Map.get(right, :has_add?),
        has_delete?: Map.get(left, :has_delete?) or Map.get(right, :has_delete?),
        mutations: Map.get(left, :mutations, []) ++ Map.get(right, :mutations, [])
    }
  end

  defp merge_camera_summary_entry(left, right) do
    if right.generation >= left.generation, do: right, else: left
  end

  defp normalize_camera_summary(summary, %Mutation{} = mutation) when is_map(summary) do
    summary
    |> Map.put_new(:generation, mutation.generation)
    |> Map.put_new(:updated_at_unix, System.system_time(:second))
  end

  defp normalize_camera_summary(_summary, %Mutation{} = mutation) do
    %{generation: mutation.generation, updated_at_unix: System.system_time(:second)}
  end

  defp materialize_plan(
         %{
           hours: hours,
           camera_summaries: camera_summaries,
           preview_hours: preview_hours,
           timelapse_hours: timelapse_hours
         },
         %Overlay{} = overlay,
         opts,
         budget
       ) do
    with {:ok, materialized} <- materialize_hours(hours, overlay, opts, budget),
         {:ok, volume_stats} <- sync_volume_indexes(hours, opts, budget),
         {:ok, camera_summary_stats} <-
           materialize_camera_summaries(camera_summaries, opts, budget),
         {:ok, preview_stats} <- materialize_preview_hours(preview_hours, opts, budget),
         {:ok, timelapse_stats} <- materialize_timelapse_hours(timelapse_hours, budget) do
      {:ok,
       materialized
       |> merge_materialized(volume_stats)
       |> merge_materialized(camera_summary_stats)
       |> merge_materialized(preview_stats)
       |> merge_materialized(timelapse_stats)}
    end
  end

  defp materialize_camera_summaries(camera_summaries, opts, budget)
       when is_list(camera_summaries) do
    camera_summaries
    |> Enum.group_by(fn %{volume: %Volume{} = volume} -> {volume.id, volume.root} end)
    |> Enum.reduce_while({:ok, empty_volume_materialized()}, fn {_key, entries}, {:ok, acc} ->
      [%{volume: %Volume{} = volume} | _rest] = entries

      summaries =
        Map.new(entries, fn %{camera: camera, summary: summary} -> {camera, summary} end)

      opts = volume_index_opts(volume, opts)

      with :ok <- validate_wall_budget(budget, :camera_summaries),
           {:ok, _index} <- VolumeIndex.upsert_camera_summaries(volume, summaries, opts) do
        stats = %{
          upserted_cameras: map_size(summaries),
          deleted_cameras: 0,
          saved_volume_indexes: if(map_size(summaries) > 0, do: 1, else: 0),
          checkpointed: false
        }

        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp materialize_hours(hours, %Overlay{} = overlay, opts, budget) do
    Enum.reduce_while(hours, {:ok, empty_materialized()}, fn hour, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :hours),
           {:ok, hour_stats} <- materialize_hour(hour, overlay, opts) do
        {:cont, {:ok, merge_materialized(acc, hour_stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp materialize_hour(%{deleted?: true} = hour, _overlay, opts) do
    camera_opts = camera_index_opts(opts)

    with :ok <-
           CameraIndex.tombstone_hours(hour.volume, hour.camera, [hour.hour_key], camera_opts) do
      {:ok, %{deleted_hours: 1, upserted_hours: 0, saved_hour_indexes: 0, checkpointed: false}}
    end
  end

  defp materialize_hour(hour, %Overlay{} = overlay, opts) do
    hour_opts = hour_index_opts(hour.volume, opts)
    base_index = load_or_empty_hour_index(hour, hour_opts)

    logical_index =
      overlay
      |> LogicalView.apply_hour_index(hour.volume, base_index, opts)
      |> Map.put(:generation, max(Map.get(base_index, :generation, 0), hour.generation))

    camera_update = %{
      camera: hour.camera,
      hour_key: hour.hour_key,
      hour_path: hour.hour_path,
      hour_index: logical_index
    }

    with :ok <- maybe_save_hour_index(hour, base_index, logical_index, hour_opts),
         {:ok, %{stats: upsert_stats}} <-
           CameraIndex.upsert_hours_with_stats(
             hour.volume,
             [camera_update],
             camera_index_opts(opts)
           ) do
      {:ok,
       %{
         deleted_hours: 0,
         upserted_hours: Map.get(upsert_stats, :upserted_hours, 0),
         saved_hour_indexes:
           if(should_save_hour_index?(hour, base_index, logical_index), do: 1, else: 0),
         checkpointed: false
       }}
    end
  end

  defp materialize_preview_hours(preview_hours, opts, budget) when is_list(preview_hours) do
    Enum.reduce_while(preview_hours, {:ok, empty_materialized()}, fn preview_hour, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :preview_indexes),
           :ok <- materialize_preview_hour(preview_hour, opts) do
        stats = %{refreshed_preview_hours: 1, checkpointed: false}
        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp materialize_preview_hour(preview_hour, opts) do
    preview_opts = preview_index_opts(preview_hour.volume, opts)

    case PreviewCameraIndex.refresh_hour(
           preview_hour.volume,
           preview_hour.camera,
           preview_hour.hour_key,
           preview_opts
         ) do
      :ok -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp materialize_timelapse_hours(timelapse_hours, budget) when is_list(timelapse_hours) do
    Enum.reduce_while(timelapse_hours, {:ok, empty_materialized()}, fn timelapse_hour,
                                                                       {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :timelapse_indexes),
           :ok <- materialize_timelapse_hour(timelapse_hour) do
        stats = %{materialized_timelapse_hours: 1, checkpointed: false}
        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp materialize_timelapse_hour(timelapse_hour) do
    TimelapseCameraIndex.materialize_mutations(
      timelapse_hour.volume,
      timelapse_hour.camera,
      timelapse_hour.hour_key,
      Map.get(timelapse_hour, :mutations, []),
      compression_level: 0,
      append_wal: false
    )
  end

  defp maybe_checkpoint(root, replay_stats, materialized, opts) do
    if Keyword.get(opts, :checkpoint, true) == false do
      {:ok, 0}
    else
      replay_stats
      |> Map.get(:shards, [])
      |> Enum.filter(&checkpointable_shard?/1)
      |> Enum.reduce_while({:ok, 0}, fn shard, {:ok, count} ->
        offset = shard.skippedBytes + shard.completeRecordBytes

        case Checkpoint.mark(root, shard.shard, offset, %{
               source: :index_wal_compactor,
               mutations: shard.mutations,
               materialized: Map.drop(materialized, [:checkpointed])
             }) do
          :ok -> {:cont, {:ok, count + 1}}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  defp checkpointable_shard?(%{
         shard: shard,
         completeRecordBytes: bytes,
         invalidRecords: 0
       })
       when is_integer(shard) and shard >= 0 and is_integer(bytes) and bytes > 0,
       do: true

  defp checkpointable_shard?(_shard), do: false

  defp load_or_empty_hour_index(hour, opts) do
    case HourIndex.load(hour.hour_path, opts) do
      {:ok, index} -> index
      :error -> empty_hour_index(hour)
    end
  end

  defp maybe_save_hour_index(hour, base_index, logical_index, opts) do
    if should_save_hour_index?(hour, base_index, logical_index) do
      HourIndex.save(hour.hour_path, logical_index, opts)
    else
      :ok
    end
  end

  defp should_save_hour_index?(hour, base_index, logical_index) do
    index_has_segments?(logical_index) or index_has_segments?(base_index) or
      Map.get(hour, :has_segment_delete?) == true
  end

  defp empty_hour_index(hour) do
    now = System.system_time(:second)

    %{
      camera: hour.camera,
      hour_key: hour.hour_key,
      layout: nil,
      generation: hour.generation,
      created_at_unix: now,
      updated_at_unix: now,
      folder_fingerprint: nil,
      summary: %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0},
      segments: []
    }
  end

  defp index_has_segments?(%{segments: segments}) when is_list(segments), do: segments != []
  defp index_has_segments?(_index), do: false

  defp hour_path(%Volume{} = volume, %Mutation{} = mutation) do
    case metadata_value(mutation, :hour_path) do
      path when is_binary(path) -> path
      _missing -> Path.join([volume.root, "segments", mutation.camera_name, mutation.hour_key])
    end
  end

  defp preview_dir(%Volume{} = volume, %Mutation{} = mutation) do
    case metadata_value(mutation, :preview_dir) do
      path when is_binary(path) ->
        path

      _missing ->
        volume
        |> hour_path(mutation)
        |> ArchiveStorage.preview_dir_for_hour()
    end
  end

  defp timelapse_hour_path(%Volume{} = volume, %Mutation{} = mutation) do
    case metadata_value(mutation, :hour_path) do
      path when is_binary(path) ->
        path

      _missing ->
        ArchiveStorage.timelapse_hour_path(volume, mutation.camera_name, mutation.hour_key)
    end
  end

  defp hour_index_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.take([:segment_duration, :index_write_budget])
    |> Keyword.put(:compression_level, Keyword.get(opts, :compression_level, 0))
    |> Keyword.put(:fingerprint_dir_stat, false)
    |> Keyword.put(:fingerprint_samples, false)
    |> Keyword.put(:validate_loaded_segments, false)
    |> Keyword.put(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))
  end

  defp camera_index_opts(opts) do
    opts
    |> Keyword.take([:segment_duration, :index_write_budget])
    |> Keyword.put(:compression_level, Keyword.get(opts, :compression_level, 0))
    |> Keyword.put(:validate_loaded_placements, false)
    |> Keyword.put(:clear_reader_cache, false)
  end

  defp volume_index_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.take([:index_write_budget])
    |> Keyword.put(:writer_id, HourIndex.writer_id_for_volume(volume))
    |> Keyword.put(:load_writer_only, true)
    |> Keyword.put(:validate_loaded_placements, false)
    |> Keyword.put(:compression_level, Keyword.get(opts, :compression_level, 0))
  end

  defp preview_index_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.take([:index_write_budget])
    |> Keyword.put(:writer_id, HourIndex.writer_id_for_volume(volume))
    |> Keyword.put(:compression_level, Keyword.get(opts, :compression_level, 0))
  end

  defp sync_volume_indexes(hours, opts, budget) do
    hours
    |> touched_volume_cameras()
    |> Enum.reduce_while({:ok, empty_volume_materialized()}, fn {volume, cameras}, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :volume_indexes),
           {:ok, stats} <- sync_volume_index(volume, cameras, opts) do
        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp touched_volume_cameras(hours) do
    hours
    |> Enum.reduce(%{}, fn %{volume: %Volume{} = volume, camera: camera}, acc ->
      key = {volume.id, volume.root}

      Map.update(
        acc,
        key,
        %{volume: volume, cameras: MapSet.new([camera])},
        fn entry -> Map.update!(entry, :cameras, &MapSet.put(&1, camera)) end
      )
    end)
    |> Map.values()
    |> Enum.map(fn %{volume: volume, cameras: cameras} ->
      {volume, cameras |> MapSet.to_list() |> Enum.sort()}
    end)
    |> Enum.sort_by(fn {%Volume{} = volume, _cameras} -> {volume.id, volume.root} end)
  end

  defp sync_volume_index(%Volume{} = volume, cameras, opts) when is_list(cameras) do
    {camera_indexes, deleted_cameras} =
      cameras
      |> Enum.reduce({%{}, []}, fn camera, {camera_indexes, deleted_cameras} ->
        case CameraIndex.load(volume, camera, validate_loaded_placements: false) do
          {:ok, %{hours: hours} = camera_index} when is_map(hours) and map_size(hours) > 0 ->
            {Map.put(camera_indexes, camera, camera_index), deleted_cameras}

          _empty_or_missing ->
            {camera_indexes, [camera | deleted_cameras]}
        end
      end)

    opts = volume_index_opts(volume, opts)

    with {:ok, upserted} <- upsert_volume_cameras(volume, camera_indexes, opts),
         :ok <- tombstone_volume_cameras(volume, deleted_cameras, opts) do
      {:ok,
       %{
         upserted_cameras: upserted,
         deleted_cameras: length(deleted_cameras),
         saved_volume_indexes: if(upserted > 0 or deleted_cameras != [], do: 1, else: 0),
         checkpointed: false
       }}
    end
  end

  defp upsert_volume_cameras(_volume, camera_indexes, _opts) when map_size(camera_indexes) == 0 do
    {:ok, 0}
  end

  defp upsert_volume_cameras(%Volume{} = volume, camera_indexes, opts) do
    case VolumeIndex.upsert_cameras(volume, camera_indexes, opts) do
      {:ok, _index} -> {:ok, map_size(camera_indexes)}
      {:error, _reason} = error -> error
    end
  end

  defp tombstone_volume_cameras(_volume, [], _opts), do: :ok

  defp tombstone_volume_cameras(%Volume{} = volume, deleted_cameras, opts) do
    VolumeIndex.tombstone_cameras(volume, Enum.sort(deleted_cameras), opts)
  end

  defp metadata_value(%Mutation{metadata: metadata}, key)
       when is_atom(key) and is_map(metadata) do
    Map.get(metadata, key) || Map.get(metadata, Atom.to_string(key))
  end

  defp option_int(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value > 0 -> value
      _invalid -> default
    end
  end

  defp compaction_budget(opts) do
    max_wall_ms =
      case Keyword.get(opts, :max_wall_ms) do
        value when is_integer(value) and value > 0 -> value
        _disabled -> nil
      end

    max_written_bytes =
      case Keyword.get(opts, :max_written_bytes) do
        value when is_integer(value) and value > 0 -> value
        _disabled -> nil
      end

    %{
      max_wall_ms: max_wall_ms,
      write_budget: IndexWriteBudget.new(max_written_bytes),
      started_at_ms: Keyword.get(opts, :started_at_ms, System.monotonic_time(:millisecond))
    }
  end

  defp put_write_budget(opts, %{write_budget: nil}), do: opts

  defp put_write_budget(opts, %{write_budget: write_budget}) do
    Keyword.put(opts, :index_write_budget, write_budget)
  end

  defp put_written_bytes(materialized, %{write_budget: write_budget}) do
    Map.put(materialized, :written_bytes, IndexWriteBudget.written_bytes(write_budget))
  end

  defp validate_wall_budget(%{max_wall_ms: nil}, _phase), do: :ok

  defp validate_wall_budget(%{max_wall_ms: max_wall_ms, started_at_ms: started_at_ms}, phase) do
    elapsed_ms = System.monotonic_time(:millisecond) - started_at_ms

    if elapsed_ms <= max_wall_ms do
      :ok
    else
      {:error,
       {:budget_exhausted, %{phase: phase, wall_ms: elapsed_ms, max_wall_ms: max_wall_ms}}}
    end
  end

  defp empty_materialized do
    %{
      deleted_hours: 0,
      upserted_hours: 0,
      saved_hour_indexes: 0,
      upserted_cameras: 0,
      deleted_cameras: 0,
      saved_volume_indexes: 0,
      refreshed_preview_hours: 0,
      materialized_timelapse_hours: 0,
      scan_backed_timelapse_hours: 0,
      checkpointed: false
    }
  end

  defp empty_volume_materialized do
    empty_materialized()
  end

  defp merge_materialized(left, right) do
    %{
      deleted_hours: left.deleted_hours + Map.get(right, :deleted_hours, 0),
      upserted_hours: left.upserted_hours + Map.get(right, :upserted_hours, 0),
      saved_hour_indexes: left.saved_hour_indexes + Map.get(right, :saved_hour_indexes, 0),
      upserted_cameras:
        Map.get(left, :upserted_cameras, 0) + Map.get(right, :upserted_cameras, 0),
      deleted_cameras: Map.get(left, :deleted_cameras, 0) + Map.get(right, :deleted_cameras, 0),
      saved_volume_indexes:
        Map.get(left, :saved_volume_indexes, 0) + Map.get(right, :saved_volume_indexes, 0),
      refreshed_preview_hours:
        Map.get(left, :refreshed_preview_hours, 0) +
          Map.get(right, :refreshed_preview_hours, 0),
      materialized_timelapse_hours:
        Map.get(left, :materialized_timelapse_hours, 0) +
          Map.get(right, :materialized_timelapse_hours, 0),
      scan_backed_timelapse_hours:
        Map.get(left, :scan_backed_timelapse_hours, 0) +
          Map.get(right, :scan_backed_timelapse_hours, 0),
      written_bytes: Map.get(left, :written_bytes, 0) + Map.get(right, :written_bytes, 0),
      checkpointed: false
    }
  end
end
