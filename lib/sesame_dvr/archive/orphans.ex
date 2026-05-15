defmodule SesameDvr.Archive.Orphans do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Storage.ArchiveStorage

  require Logger

  @table __MODULE__.State
  @stats_ttl_ms 5 * 60_000
  @reserved_segment_dirs MapSet.new(["_ingest"])
  @reserved_volume_root_names MapSet.new([
                                ".sesame-dvr",
                                "events",
                                "exports",
                                "previews",
                                "segments",
                                "tmp"
                              ])
  @stale_camera_root_archive_files MapSet.new([".segment_index.term", "index.m3u8"])
  @legacy_epoch_init_regex ~r/^init-\d+\.mp4$/
  @legacy_media_extensions MapSet.new([".m4s"])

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
    started_at = DateTime.utc_now()
    started_monotonic_ms = System.monotonic_time(:millisecond)
    collected = collect(config)

    {deleted_entries, failed_entries} =
      collected.entries
      |> Enum.map(&delete_entry/1)
      |> Enum.split_with(fn
        {:ok, _entry} -> true
        {:error, _entry} -> false
      end)

    deleted_entries = Enum.map(deleted_entries, fn {:ok, entry} -> entry end)
    failed_entries = Enum.map(failed_entries, fn {:error, entry} -> entry end)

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
      |> Map.put(:failed, Enum.map(failed_entries, &failed_entry/1))
      |> Map.put(:stale, false)
      |> Map.put(:refreshing, false)

    put_cached_stats(key, stats)
    stats
  end

  def clear_cache do
    table = ensure_table()
    :ets.delete(table, :stats)
    :ets.match_delete(table, {{:inflight, :_}, :_})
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
      |> Kernel.++(legacy_volume_root_archive_entries(config, active_names))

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
    directory_entries = Enum.filter(entries, &(&1.entry_type == :directory))
    file_entries = Enum.filter(entries, &(&1.entry_type == :file))

    %{
      status: "ready",
      scannedAt: DateTime.to_iso8601(started_at),
      scanDurationMs: max(System.monotonic_time(:millisecond) - started_monotonic_ms, 0),
      ttlMs: @stats_ttl_ms,
      stale: false,
      refreshing: false,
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
      fileCount: length(file_entries),
      archiveFileCount: count_entry_type(archive_entries, :file),
      previewFileCount: count_entry_type(preview_entries, :file),
      archiveRoot: collected.archive_root,
      archiveRoots: collected.archive_roots,
      previewRoot: collected.preview_root,
      archiveNames: names(archive_entries),
      previewNames: names(preview_entries)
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
      fileCount: 0,
      archiveFileCount: 0,
      previewFileCount: 0,
      archiveRoot: ArchiveStorage.segments_root(config),
      archiveRoots: archive_roots(config),
      previewRoot: Config.previews_root(config),
      archiveNames: [],
      previewNames: []
    }
  end

  defp orphan_entries(root, active_names, kind) do
    expanded_root = Path.expand(root)

    case File.ls(expanded_root) do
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
      referenced_init_files = referenced_init_files(camera_path)
      has_legacy_media? = legacy_media_segments?(camera_path)

      camera_path
      |> safe_ls()
      |> Enum.sort()
      |> Enum.flat_map(fn name ->
        path = Path.join(camera_path, name)

        case loose_archive_file_reason(name, path, referenced_init_files, has_legacy_media?) do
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

  defp legacy_volume_root_archive_entries(%Config{} = config, active_names) do
    config
    |> volume_roots()
    |> Enum.flat_map(fn root ->
      expanded_root = Path.expand(root)

      expanded_root
      |> safe_ls()
      |> Enum.sort()
      |> Enum.flat_map(fn name ->
        path = Path.join(expanded_root, name)

        cond do
          reserved_volume_root_name?(name) ->
            []

          not safe_child_dir?(expanded_root, path) ->
            []

          not legacy_volume_root_archive_dir?(name, path, active_names) ->
            []

          true ->
            [
              entry_for_path(
                :archive,
                name,
                path,
                :directory,
                directory_size_bytes(path),
                :legacy_volume_root_archive_dir
              )
            ]
        end
      end)
    end)
  end

  defp safe_child_dir?(root, path) do
    expanded = Path.expand(path)

    File.dir?(expanded) and Path.dirname(expanded) == root and
      Path.basename(expanded) not in [".", ".."]
  end

  defp safe_child_file?(root, path) do
    expanded = Path.expand(path)

    File.regular?(expanded) and Path.dirname(expanded) == root and
      Path.basename(expanded) not in [".", ".."]
  end

  defp reserved_name?(:archive, name), do: MapSet.member?(@reserved_segment_dirs, name)
  defp reserved_name?(_kind, _name), do: false

  defp reserved_volume_root_name?(name), do: MapSet.member?(@reserved_volume_root_names, name)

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
      File.regular?(path) ->
        file_size_bytes(path)

      File.dir?(path) ->
        path
        |> safe_ls()
        |> Enum.reduce(0, fn name, acc -> acc + recursive_file_size(Path.join(path, name)) end)

      true ->
        0
    end
  end

  defp safe_ls(path) do
    case File.ls(path) do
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

  defp remove_entry(%{path: path}), do: remove_dir(path)

  defp remove_dir(path) do
    case System.cmd("rm", ["-rf", "--", path], stderr_to_stdout: true) do
      {_output, 0} ->
        if File.exists?(path), do: {:error, :still_exists}, else: :ok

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
      kind: entry.kind,
      entryType: entry.entry_type,
      name: entry.name,
      path: entry.path,
      bytes: entry.bytes,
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

  defp inflight?(key), do: :ets.member(ensure_table(), {:inflight, key})

  defp put_inflight_metadata(stats, key) do
    Map.merge(stats, inflight_metadata(key))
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
    |> Enum.filter(fn {_camera_name, path} -> File.dir?(path) end)
  end

  defp loose_archive_file_reason(name, path, referenced_init_files, has_legacy_media?) do
    cond do
      not File.regular?(path) ->
        nil

      MapSet.member?(@stale_camera_root_archive_files, name) ->
        :stale_camera_root_archive_file

      name == ArchiveStorage.legacy_init_map_filename() and not has_legacy_media? ->
        :orphan_legacy_init_map

      String.match?(name, @legacy_epoch_init_regex) and file_size_bytes(path) == 0 ->
        :empty_legacy_epoch_init

      String.match?(name, @legacy_epoch_init_regex) and
          not MapSet.member?(referenced_init_files, name) ->
        :unreferenced_legacy_epoch_init

      true ->
        nil
    end
  end

  defp referenced_init_files(camera_path) do
    path = Path.join(camera_path, ArchiveStorage.legacy_init_map_filename())

    with {:ok, contents} <- File.read(path),
         {:ok, decoded} <- Jason.decode(contents),
         ranges when is_list(ranges) <- decoded do
      ranges
      |> Enum.flat_map(fn
        %{"init" => init} when is_binary(init) -> [init]
        %{init: init} when is_binary(init) -> [init]
        _other -> []
      end)
      |> MapSet.new()
    else
      _other -> MapSet.new()
    end
  end

  defp legacy_media_segments?(camera_path) do
    legacy_media_segments?(camera_path, 0)
  end

  defp legacy_media_segments?(_path, depth) when depth > 6, do: false

  defp legacy_media_segments?(path, depth) do
    cond do
      File.regular?(path) ->
        path
        |> Path.extname()
        |> then(&MapSet.member?(@legacy_media_extensions, &1))

      File.dir?(path) ->
        path
        |> safe_ls()
        |> Enum.any?(&legacy_media_segments?(Path.join(path, &1), depth + 1))

      true ->
        false
    end
  end

  defp legacy_volume_root_archive_dir?(name, path, active_names) do
    MapSet.member?(active_names, name) or legacy_media_segments?(path)
  end

  defp file_size_bytes(path) do
    case File.stat(path) do
      {:ok, stat} -> stat.size
      {:error, _reason} -> 0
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
