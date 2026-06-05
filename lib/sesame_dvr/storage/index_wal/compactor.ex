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
  @default_max_hours 5
  @default_max_delete_hours 50
  @default_max_cameras 5
  # Match the worker's live-safe default. Larger shard batches are useful for
  # maintenance, but they can monopolize WAL work under active ingest pressure.
  @default_max_shards 2

  def compact_once(root, opts \\ []) when is_binary(root) and is_list(opts) do
    max_mutations = option_int(opts, :max_mutations, @default_max_mutations)
    max_hours = option_int(opts, :max_hours, @default_max_hours)
    max_delete_hours = option_int(opts, :max_delete_hours, @default_max_delete_hours)
    max_cameras = option_int(opts, :max_cameras, @default_max_cameras)
    max_shards = option_int(opts, :max_shards, @default_max_shards)
    budget = compaction_budget(opts)
    opts = put_write_budget(opts, budget)

    opts =
      Keyword.merge(opts,
        max_hours: max_hours,
        max_delete_hours: max_delete_hours,
        max_cameras: max_cameras
      )

    with {:ok, %{mutations: mutations, overlay: overlay, stats: replay_stats}} <-
           IndexWal.replay(
             root,
             replay_opts(
               opts,
               max_mutations,
               max_hours,
               max_delete_hours,
               max_cameras,
               max_shards
             )
           ),
         :ok <- validate_replay_tail(replay_stats),
         :ok <- validate_replay_overlay_budget(replay_stats),
         :ok <- validate_budget(mutations, max_mutations),
         :ok <- validate_wall_budget(budget, :replay),
         {:ok, plan} <- build_plan(mutations, overlay, opts),
         :ok <- validate_wall_budget(budget, :plan),
         {:ok, materialized} <- materialize_plan(plan, overlay, opts, budget),
         materialized = materialized |> put_written_bytes(budget) |> public_materialized(),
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

  defp replay_opts(opts, max_mutations, max_hours, max_delete_hours, max_cameras, max_shards) do
    # Hour/camera budgets must stop WAL replay before a mutation enters the overlay.
    # maybe_checkpoint/4 advances shard offsets for the replayed byte prefix, so trimming
    # the plan after replay would be able to checkpoint mutations that were not materialized.
    [
      into: :overlay,
      from_checkpoint: true,
      max_mutations: max_mutations,
      max_shards: max_shards,
      compaction_key_budget: %{
        max_hours: max_hours,
        max_delete_hours: max_delete_hours,
        max_cameras: max_cameras
      }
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

  defp build_plan(mutations, %Overlay{} = overlay, _opts) do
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

        camera_summaries =
          cameras_by_key |> Map.values() |> Enum.sort_by(&{&1.volume.id, &1.camera})

        # max_hours/max_cameras are enforced during WAL replay before a mutation
        # enters the overlay. Re-checking them here as global run limits would
        # make multi-shard compaction unsafe for dense nodes: a valid prefix from
        # two shards can contain more keys than the per-shard budget, while every
        # checkpoint still advances only over materialized byte prefixes.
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
         has_summary?: mutation.type == :hour_summary_upsert,
         snapshot_covered_candidate?: snapshot_covered_candidate?(mutation),
         mutations: [mutation]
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
        has_summary?: Map.get(left, :has_summary?) or Map.get(right, :has_summary?),
        snapshot_covered_candidate?:
          Map.get(left, :snapshot_covered_candidate?) and
            Map.get(right, :snapshot_covered_candidate?),
        mutations: Map.get(left, :mutations, []) ++ Map.get(right, :mutations, [])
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
    with {:ok, materialized} <-
           timed_materialize_phase(:archive_hours, fn ->
             materialize_hours(hours, overlay, opts, budget)
           end),
         {:ok, volume_stats} <-
           timed_materialize_phase(:volume_indexes, fn ->
             sync_volume_indexes(
               volume_sync_hours(materialized, hours),
               opts,
               budget,
               cached_camera_indexes(materialized)
             )
           end),
         {:ok, camera_summary_stats} <-
           timed_materialize_phase(:camera_summaries, fn ->
             materialize_camera_summaries(camera_summaries, opts, budget)
           end),
         {:ok, preview_stats} <-
           timed_materialize_phase(:preview_indexes, fn ->
             materialize_preview_hours(preview_hours, opts, budget)
           end),
         {:ok, timelapse_stats} <-
           timed_materialize_phase(:timelapse_indexes, fn ->
             materialize_timelapse_hours(timelapse_hours, budget)
           end) do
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
    # Keep archive materialization checkpoint-friendly on dense nodes: hour files
    # are written per WAL key, but CameraIndex writes are batched by volume and
    # camera, and the fresh indexes are reused for VolumeIndex sync. Re-loading
    # every camera after every hour was the expensive part of the first WAL tail.
    with {:ok, prepared} <- prepare_hour_materialization(hours, overlay, opts, budget),
         {:ok, tombstone_stats} <-
           tombstone_camera_hour_batches(prepared.tombstones, opts, budget),
         {:ok, upsert_stats} <- upsert_camera_hour_batches(prepared.updates, opts, budget) do
      {:ok,
       prepared.stats
       |> merge_materialized(tombstone_stats)
       |> merge_materialized(upsert_stats)}
    end
  end

  defp prepare_hour_materialization(hours, %Overlay{} = overlay, opts, budget)
       when is_list(hours) do
    initial_acc = %{batch: empty_hour_batch(), hierarchy_cache: empty_hierarchy_cache()}

    hours
    |> Enum.reduce_while({:ok, initial_acc}, fn hour, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :hours),
           {:ok, hour_result, hierarchy_cache} <-
             prepare_hour_materialization(hour, overlay, opts, acc.hierarchy_cache) do
        acc = %{
          acc
          | batch: merge_hour_batch(acc.batch, hour_result),
            hierarchy_cache: hierarchy_cache
        }

        {:cont, {:ok, acc}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, %{batch: batch, hierarchy_cache: hierarchy_cache}} ->
        {:ok, %{batch | stats: merge_materialized(batch.stats, hierarchy_cache.stats)}}

      {:error, _reason} = error ->
        error
    end
  end

  defp prepare_hour_materialization(%{deleted?: true} = hour, _overlay, _opts, hierarchy_cache) do
    {:ok,
     %{
       stats: Map.put(empty_materialized(), :volume_sync_hours, [hour]),
       updates: %{},
       tombstones: put_hour_tombstone(%{}, hour.volume, hour.camera, hour.hour_key)
     }, hierarchy_cache}
  end

  defp prepare_hour_materialization(hour, %Overlay{} = overlay, opts, hierarchy_cache) do
    hour_opts = hour_index_opts(hour.volume, opts)

    case snapshot_covered_logical_hour(hour, overlay, opts, hour_opts) do
      {:ok, logical_index} ->
        {hierarchy_coverage, hierarchy_cache} =
          snapshot_covered_hierarchy(hour, logical_index, opts, hierarchy_cache)

        with {:ok, result} <-
               prepared_hour_result(
                 hour,
                 logical_index,
                 false,
                 true,
                 hierarchy_coverage
               ) do
          {:ok, result, hierarchy_cache}
        end

      :miss ->
        with {:ok, result} <- prepare_saved_hour_materialization(hour, overlay, opts, hour_opts) do
          {:ok, result, hierarchy_cache}
        end
    end
  end

  defp prepare_saved_hour_materialization(hour, %Overlay{} = overlay, opts, hour_opts) do
    base_index = load_or_empty_hour_index(hour, hour_opts)

    logical_index =
      overlay
      |> LogicalView.apply_hour_index(hour.volume, base_index, opts)
      |> Map.put(:generation, max(Map.get(base_index, :generation, 0), hour.generation))

    save_hour_index? = should_save_hour_index?(hour, base_index, logical_index)

    with :ok <- maybe_save_hour_index(hour, logical_index, hour_opts, save_hour_index?) do
      prepared_hour_result(hour, logical_index, save_hour_index?, false, :none)
    end
  end

  defp prepared_hour_result(
         hour,
         logical_index,
         save_hour_index?,
         snapshot_covered?,
         hierarchy_coverage
       ) do
    camera_covered? = covered_camera?(hierarchy_coverage)
    volume_covered? = covered_volume?(hierarchy_coverage)
    camera_index = covered_camera_index(hierarchy_coverage)

    camera_update = %{
      camera: hour.camera,
      hour_key: hour.hour_key,
      hour_path: hour.hour_path,
      hour_index: logical_index
    }

    {:ok,
     %{
       stats:
         empty_materialized()
         |> Map.put(:saved_hour_indexes, if(save_hour_index?, do: 1, else: 0))
         |> Map.put(:snapshot_covered_hour_indexes, if(snapshot_covered?, do: 1, else: 0))
         |> Map.put(
           :snapshot_covered_hierarchy_indexes,
           if(volume_covered?, do: 1, else: 0)
         )
         |> Map.put(:snapshot_covered_camera_indexes, if(camera_covered?, do: 1, else: 0))
         |> Map.put(
           :camera_indexes,
           covered_camera_indexes(hour.volume, hour.camera, camera_index, volume_covered?)
         )
         |> Map.put(:volume_sync_hours, if(volume_covered?, do: [], else: [hour])),
       updates:
         if(camera_covered?, do: %{}, else: put_hour_update(%{}, hour.volume, camera_update)),
       tombstones: %{}
     }}
  end

  defp tombstone_camera_hour_batches(tombstones, opts, budget) when is_map(tombstones) do
    tombstones
    |> hour_tombstone_batches()
    |> Enum.reduce_while({:ok, empty_materialized()}, fn {volume, camera, hour_keys},
                                                         {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :camera_indexes),
           {:ok, camera_index} <-
             CameraIndex.tombstone_hours_with_index(
               volume,
               camera,
               hour_keys,
               camera_index_opts(opts)
             ) do
        stats = %{
          deleted_hours: length(hour_keys),
          camera_indexes: cache_camera_indexes(volume, %{camera => camera_index}),
          checkpointed: false
        }

        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :camera_index_failed}}
      end
    end)
  end

  defp upsert_camera_hour_batches(updates, opts, budget) when is_map(updates) do
    updates
    |> hour_update_batches()
    |> Enum.reduce_while({:ok, empty_materialized()}, fn {volume, volume_updates}, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :camera_indexes),
           {:ok, %{indexes: indexes, stats: upsert_stats}} <-
             CameraIndex.upsert_hours_with_stats(
               volume,
               volume_updates,
               camera_index_opts(opts)
             ) do
        stats = %{
          upserted_hours: Map.get(upsert_stats, :upserted_hours, 0),
          camera_indexes: cache_camera_indexes(volume, indexes),
          checkpointed: false
        }

        {:cont, {:ok, merge_materialized(acc, stats)}}
      else
        {:error, _reason} = error -> {:halt, error}
        :error -> {:halt, {:error, :camera_index_failed}}
      end
    end)
  end

  defp empty_hour_batch do
    %{stats: empty_materialized(), updates: %{}, tombstones: %{}}
  end

  defp merge_hour_batch(left, right) do
    %{
      stats: merge_materialized(left.stats, right.stats),
      updates: merge_hour_update_maps(left.updates, right.updates),
      tombstones: merge_hour_tombstone_maps(left.tombstones, right.tombstones)
    }
  end

  defp put_hour_update(updates, %Volume{} = volume, update) do
    Map.update(
      updates,
      volume_key(volume),
      %{volume: volume, updates: [update]},
      fn entry -> %{entry | updates: [update | entry.updates]} end
    )
  end

  defp put_hour_tombstone(tombstones, %Volume{} = volume, camera, hour_key) do
    Map.update(
      tombstones,
      volume_key(volume),
      %{volume: volume, cameras: %{camera => MapSet.new([hour_key])}},
      fn entry ->
        cameras =
          Map.update(entry.cameras, camera, MapSet.new([hour_key]), &MapSet.put(&1, hour_key))

        %{entry | cameras: cameras}
      end
    )
  end

  defp merge_hour_update_maps(left, right) do
    Enum.reduce(right, left, fn {_key, %{volume: %Volume{} = volume, updates: updates}}, acc ->
      Enum.reduce(updates, acc, fn update, acc -> put_hour_update(acc, volume, update) end)
    end)
  end

  defp merge_hour_tombstone_maps(left, right) do
    Enum.reduce(right, left, fn {_key, %{volume: %Volume{} = volume, cameras: cameras}}, acc ->
      Enum.reduce(cameras, acc, fn {camera, hour_keys}, acc ->
        Enum.reduce(hour_keys, acc, fn hour_key, acc ->
          put_hour_tombstone(acc, volume, camera, hour_key)
        end)
      end)
    end)
  end

  defp hour_update_batches(updates) do
    updates
    |> Map.values()
    |> Enum.sort_by(fn %{volume: %Volume{} = volume} -> volume_sort_key(volume) end)
    |> Enum.map(fn %{volume: %Volume{} = volume, updates: updates} ->
      {volume, Enum.sort_by(updates, fn update -> {update.camera, update.hour_key} end)}
    end)
  end

  defp hour_tombstone_batches(tombstones) do
    tombstones
    |> Map.values()
    |> Enum.sort_by(fn %{volume: %Volume{} = volume} -> volume_sort_key(volume) end)
    |> Enum.flat_map(fn %{volume: %Volume{} = volume, cameras: cameras} ->
      cameras
      |> Enum.sort_by(fn {camera, _hour_keys} -> camera end)
      |> Enum.map(fn {camera, hour_keys} ->
        {volume, camera, hour_keys |> MapSet.to_list() |> Enum.sort()}
      end)
    end)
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

  defp maybe_save_hour_index(hour, logical_index, opts, true) do
    HourIndex.save(hour.hour_path, logical_index, opts)
  end

  defp maybe_save_hour_index(_hour, _logical_index, _opts, false), do: :ok

  defp should_save_hour_index?(hour, base_index, logical_index) do
    requires_hour_index_save?(hour, base_index, logical_index)
  end

  defp requires_hour_index_save?(hour, base_index, logical_index) do
    index_has_segments?(logical_index) or index_has_segments?(base_index) or
      Map.get(hour, :has_segment_delete?) == true
  end

  defp snapshot_covered_logical_hour(hour, %Overlay{} = overlay, opts, hour_opts) do
    with true <- snapshot_covered_hour?(hour),
         {:ok, writer_index} <-
           HourIndex.load(hour.hour_path, Keyword.put(hour_opts, :load_writer_only, true)),
         true <- Map.get(writer_index, :generation, 0) >= hour.generation do
      if writer_snapshot_covers_wal_hour?(writer_index, hour) do
        {:ok, Map.put(writer_index, :generation, Map.get(writer_index, :generation, 0))}
      else
        snapshot_covered_logical_hour_from_overlay(hour, overlay, opts, writer_index)
      end
    else
      _miss -> :miss
    end
  end

  defp snapshot_covered_logical_hour_from_overlay(hour, %Overlay{} = overlay, opts, writer_index) do
    logical_index =
      overlay
      |> LogicalView.apply_hour_index(hour.volume, writer_index, opts)
      |> Map.put(:generation, Map.get(writer_index, :generation, 0))

    if writer_snapshot_covers_logical_hour?(writer_index, logical_index) do
      {:ok, logical_index}
    else
      :miss
    end
  end

  defp writer_snapshot_covers_wal_hour?(writer_index, hour) do
    hour
    |> Map.get(:mutations, [])
    |> Enum.all?(&writer_snapshot_covers_mutation?(writer_index, &1))
  end

  defp writer_snapshot_covers_mutation?(writer_index, %Mutation{type: :segment_added} = mutation) do
    filename = mutation.filename
    is_binary(filename) and MapSet.member?(segment_filenames(writer_index), filename)
  end

  defp writer_snapshot_covers_mutation?(
         %{summary: writer_summary},
         %Mutation{type: :hour_summary_upsert, summary: wal_summary}
       )
       when is_map(writer_summary) and is_map(wal_summary) do
    hour_summary_covers?(writer_summary, wal_summary)
  end

  defp writer_snapshot_covers_mutation?(_writer_index, _mutation), do: false

  defp hour_summary_covers?(writer_summary, wal_summary)
       when is_map(writer_summary) and is_map(wal_summary) do
    number_at_least?(writer_summary, wal_summary, :count) and
      number_at_least?(writer_summary, wal_summary, :bytes) and
      upper_bound_covers?(writer_summary, wal_summary, :to_unix_ms) and
      lower_bound_covers?(writer_summary, wal_summary, :from_unix_ms)
  end

  defp hour_summary_covers?(_writer_summary, _wal_summary), do: false

  defp snapshot_covered_hour?(hour) do
    Map.get(hour, :snapshot_covered_candidate?) == true and
      Map.get(hour, :deleted?) != true and
      Map.get(hour, :has_segment_delete?) != true
  end

  defp writer_snapshot_covers_logical_hour?(writer_index, logical_index) do
    segment_filenames(writer_index) == segment_filenames(logical_index) and
      summary_fingerprint(writer_index) == summary_fingerprint(logical_index)
  end

  defp snapshot_covered_hierarchy(hour, logical_index, opts, hierarchy_cache) do
    {camera_result, hierarchy_cache} =
      cached_hierarchy_camera_index(hierarchy_cache, hour.volume, hour.camera, opts)

    case camera_result do
      {:ok, camera_index} ->
        if camera_index_covers_snapshot_hour?(camera_index, hour, logical_index) do
          {volume_result, hierarchy_cache} =
            cached_hierarchy_volume_index(hierarchy_cache, hour.volume, opts)

          coverage =
            case volume_result do
              {:ok, volume_index} ->
                if volume_index_covers_camera?(volume_index, hour.camera, camera_index) do
                  {:volume, camera_index}
                else
                  {:camera, camera_index}
                end

              :missing ->
                {:camera, camera_index}
            end

          {coverage, hierarchy_cache}
        else
          {:none, hierarchy_cache}
        end

      :missing ->
        {:none, hierarchy_cache}
    end
  end

  defp empty_hierarchy_cache do
    %{camera_indexes: %{}, volume_indexes: %{}, stats: empty_hierarchy_cache_stats()}
  end

  defp empty_hierarchy_cache_stats do
    %{
      hierarchy_camera_index_loads: 0,
      hierarchy_camera_index_cache_hits: 0,
      hierarchy_volume_index_loads: 0,
      hierarchy_volume_index_cache_hits: 0
    }
  end

  defp cached_hierarchy_camera_index(hierarchy_cache, %Volume{} = volume, camera, opts) do
    key = camera_index_cache_key(volume, camera)

    case Map.fetch(hierarchy_cache.camera_indexes, key) do
      {:ok, cached} ->
        {cached, bump_hierarchy_cache_stat(hierarchy_cache, :hierarchy_camera_index_cache_hits)}

      :error ->
        cached =
          case CameraIndex.load(volume, camera, hierarchy_camera_index_opts(opts)) do
            {:ok, camera_index} -> {:ok, camera_index}
            _missing_or_error -> :missing
          end

        {cached,
         %{
           bump_hierarchy_cache_stat(hierarchy_cache, :hierarchy_camera_index_loads)
           | camera_indexes: Map.put(hierarchy_cache.camera_indexes, key, cached)
         }}
    end
  end

  defp cached_hierarchy_volume_index(hierarchy_cache, %Volume{} = volume, opts) do
    key = volume_key(volume)

    case Map.fetch(hierarchy_cache.volume_indexes, key) do
      {:ok, cached} ->
        {cached, bump_hierarchy_cache_stat(hierarchy_cache, :hierarchy_volume_index_cache_hits)}

      :error ->
        cached =
          case VolumeIndex.load(volume, hierarchy_volume_index_opts(opts)) do
            {:ok, volume_index} -> {:ok, volume_index}
            _missing_or_error -> :missing
          end

        {cached,
         %{
           bump_hierarchy_cache_stat(hierarchy_cache, :hierarchy_volume_index_loads)
           | volume_indexes: Map.put(hierarchy_cache.volume_indexes, key, cached)
         }}
    end
  end

  defp bump_hierarchy_cache_stat(hierarchy_cache, key) when is_atom(key) do
    stats = Map.update(hierarchy_cache.stats, key, 1, &(&1 + 1))
    %{hierarchy_cache | stats: stats}
  end

  defp camera_index_covers_snapshot_hour?(camera_index, hour, logical_index) do
    camera_index_covers_wal_hour?(camera_index, hour) or
      camera_index_covers_hour?(camera_index, hour, logical_index)
  end

  defp camera_index_covers_wal_hour?(%{hours: hours}, hour) when is_map(hours) do
    mutations = Map.get(hour, :mutations, [])

    mutations != [] and
      hours
      |> Map.get(hour.hour_key, [])
      |> List.wrap()
      |> Enum.any?(&placement_covers_wal_hour?(&1, mutations))
  end

  defp camera_index_covers_wal_hour?(_camera_index, _hour), do: false

  defp placement_covers_wal_hour?(placement, mutations) when is_map(placement) do
    Enum.all?(mutations, &placement_covers_wal_mutation?(placement, &1))
  end

  defp placement_covers_wal_hour?(_placement, _mutations), do: false

  defp placement_covers_wal_mutation?(placement, %Mutation{type: :segment_added} = mutation) do
    placement_generation_covers?(placement, mutation) and
      placement_time_covers?(placement, mutation)
  end

  defp placement_covers_wal_mutation?(
         placement,
         %Mutation{type: :hour_summary_upsert, summary: summary} = mutation
       )
       when is_map(summary) do
    placement_generation_covers?(placement, mutation) and
      hour_summary_covers?(placement_summary(placement), summary)
  end

  defp placement_covers_wal_mutation?(_placement, _mutation), do: false

  defp placement_generation_covers?(placement, %Mutation{generation: generation}) do
    placement_generation = summary_value(placement, :generation)
    is_integer(placement_generation) and placement_generation >= generation
  end

  defp placement_time_covers?(_placement, %Mutation{unix_ms: nil}), do: true

  defp placement_time_covers?(placement, %Mutation{unix_ms: unix_ms}) when is_integer(unix_ms) do
    summary = placement_summary(placement)

    lower_bound_covers?(summary, %{from_unix_ms: unix_ms}, :from_unix_ms) and
      upper_bound_covers?(summary, %{to_unix_ms: unix_ms}, :to_unix_ms)
  end

  defp placement_time_covers?(_placement, _mutation), do: false

  defp covered_camera_index({coverage, camera_index}) when coverage in [:camera, :volume],
    do: camera_index

  defp covered_camera_index(_coverage), do: nil

  defp covered_camera?({coverage, _camera_index}) when coverage in [:camera, :volume], do: true
  defp covered_camera?(_coverage), do: false

  defp covered_volume?({:volume, _camera_index}), do: true
  defp covered_volume?(_coverage), do: false

  defp covered_camera_indexes(_volume, _camera, _camera_index, true), do: %{}

  defp covered_camera_indexes(%Volume{} = volume, camera, camera_index, false)
       when is_binary(camera) and is_map(camera_index) do
    cache_camera_indexes(volume, %{camera => camera_index})
  end

  defp covered_camera_indexes(_volume, _camera, _camera_index, _volume_covered?), do: %{}

  defp camera_index_covers_hour?(%{hours: hours}, hour, logical_index) when is_map(hours) do
    hours
    |> Map.get(hour.hour_key, [])
    |> List.wrap()
    |> Enum.any?(&placement_covers_hour?(&1, logical_index))
  end

  defp camera_index_covers_hour?(_camera_index, _hour, _logical_index), do: false

  defp placement_covers_hour?(placement, logical_index) when is_map(placement) do
    placement_generation = summary_value(placement, :generation)
    logical_generation = Map.get(logical_index, :generation, 0)

    is_integer(placement_generation) and placement_generation >= logical_generation and
      placement_summary_fingerprint(placement) == summary_fingerprint(logical_index)
  end

  defp placement_covers_hour?(_placement, _logical_index), do: false

  defp placement_summary(placement) when is_map(placement) do
    case summary_value(placement, :summary) do
      summary when is_map(summary) ->
        summary

      _missing ->
        %{
          count: summary_value(placement, :segment_count),
          bytes: summary_value(placement, :bytes),
          from_unix_ms: summary_value(placement, :from_unix_ms),
          to_unix_ms: summary_value(placement, :to_unix_ms),
          ranges: summary_value(placement, :ranges) || []
        }
    end
  end

  defp placement_summary(_placement), do: %{}

  defp volume_index_covers_camera?(%{cameras: cameras}, camera, camera_index)
       when is_map(cameras) do
    case Map.get(cameras, camera) do
      summary when is_map(summary) -> camera_summary_covers_index?(summary, camera_index)
      _missing -> false
    end
  end

  defp volume_index_covers_camera?(_volume_index, _camera, _camera_index), do: false

  defp camera_summary_covers_index?(summary, camera_index) do
    number_at_least?(summary, camera_index, :hour_count) and
      number_at_least?(summary, camera_index, :segment_count) and
      number_at_least?(summary, camera_index, :bytes) and
      upper_bound_covers?(summary, camera_index, :to_unix_ms) and
      upper_bound_covers?(summary, camera_index, :latest_segment_unix_ms) and
      lower_bound_covers?(summary, camera_index, :from_unix_ms)
  end

  defp number_at_least?(summary, index, key) do
    summary_number(summary, key, 0) >= summary_number(index, key, 0)
  end

  defp upper_bound_covers?(summary, index, key) do
    case {summary_value(summary, key), summary_value(index, key)} do
      {_actual, nil} -> true
      {actual, required} when is_integer(actual) and is_integer(required) -> actual >= required
      _other -> false
    end
  end

  defp lower_bound_covers?(summary, index, key) do
    case {summary_value(summary, key), summary_value(index, key)} do
      {_actual, nil} -> true
      {actual, required} when is_integer(actual) and is_integer(required) -> actual <= required
      _other -> false
    end
  end

  defp summary_number(map, key, default) do
    case summary_value(map, key) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _missing -> default
    end
  end

  defp snapshot_covered_candidate?(%Mutation{type: type} = mutation)
       when type in [:segment_added, :hour_summary_upsert] do
    metadata_value(mutation, :source) in [:ingest, "ingest"]
  end

  defp snapshot_covered_candidate?(_mutation), do: false

  defp segment_filenames(%{segments: segments}) when is_list(segments) do
    segments
    |> Enum.flat_map(fn segment ->
      case Map.get(segment, :filename) || Map.get(segment, "filename") do
        filename when is_binary(filename) -> [filename]
        _missing -> []
      end
    end)
    |> MapSet.new()
  end

  defp segment_filenames(_index), do: MapSet.new()

  defp summary_fingerprint(%{summary: summary}) when is_map(summary) do
    %{
      count: summary_value(summary, :count),
      bytes: summary_value(summary, :bytes),
      from_unix_ms: summary_value(summary, :from_unix_ms),
      to_unix_ms: summary_value(summary, :to_unix_ms),
      ranges: summary_value(summary, :ranges) || []
    }
  end

  defp summary_fingerprint(_index), do: %{}

  defp placement_summary_fingerprint(placement) when is_map(placement) do
    case summary_value(placement, :summary) do
      summary when is_map(summary) ->
        summary_fingerprint(%{summary: summary})

      _missing ->
        %{
          count: summary_value(placement, :segment_count),
          bytes: summary_value(placement, :bytes),
          from_unix_ms: summary_value(placement, :from_unix_ms),
          to_unix_ms: summary_value(placement, :to_unix_ms),
          ranges: summary_value(placement, :ranges) || []
        }
    end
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

  defp hierarchy_camera_index_opts(opts) do
    opts
    |> Keyword.take([:segment_duration])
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

  defp hierarchy_volume_index_opts(_opts), do: [validate_loaded_placements: false]

  defp preview_index_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.take([:index_write_budget])
    |> Keyword.put(:writer_id, HourIndex.writer_id_for_volume(volume))
    |> Keyword.put(:compression_level, Keyword.get(opts, :compression_level, 0))
  end

  defp sync_volume_indexes(hours, opts, budget, camera_index_cache) do
    hours
    |> touched_volume_cameras()
    |> Enum.reduce_while({:ok, empty_volume_materialized()}, fn {volume, cameras}, {:ok, acc} ->
      with :ok <- validate_wall_budget(budget, :volume_indexes),
           {:ok, stats} <- sync_volume_index(volume, cameras, opts, camera_index_cache) do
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

  defp sync_volume_index(%Volume{} = volume, cameras, opts, camera_index_cache)
       when is_list(cameras) and is_map(camera_index_cache) do
    {camera_indexes, deleted_cameras} =
      cameras
      |> Enum.reduce({%{}, []}, fn camera, {camera_indexes, deleted_cameras} ->
        case load_camera_index_for_volume_sync(volume, camera, camera_index_cache) do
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

  defp load_camera_index_for_volume_sync(%Volume{} = volume, camera, camera_index_cache) do
    case Map.fetch(camera_index_cache, camera_index_cache_key(volume, camera)) do
      {:ok, camera_index} ->
        {:ok, camera_index}

      :error ->
        CameraIndex.load(volume, camera, validate_loaded_placements: false)
    end
  end

  defp cached_camera_indexes(materialized) when is_map(materialized) do
    Map.get(materialized, :camera_indexes, %{})
  end

  defp volume_sync_hours(materialized, fallback_hours) when is_map(materialized) do
    Map.get(materialized, :volume_sync_hours, fallback_hours)
  end

  defp cache_camera_indexes(%Volume{} = volume, indexes) when is_map(indexes) do
    Map.new(indexes, fn {camera, camera_index} ->
      {camera_index_cache_key(volume, camera), camera_index}
    end)
  end

  defp camera_index_cache_key(%Volume{} = volume, camera), do: {volume.id, volume.root, camera}

  defp volume_key(%Volume{} = volume), do: {volume.id, volume.root}
  defp volume_sort_key(%Volume{} = volume), do: {volume.id, volume.root}

  defp metadata_value(%Mutation{metadata: metadata}, key)
       when is_atom(key) and is_map(metadata) do
    Map.get(metadata, key) || Map.get(metadata, Atom.to_string(key))
  end

  defp summary_value(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp summary_value(_map, _key), do: nil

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

  defp public_materialized(materialized) do
    Map.drop(materialized, [:camera_indexes, :volume_sync_hours])
  end

  defp timed_materialize_phase(phase, fun) when is_atom(phase) and is_function(fun, 0) do
    started_at = System.monotonic_time(:microsecond)

    case fun.() do
      {:ok, materialized} ->
        micros = System.monotonic_time(:microsecond) - started_at
        {:ok, put_phase_micros(materialized, phase, micros)}

      {:error, _reason} = error ->
        error

      :error ->
        :error
    end
  end

  defp put_phase_micros(materialized, phase, micros) do
    Map.update(materialized, :phase_micros, %{phase => micros}, fn phases ->
      Map.update(phases, phase, micros, &(&1 + micros))
    end)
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
      snapshot_covered_hour_indexes: 0,
      snapshot_covered_camera_indexes: 0,
      snapshot_covered_hierarchy_indexes: 0,
      hierarchy_camera_index_loads: 0,
      hierarchy_camera_index_cache_hits: 0,
      hierarchy_volume_index_loads: 0,
      hierarchy_volume_index_cache_hits: 0,
      refreshed_preview_hours: 0,
      materialized_timelapse_hours: 0,
      scan_backed_timelapse_hours: 0,
      phase_micros: %{},
      volume_sync_hours: [],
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
      snapshot_covered_hour_indexes:
        Map.get(left, :snapshot_covered_hour_indexes, 0) +
          Map.get(right, :snapshot_covered_hour_indexes, 0),
      snapshot_covered_camera_indexes:
        Map.get(left, :snapshot_covered_camera_indexes, 0) +
          Map.get(right, :snapshot_covered_camera_indexes, 0),
      snapshot_covered_hierarchy_indexes:
        Map.get(left, :snapshot_covered_hierarchy_indexes, 0) +
          Map.get(right, :snapshot_covered_hierarchy_indexes, 0),
      hierarchy_camera_index_loads:
        Map.get(left, :hierarchy_camera_index_loads, 0) +
          Map.get(right, :hierarchy_camera_index_loads, 0),
      hierarchy_camera_index_cache_hits:
        Map.get(left, :hierarchy_camera_index_cache_hits, 0) +
          Map.get(right, :hierarchy_camera_index_cache_hits, 0),
      hierarchy_volume_index_loads:
        Map.get(left, :hierarchy_volume_index_loads, 0) +
          Map.get(right, :hierarchy_volume_index_loads, 0),
      hierarchy_volume_index_cache_hits:
        Map.get(left, :hierarchy_volume_index_cache_hits, 0) +
          Map.get(right, :hierarchy_volume_index_cache_hits, 0),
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
      phase_micros:
        merge_counter_maps(Map.get(left, :phase_micros, %{}), Map.get(right, :phase_micros, %{})),
      camera_indexes:
        Map.merge(Map.get(left, :camera_indexes, %{}), Map.get(right, :camera_indexes, %{})),
      volume_sync_hours:
        Map.get(left, :volume_sync_hours, []) ++ Map.get(right, :volume_sync_hours, []),
      checkpointed: false
    }
  end

  defp merge_counter_maps(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _key, left_value, right_value -> left_value + right_value end)
  end
end
