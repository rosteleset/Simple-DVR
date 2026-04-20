defmodule SimpleMediaServer.DVR.SegmentIndex do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.RangeBuilder
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Names

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera, name: Names.segment_index(camera.name))
  end

  def snapshot(camera_name) when is_binary(camera_name) do
    GenServer.call(Names.segment_index(camera_name), :snapshot)
  end

  def latest_entry(camera_name) when is_binary(camera_name) do
    GenServer.call(Names.segment_index(camera_name), :latest_entry)
  end

  @impl true
  def init(%Camera{} = camera) do
    config = Store.get()

    state = %{
      camera: camera,
      dvr_root: config.dvr_root,
      segment_duration: config.segment_duration,
      refresh_interval_ms: SimpleMediaServer.segment_index_refresh_ms(),
      entries: [],
      ranges: nil,
      last_refreshed_ms: 0
    }

    state = refresh(state)
    schedule_refresh(state.refresh_interval_ms)
    {:ok, state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    state = maybe_refresh(state)

    {:reply, %{entries: state.entries, ranges: state.ranges, total_count: length(state.entries)},
     state}
  end

  @impl true
  def handle_call(:latest_entry, _from, state) do
    state = maybe_refresh(state)
    {:reply, List.last(state.entries), state}
  end

  @impl true
  def handle_info(:refresh, state) do
    state = refresh(state)
    schedule_refresh(state.refresh_interval_ms)
    {:noreply, state}
  end

  defp maybe_refresh(state) do
    now = System.monotonic_time(:millisecond)

    if now - state.last_refreshed_ms >= state.refresh_interval_ms do
      refresh(state)
    else
      state
    end
  end

  defp refresh(state) do
    camera_path = Path.join(state.dvr_root, state.camera.name)

    entries =
      camera_path
      |> scan_entries()
      |> Enum.sort_by(& &1.relative)

    %{
      state
      | entries: entries,
        ranges: RangeBuilder.from_entries(entries, state.segment_duration),
        last_refreshed_ms: System.monotonic_time(:millisecond)
    }
  end

  defp scan_entries(camera_path) do
    if File.dir?(camera_path) do
      camera_path
      |> Path.join("**/*.m4s")
      |> Path.wildcard()
      |> Enum.reduce([], fn full_path, acc ->
        relative = Path.relative_to(full_path, camera_path)

        case Timestamps.parse_segment_filename(Path.basename(relative)) do
          {:ok, unix} ->
            [%{relative: relative, full_path: full_path, unix: unix} | acc]

          {:error, _reason} ->
            acc
        end
      end)
    else
      []
    end
  end

  defp schedule_refresh(interval_ms) do
    Process.send_after(self(), :refresh, interval_ms)
  end
end
