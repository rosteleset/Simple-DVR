defmodule SesameDvr.Storage.RawFileIO do
  @moduledoc false

  @chunk_size 1_048_576

  def tmp_path(path) when is_binary(path) do
    suffix = :erlang.unique_integer([:monotonic, :positive])
    "#{path}.#{System.os_time(:nanosecond)}-#{suffix}.tmp"
  end

  def read(path) when is_binary(path) do
    case :file.open(path, [:read, :raw, :binary]) do
      {:ok, file} ->
        result = read_chunks(file, [])
        _ = :file.close(file)
        result

      {:error, _reason} = error ->
        error
    end
  end

  def write(path, payload) when is_binary(path) and is_binary(payload) do
    # Index writers run on many shards; File.write/File.read route through
    # Erlang's single file_server_2 and become a VM-wide hot-path bottleneck.
    # Raw file handles keep these small term-index writes on the calling shard.
    with {:ok, file} <- :file.open(path, [:write, :raw, :binary]) do
      write_and_close(file, payload)
    end
  end

  def append(path, payload) when is_binary(path) and is_binary(payload) do
    with {:ok, file} <- :file.open(path, [:append, :raw, :binary]) do
      write_and_close(file, payload)
    end
  end

  def stat(path) when is_binary(path) do
    if function_exported?(:prim_file, :read_file_info, 2) do
      case :prim_file.read_file_info(path, time: :universal) do
        {:ok, record} -> {:ok, File.Stat.from_record(record)}
        {:error, _reason} = error -> error
      end
    else
      File.stat(path)
    end
  end

  def rename(source, target) when is_binary(source) and is_binary(target) do
    if function_exported?(:prim_file, :rename, 2) do
      :prim_file.rename(source, target)
    else
      File.rename(source, target)
    end
  end

  defp read_chunks(file, acc) do
    case :file.read(file, @chunk_size) do
      {:ok, chunk} -> read_chunks(file, [chunk | acc])
      :eof -> {:ok, acc |> Enum.reverse() |> IO.iodata_to_binary()}
      {:error, _reason} = error -> error
    end
  end

  defp write_and_close(file, payload) do
    write_result = :file.write(file, payload)
    close_result = :file.close(file)

    case {write_result, close_result} do
      {:ok, :ok} -> :ok
      {{:error, _reason} = error, _close_result} -> error
      {:ok, {:error, _reason} = error} -> error
    end
  end
end
