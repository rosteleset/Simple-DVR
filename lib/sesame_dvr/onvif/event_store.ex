defmodule SesameDvr.Onvif.EventStore do
  @moduledoc false

  use GenServer

  require Logger

  @default_limit 200
  @max_limit 2_000
  @max_timeline_events 10_000
  @event_time_skew_ms 120_000
  @trim_interval_ms 60 * 60_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def append(device_id, event, retention_days) when is_binary(device_id) and is_map(event) do
    GenServer.call(__MODULE__, {:append, device_id, event, retention_days}, 10_000)
  catch
    :exit, _reason -> :ok
  end

  def list(device_id, params \\ %{}) when is_binary(device_id) do
    GenServer.call(__MODULE__, {:list, device_id, params}, 10_000)
  catch
    :exit, _reason -> empty_response(device_id)
  end

  def clear(device_id) when is_binary(device_id) do
    GenServer.call(__MODULE__, {:clear, device_id}, 10_000)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 10)

    {:ok,
     %{
       dir: Keyword.get(opts, :dir, SesameDvr.onvif_events_dir()),
       trim_next_at: %{}
     }}
  end

  @impl true
  def handle_call({:append, device_id, event, retention_days}, _from, state) do
    event = normalize_event(device_id, event)
    path = event_path(state.dir, device_id)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, Jason.encode!(event) <> "\n", [:append]) do
      {:reply, :ok, maybe_trim_file(state, path, retention_days)}
    else
      {:error, reason} ->
        Logger.warning("Failed to append ONVIF event for #{device_id}: #{inspect(reason)}")
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_call({:list, device_id, params}, _from, state) do
    events =
      state.dir
      |> event_path(device_id)
      |> load_events()

    response =
      events
      |> filter_events(params)
      |> visible_list_events()
      |> limited_response(device_id, params, events)

    {:reply, response, state}
  end

  @impl true
  def handle_call({:clear, device_id}, _from, state) do
    path = event_path(state.dir, device_id)

    result =
      case File.rm(path) do
        :ok -> {:ok, %{deviceId: device_id, deleted: true, total: 0, events: []}}
        {:error, :enoent} -> {:ok, %{deviceId: device_id, deleted: false, total: 0, events: []}}
        {:error, reason} -> {:error, reason}
      end

    state = update_trim_next_at(state, &Map.delete(&1, path))

    {:reply, result, state}
  end

  defp normalize_event(device_id, event) do
    explicit_received_at = string_value(event, :receivedAt)
    received_at = explicit_received_at || DateTime.utc_now() |> DateTime.to_iso8601()
    event_time_value = string_value(event, :eventTime)
    event_time = event_time_value || received_at
    camera_time_offset_ms = int_value(event, :cameraTimeOffsetMs)

    effective_unix_ms =
      event_unix_ms(
        event_time,
        explicit_received_at,
        string_value(event, :unixMs),
        camera_time_offset_ms
      )

    store_received_at? = not is_nil(explicit_received_at) or is_nil(event_time_value)

    event
    |> stringify_keys()
    |> Map.put("deviceId", device_id)
    |> maybe_put_received_at(received_at, store_received_at?)
    |> Map.put("unixMs", effective_unix_ms)
    |> Map.put_new("id", event_id(device_id, received_at, event))
  end

  defp maybe_put_received_at(event, received_at, true),
    do: Map.put_new(event, "receivedAt", received_at)

  defp maybe_put_received_at(event, _received_at, false), do: event

  defp stringify_keys(map) do
    Map.new(map, fn {key, value} -> {to_string(key), normalize_value(value)} end)
  end

  defp normalize_value(value) when is_map(value), do: stringify_keys(value)
  defp normalize_value(value) when is_list(value), do: Enum.map(value, &normalize_value/1)
  defp normalize_value(value) when is_binary(value), do: truncate(value, 8_000)
  defp normalize_value(value) when is_boolean(value) or is_number(value), do: value
  defp normalize_value(nil), do: nil
  defp normalize_value(value), do: inspect(value)

  defp event_id(device_id, received_at, event) do
    :crypto.hash(:sha256, "#{device_id}|#{received_at}|#{inspect(event)}")
    |> Base.encode16(case: :lower)
    |> binary_part(0, 24)
  end

  defp load_events(path) do
    path
    |> File.stream!([], :line)
    |> Stream.flat_map(&decode_line/1)
    |> Enum.to_list()
  rescue
    _error -> []
  end

  defp decode_line(line) do
    case Jason.decode(String.trim(line)) do
      {:ok, event} when is_map(event) -> [event]
      _other -> []
    end
  end

  defp filter_events(events, params) do
    from_ms = unix_ms_param(params["from"] || params[:from])
    to_ms = unix_ms_param(params["to"] || params[:to])

    Enum.filter(events, fn event ->
      unix_ms = event_unix_ms(event)

      (is_nil(from_ms) or unix_ms >= from_ms) and
        (is_nil(to_ms) or unix_ms <= to_ms)
    end)
  end

  defp limited_response(events, device_id, params, timeline_source) do
    timeline_events =
      if timeline_requested?(params), do: timeline_events(timeline_source), else: nil

    events =
      events
      |> Enum.reverse()
      |> Enum.map(&put_effective_unix_ms/1)

    page_size =
      normalize_limit(
        params["pageSize"] || params[:page_size] || params["limit"] || params[:limit]
      )

    total = length(events)
    total_pages = max(1, ceil(total / page_size))
    page = normalize_page(params["page"] || params[:page], total_pages)
    offset = (page - 1) * page_size

    response = %{
      deviceId: device_id,
      total: total,
      page: page,
      pageSize: page_size,
      totalPages: total_pages,
      events: Enum.slice(events, offset, page_size)
    }

    if is_nil(timeline_events) do
      response
    else
      Map.put(response, :timelineEvents, timeline_events)
    end
  end

  defp visible_list_events(events) do
    Enum.reject(events, &initial_motion_transition?/1)
  end

  defp initial_motion_transition?(%{"motionTransition" => %{"from" => nil, "to" => to}})
       when is_boolean(to),
       do: true

  defp initial_motion_transition?(_event), do: false

  defp timeline_requested?(params) do
    value =
      params["timeline"] || params[:timeline] || params["includeTimeline"] ||
        params[:include_timeline]

    value in [true, "true", "1", 1, "yes", "on"]
  end

  defp timeline_events(events) do
    events
    |> Enum.take(-@max_timeline_events)
    |> Enum.map(&put_effective_unix_ms/1)
    |> Enum.map(
      &Map.take(&1, [
        "id",
        "eventTime",
        "receivedAt",
        "unixMs",
        "operation",
        "motion",
        "motionTransition",
        "topic",
        "source",
        "data"
      ])
    )
  end

  defp maybe_trim_file(state, path, retention_days) do
    case retention_cutoff_ms(retention_days) do
      nil ->
        state

      cutoff_ms ->
        now_ms = System.monotonic_time(:millisecond)
        trim_next_at = Map.get(state, :trim_next_at, %{})

        case Map.get(trim_next_at, path) do
          nil ->
            schedule_trim(state, path, now_ms + stable_trim_jitter_ms(path))

          next_at when now_ms < next_at ->
            state

          _due ->
            trim_file(path, cutoff_ms)
            schedule_trim(state, path, now_ms + @trim_interval_ms)
        end
    end
  end

  defp schedule_trim(state, path, next_at) do
    update_trim_next_at(state, &Map.put(&1, path, next_at))
  end

  defp update_trim_next_at(state, fun) when is_function(fun, 1) do
    Map.put(state, :trim_next_at, fun.(Map.get(state, :trim_next_at, %{})))
  end

  defp stable_trim_jitter_ms(path) do
    :erlang.phash2(path, @trim_interval_ms)
  end

  defp trim_file(path, cutoff_ms) do
    events =
      path
      |> load_events()
      |> Enum.filter(fn event ->
        event_unix_ms(event) >= cutoff_ms
      end)

    tmp_path = "#{path}.tmp"
    File.write!(tmp_path, Enum.map_join(events, "", &(Jason.encode!(&1) <> "\n")))
    File.rename!(tmp_path, path)
  rescue
    error ->
      Logger.warning("Failed to trim ONVIF events file #{path}: #{Exception.message(error)}")
      :ok
  end

  defp retention_cutoff_ms(nil),
    do: retention_cutoff_ms(SesameDvr.onvif_event_retention_days())

  defp retention_cutoff_ms(days) when is_number(days) and days > 0 do
    DateTime.utc_now()
    |> DateTime.to_unix(:millisecond)
    |> Kernel.-(trunc(days * 86_400_000))
  end

  defp retention_cutoff_ms(_days), do: nil

  defp event_path(dir, device_id) do
    Path.join(dir, "#{safe_device_id(device_id)}.jsonl")
  end

  defp safe_device_id(device_id) do
    if device_id =~ ~r/^[A-Za-z0-9_.-]+$/ do
      device_id
    else
      :crypto.hash(:sha256, device_id)
      |> Base.encode16(case: :lower)
      |> binary_part(0, 24)
    end
  end

  defp normalize_limit(nil), do: @default_limit

  defp normalize_limit(value) when is_integer(value), do: value |> max(1) |> min(@max_limit)

  defp normalize_limit(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {limit, ""} -> normalize_limit(limit)
      _other -> @default_limit
    end
  end

  defp normalize_limit(_value), do: @default_limit

  defp normalize_page(nil, _total_pages), do: 1

  defp normalize_page(value, total_pages) when is_integer(value) do
    value |> max(1) |> min(total_pages)
  end

  defp normalize_page(value, total_pages) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {page, ""} -> normalize_page(page, total_pages)
      _other -> 1
    end
  end

  defp normalize_page(_value, _total_pages), do: 1

  defp unix_ms_param(nil), do: nil
  defp unix_ms_param(value), do: unix_ms(value)

  defp event_unix_ms(event) do
    event_unix_ms(
      event["eventTime"],
      event["receivedAt"],
      event["unixMs"],
      int_value(event, :cameraTimeOffsetMs)
    )
  end

  defp event_unix_ms(event_time, received_at, stored_unix_ms, camera_time_offset_ms) do
    event_ms = unix_ms_or_nil(event_time)
    event_local_ms = naive_iso_ms_or_nil(event_time)
    received_ms = unix_ms_or_nil(received_at)
    stored_ms = unix_ms_or_nil(stored_unix_ms)

    cond do
      skewed_event_time?(event_ms, received_ms) ->
        received_ms

      not is_nil(event_ms) ->
        event_ms

      unzoned_event_time_matches_received?(event_local_ms, received_ms) ->
        event_local_ms

      is_integer(camera_time_offset_ms) and is_integer(event_local_ms) ->
        event_local_ms - camera_time_offset_ms

      not is_nil(stored_ms) ->
        stored_ms

      not is_nil(received_ms) ->
        received_ms

      true ->
        now_ms()
    end
  end

  defp put_effective_unix_ms(event) when is_map(event) do
    Map.put(event, "unixMs", event_unix_ms(event))
  end

  defp unix_ms(value) when is_integer(value), do: value

  defp unix_ms(value) when is_float(value), do: trunc(value)

  defp unix_ms(value) when is_binary(value) do
    cond do
      value =~ ~r/^\d+$/ ->
        String.to_integer(value)

      true ->
        unix_ms_or_nil(value) || now_ms()
    end
  end

  defp unix_ms(_value), do: now_ms()

  defp unix_ms_or_nil(value) when is_integer(value), do: value
  defp unix_ms_or_nil(value) when is_float(value), do: trunc(value)

  defp unix_ms_or_nil(value) when is_binary(value) do
    cond do
      value =~ ~r/^\d+$/ ->
        String.to_integer(value)

      true ->
        case DateTime.from_iso8601(value) do
          {:ok, datetime, _offset} -> DateTime.to_unix(datetime, :millisecond)
          _other -> nil
        end
    end
  end

  defp unix_ms_or_nil(_value), do: nil

  defp naive_iso_ms_or_nil(value) when is_binary(value) do
    value = String.trim(value)

    if zoned_iso8601?(value) do
      nil
    else
      case NaiveDateTime.from_iso8601(value) do
        {:ok, naive} ->
          naive
          |> DateTime.from_naive!("Etc/UTC")
          |> DateTime.to_unix(:millisecond)

        _other ->
          nil
      end
    end
  end

  defp naive_iso_ms_or_nil(_value), do: nil

  defp zoned_iso8601?(value) when is_binary(value),
    do: value =~ ~r/(?:z|[+-]\d{2}:?\d{2})$/i

  defp int_value(map, key) do
    case string_value(map, key) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp skewed_event_time?(event_ms, received_ms)
       when is_integer(event_ms) and is_integer(received_ms) do
    abs(event_ms - received_ms) > @event_time_skew_ms
  end

  defp skewed_event_time?(_event_ms, _received_ms), do: false

  defp unzoned_event_time_matches_received?(event_local_ms, received_ms)
       when is_integer(event_local_ms) and is_integer(received_ms) do
    abs(event_local_ms - received_ms) <= @event_time_skew_ms
  end

  defp unzoned_event_time_matches_received?(_event_local_ms, _received_ms), do: false

  defp now_ms, do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)

  defp string_value(map, key) do
    Map.get(map, key) || Map.get(map, to_string(key))
  end

  defp truncate(value, max_bytes) when byte_size(value) <= max_bytes, do: value
  defp truncate(value, max_bytes), do: String.slice(value, 0, max_bytes) <> "..."

  defp empty_response(device_id), do: %{deviceId: device_id, total: 0, events: []}
end
