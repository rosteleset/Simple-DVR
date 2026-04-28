defmodule SimpleMediaServer.DVR.SegmentWatcher do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore

  @day_dir_regex ~r/^\d{4}-\d{2}-\d{2}$/
  @hour_dir_regex ~r/^\d{2}$/
  @ready_check_ms 1_000
  @retry_initial_ms 1_000
  @retry_max_ms 60_000
  @segment_ready_retry_ms 250
  @segment_ready_retries 8
  @segment_write_events [:moved_to, :closed]
  @hour_dir_events [:created, :moved_to]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def route_segment_event(dvr_root, path, events)
      when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    with true <- segment_event?(path, events),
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
    dvr_root = Path.expand(Config.segments_root(config))

    state = %{
      dvr_root: dvr_root,
      watcher_pid: nil,
      watcher_ready?: false,
      retry_ms: @retry_initial_ms,
      pending_paths: MapSet.new()
    }

    send(self(), :start_watcher)
    {:ok, state}
  end

  @impl true
  def handle_info(:start_watcher, state) do
    case start_file_system(state.dvr_root) do
      {:ok, watcher_pid} ->
        Process.send_after(self(), {:confirm_watcher, watcher_pid}, @ready_check_ms)
        {:noreply, %{state | watcher_pid: watcher_pid, watcher_ready?: false}}

      {:error, reason} ->
        {:noreply, mark_unavailable_and_retry(state, reason)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, watcher_pid}, %{watcher_pid: watcher_pid} = state) do
    if File.dir?(state.dvr_root) and watcher_backend_alive?(watcher_pid) do
      mark_all_indexes_available()
      Logger.info("Root segment watcher started for #{state.dvr_root}")

      EventLogStore.append(:info, "Root segment watcher started: #{state.dvr_root}", %{
        source: "segment_watcher",
        event: "segment_watcher_started",
        path: state.dvr_root
      })

      {:noreply, %{state | watcher_ready?: true, retry_ms: @retry_initial_ms}}
    else
      {:noreply, mark_unavailable_and_retry(state, :watcher_backend_not_ready)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, _watcher_pid}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:EXIT, watcher_pid, reason}, %{watcher_pid: watcher_pid} = state) do
    {:noreply, mark_unavailable_and_retry(state, {:watcher_exit, reason})}
  end

  @impl true
  def handle_info({:EXIT, _pid, _reason}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(
        {:file_event, watcher_pid, _event},
        %{watcher_pid: watcher_pid, watcher_ready?: false} = state
      ) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:file_event, watcher_pid, :stop}, %{watcher_pid: watcher_pid} = state) do
    {:noreply, mark_unavailable_and_retry(state, :file_system_stopped)}
  end

  @impl true
  def handle_info({:file_event, watcher_pid, {path, events}}, %{watcher_pid: watcher_pid} = state) do
    case route_file_event(state.dvr_root, path, events) do
      {:segment, camera_name, segment_path} ->
        {:noreply, schedule_segment(camera_name, segment_path, state)}

      {:hour_dir, camera_name, hour_key} ->
        notify_hour_dir(camera_name, hour_key)
        {:noreply, state}

      :ignore ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_info({:file_event, _watcher_pid, _event}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:segment_ready, camera_name, path, retries_left}, state) do
    key = {camera_name, path}

    cond do
      not camera_known?(camera_name) ->
        {:noreply, %{state | pending_paths: MapSet.delete(state.pending_paths, key)}}

      File.regular?(path) ->
        SegmentIndex.segment_created(camera_name, path)
        {:noreply, %{state | pending_paths: MapSet.delete(state.pending_paths, key)}}

      retries_left > 0 ->
        Process.send_after(
          self(),
          {:segment_ready, camera_name, path, retries_left - 1},
          @segment_ready_retry_ms
        )

        {:noreply, state}

      true ->
        Logger.debug("Root segment watcher ignored missing segment #{path}")
        {:noreply, %{state | pending_paths: MapSet.delete(state.pending_paths, key)}}
    end
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  defp mark_unavailable_and_retry(state, reason) do
    stop_watcher(state.watcher_pid)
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
      | watcher_pid: nil,
        watcher_ready?: false,
        retry_ms: min(state.retry_ms * 2, @retry_max_ms)
    }
  end

  defp start_file_system(dvr_root) do
    with :ok <- File.mkdir_p(dvr_root),
         true <- File.dir?(dvr_root),
         {:ok, watcher_pid} <- do_start_file_system(dvr_root),
         :ok <- subscribe(watcher_pid) do
      {:ok, watcher_pid}
    else
      false ->
        {:error, :dvr_root_missing}

      {:error, reason} ->
        {:error, reason}

      unexpected ->
        {:error, unexpected}
    end
  end

  defp do_start_file_system(dvr_root) do
    case FileSystem.start_link(dirs: [dvr_root]) do
      {:ok, watcher_pid} -> {:ok, watcher_pid}
      :ignore -> {:error, :file_system_ignored}
      {:error, reason} -> {:error, reason}
    end
  end

  defp subscribe(watcher_pid) do
    FileSystem.subscribe(watcher_pid)
  catch
    :exit, reason -> {:error, {:subscribe_failed, reason}}
  end

  defp watcher_backend_alive?(watcher_pid) when is_pid(watcher_pid) do
    case :sys.get_state(watcher_pid, 1_000) do
      %{backend_pid: backend_pid} when is_pid(backend_pid) -> Process.alive?(backend_pid)
      _other -> false
    end
  catch
    :exit, _reason -> false
  end

  defp stop_watcher(nil), do: :ok

  defp stop_watcher(watcher_pid) when is_pid(watcher_pid) do
    backend_pid = watcher_backend_pid(watcher_pid)
    Process.unlink(watcher_pid)
    stop_process(backend_pid)
    stop_process(watcher_pid)
  end

  defp watcher_backend_pid(watcher_pid) do
    case :sys.get_state(watcher_pid, 1_000) do
      %{backend_pid: backend_pid} when is_pid(backend_pid) -> backend_pid
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp stop_process(nil), do: :ok

  defp stop_process(pid) when is_pid(pid) do
    if Process.alive?(pid), do: GenServer.stop(pid, :normal, 1_000)
  catch
    :exit, _reason -> :ok
  end

  defp segment_event?(path, events) when is_binary(path) and is_list(events) do
    String.ends_with?(path, ".m4s") and Enum.any?(events, &segment_write_event?/1)
  end

  defp segment_event?(_path, _events), do: false

  defp segment_write_event?(event), do: event in @segment_write_events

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
         [camera_name, day_name, hour_name, _filename] <- Path.split(relative),
         true <- String.match?(day_name, @day_dir_regex),
         true <- String.match?(hour_name, @hour_dir_regex) do
      {:ok, camera_name}
    else
      _other -> :error
    end
  end

  defp camera_hour_from_path(dvr_root, full_path) do
    expanded_root = Path.expand(dvr_root)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_root),
         relative = Path.relative_to(expanded_full_path, expanded_root),
         [camera_name, day_name, hour_name] <- Path.split(relative),
         true <- String.match?(day_name, @day_dir_regex),
         true <- String.match?(hour_name, @hour_dir_regex) do
      {:ok, camera_name, "#{day_name}/#{hour_name}"}
    else
      _other -> :error
    end
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end

  defp schedule_segment(camera_name, path, state) do
    key = {camera_name, path}

    if MapSet.member?(state.pending_paths, key) do
      state
    else
      Process.send_after(
        self(),
        {:segment_ready, camera_name, path, @segment_ready_retries},
        SimpleMediaServer.segment_watcher_debounce_ms()
      )

      %{state | pending_paths: MapSet.put(state.pending_paths, key)}
    end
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
    if camera_known?(camera_name) do
      SegmentIndex.archive_changed(camera_name, "hour directory appeared: #{hour_key}")
    end
  end

  defp camera_known?(camera_name) do
    match?({:ok, _camera}, Store.fetch_camera(camera_name))
  end
end
