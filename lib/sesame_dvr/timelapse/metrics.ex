defmodule SesameDvr.Timelapse.Metrics do
  @moduledoc false

  @table __MODULE__

  @generate_tasks_queued_key :generate_tasks_queued_total
  @generate_task_start_errors_key :generate_task_start_errors_total
  @generate_attempted_key :generate_attempted_total
  @generate_succeeded_key :generate_succeeded_total
  @generate_skipped_key :generate_skipped_total
  @generate_errors_key :generate_errors_total

  @raw_export_attempted_key :raw_export_attempted_total
  @raw_export_succeeded_key :raw_export_succeeded_total
  @raw_export_errors_key :raw_export_errors_total
  @raw_export_last_ms_key :raw_export_last_ms
  @raw_export_max_ms_key :raw_export_max_ms
  @raw_export_total_ms_key :raw_export_total_ms

  @chunk_pack_queued_key :chunk_pack_queued_total
  @chunk_pack_attempted_key :chunk_pack_attempted_total
  @chunk_pack_succeeded_key :chunk_pack_succeeded_total
  @chunk_pack_errors_key :chunk_pack_errors_total
  @chunk_pack_active_key :chunk_pack_active
  @chunk_pack_last_ms_key :chunk_pack_last_ms
  @chunk_pack_max_ms_key :chunk_pack_max_ms
  @chunk_pack_total_ms_key :chunk_pack_total_ms

  def record_generate_task_queued, do: increment(@generate_tasks_queued_key)
  def record_generate_task_start_error, do: increment(@generate_task_start_errors_key)
  def record_generate_attempt, do: increment(@generate_attempted_key)
  def record_generate_skipped, do: increment(@generate_skipped_key)
  def record_generate_error, do: increment(@generate_errors_key)

  def record_generate_result({:ok, path}) when is_binary(path) do
    increment(@generate_succeeded_key)
  end

  def record_generate_result({:ok, _reason}), do: record_generate_skipped()
  def record_generate_result(:ok), do: record_generate_skipped()
  def record_generate_result({:error, _reason}), do: record_generate_error()
  def record_generate_result(_other), do: record_generate_skipped()

  def record_raw_export_start do
    increment(@raw_export_attempted_key)
    now_ms()
  end

  def record_raw_export_success(started_ms) do
    increment(@raw_export_succeeded_key)

    record_duration(
      started_ms,
      @raw_export_last_ms_key,
      @raw_export_max_ms_key,
      @raw_export_total_ms_key
    )
  end

  def record_raw_export_error(started_ms) do
    increment(@raw_export_errors_key)

    record_duration(
      started_ms,
      @raw_export_last_ms_key,
      @raw_export_max_ms_key,
      @raw_export_total_ms_key
    )
  end

  def record_chunk_pack_queued, do: increment(@chunk_pack_queued_key)

  def record_chunk_pack_start do
    increment(@chunk_pack_attempted_key)
    increment(@chunk_pack_active_key)
    now_ms()
  end

  def record_chunk_pack_result(started_ms, {:ok, _chunk}) do
    record_chunk_pack_success(started_ms)
  end

  def record_chunk_pack_result(started_ms, {:error, _reason}) do
    record_chunk_pack_error(started_ms)
  end

  def record_chunk_pack_result(started_ms, _other) do
    record_chunk_pack_error(started_ms)
  end

  def record_chunk_pack_success(started_ms) do
    decrement_active(@chunk_pack_active_key)
    increment(@chunk_pack_succeeded_key)

    record_duration(
      started_ms,
      @chunk_pack_last_ms_key,
      @chunk_pack_max_ms_key,
      @chunk_pack_total_ms_key
    )
  end

  def record_chunk_pack_error(started_ms) do
    decrement_active(@chunk_pack_active_key)
    increment(@chunk_pack_errors_key)

    record_duration(
      started_ms,
      @chunk_pack_last_ms_key,
      @chunk_pack_max_ms_key,
      @chunk_pack_total_ms_key
    )
  end

  def snapshot do
    table = ensure_table()

    raw_observed =
      lookup_counter(table, @raw_export_succeeded_key) +
        lookup_counter(table, @raw_export_errors_key)

    chunk_observed =
      lookup_counter(table, @chunk_pack_succeeded_key) +
        lookup_counter(table, @chunk_pack_errors_key)

    %{
      generate: %{
        tasksQueued: lookup_counter(table, @generate_tasks_queued_key),
        taskStartErrors: lookup_counter(table, @generate_task_start_errors_key),
        attempted: lookup_counter(table, @generate_attempted_key),
        succeeded: lookup_counter(table, @generate_succeeded_key),
        skipped: lookup_counter(table, @generate_skipped_key),
        errors: lookup_counter(table, @generate_errors_key)
      },
      rawExport: %{
        attempted: lookup_counter(table, @raw_export_attempted_key),
        succeeded: lookup_counter(table, @raw_export_succeeded_key),
        errors: lookup_counter(table, @raw_export_errors_key),
        lastMs: lookup_counter(table, @raw_export_last_ms_key),
        maxMs: lookup_counter(table, @raw_export_max_ms_key),
        totalMs: lookup_counter(table, @raw_export_total_ms_key),
        avgMs: average_ms(lookup_counter(table, @raw_export_total_ms_key), raw_observed)
      },
      chunkPack: %{
        queued: lookup_counter(table, @chunk_pack_queued_key),
        active: lookup_counter(table, @chunk_pack_active_key),
        attempted: lookup_counter(table, @chunk_pack_attempted_key),
        succeeded: lookup_counter(table, @chunk_pack_succeeded_key),
        errors: lookup_counter(table, @chunk_pack_errors_key),
        lastMs: lookup_counter(table, @chunk_pack_last_ms_key),
        maxMs: lookup_counter(table, @chunk_pack_max_ms_key),
        totalMs: lookup_counter(table, @chunk_pack_total_ms_key),
        avgMs: average_ms(lookup_counter(table, @chunk_pack_total_ms_key), chunk_observed)
      }
    }
  end

  def reset! do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    :ok
  end

  defp record_duration(started_ms, last_key, max_key, total_key) when is_integer(started_ms) do
    elapsed_ms = max(now_ms() - started_ms, 0)
    table = ensure_table()

    true = :ets.insert(table, {last_key, elapsed_ms})
    update_max(table, max_key, elapsed_ms)
    :ets.update_counter(table, total_key, {2, elapsed_ms}, {total_key, 0})
    :ok
  end

  defp record_duration(_started_ms, _last_key, _max_key, _total_key), do: :ok

  defp update_max(table, key, value) do
    current = lookup_counter(table, key)
    if value > current, do: :ets.insert(table, {key, value})
    :ok
  end

  defp increment(key), do: increment(key, 1)

  defp increment(key, amount) when is_integer(amount) and amount > 0 do
    :ets.update_counter(ensure_table(), key, {2, amount}, {key, 0})
    :ok
  end

  defp increment(_key, _amount), do: :ok

  defp decrement_active(key) do
    :ets.update_counter(ensure_table(), key, {2, -1, 0, 0}, {key, 0})
    :ok
  end

  defp lookup_counter(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _other -> 0
    end
  end

  defp average_ms(_total_ms, 0), do: 0
  defp average_ms(total_ms, count), do: div(total_ms, count)

  defp now_ms, do: System.monotonic_time(:millisecond)

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
        rescue
          ArgumentError -> :ets.whereis(@table)
        end

      table ->
        table
    end
  end
end
