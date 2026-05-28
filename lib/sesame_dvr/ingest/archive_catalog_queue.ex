defmodule SesameDvr.Ingest.ArchiveCatalogQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.FileContract

  @catalog_flush_delay_ms 10_000
  @catalog_force_flush_ms 60_000
  @retry_delay_ms 5_000
  @catalog_flush_delay_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS"
  @catalog_force_flush_env "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS"
  @heap_shrink_threshold_bytes 32 * 1024 * 1024

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def enqueue(catalog_updates) when is_list(catalog_updates) do
    case pid() do
      nil ->
        {:error, :not_running}

      _pid ->
        GenServer.cast(__MODULE__, {:enqueue, catalog_updates})
        :ok
    end
  end

  def flush(timeout \\ 30_000) do
    case pid() do
      nil -> :ok
      _pid -> safe_call(:flush, timeout)
    end
  end

  def stats(timeout \\ 5_000) do
    case pid() do
      nil -> %{pending: 0, running: false}
      _pid -> safe_call(:stats, timeout, %{pending: 0, running: false, error: :timeout})
    end
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       catalog_updates: %{},
       timer_ref: nil,
       dirty_since_ms: nil,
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
       retry_delay_ms: option_ms(opts, :retry_delay_ms, @retry_delay_ms, 0),
       flushes: 0,
       failures: 0
     }}
  end

  @impl true
  def terminate(_reason, state) do
    case pending_catalog_updates(state) do
      [] -> :ok
      updates -> FileContract.flush_archive_catalog_updates(updates)
    end

    :ok
  end

  @impl true
  def handle_cast({:enqueue, []}, state), do: {:noreply, state}

  def handle_cast({:enqueue, catalog_updates}, state) when is_list(catalog_updates) do
    state =
      state
      |> merge_catalog_updates(catalog_updates)
      |> schedule_flush(state.catalog_flush_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    case flush_catalog_updates(state) do
      {:ok, state} ->
        reply_after_flush(:ok, state)

      {{:error, _reason} = error, state} ->
        {:reply, error, schedule_retry(state, state.retry_delay_ms)}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       pending: catalog_updates_pending(state.catalog_updates),
       running: true,
       catalogFlushes: state.flushes,
       catalogFlushDelayMs: state.catalog_flush_delay_ms,
       catalogForceFlushMs: state.catalog_force_flush_ms,
       failures: state.failures
     }, state}
  end

  @impl true
  def handle_info(:flush_catalog, state) do
    state = %{state | timer_ref: nil}

    case flush_catalog_updates(state) do
      {:ok, state} ->
        noreply_after_flush(state)

      {{:error, reason}, state} ->
        Logger.warning(
          "Archive catalog queue failed to flush global catalog reason=#{inspect(reason)} updates=#{catalog_updates_pending(state.catalog_updates)}"
        )

        {:noreply,
         state
         |> Map.update!(:failures, &(&1 + 1))
         |> schedule_retry(state.retry_delay_ms)}
    end
  end

  defp reply_after_flush(reply, state) do
    maybe_shrink_heap()
    {:reply, reply, state, :hibernate}
  end

  defp noreply_after_flush(state) do
    maybe_shrink_heap()
    {:noreply, state, :hibernate}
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
           volume: %Volume{root: volume_root},
           camera: camera,
           hour_key: hour_key,
           hour_path: hour_path
         }
       }) do
    {volume_id, volume_root, camera, hour_key, hour_path}
  end

  defp catalog_update_key(other), do: {:unknown, :erlang.phash2(other)}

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
           | catalog_updates: %{},
             dirty_since_ms: nil,
             flushes: state.flushes + 1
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

  defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates),
    do: map_size(catalog_updates)

  defp catalog_updates_pending(_catalog_updates), do: 0

  defp schedule_retry(state, delay_ms) do
    schedule_flush(state, delay_ms, force_window?: false)
  end

  defp schedule_flush(state, delay_ms, opts \\ [])

  defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
    now_ms = System.monotonic_time(:millisecond)
    dirty_since_ms = state.dirty_since_ms || now_ms

    delay_ms =
      delay_ms
      |> normalize_int(state.catalog_flush_delay_ms, 0)
      |> flush_delay_with_force_window(
        now_ms,
        dirty_since_ms,
        state.catalog_force_flush_ms,
        Keyword.get(opts, :force_window?, true)
      )

    %{
      state
      | dirty_since_ms: dirty_since_ms,
        timer_ref: Process.send_after(self(), :flush_catalog, delay_ms)
    }
  end

  defp schedule_flush(state, _delay_ms, _opts), do: state

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, _force_ms, false),
    do: delay_ms

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true)
       when not is_integer(force_ms) or force_ms <= 0 do
    delay_ms
  end

  defp flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
    force_delay_ms = max(dirty_since_ms + force_ms - now_ms, 0)
    min(delay_ms, force_delay_ms)
  end

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp option_ms(opts, key, default, min) do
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

  defp maybe_shrink_heap do
    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())

      _other ->
        :ok
    end
  end
end
