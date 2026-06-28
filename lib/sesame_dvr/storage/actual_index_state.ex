defmodule SesameDvr.Storage.ActualIndexState do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  @nil_int -1
  @default_hidx_actual_head_ttl_ms 2 * 60 * 60 * 1_000
  @default_hidx_actual_tail_ttl_ms 0
  @default_hidx_disk_mirror_ttl_ms 2 * 60 * 60 * 1_000
  @default_cidx_actual_ttl_ms 2 * 60 * 60 * 1_000
  @default_cidx_disk_mirror_ttl_ms 2 * 60 * 60 * 1_000
  @default_repair_cache_ttl_ms 10 * 60 * 1_000
  @default_hidx_actual_max_entries 100_000
  @default_hidx_actual_max_bytes 512 * 1_024 * 1_024
  @default_hidx_disk_mirror_max_entries 100_000
  @default_hidx_disk_mirror_max_bytes 256 * 1_024 * 1_024
  @default_cidx_actual_max_entries 250_000
  @default_cidx_actual_max_bytes 512 * 1_024 * 1_024
  @default_cidx_disk_mirror_max_entries 25_000
  @default_cidx_disk_mirror_max_bytes 256 * 1_024 * 1_024

  def stats, do: FFmpegIngest.actual_index_state_stats(ttl_config())

  def repair_volume(%Volume{} = volume, opts \\ []) do
    mode = Keyword.get(opts, :catalog_rebuild_mode, "files")
    requested_cameras = catalog_camera_names(opts)
    repair_cameras = repair_camera_names(volume, requested_cameras)
    progress_pid = Keyword.get(opts, :actual_index_repair_progress_pid, self())

    progress_ref =
      Keyword.get_lazy(opts, :actual_index_repair_progress_ref, fn ->
        "repair-#{System.unique_integer([:positive])}"
      end)

    ttl_config = %{
      hidx_actual_ttl_ms: repair_cache_ttl_ms(opts, :hidx_actual_ttl_ms),
      hidx_disk_mirror_ttl_ms: repair_cache_ttl_ms(opts, :hidx_disk_mirror_ttl_ms),
      cidx_actual_ttl_ms: repair_cache_ttl_ms(opts, :cidx_actual_ttl_ms),
      cidx_disk_mirror_ttl_ms: repair_cache_ttl_ms(opts, :cidx_disk_mirror_ttl_ms)
    }

    result =
      if length(repair_cameras) > 1 do
        repair_volume_parallel(
          volume,
          mode,
          repair_cameras,
          progress_pid,
          progress_ref,
          repair_segment_duration_ms(opts),
          ttl_config,
          opts
        )
      else
        repair_volume_native(
          volume,
          mode,
          if(repair_cameras == [], do: requested_cameras, else: repair_cameras),
          progress_pid,
          progress_ref,
          repair_segment_duration_ms(opts),
          ttl_config
        )
      end

    case result do
      {:ok, report} ->
        {:ok, normalize_repair_report(report)}

      :unavailable ->
        :unavailable

      {:error, _reason} = error ->
        error
    end
  end

  defp repair_volume_native(
         %Volume{} = volume,
         mode,
         cameras,
         progress_pid,
         progress_ref,
         segment_duration_ms,
         ttl_config
       ) do
    case FFmpegIngest.actual_index_repair_volume(
           mode,
           volume_id(volume),
           volume.root,
           HourIndex.writer_id_for_volume(volume),
           cameras,
           progress_pid,
           progress_ref,
           segment_duration_ms,
           ttl_config
         ) do
      %{} = report -> {:ok, report}
      :unavailable -> :unavailable
      {:error, _reason} = error -> error
      other -> {:error, {:unexpected_result, other}}
    end
  end

  defp repair_volume_parallel(
         %Volume{} = volume,
         mode,
         cameras,
         progress_pid,
         progress_ref,
         segment_duration_ms,
         ttl_config,
         opts
       ) do
    total = length(cameras)
    provider = repair_concurrency_provider(opts, total)

    report = empty_repair_report(volume, mode, total)

    emit_repair_progress(
      progress_pid,
      progress_ref,
      "scan_started",
      nil,
      report,
      total,
      provider.(),
      0,
      %{}
    )

    emit_repair_progress(
      progress_pid,
      progress_ref,
      "scan_done",
      nil,
      report,
      total,
      provider.(),
      0,
      %{}
    )

    repair_volume_parallel_loop(
      volume,
      mode,
      cameras,
      %{},
      report,
      0,
      total,
      progress_pid,
      progress_ref,
      segment_duration_ms,
      ttl_config,
      provider
    )
  end

  defp repair_volume_parallel_loop(
         volume,
         mode,
         pending,
         running,
         report,
         done,
         total,
         progress_pid,
         progress_ref,
         segment_duration_ms,
         ttl_config,
         provider
       ) do
    {pending, running} =
      start_repair_camera_workers(
        volume,
        mode,
        pending,
        running,
        report,
        done,
        total,
        progress_pid,
        progress_ref,
        segment_duration_ms,
        ttl_config,
        provider
      )

    cond do
      pending == [] and map_size(running) == 0 ->
        emit_repair_progress(
          progress_pid,
          progress_ref,
          "ok",
          nil,
          %{report | cameras_done: done},
          total,
          provider.(),
          0,
          %{}
        )

        {:ok, %{report | cameras_done: done}}

      true ->
        receive do
          {:actual_index_repair_progress, worker_ref, worker_progress} ->
            {running, current_camera} =
              update_repair_runner_progress(running, worker_ref, worker_progress)

            emit_repair_progress(
              progress_pid,
              progress_ref,
              Map.get(worker_progress, :phase) || Map.get(worker_progress, "phase") ||
                "camera_progress",
              current_camera,
              %{report | cameras_done: done},
              total,
              provider.(),
              map_size(running),
              running
            )

            repair_volume_parallel_loop(
              volume,
              mode,
              pending,
              running,
              report,
              done,
              total,
              progress_pid,
              progress_ref,
              segment_duration_ms,
              ttl_config,
              provider
            )

          {ref, {camera, result}} ->
            {runner, running} = Map.pop(running, ref)
            if runner && runner.task, do: Process.demonitor(runner.task.ref, [:flush])

            done = done + 1
            report = merge_repair_result(report, camera, result)

            emit_repair_progress(
              progress_pid,
              progress_ref,
              "camera_done",
              camera,
              %{report | cameras_done: done},
              total,
              provider.(),
              map_size(running),
              running
            )

            repair_volume_parallel_loop(
              volume,
              mode,
              pending,
              running,
              report,
              done,
              total,
              progress_pid,
              progress_ref,
              segment_duration_ms,
              ttl_config,
              provider
            )

          {:DOWN, ref, :process, _pid, reason} ->
            {runner, running} = Map.pop(running, ref)
            camera = if runner, do: runner.camera, else: "unknown"
            done = done + if(runner, do: 1, else: 0)
            report = merge_repair_error(report, "#{camera}:#{inspect(reason)}")

            repair_volume_parallel_loop(
              volume,
              mode,
              pending,
              running,
              report,
              done,
              total,
              progress_pid,
              progress_ref,
              segment_duration_ms,
              ttl_config,
              provider
            )
        after
          500 ->
            emit_repair_progress(
              progress_pid,
              progress_ref,
              "camera_progress",
              nil,
              %{report | cameras_done: done},
              total,
              provider.(),
              map_size(running),
              running
            )

            repair_volume_parallel_loop(
              volume,
              mode,
              pending,
              running,
              report,
              done,
              total,
              progress_pid,
              progress_ref,
              segment_duration_ms,
              ttl_config,
              provider
            )
        end
    end
  end

  defp start_repair_camera_workers(
         volume,
         mode,
         pending,
         running,
         report,
         done,
         total,
         progress_pid,
         progress_ref,
         segment_duration_ms,
         ttl_config,
         provider
       ) do
    target = provider.()
    slots = max(target - map_size(running), 0)
    {to_start, pending} = Enum.split(pending, slots)
    parent = self()

    running =
      Enum.reduce(to_start, running, fn camera, acc ->
        scheduler_index = next_repair_scheduler_index(acc)
        worker_ref = "#{progress_ref}:#{camera}:#{System.unique_integer([:positive])}"

        task =
          Task.async(fn ->
            result =
              repair_volume_native(
                volume,
                mode,
                [camera],
                parent,
                worker_ref,
                segment_duration_ms,
                ttl_config
              )

            {camera, result}
          end)

        runner = %{
          task: task,
          camera: camera,
          worker_ref: worker_ref,
          scheduler_index: scheduler_index,
          progress: %{
            schedulerIndex: scheduler_index,
            cameraName: camera,
            phase: "camera_started"
          }
        }

        acc = Map.put(acc, task.ref, runner)

        emit_repair_progress(
          progress_pid,
          progress_ref,
          "camera_started",
          camera,
          %{report | cameras_done: done},
          total,
          target,
          map_size(acc),
          acc
        )

        acc
      end)

    {pending, running}
  end

  defp update_repair_runner_progress(running, worker_ref, worker_progress) do
    phase =
      Map.get(worker_progress, :phase) || Map.get(worker_progress, "phase") || "camera_progress"

    current_camera =
      Map.get(worker_progress, :currentCamera) || Map.get(worker_progress, "currentCamera")

    Enum.reduce(running, {running, current_camera}, fn {ref, runner}, {acc, camera_acc} ->
      if runner.worker_ref == worker_ref do
        progress =
          runner.progress
          |> Map.merge(%{
            schedulerIndex: runner.scheduler_index,
            cameraName: runner.camera,
            phase: phase
          })
          |> maybe_put_progress_value(:currentHour, worker_progress, "currentHour")
          |> maybe_put_progress_value(:cameraHoursDone, worker_progress, "cameraHoursDone")
          |> maybe_put_progress_value(:cameraHoursTotal, worker_progress, "cameraHoursTotal")
          |> maybe_put_progress_value(
            :cameraHourSegmentsDone,
            worker_progress,
            "cameraHourSegmentsDone"
          )
          |> maybe_put_progress_value(
            :cameraHourSegmentsTotal,
            worker_progress,
            "cameraHourSegmentsTotal"
          )

        {Map.put(acc, ref, %{runner | progress: progress}), camera_acc || runner.camera}
      else
        {acc, camera_acc}
      end
    end)
  end

  defp maybe_put_progress_value(progress, key, source, source_key) do
    case Map.get(source, key) || Map.get(source, source_key) do
      nil -> progress
      value -> Map.put(progress, key, value)
    end
  end

  defp emit_repair_progress(
         progress_pid,
         progress_ref,
         phase,
         current_camera,
         report,
         total,
         target,
         active,
         running
       ) do
    send(progress_pid, {
      :actual_index_repair_progress,
      progress_ref,
      %{
        phase: phase,
        catalogRebuildMode: report.catalog_rebuild_mode,
        volumeId: report.volume_id,
        currentCamera: current_camera || "",
        camerasDone: report.cameras_done,
        camerasTotal: total,
        catalogConcurrency: target,
        catalogConcurrencyTarget: target,
        catalogConcurrencyActive: active,
        catalogSchedulerProgress: repair_scheduler_progress(running),
        hours: report.hours,
        segments: report.segments,
        bytes: report.bytes,
        hidxFiles: report.hidx_files,
        cidxFiles: report.cidx_files,
        fileSegments: report.file_segments,
        errors: length(report.errors),
        percent: repair_percent(phase, report.cameras_done, total)
      }
    })
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp repair_scheduler_progress(running) do
    running
    |> Map.values()
    |> Enum.map(& &1.progress)
    |> Enum.sort_by(&Map.get(&1, :schedulerIndex, 0))
  end

  defp repair_percent("ok", _done, _total), do: 100
  defp repair_percent(_phase, _done, total) when total in [nil, 0], do: 0
  defp repair_percent(_phase, done, total), do: min(100, div(done * 100, max(total, 1)))

  defp repair_concurrency_provider(opts, total) do
    fallback =
      opts
      |> Keyword.get(
        :catalog_camera_concurrency,
        min(max(System.schedulers_online(), 1), max(total, 1))
      )
      |> normalize_repair_concurrency(1)

    provider = Keyword.get(opts, :catalog_camera_concurrency_provider)

    fn ->
      value =
        case provider do
          provider when is_function(provider, 0) -> provider.()
          _other -> fallback
        end

      value
      |> normalize_repair_concurrency(fallback)
      |> min(max(total, 1))
      |> max(1)
    end
  end

  defp normalize_repair_concurrency(value, _fallback) when is_integer(value), do: value

  defp normalize_repair_concurrency(value, fallback) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> fallback
    end
  end

  defp normalize_repair_concurrency(_value, fallback), do: fallback

  defp next_repair_scheduler_index(running) do
    used =
      running
      |> Map.values()
      |> Enum.map(& &1.scheduler_index)
      |> MapSet.new()

    1
    |> Stream.iterate(&(&1 + 1))
    |> Enum.find(&(not MapSet.member?(used, &1)))
  end

  defp merge_repair_result(report, _camera, {:ok, %{} = child}) do
    child = normalize_repair_report(child)

    report
    |> Map.update!(:skipped_cameras, &(&1 + child.skipped_cameras))
    |> Map.update!(:hours, &(&1 + child.hours))
    |> Map.update!(:segments, &(&1 + child.segments))
    |> Map.update!(:bytes, &(&1 + child.bytes))
    |> Map.update!(:hidx_files, &(&1 + child.hidx_files))
    |> Map.update!(:cidx_files, &(&1 + child.cidx_files))
    |> Map.update!(:file_segments, &(&1 + child.file_segments))
    |> Map.update!(:errors, &Enum.take(&1 ++ child.errors, 64))
    |> maybe_mark_repair_warning()
    |> Map.update!(:camera_names, fn names ->
      child.camera_names
      |> Enum.reduce(names, &MapSet.put(&2, &1))
    end)
  end

  defp merge_repair_result(report, camera, :unavailable) do
    merge_repair_error(report, "#{camera}:native_actual_index_repair_unavailable")
  end

  defp merge_repair_result(report, camera, {:error, reason}) do
    merge_repair_error(report, "#{camera}:#{inspect(reason)}")
  end

  defp merge_repair_result(report, camera, other) do
    merge_repair_error(report, "#{camera}:unexpected_result:#{inspect(other)}")
  end

  defp merge_repair_error(report, reason) do
    report
    |> Map.update!(:errors, &Enum.take(&1 ++ [reason], 64))
    |> maybe_mark_repair_warning()
  end

  defp maybe_mark_repair_warning(%{errors: errors} = report) when errors != [] do
    %{report | status: "warning"}
  end

  defp maybe_mark_repair_warning(report), do: report

  defp empty_repair_report(%Volume{} = volume, mode, total) do
    %{
      status: "ok",
      source: "native_actual_index_repair",
      catalog_rebuild_mode: to_string(mode || "files"),
      volume_id: volume_id(volume),
      root: volume.root,
      cameras: 0,
      cameras_total: total,
      cameras_done: 0,
      skipped_cameras: 0,
      hours: 0,
      segments: 0,
      bytes: 0,
      retention_pending: 0,
      hidx_files: 0,
      cidx_files: 0,
      file_segments: 0,
      errors: [],
      camera_names: MapSet.new()
    }
  end

  defp repair_camera_names(_volume, requested) when is_list(requested) and requested != [] do
    requested
  end

  defp repair_camera_names(%Volume{} = volume, _requested) do
    segments_root = Path.join(volume.root, "segments")

    with {:ok, entries} <-
           RawFileIO.ls_optional(segments_root, source: :actual_index_repair_camera_dirs) do
      entries
      |> Enum.filter(&is_binary/1)
      |> Enum.filter(fn entry ->
        RawFileIO.dir?(Path.join(segments_root, entry),
          source: :actual_index_repair_camera_dir
        )
      end)
      |> Enum.sort()
    else
      _other -> []
    end
  end

  def segment_committed(
        volume,
        camera,
        hour_key,
        hour_path,
        segment_path,
        metadata,
        opts \\ []
      )

  def segment_committed(volume, camera, hour_key, hour_path, segment_path, metadata, opts)
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_binary(segment_path) do
    result =
      FFmpegIngest.actual_index_segment_committed(
        volume_id(volume),
        camera,
        hour_key,
        volume_root(volume, opts),
        hour_path,
        hidx_path(volume, hour_path, opts),
        segment_id(segment_path, metadata),
        segment_path,
        unix_ms(metadata),
        duration_ms(metadata),
        bytes(metadata),
        duration_exact(metadata),
        layout_string(metadata),
        byterange_offset(metadata, :init_byterange),
        byterange_length(metadata, :init_byterange),
        byterange_offset(metadata, :segment_byterange),
        byterange_length(metadata, :segment_byterange),
        base_decode_time(metadata),
        fragment_count(metadata),
        init_signature(metadata),
        to_string(Keyword.get(opts, :loaded_from, :ingest)),
        native_hidx_generation(metadata),
        native_hidx_header(metadata),
        hidx_actual_ttl_ms(opts),
        Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms()),
        native_hidx_summary_count(metadata),
        native_hidx_summary_from_unix_ms(metadata),
        native_hidx_summary_to_unix_ms(metadata),
        native_hidx_summary_bytes(metadata),
        native_hidx_summary_ranges(metadata),
        durable_indexed?(opts),
        payload_ref(metadata),
        payload_bytes(metadata)
      )

    result
  end

  def segment_committed(
        _volume,
        _camera,
        _hour_key,
        _hour_path,
        _segment_path,
        _metadata,
        _opts
      ),
      do: :ok

  def live_buffer_segment_committed(
        volume,
        camera,
        hour_key,
        hour_path,
        segment_path,
        metadata,
        opts \\ []
      ) do
    opts =
      opts
      |> Keyword.put(:durable_indexed, false)
      |> Keyword.put_new(:loaded_from, :live_buffer)
      |> Keyword.put_new(:persist_cidx_journal?, false)

    segment_committed(volume, camera, hour_key, hour_path, segment_path, metadata, opts)
  end

  defp ensure_cidx_disk_baseline(volume, camera, opts)

  defp ensure_cidx_disk_baseline(volume, camera, opts) when is_binary(camera) do
    FFmpegIngest.actual_index_cidx_ensure_disk_baseline(
      volume_id(volume),
      camera,
      volume_root(volume, opts),
      camera_path(volume, camera, opts),
      cidx_path(volume, camera, opts),
      Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms()),
      Keyword.get(opts, :cidx_disk_mirror_ttl_ms, cidx_disk_mirror_ttl_ms())
    )
  end

  defp ensure_cidx_disk_baseline(_volume, _camera, _opts), do: false

  def hidx_hour_snapshot(volume, camera, hour_key, hour_path, opts \\ [])

  def hidx_hour_snapshot(volume, camera, hour_key, hour_path, opts)
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    volume_id = volume_id(volume)

    result =
      FFmpegIngest.actual_index_hidx_hour_snapshot(
        volume_id,
        camera,
        hour_key,
        volume_root(volume, opts),
        hour_path,
        hidx_path(volume, hour_path, opts),
        hidx_actual_ttl_ms(opts),
        Keyword.get(opts, :hidx_disk_mirror_ttl_ms, hidx_disk_mirror_ttl_ms()),
        Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms()),
        Keyword.get(opts, :hidx_absent_as_deleted?, false)
      )
      |> normalize_hidx_snapshot()

    result
  end

  def hidx_hour_snapshot(_volume, _camera, _hour_key, _hour_path, _opts), do: :not_found

  def live_buffer_memory_payload(volume, camera, relative, opts \\ [])

  def live_buffer_memory_payload(%Volume{} = volume, camera, relative, opts)
      when is_binary(camera) and is_binary(relative) do
    with {:ok, %{hour_key: hour_key, filename: filename}} <-
           StorageLayout.segment_entry_from_relative(relative),
         hour_path <- ArchiveStorage.hour_path(volume, camera, hour_key),
         {:ok, %{hour_index: %{segments: segments}}} <-
           hidx_hour_snapshot(
             volume,
             camera,
             hour_key,
             hour_path,
             Keyword.put(opts, :persist_cidx_journal?, false)
           ),
         %{payload_ref: payload_ref} = entry when is_binary(payload_ref) <-
           Enum.find(segments, fn segment ->
             Map.get(segment, :filename) == filename and
               Map.get(segment, :status, "present") == "present"
           end),
         {:ok, payload} <- FFmpegIngest.live_buffer_payload_get(payload_ref) do
      {:ok,
       entry
       |> Map.put(:payload, payload)
       |> Map.put(:relative, relative)
       |> Map.put(:volume_id, volume_id(volume))
       |> Map.put(:full_path, ArchiveStorage.segment_path(volume, camera, relative))}
    else
      _other -> :error
    end
  end

  def live_buffer_memory_payload(_volume, _camera, _relative, _opts), do: :error

  def retention_candidates(volume_id, camera, cutoff_ms, limit \\ 512)

  def retention_candidates(volume_id, camera, cutoff_ms, limit)
      when is_binary(volume_id) and is_binary(camera) and is_integer(cutoff_ms) do
    FFmpegIngest.actual_index_retention_candidates(volume_id, camera, cutoff_ms, limit)
    |> normalize_candidates()
  end

  def retention_candidates(_volume_id, _camera, _cutoff_ms, _limit), do: []

  def retention_hour_candidates(volume_id, camera, hour_key, cutoff_ms, limit \\ 512)

  def retention_hour_candidates(volume_id, camera, hour_key, cutoff_ms, limit)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
             is_integer(cutoff_ms) do
    FFmpegIngest.actual_index_retention_hour_candidates(
      volume_id,
      camera,
      hour_key,
      cutoff_ms,
      limit
    )
    |> normalize_candidates()
  end

  def retention_hour_candidates(_volume_id, _camera, _hour_key, _cutoff_ms, _limit), do: []

  def retention_plan(volumes, camera, cutoff_ms, limit \\ 512, opts \\ [])

  def retention_plan(volumes, camera, cutoff_ms, limit, opts)
      when is_list(volumes) and is_binary(camera) and is_integer(cutoff_ms) do
    volumes
    |> Enum.map(&retention_plan_request(&1, camera, cutoff_ms, limit, opts))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] ->
        []

      requests ->
        requests
        |> FFmpegIngest.actual_index_retention_plan(ttl_config())
        |> normalize_retention_plan()
    end
  end

  def retention_plan(_volumes, _camera, _cutoff_ms, _limit, _opts), do: []

  def hour_known?(volume_id, camera, hour_key)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    FFmpegIngest.actual_index_hour_known?(volume_id, camera, hour_key)
  end

  def hour_known?(_volume_id, _camera, _hour_key), do: false

  def mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    result =
      FFmpegIngest.actual_index_mark_delete_queued(
        volume_id,
        camera,
        hour_key,
        segment_ids,
        delete_task_id
      )

    result
  end

  def mark_delete_queued(_volume_id, _camera, _hour_key, _segment_ids, _delete_task_id), do: 0

  def mark_hour_delete_queued(volume_id, camera, hour_key, delete_task_id)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    result =
      FFmpegIngest.actual_index_mark_hour_delete_queued(
        volume_id,
        camera,
        hour_key,
        delete_task_id,
        cidx_actual_ttl_ms()
      )

    result
  end

  def mark_hour_delete_queued(_volume_id, _camera, _hour_key, _delete_task_id), do: 0

  def mark_delete_queued_batch(entries) when is_list(entries) do
    result =
      FFmpegIngest.actual_index_mark_delete_queued_batch(
        entries,
        cidx_actual_ttl_ms()
      )

    result
  end

  def mark_delete_queued_batch(_entries), do: 0

  def mark_delete_active(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_active(delete_task_id)

  def mark_delete_done(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_done(delete_task_id)

  def retention_delete_batch(entries) when is_list(entries) do
    FFmpegIngest.actual_index_retention_delete_batch(
      entries,
      hidx_actual_tail_ttl_ms(),
      cidx_actual_ttl_ms()
    )
  end

  def retention_delete_batch(_entries), do: :unavailable

  def mark_delete_failed(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_failed(delete_task_id)

  def mark_hour_deleted(volume_id, camera, hour_key) do
    result =
      FFmpegIngest.actual_index_mark_hour_deleted(
        volume_id,
        camera,
        hour_key,
        hidx_actual_tail_ttl_ms(),
        cidx_actual_ttl_ms()
      )

    result
  end

  def cidx_pending_keys(_opts \\ []), do: FFmpegIngest.actual_index_cidx_pending_keys()

  def cidx_pending_key_age_stats(keys, _opts \\ []) do
    keys
    |> FFmpegIngest.actual_index_cidx_pending_key_age_stats()
    |> normalize_age_stats()
  end

  def cidx_deltas(keys, _opts \\ []) do
    keys
    |> FFmpegIngest.actual_index_cidx_deltas()
    |> Enum.map(&normalize_cidx_delta/1)
    |> Enum.reject(&(&1.entries == []))
  end

  def cidx_materializable_snapshots(requests, opts \\ [])

  def cidx_materializable_snapshots(requests, opts) when is_list(requests) do
    with :ok <- ensure_cidx_materialization_baselines(requests, opts) do
      keys = Enum.map(requests, &cidx_materialization_key/1)
      deltas = cidx_deltas(keys, opts)

      case Enum.find(deltas, &(Map.get(&1, :disk_state) == "missing_mirror")) do
        nil -> {:ok, Enum.map(deltas, &hide_cidx_materialization_internals/1)}
        delta -> {:error, {:cidx_materialization_not_ready, {delta.volume_id, delta.camera}}}
      end
    end
  end

  def cidx_materializable_snapshots(_requests, _opts), do: {:ok, []}

  def cidx_camera_snapshot(volume, camera, opts \\ [])

  def cidx_camera_snapshot(%Volume{} = volume, camera, opts) when is_binary(camera) do
    FFmpegIngest.actual_index_cidx_camera_snapshot(
      volume_id(volume),
      camera,
      volume_root(volume, opts),
      camera_path(volume, camera, opts),
      cidx_path(volume, camera, opts),
      Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms()),
      Keyword.get(opts, :cidx_disk_mirror_ttl_ms, cidx_disk_mirror_ttl_ms())
    )
    |> normalize_cidx_snapshot()
  end

  def cidx_camera_snapshot(_volume, _camera, _opts), do: :not_found

  def latest_archive_unix_by_camera(camera_names) when is_list(camera_names) do
    camera_names
    |> FFmpegIngest.actual_index_cidx_latest_by_camera()
    |> normalize_latest_archive_unix_by_camera()
  end

  def latest_archive_unix_by_camera(_camera_names), do: %{}

  def latest_archive_entry(volumes, camera, opts \\ [])

  def latest_archive_entry(volumes, camera, opts) when is_list(volumes) and is_binary(camera) do
    volumes
    |> Enum.flat_map(&latest_archive_hour_candidates(&1, camera, opts))
    |> Enum.sort_by(&Map.get(&1, :latest_unix_ms, 0), :desc)
    |> Enum.reduce_while(nil, fn candidate, _acc ->
      case latest_archive_entry_from_hour(candidate, opts) do
        nil -> {:cont, nil}
        entry -> {:halt, entry}
      end
    end)
  end

  def latest_archive_entry(_volumes, _camera, _opts), do: nil

  def cidx_ack_delta(volume_id, camera, generation, opts \\ []) do
    disk_header = Keyword.get(opts, :disk_header)

    result =
      if is_nil(disk_header) do
        FFmpegIngest.actual_index_cidx_ack_delta(
          volume_id,
          camera,
          generation,
          cidx_disk_mirror_ttl_ms()
        )
      else
        FFmpegIngest.actual_index_cidx_ack_delta_with_header(
          volume_id,
          camera,
          generation,
          disk_header,
          cidx_disk_mirror_ttl_ms()
        )
      end

    case result do
      true -> :ok
      false -> {:error, :not_found}
      {:error, _reason} = error -> error
      other -> {:error, {:unexpected_result, other}}
    end
  end

  def hidx_ack_materialized(volume_id, camera, hour_key, generation, disk_header \\ nil) do
    result =
      FFmpegIngest.actual_index_hidx_ack_materialized(
        volume_id,
        camera,
        hour_key,
        generation,
        disk_header,
        hidx_disk_mirror_ttl_ms(),
        cidx_actual_ttl_ms()
      )

    result
  end

  def restore_cidx_actual_entries(entries, opts \\ [])

  def restore_cidx_actual_entries(entries, _opts) when is_list(entries) do
    payload = Enum.flat_map(entries, &restore_cidx_actual_entry/1)

    if payload == [] do
      {:ok, 0}
    else
      case FFmpegIngest.actual_index_cidx_restore_entries(payload) do
        restored when is_integer(restored) -> {:ok, restored}
        :unavailable -> :unavailable
        {:error, _reason} = error -> error
        other -> {:error, {:unexpected_result, other}}
      end
    end
  end

  def restore_cidx_actual_entries(_entries, _opts), do: {:ok, 0}

  def hidx_materialize_pending(limit \\ 128) do
    FFmpegIngest.actual_index_hidx_materialize_pending(
      limit,
      hidx_actual_tail_ttl_ms(),
      hidx_disk_mirror_ttl_ms(),
      cidx_actual_ttl_ms()
    )
  end

  def configure_hidx_materializer(enabled, interval_ms, limit) do
    FFmpegIngest.actual_index_hidx_materializer_configure(
      enabled,
      interval_ms,
      limit,
      hidx_actual_tail_ttl_ms(),
      hidx_disk_mirror_ttl_ms(),
      cidx_actual_ttl_ms()
    )
  end

  def hidx_materializer_stats do
    FFmpegIngest.actual_index_hidx_materializer_stats()
  end

  def note_legacy_direct_read, do: FFmpegIngest.actual_index_note_legacy_direct_usage(:read)
  def note_legacy_direct_write, do: FFmpegIngest.actual_index_note_legacy_direct_usage(:write)

  def note_legacy_camera_read,
    do: FFmpegIngest.actual_index_note_legacy_direct_usage(:camera_read)

  def note_legacy_camera_write,
    do: FFmpegIngest.actual_index_note_legacy_direct_usage(:camera_write)

  defp normalize_repair_report(%{} = report) do
    camera_names = repair_report_camera_names(report)

    %{
      status: string_value(report, "status", "ok"),
      source: string_value(report, "source", "native_actual_index_repair"),
      catalog_rebuild_mode: string_value(report, "catalogRebuildMode"),
      volume_id: string_value(report, "volumeId"),
      root: string_value(report, "root"),
      cameras: repair_report_camera_count(report, camera_names),
      cameras_total: int_value(report, "camerasTotal"),
      cameras_done: int_value(report, "camerasDone"),
      skipped_cameras: int_value(report, "skippedCameras"),
      hours: int_value(report, "hours"),
      segments: int_value(report, "segments"),
      bytes: int_value(report, "bytes"),
      retention_pending: 0,
      hidx_files: int_value(report, "hidxFiles"),
      cidx_files: int_value(report, "cidxFiles"),
      file_segments: int_value(report, "fileSegments"),
      errors: list_value(report, "errors"),
      camera_names: camera_names
    }
  end

  defp repair_report_camera_count(report, camera_names) do
    case int_value(report, "cameras") do
      0 -> length(camera_names)
      value -> value
    end
  end

  defp repair_report_camera_names(report) do
    value = map_get(report, "cameraNames") || map_get(report, :camera_names)

    cond do
      is_list(value) ->
        value

      match?(%MapSet{}, value) ->
        MapSet.to_list(value)

      true ->
        []
    end
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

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

  defp repair_segment_duration_ms(opts) do
    case Keyword.get(opts, :segment_duration_ms) do
      value when not is_nil(value) ->
        max(int_value(value, 4_000), 1)

      _missing ->
        opts
        |> Keyword.get(:segment_duration, 4)
        |> segment_duration_seconds_to_ms()
    end
  end

  defp segment_duration_seconds_to_ms(value) when is_integer(value), do: max(value * 1_000, 1)

  defp segment_duration_seconds_to_ms(value) when is_float(value),
    do: max(round(value * 1_000), 1)

  defp segment_duration_seconds_to_ms(value) when is_binary(value) do
    case Float.parse(value) do
      {parsed, ""} -> segment_duration_seconds_to_ms(parsed)
      _other -> 4_000
    end
  end

  defp segment_duration_seconds_to_ms(_value), do: 4_000

  defp ttl_config do
    %{
      hidx_actual_head_ttl_ms: hidx_actual_head_ttl_ms(),
      hidx_actual_tail_ttl_ms: hidx_actual_tail_ttl_ms(),
      hidx_disk_mirror_ttl_ms: hidx_disk_mirror_ttl_ms(),
      cidx_actual_ttl_ms: cidx_actual_ttl_ms(),
      cidx_disk_mirror_ttl_ms: cidx_disk_mirror_ttl_ms(),
      hidx_actual_max_entries: hidx_actual_max_entries(),
      hidx_actual_max_bytes: hidx_actual_max_bytes(),
      hidx_disk_mirror_max_entries: hidx_disk_mirror_max_entries(),
      hidx_disk_mirror_max_bytes: hidx_disk_mirror_max_bytes(),
      cidx_actual_max_entries: cidx_actual_max_entries(),
      cidx_actual_max_bytes: cidx_actual_max_bytes(),
      cidx_disk_mirror_max_entries: cidx_disk_mirror_max_entries(),
      cidx_disk_mirror_max_bytes: cidx_disk_mirror_max_bytes()
    }
  end

  defp hidx_actual_head_ttl_ms do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_actual_head_ttl_ms,
      @default_hidx_actual_head_ttl_ms,
      0
    )
  end

  defp hidx_actual_ttl_ms(opts) do
    opts
    |> Keyword.get(:hidx_actual_ttl_ms, Keyword.get(opts, :ttl_ms, hidx_actual_head_ttl_ms()))
    |> normalize_ttl_ms(hidx_actual_head_ttl_ms())
  end

  defp hidx_actual_tail_ttl_ms do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_actual_tail_ttl_ms,
      @default_hidx_actual_tail_ttl_ms,
      0
    )
  end

  defp hidx_disk_mirror_ttl_ms do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_disk_mirror_ttl_ms,
      @default_hidx_disk_mirror_ttl_ms,
      0
    )
  end

  defp cidx_actual_ttl_ms do
    RuntimeEnv.app_env_int(:actual_index_cidx_actual_ttl_ms, @default_cidx_actual_ttl_ms, 0)
  end

  defp cidx_disk_mirror_ttl_ms do
    RuntimeEnv.app_env_int(
      :actual_index_cidx_disk_mirror_ttl_ms,
      @default_cidx_disk_mirror_ttl_ms,
      0
    )
  end

  defp hidx_actual_max_entries do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_actual_max_entries,
      @default_hidx_actual_max_entries,
      0
    )
  end

  defp hidx_actual_max_bytes do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_actual_max_bytes,
      @default_hidx_actual_max_bytes,
      0
    )
  end

  defp hidx_disk_mirror_max_entries do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_disk_mirror_max_entries,
      @default_hidx_disk_mirror_max_entries,
      0
    )
  end

  defp hidx_disk_mirror_max_bytes do
    RuntimeEnv.app_env_int(
      :actual_index_hidx_disk_mirror_max_bytes,
      @default_hidx_disk_mirror_max_bytes,
      0
    )
  end

  defp cidx_actual_max_entries do
    RuntimeEnv.app_env_int(
      :actual_index_cidx_actual_max_entries,
      @default_cidx_actual_max_entries,
      0
    )
  end

  defp cidx_actual_max_bytes do
    RuntimeEnv.app_env_int(
      :actual_index_cidx_actual_max_bytes,
      @default_cidx_actual_max_bytes,
      0
    )
  end

  defp cidx_disk_mirror_max_entries do
    RuntimeEnv.app_env_int(
      :actual_index_cidx_disk_mirror_max_entries,
      @default_cidx_disk_mirror_max_entries,
      0
    )
  end

  defp cidx_disk_mirror_max_bytes do
    RuntimeEnv.app_env_int(
      :actual_index_cidx_disk_mirror_max_bytes,
      @default_cidx_disk_mirror_max_bytes,
      0
    )
  end

  defp normalize_ttl_ms(value, _default) when is_integer(value), do: max(value, 0)
  defp normalize_ttl_ms(:infinity, _default), do: 0

  defp normalize_ttl_ms(value, default) when is_binary(value) do
    trimmed = String.trim(value)

    if String.downcase(trimmed) in ["inf", "infinity"] do
      0
    else
      case Integer.parse(trimmed) do
        {int, ""} -> max(int, 0)
        _other -> max(default, 0)
      end
    end
  end

  defp normalize_ttl_ms(_value, default), do: max(default, 0)

  defp repair_cache_ttl_ms(opts, key) do
    case opts
         |> Keyword.get(key, @default_repair_cache_ttl_ms)
         |> normalize_ttl_ms(@default_repair_cache_ttl_ms) do
      ttl_ms when is_integer(ttl_ms) and ttl_ms > 0 -> ttl_ms
      _other -> @default_repair_cache_ttl_ms
    end
  end

  defp normalize_hidx_snapshot(%{} = snapshot) do
    case string_value(snapshot, "status") do
      "present" ->
        {:ok,
         %{
           status: :present,
           source: string_value(snapshot, "source"),
           volume_id: string_value(snapshot, "volumeId"),
           camera: string_value(snapshot, "camera"),
           hour_key: string_value(snapshot, "hourKey"),
           hour_path: string_value(snapshot, "hourPath"),
           hidx_path: string_value(snapshot, "hidxPath"),
           generation: int_value(snapshot, "generation"),
           disk_generation: int_value(snapshot, "diskGeneration"),
           dirty_hidx?: bool_value(snapshot, "dirtyHidx"),
           hour_index: normalize_hour_index(map_value(snapshot, "hourIndex"))
         }}

      "deleted" ->
        {:deleted,
         %{
           source: string_value(snapshot, "source"),
           volume_id: string_value(snapshot, "volumeId"),
           camera: string_value(snapshot, "camera"),
           hour_key: string_value(snapshot, "hourKey")
         }}

      _other ->
        :not_found
    end
  end

  defp normalize_hidx_snapshot(_snapshot), do: :not_found

  defp normalize_candidates(candidates) when is_list(candidates) do
    Enum.map(candidates, fn candidate ->
      %{
        volume_id: string_value(candidate, "volumeId"),
        camera: string_value(candidate, "camera"),
        hour_key: string_value(candidate, "hourKey"),
        hour_path: string_value(candidate, "hourPath"),
        segment_id: string_value(candidate, "segmentId"),
        path: string_value(candidate, "path"),
        unix_ms: int_value(candidate, "unixMs"),
        duration_ms: int_value(candidate, "durationMs"),
        bytes: int_value(candidate, "bytes")
      }
    end)
  end

  defp normalize_candidates(_candidates), do: []

  defp normalize_retention_plan(plan) when is_list(plan) do
    plan
    |> Enum.map(&normalize_retention_plan_task/1)
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_retention_plan(_plan), do: []

  defp normalize_retention_plan_task(%{} = task) do
    type = retention_plan_task_type(string_value(task, "type"))
    path = string_value(task, "path")

    if is_nil(type) or path == "" do
      nil
    else
      %{
        type: type,
        path: path,
        bytes: retention_plan_task_bytes(map_get(task, "bytes")),
        metric: retention_plan_task_metric(string_value(task, "metric")),
        volume_id: string_value(task, "volumeId"),
        camera: string_value(task, "camera"),
        hour_key: string_value(task, "hourKey"),
        hour_path: string_value(task, "hourPath"),
        source: retention_plan_task_source(string_value(task, "source")),
        segment_id: string_value(task, "segmentId"),
        actual_index_delete_task_id: string_value(task, "actualIndexDeleteTaskId"),
        files_estimate: int_value(task, "filesEstimate"),
        physical_bytes_estimate?: bool_value(task, "physicalBytesEstimate")
      }
      |> Enum.reject(fn {_key, value} -> value in [nil, ""] end)
      |> Map.new()
    end
  end

  defp normalize_retention_plan_task(_task), do: nil

  defp retention_plan_task_type("dir"), do: :dir
  defp retention_plan_task_type("file"), do: :file
  defp retention_plan_task_type("indexed_dir"), do: :indexed_dir
  defp retention_plan_task_type(value) when value in [:dir, :file, :indexed_dir], do: value
  defp retention_plan_task_type(_value), do: nil

  defp retention_plan_task_metric("hour_dir"), do: :hour_dir
  defp retention_plan_task_metric("file"), do: :file
  defp retention_plan_task_metric(value) when value in [:hour_dir, :file], do: value
  defp retention_plan_task_metric(_value), do: :file

  defp retention_plan_task_source("actual_retention_plan"), do: :actual_retention_plan
  defp retention_plan_task_source(value) when is_atom(value), do: value
  defp retention_plan_task_source(_value), do: :actual_retention_plan

  defp retention_plan_task_bytes("unknown"), do: :unknown
  defp retention_plan_task_bytes(value) when is_integer(value) and value > 0, do: value
  defp retention_plan_task_bytes(value) when is_binary(value), do: int_value(value, 0)
  defp retention_plan_task_bytes(_value), do: :unknown

  defp normalize_cidx_delta(%{} = delta) do
    %{
      volume_id: string_value(delta, "volume_id"),
      volume_root: string_value(delta, "volume_root"),
      camera: string_value(delta, "camera"),
      generation: int_value(delta, "generation"),
      applied_generation: int_value(delta, "applied_generation"),
      disk_state: string_value(delta, "disk_state"),
      disk_header: map_get(delta, "disk_header"),
      entries:
        delta
        |> list_value("entries")
        |> Enum.map(&normalize_cidx_entry/1)
        |> Enum.reject(&is_nil/1)
    }
  end

  defp normalize_cidx_delta(_delta),
    do: %{volume_id: nil, camera: nil, generation: 0, applied_generation: 0, entries: []}

  defp ensure_cidx_materialization_baselines(requests, opts) do
    requests
    |> Enum.reduce_while(:ok, fn request, :ok ->
      case ensure_cidx_materialization_baseline(request, opts) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp ensure_cidx_materialization_baseline(request, opts) do
    with %{volume: %Volume{} = volume, camera: camera} <-
           normalize_cidx_materialization_request(request),
         true <- ensure_cidx_disk_baseline(volume, camera, opts) do
      :ok
    else
      %{volume: _volume, camera: _camera} ->
        :ok

      false ->
        {:error, {:cidx_disk_baseline_unavailable, cidx_materialization_key(request)}}

      _invalid ->
        :ok
    end
  end

  defp normalize_cidx_materialization_request({%Volume{} = volume, camera})
       when is_binary(camera),
       do: %{volume: volume, camera: camera}

  defp normalize_cidx_materialization_request(%{volume: %Volume{} = volume, camera: camera})
       when is_binary(camera),
       do: %{volume: volume, camera: camera}

  defp normalize_cidx_materialization_request(%{volume_id: volume_id, camera: camera})
       when is_binary(volume_id) and is_binary(camera),
       do: %{volume: volume_id, camera: camera}

  defp normalize_cidx_materialization_request({volume_id, camera})
       when is_binary(volume_id) and is_binary(camera),
       do: %{volume: volume_id, camera: camera}

  defp normalize_cidx_materialization_request(_request), do: nil

  defp cidx_materialization_key(request) do
    case normalize_cidx_materialization_request(request) do
      %{volume: %Volume{} = volume, camera: camera} -> {volume.id, camera}
      %{volume: volume_id, camera: camera} when is_binary(volume_id) -> {volume_id, camera}
      _invalid -> {"", ""}
    end
  end

  defp hide_cidx_materialization_internals(delta) when is_map(delta) do
    delta
    |> Map.drop([:applied_generation, :disk_state, :disk_header])
    |> Map.update(:entries, [], fn entries ->
      Enum.map(
        entries,
        &Map.drop(&1, [:hidx_generation, :hidx_materialized_generation, :hidx_status])
      )
    end)
  end

  defp hide_cidx_materialization_internals(delta), do: delta

  defp normalize_cidx_snapshot(%{} = snapshot) do
    case string_value(snapshot, "status") do
      "present" ->
        {:ok,
         %{
           status: :present,
           source: string_value(snapshot, "source"),
           volume_id: string_value(snapshot, "volumeId"),
           volume_root: string_value(snapshot, "volumeRoot"),
           camera: string_value(snapshot, "camera"),
           generation: int_value(snapshot, "generation"),
           disk_generation: int_value(snapshot, "diskGeneration"),
           dirty_cidx?: bool_value(snapshot, "dirtyCidx"),
           hours: normalize_cidx_snapshot_hours(map_value(snapshot, "hours"))
         }}

      _other ->
        :not_found
    end
  end

  defp normalize_cidx_snapshot(_snapshot), do: :not_found

  defp normalize_latest_archive_unix_by_camera(%{} = latest_by_camera) do
    latest_by_camera
    |> Enum.reduce(%{}, fn {camera, latest_ms}, acc ->
      case int_value(latest_ms, 0) do
        value when value > 0 -> Map.put(acc, to_string(camera), div(value, 1_000))
        _other -> acc
      end
    end)
  end

  defp normalize_latest_archive_unix_by_camera(_latest_by_camera), do: %{}

  defp latest_archive_hour_candidates(%Volume{} = volume, camera, opts) do
    case cidx_camera_snapshot(volume, camera, opts) do
      {:ok, %{hours: hours}} when is_map(hours) ->
        hours
        |> Enum.flat_map(fn {hour_key, hour} ->
          case latest_archive_hour_candidate(volume, camera, hour_key, hour) do
            nil -> []
            candidate -> [candidate]
          end
        end)

      _other ->
        []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp latest_archive_hour_candidates(_volume, _camera, _opts), do: []

  defp latest_archive_hour_candidate(%Volume{} = volume, camera, hour_key, %{} = hour) do
    latest_unix_ms = latest_archive_hour_unix_ms(hour)

    if latest_unix_ms > 0 do
      %{
        volume: volume,
        camera: camera,
        hour_key: hour_key,
        hour_path:
          non_empty_string(Map.get(hour, :hour_path)) ||
            ArchiveStorage.hour_path(volume, camera, hour_key),
        latest_unix_ms: latest_unix_ms
      }
    end
  end

  defp latest_archive_hour_candidate(_volume, _camera, _hour_key, _hour), do: nil

  defp latest_archive_hour_unix_ms(%{hour_index: %{summary: %{to_unix_ms: to_unix_ms}}})
       when is_integer(to_unix_ms) and to_unix_ms > 0,
       do: to_unix_ms

  defp latest_archive_hour_unix_ms(%{hour_index: %{summary: %{ranges: ranges}}})
       when is_list(ranges) do
    ranges
    |> Enum.map(fn
      %{from: from, duration: duration} when is_integer(from) and is_integer(duration) ->
        from + duration

      _range ->
        0
    end)
    |> Enum.max(fn -> 0 end)
  end

  defp latest_archive_hour_unix_ms(_hour), do: 0

  defp latest_archive_entry_from_hour(
         %{volume: %Volume{} = volume, camera: camera, hour_key: hour_key, hour_path: hour_path},
         opts
       ) do
    case hidx_hour_snapshot(volume, camera, hour_key, hour_path, opts) do
      {:ok, %{hour_index: %{segments: segments}}} when is_list(segments) ->
        segments
        |> Enum.filter(&present_archive_segment?/1)
        |> Enum.max_by(&segment_unix_ms/1, fn -> nil end)
        |> latest_archive_entry_from_segment(volume, camera, hour_key, hour_path)

      _other ->
        nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp latest_archive_entry_from_hour(_candidate, _opts), do: nil

  defp present_archive_segment?(%{filename: filename, status: status})
       when is_binary(filename) and status in ["", "present"],
       do: true

  defp present_archive_segment?(_segment), do: false

  defp segment_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp segment_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp segment_unix_ms(_segment), do: 0

  defp latest_archive_entry_from_segment(nil, _volume, _camera, _hour_key, _hour_path), do: nil

  defp latest_archive_entry_from_segment(
         %{filename: filename} = segment,
         %Volume{} = volume,
         camera,
         hour_key,
         _hour_path
       )
       when is_binary(filename) do
    relative = Path.join(hour_key, filename)

    segment
    |> Map.put(:volume_id, volume.id)
    |> Map.put(:hour_key, hour_key)
    |> Map.put(:relative, relative)
    |> Map.put(:full_path, ArchiveStorage.segment_path(volume, camera, relative))
  end

  defp latest_archive_entry_from_segment(_segment, _volume, _camera, _hour_key, _hour_path),
    do: nil

  defp normalize_cidx_snapshot_hours(%{} = hours) do
    hours
    |> Enum.map(fn {hour_key, hour} ->
      {to_string(hour_key), normalize_cidx_snapshot_hour(hour)}
    end)
    |> Enum.reject(fn {_hour_key, hour} -> is_nil(hour) end)
    |> Map.new()
  end

  defp normalize_cidx_snapshot_hours(_hours), do: %{}

  defp normalize_cidx_snapshot_hour(%{} = hour) do
    case normalize_hour_index(map_value(hour, "hourIndex")) do
      nil ->
        nil

      hour_index ->
        %{
          hour_path: string_value(hour, "hourPath"),
          generation: int_value(hour, "generation"),
          hidx_generation: int_value(hour, "hidxGeneration"),
          hidx_materialized_generation: int_value(hour, "hidxMaterializedGeneration"),
          hidx_status: string_value(hour, "hidxStatus"),
          hour_index: hour_index
        }
    end
  end

  defp normalize_cidx_snapshot_hour(_hour), do: nil

  defp normalize_cidx_entry(%{} = entry) do
    state =
      case string_value(entry, "state") do
        "present" -> :present
        "deleted" -> :deleted
        _other -> nil
      end

    if is_nil(state) do
      nil
    else
      %{
        state: state,
        volume_id: string_value(entry, "volume_id"),
        volume_root: string_value(entry, "volume_root"),
        skip_volume_index?: bool_value(entry, "skip_volume_index?"),
        camera: string_value(entry, "camera"),
        hour_key: string_value(entry, "hour_key"),
        hour_path: string_value(entry, "hour_path"),
        generation: int_value(entry, "generation"),
        hidx_generation: int_value(entry, "hidx_generation"),
        hidx_materialized_generation: int_value(entry, "hidx_materialized_generation"),
        hidx_status: string_value(entry, "hidx_status"),
        queued_ms: int_value(entry, "queued_ms")
      }
      |> maybe_put_hour_index(normalize_hour_index(map_value(entry, "hour_index")))
    end
  end

  defp normalize_cidx_entry(_entry), do: nil

  defp restore_cidx_actual_entry(%{} = entry) do
    with state when state in [:present, :deleted] <- Map.get(entry, :state),
         volume_id when is_binary(volume_id) and volume_id != "" <- Map.get(entry, :volume_id),
         volume_root when is_binary(volume_root) <- Map.get(entry, :volume_root),
         camera when is_binary(camera) and camera != "" <- Map.get(entry, :camera),
         hour_key when is_binary(hour_key) and hour_key != "" <- Map.get(entry, :hour_key),
         hour_path when is_binary(hour_path) <- Map.get(entry, :hour_path),
         generation when is_integer(generation) <- Map.get(entry, :generation) do
      hour_index = Map.get(entry, :hour_index)
      summary = normalize_restore_summary(hour_index)
      hidx_generation = restore_hidx_generation(entry, hour_index, generation)
      hidx_materialized_generation = restore_hidx_materialized_generation(entry, hidx_generation)

      [
        %{
          state: Atom.to_string(state),
          volume_id: volume_id,
          volume_root: volume_root,
          camera: camera,
          hour_key: hour_key,
          hour_path: hour_path,
          generation: max(generation, 0),
          hidx_generation: hidx_generation,
          hidx_materialized_generation: hidx_materialized_generation,
          hidx_status: restore_hidx_status(entry, hidx_generation, hidx_materialized_generation),
          queued_ms: int_value(Map.get(entry, :queued_ms), 0),
          count: if(state == :deleted, do: 0, else: int_value(Map.get(summary, :count), 0)),
          from_unix_ms: nullable_restore_ms(Map.get(summary, :from_unix_ms)),
          to_unix_ms: nullable_restore_ms(Map.get(summary, :to_unix_ms)),
          bytes: if(state == :deleted, do: 0, else: int_value(Map.get(summary, :bytes), 0)),
          ranges: restore_ranges(Map.get(summary, :ranges))
        }
      ]
    else
      _invalid -> []
    end
  end

  defp restore_cidx_actual_entry(_entry), do: []

  defp normalize_restore_summary(%{} = hour_index), do: map_value(hour_index, :summary)
  defp normalize_restore_summary(_hour_index), do: %{}

  defp restore_hidx_generation(entry, hour_index, generation) do
    entry
    |> Map.get(:hidx_generation)
    |> case do
      value when is_integer(value) and value >= 0 ->
        value

      _missing ->
        case hour_index_generation(hour_index) do
          value when is_integer(value) and value >= 0 -> value
          _other -> max(generation, 0)
        end
    end
  end

  defp hour_index_generation(%{} = hour_index), do: map_value(hour_index, :generation)
  defp hour_index_generation(_hour_index), do: nil

  defp restore_hidx_materialized_generation(entry, hidx_generation) do
    case Map.get(entry, :hidx_materialized_generation) do
      value when is_integer(value) and value >= 0 -> value
      _missing -> hidx_generation
    end
  end

  defp restore_hidx_status(entry, hidx_generation, hidx_materialized_generation) do
    case Map.get(entry, :hidx_status) do
      "hidx_pending" -> "hidx_pending"
      "hidx_materialized" -> "hidx_materialized"
      _missing when hidx_materialized_generation < hidx_generation -> "hidx_pending"
      _other -> "hidx_materialized"
    end
  end

  defp nullable_restore_ms(value) when is_integer(value) and value > 0, do: value
  defp nullable_restore_ms(_value), do: @nil_int

  defp restore_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      %{from: from, duration: duration} when is_integer(from) and is_integer(duration) ->
        [{from, max(duration, 0)}]

      %{"from" => from, "duration" => duration} when is_integer(from) and is_integer(duration) ->
        [{from, max(duration, 0)}]

      _range ->
        []
    end)
  end

  defp restore_ranges(_ranges), do: []

  defp native_hidx_generation(%{} = metadata) do
    metadata
    |> map_value(:native_hour_index)
    |> int_value(:generation)
  end

  defp native_hidx_generation(_metadata), do: 0

  defp native_hidx_header(%{} = metadata) do
    metadata
    |> map_value(:native_hour_index)
    |> map_get(:native_hidx_header)
  end

  defp native_hidx_header(_metadata), do: nil

  defp native_hidx_summary(%{} = metadata) do
    metadata
    |> map_value(:native_hour_index)
    |> map_value(:summary)
  end

  defp native_hidx_summary(_metadata), do: %{}

  defp native_hidx_summary_count(metadata),
    do: metadata |> native_hidx_summary() |> int_value(:count)

  defp native_hidx_summary_from_unix_ms(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:from_unix_ms)
    |> nullable_restore_ms()
  end

  defp native_hidx_summary_to_unix_ms(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:to_unix_ms)
    |> nullable_restore_ms()
  end

  defp native_hidx_summary_bytes(metadata),
    do: metadata |> native_hidx_summary() |> int_value(:bytes)

  defp native_hidx_summary_ranges(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:ranges, [])
    |> restore_ranges()
  end

  defp normalize_hour_index(%{} = index) do
    %{
      version: int_value(index, "version"),
      camera: string_value(index, "camera"),
      hour_key: string_value(index, "hour_key"),
      hour_path: string_value(index, "hour_path"),
      layout: layout_atom(string_value(index, "layout")),
      generation: int_value(index, "generation"),
      summary: normalize_summary(map_value(index, "summary"))
    }
    |> maybe_put_segments(list_value(index, "segments"))
  end

  defp normalize_hour_index(_index), do: nil

  defp normalize_summary(%{} = summary) do
    %{
      count: int_value(summary, "count"),
      from_unix_ms: nullable_ms(summary, "from_unix_ms"),
      to_unix_ms: nullable_ms(summary, "to_unix_ms"),
      ranges: Enum.map(list_value(summary, "ranges"), &normalize_range/1),
      bytes: int_value(summary, "bytes"),
      durable_indexed?: bool_value(summary, "durable_indexed")
    }
  end

  defp normalize_summary(_summary),
    do: %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}

  defp normalize_range(%{} = range) do
    %{from: int_value(range, "from"), duration: int_value(range, "duration")}
  end

  defp normalize_range(_range), do: %{from: 0, duration: 0}

  defp normalize_segment(%{} = segment) do
    %{
      filename: string_value(segment, "filename"),
      unix: int_value(segment, "unix"),
      unix_ms: int_value(segment, "unix_ms"),
      duration: number_value(segment, "duration"),
      duration_exact: bool_value(segment, "duration_exact"),
      size: int_value(segment, "size"),
      layout: layout_atom(string_value(segment, "layout")),
      status: string_value(segment, "status"),
      durable_indexed?: bool_value(segment, "durable_indexed")
    }
    |> maybe_put(:init_byterange, normalize_byterange(map_get(segment, "init_byterange")))
    |> maybe_put(:segment_byterange, normalize_byterange(map_get(segment, "segment_byterange")))
    |> maybe_put(:init_signature, non_empty_string(map_get(segment, "init_signature")))
    |> maybe_put(:base_decode_time, non_negative_int(map_get(segment, "base_decode_time")))
    |> maybe_put(:fragment_count, positive_int(map_get(segment, "fragment_count")))
    |> maybe_put(:payload_ref, non_empty_string(map_get(segment, "payload_ref")))
    |> maybe_put(:payload_bytes, positive_int(map_get(segment, "payload_bytes")))
  end

  defp normalize_segment(_segment), do: nil

  defp normalize_byterange(%{} = range) do
    offset = non_negative_int(map_get(range, "offset"))
    length = non_negative_int(map_get(range, "length"))

    if is_integer(offset) and is_integer(length) do
      %{offset: offset, length: length}
    end
  end

  defp normalize_byterange(_range), do: nil

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp maybe_put_hour_index(entry, nil), do: entry
  defp maybe_put_hour_index(entry, hour_index), do: Map.put(entry, :hour_index, hour_index)

  defp maybe_put_segments(index, []), do: index

  defp maybe_put_segments(index, segments) when is_list(segments) do
    segments =
      segments
      |> Enum.map(&normalize_segment/1)
      |> Enum.reject(&is_nil/1)

    if segments == [], do: index, else: Map.put(index, :segments, segments)
  end

  defp normalize_age_stats(%{} = stats) do
    %{
      count: int_value(stats, "count"),
      oldest_age_ms: int_value(stats, "oldest_age_ms"),
      newest_age_ms: int_value(stats, "newest_age_ms"),
      age_ms_total: int_value(stats, "age_ms_total"),
      avg_age_ms: int_value(stats, "avg_age_ms")
    }
  end

  defp normalize_age_stats(_stats),
    do: %{count: 0, oldest_age_ms: 0, newest_age_ms: 0, age_ms_total: 0, avg_age_ms: 0}

  defp volume_id(%{id: id}) when is_binary(id), do: id
  defp volume_id(volume_id) when is_binary(volume_id), do: volume_id
  defp volume_id(_volume), do: ""

  defp volume_root(%{root: root}, _opts) when is_binary(root), do: root
  defp volume_root(_volume, opts), do: to_string(Keyword.get(opts, :volume_root, ""))

  defp hidx_path(volume, hour_path, opts) do
    case Keyword.get(opts, :hidx_path) do
      path when is_binary(path) -> path
      _missing -> hidx_path_for_volume(volume, hour_path)
    end
  end

  defp hidx_path_for_volume(%{} = volume, hour_path) when is_binary(hour_path) do
    HourIndex.hidx_path(hour_path, hour_index_writer_id: HourIndex.writer_id_for_volume(volume))
  end

  defp hidx_path_for_volume(_volume, _hour_path), do: ""

  defp hidx_filename(%{} = volume) do
    volume
    |> hidx_path_for_volume("__hour__")
    |> Path.basename()
  end

  defp hidx_filename(_volume), do: ""

  defp camera_path(%Volume{} = volume, camera, opts) do
    case Keyword.get(opts, :camera_path) do
      path when is_binary(path) -> path
      _missing -> ArchiveStorage.camera_path(volume, camera)
    end
  end

  defp camera_path(_volume, _camera, opts), do: to_string(Keyword.get(opts, :camera_path, ""))

  defp cidx_path(%Volume{} = volume, camera, opts) do
    case Keyword.get(opts, :cidx_path) do
      path when is_binary(path) ->
        path

      _missing ->
        volume
        |> CameraIndex.path(camera, writer_id: HourIndex.writer_id_for_volume(volume))
        |> CameraIndexCidx.path_for_term_path()
    end
  end

  defp cidx_path(_volume, _camera, opts), do: to_string(Keyword.get(opts, :cidx_path, ""))

  defp retention_plan_request(%Volume{} = volume, camera, cutoff_ms, limit, opts) do
    volume_id = volume_id(volume)

    %{
      volume_id: volume_id,
      volume_root: volume_root(volume, opts),
      camera: camera,
      camera_path: camera_path(volume, camera, opts),
      cidx_path: cidx_path(volume, camera, opts),
      hidx_filename: hidx_filename(volume),
      cutoff_ms: cutoff_ms,
      limit: normalize_limit(limit),
      event_archive_enabled: Keyword.get(opts, :event_archive_enabled, false) == true,
      event_archive_from_ms: normalize_non_negative_ms(Keyword.get(opts, :event_archive_from_ms)),
      event_archive_max_duration_ms:
        normalize_optional_limit_ms(Keyword.get(opts, :event_archive_max_duration_ms)),
      event_archive_max_bytes:
        normalize_optional_limit(Keyword.get(opts, :event_archive_max_bytes)),
      event_archive_padding_ms:
        normalize_non_negative_ms(Keyword.get(opts, :event_archive_padding_ms, 0)),
      event_ranges: Keyword.get(opts, :event_ranges, []),
      active_paths:
        opts
        |> Keyword.get(:active_paths_by_volume, %{})
        |> Map.get(volume_id, [])
    }
  end

  defp retention_plan_request(_volume, _camera, _cutoff_ms, _limit, _opts), do: nil

  defp normalize_limit(limit) when is_integer(limit) and limit > 0, do: limit
  defp normalize_limit(_limit), do: 512

  defp normalize_non_negative_ms(value) when is_integer(value) and value >= 0, do: value
  defp normalize_non_negative_ms(_value), do: 0

  defp normalize_optional_limit_ms(value) when is_integer(value) and value >= 0, do: value
  defp normalize_optional_limit_ms(_value), do: -1

  defp normalize_optional_limit(value) when is_integer(value) and value >= 0, do: value
  defp normalize_optional_limit(_value), do: -1

  defp segment_id(segment_path, metadata) do
    metadata
    |> map_get(:segment_id)
    |> case do
      id when is_binary(id) and id != "" -> id
      _other -> Path.basename(segment_path)
    end
  end

  defp unix_ms(metadata) do
    metadata
    |> map_get(:unix_ms)
    |> int_value(0)
  end

  defp duration_ms(metadata) do
    case map_get(metadata, :duration_ms) do
      value when is_integer(value) ->
        max(value, 0)

      _other ->
        metadata
        |> map_get(:duration)
        |> duration_to_ms()
    end
  end

  defp bytes(metadata) do
    metadata
    |> map_get(:bytes)
    |> case do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        metadata
        |> map_get(:payload_bytes)
        |> int_value(0)
    end
  end

  defp payload_ref(metadata) do
    case map_get(metadata, :payload_ref) do
      value when is_binary(value) -> value
      _other -> ""
    end
  end

  defp payload_bytes(metadata) do
    metadata
    |> map_get(:payload_bytes)
    |> int_value(0)
  end

  defp durable_indexed?(opts) do
    Keyword.get(opts, :durable_indexed, Keyword.get(opts, :materialize?, true)) != false
  end

  defp duration_exact(metadata) do
    case map_get(metadata, :duration_exact) do
      false -> false
      "false" -> false
      _other -> duration_ms(metadata) > 0
    end
  end

  defp layout_string(metadata) do
    case map_get(metadata, :layout) do
      :archive_fmp4 -> "archive_fmp4"
      "archive_fmp4" -> "archive_fmp4"
      :hls_passthrough -> "hls_passthrough"
      "hls_passthrough" -> "hls_passthrough"
      :mixed -> "mixed"
      "mixed" -> "mixed"
      _other -> "archive_fmp4"
    end
  end

  defp byterange_offset(metadata, key), do: byterange_part(metadata, key, :offset)
  defp byterange_length(metadata, key), do: byterange_part(metadata, key, :length)

  defp byterange_part(metadata, key, part) do
    case map_get(metadata, key) do
      %{} = range ->
        range
        |> map_get(part)
        |> int_value(-1)

      _other ->
        -1
    end
  end

  defp base_decode_time(metadata) do
    case map_get(metadata, :base_decode_time) do
      value when is_integer(value) and value >= 0 -> value
      _other -> -1
    end
  end

  defp fragment_count(metadata) do
    case map_get(metadata, :fragment_count) do
      value when is_integer(value) and value > 0 -> value
      _other -> 0
    end
  end

  defp init_signature(metadata) do
    case map_get(metadata, :init_signature) do
      value when is_binary(value) -> value
      _other -> ""
    end
  end

  defp duration_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
  defp duration_to_ms(value) when is_float(value) and value > 0, do: round(value * 1_000)
  defp duration_to_ms(_value), do: 0

  defp non_empty_string(value) when is_binary(value) and value != "", do: value
  defp non_empty_string(_value), do: nil

  defp non_negative_int(value) do
    case int_value(value, -1) do
      value when value >= 0 -> value
      _other -> nil
    end
  end

  defp positive_int(value) do
    case int_value(value, 0) do
      value when value > 0 -> value
      _other -> nil
    end
  end

  defp layout_atom("archive_fmp4"), do: :archive_fmp4
  defp layout_atom("hls_passthrough"), do: :hls_passthrough
  defp layout_atom("mixed"), do: :mixed
  defp layout_atom(value) when is_atom(value), do: value
  defp layout_atom(_value), do: nil

  defp nullable_ms(map, key) do
    case int_value(map, key) do
      0 -> nil
      value -> value
    end
  end

  defp string_value(map, key, default \\ nil)
  defp string_value(map, key, default) when is_map(map), do: map_get(map, key, default)
  defp string_value(_map, _key, default), do: default

  defp int_value(value, _default) when is_integer(value), do: value

  defp int_value(value, default) when is_float(value) do
    if value == value and value < 9_000_000_000_000_000_000 and
         value > -9_000_000_000_000_000_000,
       do: round(value),
       else: default
  end

  defp int_value(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> parsed
      _other -> default
    end
  end

  defp int_value(map, key) when is_map(map), do: int_value(map_get(map, key), 0)
  defp int_value(_value, default), do: default

  defp number_value(map, key) do
    case map_get(map, key) do
      value when is_number(value) -> value
      value -> int_value(value, 0)
    end
  end

  defp bool_value(map, key) when is_map(map) do
    case map_get(map, key) do
      true -> true
      "true" -> true
      _other -> false
    end
  end

  defp map_value(map, key) when is_map(map) do
    case map_get(map, key) do
      value when is_map(value) -> value
      _other -> %{}
    end
  end

  defp list_value(map, key) when is_map(map) do
    case map_get(map, key) do
      value when is_list(value) -> value
      _other -> []
    end
  end

  defp map_get(map, key, default \\ nil)

  defp map_get(map, key, default) when is_map(map) and is_binary(key) do
    atom_key = String.to_atom(key)
    Map.get(map, key, Map.get(map, atom_key, default))
  end

  defp map_get(map, key, default) when is_map(map) do
    Map.get(map, key, Map.get(map, to_string(key), default))
  end

  defp map_get(_map, _key, default), do: default
end
