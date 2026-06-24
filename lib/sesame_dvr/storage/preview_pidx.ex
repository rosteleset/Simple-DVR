defmodule SesameDvr.Storage.PreviewPidx do
  @moduledoc false

  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @header_size 4_096
  @data_offset @header_size * 2
  @header_magic <<"SESAME_PIDX_HDR1">>
  @record_magic <<"PIDXREC1">>
  @kinds %{preview_hour: 1, preview_camera: 2}
  @kind_names Map.new(@kinds, fn {name, id} -> {id, name} end)

  def pidx_path?(path) when is_binary(path), do: String.ends_with?(path, ".pidx")

  def load_records(path, kind, opts \\ []) when is_binary(path) and is_atom(kind) do
    with {:ok, kind_id} <- kind_id(kind),
         {:ok, body} <- RawFileIO.read(path, Keyword.put_new(opts, :source, :preview_pidx_load)),
         {:ok, header} <- decode_best_header(body, kind_id),
         {:ok, records} <- decode_records(body, header) do
      {:ok, %{header: header, records: records}}
    else
      _other -> :error
    end
  end

  def write_snapshot(path, kind, index, phase, opts \\ [])
      when is_binary(path) and is_atom(kind) and is_map(index) and is_atom(phase) do
    with {:ok, kind_id} <- kind_id(kind) do
      record =
        encode_record(
          kind_id,
          1,
          %{type: :snapshot, index: index},
          Keyword.get(opts, :compression_level, 6)
        )

      committed_offset = @data_offset + byte_size(record)
      header = encode_header(kind_id, 0, 1, 1, committed_offset, updated_at_unix(index))
      empty_header = <<0::size(@header_size * 8)>>
      payload = <<header::binary, empty_header::binary, record::binary>>
      tmp_path = RawFileIO.tmp_path(path)
      raw_opts = Keyword.put_new(opts, :source, :preview_pidx_snapshot)

      with :ok <- IndexWriteBudget.charge(opts, phase, byte_size(payload)),
           :ok <- RawFileIO.mkdir_p(Path.dirname(path), raw_opts),
           :ok <- RawFileIO.write(tmp_path, payload, raw_opts),
           :ok <- RawFileIO.rename(tmp_path, path, raw_opts) do
        {:ok, index}
      else
        {:error, _reason} = error ->
          _ = RawFileIO.rm(tmp_path, raw_opts)
          error
      end
    end
  end

  def append_record(path, kind, record, phase, opts \\ [])
      when is_binary(path) and is_atom(kind) and is_map(record) and is_atom(phase) do
    with {:ok, kind_id} <- kind_id(kind),
         {:ok, header} <- load_header(path, kind_id, opts) do
      sequence = header.generation + 1

      record_payload =
        encode_record(
          kind_id,
          sequence,
          record,
          Keyword.get(opts, :compression_level, 0)
        )

      committed_offset = header.committed_offset + byte_size(record_payload)
      slot = if header.slot == 0, do: 1, else: 0

      header_payload =
        encode_header(
          kind_id,
          slot,
          sequence,
          header.record_count + 1,
          committed_offset,
          System.system_time(:second)
        )

      writes = [
        {header.committed_offset, record_payload},
        {header_offset(slot), header_payload}
      ]

      bytes = byte_size(record_payload) + byte_size(header_payload)
      raw_opts = Keyword.put_new(opts, :source, :preview_pidx_append)

      with :ok <- IndexWriteBudget.charge(opts, phase, bytes),
           :ok <- RawFileIO.pwrite(path, writes, raw_opts) do
        :ok
      end
    else
      :error -> {:error, :pidx_not_found}
      {:error, _reason} = error -> error
    end
  end

  defp load_header(path, kind_id, _opts) do
    case RawFileIO.read_range(path, 0, @data_offset) do
      {:ok, headers} -> decode_best_header(headers, kind_id)
      _other -> :error
    end
  rescue
    _error -> :error
  end

  defp decode_best_header(body, kind_id) when byte_size(body) >= @data_offset do
    [
      decode_header(binary_part(body, 0, @header_size), kind_id),
      decode_header(binary_part(body, @header_size, @header_size), kind_id)
    ]
    |> Enum.filter(&match?({:ok, _header}, &1))
    |> Enum.map(fn {:ok, header} -> header end)
    |> Enum.max_by(& &1.generation, fn -> nil end)
    |> case do
      nil -> :error
      header -> {:ok, header}
    end
  end

  defp decode_best_header(_body, _kind_id), do: :error

  defp decode_header(
         <<
           @header_magic,
           @version::16,
           kind_id::8,
           slot::8,
           generation::64,
           updated_at_unix::signed-64,
           record_count::64,
           committed_offset::64,
           crc::32,
           _rest::binary
         >> = header,
         kind_id
       )
       when slot in [0, 1] and committed_offset >= @data_offset do
    prefix_len = 16 + 2 + 1 + 1 + 8 + 8 + 8 + 8
    prefix = binary_part(header, 0, prefix_len)

    if :erlang.crc32(prefix) == crc do
      {:ok,
       %{
         version: @version,
         kind: Map.fetch!(@kind_names, kind_id),
         kind_id: kind_id,
         slot: slot,
         generation: generation,
         updated_at_unix: updated_at_unix,
         record_count: record_count,
         committed_offset: committed_offset
       }}
    else
      :error
    end
  end

  defp decode_header(_header, _kind_id), do: :error

  defp decode_records(body, %{kind_id: kind_id, committed_offset: committed_offset}) do
    available_offset = min(committed_offset, byte_size(body))
    do_decode_records(body, kind_id, @data_offset, available_offset, [])
  end

  defp do_decode_records(_body, _kind_id, offset, limit, acc) when offset >= limit do
    {:ok, Enum.reverse(acc)}
  end

  defp do_decode_records(body, kind_id, offset, limit, acc) do
    header_size = 8 + 2 + 1 + 1 + 8 + 4 + 4

    with true <- offset + header_size <= limit,
         <<
           @record_magic,
           @version::16,
           ^kind_id::8,
           _flags::8,
           sequence::64,
           payload_len::32,
           payload_crc::32
         >> <- binary_part(body, offset, header_size),
         payload_offset = offset + header_size,
         true <- payload_offset + payload_len <= limit,
         payload <- binary_part(body, payload_offset, payload_len),
         true <- :erlang.crc32(payload) == payload_crc,
         {:ok, term} <- decode_payload(payload) do
      record = Map.put(term, :pidx_sequence, sequence)
      do_decode_records(body, kind_id, payload_offset + payload_len, limit, [record | acc])
    else
      _other -> :error
    end
  end

  defp encode_header(kind_id, slot, generation, record_count, committed_offset, updated_at_unix) do
    prefix =
      <<
        @header_magic::binary,
        @version::16,
        kind_id::8,
        slot::8,
        generation::64,
        updated_at_unix::signed-64,
        record_count::64,
        committed_offset::64
      >>

    crc = :erlang.crc32(prefix)
    header = <<prefix::binary, crc::32>>
    padding_size = @header_size - byte_size(header)
    <<header::binary, 0::size(padding_size * 8)>>
  end

  defp encode_record(kind_id, sequence, record, compression_level) do
    payload = encode_payload(record, compression_level)

    <<
      @record_magic::binary,
      @version::16,
      kind_id::8,
      0::8,
      sequence::64,
      byte_size(payload)::32,
      :erlang.crc32(payload)::32,
      payload::binary
    >>
  end

  defp encode_payload(term, compression_level)
       when is_integer(compression_level) and compression_level > 0,
       do: :erlang.term_to_binary(term, compressed: min(compression_level, 9))

  defp encode_payload(term, _compression_level), do: :erlang.term_to_binary(term)

  defp decode_payload(payload) do
    {:ok, :erlang.binary_to_term(payload)}
  rescue
    ArgumentError -> :error
  end

  defp header_offset(0), do: 0
  defp header_offset(1), do: @header_size

  defp kind_id(kind) do
    case Map.fetch(@kinds, kind) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :unknown_pidx_kind}
    end
  end

  defp updated_at_unix(%{updated_at_unix: updated_at_unix}) when is_integer(updated_at_unix),
    do: updated_at_unix

  defp updated_at_unix(_index), do: System.system_time(:second)
end
