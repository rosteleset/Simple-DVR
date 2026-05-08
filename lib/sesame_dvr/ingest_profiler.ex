defmodule SesameDvr.IngestProfiler do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Ingest.Producer

  @proc_root "/proc"
  @usage_cache_key {__MODULE__, :usage_cache}

  def profile(opts \\ []) do
    config = Store.get()
    runtimes = RuntimeState.runtime_statuses(config.cameras)
    now_ms = System.monotonic_time(:millisecond)
    aggregate_total = proc_cpu_total()
    logical_cores = logical_core_count()

    samples =
      config.cameras
      |> Enum.map(&stream_sample(&1, Map.get(runtimes, &1.name), config))
      |> Enum.reject(&is_nil/1)

    previous = :persistent_term.get(@usage_cache_key, nil)
    current = current_usage_sample(now_ms, aggregate_total, samples)
    :persistent_term.put(@usage_cache_key, current)

    interval_ms = interval_ms(current, previous)
    total_delta = total_delta(current, previous)
    elapsed_seconds = elapsed_seconds(interval_ms)
    limit = Keyword.get(opts, :limit)
    include_streams = Keyword.get(opts, :include_streams, true)

    annotated_streams =
      samples
      |> Enum.map(&annotate_sample(&1, previous, total_delta, logical_cores, elapsed_seconds))

    profile = %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      intervalMs: interval_ms,
      logicalCores: logical_cores,
      summary: summary(samples, annotated_streams)
    }

    if include_streams do
      streams = annotated_streams |> Enum.sort_by(&sort_key/1) |> maybe_limit(limit)
      Map.put(profile, :streams, streams)
    else
      profile
    end
  end

  defp stream_sample(%Camera{} = camera, runtime, config) when is_map(runtime) do
    if runtime.running == true do
      stats = normalize_stats(Map.get(runtime, :ingest_stats, %{}))
      native_thread_id = positive_int(Map.get(runtime, :native_thread_id) || stats.nativeThreadId)
      os_pid = positive_int(Map.get(runtime, :os_pid))
      source = cpu_source(native_thread_id, os_pid)
      cpu_time = cpu_time_jiffies(source)

      %{
        name: camera.name,
        producer: Map.get(runtime, :ingest_producer) || Producer.name(config, camera),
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

  defp stream_sample(_camera, _runtime, _config), do: nil

  defp annotate_sample(sample, previous, total_delta, logical_cores, elapsed_seconds) do
    previous_sample = previous_sample(previous, sample.source_id)
    previous_stats = if previous_sample, do: previous_sample.stats, else: %{}

    stats = sample.stats

    %{
      name: sample.name,
      producer: sample.producer,
      sourceKind: sample.source_kind,
      nativeThreadId: sample.native_thread_id,
      nativeThreadName: sample.native_thread_name,
      osPid: sample.os_pid,
      cpuTimeJiffies: sample.cpu_time_jiffies,
      cpuPercent:
        cpu_percent(sample.cpu_time_jiffies, previous_sample, total_delta, logical_cores),
      packetsTotal: stats.packetsTotal,
      packetsPerSecond:
        counter_rate(stats.packetsTotal, Map.get(previous_stats, :packetsTotal), elapsed_seconds),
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
      inputReadMsPerSecond:
        ns_rate(stats.inputReadNs, Map.get(previous_stats, :inputReadNs), elapsed_seconds),
      timestampNormalizeMsPerSecond:
        ns_rate(
          stats.timestampNormalizeNs,
          Map.get(previous_stats, :timestampNormalizeNs),
          elapsed_seconds
        ),
      writePacketMsPerSecond:
        ns_rate(stats.writePacketNs, Map.get(previous_stats, :writePacketNs), elapsed_seconds),
      inputOpenMs: ns_to_ms(stats.inputOpenNs),
      outputSetupMs: ns_to_ms(stats.outputSetupNs),
      writeHeaderMs: ns_to_ms(stats.writeHeaderNs),
      finishMs: ns_to_ms(stats.finishNs),
      lastPacketUnixMs: stats.lastPacketUnixMs,
      copyAudio: stats.copyAudio,
      ffmpegUptimeSeconds: sample.ffmpeg_uptime_seconds
    }
  end

  defp summary(samples, streams) do
    %{
      runningStreams: length(samples),
      sampledCpuStreams: Enum.count(samples, &is_integer(&1.cpu_time_jiffies)),
      nativeThreadStreams: Enum.count(samples, &(&1.source_kind == "native_thread")),
      processStreams: Enum.count(samples, &(&1.source_kind == "process")),
      unknownCpuStreams: Enum.count(samples, &is_nil(&1.cpu_time_jiffies)),
      totalCpuPercent: sum_numbers(streams, :cpuPercent),
      nativeThreadCpuPercent: sum_cpu_by_source_kind(streams, "native_thread"),
      processCpuPercent: sum_cpu_by_source_kind(streams, "process"),
      totalPacketsPerSecond: sum_numbers(streams, :packetsPerSecond),
      totalInputReadMsPerSecond: sum_numbers(streams, :inputReadMsPerSecond),
      totalTimestampNormalizeMsPerSecond: sum_numbers(streams, :timestampNormalizeMsPerSecond),
      totalWritePacketMsPerSecond: sum_numbers(streams, :writePacketMsPerSecond)
    }
  end

  defp current_usage_sample(now_ms, aggregate_total, samples) do
    %{
      collected_at_ms: now_ms,
      aggregate_total: aggregate_total,
      by_source:
        samples
        |> Enum.map(fn sample ->
          {sample.source_id, %{cpu_time_jiffies: sample.cpu_time_jiffies, stats: sample.stats}}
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
  end

  defp cpu_percent(_current_cpu, _previous, _total_delta, _cores), do: nil

  defp counter_rate(current, previous, elapsed_seconds)
       when is_integer(current) and is_integer(previous) and current >= previous and
              is_number(elapsed_seconds) and elapsed_seconds > 0 do
    (current - previous) / elapsed_seconds
  end

  defp counter_rate(_current, _previous, _elapsed_seconds), do: nil

  defp ns_rate(current, previous, elapsed_seconds) do
    case counter_rate(current, previous, elapsed_seconds) do
      rate when is_number(rate) -> rate / 1_000_000
      _other -> nil
    end
  end

  defp ns_to_ms(value) when is_integer(value), do: value / 1_000_000
  defp ns_to_ms(_value), do: nil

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
      copyAudio: get_stat(stats, :copyAudio) == true,
      timestampPlanKey: get_stat(stats, :timestampPlanKey),
      timestampAnchorBacked: get_stat(stats, :timestampAnchorBacked) == true,
      timestampNormalize: get_stat(stats, :timestampNormalize) == true,
      packetsTotal: stat_int(stats, :packetsTotal),
      videoPackets: stat_int(stats, :videoPackets),
      audioPackets: stat_int(stats, :audioPackets),
      skippedPackets: stat_int(stats, :skippedPackets),
      inputOpenNs: stat_int(stats, :inputOpenNs),
      outputSetupNs: stat_int(stats, :outputSetupNs),
      writeHeaderNs: stat_int(stats, :writeHeaderNs),
      inputReadNs: stat_int(stats, :inputReadNs),
      timestampNormalizeNs: stat_int(stats, :timestampNormalizeNs),
      writePacketNs: stat_int(stats, :writePacketNs),
      finishNs: stat_int(stats, :finishNs),
      lastPacketUnixMs: positive_int(get_stat(stats, :lastPacketUnixMs))
    }
  end

  defp normalize_stats(_stats), do: normalize_stats(%{})

  defp stat_int(stats, key) do
    case get_stat(stats, key) do
      value when is_integer(value) and value >= 0 -> value
      _other -> 0
    end
  end

  defp get_stat(stats, key) do
    Map.get(stats, key) || Map.get(stats, Atom.to_string(key))
  end

  defp positive_int(value) when is_integer(value) and value > 0, do: value
  defp positive_int(_value), do: nil

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _rest} -> int
      :error -> nil
    end
  end

  defp parse_int(value) when is_integer(value), do: value
  defp parse_int(_value), do: nil

  defp sum_numbers(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_number/1)
    |> Enum.sum()
  end

  defp sum_cpu_by_source_kind(rows, source_kind) do
    rows
    |> Enum.filter(&(Map.get(&1, :sourceKind) == source_kind))
    |> sum_numbers(:cpuPercent)
  end

  defp sort_key(row) do
    {
      -(Map.get(row, :cpuPercent) || 0),
      -(Map.get(row, :packetsPerSecond) || 0),
      Map.get(row, :name) || ""
    }
  end

  defp maybe_limit(rows, limit) when is_integer(limit) and limit > 0, do: Enum.take(rows, limit)
  defp maybe_limit(rows, _limit), do: rows
end
