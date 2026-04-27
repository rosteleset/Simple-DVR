defmodule SimpleMediaServer.Previews.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Previews.Generator

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    config = Store.get()
    schedule_tick(config.preview_check_interval)

    {:ok,
     Map.merge(
       %{
         running?: false,
         current_ref: nil,
         monitor_ref: nil,
         skipped_ticks: 0,
         latest_seen: %{}
       },
       state
     )}
  end

  @impl true
  def handle_info(:tick, %{running?: true} = state) do
    skipped_ticks = state.skipped_ticks + 1
    config = Store.get()

    Logger.debug("preview scan skipped because previous scan is still running (#{skipped_ticks})")
    schedule_tick(config.preview_check_interval)
    {:noreply, %{state | skipped_ticks: skipped_ticks}}
  end

  @impl true
  def handle_info(:tick, state) do
    config = Store.get()
    parent = self()
    ref = make_ref()
    latest_seen = prune_latest_seen(state.latest_seen, config.cameras)

    case Task.Supervisor.start_child(SimpleMediaServer.PreviewTaskSupervisor, fn ->
           Process.flag(:priority, :low)
           latest_done = run_scan(config, latest_seen)
           send(parent, {:preview_scan_done, ref, latest_done})
         end) do
      {:ok, pid} ->
        monitor_ref = Process.monitor(pid)
        schedule_tick(config.preview_check_interval)

        {:noreply,
         %{
           state
           | running?: true,
             current_ref: ref,
             monitor_ref: monitor_ref,
             latest_seen: latest_seen
         }}

      {:error, reason} ->
        Logger.warning("failed to start preview scan: #{inspect(reason)}")

        EventLogStore.append(:warning, "Failed to start preview scan: #{inspect(reason)}", %{
          source: "preview_scheduler",
          event: "preview_scan_start_failed",
          reason: inspect(reason)
        })

        schedule_tick(config.preview_check_interval)
        {:noreply, %{state | latest_seen: latest_seen}}
    end
  end

  @impl true
  def handle_info({:preview_scan_done, ref, latest_done}, %{current_ref: ref} = state) do
    if state.monitor_ref, do: Process.demonitor(state.monitor_ref, [:flush])

    if state.skipped_ticks > 0 do
      Logger.debug("preview scan completed after #{state.skipped_ticks} skipped tick(s)")
    end

    {:noreply,
     %{
       state
       | running?: false,
         current_ref: nil,
         monitor_ref: nil,
         skipped_ticks: 0,
         latest_seen: Map.merge(state.latest_seen, latest_done)
     }}
  end

  @impl true
  def handle_info({:preview_scan_done, _ref, _latest_done}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(
        {:DOWN, monitor_ref, :process, _pid, reason},
        %{monitor_ref: monitor_ref} = state
      ) do
    if reason != :normal do
      Logger.warning("preview scan stopped unexpectedly: #{inspect(reason)}")

      EventLogStore.append(:warning, "Preview scan stopped unexpectedly: #{inspect(reason)}", %{
        source: "preview_scheduler",
        event: "preview_scan_stopped",
        reason: inspect(reason)
      })
    end

    {:noreply, %{state | running?: false, current_ref: nil, monitor_ref: nil}}
  end

  @impl true
  def handle_info({:DOWN, _monitor_ref, :process, _pid, _reason}, state) do
    {:noreply, state}
  end

  defp run_scan(config, latest_seen) do
    config.cameras
    |> preview_candidates(latest_seen)
    |> Task.async_stream(
      fn {camera, latest_key} ->
        Process.flag(:priority, :low)
        _ = Generator.generate(camera.name)
        {camera.name, latest_key}
      end,
      max_concurrency: max(config.preview_max_concurrency, 1),
      timeout: :infinity
    )
    |> Enum.reduce(%{}, fn
      {:ok, {camera_name, latest_key}}, acc -> Map.put(acc, camera_name, latest_key)
      _other, acc -> acc
    end)
  end

  defp preview_candidates(cameras, latest_seen) do
    cameras
    |> Enum.filter(& &1.enabled)
    |> Enum.flat_map(fn camera ->
      case latest_segment_key(camera.name) do
        nil ->
          []

        latest_key ->
          if Map.get(latest_seen, camera.name) == latest_key do
            []
          else
            [{camera, latest_key}]
          end
      end
    end)
  end

  defp latest_segment_key(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      %{relative: relative, unix: unix} -> {unix, relative}
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp prune_latest_seen(latest_seen, cameras) do
    names = cameras |> Enum.map(& &1.name) |> MapSet.new()

    Map.filter(latest_seen, fn {camera_name, _latest_key} ->
      MapSet.member?(names, camera_name)
    end)
  end

  defp schedule_tick(interval_ms) do
    Process.send_after(self(), :tick, max(interval_ms, 1_000))
  end
end
