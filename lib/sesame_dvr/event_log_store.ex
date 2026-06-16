defmodule SesameDvr.EventLogStore do
  @moduledoc false

  use GenServer

  @default_limit 300
  @max_entries 1_000
  @max_message_bytes 4_000
  @max_total_bytes 2_000_000
  @max_throttle_keys 1_000
  @hibernate_after_ms 5_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, entries: [], bytes: 0, throttle: %{}},
      name: __MODULE__,
      hibernate_after: @hibernate_after_ms
    )
  end

  def append(level, message, meta \\ %{}) when is_binary(message) do
    if SesameDvr.event_log_store_enabled?() do
      GenServer.cast(__MODULE__, {:append, entry(level, message, meta)})
    end

    :ok
  catch
    :exit, _reason -> :ok
  end

  def append_throttled(level, message, throttle_key, throttle_ms) when is_binary(message) do
    append_throttled(level, message, %{}, throttle_key, throttle_ms)
  end

  def append_throttled(level, message, meta, throttle_key, throttle_ms) when is_binary(message) do
    if SesameDvr.event_log_store_enabled?() do
      GenServer.cast(
        __MODULE__,
        {:append_throttled, entry(level, message, meta), throttle_key,
         normalize_throttle_ms(throttle_ms)}
      )
    end

    :ok
  catch
    :exit, _reason -> :ok
  end

  def list(limit \\ @default_limit) do
    if SesameDvr.event_log_store_enabled?() do
      GenServer.call(__MODULE__, {:list, normalize_limit(limit)})
    else
      []
    end
  catch
    :exit, _reason -> []
  end

  def clear do
    GenServer.cast(__MODULE__, :clear)
    :ok
  catch
    :exit, _reason -> :ok
  end

  @impl true
  def init(state) do
    Process.flag(:fullsweep_after, 10)
    {:ok, state, :hibernate}
  end

  @impl true
  def handle_cast({:append, entry}, state) do
    {:noreply, append_entry(state, entry)}
  end

  @impl true
  def handle_cast({:append_throttled, entry, throttle_key, throttle_ms}, state) do
    now_ms = System.monotonic_time(:millisecond)
    throttle = Map.get(state, :throttle, %{})
    last_ms = Map.get(throttle, throttle_key)

    if is_integer(last_ms) and now_ms - last_ms < throttle_ms do
      {:noreply, state}
    else
      next_state = append_entry(state, entry)
      throttle = throttle |> Map.put(throttle_key, now_ms) |> trim_throttle()
      {:noreply, %{next_state | throttle: throttle}}
    end
  end

  @impl true
  def handle_cast(:clear, state) do
    {:noreply, %{state | entries: [], bytes: 0, throttle: %{}}, :hibernate}
  end

  @impl true
  def handle_call({:list, limit}, _from, state) do
    logs =
      state.entries
      |> Enum.take(limit)
      |> Enum.map(&entry_from_cell/1)
      |> Enum.reverse()

    {:reply, logs, state}
  end

  defp entry(level, message, meta) do
    meta
    |> normalize_meta()
    |> Map.merge(%{
      level: normalize_level(level),
      message: truncate_message(message)
    })
  end

  defp normalize_meta(meta) when is_map(meta), do: meta
  defp normalize_meta(_meta), do: %{}

  defp normalize_level(level) when is_atom(level), do: Atom.to_string(level)
  defp normalize_level(level) when is_binary(level), do: level
  defp normalize_level(_level), do: "info"

  defp normalize_throttle_ms(value) when is_integer(value) and value > 0, do: value
  defp normalize_throttle_ms(_value), do: 60_000

  defp normalize_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {number, ""} -> normalize_limit(number)
      _other -> @default_limit
    end
  end

  defp normalize_limit(limit) when is_integer(limit) do
    limit
    |> max(1)
    |> min(@max_entries)
  end

  defp normalize_limit(_limit), do: @default_limit

  defp truncate_message(message) when byte_size(message) <= @max_message_bytes, do: message

  defp truncate_message(message) do
    String.slice(message, 0, @max_message_bytes) <> "..."
  end

  defp append_entry(state, entry) do
    next_seq = state.seq + 1

    stamped =
      entry
      |> Map.put(:seq, next_seq)
      |> Map.put(:timestamp, DateTime.utc_now() |> DateTime.to_iso8601())

    cell = {stamped, term_size_bytes(stamped)}
    {entries, bytes} = trim_entries([cell | Map.get(state, :entries, [])])

    %{state | seq: next_seq, entries: entries, bytes: bytes}
  end

  defp trim_throttle(throttle) when map_size(throttle) <= @max_throttle_keys, do: throttle

  defp trim_throttle(throttle) do
    throttle
    |> Enum.sort_by(fn {_key, timestamp_ms} -> timestamp_ms end, :desc)
    |> Enum.take(@max_throttle_keys)
    |> Map.new()
  end

  defp trim_entries(entries) do
    entries
    |> Enum.reduce_while({[], 0, 0}, fn cell, {acc, total_bytes, count} ->
      {entry, bytes} = normalize_entry_cell(cell)

      if count == 0 or (count < @max_entries and total_bytes + bytes <= @max_total_bytes) do
        {:cont, {[{entry, bytes} | acc], total_bytes + bytes, count + 1}}
      else
        {:halt, {acc, total_bytes, count}}
      end
    end)
    |> then(fn {trimmed, bytes, _count} -> {Enum.reverse(trimmed), bytes} end)
  end

  defp normalize_entry_cell({entry, bytes}) when is_integer(bytes) and bytes >= 0 do
    {entry, bytes}
  end

  defp normalize_entry_cell(entry), do: {entry, term_size_bytes(entry)}

  defp entry_from_cell({entry, bytes}) when is_integer(bytes), do: entry
  defp entry_from_cell(entry), do: entry

  defp term_size_bytes(term) do
    :erlang.external_size(term)
  rescue
    _error -> :erts_debug.flat_size(term) * :erlang.system_info(:wordsize)
  end
end
