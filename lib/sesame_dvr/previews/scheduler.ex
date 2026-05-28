defmodule SesameDvr.Previews.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeManager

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
         latest_seen: %{},
         last_attempted_at_ms: %{}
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
    last_attempted_at_ms = prune_latest_seen(state.last_attempted_at_ms, config.cameras)

    if config.preview_enabled == false do
      schedule_tick(config.preview_check_interval)

      {:noreply,
       %{
         state
         | latest_seen: latest_seen,
           last_attempted_at_ms: last_attempted_at_ms
       }}
    else
      case Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fn ->
             Process.flag(:priority, :low)
             result = run_scan(config, latest_seen, last_attempted_at_ms)
             send(parent, {:preview_scan_done, ref, result})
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
               latest_seen: latest_seen,
               last_attempted_at_ms: last_attempted_at_ms
           }}

        {:error, reason} ->
          Logger.warning("failed to start preview scan: #{inspect(reason)}")

          EventLogStore.append(:warning, "Failed to start preview scan: #{inspect(reason)}", %{
            source: "preview_scheduler",
            event: "preview_scan_start_failed",
            reason: inspect(reason)
          })

          schedule_tick(config.preview_check_interval)

          {:noreply,
           %{state | latest_seen: latest_seen, last_attempted_at_ms: last_attempted_at_ms}}
      end
    end
  end

  @impl true
  def handle_info({:preview_scan_done, ref, result}, %{current_ref: ref} = state) do
    if state.monitor_ref, do: Process.demonitor(state.monitor_ref, [:flush])

    if state.skipped_ticks > 0 do
      Logger.debug("preview scan completed after #{state.skipped_ticks} skipped tick(s)")
    end

    latest_done = Map.get(result, :latest_seen, %{})
    attempted_done = Map.get(result, :last_attempted_at_ms, %{})

    {:noreply,
     %{
       state
       | running?: false,
         current_ref: nil,
         monitor_ref: nil,
         skipped_ticks: 0,
         latest_seen: Map.merge(state.latest_seen, latest_done),
         last_attempted_at_ms: Map.merge(state.last_attempted_at_ms, attempted_done)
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

  defp run_scan(config, latest_seen, last_attempted_at_ms) do
    started_at_ms = System.monotonic_time(:millisecond)

    candidates =
      preview_candidates(
        config,
        latest_seen,
        last_attempted_at_ms,
        started_at_ms,
        config.preview_min_interval_ms
      )

    latest_done =
      candidates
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

    %{
      latest_seen: latest_done,
      last_attempted_at_ms:
        Map.new(candidates, fn {camera, _latest_key} ->
          {camera.name, started_at_ms}
        end)
    }
  end

  defp preview_candidates(
         %{storage: %SesameDvr.Config.Storage{}, cameras: cameras} = config,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms
       ) do
    opts = catalog_reader_opts()

    case CatalogReader.load(config, opts) do
      %{catalog: _catalog} = view ->
        opts = Keyword.put(opts, :view, view)

        preview_candidates_from_latest(
          cameras,
          latest_seen,
          last_attempted_at_ms,
          now_ms,
          min_interval_ms,
          &catalog_latest_preview_key(config, &1, opts)
        )

      _other ->
        preview_candidates_from_segment_index(
          cameras,
          latest_seen,
          last_attempted_at_ms,
          now_ms,
          min_interval_ms
        )
    end
  rescue
    _error ->
      preview_candidates_from_segment_index(
        config.cameras,
        latest_seen,
        last_attempted_at_ms,
        now_ms,
        min_interval_ms
      )
  catch
    :exit, _reason ->
      preview_candidates_from_segment_index(
        config.cameras,
        latest_seen,
        last_attempted_at_ms,
        now_ms,
        min_interval_ms
      )
  end

  defp preview_candidates(
         %{cameras: cameras},
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms
       ) do
    preview_candidates_from_segment_index(
      cameras,
      latest_seen,
      last_attempted_at_ms,
      now_ms,
      min_interval_ms
    )
  end

  defp preview_candidates_from_segment_index(
         cameras,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms
       ) do
    preview_candidates_from_latest(
      cameras,
      latest_seen,
      last_attempted_at_ms,
      now_ms,
      min_interval_ms,
      &segment_index_latest_preview_key/1
    )
  end

  defp preview_candidates_from_latest(
         cameras,
         latest_seen,
         last_attempted_at_ms,
         now_ms,
         min_interval_ms,
         latest_preview_key
       ) do
    min_interval_ms = max(min_interval_ms, 0)

    cameras
    |> Enum.filter(& &1.enabled)
    |> Enum.flat_map(fn camera ->
      case latest_preview_key.(camera.name) do
        nil ->
          []

        latest_key ->
          cond do
            Map.get(latest_seen, camera.name) == latest_key ->
              []

            throttled?(Map.get(last_attempted_at_ms, camera.name), now_ms, min_interval_ms) ->
              []

            true ->
              [{camera, latest_key}]
          end
      end
    end)
  end

  defp catalog_latest_preview_key(config, camera_name, opts) do
    case CatalogReader.latest_entry(config, camera_name, opts) do
      %{relative: _relative, unix: _unix} = entry -> Generator.preview_key(entry)
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp segment_index_latest_preview_key(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      %{relative: _relative, unix: _unix} = entry -> Generator.preview_key(entry)
      _other -> nil
    end
  catch
    :exit, _reason -> nil
  end

  defp catalog_reader_opts do
    [status_snapshot: VolumeManager.snapshot(include_catalog_counts: false)]
  catch
    :exit, _reason -> []
  end

  defp throttled?(nil, _now_ms, _min_interval_ms), do: false
  defp throttled?(_last_attempted_at_ms, _now_ms, 0), do: false

  defp throttled?(last_attempted_at_ms, now_ms, min_interval_ms) do
    now_ms - last_attempted_at_ms < min_interval_ms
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
