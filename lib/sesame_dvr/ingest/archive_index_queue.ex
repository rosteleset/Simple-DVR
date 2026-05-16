defmodule SesameDvr.Ingest.ArchiveIndexQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Ingest.FileContract

  @first_drain_delay_ms 10_000
  @drain_delay_ms 0
  @retry_delay_ms 5_000
  @max_segments_per_batch 128
  @catalog_flush_delay_ms 10_000
  @catalog_force_flush_ms 60_000
  @max_segments_per_batch_env "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH"
  @catalog_flush_delay_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS"
  @catalog_force_flush_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enqueue(registrations) when is_list(registrations) do
    case Process.whereis(__MODULE__) do
      nil ->
        FileContract.register_archive_segments(registrations)

      _pid ->
        GenServer.cast(__MODULE__, {:enqueue, registrations})
        :ok
    end
  end

  def drain_once(timeout \\ 5_000) do
    case Process.whereis(__MODULE__) do
      nil -> :ok
      _pid -> safe_call(:drain_once, timeout)
    end
  end

  def flush(timeout \\ 30_000) do
    case Process.whereis(__MODULE__) do
      nil -> :ok
      _pid -> safe_call(:flush, timeout)
    end
  end

  def stats(timeout \\ 5_000) do
    case Process.whereis(__MODULE__) do
      nil -> %{pending: 0, running: false}
      _pid -> safe_call(:stats, timeout, %{pending: 0, running: false, error: :timeout})
    end
  end

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)

    {:ok,
     %{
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
       catalog_updates: new_catalog_updates(),
       catalog_timer_ref: nil,
       catalog_dirty_since_ms: nil,
       batches_written: 0,
       catalog_flushes: 0,
       failures: 0,
       dropped_missing: 0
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
    state =
      state
      |> Map.update!(:queue, &enqueue_registrations(&1, registrations))
      |> schedule_drain(state.first_drain_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_call(:drain_once, _from, state) do
    {reply, state} = drain_next_batch(state)
    {:reply, reply, state}
  end

  def handle_call(:flush, _from, state) do
    state = state |> cancel_timer() |> cancel_catalog_timer()

    case drain_all(state) do
      {:ok, state} ->
        case flush_catalog_updates(state) do
          {:ok, state} ->
            {:reply, :ok, state}

          {{:error, _reason} = error, state} ->
            {:reply, error, schedule_catalog_retry(state, state.retry_delay_ms)}
        end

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
       pending: queue_pending(state.queue),
       running: true,
       batchesWritten: state.batches_written,
       catalogUpdatesPending: catalog_updates_pending(state.catalog_updates),
       catalogFlushes: state.catalog_flushes,
       catalogFlushDelayMs: state.catalog_flush_delay_ms,
       catalogForceFlushMs: state.catalog_force_flush_ms,
       failures: state.failures,
       droppedMissing: state.dropped_missing
     }, state}
  end

  @impl true
  def handle_info(:drain, state) do
    state = %{state | timer_ref: nil}
    {_reply, state} = drain_next_batch(state)

    state =
      if queue_empty?(state.queue) do
        state
      else
        schedule_drain(state, state.drain_delay_ms)
      end

    {:noreply, state}
  end

  def handle_info(:flush_catalog, state) do
    state = %{state | catalog_timer_ref: nil}

    case flush_catalog_updates(state) do
      {:ok, state} ->
        {:noreply, state}

      {{:error, reason}, state} ->
        Logger.warning(
          "Archive index queue failed to flush global catalog reason=#{inspect(reason)} updates=#{catalog_updates_pending(state.catalog_updates)}"
        )

        {:noreply,
         state
         |> Map.update!(:failures, &(&1 + 1))
         |> schedule_catalog_retry(state.retry_delay_ms)}
    end
  end

  defp drain_all(state) do
    case drain_next_batch(state) do
      {:ok, state} ->
        if queue_empty?(state.queue), do: {:ok, state}, else: drain_all(state)

      {{:error, _reason} = error, state} ->
        {error, state}
    end
  end

  defp drain_next_batch(%{queue: queue} = state) do
    if queue_empty?(queue) do
      {:ok, %{state | timer_ref: nil}}
    else
      {batch, queue} = take_next_batch(queue, state.max_segments_per_batch)

      state = %{state | queue: queue}

      case batch do
        [] -> {:ok, state |> maybe_clear_timer()}
        batch -> drain_existing_batch(state, batch)
      end
    end
  end

  defp drain_existing_batch(state, batch) do
    case FileContract.register_archive_segments(batch, defer_global_catalog: true) do
      {:ok, catalog_updates} ->
        {:ok,
         state
         |> merge_catalog_updates(catalog_updates)
         |> Map.update!(:batches_written, &(&1 + 1))
         |> schedule_catalog_flush(state.catalog_flush_delay_ms)
         |> maybe_clear_timer()}

      {:error, :bad_segment_attrs} ->
        drain_existing_batch_after_missing_check(state, batch)

      {:error, reason} = error ->
        log_failure(batch, reason)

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
        case FileContract.register_archive_segments(existing, defer_global_catalog: true) do
          {:ok, catalog_updates} ->
            {:ok,
             state
             |> merge_catalog_updates(catalog_updates)
             |> Map.update!(:batches_written, &(&1 + 1))
             |> schedule_catalog_flush(state.catalog_flush_delay_ms)
             |> maybe_clear_timer()}

          {:error, reason} = error ->
            log_failure(existing, reason)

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
      pending: 0
    }
  end

  defp new_catalog_updates, do: %{}

  defp queue_pending(%{pending: pending}) when is_integer(pending), do: pending
  defp queue_pending(_queue), do: 0

  defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates) do
    map_size(catalog_updates)
  end

  defp catalog_updates_pending(_catalog_updates), do: 0

  defp queue_empty?(queue), do: queue_pending(queue) <= 0

  defp enqueue_registrations(queue, registrations) do
    Enum.reduce(registrations, queue, &enqueue_registration(&2, &1, :back))
  end

  defp enqueue_registration(queue, registration, side) when side in [:front, :back] do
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
        pending: queue.pending + 1
    }
  end

  defp requeue_failed_batch(queue, []), do: queue

  defp requeue_failed_batch(queue, batch) do
    batch
    |> Enum.reverse()
    |> Enum.reduce(queue, &enqueue_registration(&2, &1, :front))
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

  defp take_next_batch(queue, max_segments_per_batch) do
    take_next_batch(queue, max_segments_per_batch, [])
  end

  defp take_next_batch(queue, remaining, picked) when remaining <= 0 do
    {Enum.reverse(picked), queue}
  end

  defp take_next_batch(queue, remaining, picked) do
    case pop_next_key(queue) do
      {:empty, queue} ->
        {Enum.reverse(picked), queue}

      {key, key_queue, queue} ->
        {batch, key_queue, count} = take_from_key_queue(key_queue, remaining)

        queue = put_key_queue(queue, key, key_queue)
        queue = %{queue | pending: max(queue.pending - count, 0)}
        picked = Enum.reverse(batch, picked)

        take_next_batch(queue, remaining - count, picked)
    end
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
              queue = %{queue | queues_by_key: Map.delete(queue.queues_by_key, key)}
              pop_next_key(queue)
            else
              {key, key_queue, queue}
            end
        end

      {:empty, _key_order} ->
        {:empty, %{queue | queues_by_key: %{}, queued_keys: MapSet.new(), pending: 0}}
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

  defp put_key_queue(queue, key, key_queue) do
    if :queue.is_empty(key_queue) do
      %{queue | queues_by_key: Map.delete(queue.queues_by_key, key)}
    else
      queues_by_key = Map.put(queue.queues_by_key, key, key_queue)
      {key_order, queued_keys} = ensure_queued_key(queue, key, :back)
      %{queue | queues_by_key: queues_by_key, key_order: key_order, queued_keys: queued_keys}
    end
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

    case FileContract.flush_archive_catalog_updates(updates) do
      :ok ->
        {:ok,
         %{
           state
           | catalog_updates: new_catalog_updates(),
             catalog_dirty_since_ms: nil,
             catalog_flushes: state.catalog_flushes + 1
         }}

      {:error, _reason} = error ->
        {error, state}
    end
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

  defp safe_call(message, timeout, fallback \\ {:error, :timeout}) do
    GenServer.call(__MODULE__, message, timeout)
  catch
    :exit, {:timeout, _call} -> fallback
    :exit, reason -> {:error, reason}
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> max(parsed, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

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
    File.regular?(segment_path)
  end

  defp registration_target_exists?(_registration), do: true
end
