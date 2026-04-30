defmodule SimpleMediaServer.DVR.MP4SegmentInfo do
  @moduledoc false

  @container_boxes MapSet.new(["moof", "traf"])
  @cache_table __MODULE__
  @cache_max_entries 100_000

  def for_file(path) when is_binary(path) do
    with {:ok, %{size: size, mtime: mtime}} when size > 0 <- File.stat(path) do
      cached_or_parse(path, size, mtime)
    else
      {:ok, %{size: _size}} -> {:error, :empty_file}
      {:error, reason} -> {:error, reason}
    end
  end

  def for_file(_path), do: {:error, :invalid_path}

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

        [] ->
          result = parse_path(path, size)

          if match?({:ok, _info}, result) do
            prune_cache_if_needed(table)
            :ets.insert(table, {key, result})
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

  defp prune_cache_if_needed(table) do
    case :ets.info(table, :size) do
      size when is_integer(size) and size >= @cache_max_entries ->
        :ets.delete_all_objects(table)

      _size ->
        :ok
    end
  end

  defp parse_path(path, size) do
    with {:ok, result} <- File.open(path, [:read, :binary], &parse_file(&1, size)) do
      result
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
      {:ok,
       %{
         init: %{offset: 0, length: moov_end},
         media: %{offset: moov_end, length: size - moov_end},
         base_decode_time: first_base_decode_time(io, boxes)
       }}
    else
      false -> {:error, :missing_media_range}
      {:error, reason} -> {:error, reason}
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
