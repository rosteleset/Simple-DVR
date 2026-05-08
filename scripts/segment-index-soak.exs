defmodule SesameDvr.SegmentIndexSoak do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex

  @defaults %{
    backend: "native",
    cameras: 4,
    segments: 10_000,
    segment_duration: 4,
    live_window: 60,
    range_seconds: 3_600,
    soak_seconds: 300,
    operation_delay_ms: 10,
    append_every_ms: 1_000,
    archive_change_every_ms: 0,
    timeout_ms: 60_000,
    assert_native_resource: true
  }

  @operations [
    :live_entries,
    :entries_in_range,
    :ranges,
    :latest_entry,
    :archive_playlist,
    :live_playlist
  ]

  @latency_buckets [
    100,
    250,
    500,
    1_000,
    2_000,
    5_000,
    10_000,
    25_000,
    50_000,
    100_000,
    250_000,
    500_000,
    1_000_000,
    5_000_000,
    :infinity
  ]

  def main(argv) do
    {opts, _args, invalid} =
      OptionParser.parse(argv,
        aliases: [
          b: :backend,
          c: :cameras,
          s: :segments,
          d: :soak_seconds,
          r: :root,
          o: :json_out
        ],
        strict: [
          backend: :string,
          cameras: :integer,
          segments: :integer,
          segment_duration: :integer,
          live_window: :integer,
          range_seconds: :integer,
          soak_seconds: :integer,
          operation_delay_ms: :integer,
          append_every_ms: :integer,
          archive_change_every_ms: :integer,
          timeout_ms: :integer,
          root: :string,
          json_out: :string,
          keep_root: :boolean,
          assert_native_resource: :boolean,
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
      mix run --no-start scripts/segment-index-soak.exs [options]

    Options:
      --backend, -b NAME              configured, elixir, or native. Default: #{@defaults.backend}
      --cameras, -c N                 Synthetic camera count. Default: #{@defaults.cameras}
      --segments, -s N                Initial segments per camera. Default: #{@defaults.segments}
      --segment-duration N            Segment duration seconds. Default: #{@defaults.segment_duration}
      --live-window N                 live_entries window. Default: #{@defaults.live_window}
      --range-seconds N               archive query width. Default: #{@defaults.range_seconds}
      --soak-seconds, -d N            Soak runtime. Default: #{@defaults.soak_seconds}
      --operation-delay-ms N          Sleep between operations. Default: #{@defaults.operation_delay_ms}
      --append-every-ms N             Append one synthetic segment every N ms; 0 disables. Default: #{@defaults.append_every_ms}
      --archive-change-every-ms N     Trigger archive_changed every N ms; 0 disables. Default: #{@defaults.archive_change_every_ms}
      --timeout-ms N                  Initial/final index wait timeout. Default: #{@defaults.timeout_ms}
      --root, -r PATH                 New or empty fixture root. Preserved by default.
      --json-out, -o PATH             Write JSON report to path.
      --keep-root                     Keep generated fixture root.
      --assert-native-resource BOOL   Fail if native resource is missing when backend=native. Default: true
    """
  end

  defp validate_opts(opts) do
    opts
    |> validate_backend!()
    |> positive_int!(:cameras)
    |> positive_int!(:segments)
    |> positive_int!(:segment_duration)
    |> positive_int!(:live_window)
    |> positive_int!(:range_seconds)
    |> positive_int!(:soak_seconds)
    |> non_negative_int!(:operation_delay_ms)
    |> non_negative_int!(:append_every_ms)
    |> non_negative_int!(:archive_change_every_ms)
    |> positive_int!(:timeout_ms)
  end

  defp validate_backend!(%{backend: backend} = opts)
       when backend in ["configured", "elixir", "native"],
       do: opts

  defp validate_backend!(_opts),
    do: raise(ArgumentError, "--backend must be configured, elixir, or native")

  defp positive_int!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_integer(value) and value > 0 do
      opts
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a positive integer"
    end
  end

  defp non_negative_int!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_integer(value) and value >= 0 do
      opts
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a non-negative integer"
    end
  end

  defp run(opts) do
    Process.flag(:trap_exit, true)

    user_supplied_root? = is_binary(opts[:root])

    root =
      opts[:root] ||
        Path.join(
          System.tmp_dir!(),
          "sesame-dvr-segment-index-soak-#{System.unique_integer([:positive])}"
        )

    dvr_root = Path.join(root, "segments")
    config_path = Path.join(root, "config.json")

    previous_app_env = %{
      config_path: Application.get_env(:sesame_dvr, :config_path),
      start_runtime: Application.get_env(:sesame_dvr, :start_runtime)
    }

    prepare_root!(root, user_supplied_root?)

    cameras =
      for index <- 1..opts[:cameras] do
        %Camera{
          name: "soak-cam-#{index}",
          source: "rtsp://example.invalid/soak/#{index}",
          retention_days: 7
        }
      end

    write_config_file(config_path, root, cameras, opts)
    Application.put_env(:sesame_dvr, :config_path, config_path)
    Application.put_env(:sesame_dvr, :start_runtime, false)

    {:ok, _started} = Application.ensure_all_started(:sesame_dvr)

    previous = capture_previous_state(previous_app_env)
    started_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    try do
      configure_runtime(opts, root, cameras)

      {fixture_us, fixtures} =
        timed(fn ->
          cameras
          |> Enum.with_index()
          |> Map.new(fn {camera, index} ->
            fixture =
              write_fixture(
                dvr_root,
                camera.name,
                opts[:segments],
                opts[:segment_duration],
                index * opts[:segment_duration]
              )

            {camera.name, fixture}
          end)
        end)

      runtimes =
        cameras
        |> Enum.map(fn camera ->
          {:ok, pid} = SegmentIndex.start_link(camera)
          ref = Process.monitor(pid)
          fixture = Map.fetch!(fixtures, camera.name)

          runtime = %{
            camera: camera,
            pid: pid,
            ref: ref,
            expected_count: opts[:segments],
            next_index: opts[:segments],
            fixture: fixture
          }

          wait_for_total_count(camera.name, opts[:segments], opts[:timeout_ms])
          runtime
        end)

      assert_native_resource!(opts, runtimes)

      config = Store.get()
      initial_process = process_snapshots(runtimes)
      start_ms = System.monotonic_time(:millisecond)

      soak =
        do_soak(
          %{
            config: config,
            runtimes: runtimes,
            operation_index: 0,
            append_due_ms: next_due(start_ms, opts[:append_every_ms]),
            archive_change_due_ms: next_due(start_ms, opts[:archive_change_every_ms]),
            stats: initial_stats(),
            errors: [],
            started_ms: start_ms
          },
          start_ms + opts[:soak_seconds] * 1_000,
          opts
        )

      final_runtimes =
        Enum.map(soak.runtimes, fn runtime ->
          wait_for_total_count(runtime.camera.name, runtime.expected_count, opts[:timeout_ms])
          runtime
        end)

      assert_native_resource!(opts, final_runtimes)

      result = %{
        schema: "sesame-dvr-segment-index-soak-v1",
        status: if(soak.errors == [], do: "ok", else: "error"),
        startedAt: started_at,
        finishedAt: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
        options:
          Map.take(opts, [
            :backend,
            :cameras,
            :segments,
            :segment_duration,
            :live_window,
            :range_seconds,
            :soak_seconds,
            :operation_delay_ms,
            :append_every_ms,
            :archive_change_every_ms,
            :timeout_ms,
            :assert_native_resource
          ]),
        fixture: %{
          root: root,
          dvrRoot: dvr_root,
          writeMs: div(fixture_us, 1_000)
        },
        nativeResource: native_resource_summary(final_runtimes),
        expectedCounts:
          Map.new(final_runtimes, fn runtime ->
            {runtime.camera.name, runtime.expected_count}
          end),
        observedCounts:
          Map.new(final_runtimes, fn runtime ->
            snapshot = SegmentIndex.live_entries(runtime.camera.name, 0)
            {runtime.camera.name, snapshot.total_count}
          end),
        process: %{
          initial: initial_process,
          final: process_snapshots(final_runtimes)
        },
        operations: finalize_stats(soak.stats),
        errors: Enum.reverse(soak.errors)
      }

      emit_result(result, opts[:json_out])

      if result.status == "ok" do
        result
      else
        raise "SegmentIndex soak failed; see JSON report"
      end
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
              "--root must point to a new or empty directory; refusing to write soak fixture into #{root}"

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

  defp configure_runtime(opts, root, cameras) do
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
      segment_duration: opts[:segment_duration],
      live_window: opts[:live_window],
      cameras: cameras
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

  defp write_config_file(path, root, cameras, opts) do
    body = %{
      dvrRoot: root,
      segmentDuration: opts[:segment_duration],
      liveWindow: opts[:live_window],
      cameras:
        Enum.map(cameras, fn camera ->
          %{
            name: camera.name,
            source: camera.source,
            enabled: true,
            retentionDays: camera.retention_days
          }
        end)
    }

    File.write!(path, Jason.encode!(body, pretty: true) <> "\n")
  end

  defp write_fixture(dvr_root, camera_name, segments, duration, offset_seconds) do
    base = NaiveDateTime.add(~N[2026-01-01 00:00:00], offset_seconds, :second)
    File.mkdir_p!(Path.join(dvr_root, camera_name))

    {first_unix, last_unix, _dir} =
      Enum.reduce(0..(segments - 1), {nil, nil, nil}, fn index,
                                                         {first_unix, _last_unix, current_dir} ->
        {full_path, unix, segment_dir} =
          write_segment(dvr_root, camera_name, base, index, duration)

        if segment_dir != current_dir do
          File.mkdir_p!(segment_dir)
        end

        File.write!(full_path, "segment\n")
        {first_unix || unix, unix, segment_dir}
      end)

    %{first_unix: first_unix, last_unix: last_unix, base: base}
  end

  defp append_segment(runtime, dvr_root, duration) do
    {full_path, unix, _segment_dir} =
      write_segment(
        dvr_root,
        runtime.camera.name,
        runtime.fixture.base,
        runtime.next_index,
        duration
      )

    File.mkdir_p!(Path.dirname(full_path))
    File.write!(full_path, "segment\n")

    SegmentIndex.segment_created(runtime.camera.name, full_path, %{
      duration: duration,
      duration_exact: true
    })

    %{
      runtime
      | expected_count: runtime.expected_count + 1,
        next_index: runtime.next_index + 1,
        fixture: %{runtime.fixture | last_unix: unix}
    }
  end

  defp write_segment(dvr_root, camera_name, base, index, duration) do
    naive = NaiveDateTime.add(base, index * duration, :second)
    segment_dir = segment_dir(dvr_root, camera_name, naive)
    path = Path.join(segment_dir, segment_filename(naive))
    {:ok, unix} = Timestamps.local_naive_to_unix(naive)
    {path, unix, segment_dir}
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

  defp do_soak(state, deadline_ms, opts) do
    now_ms = System.monotonic_time(:millisecond)
    state = drain_process_messages(state)

    cond do
      state.errors != [] ->
        state

      now_ms >= deadline_ms ->
        state

      true ->
        state
        |> maybe_append_segment(now_ms, opts)
        |> maybe_archive_changed(now_ms, opts)
        |> run_operation(opts)
        |> maybe_sleep(opts[:operation_delay_ms])
        |> do_soak(deadline_ms, opts)
    end
  end

  defp maybe_append_segment(%{append_due_ms: nil} = state, _now_ms, _opts), do: state

  defp maybe_append_segment(%{append_due_ms: due_ms} = state, now_ms, opts)
       when now_ms >= due_ms do
    runtime_index = rem(state.operation_index, length(state.runtimes))
    {runtime, runtimes} = pop_runtime(state.runtimes, runtime_index)

    next_runtime =
      append_segment(runtime, Config.segments_root(Store.get()), opts[:segment_duration])

    %{state | runtimes: List.insert_at(runtimes, runtime_index, next_runtime)}
    |> update_stats(:append_segment, 0)
    |> Map.put(:append_due_ms, next_due(now_ms, opts[:append_every_ms]))
  rescue
    error ->
      add_error(state, :append_segment, Exception.format(:error, error, __STACKTRACE__))
  end

  defp maybe_append_segment(state, _now_ms, _opts), do: state

  defp maybe_archive_changed(%{archive_change_due_ms: nil} = state, _now_ms, _opts), do: state

  defp maybe_archive_changed(%{archive_change_due_ms: due_ms} = state, now_ms, opts)
       when now_ms >= due_ms do
    runtime = Enum.at(state.runtimes, rem(state.operation_index, length(state.runtimes)))
    SegmentIndex.archive_changed(runtime.camera.name, "segment-index-soak")

    state
    |> update_stats(:archive_changed, 0)
    |> Map.put(:archive_change_due_ms, next_due(now_ms, opts[:archive_change_every_ms]))
  rescue
    error ->
      add_error(state, :archive_changed, Exception.format(:error, error, __STACKTRACE__))
  end

  defp maybe_archive_changed(state, _now_ms, _opts), do: state

  defp run_operation(state, opts) do
    operation = Enum.at(@operations, rem(state.operation_index, length(@operations)))
    runtime = Enum.at(state.runtimes, rem(state.operation_index, length(state.runtimes)))

    try do
      {us, result} =
        timed(fn ->
          perform_operation(operation, state.config, runtime, opts, state.operation_index)
        end)

      case result do
        :ok ->
          state
          |> update_stats(operation, us)
          |> Map.update!(:operation_index, &(&1 + 1))

        {:error, reason} ->
          state
          |> update_stats(operation, us)
          |> add_error(operation, reason)
          |> Map.update!(:operation_index, &(&1 + 1))
      end
    rescue
      error ->
        state
        |> add_error(operation, Exception.format(:error, error, __STACKTRACE__))
        |> Map.update!(:operation_index, &(&1 + 1))
    end
  end

  defp perform_operation(:live_entries, _config, runtime, opts, _operation_index) do
    case SegmentIndex.live_entries(runtime.camera.name, opts[:live_window]) do
      %{entries: entries, total_count: total_count}
      when is_list(entries) and is_integer(total_count) ->
        if total_count <= runtime.expected_count,
          do: :ok,
          else: {:error, "live_entries_count_too_high"}

      other ->
        {:error, "invalid_live_entries:#{inspect(other)}"}
    end
  end

  defp perform_operation(:entries_in_range, _config, runtime, opts, operation_index) do
    {from_unix, to_unix} = range_window(runtime, opts, operation_index)

    case SegmentIndex.entries_in_range(runtime.camera.name, from_unix, to_unix) do
      entries when is_list(entries) ->
        if Enum.all?(entries, &(&1.unix >= from_unix and &1.unix <= to_unix)) do
          :ok
        else
          {:error, "entries_in_range_out_of_bounds"}
        end

      other ->
        {:error, "invalid_entries_in_range:#{inspect(other)}"}
    end
  end

  defp perform_operation(:ranges, _config, runtime, _opts, _operation_index) do
    case SegmentIndex.ranges(runtime.camera.name) do
      ranges when is_list(ranges) -> :ok
      other -> {:error, "invalid_ranges:#{inspect(other)}"}
    end
  end

  defp perform_operation(:latest_entry, _config, runtime, _opts, _operation_index) do
    case SegmentIndex.latest_entry(runtime.camera.name) do
      nil -> {:error, "missing_latest_entry"}
      %{relative: relative, unix: unix} when is_binary(relative) and is_integer(unix) -> :ok
      other -> {:error, "invalid_latest_entry:#{inspect(other)}"}
    end
  end

  defp perform_operation(:archive_playlist, _config, runtime, opts, operation_index) do
    {from_unix, to_unix} = range_window(runtime, opts, operation_index)

    case SegmentIndex.archive_playlist(runtime.camera.name, from_unix, to_unix) do
      {:ok, playlist} when is_binary(playlist) ->
        validate_playlist(playlist)

      other ->
        {:error, "archive_playlist_error:#{inspect(other)}"}
    end
  end

  defp perform_operation(:live_playlist, _config, runtime, opts, _operation_index) do
    case SegmentIndex.live_playlist(runtime.camera.name, opts[:live_window]) do
      {:ok, playlist} when is_binary(playlist) ->
        validate_playlist(playlist)

      other ->
        {:error, "live_playlist_error:#{inspect(other)}"}
    end
  end

  defp validate_playlist(playlist) do
    if String.starts_with?(playlist, "#EXTM3U\n") do
      :ok
    else
      {:error, "invalid_playlist"}
    end
  end

  defp range_window(runtime, opts, operation_index) do
    first_unix = runtime.fixture.first_unix
    last_unix = runtime.fixture.last_unix
    max_from = max(first_unix, last_unix - opts[:range_seconds])
    span = max(max_from - first_unix + 1, 1)
    offset = rem(operation_index * opts[:segment_duration] * 17, span)
    from_unix = first_unix + offset
    to_unix = min(last_unix + opts[:segment_duration], from_unix + opts[:range_seconds])
    {from_unix, to_unix}
  end

  defp drain_process_messages(state) do
    receive do
      {:DOWN, _ref, :process, pid, reason} ->
        drain_process_messages(
          add_error(state, :segment_index_process, "down #{inspect(pid)} #{inspect(reason)}")
        )

      {:EXIT, pid, reason} when reason != :normal ->
        drain_process_messages(
          add_error(state, :segment_index_process, "exit #{inspect(pid)} #{inspect(reason)}")
        )

      {:EXIT, _pid, :normal} ->
        drain_process_messages(state)
    after
      0 -> state
    end
  end

  defp pop_runtime(runtimes, index) do
    {left, [runtime | right]} = Enum.split(runtimes, index)
    {runtime, left ++ right}
  end

  defp next_due(_now_ms, 0), do: nil
  defp next_due(now_ms, interval_ms), do: now_ms + interval_ms

  defp maybe_sleep(state, 0), do: state

  defp maybe_sleep(state, delay_ms) do
    Process.sleep(delay_ms)
    state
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
        raise "segment index timeout for #{camera_name}: expected #{expected}, got #{count}"

      true ->
        Process.sleep(25)
        do_wait_for_total_count(camera_name, expected, deadline)
    end
  end

  defp assert_native_resource!(%{assert_native_resource: true}, runtimes) do
    if SesameDvr.segment_index_native?() do
      unless NativeSegmentIndex.enabled?() do
        raise "native SegmentIndex backend is requested but native NIF is unavailable"
      end

      case Enum.reject(runtimes, &native_resource_present?/1) do
        [] ->
          :ok

        missing ->
          names = Enum.map_join(missing, ", ", & &1.camera.name)
          raise "native SegmentIndex resource missing for #{names}"
      end
    else
      :ok
    end
  end

  defp assert_native_resource!(_opts, _runtimes), do: :ok

  defp native_resource_present?(runtime) do
    runtime.pid
    |> :sys.get_state()
    |> Map.get(:native_resource)
    |> is_nil()
    |> Kernel.not()
  end

  defp native_resource_summary(runtimes) do
    Map.new(runtimes, fn runtime ->
      {runtime.camera.name, native_resource_present?(runtime)}
    end)
  end

  defp process_snapshots(runtimes) do
    Map.new(runtimes, fn runtime ->
      {runtime.camera.name, process_snapshot(runtime.pid)}
    end)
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

  defp initial_stats do
    %{
      total: 0,
      byOperation: %{}
    }
  end

  defp update_stats(state, operation, us) do
    %{state | stats: update_stats_value(state.stats, operation, us)}
  end

  defp update_stats_value(stats, operation, us) do
    by_operation =
      Map.update(
        stats.byOperation,
        operation,
        add_sample(empty_operation_stats(), us),
        fn current ->
          add_sample(current, us)
        end
      )

    %{stats | total: stats.total + 1, byOperation: by_operation}
  end

  defp empty_operation_stats do
    %{
      count: 0,
      minUs: nil,
      maxUs: nil,
      sumUs: 0,
      buckets: Map.new(@latency_buckets, &{bucket_key(&1), 0})
    }
  end

  defp add_sample(stats, us) do
    bucket =
      bucket_key(
        Enum.find(@latency_buckets, fn bucket -> bucket == :infinity or us <= bucket end)
      )

    %{
      stats
      | count: stats.count + 1,
        minUs: min_value(stats.minUs, us),
        maxUs: max_value(stats.maxUs, us),
        sumUs: stats.sumUs + us,
        buckets: Map.update!(stats.buckets, bucket, &(&1 + 1))
    }
  end

  defp finalize_stats(stats) do
    by_operation =
      Map.new(stats.byOperation, fn {operation, op_stats} ->
        {operation, finalize_operation_stats(op_stats)}
      end)

    %{total: stats.total, byOperation: by_operation}
  end

  defp finalize_operation_stats(%{count: count} = stats) do
    stats
    |> Map.put(:avgUs, div(stats.sumUs, max(count, 1)))
    |> Map.put(:p50Us, percentile_from_buckets(stats, 0.50))
    |> Map.put(:p95Us, percentile_from_buckets(stats, 0.95))
    |> Map.put(:p99Us, percentile_from_buckets(stats, 0.99))
  end

  defp percentile_from_buckets(%{count: 0}, _ratio), do: nil

  defp percentile_from_buckets(stats, ratio) do
    target = max(1, ceil(stats.count * ratio))

    {_seen, bucket} =
      Enum.reduce_while(@latency_buckets, {0, :infinity}, fn bucket, {seen, _current} ->
        key = bucket_key(bucket)
        next_seen = seen + Map.get(stats.buckets, key, 0)

        if next_seen >= target do
          {:halt, {next_seen, bucket}}
        else
          {:cont, {next_seen, bucket}}
        end
      end)

    bucket
  end

  defp bucket_key(:infinity), do: "inf"
  defp bucket_key(value), do: Integer.to_string(value)

  defp min_value(nil, value), do: value
  defp min_value(current, value), do: min(current, value)

  defp max_value(nil, value), do: value
  defp max_value(current, value), do: max(current, value)

  defp add_error(state, operation, reason) do
    error = %{
      operation: to_string(operation),
      reason: to_string(reason),
      at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    }

    %{state | errors: [error | Enum.take(state.errors, 19)]}
  end

  defp timed(fun), do: :timer.tc(fun)

  defp emit_result(result, nil) do
    IO.puts(Jason.encode!(result, pretty: true))
  end

  defp emit_result(result, path) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Jason.encode!(result, pretty: true) <> "\n")
    IO.puts("Wrote SegmentIndex soak report: #{path}")
  end
end

SesameDvr.SegmentIndexSoak.main(System.argv())
