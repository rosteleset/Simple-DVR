defmodule SesameDvr.DVR.FMP4TimelineRewriter do
  @moduledoc false

  @container_boxes MapSet.new(["moof", "traf", "moov", "trak", "mdia"])

  def rewrite_media_timeline(data, opts) when is_binary(data) and is_list(opts) do
    state = %{
      sequence_number: Keyword.get(opts, :sequence_number),
      base_decode_time: Keyword.get(opts, :base_decode_time),
      base_time_us: Keyword.get(opts, :base_time_us),
      track_timescales: Keyword.get(opts, :track_timescales, %{}),
      first_sequence_number: nil,
      first_base_decode_time_by_track: %{},
      current_track_id: nil
    }

    {data, _state} = rewrite_boxes(data, 0, byte_size(data), state)
    {:ok, data}
  rescue
    MatchError -> {:error, :invalid_fragment}
  end

  def first_track_timescale(data) when is_binary(data) do
    data
    |> find_box(0, byte_size(data), "moov")
    |> case do
      nil -> nil
      moov -> find_track_timescale(data, moov)
    end
  end

  def first_track_timescale(_data), do: nil

  def track_timescales(data) when is_binary(data) do
    data
    |> find_box(0, byte_size(data), "moov")
    |> case do
      nil -> %{}
      moov -> collect_track_timescales(data, moov.payload_offset, moov.end_offset, %{})
    end
  end

  def track_timescales(_data), do: %{}

  defp rewrite_boxes(data, offset, end_offset, state) do
    if offset + 8 <= end_offset do
      case read_box(data, offset, end_offset) do
        {:ok, %{type: type} = box} ->
          {data, state} =
            case type do
              "mfhd" -> maybe_rewrite_mfhd(data, box, state)
              "tfdt" -> maybe_rewrite_tfdt(data, box, state)
              _type -> {data, state}
            end

          {data, state} =
            if MapSet.member?(@container_boxes, type) do
              child_state = maybe_put_current_track_id(data, box, state)

              {data, child_state} =
                rewrite_boxes(data, box.payload_offset, box.end_offset, child_state)

              {data, %{child_state | current_track_id: state.current_track_id}}
            else
              {data, state}
            end

          rewrite_boxes(data, box.end_offset, end_offset, state)

        :error ->
          {data, state}
      end
    else
      {data, state}
    end
  end

  defp maybe_rewrite_mfhd(data, box, %{sequence_number: sequence_number} = state)
       when is_integer(sequence_number) and sequence_number >= 0 and sequence_number <= 0xFFFFFFFF do
    offset = box.payload_offset + 4

    with true <- offset + 4 <= box.end_offset,
         original_sequence_number <- read_u32(data, offset),
         first_sequence_number <- state.first_sequence_number || original_sequence_number,
         rewritten_sequence_number <-
           sequence_number + max(original_sequence_number - first_sequence_number, 0),
         true <- rewritten_sequence_number <= 0xFFFFFFFF do
      {put_u32(data, offset, rewritten_sequence_number),
       %{state | first_sequence_number: first_sequence_number}}
    else
      _other -> {data, state}
    end
  end

  defp maybe_rewrite_mfhd(data, _box, state), do: {data, state}

  defp maybe_rewrite_tfdt(data, box, state) do
    with base_decode_time when is_integer(base_decode_time) and base_decode_time >= 0 <-
           track_base_decode_time(state),
         {:ok, original_base_decode_time, version, base_offset} <- read_tfdt(data, box),
         track_key <- state.current_track_id || :default,
         first_base_decode_time <-
           Map.get(state.first_base_decode_time_by_track, track_key, original_base_decode_time),
         rewritten_base_decode_time <-
           base_decode_time + max(original_base_decode_time - first_base_decode_time, 0),
         {:ok, data} <- put_tfdt(data, version, base_offset, rewritten_base_decode_time) do
      {data,
       %{
         state
         | first_base_decode_time_by_track:
             Map.put(state.first_base_decode_time_by_track, track_key, first_base_decode_time)
       }}
    else
      _other -> {data, state}
    end
  end

  defp read_tfdt(data, box) do
    version_offset = box.payload_offset
    base_offset = box.payload_offset + 4

    cond do
      version_offset + 1 > box.end_offset ->
        :error

      byte_at(data, version_offset) == 1 and base_offset + 8 <= box.end_offset ->
        {:ok, read_u64(data, base_offset), 1, base_offset}

      byte_at(data, version_offset) == 0 and base_offset + 4 <= box.end_offset ->
        {:ok, read_u32(data, base_offset), 0, base_offset}

      true ->
        :error
    end
  end

  defp put_tfdt(data, 1, base_offset, value), do: {:ok, put_u64(data, base_offset, value)}

  defp put_tfdt(data, 0, base_offset, value) when value <= 0xFFFFFFFF,
    do: {:ok, put_u32(data, base_offset, value)}

  defp put_tfdt(_data, _version, _base_offset, _value), do: :error

  defp maybe_put_current_track_id(data, %{type: "traf"} = box, state) do
    %{state | current_track_id: traf_track_id(data, box)}
  end

  defp maybe_put_current_track_id(_data, _box, state), do: state

  defp traf_track_id(data, box) do
    data
    |> find_box(box.payload_offset, box.end_offset, "tfhd")
    |> case do
      nil -> nil
      tfhd -> read_tfhd_track_id(data, tfhd)
    end
  end

  defp read_tfhd_track_id(data, %{payload_offset: payload_offset, end_offset: end_offset}) do
    track_id_offset = payload_offset + 4

    if track_id_offset + 4 <= end_offset do
      read_u32(data, track_id_offset)
    end
  end

  defp track_base_decode_time(%{
         base_time_us: base_time_us,
         current_track_id: track_id,
         track_timescales: track_timescales
       })
       when is_integer(base_time_us) and base_time_us >= 0 and is_integer(track_id) and
              is_map(track_timescales) do
    case Map.get(track_timescales, track_id) do
      timescale when is_integer(timescale) and timescale > 0 ->
        div(base_time_us * timescale, 1_000_000)

      _other ->
        nil
    end
  end

  defp track_base_decode_time(%{base_decode_time: base_decode_time})
       when is_integer(base_decode_time) and base_decode_time >= 0 do
    base_decode_time
  end

  defp track_base_decode_time(_state), do: nil

  defp find_track_timescale(data, moov) do
    find_box(data, moov.payload_offset, moov.end_offset, "trak")
    |> case do
      nil -> nil
      trak -> trak_timescale(data, trak)
    end
  end

  defp trak_timescale(data, trak) do
    with %{payload_offset: mdia_start, end_offset: mdia_end} <-
           find_box(data, trak.payload_offset, trak.end_offset, "mdia"),
         %{payload_offset: mdhd_start, end_offset: mdhd_end} <-
           find_box(data, mdia_start, mdia_end, "mdhd") do
      read_mdhd_timescale(data, mdhd_start, mdhd_end)
    else
      _other -> nil
    end
  end

  defp trak_track_id(data, trak) do
    with %{payload_offset: tkhd_start, end_offset: tkhd_end} <-
           find_box(data, trak.payload_offset, trak.end_offset, "tkhd") do
      read_tkhd_track_id(data, tkhd_start, tkhd_end)
    else
      _other -> nil
    end
  end

  defp read_tkhd_track_id(data, payload_offset, end_offset) do
    cond do
      payload_offset + 1 > end_offset ->
        nil

      byte_at(data, payload_offset) == 1 and payload_offset + 24 <= end_offset ->
        data
        |> binary_part(payload_offset + 20, 4)
        |> u32()
        |> positive_integer()

      byte_at(data, payload_offset) == 0 and payload_offset + 16 <= end_offset ->
        data
        |> binary_part(payload_offset + 12, 4)
        |> u32()
        |> positive_integer()

      true ->
        nil
    end
  end

  defp read_mdhd_timescale(data, payload_offset, end_offset) do
    cond do
      payload_offset + 1 > end_offset ->
        nil

      byte_at(data, payload_offset) == 1 and payload_offset + 24 <= end_offset ->
        data
        |> binary_part(payload_offset + 20, 4)
        |> u32()
        |> positive_integer()

      byte_at(data, payload_offset) == 0 and payload_offset + 16 <= end_offset ->
        data
        |> binary_part(payload_offset + 12, 4)
        |> u32()
        |> positive_integer()

      true ->
        nil
    end
  end

  defp find_box(data, offset, end_offset, wanted_type) do
    if offset + 8 <= end_offset do
      case read_box(data, offset, end_offset) do
        {:ok, %{type: ^wanted_type} = box} ->
          box

        {:ok, box} ->
          found =
            if MapSet.member?(@container_boxes, box.type) do
              find_box(data, box.payload_offset, box.end_offset, wanted_type)
            end

          found || find_box(data, box.end_offset, end_offset, wanted_type)

        :error ->
          nil
      end
    end
  end

  defp collect_track_timescales(data, offset, end_offset, acc) do
    if offset + 8 <= end_offset do
      case read_box(data, offset, end_offset) do
        {:ok, %{type: "trak"} = trak} ->
          acc =
            case {trak_track_id(data, trak), trak_timescale(data, trak)} do
              {track_id, timescale}
              when is_integer(track_id) and track_id > 0 and is_integer(timescale) and
                     timescale > 0 ->
                Map.put(acc, track_id, timescale)

              _other ->
                acc
            end

          collect_track_timescales(data, trak.end_offset, end_offset, acc)

        {:ok, box} ->
          collect_track_timescales(data, box.end_offset, end_offset, acc)

        :error ->
          acc
      end
    else
      acc
    end
  end

  defp read_box(data, offset, end_offset) do
    remaining = end_offset - offset

    with true <- remaining >= 8,
         <<size32::32, type::binary-size(4)>> <- binary_part(data, offset, 8),
         {:ok, size, header_size} <- box_size(data, offset, remaining, size32),
         true <- size >= header_size,
         true <- size <= remaining do
      {:ok,
       %{
         type: type,
         offset: offset,
         size: size,
         header_size: header_size,
         payload_offset: offset + header_size,
         end_offset: offset + size
       }}
    else
      _other -> :error
    end
  end

  defp box_size(_data, _offset, remaining, 0), do: {:ok, remaining, 8}
  defp box_size(_data, _offset, _remaining, size32) when size32 > 1, do: {:ok, size32, 8}

  defp box_size(data, offset, remaining, 1) when remaining >= 16 do
    <<_size32::32, _type::binary-size(4), large_size::64>> = binary_part(data, offset, 16)
    {:ok, large_size, 16}
  end

  defp box_size(_data, _offset, _remaining, _size32), do: :error

  defp read_u32(data, offset) do
    <<value::32>> = binary_part(data, offset, 4)
    value
  end

  defp read_u64(data, offset) do
    <<value::64>> = binary_part(data, offset, 8)
    value
  end

  defp put_u32(data, offset, value) do
    <<prefix::binary-size(offset), _old::binary-size(4), suffix::binary>> = data
    <<prefix::binary, value::32, suffix::binary>>
  end

  defp put_u64(data, offset, value) do
    <<prefix::binary-size(offset), _old::binary-size(8), suffix::binary>> = data
    <<prefix::binary, value::64, suffix::binary>>
  end

  defp u32(<<value::32>>), do: value

  defp byte_at(data, offset) do
    :binary.at(data, offset)
  end

  defp positive_integer(value) when is_integer(value) and value > 0, do: value
  defp positive_integer(_value), do: nil
end
