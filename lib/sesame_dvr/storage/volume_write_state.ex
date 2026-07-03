defmodule SesameDvr.Storage.VolumeWriteState do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @dir ".sesame-dvr"
  @filename "volume_write_state.term"

  def path(%Volume{root: root}) when is_binary(root) do
    Path.join([root, @dir, @filename])
  end

  # Volume-resident state file: all its IO rides the catalog lane so it queues in the
  # shared scheduler/native-gateway ledger instead of hitting the volume directly.
  defp io_opts(%Volume{} = volume, opts) do
    opts
    |> Keyword.put_new(:io_lane, :catalog_volume_index)
    |> Keyword.put_new(:io_volume, {:volume, volume.id, volume.root})
  end

  def load(%Volume{} = volume) do
    with {:ok, body} <- RawFileIO.read(path(volume), io_opts(volume, [])),
         {:ok, state} <- decode(body),
         :ok <- validate(state) do
      {:ok, state}
    else
      _other -> :error
    end
  end

  def load_latest(volumes) when is_list(volumes) do
    volumes
    |> Enum.flat_map(fn
      %Volume{} = volume ->
        case load(volume) do
          {:ok, state} -> [state]
          :error -> []
        end

      _other ->
        []
    end)
    |> Enum.max_by(&Map.get(&1, :updated_at_unix_ms, 0), fn -> nil end)
    |> case do
      nil -> :error
      state -> {:ok, state}
    end
  end

  def save(%Volume{} = volume, state, opts \\ []) when is_map(state) do
    state =
      state
      |> Map.put(:version, @version)
      |> Map.put_new(:updated_at_unix_ms, System.system_time(:millisecond))

    state_path = path(volume)
    tmp_path = RawFileIO.tmp_path(state_path)
    compression_level = Keyword.get(opts, :compression_level, 6)
    payload = encode(state, compression_level)

    io_opts = io_opts(volume, opts)

    with :ok <- write_tmp_state(state_path, tmp_path, payload, io_opts),
         :ok <- RawFileIO.rename(tmp_path, state_path, io_opts) do
      :ok
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, io_opts)
        error
    end
  end

  def save_all(volumes, cursors, opts \\ []) when is_list(volumes) and is_map(cursors) do
    state = %{
      version: @version,
      updated_at_unix_ms: System.system_time(:millisecond),
      cursors: cursors
    }

    results =
      Enum.map(volumes, fn
        %Volume{} = volume -> {volume.id, save(volume, state, opts)}
        other -> {inspect(other), {:error, :invalid_volume}}
      end)

    errors = Enum.filter(results, fn {_id, result} -> result != :ok end)

    case errors do
      [] -> :ok
      _errors -> {:error, errors}
    end
  end

  defp encode(state, compression_level)
       when is_integer(compression_level) and compression_level > 0 do
    :erlang.term_to_binary(state, compressed: min(compression_level, 9))
  end

  defp encode(state, _compression_level), do: :erlang.term_to_binary(state)

  defp write_tmp_state(state_path, tmp_path, payload, opts) do
    state_dir = Path.dirname(state_path)

    if Keyword.get(opts, :assume_state_dir_exists, false) do
      write_tmp_state_assuming_dir(state_dir, tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(state_dir, opts) do
        RawFileIO.write(tmp_path, payload, opts)
      end
    end
  end

  defp write_tmp_state_assuming_dir(state_dir, tmp_path, payload, opts) do
    case RawFileIO.write(tmp_path, payload, opts) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(state_dir, opts) do
          RawFileIO.write(tmp_path, payload, opts)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp decode(body) do
    # DVR-owned local snapshots may contain atoms that are not preloaded in a
    # fresh helper VM. Validate the decoded shape immediately after reading.
    case :erlang.binary_to_term(body) do
      %{version: @version} = state -> {:ok, state}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp validate(%{updated_at_unix_ms: updated_at, cursors: cursors})
       when is_integer(updated_at) and is_map(cursors) do
    :ok
  end

  defp validate(_state), do: :error
end
