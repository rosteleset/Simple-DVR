defmodule SesameDvr.Storage.CameraIndexIntentFlusher do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndex

  @metrics_table __MODULE__.Metrics
  @default_timeout 60_000
  @disabled_error {:error, :legacy_camera_index_intent_flusher_disabled}

  def start_link(opts \\ []) do
    if enabled?(opts),
      do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__)),
      else: :ignore
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def flush_requests(requests, timeout \\ @default_timeout)

  def flush_requests(requests, opts) when is_list(requests) and is_list(opts) do
    if enabled?(opts),
      do: flush_requests(requests, Keyword.get(opts, :timeout, @default_timeout)),
      else: disabled_results(requests)
  end

  def flush_requests(requests, timeout) when is_list(requests) and is_integer(timeout) do
    if enabled?([]) do
      case pid() do
        nil ->
          flush_requests_direct(requests)

        _pid ->
          GenServer.call(__MODULE__, {:flush_requests, requests}, timeout)
      end
    else
      disabled_results(requests)
    end
  catch
    :exit, {:noproc, _call} ->
      disabled_results(requests)

    :exit, {:normal, _call} ->
      disabled_results(requests)
  end

  def flush_sync(requests, opts \\ []) when is_list(requests) and is_list(opts) do
    flush_requests(requests, opts)
  end

  @impl true
  def init(_opts) do
    ensure_metrics_table()
    {:ok, %{}}
  end

  @impl true
  def handle_call({:flush_requests, requests}, from, state) do
    parent = self()
    table = ensure_metrics_table()
    active = update_counter(table, :active_flushes, 1)
    update_max(table, :max_active_flushes, active)

    case Task.start(fn ->
           result = safe_flush_requests_direct(requests)
           GenServer.reply(from, result)
           send(parent, :flush_task_done)
         end) do
      {:ok, _pid} ->
        {:noreply, state}

      {:error, reason} ->
        decrement_active_flushes(table)

        {:reply,
         List.duplicate(
           {:error, {:camera_index_intent_flusher_task_failed, reason}},
           length(requests)
         ), state}
    end
  end

  @impl true
  def handle_info(:flush_task_done, state) do
    table = ensure_metrics_table()
    decrement_active_flushes(table)
    {:noreply, state}
  end

  defp safe_flush_requests_direct(requests) do
    flush_requests_direct(requests)
  catch
    kind, reason ->
      List.duplicate(
        {:error, {:camera_index_intent_flusher_failed, kind, reason}},
        length(requests)
      )
  end

  defp flush_requests_direct(requests) when is_list(requests) do
    started_ms = System.monotonic_time(:millisecond)
    normalized = normalize_requests(requests)
    received_intents = Enum.reduce(normalized, 0, &(&2 + intent_count(elem(&1, 0))))
    {merged, original_indexes} = merge_requests(normalized)
    merged_intents = Enum.reduce(merged, 0, &(&2 + intent_count(&1)))
    replaced = max(received_intents - merged_intents, 0)

    results =
      merged
      |> CameraIndex.apply_hour_changes_fast_batch_with_stats()
      |> expand_results(original_indexes, length(requests))

    elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)
    record_flush(received_intents, replaced, length(merged), results, elapsed_ms)
    results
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

  defp enabled?(opts) do
    Keyword.get_lazy(opts, :camera_index_intent_flusher, fn ->
      RuntimeEnv.app_env_bool(:camera_index_intent_flusher_enabled, false)
    end)
  end

  defp disabled_results(requests) when is_list(requests) do
    List.duplicate(@disabled_error, length(requests))
  end

  defp normalize_requests(requests) do
    requests
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{volume: %Volume{} = volume, camera: camera, opts: opts} = request, index}
      when is_binary(camera) and is_list(opts) ->
        request =
          request
          |> Map.put(:volume, volume)
          |> Map.put(:camera, camera)
          |> Map.update(:deleted_hour_keys, MapSet.new(), &normalize_deleted_hour_keys/1)
          |> Map.update(:updates, [], &normalize_updates/1)

        [{request, index}]

      _other ->
        []
    end)
  end

  defp merge_requests(indexed_requests) do
    indexed_requests
    |> Enum.group_by(fn {request, _index} -> {request.volume.id, request.camera} end)
    |> Enum.reduce({[], []}, fn {_key, group}, {requests, indexes} ->
      {request, group_indexes} = merge_request_group(group)
      {[request | requests], [group_indexes | indexes]}
    end)
    |> then(fn {requests, indexes} -> {Enum.reverse(requests), Enum.reverse(indexes)} end)
  end

  defp merge_request_group([{request, index}]) do
    {request, [index]}
  end

  defp merge_request_group(group) do
    {first, _index} = hd(group)

    {updates_by_hour, deleted_hour_keys, indexes, opts} =
      Enum.reduce(group, {%{}, MapSet.new(), [], first.opts}, fn {request, index},
                                                                 {updates, deletes, indexes,
                                                                  _opts} ->
        deletes =
          request.deleted_hour_keys
          |> Enum.reduce(deletes, fn hour_key, acc ->
            if is_binary(hour_key), do: MapSet.put(acc, hour_key), else: acc
          end)

        updates =
          request.updates
          |> Enum.reduce(updates, fn
            %{hour_key: hour_key} = update, acc when is_binary(hour_key) ->
              Map.put(acc, hour_key, update)

            _update, acc ->
              acc
          end)

        update_hour_keys = updates |> Map.keys() |> MapSet.new()

        {
          updates,
          MapSet.difference(deletes, update_hour_keys),
          [index | indexes],
          request.opts
        }
      end)

    request =
      first
      |> Map.put(:updates, Map.values(updates_by_hour))
      |> Map.put(:deleted_hour_keys, deleted_hour_keys)
      |> Map.put(:opts, opts)

    {request, Enum.reverse(indexes)}
  end

  defp expand_results(results, original_indexes, result_count) do
    empty = List.duplicate({:error, :missing_cidx_flush_result}, result_count)

    results
    |> Enum.zip(original_indexes)
    |> Enum.reduce(empty, fn {result, indexes}, acc ->
      Enum.reduce(indexes, acc, fn index, acc ->
        List.replace_at(acc, index, result)
      end)
    end)
  end

  defp normalize_deleted_hour_keys(%MapSet{} = hour_keys), do: hour_keys

  defp normalize_deleted_hour_keys(hour_keys) when is_list(hour_keys) do
    hour_keys
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp normalize_deleted_hour_keys(hour_key) when is_binary(hour_key), do: MapSet.new([hour_key])
  defp normalize_deleted_hour_keys(_hour_keys), do: MapSet.new()

  defp normalize_updates(updates) when is_list(updates) do
    updates
    |> List.flatten()
    |> Enum.filter(fn
      %{hour_key: hour_key, hour_index: hour_index}
      when is_binary(hour_key) and is_map(hour_index) ->
        true

      _other ->
        false
    end)
  end

  defp normalize_updates(_updates), do: []

  defp intent_count(%{deleted_hour_keys: deleted_hour_keys, updates: updates}) do
    MapSet.size(normalize_deleted_hour_keys(deleted_hour_keys)) +
      length(normalize_updates(updates))
  end

  defp intent_count(_request), do: 0

  defp record_flush(received_intents, replaced, merged_count, results, elapsed_ms) do
    table = ensure_metrics_table()
    errors = Enum.count(results, &match?({:error, _reason}, &1))

    successful_results =
      Enum.count(results, fn
        {:ok, _index, stats} -> Map.get(stats, :camera_index_flushes, 0) > 0
        _other -> false
      end)

    written = min(successful_results, merged_count)

    update_counter(table, :flushes, 1)
    update_counter(table, :requests, length(results))
    update_counter(table, :received_intents, received_intents)
    update_counter(table, :replaced_intents, replaced)
    update_counter(table, :written_patches, written)
    update_counter(table, :errors, errors)
    set_counter(table, :last_flush_ms, elapsed_ms)
    update_counter(table, :flush_ms_total, elapsed_ms)
    set_counter(table, :last_batch_size, merged_count)
    update_max(table, :max_flush_ms, elapsed_ms)
    update_max(table, :max_batch_size, merged_count)
    :ok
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

  defp update_counter(table, key, delta) when is_integer(delta) do
    :ets.update_counter(table, key, {2, delta}, {key, 0})
  end

  defp decrement_active_flushes(table) do
    case update_counter(table, :active_flushes, -1) do
      value when value < 0 ->
        set_counter(table, :active_flushes, 0)

      value ->
        value
    end
  end

  defp set_counter(table, key, value) when is_integer(value) do
    :ets.insert(table, {key, value})
  end

  defp update_max(table, key, value) when is_integer(value) do
    current = counter_value(table, key)

    if value > current do
      set_counter(table, key, value)
    else
      current
    end
  end
end
