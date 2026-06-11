defmodule SesameDvr.Storage.RawFileIO do
  @moduledoc false

  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Native.FFmpegIngest

  @chunk_size 1_048_576
  @native_file_ops_env "SESAME_DVR_NATIVE_FILE_OPS_ENABLED"
  @native_file_ops_key {__MODULE__, :native_file_ops_enabled}
  @stats_table __MODULE__.Stats

  def configure_native_file_ops(enabled) when is_boolean(enabled) do
    :persistent_term.put(@native_file_ops_key, enabled)
    :ok
  end

  def native_file_ops_enabled? do
    case :persistent_term.get(@native_file_ops_key, :unset) do
      :unset ->
        enabled =
          case Application.get_env(:sesame_dvr, :native_file_ops_enabled, :unset) do
            :unset -> truthy?(System.get_env(@native_file_ops_env))
            value -> truthy?(value)
          end

        :persistent_term.put(@native_file_ops_key, enabled)
        enabled

      value ->
        value == true
    end
  end

  def tmp_path(path) when is_binary(path) do
    suffix = :erlang.unique_integer([:monotonic, :positive])
    "#{path}.#{System.os_time(:nanosecond)}-#{suffix}.tmp"
  end

  def stats do
    rows =
      @stats_table
      |> ensure_stats_table()
      |> :ets.tab2list()
      |> Enum.map(&stats_row/1)
      |> Enum.sort_by(fn row -> {-Map.get(row, :totalMs, 0), -Map.get(row, :calls, 0)} end)

    %{
      operations: rows,
      totals: stats_totals(rows)
    }
  end

  def reset_stats do
    @stats_table
    |> ensure_stats_table()
    |> :ets.delete_all_objects()

    :ok
  end

  def read(path) when is_binary(path) do
    with_raw_metric(:read, fn ->
      case raw_read_file(path) do
        :unavailable ->
          read_open(path)

        {:error, _reason} = error ->
          error

        {:ok, data} ->
          {:ok, IO.iodata_to_binary(data)}
      end
    end)
  end

  def read_tail(path, max_bytes)
      when is_binary(path) and is_integer(max_bytes) and max_bytes >= 0 do
    with_raw_metric(:read_tail, fn ->
      with {:ok, %{size: size}} <- stat(path),
           {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
        offset = max(size - max_bytes, 0)
        _ = :file.position(file, offset)

        result =
          case :file.read(file, max_bytes) do
            {:ok, data} -> {:ok, IO.iodata_to_binary(data)}
            :eof -> {:ok, ""}
            {:error, _reason} = error -> error
          end

        _ = :file.close(file)
        result
      end
    end)
  end

  defp read_open(path) do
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
    bytes = payload_bytes(payload)

    with_raw_metric(:write, [bytes: bytes], fn ->
      schedule_raw_io(path, opts, %{bytes: bytes, files: 1, ops: 1}, fn ->
        do_write(path, payload)
      end)
    end)
  end

  def append(path, payload, opts \\ []) when is_binary(path) do
    bytes = payload_bytes(payload)

    with_raw_metric(:append, [bytes: bytes], fn ->
      schedule_raw_io(path, opts, %{bytes: bytes, files: 1, ops: 1}, fn ->
        do_append(path, payload)
      end)
    end)
  end

  def pwrite(path, writes, opts \\ []) when is_binary(path) and is_list(writes) do
    bytes =
      Enum.reduce(writes, 0, fn
        {_offset, payload}, acc -> acc + payload_bytes(payload)
        _other, acc -> acc
      end)

    with_raw_metric(:pwrite, [bytes: bytes, items: length(writes)], fn ->
      schedule_raw_io(path, opts, %{bytes: bytes, files: 1, ops: length(writes)}, fn ->
        do_pwrite(path, writes)
      end)
    end)
  end

  def stat(path) when is_binary(path) do
    with_raw_metric(:stat, fn -> do_stat(path) end)
  end

  def exists?(path) when is_binary(path) do
    with_raw_metric(:exists, fn ->
      case do_stat(path) do
        {:ok, _stat} -> true
        {:error, _reason} -> false
      end
    end)
  end

  def regular?(path) when is_binary(path) do
    with_raw_metric(:regular, fn ->
      case do_stat(path) do
        {:ok, %{type: :regular}} -> true
        _other -> false
      end
    end)
  end

  def dir?(path) when is_binary(path) do
    with_raw_metric(:dir, fn ->
      case do_stat(path) do
        {:ok, %{type: :directory}} -> true
        _other -> false
      end
    end)
  end

  def ls(path) when is_binary(path) do
    with_raw_metric(:ls, fn ->
      case raw_list_dir(path) do
        :unavailable ->
          File.ls(path)

        {:ok, entries} ->
          {:ok, Enum.map(entries, &entry_to_string/1)}

        {:error, _reason} = error ->
          error
      end
    end)
  end

  def mkdir_p(path) when is_binary(path) do
    with_raw_metric(:mkdir_p, fn ->
      path
      |> Path.expand()
      |> do_mkdir_p()
    end)
  end

  def rename(source, target, opts \\ []) when is_binary(source) and is_binary(target) do
    with_raw_metric(:rename, fn ->
      schedule_raw_io(target, opts, %{files: 1, ops: 1}, fn ->
        do_rename(source, target)
      end)
    end)
  end

  def rm(path, opts \\ []) when is_binary(path) do
    with_raw_metric(:rm, fn ->
      schedule_raw_io(path, opts, %{files: 1, ops: 1}, fn ->
        do_rm(path)
      end)
    end)
  end

  def rmdir(path, opts \\ []) when is_binary(path) do
    with_raw_metric(:rmdir, fn ->
      schedule_raw_io(path, opts, %{dirs: 1, ops: 1}, fn ->
        do_rmdir(path)
      end)
    end)
  end

  def rm_rf(path, opts \\ []) when is_binary(path) do
    with_raw_metric(:rm_rf, fn ->
      schedule_raw_io(path, opts, &rm_rf_metrics/1, fn ->
        do_rm_rf(path, opts)
      end)
    end)
  end

  def rm_batch(paths, recursive? \\ false, opts \\ [])
      when is_list(paths) and is_boolean(recursive?) and is_list(opts) do
    with_raw_metric(:rm_batch, [items: length(paths)], fn ->
      expanded_paths = Enum.map(paths, &Path.expand/1)

      cond do
        Enum.any?(expanded_paths, &unsafe_rm_rf_path?/1) ->
          {:error, :unsafe_path}

        true ->
          schedule_raw_io(
            List.first(expanded_paths) || "",
            opts,
            %{ops: length(expanded_paths)},
            fn ->
              if native_file_ops_enabled?() do
                case FFmpegIngest.raw_file_rm_batch(expanded_paths, recursive?) do
                  :unavailable -> {:error, :unavailable}
                  result -> result
                end
              else
                {:error, :disabled}
              end
            end
          )
      end
    end)
  end

  defp do_stat(path) do
    case raw_file_info(path) do
      :unavailable -> File.stat(path)
      result -> result
    end
  end

  defp legacy_exists?(path) when is_binary(path) do
    case do_stat(path) do
      {:ok, _stat} -> true
      {:error, _reason} -> false
    end
  end

  defp do_mkdir_p("/"), do: :ok
  defp do_mkdir_p(""), do: :ok

  defp do_mkdir_p(path) do
    cond do
      legacy_dir?(path) ->
        :ok

      true ->
        parent = Path.dirname(path)

        with :ok <- do_mkdir_p(parent) do
          case raw_make_dir(path) do
            :ok -> :ok
            {:error, :eexist} -> if(legacy_dir?(path), do: :ok, else: {:error, :eexist})
            {:error, _reason} = error -> error
          end
        end
    end
  end

  defp legacy_dir?(path) when is_binary(path) do
    case do_stat(path) do
      {:ok, %{type: :directory}} -> true
      _other -> false
    end
  end

  defp do_write(path, payload) do
    # Index writers run on many shards; File.write/File.read route through
    # Erlang's single file_server_2 and become a VM-wide hot-path bottleneck.
    # Raw file handles keep these small term-index writes on the calling shard.
    case native_raw_file_write(path, payload, false) do
      :unavailable ->
        with {:ok, file} <- :file.open(path, [:write, :raw, :binary]) do
          write_and_close(file, payload)
        end

      result ->
        result
    end
  end

  defp do_append(path, payload) do
    case native_raw_file_write(path, payload, true) do
      :unavailable ->
        with {:ok, file} <- :file.open(path, [:append, :raw, :binary]) do
          write_and_close(file, payload)
        end

      result ->
        result
    end
  end

  defp do_pwrite(path, writes) do
    with {:ok, file} <- :file.open(path, [:read, :write, :raw, :binary]) do
      result =
        Enum.reduce_while(writes, :ok, fn
          {offset, payload}, :ok when is_integer(offset) and offset >= 0 and is_binary(payload) ->
            case :file.pwrite(file, offset, payload) do
              :ok -> {:cont, :ok}
              {:error, _reason} = error -> {:halt, error}
            end

          _other, :ok ->
            {:halt, {:error, :bad_pwrite}}
        end)

      close_result = :file.close(file)

      case {result, close_result} do
        {:ok, :ok} -> :ok
        {{:error, _reason} = error, _close_result} -> error
        {:ok, {:error, _reason} = error} -> error
      end
    end
  end

  defp do_rename(source, target) do
    case native_raw_file_result(:raw_file_rename, [source, target]) do
      :unavailable ->
        if function_exported?(:prim_file, :rename, 2) do
          :prim_file.rename(source, target)
        else
          File.rename(source, target)
        end

      result ->
        result
    end
  end

  defp do_rm(path) do
    case native_raw_file_result(:raw_file_rm, [path]) do
      :unavailable -> File.rm(path)
      result -> result
    end
  end

  defp do_rmdir(path) do
    case native_raw_file_result(:raw_file_rmdir, [path]) do
      :unavailable -> File.rmdir(path)
      result -> result
    end
  end

  defp do_rm_rf(path, opts) do
    expanded = Path.expand(path)

    cond do
      unsafe_rm_rf_path?(expanded) ->
        {:error, :unsafe_path}

      native_file_ops_enabled?() ->
        case FFmpegIngest.raw_file_rm_rf(expanded) do
          :unavailable -> do_rm_rf_beam(expanded, opts)
          result -> result
        end

      true ->
        do_rm_rf_beam(expanded, opts)
    end
  end

  defp do_rm_rf_beam(expanded, opts) do
    cond do
      not legacy_exists?(expanded) ->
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

  defp native_raw_file_write(path, payload, append?) when is_binary(payload) do
    if native_file_ops_enabled?() do
      FFmpegIngest.raw_file_write(path, payload, append?)
    else
      :unavailable
    end
  end

  defp native_raw_file_write(_path, _payload, _append?), do: :unavailable

  defp native_raw_file_result(function, args) do
    if native_file_ops_enabled?() do
      apply(FFmpegIngest, function, args)
    else
      :unavailable
    end
  end

  defp unsafe_rm_rf_path?("/"), do: true
  defp unsafe_rm_rf_path?(path) when path in ["", ".", ".."], do: true
  defp unsafe_rm_rf_path?(_path), do: false

  defp raw_read_file(path) do
    if function_exported?(:prim_file, :read_file, 1) do
      :prim_file.read_file(path)
    else
      :unavailable
    end
  end

  defp raw_file_info(path) do
    if function_exported?(:prim_file, :read_file_info, 2) do
      case :prim_file.read_file_info(path, time: :universal) do
        {:ok, record} -> {:ok, File.Stat.from_record(record)}
        {:error, _reason} = error -> error
      end
    else
      :unavailable
    end
  end

  defp raw_list_dir(path) do
    if function_exported?(:prim_file, :list_dir, 1) do
      :prim_file.list_dir(path)
    else
      :unavailable
    end
  end

  defp raw_make_dir(path) do
    if function_exported?(:prim_file, :make_dir, 1) do
      :prim_file.make_dir(path)
    else
      File.mkdir(path)
    end
  end

  defp entry_to_string(entry) when is_binary(entry), do: entry
  defp entry_to_string(entry) when is_list(entry), do: List.to_string(entry)
  defp entry_to_string(entry), do: to_string(entry)

  defp schedule_raw_io(path, opts, metric_spec, fun) do
    case Keyword.get(opts, :io_lane) do
      nil ->
        fun.()

      lane ->
        volume = Keyword.get(opts, :io_volume, {:path, path})

        DiskIoScheduler.run(lane, volume, fun,
          scheduler: Keyword.get(opts, :scheduler, DiskIoScheduler),
          native_gateway: :raw,
          native_gateway_bytes: raw_io_native_gateway_bytes(metric_spec),
          metrics: &raw_io_metrics(&1, metric_spec)
        )
    end
  end

  defp raw_io_native_gateway_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0,
    do: bytes

  defp raw_io_native_gateway_bytes(_metric_spec), do: nil

  defp raw_io_metrics(result, metric_fun) when is_function(metric_fun, 1), do: metric_fun.(result)
  defp raw_io_metrics(:ok, metrics) when is_map(metrics), do: metrics
  defp raw_io_metrics({:ok, _value}, metrics) when is_map(metrics), do: metrics
  defp raw_io_metrics(_result, _metrics), do: %{}

  defp rm_rf_metrics(:ok), do: %{dirs: 1, ops: 1}
  defp rm_rf_metrics(_result), do: %{}

  defp with_raw_metric(operation, fun) when is_function(fun, 0) do
    with_raw_metric(operation, [], fun)
  end

  defp with_raw_metric(operation, opts, fun) when is_atom(operation) and is_function(fun, 0) do
    started_us = System.monotonic_time(:microsecond)
    result = fun.()

    bytes =
      opts
      |> Keyword.get(:bytes)
      |> metric_bytes(result)

    items = Keyword.get(opts, :items, 1)
    record_raw_metric(operation, started_us, result, bytes, items)
    result
  end

  defp record_raw_metric(operation, started_us, result, bytes, items) do
    elapsed_us = max(System.monotonic_time(:microsecond) - started_us, 0)
    status_position = if error_result?(result), do: 4, else: 3
    table = ensure_stats_table(@stats_table)
    default = {operation, 0, 0, 0, 0, 0, 0, 0, 0}

    :ets.update_counter(
      table,
      operation,
      [
        {2, 1},
        {status_position, 1},
        {5, max(bytes, 0)},
        {6, elapsed_us},
        {9, max(items, 0)}
      ],
      default
    )

    :ets.update_element(table, operation, {8, elapsed_us})
    maybe_update_max_us(table, operation, elapsed_us)
    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp ensure_stats_table(table) do
    case :ets.whereis(table) do
      :undefined ->
        try do
          :ets.new(table, [
            :named_table,
            :public,
            {:read_concurrency, true},
            {:write_concurrency, true}
          ])
        rescue
          ArgumentError -> table
        end

      _tid ->
        table
    end
  end

  defp maybe_update_max_us(table, operation, elapsed_us) do
    case :ets.lookup(table, operation) do
      [{^operation, _calls, _ok, _errors, _bytes, _total_us, max_us, _last_us, _items}]
      when elapsed_us > max_us ->
        :ets.update_element(table, operation, {7, elapsed_us})

      _other ->
        :ok
    end
  end

  defp stats_row({operation, calls, ok, errors, bytes, total_us, max_us, last_us, items}) do
    %{
      operation: Atom.to_string(operation),
      calls: calls,
      ok: ok,
      errors: errors,
      bytes: bytes,
      items: items,
      totalMs: us_to_ms(total_us),
      maxMs: us_to_ms(max_us),
      lastMs: us_to_ms(last_us)
    }
  end

  defp stats_totals(rows) do
    Enum.reduce(
      rows,
      %{calls: 0, ok: 0, errors: 0, bytes: 0, items: 0, totalMs: 0, maxMs: 0},
      fn row, acc ->
        %{
          calls: acc.calls + Map.get(row, :calls, 0),
          ok: acc.ok + Map.get(row, :ok, 0),
          errors: acc.errors + Map.get(row, :errors, 0),
          bytes: acc.bytes + Map.get(row, :bytes, 0),
          items: acc.items + Map.get(row, :items, 0),
          totalMs: acc.totalMs + Map.get(row, :totalMs, 0),
          maxMs: max(acc.maxMs, Map.get(row, :maxMs, 0))
        }
      end
    )
  end

  defp metric_bytes(nil, result), do: result_bytes(result)
  defp metric_bytes(bytes, _result) when is_integer(bytes), do: bytes
  defp metric_bytes(_bytes, result), do: result_bytes(result)

  defp result_bytes({:ok, payload}) when is_binary(payload), do: byte_size(payload)
  defp result_bytes({:ok, payload}), do: payload_bytes(payload)
  defp result_bytes(_result), do: 0

  defp error_result?({:error, _reason}), do: true
  defp error_result?(:error), do: true
  defp error_result?(_result), do: false

  defp us_to_ms(value) when is_integer(value), do: value / 1_000
  defp us_to_ms(_value), do: 0

  defp payload_bytes(payload) do
    try do
      IO.iodata_length(payload)
    rescue
      _error -> 0
    end
  end

  defp truthy?(value) when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
    do: true

  defp truthy?(_value), do: false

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
