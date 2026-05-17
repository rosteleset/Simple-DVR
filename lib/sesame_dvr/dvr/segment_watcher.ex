defmodule SesameDvr.DVR.SegmentWatcher do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.ArchiveStorage

  @ready_check_ms 1_000
  @retry_initial_ms 1_000
  @retry_max_ms 60_000
  @segment_ready_retry_ms 250
  @segment_ready_retries 8
  @segment_write_events [:moved_to, :closed]
  @hour_dir_events [:created, :moved_to]
  @event_sep <<1>>
  @inotify_events ["close_write", "moved_to", "create"]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def stats do
    try do
      GenServer.call(__MODULE__, :stats, 250)
    catch
      :exit, _reason ->
        %{pendingSegments: 0, staleMessageDrops: 0, watcherReady: false}
    end
  end

  def enabled_for_config?(%Config{} = config), do: not catalog_storage_mode?(config)
  def enabled_for_config?(_config), do: true

  def ready? do
    try do
      GenServer.call(__MODULE__, :ready?, 250)
    catch
      :exit, _reason -> false
    end
  end

  def ready_for?(dvr_root) when is_binary(dvr_root) do
    try do
      GenServer.call(__MODULE__, {:ready_for?, Path.expand(dvr_root)}, 250)
    catch
      :exit, _reason -> false
    end
  end

  def ready_for?(_dvr_root), do: false

  def route_segment_event(dvr_root, path, events)
      when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    with true <- segment_event?(dvr_root, path, events),
         {:ok, camera_name} <- camera_name_from_path(dvr_root, path) do
      {:ok, camera_name, Path.expand(path)}
    else
      _other -> :ignore
    end
  end

  def route_segment_event(_dvr_root, _path, _events), do: :ignore

  def route_file_event(dvr_root, path, events)
      when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    case route_segment_event(dvr_root, path, events) do
      {:ok, camera_name, segment_path} ->
        {:segment, camera_name, segment_path}

      :ignore ->
        route_hour_dir_event(dvr_root, path, events)
    end
  end

  def route_file_event(_dvr_root, _path, _events), do: :ignore

  @impl true
  def init(_state) do
    Process.flag(:trap_exit, true)

    config = Store.get()
    dvr_root = Path.expand(ArchiveStorage.segments_root(config))
    enabled? = enabled_for_config?(config)

    state = %{
      dvr_root: dvr_root,
      watcher_port: nil,
      watcher_ready?: false,
      disabled?: not enabled?,
      retry_ms: @retry_initial_ms,
      camera_names: Store.camera_names_set(),
      pending_segments: %{},
      stale_message_drops: 0
    }

    if enabled? do
      send(self(), :start_watcher)
      {:ok, state}
    else
      Logger.info("Root segment watcher disabled for catalog storage mode: #{dvr_root}")
      {:ok, state, :hibernate}
    end
  end

  @impl true
  def handle_info(:start_watcher, %{disabled?: true} = state) do
    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_info(:start_watcher, state) do
    case start_inotify(state.dvr_root) do
      {:ok, watcher_port} ->
        Process.send_after(self(), {:confirm_watcher, watcher_port}, @ready_check_ms)
        {:noreply, %{state | watcher_port: watcher_port, watcher_ready?: false}}

      {:error, reason} ->
        {:noreply, mark_unavailable_and_retry(state, reason)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, watcher_port}, %{watcher_port: watcher_port} = state) do
    if File.dir?(state.dvr_root) and watcher_alive?(watcher_port) do
      mark_all_indexes_available()
      Logger.info("Root segment watcher started for #{state.dvr_root}")

      EventLogStore.append(:info, "Root segment watcher started: #{state.dvr_root}", %{
        source: "segment_watcher",
        event: "segment_watcher_started",
        path: state.dvr_root
      })

      {:noreply,
       %{state | watcher_ready?: true, retry_ms: @retry_initial_ms}
       |> refresh_camera_names()}
    else
      {:noreply, mark_unavailable_and_retry(state, :watcher_backend_not_ready)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, _watcher_port}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({watcher_port, {:data, {:eol, line}}}, %{watcher_port: watcher_port} = state) do
    if state.watcher_ready? do
      case parse_inotify_line(line) do
        {:ok, path, events} -> handle_watcher_event(path, events, state)
        :ignore -> {:noreply, state}
      end
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info({watcher_port, {:data, {:noeol, _line}}}, %{watcher_port: watcher_port} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({watcher_port, {:exit_status, status}}, %{watcher_port: watcher_port} = state) do
    {:noreply, mark_unavailable_and_retry(state, {:inotify_exit_status, status})}
  end

  @impl true
  def handle_info({:EXIT, watcher_port, reason}, %{watcher_port: watcher_port} = state) do
    {:noreply, mark_unavailable_and_retry(state, {:watcher_exit, reason})}
  end

  @impl true
  def handle_info({:EXIT, _pid, _reason}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:segment_ready, camera_name, path, retries_left, token}, state) do
    key = {camera_name, path}

    case Map.get(state.pending_segments, key) do
      {_, ^token} ->
        {known_camera?, state} = ensure_camera_known(state, camera_name)

        cond do
          not known_camera? ->
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}

          File.regular?(path) ->
            index_ready_segment(camera_name, path)
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}

          retries_left > 0 ->
            timer_ref =
              Process.send_after(
                self(),
                {:segment_ready, camera_name, path, retries_left - 1, token},
                @segment_ready_retry_ms
              )

            {:noreply,
             %{state | pending_segments: Map.put(state.pending_segments, key, {timer_ref, token})}}

          true ->
            Logger.debug("Root segment watcher ignored missing segment #{path}")
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}
        end

      _ ->
        {:noreply, %{state | stale_message_drops: state.stale_message_drops + 1}}
    end
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       pendingSegments: map_size(state.pending_segments),
       staleMessageDrops: state.stale_message_drops,
       disabled: Map.get(state, :disabled?, false),
       watcherReady: state.watcher_ready?
     }, state}
  end

  def handle_call(:ready?, _from, state) do
    {:reply, state.watcher_ready?, state}
  end

  def handle_call({:ready_for?, dvr_root}, _from, state) do
    {:reply, state.watcher_ready? and state.dvr_root == dvr_root, state}
  end

  def handle_call(_message, _from, state) do
    {:reply, :ok, state}
  end

  defp handle_watcher_event(path, events, state) do
    case route_file_event(state.dvr_root, path, events) do
      {:segment, camera_name, segment_path} ->
        case ensure_camera_known(state, camera_name) do
          {true, state} -> {:noreply, schedule_segment(camera_name, segment_path, state)}
          {false, state} -> {:noreply, state}
        end

      {:hour_dir, camera_name, hour_key} ->
        case ensure_camera_known(state, camera_name) do
          {true, state} ->
            notify_hour_dir(camera_name, hour_key)
            {:noreply, state}

          {false, state} ->
            {:noreply, state}
        end

      :ignore ->
        {:noreply, state}
    end
  end

  defp mark_unavailable_and_retry(state, reason) do
    stop_watcher(state.watcher_port)
    mark_all_indexes_unavailable(reason)
    Logger.warning("Root segment watcher unavailable for #{state.dvr_root}: #{inspect(reason)}")

    EventLogStore.append(
      :warning,
      "Root segment watcher unavailable for #{state.dvr_root}: #{inspect(reason)}",
      %{
        source: "segment_watcher",
        event: "segment_watcher_unavailable",
        path: state.dvr_root,
        reason: inspect(reason),
        retryMs: state.retry_ms
      }
    )

    Process.send_after(self(), :start_watcher, state.retry_ms)

    %{
      state
      | watcher_port: nil,
        watcher_ready?: false,
        retry_ms: min(state.retry_ms * 2, @retry_max_ms),
        pending_segments: clear_pending_segments(state.pending_segments)
    }
    |> refresh_camera_names()
  end

  defp start_inotify(dvr_root) do
    with :ok <- File.mkdir_p(dvr_root),
         true <- File.dir?(dvr_root),
         {:ok, executable} <- inotifywait_executable(),
         watcher_port <- open_inotify_port(executable, dvr_root) do
      {:ok, watcher_port}
    else
      false ->
        {:error, :dvr_root_missing}

      {:error, reason} ->
        {:error, reason}

      unexpected ->
        {:error, unexpected}
    end
  end

  defp inotifywait_executable do
    case System.find_executable("inotifywait") do
      nil -> {:error, :inotifywait_not_found}
      executable -> {:ok, executable}
    end
  end

  defp open_inotify_port(executable, dvr_root) do
    format = Enum.join(["%w", "%e", "%f"], @event_sep)

    event_args =
      @inotify_events
      |> Enum.flat_map(&["-e", &1])

    inotify_args =
      event_args ++
        [
          "--format",
          format,
          "--quiet",
          "-m",
          "-r",
          Path.absname(dvr_root)
        ]

    Port.open(
      {:spawn_executable, ~c"/bin/sh"},
      [
        :binary,
        :stream,
        :exit_status,
        {:line, 16_384},
        {:args,
         [
           "-c",
           "#{executable} \"$0\" \"$@\" & PID=$!; read _; kill -KILL $PID 2>/dev/null"
           | inotify_args
         ]}
      ]
    )
  end

  defp watcher_alive?(watcher_port) when is_port(watcher_port) do
    Port.info(watcher_port) != nil
  end

  defp stop_watcher(nil), do: :ok

  defp stop_watcher(watcher_port) when is_port(watcher_port) do
    Port.close(watcher_port)
  catch
    :exit, _reason -> :ok
    :error, :badarg -> :ok
    :error, %ArgumentError{} -> :ok
  end

  defp segment_event?(dvr_root, path, events)
       when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    StorageLayout.segment_file?(path) and
      not self_indexed_archive_segment?(dvr_root, path) and
      Enum.any?(events, &segment_write_event?/1)
  end

  defp segment_event?(_dvr_root, _path, _events), do: false

  defp catalog_storage_mode?(%Config{storage: %Config.Storage{}}), do: true
  defp catalog_storage_mode?(_config), do: false

  defp self_indexed_archive_segment?(dvr_root, path) do
    with true <- String.ends_with?(String.downcase(Path.basename(path)), ".fmp4"),
         expanded_root = Path.expand(dvr_root),
         expanded_path = Path.expand(path),
         true <- inside_root?(expanded_path, expanded_root),
         relative = Path.relative_to(expanded_path, expanded_root),
         {:ok, %{layout: :archive_fmp4}} <- archive_fmp4_suffix_entry(relative) do
      true
    else
      _other -> false
    end
  end

  defp archive_fmp4_suffix_entry(relative) do
    relative
    |> Path.split()
    |> Enum.take(-5)
    |> case do
      [year, month, day, hour, filename] ->
        StorageLayout.segment_entry_from_relative(Path.join([year, month, day, hour, filename]))

      _other ->
        :ignore
    end
  end

  defp segment_write_event?(event), do: event in @segment_write_events

  defp parse_inotify_line(line) when is_binary(line) do
    case String.split(line, @event_sep, trim: true) do
      [dir, flags, file] -> {:ok, Path.join(dir, file), parse_inotify_flags(flags)}
      [path, flags] -> {:ok, path, parse_inotify_flags(flags)}
      _other -> :ignore
    end
  end

  defp parse_inotify_flags(flags) do
    flags
    |> String.split(",", trim: true)
    |> Enum.map(&inotify_flag/1)
  end

  defp inotify_flag("CREATE"), do: :created
  defp inotify_flag("MOVED_TO"), do: :moved_to
  defp inotify_flag("ISDIR"), do: :isdir
  defp inotify_flag("CLOSE_WRITE"), do: :closed
  defp inotify_flag("CLOSE"), do: :closed
  defp inotify_flag(_flag), do: :undefined

  defp route_hour_dir_event(dvr_root, path, events) do
    with true <- hour_dir_event?(path, events),
         {:ok, camera_name, hour_key} <- camera_hour_from_path(dvr_root, path) do
      {:hour_dir, camera_name, hour_key}
    else
      _other -> :ignore
    end
  end

  defp hour_dir_event?(path, events) when is_binary(path) and is_list(events) do
    Enum.member?(events, :isdir) and Enum.any?(events, &hour_dir_write_event?/1)
  end

  defp hour_dir_event?(_path, _events), do: false

  defp hour_dir_write_event?(event), do: event in @hour_dir_events

  defp camera_name_from_path(dvr_root, full_path) do
    expanded_root = Path.expand(dvr_root)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_root),
         relative = Path.relative_to(expanded_full_path, expanded_root),
         {:ok, camera_name, segment_parts} <- camera_segment_parts(Path.split(relative)),
         true <- segment_path_shape?(segment_parts) do
      {:ok, camera_name}
    else
      _other -> :error
    end
  end

  defp camera_segment_parts([camera_name | segment_parts]),
    do: {:ok, camera_name, segment_parts}

  defp camera_segment_parts(_parts), do: :error

  defp segment_path_shape?([day_name, hour_name, filename]) do
    StorageLayout.valid_hour_key?(Path.join([day_name, hour_name])) and
      StorageLayout.segment_file?(filename)
  end

  defp segment_path_shape?([year, month, day, hour_name, filename]) do
    StorageLayout.valid_hour_key?(Path.join([year, month, day, hour_name])) and
      StorageLayout.segment_file?(filename)
  end

  defp segment_path_shape?(_parts), do: false

  defp camera_hour_from_path(dvr_root, full_path) do
    expanded_root = Path.expand(dvr_root)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_root),
         relative = Path.relative_to(expanded_full_path, expanded_root),
         {:ok, camera_name, hour_parts} <- camera_segment_parts(Path.split(relative)),
         true <- hour_parts != [],
         hour_key = Path.join(hour_parts),
         true <- StorageLayout.valid_hour_key?(hour_key) do
      {:ok, camera_name, hour_key}
    else
      _other -> :error
    end
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end

  defp schedule_segment(camera_name, path, state) do
    key = {camera_name, path}
    timer_id = :erlang.unique_integer([:positive, :monotonic])

    if Map.has_key?(state.pending_segments, key) do
      {timer_ref, _token} = Map.get(state.pending_segments, key)
      Process.cancel_timer(timer_ref)
    end

    timer_ref =
      Process.send_after(
        self(),
        {:segment_ready, camera_name, path, @segment_ready_retries, timer_id},
        SesameDvr.segment_watcher_debounce_ms()
      )

    %{state | pending_segments: Map.put(state.pending_segments, key, {timer_ref, timer_id})}
  end

  defp clear_pending_segments(pending_segments) do
    pending_segments
    |> Enum.each(fn {_key, {timer_ref, _token}} -> Process.cancel_timer(timer_ref) end)

    %{}
  end

  defp mark_all_indexes_available do
    Store.cameras()
    |> Enum.each(fn camera ->
      SegmentIndex.watcher_available(camera.name)
      SegmentIndex.archive_changed(camera.name, :watcher_started)
    end)
  end

  defp mark_all_indexes_unavailable(reason) do
    Store.cameras()
    |> Enum.each(fn camera -> SegmentIndex.watcher_unavailable(camera.name, reason) end)
  end

  defp notify_hour_dir(camera_name, hour_key) do
    SegmentIndex.archive_changed(camera_name, "hour directory appeared: #{hour_key}")
  end

  defp index_ready_segment(camera_name, path) do
    SegmentIndex.segment_created(camera_name, path)
  end

  defp ensure_camera_known(state, camera_name) do
    if MapSet.member?(state.camera_names, camera_name) do
      {true, state}
    else
      refreshed_state = refresh_camera_names(state)
      {MapSet.member?(refreshed_state.camera_names, camera_name), refreshed_state}
    end
  end

  defp refresh_camera_names(state) do
    %{state | camera_names: Store.camera_names_set()}
  end
end
