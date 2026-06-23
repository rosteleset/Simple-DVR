defmodule SesameDvr.DVR.MP4SegmentInfo do
  @moduledoc false

  import Bitwise

  alias SesameDvr.Storage.RawFileIO

  @container_boxes MapSet.new(["moof", "traf"])
  @cache_table __MODULE__
  @default_cache_max_entries 4_096
  @tfhd_base_data_offset_present 0x000001
  @tfhd_sample_description_index_present 0x000002
  @tfhd_default_sample_duration_present 0x000008
  @tfhd_default_sample_size_present 0x000010
  @tfhd_default_sample_flags_present 0x000020
  @trun_data_offset_present 0x000001
  @trun_first_sample_flags_present 0x000004
  @trun_sample_duration_present 0x000100
  @trun_sample_size_present 0x000200
  @trun_sample_flags_present 0x000400
  @trun_sample_composition_time_offsets_present 0x000800

  def for_file(path) when is_binary(path) do
    with {:ok, %{size: size, mtime: mtime}} when size > 0 <-
           RawFileIO.stat(path, source: :mp4_segment_info_stat) do
      cached_or_parse(path, size, mtime)
    else
      {:ok, %{size: _size}} -> {:error, :empty_file}
      {:error, reason} -> {:error, reason}
    end
  end

  def for_file(_path), do: {:error, :invalid_path}

  def duration(path, init_path \\ nil)

  def duration(path, init_path) when is_binary(path) do
    with {:ok, %{size: size, mtime: mtime}} when size > 0 <-
           RawFileIO.stat(path, source: :mp4_segment_info_duration_stat) do
      cached_or_parse_duration(path, size, mtime, init_path)
    else
      {:ok, %{size: _size}} -> {:error, :empty_file}
      {:error, reason} -> {:error, reason}
    end
  end

  def duration(_path, _init_path), do: {:error, :invalid_path}

  def clear_cache do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    :ok
  rescue
    ArgumentError -> :ok
  end

  defp cached_or_parse(path, size, mtime) do
    cached_or_parse(path, size, mtime, true)
  end

  defp cached_or_parse(path, size, mtime, retry?) do
    table = cache_table()
    key = {path, size, mtime}

    try do
      case :ets.lookup(table, key) do
        [{^key, result}] ->
          result

        [{^key, result, _inserted_at_ms}] ->
          result

        [] ->
          result = parse_path(path, size)

          if match?({:ok, _info}, result) do
            insert_cached_result(table, key, result)
          end

          result
      end
    rescue
      ArgumentError ->
        if retry? do
          cached_or_parse(path, size, mtime, false)
        else
          parse_path(path, size)
        end
    end
  end

  defp cached_or_parse_duration(path, size, mtime, init_path) do
    cached_or_parse_duration(path, size, mtime, init_path, true)
  end

  defp cached_or_parse_duration(path, size, mtime, init_path, retry?) do
    table = cache_table()
    key = duration_cache_key(path, size, mtime, init_path)

    try do
      case :ets.lookup(table, key) do
        [{^key, result}] ->
          result

        [{^key, result, _inserted_at_ms}] ->
          result

        [] ->
          result = parse_duration_path(path, init_path)

          if match?({:ok, _duration}, result) do
            insert_cached_result(table, key, result)
          end

          result
      end
    rescue
      ArgumentError ->
        if retry? do
          cached_or_parse_duration(path, size, mtime, init_path, false)
        else
          parse_duration_path(path, init_path)
        end
    end
  end

  defp duration_cache_key(path, size, mtime, init_path) when is_binary(init_path) do
    init_version =
      case RawFileIO.stat(init_path, source: :mp4_segment_info_init_stat) do
        {:ok, %{size: init_size, mtime: init_mtime}} -> {init_path, init_size, init_mtime}
        {:error, reason} -> {init_path, reason}
      end

    {:duration, path, size, mtime, init_version}
  end

  defp duration_cache_key(path, size, mtime, _init_path), do: {:duration, path, size, mtime}

  defp insert_cached_result(table, key, result) do
    :ets.insert(table, {key, result, System.monotonic_time(:millisecond)})
    prune_cache_if_needed(table)
  end

  defp prune_cache_if_needed(table) do
    max_entries = cache_max_entries()

    case :ets.info(table, :size) do
      size when is_integer(size) and size > max_entries ->
        prune_cache_to_size(table, size, max_entries)

      _size ->
        :ok
    end
  end

  defp prune_cache_to_size(table, size, max_entries) do
    remove_count = max(size - max_entries, div(max_entries, 4) + 1)

    table
    |> :ets.tab2list()
    |> Enum.sort_by(&cache_inserted_at/1)
    |> Enum.take(remove_count)
    |> Enum.each(fn
      {key, _result, _inserted_at_ms} -> :ets.delete(table, key)
      {key, _result} -> :ets.delete(table, key)
    end)

    :ok
  end

  defp cache_inserted_at({_key, _result, inserted_at_ms}) when is_integer(inserted_at_ms),
    do: inserted_at_ms

  defp cache_inserted_at(_legacy_entry), do: 0

  defp cache_max_entries do
    :sesame_dvr
    |> Application.get_env(:mp4_segment_info_cache_max_entries, @default_cache_max_entries)
    |> normalize_cache_max_entries()
  end

  defp normalize_cache_max_entries(value) when is_integer(value) and value > 0, do: value
  defp normalize_cache_max_entries(_value), do: @default_cache_max_entries

  defp parse_path(path, size) do
    with {:ok, result} <- with_raw_file(path, &parse_file(&1, size)) do
      result
    end
  end

  defp parse_duration_path(path, init_path) do
    with {:ok, %{size: size}} when size > 0 <-
           RawFileIO.stat(path, source: :mp4_segment_info_parse_duration_stat),
         {:ok, result} <-
           with_raw_file(path, &parse_duration_file(&1, size, init_path)) do
      result
    else
      {:ok, %{size: _size}} -> {:error, :empty_file}
      {:error, reason} -> {:error, reason}
    end
  end

  defp cache_table do
    case :ets.whereis(@cache_table) do
      :undefined ->
        try do
          :ets.new(@cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @cache_table
        end

      table ->
        table
    end
  end

  defp parse_file(io, size) do
    with {:ok, boxes} <- read_boxes(io, 0, size, []),
         {:ok, moov_end} <- moov_end(boxes),
         :ok <- validate_media_boxes(io, boxes),
         true <- moov_end < size do
      info = %{
        init: %{offset: 0, length: moov_end},
        init_signature: init_signature(io, moov_end),
        media: %{offset: moov_end, length: size - moov_end},
        base_decode_time: first_base_decode_time(io, boxes),
        fragment_count: fragment_count(boxes)
      }

      {:ok, maybe_put_duration(info, io, boxes)}
    else
      false -> {:error, :missing_media_range}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_duration_file(io, size, init_path) do
    with {:ok, boxes} <- read_boxes(io, 0, size, []),
         :ok <- validate_fragment_boxes(io, boxes),
         {:ok, timescales} <- duration_timescales(io, boxes, init_path),
         {:ok, track_ticks} <- fragment_track_ticks(io, boxes),
         {:ok, duration} <- duration_seconds(track_ticks, timescales) do
      {:ok, duration}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_put_duration(info, io, boxes) do
    with timescales when map_size(timescales) > 0 <- track_timescales(io, boxes),
         {:ok, track_ticks} <- fragment_track_ticks(io, boxes),
         {:ok, duration} <- duration_seconds(track_ticks, timescales) do
      Map.put(info, :duration, duration)
    else
      _other -> info
    end
  end

  defp validate_fragment_boxes(io, boxes) do
    with true <- Enum.any?(boxes, &find_box?(io, &1, "moof")),
         true <- Enum.any?(boxes, &media_mdat?(io, &1)) do
      :ok
    else
      false -> {:error, :missing_media_payload}
    end
  end

  defp validate_media_boxes(io, boxes) do
    with %{end_offset: media_start} <- Enum.find(boxes, &(&1.type == "moov")),
         media_boxes = Enum.filter(boxes, &(&1.offset >= media_start)),
         true <- Enum.any?(media_boxes, &(&1.type == "moof")),
         true <- Enum.any?(media_boxes, &media_mdat?(io, &1)) do
      :ok
    else
      false -> {:error, :missing_media_payload}
      nil -> {:error, :missing_moov}
    end
  end

  defp media_mdat?(_io, %{type: "mdat", size: size, header_size: header_size})
       when size > header_size do
    true
  end

  defp media_mdat?(_io, _box), do: false

  defp moov_end(boxes) do
    case Enum.find(boxes, &(&1.type == "moov")) do
      %{end_offset: end_offset} -> {:ok, end_offset}
      nil -> {:error, :missing_moov}
    end
  end

  defp init_signature(io, length) when is_integer(length) and length > 0 do
    case pread(io, 0, length) do
      {:ok, data} ->
        :crypto.hash(:sha256, data)
        |> Base.encode16(case: :lower)

      {:error, _reason} ->
        nil
    end
  end

  defp init_signature(_io, _length), do: nil

  defp first_base_decode_time(io, boxes) do
    boxes
    |> Enum.find(&(&1.type == "moof"))
    |> case do
      nil -> nil
      moof -> find_base_decode_time(io, moof)
    end
  end

  defp find_base_decode_time(io, box) do
    if MapSet.member?(@container_boxes, box.type) do
      children_start = box.offset + box.header_size
      children_size = box.size - box.header_size

      with {:ok, children} <- read_boxes(io, children_start, children_size, []) do
        Enum.find_value(children, &find_base_decode_time(io, &1))
      else
        {:error, _reason} -> nil
      end
    else
      read_tfdt_base_decode_time(io, box)
    end
  end

  defp read_tfdt_base_decode_time(io, %{type: "tfdt", offset: offset, header_size: header_size}) do
    payload_offset = offset + header_size

    case pread(io, payload_offset, 12) do
      {:ok, <<1::8, _flags::binary-size(3), base_decode_time::64>>} ->
        base_decode_time

      {:ok, <<0::8, _flags::binary-size(3), base_decode_time::32, _rest::binary>>} ->
        base_decode_time

      _other ->
        nil
    end
  end

  defp read_tfdt_base_decode_time(_io, _box), do: nil

  defp fragment_count(boxes) do
    boxes
    |> Enum.count(&(&1.type == "moof"))
    |> case do
      count when count > 0 -> count
      _count -> nil
    end
  end

  defp duration_timescales(io, boxes, init_path) do
    case track_timescales(io, boxes) do
      timescales when map_size(timescales) > 0 ->
        {:ok, timescales}

      _empty ->
        track_timescales_from_init(init_path)
    end
  end

  defp track_timescales_from_init(init_path) when is_binary(init_path) do
    with {:ok, %{size: size}} when size > 0 <-
           RawFileIO.stat(init_path, source: :mp4_segment_info_track_init_stat),
         {:ok, result} <-
           with_raw_file(init_path, fn io ->
             with {:ok, boxes} <- read_boxes(io, 0, size, []),
                  timescales when map_size(timescales) > 0 <- track_timescales(io, boxes) do
               {:ok, timescales}
             else
               {:error, reason} -> {:error, reason}
               _other -> {:error, :missing_track_timescale}
             end
           end) do
      result
    else
      {:ok, %{size: _size}} -> {:error, :empty_init_file}
      {:error, reason} -> {:error, reason}
    end
  end

  defp track_timescales_from_init(_init_path), do: {:error, :missing_init}

  defp with_raw_file(path, fun) when is_function(fun, 1) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      try do
        {:ok, fun.(file)}
      after
        _ = :file.close(file)
      end
    end
  end

  defp track_timescales(io, boxes) do
    boxes
    |> Enum.filter(&(&1.type == "moov"))
    |> Enum.flat_map(&child_boxes(io, &1))
    |> Enum.filter(&(&1.type == "trak"))
    |> Enum.reduce(%{}, fn trak, acc ->
      case track_info(io, trak) do
        %{track_id: track_id, timescale: timescale}
        when is_integer(track_id) and track_id > 0 and is_integer(timescale) and timescale > 0 ->
          Map.put(acc, track_id, timescale)

        _other ->
          acc
      end
    end)
  end

  defp track_info(io, trak) do
    children = child_boxes(io, trak)
    track_id = Enum.find_value(children, &read_tkhd_track_id(io, &1))
    timescale = Enum.find_value(children, &mdia_timescale(io, &1))

    if is_integer(track_id) and is_integer(timescale) do
      %{track_id: track_id, timescale: timescale}
    else
      nil
    end
  end

  defp mdia_timescale(io, %{type: "mdia"} = mdia) do
    child_boxes(io, mdia)
    |> Enum.find_value(&read_mdhd_timescale(io, &1))
  end

  defp mdia_timescale(_io, _box), do: nil

  defp read_tkhd_track_id(io, %{type: "tkhd", offset: offset, header_size: header_size}) do
    payload_offset = offset + header_size

    case pread(io, payload_offset, 24) do
      {:ok, <<1::8, _flags::binary-size(3), _creation::64, _modification::64, track_id::32>>} ->
        positive_integer(track_id)

      _other ->
        case pread(io, payload_offset, 16) do
          {:ok, <<0::8, _flags::binary-size(3), _creation::32, _modification::32, track_id::32>>} ->
            positive_integer(track_id)

          _other ->
            nil
        end
    end
  end

  defp read_tkhd_track_id(_io, _box), do: nil

  defp read_mdhd_timescale(io, %{type: "mdhd", offset: offset, header_size: header_size}) do
    payload_offset = offset + header_size

    case pread(io, payload_offset, 24) do
      {:ok, <<1::8, _flags::binary-size(3), _creation::64, _modification::64, timescale::32>>} ->
        positive_integer(timescale)

      _other ->
        case pread(io, payload_offset, 16) do
          {:ok, <<0::8, _flags::binary-size(3), _creation::32, _modification::32, timescale::32>>} ->
            positive_integer(timescale)

          _other ->
            nil
        end
    end
  end

  defp read_mdhd_timescale(_io, _box), do: nil

  defp fragment_track_ticks(io, boxes) do
    durations =
      boxes
      |> Enum.filter(&(&1.type == "moof"))
      |> Enum.reduce(%{}, fn moof, acc ->
        child_boxes(io, moof)
        |> Enum.filter(&(&1.type == "traf"))
        |> Enum.reduce(acc, &put_traf_duration(io, &1, &2))
      end)

    if map_size(durations) > 0 do
      {:ok, durations}
    else
      {:error, :missing_fragment_duration}
    end
  end

  defp put_traf_duration(io, traf, acc) do
    children = child_boxes(io, traf)

    with %{track_id: track_id} = tfhd <- Enum.find_value(children, &read_tfhd(io, &1)),
         duration when is_integer(duration) and duration > 0 <-
           traf_duration_ticks(io, children, tfhd) do
      Map.update(acc, track_id, duration, &(&1 + duration))
    else
      _other -> acc
    end
  end

  defp read_tfhd(io, %{type: "tfhd", offset: offset, header_size: header_size, size: size}) do
    payload_size = size - header_size

    with {:ok, payload} <- pread(io, offset + header_size, payload_size),
         <<_version::8, flags::24, track_id::32, rest::binary>> <- payload,
         {:ok, rest} <- maybe_skip_flag(rest, flags, @tfhd_base_data_offset_present, 8),
         {:ok, rest} <- maybe_skip_flag(rest, flags, @tfhd_sample_description_index_present, 4),
         {default_sample_duration, rest} <-
           maybe_take_u32_flag(rest, flags, @tfhd_default_sample_duration_present),
         {:ok, rest} <- maybe_skip_flag(rest, flags, @tfhd_default_sample_size_present, 4),
         {:ok, _rest} <- maybe_skip_flag(rest, flags, @tfhd_default_sample_flags_present, 4),
         track_id when is_integer(track_id) and track_id > 0 <- track_id do
      %{track_id: track_id, default_sample_duration: default_sample_duration}
    else
      _other -> nil
    end
  end

  defp read_tfhd(_io, _box), do: nil

  defp traf_duration_ticks(io, children, tfhd) do
    duration =
      children
      |> Enum.filter(&(&1.type == "trun"))
      |> Enum.reduce(0, fn trun, acc ->
        case read_trun_duration(io, trun, tfhd.default_sample_duration) do
          duration when is_integer(duration) and duration > 0 -> acc + duration
          _other -> acc
        end
      end)

    if duration > 0, do: duration, else: nil
  end

  defp read_trun_duration(
         io,
         %{type: "trun", offset: offset, header_size: header_size, size: size},
         default_sample_duration
       ) do
    payload_size = size - header_size

    with {:ok, payload} <- pread(io, offset + header_size, payload_size),
         <<_version::8, flags::24, sample_count::32, rest::binary>> <- payload,
         {:ok, rest} <- maybe_skip_flag(rest, flags, @trun_data_offset_present, 4),
         {:ok, rest} <- maybe_skip_flag(rest, flags, @trun_first_sample_flags_present, 4) do
      cond do
        sample_count <= 0 ->
          nil

        flag?(flags, @trun_sample_duration_present) ->
          case trun_explicit_duration(rest, sample_count, flags, 0) do
            {:ok, duration} -> duration
            :error -> nil
          end

        is_integer(default_sample_duration) and default_sample_duration > 0 ->
          sample_count * default_sample_duration

        true ->
          nil
      end
    else
      _other -> nil
    end
  end

  defp read_trun_duration(_io, _box, _default_sample_duration), do: nil

  defp trun_explicit_duration(_rest, 0, _flags, acc), do: {:ok, acc}

  defp trun_explicit_duration(rest, sample_count, flags, acc) do
    with {duration, rest} <- take_u32(rest),
         {:ok, rest} <- maybe_skip_flag(rest, flags, @trun_sample_size_present, 4),
         {:ok, rest} <- maybe_skip_flag(rest, flags, @trun_sample_flags_present, 4),
         {:ok, rest} <-
           maybe_skip_flag(rest, flags, @trun_sample_composition_time_offsets_present, 4) do
      trun_explicit_duration(rest, sample_count - 1, flags, acc + duration)
    else
      _other -> :error
    end
  end

  defp duration_seconds(track_ticks, timescales) do
    fallback_timescale = sole_timescale(timescales)

    durations =
      track_ticks
      |> Enum.flat_map(fn {track_id, ticks} ->
        timescale = Map.get(timescales, track_id) || fallback_timescale

        if is_integer(timescale) and timescale > 0 and is_integer(ticks) and ticks > 0 do
          [ticks / timescale]
        else
          []
        end
      end)

    case durations do
      [] -> {:error, :missing_track_timescale}
      values -> {:ok, Enum.max(values)}
    end
  end

  defp sole_timescale(timescales) when map_size(timescales) == 1 do
    timescales |> Map.values() |> hd()
  end

  defp sole_timescale(_timescales), do: nil

  defp find_box?(_io, %{type: type}, type), do: true

  defp find_box?(io, box, wanted_type) do
    if box.type in ["moof", "traf", "moov", "trak", "mdia"] do
      child_boxes(io, box)
      |> Enum.any?(&find_box?(io, &1, wanted_type))
    else
      false
    end
  end

  defp child_boxes(io, box) do
    children_start = box.offset + box.header_size
    children_size = box.size - box.header_size

    case read_boxes(io, children_start, children_size, []) do
      {:ok, children} -> children
      {:error, _reason} -> []
    end
  end

  defp maybe_skip_flag(rest, flags, flag, count) do
    if flag?(flags, flag), do: skip_bytes(rest, count), else: {:ok, rest}
  end

  defp maybe_take_u32_flag(rest, flags, flag) do
    if flag?(flags, flag), do: take_u32(rest), else: {nil, rest}
  end

  defp flag?(flags, flag), do: band(flags, flag) == flag

  defp take_u32(<<value::32, rest::binary>>), do: {value, rest}
  defp take_u32(_rest), do: :error

  defp skip_bytes(rest, count) when byte_size(rest) >= count do
    <<_skip::binary-size(count), next::binary>> = rest
    {:ok, next}
  end

  defp skip_bytes(_rest, _count), do: :error

  defp positive_integer(value) when is_integer(value) and value > 0, do: value
  defp positive_integer(_value), do: nil

  defp read_boxes(_io, _offset, size, acc) when size <= 0, do: {:ok, Enum.reverse(acc)}

  defp read_boxes(io, offset, remaining, acc) do
    with {:ok, box} <- read_box(io, offset, remaining) do
      read_boxes(io, box.end_offset, remaining - box.size, [box | acc])
    end
  end

  defp read_box(_io, _offset, remaining) when remaining < 8, do: {:error, :truncated_box}

  defp read_box(io, offset, remaining) do
    with {:ok, <<size32::32, type::binary-size(4)>>} <- pread(io, offset, 8),
         {:ok, size, header_size} <- box_size(io, offset, remaining, size32),
         true <- size >= header_size,
         true <- size <= remaining do
      {:ok,
       %{
         type: type,
         offset: offset,
         size: size,
         header_size: header_size,
         end_offset: offset + size
       }}
    else
      false -> {:error, :invalid_box_size}
      {:error, reason} -> {:error, reason}
    end
  end

  defp box_size(_io, _offset, remaining, 0), do: {:ok, remaining, 8}
  defp box_size(_io, _offset, _remaining, size32) when size32 > 1, do: {:ok, size32, 8}
  defp box_size(_io, _offset, remaining, 1) when remaining < 16, do: {:error, :truncated_box}

  defp box_size(io, offset, _remaining, 1) do
    with {:ok, <<_size32::32, _type::binary-size(4), large_size::64>>} <- pread(io, offset, 16) do
      {:ok, large_size, 16}
    end
  end

  defp box_size(_io, _offset, _remaining, _size32), do: {:error, :invalid_box_size}

  defp pread(io, offset, count) do
    case :file.pread(io, offset, count) do
      {:ok, data} when byte_size(data) == count -> {:ok, data}
      {:ok, _data} -> {:error, :truncated_box}
      :eof -> {:error, :truncated_box}
      {:error, reason} -> {:error, reason}
    end
  end
end
