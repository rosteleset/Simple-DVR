defmodule SesameDvr.Storage.ActualIndexState do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.HourIndex

  @nil_int -1
  @default_hidx_actual_head_ttl_ms 2 * 60 * 60 * 1_000
  @default_hidx_actual_tail_ttl_ms 0
  @default_hidx_disk_mirror_ttl_ms 2 * 60 * 60 * 1_000
  @default_cidx_actual_ttl_ms 2 * 60 * 60 * 1_000
  @default_cidx_disk_mirror_ttl_ms 2 * 60 * 60 * 1_000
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
    cameras = catalog_camera_names(opts)
    progress_pid = Keyword.get(opts, :actual_index_repair_progress_pid, self())

    progress_ref =
      Keyword.get_lazy(opts, :actual_index_repair_progress_ref, fn ->
        "repair-#{System.unique_integer([:positive])}"
      end)

    ttl_config = %{
      hidx_actual_ttl_ms: Keyword.get(opts, :hidx_actual_ttl_ms, 0),
      hidx_disk_mirror_ttl_ms: Keyword.get(opts, :hidx_disk_mirror_ttl_ms, 0),
      cidx_actual_ttl_ms: Keyword.get(opts, :cidx_actual_ttl_ms, 0),
      cidx_disk_mirror_ttl_ms: Keyword.get(opts, :cidx_disk_mirror_ttl_ms, 0)
    }

    case FFmpegIngest.actual_index_repair_volume(
           mode,
           volume_id(volume),
           volume.root,
           HourIndex.writer_id_for_volume(volume),
           cameras,
           progress_pid,
           progress_ref,
           repair_segment_duration_ms(opts),
           ttl_config
         ) do
      %{} = report ->
        report = normalize_repair_report(report)

        Enum.each(
          Map.get(report, :camera_names, []),
          &persist_cidx_actual_journal(volume.id, &1, opts)
        )

        {:ok, report}

      :unavailable ->
        :unavailable

      {:error, _reason} = error ->
        error

      other ->
        {:error, {:unexpected_result, other}}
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
        to_string(Keyword.get(opts, :loaded_from, :ingest)),
        native_hidx_generation(metadata),
        hidx_actual_ttl_ms(opts),
        Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms())
      )

    persist_cidx_actual_journal(volume_id(volume), camera, opts)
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
        Keyword.get(opts, :cidx_actual_ttl_ms, cidx_actual_ttl_ms())
      )
      |> normalize_hidx_snapshot()

    persist_cidx_actual_journal(volume_id, camera, opts)
    result
  end

  def hidx_hour_snapshot(_volume, _camera, _hour_key, _hour_path, _opts), do: :not_found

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

    persist_cidx_actual_journal(volume_id, camera, [])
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

    persist_cidx_actual_journal(volume_id, camera, [])
    result
  end

  def mark_hour_delete_queued(_volume_id, _camera, _hour_key, _delete_task_id), do: 0

  def mark_delete_active(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_active(delete_task_id)

  def mark_delete_done(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_done(delete_task_id)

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

    persist_cidx_actual_journal(volume_id, camera, [])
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

  def cidx_ack_delta(volume_id, camera, generation, _opts \\ []) do
    case FFmpegIngest.actual_index_cidx_ack_delta(
           volume_id,
           camera,
           generation,
           cidx_disk_mirror_ttl_ms()
         ) do
      true -> :ok
      false -> {:error, :not_found}
      {:error, _reason} = error -> error
      other -> {:error, {:unexpected_result, other}}
    end
  end

  def hidx_ack_materialized(volume_id, camera, hour_key, generation) do
    result =
      FFmpegIngest.actual_index_hidx_ack_materialized(
        volume_id,
        camera,
        hour_key,
        generation,
        hidx_disk_mirror_ttl_ms(),
        cidx_actual_ttl_ms()
      )

    persist_cidx_actual_journal(volume_id, camera, [])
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

  def note_legacy_direct_read, do: FFmpegIngest.actual_index_note_legacy_direct_usage(:read)
  def note_legacy_direct_write, do: FFmpegIngest.actual_index_note_legacy_direct_usage(:write)

  def note_legacy_camera_read,
    do: FFmpegIngest.actual_index_note_legacy_direct_usage(:camera_read)

  def note_legacy_camera_write,
    do: FFmpegIngest.actual_index_note_legacy_direct_usage(:camera_write)

  defp normalize_repair_report(%{} = report) do
    %{
      status: string_value(report, "status", "ok"),
      source: string_value(report, "source", "native_actual_index_repair"),
      catalog_rebuild_mode: string_value(report, "catalogRebuildMode"),
      volume_id: string_value(report, "volumeId"),
      root: string_value(report, "root"),
      cameras: int_value(report, "cameras"),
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
      camera_names: list_value(report, "cameraNames") |> Enum.filter(&is_binary/1)
    }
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
      entries:
        delta
        |> list_value("entries")
        |> Enum.map(&normalize_cidx_entry/1)
        |> Enum.reject(&is_nil/1)
    }
  end

  defp normalize_cidx_delta(_delta),
    do: %{volume_id: nil, camera: nil, generation: 0, applied_generation: 0, entries: []}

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

  defp persist_cidx_actual_journal(volume_id, camera, opts)
       when is_binary(volume_id) and volume_id != "" and is_binary(camera) and camera != "" do
    [{volume_id, camera}]
    |> cidx_deltas(opts)
    |> Enum.flat_map(&Map.get(&1, :entries, []))
    |> Enum.each(&CameraIndexDirtyJournal.put_entry(&1, opts))

    :ok
  end

  defp persist_cidx_actual_journal(_volume_id, _camera, _opts), do: :ok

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
      bytes: int_value(summary, "bytes")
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
      layout: layout_atom(string_value(segment, "layout"))
    }
  end

  defp normalize_segment(_segment), do: nil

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

  defp duration_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
  defp duration_to_ms(value) when is_float(value) and value > 0, do: round(value * 1_000)
  defp duration_to_ms(_value), do: 0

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
