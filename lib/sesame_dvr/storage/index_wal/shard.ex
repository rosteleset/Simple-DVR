defmodule SesameDvr.Storage.IndexWal.Shard do
  @moduledoc false

  use GenServer

  alias SesameDvr.Storage.IndexWal.Checkpoint
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.RawFileIO

  @trim_chunk_size 1_048_576

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts)
  end

  def append(pid, mutations, timeout \\ 5_000) when is_pid(pid) do
    GenServer.call(pid, {:append, mutations}, timeout)
  end

  def preflight_append(pid, mutations, timeout \\ 5_000) when is_pid(pid) do
    GenServer.call(pid, {:preflight_append, mutations}, timeout)
  end

  def stats(pid, timeout \\ 5_000) when is_pid(pid) do
    GenServer.call(pid, :stats, timeout)
  end

  def trim_compacted(pid, checkpoint, opts \\ [], timeout \\ 30_000) when is_pid(pid) do
    GenServer.call(pid, {:trim_compacted, checkpoint, opts}, timeout)
  end

  @impl true
  def init(opts) do
    root = Keyword.fetch!(opts, :root)
    index = Keyword.fetch!(opts, :index)

    state = %{
      root: root,
      index: index,
      path: shard_path(root, index),
      appended_mutations: 0,
      appended_bytes: 0,
      append_errors: 0,
      append_count: 0,
      append_total_us: 0,
      append_max_us: 0,
      last_append_us: 0,
      last_append_at_ms: nil,
      max_append_bytes: option_int(opts, :max_append_bytes, 0),
      max_record_bytes: option_int(opts, :max_record_bytes, 0)
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:append, mutations}, _from, state) when is_list(mutations) do
    started_us = System.monotonic_time(:microsecond)
    {records, bytes, oversized_record_bytes} = encode_records(mutations)

    {reply, state} =
      append_records(state, mutations, records, bytes, oversized_record_bytes, started_us)

    {:reply, reply, state}
  end

  def handle_call({:preflight_append, mutations}, _from, state) when is_list(mutations) do
    {_records, bytes, largest_record_bytes} = encode_records(mutations)

    case append_size_error(state, bytes, largest_record_bytes) do
      nil ->
        {:reply, {:ok, %{mutations: length(mutations), bytes: bytes, shard: state.index}}, state}

      {:error, _reason} = error ->
        {:reply, error, %{state | append_errors: state.append_errors + 1}}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       shard: state.index,
       path: state.path,
       appendedMutations: state.appended_mutations,
       appendedBytes: state.appended_bytes,
       appendErrors: state.append_errors,
       appendCount: state.append_count,
       appendTotalMicros: state.append_total_us,
       appendAvgMicros: average_us(state.append_total_us, state.append_count),
       appendMaxMicros: state.append_max_us,
       lastAppendMicros: state.last_append_us,
       lastAppendAtMs: state.last_append_at_ms,
       maxAppendBytes: state.max_append_bytes,
       maxRecordBytes: state.max_record_bytes
     }, state}
  end

  def handle_call({:trim_compacted, checkpoint, opts}, _from, state) do
    result = trim_checkpointed_prefix(state, checkpoint, opts)
    {:reply, result, state}
  end

  def shard_path(root, index) when is_binary(root) and is_integer(index) do
    Path.join(root, "shard-#{String.pad_leading(Integer.to_string(index), 4, "0")}.wal")
  end

  def encode_record!(%Mutation{} = mutation) do
    payload =
      %{
        version: 1,
        mutation: Mutation.to_map(mutation)
      }
      |> :erlang.term_to_binary()

    [<<byte_size(payload)::32>>, payload]
  end

  defp encode_records(mutations) do
    Enum.reduce(mutations, {[], 0, 0}, fn mutation, {records, total_bytes, oversized_bytes} ->
      record = encode_record!(mutation)
      record_bytes = IO.iodata_length(record)

      {
        [record | records],
        total_bytes + record_bytes,
        max(oversized_bytes, record_bytes)
      }
    end)
    |> then(fn {records, bytes, oversized_bytes} ->
      {Enum.reverse(records), bytes, oversized_bytes}
    end)
  end

  defp append_records(state, mutations, records, bytes, largest_record_bytes, started_us) do
    case append_size_error(state, bytes, largest_record_bytes) do
      nil ->
        append_validated_records(state, mutations, records, bytes, started_us)

      {:error, _reason} = error ->
        {error, %{state | append_errors: state.append_errors + 1}}
    end
  end

  defp append_size_error(state, _bytes, largest_record_bytes)
       when state.max_record_bytes > 0 and largest_record_bytes > state.max_record_bytes do
    {:error,
     {:record_too_large,
      %{
        bytes: largest_record_bytes,
        max_record_bytes: state.max_record_bytes,
        shard: state.index
      }}}
  end

  defp append_size_error(state, bytes, _largest_record_bytes)
       when state.max_append_bytes > 0 and bytes > state.max_append_bytes do
    {:error,
     {:append_too_large,
      %{bytes: bytes, max_append_bytes: state.max_append_bytes, shard: state.index}}}
  end

  defp append_size_error(_state, _bytes, _largest_record_bytes), do: nil

  defp append_validated_records(state, mutations, records, bytes, started_us) do
    case File.mkdir_p(state.root) do
      :ok ->
        case RawFileIO.append(state.path, records) do
          :ok ->
            duration_us = System.monotonic_time(:microsecond) - started_us

            state = %{
              state
              | appended_mutations: state.appended_mutations + length(mutations),
                appended_bytes: state.appended_bytes + bytes,
                append_count: state.append_count + 1,
                append_total_us: state.append_total_us + duration_us,
                append_max_us: max(state.append_max_us, duration_us),
                last_append_us: duration_us,
                last_append_at_ms: System.system_time(:millisecond)
            }

            {{:ok, %{mutations: length(mutations), bytes: bytes, shard: state.index}}, state}

          {:error, _reason} ->
            {{:error, :append_failed}, %{state | append_errors: state.append_errors + 1}}
        end

      {:error, _reason} ->
        {{:error, :append_failed}, %{state | append_errors: state.append_errors + 1}}
    end
  end

  defp trim_checkpointed_prefix(state, checkpoint, opts) do
    offset = checkpoint_offset(checkpoint)
    min_bytes = option_int(opts, :min_bytes, 1_048_576)

    cond do
      offset <= 0 ->
        {:ok, untrimmed_result(state)}

      offset < min_bytes and File.exists?(state.path) ->
        {:ok, untrimmed_result(state)}

      true ->
        trim_checkpointed_file(state, checkpoint, offset)
    end
  end

  defp untrimmed_result(state) do
    file_bytes =
      case RawFileIO.stat(state.path) do
        {:ok, %{size: size}} when is_integer(size) and size >= 0 -> size
        _missing_or_error -> 0
      end

    trim_result(state, file_bytes, 0, file_bytes, false)
  end

  defp trim_checkpointed_file(state, checkpoint, offset) do
    case RawFileIO.stat(state.path) do
      {:ok, %{size: file_bytes}} ->
        trimmed_bytes = min(offset, file_bytes)
        tail_bytes = file_bytes - trimmed_bytes
        tmp_path = "#{state.path}.trim.#{System.unique_integer([:positive])}.tmp"

        trim_checkpointed_tail(
          state,
          checkpoint,
          trimmed_bytes,
          tail_bytes,
          file_bytes,
          tmp_path
        )

      {:error, :enoent} ->
        with :ok <- reset_checkpoint(state, checkpoint, 0) do
          {:ok, trim_result(state, 0, 0, 0, true)}
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp trim_checkpointed_tail(state, checkpoint, trimmed_bytes, 0, file_bytes, tmp_path) do
    with :ok <- reset_checkpoint(state, checkpoint, trimmed_bytes),
         :ok <- replace_trimmed_file(state.path, tmp_path, 0) do
      {:ok, trim_result(state, file_bytes, trimmed_bytes, 0, true)}
    end
  end

  defp trim_checkpointed_tail(state, checkpoint, trimmed_bytes, tail_bytes, file_bytes, tmp_path) do
    with :ok <- File.mkdir_p(state.root),
         :ok <- copy_tail_to_tmp(state.path, tmp_path, trimmed_bytes),
         :ok <- reset_checkpoint(state, checkpoint, trimmed_bytes),
         :ok <- replace_trimmed_file(state.path, tmp_path, tail_bytes) do
      {:ok, trim_result(state, file_bytes, trimmed_bytes, tail_bytes, true)}
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  defp copy_tail_to_tmp(path, tmp_path, offset) do
    case :file.open(path, [:read, :raw, :binary]) do
      {:ok, source} ->
        case :file.open(tmp_path, [:write, :raw, :binary]) do
          {:ok, target} ->
            try do
              with {:ok, _position} <- :file.position(source, offset),
                   :ok <- copy_chunks(source, target) do
                :ok
              end
            after
              _ = :file.close(source)
              _ = :file.close(target)
            end

          {:error, _reason} = error ->
            _ = :file.close(source)
            error
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp copy_chunks(source, target) do
    case :file.read(source, @trim_chunk_size) do
      {:ok, chunk} ->
        case :file.write(target, chunk) do
          :ok -> copy_chunks(source, target)
          {:error, _reason} = error -> error
        end

      :eof ->
        :ok

      {:error, _reason} = error ->
        error
    end
  end

  defp reset_checkpoint(state, checkpoint, trimmed_bytes) do
    Checkpoint.mark(state.root, state.index, 0, %{
      source: :index_wal_trim,
      trimmed_bytes: trimmed_bytes,
      previous_offset: checkpoint_offset(checkpoint),
      previous_metadata: checkpoint_metadata(checkpoint)
    })
  end

  defp replace_trimmed_file(path, tmp_path, 0) do
    _ = File.rm(path)

    case File.rm(tmp_path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp replace_trimmed_file(path, tmp_path, _tail_bytes) do
    File.rename(tmp_path, path)
  end

  defp trim_result(state, file_bytes, trimmed_bytes, tail_bytes, checkpoint_reset?) do
    %{
      shard: state.index,
      path: state.path,
      fileBytes: file_bytes,
      trimmedBytes: trimmed_bytes,
      tailBytes: tail_bytes,
      checkpointReset: checkpoint_reset?
    }
  end

  defp checkpoint_offset(%{offset: offset}) when is_integer(offset) and offset >= 0, do: offset
  defp checkpoint_offset(_checkpoint), do: 0

  defp checkpoint_metadata(%{metadata: metadata}) when is_map(metadata), do: metadata
  defp checkpoint_metadata(_checkpoint), do: %{}

  defp option_int(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value >= 0 -> value
      _other -> default
    end
  end

  defp average_us(_total, 0), do: 0
  defp average_us(total, count), do: div(total, count)
end
