defmodule SesameDvr.Previews.NativeQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.PreviewActualIndex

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
         _meta,
         {:ok, stats}
       }) do
    index_generated_previews(stats)
  end

  defp invalidate_completed_result(_result), do: :ok

  defp index_generated_previews(stats) do
    stats
    |> generated_preview_facts()
    |> Enum.each(&index_generated_preview/1)
  end

  defp generated_preview_facts({
         {_generated_jpg, _generated_mp4, _indexed_hour, _indexed_camera},
         {_failed_jpg, _failed_mp4, _failed_index},
         generated_files
       })
       when is_list(generated_files) do
    generated_files
  end

  defp generated_preview_facts(
         {_generated_jpg, _generated_mp4, _indexed_hour, _indexed_camera, _failed_jpg,
          _failed_mp4, _failed_index, generated_files}
       )
       when is_list(generated_files) do
    generated_files
  end

  defp generated_preview_facts(_stats), do: []

  defp index_generated_preview({
         {volume_id, volume_root, writer_id, camera, hour_key},
         {preview_path, unix_ms, format, source_segment_path, settings_hash},
         {_size, _mtime}
       }) do
    case PreviewActualIndex.preview_generated(
           volume_id,
           volume_root,
           writer_id,
           camera,
           hour_key,
           preview_path,
           unix_ms,
           format,
           source_segment_path,
           settings_hash
         ) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.debug(
          "native preview actual index update failed for #{camera}/#{hour_key}: #{inspect(reason)}"
        )
    end
  end

  defp index_generated_preview(_fact), do: :ok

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
