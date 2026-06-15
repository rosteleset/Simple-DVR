defmodule SesameDvr.Failover.BackupCleanup do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.EventLogStore
  alias SesameDvr.Failover.EventStore
  alias SesameDvr.Failover.Log
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  @day_seconds 86_400
  @default_delete_grace_sec 3_600
  @active_failover_states MapSet.new([
                            "recording_due_to_failover",
                            "master_recovery_observed",
                            "stopping_after_recovery"
                          ])

  def run_once(camera, opts \\ [])

  def run_once(%Camera{failover: %Failover{mode: "backup"}} = camera, opts) do
    config = Keyword.get(opts, :config) || Store.get()
    now_unix = Keyword.get(opts, :now_unix) || System.system_time(:second)
    event_state = Keyword.get(opts, :event_state) || EventStore.stream_state(camera.name)

    result =
      config
      |> candidate_entries(camera, now_unix)
      |> cleanup_entries(config, camera, event_state, now_unix)

    record_cleanup(camera.name, result)
    {:ok, result}
  end

  def run_once(%Camera{} = camera, _opts), do: {:error, {:cleanup_disabled, camera.name}}
  def run_once(_camera, _opts), do: {:error, :invalid_camera}

  defp candidate_entries(%Config{} = config, %Camera{} = camera, now_unix) do
    entries =
      camera.name
      |> SegmentIndex.entries_in_range(0, max(now_unix + @day_seconds, @day_seconds))
      |> Enum.flat_map(&normalize_entry(config, camera, &1))

    entries =
      if entries == [] do
        filesystem_entries(config, camera)
      else
        entries
      end

    Enum.sort_by(entries, & &1.unix_ms)
  rescue
    _error -> filesystem_entries(config, camera)
  catch
    :exit, _reason -> filesystem_entries(config, camera)
  end

  defp normalize_entry(%Config{} = config, %Camera{} = camera, entry) when is_map(entry) do
    relative = Map.get(entry, :relative)

    with true <- is_binary(relative) and relative != "",
         {:ok, layout_entry} <- StorageLayout.segment_entry_from_relative(relative),
         %Volume{} = volume <- entry_volume(config, entry),
         full_path when is_binary(full_path) <-
           entry_full_path(volume, camera.name, entry, relative),
         {:ok, stat} <- RawFileIO.stat_optional(full_path) do
      unix_ms = entry_unix_ms(entry, layout_entry.unix_ms)

      [
        %{
          relative: relative,
          filename: Path.basename(relative),
          hour_key: layout_entry.hour_key,
          unix: div(unix_ms, 1_000),
          unix_ms: unix_ms,
          duration: entry_duration(entry),
          volume: volume,
          full_path: full_path,
          size_bytes: max(stat.size || 0, 0)
        }
      ]
    else
      _other -> []
    end
  end

  defp normalize_entry(_config, _camera, _entry), do: []

  defp filesystem_entries(%Config{} = config, %Camera{} = camera) do
    config
    |> ArchiveStorage.volumes()
    |> Enum.flat_map(&filesystem_volume_entries(&1, camera.name))
    |> Enum.sort_by(& &1.unix_ms)
  end

  defp filesystem_volume_entries(%Volume{} = volume, camera_name) do
    root = ArchiveStorage.camera_path(volume, camera_name)

    root
    |> StorageLayout.list_hour_dirs()
    |> Enum.flat_map(fn %{path: hour_path} ->
      hour_path
      |> safe_ls()
      |> Enum.map(&Path.join(hour_path, &1))
    end)
    |> Enum.flat_map(&filesystem_file_entry(volume, camera_name, root, &1))
  end

  defp filesystem_file_entry(%Volume{} = volume, camera_name, root, path) do
    relative = Path.relative_to(path, root)

    with true <- StorageLayout.segment_file?(relative),
         {:ok, layout_entry} <- StorageLayout.segment_entry_from_relative(relative),
         {:ok, stat} <- RawFileIO.stat_optional(path) do
      [
        %{
          relative: relative,
          filename: Path.basename(relative),
          hour_key: layout_entry.hour_key,
          unix: div(layout_entry.unix_ms, 1_000),
          unix_ms: layout_entry.unix_ms,
          duration: 1,
          volume: volume,
          full_path: ArchiveStorage.segment_path(volume, camera_name, relative) || path,
          size_bytes: max(stat.size || 0, 0)
        }
      ]
    else
      _other -> []
    end
  end

  defp entry_volume(%Config{} = config, %{volume_id: volume_id}) when is_binary(volume_id) do
    ArchiveStorage.volume(config, volume_id) || ArchiveStorage.default_write_volume(config)
  end

  defp entry_volume(%Config{} = config, _entry), do: ArchiveStorage.default_write_volume(config)

  defp entry_full_path(%Volume{} = volume, camera_name, %{full_path: full_path}, relative)
       when is_binary(full_path) do
    if safe_under_root?(full_path, ArchiveStorage.camera_path(volume, camera_name)) do
      full_path
    else
      ArchiveStorage.segment_path(volume, camera_name, relative)
    end
  end

  defp entry_full_path(%Volume{} = volume, camera_name, _entry, relative) do
    ArchiveStorage.segment_path(volume, camera_name, relative)
  end

  defp entry_unix_ms(%{unix_ms: unix_ms}, _fallback) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}, _fallback) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry, fallback), do: fallback

  defp entry_duration(%{duration: duration}) when is_number(duration) and duration > 0,
    do: duration

  defp entry_duration(_entry), do: 1

  defp cleanup_entries(entries, %Config{} = config, %Camera{} = camera, event_state, now_unix) do
    acked_candidates = acked_delete_candidates(entries, event_state, now_unix, camera.failover)
    age_candidates = age_delete_candidates(entries, camera, now_unix)
    hot_buffer_age_candidates = hot_buffer_age_candidates(entries, camera, event_state, now_unix)

    hot_buffer_quota_candidates =
      hot_buffer_quota_candidates(entries, camera, event_state, now_unix)

    quota_candidates =
      quota_delete_candidates(
        entries,
        camera,
        acked_candidates,
        age_candidates ++ hot_buffer_age_candidates,
        now_unix
      )

    selected =
      []
      |> Kernel.++(tag_reason(acked_candidates, :acknowledged))
      |> Kernel.++(tag_reason(age_candidates, :retention_age))
      |> Kernel.++(tag_reason(hot_buffer_age_candidates, :hot_buffer_age))
      |> Kernel.++(tag_reason(hot_buffer_quota_candidates, :hot_buffer_quota))
      |> Kernel.++(tag_reason(quota_candidates, :quota))
      |> dedupe_candidates()
      |> reject_hot_buffer_tail(camera, now_unix)

    delete_entries(config, camera, selected)
    |> Map.merge(%{
      streamName: camera.name,
      scannedSegments: length(entries),
      scannedBytes: total_size(entries),
      selectedSegments: length(selected),
      selectedBytes: total_size(selected),
      deleteReasons: reason_counts(selected),
      backupRetentionMaxBytes: camera.failover.backup_retention_max_bytes,
      hotBufferMaxBytes: camera.failover.hot_buffer_max_bytes,
      retentionDays: camera.retention_days,
      backupArchiveUsage: backup_archive_usage(entries, event_state, now_unix, camera.failover)
    })
  end

  defp acked_delete_candidates(entries, event_state, now_unix, %Failover{} = failover) do
    event_state
    |> ack_delete_windows(failover)
    |> Enum.flat_map(fn %{from: from_unix, to: to_unix, delete_after: delete_after} ->
      if now_unix >= delete_after do
        Enum.filter(entries, &entry_inside?(&1, from_unix, to_unix))
      else
        []
      end
    end)
  end

  defp age_delete_candidates(entries, %Camera{} = camera, now_unix) do
    case RetentionDuration.to_days(camera.retention_days) do
      days when is_number(days) and days >= 0 ->
        cutoff_unix = now_unix - trunc(days * @day_seconds)
        Enum.filter(entries, &(entry_end_unix(&1) < cutoff_unix))

      _other ->
        []
    end
  end

  defp hot_buffer_age_candidates(
         entries,
         %Camera{failover: %Failover{hot_buffer_enabled: true} = failover},
         event_state,
         now_unix
       ) do
    cutoff_unix = now_unix - max(failover.hot_buffer_duration_sec, 0)
    failover_ranges = failover_repair_ranges(event_state, failover, now_unix)

    entries
    |> reject_failover_repair_ranges(failover_ranges)
    |> Enum.filter(&(entry_end_unix(&1) < cutoff_unix))
  end

  defp hot_buffer_age_candidates(_entries, _camera, _event_state, _now_unix), do: []

  defp hot_buffer_quota_candidates(
         entries,
         %Camera{
           failover:
             %Failover{hot_buffer_enabled: true, hot_buffer_max_bytes: max_bytes} = failover
         },
         event_state,
         now_unix
       )
       when is_integer(max_bytes) and max_bytes >= 0 do
    failover_ranges = failover_repair_ranges(event_state, failover, now_unix)

    hot_buffer_entries =
      entries
      |> reject_failover_repair_ranges(failover_ranges)
      |> Enum.sort_by(& &1.unix_ms)

    overflow = total_size(hot_buffer_entries) - max_bytes

    if overflow > 0 do
      take_until_bytes(hot_buffer_entries, overflow)
    else
      []
    end
  end

  defp hot_buffer_quota_candidates(_entries, _camera, _event_state, _now_unix), do: []

  defp quota_delete_candidates(
         entries,
         %Camera{failover: %Failover{} = failover},
         acked,
         aged,
         now_unix
       ) do
    case failover.backup_retention_max_bytes do
      max_bytes when is_integer(max_bytes) and max_bytes >= 0 ->
        protected = hot_buffer_protected(entries, failover, now_unix)

        quota_pool =
          Enum.reject(entries, fn entry -> MapSet.member?(protected, entry.full_path) end)

        overflow = total_size(entries) - max_bytes

        if overflow > 0 do
          preferred =
            quota_pool
            |> Enum.sort_by(&quota_priority(&1, acked, aged))

          take_until_bytes(preferred, overflow)
        else
          []
        end

      _other ->
        []
    end
  end

  defp ack_delete_windows(event_state, %Failover{} = failover) when is_map(event_state) do
    default_grace = max(failover.failover_stop_delay_sec, @default_delete_grace_sec)

    event_state
    |> Map.get("events", [])
    |> Enum.filter(&(Map.get(&1, "kind") == "repair_ack"))
    |> Enum.flat_map(fn event ->
      delete_after =
        event
        |> Map.get("timestamp")
        |> parse_iso_unix()
        |> then(&((&1 || 0) + ack_grace_sec(event, default_grace)))

      event
      |> Map.get("ranges", [])
      |> Enum.flat_map(&numeric_range/1)
      |> Enum.map(&Map.put(&1, :delete_after, delete_after))
    end)
  end

  defp ack_delete_windows(_event_state, _failover), do: []

  defp ack_grace_sec(event, default) do
    payload = Map.get(event, "payload", %{})

    case Map.get(payload, "deleteGraceSec") || Map.get(payload, "deleteGraceSeconds") do
      value when is_integer(value) and value >= 0 -> value
      value when is_float(value) and value >= 0 -> trunc(value)
      value when is_binary(value) -> parse_non_negative_int(value) || default
      _other -> default
    end
  end

  defp numeric_range(%{"from" => from_unix, "to" => to_unix}) do
    with from_unix when is_integer(from_unix) <- numeric_to_int(from_unix),
         to_unix when is_integer(to_unix) <- numeric_to_int(to_unix),
         true <- to_unix > from_unix do
      [%{from: from_unix, to: to_unix}]
    else
      _other -> []
    end
  end

  defp numeric_range(_range), do: []

  defp numeric_to_int(value) when is_integer(value), do: value
  defp numeric_to_int(value) when is_float(value), do: trunc(value)
  defp numeric_to_int(value) when is_binary(value), do: parse_non_negative_int(value)
  defp numeric_to_int(_value), do: nil

  defp parse_non_negative_int(value) do
    case Integer.parse(value) do
      {int, ""} when int >= 0 -> int
      _other -> nil
    end
  end

  defp parse_iso_unix(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _offset} -> DateTime.to_unix(dt)
      _other -> nil
    end
  end

  defp parse_iso_unix(_value), do: nil

  defp entry_inside?(entry, from_unix, to_unix) do
    entry.unix >= from_unix and entry_end_unix(entry) <= to_unix
  end

  defp entry_end_unix(entry), do: entry.unix + max(trunc(entry.duration), 1)

  defp quota_priority(entry, acked, aged) do
    cond do
      member_entry?(acked, entry) -> {0, entry.unix_ms}
      member_entry?(aged, entry) -> {1, entry.unix_ms}
      true -> {2, entry.unix_ms}
    end
  end

  defp member_entry?(entries, entry), do: Enum.any?(entries, &(&1.full_path == entry.full_path))

  defp hot_buffer_protected(entries, %Failover{hot_buffer_enabled: true} = failover, now_unix) do
    cutoff_unix = now_unix - max(failover.hot_buffer_duration_sec, 0)

    entries
    |> Enum.filter(&(entry_end_unix(&1) >= cutoff_unix))
    |> MapSet.new(& &1.full_path)
  end

  defp hot_buffer_protected(_entries, _failover, _now_unix), do: MapSet.new()

  defp reject_hot_buffer_tail(entries, %Camera{failover: %Failover{} = failover}, now_unix) do
    protected = hot_buffer_protected(entries, failover, now_unix)

    Enum.reject(entries, fn entry ->
      MapSet.member?(protected, entry.full_path) and
        not reason?(entry, :acknowledged) and
        not reason?(entry, :hot_buffer_quota)
    end)
  end

  defp reason?(entry, reason) do
    entry
    |> Map.get(:delete_reason)
    |> List.wrap()
    |> Enum.member?(reason)
  end

  defp reject_failover_repair_ranges(entries, ranges) do
    Enum.reject(entries, fn entry ->
      Enum.any?(ranges, &entry_overlaps_range?(entry, &1))
    end)
  end

  defp take_until_bytes(_entries, target_bytes) when target_bytes <= 0, do: []

  defp take_until_bytes(entries, target_bytes) do
    entries
    |> Enum.reduce_while({[], 0}, fn entry, {selected, bytes} ->
      next_bytes = bytes + entry.size_bytes
      selected = [entry | selected]

      if next_bytes >= target_bytes do
        {:halt, {selected, next_bytes}}
      else
        {:cont, {selected, next_bytes}}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp tag_reason(entries, reason), do: Enum.map(entries, &Map.put(&1, :delete_reason, reason))

  defp dedupe_candidates(entries) do
    entries
    |> Enum.reduce(%{}, fn entry, acc ->
      Map.update(acc, entry.full_path, entry, &merge_reason(&1, entry.delete_reason))
    end)
    |> Map.values()
    |> Enum.sort_by(& &1.unix_ms)
  end

  defp merge_reason(entry, reason) do
    reasons =
      entry
      |> Map.get(:delete_reason)
      |> List.wrap()
      |> Kernel.++(List.wrap(reason))
      |> Enum.uniq()

    Map.put(entry, :delete_reason, reasons)
  end

  defp delete_entries(%Config{} = _config, %Camera{} = camera, entries) do
    result =
      Enum.reduce(entries, new_result(), fn entry, result ->
        delete_entry(camera.name, entry, result)
      end)

    apply_index_changes(camera.name, result)
    notify_deleted(camera.name, result)

    %{
      deletedSegments: MapSet.size(result.deleted_segment_paths),
      deletedBytes: result.deleted_bytes,
      deletedHourKeys: result.deleted_hour_keys |> MapSet.to_list() |> Enum.sort(),
      errors: Enum.reverse(result.errors)
    }
  end

  defp new_result do
    %{
      deleted_segment_paths: MapSet.new(),
      deleted_hour_keys: MapSet.new(),
      deleted_bytes: 0,
      hour_updates: [],
      errors: []
    }
  end

  defp delete_entry(camera_name, entry, result) do
    case File.rm(entry.full_path) do
      :ok ->
        delete_adjacent_previews(entry.full_path)

        result
        |> Map.update!(:deleted_segment_paths, &MapSet.put(&1, entry.full_path))
        |> Map.update!(:deleted_bytes, &(&1 + entry.size_bytes))
        |> update_hour_index(camera_name, entry)

      {:error, :enoent} ->
        result
        |> Map.update!(:deleted_segment_paths, &MapSet.put(&1, entry.full_path))
        |> update_hour_index(camera_name, entry)

      {:error, reason} ->
        Map.update!(result, :errors, &[{entry.relative, reason} | &1])
    end
  end

  defp update_hour_index(result, camera_name, entry) do
    hour_path = ArchiveStorage.hour_path(entry.volume, camera_name, entry.hour_key)
    hour_index_writer_id = HourIndex.writer_id_for_volume(entry.volume)

    case HourIndex.delete_segments(camera_name, entry.hour_key, hour_path, [entry.filename],
           compression_level: 0,
           hour_index_writer_id: hour_index_writer_id
         ) do
      {:ok, index} ->
        update = %{
          camera: camera_name,
          hour_key: entry.hour_key,
          hour_path: hour_path,
          hour_index: Map.take(index, [:generation, :folder_fingerprint, :summary])
        }

        result
        |> Map.update!(:hour_updates, &[{entry.volume, update} | &1])

      {:error, reason} ->
        Map.update!(result, :errors, &[{entry.relative, {:index_update_failed, reason}} | &1])
    end
  end

  defp apply_index_changes(camera_name, result) do
    result.hour_updates
    |> Enum.group_by(fn {volume, _update} -> volume.id end, fn {volume, update} ->
      {volume, update}
    end)
    |> Enum.each(fn {_volume_id, updates_with_volume} ->
      [{volume, _update} | _rest] = updates_with_volume
      updates = Enum.map(updates_with_volume, fn {_volume, update} -> update end)

      case IndexMutationQueue.enqueue([
             %{
               volume: volume,
               deletes_by_camera: %{},
               upserts: updates
             }
           ]) do
        :ok ->
          :ok

        {:error, reason} ->
          EventLogStore.append(
            :warning,
            "Failover backup cleanup index update failed: #{camera_name}",
            %{
              source: "failover",
              event: "backup_cleanup_index_update_failed",
              camera: camera_name,
              volumeId: volume.id,
              reason: inspect(reason)
            }
          )
      end
    end)
  end

  defp notify_deleted(camera_name, result) do
    deleted_segment_paths =
      result.deleted_segment_paths
      |> MapSet.to_list()
      |> Enum.sort()

    if deleted_segment_paths != [] do
      SegmentIndex.retention_deleted(camera_name, %{
        hour_keys: result.deleted_hour_keys |> MapSet.to_list() |> Enum.sort(),
        segment_paths: deleted_segment_paths
      })
    end
  end

  defp delete_adjacent_previews(path) do
    basename = Path.basename(path, Path.extname(path))
    preview_dir = Path.join(Path.dirname(path), ".previews")

    Enum.each(["mp4", "jpg"], fn extension ->
      _ = File.rm(Path.join(preview_dir, "#{basename}_preview.#{extension}"))
    end)
  end

  defp record_cleanup(camera_name, result) do
    status = cleanup_status(result)
    meta = cleanup_event_meta(result)

    EventStore.record_cleanup(camera_name, status, meta)

    record_cleanup_deletes(camera_name, result)
  end

  defp record_cleanup_deletes(camera_name, %{deletedSegments: deleted} = result)
       when deleted > 0 do
    severity =
      if Map.get(result, :deleteReasons, %{}) |> Map.has_key?(:quota) do
        :warning
      else
        :debug
      end

    Log.append(
      camera_name,
      severity,
      "Failover backup cleanup deleted archive data: #{camera_name}",
      %{
        source: "failover",
        event: "backup_cleanup_deleted",
        camera: camera_name,
        deletedSegments: deleted,
        deletedBytes: result.deletedBytes,
        deleteReasons: Map.get(result, :deleteReasons, %{})
      }
    )
  end

  defp record_cleanup_deletes(_camera_name, _result), do: :ok

  defp cleanup_status(%{errors: errors}) when is_list(errors) and errors != [],
    do: "partial_error"

  defp cleanup_status(_result), do: "ok"

  defp cleanup_event_meta(result) do
    result
    |> Map.take([
      :scannedSegments,
      :scannedBytes,
      :selectedSegments,
      :selectedBytes,
      :deletedSegments,
      :deletedBytes,
      :deleteReasons,
      :backupRetentionMaxBytes,
      :retentionDays,
      :backupArchiveUsage,
      :hotBufferMaxBytes
    ])
    |> Map.put(:errorCount, result |> Map.get(:errors, []) |> length())
  end

  defp backup_archive_usage(entries, event_state, now_unix, %Failover{} = failover) do
    failover_intervals = failover_repair_ranges(event_state, failover, now_unix)
    acknowledged_ranges = acknowledged_ranges(event_state)
    failover_entries = entries_overlapping_ranges(entries, failover_intervals)
    acknowledged_entries = entries_inside_ranges(entries, acknowledged_ranges)
    unacknowledged_entries = entries -- acknowledged_entries
    unclassified_entries = entries -- failover_entries

    estimated_entries =
      case failover_intervals do
        [] -> entries
        _intervals -> failover_entries
      end

    %{
      totalSegments: length(entries),
      totalBytes: total_size(entries),
      coveredFrom: min_entry_unix(entries),
      coveredTo: max_entry_end_unix(entries),
      coveredDurationSec: covered_duration_sec(entries),
      estimatedCoveredDowntimeSec: covered_duration_sec(estimated_entries),
      failoverSegments: length(failover_entries),
      failoverBytes: total_size(failover_entries),
      acknowledgedSegments: length(acknowledged_entries),
      acknowledgedBytes: total_size(acknowledged_entries),
      unacknowledgedSegments: length(unacknowledged_entries),
      unacknowledgedBytes: total_size(unacknowledged_entries),
      unclassifiedSegments: length(unclassified_entries),
      unclassifiedBytes: total_size(unclassified_entries),
      intervals: interval_usage(failover_intervals, entries)
    }
  end

  defp failover_repair_ranges(
         event_state,
         %Failover{hot_buffer_enabled: true} = failover,
         now_unix
       ) do
    event_state
    |> failover_intervals(now_unix)
    |> expand_ranges_start(max(failover.hot_buffer_duration_sec, 0))
  end

  defp failover_repair_ranges(event_state, _failover, now_unix),
    do: failover_intervals(event_state, now_unix)

  defp failover_intervals(event_state, now_unix) when is_map(event_state) do
    event_state
    |> Map.get("events", [])
    |> Enum.flat_map(&transition_point/1)
    |> Enum.sort_by(& &1.at)
    |> Enum.reduce({[], nil}, fn %{at: at, state: state}, {intervals, active_from} ->
      active? = MapSet.member?(@active_failover_states, state)

      cond do
        active? and is_nil(active_from) ->
          {intervals, at}

        active? ->
          {intervals, active_from}

        is_integer(active_from) ->
          {[%{from: active_from, to: max(at, active_from)} | intervals], nil}

        true ->
          {intervals, nil}
      end
    end)
    |> then(fn {intervals, active_from} ->
      if is_integer(active_from) do
        [%{from: active_from, to: max(now_unix, active_from)} | intervals]
      else
        intervals
      end
    end)
    |> Enum.filter(&(&1.to > &1.from))
    |> Enum.reverse()
    |> merge_numeric_ranges()
  end

  defp failover_intervals(_event_state, _now_unix), do: []

  defp expand_ranges_start(ranges, seconds) when is_integer(seconds) and seconds > 0 do
    Enum.map(ranges, fn range -> %{range | from: max(0, range.from - seconds)} end)
  end

  defp expand_ranges_start(ranges, _seconds), do: ranges

  defp transition_point(%{"kind" => "state_transition"} = event) do
    with timestamp when is_binary(timestamp) <- Map.get(event, "timestamp"),
         at when is_integer(at) <- parse_iso_unix(timestamp),
         state when is_binary(state) <- Map.get(event, "state") do
      [%{at: at, state: state}]
    else
      _other -> []
    end
  end

  defp transition_point(_event), do: []

  defp acknowledged_ranges(event_state) when is_map(event_state) do
    event_state
    |> Map.get("acknowledgedRanges", [])
    |> Enum.flat_map(&numeric_range/1)
    |> merge_numeric_ranges()
  end

  defp acknowledged_ranges(_event_state), do: []

  defp merge_numeric_ranges(ranges) do
    ranges
    |> Enum.sort_by(&{&1.from, &1.to})
    |> Enum.reduce([], fn range, acc ->
      case acc do
        [%{to: previous_to} = previous | rest] when range.from <= previous_to ->
          [Map.put(previous, :to, max(previous_to, range.to)) | rest]

        _other ->
          [range | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp interval_usage(intervals, entries) do
    Enum.map(intervals, fn interval ->
      interval_entries = entries_overlapping_range(entries, interval)

      %{
        from: interval.from,
        to: interval.to,
        durationSec: interval.to - interval.from,
        segments: length(interval_entries),
        bytes: total_size(interval_entries),
        coveredDurationSec: covered_duration_sec(interval_entries)
      }
    end)
  end

  defp entries_overlapping_ranges(entries, ranges) do
    Enum.filter(entries, fn entry ->
      Enum.any?(ranges, &entry_overlaps_range?(entry, &1))
    end)
  end

  defp entries_overlapping_range(entries, range),
    do: Enum.filter(entries, &entry_overlaps_range?(&1, range))

  defp entries_inside_ranges(entries, ranges) do
    Enum.filter(entries, fn entry ->
      Enum.any?(ranges, fn range -> entry_inside?(entry, range.from, range.to) end)
    end)
  end

  defp entry_overlaps_range?(entry, range),
    do: entry.unix < range.to and entry_end_unix(entry) > range.from

  defp covered_duration_sec(entries) do
    entries
    |> Enum.map(&%{from: &1.unix, to: entry_end_unix(&1)})
    |> Enum.filter(&(&1.to > &1.from))
    |> merge_numeric_ranges()
    |> Enum.reduce(0, &(&1.to - &1.from + &2))
  end

  defp min_entry_unix([]), do: nil
  defp min_entry_unix(entries), do: entries |> Enum.map(& &1.unix) |> Enum.min()

  defp max_entry_end_unix([]), do: nil
  defp max_entry_end_unix(entries), do: entries |> Enum.map(&entry_end_unix/1) |> Enum.max()

  defp total_size(entries), do: Enum.reduce(entries, 0, &(&1.size_bytes + &2))

  defp reason_counts(entries) do
    entries
    |> Enum.flat_map(&(Map.get(&1, :delete_reason) |> List.wrap()))
    |> Enum.frequencies()
  end

  defp safe_under_root?(path, root) do
    path = Path.expand(path)
    root = Path.expand(root)
    path == root or String.starts_with?(path, root <> "/")
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end
end
