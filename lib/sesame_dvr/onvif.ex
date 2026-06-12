defmodule SesameDvr.Onvif do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.EdgeAgents
  alias SesameDvr.EventLogStore
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Onvif.EventSubscriber
  alias SesameDvr.Onvif.Events
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Onvif.RuntimeProxy

  @default_path "/onvif/device_service"
  @default_ports [80, 8000, 8080, 8899]
  @default_timeout_ms 2_000
  @default_page_size 50
  @max_page_size 200
  @max_capability_batch_size 200
  @max_event_subscription_batch_size 200
  @max_device_delete_batch_size 200
  @max_motion_timeline_bucket_seconds 1_800
  @event_state_filters ~w(on off running error stopped)
  @capability_tags [
    {"Analytics", "analytics"},
    {"AnalyticsDevice", "analyticsDevice"},
    {"Device", "device"},
    {"DeviceIO", "deviceIO"},
    {"Display", "display"},
    {"Events", "events"},
    {"Imaging", "imaging"},
    {"Media", "media"},
    {"Media2", "media2"},
    {"PTZ", "ptz"},
    {"Receiver", "receiver"},
    {"Recording", "recording"},
    {"Replay", "replay"},
    {"Search", "search"}
  ]

  def list_devices(params \\ %{}) do
    devices = Store.onvif_devices() |> filter_devices(params["q"] || params[:q])
    page_size = page_size(params["pageSize"] || params[:page_size])
    page = page(params["page"] || params[:page], length(devices), page_size)
    total = length(devices)
    pages = max(1, ceil(total / page_size))
    start = (page - 1) * page_size

    %{
      devices: devices |> Enum.slice(start, page_size) |> Enum.map(&device_json/1),
      page: page,
      pageSize: page_size,
      total: total,
      totalPages: pages
    }
  end

  def add_device(raw) when is_map(raw) do
    with {:ok, device} <- normalize_device(raw),
         {:ok, device} <- Store.add_onvif_device(device) do
      EventLogStore.append(:info, "ONVIF device added: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_added",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, device_json(device)}
    end
  end

  def modify_device(id, raw) when is_binary(id) and is_map(raw) do
    with {:ok, existing} <- fetch_device(id),
         {:ok, device} <- normalize_device(raw, existing),
         {:ok, device} <- Store.update_onvif_device(device) do
      restart_event_subscription_if_running(device)

      EventLogStore.append(:info, "ONVIF device updated: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_updated",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, device_json(device)}
    end
  end

  def delete_device(id) when is_binary(id) do
    with {:ok, device} <- fetch_device(id),
         :ok <- stop_event_subscription_for_delete(id),
         {:ok, _deleted} <- Store.delete_onvif_device(id) do
      EventLogStore.append(:warning, "ONVIF device deleted: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_deleted",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, %{id: device.id, deleted: true}}
    end
  end

  def events_status(id) when is_binary(id) do
    if RuntimeProxy.enabled?() do
      RuntimeProxy.events_status(id)
    else
      events_status_local(id)
    end
  end

  def list_event_collectors do
    if RuntimeProxy.enabled?(),
      do: RuntimeProxy.list_event_collectors(),
      else: list_event_collectors_local()
  end

  def stop_all_event_collectors(reason \\ :license_feature_disabled) do
    ids =
      Store.onvif_devices()
      |> Enum.map(& &1.id)
      |> Enum.concat(EventSubscriber.registered_ids())
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    Enum.each(ids, &EventSubscriber.stop/1)

    EventLogStore.append(:warning, "ONVIF event collectors stopped", %{
      source: "onvif",
      event: "onvif_event_collectors_stopped",
      reason: inspect(reason),
      stopped: length(ids)
    })

    {:ok, %{stopped: length(ids), reason: inspect(reason)}}
  end

  def bulk_event_collectors(action, ids) when is_list(ids) do
    ids = normalize_ids(ids, @max_event_subscription_batch_size)

    cond do
      ids == [] ->
        {:error, :empty_selection}

      action not in ["start", "stop"] ->
        {:error, :invalid_bulk_action}

      true ->
        bulk_event_collectors_checked(action, ids)
    end
  end

  def bulk_event_collectors(_action, _ids), do: {:error, :invalid_ids}

  def bulk_devices("delete", ids) when is_list(ids), do: delete_devices(ids)
  def bulk_devices(_action, ids) when is_list(ids), do: {:error, :invalid_bulk_action}
  def bulk_devices(_action, _ids), do: {:error, :invalid_ids}

  def delete_devices(ids) when is_list(ids) do
    ids = normalize_ids(ids, @max_device_delete_batch_size)

    if ids == [] do
      {:error, :empty_selection}
    else
      devices_by_id = Store.onvif_devices() |> Map.new(&{&1.id, &1})
      devices = ids |> Enum.map(&Map.get(devices_by_id, &1)) |> Enum.reject(&is_nil/1)
      deleted_ids = MapSet.new(Enum.map(devices, & &1.id))

      Enum.each(devices, &stop_event_subscription_for_delete(&1.id))

      with {:ok, deleted} <- Store.delete_onvif_devices(Enum.map(devices, & &1.id)) do
        results =
          Enum.map(ids, fn id ->
            if MapSet.member?(deleted_ids, id) do
              %{id: id, ok: true, deleted: true}
            else
              %{id: id, ok: false, error: "not_found", reason: inspect(:not_found)}
            end
          end)

        EventLogStore.append(:warning, "ONVIF devices bulk delete completed", %{
          source: "onvif",
          event: "onvif_devices_bulk_delete",
          selected: length(ids),
          deleted: length(deleted),
          missing: Enum.count(results, &(not &1.ok))
        })

        {:ok,
         %{
           action: "delete",
           selected: length(ids),
           ok: Enum.count(results, & &1.ok),
           failed: Enum.count(results, &(not &1.ok)),
           results: results,
           devices: Enum.map(deleted, &device_json/1)
         }}
      end
    end
  end

  def delete_devices(_ids), do: {:error, :invalid_ids}

  def subscribe_events(id) when is_binary(id) do
    cond do
      RuntimeProxy.enabled?() -> subscribe_events_via_runtime(id)
      local_event_runtime?() -> subscribe_events_local(id)
      true -> {:error, :onvif_runtime_not_configured}
    end
  end

  def subscribe_events_runtime(id) when is_binary(id) do
    _ = Store.reload()
    subscribe_events_local(id, persist?: false)
  end

  def unsubscribe_events_runtime(id) when is_binary(id) do
    _ = Store.reload()
    unsubscribe_events_local(id, persist?: false)
  end

  defp subscribe_events_local(id, opts \\ []) when is_binary(id) do
    with {:ok, device} <- fetch_device(id),
         :ok <- validate_events_subscription_device(device),
         {:ok, status} <- EventSubscriber.start(device),
         {:ok, device} <- maybe_persist_events_enabled(device, true, opts) do
      {:ok,
       %{
         deviceId: id,
         eventsEnabled: device.events_enabled,
         supported: true,
         eventsXaddr: Events.event_xaddr(device),
         retentionDays: event_retention_days(device),
         pullIntervalMs: event_pull_interval_ms(device),
         subscription: status
       }}
    end
  end

  def unsubscribe_events(id) when is_binary(id) do
    cond do
      RuntimeProxy.enabled?() -> unsubscribe_events_via_runtime(id)
      local_event_runtime?() -> unsubscribe_events_local(id)
      true -> {:error, :onvif_runtime_not_configured}
    end
  end

  defp unsubscribe_events_local(id, opts \\ []) when is_binary(id) do
    with {:ok, device} <- fetch_device(id),
         :ok <- EventSubscriber.stop(id),
         {:ok, device} <- maybe_persist_events_enabled(device, false, opts) do
      {:ok,
       %{
         deviceId: id,
         eventsEnabled: device.events_enabled,
         subscription: EventSubscriber.status(id)
       }}
    end
  end

  def start_configured_event_collectors do
    Store.onvif_devices()
    |> Enum.filter(& &1.events_enabled)
    |> Enum.map(fn device ->
      case validate_events_subscription_device(device) do
        :ok ->
          case EventSubscriber.start(device) do
            {:ok, status} -> %{id: device.id, ok: true, subscription: status}
            {:error, reason} -> %{id: device.id, ok: false, reason: inspect(reason)}
          end

        {:error, reason} ->
          %{id: device.id, ok: false, reason: inspect(reason)}
      end
    end)
  end

  def list_events(id, params \\ %{}) when is_binary(id) do
    with {:ok, device} <- fetch_device(id) do
      events = EventStore.list(id, params)

      {:ok,
       events
       |> Map.put(:retentionDays, event_retention_days(device))
       |> Map.put(:status, event_subscription_status(id))}
    end
  end

  def clear_events(id) when is_binary(id) do
    with {:ok, device} <- fetch_device(id),
         {:ok, result} <- EventStore.clear(id) do
      EventLogStore.append(:warning, "ONVIF events cleared: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_events_cleared",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok,
       result
       |> Map.put(:retentionDays, event_retention_days(device))
       |> Map.put(:status, event_subscription_status(id))}
    end
  end

  def rebuild_motion_event_ranges(opts \\ []) when is_list(opts) do
    EventStore.rebuild_motion_ranges(opts)
  end

  def motion_timeline_for_stream(camera_name, params \\ %{}) when is_binary(camera_name) do
    {from, to} = motion_timeline_bounds(params)
    bucket_seconds = motion_timeline_bucket_seconds(params)

    devices =
      Store.onvif_devices()
      |> Enum.filter(&(camera_name in (&1.source_streams || [])))
      |> Kernel.++(agent_event_devices(camera_name))

    intervals =
      motion_timeline_intervals(camera_name, devices, from, to)
      |> aggregate_motion_timeline_intervals(bucket_seconds)
      |> Enum.sort_by(&{&1.from, &1.deviceId, &1.state})

    %{
      stream: camera_name,
      from: from,
      to: to,
      bucketSeconds: bucket_seconds,
      devices: Enum.map(devices, &motion_timeline_device_json/1),
      intervals: intervals
    }
  end

  defp motion_timeline_bounds(params) do
    now = DateTime.utc_now() |> DateTime.to_unix()
    from = motion_unix_second_param(params["from"] || params[:from]) || now - 6 * 3_600
    to = motion_unix_second_param(params["to"] || params[:to]) || now

    if to > from do
      {from, to}
    else
      {from, from + 1}
    end
  end

  defp motion_timeline_bucket_seconds(params) do
    case integer_param(
           params["bucket"] || params[:bucket] || params["bucketSeconds"] ||
             params[:bucket_seconds]
         ) do
      value when is_integer(value) and value > 0 ->
        min(value, @max_motion_timeline_bucket_seconds)

      _other ->
        0
    end
  end

  defp integer_param(value) when is_integer(value), do: value
  defp integer_param(value) when is_float(value), do: trunc(value)

  defp integer_param(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp integer_param(_value), do: nil

  defp motion_timeline_intervals(_camera_name, [], _from, _to), do: []

  defp motion_timeline_intervals(camera_name, devices, from, to) do
    ranges = MotionEventRangeStore.ranges(camera_name, from * 1_000, to * 1_000)

    cond do
      ranges != [] ->
        primary_device = List.first(devices)

        Enum.map(ranges, fn range ->
          motion_timeline_range_interval(range, primary_device)
        end)

      motion_timeline_legacy_event_store_fallback?() ->
        Enum.flat_map(devices, &motion_timeline_device_intervals(&1, from, to))

      true ->
        []
    end
  end

  defp motion_timeline_range_interval(
         %{from_ms: from_ms, to_ms: to_ms},
         %OnvifDevice{} = device
       ) do
    start_unix = div(from_ms, 1_000)
    end_unix = ceil_unix_second(to_ms)

    %{
      deviceId: device.id,
      state: "motion",
      from: start_unix,
      to: end_unix,
      duration: end_unix - start_unix
    }
  end

  defp motion_timeline_legacy_event_store_fallback? do
    Application.get_env(:sesame_dvr, :motion_timeline_legacy_event_store_fallback, false) == true ||
      motion_timeline_legacy_event_store_fallback_env?()
  end

  defp motion_timeline_legacy_event_store_fallback_env? do
    System.get_env("SESAME_DVR_MOTION_TIMELINE_LEGACY_EVENT_STORE_FALLBACK") in [
      "1",
      "true",
      "TRUE",
      "yes",
      "YES"
    ]
  end

  defp motion_timeline_device_intervals(%OnvifDevice{} = device, from, to) do
    points =
      device.id
      |> EventStore.list(%{
        "events" => "false",
        "timeline" => "true",
        "timelineCarry" => "true",
        "timelineFrom" => from * 1_000,
        "timelineTo" => to * 1_000
      })
      |> motion_timeline_events()
      |> Enum.flat_map(&motion_timeline_event_point/1)
      |> Enum.filter(&(&1.unix <= to))
      |> Enum.sort_by(& &1.unix)

    {intervals, cursor, available, motion} =
      Enum.reduce(points, {[], from, true, nil}, fn point,
                                                    {intervals, cursor, available, motion} ->
        if point.unix < from do
          {available, motion} = motion_state_after_event(point, available, motion)
          {intervals, cursor, available, motion}
        else
          event_unix = clamp(point.unix, from, to)

          intervals =
            append_motion_timeline_interval(
              intervals,
              device,
              motion_timeline_state(available, motion),
              cursor,
              event_unix
            )

          {available, motion} = motion_state_after_event(point, available, motion)
          {intervals, event_unix, available, motion}
        end
      end)

    intervals
    |> append_motion_timeline_interval(
      device,
      motion_timeline_state(available, motion),
      cursor,
      to
    )
    |> Enum.reverse()
    |> merge_motion_timeline_intervals()
  end

  defp agent_event_devices(camera_name) do
    Store.get().cameras
    |> Enum.filter(&agent_event_camera?(&1, camera_name))
    |> Enum.map(fn %Camera{} = camera ->
      push = camera.push
      device_id = EdgeAgents.onvif_device_id(push.agent_id, push.agent_camera_id)

      %OnvifDevice{
        id: device_id,
        name: camera.name,
        host: push.agent_id,
        port: 0,
        path: "/agent/onvif/events",
        enabled: true,
        events_enabled: true,
        capabilities: %{"events" => %{"available" => true}},
        source_streams: [camera.name]
      }
    end)
  end

  defp agent_event_camera?(
         %Camera{
           name: name,
           source_type: "push",
           push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id}
         },
         camera_name
       )
       when name == camera_name and is_binary(agent_id) and is_binary(agent_camera_id),
       do: agent_id != "" and agent_camera_id != ""

  defp agent_event_camera?(_camera, _camera_name), do: false

  defp motion_timeline_events(response) when is_map(response) do
    Map.get(response, :timelineEvents) || Map.get(response, "timelineEvents") || []
  end

  defp motion_timeline_events(_response), do: []

  defp motion_timeline_event_point(event) when is_map(event) do
    case motion_event_unix_seconds(event) do
      nil ->
        []

      unix ->
        [
          %{
            unix: unix,
            operation: motion_event_string(event, :operation),
            motion: motion_event_bool(event, :motion),
            motion_transition: motion_event_transition(event)
          }
        ]
    end
  end

  defp motion_timeline_event_point(_event), do: []

  defp motion_state_after_event(%{operation: "collector_connection_lost"}, _available, _motion),
    do: {false, nil}

  defp motion_state_after_event(
         %{operation: "collector_connection_restored"},
         _available,
         _motion
       ),
       do: {true, false}

  defp motion_state_after_event(%{motion_transition: %{to: to}}, _available, _previous_motion)
       when is_boolean(to),
       do: {true, to}

  defp motion_state_after_event(%{operation: "Initialized"}, available, motion),
    do: {available, motion}

  defp motion_state_after_event(%{motion: motion}, _available, _previous_motion)
       when is_boolean(motion),
       do: {true, motion}

  defp motion_state_after_event(_point, available, motion), do: {available, motion}

  defp motion_timeline_state(false, _motion), do: :unavailable
  defp motion_timeline_state(true, true), do: :motion
  defp motion_timeline_state(true, false), do: :idle
  defp motion_timeline_state(_available, _motion), do: nil

  defp append_motion_timeline_interval(intervals, _device, nil, _from, _to), do: intervals

  defp append_motion_timeline_interval(intervals, _device, _state, from, to) when to <= from,
    do: intervals

  defp append_motion_timeline_interval(intervals, %OnvifDevice{} = device, state, from, to) do
    start_unix = trunc(from)
    end_unix = trunc(to)

    [
      %{
        deviceId: device.id,
        state: Atom.to_string(state),
        from: start_unix,
        to: end_unix,
        duration: end_unix - start_unix
      }
      | intervals
    ]
  end

  defp merge_motion_timeline_intervals(intervals) do
    intervals
    |> Enum.sort_by(&{&1.deviceId, &1.from, &1.state})
    |> Enum.reduce([], fn interval, acc ->
      case acc do
        [last | rest] ->
          if last.deviceId == interval.deviceId and last.state == interval.state and
               interval.from <= last.to + 1 do
            end_unix = max(last.to, interval.to)
            [%{last | to: end_unix, duration: end_unix - last.from} | rest]
          else
            [interval | acc]
          end

        [] ->
          [interval]
      end
    end)
    |> Enum.reverse()
    |> Enum.sort_by(&{&1.from, &1.deviceId, &1.state})
  end

  defp aggregate_motion_timeline_intervals(intervals, bucket_seconds)
       when not is_integer(bucket_seconds) or bucket_seconds <= 0,
       do: intervals

  defp aggregate_motion_timeline_intervals(intervals, bucket_seconds) do
    intervals
    |> aggregate_motion_timeline_state("unavailable", bucket_seconds, ["motion", "idle"])
    |> aggregate_motion_timeline_state("motion", bucket_seconds, ["idle"])
    |> merge_motion_timeline_intervals()
  end

  defp aggregate_motion_timeline_state(intervals, state, bucket_seconds, covered_states) do
    blockers_by_device =
      intervals
      |> Enum.reject(&(&1.state == state or &1.state in covered_states))
      |> Enum.group_by(& &1.deviceId)

    targets =
      intervals
      |> Enum.filter(&(&1.state == state))
      |> merge_motion_timeline_intervals_by_gap(bucket_seconds, blockers_by_device)

    targets_by_device = Enum.group_by(targets, & &1.deviceId)

    others =
      intervals
      |> Enum.reject(&(&1.state == state))
      |> Enum.flat_map(fn interval ->
        covers = Map.get(targets_by_device, interval.deviceId, [])

        if interval.state in covered_states do
          subtract_motion_timeline_covers(interval, covers)
        else
          [interval]
        end
      end)

    targets ++ others
  end

  defp merge_motion_timeline_intervals_by_gap(intervals, gap_seconds, blockers_by_device) do
    intervals
    |> Enum.sort_by(&{&1.deviceId, &1.state, &1.from})
    |> Enum.reduce([], fn interval, acc ->
      case acc do
        [last | rest] ->
          blockers = Map.get(blockers_by_device, interval.deviceId, [])

          if last.deviceId == interval.deviceId and last.state == interval.state and
               interval.from <= last.to + gap_seconds and
               not motion_timeline_blocked?(blockers, last.to, interval.from) do
            end_unix = max(last.to, interval.to)
            [%{last | to: end_unix, duration: end_unix - last.from} | rest]
          else
            [interval | acc]
          end

        [] ->
          [interval]
      end
    end)
    |> Enum.reverse()
  end

  defp motion_timeline_blocked?(_blockers, from, to) when to <= from, do: false

  defp motion_timeline_blocked?(blockers, from, to) do
    Enum.any?(blockers, &(&1.from < to and &1.to > from))
  end

  defp subtract_motion_timeline_covers(interval, covers) do
    Enum.reduce(covers, [interval], fn cover, pieces ->
      Enum.flat_map(pieces, &subtract_motion_timeline_cover(&1, cover))
    end)
  end

  defp subtract_motion_timeline_cover(interval, cover) do
    if cover.to <= interval.from or cover.from >= interval.to do
      [interval]
    else
      [
        motion_timeline_piece(interval, interval.from, min(interval.to, cover.from)),
        motion_timeline_piece(interval, max(interval.from, cover.to), interval.to)
      ]
      |> Enum.reject(&is_nil/1)
    end
  end

  defp motion_timeline_piece(_interval, from, to) when to <= from, do: nil

  defp motion_timeline_piece(interval, from, to),
    do: %{interval | from: from, to: to, duration: to - from}

  defp motion_timeline_device_json(%OnvifDevice{} = device) do
    %{
      deviceId: device.id,
      deviceName: motion_timeline_device_name(device),
      sourceStreams: device.source_streams || []
    }
  end

  defp motion_timeline_device_name(%OnvifDevice{} = device) do
    device.name || List.first(device.source_streams || []) || device.host || device.id
  end

  defp motion_event_unix_seconds(event) do
    motion_unix_second_param(
      motion_event_value(event, :unixMs) ||
        motion_event_value(event, :eventTime) ||
        motion_event_value(event, :receivedAt)
    )
  end

  defp motion_event_string(event, key) do
    case motion_event_value(event, key) do
      value when is_binary(value) -> value
      value when is_atom(value) -> Atom.to_string(value)
      _other -> nil
    end
  end

  defp motion_event_bool(event, key) do
    case motion_event_value(event, key) do
      value when is_boolean(value) -> value
      "true" -> true
      "false" -> false
      _other -> nil
    end
  end

  defp motion_event_transition(event) do
    case motion_event_value(event, :motionTransition) do
      %{} = transition ->
        case motion_event_bool(transition, :to) do
          to when is_boolean(to) -> %{to: to}
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp motion_event_value(event, key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(event, key) -> Map.get(event, key)
      Map.has_key?(event, string_key) -> Map.get(event, string_key)
      true -> nil
    end
  end

  defp motion_unix_second_param(nil), do: nil

  defp motion_unix_second_param(value) when is_integer(value),
    do: normalize_motion_unix_seconds(value)

  defp motion_unix_second_param(value) when is_float(value),
    do: value |> trunc() |> normalize_motion_unix_seconds()

  defp motion_unix_second_param(value) when is_binary(value) do
    value = String.trim(value)

    cond do
      value == "" ->
        nil

      value =~ ~r/^\d+$/ ->
        value |> String.to_integer() |> normalize_motion_unix_seconds()

      true ->
        case DateTime.from_iso8601(value) do
          {:ok, datetime, _offset} -> DateTime.to_unix(datetime)
          _other -> nil
        end
    end
  end

  defp motion_unix_second_param(_value), do: nil

  defp normalize_motion_unix_seconds(value) when value > 10_000_000_000, do: div(value, 1000)
  defp normalize_motion_unix_seconds(value), do: value

  defp ceil_unix_second(unix_ms), do: div(unix_ms + 999, 1_000)

  defp clamp(value, min, max), do: value |> max(min) |> min(max)

  def check_device(id, opts \\ []) when is_binary(id) do
    with {:ok, device} <- fetch_device(id) do
      checked = probe_device(device, opts)
      updated = merge_probe_result(device, checked)

      case Store.update_onvif_device(updated) do
        {:ok, saved} -> {:ok, device_json(saved)}
        {:error, _reason} = error -> error
      end
    end
  end

  def check_capabilities(ids, opts \\ []) when is_list(ids) do
    ids =
      ids
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()
      |> Enum.take(@max_capability_batch_size)

    cond do
      ids == [] ->
        {:error, :empty_selection}

      true ->
        devices_by_id = Store.onvif_devices() |> Map.new(&{&1.id, &1})
        devices = ids |> Enum.map(&Map.get(devices_by_id, &1)) |> Enum.reject(&is_nil/1)
        missing_ids = Enum.reject(ids, &Map.has_key?(devices_by_id, &1))

        EventLogStore.append(:info, "ONVIF capabilities check started", %{
          source: "onvif",
          event: "onvif_capabilities_check_started",
          selected: length(ids),
          tested: length(devices),
          missing: length(missing_ids)
        })

        checked = probe_capability_candidates(devices, opts)

        with {:ok, saved} <- Store.update_onvif_devices(checked) do
          failed = Enum.count(saved, &(&1.capabilities_status == "error"))

          EventLogStore.append(:info, "ONVIF capabilities check completed", %{
            source: "onvif",
            event: "onvif_capabilities_check_completed",
            selected: length(ids),
            tested: length(saved),
            ok: length(saved) - failed,
            failed: failed,
            missing: length(missing_ids)
          })

          {:ok,
           %{
             selected: length(ids),
             tested: length(saved),
             ok: length(saved) - failed,
             failed: failed,
             missingIds: missing_ids,
             devices: Enum.map(saved, &device_json/1)
           }}
        end
    end
  end

  def scan_from_config(opts \\ []) do
    config = Store.get()
    scan_cameras_from_config(config, config.cameras, opts, "ONVIF scan", "onvif_scan")
  end

  def scan_stream_from_config(name, opts \\ [])

  def scan_stream_from_config(name, opts) when is_binary(name) do
    name = String.trim(name)
    config = Store.get()

    case Enum.find(config.cameras || [], &(&1.name == name)) do
      %Camera{} = camera ->
        scan_cameras_from_config(
          config,
          [camera],
          opts,
          "ONVIF stream scan",
          "onvif_stream_scan",
          %{camera: camera.name}
        )

      _other ->
        {:error, :camera_not_found}
    end
  end

  def scan_stream_from_config(_name, _opts), do: {:error, :invalid_stream_name}

  defp scan_cameras_from_config(
         config,
         cameras,
         opts,
         log_label,
         event_prefix,
         extra_metadata \\ %{}
       ) do
    persist? = Keyword.get(opts, :persist?, true)
    candidates = candidates_from_cameras(cameras || [], opts)

    {existing_updates, new_candidates} =
      split_existing_scan_candidates(config.onvif_devices, candidates)

    updated_existing =
      existing_updates
      |> Enum.filter(&onvif_scan_metadata_changed?/1)
      |> Enum.map(&elem(&1, 1))

    EventLogStore.append(
      :info,
      "#{log_label} started",
      Map.merge(
        %{
          source: "onvif",
          event: "#{event_prefix}_started",
          candidates: length(candidates),
          tested: length(new_candidates),
          skippedExisting: length(candidates) - length(new_candidates),
          updatedExisting: length(updated_existing)
        },
        Map.merge(extra_metadata, %{dryRun: not persist?})
      )
    )

    checked = probe_candidates(new_candidates, opts)
    successful = checked |> Enum.filter(&(&1.last_status == "ok")) |> Enum.map(&with_scan_id/1)

    with {:ok, updated} <- maybe_update_existing_scan_devices(updated_existing, persist?),
         {:ok, added} <- maybe_merge_onvif_devices(successful, persist?) do
      EventLogStore.append(
        :info,
        "#{log_label} completed",
        Map.merge(
          %{
            source: "onvif",
            event: "#{event_prefix}_completed",
            candidates: length(candidates),
            tested: length(new_candidates),
            added: length(added),
            updatedExisting: length(updated_existing),
            failed: Enum.count(checked, &(&1.last_status != "ok"))
          },
          Map.merge(extra_metadata, %{dryRun: not persist?})
        )
      )

      {:ok,
       %{
         candidates: Enum.map(candidates, &device_json/1),
         tested: Enum.map(checked, &device_json/1),
         added: Enum.map(added, &device_json/1),
         proposedAdded: Enum.map(successful, &device_json/1),
         proposedUpdated: Enum.map(updated_existing, &device_json/1),
         skippedExisting: length(candidates) - length(new_candidates),
         updatedExisting: length(updated_existing),
         updated: Enum.map(updated, &device_json/1),
         failed: Enum.count(checked, &(&1.last_status != "ok")),
         devices: list_devices(),
         dryRun: not persist?
       }}
    end
  end

  def candidates_from_cameras(cameras, opts \\ []) when is_list(cameras) do
    ports = scan_ports(opts)

    cameras
    |> Enum.flat_map(&candidates_from_camera(&1, ports))
    |> merge_candidate_duplicates()
  end

  defp split_existing_scan_candidates(existing_devices, candidates) do
    existing_by_key = Map.new(existing_devices, &{Config.onvif_device_key(&1), &1})

    candidates
    |> Enum.reduce({%{}, []}, fn candidate, {updates, new_candidates} ->
      key = Config.onvif_device_key(candidate)

      case Map.get(existing_by_key, key) do
        %OnvifDevice{} = existing ->
          updated = merge_scan_metadata(existing, candidate)
          {Map.put(updates, existing.id, {existing, updated}), new_candidates}

        _other ->
          {updates, [candidate | new_candidates]}
      end
    end)
    |> then(fn {updates, new_candidates} ->
      {Map.values(updates), Enum.reverse(new_candidates)}
    end)
  end

  defp merge_scan_metadata(%OnvifDevice{} = existing, %OnvifDevice{} = candidate) do
    streams =
      (existing.source_streams ++ candidate.source_streams)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    %{
      existing
      | name: existing.name || candidate.name || List.first(streams),
        source_streams: streams
    }
  end

  defp onvif_scan_metadata_changed?({existing, updated}) do
    existing.name != updated.name or existing.source_streams != updated.source_streams
  end

  defp update_existing_scan_devices([]), do: {:ok, []}
  defp update_existing_scan_devices(devices), do: Store.update_onvif_devices(devices)

  defp maybe_update_existing_scan_devices(devices, true),
    do: update_existing_scan_devices(devices)

  defp maybe_update_existing_scan_devices(devices, false), do: {:ok, devices}

  defp maybe_merge_onvif_devices(devices, true), do: Store.merge_onvif_devices(devices)
  defp maybe_merge_onvif_devices(_devices, false), do: {:ok, []}

  def device_json(%OnvifDevice{} = device), do: Writer.onvif_device_to_map(device)

  defp events_status_local(id) do
    with {:ok, device} <- fetch_device(id) do
      {:ok,
       %{
         deviceId: id,
         eventsEnabled: device.events_enabled,
         supported: events_supported?(device),
         pullPointSupported: Events.supports_pull_point?(device),
         eventsXaddr: Events.event_xaddr(device),
         retentionDays: event_retention_days(device),
         pullIntervalMs: event_pull_interval_ms(device),
         subscription: EventSubscriber.status(id)
       }}
    end
  end

  defp list_event_collectors_local do
    registered_ids = EventSubscriber.registered_ids()

    collectors =
      Store.onvif_devices()
      |> Enum.filter(&(&1.events_enabled == true or MapSet.member?(registered_ids, &1.id)))
      |> Enum.map(&event_collector_json/1)
      |> Enum.filter(fn collector ->
        collector.eventsEnabled == true or collector.subscription.state != "stopped"
      end)

    %{
      collectors: collectors,
      total: length(collectors),
      running: Enum.count(collectors, &(&1.subscription.running == true)),
      desired: Enum.count(collectors, &(&1.eventsEnabled == true))
    }
  end

  defp event_collectors_payload do
    case list_event_collectors() do
      {:ok, collectors} -> collectors
      {:error, reason} -> %{error: error_name(reason), reason: inspect(reason)}
      collectors when is_map(collectors) -> collectors
    end
  end

  defp event_collector_json(%OnvifDevice{} = device) do
    %{
      deviceId: device.id,
      deviceName: device.name || List.first(device.source_streams || []) || device.host,
      host: device.host,
      port: device.port,
      path: device.path,
      sourceStreams: device.source_streams,
      eventsEnabled: device.events_enabled,
      supported: events_supported?(device),
      pullPointSupported: Events.supports_pull_point?(device),
      eventsXaddr: Events.event_xaddr(device),
      retentionDays: event_retention_days(device),
      pullIntervalMs: event_pull_interval_ms(device),
      subscription: EventSubscriber.status(device.id)
    }
  end

  defp bulk_event_collectors_checked(action, ids) do
    if RuntimeProxy.enabled?() or not local_event_runtime?() do
      bulk_event_collectors_sequential(action, ids)
    else
      bulk_event_collectors_local(action, ids)
    end
  end

  defp bulk_event_collectors_sequential(action, ids) do
    results =
      Enum.map(ids, fn id ->
        case bulk_event_collector_action(action, id) do
          {:ok, result} ->
            Map.put(result, :ok, true)

          {:error, reason} ->
            event_collector_error_result(id, reason)
        end
      end)

    bulk_event_collectors_response(action, ids, results)
  end

  defp bulk_event_collectors_local("start", ids) do
    devices_by_id = Store.onvif_devices() |> Map.new(&{&1.id, &1})

    {results, started_devices} =
      Enum.map_reduce(ids, [], fn id, started ->
        case Map.get(devices_by_id, id) do
          nil ->
            {event_collector_error_result(id, :not_found), started}

          %OnvifDevice{} = device ->
            case validate_events_subscription_device(device) do
              :ok ->
                case EventSubscriber.start(device) do
                  {:ok, status} ->
                    started_device = %{device | events_enabled: true}

                    {event_collector_start_result(started_device, status),
                     [started_device | started]}

                  {:error, reason} ->
                    {event_collector_error_result(id, reason), started}
                end

              {:error, reason} ->
                {event_collector_error_result(id, reason), started}
            end
        end
      end)

    started_devices = Enum.reverse(started_devices)

    case Store.update_onvif_devices(started_devices) do
      {:ok, _saved} ->
        bulk_event_collectors_response("start", ids, results)

      {:error, reason} ->
        Enum.each(started_devices, &EventSubscriber.stop(&1.id))
        {:error, {:persist_failed, reason}}
    end
  end

  defp bulk_event_collectors_local("stop", ids) do
    devices_by_id = Store.onvif_devices() |> Map.new(&{&1.id, &1})

    {results, stopped_devices} =
      Enum.map_reduce(ids, [], fn id, stopped ->
        case Map.get(devices_by_id, id) do
          nil ->
            {event_collector_error_result(id, :not_found), stopped}

          %OnvifDevice{} = device ->
            case EventSubscriber.stop(id) do
              :ok ->
                stopped_device = %{device | events_enabled: false}

                {event_collector_stop_result(stopped_device), [stopped_device | stopped]}

              {:error, reason} ->
                {event_collector_error_result(id, reason), stopped}
            end
        end
      end)

    stopped_devices = Enum.reverse(stopped_devices)

    case Store.update_onvif_devices(stopped_devices) do
      {:ok, _saved} -> bulk_event_collectors_response("stop", ids, results)
      {:error, reason} -> {:error, {:persist_failed, reason}}
    end
  end

  defp bulk_event_collector_action("start", id), do: subscribe_events(id)
  defp bulk_event_collector_action("stop", id), do: unsubscribe_events(id)

  defp event_collector_start_result(%OnvifDevice{} = device, status) do
    %{
      deviceId: device.id,
      eventsEnabled: true,
      supported: true,
      eventsXaddr: Events.event_xaddr(device),
      retentionDays: event_retention_days(device),
      pullIntervalMs: event_pull_interval_ms(device),
      subscription: status,
      ok: true
    }
  end

  defp event_collector_stop_result(%OnvifDevice{} = device) do
    %{
      deviceId: device.id,
      eventsEnabled: false,
      subscription: EventSubscriber.status(device.id),
      ok: true
    }
  end

  defp event_collector_error_result(id, reason) do
    %{
      id: id,
      ok: false,
      error: error_name(reason),
      reason: inspect(reason)
    }
  end

  defp bulk_event_collectors_response(action, ids, results) do
    EventLogStore.append(:info, "ONVIF event collectors bulk #{action} completed", %{
      source: "onvif",
      event: "onvif_event_collectors_bulk",
      action: action,
      selected: length(ids),
      ok: Enum.count(results, & &1.ok),
      failed: Enum.count(results, &(not &1.ok))
    })

    {:ok,
     %{
       action: action,
       selected: length(ids),
       ok: Enum.count(results, & &1.ok),
       failed: Enum.count(results, &(not &1.ok)),
       results: results,
       collectors: event_collectors_payload()
     }}
  end

  defp subscribe_events_via_runtime(id) do
    with {:ok, device} <- fetch_device(id),
         :ok <- validate_events_subscription_device(device),
         {:ok, _device} <- persist_events_enabled(device, true),
         {:ok, _reloaded} <- RuntimeProxy.reload_config(),
         {:ok, result} <- RuntimeProxy.subscribe_events(id) do
      {:ok, result}
    end
  end

  defp unsubscribe_events_via_runtime(id) do
    with {:ok, device} <- fetch_device(id),
         {:ok, _device} <- persist_events_enabled(device, false),
         {:ok, _reloaded} <- RuntimeProxy.reload_config(),
         {:ok, result} <- RuntimeProxy.unsubscribe_events(id) do
      {:ok, result}
    end
  end

  defp normalize_ids(ids, max) do
    ids
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.take(max)
  end

  defp persist_events_enabled(%OnvifDevice{} = device, enabled) when is_boolean(enabled) do
    Store.update_onvif_device(%{device | events_enabled: enabled})
  end

  defp stop_event_subscription_for_delete(id) do
    cond do
      RuntimeProxy.enabled?() ->
        _ = RuntimeProxy.unsubscribe_events(id)
        :ok

      local_event_runtime?() ->
        EventSubscriber.stop(id)

      true ->
        :ok
    end
  end

  defp maybe_persist_events_enabled(%OnvifDevice{} = device, enabled, opts) do
    if Keyword.get(opts, :persist?, true) do
      persist_events_enabled(device, enabled)
    else
      {:ok, %{device | events_enabled: enabled}}
    end
  end

  defp event_subscription_status(id) do
    if RuntimeProxy.enabled?() do
      case RuntimeProxy.events_status(id) do
        {:ok, %{"subscription" => subscription}} when is_map(subscription) ->
          subscription

        {:ok, %{subscription: subscription}} when is_map(subscription) ->
          subscription

        {:error, reason} ->
          %{state: "unknown", running: false, lastError: inspect(reason)}
      end
    else
      EventSubscriber.status(id)
    end
  end

  defp restart_event_subscription_if_running(%OnvifDevice{} = device) do
    cond do
      RuntimeProxy.enabled?() -> restart_event_subscription_via_runtime(device)
      local_event_runtime?() -> restart_event_subscription_local(device)
      true -> :ok
    end
  end

  defp local_event_runtime?, do: SesameDvr.runtime_role() != :dvr

  defp restart_event_subscription_local(%OnvifDevice{} = device) do
    status = EventSubscriber.status(device.id)

    cond do
      device.events_enabled ->
        _ = if status.state != "stopped", do: EventSubscriber.stop(device.id), else: :ok

        case validate_events_subscription_device(device) do
          :ok -> _ = EventSubscriber.start(device)
          {:error, _reason} -> :ok
        end

      status.state != "stopped" ->
        _ = EventSubscriber.stop(device.id)

      true ->
        :ok
    end

    :ok
  end

  defp restart_event_subscription_via_runtime(%OnvifDevice{} = device) do
    _ = RuntimeProxy.reload_config()

    if device.events_enabled do
      _ = RuntimeProxy.subscribe_events(device.id)
    else
      _ = RuntimeProxy.unsubscribe_events(device.id)
    end

    :ok
  end

  defp probe_candidates(candidates, opts) do
    timeout_ms = Keyword.get(opts, :timeout_ms, @default_timeout_ms)
    max_concurrency = Keyword.get(opts, :max_concurrency, 8)

    candidates
    |> Task.async_stream(&probe_device(&1, opts),
      max_concurrency: max(1, max_concurrency),
      timeout: timeout_ms + 1_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(candidates)
    |> Enum.map(fn
      {{:ok, %OnvifDevice{} = checked}, _candidate} ->
        checked

      {{:exit, reason}, candidate} ->
        apply_probe_result(
          candidate,
          DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
          {:error, reason}
        )
    end)
  end

  defp probe_capability_candidates(candidates, opts) do
    timeout_ms = Keyword.get(opts, :timeout_ms, @default_timeout_ms)
    max_concurrency = Keyword.get(opts, :max_concurrency, 8)

    candidates
    |> Task.async_stream(&probe_capabilities(&1, opts),
      max_concurrency: max(1, max_concurrency),
      timeout: timeout_ms + 1_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(candidates)
    |> Enum.map(fn
      {{:ok, %OnvifDevice{} = checked}, _candidate} ->
        checked

      {{:exit, reason}, candidate} ->
        apply_capabilities_result(
          candidate,
          DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
          {:error, reason}
        )
    end)
  end

  defp normalize_device(raw, existing \\ nil) do
    base =
      case existing do
        %OnvifDevice{} -> Writer.onvif_device_to_map(existing)
        _other -> %{}
      end

    raw =
      raw
      |> stringify_keys()
      |> normalize_alias_keys()

    merged =
      base
      |> Map.merge(raw)
      |> maybe_put_existing_id(existing)

    case Loader.build_onvif_device(merged) do
      {:ok, %OnvifDevice{} = device} -> {:ok, device}
      {:error, reason} -> {:error, {:invalid_onvif_device, reason}}
    end
  end

  defp fetch_device(id) do
    case Store.fetch_onvif_device(id) do
      {:ok, %OnvifDevice{} = device} -> {:ok, device}
      :error -> {:error, :not_found}
    end
  end

  defp validate_events_subscription_device(%OnvifDevice{enabled: false}), do: {:error, :disabled}

  defp validate_events_subscription_device(%OnvifDevice{} = device) do
    cond do
      not events_supported?(device) -> {:error, :events_not_supported}
      not Events.supports_pull_point?(device) -> {:error, :pull_point_not_supported}
      not is_binary(Events.event_xaddr(device)) -> {:error, :events_xaddr_missing}
      true -> :ok
    end
  end

  defp events_supported?(%OnvifDevice{} = device) do
    is_map(device.capabilities) and is_map(device.capabilities["events"]) and
      device.capabilities["events"]["available"] != false
  end

  defp event_retention_days(%OnvifDevice{events_retention_days: days}) when is_number(days),
    do: days

  defp event_retention_days(_device), do: SesameDvr.onvif_event_retention_days()

  defp event_pull_interval_ms(%OnvifDevice{events_pull_interval_ms: ms})
       when is_integer(ms) and ms > 0,
       do: ms

  defp event_pull_interval_ms(_device), do: SesameDvr.onvif_event_pull_interval_ms()

  defp stringify_keys(raw) do
    Map.new(raw, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      {key, value} -> {key, value}
    end)
  end

  defp normalize_alias_keys(raw) do
    raw
    |> alias_key("firmware_version", "firmwareVersion")
    |> alias_key("serial_number", "serialNumber")
    |> alias_key("hardware_id", "hardwareId")
    |> alias_key("last_status", "lastStatus")
    |> alias_key("last_error", "lastError")
    |> alias_key("last_checked_at", "lastCheckedAt")
    |> alias_key("capabilities_status", "capabilitiesStatus")
    |> alias_key("capabilities_error", "capabilitiesError")
    |> alias_key("capabilities_checked_at", "capabilitiesCheckedAt")
    |> alias_key("events_enabled", "eventsEnabled")
    |> alias_key("events_retention_days", "eventsRetentionDays")
    |> alias_key("events_pull_interval_ms", "eventsPullIntervalMs")
    |> alias_key("source_streams", "sourceStreams")
  end

  defp alias_key(raw, from, to) do
    if Map.has_key?(raw, from) and not Map.has_key?(raw, to) do
      raw |> Map.put(to, Map.fetch!(raw, from)) |> Map.delete(from)
    else
      raw
    end
  end

  defp maybe_put_existing_id(raw, %OnvifDevice{id: id}), do: Map.put(raw, "id", id)
  defp maybe_put_existing_id(raw, _existing), do: raw

  defp error_name(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error_name({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
  defp error_name(_reason), do: "onvif_failed"

  defp candidates_from_camera(%Camera{source: source, name: name}, ports) do
    case URI.parse(source || "") do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["rtsp", "rtsps"] and is_binary(host) ->
        {username, password} = credentials_from_userinfo(uri.userinfo)
        candidate_ports = ports_from_uri(uri.port, ports)

        Enum.map(candidate_ports, fn port ->
          %OnvifDevice{
            id: nil,
            name: name,
            host: normalize_host(host),
            port: port,
            path: @default_path,
            username: username,
            password: password,
            source_streams: [name]
          }
          |> with_scan_id()
        end)

      _other ->
        []
    end
  end

  defp merge_candidate_duplicates(candidates) do
    candidates
    |> Enum.reduce(%{}, fn candidate, acc ->
      key = Config.onvif_device_key(candidate)

      Map.update(acc, key, candidate, fn existing ->
        streams =
          (existing.source_streams ++ candidate.source_streams)
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()

        %{
          existing
          | name: existing.name || candidate.name || List.first(streams),
            source_streams: streams
        }
      end)
    end)
    |> Map.values()
    |> Enum.sort_by(&{&1.host, &1.port, &1.username || ""})
  end

  defp credentials_from_userinfo(nil), do: {nil, nil}

  defp credentials_from_userinfo(userinfo) do
    case String.split(userinfo, ":", parts: 2) do
      [username, password] -> {decode_userinfo(username), decode_userinfo(password)}
      [username] -> {decode_userinfo(username), nil}
    end
  end

  defp decode_userinfo(nil), do: nil
  defp decode_userinfo(value), do: URI.decode(value)

  defp ports_from_uri(nil, ports), do: ports
  defp ports_from_uri(554, ports), do: ports
  defp ports_from_uri(port, ports) when is_integer(port), do: Enum.uniq([80, port | ports])

  defp scan_ports(opts) do
    case Keyword.get(opts, :ports, @default_ports) do
      ports when is_list(ports) ->
        ports
        |> Enum.filter(&is_integer/1)
        |> Enum.filter(&(&1 >= 1 and &1 <= 65_535))
        |> Enum.uniq()

      _other ->
        @default_ports
    end
  end

  defp page_size(nil), do: @default_page_size

  defp page_size(value) do
    case parse_integer(value) do
      integer when integer >= 1 -> min(integer, @max_page_size)
      _other -> @default_page_size
    end
  end

  defp page(nil, _total, _page_size), do: 1

  defp page(value, total, page_size) do
    pages = max(1, ceil(total / page_size))

    case parse_integer(value) do
      integer when integer >= 1 -> min(integer, pages)
      _other -> 1
    end
  end

  defp filter_devices(devices, nil), do: devices
  defp filter_devices(devices, ""), do: devices

  defp filter_devices(devices, query) when is_binary(query) do
    query =
      query
      |> String.trim()
      |> String.downcase()

    cond do
      query == "" ->
        devices

      event_state_filter_value(query) ->
        filter_devices_by_event_state(devices, event_state_filter_value(query))

      true ->
        Enum.filter(devices, fn device ->
          device
          |> device_search_text()
          |> String.contains?(query)
        end)
    end
  end

  defp filter_devices(devices, _query), do: devices

  defp filter_devices_by_event_state(devices, state) do
    collectors_by_id =
      if state == "off" do
        %{}
      else
        event_collectors_by_device_id()
      end

    Enum.filter(devices, fn device ->
      device_event_display_state(device, Map.get(collectors_by_id, device.id)) == state
    end)
  end

  defp event_state_filter_value("events:stoped"), do: "stopped"

  defp event_state_filter_value("events:" <> state) do
    if state in @event_state_filters, do: state, else: nil
  end

  defp event_state_filter_value(_query), do: nil

  defp event_collectors_by_device_id do
    event_collectors_payload()
    |> payload_collectors()
    |> Enum.reduce(%{}, fn collector, acc ->
      case map_value(collector, :deviceId) || map_value(collector, :device_id) do
        id when is_binary(id) and id != "" -> Map.put(acc, id, collector)
        _other -> acc
      end
    end)
  end

  defp payload_collectors(payload) when is_map(payload) do
    case map_value(payload, :collectors) do
      collectors when is_list(collectors) -> collectors
      _other -> []
    end
  end

  defp payload_collectors(_payload), do: []

  defp device_event_display_state(%OnvifDevice{} = device, collector) do
    if collector_events_enabled?(collector, device) do
      if collector_events_supported?(collector, device) do
        subscription = map_value(collector || %{}, :subscription) || %{}

        if map_value(subscription, :running) == true do
          "running"
        else
          case map_value(subscription, :state) || "stopped" do
            state when state in ["error", "stopped", "off", "running"] -> state
            _other -> "on"
          end
        end
      else
        "error"
      end
    else
      "off"
    end
  end

  defp collector_events_enabled?(collector, %OnvifDevice{} = device) do
    case map_value(collector || %{}, :eventsEnabled) do
      nil -> device.events_enabled == true
      enabled -> enabled == true
    end
  end

  defp collector_events_supported?(collector, %OnvifDevice{} = device) do
    supported = map_value(collector || %{}, :supported)
    pull_point_supported = map_value(collector || %{}, :pullPointSupported)
    events_xaddr = map_value(collector || %{}, :eventsXaddr) || Events.event_xaddr(device)

    supported != false and pull_point_supported != false and events_supported?(device) and
      Events.supports_pull_point?(device) and is_binary(events_xaddr) and events_xaddr != ""
  end

  defp map_value(map, key) when is_map(map) and is_atom(key) do
    case Map.fetch(map, key) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  defp map_value(_map, _key), do: nil

  defp device_search_text(%OnvifDevice{} = device) do
    [
      device.name,
      device.host,
      device.port,
      device.path,
      device.username,
      onvif_url(device),
      device_status_filter_text(device),
      device_capabilities_filter_text(device),
      device_events_filter_text(device),
      Enum.join(device.source_streams || [], " ")
    ]
    |> Enum.map(&search_value/1)
    |> Enum.join(" ")
    |> String.downcase()
  end

  defp device_status_filter_text(%OnvifDevice{last_status: "ok"}), do: "status:ok"
  defp device_status_filter_text(%OnvifDevice{last_status: "error"}), do: "status:error"
  defp device_status_filter_text(%OnvifDevice{}), do: "status:unchecked"

  defp device_capabilities_filter_text(%OnvifDevice{capabilities_status: "ok"}),
    do: "capabilities:ok"

  defp device_capabilities_filter_text(%OnvifDevice{capabilities_status: "error"}),
    do: "capabilities:error"

  defp device_capabilities_filter_text(%OnvifDevice{}), do: "capabilities:unchecked"

  defp device_events_filter_text(%OnvifDevice{events_enabled: true}),
    do: "events:enabled"

  defp device_events_filter_text(%OnvifDevice{}), do: "events:off events:disabled"

  defp search_value(nil), do: ""
  defp search_value(value), do: to_string(value)

  defp parse_integer(value) when is_integer(value), do: value

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp parse_integer(_value), do: nil

  defp probe_device(%OnvifDevice{} = device, opts) do
    probe_fun =
      Keyword.get(opts, :probe_fun) || Application.get_env(:sesame_dvr, :onvif_probe_fun)

    result =
      cond do
        is_function(probe_fun, 1) -> probe_fun.(device)
        is_function(probe_fun, 2) -> probe_fun.(device, opts)
        true -> soap_probe(device, Keyword.get(opts, :timeout_ms, @default_timeout_ms))
      end

    checked_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    apply_probe_result(device, checked_at, result)
  end

  defp probe_capabilities(%OnvifDevice{} = device, opts) do
    probe_fun =
      Keyword.get(opts, :capabilities_probe_fun) ||
        Application.get_env(:sesame_dvr, :onvif_capabilities_probe_fun)

    result =
      cond do
        is_function(probe_fun, 1) ->
          probe_fun.(device)

        is_function(probe_fun, 2) ->
          probe_fun.(device, opts)

        true ->
          soap_capabilities_probe(device, Keyword.get(opts, :timeout_ms, @default_timeout_ms))
      end

    checked_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    apply_capabilities_result(device, checked_at, result)
  end

  defp soap_probe(%OnvifDevice{} = device, timeout_ms) do
    url = onvif_url(device)
    body = device_information_envelope(device.username, device.password)

    headers = [
      {~c"accept", ~c"application/soap+xml, text/xml"},
      {~c"connection", ~c"close"}
    ]

    request = {String.to_charlist(url), headers, ~c"application/soap+xml; charset=utf-8", body}
    http_options = [timeout: timeout_ms, connect_timeout: timeout_ms]
    options = [body_format: :binary]

    case :httpc.request(:post, request, http_options, options) do
      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
        parse_device_information(response_body)

      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in [401, 403] ->
        {:error, {:auth_failed, status, fault_text(response_body)}}

      {:ok, {{_version, status, _reason}, _headers, response_body}} ->
        {:error, {:http_status, status, fault_text(response_body)}}

      {:error, reason} ->
        {:error, reason}
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  defp soap_capabilities_probe(%OnvifDevice{} = device, timeout_ms) do
    url = onvif_url(device)
    body = capabilities_envelope(device.username, device.password)

    headers = [
      {~c"accept", ~c"application/soap+xml, text/xml"},
      {~c"connection", ~c"close"}
    ]

    request = {String.to_charlist(url), headers, ~c"application/soap+xml; charset=utf-8", body}
    http_options = [timeout: timeout_ms, connect_timeout: timeout_ms]
    options = [body_format: :binary]

    case :httpc.request(:post, request, http_options, options) do
      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
        parse_capabilities(response_body)

      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in [401, 403] ->
        {:error, {:auth_failed, status, fault_text(response_body)}}

      {:ok, {{_version, status, _reason}, _headers, response_body}} ->
        {:error, {:http_status, status, fault_text(response_body)}}

      {:error, reason} ->
        {:error, reason}
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  defp parse_device_information(body) when is_binary(body) do
    cond do
      body =~ "GetDeviceInformationResponse" ->
        {:ok,
         %{
           manufacturer: tag_text(body, "Manufacturer"),
           model: tag_text(body, "Model"),
           firmware_version: tag_text(body, "FirmwareVersion"),
           serial_number: tag_text(body, "SerialNumber"),
           hardware_id: tag_text(body, "HardwareId")
         }}

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  defp parse_capabilities(body) when is_binary(body) do
    cond do
      body =~ "GetCapabilitiesResponse" ->
        capabilities =
          @capability_tags
          |> Enum.reduce(%{}, fn {tag, key}, acc ->
            case tag_block(body, tag) do
              nil -> acc
              block -> Map.put(acc, key, capability_entry(block))
            end
          end)

        if capabilities == %{} do
          {:error, :capabilities_not_found}
        else
          {:ok, capabilities}
        end

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  defp apply_probe_result(device, checked_at, {:ok, info}) when is_map(info) do
    %{
      device
      | manufacturer: string_or_nil(info[:manufacturer] || info["manufacturer"]),
        model: string_or_nil(info[:model] || info["model"]),
        firmware_version: string_or_nil(info[:firmware_version] || info["firmwareVersion"]),
        serial_number: string_or_nil(info[:serial_number] || info["serialNumber"]),
        hardware_id: string_or_nil(info[:hardware_id] || info["hardwareId"]),
        last_status: "ok",
        last_error: nil,
        last_checked_at: checked_at
    }
  end

  defp apply_probe_result(device, checked_at, {:error, reason}) do
    %{device | last_status: "error", last_error: inspect(reason), last_checked_at: checked_at}
  end

  defp apply_probe_result(device, checked_at, other) do
    %{device | last_status: "error", last_error: inspect(other), last_checked_at: checked_at}
  end

  defp apply_capabilities_result(device, checked_at, {:ok, capabilities})
       when is_map(capabilities) do
    %{
      device
      | capabilities: normalize_capabilities(capabilities),
        capabilities_status: "ok",
        capabilities_error: nil,
        capabilities_checked_at: checked_at
    }
  end

  defp apply_capabilities_result(device, checked_at, {:error, reason}) do
    %{
      device
      | capabilities_status: "error",
        capabilities_error: inspect(reason),
        capabilities_checked_at: checked_at
    }
  end

  defp apply_capabilities_result(device, checked_at, other) do
    %{
      device
      | capabilities_status: "error",
        capabilities_error: inspect(other),
        capabilities_checked_at: checked_at
    }
  end

  defp merge_probe_result(device, checked) do
    %{
      device
      | manufacturer: checked.manufacturer,
        model: checked.model,
        firmware_version: checked.firmware_version,
        serial_number: checked.serial_number,
        hardware_id: checked.hardware_id,
        last_status: checked.last_status,
        last_error: checked.last_error,
        last_checked_at: checked.last_checked_at
    }
  end

  defp normalize_capabilities(capabilities) do
    capabilities
    |> Enum.reduce(%{}, fn {key, value}, acc ->
      key = to_string(key)
      if key == "", do: acc, else: Map.put(acc, key, normalize_capability_value(value))
    end)
  end

  defp normalize_capability_value(value) when is_map(value) do
    Map.new(value, fn {key, child} -> {to_string(key), normalize_capability_value(child)} end)
  end

  defp normalize_capability_value(value) when is_list(value) do
    Enum.map(value, &normalize_capability_value/1)
  end

  defp normalize_capability_value(value)
       when is_binary(value) or is_boolean(value) or is_number(value) do
    value
  end

  defp normalize_capability_value(nil), do: nil
  defp normalize_capability_value(value), do: inspect(value)

  defp with_scan_id(%OnvifDevice{} = device) do
    %{device | id: device.id || generated_id(device)}
  end

  defp generated_id(%OnvifDevice{} = device) do
    device
    |> Config.onvif_device_key()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
    |> binary_part(0, 16)
  end

  defp onvif_url(%OnvifDevice{} = device) do
    host = format_host(device.host)
    "http://#{host}:#{device.port}#{device.path}"
  end

  defp format_host(host) do
    if String.contains?(host, ":") and not String.starts_with?(host, "[") do
      "[#{host}]"
    else
      host
    end
  end

  defp device_information_envelope(username, password) do
    security = wsse_security_header(username, password)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
      <s:Header>#{security}</s:Header>
      <s:Body>
        <tds:GetDeviceInformation/>
      </s:Body>
    </s:Envelope>
    """
  end

  defp capabilities_envelope(username, password) do
    security = wsse_security_header(username, password)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
      <s:Header>#{security}</s:Header>
      <s:Body>
        <tds:GetCapabilities>
          <tds:Category>All</tds:Category>
        </tds:GetCapabilities>
      </s:Body>
    </s:Envelope>
    """
  end

  defp tag_block(body, tag) do
    pattern = ~r/<(?:\w+:)?#{tag}(?:\s[^>]*)?>(.*?)<\/(?:\w+:)?#{tag}>/s

    case Regex.run(pattern, body) do
      [_full, value] -> value
      _other -> nil
    end
  end

  defp capability_entry(block) do
    %{"available" => true}
    |> put_capability_optional("xaddr", tag_text(block, "XAddr"))
    |> put_capability_optional("features", capability_leaf_values(block))
  end

  defp capability_leaf_values(block) do
    ~r/<(?:\w+:)?([A-Za-z][\w.-]*)(?:\s[^>]*)?>([^<]*)<\/(?:\w+:)?\1>/s
    |> Regex.scan(block)
    |> Enum.reduce(%{}, fn [_full, tag, value], acc ->
      value = value |> strip_xml() |> xml_unescape() |> String.trim()

      cond do
        value == "" -> acc
        tag == "XAddr" -> acc
        String.length(value) > 512 -> acc
        true -> Map.put_new(acc, tag, value)
      end
    end)
    |> empty_map_to_nil()
  end

  defp put_capability_optional(map, _key, nil), do: map
  defp put_capability_optional(map, _key, value) when value == %{}, do: map
  defp put_capability_optional(map, key, value), do: Map.put(map, key, value)
  defp empty_map_to_nil(value) when value == %{}, do: nil
  defp empty_map_to_nil(value), do: value

  defp wsse_security_header(nil, _password), do: ""
  defp wsse_security_header("", _password), do: ""

  defp wsse_security_header(username, password) do
    password = password || ""
    nonce = :crypto.strong_rand_bytes(16)
    created = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    digest = :crypto.hash(:sha, nonce <> created <> password) |> Base.encode64()

    """
    <wsse:Security s:mustUnderstand="1"
      xmlns:wsse="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd"
      xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
      <wsse:UsernameToken>
        <wsse:Username>#{xml_escape(username)}</wsse:Username>
        <wsse:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">#{digest}</wsse:Password>
        <wsse:Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">#{Base.encode64(nonce)}</wsse:Nonce>
        <wsu:Created>#{created}</wsu:Created>
      </wsse:UsernameToken>
    </wsse:Security>
    """
  end

  defp tag_text(body, tag) do
    case Regex.run(~r/<(?:\w+:)?#{tag}[^>]*>(.*?)<\/(?:\w+:)?#{tag}>/s, body) do
      [_full, value] -> value |> strip_xml() |> xml_unescape() |> string_or_nil()
      _other -> nil
    end
  end

  defp fault_text(body) when is_binary(body) do
    tag_text(body, "Text") || tag_text(body, "Reason") || tag_text(body, "faultstring")
  end

  defp auth_fault?(body) do
    body =~ "NotAuthorized" or body =~ "InvalidSecurity" or body =~ "FailedAuthentication" or
      body =~ "Unauthorized"
  end

  defp strip_xml(value) do
    value
    |> String.replace(~r/<[^>]+>/, "")
    |> String.trim()
  end

  defp xml_escape(value) do
    value
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  defp xml_unescape(value) do
    value
    |> String.replace("&apos;", "'")
    |> String.replace("&quot;", "\"")
    |> String.replace("&gt;", ">")
    |> String.replace("&lt;", "<")
    |> String.replace("&amp;", "&")
  end

  defp string_or_nil(nil), do: nil

  defp string_or_nil(value) do
    value = value |> to_string() |> String.trim()
    if value == "", do: nil, else: value
  end

  defp normalize_host(host) do
    host
    |> String.trim()
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> String.downcase()
  end
end
