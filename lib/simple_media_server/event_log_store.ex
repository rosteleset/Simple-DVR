defmodule SimpleMediaServer.EventLogStore do
  @moduledoc false

  use GenServer

  @default_limit 300
  @max_entries 1_000
  @max_message_bytes 4_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, entries: []}, name: __MODULE__)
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
  def init(state), do: {:ok, state}

  @impl true
  def handle_cast({:append, entry}, state) do
    next_seq = state.seq + 1

    stamped =
      entry
      |> Map.put(:seq, next_seq)
      |> Map.put(:timestamp, DateTime.utc_now() |> DateTime.to_iso8601())

    {:noreply,
     %{state | seq: next_seq, entries: [stamped | state.entries] |> Enum.take(@max_entries)}}
  end

  @impl true
  def handle_cast(:clear, state) do
    {:noreply, %{state | entries: []}}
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
end
