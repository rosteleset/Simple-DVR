defmodule SesameDvr.Storage.CameraIndexIntentFlusher do
  @moduledoc false

  use GenServer

  @metrics_table __MODULE__.Metrics
  @default_timeout 60_000
  @disabled_error {:error, :legacy_camera_index_intent_flusher_disabled}

  def start_link(_opts \\ []), do: :ignore

  def pid, do: Process.whereis(__MODULE__)

  def flush_requests(requests, timeout_or_opts \\ @default_timeout)

  def flush_requests(requests, _timeout_or_opts) when is_list(requests),
    do: disabled_results(requests)

  def flush_sync(requests, _opts \\ []) when is_list(requests),
    do: disabled_results(requests)

  @impl true
  def init(_opts) do
    ensure_metrics_table()
    {:ok, %{}}
  end

  @impl true
  def handle_call({:flush_requests, requests}, _from, state) do
    {:reply, disabled_results(requests), state}
  end

  def stats do
    table = ensure_metrics_table()

    %{
      flushes: counter_value(table, :flushes),
      requests: counter_value(table, :requests),
      receivedIntents: counter_value(table, :received_intents),
      replacedIntents: counter_value(table, :replaced_intents),
      writtenPatches: counter_value(table, :written_patches),
      errors: counter_value(table, :errors),
      lastFlushMs: counter_value(table, :last_flush_ms),
      maxFlushMs: counter_value(table, :max_flush_ms),
      flushMsTotal: counter_value(table, :flush_ms_total),
      lastBatchSize: counter_value(table, :last_batch_size),
      maxBatchSize: counter_value(table, :max_batch_size),
      activeFlushes: counter_value(table, :active_flushes),
      maxActiveFlushes: counter_value(table, :max_active_flushes),
      running: pid() != nil
    }
  end

  def reset_stats do
    ensure_metrics_table()
    |> :ets.delete_all_objects()

    :ok
  end

  defp disabled_results(requests) when is_list(requests) do
    List.duplicate(@disabled_error, length(requests))
  end

  defp ensure_metrics_table do
    case :ets.whereis(@metrics_table) do
      :undefined ->
        :ets.new(@metrics_table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true,
          write_concurrency: true
        ])

      table ->
        table
    end
  end

  defp counter_value(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _other -> 0
    end
  end
end
