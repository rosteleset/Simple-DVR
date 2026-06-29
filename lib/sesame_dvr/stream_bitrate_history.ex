defmodule SesameDvr.StreamBitrateHistory do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Storage.RawFileIO

  @default_range "24h"
  @ranges %{
    "1h" => 60 * 60,
    "6h" => 6 * 60 * 60,
    "24h" => 24 * 60 * 60,
    "7d" => 7 * 24 * 60 * 60
  }
  @default_history_json_max_points 2_400
  @min_history_json_max_points 100
  @max_history_json_max_points 20_000
  @file_rewrite_interval_ms 10 * 60 * 1_000
  @call_timeout_ms 10_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def history(range \\ @default_range) do
    GenServer.call(__MODULE__, {:history, range}, @call_timeout_ms)
  end

  def history_json(range \\ @default_range, opts \\ []) do
    GenServer.call(__MODULE__, {:history_json, range, opts}, @call_timeout_ms)
  end

  def record_now do
    GenServer.call(__MODULE__, :record_now, @call_timeout_ms)
  end

  def sample_from_counters(
        current_counters,
        previous_counters,
        previous_unix_ms,
        now_ms,
        opts \\ []
      )
      when is_integer(now_ms) do
    previous_unix_ms = normalize_previous_unix_ms(previous_unix_ms, now_ms)
    interval_ms = max(now_ms - previous_unix_ms, 1)
    previous = counters_by_name(previous_counters)
    stream_limit = Keyword.get(opts, :stream_limit)
    collect_streams? = stream_limit != 0

    {streams, total_delta_bytes, total_delta_segments, stream_count, tracked_stream_count} =
      current_counters
      |> normalized_counters()
      |> Enum.reduce({[], 0, 0, 0, 0}, fn %{name: name} = stats,
                                          {streams, total_bytes, total_segments, stream_count,
                                           tracked_count} ->
        previous_stats = Map.get(previous, name, %{})
        delta_bytes = non_negative_delta(stats[:bytes], previous_stats[:bytes])
        delta_segments = non_negative_delta(stats[:segments], previous_stats[:segments])
        tracked_count = tracked_count + 1

        if delta_bytes > 0 or delta_segments > 0 do
          bytes_per_second = rate_per_second(delta_bytes, interval_ms)
          stream_count = stream_count + 1
          total_bytes = total_bytes + delta_bytes
          total_segments = total_segments + delta_segments

          streams =
            if collect_streams? do
              [
                %{
                  name: name,
                  bitsPerSecond: bytes_per_second * 8,
                  bytesPerSecond: bytes_per_second,
                  deltaBytes: delta_bytes,
                  deltaSegments: delta_segments,
                  totalBytes: integer_value(stats[:bytes]),
                  totalSegments: integer_value(stats[:segments]),
                  lastSegmentUnixMs: stats[:lastSegmentUnixMs]
                }
                | streams
              ]
            else
              streams
            end

          {streams, total_bytes, total_segments, stream_count, tracked_count}
        else
          {streams, total_bytes, total_segments, stream_count, tracked_count}
        end
      end)

    streams =
      streams
      |> Enum.sort_by(&{-&1.bitsPerSecond, &1.name})
      |> limit_streams(stream_limit)

    total_bytes_per_second = rate_per_second(total_delta_bytes, interval_ms)

    %{
      collectedAt: iso8601_ms(now_ms),
      unixMs: now_ms,
      intervalMs: interval_ms,
      streamCount: stream_count,
      trackedStreamCount: tracked_stream_count,
      returnedStreamCount: length(streams),
      totalBitsPerSecond: total_bytes_per_second * 8,
      totalBytesPerSecond: total_bytes_per_second,
      totalDeltaBytes: total_delta_bytes,
      totalDeltaSegments: total_delta_segments,
      streams: streams
    }
  end

  @impl true
  def init(opts) do
    path = Keyword.get(opts, :path, SesameDvr.stream_bitrate_history_path())

    interval_ms =
      opts
      |> Keyword.get(:interval_ms, SesameDvr.stream_bitrate_history_interval_ms())
      |> normalize_positive_integer(SesameDvr.stream_bitrate_history_interval_ms())

    retention_ms =
      opts
      |> Keyword.get(:retention_ms, SesameDvr.stream_bitrate_history_retention_ms())
      |> normalize_positive_integer(SesameDvr.stream_bitrate_history_retention_ms())

    detail_retention_ms =
      opts
      |> Keyword.get(
        :detail_retention_ms,
        SesameDvr.stream_bitrate_history_detail_retention_ms()
      )
      |> normalize_non_negative_integer(SesameDvr.stream_bitrate_history_detail_retention_ms())

    stream_limit =
      opts
      |> Keyword.get(:stream_limit, SesameDvr.stream_bitrate_history_stream_limit())
      |> normalize_non_negative_integer(SesameDvr.stream_bitrate_history_stream_limit())

    now_ms = System.system_time(:millisecond)

    state =
      %{
        path: path,
        interval_ms: interval_ms,
        retention_ms: retention_ms,
        detail_retention_ms: detail_retention_ms,
        stream_limit: stream_limit,
        samples: load_samples(path, retention_ms, detail_retention_ms, stream_limit),
        previous_counters: DiskFlowMetrics.archive_stream_counters(sort?: false),
        previous_unix_ms: now_ms,
        last_rewrite_ms: System.monotonic_time(:millisecond),
        history_json_cache: %{}
      }
      |> schedule_sample()

    {:ok, state}
  end

  @impl true
  def handle_call({:history, range}, _from, state) do
    state = if state.samples == [], do: record_sample(state), else: state
    {:reply, response(state, range, max_points: false), state}
  end

  def handle_call({:history_json, range, opts}, _from, state) do
    state = if state.samples == [], do: record_sample(state), else: state
    {json, state} = response_json(state, range, opts)
    {:reply, json, state}
  end

  @impl true
  def handle_call(:record_now, _from, state) do
    state = record_sample(state)
    {:reply, {:ok, List.first(state.samples)}, state}
  end

  @impl true
  def handle_info(:sample, state) do
    {:noreply, state |> record_sample() |> schedule_sample()}
  end

  defp schedule_sample(state, delay_ms \\ nil) do
    Process.send_after(self(), :sample, delay_ms || state.interval_ms)
    state
  end

  defp record_sample(state) do
    now_ms = System.system_time(:millisecond)
    current_counters = DiskFlowMetrics.archive_stream_counters(sort?: false)

    sample =
      sample_from_counters(
        current_counters,
        state.previous_counters,
        state.previous_unix_ms,
        now_ms,
        stream_limit: state.stream_limit
      )

    samples =
      trim_samples(
        [sample | state.samples],
        state.retention_ms,
        state.detail_retention_ms,
        state.stream_limit
      )

    state =
      state
      |> Map.put(:samples, samples)
      |> Map.put(:previous_counters, current_counters)
      |> Map.put(:previous_unix_ms, now_ms)
      |> Map.put(:history_json_cache, %{})

    persist_sample(state, sample)
  rescue
    error ->
      Logger.warning("Stream bitrate history sample failed: #{Exception.message(error)}")
      state
  catch
    kind, reason ->
      Logger.warning("Stream bitrate history sample failed: #{inspect({kind, reason})}")
      state
  end

  defp persist_sample(state, sample) do
    now_ms = System.monotonic_time(:millisecond)

    cond do
      state.samples == [] ->
        state

      now_ms - state.last_rewrite_ms >= @file_rewrite_interval_ms ->
        rewrite_file(state)
        %{state | last_rewrite_ms: now_ms}

      true ->
        append_sample(state.path, sample)
        state
    end
  end

  defp append_sample(path, sample) do
    case write_file(path, Jason.encode!(compact_sample(sample)) <> "\n", [:append]) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning("Failed to append stream bitrate history: #{inspect(reason)}")
    end
  rescue
    error ->
      Logger.warning("Failed to append stream bitrate history: #{Exception.message(error)}")
  end

  defp rewrite_file(state) do
    tmp_path = "#{state.path}.tmp"

    content =
      state.samples
      |> Enum.reverse()
      |> Enum.map_join("", &(Jason.encode!(compact_sample(&1)) <> "\n"))

    with :ok <- write_file(tmp_path, content, []),
         :ok <- RawFileIO.rename(tmp_path, state.path) do
      :ok
    else
      {:error, reason} ->
        _ = RawFileIO.rm(tmp_path)
        Logger.warning("Failed to rewrite stream bitrate history: #{inspect(reason)}")
    end
  rescue
    error ->
      Logger.warning("Failed to rewrite stream bitrate history: #{Exception.message(error)}")
  end

  defp write_file(path, content, modes) do
    # The history directory is stable after startup. Avoid mkdir_p on every
    # periodic sample and only repair the directory when the write proves it is
    # missing.
    case raw_write_file(path, content, modes) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(Path.dirname(path)) do
          raw_write_file(path, content, modes)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp raw_write_file(path, content, modes) do
    if :append in List.wrap(modes) do
      RawFileIO.append(path, content, source: :stream_bitrate_history_append)
    else
      RawFileIO.write(path, content)
    end
  end

  defp compact_sample(sample) do
    %{
      t: sample.unixMs,
      at: sample.collectedAt,
      i: sample.intervalMs,
      sc: sample.streamCount,
      tc: sample.trackedStreamCount,
      rsc: Map.get(sample, :returnedStreamCount, length(sample.streams || [])),
      bitps: sample.totalBitsPerSecond,
      bps: sample.totalBytesPerSecond,
      db: sample.totalDeltaBytes,
      ds: sample.totalDeltaSegments,
      s: Enum.map(sample.streams, &compact_stream_sample/1)
    }
  end

  defp compact_stream_sample(stream) do
    [
      stream.name,
      stream.bitsPerSecond,
      stream.bytesPerSecond,
      stream.deltaBytes,
      stream.deltaSegments,
      stream.totalBytes,
      stream.totalSegments,
      stream.lastSegmentUnixMs
    ]
  end

  defp response(state, range, opts) do
    {range_id, range_seconds} = normalize_range(range)
    now_ms = System.system_time(:millisecond)
    since_ms = now_ms - range_seconds * 1_000

    raw_samples =
      state.samples
      |> Enum.filter(&(map_value(&1, :unixMs) >= since_ms))
      |> Enum.reverse()

    samples = downsample_samples(raw_samples, history_max_points(opts))

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      range: %{id: range_id, seconds: range_seconds},
      ranges: ["1h", "6h", "24h", "7d"],
      intervalMs: state.interval_ms,
      retentionSeconds: div(state.retention_ms, 1_000),
      latest: List.last(raw_samples),
      sampleCount: length(raw_samples),
      returnedSampleCount: length(samples),
      downsampled: length(samples) < length(raw_samples),
      samples: samples
    }
  end

  defp response_json(state, range, opts) do
    {range_id, _range_seconds} = normalize_range(range)
    max_points = history_max_points(opts)
    cache_key = {range_id, latest_sample_key(state.samples), max_points}
    history_json_cache = Map.get(state, :history_json_cache, %{})

    case Map.get(history_json_cache, cache_key) do
      json when is_binary(json) ->
        {json, state}

      _other ->
        json = Jason.encode!(response(state, range_id, max_points: max_points))
        {json, Map.put(state, :history_json_cache, Map.put(history_json_cache, cache_key, json))}
    end
  end

  defp history_max_points(opts) do
    opts
    |> Keyword.get(:max_points, @default_history_json_max_points)
    |> normalize_history_max_points()
  end

  defp normalize_history_max_points(nil), do: @default_history_json_max_points
  defp normalize_history_max_points(false), do: nil

  defp normalize_history_max_points(value) when is_integer(value) and value > 0 do
    value
    |> max(@min_history_json_max_points)
    |> min(@max_history_json_max_points)
  end

  defp normalize_history_max_points(_value), do: @default_history_json_max_points

  defp downsample_samples(samples, nil), do: samples

  defp downsample_samples(samples, max_points) when is_integer(max_points) and max_points > 0 do
    total = length(samples)

    if total <= max_points do
      samples
    else
      bucket_count = max(div(max_points, 3), 1)
      bucket_size = max(ceil(total / bucket_count), 1)

      samples
      |> Enum.chunk_every(bucket_size)
      |> Enum.flat_map(&bucket_representative_samples/1)
      |> Enum.uniq_by(&map_value(&1, :unixMs))
      |> Enum.sort_by(&(map_value(&1, :unixMs) || 0))
    end
  end

  defp bucket_representative_samples([]), do: []
  defp bucket_representative_samples([sample]), do: [sample]

  defp bucket_representative_samples(samples) do
    [List.first(samples), max_bitrate_sample(samples), List.last(samples)]
  end

  defp max_bitrate_sample(samples) do
    Enum.max_by(samples, &(map_value(&1, :totalBitsPerSecond) || 0), fn -> List.first(samples) end)
  end

  defp latest_sample_key([]), do: nil
  defp latest_sample_key(samples), do: samples |> List.first() |> map_value(:unixMs)

  defp load_samples(path, retention_ms, detail_retention_ms, stream_limit) do
    now_ms = System.system_time(:millisecond)
    cutoff_ms = now_ms - retention_ms

    path
    |> File.stream!([], :line)
    |> Stream.flat_map(&decode_sample/1)
    |> Enum.filter(&(map_value(&1, :unixMs) >= cutoff_ms))
    |> Enum.map(&trim_sample_streams(&1, now_ms, detail_retention_ms, stream_limit))
  rescue
    _error -> []
  end

  defp decode_sample(line) do
    case Jason.decode(String.trim(line)) do
      {:ok, map} when is_map(map) -> [normalize_sample(map)]
      _other -> []
    end
  end

  defp normalize_sample(%{"t" => unix_ms} = map) do
    %{
      collectedAt: map["at"] || iso8601_ms(unix_ms),
      unixMs: unix_ms,
      intervalMs: integer_value(map["i"]),
      streamCount: integer_value(map["sc"]),
      trackedStreamCount: integer_value(map["tc"]),
      returnedStreamCount: integer_value(map["rsc"] || length(map["s"] || [])),
      totalBitsPerSecond: integer_value(map["bitps"]),
      totalBytesPerSecond: integer_value(map["bps"]),
      totalDeltaBytes: integer_value(map["db"]),
      totalDeltaSegments: integer_value(map["ds"]),
      streams: Enum.map(map["s"] || [], &normalize_stream_sample/1)
    }
  end

  defp normalize_sample(map) when is_map(map) do
    %{
      collectedAt: map["collectedAt"] || map[:collectedAt],
      unixMs: integer_value(map["unixMs"] || map[:unixMs]),
      intervalMs: integer_value(map["intervalMs"] || map[:intervalMs]),
      streamCount: integer_value(map["streamCount"] || map[:streamCount]),
      trackedStreamCount: integer_value(map["trackedStreamCount"] || map[:trackedStreamCount]),
      returnedStreamCount:
        integer_value(
          map["returnedStreamCount"] || map[:returnedStreamCount] ||
            length(map["streams"] || map[:streams] || [])
        ),
      totalBitsPerSecond: integer_value(map["totalBitsPerSecond"] || map[:totalBitsPerSecond]),
      totalBytesPerSecond: integer_value(map["totalBytesPerSecond"] || map[:totalBytesPerSecond]),
      totalDeltaBytes: integer_value(map["totalDeltaBytes"] || map[:totalDeltaBytes]),
      totalDeltaSegments: integer_value(map["totalDeltaSegments"] || map[:totalDeltaSegments]),
      streams: Enum.map(map["streams"] || map[:streams] || [], &normalize_stream_sample/1)
    }
    |> ensure_sample_collected_at()
  end

  defp ensure_sample_collected_at(%{collectedAt: value} = sample) when is_binary(value),
    do: sample

  defp ensure_sample_collected_at(%{unixMs: unix_ms} = sample),
    do: %{sample | collectedAt: iso8601_ms(unix_ms)}

  defp normalize_stream_sample([
         name,
         bitps,
         bps,
         delta_bytes,
         delta_segments,
         total_bytes,
         total_segments,
         last_ms
       ])
       when is_binary(name) do
    %{
      name: name,
      bitsPerSecond: integer_value(bitps),
      bytesPerSecond: integer_value(bps),
      deltaBytes: integer_value(delta_bytes),
      deltaSegments: integer_value(delta_segments),
      totalBytes: integer_value(total_bytes),
      totalSegments: integer_value(total_segments),
      lastSegmentUnixMs: optional_integer(last_ms)
    }
  end

  defp normalize_stream_sample(map) when is_map(map) do
    %{
      name: map["name"] || map[:name],
      bitsPerSecond: integer_value(map["bitsPerSecond"] || map[:bitsPerSecond]),
      bytesPerSecond: integer_value(map["bytesPerSecond"] || map[:bytesPerSecond]),
      deltaBytes: integer_value(map["deltaBytes"] || map[:deltaBytes]),
      deltaSegments: integer_value(map["deltaSegments"] || map[:deltaSegments]),
      totalBytes: integer_value(map["totalBytes"] || map[:totalBytes]),
      totalSegments: integer_value(map["totalSegments"] || map[:totalSegments]),
      lastSegmentUnixMs: optional_integer(map["lastSegmentUnixMs"] || map[:lastSegmentUnixMs])
    }
  end

  defp normalize_stream_sample(_other) do
    %{
      name: "",
      bitsPerSecond: 0,
      bytesPerSecond: 0,
      deltaBytes: 0,
      deltaSegments: 0,
      totalBytes: 0,
      totalSegments: 0,
      lastSegmentUnixMs: nil
    }
  end

  defp trim_samples(samples, retention_ms, detail_retention_ms, stream_limit) do
    now_ms = System.system_time(:millisecond)
    cutoff_ms = now_ms - retention_ms

    samples
    |> Enum.filter(&(map_value(&1, :unixMs) >= cutoff_ms))
    |> Enum.map(&trim_sample_streams(&1, now_ms, detail_retention_ms, stream_limit))
  end

  defp trim_sample_streams(sample, now_ms, detail_retention_ms, stream_limit) do
    unix_ms = map_value(sample, :unixMs) || now_ms
    detail_cutoff_ms = now_ms - detail_retention_ms

    cond do
      detail_retention_ms == 0 or unix_ms < detail_cutoff_ms ->
        sample
        |> Map.put(:streams, [])
        |> Map.put(:returnedStreamCount, 0)

      true ->
        streams = sample |> Map.get(:streams, []) |> limit_streams(stream_limit)

        sample
        |> Map.put(:streams, streams)
        |> Map.put(:returnedStreamCount, length(streams))
    end
  end

  defp limit_streams(streams, nil) when is_list(streams), do: streams

  defp limit_streams(streams, limit) when is_list(streams) and is_integer(limit) and limit >= 0 do
    Enum.take(streams, limit)
  end

  defp limit_streams(streams, _limit) when is_list(streams), do: streams
  defp limit_streams(_streams, _limit), do: []

  defp normalize_range(nil), do: normalize_range(@default_range)

  defp normalize_range(range) do
    range_id = if is_binary(range), do: range, else: to_string(range)

    case Map.fetch(@ranges, range_id) do
      {:ok, seconds} -> {range_id, seconds}
      :error -> {@default_range, Map.fetch!(@ranges, @default_range)}
    end
  end

  defp counters_by_name(counters) when is_list(counters) do
    counters
    |> Enum.flat_map(&normalize_counter/1)
    |> Map.new(fn counter -> {counter.name, Map.delete(counter, :name)} end)
  end

  defp counters_by_name(_counters), do: %{}

  defp normalized_counters(counters) when is_list(counters) do
    Enum.flat_map(counters, &normalize_counter/1)
  end

  defp normalized_counters(_counters), do: []

  defp normalize_counter(%{name: name} = counter) when is_binary(name) do
    [
      %{
        name: name,
        bytes: integer_value(counter[:bytes]),
        segments: integer_value(counter[:segments]),
        lastSegmentUnixMs: optional_integer(counter[:lastSegmentUnixMs])
      }
    ]
  end

  defp normalize_counter(%{"name" => name} = counter) when is_binary(name) do
    [
      %{
        name: name,
        bytes: integer_value(counter["bytes"]),
        segments: integer_value(counter["segments"]),
        lastSegmentUnixMs: optional_integer(counter["lastSegmentUnixMs"])
      }
    ]
  end

  defp normalize_counter(_counter), do: []

  defp normalize_previous_unix_ms(previous_unix_ms, now_ms)
       when is_integer(previous_unix_ms) and previous_unix_ms < now_ms,
       do: previous_unix_ms

  defp normalize_previous_unix_ms(_previous_unix_ms, now_ms), do: now_ms - 1

  defp non_negative_delta(current, previous) do
    max(integer_value(current) - integer_value(previous), 0)
  end

  defp rate_per_second(value, interval_ms) when interval_ms > 0 do
    div(integer_value(value) * 1_000, interval_ms)
  end

  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: trunc(value)
  defp integer_value(_value), do: 0

  defp optional_integer(value) when is_integer(value), do: value
  defp optional_integer(value) when is_float(value), do: trunc(value)
  defp optional_integer(_value), do: nil

  defp normalize_positive_integer(value, _fallback) when is_integer(value) and value > 0,
    do: value

  defp normalize_positive_integer(_value, fallback), do: fallback

  defp normalize_non_negative_integer(value, _fallback) when is_integer(value) and value >= 0,
    do: value

  defp normalize_non_negative_integer(_value, fallback), do: max(integer_value(fallback), 0)

  defp map_value(map, key) when is_map(map),
    do: Map.get(map, key) || Map.get(map, Atom.to_string(key))

  defp map_value(_map, _key), do: nil

  defp iso8601_ms(unix_ms) when is_integer(unix_ms) do
    unix_ms
    |> DateTime.from_unix!(:millisecond)
    |> DateTime.to_iso8601()
  end

  defp iso8601_ms(_unix_ms), do: DateTime.utc_now() |> DateTime.to_iso8601()
end
