defmodule SesameDvr.Storage.IndexWal.Checkpoint do
  @moduledoc false

  alias SesameDvr.Storage.RawFileIO

  @version 1
  @filename "checkpoints.term"

  def path(root) when is_binary(root), do: Path.join(root, @filename)

  def load(root) when is_binary(root) do
    with {:ok, body} <- RawFileIO.read(path(root)),
         %{version: @version, shards: shards} when is_map(shards) <-
           :erlang.binary_to_term(body, [:safe]) do
      shards
      |> Enum.flat_map(fn
        {shard, %{offset: offset} = checkpoint}
        when is_integer(shard) and shard >= 0 and is_integer(offset) and offset >= 0 ->
          [{shard, checkpoint}]

        _other ->
          []
      end)
      |> Map.new()
    else
      _missing_or_invalid -> %{}
    end
  rescue
    _error -> %{}
  end

  def mark(root, shard, offset, metadata \\ %{})
      when is_binary(root) and is_integer(shard) and shard >= 0 and is_integer(offset) and
             offset >= 0 do
    checkpoints = load(root)

    checkpoint = %{
      offset: offset,
      metadata: normalize_metadata(metadata),
      updated_at_unix_ms: System.system_time(:millisecond)
    }

    save(root, Map.put(checkpoints, shard, checkpoint))
  end

  def offset(checkpoints, shard) when is_map(checkpoints) and is_integer(shard) do
    case Map.get(checkpoints, shard) do
      %{offset: offset} when is_integer(offset) and offset >= 0 -> offset
      _missing -> 0
    end
  end

  def stats(root, checkpoints \\ nil) when is_binary(root) do
    checkpoints = if is_map(checkpoints), do: checkpoints, else: load(root)

    %{
      path: path(root),
      shards: map_size(checkpoints),
      bytes: checkpoints |> Map.values() |> Enum.map(& &1.offset) |> Enum.sum(),
      updatedAtUnixMs:
        checkpoints
        |> Map.values()
        |> Enum.map(&Map.get(&1, :updated_at_unix_ms))
        |> Enum.filter(&is_integer/1)
        |> Enum.max(fn -> nil end)
    }
  end

  defp save(root, checkpoints) when is_binary(root) and is_map(checkpoints) do
    tmp_path = "#{path(root)}.#{System.unique_integer([:positive])}.tmp"

    payload =
      %{
        version: @version,
        updated_at_unix_ms: System.system_time(:millisecond),
        shards: checkpoints
      }
      |> :erlang.term_to_binary()

    with :ok <- File.mkdir_p(root),
         :ok <- RawFileIO.write(tmp_path, payload),
         :ok <- RawFileIO.rename(tmp_path, path(root)) do
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  defp normalize_metadata(metadata) when is_map(metadata), do: metadata
  defp normalize_metadata(_metadata), do: %{}
end
