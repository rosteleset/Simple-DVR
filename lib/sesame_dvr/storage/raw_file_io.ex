defmodule SesameDvr.Storage.RawFileIO do
  @moduledoc false

  alias SesameDvr.DiskIoScheduler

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

  def write(path, payload, opts \\ []) when is_binary(path) and is_binary(payload) do
    schedule_raw_io(path, opts, %{bytes: payload_bytes(payload), files: 1, ops: 1}, fn ->
      do_write(path, payload)
    end)
  end

  def append(path, payload, opts \\ []) when is_binary(path) do
    schedule_raw_io(path, opts, %{bytes: payload_bytes(payload), files: 1, ops: 1}, fn ->
      do_append(path, payload)
    end)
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

  def rename(source, target, opts \\ []) when is_binary(source) and is_binary(target) do
    schedule_raw_io(target, opts, %{files: 1, ops: 1}, fn ->
      do_rename(source, target)
    end)
  end

  def rm(path, opts \\ []) when is_binary(path) do
    schedule_raw_io(path, opts, %{files: 1, ops: 1}, fn ->
      do_rm(path)
    end)
  end

  def rmdir(path, opts \\ []) when is_binary(path) do
    schedule_raw_io(path, opts, %{dirs: 1, ops: 1}, fn ->
      do_rmdir(path)
    end)
  end

  def rm_rf(path, opts \\ []) when is_binary(path) do
    schedule_raw_io(path, opts, &rm_rf_metrics/1, fn ->
      do_rm_rf(path, opts)
    end)
  end

  defp do_write(path, payload) do
    # Index writers run on many shards; File.write/File.read route through
    # Erlang's single file_server_2 and become a VM-wide hot-path bottleneck.
    # Raw file handles keep these small term-index writes on the calling shard.
    with {:ok, file} <- :file.open(path, [:write, :raw, :binary]) do
      write_and_close(file, payload)
    end
  end

  defp do_append(path, payload) do
    with {:ok, file} <- :file.open(path, [:append, :raw, :binary]) do
      write_and_close(file, payload)
    end
  end

  defp do_rename(source, target) do
    if function_exported?(:prim_file, :rename, 2) do
      :prim_file.rename(source, target)
    else
      File.rename(source, target)
    end
  end

  defp do_rm(path), do: File.rm(path)
  defp do_rmdir(path), do: File.rmdir(path)

  defp do_rm_rf(path, opts) do
    expanded = Path.expand(path)

    cond do
      unsafe_rm_rf_path?(expanded) ->
        {:error, :unsafe_path}

      not File.exists?(expanded) ->
        :missing

      rm = Keyword.get_lazy(opts, :rm_command, fn -> System.find_executable("rm") end) ->
        case System.cmd(rm, ["-rf", "--", expanded], stderr_to_stdout: true) do
          {_output, 0} -> :ok
          {output, status} -> {:error, {:rm_rf_failed, status, String.slice(output, 0, 500)}}
        end

      true ->
        case File.rm_rf(expanded) do
          {:ok, []} -> :missing
          {:ok, _deleted} -> :ok
          {:error, reason, _path} -> {:error, reason}
        end
    end
  end

  defp unsafe_rm_rf_path?("/"), do: true
  defp unsafe_rm_rf_path?(path) when path in ["", ".", ".."], do: true
  defp unsafe_rm_rf_path?(_path), do: false

  defp schedule_raw_io(path, opts, metric_spec, fun) do
    case Keyword.get(opts, :io_lane) do
      nil ->
        fun.()

      lane ->
        volume = Keyword.get(opts, :io_volume, {:path, path})

        DiskIoScheduler.run(lane, volume, fun,
          scheduler: Keyword.get(opts, :scheduler, DiskIoScheduler),
          metrics: &raw_io_metrics(&1, metric_spec)
        )
    end
  end

  defp raw_io_metrics(result, metric_fun) when is_function(metric_fun, 1), do: metric_fun.(result)
  defp raw_io_metrics(:ok, metrics) when is_map(metrics), do: metrics
  defp raw_io_metrics({:ok, _value}, metrics) when is_map(metrics), do: metrics
  defp raw_io_metrics(_result, _metrics), do: %{}

  defp rm_rf_metrics(:ok), do: %{dirs: 1, ops: 1}
  defp rm_rf_metrics(_result), do: %{}

  defp payload_bytes(payload) do
    try do
      IO.iodata_length(payload)
    rescue
      _error -> 0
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
