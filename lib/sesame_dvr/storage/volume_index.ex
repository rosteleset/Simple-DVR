defmodule SesameDvr.Storage.VolumeIndex do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndexCache

  @version 1
  @dir ".sesame-dvr"
  @filename "volume_index.term"
  @filename_prefix "volume_index."
  @filename_suffix ".term"
  @catalog_rebuild_concurrency_env "SESAME_DVR_CATALOG_REBUILD_CONCURRENCY"

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(%Volume{root: root} = volume, opts \\ []) when is_binary(root) do
    writer_id = writer_id(volume, opts)
    Path.join([root, @dir, filename(writer_id: writer_id)])
  end

  def load(%Volume{} = volume, opts \\ []) do
    volume
    |> index_paths(opts)
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, volume.id, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> {:ok, merge_loaded_indexes(volume, loaded_indexes, opts)}
    end
  end

  def load_logical(%Volume{} = volume, opts \\ []) do
    load(volume, opts)
  end

  def concurrency_limits(cameras_total \\ nil) do
    max = max_camera_concurrency(cameras_total)

    %{
      min: 1,
      max: max,
      default: default_camera_concurrency() |> min(max) |> max(1)
    }
  end

  def save(%Volume{} = volume, index, opts \\ []) when is_map(index) do
    writer_id = writer_id(volume, opts)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:volume_id, volume.id)
      |> Map.put(:writer_id, writer_id)
      |> Map.put_new(:updated_at_unix, System.system_time(:second))

    index_path = path(volume, writer_id: writer_id)
    tmp_path = RawFileIO.tmp_path(index_path)
    payload = encode(index, Keyword.get(opts, :compression_level, 6))
    raw_opts = raw_source_opts(opts, :volume_index_save)

    with :ok <- IndexWriteBudget.charge(opts, :volume_index, byte_size(payload)),
         :ok <- write_tmp_index(index_path, tmp_path, payload, raw_opts),
         :ok <- RawFileIO.rename(tmp_path, index_path, raw_opts) do
      VolumeIndexCache.put(index_path, {:ok, index}, opts)
      VolumeIndexCache.invalidate_dir(Path.dirname(index_path))

      {:ok, index}
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, raw_opts)
        error
    end
  end

  def build(%Volume{} = volume, opts \\ []) do
    segments_root = ArchiveStorage.segments_root(volume)
    writer_id = writer_id(volume, opts)
    progress = Keyword.get(opts, :progress)
    camera_filter = MapSet.new(catalog_camera_names(opts))

    camera_names =
      segments_root
      |> safe_ls(catalog_io_opts(volume, []))
      |> Enum.filter(fn camera_name ->
        MapSet.size(camera_filter) == 0 or MapSet.member?(camera_filter, camera_name)
      end)
      |> Enum.filter(
        &RawFileIO.dir?(
          Path.join(segments_root, &1),
          catalog_io_opts(volume, source: :volume_index_camera_dir)
        )
      )
      |> filter_hour_index_rebuild_cameras(volume, opts)

    cameras_total = length(camera_names)
    limits = concurrency_limits(cameras_total)
    concurrency = camera_concurrency(opts, cameras_total)

    emit_progress(progress, %{
      phase: "scan_started",
      volumeId: volume.id,
      camerasDone: 0,
      camerasTotal: cameras_total,
      catalogConcurrency: concurrency,
      catalogConcurrencyTarget: concurrency,
      catalogConcurrencyMin: limits.min,
      catalogConcurrencyMax: limits.max,
      catalogConcurrencyActive: 0,
      catalogSchedulerProgress: [],
      percent: 0,
      hours: 0,
      segments: 0
    })

    cameras = build_camera_indexes(volume, camera_names, writer_id, concurrency, opts)

    %{
      version: @version,
      volume_id: volume.id,
      writer_id: writer_id,
      updated_at_unix: System.system_time(:second),
      cameras: cameras
    }
  end

  def rebuild(%Volume{} = volume, opts \\ []) do
    camera_names = catalog_camera_names(opts)

    index = build(volume, camera_index_rebuild_opts(opts))
    index = index_for_rebuild_save(index, volume, camera_names, opts)

    save(volume, index, opts)
  end

  def replace_from_camera_indexes(%Volume{} = volume, camera_names, opts \\ [])
      when is_list(camera_names) do
    camera_names =
      camera_names
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()
      |> Enum.sort()

    load_opts =
      opts
      |> Keyword.put(:read_from_actual_index?, true)
      |> Keyword.put(:legacy_camera_index_read?, false)
      |> Keyword.put(:force_camera_index_rebuild, false)
      |> Keyword.put(:rebuild_camera_indexes, false)

    cameras =
      Enum.reduce(camera_names, %{}, fn camera_name, acc ->
        case CameraIndex.load(volume, camera_name, load_opts) do
          {:ok, camera_index} -> Map.put(acc, camera_name, camera_summary(camera_index))
          :error -> acc
        end
      end)

    index =
      empty_index(volume, writer_id(volume, opts))
      |> Map.put(:updated_at_unix, System.system_time(:second))
      |> Map.put(:cameras, cameras)

    save(volume, index, opts)
  end

  def recover_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    if RawFileIO.dir?(
         ArchiveStorage.camera_path(volume, camera_name),
         catalog_io_opts(volume, source: :volume_index_recover_camera_dir)
       ) do
      opts = camera_index_rebuild_opts(opts)

      with {:ok, camera_index, source} <- recover_camera_index(volume, camera_name, opts),
           {:ok, volume_index} <-
             upsert_cameras(volume, %{camera_name => camera_index}, opts) do
        {:ok,
         %{
           camera: camera_name,
           volumeId: volume.id,
           source: source,
           camera_index: camera_index,
           volume_index: volume_index
         }}
      end
    else
      {:error, :camera_dir_missing}
    end
  end

  def recover_camera_index(%Volume{} = volume, camera_name, opts \\ [])
      when is_binary(camera_name) do
    if load_existing_camera_index?(opts) do
      case CameraIndex.load(volume, camera_name, opts) do
        {:ok, camera_index} ->
          {:ok, camera_index, "camera_index"}

        :error ->
          build_recovered_camera_index(volume, camera_name, opts, :missing)
      end
    else
      build_recovered_camera_index(volume, camera_name, opts, :forced)
    end
  end

  def upsert_cameras(%Volume{} = volume, camera_indexes, opts \\ [])
      when is_map(camera_indexes) do
    if map_size(camera_indexes) == 0 do
      {:ok, %{}}
    else
      index =
        case load(volume, opts) do
          {:ok, index} -> index
          :error -> empty_index(volume, writer_id(volume, opts))
        end

      cameras =
        Enum.reduce(camera_indexes, Map.get(index, :cameras, %{}), fn {camera_name, camera_index},
                                                                      acc ->
          Map.put(acc, camera_name, camera_summary(camera_index))
        end)

      deleted =
        index
        |> deleted_cameras()
        |> MapSet.difference(MapSet.new(Map.keys(camera_indexes)))

      index =
        index
        |> Map.put(:updated_at_unix, System.system_time(:second))
        |> Map.put(:cameras, cameras)

      index =
        if MapSet.size(deleted) == 0 do
          Map.delete(index, :deleted_cameras)
        else
          Map.put(index, :deleted_cameras, deleted |> MapSet.to_list() |> Enum.sort())
        end

      save(volume, index, opts)
    end
  end

  def upsert_camera_summaries(%Volume{} = volume, camera_summaries, opts \\ [])
      when is_map(camera_summaries) do
    summaries =
      Enum.reduce(camera_summaries, %{}, fn
        {camera_name, summary}, acc when is_binary(camera_name) and is_map(summary) ->
          Map.put(acc, camera_name, normalize_camera_summary(camera_name, summary))

        _invalid, acc ->
          acc
      end)

    if map_size(summaries) == 0 do
      {:ok, %{}}
    else
      index =
        case load(volume, opts) do
          {:ok, index} -> index
          :error -> empty_index(volume, writer_id(volume, opts))
        end

      updated_cameras = Map.keys(summaries)

      deleted =
        index
        |> deleted_cameras()
        |> MapSet.difference(MapSet.new(updated_cameras))

      index =
        index
        |> Map.put(:updated_at_unix, System.system_time(:second))
        |> Map.put(:cameras, Map.merge(Map.get(index, :cameras, %{}), summaries))

      index =
        if MapSet.size(deleted) == 0 do
          Map.delete(index, :deleted_cameras)
        else
          Map.put(index, :deleted_cameras, deleted |> MapSet.to_list() |> Enum.sort())
        end

      save(volume, index, opts)
    end
  end

  def apply_camera_summary_changes(
        %Volume{} = volume,
        current_index,
        camera_summaries,
        deleted_camera_names,
        opts \\ []
      )
      when is_map(current_index) and is_map(camera_summaries) and is_list(deleted_camera_names) do
    summaries = normalize_camera_summaries(camera_summaries)
    updated_cameras = summaries |> Map.keys() |> MapSet.new()

    deleted_camera_names =
      deleted_camera_names
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    cond do
      map_size(summaries) == 0 and MapSet.size(deleted_camera_names) == 0 ->
        {:ok, current_index}

      true ->
        deleted =
          current_index
          |> deleted_cameras()
          |> MapSet.union(deleted_camera_names)
          |> MapSet.difference(updated_cameras)

        index =
          current_index
          |> Map.put(:updated_at_unix, System.system_time(:second))
          |> Map.put(:cameras, current_index |> Map.get(:cameras, %{}) |> Map.merge(summaries))

        index =
          Map.put(
            index,
            :cameras,
            Map.drop(Map.get(index, :cameras, %{}), MapSet.to_list(deleted))
          )

        index =
          if MapSet.size(deleted) == 0 do
            Map.delete(index, :deleted_cameras)
          else
            Map.put(index, :deleted_cameras, deleted |> MapSet.to_list() |> Enum.sort())
          end

        save(volume, index, opts)
    end
  end

  def tombstone_cameras(%Volume{} = volume, camera_names, opts \\ [])
      when is_list(camera_names) do
    camera_set =
      camera_names
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    if MapSet.size(camera_set) == 0 do
      :ok
    else
      opts = Keyword.put(opts, :load_writer_only, true)

      index =
        case load(volume, opts) do
          {:ok, index} -> index
          :error -> empty_index(volume, writer_id(volume, opts))
        end

      deleted = MapSet.union(deleted_cameras(index), camera_set)

      index =
        index
        |> Map.put(:updated_at_unix, System.system_time(:second))
        |> Map.put(:cameras, Map.drop(Map.get(index, :cameras, %{}), MapSet.to_list(deleted)))
        |> Map.put(:deleted_cameras, deleted |> MapSet.to_list() |> Enum.sort())

      case save(volume, index, opts) do
        {:ok, _index} -> :ok
        {:error, _reason} = error -> error
      end
    end
  end

  def delete_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    case load(volume, opts) do
      {:ok, index} ->
        index =
          index
          |> Map.put(:updated_at_unix, System.system_time(:second))
          |> Map.put(:cameras, Map.delete(index.cameras, camera_name))

        save(volume, index, opts)
        |> case do
          {:ok, _index} -> :ok
          {:error, _reason} = error -> error
        end

      :error ->
        :ok
    end
  end

  defp camera_summary(%{camera: camera_name} = index) do
    %{
      camera: camera_name,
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

  defp normalize_camera_summary(camera_name, summary) when is_map(summary) do
    %{
      camera: camera_name,
      from_unix_ms: summary_value(summary, :from_unix_ms),
      to_unix_ms: summary_value(summary, :to_unix_ms),
      latest_segment_unix_ms: summary_value(summary, :latest_segment_unix_ms),
      hour_count: summary_value(summary, :hour_count),
      segment_count: summary_value(summary, :segment_count),
      bytes: summary_value(summary, :bytes),
      retention_pending_count: summary_value(summary, :retention_pending_count),
      updated_at_unix: summary_value(summary, :updated_at_unix),
      generation: summary_value(summary, :generation),
      fingerprint: summary_value(summary, :fingerprint)
    }
    |> drop_nil_values()
  end

  defp normalize_camera_summaries(camera_summaries) when is_map(camera_summaries) do
    Enum.reduce(camera_summaries, %{}, fn
      {camera_name, summary}, acc when is_binary(camera_name) and is_map(summary) ->
        Map.put(acc, camera_name, normalize_camera_summary(camera_name, summary))

      _invalid, acc ->
        acc
    end)
  end

  defp summary_value(summary, key) when is_map(summary) and is_atom(key) do
    Map.get(summary, key) || Map.get(summary, Atom.to_string(key))
  end

  defp build_camera_index(volume, camera_name, opts) do
    if Keyword.get(opts, :save_camera_indexes, false) do
      with {:ok, camera_index, _source} <- recover_camera_index(volume, camera_name, opts) do
        _ = maybe_rebuild_preview_index(volume, camera_name, opts)

        {:ok, camera_index}
      end
    else
      {:ok, CameraIndex.build(volume, camera_name, opts)}
    end
  end

  defp build_recovered_camera_index(volume, camera_name, opts, reason) do
    opts = recovered_camera_index_opts(opts)

    cond do
      reason == :missing and not rebuild_missing_camera_index?(opts) ->
        {:error, :camera_index_missing}

      save_recovered_camera_index?(opts) ->
        {:error, :legacy_camera_index_disk_mirror_write_disabled}

      true ->
        {:ok, CameraIndex.build(volume, camera_name, opts), "rebuild"}
    end
  end

  defp camera_index_rebuild_opts(opts) do
    if legacy_camera_index_write_allowed?(opts) do
      Keyword.put(opts, :save_camera_indexes, true)
    else
      Keyword.put(opts, :save_camera_indexes, false)
    end
  end

  defp recovered_camera_index_opts(opts) do
    if prefer_existing_hour_indexes_for_recovery?(opts) do
      Keyword.put(opts, :prefer_existing_hour_indexes, true)
    else
      opts
    end
  end

  defp load_existing_camera_index?(opts) do
    not ignore_all_indexes?(opts) and
      not force_camera_index_rebuild?(opts) and
      not force_hour_index_rebuild?(opts) and
      Keyword.get(opts, :prefer_existing_camera_indexes, true) != false
  end

  defp prefer_existing_hour_indexes_for_recovery?(opts) do
    not ignore_all_indexes?(opts) and not force_hour_index_rebuild?(opts) and
      Keyword.get(opts, :prefer_existing_hour_indexes, true) != false
  end

  defp save_recovered_camera_index?(opts) do
    legacy_camera_index_write_allowed?(opts) and Keyword.get(opts, :save_camera_indexes, false) and
      Keyword.get(opts, :write, true) != false
  end

  defp legacy_camera_index_write_allowed?(opts) do
    Keyword.get(opts, :actual_index_internal?, false) == true or
      Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_camera_index_write?, false) == true
  end

  defp rebuild_missing_camera_index?(opts) do
    Keyword.get(opts, :rebuild_missing_camera_index, true) != false
  end

  defp ignore_all_indexes?(opts) do
    Keyword.get(opts, :ignore_indexes, false) or Keyword.get(opts, :force_index_rebuild, false)
  end

  defp force_camera_index_rebuild?(opts) do
    Keyword.get(opts, :force_camera_index_rebuild, false) or
      Keyword.get(opts, :rebuild_camera_indexes, false)
  end

  defp force_hour_index_rebuild?(opts) do
    Keyword.get(opts, :force_hour_index_rebuild, false) or
      Keyword.get(opts, :rebuild_hour_indexes, false)
  end

  defp maybe_rebuild_preview_index(volume, camera_name, opts) do
    if Keyword.get(opts, :rebuild_preview_indexes, true) do
      PreviewActualIndex.rebuild_camera_from_daily_index(volume, camera_name, opts)
    else
      :ok
    end
  end

  defp filter_hour_index_rebuild_cameras(camera_names, volume, opts) do
    if Keyword.get(opts, :catalog_rebuild_mode) == "hour-indexes" do
      Enum.filter(camera_names, &camera_has_existing_hour_index?(volume, &1))
    else
      camera_names
    end
  end

  defp camera_has_existing_hour_index?(volume, camera_name) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> StorageLayout.list_hour_dirs()
    |> Enum.any?(fn %{path: hour_path} -> HourIndex.paths(hour_path) != [] end)
  end

  defp build_camera_indexes(_volume, [], _writer_id, _concurrency, _opts), do: %{}

  defp build_camera_indexes(volume, camera_names, writer_id, concurrency, opts) do
    progress = Keyword.get(opts, :progress)
    total = length(camera_names)
    concurrency_provider = catalog_concurrency_provider(opts, total, concurrency)

    run_parallel_camera_indexes(
      volume,
      camera_names,
      %{},
      %{},
      0,
      total,
      writer_id,
      progress,
      opts,
      concurrency_provider,
      concurrency
    )
  end

  defp run_parallel_camera_indexes(
         volume,
         pending,
         running,
         results,
         done,
         total,
         writer_id,
         progress,
         opts,
         concurrency_provider,
         fallback_concurrency
       ) do
    {pending, running} =
      start_pending_camera_indexes(
        volume,
        pending,
        running,
        done,
        total,
        writer_id,
        progress,
        opts,
        concurrency_provider,
        fallback_concurrency
      )

    if pending == [] and map_size(running) == 0 do
      results
    else
      receive do
        {:camera_index_progress, pid, camera_name, update} ->
          running =
            case running_task_by_pid(running, pid) do
              {ref, runner} ->
                runner = update_camera_index_runner_progress(runner, update)
                running = Map.put(running, ref, runner)

                target_concurrency =
                  current_catalog_concurrency(concurrency_provider, fallback_concurrency)

                emit_camera_index_progress(
                  progress,
                  Map.get(update, :phase, "camera_progress"),
                  volume.id,
                  camera_name,
                  done,
                  total,
                  target_concurrency,
                  map_size(running),
                  Map.put(
                    update,
                    :catalogSchedulerProgress,
                    camera_index_scheduler_progress(running)
                  )
                )

                running

              nil ->
                running
            end

          run_parallel_camera_indexes(
            volume,
            pending,
            running,
            results,
            done,
            total,
            writer_id,
            progress,
            opts,
            concurrency_provider,
            fallback_concurrency
          )

        {ref, {camera_name, result}} ->
          case Map.pop(running, ref) do
            {nil, running} ->
              run_parallel_camera_indexes(
                volume,
                pending,
                running,
                results,
                done,
                total,
                writer_id,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )

            {%{task: %Task{} = task}, running} ->
              Process.demonitor(task.ref, [:flush])

              done = done + 1

              target_concurrency =
                current_catalog_concurrency(concurrency_provider, fallback_concurrency)

              results =
                case result do
                  {:ok, camera_index} ->
                    Map.put(results, camera_name, camera_summary(camera_index))

                  _other ->
                    results
                end

              emit_camera_index_progress(
                progress,
                "camera_done",
                volume.id,
                camera_name,
                done,
                total,
                target_concurrency,
                map_size(running),
                %{
                  catalogSchedulerProgress: camera_index_scheduler_progress(running)
                }
              )

              run_parallel_camera_indexes(
                volume,
                pending,
                running,
                results,
                done,
                total,
                writer_id,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )
          end

        {:DOWN, ref, :process, _pid, reason} ->
          case Map.pop(running, ref) do
            {nil, running} ->
              run_parallel_camera_indexes(
                volume,
                pending,
                running,
                results,
                done,
                total,
                writer_id,
                progress,
                opts,
                concurrency_provider,
                fallback_concurrency
              )

            {%{task: %Task{}}, _running} ->
              raise "camera index rebuild failed: #{inspect(reason)}"
          end
      after
        500 ->
          run_parallel_camera_indexes(
            volume,
            pending,
            running,
            results,
            done,
            total,
            writer_id,
            progress,
            opts,
            concurrency_provider,
            fallback_concurrency
          )
      end
    end
  end

  defp start_pending_camera_indexes(
         volume,
         pending,
         running,
         done,
         total,
         writer_id,
         progress,
         opts,
         concurrency_provider,
         fallback_concurrency
       ) do
    target_concurrency = current_catalog_concurrency(concurrency_provider, fallback_concurrency)
    slots = max(target_concurrency - map_size(running), 0)
    {to_start, pending} = Enum.split(pending, slots)

    running =
      Enum.reduce(to_start, running, fn camera_name, acc ->
        scheduler_index = next_camera_index_scheduler(acc)
        task = start_camera_index_task(volume, camera_name, writer_id, opts)
        runner = new_camera_index_runner(task, camera_name, scheduler_index, "camera_started")
        acc = Map.put(acc, task.ref, runner)

        emit_camera_index_progress(
          progress,
          "camera_started",
          volume.id,
          camera_name,
          done,
          total,
          target_concurrency,
          map_size(acc),
          %{
            catalogSchedulerProgress: camera_index_scheduler_progress(acc)
          }
        )

        acc
      end)

    {pending, running}
  end

  defp start_camera_index_task(volume, camera_name, writer_id, opts) do
    parent = self()

    Task.async(fn ->
      progress = fn update ->
        send(parent, {:camera_index_progress, self(), camera_name, update})
      end

      result =
        build_camera_index(
          volume,
          camera_name,
          Keyword.put(opts, :writer_id, writer_id)
          |> Keyword.put(:camera_index_progress, progress)
        )

      {camera_name, result}
    end)
  end

  defp running_task_by_pid(running, pid) when is_map(running) and is_pid(pid) do
    Enum.find(running, fn
      {_ref, %{task: %Task{pid: ^pid}}} -> true
      _other -> false
    end)
  end

  defp running_task_by_pid(_running, _pid), do: nil

  defp new_camera_index_runner(%Task{} = task, camera_name, scheduler_index, phase) do
    %{
      task: task,
      camera_name: camera_name,
      scheduler_index: scheduler_index,
      progress: camera_index_runner_progress(camera_name, scheduler_index, %{phase: phase})
    }
  end

  defp update_camera_index_runner_progress(runner, update) do
    progress =
      runner.camera_name
      |> camera_index_runner_progress(runner.scheduler_index, update)
      |> Map.merge(%{
        schedulerIndex: runner.scheduler_index,
        cameraName: runner.camera_name
      })

    %{runner | progress: progress}
  end

  defp camera_index_runner_progress(camera_name, scheduler_index, update) do
    update = Map.delete(update || %{}, :catalogSchedulerProgress)

    Map.merge(
      %{
        schedulerIndex: scheduler_index,
        cameraName: camera_name,
        phase: Map.get(update, :phase, "camera_progress")
      },
      Map.delete(update, :phase)
    )
  end

  defp camera_index_scheduler_progress(running) do
    running
    |> Map.values()
    |> Enum.map(& &1.progress)
    |> Enum.sort_by(&Map.get(&1, :schedulerIndex, 0))
  end

  defp next_camera_index_scheduler(running) do
    used =
      running
      |> Map.values()
      |> Enum.map(& &1.scheduler_index)
      |> MapSet.new()

    1
    |> Stream.iterate(&(&1 + 1))
    |> Enum.find(&(not MapSet.member?(used, &1)))
  end

  defp emit_camera_index_progress(
         progress,
         phase,
         volume_id,
         camera_name,
         done,
         total,
         target_concurrency,
         active_concurrency,
         extra
       ) do
    emit_progress(
      progress,
      Map.merge(
        %{
          phase: phase,
          volumeId: volume_id,
          currentCamera: camera_name,
          camerasDone: done,
          camerasTotal: total,
          percent: progress_percent(done, total),
          catalogConcurrency: target_concurrency,
          catalogConcurrencyTarget: target_concurrency,
          catalogConcurrencyActive: active_concurrency
        },
        Map.delete(extra || %{}, :phase)
      )
    )
  end

  defp empty_index(%Volume{id: volume_id}, writer_id) do
    %{
      version: @version,
      volume_id: volume_id,
      writer_id: writer_id,
      updated_at_unix: System.system_time(:second),
      cameras: %{}
    }
  end

  defp index_for_rebuild_save(index, _volume, [], _opts), do: index

  defp index_for_rebuild_save(index, %Volume{} = volume, camera_names, opts) do
    existing =
      case load(volume, opts) do
        {:ok, existing_index} -> existing_index
        :error -> empty_index(volume, writer_id(volume, opts))
      end

    cameras =
      existing.cameras
      |> Map.drop(camera_names)
      |> Map.merge(index.cameras)

    index
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:cameras, cameras)
  end

  defp merge_loaded_indexes(volume, loaded_indexes, _opts) do
    indexes =
      loaded_indexes
      |> Enum.map(fn {_path, index} -> index end)
      |> Enum.filter(fn
        %{cameras: cameras} when is_map(cameras) ->
          true

        _other ->
          false
      end)

    deleted = deleted_cameras(indexes)

    cameras =
      Enum.reduce(indexes, %{}, fn %{cameras: cameras}, acc ->
        Map.merge(acc, cameras, fn _camera, left, right ->
          if Map.get(right, :updated_at_unix, 0) >= Map.get(left, :updated_at_unix, 0),
            do: right,
            else: left
        end)
      end)
      |> Map.drop(MapSet.to_list(deleted))

    writer_ids =
      indexes
      |> Enum.map(&Map.get(&1, :writer_id))
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()

    empty_index(volume, Enum.join(writer_ids, "+"))
    |> Map.put(:cameras, cameras)
    |> Map.put(:deleted_cameras, deleted |> MapSet.to_list() |> Enum.sort())
  end

  defp deleted_cameras(indexes) when is_list(indexes) do
    Enum.reduce(indexes, MapSet.new(), fn index, acc ->
      MapSet.union(acc, deleted_cameras(index))
    end)
  end

  defp deleted_cameras(%{deleted_cameras: camera_names}) when is_list(camera_names) do
    camera_names
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp deleted_cameras(%{deleted_cameras: %MapSet{} = camera_names}), do: camera_names
  defp deleted_cameras(_index), do: MapSet.new()

  defp index_paths(%Volume{} = volume, opts) do
    if Keyword.get(opts, :load_writer_only, false) do
      [path(volume, writer_id: writer_id(volume, opts))]
    else
      cached_index_paths(volume, opts)
    end
  end

  defp write_tmp_index(index_path, tmp_path, payload, opts) do
    index_dir = Path.dirname(index_path)

    if Keyword.get(opts, :assume_index_dir_exists, false) do
      write_tmp_index_assuming_dir(index_dir, tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(index_dir, opts) do
        RawFileIO.write(tmp_path, payload, opts)
      end
    end
  end

  defp write_tmp_index_assuming_dir(index_dir, tmp_path, payload, opts) do
    case RawFileIO.write(tmp_path, payload, opts) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(index_dir, opts) do
          RawFileIO.write(tmp_path, payload, opts)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp cached_index_paths(%Volume{root: root}, opts) do
    root
    |> Path.join(@dir)
    |> then(fn index_dir ->
      # CameraIndex read paths call VolumeIndex.load to skip volumes that cannot
      # contain a camera. Cache this wildcard so playback/ranges requests do not
      # rescan every volume metadata directory on cache misses.
      VolumeIndexCache.get_or_list_paths(
        :volume_index_paths,
        index_dir,
        fn ->
          index_dir
          |> safe_ls(catalog_io_opts(nil, []))
          |> Enum.map(&Path.join(index_dir, &1))
          |> Enum.filter(&volume_index_term_path?/1)
          |> drop_superseded_shard_index_paths()
          |> Enum.sort_by(&index_path_sort_key/1)
        end,
        opts
      )
    end)
  end

  defp drop_superseded_shard_index_paths(paths) when is_list(paths) do
    path_names = MapSet.new(Enum.map(paths, &Path.basename/1))

    Enum.reject(paths, fn path ->
      case compact_shard_volume_index_name(Path.basename(path)) do
        nil -> false
        compact_name -> MapSet.member?(path_names, compact_name)
      end
    end)
  end

  defp compact_shard_volume_index_name(name) when is_binary(name) do
    case Regex.run(~r/^(volume_index\..+)-(catalog|retention)-shard-\d+\.term$/, name) do
      [_full, prefix, kind] -> "#{prefix}-#{kind}.term"
      _other -> nil
    end
  end

  defp volume_index_term_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp index_path_sort_key(path) do
    case Path.basename(path) do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp load_index_path(index_path, volume_id, opts) do
    # Keep hierarchy summaries in the shared cache. A process-dictionary cache
    # keeps large merged volume maps on long-lived writer heaps; ETS can be
    # capped and reclaimed independently from caller process GC.
    VolumeIndexCache.get_or_load(
      index_path,
      fn ->
        with {:ok, body} <-
               RawFileIO.read(
                 index_path,
                 catalog_io_opts(nil, source: :volume_index_load)
               ),
             {:ok, index} <- decode(body),
             :ok <- validate(index, volume_id) do
          {:ok, index}
        else
          _other -> :error
        end
      end,
      opts
    )
  end

  defp validate(%{cameras: cameras}, _volume_id) when is_map(cameras), do: :ok

  defp validate(_index, _volume_id), do: :error

  defp writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp encode(index, compression_level)
       when is_integer(compression_level) and compression_level > 0,
       do: :erlang.term_to_binary(index, compressed: min(compression_level, 9))

  defp encode(index, _compression_level), do: :erlang.term_to_binary(index)

  defp decode(body) do
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp safe_ls(path, opts \\ []) do
    case RawFileIO.ls_optional(path, raw_source_opts(opts, :volume_index_safe_ls)) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp raw_source_opts(opts, source) do
    Keyword.put_new(opts, :source, source)
  end

  # Volume-index IO rides the catalog lane (scheduler + native gateway) instead of
  # touching the volume directly.
  defp catalog_io_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.put_new(:io_lane, :catalog_volume_index)
    |> Keyword.put_new(:io_volume, {:volume, volume.id, volume.root})
  end

  defp catalog_io_opts(_volume, opts), do: Keyword.put_new(opts, :io_lane, :catalog_volume_index)

  defp emit_progress(progress, update) when is_function(progress, 1) do
    progress.(update)
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp emit_progress(_progress, _update), do: :ok

  defp progress_percent(done, total) when total > 0 do
    done
    |> Kernel.*(100)
    |> div(total)
    |> min(100)
  end

  defp progress_percent(_done, _total), do: 100

  defp catalog_concurrency_provider(opts, cameras_total, fallback) do
    max_concurrency = max_camera_concurrency(cameras_total)

    case Keyword.get(opts, :catalog_camera_concurrency_provider) do
      provider when is_function(provider, 0) ->
        fn ->
          provider.()
          |> normalize_concurrency(fallback)
          |> min(max_concurrency)
          |> max(1)
        end

      _other ->
        fn -> fallback end
    end
  end

  defp current_catalog_concurrency(provider, fallback) when is_function(provider, 0) do
    provider.()
    |> normalize_concurrency(fallback)
    |> max(1)
  rescue
    _error -> fallback
  catch
    _kind, _reason -> fallback
  end

  defp camera_concurrency(_opts, cameras_total) when cameras_total <= 1, do: 1

  defp camera_concurrency(opts, cameras_total) do
    (Keyword.get(opts, :catalog_camera_concurrency) ||
       System.get_env(@catalog_rebuild_concurrency_env) ||
       default_camera_concurrency())
    |> normalize_concurrency(default_camera_concurrency())
    |> min(max_camera_concurrency(cameras_total))
    |> max(1)
  end

  defp max_camera_concurrency(cameras_total)
       when is_integer(cameras_total) and cameras_total > 0 do
    System.schedulers_online()
    |> max(1)
    |> min(cameras_total)
    |> max(1)
  end

  defp max_camera_concurrency(_cameras_total), do: max(System.schedulers_online(), 1)

  defp default_camera_concurrency do
    schedulers = System.schedulers_online()

    if schedulers <= 2 do
      1
    else
      schedulers
      |> ceil_div(4)
      |> max(2)
      |> min(32)
    end
  end

  defp ceil_div(value, divisor), do: div(value + divisor - 1, divisor)

  defp normalize_concurrency(value, _fallback) when is_integer(value), do: value

  defp normalize_concurrency(value, fallback) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> fallback
    end
  end

  defp normalize_concurrency(_value, fallback), do: fallback

  defp catalog_camera_names(opts) do
    opts
    |> Keyword.take([:camera, :camera_name, :cameras, :camera_names])
    |> Keyword.values()
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
