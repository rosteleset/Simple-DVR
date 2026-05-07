defmodule SesameDvr.SegmentIndexBenchmark do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps

  @defaults %{
    segments: 10_000,
    iterations: 200,
    duration: 4,
    live_window: 60,
    range_seconds: 3_600,
    backend: "configured",
    timeout_ms: 60_000
  }

  def main(argv) do
    {opts, _args, invalid} =
      OptionParser.parse(argv,
        aliases: [
          s: :segments,
          i: :iterations,
          d: :duration,
          r: :root,
          o: :json_out
        ],
        strict: [
          segments: :integer,
          iterations: :integer,
          duration: :integer,
          live_window: :integer,
          range_seconds: :integer,
          backend: :string,
          camera: :string,
          root: :string,
          json_out: :string,
          timeout_ms: :integer,
          keep_root: :boolean,
          help: :boolean
        ]
      )

    if opts[:help] do
      IO.puts(usage())
      System.halt(0)
    end

    if invalid != [] do
      raise ArgumentError, "invalid options: #{inspect(invalid)}\n\n#{usage()}"
    end

    opts =
      @defaults
      |> Map.merge(Map.new(opts))
      |> validate_opts()

    run(opts)
  end

  defp usage do
    """
    Usage:
      mix run --no-start scripts/segment-index-benchmark.exs [options]

    Options:
      --segments, -s N       Synthetic segment count. Default: #{@defaults.segments}
      --iterations, -i N     Query iterations per measured operation. Default: #{@defaults.iterations}
      --duration, -d SEC     Segment duration seconds. Default: #{@defaults.duration}
      --live-window N        live_entries window. Default: #{@defaults.live_window}
      --range-seconds N      entries_in_range query width. Default: #{@defaults.range_seconds}
      --backend NAME         configured, elixir, or native. Default: configured
      --root, -r PATH        New or empty fixture root. Preserved by default.
      --camera NAME          Camera name. Default: unique bench camera
      --json-out, -o PATH    Write JSON result to path.
      --timeout-ms N         Initial index timeout. Default: #{@defaults.timeout_ms}
      --keep-root            Keep generated fixture root.
    """
  end

  defp validate_opts(opts) do
    opts
    |> positive_int!(:segments)
    |> positive_int!(:iterations)
    |> positive_int!(:duration)
    |> positive_int!(:live_window)
    |> positive_int!(:range_seconds)
    |> positive_int!(:timeout_ms)
    |> validate_backend!()
  end

  defp positive_int!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_integer(value) and value > 0 do
      opts
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a positive integer"
    end
  end

  defp validate_backend!(%{backend: backend} = opts)
       when backend in ["configured", "elixir", "native"],
       do: opts

  defp validate_backend!(_opts),
    do: raise(ArgumentError, "--backend must be configured, elixir, or native")

  defp run(opts) do
    user_supplied_root? = is_binary(opts[:root])

    root =
      opts[:root] ||
        Path.join(
          System.tmp_dir!(),
          "sesame-dvr-segment-index-bench-#{System.unique_integer([:positive])}"
        )

    camera_name = opts[:camera] || "bench-#{System.unique_integer([:positive])}"
    dvr_root = Path.join(root, "segments")
    camera = %Camera{name: camera_name, source: "rtsp://example.invalid/bench", retention_days: 7}
    config_path = Path.join(root, "config.json")

    previous_app_env = %{
      config_path: Application.get_env(:sesame_dvr, :config_path),
      start_runtime: Application.get_env(:sesame_dvr, :start_runtime)
    }

    prepare_root!(root, user_supplied_root?)
    write_config_file(config_path, root, camera, opts)
    Application.put_env(:sesame_dvr, :config_path, config_path)
    Application.put_env(:sesame_dvr, :start_runtime, false)

    {:ok, _started} = Application.ensure_all_started(:sesame_dvr)

    previous = capture_previous_state(previous_app_env)

    started_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    try do
      configure_runtime(opts, root, camera)

      {fixture_us, fixture} =
        timed(fn ->
          write_fixture(dvr_root, camera_name, opts[:segments], opts[:duration])
        end)

      {initial_refresh_us, pid} =
        timed(fn ->
          {:ok, pid} = SegmentIndex.start_link(camera)
          wait_for_total_count(camera_name, opts[:segments], opts[:timeout_ms])
          pid
        end)

      process_before = process_snapshot(pid)

      live =
        measure_query(pid, opts[:iterations], fn ->
          SegmentIndex.live_entries(camera_name, opts[:live_window])
        end)

      range_from = fixture.first_unix
      range_to = min(fixture.last_unix + opts[:duration], range_from + opts[:range_seconds])

      range =
        measure_query(pid, opts[:iterations], fn ->
          SegmentIndex.entries_in_range(camera_name, range_from, range_to)
        end)

      ranges =
        measure_query(pid, opts[:iterations], fn ->
          SegmentIndex.ranges(camera_name)
        end)

      process_after = process_snapshot(pid)
      state = :sys.get_state(pid)

      result = %{
        schema: "sesame-dvr-segment-index-benchmark-v1",
        startedAt: started_at,
        options:
          Map.take(opts, [
            :segments,
            :iterations,
            :duration,
            :live_window,
            :range_seconds,
            :backend
          ]),
        fixture: %{
          root: root,
          dvrRoot: dvr_root,
          camera: camera_name,
          firstUnix: fixture.first_unix,
          lastUnix: fixture.last_unix,
          writeMs: div(fixture_us, 1_000)
        },
        initialRefresh: %{
          ms: div(initial_refresh_us, 1_000),
          totalCount: SegmentIndex.live_entries(camera_name, 0).total_count,
          ranges: length(SegmentIndex.ranges(camera_name) || [])
        },
        queries: %{
          liveEntries: live,
          entriesInRange: range,
          ranges: ranges
        },
        process: %{
          before: process_before,
          after: process_after,
          totalCount: state.total_count,
          entriesArraySize: :array.size(state.entries_array),
          historicalEntries: length(state.historical_entries),
          recentHourBuckets: map_size(state.recent_hour_entries)
        }
      }

      emit_result(result, opts[:json_out])
      result
    after
      restore_previous_state(previous)

      unless Map.get(opts, :keep_root, false) or user_supplied_root? do
        File.rm_rf(root)
      end
    end
  end

  defp prepare_root!(root, false) do
    File.mkdir_p!(root)
  end

  defp prepare_root!(root, true) do
    case File.ls(root) do
      {:ok, []} ->
        :ok

      {:ok, _entries} ->
        raise ArgumentError,
              "--root must point to a new or empty directory; refusing to write benchmark fixture into #{root}"

      {:error, :enoent} ->
        File.mkdir_p!(root)

      {:error, reason} ->
        raise ArgumentError, "cannot inspect --root #{root}: #{:file.format_error(reason)}"
    end
  end

  defp capture_previous_state(previous_app_env) do
    %{
      store: :sys.get_state(Store),
      segment_index_backend: Application.get_env(:sesame_dvr, :segment_index_backend),
      segment_index_native: Application.get_env(:sesame_dvr, :segment_index_native),
      segment_index_refresh_ms: Application.get_env(:sesame_dvr, :segment_index_refresh_ms),
      segment_index_full_refresh_ms:
        Application.get_env(:sesame_dvr, :segment_index_full_refresh_ms),
      segment_index_event_driven: Application.get_env(:sesame_dvr, :segment_index_event_driven),
      segment_index_reconcile_check_ms:
        Application.get_env(:sesame_dvr, :segment_index_reconcile_check_ms),
      segment_index_snapshot_flush_segments:
        Application.get_env(:sesame_dvr, :segment_index_snapshot_flush_segments),
      config_path: previous_app_env.config_path,
      start_runtime: previous_app_env.start_runtime
    }
  end

  defp configure_runtime(opts, root, camera) do
    case opts[:backend] do
      "elixir" -> Application.put_env(:sesame_dvr, :segment_index_backend, :elixir)
      "native" -> Application.put_env(:sesame_dvr, :segment_index_backend, :native)
      "configured" -> :ok
    end

    Application.put_env(:sesame_dvr, :segment_index_refresh_ms, 3_600_000)
    Application.put_env(:sesame_dvr, :segment_index_full_refresh_ms, 3_600_000)
    Application.put_env(:sesame_dvr, :segment_index_event_driven, false)
    Application.put_env(:sesame_dvr, :segment_index_reconcile_check_ms, 3_600_000)
    Application.put_env(:sesame_dvr, :segment_index_snapshot_flush_segments, opts[:segments] + 1)

    config = %Config{
      dvr_root: root,
      segment_duration: opts[:duration],
      live_window: opts[:live_window],
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _state -> config end)
  end

  defp restore_previous_state(previous) do
    restore_env(:segment_index_backend, previous.segment_index_backend)
    restore_env(:segment_index_native, previous.segment_index_native)
    restore_env(:segment_index_refresh_ms, previous.segment_index_refresh_ms)
    restore_env(:segment_index_full_refresh_ms, previous.segment_index_full_refresh_ms)
    restore_env(:segment_index_event_driven, previous.segment_index_event_driven)
    restore_env(:segment_index_reconcile_check_ms, previous.segment_index_reconcile_check_ms)

    restore_env(
      :segment_index_snapshot_flush_segments,
      previous.segment_index_snapshot_flush_segments
    )

    restore_env(:config_path, previous.config_path)
    restore_env(:start_runtime, previous.start_runtime)

    if Process.whereis(Store) do
      :sys.replace_state(Store, fn _state -> previous.store end)
    end
  end

  defp restore_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp write_config_file(path, root, camera, opts) do
    body = %{
      dvrRoot: root,
      segmentDuration: opts[:duration],
      liveWindow: opts[:live_window],
      cameras: [
        %{
          name: camera.name,
          source: camera.source,
          enabled: true,
          retentionDays: camera.retention_days
        }
      ]
    }

    File.write!(path, Jason.encode!(body, pretty: true) <> "\n")
  end

  defp write_fixture(dvr_root, camera_name, segments, duration) do
    base = ~N[2026-01-01 00:00:00]
    File.mkdir_p!(Path.join(dvr_root, camera_name))

    {first_unix, last_unix, _dir} =
      Enum.reduce(0..(segments - 1), {nil, nil, nil}, fn index,
                                                         {first_unix, _last_unix, current_dir} ->
        naive = NaiveDateTime.add(base, index * duration, :second)
        segment_dir = segment_dir(dvr_root, camera_name, naive)

        if segment_dir != current_dir do
          File.mkdir_p!(segment_dir)
        end

        path = Path.join(segment_dir, segment_filename(naive))
        File.write!(path, "segment\n")

        {:ok, unix} = Timestamps.local_naive_to_unix(naive)
        {first_unix || unix, unix, segment_dir}
      end)

    %{first_unix: first_unix, last_unix: last_unix}
  end

  defp segment_dir(dvr_root, camera_name, naive) do
    day = naive |> NaiveDateTime.to_date() |> Date.to_iso8601()
    hour = naive.hour |> Integer.to_string() |> String.pad_leading(2, "0")
    Path.join([dvr_root, camera_name, day, hour])
  end

  defp segment_filename(naive) do
    date =
      naive
      |> NaiveDateTime.to_date()
      |> Date.to_iso8601(:basic)

    time =
      naive
      |> NaiveDateTime.to_time()
      |> Time.truncate(:second)
      |> Time.to_iso8601(:basic)

    "#{date}_#{time}.m4s"
  end

  defp wait_for_total_count(camera_name, expected, timeout_ms) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_wait_for_total_count(camera_name, expected, deadline)
  end

  defp do_wait_for_total_count(camera_name, expected, deadline) do
    count = SegmentIndex.live_entries(camera_name, 0).total_count

    cond do
      count == expected ->
        :ok

      System.monotonic_time(:millisecond) >= deadline ->
        raise "segment index timeout: expected #{expected}, got #{count}"

      true ->
        Process.sleep(25)
        do_wait_for_total_count(camera_name, expected, deadline)
    end
  end

  defp measure_query(pid, iterations, fun) do
    before_reductions = process_reductions(pid)

    samples =
      for _ <- 1..iterations do
        {us, _result} = timed(fun)
        us
      end

    after_reductions = process_reductions(pid)

    samples
    |> summarize_us()
    |> Map.put(:iterations, iterations)
    |> Map.put(:processReductionsDelta, reduction_delta(before_reductions, after_reductions))
  end

  defp timed(fun), do: :timer.tc(fun)

  defp summarize_us(samples) do
    sorted = Enum.sort(samples)

    %{
      minUs: List.first(sorted),
      p50Us: percentile(sorted, 0.50),
      p95Us: percentile(sorted, 0.95),
      p99Us: percentile(sorted, 0.99),
      maxUs: List.last(sorted),
      avgUs: div(Enum.sum(sorted), max(length(sorted), 1))
    }
  end

  defp percentile([], _ratio), do: nil

  defp percentile(sorted, ratio) do
    index =
      ((length(sorted) - 1) * ratio)
      |> Float.ceil()
      |> trunc()

    Enum.at(sorted, index)
  end

  defp process_snapshot(pid) do
    info =
      Process.info(pid, [:memory, :total_heap_size, :heap_size, :message_queue_len, :reductions])

    %{
      memoryBytes: Keyword.get(info, :memory),
      totalHeapWords: Keyword.get(info, :total_heap_size),
      heapWords: Keyword.get(info, :heap_size),
      messageQueueLen: Keyword.get(info, :message_queue_len),
      reductions: Keyword.get(info, :reductions)
    }
  end

  defp process_reductions(pid) do
    pid
    |> Process.info(:reductions)
    |> case do
      {:reductions, value} -> value
      _other -> nil
    end
  end

  defp reduction_delta(before_value, after_value)
       when is_integer(before_value) and is_integer(after_value),
       do: after_value - before_value

  defp reduction_delta(_before_value, _after_value), do: nil

  defp emit_result(result, nil) do
    IO.puts(Jason.encode!(result, pretty: true))
  end

  defp emit_result(result, path) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Jason.encode!(result, pretty: true) <> "\n")
    IO.puts("Wrote SegmentIndex benchmark: #{path}")
  end
end

SesameDvr.SegmentIndexBenchmark.main(System.argv())
