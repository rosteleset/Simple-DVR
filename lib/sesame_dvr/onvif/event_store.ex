defmodule SesameDvr.Onvif.EventStore do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.EdgeAgents
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.RawFileIO

  @default_limit 200
  @max_limit 2_000
  @max_timeline_events 10_000
  @default_timeline_window_ms 6 * 60 * 60 * 1_000
  @event_time_skew_ms 120_000
  @trim_interval_ms 60 * 60_000
  @recent_id_limit 5_000
  @motion_rebuild_batch_lines 5_000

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

  defp event_motion_dir do
    {:ok, GenServer.call(__MODULE__, :motion_dir, 5_000)}
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def clear(device_id) when is_binary(device_id) do
    GenServer.call(__MODULE__, {:clear, device_id}, 10_000)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def rebuild_motion_ranges(opts \\ []) when is_list(opts) do
    with {:ok, dir} <- event_dir(),
         {:ok, motion_dir} <- event_motion_dir() do
      config = Keyword.get_lazy(opts, :config, &Store.get/0)
      {:ok, rebuild_motion_ranges(config, dir, motion_dir, opts)}
    end
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def start_motion_ranges_rebuild(opts \\ []) when is_list(opts) do
    GenServer.call(__MODULE__, {:start_motion_ranges_rebuild, opts}, 10_000)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def motion_ranges_rebuild_status do
    GenServer.call(__MODULE__, :motion_ranges_rebuild_status, 5_000)
  catch
    :exit, _reason -> %{status: "unavailable", running: false}
  end

  def cancel_motion_ranges_rebuild do
    GenServer.call(__MODULE__, :cancel_motion_ranges_rebuild, 5_000)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 10)

    {:ok,
     %{
       dir: Keyword.get(opts, :dir, SesameDvr.onvif_events_dir()),
       motion_dir:
         Keyword.get(
           opts,
           :motion_dir,
           Path.join(Path.dirname(SesameDvr.onvif_events_dir()), "motion-event-ranges")
         ),
       event_dirs_ready: MapSet.new(),
       trim_next_at: %{},
       recent_ids: %{},
       motion_started_at: %{},
       motion_range_rebuild_job: nil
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
      persist_motion_event_range(state, device_id, event_range)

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
  def handle_call(:motion_dir, _from, state) do
    {:reply, motion_range_dir(state), state}
  end

  @impl true
  def handle_call({:start_motion_ranges_rebuild, opts}, _from, state) do
    case Map.get(state, :motion_range_rebuild_job) do
      %{status: "running"} = job ->
        {:reply, {:ok, public_motion_rebuild_job(job)}, state}

      _other ->
        {job, state} = new_motion_rebuild_job(state, opts)
        send(self(), {:motion_range_rebuild_slice, job.id})
        {:reply, {:ok, public_motion_rebuild_job(job)}, state}
    end
  end

  @impl true
  def handle_call(:motion_ranges_rebuild_status, _from, state) do
    {:reply, public_motion_rebuild_job(Map.get(state, :motion_range_rebuild_job)), state}
  end

  @impl true
  def handle_call(:cancel_motion_ranges_rebuild, _from, state) do
    case Map.get(state, :motion_range_rebuild_job) do
      %{status: "running"} = job ->
        job =
          job
          |> Map.put(:status, "cancelled")
          |> Map.put(:running, false)
          |> Map.put(:finishedAt, utc_iso_now())
          |> touch_motion_rebuild_job()

        state = Map.put(state, :motion_range_rebuild_job, job)
        {:reply, {:ok, public_motion_rebuild_job(job)}, state}

      job ->
        {:reply, {:ok, public_motion_rebuild_job(job)}, state}
    end
  end

  @impl true
  def handle_call({:clear, device_id}, _from, state) do
    path = event_path(state.dir, device_id)

    result =
      case RawFileIO.rm(path, event_io_opts(path)) do
        :ok ->
          refresh_motion_ranges_after_clear(state, device_id)
          {:ok, %{deviceId: device_id, deleted: true, total: 0, events: []}}

        {:error, :enoent} ->
          refresh_motion_ranges_after_clear(state, device_id)
          {:ok, %{deviceId: device_id, deleted: false, total: 0, events: []}}

        {:error, reason} ->
          {:error, reason}
      end

    state = update_trim_next_at(state, &Map.delete(&1, path))

    {:reply, result, state}
  end

  @impl true
  def handle_info({:motion_range_rebuild_slice, id}, state) do
    case Map.get(state, :motion_range_rebuild_job) do
      %{id: ^id, status: "running"} = job ->
        {job, continue?} = run_motion_rebuild_slice(job)
        state = Map.put(state, :motion_range_rebuild_job, job)

        if continue? do
          Process.send_after(self(), {:motion_range_rebuild_slice, id}, 0)
        end

        {:noreply, state}

      _other ->
        {:noreply, state}
    end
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
    opts = event_io_opts(path)

    case RawFileIO.append(path, line, opts) do
      :ok ->
        {:ok, remember_event_dir(state, dir)}

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(dir, opts),
             :ok <- RawFileIO.append(path, line, opts) do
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
      with :ok <- RawFileIO.mkdir_p(dir, event_io_opts(dir)) do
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

  defp persist_motion_event_range(_state, _device_id, nil), do: :ok

  defp persist_motion_event_range(state, device_id, %{from_unix_ms: from_ms, to_unix_ms: to_ms}) do
    motion_dir = motion_range_dir(state)

    device_id
    |> source_streams_for_device()
    |> Enum.each(fn camera_name ->
      MotionEventRangeStore.append(
        camera_name,
        %{from_unix_ms: from_ms, to_unix_ms: to_ms},
        dir: motion_dir
      )
    end)
  rescue
    error ->
      Logger.debug(
        "Failed to persist ONVIF motion event range for #{device_id}: #{inspect(error)}"
      )

      :ok
  catch
    :exit, _reason -> :ok
  end

  defp motion_range_dir(%{motion_dir: dir}) when is_binary(dir), do: dir

  defp motion_range_dir(%{dir: dir}) when is_binary(dir) do
    Path.join(Path.dirname(dir), "motion-event-ranges")
  end

  defp motion_range_dir(_state), do: MotionEventRangeStore.dir()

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

  defp new_motion_rebuild_job(state, opts) do
    config = Keyword.get_lazy(opts, :config, &Store.get/0)
    targets = event_source_streams_by_device(config, opts)
    target_cameras = targets |> Map.values() |> List.flatten() |> Enum.uniq()
    motion_dir = motion_range_dir(state)

    target_list =
      targets
      |> Enum.map(fn {device_id, cameras} ->
        %{
          deviceId: device_id,
          cameras: cameras,
          path: event_path(state.dir, device_id)
        }
      end)
      |> Enum.sort_by(& &1.deviceId)

    now = utc_iso_now()

    job = %{
      id: motion_rebuild_job_id(),
      status: "running",
      running: true,
      startedAt: now,
      updatedAt: now,
      finishedAt: nil,
      eventDir: state.dir,
      motionDir: motion_dir,
      batchEvents: positive_integer_opt(opts, :batch_events, @motion_rebuild_batch_lines),
      devicesTotal: length(target_list),
      devicesDone: 0,
      legacyFilesTotal: length(target_list),
      legacyFilesQueued: 0,
      legacyFilesRejected: 0,
      devices: 0,
      missingDevices: 0,
      cameras: length(target_cameras),
      events: 0,
      ranges: 0,
      errors: 0,
      truncated: false,
      currentDeviceId: nil,
      currentPath: nil,
      currentOffset: 0,
      currentStartedMs: nil,
      remainingTargets: target_list,
      current: nil
    }

    {job, Map.put(state, :motion_range_rebuild_job, job)}
  end

  defp run_motion_rebuild_slice(job) do
    job
    |> do_run_motion_rebuild_slice(
      positive_integer_opt(
        [batch_events: job.batchEvents],
        :batch_events,
        @motion_rebuild_batch_lines
      )
    )
    |> case do
      {%{status: "running"} = job, _remaining_lines} -> {touch_motion_rebuild_job(job), true}
      {job, _remaining_lines} -> {touch_motion_rebuild_job(job), false}
    end
  rescue
    error ->
      {fail_motion_rebuild_job(job, error), false}
  catch
    kind, reason ->
      {fail_motion_rebuild_job(job, {kind, reason}), false}
  end

  defp do_run_motion_rebuild_slice(%{status: status} = job, remaining_lines)
       when status != "running" do
    {job, remaining_lines}
  end

  defp do_run_motion_rebuild_slice(job, remaining_lines) when remaining_lines <= 0 do
    {job, remaining_lines}
  end

  defp do_run_motion_rebuild_slice(job, remaining_lines) do
    job = ensure_motion_rebuild_current(job)

    if is_nil(job.current) do
      {complete_motion_rebuild_job(job), remaining_lines}
    else
      case read_motion_rebuild_current(job, remaining_lines) do
        {:more, job, remaining_lines} ->
          {job, remaining_lines}

        {:eof, job, remaining_lines} ->
          job
          |> finish_motion_rebuild_current(:queue_legacy_delete)
          |> do_run_motion_rebuild_slice(remaining_lines)

        {:error, job, remaining_lines} ->
          job
          |> increment_summary(:errors)
          |> finish_motion_rebuild_current(:keep_legacy)
          |> do_run_motion_rebuild_slice(remaining_lines)
      end
    end
  end

  defp ensure_motion_rebuild_current(%{current: current} = job) when is_map(current), do: job

  defp ensure_motion_rebuild_current(%{remainingTargets: []} = job), do: job

  defp ensure_motion_rebuild_current(%{remainingTargets: [target | rest]} = job) do
    if RawFileIO.regular?(target.path) do
      current = Map.merge(target, %{offset: 0, startedMs: nil})

      job
      |> Map.put(:remainingTargets, rest)
      |> increment_summary(:devices)
      |> put_motion_rebuild_current(current)
    else
      job
      |> Map.put(:remainingTargets, rest)
      |> increment_summary(:missingDevices)
      |> increment_summary(:devicesDone)
      |> ensure_motion_rebuild_current()
    end
  end

  defp read_motion_rebuild_current(%{current: %{path: path, offset: offset}} = job, line_budget)
       when is_binary(path) do
    case :file.open(String.to_charlist(path), [:read, :raw, :binary]) do
      {:ok, file} ->
        try do
          case :file.position(file, offset || 0) do
            {:ok, _position} -> read_motion_rebuild_lines(file, job, line_budget)
            {:error, _reason} -> {:error, job, line_budget}
          end
        after
          :file.close(file)
        end

      {:error, _reason} ->
        {:error, job, line_budget}
    end
  end

  defp read_motion_rebuild_current(job, line_budget), do: {:error, job, line_budget}

  defp read_motion_rebuild_lines(_file, job, 0), do: {:more, job, 0}

  defp read_motion_rebuild_lines(file, job, line_budget) do
    case :file.read_line(file) do
      {:ok, line} ->
        current = job.current
        {:ok, offset} = :file.position(file, :cur)

        {job, started_ms} =
          case decode_line(line) do
            [event] ->
              rebuild_motion_range_event(
                event,
                current.cameras,
                job.motionDir,
                current.startedMs,
                job
              )

            [] ->
              {job, current.startedMs}
          end

        current = %{current | offset: offset, startedMs: started_ms}

        file
        |> read_motion_rebuild_lines(put_motion_rebuild_current(job, current), line_budget - 1)

      :eof ->
        {:eof, job, line_budget}

      {:error, _reason} ->
        {:error, job, line_budget}
    end
  end

  defp finish_motion_rebuild_current(job, legacy_delete_mode) do
    job =
      case legacy_delete_mode do
        :queue_legacy_delete -> queue_legacy_event_file_delete(job, job.current.path)
        :keep_legacy -> job
      end

    job
    |> increment_summary(:devicesDone)
    |> Map.put(:current, nil)
    |> Map.put(:currentDeviceId, nil)
    |> Map.put(:currentPath, nil)
    |> Map.put(:currentOffset, 0)
    |> Map.put(:currentStartedMs, nil)
  end

  defp queue_legacy_event_file_delete(job, path) when is_binary(path) do
    task = %{
      type: :file,
      path: path,
      bytes: :unknown,
      source: :onvif_motion_range_rebuild_legacy_jsonl
    }

    case DeleteQueue.enqueue_many([task]) do
      :ok ->
        increment_summary(job, :legacyFilesQueued)

      {:limited, _report} ->
        job
        |> increment_summary(:legacyFilesRejected)
        |> increment_summary(:errors)

      {:error, _reason} ->
        job
        |> increment_summary(:legacyFilesRejected)
        |> increment_summary(:errors)
    end
  catch
    :exit, _reason ->
      job
      |> increment_summary(:legacyFilesRejected)
      |> increment_summary(:errors)
  end

  defp queue_legacy_event_file_delete(job, _path), do: job

  defp put_motion_rebuild_current(job, current) do
    job
    |> Map.put(:current, current)
    |> Map.put(:currentDeviceId, current.deviceId)
    |> Map.put(:currentPath, current.path)
    |> Map.put(:currentOffset, current.offset || 0)
    |> Map.put(:currentStartedMs, current.startedMs)
  end

  defp complete_motion_rebuild_job(job) do
    job
    |> Map.put(:status, "completed")
    |> Map.put(:running, false)
    |> Map.put(:finishedAt, utc_iso_now())
  end

  defp fail_motion_rebuild_job(job, reason) do
    job
    |> Map.put(:status, "failed")
    |> Map.put(:running, false)
    |> Map.put(:finishedAt, utc_iso_now())
    |> Map.put(:error, inspect(reason))
    |> touch_motion_rebuild_job()
  end

  defp touch_motion_rebuild_job(job), do: Map.put(job, :updatedAt, utc_iso_now())

  defp public_motion_rebuild_job(nil), do: %{status: "idle", running: false}

  defp public_motion_rebuild_job(job) when is_map(job) do
    job
    |> Map.take([
      :id,
      :status,
      :running,
      :startedAt,
      :updatedAt,
      :finishedAt,
      :eventDir,
      :motionDir,
      :batchEvents,
      :devicesTotal,
      :devicesDone,
      :legacyFilesTotal,
      :legacyFilesQueued,
      :legacyFilesRejected,
      :devices,
      :missingDevices,
      :cameras,
      :events,
      :ranges,
      :errors,
      :truncated,
      :currentDeviceId,
      :currentPath,
      :currentOffset,
      :currentStartedMs,
      :error
    ])
    |> Map.put(:percent, motion_rebuild_percent(job))
  end

  defp motion_rebuild_percent(%{devicesTotal: total, devicesDone: done})
       when is_integer(total) and total > 0 do
    Float.round(done * 100 / total, 1)
  end

  defp motion_rebuild_percent(%{status: "completed"}), do: 100.0
  defp motion_rebuild_percent(_job), do: 0.0

  defp motion_rebuild_job_id do
    "mev-" <> (:crypto.strong_rand_bytes(8) |> Base.url_encode64(padding: false))
  end

  defp utc_iso_now, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp rebuild_motion_ranges(config, event_dir, motion_dir, opts) do
    targets = event_source_streams_by_device(config, opts)
    target_cameras = targets |> Map.values() |> List.flatten() |> Enum.uniq()

    summary = %{
      status: "ok",
      eventDir: event_dir,
      motionDir: motion_dir,
      legacyFilesTotal: map_size(targets),
      legacyFilesQueued: 0,
      legacyFilesRejected: 0,
      devices: 0,
      missingDevices: 0,
      cameras: length(target_cameras),
      events: 0,
      ranges: 0,
      errors: 0,
      truncated: false
    }

    max_devices = positive_integer_opt(opts, :max_devices, map_size(targets))

    result =
      targets
      |> Enum.take(max_devices)
      |> Enum.reduce_while(summary, fn {device_id, cameras}, summary ->
        if rebuild_limit_reached?(summary, opts) do
          {:halt, %{summary | truncated: true}}
        else
          summary =
            event_dir
            |> event_path(device_id)
            |> rebuild_motion_ranges_for_device(device_id, cameras, motion_dir, summary, opts)

          {:cont, summary}
        end
      end)

    if max_devices < map_size(targets) do
      %{result | truncated: true}
    else
      result
    end
  end

  defp rebuild_motion_ranges_for_device(path, _device_id, _cameras, _motion_dir, summary, _opts)
       when not is_binary(path),
       do: summary

  defp rebuild_motion_ranges_for_device(path, _device_id, cameras, motion_dir, summary, opts) do
    if RawFileIO.regular?(path) do
      try do
        {summary, _started_ms} =
          path
          |> File.stream!([], :line)
          |> Enum.reduce_while({increment_summary(summary, :devices), nil}, fn line,
                                                                               {summary,
                                                                                started_ms} ->
            if rebuild_limit_reached?(summary, opts) do
              {:halt, {%{summary | truncated: true}, started_ms}}
            else
              case decode_line(line) do
                [event] ->
                  {:cont,
                   rebuild_motion_range_event(event, cameras, motion_dir, started_ms, summary)}

                [] ->
                  {:cont, {summary, started_ms}}
              end
            end
          end)

        if summary.truncated do
          summary
        else
          queue_legacy_event_file_delete(summary, path)
        end
      rescue
        _error -> increment_summary(summary, :errors)
      end
    else
      increment_summary(summary, :missingDevices)
    end
  end

  defp rebuild_motion_range_event(event, cameras, motion_dir, started_ms, summary) do
    unix_ms = event_unix_ms(event)
    summary = increment_summary(summary, :events)

    case motion_event_state(event) do
      true ->
        {summary, started_ms || unix_ms}

      false when is_integer(started_ms) and is_integer(unix_ms) and unix_ms > started_ms ->
        range = %{from_unix_ms: started_ms, to_unix_ms: unix_ms}
        summary = append_rebuild_motion_range(cameras, range, motion_dir, summary)
        {summary, nil}

      false ->
        {summary, nil}

      nil ->
        {summary, started_ms}
    end
  end

  defp append_rebuild_motion_range(cameras, range, motion_dir, summary) do
    Enum.reduce(cameras, summary, fn camera_name, summary ->
      try do
        case MotionEventRangeStore.append(camera_name, range, dir: motion_dir) do
          :ok -> increment_summary(summary, :ranges)
          _other -> increment_summary(summary, :errors)
        end
      rescue
        _error -> increment_summary(summary, :errors)
      catch
        :exit, _reason -> increment_summary(summary, :errors)
      end
    end)
  end

  defp refresh_motion_ranges_after_clear(state, device_id) do
    cameras = source_streams_for_device(device_id)

    if cameras != [] do
      _ = clear_motion_range_cameras(cameras, motion_range_dir(state), motion_rebuild_job_id())
    end

    :ok
  rescue
    error ->
      Logger.debug(
        "Failed to refresh ONVIF motion ranges after clearing #{device_id}: #{inspect(error)}"
      )

      :ok
  catch
    :exit, _reason -> :ok
  end

  defp event_source_streams_by_device(config, opts) do
    camera_filter = camera_filter(opts)

    config
    |> configured_event_source_streams()
    |> Enum.reduce(%{}, fn {device_id, cameras}, acc ->
      cameras =
        cameras
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))
        |> filter_rebuild_cameras(camera_filter)

      if device_id == "" or cameras == [] do
        acc
      else
        Map.update(acc, device_id, Enum.uniq(cameras), &Enum.uniq(&1 ++ cameras))
      end
    end)
  end

  defp configured_event_source_streams(%{onvif_devices: devices, cameras: cameras}) do
    onvif_streams =
      Enum.map(devices || [], fn device ->
        {Map.get(device, :id) || Map.get(device, "id"),
         Map.get(device, :source_streams) || Map.get(device, "sourceStreams") || []}
      end)

    agent_streams =
      cameras
      |> Enum.map(&agent_event_source_stream/1)
      |> Enum.reject(&is_nil/1)

    onvif_streams ++ agent_streams
  end

  defp configured_event_source_streams(_config), do: []

  defp agent_event_source_stream(%Camera{
         name: camera_name,
         source_type: "push",
         push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id}
       })
       when is_binary(camera_name) and is_binary(agent_id) and is_binary(agent_camera_id) do
    {EdgeAgents.onvif_device_id(agent_id, agent_camera_id), [camera_name]}
  end

  defp agent_event_source_stream(_camera), do: nil

  defp filter_rebuild_cameras(cameras, nil), do: cameras

  defp filter_rebuild_cameras(cameras, camera_filter) do
    Enum.filter(cameras, &MapSet.member?(camera_filter, &1))
  end

  defp camera_filter(opts) do
    case Keyword.get(opts, :camera) || Keyword.get(opts, :cameras) do
      value when is_binary(value) ->
        MapSet.new([value])

      values when is_list(values) ->
        values
        |> Enum.filter(&is_binary/1)
        |> MapSet.new()

      _other ->
        nil
    end
  end

  defp clear_motion_range_cameras(camera_names, motion_dir, job_id) do
    {delete_tasks, staged, stage_errors} =
      stage_motion_range_camera_clears(camera_names, motion_dir, job_id)

    %{
      total: length(camera_names),
      staged: staged,
      errors: stage_errors + enqueue_motion_range_delete_tasks(delete_tasks)
    }
  end

  defp stage_motion_range_camera_clears(camera_names, motion_dir, job_id) do
    trash_dir = Path.join([motion_dir, ".delete-queue", job_id])

    Enum.reduce(camera_names, {[], 0, 0}, fn camera_name, {tasks, staged, errors} ->
      try do
        case MotionEventRangeStore.stage_camera_clear(camera_name,
               dir: motion_dir,
               trash_dir: trash_dir
             ) do
          {:ok, nil} ->
            {tasks, staged + 1, errors}

          {:ok, path} ->
            task = %{
              type: :dir,
              path: path,
              bytes: :unknown,
              source: :onvif_motion_range_clear
            }

            {[task | tasks], staged + 1, errors}

          {:error, _reason} ->
            {tasks, staged + 1, errors + 1}
        end
      rescue
        _error -> {tasks, staged + 1, errors + 1}
      catch
        :exit, _reason -> {tasks, staged + 1, errors + 1}
      end
    end)
  end

  defp enqueue_motion_range_delete_tasks([]), do: 0

  defp enqueue_motion_range_delete_tasks(tasks) do
    tasks = Enum.reverse(tasks)

    case DeleteQueue.enqueue_many(tasks) do
      :ok ->
        0

      {:limited, %{rejectedDirs: rejected_dirs}} when is_integer(rejected_dirs) ->
        rejected_dirs

      {:limited, %{rejected: rejected}} when is_list(rejected) ->
        length(rejected)

      {:error, _reason} ->
        length(tasks)
    end
  catch
    :exit, _reason -> length(tasks)
  end

  defp rebuild_limit_reached?(summary, opts) do
    summary.events >= positive_integer_opt(opts, :max_events, 100_000) or
      summary.ranges >= positive_integer_opt(opts, :max_ranges, 100_000)
  end

  defp positive_integer_opt(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value > 0 ->
        value

      value when is_binary(value) ->
        case Integer.parse(value) do
          {parsed, ""} when parsed > 0 -> parsed
          _other -> default
        end

      _other ->
        default
    end
  end

  defp increment_summary(summary, key, amount \\ 1) do
    Map.update(summary, key, amount, &(&1 + amount))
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
    DiskIoScheduler.run(
      :onvif_event_log,
      {:path, Path.expand(path)},
      fn -> do_trim_file(path, cutoff_ms) end,
      native_gateway: :raw,
      metrics: fn
        :ok -> %{files: 1, ops: 1}
        _result -> %{}
      end
    )
  rescue
    error ->
      Logger.warning("Failed to trim ONVIF events file #{path}: #{Exception.message(error)}")
      :ok
  end

  defp do_trim_file(path, cutoff_ms) do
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

  defp event_io_opts(path) do
    [io_lane: :onvif_event_log, io_volume: {:path, Path.expand(path)}]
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
