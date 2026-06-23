defmodule SesameDvr.Ingest.ArchiveIndexQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Ingest.ArchiveCatalogQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Storage.RawFileIO

  @first_drain_delay_ms 10_000
  @drain_delay_ms 0
  @retry_delay_ms 5_000
  @max_segments_per_batch 512
  # Fallback values for the legacy in-process catalog buffer. The normal path
  # hands hierarchy updates to ArchiveCatalogQueue, which deliberately flushes
  # only dirty hierarchy markers to autonomous materializers to keep metadata
  # I/O off the segment commit path.
  @catalog_flush_delay_ms 10 * 60 * 1_000
  @catalog_force_flush_ms 20 * 60 * 1_000
  # This delay only coalesces multiple segment registrations for the same
  # {volume,camera,hour}. On node1-style 12-volume round-robin with 8s
  # segments, the same key repeats roughly every 96s, so small delays are not
  # a useful optimization there and mostly add durable HourIndex lag.
  @hour_flush_delay_ms 0
  @stats_catalog_timeout_ms 1_000
  @default_shard_count 64
  @max_segments_per_batch_env "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH"
  @catalog_flush_delay_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS"
  @catalog_force_flush_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS"
  @hour_flush_delay_env "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS"
  @shard_count_env :archive_index_queue_shards
  @runtime_update_keys [
    :max_segments_per_batch,
    :hour_flush_delay_ms
  ]
  # ArchiveIndexQueue shards can temporarily build large heaps while batching
  # segment registration and catalog update terms during startup/reconnect
  # bursts. Shrink only after a shard drains to idle, so the hot per-segment
  # path avoids forced GC while long-lived shard processes release stale heap
  # pages before they accumulate across all 64 shards.
  @heap_shrink_threshold_bytes 8 * 1024 * 1024
  @heap_shrink_interval_ms 60_000

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def enqueue(registrations) when is_list(registrations) do
    case pid() do
      nil ->
        FileContract.register_archive_segments(registrations)

      primary_pid ->
        registrations
        |> Enum.group_by(&registration_shard_index/1)
        |> Enum.each(fn {shard_index, shard_registrations} ->
          shard_pid = Process.whereis(shard_name(shard_index)) || primary_pid
          GenServer.cast(shard_pid, {:enqueue, shard_registrations})
        end)

        :ok
    end
  end

  def drain_once(timeout \\ 5_000) do
    call_shards(:drain_once, timeout, :archive_index_queue_drain_once)
  end

  def flush(timeout \\ 30_000) do
    with :ok <- call_shards(:flush, timeout, :archive_index_queue_flush) do
      ArchiveCatalogQueue.flush(timeout, source: :archive_index_queue_flush_catalog)
    end
  end

  def stats(timeout \\ 5_000, opts \\ []) do
    case running_shards() do
      [] ->
        %{pending: 0, running: false}

      shards ->
        stats =
          shards
          |> call_shards(
            :stats,
            timeout,
            &shard_stats_fallback/2,
            Keyword.get(opts, :source, :archive_index_queue_stats)
          )
          |> aggregate_stats()

        if Keyword.get(opts, :include_catalog_queue, true) do
          catalog_timeout = Keyword.get(opts, :catalog_timeout, stats_catalog_timeout(timeout))

          merge_catalog_queue_stats(
            stats,
            ArchiveCatalogQueue.stats(catalog_timeout, source: :archive_index_queue_stats_catalog)
          )
        else
          stats
        end
    end
  end

  def update_runtime(updates, timeout \\ 5_000) when is_map(updates) do
    updates = Map.take(updates, @runtime_update_keys)

    case running_shards() do
      [] ->
        {:error, :not_running}

      shards ->
        shards
        |> call_shards(
          {:update_runtime, updates},
          timeout,
          fn _index, _pid -> {:error, :timeout} end,
          :archive_index_queue_update_runtime
        )
        |> Enum.find(fn
          :ok -> false
          {:error, _reason} -> true
          _other -> true
        end)
        |> case do
          nil -> :ok
          {:error, _reason} = error -> error
          other -> {:error, other}
        end
    end
  end

  @impl true
  def init(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    shard_count = option_int(opts, :shard_count, shard_count(), 1)
    Process.flag(:trap_exit, shard_index == 0)

    {:ok,
     %{
       shard_index: shard_index,
       shard_count: shard_count,
       auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count),
       queue: new_queue(),
       timer_ref: nil,
       first_drain_delay_ms: option_ms(opts, :first_drain_delay_ms, @first_drain_delay_ms, 0),
       drain_delay_ms: option_ms(opts, :drain_delay_ms, @drain_delay_ms, 0),
       retry_delay_ms: option_ms(opts, :retry_delay_ms, @retry_delay_ms, 0),
       catalog_flush_delay_ms:
         option_ms(
           opts,
           :catalog_flush_delay_ms,
           env_int(@catalog_flush_delay_env, @catalog_flush_delay_ms),
           0
         ),
       catalog_force_flush_ms:
         option_ms(
           opts,
           :catalog_force_flush_ms,
           env_int(@catalog_force_flush_env, @catalog_force_flush_ms),
           0
         ),
       max_segments_per_batch:
         option_int(
           opts,
           :max_segments_per_batch,
           env_int(@max_segments_per_batch_env, @max_segments_per_batch),
           1
         ),
       hour_flush_delay_ms:
         option_ms(
           opts,
           :hour_flush_delay_ms,
           env_int(
             @hour_flush_delay_env,
             @hour_flush_delay_ms
           ),
           0
         ),
       catalog_updates: new_catalog_updates(),
       catalog_timer_ref: nil,
       catalog_dirty_since_ms: nil,
       batches_written: 0,
       catalog_flushes: 0,
       failures: 0,
       dropped_missing: 0,
       last_heap_shrink_ms: nil,
       heap_shrink_timer_ref: nil
     }}
  end

  @impl true
  def terminate(_reason, state) do
    case pending_catalog_updates(state) do
      [] ->
        :ok

      updates ->
        _ = FileContract.flush_archive_catalog_updates(updates)
        :ok
    end
  end

  @impl true
  def handle_cast({:enqueue, []}, state), do: {:noreply, state}

  def handle_cast({:enqueue, registrations}, state) when is_list(registrations) do
    TraceRegistry.event_for_archive_registrations(registrations, :archive_index_enqueued, %{
      shardIndex: state.shard_index
    })

    state =
      state
      |> Map.update!(:queue, &enqueue_registrations(&1, registrations))
      |> schedule_drain(state.first_drain_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_call(:drain_once, _from, state) do
    {reply, state} = drain_next_batch(state, force?: true)
    reply_after_possible_idle(reply, state)
  end

  def handle_call(:flush, _from, state) do
    state = state |> cancel_timer() |> cancel_catalog_timer()

    case drain_all(state) do
      {:ok, state} ->
        {:ok, state} = flush_catalog_updates(state)
        reply_after_idle(:ok, state)

      {{:error, _reason} = error, state} ->
        state =
          state
          |> schedule_drain(state.retry_delay_ms)
          |> schedule_catalog_retry_if_dirty(state.retry_delay_ms)

        {:reply, error, state}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       shardIndex: state.shard_index,
       shardCount: state.shard_count,
       pending: queue_pending(state.queue),
       running: true,
       batchesWritten: state.batches_written,
       catalogUpdatesPending: catalog_updates_pending(state.catalog_updates),
       catalogFlushes: state.catalog_flushes,
       catalogFlushDelayMs: state.catalog_flush_delay_ms,
       catalogForceFlushMs: state.catalog_force_flush_ms,
       maxSegmentsPerBatch: state.max_segments_per_batch,
       hourFlushDelayMs: state.hour_flush_delay_ms,
       pendingKeys: queue_pending_key_count(state.queue),
       dueKeys: queue_due_key_count(state.queue, state.hour_flush_delay_ms),
       oldestPendingAgeMs: queue_oldest_pending_age_ms(state.queue),
       failures: state.failures,
       droppedMissing: state.dropped_missing,
       memoryBytes: process_info_value(self(), :memory, 0),
       mailboxPending: process_info_value(self(), :message_queue_len, 0)
     }, state}
  end

  def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
    state =
      state
      |> apply_runtime_updates(updates)
      |> reschedule_drain_after_runtime_update()

    {:reply, :ok, state}
  end

  @impl true
  def handle_info(:drain, state) do
    state = %{state | timer_ref: nil}
    {_reply, state} = drain_next_batch(state)

    state =
      if queue_empty?(state.queue) do
        state
      else
        schedule_drain(state, next_drain_delay_ms(state))
      end

    noreply_after_batch(state)
  end

  def handle_info(:flush_catalog, state) do
    state = %{state | catalog_timer_ref: nil}
    :ok = ArchiveCatalogQueue.request_flush()

    {:ok, state} = flush_catalog_updates(state)
    noreply_after_idle(state)
  end

  def handle_info(:shrink_heap, state) do
    state =
      state
      |> Map.put(:heap_shrink_timer_ref, nil)
      |> force_shrink_heap()

    state =
      if queue_empty?(state.queue) or not is_nil(state.timer_ref) do
        state
      else
        schedule_drain(state, state.drain_delay_ms)
      end

    {:noreply, state, :hibernate}
  end

  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
    {:noreply, maybe_restart_auxiliary_shard(state, pid, reason)}
  end

  def handle_info({:EXIT, port, reason}, state)
      when is_port(port) and reason in [:normal, :shutdown] do
    {:noreply, state}
  end

  defp reply_after_possible_idle(reply, state) do
    if queue_empty?(state.queue) do
      reply_after_idle(reply, state)
    else
      {:reply, reply, state}
    end
  end

  defp reply_after_idle(reply, state) do
    state = force_shrink_heap(state)
    {:reply, reply, state, :hibernate}
  end

  defp noreply_after_idle(state) do
    state = force_shrink_heap(state)
    {:noreply, state, :hibernate}
  end

  defp noreply_after_batch(%{queue: queue} = state) do
    if queue_empty?(queue) do
      noreply_after_idle(state)
    else
      {state, shrink?} = maybe_shrink_heap(state)

      if shrink? do
        {:noreply, state, :hibernate}
      else
        {:noreply, state}
      end
    end
  end

  defp drain_all(state) do
    case drain_next_batch(state, force?: true) do
      {:ok, state} ->
        if queue_empty?(state.queue), do: {:ok, state}, else: drain_all(state)

      {{:error, _reason} = error, state} ->
        {error, state}
    end
  end

  defp drain_next_batch(%{queue: queue} = state, opts \\ []) do
    if queue_empty?(queue) do
      {:ok, %{state | timer_ref: nil}}
    else
      {batch, queue} =
        take_next_batch(queue, state.max_segments_per_batch,
          force?: Keyword.get(opts, :force?, false),
          hour_flush_delay_ms: state.hour_flush_delay_ms
        )

      state = %{state | queue: queue}

      case batch do
        [] -> {:ok, state |> maybe_clear_timer()}
        batch -> drain_existing_batch(state, batch)
      end
    end
  end

  defp drain_existing_batch(state, batch) do
    TraceRegistry.event_for_archive_registrations(batch, :archive_index_register_started, %{
      shardIndex: state.shard_index,
      batchSize: length(batch)
    })

    case FileContract.register_archive_segments(batch, defer_global_catalog: true) do
      {:ok, catalog_updates} ->
        TraceRegistry.event_for_archive_registrations(batch, :archive_index_registered, %{
          shardIndex: state.shard_index,
          batchSize: length(batch),
          catalogUpdates: length(catalog_updates)
        })

        {:ok,
         state
         |> enqueue_catalog_updates(catalog_updates)
         |> Map.update!(:batches_written, &(&1 + 1))
         |> maybe_clear_timer()}

      {:error, :bad_segment_attrs} ->
        drain_existing_batch_after_missing_check(state, batch)

      {:error, reason} = error ->
        log_failure(batch, reason)

        TraceRegistry.event_for_archive_registrations(batch, :archive_index_register_failed, %{
          shardIndex: state.shard_index,
          batchSize: length(batch),
          reason: inspect(reason)
        })

        {error,
         %{
           state
           | queue: requeue_failed_batch(state.queue, batch),
             failures: state.failures + 1
         }}
    end
  end

  defp drain_existing_batch_after_missing_check(state, batch) do
    {existing, dropped_missing} = drop_missing_targets(batch)
    state = record_dropped_missing(state, dropped_missing)

    cond do
      dropped_missing == [] ->
        error = {:error, :bad_segment_attrs}
        log_failure(batch, :bad_segment_attrs)

        {error,
         %{
           state
           | queue: requeue_failed_batch(state.queue, batch),
             failures: state.failures + 1
         }}

      existing == [] ->
        {:ok, state |> maybe_clear_timer()}

      true ->
        TraceRegistry.event_for_archive_registrations(existing, :archive_index_retry_existing, %{
          shardIndex: state.shard_index,
          originalBatchSize: length(batch),
          existingBatchSize: length(existing),
          droppedMissing: length(dropped_missing)
        })

        case FileContract.register_archive_segments(existing, defer_global_catalog: true) do
          {:ok, catalog_updates} ->
            TraceRegistry.event_for_archive_registrations(existing, :archive_index_registered, %{
              shardIndex: state.shard_index,
              batchSize: length(existing),
              catalogUpdates: length(catalog_updates)
            })

            {:ok,
             state
             |> enqueue_catalog_updates(catalog_updates)
             |> Map.update!(:batches_written, &(&1 + 1))
             |> maybe_clear_timer()}

          {:error, reason} = error ->
            log_failure(existing, reason)

            TraceRegistry.event_for_archive_registrations(
              existing,
              :archive_index_register_failed,
              %{
                shardIndex: state.shard_index,
                batchSize: length(existing),
                reason: inspect(reason)
              }
            )

            {error,
             %{
               state
               | queue: requeue_failed_batch(state.queue, existing),
                 failures: state.failures + 1
             }}
        end
    end
  end

  defp new_queue do
    %{
      queues_by_key: %{},
      key_order: :queue.new(),
      queued_keys: MapSet.new(),
      key_first_queued_ms: %{},
      pending: 0
    }
  end

  defp new_catalog_updates, do: %{}

  defp queue_pending(%{pending: pending}) when is_integer(pending), do: pending
  defp queue_pending(_queue), do: 0

  defp queue_pending_key_count(%{queues_by_key: queues_by_key}) when is_map(queues_by_key) do
    map_size(queues_by_key)
  end

  defp queue_pending_key_count(_queue), do: 0

  defp queue_due_key_count(queue, hour_flush_delay_ms) do
    now_ms = System.monotonic_time(:millisecond)

    queue
    |> queue_first_queued_values()
    |> Enum.count(&hour_flush_due?(&1, now_ms, hour_flush_delay_ms))
  end

  defp queue_oldest_pending_age_ms(queue) do
    case queue_first_queued_values(queue) do
      [] ->
        0

      values ->
        now_ms = System.monotonic_time(:millisecond)
        oldest_ms = Enum.min(values)
        max(now_ms - oldest_ms, 0)
    end
  end

  defp queue_first_queued_values(%{key_first_queued_ms: first_queued})
       when is_map(first_queued) do
    first_queued
    |> Map.values()
    |> Enum.filter(&is_integer/1)
  end

  defp queue_first_queued_values(_queue), do: []

  defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates) do
    map_size(catalog_updates)
  end

  defp catalog_updates_pending(_catalog_updates), do: 0

  defp queue_empty?(queue), do: queue_pending(queue) <= 0

  defp next_drain_delay_ms(%{queue: queue, hour_flush_delay_ms: hour_flush_delay_ms} = state) do
    if hour_flush_delay_ms > 0 do
      max(queue_next_due_delay_ms(queue, hour_flush_delay_ms), state.drain_delay_ms)
    else
      state.drain_delay_ms
    end
  end

  defp queue_next_due_delay_ms(queue, hour_flush_delay_ms) do
    now_ms = System.monotonic_time(:millisecond)

    queue
    |> queue_first_queued_values()
    |> Enum.map(fn first_queued_ms ->
      max(first_queued_ms + hour_flush_delay_ms - now_ms, 0)
    end)
    |> Enum.min(fn -> 0 end)
  end

  defp enqueue_registrations(queue, registrations) do
    now_ms = System.monotonic_time(:millisecond)
    Enum.reduce(registrations, queue, &enqueue_registration(&2, &1, :back, now_ms))
  end

  defp enqueue_registration(queue, registration, side, now_ms) when side in [:front, :back] do
    key = registration_key(registration)

    queues_by_key =
      Map.update(queue.queues_by_key, key, queue_with_registration(registration, side), fn
        key_queue ->
          queue_with_registration(key_queue, registration, side)
      end)

    {key_order, queued_keys} = ensure_queued_key(queue, key, side)

    %{
      queue
      | queues_by_key: queues_by_key,
        key_order: key_order,
        queued_keys: queued_keys,
        key_first_queued_ms: Map.put_new(queue.key_first_queued_ms, key, now_ms),
        pending: queue.pending + 1
    }
  end

  defp requeue_failed_batch(queue, []), do: queue

  defp requeue_failed_batch(queue, batch) do
    now_ms = System.monotonic_time(:millisecond)

    batch
    |> Enum.reverse()
    |> Enum.reduce(queue, &enqueue_registration(&2, &1, :front, now_ms))
  end

  defp ensure_queued_key(%{queued_keys: queued_keys, key_order: key_order}, key, side) do
    if MapSet.member?(queued_keys, key) do
      {key_order, queued_keys}
    else
      key_order =
        case side do
          :front -> :queue.in_r(key, key_order)
          _back -> :queue.in(key, key_order)
        end

      {key_order, MapSet.put(queued_keys, key)}
    end
  end

  defp queue_with_registration(registration, :front), do: :queue.in_r(registration, :queue.new())
  defp queue_with_registration(registration, :back), do: :queue.in(registration, :queue.new())

  defp queue_with_registration(key_queue, registration, :front) do
    :queue.in_r(registration, key_queue)
  end

  defp queue_with_registration(key_queue, registration, :back) do
    :queue.in(registration, key_queue)
  end

  defp take_next_batch(queue, max_segments_per_batch, opts) do
    opts =
      opts
      |> Keyword.put_new(:now_ms, System.monotonic_time(:millisecond))
      |> Keyword.put_new(:force?, false)
      |> Keyword.put_new(:hour_flush_delay_ms, 0)

    scan_remaining = MapSet.size(queue.queued_keys)
    take_next_batch(queue, max_segments_per_batch, [], scan_remaining, opts)
  end

  defp take_next_batch(queue, remaining, picked, _scan_remaining, _opts) when remaining <= 0 do
    {Enum.reverse(picked), queue}
  end

  defp take_next_batch(queue, _remaining, picked, scan_remaining, _opts)
       when scan_remaining <= 0 do
    {Enum.reverse(picked), queue}
  end

  defp take_next_batch(queue, remaining, picked, scan_remaining, opts) do
    case pop_next_key(queue) do
      {:empty, queue} ->
        {Enum.reverse(picked), queue}

      {key, key_queue, queue} ->
        if key_due_for_hour_flush?(queue, key, opts) do
          {batch, key_queue, count} = take_from_key_queue(key_queue, remaining)

          queue =
            queue
            |> put_key_queue(key, key_queue, reset_first_queued_ms: Keyword.fetch!(opts, :now_ms))
            |> Map.update!(:pending, &max(&1 - count, 0))

          picked = Enum.reverse(batch, picked)

          take_next_batch(queue, remaining - count, picked, scan_remaining - 1, opts)
        else
          queue = put_key_queue(queue, key, key_queue)
          take_next_batch(queue, remaining, picked, scan_remaining - 1, opts)
        end
    end
  end

  defp key_due_for_hour_flush?(queue, key, opts) do
    Keyword.get(opts, :force?, false) or
      hour_flush_due?(
        queue_key_first_queued_ms(queue, key),
        Keyword.fetch!(opts, :now_ms),
        Keyword.get(opts, :hour_flush_delay_ms, 0)
      )
  end

  defp queue_key_first_queued_ms(%{key_first_queued_ms: first_queued}, key)
       when is_map(first_queued) do
    Map.get(first_queued, key)
  end

  defp queue_key_first_queued_ms(_queue, _key), do: nil

  defp hour_flush_due?(_first_queued_ms, _now_ms, hour_flush_delay_ms)
       when not is_integer(hour_flush_delay_ms) or hour_flush_delay_ms <= 0,
       do: true

  defp hour_flush_due?(first_queued_ms, _now_ms, _hour_flush_delay_ms)
       when not is_integer(first_queued_ms),
       do: true

  defp hour_flush_due?(first_queued_ms, now_ms, hour_flush_delay_ms) do
    now_ms - first_queued_ms >= hour_flush_delay_ms
  end

  defp pop_next_key(%{key_order: key_order} = queue) do
    case :queue.out(key_order) do
      {{:value, key}, key_order} ->
        queue = %{
          queue
          | key_order: key_order,
            queued_keys: MapSet.delete(queue.queued_keys, key)
        }

        case Map.get(queue.queues_by_key, key, :queue.new()) do
          key_queue ->
            if :queue.is_empty(key_queue) do
              queue = delete_key_queue(queue, key)
              pop_next_key(queue)
            else
              {key, key_queue, queue}
            end
        end

      {:empty, _key_order} ->
        {:empty,
         %{
           queue
           | queues_by_key: %{},
             queued_keys: MapSet.new(),
             key_first_queued_ms: %{},
             pending: 0
         }}
    end
  end

  defp take_from_key_queue(key_queue, max_segments_per_batch) do
    1..max_segments_per_batch
    |> Enum.reduce_while({[], key_queue, 0}, fn _index, {batch, key_queue, count} ->
      case :queue.out(key_queue) do
        {{:value, registration}, key_queue} ->
          {:cont, {[registration | batch], key_queue, count + 1}}

        {:empty, key_queue} ->
          {:halt, {batch, key_queue, count}}
      end
    end)
    |> then(fn {batch, key_queue, count} -> {Enum.reverse(batch), key_queue, count} end)
  end

  defp put_key_queue(queue, key, key_queue, opts \\ []) do
    if :queue.is_empty(key_queue) do
      delete_key_queue(queue, key)
    else
      queues_by_key = Map.put(queue.queues_by_key, key, key_queue)
      {key_order, queued_keys} = ensure_queued_key(queue, key, :back)

      key_first_queued_ms =
        case Keyword.fetch(opts, :reset_first_queued_ms) do
          {:ok, now_ms} -> Map.put(queue.key_first_queued_ms, key, now_ms)
          :error -> queue.key_first_queued_ms
        end

      %{
        queue
        | queues_by_key: queues_by_key,
          key_order: key_order,
          queued_keys: queued_keys,
          key_first_queued_ms: key_first_queued_ms
      }
    end
  end

  defp delete_key_queue(queue, key) do
    %{
      queue
      | queues_by_key: Map.delete(queue.queues_by_key, key),
        key_first_queued_ms: Map.delete(queue.key_first_queued_ms, key)
    }
  end

  defp registration_key({target, _opts}), do: registration_key(target)

  defp registration_key(%{
         volume_id: volume_id,
         camera: camera,
         hour_key: hour_key,
         hour_path: hour_path
       }) do
    {volume_id, camera, hour_key, hour_path}
  end

  defp registration_key(other), do: {:unknown, other}

  defp enqueue_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
    case ArchiveCatalogQueue.enqueue(catalog_updates) do
      :ok ->
        state

      {:error, :not_running} ->
        state
        |> merge_catalog_updates(catalog_updates)
        |> schedule_catalog_flush(state.catalog_flush_delay_ms)
    end
  end

  defp merge_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
    Map.update!(state, :catalog_updates, fn existing ->
      Enum.reduce(catalog_updates, existing, fn catalog_update, acc ->
        Map.put(acc, catalog_update_key(catalog_update), catalog_update)
      end)
    end)
  end

  defp catalog_update_key(%{
         target: %{
           volume_id: volume_id,
           volume: %{root: volume_root},
           camera: camera,
           hour_key: hour_key,
           hour_path: hour_path
         }
       }) do
    {volume_id, volume_root, camera, hour_key, hour_path}
  end

  defp flush_catalog_updates(%{catalog_updates: catalog_updates} = state)
       when map_size(catalog_updates) == 0 do
    {:ok, state}
  end

  defp flush_catalog_updates(%{catalog_updates: catalog_updates} = state) do
    updates = Map.values(catalog_updates)

    :ok = FileContract.flush_archive_catalog_updates(updates)

    {:ok,
     %{
       state
       | catalog_updates: new_catalog_updates(),
         catalog_dirty_since_ms: nil,
         catalog_flushes: state.catalog_flushes + 1
     }}
  end

  defp pending_catalog_updates(%{catalog_updates: catalog_updates})
       when is_map(catalog_updates) do
    Map.values(catalog_updates)
  end

  defp pending_catalog_updates(_state), do: []

  defp schedule_drain(%{timer_ref: nil} = state, delay_ms) do
    %{state | timer_ref: Process.send_after(self(), :drain, delay_ms)}
  end

  defp schedule_drain(state, _delay_ms), do: state

  defp schedule_catalog_retry_if_dirty(state, delay_ms) do
    if catalog_updates_pending(state.catalog_updates) > 0 do
      schedule_catalog_retry(state, delay_ms)
    else
      state
    end
  end

  defp schedule_catalog_retry(state, delay_ms) do
    schedule_catalog_flush(state, delay_ms, force_window?: false)
  end

  defp schedule_catalog_flush(state, delay_ms, opts \\ []) do
    now_ms = System.monotonic_time(:millisecond)
    dirty_since_ms = state.catalog_dirty_since_ms || now_ms

    delay_ms =
      delay_ms
      |> normalize_int(state.catalog_flush_delay_ms, 0)
      |> catalog_flush_delay_with_force_window(
        now_ms,
        dirty_since_ms,
        state.catalog_force_flush_ms,
        Keyword.get(opts, :force_window?, true)
      )

    state =
      state
      |> cancel_catalog_timer()
      |> Map.put(:catalog_dirty_since_ms, dirty_since_ms)

    %{state | catalog_timer_ref: Process.send_after(self(), :flush_catalog, delay_ms)}
  end

  defp catalog_flush_delay_with_force_window(
         delay_ms,
         _now_ms,
         _dirty_since_ms,
         _force_ms,
         false
       ),
       do: delay_ms

  defp catalog_flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true)
       when not is_integer(force_ms) or force_ms <= 0 do
    delay_ms
  end

  defp catalog_flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
    force_delay_ms = max(dirty_since_ms + force_ms - now_ms, 0)
    min(delay_ms, force_delay_ms)
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp cancel_catalog_timer(%{catalog_timer_ref: nil} = state), do: state

  defp cancel_catalog_timer(%{catalog_timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | catalog_timer_ref: nil}
  end

  defp maybe_clear_timer(%{queue: queue} = state) do
    if queue_empty?(queue), do: cancel_timer(state), else: state
  end

  defp maybe_clear_timer(state), do: state

  defp apply_runtime_updates(state, updates) when is_map(updates) do
    Enum.reduce(updates, state, fn
      {:max_segments_per_batch, value}, state ->
        Map.put(
          state,
          :max_segments_per_batch,
          normalize_int(value, state.max_segments_per_batch, 1)
        )

      {:hour_flush_delay_ms, value}, state ->
        Map.put(state, :hour_flush_delay_ms, normalize_int(value, state.hour_flush_delay_ms, 0))

      _other, state ->
        state
    end)
  end

  defp reschedule_drain_after_runtime_update(%{queue: queue} = state) do
    if queue_empty?(queue) do
      cancel_timer(state)
    else
      state
      |> cancel_timer()
      |> schedule_drain(next_drain_delay_ms(state))
    end
  end

  defp call_shards(message, timeout, source) do
    case running_shards() do
      [] ->
        :ok

      shards ->
        shards
        |> call_shards(message, timeout, fn _index, _pid -> {:error, :timeout} end, source)
        |> Enum.find(:ok, &match?({:error, _reason}, &1))
    end
  end

  defp call_shards(shards, message, timeout, fallback_fun, source) do
    task_timeout = normalize_int(timeout, 5_000, 1) + 100

    shards
    |> Task.async_stream(
      fn {index, shard_pid} ->
        safe_call(index, shard_pid, message, timeout, fallback_fun.(index, shard_pid), source)
      end,
      max_concurrency: max(length(shards), 1),
      timeout: task_timeout,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, _reason} -> {:error, :timeout}
    end)
  end

  defp running_shards do
    0..(shard_count() - 1)
    |> Enum.map(fn index -> {index, Process.whereis(shard_name(index))} end)
    |> Enum.filter(fn {_index, pid} -> is_pid(pid) end)
  end

  defp aggregate_stats(shard_stats) do
    stats = Enum.map(shard_stats, &normalize_shard_stats/1)

    aggregate = %{
      pending: sum_stats(stats, :pending),
      running: Enum.any?(stats, &Map.get(&1, :running, false)),
      batchesWritten: sum_stats(stats, :batchesWritten),
      catalogUpdatesPending: sum_stats(stats, :catalogUpdatesPending),
      catalogFlushes: sum_stats(stats, :catalogFlushes),
      catalogFlushDelayMs: max_stats(stats, :catalogFlushDelayMs),
      catalogForceFlushMs: max_stats(stats, :catalogForceFlushMs),
      maxSegmentsPerBatch: max_stats(stats, :maxSegmentsPerBatch),
      hourFlushDelayMs: max_stats(stats, :hourFlushDelayMs),
      pendingKeys: sum_stats(stats, :pendingKeys),
      dueKeys: sum_stats(stats, :dueKeys),
      oldestPendingAgeMs: max_stats(stats, :oldestPendingAgeMs),
      failures: sum_stats(stats, :failures),
      droppedMissing: sum_stats(stats, :droppedMissing),
      shardCount: length(stats),
      shards: stats
    }

    case Enum.find(stats, &Map.has_key?(&1, :error)) do
      nil -> aggregate
      error_stats -> Map.put(aggregate, :error, Map.get(error_stats, :error))
    end
  end

  defp merge_catalog_queue_stats(stats, %{running: false}), do: stats

  defp merge_catalog_queue_stats(stats, catalog_stats) when is_map(catalog_stats) do
    stats
    |> Map.update!(:catalogUpdatesPending, &(&1 + int_stat(catalog_stats, :pending)))
    |> Map.update!(:catalogFlushes, &(&1 + int_stat(catalog_stats, :catalogFlushes)))
    |> Map.update!(:failures, &(&1 + int_stat(catalog_stats, :failures)))
    |> Map.put(:catalogUpsertedHours, int_stat(catalog_stats, :upsertedHours))
    |> Map.put(:catalogAddedHours, int_stat(catalog_stats, :addedHours))
    |> Map.put(:catalogUpdatedHours, int_stat(catalog_stats, :updatedHours))
    |> Map.put(:catalogQueue, catalog_stats)
  end

  defp merge_catalog_queue_stats(stats, _catalog_stats), do: stats

  defp stats_catalog_timeout(timeout) do
    timeout
    |> normalize_int(5_000, 1)
    |> min(@stats_catalog_timeout_ms)
  end

  defp normalize_shard_stats(%{} = stats), do: stats
  defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}

  defp sum_stats(stats, key) do
    Enum.reduce(stats, 0, fn stat, acc ->
      acc + int_stat(stat, key)
    end)
  end

  defp int_stat(stat, key) when is_map(stat) do
    case Map.get(stat, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_stat(_stat, _key), do: 0

  defp max_stats(stats, key) do
    stats
    |> Enum.map(&Map.get(&1, key, 0))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> 0 end)
  end

  defp shard_stats_fallback(index, pid) do
    %{
      shardIndex: index,
      pending: 0,
      running: is_pid(pid) and Process.alive?(pid),
      error: :timeout,
      mailboxPending: process_info_value(pid, :message_queue_len, 0),
      memory: process_info_value(pid, :memory, 0)
    }
  end

  defp process_info_value(pid, key, default) when is_pid(pid) do
    case Process.info(pid, key) do
      {^key, value} -> value
      _other -> default
    end
  end

  defp process_info_value(_pid, _key, default), do: default

  defp registration_shard_index(registration) do
    registration
    |> registration_shard_key()
    |> shard_index(shard_count())
  end

  defp registration_shard_key({target, _opts}), do: registration_shard_key(target)

  defp registration_shard_key(%{camera: camera}) when is_binary(camera), do: camera
  defp registration_shard_key(other), do: registration_key(other)

  defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
    if Keyword.get(opts, :start_auxiliary_shards, true) do
      1..(shard_count - 1)
      |> Enum.reduce(%{}, fn index, acc ->
        case start_auxiliary_shard(index, shard_count, opts) do
          {:ok, pid} ->
            Map.put(acc, index, pid)

          {:error, reason} ->
            Logger.warning(
              "Archive index queue failed to start shard=#{index} reason=#{inspect(reason)}"
            )

            acc
        end
      end)
    else
      %{}
    end
  end

  defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}

  defp start_auxiliary_shard(index, shard_count, opts) do
    shard_opts =
      opts
      |> Keyword.put(:name, shard_name(index))
      |> Keyword.put(:shard_index, index)
      |> Keyword.put(:shard_count, shard_count)
      |> Keyword.put(:start_auxiliary_shards, false)

    case GenServer.start_link(__MODULE__, shard_opts, name: shard_name(index)) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, _reason} = error -> error
    end
  end

  defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
    case Enum.find(shards, fn {_index, shard_pid} -> shard_pid == pid end) do
      {index, _pid} ->
        if reason not in [:normal, :shutdown] do
          Logger.warning(
            "Archive index queue shard exited shard=#{index} reason=#{inspect(reason)}, restarting"
          )
        end

        case start_auxiliary_shard(index, state.shard_count, []) do
          {:ok, new_pid} ->
            put_in(state.auxiliary_shards[index], new_pid)

          {:error, start_reason} ->
            Logger.warning(
              "Archive index queue failed to restart shard=#{index} reason=#{inspect(start_reason)}"
            )

            update_in(state.auxiliary_shards, &Map.delete(&1, index))
        end

      nil ->
        state
    end
  end

  defp shard_count do
    default = default_shard_count()

    :sesame_dvr
    |> Application.get_env(@shard_count_env, default)
    |> normalize_int(default, 1)
  end

  defp default_shard_count do
    if Code.ensure_loaded?(Mix) and function_exported?(Mix, :env, 0) and Mix.env() == :test do
      1
    else
      @default_shard_count
    end
  end

  defp shard_index(key, shard_count) when shard_count > 1 do
    :erlang.phash2(key, shard_count)
  end

  defp shard_index(_key, _shard_count), do: 0

  defp shard_name(0), do: __MODULE__

  defp shard_name(index) when is_integer(index) and index > 0 do
    Module.concat(__MODULE__, "Shard#{index}")
  end

  defp option_ms(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp option_int(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp env_int(name, default) do
    name
    |> System.get_env()
    |> normalize_int(default, 0)
  end

  defp safe_call(index, server, message, timeout, fallback, source) do
    GenServer.call(server, message, timeout)
  catch
    :exit, {:timeout, _call} ->
      log_shard_call_fallback(index, server, message, timeout, :timeout, source)
      fallback

    :exit, reason ->
      {:error, reason}
  end

  defp log_shard_call_fallback(index, pid, message, timeout, reason, source) do
    FallbackJournal.record(
      :archive_index_queue_call_fallback,
      "Archive index queue shard call fallback",
      shard_fallback_meta(index, pid, message, timeout, reason, source),
      key: {__MODULE__, :shard_call_fallback, source, message, reason}
    )
  end

  defp shard_fallback_meta(index, pid, message, timeout, reason, source) do
    snapshot = FallbackJournal.process_snapshot(pid)

    %{
      reason: reason,
      callSource: inspect(source),
      message: inspect(message),
      timeoutMs: timeout,
      component: "archive_index_queue",
      shardIndex: index,
      shardPid: Map.get(snapshot, :pid),
      shardAlive: Map.get(snapshot, :alive),
      shardRegisteredName: Map.get(snapshot, :registeredName),
      shardMessageQueueLen: Map.get(snapshot, :messageQueueLen),
      shardCurrentFunction: Map.get(snapshot, :currentFunction),
      shardStatus: Map.get(snapshot, :status),
      shardMemoryBytes: Map.get(snapshot, :memoryBytes),
      shardReductions: Map.get(snapshot, :reductions),
      shardInitialCall: Map.get(snapshot, :initialCall)
    }
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> max(parsed, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp force_shrink_heap(state) do
    state = cancel_heap_shrink_timer(state)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())
        %{state | last_heap_shrink_ms: System.monotonic_time(:millisecond)}

      _other ->
        state
    end
  end

  defp maybe_shrink_heap(state) do
    now_ms = System.monotonic_time(:millisecond)

    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        if heap_shrink_due?(state, now_ms) do
          # Under continuous 800-1000 stream ingest, a shard may never become
          # fully idle, so the idle-only hibernate path cannot release old batch
          # heap. Bound this to a coarse interval: it trims resident memory
          # without adding a forced GC to every segment-registration batch.
          :erlang.garbage_collect(self())
          {state |> cancel_heap_shrink_timer() |> Map.put(:last_heap_shrink_ms, now_ms), true}
        else
          {schedule_heap_shrink_timer(state, now_ms), false}
        end

      _other ->
        {cancel_heap_shrink_timer(state), false}
    end
  end

  defp schedule_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state, _now_ms)
       when is_reference(ref),
       do: state

  defp schedule_heap_shrink_timer(state, now_ms) do
    interval_ms = heap_shrink_interval_ms()

    delay_ms =
      case Map.get(state, :last_heap_shrink_ms) do
        last_ms when is_integer(last_ms) -> max(last_ms + interval_ms - now_ms, 1)
        _other -> interval_ms
      end

    %{state | heap_shrink_timer_ref: Process.send_after(self(), :shrink_heap, delay_ms)}
  end

  defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state) when is_reference(ref) do
    _ = Process.cancel_timer(ref)
    %{state | heap_shrink_timer_ref: nil}
  end

  defp cancel_heap_shrink_timer(state), do: state

  defp heap_shrink_due?(%{last_heap_shrink_ms: nil}, _now_ms), do: true

  defp heap_shrink_due?(%{last_heap_shrink_ms: last_ms}, now_ms)
       when is_integer(last_ms) do
    now_ms - last_ms >= heap_shrink_interval_ms()
  end

  defp heap_shrink_due?(_state, _now_ms), do: true

  defp heap_shrink_interval_ms do
    :sesame_dvr
    |> Application.get_env(:archive_index_queue_heap_shrink_interval_ms, @heap_shrink_interval_ms)
    |> normalize_int(@heap_shrink_interval_ms, 1)
  end

  defp log_failure(batch, reason) do
    Logger.warning(
      "Archive index queue failed to write batch reason=#{inspect(reason)} batch=#{length(batch)}"
    )
  end

  defp drop_missing_targets(batch) do
    Enum.split_with(batch, &registration_target_exists?/1)
    |> case do
      {existing, []} ->
        {existing, []}

      {existing, dropped} ->
        Logger.warning(
          "Archive index queue dropped missing segment targets dropped=#{length(dropped)} batch=#{length(batch)}"
        )

        {existing, dropped}
    end
  end

  defp record_dropped_missing(state, []), do: state

  defp record_dropped_missing(state, dropped) do
    Map.update!(state, :dropped_missing, &(&1 + length(dropped)))
  end

  defp registration_target_exists?({target, _opts}), do: registration_target_exists?(target)

  defp registration_target_exists?(%{segment_path: segment_path}) when is_binary(segment_path) do
    RawFileIO.regular?(segment_path, source: :archive_index_queue_target_regular)
  end

  defp registration_target_exists?(_registration), do: true
end
