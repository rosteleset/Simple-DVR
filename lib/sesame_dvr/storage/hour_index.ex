defmodule SesameDvr.Storage.HourIndex do
  @moduledoc false

  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.HourIndexHidx
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @filename ".hour_index.term"
  @filename_prefix ".hour_index."
  @filename_suffix ".term"
  @framed_magic <<"SESAME_DVR_HOUR_INDEX_V2", 0>>
  @framed_magic_bytes byte_size(@framed_magic)
  @framed_prefix_bytes @framed_magic_bytes + 4
  @default_progress_interval_ms 5_000
  @fingerprint_sample_limit 3
  # Segment registration writes through the actual-index path, but this legacy
  # writer cache is kept for fallback callers that still touch term HourIndex.
  @writer_cache_key {__MODULE__, :writer_cache}
  @writer_cache_ttl_ms 2 * 60 * 60 * 1_000
  @writer_cache_max_entries 512

  def filename, do: @filename

  def filename(opts) when is_list(opts),
    do: filename_for_writer_id(Keyword.get(opts, :hour_index_writer_id))

  def path(hour_path) when is_binary(hour_path), do: Path.join(hour_path, @filename)

  def path(hour_path, opts) when is_binary(hour_path) and is_list(opts) do
    Path.join(hour_path, filename(opts))
  end

  def hidx_path(hour_path, opts \\ []) when is_binary(hour_path) and is_list(opts) do
    hour_path
    |> path(opts)
    |> HourIndexHidx.path_for_term_path()
  end

  def invalidate_writer_cache(hour_path, opts \\ [])
      when is_binary(hour_path) and is_list(opts) do
    term_path = path(hour_path, opts)
    hidx_path = HourIndexHidx.path_for_term_path(term_path)

    drop_cached_writer_index(term_path, opts)
    drop_cached_writer_index(hidx_path, opts)
    HourIndexHidx.invalidate_cache(hidx_path)

    :ok
  end

  def paths(hour_path) when is_binary(hour_path), do: index_paths(hour_path)

  def writer_id_for_volume(volume), do: IndexNaming.writer_id_for_volume(volume)

  def load(hour_path, opts \\ []) when is_binary(hour_path) do
    if legacy_hour_index_read_allowed?(opts) do
      note_actual_index_legacy_direct_read(opts)

      if Keyword.get(opts, :load_writer_only, false) do
        # Writer-only load is the segment-close hot path for one concrete writer
        # id. The unchecked candidate list intentionally contains both the modern
        # .hidx file and its legacy .term sibling so old deployments can be
        # migrated on first write. Once .hidx loads successfully, though, reading
        # the missing legacy sibling only creates one ENOENT per segment. Stop on
        # the first successful candidate and keep the legacy read only as a
        # fallback.
        hour_path
        |> writer_only_index_paths(opts)
        |> load_first_writer_index(opts)
        |> case do
          {:ok, index} ->
            hour_path
            |> normalize_loaded_index(index, opts)
            |> maybe_repair_missing_generation(hour_path, opts)

          :error ->
            :error
        end
      else
        hour_path
        |> index_paths(opts)
        |> Enum.flat_map(fn index_path ->
          case load_index_path(index_path, opts) do
            {:ok, index} -> [{index_path, index}]
            :error -> []
          end
        end)
        |> case do
          [] ->
            :error

          [{_path, index}] ->
            hour_path
            |> normalize_loaded_index(index, opts)
            |> maybe_repair_missing_generation(hour_path, opts)

          loaded_indexes ->
            with {:ok, index} <- merge_loaded_indexes(hour_path, loaded_indexes, opts) do
              maybe_repair_missing_generation(index, hour_path, opts)
            end
        end
      end
    else
      :error
    end
  end

  def load_summary(hour_path, opts \\ []) when is_binary(hour_path) do
    if legacy_hour_index_read_allowed?(opts) do
      index_paths = index_paths(hour_path, opts)

      cond do
        index_paths == [] ->
          :error

        needs_full_index_merge_for_summary?(index_paths, opts) ->
          load_summary_from_full_index(hour_path, opts)

        true ->
          index_paths
          |> Enum.flat_map(fn index_path ->
            case load_summary_index_path(index_path, opts) do
              {:ok, index} -> [{index_path, index}]
              :error -> []
            end
          end)
          |> case do
            [] ->
              load_summary_from_full_index(hour_path, opts)

            [{_path, index}] ->
              if valid_generation?(index),
                do: {:ok, index},
                else: load_summary_from_full_index(hour_path, opts)

            _loaded_summaries ->
              load_summary_from_full_index(hour_path, opts)
          end
      end
    else
      :error
    end
  end

  def repair_summary_from_segments(hour_path, opts \\ []) when is_binary(hour_path) do
    with {:ok, %{segments: segments} = index} when is_list(segments) <- load(hour_path, opts) do
      repaired = put_computed_summary(index, opts)

      with :ok <- maybe_save_repaired_summary(hour_path, index, repaired, opts) do
        {:ok, summary_index(repaired)}
      end
    else
      _other -> :error
    end
  end

  def save(hour_path, index, opts \\ []) when is_binary(hour_path) and is_map(index) do
    unless legacy_hour_index_write_allowed?(opts) do
      {:error, :legacy_hour_index_write_disabled}
    else
      index = Map.put(index, :version, @version)
      index_path = path(hour_path, opts)
      hidx_path = HourIndexHidx.path_for_term_path(index_path)
      reason = Keyword.get(opts, :hour_index_hidx_rewrite_reason, :save)
      legacy_term_exists? =
        RawFileIO.exists?(index_path, hour_io_opts(opts, :hour_index_legacy_term_exists))

      with :ok <- IndexWriteBudget.charge(opts, :hour_index, hidx_estimated_bytes(index)),
           :ok <- HourIndexHidx.rewrite(hidx_path, index, opts, reason) do
        maybe_cache_writer_index(hidx_path, index, opts)
        maybe_cache_loaded_index(hour_path, index, opts)
        maybe_enqueue_legacy_term_delete(index_path, legacy_term_exists?)
        :ok
      end
    end
  end

  defp filename_for_writer_id(nil), do: @filename
  defp filename_for_writer_id(""), do: @filename

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp hidx_estimated_bytes(%{segments: segments}) when is_list(segments) do
    8_192 +
      Enum.reduce(segments, 256, fn segment, acc ->
        acc + 128 + byte_size(Map.get(segment, :filename, ""))
      end)
  end

  defp hidx_estimated_bytes(_index), do: 8_192

  defp hidx_append_estimated_bytes(segments) when is_list(segments) do
    Enum.reduce(segments, 128, fn segment, acc ->
      acc + 128 + byte_size(Map.get(segment, :filename, ""))
    end)
  end

  defp hidx_prefix_trim_estimated_bytes, do: 128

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

  defp index_paths(hour_path, opts) do
    cond do
      is_list(Keyword.get(opts, :hour_index_paths)) ->
        opts
        |> Keyword.fetch!(:hour_index_paths)
        |> exact_index_paths(hour_path)

      Keyword.get(opts, :load_writer_only, false) ->
        writer_only_index_paths(hour_path, opts)

      true ->
        index_paths(hour_path)
    end
  end

  defp writer_only_index_paths(hour_path, opts) do
    # Writer-only load is the segment-close hot path. Return deterministic hidx
    # and legacy candidates without exists?/regular? probes so the process-local
    # writer cache can satisfy the common case before any filesystem touch. On a
    # cache miss/first write, the real open/read ENOENT remains authoritative.
    [path(hour_path, opts)]
    |> exact_index_paths_unchecked(hour_path)
  end

  defp exact_index_paths_unchecked(paths, hour_path) when is_list(paths) do
    hour_path = Path.expand(hour_path)

    paths
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&Path.expand/1)
    |> Enum.flat_map(&with_hidx_sibling_unchecked/1)
    |> Enum.filter(&(Path.dirname(&1) == hour_path))
    |> Enum.filter(&hour_index_path?/1)
    |> Enum.uniq()
  end

  defp exact_index_paths(paths, hour_path) when is_list(paths) do
    hour_path = Path.expand(hour_path)

    paths
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&Path.expand/1)
    |> Enum.flat_map(&with_hidx_sibling/1)
    |> Enum.filter(&(Path.dirname(&1) == hour_path))
    |> Enum.filter(&hour_index_path?/1)
    |> prefer_hidx_paths()
    |> Enum.filter(&existing_index_path?/1)
    |> Enum.uniq()
  end

  # Hour-index disk IO rides the archive_index_hour lane (scheduler + native gateway).
  # Callers that carry :io_lane/:io_volume (the ingest fallback injects them in
  # file_contract) keep theirs; everyone else gets the default lane with {:path, ...}
  # volume attribution.
  defp hour_io_opts(opts, source) do
    opts
    |> Keyword.take([:io_lane, :io_volume])
    |> Keyword.put_new(:io_lane, :archive_index_hour)
    |> Keyword.put(:source, source)
  end

  defp existing_index_path?(path),
    do: RawFileIO.regular?(path, hour_io_opts([], :hour_index_existing_index_path))

  defp index_paths(hour_path) do
    hour_path
    |> safe_ls()
    |> Enum.map(&Path.join(hour_path, &1))
    |> Enum.filter(&hour_index_path?/1)
    |> prefer_hidx_paths()
    |> Enum.sort_by(&index_path_sort_key/1)
  end

  defp with_hidx_sibling(path) do
    hidx_path = HourIndexHidx.path_for_term_path(path)

    cond do
      HourIndexHidx.hidx_path?(path) ->
        [path]

      RawFileIO.exists?(hidx_path, source: :hour_index_hidx_sibling_exists) ->
        [hidx_path, path]

      true ->
        [path]
    end
  end

  defp with_hidx_sibling_unchecked(path) do
    hidx_path = HourIndexHidx.path_for_term_path(path)

    cond do
      HourIndexHidx.hidx_path?(path) -> [path]
      hidx_path == path -> [path]
      true -> [hidx_path, path]
    end
  end

  defp prefer_hidx_paths(paths) do
    paths
    |> Enum.group_by(&logical_index_path_key/1)
    |> Enum.flat_map(fn {_key, group} ->
      case Enum.filter(group, &HourIndexHidx.hidx_path?/1) do
        [] -> group
        hidx_paths -> hidx_paths
      end
    end)
  end

  defp logical_index_path_key(path) do
    if HourIndexHidx.hidx_path?(path) do
      String.replace_suffix(path, HourIndexHidx.extension(), @filename_suffix)
    else
      path
    end
  end

  defp hour_index_path?(path) do
    hour_index_term_path?(path) or hour_index_hidx_path?(path)
  end

  defp hour_index_term_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp hour_index_hidx_path?(path) do
    name = Path.basename(path)

    name == String.replace_suffix(@filename, @filename_suffix, HourIndexHidx.extension()) or
      (String.starts_with?(name, @filename_prefix) and
         String.ends_with?(name, HourIndexHidx.extension()))
  end

  defp index_path_sort_key(path) do
    path
    |> logical_index_path_key()
    |> Path.basename()
    |> case do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp load_first_writer_index([], _opts), do: :error

  defp load_first_writer_index([index_path | rest], opts) do
    case load_index_path(index_path, opts) do
      {:ok, index} -> {:ok, index}
      :error -> load_first_writer_index(rest, opts)
    end
  end

  defp load_index_path(index_path, opts \\ []) do
    case cached_writer_index(index_path, opts) do
      {:ok, index} -> {:ok, index}
      :miss -> load_index_path_from_disk(index_path, opts)
    end
  end

  defp load_index_path_from_disk(index_path, opts) do
    if HourIndexHidx.hidx_path?(index_path) do
      case HourIndexHidx.load(index_path, opts) do
        {:ok, index} ->
          maybe_cache_writer_index(index_path, index, opts)
          {:ok, index}

        :error ->
          :error
      end
    else
      with {:ok, body} <- RawFileIO.read(index_path, hour_io_opts(opts, :hour_index_term_load)),
           {:ok, index} <- decode(body),
           :ok <- validate(index) do
        index = hydrate_loaded_summary(index, opts)
        maybe_migrate_legacy_term_to_hidx(index_path, index, opts)
        maybe_cache_writer_index(index_path, index, opts)
        {:ok, index}
      else
        _other -> :error
      end
    end
  end

  defp load_summary_index_path(index_path, opts) do
    if HourIndexHidx.hidx_path?(index_path) do
      HourIndexHidx.load_summary(index_path, opts)
    else
      case load_framed_summary(index_path, opts) do
        {:ok, index} -> {:ok, index}
        :legacy -> load_summary_index_path_from_full_term(index_path, opts)
        :error -> :error
      end
    end
  end

  defp load_summary_index_path_from_full_term(index_path, opts) do
    with {:ok, body} <-
           RawFileIO.read(index_path, hour_io_opts(opts, :hour_index_term_summary_load)),
         {:ok, index} <- decode_legacy_term(body),
         :ok <- validate(index) do
      index = hydrate_loaded_summary(index, opts)
      maybe_migrate_legacy_term_to_hidx(index_path, index, opts)
      {:ok, summary_index(index)}
    else
      _other -> :error
    end
  end

  defp maybe_migrate_legacy_term_to_hidx(index_path, index, opts) do
    if legacy_migration_allowed?(opts) do
      hidx_path = HourIndexHidx.path_for_term_path(index_path)
      reason = Keyword.get(opts, :hour_index_hidx_rewrite_reason, :legacyTermReadMigration)

      with :ok <- IndexWriteBudget.charge(opts, :hour_index, hidx_estimated_bytes(index)),
           :ok <- HourIndexHidx.rewrite(hidx_path, index, opts, reason) do
        maybe_cache_writer_index(hidx_path, index, opts)
        maybe_cache_loaded_index(Path.dirname(index_path), index, opts)
        maybe_enqueue_legacy_term_delete(index_path, true)
      end
    end

    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp legacy_migration_allowed?(opts) do
    Keyword.get(opts, :write, true) != false and
      not Keyword.get(opts, :read_only_indexes, false)
  end

  defp load_framed_summary(index_path, opts) do
    # Two laned partial reads replace the raw :file.open/:file.read pair: same
    # prefix-only IO profile, but visible to the scheduler and the native gateway.
    case RawFileIO.read_range(
           index_path,
           0,
           @framed_prefix_bytes,
           hour_io_opts(opts, :hour_index_framed_prefix)
         ) do
      {:ok,
       <<magic::binary-size(@framed_magic_bytes), header_bytes::unsigned-big-integer-size(32)>>}
      when magic == @framed_magic ->
        load_framed_summary_header(index_path, header_bytes, opts)

      {:ok, _other} ->
        :legacy

      {:error, :short_read} ->
        :legacy

      {:error, _reason} ->
        :error
    end
  end

  defp load_framed_summary_header(_index_path, header_bytes, _opts)
       when not is_integer(header_bytes) or header_bytes <= 0,
       do: :error

  defp load_framed_summary_header(index_path, header_bytes, opts) do
    case RawFileIO.read_range(
           index_path,
           @framed_prefix_bytes,
           header_bytes,
           hour_io_opts(opts, :hour_index_framed_header)
         ) do
      {:ok, header_payload} ->
        with {:ok, index} <- decode_legacy_term(header_payload),
             :ok <- validate_summary(index) do
          {:ok, index}
        else
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp load_summary_from_full_index(hour_path, opts) do
    case load(hour_path, opts) do
      {:ok, index} -> {:ok, summary_index(index)}
      :error -> :error
    end
  end

  defp needs_full_index_merge_for_summary?(index_paths, opts) do
    not Keyword.get(opts, :load_writer_only, false) and length(index_paths) > 1
  end

  defp hydrate_loaded_summary(%{summary: summary} = index, _opts) when is_map(summary), do: index

  defp hydrate_loaded_summary(%{segments: segments} = index, opts) when is_list(segments),
    do: put_computed_summary(index, opts)

  defp hydrate_loaded_summary(index, _opts), do: index

  defp put_computed_summary(%{segments: segments} = index, opts) when is_list(segments) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    hour_key = Map.get(index, :hour_key)
    ranges = ranges_for_segments(hour_key, segments, segment_duration)
    Map.put(index, :summary, summary(segments, ranges))
  end

  defp maybe_save_repaired_summary(hour_path, _index, repaired, opts) do
    if Keyword.get(opts, :write, true) == false or Keyword.get(opts, :read_only_indexes, false) do
      :ok
    else
      opts = Keyword.put_new(opts, :hour_index_hidx_rewrite_reason, :repairSummary)
      save(hour_path, repaired, opts)
    end
  end

  defp cached_writer_index(index_path, opts) do
    if writer_cache_enabled?(opts) do
      now = System.monotonic_time(:millisecond)
      ttl_ms = writer_cache_ttl_ms(opts)
      cache = writer_cache()

      case Map.get(cache, index_path) do
        %{index: index, cached_at_ms: cached_at_ms}
        when is_integer(cached_at_ms) and now - cached_at_ms <= ttl_ms ->
          if valid_generation?(index) do
            {:ok, index}
          else
            Process.put(@writer_cache_key, Map.delete(cache, index_path))
            :miss
          end

        nil ->
          :miss

        _expired ->
          Process.put(@writer_cache_key, Map.delete(cache, index_path))
          :miss
      end
    else
      :miss
    end
  end

  defp maybe_cache_writer_index(index_path, index, opts) do
    if writer_cache_enabled?(opts) and valid_generation?(index) do
      now = System.monotonic_time(:millisecond)

      cache =
        writer_cache()
        |> Map.put(index_path, %{index: index, cached_at_ms: now})
        |> prune_writer_cache(now, writer_cache_ttl_ms(opts), writer_cache_max_entries(opts))

      Process.put(@writer_cache_key, cache)
    end
  end

  defp maybe_cache_loaded_index(hour_path, index, opts) do
    if Keyword.get(opts, :cache_loaded_index, false) do
      cache_volume_id =
        Keyword.get(opts, :hour_index_cache_volume_id) || Keyword.get(opts, :hour_index_writer_id)

      case cache_volume_id do
        volume_id when is_binary(volume_id) and volume_id != "" ->
          HourIndexCache.put_loaded(volume_id, hour_path, Map.get(index, :generation), index)

        _other ->
          :ok
      end
    else
      :ok
    end
  end

  defp drop_cached_writer_index(index_path, opts) do
    if writer_cache_enabled?(opts) do
      Process.put(@writer_cache_key, Map.delete(writer_cache(), index_path))
    end
  end

  defp writer_cache_enabled?(opts) do
    Keyword.get(opts, :cache_loaded_index, false) == true
  end

  defp writer_cache do
    case Process.get(@writer_cache_key) do
      cache when is_map(cache) -> cache
      _other -> %{}
    end
  end

  defp writer_cache_ttl_ms(opts) do
    case Keyword.get(opts, :cache_loaded_index_ttl_ms, @writer_cache_ttl_ms) do
      ttl_ms when is_integer(ttl_ms) and ttl_ms > 0 -> ttl_ms
      _other -> @writer_cache_ttl_ms
    end
  end

  defp writer_cache_max_entries(opts) do
    case Keyword.get(opts, :cache_loaded_index_max_entries, @writer_cache_max_entries) do
      max_entries when is_integer(max_entries) and max_entries > 0 -> max_entries
      _other -> @writer_cache_max_entries
    end
  end

  defp prune_writer_cache(cache, now, ttl_ms, max_entries) do
    cache =
      Map.reject(cache, fn {_path, %{cached_at_ms: cached_at_ms}} ->
        not is_integer(cached_at_ms) or now - cached_at_ms > ttl_ms
      end)

    if map_size(cache) <= max_entries do
      cache
    else
      cache
      |> Enum.sort_by(fn {_path, %{cached_at_ms: cached_at_ms}} -> cached_at_ms end, :desc)
      |> Enum.take(max_entries)
      |> Map.new()
    end
  end

  defp merge_loaded_indexes(hour_path, loaded_indexes, opts) do
    indexes =
      loaded_indexes
      |> Enum.map(fn {_path, index} -> index end)
      |> compatible_indexes()

    case indexes do
      [] ->
        :error

      [index] ->
        {:ok, index}

      indexes ->
        {:ok, merge_indexes(hour_path, indexes, opts)}
    end
  end

  defp maybe_repair_missing_generation(index, _hour_path, _opts) when not is_map(index),
    do: {:ok, index}

  defp maybe_repair_missing_generation(%{generation: generation} = index, _hour_path, _opts)
       when is_integer(generation),
       do: {:ok, index}

  defp maybe_repair_missing_generation(index, hour_path, opts) do
    if read_repair_missing_generation?(opts) do
      repaired = Map.put(index, :generation, generation_now())

      opts =
        opts
        |> Keyword.put_new(:hour_index_hidx_rewrite_reason, :repairMissingGeneration)
        |> Keyword.put(:cache_loaded_index, false)

      case save(hour_path, repaired, opts) do
        :ok -> {:ok, repaired}
        {:error, _reason} -> {:ok, index}
        :error -> {:ok, index}
      end
    else
      {:ok, index}
    end
  end

  defp read_repair_missing_generation?(opts) do
    Keyword.get(opts, :read_repair_missing_generation, true) and not read_only?(opts)
  end

  defp valid_generation?(%{generation: generation}) when is_integer(generation), do: true
  defp valid_generation?(_index), do: false

  defp normalize_loaded_index(hour_path, %{segments: segments} = index, opts)
       when is_list(segments) do
    segments = reject_deleted_filenames(segments, deleted_filenames(index))

    existing_segments =
      if Keyword.get(opts, :validate_loaded_segments, true) do
        existing_segments(segments, hour_path)
      else
        segments
      end

    if length(existing_segments) == length(segments) and is_map(Map.get(index, :summary)) do
      index
    else
      segment_duration = Keyword.get(opts, :segment_duration, 4)
      ranges = ranges_for_segments(Map.get(index, :hour_key), existing_segments, segment_duration)

      index
      |> Map.put(:version, @version)
      |> Map.put(:layout, layout_for_segments(existing_segments))
      |> Map.put(:generation, index_generation(index))
      |> Map.put(:folder_fingerprint, folder_fingerprint(hour_path, existing_segments, opts))
      |> Map.put(:summary, summary(existing_segments, ranges))
      |> Map.put(:segments, existing_segments)
    end
  end

  defp normalize_loaded_index(_hour_path, index, _opts), do: index

  defp summary_index(index) when is_map(index) do
    index
    |> Map.take([
      :version,
      :camera,
      :hour_key,
      :layout,
      :generation,
      :created_at_unix,
      :updated_at_unix,
      :folder_fingerprint,
      :summary,
      :deleted_filenames
    ])
    |> Map.put(:version, @version)
  end

  defp deleted_filenames(indexes) when is_list(indexes) do
    Enum.reduce(indexes, MapSet.new(), fn index, acc ->
      MapSet.union(acc, deleted_filenames(index))
    end)
  end

  defp deleted_filenames(%{deleted_filenames: filenames}) when is_list(filenames) do
    filenames
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp deleted_filenames(%{deleted_filenames: %MapSet{} = filenames}), do: filenames
  defp deleted_filenames(_index), do: MapSet.new()

  defp reject_deleted_filenames(segments, deleted) when is_list(segments) do
    if MapSet.size(deleted) == 0 do
      segments
    else
      Enum.reject(segments, &MapSet.member?(deleted, Map.get(&1, :filename)))
    end
  end

  defp compatible_indexes(indexes) do
    case Enum.sort_by(indexes, &index_generation/1, :desc) do
      [%{camera: camera, hour_key: hour_key} | _rest] = sorted ->
        Enum.filter(sorted, fn
          %{camera: ^camera, hour_key: ^hour_key} -> true
          _other -> false
        end)

      _other ->
        []
    end
  end

  defp merge_indexes(hour_path, indexes, opts) do
    base = Enum.max_by(indexes, &index_generation/1)
    deleted = deleted_filenames(indexes)

    # Retention shard indexes are tombstones. They must subtract from ingest
    # shard indexes instead of contributing an empty segment list.
    segments =
      indexes
      |> Enum.flat_map(fn index -> Map.get(index, :segments, []) end)
      |> merge_index_segments()
      |> reject_deleted_filenames(deleted)
      |> maybe_validate_existing_segments(hour_path, opts)

    segment_duration = Keyword.get(opts, :segment_duration, 4)
    ranges = ranges_for_segments(base.hour_key, segments, segment_duration)

    base
    |> Map.put(:version, @version)
    |> Map.put(:layout, layout_for_segments(segments))
    |> Map.put(:generation, max_generation(indexes))
    |> Map.put(:created_at_unix, min_created_at(indexes))
    |> Map.put(:updated_at_unix, max_updated_at(indexes))
    |> Map.put(:folder_fingerprint, folder_fingerprint(hour_path, segments, opts))
    |> Map.put(:summary, summary(segments, ranges))
    |> Map.put(:segments, segments)
    |> Map.put(:deleted_filenames, deleted |> MapSet.to_list() |> Enum.sort())
  end

  defp merge_index_segments(segments) do
    segments
    |> Enum.filter(&valid_segment?/1)
    |> Enum.reduce(%{}, fn segment, acc ->
      Map.update(acc, segment.filename, segment, &richer_segment(&1, segment))
    end)
    |> Map.values()
    |> Enum.sort_by(&segment_sort_key/1)
  end

  defp valid_segment?(%{filename: filename, unix: unix})
       when is_binary(filename) and is_integer(unix),
       do: true

  defp valid_segment?(_segment), do: false

  defp richer_segment(left, right) do
    if segment_metadata_score(right) > segment_metadata_score(left), do: right, else: left
  end

  defp segment_metadata_score(segment) do
    map_size(segment) +
      if(Map.get(segment, :duration_exact) == true, do: 4, else: 0) +
      if(Map.get(segment, :duration_from_wall_clock) == true, do: 1, else: 0) +
      if(
        Map.has_key?(segment, :init_byterange) and
          Map.has_key?(segment, :segment_byterange),
        do: 4,
        else: 0
      ) +
      if(Map.has_key?(segment, :codecs), do: 2, else: 0) +
      if(Map.has_key?(segment, :source_timing), do: 1, else: 0)
  end

  defp existing_segments(segments, hour_path) do
    Enum.filter(segments, fn %{filename: filename} ->
      RawFileIO.regular?(
        Path.join(hour_path, filename),
        hour_io_opts([], :hour_index_validate_loaded_segment)
      )
    end)
  end

  defp maybe_validate_existing_segments(segments, hour_path, opts) do
    if Keyword.get(opts, :validate_loaded_segments, true) do
      existing_segments(segments, hour_path)
    else
      segments
    end
  end

  defp index_generation(%{generation: generation}) when is_integer(generation), do: generation

  defp index_generation(%{updated_at_unix: updated_at}) when is_integer(updated_at),
    do: updated_at

  defp index_generation(_index), do: 0

  defp max_generation(indexes),
    do: indexes |> Enum.map(&index_generation/1) |> Enum.max(fn -> 0 end)

  defp min_created_at(indexes) do
    indexes
    |> Enum.map(&Map.get(&1, :created_at_unix))
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> System.system_time(:second) end)
  end

  defp max_updated_at(indexes) do
    indexes
    |> Enum.map(&Map.get(&1, :updated_at_unix))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> System.system_time(:second) end)
  end

  def ensure(camera, hour_key, hour_path, opts \\ []) do
    if legacy_hour_index_read_allowed?(opts) do
      case load(hour_path, opts) do
        {:ok, index} ->
          if force_rebuild?(opts) or stale?(hour_path, index) do
            ensure_rebuild(camera, hour_key, hour_path, opts)
          else
            {:ok, index}
          end

        :error ->
          opts = Keyword.put(opts, :quarantine_invalid_term, true)
          ensure_rebuild(camera, hour_key, hour_path, opts)
      end
    else
      :error
    end
  end

  def ensure_summary(camera, hour_key, hour_path, opts \\ []) do
    if legacy_hour_index_read_allowed?(opts) do
      case load_summary(hour_path, opts) do
        {:ok, index} ->
          if force_rebuild?(opts) or stale?(hour_path, index) do
            ensure_summary_rebuild(camera, hour_key, hour_path, opts)
          else
            {:ok, index}
          end

        :error ->
          opts = Keyword.put(opts, :quarantine_invalid_term, true)
          ensure_summary_rebuild(camera, hour_key, hour_path, opts)
      end
    else
      :error
    end
  end

  defp ensure_rebuild(camera, hour_key, hour_path, opts) do
    if read_only?(opts) do
      {:ok, build_index(camera, hour_key, hour_path, opts)}
    else
      rebuild(camera, hour_key, hour_path, opts)
    end
  end

  defp ensure_summary_rebuild(camera, hour_key, hour_path, opts) do
    if read_only?(opts) do
      {:ok, camera |> build_index(hour_key, hour_path, opts) |> summary_index()}
    else
      with {:ok, index} <- rebuild(camera, hour_key, hour_path, opts) do
        {:ok, summary_index(index)}
      end
    end
  end

  defp read_only?(opts) do
    Keyword.get(opts, :read_only_indexes, false) or Keyword.get(opts, :write, true) == false
  end

  defp force_rebuild?(opts) do
    Keyword.get(opts, :rebuild_hour_indexes, false) or
      Keyword.get(opts, :force_hour_index_rebuild, false)
  end

  defp legacy_hour_index_read_allowed?(opts) do
    Keyword.get(opts, :actual_index_internal?, false) == true or
      Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_hour_index_read?, false) == true
  end

  defp legacy_hour_index_write_allowed?(opts) do
    Keyword.get(opts, :actual_index_internal?, false) == true or
      Keyword.get(opts, :read_from_actual_index?, true) == false or
      Keyword.get(opts, :legacy_hour_index_write?, false) == true
  end

  def rebuild(camera, hour_key, hour_path, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    unless legacy_hour_index_write_allowed?(opts) do
      {:error, :legacy_hour_index_write_disabled}
    else
      note_actual_index_legacy_direct_write(opts)

      opts = Keyword.put_new(opts, :hour_index_hidx_rewrite_reason, :rebuild)
      index = build_index(camera, hour_key, hour_path, opts)

      with :ok <- maybe_quarantine_invalid_term(hour_path, opts),
           :ok <- save(hour_path, index, opts) do
        {:ok, index}
      end
    end
  end

  def delete_segments(camera, hour_key, hour_path, filenames, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_list(filenames) do
    unless legacy_hour_index_write_allowed?(opts) do
      {:error, :legacy_hour_index_write_disabled}
    else
      filenames =
        filenames
        |> Enum.filter(&is_binary/1)
        |> MapSet.new()

      if MapSet.size(filenames) == 0 do
        load(hour_path, opts)
      else
        case load(hour_path, opts) do
          {:ok, %{segments: existing_segments} = index} when is_list(existing_segments) ->
            case delete_segments_from_existing(existing_segments, filenames) do
              {:unchanged, _segments} ->
                rebuild(camera, hour_key, hour_path, opts)

              {:prefix, segments, deleted_segments} ->
                persist_deleted_segments(
                  camera,
                  hour_key,
                  hour_path,
                  index,
                  segments,
                  opts,
                  {:prefix, deleted_segments}
                )

              {delete_mode, segments} ->
                persist_deleted_segments(
                  camera,
                  hour_key,
                  hour_path,
                  index,
                  segments,
                  opts,
                  delete_mode
                )
            end

          _error ->
            rebuild(camera, hour_key, hour_path, opts)
        end
      end
    end
  end

  def delete_segments_from_index(camera, hour_key, hour_path, index, filenames, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(index) and is_list(filenames) do
    unless legacy_hour_index_write_allowed?(opts) do
      {:error, :legacy_hour_index_write_disabled}
    else
      note_actual_index_legacy_direct_write(opts)

      filenames =
        filenames
        |> Enum.filter(&is_binary/1)
        |> MapSet.new()

      cond do
        MapSet.size(filenames) == 0 ->
          {:ok, index}

        not is_list(Map.get(index, :segments)) ->
          rebuild(camera, hour_key, hour_path, opts)

        true ->
          existing_segments = Map.get(index, :segments)

          case delete_segments_from_existing(existing_segments, filenames) do
            {:unchanged, _segments} ->
              {:ok, index}

            {:prefix, segments, deleted_segments} ->
              persist_deleted_segments(
                camera,
                hour_key,
                hour_path,
                index,
                segments,
                opts,
                {:prefix, deleted_segments}
              )

            {delete_mode, segments} ->
              persist_deleted_segments(
                camera,
                hour_key,
                hour_path,
                index,
                segments,
                opts,
                delete_mode
              )
          end
      end
    end
  end

  def upsert_segment(camera, hour_key, hour_path, segment_attrs, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(segment_attrs) do
    upsert_segments(camera, hour_key, hour_path, [segment_attrs], opts)
  end

  def upsert_segments(camera, hour_key, hour_path, segment_attrs_list, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_list(segment_attrs_list) do
    unless legacy_hour_index_write_allowed?(opts) do
      {:error, :legacy_hour_index_write_disabled}
    else
      note_actual_index_legacy_direct_write(opts)

      with {:ok, segments_to_upsert} <-
             normalize_segment_attrs_list(hour_key, hour_path, segment_attrs_list) do
        if segments_to_upsert == [] do
          {:ok, load_or_build_index(camera, hour_key, hour_path, opts)}
        else
          index =
            if fast_summary_append?(opts) do
              :fast_summary_append
            else
              load_or_build_index(camera, hour_key, hour_path, opts)
            end

          upsert_normalized_segments(camera, hour_key, hour_path, index, segments_to_upsert, opts)
        end
      end
    end
  end

  defp fast_summary_append?(opts) do
    Keyword.get(opts, :fast_summary_append, false) == true and
      Keyword.get(opts, :load_writer_only, false) == true and
      Keyword.get(opts, :write, true) != false and
      Keyword.get(opts, :read_only_indexes, false) != true
  end

  def build(camera, hour_key, hour_path, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    segments = scan_segments(camera, hour_key, hour_path, opts)
    entries = Enum.map(segments, &segment_to_entry(hour_key, &1))
    ranges = RangeBuilder.from_entries(entries, segment_duration)
    now = System.system_time(:second)
    generation = generation_now()

    %{
      version: @version,
      camera: camera,
      hour_key: hour_key,
      layout: layout_for_segments(segments),
      generation: generation,
      created_at_unix: now,
      updated_at_unix: now,
      folder_fingerprint: folder_fingerprint(hour_path, segments, opts),
      summary: summary(segments, ranges),
      segments: segments
    }
  end

  defp upsert_normalized_segments(
         camera,
         hour_key,
         hour_path,
         :fast_summary_append,
         segments_to_upsert,
         opts
       ) do
    hidx_path = hidx_path(hour_path, opts)

    case HourIndexHidx.append_segments_fast(
           hidx_path,
           camera,
           hour_key,
           segments_to_upsert,
           opts
         ) do
      {:ok, index} ->
        drop_cached_writer_index(hidx_path, opts)
        {:ok, index}

      _fallback_or_error ->
        upsert_normalized_segments(
          camera,
          hour_key,
          hour_path,
          load_or_build_index(camera, hour_key, hour_path, opts),
          segments_to_upsert,
          opts
        )
    end
  end

  defp upsert_normalized_segments(
         camera,
         hour_key,
         hour_path,
         index,
         segments_to_upsert,
         opts
       ) do
    {segments, merge_mode} = merge_segments(index, segments_to_upsert)
    segment_count = segment_count_for_upsert(index, segments, segments_to_upsert, merge_mode)

    segment_duration = Keyword.get(opts, :segment_duration, 4)

    ranges =
      ranges_for_upsert(
        index,
        hour_key,
        segments,
        segments_to_upsert,
        merge_mode,
        segment_duration
      )

    now = System.system_time(:second)
    generation = generation_now()

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:camera, camera)
      |> Map.put(:hour_key, hour_key)
      |> Map.put(:layout, layout_for_upsert(index, segments, segments_to_upsert, merge_mode))
      |> Map.put(:generation, generation)
      |> Map.put_new(:created_at_unix, now)
      |> Map.put(:updated_at_unix, now)
      |> Map.put(
        :folder_fingerprint,
        folder_fingerprint(hour_path, segments, opts, segment_count)
      )
      |> Map.put(
        :summary,
        summary_for_upsert(index, segments, segments_to_upsert, ranges, merge_mode, segment_count)
      )
      |> Map.put(:segments, segments)

    if Keyword.get(opts, :write, true) == false do
      {:ok, index}
    else
      with :ok <- persist_upserted_index(hour_path, index, segments_to_upsert, merge_mode, opts) do
        {:ok, index}
      end
    end
  end

  defp persist_upserted_index(hour_path, index, segments_to_upsert, :append, opts) do
    hidx_path = hidx_path(hour_path, opts)

    # The append path is the 4-second ingest hot path. `load/2` has already
    # selected the writer index path or built a first-write index, so doing a
    # second stat here only duplicates I/O on every segment. The hidx writer
    # treats ENOENT from the actual append as the first-write fallback.
    with :ok <-
           IndexWriteBudget.charge(
             opts,
             :hour_index,
             hidx_append_estimated_bytes(segments_to_upsert)
           ),
         :ok <- HourIndexHidx.append_segments(hidx_path, index, segments_to_upsert, opts) do
      maybe_cache_writer_index(hidx_path, index, opts)
      :ok
    else
      {:error, :enoent} ->
        opts = Keyword.put_new(opts, :hour_index_hidx_rewrite_reason, :missingHidxFirstWrite)
        save(hour_path, index, opts)

      {:error, _reason} = error ->
        error

      :error ->
        :error
    end
  end

  defp persist_upserted_index(hour_path, index, _segments_to_upsert, _merge_mode, opts) do
    reason =
      if not RawFileIO.exists?(
           hidx_path(hour_path, opts),
           hour_io_opts(opts, :hour_index_replace_hidx_exists)
         ) do
        :missingHidxFirstWrite
      else
        :mergeModeReplace
      end

    opts = Keyword.put_new(opts, :hour_index_hidx_rewrite_reason, reason)
    save(hour_path, index, opts)
  end

  defp load_or_build_index(camera, hour_key, hour_path, opts) do
    case load(hour_path, opts) do
      {:ok, index} -> index
      :error -> build(camera, hour_key, hour_path, opts)
    end
  end

  defp delete_segments_from_existing(existing_segments, filenames) do
    case prefix_delete_segments(existing_segments, filenames) do
      {:prefix, segments, deleted_segments} ->
        {:prefix, segments, deleted_segments}

      :not_prefix ->
        segments = Enum.reject(existing_segments, &MapSet.member?(filenames, &1.filename))

        if length(segments) == length(existing_segments) do
          {:unchanged, segments}
        else
          {:replace, segments}
        end
    end
  end

  defp prefix_delete_segments(existing_segments, filenames) do
    {prefix, remaining} =
      Enum.split_while(existing_segments, fn segment ->
        MapSet.member?(filenames, segment.filename)
      end)

    prefix_filenames = MapSet.new(prefix, & &1.filename)

    cond do
      prefix == [] ->
        :not_prefix

      Enum.any?(remaining, &MapSet.member?(filenames, &1.filename)) ->
        :not_prefix

      not MapSet.equal?(prefix_filenames, filenames) ->
        :not_prefix

      true ->
        {:prefix, remaining, prefix}
    end
  end

  defp persist_deleted_segments(
         camera,
         hour_key,
         hour_path,
         index,
         segments,
         opts,
         {:prefix, deleted_segments} = delete_mode
       )
       when is_list(deleted_segments) do
    if Keyword.get(opts, :retention_prefix_summary_only, false) == true do
      persist_deleted_prefix_summary(
        camera,
        hour_key,
        hour_path,
        index,
        segments,
        deleted_segments,
        opts,
        delete_mode
      )
    else
      persist_deleted_segments_full(
        camera,
        hour_key,
        hour_path,
        index,
        segments,
        opts,
        delete_mode
      )
    end
  end

  defp persist_deleted_segments(camera, hour_key, hour_path, index, segments, opts, delete_mode) do
    persist_deleted_segments_full(camera, hour_key, hour_path, index, segments, opts, delete_mode)
  end

  defp persist_deleted_segments_full(
         camera,
         hour_key,
         hour_path,
         index,
         segments,
         opts,
         delete_mode
       ) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    ranges = ranges_for_deleted_segments(index, hour_key, segments, segment_duration, delete_mode)
    now = System.system_time(:second)
    generation = generation_now()
    deleted_count = deleted_segment_count(index, segments, delete_mode)
    segment_count = segment_count_for_delete(index, segments, delete_mode, deleted_count)
    persist_mode = persist_delete_mode(delete_mode)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:camera, camera)
      |> Map.put(:hour_key, hour_key)
      |> Map.put(:layout, layout_for_delete(index, segments, delete_mode, segment_count))
      |> Map.put(:generation, generation)
      |> Map.put_new(:created_at_unix, now)
      |> Map.put(:updated_at_unix, now)
      |> Map.put(
        :folder_fingerprint,
        folder_fingerprint(hour_path, segments, opts, segment_count)
      )
      |> Map.put(
        :summary,
        summary_for_delete(index, segments, ranges, delete_mode, segment_count)
      )
      |> Map.put(:segments, segments)

    if read_only?(opts) do
      {:ok, index}
    else
      with :ok <- persist_deleted_index(hour_path, index, deleted_count, persist_mode, opts) do
        {:ok, index}
      end
    end
  end

  defp persist_deleted_prefix_summary(
         camera,
         hour_key,
         hour_path,
         index,
         segments,
         deleted_segments,
         opts,
         delete_mode
       ) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    ranges = ranges_for_deleted_segments(index, hour_key, segments, segment_duration, delete_mode)
    now = System.system_time(:second)
    generation = generation_now()
    deleted_count = deleted_segment_count(index, segments, delete_mode)
    segment_count = segment_count_for_delete(index, segments, delete_mode, deleted_count)

    index =
      index
      |> Map.delete(:segments)
      |> Map.put(:version, @version)
      |> Map.put(:camera, camera)
      |> Map.put(:hour_key, hour_key)
      |> Map.put(:layout, layout_for_prefix_summary_delete(index, segment_count))
      |> Map.put(:generation, generation)
      |> Map.put_new(:created_at_unix, now)
      |> Map.put(:updated_at_unix, now)
      |> Map.put(
        :folder_fingerprint,
        folder_fingerprint(hour_path, [], opts, segment_count)
      )
      |> Map.put(
        :summary,
        summary_for_delete(index, segments, ranges, {:prefix, deleted_segments}, segment_count)
      )

    opts = Keyword.put(opts, :cache_loaded_index, false)

    if read_only?(opts) do
      {:ok, index}
    else
      with :ok <- persist_deleted_index(hour_path, index, deleted_count, :prefix, opts) do
        {:ok, index}
      end
    end
  end

  defp layout_for_prefix_summary_delete(_index, 0), do: nil
  defp layout_for_prefix_summary_delete(index, _segment_count), do: Map.get(index, :layout)

  defp segment_count_for_delete(index, segments, {:prefix, _deleted_segments}, deleted_count)
       when is_list(segments) and is_integer(deleted_count) do
    case get_in(index, [:summary, :count]) do
      count when is_integer(count) and count >= deleted_count ->
        count - deleted_count

      _other ->
        length(segments)
    end
  end

  defp segment_count_for_delete(_index, segments, _delete_mode, _deleted_count)
       when is_list(segments),
       do: length(segments)

  defp deleted_segment_count(_index, _segments, {:prefix, deleted_segments})
       when is_list(deleted_segments) do
    length(deleted_segments)
  end

  defp deleted_segment_count(%{segments: existing_segments}, segments, _delete_mode)
       when is_list(existing_segments) and is_list(segments) do
    max(length(existing_segments) - length(segments), 0)
  end

  defp deleted_segment_count(_index, _segments, _delete_mode), do: 0

  defp persist_delete_mode({:prefix, _deleted_segments}), do: :prefix
  defp persist_delete_mode(delete_mode), do: delete_mode

  defp persist_deleted_index(hour_path, index, deleted_count, :prefix, opts) do
    hidx_path = hidx_path(hour_path, opts)

    with :ok <- IndexWriteBudget.charge(opts, :hour_index, hidx_prefix_trim_estimated_bytes()),
         :ok <- HourIndexHidx.prefix_trim(hidx_path, index, deleted_count, opts) do
      maybe_cache_writer_index(hidx_path, index, opts)
      maybe_cache_loaded_index(hour_path, index, opts)
      :ok
    end
  end

  defp persist_deleted_index(hour_path, index, _deleted_count, _delete_mode, opts) do
    opts = Keyword.put_new(opts, :hour_index_hidx_rewrite_reason, :deleteNonPrefix)
    save(hour_path, index, opts)
  end

  defp ranges_for_deleted_segments(
         index,
         hour_key,
         segments,
         segment_duration,
         {:prefix, _deleted}
       ) do
    case trim_summary_ranges_for_prefix_delete(index, segments) do
      {:ok, ranges} -> ranges
      :error -> ranges_for_segments(hour_key, segments, segment_duration)
    end
  end

  defp ranges_for_deleted_segments(_index, hour_key, segments, segment_duration, _delete_mode) do
    ranges_for_segments(hour_key, segments, segment_duration)
  end

  defp layout_for_delete(_index, _segments, _delete_mode, 0), do: nil

  defp layout_for_delete(index, segments, {:prefix, _deleted_segments}, _segment_count) do
    case Map.get(index, :layout) do
      nil -> layout_for_segments(segments)
      :mixed -> layout_for_segments(segments)
      layout -> layout
    end
  end

  defp layout_for_delete(_index, segments, _delete_mode, _segment_count) do
    layout_for_segments(segments)
  end

  defp summary_for_delete(_index, _segments, ranges, _delete_mode, 0) do
    summary([], ranges)
  end

  defp summary_for_delete(index, segments, ranges, {:prefix, deleted_segments}, segment_count) do
    existing_summary = Map.get(index, :summary, %{})

    %{
      count: segment_count,
      from_unix_ms: first_segment_unix_ms(segments),
      to_unix_ms: Map.get(existing_summary, :to_unix_ms) || last_segment_unix_ms(segments),
      ranges: ranges,
      bytes: prefix_delete_summary_bytes(existing_summary, segments, deleted_segments)
    }
  end

  defp summary_for_delete(_index, segments, ranges, _delete_mode, _segment_count) do
    summary(segments, ranges)
  end

  defp prefix_delete_summary_bytes(summary, segments, deleted_segments) do
    case Map.get(summary, :bytes) do
      bytes when is_integer(bytes) and bytes >= 0 ->
        max(bytes - segments_bytes(deleted_segments), 0)

      _other ->
        segments_bytes(segments)
    end
  end

  defp trim_summary_ranges_for_prefix_delete(_index, []), do: {:ok, []}

  defp trim_summary_ranges_for_prefix_delete(index, [first_segment | _rest]) do
    with ranges when is_list(ranges) <- get_in(index, [:summary, :ranges]),
         first_from when is_number(first_from) <- Map.get(first_segment, :unix),
         trimmed when is_list(trimmed) <- trim_ranges_start(ranges, first_from),
         [_first | _rest] <- trimmed do
      {:ok, trimmed}
    else
      _other -> :error
    end
  end

  defp trim_ranges_start(ranges, first_from) do
    Enum.reduce_while(ranges, [], fn range, acc ->
      case trim_range_start(range, first_from) do
        {:ok, nil} -> {:cont, acc}
        {:ok, range} -> {:cont, [range | acc]}
        :error -> {:halt, :error}
      end
    end)
    |> case do
      :error -> :error
      trimmed -> Enum.reverse(trimmed)
    end
  end

  defp trim_range_start(%{from: from, duration: duration} = range, first_from)
       when is_number(from) and is_number(duration) and duration > 0 do
    range_end = from + duration

    cond do
      range_end <= first_from ->
        {:ok, nil}

      from < first_from ->
        {:ok, %{range | from: first_from, duration: range_end - first_from}}

      true ->
        {:ok, range}
    end
  end

  defp trim_range_start(_range, _first_from), do: :error

  defp merge_segments(%{segments: existing_segments} = index, segments_to_upsert) do
    if monotonic_append?(index, segments_to_upsert) do
      {existing_segments ++ segments_to_upsert, :append}
    else
      upsert_filenames =
        segments_to_upsert
        |> Enum.map(& &1.filename)
        |> MapSet.new()

      segments =
        existing_segments
        |> Enum.reject(&MapSet.member?(upsert_filenames, &1.filename))
        |> Kernel.++(segments_to_upsert)
        |> Enum.sort_by(&segment_sort_key/1)

      {segments, :replace}
    end
  end

  defp merge_segments(_index, segments_to_upsert), do: {segments_to_upsert, :replace}

  defp monotonic_append?(_index, []), do: true

  defp monotonic_append?(index, segments_to_upsert) do
    sorted_segments?(segments_to_upsert) and
      append_after_existing?(index, segments_to_upsert)
  end

  defp append_after_existing?(%{segments: []}, _segments_to_upsert), do: true

  defp append_after_existing?(
         %{summary: %{to_unix_ms: to_unix_ms}},
         [%{unix_ms: first_unix_ms} | _rest]
       )
       when is_integer(to_unix_ms) and is_integer(first_unix_ms) do
    to_unix_ms < first_unix_ms
  end

  defp append_after_existing?(%{segments: existing_segments}, [first_upsert | _rest]) do
    segment_sort_key(:lists.last(existing_segments)) < segment_sort_key(first_upsert)
  end

  defp sorted_segments?([]), do: true
  defp sorted_segments?([_single]), do: true

  defp sorted_segments?(segments) do
    segments
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [left, right] -> segment_sort_key(left) < segment_sort_key(right) end)
  end

  defp ranges_for_upsert(index, hour_key, segments, [segment], :append, segment_duration) do
    existing_ranges = get_in(index, [:summary, :ranges])
    new_range = segment_range(segment, segment_duration)

    case existing_ranges do
      [] ->
        [new_range]

      ranges when is_list(ranges) ->
        RangeBuilder.merge(ranges, [new_range], segment_duration)

      _other ->
        ranges_for_segments(hour_key, segments, segment_duration)
    end
  end

  defp ranges_for_upsert(index, hour_key, segments, segments_to_upsert, :append, segment_duration) do
    existing_ranges = get_in(index, [:summary, :ranges])

    new_ranges =
      segments_to_upsert
      |> Enum.map(&segment_to_entry(hour_key, &1))
      |> RangeBuilder.from_entries(segment_duration)

    case {existing_ranges, new_ranges} do
      {[], new_ranges} when is_list(new_ranges) ->
        new_ranges

      {ranges, new_ranges} when is_list(ranges) and is_list(new_ranges) ->
        RangeBuilder.merge(ranges, new_ranges, segment_duration)

      {ranges, _new_ranges} when is_list(ranges) ->
        ranges

      _other ->
        ranges_for_segments(hour_key, segments, segment_duration)
    end
  end

  defp ranges_for_upsert(
         _index,
         hour_key,
         segments,
         _segments_to_upsert,
         _merge_mode,
         segment_duration
       ) do
    ranges_for_segments(hour_key, segments, segment_duration)
  end

  defp ranges_for_segments(hour_key, segments, segment_duration) do
    segments
    |> Enum.map(&segment_to_entry(hour_key, &1))
    |> RangeBuilder.from_entries(segment_duration)
  end

  defp segment_range(segment, segment_duration) do
    %{
      from: Map.get(segment, :unix),
      duration: segment_duration(segment, segment_duration)
    }
  end

  defp segment_duration(segment, fallback) do
    case Map.get(segment, :duration) do
      duration when is_number(duration) and duration > 0 -> duration
      _other -> fallback
    end
  end

  defp segment_count_for_upsert(index, _segments, segments_to_upsert, :append) do
    case get_in(index, [:summary, :count]) do
      count when is_integer(count) and count >= 0 -> count + length(segments_to_upsert)
      _other -> nil
    end
  end

  defp segment_count_for_upsert(_index, _segments, _segments_to_upsert, _merge_mode), do: nil

  def stale?(hour_path, %{folder_fingerprint: fingerprint}) when is_map(fingerprint) do
    current = folder_fingerprint(hour_path, scan_segments(nil, nil, hour_path))

    Map.take(current, [:mtime, :size, :file_count]) !=
      Map.take(fingerprint, [:mtime, :size, :file_count])
  end

  def stale?(_hour_path, _index), do: true

  defp build_index(camera, hour_key, hour_path, opts) do
    build(camera, hour_key, hour_path, opts)
  end

  defp maybe_quarantine_invalid_term(hour_path, opts) do
    if Keyword.get(opts, :quarantine_invalid_term, false) do
      hour_path
      |> index_paths()
      |> Enum.reduce_while(:ok, fn index_path, :ok ->
        case load_index_path(index_path) do
          {:ok, _index} -> {:cont, :ok}
          :error -> quarantine_invalid_term_path(index_path)
        end
      end)
    else
      :ok
    end
  end

  defp quarantine_invalid_term_path(source) do
    target =
      source <> ".invalid-#{System.system_time(:second)}-#{System.unique_integer([:positive])}"

    case RawFileIO.rename(source, target, hour_io_opts([], :hour_index_quarantine_rename)) do
      :ok -> {:cont, :ok}
      {:error, :enoent} -> {:cont, :ok}
      {:error, _reason} = error -> {:halt, error}
    end
  end

  defp scan_segments(_camera, hour_key, hour_path, opts \\ []) do
    filenames = safe_ls(hour_path, opts)
    segment_total = Enum.count(filenames, &StorageLayout.segment_file?/1)

    emit_hour_progress(opts, %{
      phase: "hour_started",
      hourKey: hour_key,
      hourSegmentsDone: 0,
      hourSegmentsTotal: segment_total,
      hourSegmentsIndexed: 0
    })

    {segments, _processed, _indexed} =
      Enum.reduce(filenames, {[], 0, 0}, fn filename, {segments, processed, indexed} ->
        if StorageLayout.segment_file?(filename) do
          processed = processed + 1

          case scan_segment(hour_key, hour_path, filename, opts) do
            {:ok, segment} ->
              indexed = indexed + 1

              emit_hour_progress(opts, %{
                phase: "hour_progress",
                hourKey: hour_key,
                hourSegmentsDone: processed,
                hourSegmentsTotal: segment_total,
                hourSegmentsIndexed: indexed
              })

              {[segment | segments], processed, indexed}

            :error ->
              emit_hour_progress(opts, %{
                phase: "hour_progress",
                hourKey: hour_key,
                hourSegmentsDone: processed,
                hourSegmentsTotal: segment_total,
                hourSegmentsIndexed: indexed
              })

              {segments, processed, indexed}
          end
        else
          {segments, processed, indexed}
        end
      end)

    segments
    |> Enum.sort_by(&{&1.unix_ms, &1.filename})
  end

  defp scan_segment(hour_key, hour_path, filename, opts) do
    full_path = Path.join(hour_path, filename)

    with {:ok, stat} <-
           RawFileIO.stat_optional(full_path, hour_io_opts(opts, :hour_index_scan_segment)),
         {:ok, entry} <- entry_from_filename(hour_key, filename) do
      segment =
        %{
          filename: filename,
          unix: entry.unix,
          unix_ms: Map.get(entry, :unix_ms, entry.unix * 1_000),
          size: stat.size,
          layout: entry.layout
        }
        |> maybe_put_scanned_mp4_info(full_path, opts)

      {:ok, segment}
    else
      _other -> :error
    end
  end

  defp emit_hour_progress(opts, update) do
    case Keyword.get(opts, :hour_index_progress) do
      progress when is_function(progress, 1) ->
        key = {__MODULE__, :hour_index_progress}
        now = System.monotonic_time(:millisecond)
        last = Process.get(key)
        interval = progress_interval_ms()

        if is_nil(last) or now - last >= interval do
          Process.put(key, now)
          progress.(update)
        end

      _other ->
        :ok
    end
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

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

  defp maybe_put_scanned_mp4_info(%{layout: :archive_fmp4} = segment, full_path, opts) do
    if Keyword.get(opts, :include_mp4_info, false) do
      case MP4SegmentInfo.for_file(full_path) do
        {:ok, info} ->
          segment
          |> Map.put(:init_byterange, info.init)
          |> Map.put(:segment_byterange, info.media)
          |> maybe_put_mp4_info(:init_signature, Map.get(info, :init_signature))
          |> maybe_put_mp4_info(:base_decode_time, Map.get(info, :base_decode_time))
          |> maybe_put_mp4_info(:fragment_count, Map.get(info, :fragment_count))
          |> maybe_put_mp4_duration(info)

        {:error, _reason} ->
          segment
      end
    else
      segment
    end
  end

  defp maybe_put_scanned_mp4_info(segment, _full_path, _opts), do: segment

  defp maybe_put_mp4_info(segment, _key, nil), do: segment

  defp maybe_put_mp4_info(segment, key, value), do: Map.put(segment, key, value)

  defp maybe_put_mp4_duration(segment, %{duration: duration})
       when is_number(duration) and duration > 0 do
    segment
    |> Map.put_new(:duration, duration)
    |> Map.put(:duration_exact, true)
  end

  defp maybe_put_mp4_duration(segment, _info), do: segment

  defp entry_from_filename(nil, filename) do
    if String.ends_with?(String.downcase(filename), ".fmp4"),
      do:
        StorageLayout.segment_entry_from_relative(Path.join(["1970", "01", "01", "00", filename])),
      else: :ignore
  end

  defp entry_from_filename(hour_key, filename) do
    StorageLayout.segment_entry_from_relative(Path.join(hour_key, filename))
  end

  defp segment_to_entry(hour_key, segment) do
    %{
      relative: Path.join(hour_key, segment.filename),
      unix: segment.unix,
      unix_ms: Map.get(segment, :unix_ms),
      hour_key: hour_key,
      duration: Map.get(segment, :duration),
      layout: Map.get(segment, :layout),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time)
    }
    |> drop_nil_values()
  end

  defp segment_sort_key(segment) do
    {Map.get(segment, :unix_ms, Map.get(segment, :unix, 0) * 1_000), Map.get(segment, :filename)}
  end

  defp normalize_segment_attrs(hour_key, hour_path, attrs) do
    filename = Map.get(attrs, :filename) || attrs |> Map.get(:path) |> path_basename()

    with filename when is_binary(filename) <- filename,
         {:ok, entry} <- entry_from_filename(hour_key, filename),
         {:ok, size} <- segment_size(hour_path, filename, attrs) do
      {:ok,
       %{
         filename: filename,
         unix: entry.unix,
         unix_ms: Map.get(attrs, :unix_ms, Map.get(entry, :unix_ms, entry.unix * 1_000)),
         duration: Map.get(attrs, :duration),
         duration_exact: Map.get(attrs, :duration_exact) == true,
         duration_from_wall_clock: Map.get(attrs, :duration_from_wall_clock) == true,
         codecs: Map.get(attrs, :codecs),
         size: size,
         layout: Map.get(attrs, :layout, entry.layout),
         init_byterange: Map.get(attrs, :init_byterange),
         segment_byterange: Map.get(attrs, :segment_byterange),
         init_signature: Map.get(attrs, :init_signature),
         base_decode_time: Map.get(attrs, :base_decode_time),
         fragment_count: Map.get(attrs, :fragment_count),
         source_timing: Map.get(attrs, :source_timing),
         debug: Map.get(attrs, :debug)
       }
       |> drop_nil_values()}
    else
      _other -> {:error, :bad_segment_attrs}
    end
  end

  defp normalize_segment_attrs_list(hour_key, hour_path, segment_attrs_list) do
    segment_attrs_list
    |> Enum.reduce_while({:ok, []}, fn attrs, {:ok, acc} ->
      case normalize_segment_attrs(hour_key, hour_path, attrs) do
        {:ok, segment} -> {:cont, {:ok, [segment | acc]}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, segments} -> {:ok, Enum.reverse(segments)}
      {:error, _reason} = error -> error
    end
  end

  defp path_basename(path) when is_binary(path), do: Path.basename(path)
  defp path_basename(_path), do: nil

  defp segment_size(hour_path, filename, attrs) do
    case metadata_file_size(attrs) do
      size when is_integer(size) and size > 0 ->
        {:ok, size}

      _other ->
        stat_segment(hour_path, filename)
    end
  end

  defp stat_segment(hour_path, filename) do
    case RawFileIO.stat(
           Path.join(hour_path, filename),
           hour_io_opts([], :hour_index_segment_size)
         ) do
      {:ok, %{size: size}} when is_integer(size) and size > 0 -> {:ok, size}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :bad_segment_attrs}
    end
  end

  defp metadata_file_size(%{size: size}) when is_integer(size) and size > 0, do: size
  defp metadata_file_size(%{"size" => size}) when is_integer(size) and size > 0, do: size

  defp metadata_file_size(attrs) when is_map(attrs) do
    attrs
    |> Map.take([:init_byterange, :segment_byterange, "init_byterange", "segment_byterange"])
    |> Map.values()
    |> Enum.map(&byterange_end/1)
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp metadata_file_size(_attrs), do: nil

  defp byterange_end(%{offset: offset, length: length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    offset + length
  end

  defp byterange_end(%{"offset" => offset, "length" => length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    offset + length
  end

  defp byterange_end(_byterange), do: nil

  defp folder_fingerprint(hour_path, segments) do
    folder_fingerprint(hour_path, segments, [], length(segments))
  end

  defp folder_fingerprint(hour_path, segments, opts) do
    folder_fingerprint(hour_path, segments, opts, length(segments))
  end

  defp folder_fingerprint(hour_path, segments, opts, nil) do
    folder_fingerprint(hour_path, segments, opts, length(segments))
  end

  defp folder_fingerprint(hour_path, segments, opts, file_count) when is_integer(file_count) do
    stat = maybe_stat_hour_path(hour_path, opts)

    %{
      mtime: stat && stat.mtime,
      size: stat && stat.size,
      file_count: file_count,
      samples: maybe_sampled_file_stats(hour_path, segments, opts)
    }
  end

  defp maybe_stat_hour_path(hour_path, opts) do
    if Keyword.get(opts, :fingerprint_dir_stat, true) do
      case RawFileIO.stat_optional(hour_path, hour_io_opts(opts, :hour_index_dir_fingerprint)) do
        {:ok, stat} -> stat
        {:error, _reason} -> nil
        _missing -> nil
      end
    else
      nil
    end
  end

  defp maybe_sampled_file_stats(hour_path, segments, opts) do
    if Keyword.get(opts, :fingerprint_samples, true) do
      sampled_file_stats(hour_path, segments)
    else
      []
    end
  end

  defp sampled_file_stats(hour_path, segments) when is_list(segments) do
    segments
    |> sample_segments()
    |> Enum.flat_map(fn %{filename: filename} = segment ->
      full_path = Path.join(hour_path, filename)

      case RawFileIO.stat_optional(
             full_path,
             hour_io_opts([], :hour_index_sampled_file_stats)
           ) do
        {:ok, %File.Stat{} = stat} ->
          [
            %{
              filename: filename,
              size: Map.get(segment, :size, stat.size),
              mtime: stat.mtime
            }
          ]

        {:error, _reason} ->
          []

        _missing ->
          []
      end
    end)
  end

  defp sampled_file_stats(_hour_path, _segments), do: []

  defp sample_segments([]), do: []

  defp sample_segments(segments) do
    count = length(segments)

    if count <= @fingerprint_sample_limit do
      segments
    else
      middle_index = div(count - 1, 2)

      segments
      |> Enum.with_index()
      |> Enum.filter(fn {_segment, index} -> index in [0, middle_index, count - 1] end)
      |> Enum.map(fn {segment, _index} -> segment end)
    end
  end

  defp summary([], _ranges) do
    %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}
  end

  defp summary(segments, ranges) do
    %{
      count: length(segments),
      from_unix_ms: segments |> List.first() |> Map.fetch!(:unix_ms),
      to_unix_ms: segments |> List.last() |> Map.fetch!(:unix_ms),
      ranges: ranges,
      bytes: segments_bytes(segments)
    }
  end

  defp summary_for_upsert(index, segments, segments_to_upsert, ranges, :append, segment_count)
       when is_integer(segment_count) and segment_count >= 0 and segments_to_upsert != [] do
    existing_summary = Map.get(index, :summary, %{})

    summary = %{
      count: segment_count,
      from_unix_ms:
        Map.get(existing_summary, :from_unix_ms) || first_segment_unix_ms(segments_to_upsert),
      to_unix_ms: last_segment_unix_ms(segments_to_upsert),
      ranges: ranges,
      bytes: append_summary_bytes(existing_summary, segments, segments_to_upsert)
    }

    summary
  end

  defp summary_for_upsert(_index, segments, _segments_to_upsert, ranges, _merge_mode, _count),
    do: summary(segments, ranges)

  defp append_summary_bytes(summary, segments, segments_to_upsert) do
    case Map.get(summary, :bytes) do
      bytes when is_integer(bytes) and bytes >= 0 -> bytes + segments_bytes(segments_to_upsert)
      _other -> segments_bytes(segments)
    end
  end

  defp segments_bytes(segments) when is_list(segments) do
    Enum.reduce(segments, 0, fn segment, acc ->
      case Map.get(segment, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _other -> acc
      end
    end)
  end

  defp first_segment_unix_ms([segment | _rest]), do: Map.fetch!(segment, :unix_ms)
  defp first_segment_unix_ms([]), do: nil

  defp last_segment_unix_ms(segments) when is_list(segments) and segments != [] do
    segments |> :lists.last() |> Map.fetch!(:unix_ms)
  end

  defp last_segment_unix_ms(_segments), do: nil

  defp layout_for_segments(segments) when is_list(segments) do
    segments
    |> Enum.map(&Map.get(&1, :layout))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> case do
      [layout] -> layout
      [] -> nil
      _mixed -> :mixed
    end
  end

  defp layout_for_segments(_segments), do: nil

  defp layout_for_upsert(index, _segments, segments_to_upsert, :append) do
    merge_layouts(Map.get(index, :layout), layout_for_segments(segments_to_upsert))
  end

  defp layout_for_upsert(_index, segments, _segments_to_upsert, _merge_mode) do
    layout_for_segments(segments)
  end

  defp merge_layouts(:mixed, _layout), do: :mixed
  defp merge_layouts(_layout, :mixed), do: :mixed
  defp merge_layouts(nil, layout), do: layout
  defp merge_layouts(layout, nil), do: layout
  defp merge_layouts(layout, layout), do: layout
  defp merge_layouts(_left, _right), do: :mixed

  defp decode(body) do
    case decode_framed(body) do
      {:ok, index} -> {:ok, index}
      :legacy -> decode_legacy_term(body)
      :error -> :error
    end
  end

  defp decode_framed(body) when is_binary(body) do
    cond do
      byte_size(body) < @framed_magic_bytes ->
        :legacy

      binary_part(body, 0, @framed_magic_bytes) != @framed_magic ->
        :legacy

      byte_size(body) < @framed_prefix_bytes ->
        :error

      true ->
        decode_framed_payload(body)
    end
  end

  defp decode_framed_payload(
         <<_magic::binary-size(@framed_magic_bytes), header_bytes::unsigned-big-integer-size(32),
           rest::binary>>
       )
       when byte_size(rest) >= header_bytes and header_bytes > 0 do
    <<header_payload::binary-size(header_bytes), segment_payload::binary>> = rest

    with {:ok, header_index} <- decode_legacy_term(header_payload),
         :ok <- validate_summary(header_index),
         {:ok, segment_index} <- decode_legacy_term(segment_payload),
         :ok <- validate(segment_index) do
      {:ok, merge_framed_index(header_index, segment_index)}
    else
      _other -> :error
    end
  end

  defp decode_framed_payload(_body), do: :error

  defp decode_legacy_term(body) do
    # DVR-owned local snapshots may contain atoms that are not preloaded in a
    # fresh helper VM. Validate the decoded shape immediately after reading.
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp merge_framed_index(header_index, segment_index) do
    segment_index
    |> Map.merge(header_index)
    |> Map.put(:segments, Map.get(segment_index, :segments, []))
  end

  defp validate(%{camera: camera, hour_key: hour_key, segments: segments} = index)
       when is_binary(camera) and is_binary(hour_key) and is_list(segments) do
    if Map.has_key?(index, :summary) and not is_map(Map.get(index, :summary)) do
      :error
    else
      :ok
    end
  end

  defp validate(_index), do: :error

  defp validate_summary(%{camera: camera, hour_key: hour_key, summary: summary} = index)
       when is_binary(camera) and is_binary(hour_key) and is_map(summary) do
    if Map.has_key?(index, :segments), do: :error, else: :ok
  end

  defp validate_summary(_index), do: :error

  defp generation_now do
    System.system_time(:millisecond) * 1_000_000 +
      System.unique_integer([:positive, :monotonic])
  end

  defp safe_ls(path, opts \\ []) do
    case RawFileIO.ls_optional(path, hour_io_opts(opts, :hour_index_safe_ls)) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end

  defp note_actual_index_legacy_direct_read(opts) do
    unless Keyword.get(opts, :actual_index_internal?, false) do
      SesameDvr.Storage.ActualIndexState.note_legacy_direct_read()
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp note_actual_index_legacy_direct_write(opts) do
    unless Keyword.get(opts, :actual_index_internal?, false) do
      SesameDvr.Storage.ActualIndexState.note_legacy_direct_write()
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end
end
