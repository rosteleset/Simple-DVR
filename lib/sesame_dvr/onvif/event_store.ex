defmodule SesameDvr.Onvif.EventStore do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.EdgeAgents
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  @default_limit 200
  @max_limit 2_000
  @max_timeline_events 10_000
  @default_timeline_window_ms 6 * 60 * 60 * 1_000
  @event_time_skew_ms 120_000
  @trim_interval_ms 60 * 60_000
  @recent_id_limit 5_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def append(device_id, event, retention_days) when is_binary(device_id) and is_map(event) do
    GenServer.call(__MODULE__, {:append, device_id, event, retention_days, false}, 10_000)
  catch
    :exit, _reason -> :ok
  end

  def append_unique(device_id, event, retention_days)
      when is_binary(device_id) and is_map(event) do
    GenServer.call(__MODULE__, {:append, device_id, event, retention_days, true}, 10_000)
  catch
    :exit, _reason -> :ok
  end

  def list(device_id, params \\ %{}) when is_binary(device_id) do
    with {:ok, dir} <- event_dir() do
      dir
      |> event_path(device_id)
      |> list_file(device_id, params)
    else
      _error -> empty_response(device_id)
    end
  catch
    :exit, _reason -> empty_response(device_id)
  end

  defp event_dir do
    {:ok, GenServer.call(__MODULE__, :dir, 5_000)}
  catch
    :exit, _reason -> {:error, :unavailable}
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
       event_dirs_ready: MapSet.new(),
       trim_next_at: %{},
       recent_ids: %{},
       motion_started_at: %{}
     }}
  end

  @impl true
  def handle_call({:append, device_id, event, retention_days, unique?}, _from, state) do
    event = normalize_event(device_id, event)
    path = event_path(state.dir, device_id)
    event_id = event["id"]

    with false <- unique? and recent_event?(state, device_id, event_id),
         {:ok, state} <- append_event_line(path, Jason.encode!(event) <> "\n", state) do
      {state, event_range} = materialize_motion_event_range(state, device_id, event)
      maybe_upsert_event_archive_ranges(device_id, event_range)

      state =
        state
        |> maybe_trim_file(path, retention_days)
        |> remember_event_id(device_id, event_id, unique?)

      {:reply, :ok, state}
    else
      true ->
        {:reply, :duplicate, state}

      {:error, reason} ->
        Logger.warning("Failed to append ONVIF event for #{device_id}: #{inspect(reason)}")
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_call(:dir, _from, state) do
    {:reply, state.dir, state}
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

  defp append_event_line(path, line, state) do
    dir = Path.dirname(path)

    # ONVIF motion/event streams can append frequently. Calling mkdir_p for
    # every event is needless metadata I/O once the jsonl directory exists, so
    # the GenServer remembers directories it has already prepared and only
    # retries mkdir_p if the directory disappears under us.
    with {:ok, state} <- ensure_event_dir(state, dir) do
      write_event_line(path, line, state, dir)
    end
  end

  defp write_event_line(path, line, state, dir) do
    case RawFileIO.append(path, line) do
      :ok ->
        {:ok, remember_event_dir(state, dir)}

      {:error, :enoent} ->
        with :ok <- File.mkdir_p(dir),
             :ok <- RawFileIO.append(path, line) do
          {:ok, remember_event_dir(state, dir)}
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp ensure_event_dir(state, dir) do
    if event_dir_ready?(state, dir) do
      {:ok, state}
    else
      with :ok <- File.mkdir_p(dir) do
        {:ok, remember_event_dir(state, dir)}
      end
    end
  end

  defp event_dir_ready?(state, dir) do
    state
    |> Map.get(:event_dirs_ready, MapSet.new())
    |> MapSet.member?(dir)
  end

  defp remember_event_dir(state, dir) do
    Map.update(state, :event_dirs_ready, MapSet.new([dir]), &MapSet.put(&1, dir))
  end

  defp recent_event?(_state, _device_id, event_id) when not is_binary(event_id), do: false

  defp recent_event?(state, device_id, event_id) do
    state
    |> Map.get(:recent_ids, %{})
    |> Map.get(device_id, %{set: MapSet.new()})
    |> Map.fetch!(:set)
    |> MapSet.member?(event_id)
  end

  defp remember_event_id(state, _device_id, event_id, _unique?) when not is_binary(event_id),
    do: state

  defp remember_event_id(state, _device_id, _event_id, false), do: state

  defp remember_event_id(state, device_id, event_id, true) do
    recent_ids = Map.get(state, :recent_ids, %{})
    cache = Map.get(recent_ids, device_id, %{set: MapSet.new(), queue: []})

    cache =
      if MapSet.member?(cache.set, event_id) do
        cache
      else
        queue = [event_id | cache.queue]
        set = MapSet.put(cache.set, event_id)

        {queue, set} =
          if MapSet.size(set) > @recent_id_limit do
            {keep, drop} = Enum.split(queue, @recent_id_limit)
            drop_set = MapSet.new(drop)
            {keep, MapSet.difference(set, drop_set)}
          else
            {queue, set}
          end

        %{set: set, queue: queue}
      end

    Map.put(state, :recent_ids, Map.put(recent_ids, device_id, cache))
  end

  defp materialize_motion_event_range(state, device_id, event) do
    unix_ms = event_unix_ms(event)
    motion_started_at = Map.get(state, :motion_started_at, %{})

    case motion_event_state(event) do
      true ->
        {Map.put(state, :motion_started_at, Map.put_new(motion_started_at, device_id, unix_ms)),
         nil}

      false ->
        case Map.get(motion_started_at, device_id) do
          start_ms when is_integer(start_ms) and unix_ms > start_ms ->
            state = Map.put(state, :motion_started_at, Map.delete(motion_started_at, device_id))
            {state, %{from_unix_ms: start_ms, to_unix_ms: unix_ms}}

          _other ->
            {Map.put(state, :motion_started_at, Map.delete(motion_started_at, device_id)), nil}
        end

      nil ->
        {state, nil}
    end
  end

  defp motion_event_state(%{"motionTransition" => %{"to" => to}}) when is_boolean(to), do: to
  defp motion_event_state(%{"motion" => motion}) when is_boolean(motion), do: motion
  defp motion_event_state(_event), do: nil

  defp maybe_upsert_event_archive_ranges(_device_id, nil), do: :ok

  defp maybe_upsert_event_archive_ranges(device_id, %{from_unix_ms: from_ms, to_unix_ms: to_ms}) do
    device_id
    |> source_streams_for_device()
    |> Enum.each(fn camera_name ->
      upsert_event_archive_range_for_camera(camera_name, from_ms, to_ms)
    end)
  rescue
    error ->
      Logger.debug(
        "Failed to materialize ONVIF event archive range for #{device_id}: #{inspect(error)}"
      )

      :ok
  catch
    :exit, _reason -> :ok
  end

  defp upsert_event_archive_range_for_camera(camera_name, from_ms, to_ms) do
    Store.get()
    |> Config.storage_volumes()
    |> Enum.each(fn volume ->
      from_ms
      |> event_archive_hour_ranges(to_ms)
      |> Enum.each(fn {hour_key, range} ->
        hour_path = Path.join(ArchiveStorage.camera_path(volume, camera_name), hour_key)

        if File.dir?(hour_path) do
          with {:ok, hour_index} <-
                 HourIndex.upsert_event_range(camera_name, hour_key, hour_path, range,
                   hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
                   validate_loaded_segments: false,
                   fingerprint_dir_stat: false,
                   fingerprint_samples: false
                 ) do
            _ =
              CameraIndexMaterializer.enqueue(%{
                volume: volume,
                camera: camera_name,
                upserts: [
                  %{
                    camera: camera_name,
                    hour_key: hour_key,
                    hour_path: hour_path,
                    hour_index: hour_index
                  }
                ]
              })
          end
        end
      end)
    end)
  end

  defp event_archive_hour_ranges(from_ms, to_ms)
       when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms do
    from_ms
    |> event_archive_hour_start_ms()
    |> Stream.iterate(&(&1 + 3_600_000))
    |> Enum.take_while(&(&1 < to_ms))
    |> Enum.map(fn hour_start_ms ->
      hour_end_ms = hour_start_ms + 3_600_000

      {
        event_archive_hour_key(hour_start_ms),
        %{
          from_unix_ms: max(from_ms, hour_start_ms),
          to_unix_ms: min(to_ms, hour_end_ms)
        }
      }
    end)
  end

  defp event_archive_hour_ranges(_from_ms, _to_ms), do: []

  defp event_archive_hour_start_ms(unix_ms), do: div(unix_ms, 3_600_000) * 3_600_000

  defp event_archive_hour_key(unix_ms) do
    {:ok, datetime} = DateTime.from_unix(unix_ms, :millisecond)

    [
      pad(datetime.year, 4),
      pad(datetime.month),
      pad(datetime.day),
      pad(datetime.hour)
    ]
    |> Enum.join("/")
  end

  defp pad(value, width \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(width, "0")
  end

  defp source_streams_for_device(device_id) do
    config = Store.get()

    onvif_streams =
      config.onvif_devices
      |> Enum.filter(&(&1.id == device_id))
      |> Enum.flat_map(&(&1.source_streams || []))

    agent_streams =
      config.cameras
      |> Enum.filter(&agent_event_camera?(&1, device_id))
      |> Enum.map(& &1.name)

    (onvif_streams ++ agent_streams)
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
  end

  defp agent_event_camera?(
         %Camera{
           source_type: "push",
           push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id}
         },
         device_id
       )
       when is_binary(agent_id) and is_binary(agent_camera_id) do
    EdgeAgents.onvif_device_id(agent_id, agent_camera_id) == device_id
  end

  defp agent_event_camera?(_camera, _device_id), do: false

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

  defp decode_line(line) do
    case Jason.decode(String.trim(line)) do
      {:ok, event} when is_map(event) -> [event]
      _other -> []
    end
  end

  defp list_file(path, device_id, params) do
    query = list_query(params)

    {total, timeline_events} =
      if query.events? do
        scan_file(path, query)
      else
        {0, collect_timeline(path, query)}
      end

    total_pages = max(1, ceil(total / query.page_size))
    page = normalize_page(query.page, total_pages)

    events =
      if query.events? do
        collect_page(path, query, total, page)
      else
        []
      end

    response = %{
      deviceId: device_id,
      total: total,
      page: page,
      pageSize: query.page_size,
      totalPages: total_pages,
      events: events,
      hasMoreBefore: page * query.page_size < total,
      nextBeforeUnixMs: next_before_unix_ms(events, page, query.page_size, total)
    }

    if query.timeline? do
      response
      |> Map.put(:timelineEvents, timeline_events)
      |> Map.put(:timelineFromUnixMs, query.timeline_from_ms)
      |> Map.put(:timelineToUnixMs, query.timeline_to_ms)
    else
      response
    end
  end

  defp list_query(params) do
    from_ms = unix_ms_param(params["from"] || params[:from])
    to_ms = unix_ms_param(params["to"] || params[:to])
    timeline? = timeline_requested?(params)
    now = now_ms()
    timeline_to_ms = unix_ms_param(params["timelineTo"] || params[:timeline_to]) || to_ms || now

    timeline_from_ms =
      unix_ms_param(params["timelineFrom"] || params[:timeline_from]) ||
        from_ms ||
        timeline_to_ms - @default_timeline_window_ms

    %{
      events?: events_requested?(params),
      timeline?: timeline?,
      timeline_carry?: timeline_carry_requested?(params),
      from_ms: from_ms,
      to_ms: to_ms,
      before_ms: unix_ms_param(params["before"] || params[:before]),
      after_ms: unix_ms_param(params["after"] || params[:after]),
      timeline_from_ms: timeline_from_ms,
      timeline_to_ms: max(timeline_to_ms, timeline_from_ms + 1),
      page: params["page"] || params[:page],
      page_size:
        normalize_limit(
          params["pageSize"] || params[:page_size] || params["limit"] || params[:limit]
        )
    }
  end

  defp scan_file(path, query) do
    reduce_file(path, {0, empty_timeline_acc(query)}, fn event, {total, timeline_acc} ->
      unix_ms = event_unix_ms(event)

      total =
        if list_event?(event, unix_ms, query) do
          total + 1
        else
          total
        end

      {total, append_timeline_event(timeline_acc, event, unix_ms, query)}
    end)
    |> then(fn {total, timeline_acc} -> {total, timeline_acc_to_list(timeline_acc)} end)
  end

  defp collect_timeline(path, query) do
    path
    |> reduce_file(empty_timeline_acc(query), fn event, timeline_acc ->
      append_timeline_event(timeline_acc, event, event_unix_ms(event), query)
    end)
    |> timeline_acc_to_list()
  end

  defp collect_page(path, query, total, page) do
    offset = (page - 1) * query.page_size
    first_index = max(total - offset - query.page_size, 0)
    last_index = total - offset - 1

    if last_index < first_index do
      []
    else
      {_index, events} =
        reduce_file(path, {0, []}, fn event, {index, events} ->
          unix_ms = event_unix_ms(event)

          if list_event?(event, unix_ms, query) do
            events =
              if index >= first_index and index <= last_index do
                [put_effective_unix_ms(event, unix_ms) | events]
              else
                events
              end

            {index + 1, events}
          else
            {index, events}
          end
        end)

      events
    end
  end

  defp reduce_file(path, acc, fun) do
    path
    |> File.stream!([], :line)
    |> Enum.reduce(acc, fn line, acc ->
      case decode_line(line) do
        [event] -> fun.(event, acc)
        [] -> acc
      end
    end)
  rescue
    _error -> acc
  end

  defp list_event?(event, unix_ms, query) do
    not initial_motion_transition?(event) and
      (is_nil(query.from_ms) or unix_ms >= query.from_ms) and
      (is_nil(query.to_ms) or unix_ms <= query.to_ms) and
      (is_nil(query.before_ms) or unix_ms < query.before_ms) and
      (is_nil(query.after_ms) or unix_ms > query.after_ms)
  end

  defp empty_timeline_acc(%{timeline?: false}), do: nil

  defp empty_timeline_acc(%{timeline?: true}) do
    %{carry: nil, queue: :queue.new(), size: 0}
  end

  defp append_timeline_event(nil, _event, _unix_ms, _query), do: nil

  defp append_timeline_event(acc, event, unix_ms, query) do
    cond do
      unix_ms > query.timeline_to_ms ->
        acc

      unix_ms < query.timeline_from_ms ->
        if query.timeline_carry? do
          %{acc | carry: timeline_event(event, unix_ms)}
        else
          acc
        end

      true ->
        append_bounded_timeline(acc, timeline_event(event, unix_ms))
    end
  end

  defp append_bounded_timeline(acc, event) do
    queue = :queue.in(event, acc.queue)
    size = acc.size + 1

    if size > @max_timeline_events do
      {{:value, _oldest}, queue} = :queue.out(queue)
      %{acc | queue: queue, size: size - 1}
    else
      %{acc | queue: queue, size: size}
    end
  end

  defp timeline_acc_to_list(nil), do: []

  defp timeline_acc_to_list(%{carry: carry, queue: queue}) do
    events = :queue.to_list(queue)

    if carry do
      [carry | events]
    else
      events
    end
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

  defp timeline_carry_requested?(params) do
    value =
      params["timelineCarry"] || params[:timeline_carry] || params["includeTimelineCarry"] ||
        params[:include_timeline_carry]

    value in [true, "true", "1", 1, "yes", "on"]
  end

  defp events_requested?(params) do
    value =
      params["events"] || params[:events] || params["includeEvents"] || params[:include_events]

    value not in [false, "false", "0", 0, "no", "off"]
  end

  defp timeline_event(event, unix_ms) do
    event
    |> put_effective_unix_ms(unix_ms)
    |> Map.take([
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
  end

  defp next_before_unix_ms([], _page, _page_size, _total), do: nil

  defp next_before_unix_ms(events, page, page_size, total) do
    if page * page_size < total do
      events
      |> List.last()
      |> event_unix_ms()
      |> Kernel.-(1)
    else
      nil
    end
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
    tmp_path = "#{path}.tmp"

    File.open!(tmp_path, [:write], fn io ->
      path
      |> File.stream!([], :line)
      |> Enum.each(fn line ->
        case decode_line(line) do
          [event] ->
            if event_unix_ms(event) >= cutoff_ms do
              IO.write(io, Jason.encode!(event))
              IO.write(io, "\n")
            end

          [] ->
            :ok
        end
      end)
    end)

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

  defp put_effective_unix_ms(event, unix_ms) when is_map(event) do
    Map.put(event, "unixMs", unix_ms)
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
