defmodule SesameDvr.IngestProfiler do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.Producer
  alias SesameDvr.Native.FFmpegIngest

  @proc_root "/proc"
  @usage_cache_key {__MODULE__, :usage_cache}
  @usage_no_cpu_cache_key {__MODULE__, :usage_no_cpu_cache}
  @usage_native_ingest_cache_key {__MODULE__, :usage_native_ingest_cache}
  @usage_cpu_summary_cache_key {__MODULE__, :usage_cpu_summary_cache}
  @usage_aggregate_cpu_cache_key {__MODULE__, :usage_aggregate_cpu_cache}
  @default_cached_cpu_sample_interval_ms 30_000
  @min_aggregate_cpu_sample_interval_ms 5_000

  def profile(opts \\ []) do
    if native_ingest_metrics_source?(Keyword.get(opts, :source)) do
      native_ingest_metrics_profile(opts)
    else
      runtime_state_profile(opts)
    end
  end

  defp native_ingest_metrics_source?(source)
       when source in [
              :native_ingest_metrics,
              :native_history,
              "native_ingest_metrics",
              "native_history"
            ],
       do: true

  defp native_ingest_metrics_source?(_source), do: false

  defp runtime_state_profile(opts) do
    config = Store.get()
    runtimes = RuntimeState.runtime_statuses(config.cameras)
    now_ms = System.monotonic_time(:millisecond)
    include_cpu_opt = Keyword.get(opts, :include_cpu, true)

    cpu_sample_interval_ms =
      Keyword.get(opts, :cpu_sample_interval_ms, @default_cached_cpu_sample_interval_ms)

    include_streams = Keyword.get(opts, :include_streams, true)
    cpu_mode = cpu_mode(include_cpu_opt, include_streams, now_ms, cpu_sample_interval_ms)
    include_stream_cpu = cpu_mode == :per_stream
    usage_cache_key = usage_cache_key(include_stream_cpu)
    aggregate_total = if include_stream_cpu, do: proc_cpu_total()
    logical_cores = logical_core_count()

    samples =
      config.cameras
      |> Enum.map(&stream_sample(&1, Map.get(runtimes, &1.name), config, include_stream_cpu))
      |> Enum.reject(&is_nil/1)

    aggregate_cpu_summary = aggregate_cpu_summary(cpu_mode, now_ms, logical_cores, samples)

    profile_from_samples(
      opts,
      samples,
      now_ms,
      usage_cache_key,
      aggregate_total,
      aggregate_cpu_summary,
      cpu_mode,
      logical_cores
    )
  end

  defp native_ingest_metrics_profile(opts) do
    now_ms = System.monotonic_time(:millisecond)
    include_cpu_opt = Keyword.get(opts, :include_cpu, :cached)

    cpu_sample_interval_ms =
      Keyword.get(opts, :cpu_sample_interval_ms, @default_cached_cpu_sample_interval_ms)

    include_streams = Keyword.get(opts, :include_streams, false)

    cpu_mode =
      include_cpu_opt
      |> cpu_mode(include_streams, now_ms, cpu_sample_interval_ms)
      |> case do
        :per_stream -> :aggregate
        mode -> mode
      end

    logical_cores = logical_core_count()

    samples =
      FFmpegIngest.ingest_metrics_snapshot()
      |> Enum.map(&native_ingest_metrics_sample/1)
      |> Enum.reject(&is_nil/1)

    aggregate_cpu_summary = aggregate_cpu_summary(cpu_mode, now_ms, logical_cores, samples)

    if samples == [] and Keyword.get(opts, :fallback_runtime_state, true) do
      opts
      |> Keyword.delete(:source)
      |> Keyword.put(:fallback_runtime_state, false)
      |> runtime_state_profile()
    else
      profile_from_samples(
        opts,
        samples,
        now_ms,
        @usage_native_ingest_cache_key,
        nil,
        aggregate_cpu_summary,
        cpu_mode,
        logical_cores
      )
    end
  end

  defp profile_from_samples(
         opts,
         samples,
         now_ms,
         usage_cache_key,
         aggregate_total,
         aggregate_cpu_summary,
         cpu_mode,
         logical_cores
       ) do
    previous = :persistent_term.get(usage_cache_key, nil)
    current = current_usage_sample(now_ms, aggregate_total, samples)
    :persistent_term.put(usage_cache_key, current)

    interval_ms = interval_ms(current, previous)
    total_delta = total_delta(current, previous)
    elapsed_seconds = elapsed_seconds(interval_ms)
    now_unix_ms = System.system_time(:millisecond)
    limit = Keyword.get(opts, :limit)
    include_streams = Keyword.get(opts, :include_streams, true)

    profile_base = %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      intervalMs: interval_ms,
      logicalCores: logical_cores
    }

    profile =
      if include_streams do
        annotated_streams =
          samples
          |> Enum.map(
            &annotate_sample(
              &1,
              previous,
              total_delta,
              logical_cores,
              elapsed_seconds,
              now_unix_ms
            )
          )

        streams =
          annotated_streams
          |> Enum.sort_by(&sort_key/1)
          |> maybe_limit(limit)

        profile_base
        |> Map.put(:summary, summary_from_streams(samples, annotated_streams))
        |> Map.put(:streams, streams)
      else
        Map.put(
          profile_base,
          :summary,
          summary_from_samples(samples, previous, total_delta, logical_cores, elapsed_seconds)
        )
      end

    profile
    |> maybe_apply_aggregate_cpu_summary(aggregate_cpu_summary)
    |> maybe_remember_idle_cpu_summary(now_ms)
    |> maybe_remember_cpu_summary(cpu_mode, now_ms)
    |> maybe_apply_cached_cpu_summary(cpu_mode)
  end

  defp usage_cache_key(false), do: @usage_no_cpu_cache_key
  defp usage_cache_key(_include_cpu), do: @usage_cache_key

  defp cpu_mode(false, _include_streams, _now_ms, _interval_ms), do: :none

  defp cpu_mode(mode, _include_streams, now_ms, interval_ms) when mode in [:cached, "cached"] do
    interval_ms = normalize_interval_ms(interval_ms)

    # History sampling must not scan every ingest thread on every tick; a cached
    # CPU sample keeps the UI graph useful while bounding /proc pressure.
    case :persistent_term.get(@usage_cpu_summary_cache_key, nil) do
      %{collected_at_ms: cached_at_ms}
      when is_integer(cached_at_ms) and now_ms - cached_at_ms < interval_ms ->
        :cached

      _other ->
        :aggregate
    end
  end

  defp cpu_mode(mode, _include_streams, _now_ms, _interval_ms)
       when mode in [:aggregate, :summary, "aggregate", "summary"],
       do: :aggregate

  defp cpu_mode(_mode, false, _now_ms, _interval_ms), do: :aggregate
  defp cpu_mode(_mode, _include_streams, _now_ms, _interval_ms), do: :per_stream

  defp normalize_interval_ms(value) when is_integer(value) and value > 0, do: value
  defp normalize_interval_ms(_value), do: @default_cached_cpu_sample_interval_ms

  defp maybe_apply_aggregate_cpu_summary(%{summary: summary} = profile, aggregate_summary)
       when is_map(summary) and is_map(aggregate_summary) do
    %{profile | summary: Map.merge(summary, aggregate_summary)}
  end

  defp maybe_apply_aggregate_cpu_summary(profile, _aggregate_summary), do: profile

  defp maybe_remember_cpu_summary(
         %{summary: %{totalCpuPercent: total_cpu_percent} = summary} = profile,
         mode,
         now_ms
       )
       when mode in [:per_stream, :aggregate] and is_number(total_cpu_percent) do
    :persistent_term.put(@usage_cpu_summary_cache_key, %{
      collected_at_ms: now_ms,
      summary:
        Map.take(summary, [
          :sampledCpuStreams,
          :totalCpuPercent,
          :nativeThreadCpuPercent,
          :processCpuPercent
        ])
    })

    profile
  end

  defp maybe_remember_cpu_summary(profile, _include_cpu, _now_ms), do: profile

  defp maybe_remember_idle_cpu_summary(
         %{summary: %{runningStreams: 0}} = profile,
         now_ms
       ) do
    :persistent_term.put(@usage_cpu_summary_cache_key, %{
      collected_at_ms: now_ms,
      summary: zero_cpu_summary()
    })

    profile
  end

  defp maybe_remember_idle_cpu_summary(profile, _now_ms), do: profile

  defp maybe_apply_cached_cpu_summary(%{summary: %{runningStreams: 0}} = profile, :cached) do
    profile
  end

  defp maybe_apply_cached_cpu_summary(%{summary: summary} = profile, :cached)
       when is_map(summary) do
    case :persistent_term.get(@usage_cpu_summary_cache_key, nil) do
      %{summary: cached_summary} when is_map(cached_summary) ->
        %{profile | summary: Map.merge(summary, cached_summary)}

      _other ->
        profile
    end
  end

  defp maybe_apply_cached_cpu_summary(profile, _mode), do: profile

  defp aggregate_cpu_summary(:aggregate, now_ms, logical_cores, samples) do
    previous = :persistent_term.get(@usage_aggregate_cpu_cache_key, nil)

    if aggregate_cpu_sample_too_recent?(previous, now_ms) do
      cached_cpu_summary()
    else
      aggregate_total = proc_cpu_total()
      sample = native_thread_cpu_sample()

      if invalid_native_thread_sample?(sample, previous, samples) do
        cached_cpu_summary()
      else
        :persistent_term.put(
          @usage_aggregate_cpu_cache_key,
          Map.merge(sample, %{collected_at_ms: now_ms, aggregate_total: aggregate_total})
        )

        cpu_percent =
          native_thread_cpu_percent(
            sample,
            previous,
            aggregate_total,
            Map.get(previous || %{}, :aggregate_total),
            logical_cores
          )

        aggregate_cpu_summary_from_sample(sample, cpu_percent, samples)
      end
    end
  end

  defp aggregate_cpu_summary(_mode, _now_ms, _logical_cores, _samples), do: nil

  defp aggregate_cpu_sample_too_recent?(%{collected_at_ms: previous_ms}, now_ms)
       when is_integer(previous_ms) and is_integer(now_ms) do
    now_ms - previous_ms < @min_aggregate_cpu_sample_interval_ms
  end

  defp aggregate_cpu_sample_too_recent?(_previous, _now_ms), do: false

  defp invalid_native_thread_sample?(sample, previous, samples) do
    invalid_empty_native_thread_sample?(sample, previous, samples) or
      invalid_zero_native_thread_delta?(sample, previous, samples)
  end

  defp invalid_zero_native_thread_delta?(sample, previous, samples) do
    native_thread_samples?(samples) and native_thread_cpu_delta(sample, previous) == :zero_delta
  end

  defp native_thread_samples?(samples) when is_list(samples) do
    Enum.any?(samples, &(&1.source_kind == "native_thread"))
  end

  defp native_thread_samples?(_samples), do: false

  defp aggregate_cpu_summary_from_sample(sample, cpu_percent, _samples)
       when is_number(cpu_percent) do
    %{
      sampledCpuStreams: sample.thread_count,
      totalCpuPercent: cpu_percent,
      nativeThreadCpuPercent: cpu_percent,
      processCpuPercent: 0
    }
  end

  defp aggregate_cpu_summary_from_sample(%{thread_count: 0}, _cpu_percent, []),
    do: zero_cpu_summary()

  defp aggregate_cpu_summary_from_sample(sample, _cpu_percent, _samples) do
    # Aggregate /proc CPU needs a valid previous total before it can produce a
    # meaningful delta. Reporting an invalid delta as zero makes Dashboard draw
    # false ingest drops and shifts the same CPU into BEAM-other. Reuse the last
    # valid cached value; if none exists yet, leave CPU unknown until the next
    # valid sample instead of inventing a zero.
    cached_cpu_summary() ||
      %{
        sampledCpuStreams: sample.thread_count,
        totalCpuPercent: nil,
        nativeThreadCpuPercent: nil,
        processCpuPercent: 0
      }
  end

  defp zero_cpu_summary do
    %{
      sampledCpuStreams: 0,
      totalCpuPercent: 0,
      nativeThreadCpuPercent: 0,
      processCpuPercent: 0
    }
  end

  defp native_thread_cpu_percent(
         current_sample,
         previous_sample,
         current_total,
         previous_total,
         cores
       )
       when is_map(current_sample) and is_map(previous_sample) and is_integer(current_total) and
              is_integer(previous_total) and current_total > previous_total and is_integer(cores) and
              cores > 0 do
    case native_thread_cpu_delta(current_sample, previous_sample) do
      {:ok, delta} ->
        delta
        |> Kernel./(current_total - previous_total)
        |> Kernel.*(cores * 100)
        |> min(cores * 100)

      _other ->
        nil
    end
  end

  defp native_thread_cpu_percent(
         _current_sample,
         _previous_sample,
         _current_total,
         _previous_total,
         _cores
       ),
       do: nil

  defp native_thread_cpu_delta(%{by_tid: current_by_tid}, %{by_tid: previous_by_tid})
       when is_map(current_by_tid) and is_map(previous_by_tid) do
    current_by_tid
    |> Enum.reduce({0, 0}, fn {tid, current_cpu}, {matched, total_delta} ->
      previous_cpu = Map.get(previous_by_tid, tid)

      if is_integer(current_cpu) and is_integer(previous_cpu) and current_cpu >= previous_cpu do
        {matched + 1, total_delta + current_cpu - previous_cpu}
      else
        {matched, total_delta}
      end
    end)
    |> case do
      {matched, total_delta} when matched > 0 and total_delta > 0 -> {:ok, total_delta}
      {matched, 0} when matched > 0 -> :zero_delta
      _other -> :no_match
    end
  end

  defp native_thread_cpu_delta(
         %{cpu_time_jiffies: current_cpu},
         %{cpu_time_jiffies: previous_cpu}
       )
       when is_integer(current_cpu) and is_integer(previous_cpu) and current_cpu >= previous_cpu do
    case current_cpu - previous_cpu do
      delta when delta > 0 -> {:ok, delta}
      0 -> :zero_delta
    end
  end

  defp native_thread_cpu_delta(_current_sample, _previous_sample), do: :no_match

  @doc false
  def native_thread_cpu_percent_for_test(
        current_sample,
        previous_sample,
        current_total,
        previous_total,
        cores
      ) do
    native_thread_cpu_percent(
      current_sample,
      previous_sample,
      current_total,
      previous_total,
      cores
    )
  end

  @doc false
  def native_thread_cpu_sample do
    System.pid()
    |> beam_task_stats()
    |> Enum.reduce(%{thread_count: 0, cpu_time_jiffies: 0, by_tid: %{}}, fn
      %{comm: "dvr:" <> _rest, tid: tid, cpu_time_jiffies: cpu_time}, acc
      when is_integer(tid) and is_integer(cpu_time) ->
        %{
          thread_count: acc.thread_count + 1,
          cpu_time_jiffies: acc.cpu_time_jiffies + cpu_time,
          by_tid: Map.put(acc.by_tid, tid, cpu_time)
        }

      _other, acc ->
        acc
    end)
  end

  defp beam_task_stats(pid) do
    command = "cat /proc/#{pid}/task/*/stat"

    {output, _status} = System.cmd("sh", ["-c", command], stderr_to_stdout: true)

    # Threads can exit while the shell-expanded /proc task list is being read.
    # `cat` then returns non-zero even though most stat lines are valid; keeping
    # the parsed lines prevents history CPU attribution from recording a false
    # zero sample followed by a capped 100% spike on the next tick.
    output
    |> String.split("\n", trim: true)
    |> Enum.flat_map(&parse_task_stat_line/1)
  rescue
    _error -> []
  end

  defp invalid_empty_native_thread_sample?(
         %{thread_count: 0},
         %{thread_count: previous_count},
         samples
       )
       when is_integer(previous_count) and previous_count > 0 do
    native_thread_samples?(samples)
  end

  defp invalid_empty_native_thread_sample?(_sample, _previous, _samples), do: false

  defp cached_cpu_summary do
    case :persistent_term.get(@usage_cpu_summary_cache_key, nil) do
      %{summary: summary} when is_map(summary) -> summary
      _other -> nil
    end
  end

  defp parse_task_stat_line(line) when is_binary(line) do
    with [tid, comm, rest] <-
           Regex.run(~r/^(\d+) \((.*)\) [A-Z] (.*)$/, line, capture: :all_but_first) do
      fields = String.split(rest, ~r/\s+/, trim: true)
      utime = fields |> Enum.at(10) |> parse_int()
      stime = fields |> Enum.at(11) |> parse_int()

      [
        %{
          tid: parse_int(tid),
          comm: comm,
          cpu_time_jiffies: (utime || 0) + (stime || 0)
        }
      ]
    else
      _other -> []
    end
  end

  defp native_ingest_metrics_sample(stats) when is_map(stats) do
    stats = normalize_stats(stats)
    native_thread_id = positive_int(Map.get(stats, :nativeThreadId))
    native_thread_name = Map.get(stats, :nativeThreadName)
    camera_name = Map.get(stats, :cameraName)

    source_id =
      cond do
        is_integer(native_thread_id) -> "native-ingest:#{native_thread_id}"
        is_binary(native_thread_name) -> "native-ingest:#{native_thread_name}"
        is_binary(camera_name) -> "native-ingest-camera:#{camera_name}"
        true -> nil
      end

    if is_binary(source_id) do
      %{
        name: camera_name || native_thread_name || source_id,
        producer: "ffmpeg_nif",
        source_scheme: nil,
        native_thread_id: native_thread_id,
        native_thread_name: native_thread_name,
        os_pid: nil,
        source_kind: "native_thread",
        source_id: source_id,
        cpu_time_jiffies: nil,
        ffmpeg_uptime_seconds: nil,
        stats: stats
      }
    end
  end

  defp native_ingest_metrics_sample(_stats), do: nil

  @doc false
  def native_ingest_metrics_sample_for_test(stats), do: native_ingest_metrics_sample(stats)

  defp stream_sample(%Camera{} = camera, runtime, config, include_cpu) when is_map(runtime) do
    if runtime.running == true do
      stats = normalize_stats(Map.get(runtime, :ingest_stats, %{}))
      native_thread_id = positive_int(Map.get(runtime, :native_thread_id) || stats.nativeThreadId)
      os_pid = positive_int(Map.get(runtime, :os_pid))
      source = cpu_source(native_thread_id, os_pid)
      cpu_time = if include_cpu, do: cpu_time_jiffies(source)

      %{
        name: camera.name,
        producer: Map.get(runtime, :ingest_producer) || Producer.name(config, camera),
        source_scheme: source_scheme(camera.source),
        native_thread_id: native_thread_id,
        native_thread_name: Map.get(runtime, :native_thread_name) || stats.nativeThreadName,
        os_pid: os_pid,
        source_kind: source_kind(source),
        source_id: source_id(source) || "camera:#{camera.name}",
        cpu_time_jiffies: cpu_time,
        ffmpeg_uptime_seconds: Map.get(runtime, :ffmpeg_uptime_seconds),
        stats: stats
      }
    end
  end

  defp stream_sample(_camera, _runtime, _config, _include_cpu), do: nil

  defp annotate_sample(
         sample,
         previous,
         total_delta,
         logical_cores,
         elapsed_seconds,
         now_unix_ms
       ) do
    previous_sample = previous_sample(previous, sample.source_id)
    previous_stats = if previous_sample, do: previous_sample.stats, else: %{}
    stats = sample.stats
    packet_delta = counter_delta(stats.packetsTotal, Map.get(previous_stats, :packetsTotal))
    rates_ready = not is_nil(previous_sample) and is_number(elapsed_seconds)

    direct_output_write_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteNs, elapsed_seconds)

    direct_output_write_cpu_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteThreadCpuNs, elapsed_seconds)

    direct_output_write_self_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteSelfNs, elapsed_seconds)

    direct_output_write_file_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteFileNs, elapsed_seconds)

    direct_output_write_gateway_wait_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteGatewayWaitNs, elapsed_seconds)

    direct_output_write_avio_callbacks_per_second =
      counter_rate(
        stats.directOutputWriteAvioCallbacks,
        Map.get(previous_stats, :directOutputWriteAvioCallbacks),
        elapsed_seconds
      )

    direct_output_write_avio_bytes_per_second =
      counter_rate(
        stats.directOutputWriteAvioBytes,
        Map.get(previous_stats, :directOutputWriteAvioBytes),
        elapsed_seconds
      )

    direct_output_write_slow_calls_per_second =
      counter_rate(
        stats.directOutputWriteSlowCalls,
        Map.get(previous_stats, :directOutputWriteSlowCalls),
        elapsed_seconds
      )

    direct_output_write_duration_bucket_deltas =
      histogram_deltas(
        stats.directOutputWriteDurationBuckets,
        Map.get(previous_stats, :directOutputWriteDurationBuckets)
      )

    direct_output_write_single_stream_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteSingleStreamNs, elapsed_seconds)

    direct_output_write_single_stream_cpu_ms_per_second =
      stage_rate(
        stats,
        previous_stats,
        :directOutputWriteSingleStreamThreadCpuNs,
        elapsed_seconds
      )

    direct_output_write_fast_multi_stream_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteFastMultiStreamNs, elapsed_seconds)

    direct_output_write_fast_multi_stream_cpu_ms_per_second =
      stage_rate(
        stats,
        previous_stats,
        :directOutputWriteFastMultiStreamThreadCpuNs,
        elapsed_seconds
      )

    direct_output_write_reorder_fallback_ms_per_second =
      stage_rate(stats, previous_stats, :directOutputWriteReorderFallbackNs, elapsed_seconds)

    direct_output_write_reorder_fallback_cpu_ms_per_second =
      stage_rate(
        stats,
        previous_stats,
        :directOutputWriteReorderFallbackThreadCpuNs,
        elapsed_seconds
      )

    direct_mux_guard_checks_per_second =
      counter_rate(
        stats.directMuxGuardChecks,
        Map.get(previous_stats, :directMuxGuardChecks),
        elapsed_seconds
      )

    direct_mux_guard_adjustments_per_second =
      counter_rate(
        stats.directMuxGuardAdjustments,
        Map.get(previous_stats, :directMuxGuardAdjustments),
        elapsed_seconds
      )

    direct_mux_guard_shift_ticks_per_second =
      counter_rate(
        stats.directMuxGuardShiftTicks,
        Map.get(previous_stats, :directMuxGuardShiftTicks),
        elapsed_seconds
      )

    direct_mux_total_ms_per_second =
      stage_rate(stats, previous_stats, :directReorderNs, elapsed_seconds)

    direct_mux_self_ms_per_second =
      subtract_rate(direct_mux_total_ms_per_second, direct_output_write_ms_per_second)

    direct_file_write_ms_per_second =
      stage_rate(stats, previous_stats, :directFileWriteNs, elapsed_seconds)

    direct_file_write_calls_per_second =
      counter_rate(
        stats.directFileWriteCalls,
        Map.get(previous_stats, :directFileWriteCalls),
        elapsed_seconds
      )

    direct_file_write_bytes_per_second =
      counter_rate(
        stats.directFileWriteBytes,
        Map.get(previous_stats, :directFileWriteBytes),
        elapsed_seconds
      )

    direct_io_gateway_wait_ms_per_second =
      stage_rate(stats, previous_stats, :directIoGatewayWaitNs, elapsed_seconds)

    direct_io_gateway_waits_per_second =
      counter_rate(
        stats.directIoGatewayWaits,
        Map.get(previous_stats, :directIoGatewayWaits),
        elapsed_seconds
      )

    direct_io_gateway_write_wait_ms_per_second =
      stage_rate(stats, previous_stats, :directIoGatewayWriteWaitNs, elapsed_seconds)

    direct_io_gateway_write_waits_per_second =
      counter_rate(
        stats.directIoGatewayWriteWaits,
        Map.get(previous_stats, :directIoGatewayWriteWaits),
        elapsed_seconds
      )

    direct_io_gateway_commit_wait_ms_per_second =
      stage_rate(stats, previous_stats, :directIoGatewayCommitWaitNs, elapsed_seconds)

    direct_io_gateway_commit_waits_per_second =
      counter_rate(
        stats.directIoGatewayCommitWaits,
        Map.get(previous_stats, :directIoGatewayCommitWaits),
        elapsed_seconds
      )

    input_read_ms_per_second =
      ns_rate(stats.inputReadNs, Map.get(previous_stats, :inputReadNs), elapsed_seconds)

    input_read_cpu_ms_per_second =
      stage_rate(stats, previous_stats, :inputReadThreadCpuNs, elapsed_seconds)

    input_read_calls_per_second =
      counter_rate(
        stats.inputReadCalls,
        Map.get(previous_stats, :inputReadCalls),
        elapsed_seconds
      )

    input_read_packets_per_second =
      counter_rate(
        stats.inputReadPackets,
        Map.get(previous_stats, :inputReadPackets),
        elapsed_seconds
      )

    input_read_empty_per_second =
      counter_rate(
        stats.inputReadEmpty,
        Map.get(previous_stats, :inputReadEmpty),
        elapsed_seconds
      )

    input_read_errors_per_second =
      counter_rate(
        stats.inputReadErrors,
        Map.get(previous_stats, :inputReadErrors),
        elapsed_seconds
      )

    input_recoverable_read_errors_per_second =
      counter_rate(
        stats.inputRecoverableReadErrors,
        Map.get(previous_stats, :inputRecoverableReadErrors),
        elapsed_seconds
      )

    packet_process_ms_per_second =
      stage_rate(stats, previous_stats, :packetProcessNs, elapsed_seconds)

    packet_process_cpu_ms_per_second =
      stage_rate(stats, previous_stats, :packetProcessThreadCpuNs, elapsed_seconds)

    direct_packet_timestamp_fill_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketTimestampFillNs, elapsed_seconds)

    direct_packet_webrtc_sample_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketWebrtcSampleNs, elapsed_seconds)

    direct_packet_template_repair_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketTemplateRepairNs, elapsed_seconds)

    direct_packet_header_ready_check_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketHeaderReadyCheckNs, elapsed_seconds)

    direct_packet_rotate_check_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketRotateCheckNs, elapsed_seconds)

    direct_packet_hevc_probe_ms_per_second =
      stage_rate(stats, previous_stats, :directPacketHevcProbeNs, elapsed_seconds)

    direct_packet_process_residual_ms_per_second =
      subtract_rate(
        packet_process_ms_per_second,
        sum_rates([
          direct_packet_timestamp_fill_ms_per_second,
          direct_packet_webrtc_sample_ms_per_second,
          direct_packet_template_repair_ms_per_second,
          direct_packet_header_ready_check_ms_per_second,
          direct_packet_rotate_check_ms_per_second,
          direct_packet_hevc_probe_ms_per_second,
          stage_rate(stats, previous_stats, :timestampNormalizeNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :writePacketNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :bitstreamFilterNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :audioTranscodeNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :directSegmentOpenNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :directSegmentCloseNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :directOutputOpenNs, elapsed_seconds),
          stage_rate(stats, previous_stats, :directWriteHeaderNs, elapsed_seconds)
        ])
      )

    packets_per_second =
      counter_rate(stats.packetsTotal, Map.get(previous_stats, :packetsTotal), elapsed_seconds)

    input_bytes_per_second =
      counter_rate(stats.bytesIn, Map.get(previous_stats, :bytesIn), elapsed_seconds)

    packet_size_buckets_per_second =
      counter_map_rate(
        stats.packetSizeBuckets,
        Map.get(previous_stats, :packetSizeBuckets),
        elapsed_seconds
      )

    direct_mux_single_stream_ms_per_second =
      stage_rate(stats, previous_stats, :directMuxSingleStreamNs, elapsed_seconds)

    direct_mux_single_stream_self_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxSingleStreamNs,
        :directOutputWriteSingleStreamNs,
        elapsed_seconds
      )

    direct_mux_single_stream_cpu_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxSingleStreamThreadCpuNs,
        :directOutputWriteSingleStreamThreadCpuNs,
        elapsed_seconds
      )

    direct_mux_fast_multi_stream_ms_per_second =
      stage_rate(stats, previous_stats, :directMuxFastMultiStreamNs, elapsed_seconds)

    direct_mux_fast_multi_stream_self_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxFastMultiStreamNs,
        :directOutputWriteFastMultiStreamNs,
        elapsed_seconds
      )

    direct_mux_fast_multi_stream_cpu_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxFastMultiStreamThreadCpuNs,
        :directOutputWriteFastMultiStreamThreadCpuNs,
        elapsed_seconds
      )

    direct_mux_reorder_fallback_ms_per_second =
      stage_rate(stats, previous_stats, :directMuxReorderFallbackNs, elapsed_seconds)

    direct_mux_reorder_fallback_self_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxReorderFallbackNs,
        :directOutputWriteReorderFallbackNs,
        elapsed_seconds
      )

    direct_mux_reorder_fallback_cpu_ms_per_second =
      stage_self_rate(
        stats,
        previous_stats,
        :directMuxReorderFallbackThreadCpuNs,
        :directOutputWriteReorderFallbackThreadCpuNs,
        elapsed_seconds
      )

    direct_mp4_metadata_capture_patches_per_second =
      counter_rate(
        stats.directMp4MetadataCapturePatches,
        Map.get(previous_stats, :directMp4MetadataCapturePatches),
        elapsed_seconds
      )

    direct_mp4_metadata_capture_fallbacks_per_second =
      counter_rate(
        stats.directMp4MetadataCaptureFallbacks,
        Map.get(previous_stats, :directMp4MetadataCaptureFallbacks),
        elapsed_seconds
      )

    direct_mp4_metadata_capture_patch_bytes_per_second =
      counter_rate(
        stats.directMp4MetadataCapturePatchBytes,
        Map.get(previous_stats, :directMp4MetadataCapturePatchBytes),
        elapsed_seconds
      )

    %{
      name: sample.name,
      producer: sample.producer,
      sourceScheme: sample.source_scheme,
      sourceKind: sample.source_kind,
      nativeThreadId: sample.native_thread_id,
      nativeThreadName: sample.native_thread_name,
      osPid: sample.os_pid,
      cpuTimeJiffies: sample.cpu_time_jiffies,
      cpuPercent:
        cpu_percent(sample.cpu_time_jiffies, previous_sample, total_delta, logical_cores),
      ratesReady: rates_ready,
      packetDelta: packet_delta,
      stageSampleState: stage_sample_state(rates_ready, packet_delta),
      packetsTotal: stats.packetsTotal,
      packetsPerSecond: packets_per_second,
      inputBytesTotal: stats.bytesIn,
      inputBytesPerSecond: input_bytes_per_second,
      packetSizeBucketsPerSecond: packet_size_buckets_per_second,
      avgInputPacketBytes:
        avg_delta(
          stats.bytesIn,
          Map.get(previous_stats, :bytesIn),
          stats.packetsTotal,
          Map.get(previous_stats, :packetsTotal)
        ),
      videoPacketsPerSecond:
        counter_rate(stats.videoPackets, Map.get(previous_stats, :videoPackets), elapsed_seconds),
      audioPacketsPerSecond:
        counter_rate(stats.audioPackets, Map.get(previous_stats, :audioPackets), elapsed_seconds),
      skippedPacketsPerSecond:
        counter_rate(
          stats.skippedPackets,
          Map.get(previous_stats, :skippedPackets),
          elapsed_seconds
        ),
      audioBitstreamFilterDroppedPacketsPerSecond:
        counter_rate(
          stats.audioBitstreamFilterDroppedPackets,
          Map.get(previous_stats, :audioBitstreamFilterDroppedPackets),
          elapsed_seconds
        ),
      audioTranscodeDroppedPacketsPerSecond:
        counter_rate(
          stats.audioTranscodeDroppedPackets,
          Map.get(previous_stats, :audioTranscodeDroppedPackets),
          elapsed_seconds
        ),
      inputReadMsPerSecond: input_read_ms_per_second,
      inputReadCpuMsPerSecond: input_read_cpu_ms_per_second,
      inputReadCpuRatio: ratio_from_rates(input_read_cpu_ms_per_second, input_read_ms_per_second),
      inputReadCpuMsPerPacket: avg_from_rates(input_read_cpu_ms_per_second, packets_per_second),
      inputReadCpuMsPerMegabyte:
        avg_ms_per_megabyte(input_read_cpu_ms_per_second, input_bytes_per_second),
      inputReadCallsPerSecond: input_read_calls_per_second,
      inputReadPacketsPerSecond: input_read_packets_per_second,
      inputReadEmptyPerSecond: input_read_empty_per_second,
      inputReadErrorsPerSecond: input_read_errors_per_second,
      inputRecoverableReadErrorsPerSecond: input_recoverable_read_errors_per_second,
      inputReadCpuMsPerCall:
        avg_from_rates(input_read_cpu_ms_per_second, input_read_calls_per_second),
      inputReadPacketsPerCall:
        avg_from_rates(input_read_packets_per_second, input_read_calls_per_second),
      inputReadEmptyPerCall:
        avg_from_rates(input_read_empty_per_second, input_read_calls_per_second),
      inputReadErrorsPerCall:
        avg_from_rates(input_read_errors_per_second, input_read_calls_per_second),
      inputRecoverableReadErrorsPerCall:
        avg_from_rates(input_recoverable_read_errors_per_second, input_read_calls_per_second),
      packetProcessMsPerSecond: packet_process_ms_per_second,
      packetProcessCpuMsPerSecond: packet_process_cpu_ms_per_second,
      packetProcessCpuRatio:
        ratio_from_rates(packet_process_cpu_ms_per_second, packet_process_ms_per_second),
      packetProcessCpuMsPerPacket:
        avg_from_rates(packet_process_cpu_ms_per_second, packets_per_second),
      packetProcessCpuMsPerMegabyte:
        avg_ms_per_megabyte(packet_process_cpu_ms_per_second, input_bytes_per_second),
      directPacketTimestampFillMsPerSecond: direct_packet_timestamp_fill_ms_per_second,
      directPacketWebrtcSampleMsPerSecond: direct_packet_webrtc_sample_ms_per_second,
      directPacketTemplateRepairMsPerSecond: direct_packet_template_repair_ms_per_second,
      directPacketHeaderReadyCheckMsPerSecond: direct_packet_header_ready_check_ms_per_second,
      directPacketRotateCheckMsPerSecond: direct_packet_rotate_check_ms_per_second,
      directPacketHevcProbeMsPerSecond: direct_packet_hevc_probe_ms_per_second,
      directPacketProcessResidualMsPerSecond: direct_packet_process_residual_ms_per_second,
      timestampNormalizeMsPerSecond:
        ns_rate(
          stats.timestampNormalizeNs,
          Map.get(previous_stats, :timestampNormalizeNs),
          elapsed_seconds
        ),
      writePacketMsPerSecond:
        ns_rate(stats.writePacketNs, Map.get(previous_stats, :writePacketNs), elapsed_seconds),
      bitstreamFilterMsPerSecond:
        stage_rate(stats, previous_stats, :bitstreamFilterNs, elapsed_seconds),
      audioTranscodeMsPerSecond:
        stage_rate(stats, previous_stats, :audioTranscodeNs, elapsed_seconds),
      webrtcBroadcastMsPerSecond:
        stage_rate(stats, previous_stats, :webrtcBroadcastNs, elapsed_seconds),
      archiveTargetRequestsPerSecond:
        counter_rate(
          stats.archiveTargetRequests,
          Map.get(previous_stats, :archiveTargetRequests),
          elapsed_seconds
        ),
      archiveTargetLocalRequestsPerSecond:
        counter_rate(
          stats.archiveTargetLocalRequests,
          Map.get(previous_stats, :archiveTargetLocalRequests),
          elapsed_seconds
        ),
      archiveTargetWaitMsPerSecond:
        ns_rate(
          stats.archiveTargetWaitNs,
          Map.get(previous_stats, :archiveTargetWaitNs),
          elapsed_seconds
        ),
      archiveTargetAvgWaitMs:
        avg_wait_ms(
          stats.archiveTargetWaitNs,
          Map.get(previous_stats, :archiveTargetWaitNs),
          stats.archiveTargetRequests,
          Map.get(previous_stats, :archiveTargetRequests)
        ),
      archiveTargetMaxWaitMs: ns_to_ms(stats.archiveTargetMaxWaitNs),
      archiveTargetTimeouts: stats.archiveTargetTimeouts,
      archiveTargetTimeoutsPerSecond:
        counter_rate(
          stats.archiveTargetTimeouts,
          Map.get(previous_stats, :archiveTargetTimeouts),
          elapsed_seconds
        ),
      archiveTargetMkdirMsPerSecond:
        stage_rate(stats, previous_stats, :archiveTargetMkdirNs, elapsed_seconds),
      archiveCommitEventsPerSecond:
        counter_rate(
          stats.archiveCommitEvents,
          Map.get(previous_stats, :archiveCommitEvents),
          elapsed_seconds
        ),
      archiveCommitNotifyMsPerSecond:
        stage_rate(stats, previous_stats, :archiveCommitNotifyNs, elapsed_seconds),
      directSegmentOpensPerSecond:
        counter_rate(
          stats.directSegmentOpens,
          Map.get(previous_stats, :directSegmentOpens),
          elapsed_seconds
        ),
      directSegmentOpenMsPerSecond:
        stage_rate(stats, previous_stats, :directSegmentOpenNs, elapsed_seconds),
      directOutputOpenMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputOpenNs, elapsed_seconds),
      directWriteHeaderMsPerSecond:
        stage_rate(stats, previous_stats, :directWriteHeaderNs, elapsed_seconds),
      directSegmentCloseMsPerSecond:
        stage_rate(stats, previous_stats, :directSegmentCloseNs, elapsed_seconds),
      directReorderMsPerSecond: direct_mux_total_ms_per_second,
      directMuxTotalMsPerSecond: direct_mux_total_ms_per_second,
      directMuxSelfMsPerSecond: direct_mux_self_ms_per_second,
      directOutputWriteMsPerSecond: direct_output_write_ms_per_second,
      directOutputWriteCallsPerSecond:
        counter_rate(
          stats.directOutputWriteCalls,
          Map.get(previous_stats, :directOutputWriteCalls),
          elapsed_seconds
        ),
      directOutputWriteBytesPerSecond:
        counter_rate(
          stats.directOutputWriteBytes,
          Map.get(previous_stats, :directOutputWriteBytes),
          elapsed_seconds
        ),
      directOutputWriteAvgBytes:
        avg_delta(
          stats.directOutputWriteBytes,
          Map.get(previous_stats, :directOutputWriteBytes),
          stats.directOutputWriteCalls,
          Map.get(previous_stats, :directOutputWriteCalls)
        ),
      directOutputWriteCpuMsPerSecond: direct_output_write_cpu_ms_per_second,
      directOutputWriteCpuRatio:
        ratio_from_rates(direct_output_write_cpu_ms_per_second, direct_output_write_ms_per_second),
      directOutputWriteCpuMsPerPacket:
        avg_from_rates(direct_output_write_cpu_ms_per_second, packets_per_second),
      directOutputWriteSelfMsPerSecond: direct_output_write_self_ms_per_second,
      directOutputWriteFileMsPerSecond: direct_output_write_file_ms_per_second,
      directOutputWriteGatewayWaitMsPerSecond: direct_output_write_gateway_wait_ms_per_second,
      directOutputWriteAvioCallbacksPerSecond: direct_output_write_avio_callbacks_per_second,
      directOutputWriteAvioBytesPerSecond: direct_output_write_avio_bytes_per_second,
      directOutputWriteAvioAvgBytes:
        avg_delta(
          stats.directOutputWriteAvioBytes,
          Map.get(previous_stats, :directOutputWriteAvioBytes),
          stats.directOutputWriteAvioCallbacks,
          Map.get(previous_stats, :directOutputWriteAvioCallbacks)
        ),
      directOutputWriteAvioCallbacksPerCall:
        avg_from_rates(
          direct_output_write_avio_callbacks_per_second,
          counter_rate(
            stats.directOutputWriteCalls,
            Map.get(previous_stats, :directOutputWriteCalls),
            elapsed_seconds
          )
        ),
      directOutputWriteSlowCallsPerSecond: direct_output_write_slow_calls_per_second,
      directOutputWriteP95Ms:
        histogram_percentile_ms(
          direct_output_write_duration_bucket_deltas,
          stats.directOutputWriteDurationBucketUpperBoundsNs,
          0.95
        ),
      directOutputWriteMaxMs: ns_to_ms(stats.directOutputWriteMaxNs),
      directOutputWriteDurationBucketUpperBoundsNs:
        stats.directOutputWriteDurationBucketUpperBoundsNs,
      directOutputWriteDurationBucketDeltas: direct_output_write_duration_bucket_deltas,
      directOutputWriteSingleStreamMsPerSecond: direct_output_write_single_stream_ms_per_second,
      directOutputWriteSingleStreamCpuMsPerSecond:
        direct_output_write_single_stream_cpu_ms_per_second,
      directOutputWriteFastMultiStreamMsPerSecond:
        direct_output_write_fast_multi_stream_ms_per_second,
      directOutputWriteFastMultiStreamCpuMsPerSecond:
        direct_output_write_fast_multi_stream_cpu_ms_per_second,
      directOutputWriteReorderFallbackMsPerSecond:
        direct_output_write_reorder_fallback_ms_per_second,
      directOutputWriteReorderFallbackCpuMsPerSecond:
        direct_output_write_reorder_fallback_cpu_ms_per_second,
      directMuxGuardChecksPerSecond: direct_mux_guard_checks_per_second,
      directMuxGuardAdjustmentsPerSecond: direct_mux_guard_adjustments_per_second,
      directMuxGuardAdjustmentRate:
        ratio_from_rates(
          direct_mux_guard_adjustments_per_second,
          direct_mux_guard_checks_per_second
        ),
      directMuxGuardShiftTicksPerSecond: direct_mux_guard_shift_ticks_per_second,
      directMuxGuardMaxShiftTicks: stats.directMuxGuardMaxShiftTicks,
      directFileWriteMsPerSecond: direct_file_write_ms_per_second,
      directFileWriteCallsPerSecond: direct_file_write_calls_per_second,
      directFileWriteBytesPerSecond: direct_file_write_bytes_per_second,
      directFileWriteAvgBytes:
        avg_delta(
          stats.directFileWriteBytes,
          Map.get(previous_stats, :directFileWriteBytes),
          stats.directFileWriteCalls,
          Map.get(previous_stats, :directFileWriteCalls)
        ),
      directIoGatewayEnabled: stats.directIoGatewayEnabled == true,
      directIoGatewayPermitsPerSecond:
        counter_rate(
          stats.directIoGatewayPermits,
          Map.get(previous_stats, :directIoGatewayPermits),
          elapsed_seconds
        ),
      directIoGatewayWaitMsPerSecond: direct_io_gateway_wait_ms_per_second,
      directIoGatewayWaitsPerSecond: direct_io_gateway_waits_per_second,
      directIoGatewayAvgWaitMs:
        avg_delta(
          stats.directIoGatewayWaitNs,
          Map.get(previous_stats, :directIoGatewayWaitNs),
          stats.directIoGatewayWaits,
          Map.get(previous_stats, :directIoGatewayWaits)
        )
        |> ns_to_ms(),
      directIoGatewayWritePermitsPerSecond:
        counter_rate(
          stats.directIoGatewayWritePermits,
          Map.get(previous_stats, :directIoGatewayWritePermits),
          elapsed_seconds
        ),
      directIoGatewayWriteWaitMsPerSecond: direct_io_gateway_write_wait_ms_per_second,
      directIoGatewayWriteWaitsPerSecond: direct_io_gateway_write_waits_per_second,
      directIoGatewayWriteAvgWaitMs:
        avg_delta(
          stats.directIoGatewayWriteWaitNs,
          Map.get(previous_stats, :directIoGatewayWriteWaitNs),
          stats.directIoGatewayWriteWaits,
          Map.get(previous_stats, :directIoGatewayWriteWaits)
        )
        |> ns_to_ms(),
      directIoGatewayCommitPermitsPerSecond:
        counter_rate(
          stats.directIoGatewayCommitPermits,
          Map.get(previous_stats, :directIoGatewayCommitPermits),
          elapsed_seconds
        ),
      directIoGatewayCommitWaitMsPerSecond: direct_io_gateway_commit_wait_ms_per_second,
      directIoGatewayCommitWaitsPerSecond: direct_io_gateway_commit_waits_per_second,
      directIoGatewayCommitAvgWaitMs:
        avg_delta(
          stats.directIoGatewayCommitWaitNs,
          Map.get(previous_stats, :directIoGatewayCommitWaitNs),
          stats.directIoGatewayCommitWaits,
          Map.get(previous_stats, :directIoGatewayCommitWaits)
        )
        |> ns_to_ms(),
      directIoGatewayGlobalQueuedBytesMax: stats.directIoGatewayGlobalQueuedBytesMax,
      directIoGatewayVolumeQueuedBytesMax: stats.directIoGatewayVolumeQueuedBytesMax,
      directIoGatewayGlobalInflightBytesMax: stats.directIoGatewayGlobalInflightBytesMax,
      directIoGatewayVolumeInflightBytesMax: stats.directIoGatewayVolumeInflightBytesMax,
      directFileSeekMsPerSecond:
        stage_rate(stats, previous_stats, :directFileSeekNs, elapsed_seconds),
      directFileSeekCallsPerSecond:
        counter_rate(
          stats.directFileSeekCalls,
          Map.get(previous_stats, :directFileSeekCalls),
          elapsed_seconds
        ),
      directFileFlushMsPerSecond:
        stage_rate(stats, previous_stats, :directFileFlushNs, elapsed_seconds),
      directFileFlushCallsPerSecond:
        counter_rate(
          stats.directFileFlushCalls,
          Map.get(previous_stats, :directFileFlushCalls),
          elapsed_seconds
        ),
      directFileOpenMsPerSecond:
        stage_rate(stats, previous_stats, :directFileOpenNs, elapsed_seconds),
      directFileCloseMsPerSecond:
        stage_rate(stats, previous_stats, :directFileCloseNs, elapsed_seconds),
      directFileAvioBufferSize: stats.directFileAvioBufferSize,
      directOutputWriteCpuProfileEnabled: stats.directOutputWriteCpuProfileEnabled == true,
      directMuxSingleStreamMsPerSecond: direct_mux_single_stream_ms_per_second,
      directMuxSingleStreamSelfMsPerSecond: direct_mux_single_stream_self_ms_per_second,
      directMuxSingleStreamCpuMsPerSecond: direct_mux_single_stream_cpu_ms_per_second,
      directMuxSingleStreamCpuRatio:
        ratio_from_rates(
          direct_mux_single_stream_cpu_ms_per_second,
          direct_mux_single_stream_ms_per_second
        ),
      directMuxFastMultiStreamMsPerSecond: direct_mux_fast_multi_stream_ms_per_second,
      directMuxFastMultiStreamSelfMsPerSecond: direct_mux_fast_multi_stream_self_ms_per_second,
      directMuxFastMultiStreamCpuMsPerSecond: direct_mux_fast_multi_stream_cpu_ms_per_second,
      directMuxFastMultiStreamCpuRatio:
        ratio_from_rates(
          direct_mux_fast_multi_stream_cpu_ms_per_second,
          direct_mux_fast_multi_stream_ms_per_second
        ),
      directMuxReorderFallbackMsPerSecond: direct_mux_reorder_fallback_ms_per_second,
      directMuxReorderFallbackSelfMsPerSecond: direct_mux_reorder_fallback_self_ms_per_second,
      directMuxReorderFallbackCpuMsPerSecond: direct_mux_reorder_fallback_cpu_ms_per_second,
      directMuxReorderFallbackCpuRatio:
        ratio_from_rates(
          direct_mux_reorder_fallback_cpu_ms_per_second,
          direct_mux_reorder_fallback_ms_per_second
        ),
      directMuxMode: Map.get(stats, :directMuxMode),
      directMp4FragmentMode: Map.get(stats, :directMp4FragmentMode),
      outputMode: Map.get(stats, :outputMode),
      archiveWritesSuppressed: Map.get(stats, :archiveWritesSuppressed) == true,
      archiveTempOnly: Map.get(stats, :archiveTempOnly) == true,
      rtspTransport: Map.get(stats, :rtspTransport),
      lossyInput: Map.get(stats, :lossyInput) == true,
      rtspInputOptions: Map.get(stats, :inputOptions, %{}),
      directReorderFallbacks: Map.get(stats, :directReorderFallbacks),
      directReorderFallbacksPerSecond:
        counter_rate(
          stats.directReorderFallbacks,
          Map.get(previous_stats, :directReorderFallbacks),
          elapsed_seconds
        ),
      directReorderFallbackMaxGapMs: us_to_ms(Map.get(stats, :directReorderFallbackMaxGapUs)),
      directWriteTrailerMsPerSecond:
        stage_rate(stats, previous_stats, :directWriteTrailerNs, elapsed_seconds),
      directVideoTimelineRepairMode: Map.get(stats, :directVideoTimelineRepairMode),
      directVideoTimelineRepairModeSource: Map.get(stats, :directVideoTimelineRepairModeSource),
      directMp4PatchMsPerSecond:
        stage_rate(stats, previous_stats, :directMp4PatchNs, elapsed_seconds),
      directTfdtPatchMsPerSecond:
        stage_rate(stats, previous_stats, :directTfdtPatchNs, elapsed_seconds),
      directVideoTimelinePatchMsPerSecond:
        stage_rate(stats, previous_stats, :directVideoTimelinePatchNs, elapsed_seconds),
      directContinuousTimelinePatchMsPerSecond:
        stage_rate(stats, previous_stats, :directContinuousTimelinePatchNs, elapsed_seconds),
      directMp4MetadataCapturePatchesPerSecond: direct_mp4_metadata_capture_patches_per_second,
      directMp4MetadataCaptureFallbacksPerSecond:
        direct_mp4_metadata_capture_fallbacks_per_second,
      directMp4MetadataCapturePatchBytesPerSecond:
        direct_mp4_metadata_capture_patch_bytes_per_second,
      directVideoTimelineRepairRunsPerSecond:
        counter_rate(
          stats.directVideoTimelineRepairRuns,
          Map.get(previous_stats, :directVideoTimelineRepairRuns),
          elapsed_seconds
        ),
      directVideoTimelineRepairSkippedPerSecond:
        counter_rate(
          stats.directVideoTimelineRepairSkipped,
          Map.get(previous_stats, :directVideoTimelineRepairSkipped),
          elapsed_seconds
        ),
      directVideoTimelineRepairSignalsPerSecond:
        counter_rate(
          stats.directVideoTimelineRepairSignals,
          Map.get(previous_stats, :directVideoTimelineRepairSignals),
          elapsed_seconds
        ),
      directRenameMsPerSecond:
        stage_rate(stats, previous_stats, :directRenameNs, elapsed_seconds),
      inputOpenMs: ns_to_ms(stats.inputOpenNs),
      outputSetupMs: ns_to_ms(stats.outputSetupNs),
      writeHeaderMs: ns_to_ms(stats.writeHeaderNs),
      finishMs: ns_to_ms(stats.finishNs),
      lastPacketUnixMs: stats.lastPacketUnixMs,
      inputIdleMs: input_idle_ms(stats.lastPacketUnixMs, now_unix_ms),
      copyAudio: stats.copyAudio,
      ffmpegUptimeSeconds: sample.ffmpeg_uptime_seconds
    }
    |> Map.merge(primary_video_metadata(stats))
  end

  defp summary_from_streams(samples, streams) do
    totals =
      samples
      |> Enum.reduce(base_summary_totals(), &count_sample(&2, &1))
      |> add_stream_totals(streams)

    stream_stats = stream_stats_from_streams(streams)

    direct_output_write_bucket_deltas =
      aggregate_histogram_deltas(streams, :directOutputWriteDurationBucketDeltas)

    direct_output_write_bucket_bounds =
      histogram_bucket_bounds(streams, :directOutputWriteDurationBucketUpperBoundsNs)

    totals
    |> summary_map()
    |> Map.put(:streamStats, stream_stats)
    |> Map.put(
      :directOutputWriteP95Ms,
      histogram_percentile_ms(
        direct_output_write_bucket_deltas,
        direct_output_write_bucket_bounds,
        0.95
      )
    )
    |> Map.put(:topDirectOutputWriteSlowStreams, top_direct_output_write_slow_streams(streams))
    |> Map.put(:topDirectFileWriteStreams, top_direct_file_write_streams(streams))
  end

  defp summary_from_samples(samples, previous, total_delta, logical_cores, elapsed_seconds) do
    totals =
      Enum.reduce(samples, base_summary_totals(), fn sample, totals ->
        previous_sample = previous_sample(previous, sample.source_id)
        previous_stats = if previous_sample, do: previous_sample.stats, else: %{}
        stats = sample.stats

        cpu_percent =
          cpu_percent(sample.cpu_time_jiffies, previous_sample, total_delta, logical_cores)

        totals
        |> count_sample(sample)
        |> add_total(:totalCpuPercent, cpu_percent)
        |> add_cpu_by_source_kind(sample.source_kind, cpu_percent)
        |> add_total(
          :totalPacketsPerSecond,
          counter_rate(
            stats.packetsTotal,
            Map.get(previous_stats, :packetsTotal),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalInputBytesPerSecond,
          counter_rate(stats.bytesIn, Map.get(previous_stats, :bytesIn), elapsed_seconds)
        )
        |> add_total(
          :totalInputReadMsPerSecond,
          ns_rate(stats.inputReadNs, Map.get(previous_stats, :inputReadNs), elapsed_seconds)
        )
        |> add_total(
          :totalInputReadCpuMsPerSecond,
          stage_rate(stats, previous_stats, :inputReadThreadCpuNs, elapsed_seconds)
        )
        |> add_total(
          :totalInputReadCallsPerSecond,
          counter_rate(
            stats.inputReadCalls,
            Map.get(previous_stats, :inputReadCalls),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalInputReadPacketsPerSecond,
          counter_rate(
            stats.inputReadPackets,
            Map.get(previous_stats, :inputReadPackets),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalInputReadEmptyPerSecond,
          counter_rate(
            stats.inputReadEmpty,
            Map.get(previous_stats, :inputReadEmpty),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalInputReadErrorsPerSecond,
          counter_rate(
            stats.inputReadErrors,
            Map.get(previous_stats, :inputReadErrors),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalInputRecoverableReadErrorsPerSecond,
          counter_rate(
            stats.inputRecoverableReadErrors,
            Map.get(previous_stats, :inputRecoverableReadErrors),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalPacketProcessMsPerSecond,
          stage_rate(stats, previous_stats, :packetProcessNs, elapsed_seconds)
        )
        |> add_total(
          :totalPacketProcessCpuMsPerSecond,
          stage_rate(stats, previous_stats, :packetProcessThreadCpuNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketTimestampFillMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketTimestampFillNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketWebrtcSampleMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketWebrtcSampleNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketTemplateRepairMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketTemplateRepairNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketHeaderReadyCheckMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketHeaderReadyCheckNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketRotateCheckMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketRotateCheckNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketHevcProbeMsPerSecond,
          stage_rate(stats, previous_stats, :directPacketHevcProbeNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectPacketProcessResidualMsPerSecond,
          subtract_rate(
            stage_rate(stats, previous_stats, :packetProcessNs, elapsed_seconds),
            sum_rates([
              stage_rate(stats, previous_stats, :directPacketTimestampFillNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directPacketWebrtcSampleNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directPacketTemplateRepairNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directPacketHeaderReadyCheckNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directPacketRotateCheckNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directPacketHevcProbeNs, elapsed_seconds),
              ns_rate(
                stats.timestampNormalizeNs,
                Map.get(previous_stats, :timestampNormalizeNs),
                elapsed_seconds
              ),
              ns_rate(
                stats.writePacketNs,
                Map.get(previous_stats, :writePacketNs),
                elapsed_seconds
              ),
              stage_rate(stats, previous_stats, :bitstreamFilterNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :audioTranscodeNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directSegmentOpenNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directSegmentCloseNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directOutputOpenNs, elapsed_seconds),
              stage_rate(stats, previous_stats, :directWriteHeaderNs, elapsed_seconds)
            ])
          )
        )
        |> add_total(
          :totalTimestampNormalizeMsPerSecond,
          ns_rate(
            stats.timestampNormalizeNs,
            Map.get(previous_stats, :timestampNormalizeNs),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalWritePacketMsPerSecond,
          ns_rate(stats.writePacketNs, Map.get(previous_stats, :writePacketNs), elapsed_seconds)
        )
        |> add_total(
          :totalBitstreamFilterMsPerSecond,
          stage_rate(stats, previous_stats, :bitstreamFilterNs, elapsed_seconds)
        )
        |> add_total(
          :totalAudioTranscodeMsPerSecond,
          stage_rate(stats, previous_stats, :audioTranscodeNs, elapsed_seconds)
        )
        |> add_total(
          :totalWebrtcBroadcastMsPerSecond,
          stage_rate(stats, previous_stats, :webrtcBroadcastNs, elapsed_seconds)
        )
        |> add_total(
          :totalArchiveTargetRequestsPerSecond,
          counter_rate(
            stats.archiveTargetRequests,
            Map.get(previous_stats, :archiveTargetRequests),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalArchiveTargetLocalRequestsPerSecond,
          counter_rate(
            stats.archiveTargetLocalRequests,
            Map.get(previous_stats, :archiveTargetLocalRequests),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalArchiveTargetWaitMsPerSecond,
          ns_rate(
            stats.archiveTargetWaitNs,
            Map.get(previous_stats, :archiveTargetWaitNs),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalArchiveTargetTimeoutsPerSecond,
          counter_rate(
            stats.archiveTargetTimeouts,
            Map.get(previous_stats, :archiveTargetTimeouts),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalArchiveTargetMkdirMsPerSecond,
          stage_rate(stats, previous_stats, :archiveTargetMkdirNs, elapsed_seconds)
        )
        |> add_total(
          :totalArchiveCommitEventsPerSecond,
          counter_rate(
            stats.archiveCommitEvents,
            Map.get(previous_stats, :archiveCommitEvents),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalArchiveCommitNotifyMsPerSecond,
          stage_rate(stats, previous_stats, :archiveCommitNotifyNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectSegmentOpensPerSecond,
          counter_rate(
            stats.directSegmentOpens,
            Map.get(previous_stats, :directSegmentOpens),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectSegmentOpenMsPerSecond,
          stage_rate(stats, previous_stats, :directSegmentOpenNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputOpenMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputOpenNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectWriteHeaderMsPerSecond,
          stage_rate(stats, previous_stats, :directWriteHeaderNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectSegmentCloseMsPerSecond,
          stage_rate(stats, previous_stats, :directSegmentCloseNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectReorderMsPerSecond,
          stage_rate(stats, previous_stats, :directReorderNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMuxTotalMsPerSecond,
          stage_rate(stats, previous_stats, :directReorderNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMuxSelfMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directReorderNs,
            :directOutputWriteNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteCallsPerSecond,
          counter_rate(
            stats.directOutputWriteCalls,
            Map.get(previous_stats, :directOutputWriteCalls),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteBytesPerSecond,
          counter_rate(
            stats.directOutputWriteBytes,
            Map.get(previous_stats, :directOutputWriteBytes),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteSelfMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteSelfNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteFileMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteFileNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteGatewayWaitMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteGatewayWaitNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteAvioCallbacksPerSecond,
          counter_rate(
            stats.directOutputWriteAvioCallbacks,
            Map.get(previous_stats, :directOutputWriteAvioCallbacks),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteAvioBytesPerSecond,
          counter_rate(
            stats.directOutputWriteAvioBytes,
            Map.get(previous_stats, :directOutputWriteAvioBytes),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteSlowCallsPerSecond,
          counter_rate(
            stats.directOutputWriteSlowCalls,
            Map.get(previous_stats, :directOutputWriteSlowCalls),
            elapsed_seconds
          )
        )
        |> add_histogram_deltas(
          :directOutputWriteDurationBucketDeltas,
          histogram_deltas(
            stats.directOutputWriteDurationBuckets,
            Map.get(previous_stats, :directOutputWriteDurationBuckets)
          )
        )
        |> put_histogram_bounds(
          :directOutputWriteDurationBucketUpperBoundsNs,
          stats.directOutputWriteDurationBucketUpperBoundsNs
        )
        |> add_max(:directOutputWriteMaxMs, ns_to_ms(stats.directOutputWriteMaxNs))
        |> add_total(
          :totalDirectFileWriteMsPerSecond,
          stage_rate(stats, previous_stats, :directFileWriteNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectFileWriteCallsPerSecond,
          counter_rate(
            stats.directFileWriteCalls,
            Map.get(previous_stats, :directFileWriteCalls),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectFileWriteBytesPerSecond,
          counter_rate(
            stats.directFileWriteBytes,
            Map.get(previous_stats, :directFileWriteBytes),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayPermitsPerSecond,
          counter_rate(
            stats.directIoGatewayPermits,
            Map.get(previous_stats, :directIoGatewayPermits),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayWaitMsPerSecond,
          stage_rate(stats, previous_stats, :directIoGatewayWaitNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectIoGatewayWaitsPerSecond,
          counter_rate(
            stats.directIoGatewayWaits,
            Map.get(previous_stats, :directIoGatewayWaits),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayWritePermitsPerSecond,
          counter_rate(
            stats.directIoGatewayWritePermits,
            Map.get(previous_stats, :directIoGatewayWritePermits),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayWriteWaitMsPerSecond,
          stage_rate(stats, previous_stats, :directIoGatewayWriteWaitNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectIoGatewayWriteWaitsPerSecond,
          counter_rate(
            stats.directIoGatewayWriteWaits,
            Map.get(previous_stats, :directIoGatewayWriteWaits),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayCommitPermitsPerSecond,
          counter_rate(
            stats.directIoGatewayCommitPermits,
            Map.get(previous_stats, :directIoGatewayCommitPermits),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectIoGatewayCommitWaitMsPerSecond,
          stage_rate(stats, previous_stats, :directIoGatewayCommitWaitNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectIoGatewayCommitWaitsPerSecond,
          counter_rate(
            stats.directIoGatewayCommitWaits,
            Map.get(previous_stats, :directIoGatewayCommitWaits),
            elapsed_seconds
          )
        )
        |> add_max(
          :directIoGatewayGlobalQueuedBytesMax,
          stats.directIoGatewayGlobalQueuedBytesMax
        )
        |> add_max(
          :directIoGatewayVolumeQueuedBytesMax,
          stats.directIoGatewayVolumeQueuedBytesMax
        )
        |> add_max(
          :directIoGatewayGlobalInflightBytesMax,
          stats.directIoGatewayGlobalInflightBytesMax
        )
        |> add_max(
          :directIoGatewayVolumeInflightBytesMax,
          stats.directIoGatewayVolumeInflightBytesMax
        )
        |> add_total(
          :totalDirectFileSeekMsPerSecond,
          stage_rate(stats, previous_stats, :directFileSeekNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectFileSeekCallsPerSecond,
          counter_rate(
            stats.directFileSeekCalls,
            Map.get(previous_stats, :directFileSeekCalls),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectFileFlushMsPerSecond,
          stage_rate(stats, previous_stats, :directFileFlushNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectFileFlushCallsPerSecond,
          counter_rate(
            stats.directFileFlushCalls,
            Map.get(previous_stats, :directFileFlushCalls),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectFileOpenMsPerSecond,
          stage_rate(stats, previous_stats, :directFileOpenNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectFileCloseMsPerSecond,
          stage_rate(stats, previous_stats, :directFileCloseNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteCpuMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteThreadCpuNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteSingleStreamMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteSingleStreamNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteSingleStreamCpuMsPerSecond,
          stage_rate(
            stats,
            previous_stats,
            :directOutputWriteSingleStreamThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteFastMultiStreamMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteFastMultiStreamNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteFastMultiStreamCpuMsPerSecond,
          stage_rate(
            stats,
            previous_stats,
            :directOutputWriteFastMultiStreamThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectOutputWriteReorderFallbackMsPerSecond,
          stage_rate(stats, previous_stats, :directOutputWriteReorderFallbackNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectOutputWriteReorderFallbackCpuMsPerSecond,
          stage_rate(
            stats,
            previous_stats,
            :directOutputWriteReorderFallbackThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxGuardChecksPerSecond,
          counter_rate(
            stats.directMuxGuardChecks,
            Map.get(previous_stats, :directMuxGuardChecks),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxGuardAdjustmentsPerSecond,
          counter_rate(
            stats.directMuxGuardAdjustments,
            Map.get(previous_stats, :directMuxGuardAdjustments),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxGuardShiftTicksPerSecond,
          counter_rate(
            stats.directMuxGuardShiftTicks,
            Map.get(previous_stats, :directMuxGuardShiftTicks),
            elapsed_seconds
          )
        )
        |> add_max(:directMuxGuardMaxShiftTicks, stats.directMuxGuardMaxShiftTicks)
        |> add_total(
          :totalDirectMuxSingleStreamMsPerSecond,
          stage_rate(stats, previous_stats, :directMuxSingleStreamNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMuxSingleStreamSelfMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxSingleStreamNs,
            :directOutputWriteSingleStreamNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxSingleStreamCpuMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxSingleStreamThreadCpuNs,
            :directOutputWriteSingleStreamThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxFastMultiStreamMsPerSecond,
          stage_rate(stats, previous_stats, :directMuxFastMultiStreamNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMuxFastMultiStreamSelfMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxFastMultiStreamNs,
            :directOutputWriteFastMultiStreamNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxFastMultiStreamCpuMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxFastMultiStreamThreadCpuNs,
            :directOutputWriteFastMultiStreamThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxReorderFallbackMsPerSecond,
          stage_rate(stats, previous_stats, :directMuxReorderFallbackNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMuxReorderFallbackSelfMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxReorderFallbackNs,
            :directOutputWriteReorderFallbackNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectMuxReorderFallbackCpuMsPerSecond,
          stage_self_rate(
            stats,
            previous_stats,
            :directMuxReorderFallbackThreadCpuNs,
            :directOutputWriteReorderFallbackThreadCpuNs,
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectReorderFallbacksPerSecond,
          counter_rate(
            stats.directReorderFallbacks,
            Map.get(previous_stats, :directReorderFallbacks),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectWriteTrailerMsPerSecond,
          stage_rate(stats, previous_stats, :directWriteTrailerNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectMp4PatchMsPerSecond,
          stage_rate(stats, previous_stats, :directMp4PatchNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectTfdtPatchMsPerSecond,
          stage_rate(stats, previous_stats, :directTfdtPatchNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectVideoTimelinePatchMsPerSecond,
          stage_rate(stats, previous_stats, :directVideoTimelinePatchNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectContinuousTimelinePatchMsPerSecond,
          stage_rate(stats, previous_stats, :directContinuousTimelinePatchNs, elapsed_seconds)
        )
        |> add_total(
          :totalDirectVideoTimelineRepairRunsPerSecond,
          counter_rate(
            stats.directVideoTimelineRepairRuns,
            Map.get(previous_stats, :directVideoTimelineRepairRuns),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectVideoTimelineRepairSkippedPerSecond,
          counter_rate(
            stats.directVideoTimelineRepairSkipped,
            Map.get(previous_stats, :directVideoTimelineRepairSkipped),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectVideoTimelineRepairSignalsPerSecond,
          counter_rate(
            stats.directVideoTimelineRepairSignals,
            Map.get(previous_stats, :directVideoTimelineRepairSignals),
            elapsed_seconds
          )
        )
        |> add_total(
          :totalDirectRenameMsPerSecond,
          stage_rate(stats, previous_stats, :directRenameNs, elapsed_seconds)
        )
        |> add_sample_breakdowns(sample, cpu_percent, stats, previous_stats, elapsed_seconds)
        |> add_max(:archiveTargetMaxWaitMs, ns_to_ms(stats.archiveTargetMaxWaitNs))
        |> add_max(
          :directReorderFallbackMaxGapMs,
          us_to_ms(stats.directReorderFallbackMaxGapUs)
        )
      end)

    totals
    |> summary_map()
    |> Map.put(
      :topDirectOutputWriteSlowStreams,
      top_direct_output_write_slow_samples(samples, previous, elapsed_seconds)
    )
    |> Map.put(
      :topDirectFileWriteStreams,
      top_direct_file_write_samples(samples, previous, elapsed_seconds)
    )
  end

  defp summary_map(totals) do
    %{
      runningStreams: totals.runningStreams,
      ffmpegUptimeMinSeconds: uptime_min(totals),
      ffmpegUptimeMaxSeconds: uptime_max(totals),
      ffmpegUptimeAvgSeconds: uptime_avg(totals),
      recentFfmpegStarts1m: totals.recentFfmpegStarts1m,
      recentFfmpegStarts5m: totals.recentFfmpegStarts5m,
      recentFfmpegStarts15m: totals.recentFfmpegStarts15m,
      sampledCpuStreams: totals.sampledCpuStreams,
      nativeThreadStreams: totals.nativeThreadStreams,
      processStreams: totals.processStreams,
      unknownCpuStreams: totals.unknownCpuStreams,
      totalCpuPercent: totals.totalCpuPercent,
      nativeThreadCpuPercent: totals.nativeThreadCpuPercent,
      processCpuPercent: totals.processCpuPercent,
      totalPacketsPerSecond: totals.totalPacketsPerSecond,
      totalInputBytesPerSecond: totals.totalInputBytesPerSecond,
      totalPacketSizeBucketsPerSecond: totals.totalPacketSizeBucketsPerSecond,
      totalAvgInputPacketBytes:
        avg_from_rates(totals.totalInputBytesPerSecond, totals.totalPacketsPerSecond),
      totalInputReadMsPerSecond: totals.totalInputReadMsPerSecond,
      totalInputReadCpuMsPerSecond: totals.totalInputReadCpuMsPerSecond,
      totalInputReadCpuRatio:
        ratio_from_rates(totals.totalInputReadCpuMsPerSecond, totals.totalInputReadMsPerSecond),
      totalInputReadCpuMsPerMegabyte:
        avg_ms_per_megabyte(
          totals.totalInputReadCpuMsPerSecond,
          totals.totalInputBytesPerSecond
        ),
      totalInputReadCallsPerSecond: totals.totalInputReadCallsPerSecond,
      totalInputReadPacketsPerSecond: totals.totalInputReadPacketsPerSecond,
      totalInputReadEmptyPerSecond: totals.totalInputReadEmptyPerSecond,
      totalInputReadErrorsPerSecond: totals.totalInputReadErrorsPerSecond,
      totalInputRecoverableReadErrorsPerSecond: totals.totalInputRecoverableReadErrorsPerSecond,
      totalInputReadCpuMsPerCall:
        avg_from_rates(totals.totalInputReadCpuMsPerSecond, totals.totalInputReadCallsPerSecond),
      totalInputReadPacketsPerCall:
        avg_from_rates(totals.totalInputReadPacketsPerSecond, totals.totalInputReadCallsPerSecond),
      totalInputReadEmptyPerCall:
        avg_from_rates(totals.totalInputReadEmptyPerSecond, totals.totalInputReadCallsPerSecond),
      totalInputReadErrorsPerCall:
        avg_from_rates(totals.totalInputReadErrorsPerSecond, totals.totalInputReadCallsPerSecond),
      totalInputRecoverableReadErrorsPerCall:
        avg_from_rates(
          totals.totalInputRecoverableReadErrorsPerSecond,
          totals.totalInputReadCallsPerSecond
        ),
      totalPacketProcessMsPerSecond: totals.totalPacketProcessMsPerSecond,
      totalPacketProcessCpuMsPerSecond: totals.totalPacketProcessCpuMsPerSecond,
      totalPacketProcessCpuRatio:
        ratio_from_rates(
          totals.totalPacketProcessCpuMsPerSecond,
          totals.totalPacketProcessMsPerSecond
        ),
      totalPacketProcessCpuMsPerMegabyte:
        avg_ms_per_megabyte(
          totals.totalPacketProcessCpuMsPerSecond,
          totals.totalInputBytesPerSecond
        ),
      totalDirectPacketTimestampFillMsPerSecond: totals.totalDirectPacketTimestampFillMsPerSecond,
      totalDirectPacketWebrtcSampleMsPerSecond: totals.totalDirectPacketWebrtcSampleMsPerSecond,
      totalDirectPacketTemplateRepairMsPerSecond:
        totals.totalDirectPacketTemplateRepairMsPerSecond,
      totalDirectPacketHeaderReadyCheckMsPerSecond:
        totals.totalDirectPacketHeaderReadyCheckMsPerSecond,
      totalDirectPacketRotateCheckMsPerSecond: totals.totalDirectPacketRotateCheckMsPerSecond,
      totalDirectPacketHevcProbeMsPerSecond: totals.totalDirectPacketHevcProbeMsPerSecond,
      totalDirectPacketProcessResidualMsPerSecond:
        totals.totalDirectPacketProcessResidualMsPerSecond,
      totalTimestampNormalizeMsPerSecond: totals.totalTimestampNormalizeMsPerSecond,
      totalWritePacketMsPerSecond: totals.totalWritePacketMsPerSecond,
      totalBitstreamFilterMsPerSecond: totals.totalBitstreamFilterMsPerSecond,
      totalAudioTranscodeMsPerSecond: totals.totalAudioTranscodeMsPerSecond,
      totalWebrtcBroadcastMsPerSecond: totals.totalWebrtcBroadcastMsPerSecond,
      totalArchiveTargetRequestsPerSecond: totals.totalArchiveTargetRequestsPerSecond,
      totalArchiveTargetLocalRequestsPerSecond: totals.totalArchiveTargetLocalRequestsPerSecond,
      totalArchiveTargetWaitMsPerSecond: totals.totalArchiveTargetWaitMsPerSecond,
      totalArchiveTargetAvgWaitMs:
        avg_from_rates(
          totals.totalArchiveTargetWaitMsPerSecond,
          totals.totalArchiveTargetRequestsPerSecond
        ),
      totalArchiveTargetTimeoutsPerSecond: totals.totalArchiveTargetTimeoutsPerSecond,
      totalArchiveTargetMkdirMsPerSecond: totals.totalArchiveTargetMkdirMsPerSecond,
      totalArchiveCommitEventsPerSecond: totals.totalArchiveCommitEventsPerSecond,
      totalArchiveCommitNotifyMsPerSecond: totals.totalArchiveCommitNotifyMsPerSecond,
      totalDirectSegmentOpensPerSecond: totals.totalDirectSegmentOpensPerSecond,
      totalDirectSegmentOpenMsPerSecond: totals.totalDirectSegmentOpenMsPerSecond,
      totalDirectOutputOpenMsPerSecond: totals.totalDirectOutputOpenMsPerSecond,
      totalDirectWriteHeaderMsPerSecond: totals.totalDirectWriteHeaderMsPerSecond,
      totalDirectSegmentCloseMsPerSecond: totals.totalDirectSegmentCloseMsPerSecond,
      totalDirectReorderMsPerSecond: totals.totalDirectReorderMsPerSecond,
      totalDirectMuxTotalMsPerSecond: totals.totalDirectMuxTotalMsPerSecond,
      totalDirectMuxSelfMsPerSecond: totals.totalDirectMuxSelfMsPerSecond,
      totalDirectOutputWriteMsPerSecond: totals.totalDirectOutputWriteMsPerSecond,
      totalDirectOutputWriteCallsPerSecond: totals.totalDirectOutputWriteCallsPerSecond,
      totalDirectOutputWriteBytesPerSecond: totals.totalDirectOutputWriteBytesPerSecond,
      totalDirectOutputWriteAvgBytes:
        avg_from_rates(
          totals.totalDirectOutputWriteBytesPerSecond,
          totals.totalDirectOutputWriteCallsPerSecond
        ),
      totalDirectOutputWriteSelfMsPerSecond: totals.totalDirectOutputWriteSelfMsPerSecond,
      totalDirectOutputWriteFileMsPerSecond: totals.totalDirectOutputWriteFileMsPerSecond,
      totalDirectOutputWriteGatewayWaitMsPerSecond:
        totals.totalDirectOutputWriteGatewayWaitMsPerSecond,
      totalDirectOutputWriteAvioCallbacksPerSecond:
        totals.totalDirectOutputWriteAvioCallbacksPerSecond,
      totalDirectOutputWriteAvioBytesPerSecond: totals.totalDirectOutputWriteAvioBytesPerSecond,
      totalDirectOutputWriteAvioAvgBytes:
        avg_from_rates(
          totals.totalDirectOutputWriteAvioBytesPerSecond,
          totals.totalDirectOutputWriteAvioCallbacksPerSecond
        ),
      totalDirectOutputWriteAvioCallbacksPerCall:
        avg_from_rates(
          totals.totalDirectOutputWriteAvioCallbacksPerSecond,
          totals.totalDirectOutputWriteCallsPerSecond
        ),
      totalDirectOutputWriteSlowCallsPerSecond: totals.totalDirectOutputWriteSlowCallsPerSecond,
      directOutputWriteP95Ms:
        Map.get(totals, :directOutputWriteP95Ms) ||
          histogram_percentile_ms(
            Map.get(totals, :directOutputWriteDurationBucketDeltas),
            Map.get(totals, :directOutputWriteDurationBucketUpperBoundsNs),
            0.95
          ),
      directOutputWriteMaxMs: totals.directOutputWriteMaxMs,
      totalDirectFileWriteMsPerSecond: totals.totalDirectFileWriteMsPerSecond,
      totalDirectFileWriteCallsPerSecond: totals.totalDirectFileWriteCallsPerSecond,
      totalDirectFileWriteBytesPerSecond: totals.totalDirectFileWriteBytesPerSecond,
      totalDirectFileWriteAvgBytes:
        avg_from_rates(
          totals.totalDirectFileWriteBytesPerSecond,
          totals.totalDirectFileWriteCallsPerSecond
        ),
      totalDirectIoGatewayPermitsPerSecond: totals.totalDirectIoGatewayPermitsPerSecond,
      totalDirectIoGatewayWaitMsPerSecond: totals.totalDirectIoGatewayWaitMsPerSecond,
      totalDirectIoGatewayWaitsPerSecond: totals.totalDirectIoGatewayWaitsPerSecond,
      totalDirectIoGatewayAvgWaitMs:
        avg_from_rates(
          totals.totalDirectIoGatewayWaitMsPerSecond,
          totals.totalDirectIoGatewayWaitsPerSecond
        ),
      totalDirectIoGatewayWritePermitsPerSecond: totals.totalDirectIoGatewayWritePermitsPerSecond,
      totalDirectIoGatewayWriteWaitMsPerSecond: totals.totalDirectIoGatewayWriteWaitMsPerSecond,
      totalDirectIoGatewayWriteWaitsPerSecond: totals.totalDirectIoGatewayWriteWaitsPerSecond,
      totalDirectIoGatewayWriteAvgWaitMs:
        avg_from_rates(
          totals.totalDirectIoGatewayWriteWaitMsPerSecond,
          totals.totalDirectIoGatewayWriteWaitsPerSecond
        ),
      totalDirectIoGatewayCommitPermitsPerSecond:
        totals.totalDirectIoGatewayCommitPermitsPerSecond,
      totalDirectIoGatewayCommitWaitMsPerSecond: totals.totalDirectIoGatewayCommitWaitMsPerSecond,
      totalDirectIoGatewayCommitWaitsPerSecond: totals.totalDirectIoGatewayCommitWaitsPerSecond,
      totalDirectIoGatewayCommitAvgWaitMs:
        avg_from_rates(
          totals.totalDirectIoGatewayCommitWaitMsPerSecond,
          totals.totalDirectIoGatewayCommitWaitsPerSecond
        ),
      directIoGatewayStreams: totals.directIoGatewayStreams,
      directIoGatewayGlobalQueuedBytesMax: totals.directIoGatewayGlobalQueuedBytesMax,
      directIoGatewayVolumeQueuedBytesMax: totals.directIoGatewayVolumeQueuedBytesMax,
      directIoGatewayGlobalInflightBytesMax: totals.directIoGatewayGlobalInflightBytesMax,
      directIoGatewayVolumeInflightBytesMax: totals.directIoGatewayVolumeInflightBytesMax,
      totalDirectFileSeekMsPerSecond: totals.totalDirectFileSeekMsPerSecond,
      totalDirectFileSeekCallsPerSecond: totals.totalDirectFileSeekCallsPerSecond,
      totalDirectFileFlushMsPerSecond: totals.totalDirectFileFlushMsPerSecond,
      totalDirectFileFlushCallsPerSecond: totals.totalDirectFileFlushCallsPerSecond,
      totalDirectFileOpenMsPerSecond: totals.totalDirectFileOpenMsPerSecond,
      totalDirectFileCloseMsPerSecond: totals.totalDirectFileCloseMsPerSecond,
      totalDirectOutputWriteCpuMsPerSecond: totals.totalDirectOutputWriteCpuMsPerSecond,
      totalDirectOutputWriteCpuRatio:
        ratio_from_rates(
          totals.totalDirectOutputWriteCpuMsPerSecond,
          totals.totalDirectOutputWriteMsPerSecond
        ),
      directOutputWriteCpuProfileStreams: totals.directOutputWriteCpuProfileStreams,
      totalDirectOutputWriteSingleStreamMsPerSecond:
        totals.totalDirectOutputWriteSingleStreamMsPerSecond,
      totalDirectOutputWriteSingleStreamCpuMsPerSecond:
        totals.totalDirectOutputWriteSingleStreamCpuMsPerSecond,
      totalDirectOutputWriteFastMultiStreamMsPerSecond:
        totals.totalDirectOutputWriteFastMultiStreamMsPerSecond,
      totalDirectOutputWriteFastMultiStreamCpuMsPerSecond:
        totals.totalDirectOutputWriteFastMultiStreamCpuMsPerSecond,
      totalDirectOutputWriteReorderFallbackMsPerSecond:
        totals.totalDirectOutputWriteReorderFallbackMsPerSecond,
      totalDirectOutputWriteReorderFallbackCpuMsPerSecond:
        totals.totalDirectOutputWriteReorderFallbackCpuMsPerSecond,
      totalDirectMuxGuardChecksPerSecond: totals.totalDirectMuxGuardChecksPerSecond,
      totalDirectMuxGuardAdjustmentsPerSecond: totals.totalDirectMuxGuardAdjustmentsPerSecond,
      totalDirectMuxGuardAdjustmentRate:
        ratio_from_rates(
          totals.totalDirectMuxGuardAdjustmentsPerSecond,
          totals.totalDirectMuxGuardChecksPerSecond
        ),
      totalDirectMuxGuardShiftTicksPerSecond: totals.totalDirectMuxGuardShiftTicksPerSecond,
      directMuxGuardMaxShiftTicks: totals.directMuxGuardMaxShiftTicks,
      archiveWritesSuppressedStreams: totals.archiveWritesSuppressedStreams,
      archiveTempOnlyStreams: totals.archiveTempOnlyStreams,
      totalDirectMuxSingleStreamMsPerSecond: totals.totalDirectMuxSingleStreamMsPerSecond,
      totalDirectMuxSingleStreamSelfMsPerSecond: totals.totalDirectMuxSingleStreamSelfMsPerSecond,
      totalDirectMuxSingleStreamCpuMsPerSecond: totals.totalDirectMuxSingleStreamCpuMsPerSecond,
      totalDirectMuxSingleStreamCpuRatio:
        ratio_from_rates(
          totals.totalDirectMuxSingleStreamCpuMsPerSecond,
          totals.totalDirectMuxSingleStreamMsPerSecond
        ),
      totalDirectMuxFastMultiStreamMsPerSecond: totals.totalDirectMuxFastMultiStreamMsPerSecond,
      totalDirectMuxFastMultiStreamSelfMsPerSecond:
        totals.totalDirectMuxFastMultiStreamSelfMsPerSecond,
      totalDirectMuxFastMultiStreamCpuMsPerSecond:
        totals.totalDirectMuxFastMultiStreamCpuMsPerSecond,
      totalDirectMuxFastMultiStreamCpuRatio:
        ratio_from_rates(
          totals.totalDirectMuxFastMultiStreamCpuMsPerSecond,
          totals.totalDirectMuxFastMultiStreamMsPerSecond
        ),
      totalDirectMuxReorderFallbackMsPerSecond: totals.totalDirectMuxReorderFallbackMsPerSecond,
      totalDirectMuxReorderFallbackSelfMsPerSecond:
        totals.totalDirectMuxReorderFallbackSelfMsPerSecond,
      totalDirectMuxReorderFallbackCpuMsPerSecond:
        totals.totalDirectMuxReorderFallbackCpuMsPerSecond,
      totalDirectMuxReorderFallbackCpuRatio:
        ratio_from_rates(
          totals.totalDirectMuxReorderFallbackCpuMsPerSecond,
          totals.totalDirectMuxReorderFallbackMsPerSecond
        ),
      directMuxModes: totals.directMuxModes,
      directMp4FragmentModes: totals.directMp4FragmentModes,
      outputModes: totals.outputModes,
      rtspTransports: totals.rtspTransports,
      sourceSchemes: totals.sourceSchemes,
      sourceBreakdown: finalize_breakdown(totals.sourceBreakdown),
      rtspTransportBreakdown: finalize_breakdown(totals.rtspTransportBreakdown),
      videoProfileBreakdown: finalize_breakdown(totals.videoProfileBreakdown),
      outputModeBreakdown: finalize_breakdown(totals.outputModeBreakdown),
      totalDirectReorderFallbacksPerSecond: totals.totalDirectReorderFallbacksPerSecond,
      directReorderFallbackMaxGapMs: totals.directReorderFallbackMaxGapMs,
      totalDirectWriteTrailerMsPerSecond: totals.totalDirectWriteTrailerMsPerSecond,
      totalDirectMp4PatchMsPerSecond: totals.totalDirectMp4PatchMsPerSecond,
      totalDirectTfdtPatchMsPerSecond: totals.totalDirectTfdtPatchMsPerSecond,
      totalDirectVideoTimelinePatchMsPerSecond: totals.totalDirectVideoTimelinePatchMsPerSecond,
      totalDirectContinuousTimelinePatchMsPerSecond:
        totals.totalDirectContinuousTimelinePatchMsPerSecond,
      totalDirectMp4MetadataCapturePatchesPerSecond:
        totals.totalDirectMp4MetadataCapturePatchesPerSecond,
      totalDirectMp4MetadataCaptureFallbacksPerSecond:
        totals.totalDirectMp4MetadataCaptureFallbacksPerSecond,
      totalDirectMp4MetadataCapturePatchBytesPerSecond:
        totals.totalDirectMp4MetadataCapturePatchBytesPerSecond,
      totalDirectVideoTimelineRepairRunsPerSecond:
        totals.totalDirectVideoTimelineRepairRunsPerSecond,
      totalDirectVideoTimelineRepairSkippedPerSecond:
        totals.totalDirectVideoTimelineRepairSkippedPerSecond,
      totalDirectVideoTimelineRepairSignalsPerSecond:
        totals.totalDirectVideoTimelineRepairSignalsPerSecond,
      totalDirectRenameMsPerSecond: totals.totalDirectRenameMsPerSecond,
      archiveTargetMaxWaitMs: totals.archiveTargetMaxWaitMs
    }
  end

  defp add_stream_totals(totals, streams) do
    Enum.reduce(streams, totals, fn stream, totals ->
      totals
      |> add_total(:totalCpuPercent, Map.get(stream, :cpuPercent))
      |> add_cpu_by_source_kind(Map.get(stream, :sourceKind), Map.get(stream, :cpuPercent))
      |> add_total(:totalPacketsPerSecond, Map.get(stream, :packetsPerSecond))
      |> add_total(:totalInputBytesPerSecond, Map.get(stream, :inputBytesPerSecond))
      |> add_total_map(
        :totalPacketSizeBucketsPerSecond,
        Map.get(stream, :packetSizeBucketsPerSecond)
      )
      |> add_total(:totalInputReadMsPerSecond, Map.get(stream, :inputReadMsPerSecond))
      |> add_total(:totalInputReadCpuMsPerSecond, Map.get(stream, :inputReadCpuMsPerSecond))
      |> add_total(:totalInputReadCallsPerSecond, Map.get(stream, :inputReadCallsPerSecond))
      |> add_total(:totalInputReadPacketsPerSecond, Map.get(stream, :inputReadPacketsPerSecond))
      |> add_total(:totalInputReadEmptyPerSecond, Map.get(stream, :inputReadEmptyPerSecond))
      |> add_total(:totalInputReadErrorsPerSecond, Map.get(stream, :inputReadErrorsPerSecond))
      |> add_total(
        :totalInputRecoverableReadErrorsPerSecond,
        Map.get(stream, :inputRecoverableReadErrorsPerSecond)
      )
      |> add_total(:totalPacketProcessMsPerSecond, Map.get(stream, :packetProcessMsPerSecond))
      |> add_total(
        :totalPacketProcessCpuMsPerSecond,
        Map.get(stream, :packetProcessCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketTimestampFillMsPerSecond,
        Map.get(stream, :directPacketTimestampFillMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketWebrtcSampleMsPerSecond,
        Map.get(stream, :directPacketWebrtcSampleMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketTemplateRepairMsPerSecond,
        Map.get(stream, :directPacketTemplateRepairMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketHeaderReadyCheckMsPerSecond,
        Map.get(stream, :directPacketHeaderReadyCheckMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketRotateCheckMsPerSecond,
        Map.get(stream, :directPacketRotateCheckMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketHevcProbeMsPerSecond,
        Map.get(stream, :directPacketHevcProbeMsPerSecond)
      )
      |> add_total(
        :totalDirectPacketProcessResidualMsPerSecond,
        Map.get(stream, :directPacketProcessResidualMsPerSecond)
      )
      |> add_total(
        :totalTimestampNormalizeMsPerSecond,
        Map.get(stream, :timestampNormalizeMsPerSecond)
      )
      |> add_total(:totalWritePacketMsPerSecond, Map.get(stream, :writePacketMsPerSecond))
      |> add_total(:totalBitstreamFilterMsPerSecond, Map.get(stream, :bitstreamFilterMsPerSecond))
      |> add_total(:totalAudioTranscodeMsPerSecond, Map.get(stream, :audioTranscodeMsPerSecond))
      |> add_total(:totalWebrtcBroadcastMsPerSecond, Map.get(stream, :webrtcBroadcastMsPerSecond))
      |> add_total(
        :totalArchiveTargetRequestsPerSecond,
        Map.get(stream, :archiveTargetRequestsPerSecond)
      )
      |> add_total(
        :totalArchiveTargetWaitMsPerSecond,
        Map.get(stream, :archiveTargetWaitMsPerSecond)
      )
      |> add_total(
        :totalArchiveTargetTimeoutsPerSecond,
        Map.get(stream, :archiveTargetTimeoutsPerSecond)
      )
      |> add_total(
        :totalArchiveTargetMkdirMsPerSecond,
        Map.get(stream, :archiveTargetMkdirMsPerSecond)
      )
      |> add_total(
        :totalArchiveCommitEventsPerSecond,
        Map.get(stream, :archiveCommitEventsPerSecond)
      )
      |> add_total(
        :totalArchiveCommitNotifyMsPerSecond,
        Map.get(stream, :archiveCommitNotifyMsPerSecond)
      )
      |> add_total(
        :totalDirectSegmentOpensPerSecond,
        Map.get(stream, :directSegmentOpensPerSecond)
      )
      |> add_total(
        :totalDirectSegmentOpenMsPerSecond,
        Map.get(stream, :directSegmentOpenMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputOpenMsPerSecond,
        Map.get(stream, :directOutputOpenMsPerSecond)
      )
      |> add_total(
        :totalDirectWriteHeaderMsPerSecond,
        Map.get(stream, :directWriteHeaderMsPerSecond)
      )
      |> add_total(
        :totalDirectSegmentCloseMsPerSecond,
        Map.get(stream, :directSegmentCloseMsPerSecond)
      )
      |> add_total(:totalDirectReorderMsPerSecond, Map.get(stream, :directReorderMsPerSecond))
      |> add_total(:totalDirectMuxTotalMsPerSecond, Map.get(stream, :directMuxTotalMsPerSecond))
      |> add_total(:totalDirectMuxSelfMsPerSecond, Map.get(stream, :directMuxSelfMsPerSecond))
      |> add_total(
        :totalDirectOutputWriteMsPerSecond,
        Map.get(stream, :directOutputWriteMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteCallsPerSecond,
        Map.get(stream, :directOutputWriteCallsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteBytesPerSecond,
        Map.get(stream, :directOutputWriteBytesPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteSelfMsPerSecond,
        Map.get(stream, :directOutputWriteSelfMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteFileMsPerSecond,
        Map.get(stream, :directOutputWriteFileMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteGatewayWaitMsPerSecond,
        Map.get(stream, :directOutputWriteGatewayWaitMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteAvioCallbacksPerSecond,
        Map.get(stream, :directOutputWriteAvioCallbacksPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteAvioBytesPerSecond,
        Map.get(stream, :directOutputWriteAvioBytesPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteSlowCallsPerSecond,
        Map.get(stream, :directOutputWriteSlowCallsPerSecond)
      )
      |> add_max(:directOutputWriteMaxMs, Map.get(stream, :directOutputWriteMaxMs))
      |> add_total(:totalDirectFileWriteMsPerSecond, Map.get(stream, :directFileWriteMsPerSecond))
      |> add_total(
        :totalDirectFileWriteCallsPerSecond,
        Map.get(stream, :directFileWriteCallsPerSecond)
      )
      |> add_total(
        :totalDirectFileWriteBytesPerSecond,
        Map.get(stream, :directFileWriteBytesPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayPermitsPerSecond,
        Map.get(stream, :directIoGatewayPermitsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayWaitMsPerSecond,
        Map.get(stream, :directIoGatewayWaitMsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayWaitsPerSecond,
        Map.get(stream, :directIoGatewayWaitsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayWritePermitsPerSecond,
        Map.get(stream, :directIoGatewayWritePermitsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayWriteWaitMsPerSecond,
        Map.get(stream, :directIoGatewayWriteWaitMsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayWriteWaitsPerSecond,
        Map.get(stream, :directIoGatewayWriteWaitsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayCommitPermitsPerSecond,
        Map.get(stream, :directIoGatewayCommitPermitsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayCommitWaitMsPerSecond,
        Map.get(stream, :directIoGatewayCommitWaitMsPerSecond)
      )
      |> add_total(
        :totalDirectIoGatewayCommitWaitsPerSecond,
        Map.get(stream, :directIoGatewayCommitWaitsPerSecond)
      )
      |> add_max(
        :directIoGatewayGlobalQueuedBytesMax,
        Map.get(stream, :directIoGatewayGlobalQueuedBytesMax)
      )
      |> add_max(
        :directIoGatewayVolumeQueuedBytesMax,
        Map.get(stream, :directIoGatewayVolumeQueuedBytesMax)
      )
      |> add_max(
        :directIoGatewayGlobalInflightBytesMax,
        Map.get(stream, :directIoGatewayGlobalInflightBytesMax)
      )
      |> add_max(
        :directIoGatewayVolumeInflightBytesMax,
        Map.get(stream, :directIoGatewayVolumeInflightBytesMax)
      )
      |> add_total(:totalDirectFileSeekMsPerSecond, Map.get(stream, :directFileSeekMsPerSecond))
      |> add_total(
        :totalDirectFileSeekCallsPerSecond,
        Map.get(stream, :directFileSeekCallsPerSecond)
      )
      |> add_total(:totalDirectFileFlushMsPerSecond, Map.get(stream, :directFileFlushMsPerSecond))
      |> add_total(
        :totalDirectFileFlushCallsPerSecond,
        Map.get(stream, :directFileFlushCallsPerSecond)
      )
      |> add_total(:totalDirectFileOpenMsPerSecond, Map.get(stream, :directFileOpenMsPerSecond))
      |> add_total(:totalDirectFileCloseMsPerSecond, Map.get(stream, :directFileCloseMsPerSecond))
      |> add_total(
        :totalDirectOutputWriteCpuMsPerSecond,
        Map.get(stream, :directOutputWriteCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteSingleStreamMsPerSecond,
        Map.get(stream, :directOutputWriteSingleStreamMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteSingleStreamCpuMsPerSecond,
        Map.get(stream, :directOutputWriteSingleStreamCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteFastMultiStreamMsPerSecond,
        Map.get(stream, :directOutputWriteFastMultiStreamMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteFastMultiStreamCpuMsPerSecond,
        Map.get(stream, :directOutputWriteFastMultiStreamCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteReorderFallbackMsPerSecond,
        Map.get(stream, :directOutputWriteReorderFallbackMsPerSecond)
      )
      |> add_total(
        :totalDirectOutputWriteReorderFallbackCpuMsPerSecond,
        Map.get(stream, :directOutputWriteReorderFallbackCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxGuardChecksPerSecond,
        Map.get(stream, :directMuxGuardChecksPerSecond)
      )
      |> add_total(
        :totalDirectMuxGuardAdjustmentsPerSecond,
        Map.get(stream, :directMuxGuardAdjustmentsPerSecond)
      )
      |> add_total(
        :totalDirectMuxGuardShiftTicksPerSecond,
        Map.get(stream, :directMuxGuardShiftTicksPerSecond)
      )
      |> add_max(:directMuxGuardMaxShiftTicks, Map.get(stream, :directMuxGuardMaxShiftTicks))
      |> add_total(
        :totalDirectMuxSingleStreamMsPerSecond,
        Map.get(stream, :directMuxSingleStreamMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxSingleStreamSelfMsPerSecond,
        Map.get(stream, :directMuxSingleStreamSelfMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxSingleStreamCpuMsPerSecond,
        Map.get(stream, :directMuxSingleStreamCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxFastMultiStreamMsPerSecond,
        Map.get(stream, :directMuxFastMultiStreamMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxFastMultiStreamSelfMsPerSecond,
        Map.get(stream, :directMuxFastMultiStreamSelfMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxFastMultiStreamCpuMsPerSecond,
        Map.get(stream, :directMuxFastMultiStreamCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxReorderFallbackMsPerSecond,
        Map.get(stream, :directMuxReorderFallbackMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxReorderFallbackSelfMsPerSecond,
        Map.get(stream, :directMuxReorderFallbackSelfMsPerSecond)
      )
      |> add_total(
        :totalDirectMuxReorderFallbackCpuMsPerSecond,
        Map.get(stream, :directMuxReorderFallbackCpuMsPerSecond)
      )
      |> add_total(
        :totalDirectReorderFallbacksPerSecond,
        Map.get(stream, :directReorderFallbacksPerSecond)
      )
      |> add_total(
        :totalDirectWriteTrailerMsPerSecond,
        Map.get(stream, :directWriteTrailerMsPerSecond)
      )
      |> add_total(:totalDirectMp4PatchMsPerSecond, Map.get(stream, :directMp4PatchMsPerSecond))
      |> add_total(:totalDirectTfdtPatchMsPerSecond, Map.get(stream, :directTfdtPatchMsPerSecond))
      |> add_total(
        :totalDirectVideoTimelinePatchMsPerSecond,
        Map.get(stream, :directVideoTimelinePatchMsPerSecond)
      )
      |> add_total(
        :totalDirectContinuousTimelinePatchMsPerSecond,
        Map.get(stream, :directContinuousTimelinePatchMsPerSecond)
      )
      |> add_total(
        :totalDirectMp4MetadataCapturePatchesPerSecond,
        Map.get(stream, :directMp4MetadataCapturePatchesPerSecond)
      )
      |> add_total(
        :totalDirectMp4MetadataCaptureFallbacksPerSecond,
        Map.get(stream, :directMp4MetadataCaptureFallbacksPerSecond)
      )
      |> add_total(
        :totalDirectMp4MetadataCapturePatchBytesPerSecond,
        Map.get(stream, :directMp4MetadataCapturePatchBytesPerSecond)
      )
      |> add_total(
        :totalDirectVideoTimelineRepairRunsPerSecond,
        Map.get(stream, :directVideoTimelineRepairRunsPerSecond)
      )
      |> add_total(
        :totalDirectVideoTimelineRepairSkippedPerSecond,
        Map.get(stream, :directVideoTimelineRepairSkippedPerSecond)
      )
      |> add_total(
        :totalDirectVideoTimelineRepairSignalsPerSecond,
        Map.get(stream, :directVideoTimelineRepairSignalsPerSecond)
      )
      |> add_total(:totalDirectRenameMsPerSecond, Map.get(stream, :directRenameMsPerSecond))
      |> maybe_increment(
        :archiveWritesSuppressedStreams,
        Map.get(stream, :archiveWritesSuppressed) == true
      )
      |> maybe_increment(:archiveTempOnlyStreams, Map.get(stream, :archiveTempOnly) == true)
      |> add_output_mode(stream)
      |> add_stream_breakdowns(stream)
      |> add_max(:archiveTargetMaxWaitMs, Map.get(stream, :archiveTargetMaxWaitMs))
      |> add_max(:directReorderFallbackMaxGapMs, Map.get(stream, :directReorderFallbackMaxGapMs))
    end)
  end

  defp base_summary_totals do
    %{
      runningStreams: 0,
      ffmpegUptimeCount: 0,
      ffmpegUptimeTotalSeconds: 0,
      ffmpegUptimeMinSeconds: nil,
      ffmpegUptimeMaxSeconds: nil,
      recentFfmpegStarts1m: 0,
      recentFfmpegStarts5m: 0,
      recentFfmpegStarts15m: 0,
      sampledCpuStreams: 0,
      nativeThreadStreams: 0,
      processStreams: 0,
      unknownCpuStreams: 0,
      totalCpuPercent: 0,
      nativeThreadCpuPercent: 0,
      processCpuPercent: 0,
      totalPacketsPerSecond: 0,
      totalInputBytesPerSecond: 0,
      totalPacketSizeBucketsPerSecond: %{},
      totalInputReadMsPerSecond: 0,
      totalInputReadCpuMsPerSecond: 0,
      totalInputReadCallsPerSecond: 0,
      totalInputReadPacketsPerSecond: 0,
      totalInputReadEmptyPerSecond: 0,
      totalInputReadErrorsPerSecond: 0,
      totalInputRecoverableReadErrorsPerSecond: 0,
      totalPacketProcessMsPerSecond: 0,
      totalPacketProcessCpuMsPerSecond: 0,
      totalDirectPacketTimestampFillMsPerSecond: 0,
      totalDirectPacketWebrtcSampleMsPerSecond: 0,
      totalDirectPacketTemplateRepairMsPerSecond: 0,
      totalDirectPacketHeaderReadyCheckMsPerSecond: 0,
      totalDirectPacketRotateCheckMsPerSecond: 0,
      totalDirectPacketHevcProbeMsPerSecond: 0,
      totalDirectPacketProcessResidualMsPerSecond: 0,
      totalTimestampNormalizeMsPerSecond: 0,
      totalWritePacketMsPerSecond: 0,
      totalBitstreamFilterMsPerSecond: 0,
      totalAudioTranscodeMsPerSecond: 0,
      totalWebrtcBroadcastMsPerSecond: 0,
      totalArchiveTargetRequestsPerSecond: 0,
      totalArchiveTargetLocalRequestsPerSecond: 0,
      totalArchiveTargetWaitMsPerSecond: 0,
      totalArchiveTargetTimeoutsPerSecond: 0,
      totalArchiveTargetMkdirMsPerSecond: 0,
      totalArchiveCommitEventsPerSecond: 0,
      totalArchiveCommitNotifyMsPerSecond: 0,
      totalDirectSegmentOpensPerSecond: 0,
      totalDirectSegmentOpenMsPerSecond: 0,
      totalDirectOutputOpenMsPerSecond: 0,
      totalDirectWriteHeaderMsPerSecond: 0,
      totalDirectSegmentCloseMsPerSecond: 0,
      totalDirectReorderMsPerSecond: 0,
      totalDirectMuxTotalMsPerSecond: 0,
      totalDirectMuxSelfMsPerSecond: 0,
      totalDirectOutputWriteMsPerSecond: 0,
      totalDirectOutputWriteCallsPerSecond: 0,
      totalDirectOutputWriteBytesPerSecond: 0,
      totalDirectOutputWriteSelfMsPerSecond: 0,
      totalDirectOutputWriteFileMsPerSecond: 0,
      totalDirectOutputWriteGatewayWaitMsPerSecond: 0,
      totalDirectOutputWriteAvioCallbacksPerSecond: 0,
      totalDirectOutputWriteAvioBytesPerSecond: 0,
      totalDirectOutputWriteSlowCallsPerSecond: 0,
      directOutputWriteMaxMs: 0,
      totalDirectFileWriteMsPerSecond: 0,
      totalDirectFileWriteCallsPerSecond: 0,
      totalDirectFileWriteBytesPerSecond: 0,
      totalDirectIoGatewayPermitsPerSecond: 0,
      totalDirectIoGatewayWaitMsPerSecond: 0,
      totalDirectIoGatewayWaitsPerSecond: 0,
      totalDirectIoGatewayWritePermitsPerSecond: 0,
      totalDirectIoGatewayWriteWaitMsPerSecond: 0,
      totalDirectIoGatewayWriteWaitsPerSecond: 0,
      totalDirectIoGatewayCommitPermitsPerSecond: 0,
      totalDirectIoGatewayCommitWaitMsPerSecond: 0,
      totalDirectIoGatewayCommitWaitsPerSecond: 0,
      directIoGatewayStreams: 0,
      directIoGatewayGlobalQueuedBytesMax: 0,
      directIoGatewayVolumeQueuedBytesMax: 0,
      directIoGatewayGlobalInflightBytesMax: 0,
      directIoGatewayVolumeInflightBytesMax: 0,
      totalDirectFileSeekMsPerSecond: 0,
      totalDirectFileSeekCallsPerSecond: 0,
      totalDirectFileFlushMsPerSecond: 0,
      totalDirectFileFlushCallsPerSecond: 0,
      totalDirectFileOpenMsPerSecond: 0,
      totalDirectFileCloseMsPerSecond: 0,
      totalDirectOutputWriteCpuMsPerSecond: 0,
      directOutputWriteCpuProfileStreams: 0,
      totalDirectOutputWriteSingleStreamMsPerSecond: 0,
      totalDirectOutputWriteSingleStreamCpuMsPerSecond: 0,
      totalDirectOutputWriteFastMultiStreamMsPerSecond: 0,
      totalDirectOutputWriteFastMultiStreamCpuMsPerSecond: 0,
      totalDirectOutputWriteReorderFallbackMsPerSecond: 0,
      totalDirectOutputWriteReorderFallbackCpuMsPerSecond: 0,
      totalDirectMuxGuardChecksPerSecond: 0,
      totalDirectMuxGuardAdjustmentsPerSecond: 0,
      totalDirectMuxGuardShiftTicksPerSecond: 0,
      directMuxGuardMaxShiftTicks: 0,
      totalDirectMuxSingleStreamMsPerSecond: 0,
      totalDirectMuxSingleStreamSelfMsPerSecond: 0,
      totalDirectMuxSingleStreamCpuMsPerSecond: 0,
      totalDirectMuxFastMultiStreamMsPerSecond: 0,
      totalDirectMuxFastMultiStreamSelfMsPerSecond: 0,
      totalDirectMuxFastMultiStreamCpuMsPerSecond: 0,
      totalDirectMuxReorderFallbackMsPerSecond: 0,
      totalDirectMuxReorderFallbackSelfMsPerSecond: 0,
      totalDirectMuxReorderFallbackCpuMsPerSecond: 0,
      directMuxModes: %{},
      directMp4FragmentModes: %{},
      outputModes: %{},
      archiveWritesSuppressedStreams: 0,
      archiveTempOnlyStreams: 0,
      rtspTransports: %{},
      sourceSchemes: %{},
      sourceBreakdown: %{},
      rtspTransportBreakdown: %{},
      videoProfileBreakdown: %{},
      outputModeBreakdown: %{},
      totalDirectReorderFallbacksPerSecond: 0,
      directReorderFallbackMaxGapMs: 0,
      totalDirectWriteTrailerMsPerSecond: 0,
      totalDirectMp4PatchMsPerSecond: 0,
      totalDirectTfdtPatchMsPerSecond: 0,
      totalDirectVideoTimelinePatchMsPerSecond: 0,
      totalDirectContinuousTimelinePatchMsPerSecond: 0,
      totalDirectMp4MetadataCapturePatchesPerSecond: 0,
      totalDirectMp4MetadataCaptureFallbacksPerSecond: 0,
      totalDirectMp4MetadataCapturePatchBytesPerSecond: 0,
      totalDirectVideoTimelineRepairRunsPerSecond: 0,
      totalDirectVideoTimelineRepairSkippedPerSecond: 0,
      totalDirectVideoTimelineRepairSignalsPerSecond: 0,
      totalDirectRenameMsPerSecond: 0,
      archiveTargetMaxWaitMs: 0
    }
  end

  defp count_sample(totals, sample) do
    totals
    |> increment(:runningStreams)
    |> maybe_increment(:sampledCpuStreams, is_integer(sample.cpu_time_jiffies))
    |> maybe_increment(:nativeThreadStreams, sample.source_kind == "native_thread")
    |> maybe_increment(:processStreams, sample.source_kind == "process")
    |> maybe_increment(:unknownCpuStreams, is_nil(sample.cpu_time_jiffies))
    |> maybe_increment(
      :directOutputWriteCpuProfileStreams,
      sample.stats.directOutputWriteCpuProfileEnabled == true
    )
    |> maybe_increment(
      :archiveWritesSuppressedStreams,
      sample.stats.archiveWritesSuppressed == true
    )
    |> maybe_increment(:archiveTempOnlyStreams, sample.stats.archiveTempOnly == true)
    |> maybe_increment(:directIoGatewayStreams, sample.stats.directIoGatewayEnabled == true)
    |> add_direct_mux_mode(sample)
    |> add_direct_mp4_fragment_mode(sample)
    |> add_output_mode(sample)
    |> add_rtsp_transport(sample)
    |> add_source_scheme(sample)
    |> add_ffmpeg_uptime(sample.ffmpeg_uptime_seconds)
  end

  defp add_ffmpeg_uptime(totals, uptime_seconds)
       when is_number(uptime_seconds) and uptime_seconds >= 0 do
    totals
    |> Map.update!(:ffmpegUptimeCount, &(&1 + 1))
    |> Map.update!(:ffmpegUptimeTotalSeconds, &(&1 + uptime_seconds))
    |> Map.update!(:ffmpegUptimeMinSeconds, fn
      nil -> uptime_seconds
      current -> min(current, uptime_seconds)
    end)
    |> Map.update!(:ffmpegUptimeMaxSeconds, fn
      nil -> uptime_seconds
      current -> max(current, uptime_seconds)
    end)
    |> maybe_increment(:recentFfmpegStarts1m, uptime_seconds < 60)
    |> maybe_increment(:recentFfmpegStarts5m, uptime_seconds < 300)
    |> maybe_increment(:recentFfmpegStarts15m, uptime_seconds < 900)
  end

  defp add_ffmpeg_uptime(totals, _uptime_seconds), do: totals

  defp add_cpu_by_source_kind(totals, "native_thread", cpu_percent),
    do: add_total(totals, :nativeThreadCpuPercent, cpu_percent)

  defp add_cpu_by_source_kind(totals, "process", cpu_percent),
    do: add_total(totals, :processCpuPercent, cpu_percent)

  defp add_cpu_by_source_kind(totals, _source_kind, _cpu_percent), do: totals

  defp increment(totals, key), do: Map.update!(totals, key, &(&1 + 1))

  defp maybe_increment(totals, key, true), do: increment(totals, key)
  defp maybe_increment(totals, _key, _condition), do: totals

  defp add_total(totals, key, value) when is_number(value),
    do: Map.update!(totals, key, &(&1 + value))

  defp add_total(totals, _key, _value), do: totals

  defp add_total_map(totals, key, values) when is_map(values) do
    Map.update!(totals, key, fn current ->
      Enum.reduce(values, current || %{}, fn
        {bucket, value}, acc when is_binary(bucket) and is_number(value) ->
          Map.update(acc, bucket, value, &(&1 + value))

        _entry, acc ->
          acc
      end)
    end)
  end

  defp add_total_map(totals, _key, _values), do: totals

  defp add_max(totals, key, value) when is_number(value),
    do: Map.update!(totals, key, &max(&1, value))

  defp add_max(totals, _key, _value), do: totals

  defp add_histogram_deltas(totals, key, values) when is_list(values) do
    Map.update(totals, key, values, &sum_histogram_deltas(values, &1))
  end

  defp add_histogram_deltas(totals, _key, _values), do: totals

  defp put_histogram_bounds(totals, key, bounds) when is_list(bounds) and bounds != [] do
    Map.put_new(totals, key, bounds)
  end

  defp put_histogram_bounds(totals, _key, _bounds), do: totals

  defp uptime_min(%{ffmpegUptimeMinSeconds: value}) when is_number(value), do: value
  defp uptime_min(_totals), do: nil

  defp uptime_max(%{ffmpegUptimeMaxSeconds: value}) when is_number(value), do: value
  defp uptime_max(_totals), do: nil

  defp uptime_avg(%{ffmpegUptimeCount: count, ffmpegUptimeTotalSeconds: total})
       when is_integer(count) and count > 0 and is_number(total),
       do: total / count

  defp uptime_avg(_totals), do: nil

  defp stream_stats_from_streams(streams) when is_list(streams) do
    %{
      cpuPercent: metric_stats(streams, :cpuPercent),
      packetsPerSecond: metric_stats(streams, :packetsPerSecond),
      inputBytesPerSecond: metric_stats(streams, :inputBytesPerSecond),
      avgInputPacketBytes: metric_stats(streams, :avgInputPacketBytes),
      inputReadMsPerSecond: metric_stats(streams, :inputReadMsPerSecond),
      inputReadCpuMsPerSecond: metric_stats(streams, :inputReadCpuMsPerSecond),
      inputReadCpuMsPerPacket: metric_stats(streams, :inputReadCpuMsPerPacket),
      inputReadCpuMsPerMegabyte: metric_stats(streams, :inputReadCpuMsPerMegabyte),
      inputReadCallsPerSecond: metric_stats(streams, :inputReadCallsPerSecond),
      inputReadPacketsPerSecond: metric_stats(streams, :inputReadPacketsPerSecond),
      inputReadEmptyPerSecond: metric_stats(streams, :inputReadEmptyPerSecond),
      inputReadErrorsPerSecond: metric_stats(streams, :inputReadErrorsPerSecond),
      inputRecoverableReadErrorsPerSecond:
        metric_stats(streams, :inputRecoverableReadErrorsPerSecond),
      inputReadCpuMsPerCall: metric_stats(streams, :inputReadCpuMsPerCall),
      inputReadPacketsPerCall: metric_stats(streams, :inputReadPacketsPerCall),
      inputReadEmptyPerCall: metric_stats(streams, :inputReadEmptyPerCall),
      inputReadErrorsPerCall: metric_stats(streams, :inputReadErrorsPerCall),
      inputRecoverableReadErrorsPerCall:
        metric_stats(streams, :inputRecoverableReadErrorsPerCall),
      packetProcessMsPerSecond: metric_stats(streams, :packetProcessMsPerSecond),
      packetProcessCpuMsPerSecond: metric_stats(streams, :packetProcessCpuMsPerSecond),
      packetProcessCpuMsPerPacket: metric_stats(streams, :packetProcessCpuMsPerPacket),
      packetProcessCpuMsPerMegabyte: metric_stats(streams, :packetProcessCpuMsPerMegabyte),
      directPacketTimestampFillMsPerSecond:
        metric_stats(streams, :directPacketTimestampFillMsPerSecond),
      directPacketWebrtcSampleMsPerSecond:
        metric_stats(streams, :directPacketWebrtcSampleMsPerSecond),
      directPacketTemplateRepairMsPerSecond:
        metric_stats(streams, :directPacketTemplateRepairMsPerSecond),
      directPacketHeaderReadyCheckMsPerSecond:
        metric_stats(streams, :directPacketHeaderReadyCheckMsPerSecond),
      directPacketRotateCheckMsPerSecond:
        metric_stats(streams, :directPacketRotateCheckMsPerSecond),
      directPacketHevcProbeMsPerSecond: metric_stats(streams, :directPacketHevcProbeMsPerSecond),
      directPacketProcessResidualMsPerSecond:
        metric_stats(streams, :directPacketProcessResidualMsPerSecond),
      archiveTargetWaitMsPerSecond: metric_stats(streams, :archiveTargetWaitMsPerSecond),
      directSegmentMsPerSecond:
        metric_stats(streams, [:directSegmentOpenMsPerSecond, :directSegmentCloseMsPerSecond]),
      directOutputWriteBytesPerSecond: metric_stats(streams, :directOutputWriteBytesPerSecond),
      directOutputWriteCallsPerSecond: metric_stats(streams, :directOutputWriteCallsPerSecond),
      directOutputWriteAvgBytes: metric_stats(streams, :directOutputWriteAvgBytes),
      directOutputWriteCpuMsPerSecond: metric_stats(streams, :directOutputWriteCpuMsPerSecond),
      directOutputWriteCpuRatio: metric_stats(streams, :directOutputWriteCpuRatio),
      directOutputWriteCpuMsPerPacket: metric_stats(streams, :directOutputWriteCpuMsPerPacket),
      directOutputWriteSelfMsPerSecond: metric_stats(streams, :directOutputWriteSelfMsPerSecond),
      directOutputWriteFileMsPerSecond: metric_stats(streams, :directOutputWriteFileMsPerSecond),
      directOutputWriteGatewayWaitMsPerSecond:
        metric_stats(streams, :directOutputWriteGatewayWaitMsPerSecond),
      directOutputWriteAvioCallbacksPerSecond:
        metric_stats(streams, :directOutputWriteAvioCallbacksPerSecond),
      directOutputWriteAvioBytesPerSecond:
        metric_stats(streams, :directOutputWriteAvioBytesPerSecond),
      directOutputWriteAvioAvgBytes: metric_stats(streams, :directOutputWriteAvioAvgBytes),
      directOutputWriteAvioCallbacksPerCall:
        metric_stats(streams, :directOutputWriteAvioCallbacksPerCall),
      directOutputWriteSlowCallsPerSecond:
        metric_stats(streams, :directOutputWriteSlowCallsPerSecond),
      directOutputWriteP95Ms: metric_stats(streams, :directOutputWriteP95Ms),
      directOutputWriteMaxMs: metric_stats(streams, :directOutputWriteMaxMs),
      directMuxGuardChecksPerSecond: metric_stats(streams, :directMuxGuardChecksPerSecond),
      directMuxGuardAdjustmentsPerSecond:
        metric_stats(streams, :directMuxGuardAdjustmentsPerSecond),
      directMuxGuardAdjustmentRate: metric_stats(streams, :directMuxGuardAdjustmentRate),
      directMuxGuardShiftTicksPerSecond:
        metric_stats(streams, :directMuxGuardShiftTicksPerSecond),
      directMuxGuardMaxShiftTicks: metric_stats(streams, :directMuxGuardMaxShiftTicks),
      directMuxSelfMsPerSecond: metric_stats(streams, :directMuxSelfMsPerSecond),
      directFileWriteMsPerSecond: metric_stats(streams, :directFileWriteMsPerSecond),
      directFileWriteBytesPerSecond: metric_stats(streams, :directFileWriteBytesPerSecond),
      directFileWriteCallsPerSecond: metric_stats(streams, :directFileWriteCallsPerSecond),
      directFileWriteAvgBytes: metric_stats(streams, :directFileWriteAvgBytes),
      directIoGatewayWaitMsPerSecond: metric_stats(streams, :directIoGatewayWaitMsPerSecond),
      directIoGatewayWaitsPerSecond: metric_stats(streams, :directIoGatewayWaitsPerSecond),
      directIoGatewayAvgWaitMs: metric_stats(streams, :directIoGatewayAvgWaitMs),
      directIoGatewayGlobalQueuedBytesMax:
        metric_stats(streams, :directIoGatewayGlobalQueuedBytesMax),
      directIoGatewayVolumeQueuedBytesMax:
        metric_stats(streams, :directIoGatewayVolumeQueuedBytesMax),
      directIoGatewayGlobalInflightBytesMax:
        metric_stats(streams, :directIoGatewayGlobalInflightBytesMax),
      directIoGatewayVolumeInflightBytesMax:
        metric_stats(streams, :directIoGatewayVolumeInflightBytesMax),
      directFileSeekCallsPerSecond: metric_stats(streams, :directFileSeekCallsPerSecond),
      directFileFlushCallsPerSecond: metric_stats(streams, :directFileFlushCallsPerSecond),
      directFileAvioBufferSize: metric_stats(streams, :directFileAvioBufferSize),
      directMuxSingleStreamCpuMsPerSecond:
        metric_stats(streams, :directMuxSingleStreamCpuMsPerSecond),
      directMuxSingleStreamSelfMsPerSecond:
        metric_stats(streams, :directMuxSingleStreamSelfMsPerSecond),
      directMuxFastMultiStreamCpuMsPerSecond:
        metric_stats(streams, :directMuxFastMultiStreamCpuMsPerSecond),
      directMuxFastMultiStreamSelfMsPerSecond:
        metric_stats(streams, :directMuxFastMultiStreamSelfMsPerSecond),
      directMuxReorderFallbackCpuMsPerSecond:
        metric_stats(streams, :directMuxReorderFallbackCpuMsPerSecond),
      directMuxReorderFallbackSelfMsPerSecond:
        metric_stats(streams, :directMuxReorderFallbackSelfMsPerSecond),
      inputIdleMs: metric_stats(streams, :inputIdleMs),
      ffmpegUptimeSeconds: metric_stats(streams, :ffmpegUptimeSeconds)
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp stream_stats_from_streams(_streams), do: %{}

  defp metric_stats(streams, metric) do
    values =
      streams
      |> Enum.map(&metric_value(&1, metric))
      |> Enum.filter(&is_number/1)

    case values do
      [] ->
        nil

      values ->
        count = length(values)
        total = Enum.sum(values)
        sorted = Enum.sort(values)

        %{
          count: count,
          avg: total / count,
          min: hd(sorted),
          max: List.last(sorted),
          p95: percentile(sorted, 0.95)
        }
    end
  end

  defp percentile([], _percentile), do: nil

  defp percentile(sorted_values, percentile)
       when is_list(sorted_values) and is_number(percentile) do
    count = length(sorted_values)
    index = max(0, min(count - 1, ceil(count * percentile) - 1))
    Enum.at(sorted_values, index)
  end

  defp metric_value(stream, keys) when is_list(keys) do
    {total, count} =
      Enum.reduce(keys, {0, 0}, fn key, {total, count} ->
        case Map.get(stream, key) do
          value when is_number(value) -> {total + value, count + 1}
          _other -> {total, count}
        end
      end)

    if count > 0, do: total, else: nil
  end

  defp metric_value(stream, key), do: Map.get(stream, key)

  defp histogram_deltas(current, previous) when is_list(current) do
    previous = if is_list(previous), do: previous, else: []

    current
    |> Enum.with_index()
    |> Enum.map(fn {value, index} ->
      previous_value = Enum.at(previous, index, 0)

      cond do
        not is_number(value) ->
          0

        not is_number(previous_value) or value < previous_value ->
          value

        true ->
          value - previous_value
      end
    end)
  end

  defp histogram_deltas(_current, _previous), do: []

  defp aggregate_histogram_deltas(streams, key) when is_list(streams) do
    streams
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_list/1)
    |> Enum.reduce([], &sum_histogram_deltas/2)
  end

  defp aggregate_histogram_deltas(_streams, _key), do: []

  defp sum_histogram_deltas(values, acc) do
    max_size = max(length(values), length(acc))

    if max_size > 0 do
      Enum.map(0..(max_size - 1), fn index ->
        number_or_zero(Enum.at(acc, index)) + number_or_zero(Enum.at(values, index))
      end)
    else
      []
    end
  end

  defp histogram_bucket_bounds(streams, key) when is_list(streams) do
    streams
    |> Enum.find_value(fn stream ->
      case Map.get(stream, key) do
        bounds when is_list(bounds) and bounds != [] -> bounds
        _other -> nil
      end
    end)
    |> case do
      bounds when is_list(bounds) -> bounds
      _other -> []
    end
  end

  defp histogram_bucket_bounds(_streams, _key), do: []

  defp histogram_percentile_ms(bucket_counts, bucket_upper_bounds_ns, percentile)
       when is_list(bucket_counts) and is_list(bucket_upper_bounds_ns) and is_number(percentile) do
    total = Enum.reduce(bucket_counts, 0, &(number_or_zero(&1) + &2))

    if total > 0 do
      target = max(1, ceil(total * percentile))

      bucket_counts
      |> Enum.with_index()
      |> Enum.reduce_while(0, fn {count, index}, seen ->
        seen = seen + number_or_zero(count)

        if seen >= target do
          {:halt, ns_to_ms(Enum.at(bucket_upper_bounds_ns, index, 0))}
        else
          {:cont, seen}
        end
      end)
    end
  end

  defp histogram_percentile_ms(_bucket_counts, _bucket_upper_bounds_ns, _percentile), do: nil

  defp top_direct_output_write_slow_streams(streams) when is_list(streams) do
    streams
    |> Enum.map(&direct_output_write_slow_stream/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sort_by(fn entry ->
      {
        -number_for_sort(Map.get(entry, :slowCallsPerSecond)),
        -number_for_sort(Map.get(entry, :p95Ms)),
        -number_for_sort(Map.get(entry, :maxMs)),
        -number_for_sort(Map.get(entry, :writeMsPerSecond))
      }
    end)
    |> Enum.take(5)
  end

  defp top_direct_output_write_slow_streams(_streams), do: []

  defp top_direct_file_write_streams(streams) when is_list(streams) do
    streams
    |> Enum.map(&direct_file_write_stream/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sort_by(fn entry ->
      {
        -number_for_sort(Map.get(entry, :fileMsPerSecond)),
        -number_for_sort(Map.get(entry, :fileCallsPerSecond)),
        -number_for_sort(Map.get(entry, :fileBytesPerSecond))
      }
    end)
    |> Enum.take(5)
  end

  defp top_direct_file_write_streams(_streams), do: []

  defp top_direct_output_write_slow_samples(samples, previous, elapsed_seconds)
       when is_list(samples) do
    samples
    |> Enum.map(fn sample ->
      previous_sample = previous_sample(previous, sample.source_id)
      previous_stats = if previous_sample, do: previous_sample.stats, else: %{}
      stats = sample.stats

      duration_bucket_deltas =
        histogram_deltas(
          stats.directOutputWriteDurationBuckets,
          Map.get(previous_stats, :directOutputWriteDurationBuckets)
        )

      %{
        name: sample.name,
        sourceKind: sample.source_kind,
        outputMode: stats.outputMode,
        directOutputWriteSlowCallsPerSecond:
          counter_rate(
            stats.directOutputWriteSlowCalls,
            Map.get(previous_stats, :directOutputWriteSlowCalls),
            elapsed_seconds
          ),
        directOutputWriteP95Ms:
          histogram_percentile_ms(
            duration_bucket_deltas,
            stats.directOutputWriteDurationBucketUpperBoundsNs,
            0.95
          ),
        directOutputWriteMaxMs: ns_to_ms(stats.directOutputWriteMaxNs),
        directOutputWriteMsPerSecond:
          stage_rate(stats, previous_stats, :directOutputWriteNs, elapsed_seconds),
        directOutputWriteSelfMsPerSecond:
          stage_rate(stats, previous_stats, :directOutputWriteSelfNs, elapsed_seconds),
        directOutputWriteFileMsPerSecond:
          stage_rate(stats, previous_stats, :directOutputWriteFileNs, elapsed_seconds),
        directOutputWriteGatewayWaitMsPerSecond:
          stage_rate(stats, previous_stats, :directOutputWriteGatewayWaitNs, elapsed_seconds),
        directOutputWriteAvioCallbacksPerSecond:
          counter_rate(
            stats.directOutputWriteAvioCallbacks,
            Map.get(previous_stats, :directOutputWriteAvioCallbacks),
            elapsed_seconds
          ),
        directOutputWriteAvioAvgBytes:
          avg_delta(
            stats.directOutputWriteAvioBytes,
            Map.get(previous_stats, :directOutputWriteAvioBytes),
            stats.directOutputWriteAvioCallbacks,
            Map.get(previous_stats, :directOutputWriteAvioCallbacks)
          )
      }
    end)
    |> top_direct_output_write_slow_streams()
  end

  defp top_direct_output_write_slow_samples(_samples, _previous, _elapsed_seconds), do: []

  defp top_direct_file_write_samples(samples, previous, elapsed_seconds)
       when is_list(samples) do
    samples
    |> Enum.map(fn sample ->
      previous_sample = previous_sample(previous, sample.source_id)
      previous_stats = if previous_sample, do: previous_sample.stats, else: %{}
      stats = sample.stats

      %{
        name: sample.name,
        sourceKind: sample.source_kind,
        outputMode: stats.outputMode,
        directFileWriteMsPerSecond:
          stage_rate(stats, previous_stats, :directFileWriteNs, elapsed_seconds),
        directFileWriteCallsPerSecond:
          counter_rate(
            stats.directFileWriteCalls,
            Map.get(previous_stats, :directFileWriteCalls),
            elapsed_seconds
          ),
        directFileWriteBytesPerSecond:
          counter_rate(
            stats.directFileWriteBytes,
            Map.get(previous_stats, :directFileWriteBytes),
            elapsed_seconds
          )
      }
    end)
    |> top_direct_file_write_streams()
  end

  defp top_direct_file_write_samples(_samples, _previous, _elapsed_seconds), do: []

  defp direct_output_write_slow_stream(stream) when is_map(stream) do
    slow_calls = number_or_zero(Map.get(stream, :directOutputWriteSlowCallsPerSecond))
    max_ms = number_or_zero(Map.get(stream, :directOutputWriteMaxMs))
    p95_ms = number_or_zero(Map.get(stream, :directOutputWriteP95Ms))
    write_ms = number_or_zero(Map.get(stream, :directOutputWriteMsPerSecond))

    if slow_calls > 0 or p95_ms > 0 or max_ms > 0 or write_ms > 0 do
      %{
        name: Map.get(stream, :name),
        sourceKind: Map.get(stream, :sourceKind),
        outputMode: Map.get(stream, :outputMode),
        slowCallsPerSecond: slow_calls,
        p95Ms: p95_ms,
        maxMs: max_ms,
        writeMsPerSecond: write_ms,
        selfMsPerSecond: Map.get(stream, :directOutputWriteSelfMsPerSecond),
        fileMsPerSecond: Map.get(stream, :directOutputWriteFileMsPerSecond),
        gatewayWaitMsPerSecond: Map.get(stream, :directOutputWriteGatewayWaitMsPerSecond),
        avioCallbacksPerSecond: Map.get(stream, :directOutputWriteAvioCallbacksPerSecond),
        avioAvgBytes: Map.get(stream, :directOutputWriteAvioAvgBytes)
      }
    end
  end

  defp direct_output_write_slow_stream(_stream), do: nil

  defp direct_file_write_stream(stream) when is_map(stream) do
    file_ms = number_or_zero(Map.get(stream, :directFileWriteMsPerSecond))
    calls = number_or_zero(Map.get(stream, :directFileWriteCallsPerSecond))
    bytes = number_or_zero(Map.get(stream, :directFileWriteBytesPerSecond))

    if file_ms > 0 or calls > 0 or bytes > 0 do
      %{
        name: Map.get(stream, :name),
        sourceKind: Map.get(stream, :sourceKind),
        outputMode: Map.get(stream, :outputMode),
        fileMsPerSecond: file_ms,
        fileCallsPerSecond: calls,
        fileBytesPerSecond: bytes,
        fileAvgBytes: avg_from_rates(bytes, calls)
      }
    end
  end

  defp direct_file_write_stream(_stream), do: nil

  defp number_for_sort(value) when is_number(value), do: value
  defp number_for_sort(_value), do: 0

  defp number_or_zero(value) when is_number(value), do: value
  defp number_or_zero(_value), do: 0

  defp add_direct_mux_mode(totals, %{stats: %{directMuxMode: mode}}) do
    case normalize_direct_mux_mode(mode) do
      nil ->
        totals

      mode ->
        Map.update!(totals, :directMuxModes, fn modes ->
          Map.update(modes, mode, 1, &(&1 + 1))
        end)
    end
  end

  defp add_direct_mux_mode(totals, _sample), do: totals

  defp add_direct_mp4_fragment_mode(totals, %{stats: %{directMp4FragmentMode: mode}}) do
    case normalize_direct_mux_mode(mode) do
      nil ->
        totals

      mode ->
        Map.update!(totals, :directMp4FragmentModes, fn modes ->
          Map.update(modes, mode, 1, &(&1 + 1))
        end)
    end
  end

  defp add_direct_mp4_fragment_mode(totals, _sample), do: totals

  defp add_output_mode(totals, %{stats: %{outputMode: mode}}) do
    add_output_mode(totals, %{outputMode: mode})
  end

  defp add_output_mode(totals, %{outputMode: mode}) when is_binary(mode) and mode != "" do
    Map.update!(totals, :outputModes, fn modes ->
      Map.update(modes, mode, 1, &(&1 + 1))
    end)
  end

  defp add_output_mode(totals, _sample), do: totals

  defp add_rtsp_transport(totals, %{stats: %{rtspTransport: transport}})
       when transport in ["tcp", "udp"] do
    Map.update!(totals, :rtspTransports, fn transports ->
      Map.update(transports, transport, 1, &(&1 + 1))
    end)
  end

  defp add_rtsp_transport(totals, _sample), do: totals

  defp add_source_scheme(totals, %{source_scheme: scheme}) when is_binary(scheme) do
    Map.update!(totals, :sourceSchemes, fn schemes ->
      Map.update(schemes, scheme, 1, &(&1 + 1))
    end)
  end

  defp add_source_scheme(totals, _sample), do: totals

  defp add_stream_breakdowns(totals, stream) when is_map(stream) do
    metrics = breakdown_metrics_from_stream(stream)

    totals
    |> add_breakdown(:sourceBreakdown, Map.get(stream, :sourceScheme), metrics)
    |> add_breakdown(:rtspTransportBreakdown, Map.get(stream, :rtspTransport), metrics)
    |> add_breakdown(:videoProfileBreakdown, video_profile_key(stream), metrics)
    |> add_breakdown(:outputModeBreakdown, Map.get(stream, :outputMode), metrics)
  end

  defp add_sample_breakdowns(totals, sample, cpu_percent, stats, previous_stats, elapsed_seconds) do
    video_metadata = primary_video_metadata(stats)

    direct_output_write_ms =
      stage_rate(stats, previous_stats, :directOutputWriteNs, elapsed_seconds)

    direct_mux_total_ms =
      stage_rate(stats, previous_stats, :directMuxTotalNs, elapsed_seconds) ||
        stage_rate(stats, previous_stats, :directReorderNs, elapsed_seconds)

    direct_mux_self_ms =
      stage_rate(stats, previous_stats, :directMuxSelfNs, elapsed_seconds) ||
        subtract_rate(direct_mux_total_ms, direct_output_write_ms)

    metrics = %{
      cpuPercent: cpu_percent,
      packetsPerSecond:
        counter_rate(stats.packetsTotal, Map.get(previous_stats, :packetsTotal), elapsed_seconds),
      inputBytesPerSecond:
        counter_rate(stats.bytesIn, Map.get(previous_stats, :bytesIn), elapsed_seconds),
      inputReadMsPerSecond:
        ns_rate(stats.inputReadNs, Map.get(previous_stats, :inputReadNs), elapsed_seconds),
      inputReadCpuMsPerSecond:
        stage_rate(stats, previous_stats, :inputReadThreadCpuNs, elapsed_seconds),
      inputReadCallsPerSecond:
        counter_rate(
          stats.inputReadCalls,
          Map.get(previous_stats, :inputReadCalls),
          elapsed_seconds
        ),
      inputReadPacketsPerSecond:
        counter_rate(
          stats.inputReadPackets,
          Map.get(previous_stats, :inputReadPackets),
          elapsed_seconds
        ),
      inputReadEmptyPerSecond:
        counter_rate(
          stats.inputReadEmpty,
          Map.get(previous_stats, :inputReadEmpty),
          elapsed_seconds
        ),
      inputReadErrorsPerSecond:
        counter_rate(
          stats.inputReadErrors,
          Map.get(previous_stats, :inputReadErrors),
          elapsed_seconds
        ),
      inputRecoverableReadErrorsPerSecond:
        counter_rate(
          stats.inputRecoverableReadErrors,
          Map.get(previous_stats, :inputRecoverableReadErrors),
          elapsed_seconds
        ),
      packetProcessCpuMsPerSecond:
        stage_rate(stats, previous_stats, :packetProcessThreadCpuNs, elapsed_seconds),
      directOutputWriteCpuMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputWriteThreadCpuNs, elapsed_seconds),
      directOutputWriteBytesPerSecond:
        counter_rate(
          stats.directOutputWriteBytes,
          Map.get(previous_stats, :directOutputWriteBytes),
          elapsed_seconds
        ),
      directFileWriteMsPerSecond:
        stage_rate(stats, previous_stats, :directFileWriteNs, elapsed_seconds),
      directFileWriteCallsPerSecond:
        counter_rate(
          stats.directFileWriteCalls,
          Map.get(previous_stats, :directFileWriteCalls),
          elapsed_seconds
        ),
      directFileWriteBytesPerSecond:
        counter_rate(
          stats.directFileWriteBytes,
          Map.get(previous_stats, :directFileWriteBytes),
          elapsed_seconds
        ),
      directSegmentOpenMsPerSecond:
        stage_rate(stats, previous_stats, :directSegmentOpenNs, elapsed_seconds),
      directOutputOpenMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputOpenNs, elapsed_seconds),
      directWriteHeaderMsPerSecond:
        stage_rate(stats, previous_stats, :directWriteHeaderNs, elapsed_seconds),
      directSegmentCloseMsPerSecond:
        stage_rate(stats, previous_stats, :directSegmentCloseNs, elapsed_seconds),
      directReorderMsPerSecond:
        stage_rate(stats, previous_stats, :directReorderNs, elapsed_seconds),
      directMuxTotalMsPerSecond: direct_mux_total_ms,
      directMuxSelfMsPerSecond: direct_mux_self_ms,
      directOutputWriteMsPerSecond: direct_output_write_ms,
      directOutputWriteCallsPerSecond:
        counter_rate(
          stats.directOutputWriteCalls,
          Map.get(previous_stats, :directOutputWriteCalls),
          elapsed_seconds
        ),
      directOutputWriteSelfMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputWriteSelfNs, elapsed_seconds),
      directOutputWriteFileMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputWriteFileNs, elapsed_seconds),
      directOutputWriteGatewayWaitMsPerSecond:
        stage_rate(stats, previous_stats, :directOutputWriteGatewayWaitNs, elapsed_seconds),
      directOutputWriteAvioCallbacksPerSecond:
        counter_rate(
          stats.directOutputWriteAvioCallbacks,
          Map.get(previous_stats, :directOutputWriteAvioCallbacks),
          elapsed_seconds
        ),
      directOutputWriteAvioBytesPerSecond:
        counter_rate(
          stats.directOutputWriteAvioBytes,
          Map.get(previous_stats, :directOutputWriteAvioBytes),
          elapsed_seconds
        ),
      directOutputWriteSlowCallsPerSecond:
        counter_rate(
          stats.directOutputWriteSlowCalls,
          Map.get(previous_stats, :directOutputWriteSlowCalls),
          elapsed_seconds
        ),
      directOutputWriteMaxMs: ns_to_ms(stats.directOutputWriteMaxNs),
      directMuxGuardChecksPerSecond:
        counter_rate(
          stats.directMuxGuardChecks,
          Map.get(previous_stats, :directMuxGuardChecks),
          elapsed_seconds
        ),
      directMuxGuardAdjustmentsPerSecond:
        counter_rate(
          stats.directMuxGuardAdjustments,
          Map.get(previous_stats, :directMuxGuardAdjustments),
          elapsed_seconds
        ),
      directWriteTrailerMsPerSecond:
        stage_rate(stats, previous_stats, :directWriteTrailerNs, elapsed_seconds),
      directMp4PatchMsPerSecond:
        stage_rate(stats, previous_stats, :directMp4PatchNs, elapsed_seconds),
      directTfdtPatchMsPerSecond:
        stage_rate(stats, previous_stats, :directTfdtPatchNs, elapsed_seconds),
      directVideoTimelinePatchMsPerSecond:
        stage_rate(stats, previous_stats, :directVideoTimelinePatchNs, elapsed_seconds),
      directContinuousTimelinePatchMsPerSecond:
        stage_rate(stats, previous_stats, :directContinuousTimelinePatchNs, elapsed_seconds),
      directMp4MetadataCapturePatchesPerSecond:
        counter_rate(
          stats.directMp4MetadataCapturePatches,
          Map.get(previous_stats, :directMp4MetadataCapturePatches),
          elapsed_seconds
        ),
      directMp4MetadataCaptureFallbacksPerSecond:
        counter_rate(
          stats.directMp4MetadataCaptureFallbacks,
          Map.get(previous_stats, :directMp4MetadataCaptureFallbacks),
          elapsed_seconds
        ),
      directMp4MetadataCapturePatchBytesPerSecond:
        counter_rate(
          stats.directMp4MetadataCapturePatchBytes,
          Map.get(previous_stats, :directMp4MetadataCapturePatchBytes),
          elapsed_seconds
        ),
      directRenameMsPerSecond: stage_rate(stats, previous_stats, :directRenameNs, elapsed_seconds)
    }

    totals
    |> add_breakdown(:sourceBreakdown, sample.source_scheme, metrics)
    |> add_breakdown(:rtspTransportBreakdown, Map.get(stats, :rtspTransport), metrics)
    |> add_breakdown(:videoProfileBreakdown, video_profile_key(video_metadata), metrics)
    |> add_breakdown(:outputModeBreakdown, Map.get(stats, :outputMode), metrics)
  end

  defp breakdown_metrics_from_stream(stream) do
    %{
      cpuPercent: Map.get(stream, :cpuPercent),
      packetsPerSecond: Map.get(stream, :packetsPerSecond),
      inputBytesPerSecond: Map.get(stream, :inputBytesPerSecond),
      avgInputPacketBytes: Map.get(stream, :avgInputPacketBytes),
      inputReadMsPerSecond: Map.get(stream, :inputReadMsPerSecond),
      inputReadCpuMsPerSecond: Map.get(stream, :inputReadCpuMsPerSecond),
      inputReadCpuMsPerPacket: Map.get(stream, :inputReadCpuMsPerPacket),
      inputReadCpuMsPerMegabyte: Map.get(stream, :inputReadCpuMsPerMegabyte),
      inputReadCallsPerSecond: Map.get(stream, :inputReadCallsPerSecond),
      inputReadPacketsPerSecond: Map.get(stream, :inputReadPacketsPerSecond),
      inputReadEmptyPerSecond: Map.get(stream, :inputReadEmptyPerSecond),
      inputReadErrorsPerSecond: Map.get(stream, :inputReadErrorsPerSecond),
      inputRecoverableReadErrorsPerSecond: Map.get(stream, :inputRecoverableReadErrorsPerSecond),
      packetProcessCpuMsPerSecond: Map.get(stream, :packetProcessCpuMsPerSecond),
      packetProcessCpuMsPerPacket: Map.get(stream, :packetProcessCpuMsPerPacket),
      packetProcessCpuMsPerMegabyte: Map.get(stream, :packetProcessCpuMsPerMegabyte),
      directOutputWriteCpuMsPerSecond: Map.get(stream, :directOutputWriteCpuMsPerSecond),
      directOutputWriteCpuMsPerPacket: Map.get(stream, :directOutputWriteCpuMsPerPacket),
      directOutputWriteBytesPerSecond: Map.get(stream, :directOutputWriteBytesPerSecond),
      directOutputWriteSelfMsPerSecond: Map.get(stream, :directOutputWriteSelfMsPerSecond),
      directOutputWriteFileMsPerSecond: Map.get(stream, :directOutputWriteFileMsPerSecond),
      directOutputWriteGatewayWaitMsPerSecond:
        Map.get(stream, :directOutputWriteGatewayWaitMsPerSecond),
      directOutputWriteAvioCallbacksPerSecond:
        Map.get(stream, :directOutputWriteAvioCallbacksPerSecond),
      directOutputWriteAvioBytesPerSecond: Map.get(stream, :directOutputWriteAvioBytesPerSecond),
      directOutputWriteAvioAvgBytes: Map.get(stream, :directOutputWriteAvioAvgBytes),
      directOutputWriteAvioCallbacksPerCall:
        Map.get(stream, :directOutputWriteAvioCallbacksPerCall),
      directOutputWriteSlowCallsPerSecond: Map.get(stream, :directOutputWriteSlowCallsPerSecond),
      directOutputWriteMaxMs: Map.get(stream, :directOutputWriteMaxMs),
      directSegmentOpenMsPerSecond: Map.get(stream, :directSegmentOpenMsPerSecond),
      directOutputOpenMsPerSecond: Map.get(stream, :directOutputOpenMsPerSecond),
      directWriteHeaderMsPerSecond: Map.get(stream, :directWriteHeaderMsPerSecond),
      directSegmentCloseMsPerSecond: Map.get(stream, :directSegmentCloseMsPerSecond),
      directReorderMsPerSecond: Map.get(stream, :directReorderMsPerSecond),
      directMuxTotalMsPerSecond:
        Map.get(stream, :directMuxTotalMsPerSecond) || Map.get(stream, :directReorderMsPerSecond),
      directMuxSelfMsPerSecond:
        Map.get(stream, :directMuxSelfMsPerSecond) ||
          subtract_rate(
            Map.get(stream, :directMuxTotalMsPerSecond) ||
              Map.get(stream, :directReorderMsPerSecond),
            Map.get(stream, :directOutputWriteMsPerSecond)
          ),
      directOutputWriteMsPerSecond: Map.get(stream, :directOutputWriteMsPerSecond),
      directOutputWriteCallsPerSecond: Map.get(stream, :directOutputWriteCallsPerSecond),
      directMuxGuardChecksPerSecond: Map.get(stream, :directMuxGuardChecksPerSecond),
      directMuxGuardAdjustmentsPerSecond: Map.get(stream, :directMuxGuardAdjustmentsPerSecond),
      directWriteTrailerMsPerSecond: Map.get(stream, :directWriteTrailerMsPerSecond),
      directMp4PatchMsPerSecond: Map.get(stream, :directMp4PatchMsPerSecond),
      directTfdtPatchMsPerSecond: Map.get(stream, :directTfdtPatchMsPerSecond),
      directVideoTimelinePatchMsPerSecond: Map.get(stream, :directVideoTimelinePatchMsPerSecond),
      directContinuousTimelinePatchMsPerSecond:
        Map.get(stream, :directContinuousTimelinePatchMsPerSecond),
      directRenameMsPerSecond: Map.get(stream, :directRenameMsPerSecond),
      directFileWriteMsPerSecond: Map.get(stream, :directFileWriteMsPerSecond),
      directFileWriteCallsPerSecond: Map.get(stream, :directFileWriteCallsPerSecond),
      directFileWriteBytesPerSecond: Map.get(stream, :directFileWriteBytesPerSecond),
      directFileWriteAvgBytes: Map.get(stream, :directFileWriteAvgBytes),
      directFileAvioBufferSize: Map.get(stream, :directFileAvioBufferSize)
    }
  end

  defp add_breakdown(totals, key, group, metrics) when is_binary(group) and is_map(metrics) do
    group = String.trim(group)

    if group == "" do
      totals
    else
      Map.update!(totals, key, fn breakdown ->
        Map.update(breakdown, group, breakdown_entry(metrics), fn entry ->
          merge_breakdown_entry(entry, metrics)
        end)
      end)
    end
  end

  defp add_breakdown(totals, _key, _group, _metrics), do: totals

  defp video_profile_key(%{} = stream) do
    codec = Map.get(stream, :videoCodec) || "unknown"
    width = Map.get(stream, :videoWidth)
    height = Map.get(stream, :videoHeight)
    fps = video_profile_fps(Map.get(stream, :videoFps))

    cond do
      is_integer(width) and is_integer(height) and is_number(fps) ->
        "#{codec} #{width}x#{height}@#{format_fps(fps)}"

      is_integer(width) and is_integer(height) ->
        "#{codec} #{width}x#{height}"

      true ->
        nil
    end
  end

  defp video_profile_key(_stream), do: nil

  defp video_profile_fps(fps) when is_number(fps) and fps > 0 and fps <= 240, do: fps
  defp video_profile_fps(_fps), do: nil

  defp format_fps(fps) when is_number(fps) do
    rounded = Float.round(fps * 1.0, 3)

    if rounded == trunc(rounded) do
      Integer.to_string(trunc(rounded))
    else
      :erlang.float_to_binary(rounded, decimals: 3)
      |> String.trim_trailing("0")
      |> String.trim_trailing(".")
    end
  end

  defp breakdown_entry(metrics) do
    metrics
    |> Map.take([
      :cpuPercent,
      :packetsPerSecond,
      :inputBytesPerSecond,
      :inputReadMsPerSecond,
      :inputReadCpuMsPerSecond,
      :inputReadCallsPerSecond,
      :inputReadPacketsPerSecond,
      :inputReadEmptyPerSecond,
      :inputReadErrorsPerSecond,
      :inputRecoverableReadErrorsPerSecond,
      :packetProcessCpuMsPerSecond,
      :directOutputWriteCpuMsPerSecond,
      :directOutputWriteBytesPerSecond,
      :directOutputWriteSelfMsPerSecond,
      :directOutputWriteFileMsPerSecond,
      :directOutputWriteGatewayWaitMsPerSecond,
      :directOutputWriteAvioCallbacksPerSecond,
      :directOutputWriteAvioBytesPerSecond,
      :directOutputWriteSlowCallsPerSecond,
      :directOutputWriteMaxMs,
      :directSegmentOpenMsPerSecond,
      :directOutputOpenMsPerSecond,
      :directWriteHeaderMsPerSecond,
      :directSegmentCloseMsPerSecond,
      :directReorderMsPerSecond,
      :directMuxTotalMsPerSecond,
      :directMuxSelfMsPerSecond,
      :directOutputWriteMsPerSecond,
      :directOutputWriteCallsPerSecond,
      :directWriteTrailerMsPerSecond,
      :directMp4PatchMsPerSecond,
      :directTfdtPatchMsPerSecond,
      :directVideoTimelinePatchMsPerSecond,
      :directContinuousTimelinePatchMsPerSecond,
      :directRenameMsPerSecond,
      :directFileWriteMsPerSecond,
      :directFileWriteCallsPerSecond,
      :directFileWriteBytesPerSecond
    ])
    |> Enum.reduce(%{streams: 1}, fn {key, value}, acc ->
      if is_number(value), do: Map.put(acc, key, value), else: acc
    end)
  end

  defp merge_breakdown_entry(entry, metrics) do
    metrics
    |> breakdown_entry()
    |> Enum.reduce(entry, fn
      {:streams, value}, acc ->
        Map.update(acc, :streams, value, &(&1 + value))

      {key, value}, acc ->
        Map.update(acc, key, value, &(&1 + value))
    end)
  end

  defp finalize_breakdown(breakdown) when is_map(breakdown) do
    Map.new(breakdown, fn {group, entry} ->
      input_read_cpu = Map.get(entry, :inputReadCpuMsPerSecond)
      input_read = Map.get(entry, :inputReadMsPerSecond)
      packets = Map.get(entry, :packetsPerSecond)
      bytes = Map.get(entry, :inputBytesPerSecond)
      input_read_calls = Map.get(entry, :inputReadCallsPerSecond)

      entry =
        entry
        |> Map.put(:inputReadCpuRatio, ratio_from_rates(input_read_cpu, input_read))
        |> Map.put(:inputReadCpuMsPerPacket, avg_from_rates(input_read_cpu, packets))
        |> Map.put(:avgInputPacketBytes, avg_from_rates(bytes, packets))
        |> Map.put(:inputReadCpuMsPerMegabyte, avg_ms_per_megabyte(input_read_cpu, bytes))
        |> Map.put(:inputReadCpuMsPerCall, avg_from_rates(input_read_cpu, input_read_calls))
        |> Map.put(
          :inputReadPacketsPerCall,
          avg_from_rates(Map.get(entry, :inputReadPacketsPerSecond), input_read_calls)
        )
        |> Map.put(
          :inputReadEmptyPerCall,
          avg_from_rates(Map.get(entry, :inputReadEmptyPerSecond), input_read_calls)
        )
        |> Map.put(
          :inputReadErrorsPerCall,
          avg_from_rates(Map.get(entry, :inputReadErrorsPerSecond), input_read_calls)
        )
        |> Map.put(
          :inputRecoverableReadErrorsPerCall,
          avg_from_rates(Map.get(entry, :inputRecoverableReadErrorsPerSecond), input_read_calls)
        )
        |> Map.put(
          :packetProcessCpuMsPerPacket,
          avg_from_rates(Map.get(entry, :packetProcessCpuMsPerSecond), packets)
        )
        |> Map.put(
          :packetProcessCpuMsPerMegabyte,
          avg_ms_per_megabyte(Map.get(entry, :packetProcessCpuMsPerSecond), bytes)
        )
        |> Map.put(
          :directOutputWriteCpuMsPerPacket,
          avg_from_rates(Map.get(entry, :directOutputWriteCpuMsPerSecond), packets)
        )
        |> Map.put(
          :directOutputWriteAvioAvgBytes,
          avg_from_rates(
            Map.get(entry, :directOutputWriteAvioBytesPerSecond),
            Map.get(entry, :directOutputWriteAvioCallbacksPerSecond)
          )
        )
        |> Map.put(
          :directOutputWriteAvioCallbacksPerCall,
          avg_from_rates(
            Map.get(entry, :directOutputWriteAvioCallbacksPerSecond),
            Map.get(entry, :directOutputWriteCallsPerSecond)
          )
        )
        |> Map.put(
          :directFileWriteAvgBytes,
          avg_from_rates(
            Map.get(entry, :directFileWriteBytesPerSecond),
            Map.get(entry, :directFileWriteCallsPerSecond)
          )
        )

      {group, entry}
    end)
  end

  defp finalize_breakdown(_breakdown), do: %{}

  defp current_usage_sample(now_ms, aggregate_total, samples) do
    %{
      collected_at_ms: now_ms,
      aggregate_total: aggregate_total,
      by_source:
        samples
        |> Enum.map(fn sample ->
          {sample.source_id,
           %{
             cpu_time_jiffies: sample.cpu_time_jiffies,
             stats: Map.delete(sample.stats, :metadata)
           }}
        end)
        |> Map.new()
    }
  end

  defp previous_sample(%{by_source: by_source}, source_id), do: Map.get(by_source, source_id)
  defp previous_sample(_previous, _source_id), do: nil

  defp interval_ms(%{collected_at_ms: current}, %{collected_at_ms: previous})
       when is_integer(current) and is_integer(previous) and current > previous do
    current - previous
  end

  defp interval_ms(_current, _previous), do: nil

  defp elapsed_seconds(interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    interval_ms / 1_000
  end

  defp elapsed_seconds(_interval_ms), do: nil

  defp total_delta(%{aggregate_total: current}, %{aggregate_total: previous})
       when is_integer(current) and is_integer(previous) and current > previous do
    current - previous
  end

  defp total_delta(_current, _previous), do: nil

  defp cpu_percent(current_cpu, %{cpu_time_jiffies: previous_cpu}, total_delta, cores)
       when is_integer(current_cpu) and is_integer(previous_cpu) and is_integer(total_delta) and
              total_delta > 0 and is_integer(cores) and cores > 0 do
    current_cpu
    |> Kernel.-(previous_cpu)
    |> max(0)
    |> Kernel./(total_delta)
    |> Kernel.*(cores * 100)
    |> min(cores * 100)
  end

  defp cpu_percent(_current_cpu, _previous, _total_delta, _cores), do: nil

  defp counter_rate(current, previous, elapsed_seconds)
       when is_integer(current) and is_integer(previous) and current >= previous and
              is_number(elapsed_seconds) and elapsed_seconds > 0 do
    (current - previous) / elapsed_seconds
  end

  defp counter_rate(_current, _previous, _elapsed_seconds), do: nil

  defp counter_map_rate(current, previous, elapsed_seconds)
       when is_map(current) and is_map(previous) and is_number(elapsed_seconds) and
              elapsed_seconds > 0 do
    (Map.keys(current) ++ Map.keys(previous))
    |> Enum.uniq()
    |> Enum.reduce(%{}, fn key, acc ->
      case counter_rate(Map.get(current, key), Map.get(previous, key), elapsed_seconds) do
        value when is_number(value) -> Map.put(acc, key, value)
        _other -> acc
      end
    end)
  end

  defp counter_map_rate(_current, _previous, _elapsed_seconds), do: %{}

  defp counter_delta(current, previous)
       when is_integer(current) and is_integer(previous) and current >= previous do
    current - previous
  end

  defp counter_delta(_current, _previous), do: nil

  defp ns_rate(current, previous, elapsed_seconds) do
    case counter_rate(current, previous, elapsed_seconds) do
      rate when is_number(rate) -> rate / 1_000_000
      _other -> nil
    end
  end

  defp stage_rate(stats, previous_stats, key, elapsed_seconds) do
    ns_rate(Map.get(stats, key), Map.get(previous_stats, key), elapsed_seconds)
  end

  defp stage_self_rate(stats, previous_stats, total_key, nested_key, elapsed_seconds) do
    # Native mux bucket timers wrap reorder/bookkeeping plus the nested FFmpeg
    # output write call. Dashboard labels such as fallbackCPU should describe
    # reorder/mux self CPU, so subtract the bucketed output-write CPU when the
    # newer native counters are available. Older releases simply keep total.
    total = stage_rate(stats, previous_stats, total_key, elapsed_seconds)
    nested = stage_rate(stats, previous_stats, nested_key, elapsed_seconds)
    subtract_rate(total, nested)
  end

  defp subtract_rate(total, nested) when is_number(total) and is_number(nested) do
    max(total - nested, 0)
  end

  defp subtract_rate(total, _nested), do: total

  defp sum_rates(rates) when is_list(rates) do
    Enum.reduce(rates, 0, fn
      value, total when is_number(value) -> total + value
      _value, total -> total
    end)
  end

  defp avg_wait_ms(current_wait_ns, previous_wait_ns, current_requests, previous_requests)
       when is_integer(current_wait_ns) and is_integer(previous_wait_ns) and
              current_wait_ns >= previous_wait_ns and is_integer(current_requests) and
              is_integer(previous_requests) and current_requests > previous_requests do
    (current_wait_ns - previous_wait_ns) / (current_requests - previous_requests) / 1_000_000
  end

  defp avg_wait_ms(_current_wait_ns, _previous_wait_ns, _current_requests, _previous_requests),
    do: nil

  defp avg_delta(current_total, previous_total, current_count, previous_count)
       when is_integer(current_total) and is_integer(previous_total) and
              current_total >= previous_total and is_integer(current_count) and
              is_integer(previous_count) and current_count > previous_count do
    (current_total - previous_total) / (current_count - previous_count)
  end

  defp avg_delta(_current_total, _previous_total, _current_count, _previous_count), do: nil

  defp avg_from_rates(wait_ms_per_second, requests_per_second)
       when is_number(wait_ms_per_second) and is_number(requests_per_second) and
              requests_per_second > 0 do
    wait_ms_per_second / requests_per_second
  end

  defp avg_from_rates(_wait_ms_per_second, _requests_per_second), do: nil

  defp avg_ms_per_megabyte(ms_per_second, bytes_per_second)
       when is_number(ms_per_second) and is_number(bytes_per_second) and bytes_per_second > 0 do
    ms_per_second / (bytes_per_second / 1_048_576)
  end

  defp avg_ms_per_megabyte(_ms_per_second, _bytes_per_second), do: nil

  defp ratio_from_rates(part, total) when is_number(part) and is_number(total) and total > 0 do
    part / total
  end

  defp ratio_from_rates(_part, _total), do: nil

  defp stage_sample_state(false, _packet_delta), do: "warming"
  defp stage_sample_state(true, 0), do: "no_packet_delta"

  defp stage_sample_state(true, packet_delta) when is_integer(packet_delta) and packet_delta > 0,
    do: "ok"

  defp stage_sample_state(true, _packet_delta), do: "unknown"

  defp ns_to_ms(value) when is_integer(value), do: value / 1_000_000
  defp ns_to_ms(_value), do: nil

  defp us_to_ms(value) when is_integer(value), do: value / 1_000
  defp us_to_ms(_value), do: nil

  defp cpu_source(native_thread_id, _os_pid) when is_integer(native_thread_id) do
    {:native_thread, System.pid(), native_thread_id}
  end

  defp cpu_source(_native_thread_id, os_pid) when is_integer(os_pid), do: {:process, os_pid}
  defp cpu_source(_native_thread_id, _os_pid), do: nil

  defp cpu_time_jiffies({:native_thread, beam_pid, tid}) do
    proc_stat_cpu_time(
      Path.join([@proc_root, to_string(beam_pid), "task", to_string(tid), "stat"])
    )
  end

  defp cpu_time_jiffies({:process, pid}) do
    proc_stat_cpu_time(Path.join([@proc_root, to_string(pid), "stat"]))
  end

  defp cpu_time_jiffies(_source), do: nil

  defp source_kind({:native_thread, _pid, _tid}), do: "native_thread"
  defp source_kind({:process, _pid}), do: "process"
  defp source_kind(_source), do: "unknown"

  defp source_id({:native_thread, pid, tid}), do: "tid:#{pid}:#{tid}"
  defp source_id({:process, pid}), do: "pid:#{pid}"
  defp source_id(_source), do: nil

  defp proc_stat_cpu_time(path) do
    with {:ok, content} <- File.read(path),
         [_, _, rest] <-
           Regex.run(~r/^(\d+) \((.*)\) [A-Z] (.*)$/, content, capture: :all_but_first) do
      fields = String.split(rest, ~r/\s+/, trim: true)
      utime = fields |> Enum.at(10) |> parse_int()
      stime = fields |> Enum.at(11) |> parse_int()

      if is_integer(utime) or is_integer(stime) do
        (utime || 0) + (stime || 0)
      end
    else
      _other -> nil
    end
  end

  defp proc_cpu_total do
    with {:ok, content} <- File.read(Path.join(@proc_root, "stat")),
         line when is_binary(line) <-
           content
           |> String.split("\n", trim: true)
           |> Enum.find(&String.starts_with?(&1, "cpu ")) do
      line
      |> String.split(~r/\s+/, trim: true)
      |> tl()
      |> Enum.map(&parse_int/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.sum()
    else
      _other -> nil
    end
  end

  defp logical_core_count do
    case :erlang.system_info(:logical_processors_available) do
      count when is_integer(count) and count > 0 -> count
      _other -> :erlang.system_info(:schedulers_online)
    end
  end

  defp normalize_stats(stats) when is_map(stats) do
    %{
      nativeThreadId: positive_int(get_stat(stats, :nativeThreadId)),
      nativeThreadName: get_stat(stats, :nativeThreadName),
      cameraName: stats |> get_stat(:cameraName) |> normalize_direct_mux_mode(),
      copyAudio: get_stat(stats, :copyAudio) == true,
      audioCodec: get_stat(stats, :audioCodec),
      rtspTransport: get_stat(stats, :rtspTransport),
      lossyInput: get_stat(stats, :lossyInput) == true,
      inputOptions: normalize_string_map(get_stat(stats, :inputOptions)),
      outputMode: stat_string(stats, :outputMode),
      archiveWritesSuppressed: get_stat(stats, :archiveWritesSuppressed) == true,
      archiveTempOnly: get_stat(stats, :archiveTempOnly) == true,
      timestampPlanKey: get_stat(stats, :timestampPlanKey),
      timestampAnchorBacked: get_stat(stats, :timestampAnchorBacked) == true,
      timestampNormalize: get_stat(stats, :timestampNormalize) == true,
      packetsTotal: stat_int(stats, :packetsTotal),
      bytesIn: stat_int(stats, :bytesIn),
      packetSizeBuckets: normalize_int_map(get_stat(stats, :packetSizeBuckets)),
      videoPackets: stat_int(stats, :videoPackets),
      audioPackets: stat_int(stats, :audioPackets),
      skippedPackets: stat_int(stats, :skippedPackets),
      audioBitstreamFilterDroppedPackets: stat_int(stats, :audioBitstreamFilterDroppedPackets),
      audioTranscodeDroppedPackets: stat_int(stats, :audioTranscodeDroppedPackets),
      inputOpenNs: stat_int(stats, :inputOpenNs),
      outputSetupNs: stat_int(stats, :outputSetupNs),
      writeHeaderNs: stat_int(stats, :writeHeaderNs),
      inputReadNs: stat_int(stats, :inputReadNs),
      inputReadThreadCpuNs: stat_int(stats, :inputReadThreadCpuNs),
      inputReadCalls: stat_int(stats, :inputReadCalls),
      inputReadPackets: stat_int(stats, :inputReadPackets),
      inputReadEmpty: stat_int(stats, :inputReadEmpty),
      inputReadErrors: stat_int(stats, :inputReadErrors),
      inputRecoverableReadErrors: stat_int(stats, :inputRecoverableReadErrors),
      packetProcessNs: stat_int(stats, :packetProcessNs),
      packetProcessThreadCpuNs: stat_int(stats, :packetProcessThreadCpuNs),
      directPacketTimestampFillNs: stat_int(stats, :directPacketTimestampFillNs),
      directPacketWebrtcSampleNs: stat_int(stats, :directPacketWebrtcSampleNs),
      directPacketTemplateRepairNs: stat_int(stats, :directPacketTemplateRepairNs),
      directPacketHeaderReadyCheckNs: stat_int(stats, :directPacketHeaderReadyCheckNs),
      directPacketRotateCheckNs: stat_int(stats, :directPacketRotateCheckNs),
      directPacketHevcProbeNs: stat_int(stats, :directPacketHevcProbeNs),
      timestampNormalizeNs: stat_int(stats, :timestampNormalizeNs),
      writePacketNs: stat_int(stats, :writePacketNs),
      bitstreamFilterNs: stat_int(stats, :bitstreamFilterNs),
      audioTranscodeNs: stat_int(stats, :audioTranscodeNs),
      webrtcBroadcastNs: stat_int(stats, :webrtcBroadcastNs),
      archiveTargetRequests: stat_int(stats, :archiveTargetRequests),
      archiveTargetPlanEnabled: Map.get(stats, :archiveTargetPlanEnabled) == true,
      archiveTargetLocalRequests: stat_int(stats, :archiveTargetLocalRequests),
      archiveTargetWaitNs: stat_int(stats, :archiveTargetWaitNs),
      archiveTargetTimeouts: stat_int(stats, :archiveTargetTimeouts),
      archiveTargetMaxWaitNs: stat_int(stats, :archiveTargetMaxWaitNs),
      archiveTargetMkdirNs: stat_int(stats, :archiveTargetMkdirNs),
      archiveCommitEvents: stat_int(stats, :archiveCommitEvents),
      archiveCommitNotifyNs: stat_int(stats, :archiveCommitNotifyNs),
      directSegmentOpens: stat_int(stats, :directSegmentOpens),
      directSegmentOpenNs: stat_int(stats, :directSegmentOpenNs),
      directOutputOpenNs: stat_int(stats, :directOutputOpenNs),
      directWriteHeaderNs: stat_int(stats, :directWriteHeaderNs),
      directSegmentCloseNs: stat_int(stats, :directSegmentCloseNs),
      directReorderNs: stat_int(stats, :directReorderNs),
      directOutputWriteNs: stat_int(stats, :directOutputWriteNs),
      directOutputWriteCalls: stat_int(stats, :directOutputWriteCalls),
      directOutputWriteBytes: stat_int(stats, :directOutputWriteBytes),
      directOutputWriteThreadCpuNs: stat_int(stats, :directOutputWriteThreadCpuNs),
      directOutputWriteSelfNs: stat_int(stats, :directOutputWriteSelfNs),
      directOutputWriteFileNs: stat_int(stats, :directOutputWriteFileNs),
      directOutputWriteGatewayWaitNs: stat_int(stats, :directOutputWriteGatewayWaitNs),
      directOutputWriteAvioCallbacks: stat_int(stats, :directOutputWriteAvioCallbacks),
      directOutputWriteAvioBytes: stat_int(stats, :directOutputWriteAvioBytes),
      directOutputWriteSlowCalls: stat_int(stats, :directOutputWriteSlowCalls),
      directOutputWriteMaxNs: stat_int(stats, :directOutputWriteMaxNs),
      directOutputWriteDurationBucketUpperBoundsNs:
        stat_int_list(stats, :directOutputWriteDurationBucketUpperBoundsNs),
      directOutputWriteDurationBuckets: stat_int_list(stats, :directOutputWriteDurationBuckets),
      directOutputWriteSingleStreamNs: stat_int(stats, :directOutputWriteSingleStreamNs),
      directOutputWriteSingleStreamThreadCpuNs:
        stat_int(stats, :directOutputWriteSingleStreamThreadCpuNs),
      directOutputWriteFastMultiStreamNs: stat_int(stats, :directOutputWriteFastMultiStreamNs),
      directOutputWriteFastMultiStreamThreadCpuNs:
        stat_int(stats, :directOutputWriteFastMultiStreamThreadCpuNs),
      directOutputWriteReorderFallbackNs: stat_int(stats, :directOutputWriteReorderFallbackNs),
      directOutputWriteReorderFallbackThreadCpuNs:
        stat_int(stats, :directOutputWriteReorderFallbackThreadCpuNs),
      directMuxGuardChecks: stat_int(stats, :directMuxGuardChecks),
      directMuxGuardAdjustments: stat_int(stats, :directMuxGuardAdjustments),
      directMuxGuardShiftTicks: stat_int(stats, :directMuxGuardShiftTicks),
      directMuxGuardMaxShiftTicks: stat_int(stats, :directMuxGuardMaxShiftTicks),
      directFileWriteNs: stat_int(stats, :directFileWriteNs),
      directFileWriteCalls: stat_int(stats, :directFileWriteCalls),
      directFileWriteBytes: stat_int(stats, :directFileWriteBytes),
      directFileSeekNs: stat_int(stats, :directFileSeekNs),
      directFileSeekCalls: stat_int(stats, :directFileSeekCalls),
      directFileFlushNs: stat_int(stats, :directFileFlushNs),
      directFileFlushCalls: stat_int(stats, :directFileFlushCalls),
      directFileOpenNs: stat_int(stats, :directFileOpenNs),
      directFileCloseNs: stat_int(stats, :directFileCloseNs),
      directFileAvioBufferSize: stat_int(stats, :directFileAvioBufferSize),
      directIoGatewayEnabled: get_stat(stats, :directIoGatewayEnabled) == true,
      directIoGatewayPermits: stat_int(stats, :directIoGatewayPermits),
      directIoGatewayWaits: stat_int(stats, :directIoGatewayWaits),
      directIoGatewayWaitNs: stat_int(stats, :directIoGatewayWaitNs),
      directIoGatewayWritePermits: stat_int(stats, :directIoGatewayWritePermits),
      directIoGatewayWriteWaits: stat_int(stats, :directIoGatewayWriteWaits),
      directIoGatewayWriteWaitNs: stat_int(stats, :directIoGatewayWriteWaitNs),
      directIoGatewayCommitPermits: stat_int(stats, :directIoGatewayCommitPermits),
      directIoGatewayCommitWaits: stat_int(stats, :directIoGatewayCommitWaits),
      directIoGatewayCommitWaitNs: stat_int(stats, :directIoGatewayCommitWaitNs),
      directIoGatewayGlobalQueuedBytesMax: stat_int(stats, :directIoGatewayGlobalQueuedBytesMax),
      directIoGatewayVolumeQueuedBytesMax: stat_int(stats, :directIoGatewayVolumeQueuedBytesMax),
      directIoGatewayGlobalInflightBytesMax:
        stat_int(stats, :directIoGatewayGlobalInflightBytesMax),
      directIoGatewayVolumeInflightBytesMax:
        stat_int(stats, :directIoGatewayVolumeInflightBytesMax),
      directOutputWriteCpuProfileEnabled:
        get_stat(stats, :directOutputWriteCpuProfileEnabled) == true,
      directMuxSingleStreamNs: stat_int(stats, :directMuxSingleStreamNs),
      directMuxSingleStreamThreadCpuNs: stat_int(stats, :directMuxSingleStreamThreadCpuNs),
      directMuxFastMultiStreamNs: stat_int(stats, :directMuxFastMultiStreamNs),
      directMuxFastMultiStreamThreadCpuNs: stat_int(stats, :directMuxFastMultiStreamThreadCpuNs),
      directMuxReorderFallbackNs: stat_int(stats, :directMuxReorderFallbackNs),
      directMuxReorderFallbackThreadCpuNs: stat_int(stats, :directMuxReorderFallbackThreadCpuNs),
      directMuxMode: stat_string(stats, :directMuxMode),
      directMp4FragmentMode: stat_string(stats, :directMp4FragmentMode),
      directReorderFallbacks: stat_int(stats, :directReorderFallbacks),
      directReorderFallbackMaxGapUs: stat_int(stats, :directReorderFallbackMaxGapUs),
      directWriteTrailerNs: stat_int(stats, :directWriteTrailerNs),
      directVideoTimelineRepairMode: stat_string(stats, :directVideoTimelineRepairMode),
      directVideoTimelineRepairModeSource:
        stat_string(stats, :directVideoTimelineRepairModeSource),
      directMp4PatchNs: stat_int(stats, :directMp4PatchNs),
      directTfdtPatchNs: stat_int(stats, :directTfdtPatchNs),
      directVideoTimelinePatchNs: stat_int(stats, :directVideoTimelinePatchNs),
      directContinuousTimelinePatchNs: stat_int(stats, :directContinuousTimelinePatchNs),
      directMp4MetadataCapturePatches: stat_int(stats, :directMp4MetadataCapturePatches),
      directMp4MetadataCaptureFallbacks: stat_int(stats, :directMp4MetadataCaptureFallbacks),
      directMp4MetadataCapturePatchBytes: stat_int(stats, :directMp4MetadataCapturePatchBytes),
      directVideoTimelineRepairRuns: stat_int(stats, :directVideoTimelineRepairRuns),
      directVideoTimelineRepairSkipped: stat_int(stats, :directVideoTimelineRepairSkipped),
      directVideoTimelineRepairSignals: stat_int(stats, :directVideoTimelineRepairSignals),
      directRenameNs: stat_int(stats, :directRenameNs),
      finishNs: stat_int(stats, :finishNs),
      lastPacketUnixMs: positive_int(get_stat(stats, :lastPacketUnixMs)),
      metadata: normalize_metadata(get_stat(stats, :metadata))
    }
  end

  defp normalize_stats(_stats), do: normalize_stats(%{})

  defp normalize_metadata(%{} = metadata) do
    %{
      streams: metadata |> metadata_value([:streams, "streams"]) |> normalize_metadata_streams(),
      format: metadata |> metadata_value([:format, "format"]) |> normalize_metadata_format()
    }
  end

  defp normalize_metadata(_metadata), do: %{streams: [], format: %{}}

  defp normalize_metadata_streams(streams) when is_list(streams) do
    streams
    |> Enum.map(&normalize_metadata_stream/1)
    |> Enum.reject(&(&1 == %{}))
  end

  defp normalize_metadata_streams(_streams), do: []

  defp normalize_metadata_stream(%{} = stream) do
    %{
      codec_type:
        stream
        |> metadata_value([:codec_type, "codec_type", :codecType, "codecType"])
        |> blank_to_nil(),
      codec_name:
        stream
        |> metadata_value([:codec_name, "codec_name", :codecName, "codecName"])
        |> blank_to_nil(),
      width: stream |> metadata_value([:width, "width"]) |> positive_int(),
      height: stream |> metadata_value([:height, "height"]) |> positive_int(),
      avg_frame_rate:
        stream
        |> metadata_value([:avg_frame_rate, "avg_frame_rate", :avgFrameRate, "avgFrameRate"])
        |> blank_to_nil(),
      r_frame_rate:
        stream
        |> metadata_value([:r_frame_rate, "r_frame_rate", :rFrameRate, "rFrameRate"])
        |> blank_to_nil(),
      bit_rate:
        stream |> metadata_value([:bit_rate, "bit_rate", :bitRate, "bitRate"]) |> positive_int()
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp normalize_metadata_stream(_stream), do: %{}

  defp normalize_metadata_format(%{} = format) do
    case format
         |> metadata_value([:bit_rate, "bit_rate", :bitRate, "bitRate"])
         |> positive_int() do
      nil -> %{}
      bit_rate -> %{bit_rate: bit_rate}
    end
  end

  defp normalize_metadata_format(_format), do: %{}

  defp primary_video_metadata(%{metadata: %{streams: streams, format: format}})
       when is_list(streams) and is_map(format) do
    case Enum.find(streams, &(Map.get(&1, :codec_type) == "video")) do
      nil ->
        %{}

      stream ->
        %{
          videoCodec: Map.get(stream, :codec_name),
          videoWidth: Map.get(stream, :width),
          videoHeight: Map.get(stream, :height),
          videoFps:
            frame_rate(Map.get(stream, :avg_frame_rate) || Map.get(stream, :r_frame_rate)),
          videoBitRate: Map.get(stream, :bit_rate),
          inputFormatBitRate: Map.get(format, :bit_rate)
        }
        |> Enum.reject(fn {_key, value} -> is_nil(value) end)
        |> Map.new()
    end
  end

  defp primary_video_metadata(_stats), do: %{}

  defp metadata_value(map, keys) when is_map(map) and is_list(keys),
    do: Enum.find_value(keys, &metadata_value(map, &1))

  defp metadata_value(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp metadata_value(map, key) when is_map(map) and is_binary(key), do: Map.get(map, key)
  defp metadata_value(_map, _key), do: nil

  defp stat_int(stats, key) do
    case get_stat(stats, key) do
      value when is_integer(value) and value >= 0 -> value
      _other -> 0
    end
  end

  defp stat_int_list(stats, key) do
    case get_stat(stats, key) do
      values when is_list(values) -> Enum.map(values, &normalize_non_negative_int/1)
      _other -> []
    end
  end

  defp normalize_non_negative_int(value) when is_integer(value) and value >= 0, do: value
  defp normalize_non_negative_int(_value), do: 0

  defp stat_string(stats, key), do: stats |> get_stat(key) |> normalize_direct_mux_mode()

  defp source_scheme(source) when is_binary(source) do
    source
    |> URI.parse()
    |> Map.get(:scheme)
    |> case do
      scheme when is_binary(scheme) and scheme != "" -> String.downcase(scheme)
      _other -> "file"
    end
  rescue
    _error -> "unknown"
  end

  defp source_scheme(_source), do: "unknown"

  defp input_idle_ms(last_packet_unix_ms, now_unix_ms)
       when is_integer(last_packet_unix_ms) and last_packet_unix_ms > 0 do
    max(now_unix_ms - last_packet_unix_ms, 0)
  end

  defp input_idle_ms(_last_packet_unix_ms, _now_unix_ms), do: nil

  defp normalize_direct_mux_mode(nil), do: nil

  defp normalize_direct_mux_mode(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      mode -> mode
    end
  end

  defp normalize_direct_mux_mode(value) when is_atom(value), do: Atom.to_string(value)
  defp normalize_direct_mux_mode(_value), do: nil

  defp get_stat(stats, key) do
    Map.get(stats, key) || Map.get(stats, Atom.to_string(key))
  end

  defp normalize_string_map(%{} = map) do
    Enum.reduce(map, %{}, fn
      {key, value}, acc when is_binary(value) ->
        case normalize_string_key(key) do
          nil -> acc
          key -> Map.put(acc, key, value)
        end

      _entry, acc ->
        acc
    end)
  end

  defp normalize_string_map(_value), do: %{}

  defp normalize_int_map(%{} = map) do
    Enum.reduce(map, %{}, fn
      {key, value}, acc when is_integer(value) and value >= 0 ->
        case normalize_string_key(key) do
          nil -> acc
          key -> Map.put(acc, key, value)
        end

      _entry, acc ->
        acc
    end)
  end

  defp normalize_int_map(_value), do: %{}

  defp normalize_string_key(key) when is_binary(key) and key != "", do: key
  defp normalize_string_key(key) when is_atom(key), do: Atom.to_string(key)
  defp normalize_string_key(_key), do: nil

  defp positive_int(value) when is_integer(value) and value > 0, do: value
  defp positive_int(_value), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_value), do: nil

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _rest} -> int
      :error -> nil
    end
  end

  defp parse_int(value) when is_integer(value), do: value
  defp parse_int(_value), do: nil

  defp frame_rate(value) when is_binary(value) do
    value = String.trim(value)

    case String.split(value, "/", parts: 2) do
      [num, den] ->
        with {num, ""} <- Float.parse(num),
             {den, ""} <- Float.parse(den),
             true <- den > 0 do
          num / den
        else
          _other -> nil
        end

      [decimal] ->
        case Float.parse(decimal) do
          {rate, ""} when rate > 0 -> rate
          _other -> nil
        end
    end
  end

  defp frame_rate(value) when is_number(value) and value > 0, do: value
  defp frame_rate(_value), do: nil

  defp sort_key(row) do
    {
      -(Map.get(row, :cpuPercent) || 0),
      -stage_pressure(row),
      -(Map.get(row, :packetsPerSecond) || 0),
      Map.get(row, :name) || ""
    }
  end

  defp stage_pressure(row) do
    [
      :inputReadCpuMsPerSecond,
      :packetProcessMsPerSecond,
      :packetProcessCpuMsPerSecond,
      :directPacketProcessResidualMsPerSecond,
      :directPacketTemplateRepairMsPerSecond,
      :directPacketHeaderReadyCheckMsPerSecond,
      :directPacketRotateCheckMsPerSecond,
      :directPacketWebrtcSampleMsPerSecond,
      :writePacketMsPerSecond,
      :directMuxSelfMsPerSecond,
      :directOutputWriteMsPerSecond,
      :directOutputWriteSelfMsPerSecond,
      :directOutputWriteFileMsPerSecond,
      :directOutputWriteGatewayWaitMsPerSecond,
      :directFileWriteMsPerSecond,
      :directFileFlushMsPerSecond,
      :directFileSeekMsPerSecond,
      :directMuxSingleStreamMsPerSecond,
      :directMuxSingleStreamCpuMsPerSecond,
      :directMuxFastMultiStreamMsPerSecond,
      :directMuxFastMultiStreamCpuMsPerSecond,
      :directMuxReorderFallbackMsPerSecond,
      :directMuxReorderFallbackCpuMsPerSecond,
      :directSegmentOpenMsPerSecond,
      :directSegmentCloseMsPerSecond,
      :archiveTargetWaitMsPerSecond
    ]
    |> Enum.reduce(0, fn key, total ->
      case Map.get(row, key) do
        value when is_number(value) -> total + value
        _other -> total
      end
    end)
  end

  defp maybe_limit(rows, limit) when is_integer(limit) and limit > 0, do: Enum.take(rows, limit)
  defp maybe_limit(rows, _limit), do: rows
end
