defmodule SesameDvr.Ingest.ArchiveCacheDropQueue do
  @moduledoc false

  use GenServer

  @default_delay_ms 10_000
  @default_batch_size 1_000
  @enabled_env "SESAME_DVR_ARCHIVE_CACHE_DROP_ENABLED"
  @enabled_cache_key {__MODULE__, :enabled}

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enqueue(path) when is_binary(path) do
    if enabled?() do
      case Process.whereis(__MODULE__) do
        pid when is_pid(pid) ->
          send(pid, {:archive_cache_drop, monotonic_ms() + @default_delay_ms, path})
          :ok

        nil ->
          :ok
      end
    else
      :ok
    end
  end

  def enqueue(_path), do: :ok

  @impl true
  def init(opts) do
    {:ok,
     %{
       queue: :queue.new(),
       timer: nil,
       batch_size: Keyword.get(opts, :batch_size, @default_batch_size)
     }}
  end

  @impl true
  def handle_info({:archive_cache_drop, due_ms, path}, state)
      when is_integer(due_ms) and is_binary(path) do
    state =
      %{state | queue: :queue.in({due_ms, path}, state.queue)}
      |> schedule_next()

    {:noreply, state}
  end

  def handle_info(:drain, state) do
    state = %{state | timer: nil}
    {state, due_paths} = pop_due(state, monotonic_ms(), [])
    Enum.each(due_paths, &drop_file_cache/1)
    {:noreply, schedule_next(state)}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp pop_due(%{batch_size: batch_size} = state, _now_ms, acc)
       when length(acc) >= batch_size do
    {%{state | timer: :drain_pending}, Enum.reverse(acc)}
    |> schedule_pending_drain()
  end

  defp pop_due(%{queue: queue} = state, now_ms, acc) do
    case :queue.out(queue) do
      {{:value, {due_ms, path}}, rest} when due_ms <= now_ms ->
        pop_due(%{state | queue: rest}, now_ms, [path | acc])

      _other ->
        {state, Enum.reverse(acc)}
    end
  end

  defp schedule_pending_drain({state, due_paths}) do
    {%{state | timer: Process.send_after(self(), :drain, 0)}, due_paths}
  end

  defp schedule_next(%{timer: timer} = state) when is_reference(timer), do: state

  defp schedule_next(%{timer: :drain_pending} = state) do
    %{state | timer: Process.send_after(self(), :drain, 0)}
  end

  defp schedule_next(%{queue: queue} = state) do
    case :queue.peek(queue) do
      {:value, {due_ms, _path}} ->
        delay = max(due_ms - monotonic_ms(), 0)
        %{state | timer: Process.send_after(self(), :drain, delay)}

      :empty ->
        %{state | timer: nil}
    end
  end

  defp drop_file_cache(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      _ = :file.advise(file, 0, 0, :dont_need)
      _ = :file.close(file)
      :ok
    else
      _other -> :ok
    end
  end

  defp enabled? do
    case Application.fetch_env(:sesame_dvr, :archive_cache_drop_enabled) do
      {:ok, value} -> truthy?(value)
      :error -> cached_env_enabled?()
    end
  end

  defp cached_env_enabled? do
    case :persistent_term.get(@enabled_cache_key, :undefined) do
      value when is_boolean(value) ->
        value

      :undefined ->
        # Keep this best-effort cache drop enabled unless explicitly disabled:
        # high-volume archive writes otherwise leave segment data in Linux page
        # cache long after the files are indexed, which can look like a memory
        # leak under sustained 800-1000 stream ingest.
        value = env_enabled?(System.get_env(@enabled_env))
        :persistent_term.put(@enabled_cache_key, value)
        value
    end
  end

  defp env_enabled?(nil), do: true
  defp env_enabled?(value), do: truthy?(value)

  defp truthy?(value) when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
    do: true

  defp truthy?(_value), do: false

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
end
