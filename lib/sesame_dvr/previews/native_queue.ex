defmodule SesameDvr.Previews.NativeQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewHourIndex
  alias SesameDvr.Storage.PreviewIndexCache

  @default_interval_ms 1_000
  @default_max_jobs 64
  @default_max_workers 4
  @default_max_workers_per_volume 1

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def enqueue(intent) when is_map(intent) do
    FFmpegIngest.preview_intent_enqueue(intent)
  end

  def stats(timeout \\ 100) do
    GenServer.call(__MODULE__, :stats, timeout)
  catch
    :exit, _reason -> %{status: :unavailable}
  end

  @impl true
  def init(state) do
    schedule_tick(100)

    {:ok,
     Map.merge(
       %{
         flushes: 0,
         failures: 0,
         lastFlushMs: 0,
         maxFlushMs: 0,
         lastResults: 0
       },
       state
     )}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    native =
      case FFmpegIngest.preview_intent_stats() do
        {:ok, stats} -> stats
        {:error, reason} -> %{status: :error, reason: inspect(reason)}
        other -> %{status: :unavailable, reason: inspect(other)}
      end

    {:reply,
     Map.put(
       native,
       :flusher,
       Map.take(state, [:flushes, :failures, :lastFlushMs, :maxFlushMs, :lastResults])
     ), state}
  end

  @impl true
  def handle_info(:tick, state) do
    started = System.monotonic_time(:millisecond)

    state =
      case FFmpegIngest.preview_intent_flush(max_jobs(), max_workers(), max_workers_per_volume()) do
        {:ok, results, _stats} ->
          elapsed = System.monotonic_time(:millisecond) - started
          invalidate_completed_results(results)

          %{
            state
            | flushes: state.flushes + 1,
              lastFlushMs: elapsed,
              maxFlushMs: max(state.maxFlushMs, elapsed),
              lastResults: length(results)
          }

        {:error, reason} ->
          Logger.debug("native preview queue flush failed: #{inspect(reason)}")
          %{state | failures: state.failures + 1}

        _other ->
          state
      end

    schedule_tick(interval_ms())
    {:noreply, state}
  end

  defp schedule_tick(delay_ms) do
    Process.send_after(self(), :tick, max(delay_ms, 1))
  end

  defp interval_ms do
    app_int(:native_preview_queue_interval_ms, @default_interval_ms)
  end

  defp max_jobs do
    app_int(:native_preview_queue_max_jobs, @default_max_jobs)
  end

  defp max_workers do
    app_int(:native_preview_queue_max_workers, @default_max_workers)
  end

  defp max_workers_per_volume do
    app_int(:native_preview_queue_max_workers_per_volume, @default_max_workers_per_volume)
  end

  defp invalidate_completed_results(results) when is_list(results) do
    Enum.each(results, &invalidate_completed_result/1)
  end

  defp invalidate_completed_results(_results), do: :ok

  defp invalidate_completed_result({
         {
           {_camera, _volume_id, _hour_key, _unix_ms},
           {hour_pidx_path, camera_pidx_path, preview_dir}
         },
         {:ok, _stats}
       }) do
    invalidate_index_path(hour_pidx_path)
    invalidate_index_path(camera_pidx_path)
    remember_hour_index_path(preview_dir, hour_pidx_path)
    remember_camera_index_path(camera_pidx_path)
  end

  defp invalidate_completed_result(_result), do: :ok

  defp invalidate_index_path(path) when is_binary(path) and path != "" do
    PreviewIndexCache.invalidate(path)
  end

  defp invalidate_index_path(_path), do: :ok

  defp remember_hour_index_path(preview_dir, index_path)
       when is_binary(preview_dir) and preview_dir != "" and is_binary(index_path) and
              index_path != "" do
    PreviewHourIndex.remember_index_path(preview_dir, index_path)
  end

  defp remember_hour_index_path(_preview_dir, _index_path), do: :ok

  defp remember_camera_index_path(index_path) when is_binary(index_path) and index_path != "" do
    PreviewCameraIndex.remember_index_path(index_path)
  end

  defp remember_camera_index_path(_index_path), do: :ok

  defp app_int(key, default) do
    case Application.get_env(:sesame_dvr, key, default) do
      value when is_integer(value) ->
        max(value, 0)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} -> max(parsed, 0)
          _other -> default
        end

      _other ->
        default
    end
  end
end
