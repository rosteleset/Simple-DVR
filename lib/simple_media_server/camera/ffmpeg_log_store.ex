defmodule SimpleMediaServer.Camera.FFmpegLogStore do
  @moduledoc false

  use GenServer

  @default_limit 300
  @max_entries 500
  @max_message_bytes 4_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, streams: %{}}, name: __MODULE__)
  end

  def append(camera_name, level, message, meta \\ %{})
      when is_binary(camera_name) and is_binary(message) do
    GenServer.cast(__MODULE__, {:append, camera_name, entry(level, message, meta)})
  end

  def append_many(camera_name, entries, meta \\ %{})
      when is_binary(camera_name) and is_list(entries) do
    normalized =
      entries
      |> Enum.map(&normalize_entry(&1, meta))
      |> Enum.reject(&is_nil/1)

    if normalized != [] do
      GenServer.cast(__MODULE__, {:append_many, camera_name, normalized})
    end

    :ok
  end

  def list(camera_name, limit \\ @default_limit) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:list, camera_name, normalize_limit(limit)})
  end

  def clear(camera_name) when is_binary(camera_name) do
    GenServer.cast(__MODULE__, {:clear, camera_name})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_cast({:append, camera_name, entry}, state) do
    {:noreply, append_entries(state, camera_name, [entry])}
  end

  @impl true
  def handle_cast({:append_many, camera_name, entries}, state) do
    {:noreply, append_entries(state, camera_name, entries)}
  end

  @impl true
  def handle_cast({:clear, camera_name}, state) do
    {:noreply, update_in(state.streams, &Map.delete(&1, camera_name))}
  end

  @impl true
  def handle_call({:list, camera_name, limit}, _from, state) do
    logs =
      state.streams
      |> Map.get(camera_name, [])
      |> Enum.take(limit)
      |> Enum.reverse()

    {:reply, logs, state}
  end

  defp append_entries(state, camera_name, entries) do
    {stamped, next_seq} =
      Enum.map_reduce(entries, state.seq, fn entry, seq ->
        next = seq + 1

        stamped_entry =
          entry
          |> Map.put(:seq, next)
          |> Map.put(:timestamp, DateTime.utc_now() |> DateTime.to_iso8601())

        {stamped_entry, next}
      end)

    streams =
      Map.update(state.streams, camera_name, Enum.reverse(stamped), fn existing ->
        (Enum.reverse(stamped) ++ existing)
        |> Enum.take(@max_entries)
      end)

    %{state | seq: next_seq, streams: streams}
  end

  defp normalize_entry(%{message: message} = raw, meta) when is_binary(message) do
    level = Map.get(raw, :level) || Map.get(raw, "level") || :info

    entry(level, message, Map.merge(meta, Map.drop(raw, [:level, :message, "level", "message"])))
  end

  defp normalize_entry({level, message}, meta) when is_binary(message) do
    entry(level, message, meta)
  end

  defp normalize_entry(message, meta) when is_binary(message) do
    entry(:info, message, meta)
  end

  defp normalize_entry(_entry, _meta), do: nil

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
