defmodule SesameDvr.DVR.SegmentIndexDiagnostics do
  @moduledoc false

  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex

  @default_iterations 20
  @max_iterations 200
  @default_range_seconds 3_600
  @max_range_seconds 86_400
  @state_timeout_ms 250
  @operations [
    :live_entries,
    :entries_in_range,
    :ranges,
    :latest_entry,
    :archive_playlist,
    :live_playlist
  ]

  def profile(opts \\ []) do
    opts = profile_opts(opts)
    config = Store.get()
    started_at_ms = System.monotonic_time(:millisecond)

    cameras =
      config.cameras
      |> Enum.take(opts.camera_limit)
      |> Enum.map(&camera_profile(config, &1, opts))

    finished_at_ms = System.monotonic_time(:millisecond)

    %{
      schema: "sesame-dvr-segment-index-live-profile-v1",
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      elapsedMs: max(finished_at_ms - started_at_ms, 0),
      backend: SesameDvr.segment_index_backend(),
      nativeBackend: SesameDvr.segment_index_native?(),
      options: opts,
      summary: summary(cameras),
      cameras: cameras
    }
  end

  defp profile_opts(opts) do
    %{
      iterations:
        opts
        |> Keyword.get(:iterations, @default_iterations)
        |> clamp_int(@default_iterations, 1, @max_iterations),
      range_seconds:
        opts
        |> Keyword.get(:range_seconds, @default_range_seconds)
        |> clamp_int(@default_range_seconds, 1, @max_range_seconds),
      include_playlists: Keyword.get(opts, :include_playlists, true),
      camera_limit:
        opts
        |> Keyword.get(:camera_limit, 200)
        |> clamp_int(200, 1, 1_000)
    }
  end

  defp camera_profile(config, camera, opts) do
    case lookup_segment_index(camera.name) do
      [{pid, _value}] when is_pid(pid) ->
        live_camera_profile(config, camera, pid, opts)

      [] ->
        %{
          camera: camera.name,
          running: false,
          catalogStorageMode: false,
          nativeResource: false,
          nativeResourceExpected: false,
          nativeResourceMissing: false,
          error: "segment_index_not_running",
          operations: %{},
          process: nil
        }
    end
  end

  defp live_camera_profile(config, camera, pid, opts) do
    before_process = process_snapshot(pid)
    state_snapshot = segment_index_state_snapshot(camera.name, pid)
    native_resource = Map.get(state_snapshot, :native_resource, false)
    native_resource_expected = native_resource_expected?(state_snapshot)

    operations =
      @operations
      |> maybe_drop_playlist_ops(opts)
      |> Map.new(fn operation ->
        {operation, measure_operation(operation, config, camera, opts)}
      end)

    after_process = process_snapshot(pid)

    %{
      camera: camera.name,
      running: true,
      pid: inspect(pid),
      catalogStorageMode: Map.get(state_snapshot, :catalog_storage_mode, false),
      nativeResource: native_resource,
      nativeResourceExpected: native_resource_expected,
      nativeResourceMissing: native_resource_expected and not native_resource,
      totalCount: Map.get(state_snapshot, :total_count),
      latestUnix: Map.get(state_snapshot, :latest_unix),
      process: process_delta(before_process, after_process),
      operations: operations,
      errors: operation_errors(operations)
    }
  end

  defp maybe_drop_playlist_ops(operations, %{include_playlists: true}), do: operations

  defp maybe_drop_playlist_ops(operations, _opts) do
    Enum.reject(operations, &(&1 in [:archive_playlist, :live_playlist]))
  end

  defp lookup_segment_index(camera_name) do
    if SesameDvr.segment_index_sharded?() do
      case SegmentIndex.pid(camera_name) do
        {:ok, pid} -> [{pid, nil}]
        :error -> []
      end
    else
      Registry.lookup(SesameDvr.Registry, {:segment_index, camera_name})
    end
  rescue
    ArgumentError -> []
  catch
    :exit, _reason -> []
  end

  defp segment_index_state_snapshot(camera_name, pid) do
    case segment_index_state(camera_name, pid) do
      state when is_map(state) ->
        %{
          native_resource: not is_nil(Map.get(state, :native_resource)),
          catalog_storage_mode: Map.get(state, :catalog_storage_mode, false),
          total_count: Map.get(state, :total_count),
          latest_unix: latest_unix(Map.get(state, :latest_entry))
        }

      _other ->
        %{}
    end
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp segment_index_state(camera_name, _pid) do
    case SegmentIndex.state_snapshot(camera_name, @state_timeout_ms) do
      {:ok, state} -> state
      state when is_map(state) -> state
      _other -> %{}
    end
  end

  defp latest_unix(%{unix: unix}) when is_integer(unix), do: unix
  defp latest_unix(_entry), do: nil

  defp native_resource_expected?(%{catalog_storage_mode: true}), do: false

  defp native_resource_expected?(_state_snapshot), do: SesameDvr.segment_index_native?()

  defp process_snapshot(pid) do
    case Process.info(pid, [
           :memory,
           :total_heap_size,
           :heap_size,
           :message_queue_len,
           :reductions
         ]) do
      nil ->
        nil

      info ->
        %{
          memoryBytes: Keyword.get(info, :memory),
          totalHeapWords: Keyword.get(info, :total_heap_size),
          heapWords: Keyword.get(info, :heap_size),
          messageQueueLen: Keyword.get(info, :message_queue_len),
          reductions: Keyword.get(info, :reductions)
        }
    end
  end

  defp process_delta(nil, after_process),
    do: %{before: nil, after: after_process, reductionsDelta: nil}

  defp process_delta(before_process, nil),
    do: %{before: before_process, after: nil, reductionsDelta: nil}

  defp process_delta(before_process, after_process) do
    %{
      before: before_process,
      after: after_process,
      reductionsDelta: reduction_delta(before_process.reductions, after_process.reductions),
      memoryDeltaBytes: numeric_delta(before_process.memoryBytes, after_process.memoryBytes),
      messageQueueDelta:
        numeric_delta(before_process.messageQueueLen, after_process.messageQueueLen)
    }
  end

  defp reduction_delta(before_value, after_value)
       when is_integer(before_value) and is_integer(after_value),
       do: max(after_value - before_value, 0)

  defp reduction_delta(_before_value, _after_value), do: nil

  defp numeric_delta(before_value, after_value)
       when is_integer(before_value) and is_integer(after_value),
       do: after_value - before_value

  defp numeric_delta(_before_value, _after_value), do: nil

  defp measure_operation(operation, config, camera, opts) do
    samples =
      for _ <- 1..opts.iterations do
        {us, result} =
          :timer.tc(fn ->
            safe_operation_result(operation, config, camera, opts)
          end)

        {us, result}
      end

    summarize_samples(samples)
  end

  defp safe_operation_result(operation, config, camera, opts) do
    operation_result(operation, config, camera, opts)
  rescue
    error -> {:error, "exception:#{Exception.message(error)}"}
  catch
    :exit, reason -> {:error, "exit:#{inspect(reason)}"}
    kind, reason -> {:error, "#{kind}:#{inspect(reason)}"}
  end

  defp operation_result(:live_entries, config, camera, _opts) do
    snapshot = SegmentIndex.live_entries(camera.name, config.live_window)

    case snapshot do
      %{entries: entries, total_count: total_count}
      when is_list(entries) and is_integer(total_count) ->
        :ok

      other ->
        {:error, "invalid_live_entries:#{inspect(other)}"}
    end
  end

  defp operation_result(:entries_in_range, config, camera, opts) do
    case range_window(config, camera, opts) do
      nil ->
        :skipped

      {from_unix, to_unix} ->
        entries = SegmentIndex.entries_in_range(camera.name, from_unix, to_unix)

        if is_list(entries) and
             Enum.all?(
               entries,
               &entry_overlaps_range?(&1, from_unix, to_unix, config.segment_duration)
             ) do
          :ok
        else
          {:error, "invalid_entries_in_range"}
        end
    end
  end

  defp operation_result(:ranges, _config, camera, _opts) do
    case SegmentIndex.ranges(camera.name) do
      ranges when is_list(ranges) -> :ok
      other -> {:error, "invalid_ranges:#{inspect(other)}"}
    end
  end

  defp operation_result(:latest_entry, _config, camera, _opts) do
    case SegmentIndex.latest_entry(camera.name) do
      nil -> :skipped
      %{relative: relative, unix: unix} when is_binary(relative) and is_integer(unix) -> :ok
      other -> {:error, "invalid_latest_entry:#{inspect(other)}"}
    end
  end

  defp operation_result(:archive_playlist, config, camera, opts) do
    case range_window(config, camera, opts) do
      nil ->
        :skipped

      {from_unix, to_unix} ->
        playlist_result(SegmentIndex.archive_playlist(camera.name, from_unix, to_unix))
    end
  end

  defp operation_result(:live_playlist, config, camera, _opts) do
    playlist_result(SegmentIndex.live_playlist(camera.name, config.live_window))
  end

  defp playlist_result({:ok, playlist}) when is_binary(playlist) do
    if String.starts_with?(playlist, "#EXTM3U\n") do
      :ok
    else
      {:error, "invalid_playlist"}
    end
  end

  defp playlist_result({:error, reason}), do: {:error, "playlist_error:#{inspect(reason)}"}
  defp playlist_result(:error), do: {:error, "native_playlist_unavailable"}
  defp playlist_result(other), do: {:error, "invalid_playlist_result:#{inspect(other)}"}

  defp range_window(config, camera, opts) do
    case SegmentIndex.latest_entry(camera.name) do
      %{unix: latest_unix} when is_integer(latest_unix) ->
        from_unix = max(latest_unix - opts.range_seconds, 0)
        to_unix = latest_unix + max(round(config.segment_duration), 1)
        {from_unix, to_unix}

      _other ->
        nil
    end
  end

  defp entry_overlaps_range?(%{unix: unix} = entry, from_unix, to_unix, segment_duration)
       when is_integer(unix) do
    duration = entry_duration(entry, segment_duration)
    entry_end_unix = unix + duration

    unix <= to_unix and entry_end_unix >= from_unix
  end

  defp entry_overlaps_range?(_entry, _from_unix, _to_unix, _segment_duration), do: false

  defp entry_duration(%{duration: duration}, _default)
       when is_number(duration) and duration > 0 do
    duration
  end

  defp entry_duration(_entry, default) when is_number(default) and default > 0, do: default
  defp entry_duration(_entry, _default), do: 0

  defp summarize_samples(samples) do
    ok_samples =
      samples
      |> Enum.filter(fn {_us, result} -> result == :ok end)
      |> Enum.map(fn {us, _result} -> us end)

    skipped = Enum.count(samples, fn {_us, result} -> result == :skipped end)

    errors =
      samples
      |> Enum.flat_map(fn
        {_us, {:error, reason}} -> [reason]
        {_us, :ok} -> []
        {_us, :skipped} -> []
        {_us, other} -> ["unexpected_result:#{inspect(other)}"]
      end)
      |> Enum.frequencies()

    ok_samples
    |> summarize_us()
    |> Map.merge(%{
      iterations: length(samples),
      ok: length(ok_samples),
      skipped: skipped,
      errorCount: Enum.sum(Map.values(errors)),
      errors: errors
    })
  end

  defp summarize_us([]) do
    %{minUs: nil, p50Us: nil, p95Us: nil, p99Us: nil, maxUs: nil, avgUs: nil}
  end

  defp summarize_us(samples) do
    sorted = Enum.sort(samples)

    %{
      minUs: List.first(sorted),
      p50Us: percentile(sorted, 0.50),
      p95Us: percentile(sorted, 0.95),
      p99Us: percentile(sorted, 0.99),
      maxUs: List.last(sorted),
      avgUs: div(Enum.sum(sorted), length(sorted))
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

  defp operation_errors(operations) do
    operations
    |> Enum.flat_map(fn {operation, stats} ->
      stats.errors
      |> Enum.flat_map(fn {reason, count} ->
        [%{operation: operation, reason: reason, count: count}]
      end)
    end)
  end

  defp summary(cameras) do
    running = Enum.count(cameras, & &1.running)
    native_resource = Enum.count(cameras, &Map.get(&1, :nativeResource))
    native_resource_expected = Enum.count(cameras, &Map.get(&1, :nativeResourceExpected))
    native_resource_missing = Enum.count(cameras, &Map.get(&1, :nativeResourceMissing))
    errors = Enum.flat_map(cameras, &Map.get(&1, :errors, []))

    %{
      cameras: length(cameras),
      running: running,
      nativeResource: native_resource,
      nativeResourceExpected: native_resource_expected,
      nativeResourceMissing: native_resource_missing,
      errors: length(errors),
      allNativeResource: native_resource_missing == 0,
      operationTotals: operation_totals(cameras)
    }
  end

  defp operation_totals(cameras) do
    cameras
    |> Enum.flat_map(&Map.to_list(Map.get(&1, :operations, %{})))
    |> Enum.group_by(fn {operation, _stats} -> operation end, fn {_operation, stats} -> stats end)
    |> Map.new(fn {operation, stats} ->
      {operation,
       %{
         ok: Enum.sum(Enum.map(stats, & &1.ok)),
         skipped: Enum.sum(Enum.map(stats, & &1.skipped)),
         errors: Enum.sum(Enum.map(stats, & &1.errorCount)),
         p99Us: max_numeric(Enum.map(stats, & &1.p99Us))
       }}
    end)
  end

  defp max_numeric(values) do
    values
    |> Enum.filter(&is_number/1)
    |> Enum.max(fn -> nil end)
  end

  defp clamp_int(value, _default, min, max) when is_integer(value) do
    value |> max(min) |> min(max)
  end

  defp clamp_int(_value, default, _min, _max), do: default
end
