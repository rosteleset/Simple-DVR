defmodule SesameDvr.Failover.EventStore do
  @moduledoc false

  use GenServer

  alias SesameDvr.Storage.RawFileIO

  @max_events_per_stream 1_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def record_transition(camera_name, state, meta \\ %{})
      when is_binary(camera_name) and is_binary(state) do
    GenServer.cast(__MODULE__, {:record_transition, camera_name, state, normalize_meta(meta)})
    :ok
  catch
    :exit, _reason -> :ok
  end

  def repair_ack(camera_name, payload) when is_binary(camera_name) and is_map(payload) do
    GenServer.call(__MODULE__, {:repair_ack, camera_name, payload}, 5_000)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def record_repair(camera_name, status, meta \\ %{})
      when is_binary(camera_name) and is_binary(status) do
    GenServer.cast(__MODULE__, {:record_repair, camera_name, status, normalize_meta(meta)})
    :ok
  catch
    :exit, _reason -> :ok
  end

  def record_cleanup(camera_name, status, meta \\ %{})
      when is_binary(camera_name) and is_binary(status) do
    GenServer.cast(__MODULE__, {:record_cleanup, camera_name, status, normalize_meta(meta)})
    :ok
  catch
    :exit, _reason -> :ok
  end

  def stream_state(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:stream_state, camera_name}, 5_000)
  catch
    :exit, _reason -> %{}
  end

  @impl true
  def init(_opts) do
    {:ok, load_state()}
  end

  @impl true
  def handle_cast({:record_transition, camera_name, state_name, meta}, state) do
    event =
      event("state_transition", camera_name, %{
        "state" => state_name,
        "meta" => meta
      })

    next_state = append_event(state, camera_name, event)
    persist(next_state)
    {:noreply, next_state}
  end

  @impl true
  def handle_cast({:record_repair, camera_name, status, meta}, state) do
    event =
      event("repair", camera_name, %{
        "status" => status,
        "meta" => meta
      })

    next_state = append_event(state, camera_name, event)
    persist(next_state)
    {:noreply, next_state}
  end

  @impl true
  def handle_cast({:record_cleanup, camera_name, status, meta}, state) do
    event =
      event("cleanup", camera_name, %{
        "status" => status,
        "meta" => meta
      })

    next_state =
      state
      |> append_event(camera_name, event)
      |> put_cleanup_status(camera_name, event)

    persist(next_state)
    {:noreply, next_state}
  end

  @impl true
  def handle_call({:repair_ack, camera_name, payload}, _from, state) do
    ranges = normalize_ranges(Map.get(payload, "ranges") || Map.get(payload, :ranges) || [])

    event =
      event("repair_ack", camera_name, %{
        "ranges" => ranges,
        "payload" => sanitize_payload(payload)
      })

    next_state =
      state
      |> append_event(camera_name, event)
      |> put_acknowledged_ranges(camera_name, ranges)

    persist(next_state)

    {:reply, {:ok, stream_payload(next_state, camera_name)}, next_state}
  end

  def handle_call({:stream_state, camera_name}, _from, state) do
    {:reply, stream_payload(state, camera_name), state}
  end

  defp append_event(state, camera_name, event) do
    stream = Map.get(state, camera_name, %{"events" => [], "acknowledgedRanges" => []})
    events = [event | Map.get(stream, "events", [])] |> Enum.take(@max_events_per_stream)
    Map.put(state, camera_name, Map.put(stream, "events", events))
  end

  defp put_acknowledged_ranges(state, camera_name, ranges) do
    update_in(state, [camera_name, "acknowledgedRanges"], fn existing ->
      (ranges ++ List.wrap(existing)) |> merge_ranges()
    end)
  end

  defp put_cleanup_status(state, camera_name, event) do
    cleanup_status =
      event
      |> Map.take(["timestamp", "status", "meta"])
      |> Map.put("kind", "cleanup")

    put_in(state, [camera_name, "cleanupStatus"], cleanup_status)
  end

  defp stream_payload(state, camera_name) do
    state
    |> Map.get(camera_name, %{"events" => [], "acknowledgedRanges" => [], "cleanupStatus" => nil})
    |> Map.update("events", [], &Enum.reverse/1)
  end

  defp event(kind, camera_name, payload) do
    payload
    |> Map.put("kind", kind)
    |> Map.put("streamName", camera_name)
    |> Map.put("timestamp", DateTime.utc_now() |> DateTime.to_iso8601())
  end

  defp normalize_ranges(ranges) when is_list(ranges) do
    ranges
    |> Enum.flat_map(&normalize_range/1)
    |> merge_ranges()
  end

  defp normalize_ranges(_ranges), do: []

  defp normalize_range(%{} = range) do
    from = range_value(range, "from", :from)
    to = range_value(range, "to", :to)

    cond do
      is_number(from) and is_number(to) and to > from ->
        [%{"from" => from, "to" => to}]

      is_binary(from) and is_binary(to) ->
        [%{"from" => from, "to" => to}]

      true ->
        []
    end
  end

  defp normalize_range(_range), do: []

  defp range_value(range, string_key, atom_key),
    do: Map.get(range, string_key) || Map.get(range, atom_key)

  defp merge_ranges(ranges) do
    numeric_ranges = Enum.filter(ranges, &(is_number(&1["from"]) and is_number(&1["to"])))
    other_ranges = ranges -- numeric_ranges

    merged_numeric =
      numeric_ranges
      |> Enum.sort_by(&{&1["from"], &1["to"]})
      |> Enum.reduce([], fn range, acc ->
        range_from = range["from"]

        case acc do
          [%{"to" => previous_to} = previous | rest] when range_from <= previous_to ->
            [Map.put(previous, "to", max(previous_to, range["to"])) | rest]

          _other ->
            [range | acc]
        end
      end)
      |> Enum.reverse()

    merged_numeric ++ other_ranges
  end

  defp sanitize_payload(payload) do
    payload
    |> Enum.map(fn {key, value} -> {to_string(key), sanitize_value(value)} end)
    |> Map.new()
  end

  defp sanitize_value(value) when is_binary(value), do: value

  defp sanitize_value(value) when is_number(value) or is_boolean(value) or is_nil(value),
    do: value

  defp sanitize_value(value) when is_list(value), do: Enum.map(value, &sanitize_value/1)
  defp sanitize_value(value) when is_map(value), do: sanitize_payload(value)
  defp sanitize_value(value), do: inspect(value)

  defp normalize_meta(meta) when is_map(meta), do: sanitize_payload(meta)
  defp normalize_meta(_meta), do: %{}

  defp load_state do
    case RawFileIO.read(path()) do
      {:ok, body} ->
        case Jason.decode(body) do
          {:ok, %{} = decoded} -> decoded
          _other -> %{}
        end

      _other ->
        %{}
    end
  end

  defp persist(state) do
    path = path()
    tmp = path <> ".tmp"
    :ok = RawFileIO.mkdir_p(Path.dirname(path))
    :ok = RawFileIO.write(tmp, Jason.encode!(state))
    :ok = RawFileIO.rename(tmp, path)
  rescue
    _error -> :ok
  end

  defp path do
    Path.join([SesameDvr.state_dir(), "failover", "event-store.json"])
  end
end
