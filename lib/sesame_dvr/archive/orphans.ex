defmodule SesameDvr.Archive.Orphans do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.Scheduler, as: RetentionScheduler
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO

  require Logger

  @table __MODULE__.State
  @stats_ttl_ms 5 * 60_000
  @reserved_segment_dirs MapSet.new(["_ingest"])
  @stale_camera_root_archive_files MapSet.new([".segment_index.term", "index.m3u8"])

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    {:ok, %{table: create_table()}}
  end

  @impl true
  def handle_call(:ensure_table, _from, state) do
    table = create_table()
    {:reply, table, %{state | table: table}}
  end

  def stats(%Config{} = config, opts \\ []) do
    ttl_ms = Keyword.get(opts, :ttl_ms, @stats_ttl_ms)
    auto_refresh? = Keyword.get(opts, :auto_refresh, false)
    key = cache_key(config)
    now_ms = System.monotonic_time(:millisecond)
    cached = cached_stats()

    cond do
      fresh_cache?(cached, key, now_ms, ttl_ms) ->
        cached.stats
        |> Map.put(:stale, false)
        |> put_inflight_metadata(key)

      cache_for_key?(cached, key) ->
        if auto_refresh?, do: start_background_scan(config, key)

        cached.stats
        |> Map.put(:stale, true)
        |> put_inflight_metadata(key)

      true ->
        if auto_refresh?, do: start_background_scan(config, key)

        config
        |> pending_stats()
        |> put_inflight_metadata(key)
    end
  end

  def start_refresh(%Config{} = config) do
    key = cache_key(config)
    refreshing? = start_background_scan(config, key)

    config
    |> stats(auto_refresh: false)
    |> Map.put(:refreshing, refreshing? and inflight?(key))
  end

  def refresh_stats(%Config{} = config) do
    key = cache_key(config)
    stats = scan(config)
    put_cached_stats(key, stats)
    stats
  end

  def delete(%Config{} = config) do
    key = cache_key(config)
    deleting? = start_planner_delete(config, key)

    config
    |> stats(auto_refresh: false)
    |> Map.put(:deleting, deleting? and delete_inflight?(key))
  end

  def plan_delete_slice(%Config{} = config, opts \\ []) do
    key = cache_key(config)
    table = ensure_table()
    max_cameras = opts |> Keyword.get(:max_cameras, 0) |> normalize_slice_limit()

    case {:ets.lookup(table, {:delete_job, key}), :ets.lookup(table, {:delete, key})} do
      {[{{:delete_job, ^key}, job}], [{{:delete, ^key}, progress}]}
      when is_map(job) and is_map(progress) ->
        plan_delete_job_slice(config, key, table, job, progress, max_cameras)

      _other ->
        empty_delete_plan_report(config)
    end
  end

  def clear_cache do
    table = ensure_table()
    :ets.delete(table, :stats)
    :ets.match_delete(table, {{:inflight, :_}, :_})
    :ets.match_delete(table, {{:delete, :_}, :_})
    :ets.match_delete(table, {{:delete_job, :_}, :_})
    :ets.match_delete(table, {{:delete_active, :_, :_}, :_})
    :ok
  end

  defp scan(%Config{} = config) do
    started_at = DateTime.utc_now()
    started_monotonic_ms = System.monotonic_time(:millisecond)

    config
    |> collect()
    |> then(&build_stats(config, &1, started_at, started_monotonic_ms))
  end

  defp collect(%Config{} = config) do
    active_names = config.cameras |> Enum.map(& &1.name) |> MapSet.new()
    archive_roots = archive_roots(config)

    archive_entries =
      archive_roots
      |> Enum.flat_map(&orphan_entries(&1, active_names, :archive))
      |> Kernel.++(Enum.flat_map(archive_roots, &loose_archive_file_entries(&1, active_names)))
      |> Kernel.++(Enum.flat_map(archive_roots, &empty_archive_parent_entries(&1, active_names)))

    preview_entries =
      config
      |> Config.previews_root()
      |> orphan_entries(active_names, :preview)
      |> Kernel.++(loose_preview_file_entries(Config.previews_root(config)))

    %{
      entries: archive_entries ++ preview_entries,
      archive_root: ArchiveStorage.segments_root(config),
      archive_roots: archive_roots,
      preview_root: Config.previews_root(config)
    }
  end

  defp build_stats(%Config{} = config, collected, started_at, started_monotonic_ms) do
    entries = collected.entries
    archive_entries = Enum.filter(entries, &(&1.kind == :archive))
    preview_entries = Enum.filter(entries, &(&1.kind == :preview))
    empty_archive_parent_entries = Enum.filter(entries, &(&1.reason == :empty_archive_parent))
    directory_entries = Enum.filter(entries, &(&1.entry_type == :directory))
    file_entries = Enum.filter(entries, &(&1.entry_type == :file))

    %{
      status: "ready",
      scannedAt: DateTime.to_iso8601(started_at),
      scanDurationMs: max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0),
      ttlMs: @stats_ttl_ms,
      stale: false,
      refreshing: false,
      deleting: false,
      activeCameraCount: length(config.cameras),
      totalBytes: sum_bytes(entries),
      archiveBytes: sum_bytes(archive_entries),
      previewBytes: sum_bytes(preview_entries),
      entryCount: length(entries),
      archiveEntryCount: length(archive_entries),
      previewEntryCount: length(preview_entries),
      directoryCount: length(directory_entries),
      archiveDirectoryCount: count_entry_type(archive_entries, :directory),
      previewDirectoryCount: count_entry_type(preview_entries, :directory),
      emptyArchiveParentDirectoryCount: length(empty_archive_parent_entries),
      fileCount: length(file_entries),
      archiveFileCount: count_entry_type(archive_entries, :file),
      previewFileCount: count_entry_type(preview_entries, :file),
      archiveRoot: collected.archive_root,
      archiveRoots: collected.archive_roots,
      previewRoot: collected.preview_root,
      archiveNames: names(archive_entries),
      previewNames: names(preview_entries),
      failed: []
    }
  end

  defp pending_stats(%Config{} = config) do
    %{
      status: "pending",
      scannedAt: nil,
      scanDurationMs: nil,
      ttlMs: @stats_ttl_ms,
      stale: false,
      refreshing: false,
      deleting: false,
      activeCameraCount: length(config.cameras),
      totalBytes: nil,
      archiveBytes: nil,
      previewBytes: nil,
      entryCount: 0,
      archiveEntryCount: 0,
      previewEntryCount: 0,
      directoryCount: 0,
      archiveDirectoryCount: 0,
      previewDirectoryCount: 0,
      emptyArchiveParentDirectoryCount: 0,
      fileCount: 0,
      archiveFileCount: 0,
      previewFileCount: 0,
      archiveRoot: ArchiveStorage.segments_root(config),
      archiveRoots: archive_roots(config),
      previewRoot: Config.previews_root(config),
      archiveNames: [],
      previewNames: [],
      failed: []
    }
  end

  defp orphan_entries(root, active_names, kind) do
    expanded_root = Path.expand(root)

    case RawFileIO.ls(expanded_root, source: :archive_orphans_root_ls) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.reject(&MapSet.member?(active_names, &1))
        |> Enum.reject(&reserved_name?(kind, &1))
        |> Enum.map(&entry_for_name(expanded_root, &1, kind))
        |> Enum.filter(& &1)

      {:error, _reason} ->
        []
    end
  end

  defp entry_for_name(root, name, kind) do
    path = Path.join(root, name)

    if safe_child_dir?(root, path) do
      entry_for_path(kind, name, path, :directory, directory_size_bytes(path), :orphan_camera)
    else
      nil
    end
  end

  defp loose_archive_file_entries(root, active_names) do
    expanded_root = Path.expand(root)

    expanded_root
    |> active_camera_paths(active_names)
    |> Enum.flat_map(fn {camera_name, camera_path} ->
      camera_path
      |> safe_ls()
      |> Enum.sort()
      |> Enum.flat_map(fn name ->
        path = Path.join(camera_path, name)

        case loose_archive_file_reason(name, path) do
          nil ->
            []

          reason ->
            relative_name = Path.join(camera_name, name)

            [
              entry_for_path(
                :archive,
                relative_name,
                path,
                :file,
                file_size_bytes(path),
                reason
              )
            ]
        end
      end)
    end)
  end

  defp empty_archive_parent_entries(root, active_names) do
    root
    |> Path.expand()
    |> active_camera_paths(active_names)
    |> Enum.flat_map(fn {camera_name, camera_path} ->
      empty_archive_parent_entries_for_camera(camera_name, camera_path)
    end)
  end

  defp empty_archive_parent_entries_for_camera(camera_name, camera_path) do
    camera_path
    |> date_child_dirs(&year_dir?/1)
    |> Enum.flat_map(fn {year, year_path} ->
      year_entries =
        if empty_dir?(year_path) do
          [empty_archive_parent_entry(camera_name, [year], year_path, camera_path)]
        else
          []
        end

      month_and_day_entries =
        year_path
        |> date_child_dirs(&month_day_dir?/1)
        |> Enum.flat_map(fn {month, month_path} ->
          month_entries =
            if empty_dir?(month_path) do
              [empty_archive_parent_entry(camera_name, [year, month], month_path, camera_path)]
            else
              []
            end

          day_entries =
            month_path
            |> date_child_dirs(&month_day_dir?/1)
            |> Enum.flat_map(fn {day, day_path} ->
              if empty_dir?(day_path) do
                [
                  empty_archive_parent_entry(
                    camera_name,
                    [year, month, day],
                    day_path,
                    camera_path
                  )
                ]
              else
                []
              end
            end)

          month_entries ++ day_entries
        end)

      year_entries ++ month_and_day_entries
    end)
  end

  defp empty_archive_parent_entry(camera_name, parts, path, camera_path) do
    name = Path.join([camera_name | parts])

    :archive
    |> entry_for_path(name, path, :directory, 0, :empty_archive_parent)
    |> Map.put(:stop_path, Path.expand(camera_path))
  end

  defp date_child_dirs(root, valid_name?) when is_function(valid_name?, 1) do
    root
    |> safe_ls()
    |> Enum.sort()
    |> Enum.flat_map(fn name ->
      path = Path.join(root, name)

      if valid_name?.(name) and RawFileIO.dir?(path, source: :archive_orphans_date_child_dir) do
        [{name, path}]
      else
        []
      end
    end)
  end

  defp empty_dir?(path) do
    case RawFileIO.ls(path, source: :archive_orphans_empty_dir_ls) do
      {:ok, []} -> true
      _other -> false
    end
  end

  defp year_dir?(<<a, b, c, d>>), do: digits?([a, b, c, d])
  defp year_dir?(_name), do: false

  defp month_day_dir?(<<a, b>>), do: digits?([a, b])
  defp month_day_dir?(_name), do: false

  defp digits?(chars), do: Enum.all?(chars, &(&1 >= ?0 and &1 <= ?9))

  defp loose_preview_file_entries(root) do
    expanded_root = Path.expand(root)

    expanded_root
    |> safe_ls()
    |> Enum.sort()
    |> Enum.flat_map(fn name ->
      path = Path.join(expanded_root, name)

      if safe_child_file?(expanded_root, path) do
        [
          entry_for_path(
            :preview,
            name,
            path,
            :file,
            file_size_bytes(path),
            :loose_preview_root_file
          )
        ]
      else
        []
      end
    end)
  end

  defp safe_child_dir?(root, path) do
    expanded = Path.expand(path)

    RawFileIO.dir?(expanded, source: :archive_orphans_safe_child_dir) and
      Path.dirname(expanded) == root and
      Path.basename(expanded) not in [".", ".."]
  end

  defp safe_child_file?(root, path) do
    expanded = Path.expand(path)

    RawFileIO.regular?(expanded, source: :archive_orphans_safe_child_file) and
      Path.dirname(expanded) == root and
      Path.basename(expanded) not in [".", ".."]
  end

  defp reserved_name?(:archive, name), do: MapSet.member?(@reserved_segment_dirs, name)
  defp reserved_name?(_kind, _name), do: false

  defp directory_size_bytes(path) do
    du_bytes(path) || du_kbytes(path) || recursive_file_size(path)
  end

  defp du_bytes(path) do
    case System.cmd("du", ["-sb", path], stderr_to_stdout: true) do
      {output, 0} -> parse_du_size(output)
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp du_kbytes(path) do
    case System.cmd("du", ["-sk", path], stderr_to_stdout: true) do
      {output, 0} ->
        case parse_du_size(output) do
          nil -> nil
          kbytes -> kbytes * 1024
        end

      _other ->
        nil
    end
  rescue
    _error -> nil
  end

  defp parse_du_size(output) do
    output
    |> String.split(~r/\s+/, trim: true)
    |> List.first()
    |> parse_int()
  end

  defp recursive_file_size(path) do
    cond do
      RawFileIO.regular?(path, source: :archive_orphans_recursive_regular) ->
        file_size_bytes(path)

      RawFileIO.dir?(path, source: :archive_orphans_recursive_dir) ->
        path
        |> safe_ls()
        |> Enum.reduce(0, fn name, acc -> acc + recursive_file_size(Path.join(path, name)) end)

      true ->
        0
    end
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :archive_orphans_safe_ls) do
      {:ok, names} -> names
      {:error, _reason} -> []
    end
  end

  defp delete_entry(entry) do
    case remove_entry(entry) do
      :ok ->
        record_deleted_entry_bytes(entry)
        {:ok, entry}

      {:error, reason} ->
        {:error, Map.put(entry, :error, inspect(reason))}
    end
  end

  defp record_deleted_entry_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0 do
    DiskFlowMetrics.record_deleted_bytes(bytes)
  end

  defp record_deleted_entry_bytes(_entry), do: :ok

  defp remove_entry(%{entry_type: :file, path: path}) do
    case File.rm(path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp remove_entry(%{entry_type: :directory, reason: :empty_archive_parent, path: path}) do
    case RawFileIO.rmdir(path, io_lane: :delete_dir, io_volume: {:path, Path.expand(path)}) do
      :ok -> :ok
      {:error, reason} when reason in [:enoent, :enotdir, :enotempty] -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp remove_entry(%{path: path}), do: remove_dir(path)

  defp remove_dir(path) do
    case System.cmd("rm", ["-rf", "--", path], stderr_to_stdout: true) do
      {_output, 0} ->
        if RawFileIO.exists?(path, source: :archive_orphans_remove_verify_exists),
          do: {:error, :still_exists},
          else: :ok

      {output, status} ->
        {:error, {:rm_failed, status, String.trim(output)}}
    end
  rescue
    _error ->
      case File.rm_rf(path) do
        {:ok, _deleted} -> :ok
        {:error, reason, _path} -> {:error, reason}
      end
  end

  defp failed_entry(entry) do
    %{
      kind: Map.get(entry, :kind),
      entryType: Map.get(entry, :entry_type),
      name: Map.get(entry, :name),
      path: Map.get(entry, :path),
      bytes: Map.get(entry, :bytes),
      reason: Map.get(entry, :reason),
      error: Map.get(entry, :error)
    }
  end

  defp names(entries), do: Enum.map(entries, & &1.name)

  defp sum_bytes(entries), do: Enum.reduce(entries, 0, &(&1.bytes + &2))

  defp sum_bytes(entries, kind) do
    entries
    |> Enum.filter(&(&1.kind == kind))
    |> sum_bytes()
  end

  defp count_entry_type(entries, entry_type) do
    Enum.count(entries, &(&1.entry_type == entry_type))
  end

  defp start_background_delete(config, key) do
    table = ensure_table()
    started_monotonic_ms = System.monotonic_time(:millisecond)

    inflight = %{
      status: "deleting",
      deleting: true,
      deleteStartedAt: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      deleteStartedMonotonicMs: started_monotonic_ms,
      deleteElapsedMs: 0,
      deleteTotalEntryCount: nil,
      deleteCompletedEntryCount: 0,
      deletedBytes: 0,
      deletedArchiveBytes: 0,
      deletedPreviewBytes: 0,
      deletedEntryCount: 0,
      deletedDirectoryCount: 0,
      deletedFileCount: 0,
      skippedEntryCount: 0,
      failed: [],
      failedCount: 0,
      deleteConcurrency: nil,
      deleteCurrentName: nil,
      deleteCurrentPath: nil,
      deleteActiveEntries: [],
      deleteRemainingEntryCount: nil,
      deleteEntryRate: nil,
      deleteEtaMs: nil
    }

    case :ets.insert_new(table, {{:delete, key}, inflight}) do
      true ->
        case start_delete_task(config, key, table, inflight) do
          {:ok, _pid} ->
            true

          {:error, _reason} ->
            :ets.delete(table, {:delete, key})
            false
        end

      false ->
        true
    end
  end

  defp start_planner_delete(config, key) do
    case Process.whereis(RetentionScheduler) do
      pid when is_pid(pid) ->
        table = ensure_table()

        case ensure_planner_delete_job(config, key, table) do
          :empty ->
            false

          :ok ->
            case RetentionScheduler.request_orphan_cleanup() do
              :ok ->
                true

              {:error, _reason} ->
                clear_planner_delete_job(table, key)
                start_background_delete(config, key)
            end

          :already ->
            _ = RetentionScheduler.request_orphan_cleanup()
            true
        end

      nil ->
        start_background_delete(config, key)
    end
  end

  defp ensure_planner_delete_job(config, key, table) do
    if :ets.member(table, {:delete, key}) do
      :already
    else
      started_monotonic_ms = System.monotonic_time(:millisecond)
      started_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      job = planner_delete_job(config, key)

      if job.total_entry_count <= 0 do
        put_cached_stats(
          key,
          planner_delete_final_stats(config, started_at, started_monotonic_ms)
        )

        :empty
      else
        progress = planner_delete_progress(job, started_at, started_monotonic_ms)

        case :ets.insert_new(table, {{:delete, key}, progress}) do
          true ->
            :ets.insert(table, {{:delete_job, key}, job})
            :ok

          false ->
            :already
        end
      end
    end
  end

  defp planner_delete_job(%Config{} = config, key) do
    entries = collect_planner_delete_entries(config)

    entries_by_camera =
      entries
      |> Enum.group_by(&planner_delete_group_name/1)
      |> Enum.into(%{}, fn {name, entries} -> {name, Enum.sort_by(entries, & &1.path)} end)

    camera_names = entries_by_camera |> Map.keys() |> Enum.sort()

    %{
      key: key,
      cursor: 0,
      camera_names: camera_names,
      entries_by_camera: entries_by_camera,
      total_camera_count: length(camera_names),
      total_entry_count: length(entries),
      total_dir_count: count_entry_type(entries, :directory),
      total_file_count: count_entry_type(entries, :file)
    }
  end

  defp planner_delete_progress(job, started_at, started_monotonic_ms) do
    %{
      status: "deleting",
      deleting: true,
      deleteMode: "retention_planner",
      deleteStartedAt: started_at,
      deleteStartedMonotonicMs: started_monotonic_ms,
      deleteElapsedMs: 0,
      deleteTotalCameraCount: job.total_camera_count,
      deleteCompletedCameraCount: 0,
      deleteCameraCursor: 0,
      deleteTotalEntryCount: job.total_entry_count,
      deleteTotalDirectoryCount: job.total_dir_count,
      deleteTotalFileCount: job.total_file_count,
      deleteCompletedEntryCount: 0,
      deleteQueuedEntryCount: 0,
      deleteQueuedDirectoryCount: 0,
      deleteQueuedFileCount: 0,
      deletedBytes: 0,
      deletedArchiveBytes: 0,
      deletedPreviewBytes: 0,
      deletedEntryCount: 0,
      deletedDirectoryCount: 0,
      deletedFileCount: 0,
      skippedEntryCount: 0,
      failed: [],
      failedCount: 0,
      deleteConcurrency: nil,
      deleteCurrentName: nil,
      deleteCurrentPath: nil,
      deleteActiveEntries: [],
      deleteRemainingEntryCount: job.total_entry_count,
      deleteEntryRate: nil,
      deleteEtaMs: nil
    }
  end

  defp collect_planner_delete_entries(%Config{} = config) do
    active_names = config.cameras |> Enum.map(& &1.name) |> MapSet.new()
    archive_roots = archive_roots(config)
    preview_root = Config.previews_root(config)

    archive_entries =
      archive_roots
      |> Enum.flat_map(&orphan_entries_without_size(&1, active_names, :archive))
      |> Kernel.++(
        Enum.flat_map(archive_roots, &loose_archive_file_entries_without_size(&1, active_names))
      )
      |> Kernel.++(Enum.flat_map(archive_roots, &empty_archive_parent_entries(&1, active_names)))

    preview_entries =
      preview_root
      |> orphan_entries_without_size(active_names, :preview)
      |> Kernel.++(loose_preview_file_entries_without_size(preview_root))

    archive_entries ++ preview_entries
  end

  defp orphan_entries_without_size(root, active_names, kind) do
    expanded_root = Path.expand(root)

    case RawFileIO.ls(expanded_root, source: :archive_orphans_root_ls_without_size) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.reject(&MapSet.member?(active_names, &1))
        |> Enum.reject(&reserved_name?(kind, &1))
        |> Enum.map(&entry_for_name_without_size(expanded_root, &1, kind))
        |> Enum.filter(& &1)

      {:error, _reason} ->
        []
    end
  end

  defp entry_for_name_without_size(root, name, kind) do
    path = Path.join(root, name)

    if safe_child_dir?(root, path) do
      entry_for_path(kind, name, path, :directory, :unknown, :orphan_camera)
    else
      nil
    end
  end

  defp loose_archive_file_entries_without_size(root, active_names) do
    expanded_root = Path.expand(root)

    expanded_root
    |> active_camera_paths(active_names)
    |> Enum.flat_map(fn {camera_name, camera_path} ->
      camera_path
      |> safe_ls()
      |> Enum.sort()
      |> Enum.flat_map(fn name ->
        path = Path.join(camera_path, name)

        case loose_archive_file_reason(name, path) do
          nil ->
            []

          reason ->
            [
              entry_for_path(
                :archive,
                Path.join(camera_name, name),
                path,
                :file,
                :unknown,
                reason
              )
            ]
        end
      end)
    end)
  end

  defp loose_preview_file_entries_without_size(root) do
    expanded_root = Path.expand(root)

    expanded_root
    |> safe_ls()
    |> Enum.sort()
    |> Enum.flat_map(fn name ->
      path = Path.join(expanded_root, name)

      if safe_child_file?(expanded_root, path) do
        [
          entry_for_path(
            :preview,
            name,
            path,
            :file,
            :unknown,
            :loose_preview_root_file
          )
        ]
      else
        []
      end
    end)
  end

  defp planner_delete_group_name(%{reason: :orphan_camera, name: name}) when is_binary(name),
    do: name

  defp planner_delete_group_name(%{kind: :archive, name: name}) when is_binary(name) do
    name |> String.split("/", parts: 2) |> List.first()
  end

  defp planner_delete_group_name(%{kind: :preview, name: name}) when is_binary(name), do: name
  defp planner_delete_group_name(_entry), do: "_orphans"

  defp plan_delete_job_slice(_config, _key, _table, job, progress, max_cameras)
       when max_cameras <= 0 do
    delete_plan_report(job, progress, 0, 0, 0, 0, :pending)
  end

  defp plan_delete_job_slice(config, key, table, job, progress, max_cameras) do
    cursor = max(Map.get(job, :cursor, 0), 0)
    camera_names = Map.get(job, :camera_names, [])
    slice_names = camera_names |> Enum.drop(cursor) |> Enum.take(max_cameras)
    entries_by_camera = Map.get(job, :entries_by_camera, %{})

    {tasks, skipped_count, queued_dirs, queued_files} =
      slice_names
      |> Enum.flat_map(&Map.get(entries_by_camera, &1, []))
      |> Enum.reduce({[], 0, 0, 0}, fn entry, {tasks, skipped, dirs, files} ->
        if skip_planner_delete_entry?(entry) do
          {tasks, skipped + 1, dirs, files}
        else
          task = delete_queue_task(entry)

          {
            [task | tasks],
            skipped,
            dirs + if(task.type == :dir, do: 1, else: 0),
            files + if(task.type == :file, do: 1, else: 0)
          }
        end
      end)

    tasks = Enum.reverse(tasks)

    case DeleteQueue.enqueue_many(tasks) do
      :ok ->
        next_cursor = min(cursor + length(slice_names), length(camera_names))
        completed_entries = length(tasks) + skipped_count

        progress =
          progress
          |> Map.put(:deleteCameraCursor, next_cursor)
          |> Map.update(
            :deleteCompletedCameraCount,
            length(slice_names),
            &(&1 + length(slice_names))
          )
          |> Map.update(:deleteCompletedEntryCount, completed_entries, &(&1 + completed_entries))
          |> Map.update(:deleteQueuedEntryCount, length(tasks), &(&1 + length(tasks)))
          |> Map.update(:deleteQueuedDirectoryCount, queued_dirs, &(&1 + queued_dirs))
          |> Map.update(:deleteQueuedFileCount, queued_files, &(&1 + queued_files))
          |> Map.update(:skippedEntryCount, skipped_count, &(&1 + skipped_count))
          |> Map.put(:deleteCurrentName, List.last(slice_names))
          |> Map.put(:deleteCurrentPath, nil)
          |> put_delete_progress_estimates(System.monotonic_time(:millisecond))

        job = %{job | cursor: next_cursor}

        if next_cursor >= length(camera_names) do
          put_cached_stats(key, planner_delete_final_stats(config, progress, "delete_queued"))
          clear_planner_delete_job(table, key)
        else
          :ets.insert(table, {{:delete, key}, progress})
          :ets.insert(table, {{:delete_job, key}, job})
        end

        delete_plan_report(job, progress, length(slice_names), queued_dirs, queued_files, 0, :ok)

      {:limited, report} ->
        rejected = Map.get(report, :rejected, [])
        rejected_count = Map.get(report, :rejectedFiles, 0) + Map.get(report, :rejectedDirs, 0)

        progress =
          progress
          |> Map.put(:deleteQueueLimited, true)
          |> Map.put(:deleteQueueRejectedEntryCount, rejected_count)
          |> Map.put(:deleteQueueRejectedDirectoryCount, Map.get(report, :rejectedDirs, 0))
          |> Map.put(:deleteQueueRejectedFileCount, Map.get(report, :rejectedFiles, 0))
          |> Map.put(:deleteQueueAcceptedEntryCount, Map.get(report, :accepted, 0))
          |> Map.put(:deleteQueueAcceptedDirectoryCount, Map.get(report, :acceptedDirs, 0))
          |> Map.put(:deleteQueueAcceptedFileCount, Map.get(report, :acceptedFiles, 0))
          |> Map.put(:deleteCurrentName, List.last(slice_names))
          |> Map.put(:deleteCurrentPath, rejected |> List.first() |> rejected_delete_path())
          |> put_delete_progress_estimates(System.monotonic_time(:millisecond))

        :ets.insert(table, {{:delete, key}, progress})
        :ets.insert(table, {{:delete_job, key}, job})

        delete_plan_report(
          job,
          progress,
          length(slice_names),
          Map.get(report, :acceptedDirs, 0),
          Map.get(report, :acceptedFiles, 0),
          rejected_count,
          :limited
        )

      {:error, reason} ->
        progress =
          progress
          |> Map.put(:failed, [%{error: inspect(reason)} | Map.get(progress, :failed, [])])
          |> Map.update(:failedCount, 1, &(&1 + 1))

        :ets.insert(table, {{:delete, key}, progress})

        delete_plan_report(job, progress, 0, 0, 0, 1, :error)
    end
  end

  defp skip_planner_delete_entry?(%{reason: :orphan_camera, name: name}) when is_binary(name),
    do: active_camera_now?(name)

  defp skip_planner_delete_entry?(_entry), do: false

  defp delete_queue_task(%{entry_type: :directory, reason: :empty_archive_parent} = entry) do
    entry
    |> delete_queue_task_base()
    |> Map.put(:type, :empty_dir)
    |> Map.put(:metric, :empty_archive_parent_dir)
    |> maybe_put_delete_stop_path(Map.get(entry, :stop_path))
  end

  defp delete_queue_task(%{entry_type: :directory} = entry) do
    entry
    |> delete_queue_task_base()
    |> Map.put(:type, :dir)
    |> Map.put(:metric, :orphan_dir)
  end

  defp delete_queue_task(%{entry_type: :file} = entry) do
    entry
    |> delete_queue_task_base()
    |> Map.put(:type, :file)
    |> Map.put(:metric, :orphan_file)
  end

  defp delete_queue_task_base(entry) do
    %{
      path: entry.path,
      bytes: Map.get(entry, :bytes, :unknown),
      source: :archive_orphans,
      orphanKind: Map.get(entry, :kind),
      orphanReason: Map.get(entry, :reason),
      orphanName: Map.get(entry, :name)
    }
  end

  defp maybe_put_delete_stop_path(task, stop_path) when is_binary(stop_path),
    do: Map.put(task, :stop_path, stop_path)

  defp maybe_put_delete_stop_path(task, _stop_path), do: task

  defp rejected_delete_path(%{path: path}) when is_binary(path), do: path
  defp rejected_delete_path(_task), do: nil

  defp delete_plan_report(
         job,
         progress,
         processed_cameras,
         queued_dirs,
         queued_files,
         errors,
         status
       ) do
    cursor = Map.get(job, :cursor, 0)
    total = Map.get(job, :total_camera_count, 0)
    complete? = cursor >= total

    %{
      mode: :archive_orphans,
      status: status,
      cameras: processed_cameras,
      retention_skipped_cameras: max(total - processed_cameras, 0),
      deleted_dirs: queued_dirs,
      deleted_files: queued_files,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: queued_dirs,
      budget_exhausted: if(complete?, do: 0, else: 1),
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: total,
      camera_cursor: max(cursor - processed_cameras, 0),
      processed_cameras: processed_cameras,
      next_camera_cursor: cursor,
      cursor_complete: if(complete?, do: 1, else: 0),
      file_rm_count: queued_files,
      file_rm_errors: errors,
      dir_rm_count: queued_dirs,
      cleanup_skipped: 0,
      skip_reason: nil,
      deleteQueuedEntryCount: Map.get(progress, :deleteQueuedEntryCount, 0),
      deleteQueuedDirectoryCount: Map.get(progress, :deleteQueuedDirectoryCount, 0),
      deleteQueuedFileCount: Map.get(progress, :deleteQueuedFileCount, 0)
    }
  end

  defp empty_delete_plan_report(%Config{} = config) do
    %{
      mode: :archive_orphans,
      status: :idle,
      cameras: 0,
      retention_skipped_cameras: 0,
      deleted_dirs: 0,
      deleted_files: 0,
      deleted_bytes: 0,
      deleted_bytes_unknown_dirs: 0,
      budget_exhausted: 0,
      volume_high_usage: 0,
      volume_full: 0,
      volume_max_used_percent: 0.0,
      total_cameras: length(config.cameras || []),
      camera_cursor: 0,
      processed_cameras: 0,
      next_camera_cursor: 0,
      cursor_complete: 1,
      file_rm_count: 0,
      file_rm_errors: 0,
      dir_rm_count: 0,
      cleanup_skipped: 1,
      skip_reason: "not_requested"
    }
  end

  defp planner_delete_final_stats(%Config{} = config, started_at, started_monotonic_ms)
       when is_binary(started_at) and is_integer(started_monotonic_ms) do
    config
    |> pending_stats()
    |> Map.put(:status, "deleted")
    |> Map.put(:deleting, false)
    |> Map.put(:scannedAt, started_at)
    |> Map.put(
      :scanDurationMs,
      max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0)
    )
    |> Map.put(:deleteMode, "retention_planner")
    |> Map.put(:deleteTotalEntryCount, 0)
    |> Map.put(:deleteCompletedEntryCount, 0)
    |> Map.put(:deleteQueuedEntryCount, 0)
    |> Map.put(:deleteRemainingEntryCount, 0)
  end

  defp planner_delete_final_stats(%Config{} = config, progress, status) do
    started_at =
      progress
      |> Map.get(:deleteStartedAt)
      |> case do
        value when is_binary(value) -> value
        _other -> DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      end

    started_ms = Map.get(progress, :deleteStartedMonotonicMs, System.monotonic_time(:millisecond))

    config
    |> pending_stats()
    |> Map.merge(progress)
    |> Map.put(:status, status)
    |> Map.put(:deleting, false)
    |> Map.put(:scannedAt, started_at)
    |> Map.put(:scanDurationMs, max(System.monotonic_time(:millisecond) - started_ms, 0))
    |> Map.put(:deleteElapsedMs, max(System.monotonic_time(:millisecond) - started_ms, 0))
    |> Map.put(:deleteRemainingEntryCount, 0)
    |> Map.put(:deleteEtaMs, 0)
    |> Map.put(:deleteActiveEntries, [])
  end

  defp clear_planner_delete_job(table, key) do
    :ets.delete(table, {:delete, key})
    :ets.delete(table, {:delete_job, key})
    :ets.match_delete(table, {{:delete_active, key, :_}, :_})
    :ok
  end

  defp normalize_slice_limit(value) when is_integer(value) and value > 0, do: value
  defp normalize_slice_limit(_value), do: 0

  defp start_delete_task(config, key, table, inflight) do
    fun = fn -> run_background_delete(config, key, table, inflight) end

    case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
      nil -> Task.start(fun)
      _pid -> Task.Supervisor.start_child(SesameDvr.ArchiveTaskSupervisor, fun)
    end
  end

  defp run_background_delete(config, key, table, inflight) do
    started_at = DateTime.utc_now()

    started_monotonic_ms =
      Map.get(inflight, :deleteStartedMonotonicMs, System.monotonic_time(:millisecond))

    try do
      collected = collect(config)
      concurrency = delete_concurrency(config, collected.entries)

      update_delete_progress(table, key, %{
        deleteTotalEntryCount: length(collected.entries),
        deleteConcurrency: concurrency
      })

      {deleted_entries, skipped_entries, failed_entries} =
        collected.entries
        |> Task.async_stream(
          &delete_entry_with_progress(table, key, &1),
          max_concurrency: concurrency,
          timeout: :infinity,
          ordered: false
        )
        |> Enum.reduce({[], [], []}, fn result, {deleted_acc, skipped_acc, failed_acc} ->
          case normalize_delete_result(result) do
            {:ok, entry} ->
              update_delete_entry_progress(table, key, entry, :ok)
              {[entry | deleted_acc], skipped_acc, failed_acc}

            {:skip, entry} ->
              update_delete_entry_progress(table, key, entry, :skip)
              {deleted_acc, [entry | skipped_acc], failed_acc}

            {:error, entry} ->
              update_delete_entry_progress(table, key, entry, :error)
              {deleted_acc, skipped_acc, [entry | failed_acc]}
          end
        end)

      deleted_entries = Enum.reverse(deleted_entries)
      skipped_entries = Enum.reverse(skipped_entries)
      failed_entries = Enum.reverse(failed_entries)

      stats =
        config
        |> build_stats(%{collected | entries: failed_entries}, started_at, started_monotonic_ms)
        |> Map.put(:status, if(failed_entries == [], do: "deleted", else: "partial"))
        |> Map.put(:deletedBytes, sum_bytes(deleted_entries))
        |> Map.put(:deletedArchiveBytes, sum_bytes(deleted_entries, :archive))
        |> Map.put(:deletedPreviewBytes, sum_bytes(deleted_entries, :preview))
        |> Map.put(:deletedEntryCount, length(deleted_entries))
        |> Map.put(:deletedDirectoryCount, count_entry_type(deleted_entries, :directory))
        |> Map.put(:deletedFileCount, count_entry_type(deleted_entries, :file))
        |> Map.put(:skippedEntryCount, length(skipped_entries))
        |> Map.put(:failed, Enum.map(failed_entries, &failed_entry/1))
        |> Map.put(:failedCount, length(failed_entries))
        |> Map.put(:stale, false)
        |> Map.put(:refreshing, false)
        |> Map.put(:deleting, false)
        |> Map.put(:deleteConcurrency, concurrency)
        |> Map.put(
          :deleteCompletedEntryCount,
          length(deleted_entries) + length(skipped_entries) + length(failed_entries)
        )
        |> Map.put(:deleteTotalEntryCount, length(collected.entries))
        |> Map.put(:deleteActiveEntries, [])
        |> Map.put(:deleteRemainingEntryCount, 0)
        |> Map.put(
          :deleteEntryRate,
          delete_entry_rate(length(collected.entries), started_monotonic_ms)
        )
        |> Map.put(:deleteEtaMs, 0)
        |> Map.put(
          :deleteElapsedMs,
          max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0)
        )

      put_cached_stats(key, stats)
    rescue
      error ->
        Logger.warning("orphan archive delete failed: #{Exception.message(error)}")
        put_cached_stats(key, failed_delete_stats(config, inflight, Exception.message(error)))
    catch
      kind, reason ->
        Logger.warning("orphan archive delete failed: #{inspect({kind, reason})}")
        put_cached_stats(key, failed_delete_stats(config, inflight, inspect({kind, reason})))
    after
      :ets.delete(table, {:delete, key})
      :ets.match_delete(table, {{:delete_active, key, :_}, :_})
    end
  end

  defp normalize_delete_result({:ok, {:ok, entry}}), do: {:ok, entry}
  defp normalize_delete_result({:ok, {:skip, entry}}), do: {:skip, entry}
  defp normalize_delete_result({:ok, {:error, entry}}), do: {:error, entry}
  defp normalize_delete_result({:exit, reason}), do: {:error, %{error: inspect(reason), bytes: 0}}

  defp delete_entry_with_progress(table, key, entry) do
    update_delete_entry_started(table, key, entry)

    try do
      delete_entry_unless_active(entry)
    after
      update_delete_entry_finished(table, key, entry)
    end
  end

  defp delete_entry_unless_active(%{reason: :orphan_camera, name: name} = entry)
       when is_binary(name) do
    if active_camera_now?(name) do
      {:skip, Map.put(entry, :skip_reason, :camera_active_again)}
    else
      delete_entry(entry)
    end
  end

  defp delete_entry_unless_active(entry), do: delete_entry(entry)

  defp active_camera_now?(name) do
    Store.camera_names_set()
    |> MapSet.member?(name)
  rescue
    _error -> false
  catch
    _kind, _reason -> false
  end

  defp update_delete_entry_started(table, key, entry) do
    active = active_delete_entry(entry, System.monotonic_time(:millisecond))
    :ets.insert(table, {{:delete_active, key, Map.get(entry, :path)}, active})
    :ok
  end

  defp update_delete_entry_finished(table, key, entry) do
    :ets.delete(table, {:delete_active, key, Map.get(entry, :path)})
    :ok
  end

  defp active_delete_entry(entry, started_monotonic_ms) do
    %{
      kind: Map.get(entry, :kind),
      entryType: Map.get(entry, :entry_type),
      name: Map.get(entry, :name),
      path: Map.get(entry, :path),
      bytes: Map.get(entry, :bytes),
      reason: Map.get(entry, :reason),
      startedMonotonicMs: started_monotonic_ms
    }
  end

  defp update_delete_entry_progress(table, key, entry, status) do
    now_ms = System.monotonic_time(:millisecond)

    case :ets.lookup(table, {:delete, key}) do
      [{{:delete, ^key}, progress}] ->
        failed = Map.get(progress, :failed, [])
        failed = if status == :error, do: [failed_entry(entry) | failed], else: failed

        next =
          progress
          |> Map.put(
            :deleteElapsedMs,
            max(now_ms - Map.get(progress, :deleteStartedMonotonicMs, now_ms), 0)
          )
          |> Map.update(:deleteCompletedEntryCount, 1, &(&1 + 1))
          |> Map.put(:deleteCurrentName, Map.get(entry, :name))
          |> Map.put(:deleteCurrentPath, Map.get(entry, :path))
          |> Map.put(:failed, Enum.take(failed, 25))
          |> Map.put(:failedCount, length(failed))
          |> update_skipped_progress(status)
          |> put_delete_progress_estimates(now_ms)

        next =
          if status == :ok do
            next
            |> Map.update(:deletedBytes, entry.bytes || 0, &(&1 + (entry.bytes || 0)))
            |> Map.update(:deletedEntryCount, 1, &(&1 + 1))
            |> update_deleted_kind(entry)
            |> update_deleted_type(entry)
          else
            next
          end

        :ets.insert(table, {{:delete, key}, next})

      _other ->
        :ok
    end
  end

  defp update_delete_progress(table, key, fields) do
    case :ets.lookup(table, {:delete, key}) do
      [{{:delete, ^key}, progress}] ->
        :ets.insert(table, {{:delete, key}, Map.merge(progress, fields)})

      _other ->
        :ok
    end
  end

  defp update_deleted_kind(progress, %{kind: :archive, bytes: bytes}) do
    Map.update(progress, :deletedArchiveBytes, bytes || 0, &(&1 + (bytes || 0)))
  end

  defp update_deleted_kind(progress, %{kind: :preview, bytes: bytes}) do
    Map.update(progress, :deletedPreviewBytes, bytes || 0, &(&1 + (bytes || 0)))
  end

  defp update_deleted_kind(progress, _entry), do: progress

  defp update_deleted_type(progress, %{entry_type: :directory}) do
    Map.update(progress, :deletedDirectoryCount, 1, &(&1 + 1))
  end

  defp update_deleted_type(progress, %{entry_type: :file}) do
    Map.update(progress, :deletedFileCount, 1, &(&1 + 1))
  end

  defp update_deleted_type(progress, _entry), do: progress

  defp update_skipped_progress(progress, :skip) do
    Map.update(progress, :skippedEntryCount, 1, &(&1 + 1))
  end

  defp update_skipped_progress(progress, _status), do: progress

  defp delete_concurrency(%Config{} = config, entries) do
    entry_count = length(entries)
    volume_count = max(length(archive_roots(config)), 1)
    scheduler_count = max(System.schedulers_online(), 1)
    scheduler_budget = max(scheduler_count, 1)
    volume_budget = max(volume_count * 8, 1)

    [entry_count, scheduler_budget, volume_budget, 32]
    |> Enum.reject(&(&1 <= 0))
    |> Enum.min(fn -> 1 end)
    |> max(1)
  end

  defp put_delete_progress_estimates(progress, now_ms) do
    total = Map.get(progress, :deleteTotalEntryCount)
    completed = Map.get(progress, :deleteCompletedEntryCount)
    started_ms = Map.get(progress, :deleteStartedMonotonicMs, now_ms)
    elapsed_ms = max(now_ms - started_ms, 0)

    remaining =
      if is_integer(total) and is_integer(completed) do
        max(total - completed, 0)
      else
        nil
      end

    rate = delete_entry_rate(completed, started_ms, now_ms)
    eta_ms = delete_eta_ms(remaining, rate)

    progress
    |> Map.put(:deleteRemainingEntryCount, remaining)
    |> Map.put(:deleteEntryRate, rate)
    |> Map.put(:deleteEtaMs, eta_ms)
    |> Map.put(:deleteElapsedMs, elapsed_ms)
  end

  defp delete_entry_rate(completed, started_ms, now_ms \\ System.monotonic_time(:millisecond))

  defp delete_entry_rate(completed, started_ms, now_ms)
       when is_integer(completed) and completed > 0 and is_integer(started_ms) do
    elapsed_seconds = max(now_ms - started_ms, 1) / 1000
    completed / elapsed_seconds
  end

  defp delete_entry_rate(_completed, _started_ms, _now_ms), do: nil

  defp delete_eta_ms(remaining, rate)
       when is_integer(remaining) and remaining > 0 and is_number(rate) and rate > 0 do
    round(remaining / rate * 1000)
  end

  defp delete_eta_ms(_remaining, _rate), do: nil

  defp start_background_scan(config, key) do
    table = ensure_table()

    started_monotonic_ms = System.monotonic_time(:millisecond)

    inflight = %{
      started_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      started_monotonic_ms: started_monotonic_ms
    }

    case :ets.insert_new(table, {{:inflight, key}, inflight}) do
      true ->
        case start_scan_task(config, key, table, inflight) do
          {:ok, _pid} ->
            true

          {:error, _reason} ->
            :ets.delete(table, {:inflight, key})
            false
        end

      false ->
        true
    end
  end

  defp start_scan_task(config, key, table, inflight) do
    fun = fn -> run_background_scan(config, key, table, inflight) end

    case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
      nil -> Task.start(fun)
      _pid -> Task.Supervisor.start_child(SesameDvr.ArchiveTaskSupervisor, fun)
    end
  end

  defp run_background_scan(config, key, table, inflight) do
    try do
      put_cached_stats(key, scan(config))
    rescue
      error ->
        Logger.warning("orphan archive scan failed: #{Exception.message(error)}")
        put_cached_stats(key, failed_scan_stats(config, inflight, Exception.message(error)))
    catch
      kind, reason ->
        Logger.warning("orphan archive scan failed: #{inspect({kind, reason})}")
        put_cached_stats(key, failed_scan_stats(config, inflight, inspect({kind, reason})))
    after
      :ets.delete(table, {:inflight, key})
    end
  end

  defp failed_scan_stats(%Config{} = config, inflight, error) do
    started_at =
      inflight
      |> Map.get(:started_at)
      |> case do
        value when is_binary(value) -> value
        _other -> DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      end

    started_monotonic_ms =
      Map.get(inflight, :started_monotonic_ms, System.monotonic_time(:millisecond))

    config
    |> pending_stats()
    |> Map.put(:status, "unavailable")
    |> Map.put(:scannedAt, started_at)
    |> Map.put(
      :scanDurationMs,
      max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0)
    )
    |> Map.put(:error, error)
  end

  defp failed_delete_stats(%Config{} = config, inflight, error) do
    started_at =
      inflight
      |> Map.get(:deleteStartedAt)
      |> case do
        value when is_binary(value) -> value
        _other -> DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      end

    started_monotonic_ms =
      Map.get(inflight, :deleteStartedMonotonicMs, System.monotonic_time(:millisecond))

    config
    |> pending_stats()
    |> Map.put(:status, "unavailable")
    |> Map.put(:deleting, false)
    |> Map.put(:scannedAt, started_at)
    |> Map.put(
      :scanDurationMs,
      max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0)
    )
    |> Map.put(:error, error)
  end

  defp inflight?(key), do: :ets.member(ensure_table(), {:inflight, key})
  defp delete_inflight?(key), do: :ets.member(ensure_table(), {:delete, key})

  defp put_inflight_metadata(stats, key) do
    stats
    |> Map.merge(inflight_metadata(key))
    |> Map.merge(delete_metadata(key))
  end

  defp inflight_metadata(key) do
    now_ms = System.monotonic_time(:millisecond)

    case :ets.lookup(ensure_table(), {:inflight, key}) do
      [{{:inflight, ^key}, %{started_at: started_at, started_monotonic_ms: started_ms}}]
      when is_integer(started_ms) ->
        %{
          refreshing: true,
          refreshStartedAt: started_at,
          refreshElapsedMs: max(now_ms - started_ms, 0)
        }

      [{{:inflight, ^key}, started_ms}] when is_integer(started_ms) ->
        %{refreshing: true, refreshElapsedMs: max(now_ms - started_ms, 0)}

      _other ->
        %{refreshing: false}
    end
  end

  defp delete_metadata(key) do
    now_ms = System.monotonic_time(:millisecond)

    case :ets.lookup(ensure_table(), {:delete, key}) do
      [{{:delete, ^key}, progress}] ->
        started_ms = Map.get(progress, :deleteStartedMonotonicMs, now_ms)

        progress
        |> Map.put(:status, "deleting")
        |> Map.put(:deleting, true)
        |> Map.put(:deleteElapsedMs, max(now_ms - started_ms, 0))
        |> put_delete_progress_estimates(now_ms)
        |> expose_active_delete_entries(key, now_ms)

      _other ->
        %{deleting: false}
    end
  end

  defp expose_active_delete_entries(progress, key, now_ms) do
    active_entries =
      ensure_table()
      |> :ets.match_object({{:delete_active, key, :_}, :_})
      |> Enum.map(fn {{:delete_active, ^key, _path}, entry} -> entry end)
      |> Enum.sort_by(&Map.get(&1, :startedMonotonicMs, now_ms))
      |> Enum.map(fn entry ->
        started_ms = Map.get(entry, :startedMonotonicMs, now_ms)

        entry
        |> Map.put(:elapsedMs, max(now_ms - started_ms, 0))
        |> Map.delete(:startedMonotonicMs)
      end)

    Map.put(progress, :deleteActiveEntries, active_entries)
  end

  defp cached_stats do
    case :ets.lookup(ensure_table(), :stats) do
      [{:stats, cached}] -> cached
      [] -> nil
    end
  end

  defp put_cached_stats(key, stats) do
    :ets.insert(
      ensure_table(),
      {:stats, %{key: key, cached_at_ms: System.monotonic_time(:millisecond), stats: stats}}
    )
  end

  defp fresh_cache?(cached, key, now_ms, ttl_ms) do
    cache_for_key?(cached, key) and now_ms - cached.cached_at_ms <= ttl_ms
  end

  defp cache_for_key?(%{key: key}, key), do: true
  defp cache_for_key?(_cached, _key), do: false

  defp cache_key(%Config{} = config) do
    {
      ArchiveStorage.segments_root(config),
      Config.previews_root(config),
      archive_roots(config),
      volume_roots(config),
      config.cameras |> Enum.map(& &1.name) |> Enum.sort()
    }
  end

  defp archive_roots(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(&ArchiveStorage.segments_root/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&Path.expand/1)
    |> Enum.uniq()
  end

  defp volume_roots(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(fn %Volume{root: root} -> root end)
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&Path.expand/1)
    |> Enum.uniq()
  end

  defp active_camera_paths(root, active_names) do
    active_names
    |> Enum.map(fn camera_name -> {camera_name, Path.join(root, camera_name)} end)
    |> Enum.filter(fn {_camera_name, path} ->
      RawFileIO.dir?(path, source: :archive_orphans_active_camera_dir)
    end)
  end

  defp loose_archive_file_reason(name, path) do
    cond do
      not RawFileIO.regular?(path, source: :archive_orphans_loose_file_regular) ->
        nil

      MapSet.member?(@stale_camera_root_archive_files, name) ->
        :stale_camera_root_archive_file

      true ->
        nil
    end
  end

  defp file_size_bytes(path) do
    case RawFileIO.stat_optional(path, source: :archive_orphans_file_size) do
      {:ok, stat} -> stat.size
      {:error, _reason} -> 0
      _missing -> 0
    end
  end

  defp entry_for_path(kind, name, path, entry_type, bytes, reason) do
    %{
      kind: kind,
      entry_type: entry_type,
      name: name,
      path: path,
      bytes: bytes,
      reason: reason
    }
  end

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        case Process.whereis(__MODULE__) do
          nil -> create_table()
          _pid -> GenServer.call(__MODULE__, :ensure_table)
        end

      table ->
        table
    end
  rescue
    ArgumentError -> :ets.whereis(@table)
  end

  defp create_table do
    case :ets.whereis(@table) do
      :undefined ->
        :ets.new(@table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true,
          write_concurrency: true
        ])

      table ->
        table
    end
  rescue
    ArgumentError -> :ets.whereis(@table)
  end

  defp parse_int(nil), do: nil

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _other -> nil
    end
  end
end
