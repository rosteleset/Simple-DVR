defmodule SesameDvr.Archive.Orphans do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Storage.ArchiveStorage

  @table __MODULE__.State
  @stats_ttl_ms 5 * 60_000
  @reserved_segment_dirs MapSet.new(["_ingest"])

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
        |> Map.put(:refreshing, inflight?(key))

      cache_for_key?(cached, key) ->
        refreshing? =
          if auto_refresh?, do: start_background_scan(config, key), else: inflight?(key)

        cached.stats
        |> Map.put(:stale, true)
        |> Map.put(:refreshing, refreshing?)

      true ->
        refreshing? =
          if auto_refresh?, do: start_background_scan(config, key), else: inflight?(key)

        config
        |> pending_stats()
        |> Map.put(:refreshing, refreshing?)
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
      |> Map.put(:deletedDirectoryCount, length(deleted_entries))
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

    archive_entries =
      config
      |> ArchiveStorage.segments_root()
      |> orphan_entries(active_names, :archive)

    preview_entries =
      config
      |> Config.previews_root()
      |> orphan_entries(active_names, :preview)

    %{
      entries: archive_entries ++ preview_entries,
      archive_root: ArchiveStorage.segments_root(config),
      preview_root: Config.previews_root(config)
    }
  end

  defp build_stats(%Config{} = config, collected, started_at, started_monotonic_ms) do
    entries = collected.entries
    archive_entries = Enum.filter(entries, &(&1.kind == :archive))
    preview_entries = Enum.filter(entries, &(&1.kind == :preview))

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
      directoryCount: length(entries),
      archiveDirectoryCount: length(archive_entries),
      previewDirectoryCount: length(preview_entries),
      archiveRoot: collected.archive_root,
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
      directoryCount: 0,
      archiveDirectoryCount: 0,
      previewDirectoryCount: 0,
      archiveRoot: ArchiveStorage.segments_root(config),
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
      %{kind: kind, name: name, path: path, bytes: directory_size_bytes(path)}
    else
      nil
    end
  end

  defp safe_child_dir?(root, path) do
    expanded = Path.expand(path)

    File.dir?(expanded) and Path.dirname(expanded) == root and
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
      File.regular?(path) ->
        case File.stat(path) do
          {:ok, stat} -> stat.size
          {:error, _reason} -> 0
        end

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
    case remove_dir(entry.path) do
      :ok -> {:ok, entry}
      {:error, reason} -> {:error, Map.put(entry, :error, inspect(reason))}
    end
  end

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
      name: entry.name,
      path: entry.path,
      bytes: entry.bytes,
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

  defp start_background_scan(config, key) do
    table = ensure_table()

    case :ets.insert_new(table, {{:inflight, key}, System.monotonic_time(:millisecond)}) do
      true ->
        case Task.start(fn ->
               try do
                 put_cached_stats(key, scan(config))
               after
                 :ets.delete(table, {:inflight, key})
               end
             end) do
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

  defp inflight?(key), do: :ets.member(ensure_table(), {:inflight, key})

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
      config.cameras |> Enum.map(& &1.name) |> Enum.sort()
    }
  end

  defp ensure_table do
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
