defmodule SesameDvr.Ingest.ArchiveIndexQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Ingest.FileContract

  @first_drain_delay_ms 10_000
  @drain_delay_ms 50
  @retry_delay_ms 5_000
  @max_segments_per_batch 128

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
    {:ok,
     %{
       queue: [],
       timer_ref: nil,
       first_drain_delay_ms: option_ms(opts, :first_drain_delay_ms, @first_drain_delay_ms, 0),
       drain_delay_ms: option_ms(opts, :drain_delay_ms, @drain_delay_ms, 0),
       retry_delay_ms: option_ms(opts, :retry_delay_ms, @retry_delay_ms, 0),
       max_segments_per_batch:
         option_int(opts, :max_segments_per_batch, @max_segments_per_batch, 1),
       batches_written: 0,
       failures: 0,
       dropped_missing: 0
     }}
  end

  @impl true
  def handle_cast({:enqueue, []}, state), do: {:noreply, state}

  def handle_cast({:enqueue, registrations}, state) when is_list(registrations) do
    state =
      state
      |> Map.update!(:queue, &(&1 ++ registrations))
      |> schedule_drain(state.first_drain_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_call(:drain_once, _from, state) do
    {reply, state} = drain_next_batch(state)
    {:reply, reply, state}
  end

  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    case drain_all(state) do
      {:ok, state} ->
        {:reply, :ok, state}

      {{:error, _reason} = error, state} ->
        {:reply, error, schedule_drain(state, state.retry_delay_ms)}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       pending: length(state.queue),
       running: true,
       batchesWritten: state.batches_written,
       failures: state.failures,
       droppedMissing: state.dropped_missing
     }, state}
  end

  @impl true
  def handle_info(:drain, state) do
    state = %{state | timer_ref: nil}
    {_reply, state} = drain_next_batch(state)

    state =
      if state.queue == [] do
        state
      else
        schedule_drain(state, state.drain_delay_ms)
      end

    {:noreply, state}
  end

  defp drain_all(state) do
    case drain_next_batch(state) do
      {:ok, %{queue: []} = state} -> {:ok, state}
      {:ok, state} -> drain_all(state)
      {{:error, _reason} = error, state} -> {error, state}
    end
  end

  defp drain_next_batch(%{queue: []} = state), do: {:ok, %{state | timer_ref: nil}}

  defp drain_next_batch(state) do
    {batch, remaining} = take_next_batch(state.queue, state.max_segments_per_batch)

    case batch do
      [] ->
        {:ok, %{state | queue: remaining} |> maybe_clear_timer()}

      batch ->
        drain_existing_batch(state, batch, remaining)
    end
  end

  defp drain_existing_batch(state, batch, remaining) do
    case FileContract.register_archive_segments(batch) do
      :ok ->
        {:ok,
         %{state | queue: remaining, batches_written: state.batches_written + 1}
         |> maybe_clear_timer()}

      {:error, :bad_segment_attrs} ->
        drain_existing_batch_after_missing_check(state, batch, remaining)

      {:error, reason} = error ->
        log_failure(batch, reason)

        {error,
         %{
           state
           | queue: batch ++ remaining,
             failures: state.failures + 1
         }}
    end
  end

  defp drain_existing_batch_after_missing_check(state, batch, remaining) do
    {existing, dropped_missing} = drop_missing_targets(batch)
    state = record_dropped_missing(state, dropped_missing)

    cond do
      dropped_missing == [] ->
        error = {:error, :bad_segment_attrs}
        log_failure(batch, :bad_segment_attrs)

        {error,
         %{
           state
           | queue: batch ++ remaining,
             failures: state.failures + 1
         }}

      existing == [] ->
        {:ok, %{state | queue: remaining} |> maybe_clear_timer()}

      true ->
        case FileContract.register_archive_segments(existing) do
          :ok ->
            {:ok,
             %{state | queue: remaining, batches_written: state.batches_written + 1}
             |> maybe_clear_timer()}

          {:error, reason} = error ->
            log_failure(existing, reason)

            {error,
             %{
               state
               | queue: existing ++ remaining,
                 failures: state.failures + 1
             }}
        end
    end
  end

  defp take_next_batch([first | _rest] = queue, max_segments_per_batch) do
    key = registration_key(first)

    {picked, remaining, _count} =
      Enum.reduce(queue, {[], [], 0}, fn registration, {picked, remaining, count} ->
        if count < max_segments_per_batch and registration_key(registration) == key do
          {[registration | picked], remaining, count + 1}
        else
          {picked, [registration | remaining], count}
        end
      end)

    {Enum.reverse(picked), Enum.reverse(remaining)}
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

  defp schedule_drain(%{timer_ref: nil} = state, delay_ms) do
    %{state | timer_ref: Process.send_after(self(), :drain, delay_ms)}
  end

  defp schedule_drain(state, _delay_ms), do: state

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp maybe_clear_timer(%{queue: []} = state), do: cancel_timer(state)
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

  defp safe_call(message, timeout, fallback \\ {:error, :timeout}) do
    GenServer.call(__MODULE__, message, timeout)
  catch
    :exit, {:timeout, _call} -> fallback
    :exit, reason -> {:error, reason}
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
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
