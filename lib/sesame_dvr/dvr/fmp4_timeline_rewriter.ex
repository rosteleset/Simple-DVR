defmodule SesameDvr.DVR.FMP4TimelineRewriter do
  @moduledoc false

  @container_boxes MapSet.new(["moof", "traf", "moov", "trak", "mdia"])

  def rewrite_media_timeline(data, opts) when is_binary(data) and is_list(opts) do
    sequence_number = Keyword.get(opts, :sequence_number)
    base_decode_time = Keyword.get(opts, :base_decode_time)

    data
    |> rewrite_boxes(0, byte_size(data), sequence_number, base_decode_time)
    |> then(&{:ok, &1})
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

  defp rewrite_boxes(data, offset, end_offset, sequence_number, base_decode_time) do
    if offset + 8 <= end_offset do
      case read_box(data, offset, end_offset) do
        {:ok, %{type: type} = box} ->
          data =
            case type do
              "mfhd" -> maybe_rewrite_mfhd(data, box, sequence_number)
              "tfdt" -> maybe_rewrite_tfdt(data, box, base_decode_time)
              _type -> data
            end

          data =
            if MapSet.member?(@container_boxes, type) do
              rewrite_boxes(
                data,
                box.payload_offset,
                box.end_offset,
                sequence_number,
                base_decode_time
              )
            else
              data
            end

          rewrite_boxes(data, box.end_offset, end_offset, sequence_number, base_decode_time)

        :error ->
          data
      end
    else
      data
    end
  end

  defp maybe_rewrite_mfhd(data, _box, nil), do: data

  defp maybe_rewrite_mfhd(data, box, sequence_number)
       when is_integer(sequence_number) and sequence_number >= 0 and sequence_number <= 0xFFFFFFFF do
    offset = box.payload_offset + 4

    if offset + 4 <= box.end_offset do
      put_u32(data, offset, sequence_number)
    else
      data
    end
  end

  defp maybe_rewrite_mfhd(data, _box, _sequence_number), do: data

  defp maybe_rewrite_tfdt(data, _box, nil), do: data

  defp maybe_rewrite_tfdt(data, box, base_decode_time)
       when is_integer(base_decode_time) and base_decode_time >= 0 do
    version_offset = box.payload_offset
    base_offset = box.payload_offset + 4

    cond do
      version_offset + 1 > box.end_offset ->
        data

      byte_at(data, version_offset) == 1 and base_offset + 8 <= box.end_offset ->
        put_u64(data, base_offset, base_decode_time)

      byte_at(data, version_offset) == 0 and base_decode_time <= 0xFFFFFFFF and
          base_offset + 4 <= box.end_offset ->
        put_u32(data, base_offset, base_decode_time)

      true ->
        data
    end
  end

  defp maybe_rewrite_tfdt(data, _box, _base_decode_time), do: data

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
