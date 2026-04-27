defmodule SimpleMediaServer.DVR.SegmentWatcher do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore

  @retry_ms 60_000

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera)
  end

  @impl true
  def init(%Camera{} = camera) do
    config = Store.get()
    camera_path = Path.join(config.dvr_root, camera.name)

    state = %{
      camera_name: camera.name,
      camera_path: camera_path,
      watcher_pid: nil,
      pending_paths: MapSet.new()
    }

    send(self(), :start_watcher)
    {:ok, state}
  end

  @impl true
  def handle_info(:start_watcher, state) do
    case start_file_system(state.camera_path) do
      {:ok, watcher_pid} ->
        FileSystem.subscribe(watcher_pid)
        SegmentIndex.watcher_available(state.camera_name)
        Logger.info("Segment watcher started for #{state.camera_name}")

        EventLogStore.append(:info, "Segment watcher started: #{state.camera_name}", %{
          source: "segment_watcher",
          event: "segment_watcher_started",
          camera: state.camera_name
        })

        {:noreply, %{state | watcher_pid: watcher_pid}}

      {:error, reason} ->
        SegmentIndex.watcher_unavailable(state.camera_name, reason)
        Logger.warning("Segment watcher unavailable for #{state.camera_name}: #{inspect(reason)}")

        EventLogStore.append(
          :warning,
          "Segment watcher unavailable for #{state.camera_name}: #{inspect(reason)}",
          %{
            source: "segment_watcher",
            event: "segment_watcher_unavailable",
            camera: state.camera_name,
            reason: inspect(reason)
          }
        )

        Process.send_after(self(), :start_watcher, @retry_ms)
        {:noreply, %{state | watcher_pid: nil}}
    end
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
  def handle_info({:file_event, watcher_pid, :stop}, %{watcher_pid: watcher_pid} = state) do
    SegmentIndex.watcher_unavailable(state.camera_name, :file_system_stopped)

    EventLogStore.append(:warning, "Segment watcher stopped: #{state.camera_name}", %{
      source: "segment_watcher",
      event: "segment_watcher_stopped",
      camera: state.camera_name,
      reason: "file_system_stopped"
    })

    Process.send_after(self(), :start_watcher, @retry_ms)
    {:noreply, %{state | watcher_pid: nil}}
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

  defp start_file_system(camera_path) do
    with :ok <- File.mkdir_p(camera_path) do
      case FileSystem.start_link(dirs: [camera_path]) do
        {:ok, watcher_pid} -> {:ok, watcher_pid}
        :ignore -> {:error, :file_system_ignored}
        {:error, reason} -> {:error, reason}
      end
    end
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
