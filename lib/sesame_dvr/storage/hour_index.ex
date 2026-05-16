defmodule SesameDvr.Storage.HourIndex do
  @moduledoc false

  alias SesameDvr.DVR.InitMap
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout

  @version 1
  @filename ".hour_index.term"
  @filename_prefix ".hour_index."
  @filename_suffix ".term"
  @fingerprint_sample_limit 3

  def filename, do: @filename

  def filename(opts) when is_list(opts),
    do: filename_for_writer_id(Keyword.get(opts, :hour_index_writer_id))

  def path(hour_path) when is_binary(hour_path), do: Path.join(hour_path, @filename)

  def path(hour_path, opts) when is_binary(hour_path) and is_list(opts) do
    Path.join(hour_path, filename(opts))
  end

  def paths(hour_path) when is_binary(hour_path), do: index_paths(hour_path)

  def writer_id_for_volume(%{id: id, root: root}) when is_binary(root) do
    id = writer_id_component(id || "volume")

    root_hash =
      root
      |> Path.expand()
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)
      |> binary_part(0, 12)

    "#{id}-#{root_hash}"
  end

  def writer_id_for_volume(%{id: id}), do: writer_id_component(id || "volume")

  def load(hour_path, opts \\ []) when is_binary(hour_path) do
    hour_path
    |> index_paths()
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> merge_loaded_indexes(hour_path, loaded_indexes, opts)
    end
  end

  def save(hour_path, index, opts \\ []) when is_binary(hour_path) and is_map(index) do
    index = Map.put(index, :version, @version)
    compression_level = Keyword.get(opts, :compression_level, 6)
    index_path = path(hour_path, opts)
    tmp_path = index_path <> ".tmp"
    payload = encode(index, compression_level)

    with :ok <- File.mkdir_p(hour_path),
         :ok <- File.write(tmp_path, payload),
         :ok <- File.rename(tmp_path, index_path) do
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  defp filename_for_writer_id(nil), do: @filename
  defp filename_for_writer_id(""), do: @filename

  defp filename_for_writer_id(writer_id) do
    case writer_id_component(writer_id) do
      "" -> @filename
      component -> @filename_prefix <> component <> @filename_suffix
    end
  end

  defp writer_id_component(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.replace(~r/[^A-Za-z0-9_.-]+/, "-")
    |> String.trim("-")
    |> case do
      "" -> "volume"
      component -> String.slice(component, 0, 96)
    end
  end

  defp index_paths(hour_path) do
    hour_path
    |> Path.join(".hour_index*.term")
    |> Path.wildcard(match_dot: true)
    |> Enum.filter(&hour_index_term_path?/1)
    |> Enum.sort_by(&index_path_sort_key/1)
  end

  defp hour_index_term_path?(path) do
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

  defp load_index_path(index_path) do
    with {:ok, body} <- File.read(index_path),
         {:ok, index} <- decode(body),
         :ok <- validate(index) do
      {:ok, index}
    else
      _other -> :error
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

    segments =
      indexes
      |> Enum.flat_map(fn index -> Map.get(index, :segments, []) end)
      |> merge_index_segments()
      |> existing_segments(hour_path)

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
      File.regular?(Path.join(hour_path, filename))
    end)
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
  end

  defp ensure_rebuild(camera, hour_key, hour_path, opts) do
    if read_only?(opts) do
      {:ok, build_index(camera, hour_key, hour_path, opts)}
    else
      rebuild(camera, hour_key, hour_path, opts)
    end
  end

  defp read_only?(opts) do
    Keyword.get(opts, :read_only_indexes, false) or Keyword.get(opts, :write, true) == false
  end

  defp force_rebuild?(opts) do
    Keyword.get(opts, :rebuild_hour_indexes, false) or
      Keyword.get(opts, :force_hour_index_rebuild, false)
  end

  def rebuild(camera, hour_key, hour_path, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    index = build_index(camera, hour_key, hour_path, opts)

    with :ok <- maybe_quarantine_invalid_term(hour_path, opts),
         :ok <- save(hour_path, index, opts) do
      {:ok, index}
    end
  end

  def delete_segments(camera, hour_key, hour_path, filenames, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_list(filenames) do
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

  def delete_segments_from_index(camera, hour_key, hour_path, index, filenames, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(index) and is_list(filenames) do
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

  def upsert_segment(camera, hour_key, hour_path, segment_attrs, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(segment_attrs) do
    upsert_segments(camera, hour_key, hour_path, [segment_attrs], opts)
  end

  def upsert_segments(camera, hour_key, hour_path, segment_attrs_list, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_list(segment_attrs_list) do
    with {:ok, segments_to_upsert} <-
           normalize_segment_attrs_list(hour_key, hour_path, segment_attrs_list) do
      index =
        case load(hour_path, opts) do
          {:ok, index} -> index
          :error -> build(camera, hour_key, hour_path, opts)
        end

      if segments_to_upsert == [] do
        {:ok, index}
      else
        upsert_normalized_segments(camera, hour_key, hour_path, index, segments_to_upsert, opts)
      end
    end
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

    with :ok <- save(hour_path, index, opts) do
      {:ok, index}
    end
  end

  defp delete_segments_from_existing(existing_segments, filenames) do
    case prefix_delete_segments(existing_segments, filenames) do
      {:prefix, segments} ->
        {:prefix, segments}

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
        {:prefix, remaining}
    end
  end

  defp persist_deleted_segments(camera, hour_key, hour_path, index, segments, opts, delete_mode) do
    segment_duration = Keyword.get(opts, :segment_duration, 4)
    ranges = ranges_for_deleted_segments(index, hour_key, segments, segment_duration, delete_mode)
    now = System.system_time(:second)
    generation = generation_now()
    segment_count = length(segments)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:camera, camera)
      |> Map.put(:hour_key, hour_key)
      |> Map.put(:layout, layout_for_segments(segments))
      |> Map.put(:generation, generation)
      |> Map.put_new(:created_at_unix, now)
      |> Map.put(:updated_at_unix, now)
      |> Map.put(
        :folder_fingerprint,
        folder_fingerprint(hour_path, segments, opts, segment_count)
      )
      |> Map.put(:summary, summary(segments, ranges))
      |> Map.put(:segments, segments)

    with :ok <- save(hour_path, index, opts) do
      {:ok, index}
    end
  end

  defp ranges_for_deleted_segments(index, hour_key, segments, segment_duration, :prefix) do
    case trim_summary_ranges_for_prefix_delete(index, segments) do
      {:ok, ranges} -> ranges
      :error -> ranges_for_segments(hour_key, segments, segment_duration)
    end
  end

  defp ranges_for_deleted_segments(_index, hour_key, segments, segment_duration, _delete_mode) do
    ranges_for_segments(hour_key, segments, segment_duration)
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

  def from_legacy_entries(camera, hour_key, entries, opts \\ [])
      when is_binary(camera) and is_binary(hour_key) and is_list(entries) do
    hour_path = Keyword.get(opts, :hour_path)

    scanned_segments =
      if is_binary(hour_path), do: scan_segments(camera, hour_key, hour_path, opts), else: []

    scanned_by_filename = Map.new(scanned_segments, &{&1.filename, &1})

    segments =
      entries
      |> Enum.filter(&(Map.get(&1, :hour_key) == hour_key))
      |> Enum.flat_map(&legacy_entry_to_segment(&1, scanned_by_filename, hour_path))
      |> merge_scanned_segments(scanned_segments)
      |> decorate_legacy_init_segments(camera, hour_key, hour_path)
      |> Enum.sort_by(&{&1.unix_ms, &1.filename})

    segment_duration = Keyword.get(opts, :segment_duration, 4)

    ranges =
      segments
      |> Enum.map(&segment_to_entry(hour_key, &1))
      |> RangeBuilder.from_entries(segment_duration)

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
      folder_fingerprint: %{mtime: nil, size: nil, file_count: length(segments)},
      summary: summary(segments, ranges),
      segments: segments
    }
  end

  def stale?(hour_path, %{folder_fingerprint: fingerprint}) when is_map(fingerprint) do
    current = folder_fingerprint(hour_path, scan_segments(nil, nil, hour_path))

    Map.take(current, [:mtime, :size, :file_count]) !=
      Map.take(fingerprint, [:mtime, :size, :file_count])
  end

  def stale?(_hour_path, _index), do: true

  defp build_index(camera, hour_key, hour_path, opts) do
    case legacy_entries_for_hour(hour_key, opts) do
      entries when is_list(entries) and entries != [] ->
        from_legacy_entries(
          camera,
          hour_key,
          entries,
          Keyword.put_new(opts, :hour_path, hour_path)
        )

      _other ->
        build(camera, hour_key, hour_path, opts)
    end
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

    case File.rename(source, target) do
      :ok -> {:cont, :ok}
      {:error, :enoent} -> {:cont, :ok}
      {:error, _reason} = error -> {:halt, error}
    end
  end

  defp scan_segments(camera, hour_key, hour_path, opts \\ []) do
    hour_path
    |> safe_ls()
    |> Enum.flat_map(fn filename ->
      full_path = Path.join(hour_path, filename)

      with true <- StorageLayout.segment_file?(filename),
           {:ok, stat} <- File.stat(full_path),
           {:ok, entry} <- entry_from_filename(hour_key, filename) do
        [
          %{
            filename: filename,
            unix: entry.unix,
            unix_ms: Map.get(entry, :unix_ms, entry.unix * 1_000),
            size: stat.size,
            layout: entry.layout
          }
          |> maybe_put_scanned_mp4_info(full_path, opts)
        ]
      else
        _other -> []
      end
    end)
    |> decorate_legacy_init_segments(camera, hour_key, hour_path)
    |> Enum.sort_by(&{&1.unix_ms, &1.filename})
  end

  defp maybe_put_scanned_mp4_info(%{layout: :archive_fmp4} = segment, full_path, opts) do
    if Keyword.get(opts, :include_mp4_info, false) do
      case MP4SegmentInfo.for_file(full_path) do
        {:ok, info} ->
          segment
          |> Map.put(:init_byterange, info.init)
          |> Map.put(:segment_byterange, info.media)
          |> maybe_put_mp4_info(:init_signature, Map.get(info, :init_signature))
          |> maybe_put_mp4_info(:base_decode_time, Map.get(info, :base_decode_time))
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

  defp legacy_entries_for_hour(hour_key, opts) do
    opts
    |> Keyword.get(:legacy_entries_by_hour, %{})
    |> Map.get(hour_key, [])
  end

  defp legacy_entry_to_segment(
         %{relative: relative, unix: unix} = entry,
         scanned_by_filename,
         hour_path
       )
       when is_binary(relative) and is_integer(unix) do
    filename = Path.basename(relative)
    scanned = Map.get(scanned_by_filename, filename)

    cond do
      is_binary(hour_path) and is_nil(scanned) ->
        []

      true ->
        [
          %{
            filename: filename,
            unix: unix,
            unix_ms: Map.get(entry, :unix_ms, unix * 1_000),
            duration: Map.get(entry, :duration),
            duration_exact: Map.get(entry, :duration_exact) == true,
            init_byterange: Map.get(entry, :init_byterange),
            segment_byterange: Map.get(entry, :segment_byterange),
            init_signature: Map.get(entry, :init_signature),
            base_decode_time: Map.get(entry, :base_decode_time),
            init_filename: Map.get(entry, :init_filename) || (scanned && scanned.init_filename),
            size: segment_size(entry, scanned),
            layout: Map.get(entry, :layout) || (scanned && scanned.layout)
          }
          |> drop_nil_values()
        ]
    end
  end

  defp legacy_entry_to_segment(_entry, _scanned_by_filename, _hour_path), do: []

  defp decorate_legacy_init_segments(segments, camera, hour_key, hour_path)
       when is_list(segments) and is_binary(camera) and is_binary(hour_key) and
              is_binary(hour_path) do
    if Enum.any?(segments, &(&1.layout == :hls_fmp4_m4s)) do
      resolver =
        hour_path
        |> segments_root_from_hour_path(hour_key)
        |> InitMap.resolver(camera)

      Enum.map(segments, &put_legacy_init_filename(&1, resolver))
    else
      segments
    end
  end

  defp decorate_legacy_init_segments(segments, _camera, _hour_key, _hour_path), do: segments

  defp put_legacy_init_filename(%{layout: :hls_fmp4_m4s, unix: unix} = segment, resolver)
       when is_integer(unix) do
    resolver
    |> InitMap.init_path_for_segment(unix)
    |> Path.basename()
    |> then(&Map.put(segment, :init_filename, &1))
  end

  defp put_legacy_init_filename(segment, _resolver), do: segment

  defp segments_root_from_hour_path(hour_path, hour_key) do
    hour_parts = String.split(hour_key, "/", trim: true)

    hour_path
    |> Path.expand()
    |> Path.split()
    |> Enum.drop(-length(hour_parts))
    |> Path.join()
    |> Path.dirname()
  end

  defp merge_scanned_segments(legacy_segments, scanned_segments) do
    legacy_filenames = MapSet.new(legacy_segments, & &1.filename)

    legacy_segments ++
      Enum.reject(scanned_segments, &MapSet.member?(legacy_filenames, &1.filename))
  end

  defp segment_size(entry, nil), do: Map.get(entry, :size)
  defp segment_size(entry, scanned), do: Map.get(entry, :size) || Map.get(scanned, :size)

  defp entry_from_filename(nil, filename) do
    cond do
      String.ends_with?(String.downcase(filename), ".fmp4") ->
        StorageLayout.segment_entry_from_relative(Path.join(["1970", "01", "01", "00", filename]))

      String.ends_with?(String.downcase(filename), ".m4s") ->
        StorageLayout.segment_entry_from_relative(Path.join(["1970-01-01", "00", filename]))

      true ->
        :ignore
    end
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
      init_filename: Map.get(segment, :init_filename),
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
         {:ok, stat} <- stat_segment(hour_path, filename) do
      {:ok,
       %{
         filename: filename,
         unix: entry.unix,
         unix_ms: Map.get(attrs, :unix_ms, Map.get(entry, :unix_ms, entry.unix * 1_000)),
         duration: Map.get(attrs, :duration),
         duration_exact: Map.get(attrs, :duration_exact) == true,
         codecs: Map.get(attrs, :codecs),
         size: Map.get(attrs, :size, stat.size),
         layout: Map.get(attrs, :layout, entry.layout),
         init_byterange: Map.get(attrs, :init_byterange),
         segment_byterange: Map.get(attrs, :segment_byterange),
         init_signature: Map.get(attrs, :init_signature),
         base_decode_time: Map.get(attrs, :base_decode_time),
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

  defp stat_segment(hour_path, filename) do
    case File.stat(Path.join(hour_path, filename)) do
      {:ok, stat} -> {:ok, stat}
      {:error, reason} -> {:error, reason}
    end
  end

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
    stat =
      case File.stat(hour_path) do
        {:ok, stat} -> stat
        {:error, _reason} -> nil
      end

    %{
      mtime: stat && stat.mtime,
      size: stat && stat.size,
      file_count: file_count,
      samples: maybe_sampled_file_stats(hour_path, segments, opts)
    }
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

      case File.stat(full_path) do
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
    %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: []}
  end

  defp summary(segments, ranges) do
    %{
      count: length(segments),
      from_unix_ms: segments |> List.first() |> Map.fetch!(:unix_ms),
      to_unix_ms: segments |> List.last() |> Map.fetch!(:unix_ms),
      ranges: ranges
    }
  end

  defp summary_for_upsert(index, _segments, segments_to_upsert, ranges, :append, segment_count)
       when is_integer(segment_count) and segment_count >= 0 and segments_to_upsert != [] do
    existing_summary = Map.get(index, :summary, %{})

    %{
      count: segment_count,
      from_unix_ms:
        Map.get(existing_summary, :from_unix_ms) || first_segment_unix_ms(segments_to_upsert),
      to_unix_ms: last_segment_unix_ms(segments_to_upsert),
      ranges: ranges
    }
  end

  defp summary_for_upsert(_index, segments, _segments_to_upsert, ranges, _merge_mode, _count) do
    summary(segments, ranges)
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

  defp encode(index, compression_level)
       when is_integer(compression_level) and compression_level > 0 do
    :erlang.term_to_binary(index, compressed: min(compression_level, 9))
  end

  defp encode(index, _compression_level), do: :erlang.term_to_binary(index)

  defp decode(body) do
    # DVR-owned local snapshots may contain atoms that are not preloaded in a
    # fresh helper VM. Validate the decoded shape immediately after reading.
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp validate(%{camera: camera, hour_key: hour_key, segments: segments, summary: summary})
       when is_binary(camera) and is_binary(hour_key) and is_list(segments) and is_map(summary) do
    :ok
  end

  defp validate(_index), do: :error

  defp generation_now do
    System.system_time(:millisecond) * 1_000_000 +
      System.unique_integer([:positive, :monotonic])
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
