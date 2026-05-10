defmodule SesameDvr.Ingest.NativeThreadWatchdog do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Native.FFmpegIngest

  @initial_delay_ms 30_000
  @interval_ms 30_000
  @orphan_grace_ms 60_000
  @stop_retry_ms 60_000
  @escalation_ms 180_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(opts) do
    schedule_check(Keyword.get(opts, :initial_delay_ms, @initial_delay_ms))
    {:ok, %{orphans: %{}, opts: opts}}
  end

  @impl true
  def handle_info(:check, %{opts: opts} = state) do
    next_state =
      state
      |> check_once(opts)
      |> Map.put(:opts, opts)

    schedule_check(Keyword.get(opts, :interval_ms, @interval_ms))
    {:noreply, next_state}
  end

  def check_once(state, opts \\ []) when is_map(state) and is_list(opts) do
    now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
    expected_thread_ids = expected_thread_ids(opts)

    current_orphans =
      opts
      |> current_threads()
      |> Enum.reject(&MapSet.member?(expected_thread_ids, &1.nativeThreadId))

    previous_orphans = Map.get(state, :orphans, %{})
    current_ids = current_orphans |> Enum.map(& &1.nativeThreadId) |> MapSet.new()

    previous_orphans
    |> Enum.reject(fn {native_thread_id, _orphan} ->
      MapSet.member?(current_ids, native_thread_id)
    end)
    |> Enum.each(fn {_native_thread_id, orphan} -> maybe_log_orphan_exited(orphan, opts) end)

    orphans =
      Enum.reduce(current_orphans, %{}, fn thread, acc ->
        orphan =
          previous_orphans
          |> Map.get(thread.nativeThreadId, new_orphan(thread, now_ms))
          |> update_orphan_thread(thread)
          |> maybe_request_stop(now_ms, opts)
          |> maybe_escalate(now_ms, opts)

        Map.put(acc, thread.nativeThreadId, orphan)
      end)

    Map.put(state, :orphans, orphans)
  end

  defp current_threads(opts) do
    threads_fun = Keyword.get(opts, :threads_fun, &FFmpegIngest.ingest_threads/0)

    threads_fun.()
    |> List.wrap()
    |> Enum.flat_map(&normalize_thread/1)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp normalize_thread(thread) when is_map(thread) do
    with native_thread_id when is_integer(native_thread_id) and native_thread_id > 0 <-
           get_value(thread, :nativeThreadId) || get_value(thread, :native_thread_id) do
      [
        %{
          nativeThreadId: native_thread_id,
          cameraName: get_value(thread, :cameraName) || get_value(thread, :camera_name),
          nativeThreadName:
            get_value(thread, :nativeThreadName) || get_value(thread, :native_thread_name),
          status: get_value(thread, :status)
        }
      ]
    else
      _other -> []
    end
  end

  defp normalize_thread(_thread), do: []

  defp expected_thread_ids(opts) do
    expected_fun = Keyword.get(opts, :expected_thread_ids_fun, &expected_runtime_thread_ids/0)

    expected_fun.()
    |> MapSet.new()
  rescue
    _error -> MapSet.new()
  catch
    :exit, _reason -> MapSet.new()
  end

  defp expected_runtime_thread_ids do
    config = Store.get()

    config.cameras
    |> RuntimeState.runtime_statuses()
    |> Map.values()
    |> Enum.flat_map(fn status ->
      native_thread_id = Map.get(status, :native_thread_id)

      if Map.get(status, :running) == true and Map.get(status, :ingest_producer) == "ffmpeg_nif" and
           is_integer(native_thread_id) and native_thread_id > 0 do
        [native_thread_id]
      else
        []
      end
    end)
  end

  defp new_orphan(thread, now_ms) do
    %{
      nativeThreadId: thread.nativeThreadId,
      firstSeenMs: now_ms,
      firstStopAttemptMs: nil,
      lastStopAttemptMs: nil,
      stopAttempts: 0,
      escalated: false,
      cameraName: thread.cameraName,
      nativeThreadName: thread.nativeThreadName,
      status: thread.status
    }
  end

  defp update_orphan_thread(orphan, thread) do
    %{
      orphan
      | cameraName: thread.cameraName,
        nativeThreadName: thread.nativeThreadName,
        status: thread.status
    }
  end

  defp maybe_request_stop(orphan, now_ms, opts) do
    grace_ms = Keyword.get(opts, :orphan_grace_ms, @orphan_grace_ms)
    retry_ms = Keyword.get(opts, :stop_retry_ms, @stop_retry_ms)
    age_ms = max(now_ms - orphan.firstSeenMs, 0)

    cond do
      age_ms < grace_ms ->
        orphan

      is_integer(orphan.lastStopAttemptMs) and now_ms - orphan.lastStopAttemptMs < retry_ms ->
        orphan

      true ->
        result = stop_orphan_thread(orphan.nativeThreadId, opts)
        stop_attempts = orphan.stopAttempts + 1

        next_orphan = %{
          orphan
          | firstStopAttemptMs: orphan.firstStopAttemptMs || now_ms,
            lastStopAttemptMs: now_ms,
            stopAttempts: stop_attempts
        }

        if stop_attempts == 1 or match?({:error, _reason}, result) do
          log_event(
            :warning,
            "Orphan native FFmpeg thread detected; cooperative stop requested: #{orphan_label(orphan)}",
            orphan_metadata(next_orphan, %{
              event: "orphan_native_ffmpeg_thread_stop_requested",
              ageMs: age_ms,
              stopResult: stop_result_text(result)
            }),
            opts
          )
        end

        next_orphan
    end
  end

  defp stop_orphan_thread(native_thread_id, opts) do
    stop_fun = Keyword.get(opts, :stop_fun, &FFmpegIngest.stop_ingest_thread/1)
    stop_fun.(native_thread_id)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  defp maybe_escalate(orphan, now_ms, opts) do
    escalation_ms = Keyword.get(opts, :escalation_ms, @escalation_ms)

    cond do
      orphan.escalated ->
        orphan

      not is_integer(orphan.firstStopAttemptMs) ->
        orphan

      now_ms - orphan.firstStopAttemptMs < escalation_ms ->
        orphan

      true ->
        log_event(
          :error,
          "Orphan native FFmpeg thread is still running after watchdog stop attempts: #{orphan_label(orphan)}",
          orphan_metadata(orphan, %{
            event: "orphan_native_ffmpeg_thread_still_running",
            ageMs: max(now_ms - orphan.firstSeenMs, 0),
            sinceFirstStopMs: max(now_ms - orphan.firstStopAttemptMs, 0),
            recommendation: "service_restart_may_be_required"
          }),
          opts
        )

        %{orphan | escalated: true}
    end
  end

  defp maybe_log_orphan_exited(%{stopAttempts: attempts} = orphan, opts) when attempts > 0 do
    log_event(
      :info,
      "Orphan native FFmpeg thread exited after watchdog stop: #{orphan_label(orphan)}",
      orphan_metadata(orphan, %{event: "orphan_native_ffmpeg_thread_exited"}),
      opts
    )
  end

  defp maybe_log_orphan_exited(_orphan, _opts), do: :ok

  defp orphan_label(%{cameraName: camera_name}) when is_binary(camera_name) and camera_name != "",
    do: camera_name

  defp orphan_label(%{nativeThreadName: thread_name})
       when is_binary(thread_name) and thread_name != "",
       do: thread_name

  defp orphan_label(%{nativeThreadId: native_thread_id}), do: "tid=#{native_thread_id}"

  defp orphan_metadata(orphan, extra) do
    %{
      source: "native_thread_watchdog",
      camera: orphan.cameraName,
      nativeThreadId: orphan.nativeThreadId,
      nativeThreadName: orphan.nativeThreadName,
      status: orphan.status,
      firstSeenMs: orphan.firstSeenMs,
      stopAttempts: orphan.stopAttempts
    }
    |> Map.merge(extra)
  end

  defp log_event(level, message, metadata, opts) do
    log_fun = Keyword.get(opts, :log_fun, &EventLogStore.append/3)
    log_fun.(level, message, metadata)
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp stop_result_text(:ok), do: "ok"
  defp stop_result_text({:error, reason}), do: "error:#{inspect(reason)}"
  defp stop_result_text(other), do: inspect(other)

  defp get_value(map, key) do
    Map.get(map, key) || Map.get(map, to_string(key))
  end

  defp schedule_check(delay_ms) do
    Process.send_after(self(), :check, delay_ms)
  end
end
