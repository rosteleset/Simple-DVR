defmodule SimpleMediaServer.EventLogStore do
  @moduledoc false

  use GenServer

  @default_limit 300
  @max_entries 1_000
  @max_message_bytes 4_000
  @max_total_bytes 2_000_000
  @hibernate_after_ms 5_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, entries: [], bytes: 0},
      name: __MODULE__,
      hibernate_after: @hibernate_after_ms
    )
  end

  def append(level, message, meta \\ %{}) when is_binary(message) do
    GenServer.cast(__MODULE__, {:append, entry(level, message, meta)})
    :ok
  catch
    :exit, _reason -> :ok
  end

  def list(limit \\ @default_limit) do
    GenServer.call(__MODULE__, {:list, normalize_limit(limit)})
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
    next_seq = state.seq + 1

    stamped =
      entry
      |> Map.put(:seq, next_seq)
      |> Map.put(:timestamp, DateTime.utc_now() |> DateTime.to_iso8601())

    {entries, bytes} = trim_entries([stamped | Map.get(state, :entries, [])])

    {:noreply, %{state | seq: next_seq, entries: entries, bytes: bytes}}
  end

  @impl true
  def handle_cast(:clear, state) do
    {:noreply, %{state | entries: [], bytes: 0}, :hibernate}
  end

  @impl true
  def handle_call({:list, limit}, _from, state) do
    {:reply, state.entries |> Enum.take(limit) |> Enum.reverse(), state}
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

  defp trim_entries(entries) do
    entries
    |> Enum.take(@max_entries)
    |> Enum.reduce_while({[], 0}, fn entry, {acc, total_bytes} ->
      bytes = term_size_bytes(entry)

      if acc == [] or total_bytes + bytes <= @max_total_bytes do
        {:cont, {[entry | acc], total_bytes + bytes}}
      else
        {:halt, {acc, total_bytes}}
      end
    end)
    |> then(fn {trimmed, bytes} -> {Enum.reverse(trimmed), bytes} end)
  end

  defp term_size_bytes(term) do
    :erlang.external_size(term)
  rescue
    _error -> :erts_debug.flat_size(term) * :erlang.system_info(:wordsize)
  end
end
