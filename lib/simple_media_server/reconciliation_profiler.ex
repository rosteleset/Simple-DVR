defmodule SimpleMediaServer.ReconciliationProfiler do
  @moduledoc false

  use GenServer

  @table :simple_media_server_reconciliation_profiler
  @default_duration_ms 0
  @max_duration_ms 60_000
  @default_limit 30
  @max_limit 200

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    create_table()
    {:ok, %{}}
  end

  def span(stage, metadata, fun)
      when is_map(metadata) and is_function(fun, 0) do
    started_at_us = System.monotonic_time(:microsecond)
    reductions_before = reductions()

    try do
      result = fun.()
      record(stage, metadata, started_at_us, reductions_before, :ok)
      result
    catch
      kind, reason ->
        record(stage, metadata, started_at_us, reductions_before, kind)
        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  def profile(opts \\ []) do
    duration_ms = opts |> Keyword.get(:duration_ms, @default_duration_ms) |> clamp_duration()
    limit = opts |> Keyword.get(:limit, @default_limit) |> clamp_limit()

    if duration_ms > 0 do
      interval_profile(duration_ms, limit)
    else
      cumulative_profile(limit)
    end
  end

  def reset do
    ensure_table()
    :ets.delete_all_objects(@table)
    :ets.insert(@table, {:started_at_ms, System.system_time(:millisecond)})
    :ok
  end

  defp interval_profile(duration_ms, limit) do
    started_at_ms = System.monotonic_time(:millisecond)
    before_counters = raw_counters()
    {before_beam_reductions, _since_last_call} = :erlang.statistics(:reductions)

    Process.sleep(duration_ms)

    {after_beam_reductions, _since_last_call} = :erlang.statistics(:reductions)
    after_counters = raw_counters()
    finished_at_ms = System.monotonic_time(:millisecond)
    interval_ms = max(finished_at_ms - started_at_ms, 0)

    after_counters
    |> diff_counters(before_counters)
    |> build_profile(%{
      mode: "interval",
      interval_ms: interval_ms,
      limit: limit,
      beam_reductions_delta: max(after_beam_reductions - before_beam_reductions, 0)
    })
  end

  defp cumulative_profile(limit) do
    started_at_ms = started_at_ms()
    interval_ms = max(System.system_time(:millisecond) - started_at_ms, 0)

    raw_counters()
    |> build_profile(%{
      mode: "cumulative",
      interval_ms: interval_ms,
      limit: limit,
      beam_reductions_delta: nil
    })
  end

  defp build_profile(counters, opts) do
    total = Map.get(counters, :total, zero_stats())
    interval_ms = opts.interval_ms

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      startedAt: started_at_ms() |> DateTime.from_unix!(:millisecond) |> DateTime.to_iso8601(),
      mode: opts.mode,
      intervalMs: interval_ms,
      measurement: %{
        cpuProxy: "beam_reductions",
        wallTime: "sum_of_completed_reconciliation_spans",
        note:
          "BEAM does not expose exact per-operation OS CPU time; reductions are the CPU proxy for BEAM code, while wallMs can include filesystem wait."
      },
      summary: summary_stats(total, interval_ms, opts.beam_reductions_delta),
      byStage: group_rows(counters, :stage, opts.limit, total.reductions, interval_ms),
      byCamera: group_rows(counters, :camera, opts.limit, total.reductions, interval_ms),
      byCameraStage:
        group_rows(counters, :camera_stage, opts.limit, total.reductions, interval_ms)
    }
  end

  defp summary_stats(stats, interval_ms, beam_reductions_delta) do
    stats
    |> stats_payload(interval_ms, stats.reductions)
    |> Map.merge(%{
      beamReductionsDelta: beam_reductions_delta,
      beamPercent: percent(stats.reductions, beam_reductions_delta)
    })
  end

  defp group_rows(counters, group, limit, total_reductions, interval_ms) do
    counters
    |> Enum.flat_map(&group_row(&1, group, total_reductions, interval_ms))
    |> Enum.sort_by(& &1.reductions, :desc)
    |> Enum.take(limit)
  end

  defp group_row({{:stage, stage}, stats}, :stage, total_reductions, interval_ms) do
    [Map.put(stats_payload(stats, interval_ms, total_reductions), :stage, stage)]
  end

  defp group_row({{:camera, camera}, stats}, :camera, total_reductions, interval_ms) do
    [Map.put(stats_payload(stats, interval_ms, total_reductions), :camera, camera)]
  end

  defp group_row(
         {{:camera_stage, camera, stage}, stats},
         :camera_stage,
         total_reductions,
         interval_ms
       ) do
    [
      stats
      |> stats_payload(interval_ms, total_reductions)
      |> Map.merge(%{camera: camera, stage: stage})
    ]
  end

  defp group_row(_counter, _group, _total_reductions, _interval_ms), do: []

  defp stats_payload(stats, interval_ms, total_reductions) do
    %{
      events: stats.events,
      failures: stats.failures,
      wallMs: round_float(stats.wall_us / 1_000),
      avgWallMs: avg(stats.wall_us / 1_000, stats.events),
      reductions: stats.reductions,
      reductionsPerSecond: per_second(stats.reductions, interval_ms),
      reductionsPerEvent: avg(stats.reductions, stats.events),
      percent: percent(stats.reductions, total_reductions)
    }
  end

  defp raw_counters do
    ensure_table()

    @table
    |> :ets.tab2list()
    |> Enum.reduce(%{}, fn
      {{:counter, key}, events, wall_us, reductions, failures}, acc ->
        Map.put(acc, key, %{
          events: events,
          wall_us: wall_us,
          reductions: reductions,
          failures: failures
        })

      _other, acc ->
        acc
    end)
  end

  defp diff_counters(after_counters, before_counters) do
    after_counters
    |> Enum.reduce(%{}, fn {key, after_stats}, acc ->
      before_stats = Map.get(before_counters, key, zero_stats())

      diff = %{
        events: max(after_stats.events - before_stats.events, 0),
        wall_us: max(after_stats.wall_us - before_stats.wall_us, 0),
        reductions: max(after_stats.reductions - before_stats.reductions, 0),
        failures: max(after_stats.failures - before_stats.failures, 0)
      }

      if diff.events == 0 and diff.reductions == 0 and diff.wall_us == 0 do
        acc
      else
        Map.put(acc, key, diff)
      end
    end)
  end

  defp zero_stats do
    %{events: 0, wall_us: 0, reductions: 0, failures: 0}
  end

  defp record(stage, metadata, started_at_us, reductions_before, outcome) do
    ensure_table()

    elapsed_us = max(System.monotonic_time(:microsecond) - started_at_us, 0)
    reductions_delta = max(reductions() - reductions_before, 0)
    failures = if outcome == :ok, do: 0, else: 1
    stage = normalize_dimension(stage)
    camera = normalize_dimension(Map.get(metadata, :camera))

    increment(:total, elapsed_us, reductions_delta, failures)
    increment({:stage, stage}, elapsed_us, reductions_delta, failures)
    increment({:camera, camera}, elapsed_us, reductions_delta, failures)
    increment({:camera_stage, camera, stage}, elapsed_us, reductions_delta, failures)
  end

  defp increment(key, wall_us, reductions, failures) do
    :ets.update_counter(
      @table,
      {:counter, key},
      [{2, 1}, {3, wall_us}, {4, reductions}, {5, failures}],
      {{:counter, key}, 0, 0, 0, 0}
    )
  end

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        create_table()

      _table ->
        :ok
    end

    :ets.insert_new(@table, {:started_at_ms, System.system_time(:millisecond)})
    :ok
  end

  defp create_table do
    try do
      :ets.new(@table, [
        :named_table,
        :public,
        :set,
        {:read_concurrency, true},
        {:write_concurrency, true}
      ])
    rescue
      ArgumentError -> :ok
    end

    :ets.insert_new(@table, {:started_at_ms, System.system_time(:millisecond)})
    :ok
  end

  defp started_at_ms do
    ensure_table()

    case :ets.lookup(@table, :started_at_ms) do
      [{:started_at_ms, started_at_ms}] -> started_at_ms
      _other -> System.system_time(:millisecond)
    end
  end

  defp clamp_duration(duration_ms) when is_integer(duration_ms) and duration_ms > 0 do
    duration_ms
    |> max(100)
    |> min(@max_duration_ms)
  end

  defp clamp_duration(_duration_ms), do: @default_duration_ms

  defp clamp_limit(limit) when is_integer(limit) do
    limit
    |> max(1)
    |> min(@max_limit)
  end

  defp clamp_limit(_limit), do: @default_limit

  defp normalize_dimension(value) when is_binary(value), do: value
  defp normalize_dimension(value) when is_atom(value), do: Atom.to_string(value)
  defp normalize_dimension(nil), do: "unknown"
  defp normalize_dimension(value), do: inspect(value)

  defp reductions do
    {:reductions, reductions} = Process.info(self(), :reductions)
    reductions
  end

  defp per_second(value, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    round_float(value * 1_000 / interval_ms)
  end

  defp per_second(_value, _interval_ms), do: 0.0

  defp avg(_value, 0), do: 0.0
  defp avg(value, count), do: round_float(value / count)

  defp percent(_value, nil), do: nil
  defp percent(_value, 0), do: 0.0
  defp percent(value, total), do: round_float(value * 100 / total)

  defp round_float(value) when is_float(value), do: Float.round(value, 3)
  defp round_float(value) when is_integer(value), do: value * 1.0
end
