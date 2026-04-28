defmodule SimpleMediaServer.DVR.SegmentWatcher do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore

  @ready_check_ms 1_000
  @retry_initial_ms 1_000
  @retry_max_ms 60_000

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera)
  end

  @impl true
  def init(%Camera{} = camera) do
    Process.flag(:trap_exit, true)

    config = Store.get()
    camera_path = Path.join(config.dvr_root, camera.name)

    state = %{
      camera_name: camera.name,
      camera_path: camera_path,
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
    case start_file_system(state.camera_path) do
      {:ok, watcher_pid} ->
        Process.send_after(self(), {:confirm_watcher, watcher_pid}, @ready_check_ms)
        {:noreply, %{state | watcher_pid: watcher_pid, watcher_ready?: false}}

      {:error, reason} ->
        {:noreply, mark_unavailable_and_retry(state, reason)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, watcher_pid}, %{watcher_pid: watcher_pid} = state) do
    if File.dir?(state.camera_path) and watcher_backend_alive?(watcher_pid) do
      SegmentIndex.watcher_available(state.camera_name)
      SegmentIndex.archive_changed(state.camera_name, :watcher_started)
      Logger.info("Segment watcher started for #{state.camera_name}")

      EventLogStore.append(:info, "Segment watcher started: #{state.camera_name}", %{
        source: "segment_watcher",
        event: "segment_watcher_started",
        camera: state.camera_name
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
    if segment_event?(path, events) do
      {:noreply, schedule_segment(path, state)}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info({:file_event, _watcher_pid, _event}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:segment_ready, path}, state) do
    SegmentIndex.segment_created(state.camera_name, path)
    {:noreply, %{state | pending_paths: MapSet.delete(state.pending_paths, path)}}
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  defp mark_unavailable_and_retry(state, reason) do
    stop_watcher(state.watcher_pid)
    SegmentIndex.watcher_unavailable(state.camera_name, reason)
    Logger.warning("Segment watcher unavailable for #{state.camera_name}: #{inspect(reason)}")

    EventLogStore.append(
      :warning,
      "Segment watcher unavailable for #{state.camera_name}: #{inspect(reason)}",
      %{
        source: "segment_watcher",
        event: "segment_watcher_unavailable",
        camera: state.camera_name,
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

  defp start_file_system(camera_path) do
    with :ok <- File.mkdir_p(camera_path),
         true <- File.dir?(camera_path),
         {:ok, watcher_pid} <- do_start_file_system(camera_path),
         :ok <- subscribe(watcher_pid) do
      {:ok, watcher_pid}
    else
      false ->
        {:error, :camera_dir_missing}

      {:error, reason} ->
        {:error, reason}

      unexpected ->
        {:error, unexpected}
    end
  end

  defp do_start_file_system(camera_path) do
    case FileSystem.start_link(dirs: [camera_path]) do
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
    String.ends_with?(path, ".m4s") and not Enum.any?(events, &deleted_event?/1)
  end

  defp segment_event?(_path, _events), do: false

  defp deleted_event?(event), do: event in [:deleted, :moved_from]

  defp schedule_segment(path, state) do
    if MapSet.member?(state.pending_paths, path) do
      state
    else
      Process.send_after(
        self(),
        {:segment_ready, path},
        SimpleMediaServer.segment_watcher_debounce_ms()
      )

      %{state | pending_paths: MapSet.put(state.pending_paths, path)}
    end
  end
end
