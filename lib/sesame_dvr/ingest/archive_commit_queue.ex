defmodule SesameDvr.Ingest.ArchiveCommitQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Ingest.ArchiveTargetBroker

  @default_config_cache_ttl_ms 1_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def enqueue(
        {:sesame_dvr_archive_segment_committed, _camera_name, _volume_id, _segment_path,
         _relative, _hour_key, _unix_ms, _duration} = event
      ) do
    case pid() do
      nil ->
        commit_once(event)

      pid ->
        send(pid, event)
        :ok
    end
  end

  def enqueue(_event), do: :ok

  def stats(timeout \\ 5_000) do
    case pid() do
      nil -> %{running: false, pending: 0}
      _pid -> GenServer.call(__MODULE__, :stats, timeout)
    end
  catch
    :exit, _reason -> %{running: false, pending: 0, error: :timeout}
  end

  @impl true
  def init(opts) do
    {:ok, initial_state(opts)}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    pending =
      self()
      |> Process.info(:message_queue_len)
      |> case do
        {:message_queue_len, value} when is_integer(value) -> value
        _other -> 0
      end

    {:reply,
     %{
       running: true,
       pending: pending,
       processed: state.processed,
       failures: state.failures
     }, state}
  end

  @impl true
  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, duration} = event,
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    {:noreply, process_commit(event, state)}
  end

  def handle_info(message, state) do
    Logger.debug("Archive commit queue ignored unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  defp commit_once(event) do
    _state = process_commit(event, initial_state([]))
    :ok
  end

  defp process_commit(
         {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
          hour_key, unix_ms, duration},
         state
       ) do
    {context, state} = config_context(state)

    case ArchiveTargetBroker.register_committed_segment(
           context,
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration
         ) do
      :ok ->
        DiskFlowMetrics.record_archive_segment(camera_name, segment_path, unix_ms)
        Map.update!(state, :processed, &(&1 + 1))

      {:error, reason} ->
        Logger.warning(
          "Archive commit queue failed to register committed segment camera=#{camera_name} path=#{segment_path} reason=#{inspect(reason)}"
        )

        Map.update!(state, :failures, &(&1 + 1))
    end
  end

  defp initial_state(opts) do
    %{
      config_cache: nil,
      config_cache_ttl_ms:
        opts
        |> Keyword.get(:config_cache_ttl_ms, @default_config_cache_ttl_ms)
        |> normalize_int(@default_config_cache_ttl_ms, 0),
      processed: 0,
      failures: 0
    }
  end

  defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state)
       when is_integer(cached_at_ms) do
    now_ms = System.monotonic_time(:millisecond)

    if now_ms - cached_at_ms <= Map.fetch!(state, :config_cache_ttl_ms) do
      {cache, state}
    else
      refresh_config_context(state, now_ms)
    end
  end

  defp config_context(state),
    do: refresh_config_context(state, System.monotonic_time(:millisecond))

  defp refresh_config_context(state, now_ms) do
    cache =
      Store.get()
      |> ArchiveTargetBroker.build_config_context()
      |> Map.put(:cached_at_ms, now_ms)

    {cache, %{state | config_cache: cache}}
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp normalize_int(_value, default, _min), do: default
end
