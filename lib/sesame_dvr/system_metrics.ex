defmodule SesameDvr.SystemMetrics do
  @moduledoc false

  alias SesameDvr.Archive.Orphans
  alias SesameDvr.Camera.AsyncStopper
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Debug.TraceRegistry
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.DVR.SegmentIndexStateStore
  alias SesameDvr.EdgeAgents
  alias SesameDvr.IngestProfiler
  alias SesameDvr.Ingest.ArchiveCommitQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Onvif.MotionTimelineCache
  alias SesameDvr.Previews.MemoryCache, as: PreviewMemoryCache
  alias SesameDvr.Previews.JPEGGeneratorQueue, as: PreviewJPEGGeneratorQueue
  alias SesameDvr.Previews.Scheduler, as: PreviewScheduler
  alias SesameDvr.Retention.CatalogWarmup, as: RetentionCatalogWarmup
  alias SesameDvr.Retention.Cleaner, as: RetentionCleaner
  alias SesameDvr.Retention.DeleteQueue, as: RetentionDeleteQueue
  alias SesameDvr.Retention.Scheduler, as: RetentionScheduler
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.HourIndexHidx
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.RecordingStatusCache
  alias SesameDvr.Storage.TimelapseSegmentsCache
  alias SesameDvr.Storage.VolumeIndexMaterializer
  alias SesameDvr.Timelapse.Metrics, as: TimelapseMetrics
  alias SesameDvr.Timelapse.TranscodeLimiter

  @proc_root "/proc"
  @hardware_cache_key {__MODULE__, :hardware_snapshot}
  @snapshot_cache_key {__MODULE__, :snapshot_cache}
  @snapshot_json_cache_key {__MODULE__, :snapshot_json_cache}
  @disk_snapshot_cache_key {__MODULE__, :disk_snapshot_cache}
  @native_io_gateway_rate_cache_key {__MODULE__, :native_io_gateway_rate_cache}
  @raw_file_io_rate_cache_key {__MODULE__, :raw_file_io_rate_cache}
  @kernel_io_rate_cache_key {__MODULE__, :kernel_io_rate_cache}
  @motion_event_range_store_rate_cache_key {__MODULE__, :motion_event_range_store_rate_cache}
  @beam_scheduler_wall_time_cache_key {__MODULE__, :beam_scheduler_wall_time_cache}
  @process_samples_cache_key {__MODULE__, :process_samples_cache}
  @actual_index_state_stats_cache_key {__MODULE__, :actual_index_state_stats_cache}
  @ingest_profile_summary_cache_key {__MODULE__, :ingest_profile_summary_cache}
  @usage_cache_key {__MODULE__, :usage_cache}
  @cache_table __MODULE__.Cache
  @snapshot_cache_ttl_ms 5_000
  @snapshot_json_build_wait_ms 2_000
  @snapshot_json_build_wait_poll_ms 50
  @process_samples_cache_ttl_ms 5_000
  @actual_index_state_stats_cache_ttl_ms 20_000
  @ingest_profile_summary_cache_ttl_ms 10_000
  @disk_snapshot_cache_ttl_ms 10_000
  @diskstat_sector_bytes 512
  @linux_page_size_bytes 4096
  @write_queue_snapshot_timeout_ms 200
  @retention_queue_snapshot_timeout_ms 500
  @disk_io_scheduler_snapshot_timeout_ms 500
  @timelapse_snapshot_timeout_ms 75
  @live_ingest_activity_window_ms 30_000
  @softirq_names [
    :hi,
    :timer,
    :netTx,
    :netRx,
    :block,
    :irqPoll,
    :tasklet,
    :sched,
    :hrtimer,
    :rcu
  ]
  @tcp_snmp_fields %{
    "ActiveOpens" => :activeOpens,
    "PassiveOpens" => :passiveOpens,
    "AttemptFails" => :attemptFails,
    "EstabResets" => :estabResets,
    "CurrEstab" => :currentEstablished,
    "InSegs" => :inSegments,
    "OutSegs" => :outSegments,
    "RetransSegs" => :retransSegments,
    "InErrs" => :inErrors,
    "OutRsts" => :outResets
  }
  @tcp_ext_fields %{
    "ListenOverflows" => :listenOverflows,
    "ListenDrops" => :listenDrops,
    "TCPBacklogDrop" => :backlogDrops,
    "TCPRcvQDrop" => :receiveQueueDrops,
    "TCPSynRetrans" => :synRetransmits,
    "TCPTimeouts" => :timeouts,
    "TCPFastRetrans" => :fastRetransmits,
    "TCPLostRetransmit" => :lostRetransmits,
    "TCPRetransFail" => :retransmitFailures
  }
  @network_sysctl_fields %{
    "net/core/netdev_budget" => :netdevBudget,
    "net/core/netdev_budget_usecs" => :netdevBudgetUsecs,
    "net/core/netdev_max_backlog" => :netdevMaxBacklog,
    "net/core/rps_sock_flow_entries" => :rpsSockFlowEntries,
    "net/core/somaxconn" => :somaxconn,
    "net/core/rmem_default" => :rmemDefault,
    "net/core/rmem_max" => :rmemMax,
    "net/core/wmem_default" => :wmemDefault,
    "net/core/wmem_max" => :wmemMax,
    "net/ipv4/tcp_rmem" => :tcpRmem,
    "net/ipv4/tcp_wmem" => :tcpWmem,
    "net/ipv4/tcp_mem" => :tcpMem,
    "net/ipv4/tcp_moderate_rcvbuf" => :tcpModerateReceiveBuffer
  }
  @beam_top_limit 20
  @beam_state_sample_limit 20
  @state_get_timeout_ms 50
  @sesame_dvr_units MapSet.new([
                      "sesame-dvr.service",
                      "sesame-dvr-onvif.service",
                      "sesame-dvr.service",
                      "sesame-dvr-onvif.service"
                    ])

  def snapshot(opts \\ []) do
    opts = snapshot_opts(opts)

    snapshot_from_opts(opts)
  end

  def snapshot_json(opts \\ []) do
    {json, _metadata} = snapshot_json_with_metadata(opts)

    json
  end

  def snapshot_json_with_metadata(opts \\ []) do
    opts = snapshot_opts(opts)

    if opts.cache_ttl_ms > 0 do
      cached_snapshot_json(opts)
    else
      build_snapshot_json(opts)
    end
  end

  defp snapshot_from_opts(opts) do
    if opts.cache_ttl_ms > 0 do
      cached_snapshot(opts)
    else
      build_snapshot(opts)
    end
  end

  defp snapshot_opts(opts) do
    debug_diagnostics_available? = SesameDvr.debug_enabled?()

    debug_diagnostics? =
      debug_diagnostics_available? and
        Keyword.get(opts, :include_debug_diagnostics, false)

    retention_wal_debug? =
      debug_diagnostics_available? and
        Keyword.get(opts, :include_retention_wal_debug, false)

    kernel_io? =
      debug_diagnostics? or
        (debug_diagnostics_available? and Keyword.get(opts, :include_kernel_io, false))

    %{
      cache_ttl_ms: Keyword.get(opts, :cache_ttl_ms, @snapshot_cache_ttl_ms),
      include_process_samples: Keyword.get(opts, :include_process_samples, false),
      include_os_processes: Keyword.get(opts, :include_os_processes, true),
      include_beam_processes: Keyword.get(opts, :include_beam_processes, true),
      include_beam_state_size: Keyword.get(opts, :include_beam_state_size, false),
      include_archive_orphans: Keyword.get(opts, :include_archive_orphans, true),
      include_disks: Keyword.get(opts, :include_disks, true),
      include_network_tuning: Keyword.get(opts, :include_network_tuning, false),
      debug_diagnostics_available: debug_diagnostics_available?,
      debug_diagnostics: debug_diagnostics?,
      include_kernel_io: kernel_io?,
      include_timing: Keyword.get(opts, :include_timing, false),
      async_initial_debug_snapshot: Keyword.get(opts, :async_initial_debug_snapshot, false),
      include_retention_wal_debug: retention_wal_debug?,
      include_retention_details:
        retention_wal_debug? and Keyword.get(opts, :include_retention_details, false),
      include_write_queue_details: Keyword.get(opts, :include_write_queue_details, false),
      disk_cache_ttl_ms: Keyword.get(opts, :disk_cache_ttl_ms, @disk_snapshot_cache_ttl_ms)
    }
  end

  defp cached_snapshot(opts) do
    now_ms = System.monotonic_time(:millisecond)
    cache_key = {@snapshot_cache_key, snapshot_cache_key(opts)}

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, snapshot: snapshot}
      when now_ms - cached_at_ms <= opts.cache_ttl_ms ->
        snapshot

      _other ->
        snapshot = build_snapshot(opts)
        cache_put(cache_key, %{cached_at_ms: now_ms, snapshot: snapshot})

        snapshot
    end
  end

  defp cached_snapshot_json(opts) do
    now_ms = System.monotonic_time(:millisecond)
    cache_key = {@snapshot_json_cache_key, snapshot_cache_key(opts)}

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, json: _json} = entry
      when now_ms - cached_at_ms <= opts.cache_ttl_ms ->
        snapshot_json_cache_response(entry, :hit, now_ms)

      %{building: true, json: _json} = entry ->
        snapshot_json_cache_response(entry, :stale, now_ms)

      %{building: true, build_ref: build_ref} ->
        wait_for_snapshot_json_build(cache_key, build_ref, opts)

      %{json: _json} = entry ->
        refresh_snapshot_json_cache(cache_key, opts, entry)

      _other ->
        refresh_snapshot_json_cache(cache_key, opts, nil)
    end
  end

  defp refresh_snapshot_json_cache(cache_key, opts, _stale_entry) do
    case start_snapshot_json_build(cache_key, opts) do
      {:fresh, entry} ->
        snapshot_json_cache_response(entry, :hit, System.monotonic_time(:millisecond))

      {:stale, entry} ->
        snapshot_json_cache_response(entry, :stale, System.monotonic_time(:millisecond))

      {:wait, build_ref} ->
        wait_for_snapshot_json_build(cache_key, build_ref, opts)

      {:build, build_ref, previous_entry} ->
        if snapshot_json_cache_has_json?(previous_entry) do
          _ =
            Task.start(fn ->
              run_snapshot_json_build(cache_key, opts, build_ref, previous_entry)
            end)

          previous_entry
          |> snapshot_json_cache_response(:stale_refresh, System.monotonic_time(:millisecond))
        else
          if async_initial_snapshot_json?(opts) do
            _ =
              Task.start(fn ->
                run_snapshot_json_build(cache_key, opts, build_ref, previous_entry)
              end)

            snapshot_json_pending_response(
              opts,
              :initial_build,
              System.monotonic_time(:millisecond)
            )
          else
            run_snapshot_json_build(cache_key, opts, build_ref, previous_entry)
          end
        end
    end
  end

  defp start_snapshot_json_build(cache_key, opts) do
    build_ref = make_ref()
    now_ms = System.monotonic_time(:millisecond)

    with_snapshot_json_cache_lock(cache_key, fn ->
      case cache_get(cache_key) do
        %{cached_at_ms: cached_at_ms, json: _json} = entry
        when now_ms - cached_at_ms <= opts.cache_ttl_ms ->
          {:fresh, entry}

        %{building: true, json: _json} = entry ->
          {:stale, entry}

        %{building: true, build_ref: running_ref} ->
          {:wait, running_ref}

        previous_entry ->
          cache_put(cache_key, snapshot_json_building_entry(previous_entry, build_ref, now_ms))
          {:build, build_ref, previous_entry}
      end
    end)
  end

  defp run_snapshot_json_build(cache_key, opts, build_ref, previous_entry) do
    {json, metadata} = build_snapshot_json(opts)
    now_ms = System.monotonic_time(:millisecond)
    entry = %{cached_at_ms: now_ms, json: json, metadata: metadata}

    finish_snapshot_json_build(cache_key, build_ref, entry)

    {json, Map.put(metadata, :cache, :built)}
  rescue
    error ->
      fail_snapshot_json_build(cache_key, build_ref, previous_entry)
      reraise(error, __STACKTRACE__)
  catch
    kind, reason ->
      fail_snapshot_json_build(cache_key, build_ref, previous_entry)
      :erlang.raise(kind, reason, __STACKTRACE__)
  end

  defp build_snapshot_json(opts) do
    started_ms = System.monotonic_time(:millisecond)
    timed_opts = %{opts | include_timing: true}
    snapshot = build_snapshot(timed_opts)
    finished_ms = System.monotonic_time(:millisecond)
    metric_timings = Map.get(snapshot, :metricTimings)

    response_snapshot =
      if opts.include_timing do
        snapshot
      else
        Map.delete(snapshot, :metricTimings)
      end

    metadata = %{
      cache: :built,
      builtAtMs: finished_ms,
      buildDurationMs: max(finished_ms - started_ms, 0),
      metricTimings: metric_timings
    }

    {Jason.encode!(response_snapshot), metadata}
  end

  defp snapshot_json_building_entry(%{json: json} = entry, build_ref, started_at_ms) do
    %{
      building: true,
      build_ref: build_ref,
      buildStartedAtMs: started_at_ms,
      cached_at_ms: Map.get(entry, :cached_at_ms),
      json: json,
      metadata: Map.get(entry, :metadata)
    }
  end

  defp snapshot_json_building_entry(_entry, build_ref, started_at_ms) do
    %{building: true, build_ref: build_ref, buildStartedAtMs: started_at_ms}
  end

  defp finish_snapshot_json_build(cache_key, build_ref, entry) do
    with_snapshot_json_cache_lock(cache_key, fn ->
      case cache_get(cache_key) do
        %{building: true, build_ref: ^build_ref} ->
          cache_put(cache_key, entry)

        _other ->
          :ok
      end
    end)
  end

  defp fail_snapshot_json_build(cache_key, build_ref, previous_entry) do
    with_snapshot_json_cache_lock(cache_key, fn ->
      case cache_get(cache_key) do
        %{building: true, build_ref: ^build_ref} ->
          if snapshot_json_cache_has_json?(previous_entry) do
            cache_put(cache_key, previous_entry)
          else
            cache_delete(cache_key)
          end

        _other ->
          :ok
      end
    end)
  end

  defp wait_for_snapshot_json_build(cache_key, build_ref, opts) do
    deadline_ms = System.monotonic_time(:millisecond) + @snapshot_json_build_wait_ms

    do_wait_for_snapshot_json_build(cache_key, build_ref, opts, deadline_ms)
  end

  defp do_wait_for_snapshot_json_build(cache_key, build_ref, opts, deadline_ms) do
    now_ms = System.monotonic_time(:millisecond)

    case cache_get(cache_key) do
      %{building: true, build_ref: ^build_ref, json: _json} = entry when now_ms >= deadline_ms ->
        snapshot_json_cache_response(entry, :stale_wait_timeout, now_ms)

      %{building: true, build_ref: ^build_ref} when now_ms >= deadline_ms ->
        snapshot_json_pending_response(opts, :wait_timeout, now_ms)

      %{building: true, build_ref: ^build_ref} ->
        Process.sleep(@snapshot_json_build_wait_poll_ms)
        do_wait_for_snapshot_json_build(cache_key, build_ref, opts, deadline_ms)

      %{cached_at_ms: cached_at_ms, json: _json} = entry
      when now_ms - cached_at_ms <= opts.cache_ttl_ms ->
        snapshot_json_cache_response(entry, :waited, now_ms)

      %{json: _json} = entry ->
        snapshot_json_cache_response(entry, :stale_waited, now_ms)

      _other ->
        refresh_snapshot_json_cache(cache_key, opts, nil)
    end
  end

  defp snapshot_json_cache_response(%{json: json} = entry, cache_status, now_ms) do
    metadata =
      entry
      |> Map.get(:metadata, %{})
      |> normalize_snapshot_json_metadata()
      |> Map.put(:cache, cache_status)
      |> put_optional(:cacheAgeMs, cache_age_ms(entry, now_ms))
      |> put_optional(:buildInProgressMs, build_in_progress_ms(entry, now_ms))

    {json, metadata}
  end

  defp snapshot_json_pending_response(opts, cache_status, _now_ms) do
    snapshot = %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      status: "debug_snapshot_building",
      ui: %{
        features: %{
          debugDiagnostics: opts.debug_diagnostics_available,
          debugDiagnosticsIncluded: false,
          debugDiagnosticsBuilding: opts.debug_diagnostics,
          retentionWalDebug: false
        }
      }
    }

    {Jason.encode!(snapshot), %{cache: cache_status}}
  end

  defp normalize_snapshot_json_metadata(%{} = metadata), do: metadata
  defp normalize_snapshot_json_metadata(_metadata), do: %{}

  defp snapshot_json_cache_has_json?(%{json: json}) when is_binary(json), do: true
  defp snapshot_json_cache_has_json?(_entry), do: false

  defp async_initial_snapshot_json?(%{
         async_initial_debug_snapshot: true,
         debug_diagnostics: true,
         cache_ttl_ms: cache_ttl_ms
       })
       when is_integer(cache_ttl_ms) and cache_ttl_ms > 0,
       do: true

  defp async_initial_snapshot_json?(_opts), do: false

  defp cache_age_ms(%{cached_at_ms: cached_at_ms}, now_ms) when is_integer(cached_at_ms),
    do: max(now_ms - cached_at_ms, 0)

  defp cache_age_ms(_entry, _now_ms), do: nil

  defp build_in_progress_ms(%{buildStartedAtMs: started_at_ms}, now_ms)
       when is_integer(started_at_ms),
       do: max(now_ms - started_at_ms, 0)

  defp build_in_progress_ms(_entry, _now_ms), do: nil

  defp put_optional(map, _key, nil), do: map
  defp put_optional(map, key, value), do: Map.put(map, key, value)

  defp with_snapshot_json_cache_lock(cache_key, fun) when is_function(fun, 0) do
    lock_key = {@snapshot_json_cache_key, :lock, cache_key}

    if acquire_cache_lock(lock_key, 250) do
      try do
        fun.()
      after
        cache_delete(lock_key)
      end
    else
      fun.()
    end
  end

  defp acquire_cache_lock(lock_key, attempts_left) when attempts_left > 0 do
    case ensure_cache_table() do
      :undefined ->
        false

      table ->
        if :ets.insert_new(table, {lock_key, self()}) do
          true
        else
          Process.sleep(1)
          acquire_cache_lock(lock_key, attempts_left - 1)
        end
    end
  end

  defp acquire_cache_lock(_lock_key, _attempts_left), do: false

  defp snapshot_cache_key(opts) do
    {opts.debug_diagnostics_available, opts.debug_diagnostics, opts.include_process_samples,
     opts.include_os_processes, opts.include_beam_processes, opts.include_beam_state_size,
     opts.include_archive_orphans, opts.include_disks, opts.include_network_tuning,
     opts.include_kernel_io, opts.include_timing, opts.include_retention_details,
     opts.include_retention_wal_debug, opts.include_write_queue_details, opts.disk_cache_ttl_ms}
  end

  defp build_snapshot(opts) do
    timings = []

    {processes, timings} =
      maybe_timed(opts, :process_samples, timings, fn -> process_samples(opts) end)

    {cpu_raw, timings} = maybe_timed(opts, :cpu, timings, &cpu_snapshot/0)

    {{cpu, processes}, timings} =
      maybe_timed(opts, :cpu_process_usage, timings, fn ->
        cpu_and_process_usage(cpu_raw, processes)
      end)

    {sesame_dvr_processes, timings} =
      maybe_timed(opts, :sesame_dvr_processes, timings, fn ->
        sesame_dvr_process_snapshot(processes)
      end)

    {host, timings} = maybe_timed(opts, :host, timings, &host_snapshot/0)
    {hardware, timings} = maybe_timed(opts, :hardware, timings, &hardware_snapshot/0)

    {system_pressure, timings} =
      maybe_timed(opts, :system_pressure, timings, &system_pressure_snapshot/0)

    {memory, timings} =
      maybe_timed(opts, :memory, timings, fn ->
        memory_snapshot(sesame_dvr_processes, processes)
      end)

    {beam_schedulers, timings} =
      maybe_timed(opts, :beam_schedulers, timings, &beam_scheduler_snapshot/0)

    {streams, timings} = maybe_timed(opts, :streams, timings, &stream_counts_snapshot/0)

    {ingest_profile, timings} =
      maybe_timed(opts, :ingest_profile, timings, &ingest_profile_summary_snapshot/0)

    {process_snapshot, timings} =
      maybe_timed(opts, :process_snapshot, timings, fn ->
        process_snapshot(processes, opts, sesame_dvr_processes)
      end)

    {network, timings} = maybe_timed(opts, :network, timings, fn -> network_snapshot(opts) end)
    {disks, timings} = maybe_timed(opts, :disks, timings, fn -> disk_snapshot(opts) end)
    {disk_flow, timings} = maybe_timed(opts, :disk_flow, timings, &DiskFlowMetrics.counters/0)

    {preview_scheduler, timings} =
      maybe_timed(opts, :preview_scheduler, timings, &preview_scheduler_snapshot/0)

    {disk_io_scheduler, timings} =
      maybe_timed(opts, :disk_io_scheduler, timings, &disk_io_scheduler_snapshot/0)

    {native_io_gateway, timings} =
      maybe_timed(opts, :native_io_gateway, timings, fn ->
        debug_diagnostics_snapshot(opts, fn -> native_io_gateway_snapshot(disk_io_scheduler) end)
      end)

    {live_buffer_payload_store, timings} =
      maybe_timed(
        opts,
        :live_buffer_payload_store,
        timings,
        &live_buffer_payload_store_snapshot/0
      )

    {raw_file_io, timings} =
      maybe_timed(opts, :raw_file_io, timings, fn ->
        debug_diagnostics_snapshot(opts, &raw_file_io_snapshot/0)
      end)

    {kernel_io, timings} =
      maybe_timed(opts, :kernel_io, timings, fn ->
        kernel_io_diagnostics_snapshot(opts, fn -> kernel_io_snapshot(disks) end)
      end)

    {debug_trace_registry, timings} =
      maybe_timed(opts, :debug_trace_registry, timings, fn ->
        debug_diagnostics_snapshot(opts, &TraceRegistry.snapshot/0)
      end)

    {hour_index_hidx, timings} =
      maybe_timed(opts, :hour_index_hidx, timings, &hour_index_hidx_snapshot/0)

    {camera_index_cidx, timings} =
      maybe_timed(opts, :camera_index_cidx, timings, &camera_index_cidx_snapshot/0)

    {motion_event_range_store, timings} =
      maybe_timed(opts, :motion_event_range_store, timings, &motion_event_range_store_snapshot/0)

    {ui, timings} = maybe_timed(opts, :ui, timings, fn -> ui_snapshot(opts) end)

    {write_queue, timings} =
      maybe_timed(opts, :write_queue, timings, fn ->
        retention_wal_debug_snapshot(opts, fn -> write_queue_snapshot(opts) end)
      end)

    {timelapse, timings} =
      maybe_timed(opts, :timelapse, timings, fn ->
        retention_wal_debug_snapshot(opts, &timelapse_snapshot/0)
      end)

    {retention, timings} =
      maybe_timed(opts, :retention, timings, fn ->
        retention_status_snapshot(opts)
      end)

    {caches, timings} =
      maybe_timed(opts, :caches, timings, fn ->
        retention_wal_debug_snapshot(opts, fn -> cache_snapshot(retention) end)
      end)

    {edge_agents, timings} = maybe_timed(opts, :edge_agents, timings, &edge_agent_snapshot/0)

    {archive_orphans, timings} =
      maybe_timed(opts, :archive_orphans, timings, fn -> archive_orphan_snapshot(opts) end)

    snapshot = %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      host: host,
      hardware: hardware,
      cpu: cpu,
      systemPressure: system_pressure,
      memory: memory,
      beamSchedulers: beam_schedulers,
      streams: streams,
      ingestProfile: ingest_profile,
      processes: process_snapshot,
      network: network,
      disks: disks,
      diskFlow: disk_flow,
      previewScheduler: preview_scheduler,
      diskIoScheduler: disk_io_scheduler,
      nativeIoGateway: native_io_gateway,
      liveBufferPayloadStore: live_buffer_payload_store,
      rawFileIO: raw_file_io,
      kernelIo: kernel_io,
      debugTraceRegistry: debug_trace_registry,
      hourIndexHidx: hour_index_hidx,
      cameraIndexCidx: camera_index_cidx,
      motionEventRangeStore: motion_event_range_store,
      ui: ui,
      writeQueue: write_queue,
      timelapse: timelapse,
      retention: retention,
      caches: caches,
      edgeAgents: edge_agents,
      archiveOrphans: archive_orphans
    }

    if opts.include_timing do
      Map.put(snapshot, :metricTimings, timing_snapshot(timings))
    else
      snapshot
    end
  end

  defp maybe_timed(%{include_timing: true}, phase, timings, fun) when is_function(fun, 0) do
    {duration_us, result} = :timer.tc(fun)

    {result,
     [%{phase: phase, durationMs: duration_us / 1_000, durationUs: duration_us} | timings]}
  end

  defp maybe_timed(_opts, _phase, timings, fun) when is_function(fun, 0), do: {fun.(), timings}

  defp timing_snapshot(timings) do
    timings = Enum.reverse(timings)

    %{
      totalMs: Enum.reduce(timings, 0.0, &(&1.durationMs + &2)),
      phases: timings
    }
  end

  defp ui_snapshot(opts) do
    %{
      features: %{
        debugDiagnostics: opts.debug_diagnostics_available,
        debugDiagnosticsIncluded: opts.debug_diagnostics,
        retentionWalDebug: opts.include_retention_wal_debug
      }
    }
  end

  defp retention_wal_debug_snapshot(%{include_retention_wal_debug: true}, snapshot_fun),
    do: snapshot_fun.()

  defp retention_wal_debug_snapshot(_opts, _snapshot_fun), do: %{status: "disabled"}

  defp retention_status_snapshot(%{include_retention_wal_debug: true} = opts),
    do: retention_snapshot(opts)

  defp retention_status_snapshot(_opts), do: retention_light_snapshot()

  defp debug_diagnostics_snapshot(%{debug_diagnostics: true}, snapshot_fun), do: snapshot_fun.()
  defp debug_diagnostics_snapshot(_opts, _snapshot_fun), do: %{status: "disabled"}

  defp kernel_io_diagnostics_snapshot(%{include_kernel_io: true}, snapshot_fun),
    do: snapshot_fun.()

  defp kernel_io_diagnostics_snapshot(_opts, _snapshot_fun), do: %{status: "disabled"}

  defp cache_snapshot(retention) do
    %{
      retentionCatalog:
        Map.get(retention, :catalogCache) || Map.get(retention, "catalogCache") || %{},
      actualIndexState: actual_index_state_stats_snapshot(),
      previewMemory: PreviewMemoryCache.stats(),
      segmentIndex: segment_index_live_head_stats(),
      recordingStatus:
        Map.get(retention, :recordingStatusCache) ||
          Map.get(retention, "recordingStatusCache") ||
          RecordingStatusCache.stats(@retention_queue_snapshot_timeout_ms),
      timelapseSegments:
        Map.get(retention, :timelapseSegmentsCache) ||
          Map.get(retention, "timelapseSegmentsCache") ||
          TimelapseSegmentsCache.stats(@retention_queue_snapshot_timeout_ms),
      motionTimeline:
        Map.get(retention, :motionTimelineCache) ||
          Map.get(retention, "motionTimelineCache") ||
          MotionTimelineCache.stats(@retention_queue_snapshot_timeout_ms),
      timelineDirect:
        Map.get(retention, :timelineDirectCache) ||
          Map.get(retention, "timelineDirectCache") ||
          SesameDvr.Web.StatusController.timeline_direct_cache_stats()
    }
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp segment_index_live_head_stats do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexStateStore.stats()
    else
      %{status: "unavailable", processModel: "per_camera"}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp actual_index_state_stats_snapshot do
    cached_expensive_snapshot(
      @actual_index_state_stats_cache_key,
      @actual_index_state_stats_cache_ttl_ms,
      fn ->
        ActualIndexState.stats()
      end
    )
  end

  defp native_io_gateway_snapshot(disk_io_scheduler) do
    FFmpegIngest.native_io_gateway_stats()
    |> json_safe()
    |> native_io_gateway_with_rates()
    |> native_io_gateway_with_disk_io_breakdown(disk_io_scheduler)
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp live_buffer_payload_store_snapshot do
    FFmpegIngest.live_buffer_payload_stats()
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp native_io_gateway_with_disk_io_breakdown(%{} = snapshot, %{} = disk_io_scheduler) do
    by_class = disk_io_native_gateway_breakdown(disk_io_scheduler)

    native_gateway_update(snapshot, :classes, [], fn classes ->
      Enum.map(classes, fn
        %{} = row ->
          class_name = native_gateway_get(row, :class) |> to_string()

          case Map.get(by_class, class_name, []) do
            [] -> row
            breakdown -> Map.put(row, native_gateway_key(row, :breakdown), breakdown)
          end

        other ->
          other
      end)
    end)
  end

  defp native_io_gateway_with_disk_io_breakdown(snapshot, _disk_io_scheduler), do: snapshot

  defp disk_io_native_gateway_breakdown(%{} = disk_io_scheduler) do
    disk_io_scheduler
    |> native_gateway_get(:lanes)
    |> List.wrap()
    |> Enum.reduce(%{}, fn
      %{} = lane, acc ->
        case native_gateway_get(lane, :nativeGatewayClass) do
          class when is_binary(class) and class != "" ->
            row = disk_io_native_gateway_lane_breakdown(lane)
            Map.update(acc, class, [row], &[row | &1])

          _other ->
            acc
        end

      _other, acc ->
        acc
    end)
    |> Map.new(fn {class, rows} ->
      {class, Enum.sort_by(rows, &{Map.get(&1, :priority, 1_000), Map.get(&1, :lane, "")})}
    end)
  end

  defp disk_io_native_gateway_breakdown(_disk_io_scheduler), do: %{}

  defp disk_io_native_gateway_lane_breakdown(%{} = lane) do
    lane_name = native_gateway_get(lane, :lane)

    %{
      lane: lane_name,
      label: disk_io_native_gateway_lane_label(lane_name),
      priority: native_gateway_get(lane, :priority),
      active: native_gateway_get(lane, :active),
      queued: native_gateway_get(lane, :queued),
      completed: native_gateway_get(lane, :completed),
      errors: native_gateway_get(lane, :errors),
      opsPerSecond: native_gateway_get(lane, :opsPerSecond),
      bytesPerSecond: native_gateway_get(lane, :bytesPerSecond),
      filesPerSecond: native_gateway_get(lane, :filesPerSecond),
      dirsPerSecond: native_gateway_get(lane, :dirsPerSecond),
      runMsTotal: native_gateway_get(lane, :runMsTotal),
      lastRunMs: native_gateway_get(lane, :lastRunMs),
      maxRunMs: native_gateway_get(lane, :maxRunMs),
      gatewayWaits: native_gateway_get(lane, :gatewayWaits),
      gatewayWaitMsTotal: native_gateway_get(lane, :gatewayWaitMsTotal),
      lastGatewayWaitMs: native_gateway_get(lane, :lastGatewayWaitMs),
      maxGatewayWaitMs: native_gateway_get(lane, :maxGatewayWaitMs)
    }
  end

  defp disk_io_native_gateway_lane_label("archive_index_hour"), do: "hour"
  defp disk_io_native_gateway_lane_label("catalog_camera_index"), do: "camera catalog"
  defp disk_io_native_gateway_lane_label("catalog_volume_index"), do: "volume catalog"
  defp disk_io_native_gateway_lane_label("volume_index_materializer"), do: "volume mat"
  defp disk_io_native_gateway_lane_label("retention_index"), do: "retention"
  defp disk_io_native_gateway_lane_label("delete_file"), do: "delete files"
  defp disk_io_native_gateway_lane_label("delete_dir"), do: "delete dirs"
  defp disk_io_native_gateway_lane_label("live_buffer_delete_file"), do: "live-buffer files"
  defp disk_io_native_gateway_lane_label("live_buffer_delete_dir"), do: "live-buffer dirs"
  defp disk_io_native_gateway_lane_label("timelapse"), do: "timelapse"
  defp disk_io_native_gateway_lane_label("preview"), do: "preview"
  defp disk_io_native_gateway_lane_label(lane), do: lane || "-"

  defp native_io_gateway_with_rates(%{} = snapshot) do
    now_ms = System.monotonic_time(:millisecond)
    previous = cache_get(@native_io_gateway_rate_cache_key)
    enriched = enrich_native_io_gateway_rates(snapshot, previous, now_ms)
    cache_put(@native_io_gateway_rate_cache_key, %{at_ms: now_ms, snapshot: snapshot})
    enriched
  end

  defp native_io_gateway_with_rates(snapshot), do: snapshot

  defp enrich_native_io_gateway_rates(snapshot, %{at_ms: previous_ms, snapshot: previous}, now_ms)
       when is_integer(previous_ms) and is_map(previous) do
    elapsed_seconds = max((now_ms - previous_ms) / 1_000, 0.001)

    snapshot
    |> native_gateway_update(:classes, [], fn classes ->
      enrich_native_io_gateway_class_rates(
        classes,
        map_by_key(native_gateway_get(previous, :classes), :class),
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:volumes, [], fn volumes ->
      enrich_native_io_gateway_volume_rates(
        volumes,
        map_by_key(native_gateway_get(previous, :volumes), :volumeId),
        elapsed_seconds
      )
    end)
  end

  defp enrich_native_io_gateway_rates(snapshot, _previous, _now_ms), do: snapshot

  defp enrich_native_io_gateway_volume_rates(volumes, previous_by_volume, elapsed_seconds)
       when is_list(volumes) do
    Enum.map(volumes, fn
      %{} = volume ->
        volume_id = native_gateway_get(volume, :volumeId)
        previous = Map.get(previous_by_volume, volume_id, %{})
        previous_by_class = map_by_key(native_gateway_get(previous, :classes), :class)

        native_gateway_update(volume, :classes, [], fn classes ->
          enrich_native_io_gateway_class_rates(classes, previous_by_class, elapsed_seconds)
        end)

      other ->
        other
    end)
  end

  defp enrich_native_io_gateway_volume_rates(volumes, _previous_by_volume, _elapsed_seconds),
    do: volumes

  defp enrich_native_io_gateway_class_rates(classes, previous_by_class, elapsed_seconds)
       when is_list(classes) do
    Enum.map(classes, fn
      %{} = row ->
        class_name = native_gateway_get(row, :class)

        native_io_gateway_class_rates(
          row,
          Map.get(previous_by_class, class_name, %{}),
          elapsed_seconds
        )

      other ->
        other
    end)
  end

  defp enrich_native_io_gateway_class_rates(classes, _previous_by_class, _elapsed_seconds),
    do: classes

  defp native_io_gateway_class_rates(row, previous, elapsed_seconds) do
    wait_ns_delta = native_gateway_counter_delta(row, previous, :waitNs)
    waits_delta = native_gateway_counter_delta(row, previous, :waits)
    held_ns_delta = native_gateway_counter_delta(row, previous, :heldNs)
    releases_delta = native_gateway_counter_delta(row, previous, :releases)

    row
    |> maybe_put_rate(
      :permitsPerSecond,
      native_gateway_counter_rate(row, previous, :permits, elapsed_seconds)
    )
    |> maybe_put_rate(
      :releasesPerSecond,
      native_gateway_counter_rate(row, previous, :releases, elapsed_seconds)
    )
    |> maybe_put_rate(
      :waitsPerSecond,
      native_gateway_counter_rate(row, previous, :waits, elapsed_seconds)
    )
    |> maybe_put_rate(
      :waitMsPerSecond,
      ns_counter_rate_ms(row, previous, :waitNs, elapsed_seconds)
    )
    |> maybe_put_rate(
      :heldMsPerSecond,
      ns_counter_rate_ms(row, previous, :heldNs, elapsed_seconds)
    )
    |> maybe_put_rate(:avgWaitMs, avg_ns_delta_ms(wait_ns_delta, waits_delta))
    |> maybe_put_rate(:avgHeldMs, avg_ns_delta_ms(held_ns_delta, releases_delta))
    |> maybe_put_rate(
      :blockedByGlobalActivePerSecond,
      native_gateway_counter_rate(row, previous, :blockedByGlobalActive, elapsed_seconds)
    )
    |> maybe_put_rate(
      :blockedByVolumeActivePerSecond,
      native_gateway_counter_rate(row, previous, :blockedByVolumeActive, elapsed_seconds)
    )
    |> maybe_put_rate(
      :blockedByGlobalBytesPerSecond,
      native_gateway_counter_rate(row, previous, :blockedByGlobalBytes, elapsed_seconds)
    )
    |> maybe_put_rate(
      :blockedByVolumeBytesPerSecond,
      native_gateway_counter_rate(row, previous, :blockedByVolumeBytes, elapsed_seconds)
    )
    |> maybe_put_rate(
      :blockedByWeightedPriorityPerSecond,
      native_gateway_counter_rate(row, previous, :blockedByWeightedPriority, elapsed_seconds)
    )
  end

  defp map_by_key(items, key) when is_list(items) do
    Map.new(items, fn
      %{} = item -> {native_gateway_get(item, key), item}
      other -> {nil, other}
    end)
    |> Map.delete(nil)
  end

  defp map_by_key(_items, _key), do: %{}

  defp native_gateway_update(%{} = map, key, default, fun) when is_function(fun, 1) do
    actual_key = native_gateway_key(map, key)
    Map.put(map, actual_key, fun.(Map.get(map, actual_key, default)))
  end

  defp native_gateway_get(%{} = map, key) when is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp native_gateway_get(_map, _key), do: nil

  defp native_gateway_key(%{} = map, key) when is_atom(key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> key
      Map.has_key?(map, string_key) -> string_key
      true -> key
    end
  end

  defp ns_counter_rate_ms(current, previous, key, elapsed_seconds) do
    case native_gateway_counter_rate(current, previous, key, elapsed_seconds) do
      value when is_number(value) -> value / 1_000_000
      _other -> nil
    end
  end

  defp native_gateway_counter_rate(current, previous, key, elapsed_seconds) do
    case native_gateway_counter_delta(current, previous, key) do
      value when is_number(value) and elapsed_seconds > 0 -> value / elapsed_seconds
      _other -> nil
    end
  end

  defp native_gateway_counter_delta(current, previous, key) do
    current_value = native_gateway_number(current, key)
    previous_value = native_gateway_number(previous, key)

    cond do
      not is_number(current_value) or not is_number(previous_value) -> nil
      current_value < previous_value -> nil
      true -> current_value - previous_value
    end
  end

  defp native_gateway_number(%{} = row, key) do
    case Map.get(row, key) || Map.get(row, Atom.to_string(key)) do
      value when is_integer(value) -> value
      value when is_float(value) -> value
      _other -> nil
    end
  end

  defp native_gateway_number(_row, _key), do: nil

  defp avg_ns_delta_ms(ns_delta, count_delta)
       when is_number(ns_delta) and is_number(count_delta) and count_delta > 0,
       do: ns_delta / count_delta / 1_000_000

  defp avg_ns_delta_ms(_ns_delta, _count_delta), do: nil

  defp maybe_put_rate(map, _key, nil), do: map
  defp maybe_put_rate(map, key, value), do: Map.put(map, key, value)

  defp raw_file_io_snapshot do
    RawFileIO.stats()
    |> json_safe()
    |> raw_file_io_with_rates()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp preview_scheduler_snapshot do
    PreviewScheduler.stats()
    |> Map.put(:jpegQueue, PreviewJPEGGeneratorQueue.stats())
    |> Map.put(:nativePreviewQueue, native_preview_queue_stats())
    |> Map.put(:pidxActual, PreviewActualIndex.stats())
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp native_preview_queue_stats do
    case FFmpegIngest.preview_intent_stats() do
      {:ok, stats} when is_map(stats) -> stats
      {:error, reason} -> %{status: "error", reason: inspect(reason)}
      :unavailable -> %{status: "unavailable"}
      other -> %{status: "unexpected", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp raw_file_io_with_rates(%{} = snapshot) do
    now_ms = System.monotonic_time(:millisecond)
    previous = cache_get(@raw_file_io_rate_cache_key)
    enriched = enrich_raw_file_io_rates(snapshot, previous, now_ms)
    cache_put(@raw_file_io_rate_cache_key, %{at_ms: now_ms, snapshot: snapshot})
    enriched
  end

  defp raw_file_io_with_rates(snapshot), do: snapshot

  defp enrich_raw_file_io_rates(snapshot, %{at_ms: previous_ms, snapshot: previous}, now_ms)
       when is_integer(previous_ms) and is_map(previous) do
    elapsed_seconds = max((now_ms - previous_ms) / 1_000, 0.001)

    snapshot
    |> native_gateway_update(:operations, [], fn operations ->
      enrich_raw_file_io_operation_rates(
        operations,
        map_by_key(native_gateway_get(previous, :operations), :operation),
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:pathBreakdown, [], fn rows ->
      enrich_raw_file_io_path_rates(
        rows,
        raw_file_io_path_breakdown_by_key(native_gateway_get(previous, :pathBreakdown)),
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:sourceBreakdown, [], fn rows ->
      enrich_raw_file_io_source_rates(
        rows,
        raw_file_io_source_breakdown_by_key(native_gateway_get(previous, :sourceBreakdown)),
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:errorBreakdown, [], fn rows ->
      enrich_raw_file_io_error_rates(
        rows,
        raw_file_io_error_breakdown_by_key(native_gateway_get(previous, :errorBreakdown)),
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:totals, %{}, fn totals ->
      raw_file_io_counter_rates(
        totals,
        native_gateway_get(previous, :totals) || %{},
        elapsed_seconds
      )
    end)
  end

  defp enrich_raw_file_io_rates(snapshot, _previous, _now_ms), do: snapshot

  defp enrich_raw_file_io_operation_rates(operations, previous_by_operation, elapsed_seconds)
       when is_list(operations) do
    Enum.map(operations, fn
      %{} = row ->
        operation = native_gateway_get(row, :operation)

        raw_file_io_counter_rates(
          row,
          Map.get(previous_by_operation, operation, %{}),
          elapsed_seconds
        )

      other ->
        other
    end)
  end

  defp enrich_raw_file_io_operation_rates(operations, _previous_by_operation, _elapsed_seconds),
    do: operations

  defp enrich_raw_file_io_path_rates(rows, previous_by_key, elapsed_seconds)
       when is_list(rows) do
    Enum.map(rows, fn
      %{} = row ->
        raw_file_io_counter_rates(
          row,
          Map.get(previous_by_key, raw_file_io_path_breakdown_key(row), %{}),
          elapsed_seconds
        )

      other ->
        other
    end)
  end

  defp enrich_raw_file_io_path_rates(rows, _previous_by_key, _elapsed_seconds), do: rows

  defp raw_file_io_path_breakdown_by_key(rows) when is_list(rows) do
    Map.new(rows, fn
      %{} = row -> {raw_file_io_path_breakdown_key(row), row}
      other -> {other, %{}}
    end)
  end

  defp raw_file_io_path_breakdown_by_key(_rows), do: %{}

  defp raw_file_io_path_breakdown_key(row) when is_map(row) do
    {
      native_gateway_get(row, :operation),
      native_gateway_get(row, :pathClass)
    }
  end

  defp enrich_raw_file_io_source_rates(rows, previous_by_key, elapsed_seconds)
       when is_list(rows) do
    Enum.map(rows, fn
      %{} = row ->
        raw_file_io_counter_rates(
          row,
          Map.get(previous_by_key, raw_file_io_source_breakdown_key(row), %{}),
          elapsed_seconds
        )

      other ->
        other
    end)
  end

  defp enrich_raw_file_io_source_rates(rows, _previous_by_key, _elapsed_seconds), do: rows

  defp raw_file_io_source_breakdown_by_key(rows) when is_list(rows) do
    Map.new(rows, fn
      %{} = row -> {raw_file_io_source_breakdown_key(row), row}
      other -> {other, %{}}
    end)
  end

  defp raw_file_io_source_breakdown_by_key(_rows), do: %{}

  defp raw_file_io_source_breakdown_key(row) when is_map(row) do
    {
      native_gateway_get(row, :operation),
      native_gateway_get(row, :pathClass),
      native_gateway_get(row, :source)
    }
  end

  defp enrich_raw_file_io_error_rates(rows, previous_by_key, elapsed_seconds)
       when is_list(rows) do
    Enum.map(rows, fn
      %{} = row ->
        previous = Map.get(previous_by_key, raw_file_io_error_breakdown_key(row), %{})

        maybe_put_rate(
          row,
          :errorsPerSecond,
          native_gateway_counter_rate(row, previous, :errors, elapsed_seconds)
        )

      other ->
        other
    end)
  end

  defp enrich_raw_file_io_error_rates(rows, _previous_by_key, _elapsed_seconds), do: rows

  defp raw_file_io_error_breakdown_by_key(rows) when is_list(rows) do
    Map.new(rows, fn
      %{} = row -> {raw_file_io_error_breakdown_key(row), row}
      other -> {other, %{}}
    end)
  end

  defp raw_file_io_error_breakdown_by_key(_rows), do: %{}

  defp raw_file_io_error_breakdown_key(row) when is_map(row) do
    {
      native_gateway_get(row, :operation),
      native_gateway_get(row, :reason),
      native_gateway_get(row, :pathClass)
    }
  end

  defp raw_file_io_counter_rates(row, previous, elapsed_seconds) do
    calls_delta = native_gateway_counter_delta(row, previous, :calls)
    total_ms_delta = native_gateway_counter_delta(row, previous, :totalMs)

    row
    |> maybe_put_rate(
      :callsPerSecond,
      native_gateway_counter_rate(row, previous, :calls, elapsed_seconds)
    )
    |> maybe_put_rate(
      :okPerSecond,
      native_gateway_counter_rate(row, previous, :ok, elapsed_seconds)
    )
    |> maybe_put_rate(
      :errorsPerSecond,
      native_gateway_counter_rate(row, previous, :errors, elapsed_seconds)
    )
    |> maybe_put_rate(
      :bytesPerSecond,
      native_gateway_counter_rate(row, previous, :bytes, elapsed_seconds)
    )
    |> maybe_put_rate(
      :itemsPerSecond,
      native_gateway_counter_rate(row, previous, :items, elapsed_seconds)
    )
    |> maybe_put_rate(
      :wallMsPerSecond,
      native_gateway_counter_rate(row, previous, :totalMs, elapsed_seconds)
    )
    |> maybe_put_rate(:avgMs, avg_delta(total_ms_delta, calls_delta))
  end

  defp avg_delta(total_delta, count_delta)
       when is_number(total_delta) and is_number(count_delta) and count_delta > 0,
       do: total_delta / count_delta

  defp avg_delta(_total_delta, _count_delta), do: nil

  defp hour_index_hidx_snapshot do
    HourIndexHidx.stats()
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp camera_index_cidx_snapshot do
    CameraIndexCidx.stats()
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp motion_event_range_store_snapshot do
    MotionEventRangeStore.stats()
    |> json_safe()
    |> motion_event_range_store_with_rates()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp motion_event_range_store_with_rates(%{} = snapshot) do
    now_ms = System.monotonic_time(:millisecond)
    previous = cache_get(@motion_event_range_store_rate_cache_key)
    enriched = enrich_motion_event_range_store_rates(snapshot, previous, now_ms)
    cache_put(@motion_event_range_store_rate_cache_key, %{at_ms: now_ms, snapshot: snapshot})
    enriched
  end

  defp motion_event_range_store_with_rates(snapshot), do: snapshot

  defp enrich_motion_event_range_store_rates(
         snapshot,
         %{at_ms: previous_ms, snapshot: previous},
         now_ms
       )
       when is_integer(previous_ms) and is_map(previous) do
    elapsed_seconds = max((now_ms - previous_ms) / 1_000, 0.001)

    snapshot
    |> native_gateway_update(:append, %{}, fn append ->
      motion_event_range_store_operation_rates(
        append,
        native_gateway_get(previous, :append) || %{},
        elapsed_seconds
      )
    end)
    |> native_gateway_update(:read, %{}, fn read ->
      motion_event_range_store_operation_rates(
        read,
        native_gateway_get(previous, :read) || %{},
        elapsed_seconds
      )
    end)
  end

  defp enrich_motion_event_range_store_rates(snapshot, _previous, _now_ms), do: snapshot

  defp motion_event_range_store_operation_rates(%{} = current, previous, elapsed_seconds) do
    current
    |> maybe_put_rate(
      :callsPerSecond,
      native_gateway_counter_rate(current, previous, :calls, elapsed_seconds)
    )
    |> maybe_put_rate(
      :itemsPerSecond,
      native_gateway_counter_rate(current, previous, :items, elapsed_seconds)
    )
    |> maybe_put_rate(
      :bytesPerSecond,
      native_gateway_counter_rate(current, previous, :bytes, elapsed_seconds)
    )
    |> maybe_put_rate(
      :errorsPerSecond,
      native_gateway_counter_rate(current, previous, :errors, elapsed_seconds)
    )
  end

  defp motion_event_range_store_operation_rates(current, _previous, _elapsed_seconds), do: current

  defp disk_io_scheduler_snapshot do
    DiskIoScheduler.stats(@disk_io_scheduler_snapshot_timeout_ms)
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp timelapse_snapshot do
    TimelapseMetrics.snapshot()
    |> Map.put(:transcodeLimiter, TranscodeLimiter.stats(@timelapse_snapshot_timeout_ms))
  end

  defp write_queue_snapshot(opts) do
    deadline_ms =
      System.monotonic_time(:millisecond) + @write_queue_snapshot_timeout_ms + 150

    [
      targetBroker: fn -> ArchiveTargetBroker.stats(@write_queue_snapshot_timeout_ms) end,
      commitQueue: fn -> ArchiveCommitQueue.stats(@write_queue_snapshot_timeout_ms) end
    ]
    |> Enum.map(fn {key, stats_fun} ->
      {key, Task.async(fn -> write_queue_stats(stats_fun) end)}
    end)
    |> Enum.map(fn {key, task} ->
      {key, await_write_queue_stats(task, deadline_ms)}
    end)
    |> Map.new()
    |> compact_write_queue_snapshot(opts.include_write_queue_details)
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp compact_write_queue_snapshot(snapshot, true), do: snapshot

  defp compact_write_queue_snapshot(snapshot, false) when is_map(snapshot) do
    Enum.reduce([:targetBroker, :commitQueue], snapshot, fn key, acc ->
      if Map.has_key?(acc, key), do: Map.update!(acc, key, &drop_shard_details/1), else: acc
    end)
  end

  defp compact_write_queue_snapshot(snapshot, _include_details?), do: snapshot

  defp drop_shard_details(stats) when is_map(stats), do: Map.delete(stats, :shards)
  defp drop_shard_details(stats), do: stats

  defp write_queue_stats(stats_fun) do
    stats_fun.()
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp ingest_profile_summary_snapshot do
    cached_expensive_snapshot(
      @ingest_profile_summary_cache_key,
      @ingest_profile_summary_cache_ttl_ms,
      fn ->
        IngestProfiler.profile(
          source: :native_ingest_metrics,
          include_cpu: :cached,
          include_streams: false,
          cpu_sample_interval_ms: SesameDvr.system_metrics_history_native_cpu_sample_interval_ms()
        )
        |> Map.take([:collectedAt, :intervalMs, :logicalCores, :summary])
      end
    )
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp await_write_queue_stats(task, deadline_ms) do
    timeout_ms = max(deadline_ms - System.monotonic_time(:millisecond), 0)

    case Task.yield(task, timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, stats} -> stats
      {:exit, _reason} -> %{status: "unavailable"}
      nil -> %{status: "timeout"}
    end
  end

  defp retention_snapshot(_opts) do
    RetentionScheduler.metrics()
    |> Map.put(:deleteQueue, RetentionDeleteQueue.stats(@retention_queue_snapshot_timeout_ms))
    |> Map.put(:catalogCache, RetentionCleaner.retention_catalog_cache_stats())
    |> Map.put(:catalogWarmup, RetentionCatalogWarmup.stats())
    |> Map.put(
      :volumeIndexMaterializer,
      VolumeIndexMaterializer.stats(@retention_queue_snapshot_timeout_ms)
    )
    |> Map.put(
      :recordingStatusCache,
      RecordingStatusCache.stats(@retention_queue_snapshot_timeout_ms)
    )
    |> Map.put(
      :timelapseSegmentsCache,
      TimelapseSegmentsCache.stats(@retention_queue_snapshot_timeout_ms)
    )
    |> Map.put(
      :motionTimelineCache,
      MotionTimelineCache.stats(@retention_queue_snapshot_timeout_ms)
    )
    |> Map.put(
      :timelineDirectCache,
      SesameDvr.Web.StatusController.timeline_direct_cache_stats()
    )
    |> json_safe()
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp retention_light_snapshot do
    %{
      status: "disabled",
      deleteQueue: RetentionDeleteQueue.light_stats()
    }
    |> json_safe()
  rescue
    _error -> %{status: "disabled", deleteQueue: %{status: "unavailable"}}
  catch
    :exit, _reason -> %{status: "disabled", deleteQueue: %{status: "unavailable"}}
  end

  defp json_safe(value) when is_map(value) do
    value
    |> Enum.map(fn {key, value} -> {key, json_safe(value)} end)
    |> Map.new()
  end

  defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)

  defp json_safe(value) when is_tuple(value) do
    case Tuple.to_list(value) do
      [type, details] when is_atom(type) and is_map(details) ->
        %{type: type, details: json_safe(details)}

      [type | values] when is_atom(type) ->
        %{type: type, values: Enum.map(values, &json_safe/1)}

      _other ->
        inspect(value)
    end
  end

  defp json_safe(value), do: value

  defp edge_agent_snapshot do
    push = PushSessionRegistry.snapshot()
    sessions = Map.get(push, :sessions) || Map.get(push, "sessions") || []

    EdgeAgents.metrics()
    |> Map.put(:pushSessions, %{
      total: length(sessions),
      active: Enum.count(sessions, &(Map.get(&1, :status) == "active")),
      bytesPerSecond: sum_number_field(sessions, :bytesPerSecond),
      packetsPerSecond: sum_number_field(sessions, :packetsPerSecond),
      authFailures: length(Map.get(push, :authFailures) || Map.get(push, "authFailures") || [])
    })
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  defp host_snapshot do
    %{
      hostname: hostname(),
      os: os_label(),
      uptimeSeconds: proc_uptime_seconds(),
      beamUptimeSeconds: beam_uptime_seconds(),
      elixirVersion: System.version(),
      otpRelease: :erlang.system_info(:otp_release) |> to_string()
    }
  end

  defp hardware_snapshot do
    case :persistent_term.get(@hardware_cache_key, nil) do
      nil ->
        snapshot = collect_hardware_snapshot()
        :persistent_term.put(@hardware_cache_key, snapshot)
        snapshot

      snapshot ->
        snapshot
    end
  end

  defp collect_hardware_snapshot do
    %{
      system: system_hardware(),
      cpu: cpu_hardware(),
      memory: memory_hardware(),
      gpus: gpu_hardware(),
      blockDevices: block_devices()
    }
  end

  defp system_hardware do
    %{
      architecture: :erlang.system_info(:system_architecture) |> to_string(),
      kernel: kernel_release(),
      vendor: sys_dmi_value("sys_vendor"),
      product: sys_dmi_value("product_name"),
      board: sys_dmi_value("board_name")
    }
  end

  defp kernel_release do
    case System.cmd("uname", ["-r"], stderr_to_stdout: true) do
      {output, 0} -> String.trim(output)
      {_output, _status} -> nil
    end
  rescue
    _error -> nil
  end

  defp sys_dmi_value(name) do
    ["/sys/class/dmi/id", name]
    |> Path.join()
    |> RawFileIO.read()
    |> case do
      {:ok, value} -> blank_to_nil(String.trim(value))
      {:error, _reason} -> nil
    end
  end

  defp cpu_hardware do
    cpuinfo = proc_cpuinfo()
    models = cpu_model_counts(cpuinfo)

    %{
      logicalCores: logical_cores(),
      models: models,
      model: models |> List.first() |> model_name(),
      physicalPackages: physical_package_count(cpuinfo)
    }
  end

  defp proc_cpuinfo do
    Path.join(@proc_root, "cpuinfo")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n\n", trim: true)
        |> Enum.map(&cpuinfo_section/1)
        |> Enum.reject(&(map_size(&1) == 0))

      {:error, _reason} ->
        []
    end
  end

  defp cpuinfo_section(section) do
    section
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case String.split(line, ":", parts: 2) do
        [key, value] -> [{String.trim(key), String.trim(value)}]
        _other -> []
      end
    end)
    |> Map.new()
  end

  defp cpu_model_counts(cpuinfo) do
    cpuinfo
    |> Enum.map(fn section ->
      Map.get(section, "model name") || Map.get(section, "Hardware") ||
        Map.get(section, "Processor")
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Enum.map(fn {model, count} -> %{model: model, count: count} end)
    |> Enum.sort_by(& &1.model)
  end

  defp model_name(%{model: model}), do: model
  defp model_name(_other), do: nil

  defp physical_package_count(cpuinfo) do
    packages =
      cpuinfo
      |> Enum.map(&Map.get(&1, "physical id"))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    case packages do
      [] -> nil
      values -> length(values)
    end
  end

  defp memory_hardware do
    meminfo = proc_meminfo()

    %{
      totalBytes: bytes_from_kb(meminfo["MemTotal"]),
      swapTotalBytes: bytes_from_kb(meminfo["SwapTotal"])
    }
  end

  defp gpu_hardware do
    case System.cmd("lspci", [], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.filter(&gpu_pci_line?/1)
        |> Enum.map(&gpu_from_lspci_line/1)

      {_output, _status} ->
        []
    end
  rescue
    _error -> []
  end

  defp gpu_pci_line?(line) do
    String.match?(line, ~r/(VGA compatible controller|3D controller|Display controller)/i)
  end

  defp gpu_from_lspci_line(line) do
    case String.split(line, ": ", parts: 2) do
      [slot_and_class, model] ->
        [slot | _class] = String.split(slot_and_class, " ", parts: 2)
        %{slot: slot, model: model}

      _other ->
        %{slot: nil, model: line}
    end
  end

  defp block_devices do
    case System.cmd(
           "lsblk",
           ["-J", "-b", "-o", "NAME,TYPE,SIZE,MODEL,ROTA,TRAN,MOUNTPOINT,FSTYPE"],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        case Jason.decode(output) do
          {:ok, %{"blockdevices" => devices}} when is_list(devices) ->
            Enum.map(devices, &normalize_block_device/1)

          _other ->
            []
        end

      {_output, _status} ->
        []
    end
  rescue
    _error -> []
  end

  defp normalize_block_device(device) when is_map(device) do
    %{
      name: Map.get(device, "name"),
      type: Map.get(device, "type"),
      sizeBytes: parse_int(Map.get(device, "size")),
      model: blank_to_nil(Map.get(device, "model")),
      rotational: rotational_value(Map.get(device, "rota")),
      transport: blank_to_nil(Map.get(device, "tran")),
      mountpoint: blank_to_nil(Map.get(device, "mountpoint")),
      filesystem: blank_to_nil(Map.get(device, "fstype")),
      children:
        device
        |> Map.get("children", [])
        |> List.wrap()
        |> Enum.map(&normalize_block_device/1)
    }
  end

  defp normalize_block_device(_device), do: %{}

  defp rotational_value(true), do: true
  defp rotational_value(false), do: false
  defp rotational_value(1), do: true
  defp rotational_value(0), do: false
  defp rotational_value("1"), do: true
  defp rotational_value("0"), do: false
  defp rotational_value(_value), do: nil

  defp hostname do
    case :inet.gethostname() do
      {:ok, name} -> to_string(name)
      {:error, _reason} -> System.get_env("HOSTNAME") || "unknown"
    end
  end

  defp os_label do
    {family, name} = :os.type()
    "#{family}/#{name}"
  end

  defp proc_uptime_seconds do
    case RawFileIO.read(Path.join(@proc_root, "uptime")) do
      {:ok, content} ->
        content
        |> String.split()
        |> List.first()
        |> parse_float()
        |> case do
          nil -> nil
          seconds -> trunc(seconds)
        end

      {:error, _reason} ->
        nil
    end
  end

  defp beam_uptime_seconds do
    {milliseconds, _since_last_call} = :erlang.statistics(:wall_clock)
    System.convert_time_unit(milliseconds, :millisecond, :second)
  end

  defp cpu_snapshot do
    samples = proc_cpu_samples()

    %{
      logicalCores: logical_cores(),
      schedulersOnline: :erlang.system_info(:schedulers_online),
      loadAverage: load_average(),
      aggregate: Enum.find(samples, &(&1.name == "cpu")),
      cores: Enum.reject(samples, &(&1.name == "cpu"))
    }
  end

  defp beam_scheduler_snapshot do
    normal = safe_system_info(:schedulers, 0)
    dirty_cpu = safe_system_info(:dirty_cpu_schedulers, 0)
    dirty_io = safe_system_info(:dirty_io_schedulers, 0)

    case scheduler_wall_time_all_sample() do
      {:ok, current} ->
        previous = cache_get(@beam_scheduler_wall_time_cache_key)
        cache_put(@beam_scheduler_wall_time_cache_key, current)

        rows =
          scheduler_wall_time_rows(
            current,
            previous,
            normal,
            dirty_cpu,
            dirty_io
          )

        %{
          status: "ok",
          wallTimeEnabled: true,
          schedulers: normal,
          schedulersOnline: safe_system_info(:schedulers_online, normal),
          dirtyCpuSchedulers: dirty_cpu,
          dirtyCpuSchedulersOnline: safe_system_info(:dirty_cpu_schedulers_online, dirty_cpu),
          dirtyIoSchedulers: dirty_io,
          runQueue: safe_statistics(:run_queue),
          totalRunQueueLengths: safe_statistics(:total_run_queue_lengths),
          totalActiveTasks: safe_statistics(:total_active_tasks),
          runQueueLengthsAllCount:
            case safe_statistics(:run_queue_lengths_all) do
              values when is_list(values) -> length(values)
              _other -> nil
            end,
          pools: %{
            normal: scheduler_pool_summary(rows, :normal),
            dirtyCpu: scheduler_pool_summary(rows, :dirty_cpu),
            dirtyIo: scheduler_pool_summary(rows, :dirty_io)
          }
        }

      {:error, reason} ->
        %{
          status: "unavailable",
          error: inspect(reason),
          schedulers: normal,
          dirtyCpuSchedulers: dirty_cpu,
          dirtyIoSchedulers: dirty_io
        }
    end
  end

  defp scheduler_wall_time_all_sample do
    _previous_flag = :erlang.system_flag(:scheduler_wall_time, true)
    {:ok, :erlang.statistics(:scheduler_wall_time_all)}
  rescue
    error -> {:error, error}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp scheduler_wall_time_rows(current, previous, normal, dirty_cpu, dirty_io)
       when is_list(current) do
    previous_map =
      case previous do
        values when is_list(values) ->
          Map.new(values, fn {id, active, total} -> {id, {active, total}} end)

        _other ->
          %{}
      end

    dirty_cpu_max_id = normal + dirty_cpu
    dirty_io_max_id = dirty_cpu_max_id + dirty_io

    Enum.map(current, fn {id, active, total} ->
      {previous_active, previous_total} = Map.get(previous_map, id, {active, total})
      active_delta = max(active - previous_active, 0)
      total_delta = max(total - previous_total, 0)

      percent =
        if total_delta > 0 do
          active_delta * 100.0 / total_delta
        else
          nil
        end

      pool =
        cond do
          id <= normal -> :normal
          id <= dirty_cpu_max_id -> :dirty_cpu
          id <= dirty_io_max_id -> :dirty_io
          true -> :other
        end

      %{id: id, pool: pool, percent: percent}
    end)
  end

  defp scheduler_wall_time_rows(_current, _previous, _normal, _dirty_cpu, _dirty_io), do: []

  defp scheduler_pool_summary(rows, pool) do
    pool_rows = Enum.filter(rows, &(&1.pool == pool))

    values =
      pool_rows
      |> Enum.map(& &1.percent)
      |> Enum.reject(&is_nil/1)

    %{
      count: length(pool_rows),
      sumPercent: rounded_sum(values),
      maxPercent: rounded_max(values),
      avgPercent: rounded_avg(values),
      top:
        pool_rows
        |> Enum.filter(&is_number(&1.percent))
        |> Enum.sort_by(&(-&1.percent))
        |> Enum.take(10)
        |> Enum.map(fn row ->
          %{schedulerId: row.id, percent: rounded_float(row.percent)}
        end)
    }
  end

  defp rounded_sum([]), do: nil
  defp rounded_sum(values), do: values |> Enum.sum() |> rounded_float()

  defp rounded_max([]), do: nil
  defp rounded_max(values), do: values |> Enum.max() |> rounded_float()

  defp rounded_avg([]), do: nil

  defp rounded_avg(values),
    do: values |> Enum.sum() |> Kernel./(length(values)) |> rounded_float()

  defp rounded_float(value) when is_number(value), do: Float.round(value * 1.0, 2)
  defp rounded_float(_value), do: nil

  defp safe_system_info(item, default) do
    :erlang.system_info(item)
  rescue
    _error -> default
  catch
    _kind, _reason -> default
  end

  defp safe_statistics(item) do
    :erlang.statistics(item)
  rescue
    _error -> nil
  catch
    _kind, _reason -> nil
  end

  defp cpu_and_process_usage(cpu, processes) do
    current = usage_sample(cpu, processes)
    previous = cache_get(@usage_cache_key)
    cache_put(@usage_cache_key, current)

    {annotate_cpu_usage(cpu, previous),
     annotate_process_usage(processes, previous, current, logical_core_count(cpu))}
  end

  defp usage_sample(cpu, processes) do
    %{
      aggregate: Map.get(cpu, :aggregate),
      cores: cpu |> Map.get(:cores, []) |> Map.new(&{&1.name, &1}),
      processCpuTimeByPid:
        processes
        |> Enum.flat_map(fn
          %{pid: pid, cpuTimeJiffies: cpu_time} when is_integer(pid) and is_integer(cpu_time) ->
            [{pid, cpu_time}]

          _process ->
            []
        end)
        |> Map.new()
    }
  end

  defp annotate_cpu_usage(cpu, nil), do: annotate_cpu_usage(cpu, %{})

  defp annotate_cpu_usage(cpu, previous) do
    aggregate = Map.get(cpu, :aggregate)
    previous_aggregate = Map.get(previous, :aggregate)
    cores = Map.get(cpu, :cores, [])
    previous_cores = Map.get(previous, :cores, %{})

    %{
      cpu
      | aggregate:
          put_usage_percent(
            aggregate,
            cpu_usage_percent(aggregate, previous_aggregate)
          ),
        cores:
          Enum.map(cores, fn core ->
            put_usage_percent(core, cpu_usage_percent(core, Map.get(previous_cores, core.name)))
          end)
    }
  end

  defp put_usage_percent(nil, _usage_percent), do: nil
  defp put_usage_percent(sample, usage_percent), do: Map.put(sample, :usagePercent, usage_percent)

  defp cpu_usage_percent(%{total: total, busy: busy}, %{
         total: previous_total,
         busy: previous_busy
       })
       when is_integer(total) and is_integer(busy) and is_integer(previous_total) and
              is_integer(previous_busy) do
    total_delta = total - previous_total
    busy_delta = busy - previous_busy

    if total_delta > 0 do
      busy_delta
      |> Kernel./(total_delta)
      |> Kernel.*(100)
      |> clamp_percent()
    end
  end

  defp cpu_usage_percent(_current, _previous), do: nil

  defp annotate_process_usage(processes, nil, _current, _cores),
    do: annotate_process_usage(processes, %{}, %{}, nil)

  defp annotate_process_usage(processes, previous, current, cores) do
    current_aggregate = Map.get(current, :aggregate)
    previous_aggregate = Map.get(previous, :aggregate)
    total_delta = counter_delta(current_aggregate, previous_aggregate, :total)
    previous_process_cpu = Map.get(previous, :processCpuTimeByPid, %{})

    Enum.map(processes, fn process ->
      cpu_percent =
        process_cpu_percent(
          process,
          Map.get(previous_process_cpu, process.pid),
          total_delta,
          cores
        )

      Map.put(process, :cpuPercent, cpu_percent)
    end)
  end

  defp process_cpu_percent(
         %{cpuTimeJiffies: current_cpu_time},
         previous_cpu_time,
         total_delta,
         cores
       )
       when is_integer(current_cpu_time) and is_integer(previous_cpu_time) and
              is_integer(total_delta) and
              total_delta > 0 and is_integer(cores) and cores > 0 do
    cpu_delta = max(current_cpu_time - previous_cpu_time, 0)

    cpu_delta
    |> Kernel./(total_delta)
    |> Kernel.*(cores * 100)
    |> max(0)
  end

  defp process_cpu_percent(_process, _previous_cpu_time, _total_delta, _cores), do: nil

  defp counter_delta(current, previous, key) when is_map(current) and is_map(previous) do
    current_value = Map.get(current, key)
    previous_value = Map.get(previous, key)

    if is_integer(current_value) and is_integer(previous_value) do
      current_value - previous_value
    end
  end

  defp counter_delta(_current, _previous, _key), do: nil

  defp logical_core_count(%{logicalCores: cores}) when is_integer(cores) and cores > 0, do: cores

  defp logical_core_count(%{cores: cores}) when is_list(cores) and length(cores) > 0 do
    length(cores)
  end

  defp logical_core_count(_cpu), do: 1

  defp clamp_percent(value) when is_number(value), do: min(max(value, 0), 100)
  defp clamp_percent(_value), do: nil

  defp logical_cores do
    case :erlang.system_info(:logical_processors_available) do
      count when is_integer(count) and count > 0 -> count
      _other -> :erlang.system_info(:schedulers_online)
    end
  end

  defp proc_cpu_samples do
    Path.join(@proc_root, "stat")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.filter(&String.starts_with?(&1, "cpu"))
        |> Enum.map(&cpu_sample_from_line/1)
        |> Enum.reject(&is_nil/1)

      {:error, _reason} ->
        []
    end
  end

  defp cpu_sample_from_line(line) do
    case String.split(line, ~r/\s+/, trim: true) do
      [name | values] when name == "cpu" or binary_part(name, 0, 3) == "cpu" ->
        counters = Enum.map(values, &parse_int/1)
        idle = counter_at(counters, 3) + counter_at(counters, 4)
        total = Enum.sum(counters)

        %{
          name: name,
          total: total,
          idle: idle,
          busy: max(total - idle, 0),
          times: %{
            user: counter_at(counters, 0),
            nice: counter_at(counters, 1),
            system: counter_at(counters, 2),
            idle: counter_at(counters, 3),
            iowait: counter_at(counters, 4),
            irq: counter_at(counters, 5),
            softirq: counter_at(counters, 6),
            steal: counter_at(counters, 7)
          }
        }

      _other ->
        nil
    end
  rescue
    ArgumentError -> nil
  end

  defp counter_at(values, index), do: Enum.at(values, index, 0) || 0

  defp load_average do
    case RawFileIO.read(Path.join(@proc_root, "loadavg")) do
      {:ok, content} ->
        [one, five, fifteen, process_counts | _rest] = String.split(content, ~r/\s+/, trim: true)
        {running, total} = parse_process_counts(process_counts)

        %{
          oneMinute: parse_float(one),
          fiveMinute: parse_float(five),
          fifteenMinute: parse_float(fifteen),
          runningProcesses: running,
          totalProcesses: total
        }

      {:error, _reason} ->
        nil
    end
  rescue
    MatchError -> nil
  end

  defp system_pressure_snapshot do
    Path.join(@proc_root, "stat")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.reduce(%{}, &put_system_pressure_line/2)

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp put_system_pressure_line(line, acc) do
    case String.split(line, ~r/\s+/, trim: true) do
      ["ctxt", value] ->
        Map.put(acc, :contextSwitches, parse_int(value))

      ["processes", value] ->
        Map.put(acc, :processesCreated, parse_int(value))

      ["procs_running", value] ->
        Map.put(acc, :procsRunning, parse_int(value))

      ["procs_blocked", value] ->
        Map.put(acc, :procsBlocked, parse_int(value))

      ["intr", value | _rest] ->
        Map.put(acc, :interrupts, parse_int(value))

      ["softirq", total | values] ->
        softirqs =
          values
          |> Enum.map(&parse_int/1)
          |> Enum.with_index()
          |> Map.new(fn {value, index} ->
            {Enum.at(@softirq_names, index, :"softirq#{index}"), value}
          end)
          |> Map.put(:total, parse_int(total))

        Map.put(acc, :softirqs, softirqs)

      _other ->
        acc
    end
  end

  defp parse_process_counts(value) do
    case String.split(value || "", "/", trim: true) do
      [running, total] -> {parse_int(running), parse_int(total)}
      _other -> {nil, nil}
    end
  end

  defp memory_snapshot(sesame_dvr_processes, processes) do
    meminfo = proc_meminfo()
    total = bytes_from_kb(meminfo["MemTotal"])
    available = bytes_from_kb(meminfo["MemAvailable"])
    free = bytes_from_kb(meminfo["MemFree"])
    buffers = bytes_from_kb(meminfo["Buffers"])
    cached = bytes_from_kb(meminfo["Cached"])
    computed_available = available || sum_present([free, buffers, cached])
    used = subtract_present(total, computed_available)
    dvr_processes = get_in(sesame_dvr_processes, [:byRole, :dvr]) || %{}
    onvif_processes = get_in(sesame_dvr_processes, [:byRole, :onvif]) || %{}
    beam_total_bytes = :erlang.memory(:total)
    native_ingest_running = native_ingest_running?()
    ingest_process_memory_bytes = Map.get(dvr_processes, :ingestMemoryBytes)

    ingest_native_memory_bytes =
      ingest_native_memory_bytes(
        Map.get(dvr_processes, :totalMemoryBytes),
        beam_total_bytes,
        ingest_process_memory_bytes,
        native_ingest_running
      )

    ingest_memory_bytes =
      sum_present([ingest_process_memory_bytes, ingest_native_memory_bytes])

    ingest_process_rss_bytes = Map.get(dvr_processes, :ingestRssBytes)

    ingest_native_rss_bytes =
      ingest_native_memory_bytes(
        Map.get(dvr_processes, :totalRssBytes),
        beam_total_bytes,
        ingest_process_rss_bytes,
        native_ingest_running
      )

    ingest_rss_bytes = sum_present([ingest_process_rss_bytes, ingest_native_rss_bytes])

    %{
      totalBytes: total,
      usedBytes: used,
      availableBytes: computed_available,
      freeBytes: free,
      buffersBytes: buffers,
      cachedBytes: cached,
      swapTotalBytes: bytes_from_kb(meminfo["SwapTotal"]),
      swapFreeBytes: bytes_from_kb(meminfo["SwapFree"]),
      beamTotalBytes: beam_total_bytes,
      beamProcessBytes: :erlang.memory(:processes),
      serviceBeamRssBytes: sesame_dvr_processes.beamRssBytes,
      serviceTotalRssBytes: sesame_dvr_processes.totalRssBytes,
      serviceMemoryBytes: sesame_dvr_processes.totalMemoryBytes,
      dvrMemoryBytes:
        subtract_present(
          Map.get(dvr_processes, :totalMemoryBytes),
          ingest_memory_bytes
        ),
      ingestMemoryBytes: ingest_memory_bytes,
      ingestNativeMemoryBytes: ingest_native_memory_bytes,
      ingestProcessMemoryBytes: ingest_process_memory_bytes,
      ingestNativeMemoryEstimated: native_ingest_running,
      onvifMemoryBytes: Map.get(onvif_processes, :totalMemoryBytes),
      nginxMemoryBytes: nginx_memory_bytes(processes),
      dvrRssBytes: subtract_present(Map.get(dvr_processes, :totalRssBytes), ingest_rss_bytes),
      ingestRssBytes: ingest_rss_bytes,
      ingestNativeRssBytes: ingest_native_rss_bytes,
      ingestProcessRssBytes: ingest_process_rss_bytes,
      onvifRssBytes: Map.get(onvif_processes, :totalRssBytes),
      nginxRssBytes: nginx_rss_bytes(processes),
      erlangMemory: erlang_memory_snapshot()
    }
  end

  defp ingest_native_memory_bytes(dvr_total_bytes, beam_total_bytes, ingest_process_bytes, true) do
    dvr_total_bytes
    |> subtract_present(sum_present([beam_total_bytes, ingest_process_bytes]))
    |> non_negative_or_zero()
  end

  defp ingest_native_memory_bytes(
         _dvr_total_bytes,
         _beam_total_bytes,
         _ingest_process_bytes,
         _running
       ),
       do: 0

  defp native_ingest_running? do
    config = Store.get()

    config.cameras
    |> RuntimeState.runtime_statuses()
    |> Enum.any?(fn {_name, status} ->
      Map.get(status, :running) == true and Map.get(status, :ingest_producer) == "ffmpeg_nif"
    end)
  rescue
    _error -> false
  catch
    _kind, _reason -> false
  end

  defp stream_counts_snapshot do
    config = Store.get()
    statuses = RuntimeState.runtime_statuses(config.cameras)
    stale_ms = archive_writing_stale_ms(config)
    now_ms = System.system_time(:millisecond)

    counts =
      Enum.reduce(config.cameras, empty_stream_counts(), fn %Config.Camera{name: name} = camera,
                                                            acc ->
        status = Map.get(statuses, name, %{})
        config_enabled? = camera.enabled == true
        archive_enabled? = camera.archive_enabled != false
        runtime_desired? = Map.get(status, :runtime_desired) == true
        running? = Map.get(status, :running) == true
        stopping? = Map.get(status, :stopping) == true

        archive_writing? =
          archive_enabled? and running? and
            (DiskFlowMetrics.archive_writing?(name, stale_ms) or
               recent_archive_ingest_activity?(status, now_ms))

        live_buffer_active? =
          not archive_enabled? and running? and recent_live_ingest_activity?(status, now_ms)

        acc
        |> Map.update!(:total, &(&1 + 1))
        |> increment_bool(:configOn, config_enabled?)
        |> increment_bool(:configOff, not config_enabled?)
        |> increment_bool(:runtimeOn, runtime_desired?)
        |> increment_bool(:runtimeOff, not runtime_desired?)
        |> increment_bool(:runtimeStopping, stopping?)
        |> increment_bool(:archiveWriting, runtime_desired? and archive_writing?)
        |> increment_bool(
          :archiveNotWriting,
          runtime_desired? and archive_enabled? and not archive_writing?
        )
        |> increment_bool(:liveBufferActive, runtime_desired? and live_buffer_active?)
      end)

    Map.put(counts, :asyncStopper, AsyncStopper.stats())
  rescue
    _error -> Map.put(empty_stream_counts(), :error, "stream_counts_failed")
  catch
    _kind, _reason -> Map.put(empty_stream_counts(), :error, "stream_counts_unavailable")
  end

  defp empty_stream_counts do
    %{
      total: 0,
      configOn: 0,
      configOff: 0,
      runtimeOn: 0,
      runtimeOff: 0,
      runtimeStopping: 0,
      archiveWriting: 0,
      archiveNotWriting: 0,
      liveBufferActive: 0
    }
  end

  defp increment_bool(map, key, true), do: Map.update!(map, key, &(&1 + 1))
  defp increment_bool(map, _key, _value), do: map

  defp archive_writing_stale_ms(%Config{} = config) do
    segment_ms =
      case config.segment_duration do
        value when is_number(value) and value > 0 -> round(value * 1_000)
        _other -> 4_000
      end

    configured_ms =
      case config.archive_stale_restart_after_seconds do
        value when is_number(value) and value > 0 -> round(value * 1_000)
        _other -> 300_000
      end

    max(configured_ms, segment_ms * 3)
  end

  defp recent_live_ingest_activity?(runtime, now_ms) when is_map(runtime) do
    stats = Map.get(runtime, :ingest_stats) || Map.get(runtime, "ingest_stats") || %{}
    last_packet_unix_ms = stat_int(stats, :lastPacketUnixMs)

    is_integer(last_packet_unix_ms) and last_packet_unix_ms > 0 and
      now_ms - last_packet_unix_ms <= @live_ingest_activity_window_ms and
      ingest_processed_packets?(stats)
  end

  defp recent_live_ingest_activity?(_runtime, _now_ms), do: false

  defp recent_archive_ingest_activity?(runtime, now_ms) when is_map(runtime) do
    stats = Map.get(runtime, :ingest_stats) || Map.get(runtime, "ingest_stats") || %{}

    recent_live_ingest_activity?(runtime, now_ms) and archive_output_mode?(stats) and
      not stat_truthy?(stats, :archiveWritesSuppressed) and archive_write_observed?(stats)
  end

  defp recent_archive_ingest_activity?(_runtime, _now_ms), do: false

  defp ingest_processed_packets?(stats) do
    Enum.any?([:packetsTotal, :bytesIn, :writePacketNs], &(stat_int(stats, &1) > 0))
  end

  defp archive_output_mode?(stats) do
    stat_string(stats, :outputMode) in ["archive_fmp4_direct"]
  end

  defp archive_write_observed?(stats) do
    Enum.any?(
      [:directOutputWriteBytes, :directFileWriteBytes, :archiveCommitEvents, :directSegmentOpens],
      &(stat_int(stats, &1) > 0)
    )
  end

  defp stat_int(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      _other -> 0
    end
  end

  defp stat_int(_stats, _key), do: 0

  defp stat_string(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      value when is_binary(value) -> value
      value when is_atom(value) -> Atom.to_string(value)
      _other -> nil
    end
  end

  defp stat_string(_stats, _key), do: nil

  defp stat_truthy?(stats, key) when is_map(stats) and is_atom(key) do
    case Map.get(stats, key) || Map.get(stats, Atom.to_string(key)) do
      true -> true
      value when value in [1, "1", "true", "TRUE", "yes", "YES", "on", "ON"] -> true
      _other -> false
    end
  end

  defp stat_truthy?(_stats, _key), do: false

  defp erlang_memory_snapshot do
    :erlang.memory()
    |> Map.new(fn {key, value} -> {erlang_memory_key(key), value} end)
  end

  defp erlang_memory_key(:total), do: :total
  defp erlang_memory_key(:processes), do: :processes
  defp erlang_memory_key(:processes_used), do: :processesUsed
  defp erlang_memory_key(:system), do: :system
  defp erlang_memory_key(:atom), do: :atom
  defp erlang_memory_key(:atom_used), do: :atomUsed
  defp erlang_memory_key(:binary), do: :binary
  defp erlang_memory_key(:code), do: :code
  defp erlang_memory_key(:ets), do: :ets
  defp erlang_memory_key(key), do: key

  defp proc_meminfo do
    Path.join(@proc_root, "meminfo")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Map.new(fn line ->
          [key, value] = String.split(line, ":", parts: 2)
          {key, parse_int(value)}
        end)

      {:error, _reason} ->
        %{}
    end
  rescue
    MatchError -> %{}
  end

  defp kernel_io_snapshot(disks) when is_list(disks) do
    now_ms = System.monotonic_time(:millisecond)
    diskstats = proc_diskstats()
    pressure = proc_pressure_io()
    vmstat = proc_vmstat()
    meminfo = proc_meminfo()
    previous = cache_get(@kernel_io_rate_cache_key)

    cache_put(@kernel_io_rate_cache_key, %{
      monotonicMs: now_ms,
      diskstats: diskstats,
      pressure: pressure,
      vmstat: vmstat
    })

    if map_size(diskstats) == 0 and map_size(pressure) == 0 and map_size(vmstat) == 0 do
      %{status: "unavailable", reason: "linux_proc_io_stats_unavailable"}
    else
      previous = if is_map(previous), do: previous, else: %{}
      previous_ms = Map.get(previous, :monotonicMs)
      elapsed_ms = if is_integer(previous_ms), do: now_ms - previous_ms, else: nil
      rate_elapsed_ms = if is_integer(elapsed_ms) and elapsed_ms > 0, do: elapsed_ms, else: nil
      previous_diskstats = Map.get(previous, :diskstats, %{})
      previous_pressure = Map.get(previous, :pressure, %{})
      previous_vmstat = Map.get(previous, :vmstat, %{})

      devices = kernel_io_devices(disks, diskstats, previous_diskstats, rate_elapsed_ms)

      %{
        status: if(rate_elapsed_ms, do: "ok", else: "warming"),
        elapsedMs: rate_elapsed_ms,
        observedDevices: map_size(diskstats),
        matchedDevices: length(devices),
        totals: kernel_io_totals(devices),
        pressure: kernel_io_pressure_snapshot(pressure, previous_pressure, rate_elapsed_ms),
        vm: kernel_io_vm_snapshot(vmstat, previous_vmstat, rate_elapsed_ms),
        memory: kernel_io_memory_snapshot(meminfo),
        devices: devices
      }
    end
  rescue
    error -> %{status: "unavailable", reason: inspect(error)}
  end

  defp kernel_io_snapshot(_disks), do: %{status: "unavailable", reason: "disk_snapshot_missing"}

  defp kernel_io_devices(disks, diskstats, previous_diskstats, elapsed_ms) do
    disks
    |> Enum.flat_map(fn disk ->
      case kernel_io_device_row(disk, diskstats, previous_diskstats, elapsed_ms) do
        nil -> []
        row -> [row]
      end
    end)
    |> Enum.uniq_by(fn row ->
      {Map.get(row, :volumeId), Map.get(row, :diskRole), Map.get(row, :mount),
       Map.get(row, :device)}
    end)
    |> Enum.sort_by(&kernel_io_device_sort_value/1, :desc)
  end

  defp kernel_io_device_row(disk, diskstats, previous_diskstats, elapsed_ms) when is_map(disk) do
    disk
    |> kernel_io_device_candidates()
    |> Enum.find_value(fn device ->
      case Map.get(diskstats, device) do
        nil -> nil
        stats -> {device, stats}
      end
    end)
    |> case do
      nil ->
        nil

      {device, stats} ->
        previous = Map.get(previous_diskstats, device)

        disk
        |> Map.take([:diskRole, :volumeId, :volumeRoot, :mount, :filesystem, :path])
        |> Map.merge(%{
          device: device,
          inFlight: Map.get(stats, :inFlight)
        })
        |> Map.merge(kernel_io_device_rates(stats, previous, elapsed_ms))
    end
  end

  defp kernel_io_device_row(_disk, _diskstats, _previous_diskstats, _elapsed_ms), do: nil

  defp kernel_io_device_candidates(%{filesystem: filesystem}) when is_binary(filesystem) do
    filesystem
    |> Path.basename()
    |> case do
      "" ->
        []

      name ->
        [parent_block_device_name(name), name]
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
    end
  end

  defp kernel_io_device_candidates(_disk), do: []

  defp parent_block_device_name(name) when is_binary(name) do
    cond do
      Regex.match?(~r/^nvme\d+n\d+p\d+$/, name) ->
        Regex.replace(~r/p\d+$/, name, "")

      Regex.match?(~r/^mmcblk\d+p\d+$/, name) ->
        Regex.replace(~r/p\d+$/, name, "")

      Regex.match?(~r/^(sd|vd|xvd|hd)[a-z]+\d+$/, name) ->
        Regex.replace(~r/\d+$/, name, "")

      true ->
        nil
    end
  end

  defp parent_block_device_name(_name), do: nil

  defp kernel_io_device_rates(stats, previous, elapsed_ms)
       when is_map(stats) and is_map(previous) and is_integer(elapsed_ms) and elapsed_ms > 0 do
    reads_delta = kernel_io_delta(stats, previous, :readsCompleted)
    writes_delta = kernel_io_delta(stats, previous, :writesCompleted)
    sectors_read_delta = kernel_io_delta(stats, previous, :sectorsRead)
    sectors_written_delta = kernel_io_delta(stats, previous, :sectorsWritten)
    read_ms_delta = kernel_io_delta(stats, previous, :readMs)
    write_ms_delta = kernel_io_delta(stats, previous, :writeMs)
    io_ms_delta = kernel_io_delta(stats, previous, :ioMs)
    weighted_io_ms_delta = kernel_io_delta(stats, previous, :weightedIoMs)

    %{
      readsPerSecond: kernel_io_rate(reads_delta, elapsed_ms),
      writesPerSecond: kernel_io_rate(writes_delta, elapsed_ms),
      readBytesPerSecond:
        sectors_read_delta
        |> kernel_io_bytes_from_sectors()
        |> kernel_io_rate(elapsed_ms),
      writeBytesPerSecond:
        sectors_written_delta
        |> kernel_io_bytes_from_sectors()
        |> kernel_io_rate(elapsed_ms),
      readAwaitMs: kernel_io_average_ms(read_ms_delta, reads_delta),
      writeAwaitMs: kernel_io_average_ms(write_ms_delta, writes_delta),
      awaitMs:
        kernel_io_average_ms(
          kernel_io_sum([read_ms_delta, write_ms_delta]),
          kernel_io_sum([reads_delta, writes_delta])
        ),
      aquSz: kernel_io_ratio(weighted_io_ms_delta, elapsed_ms),
      utilPercent:
        io_ms_delta
        |> kernel_io_ratio(elapsed_ms)
        |> kernel_io_percent()
    }
  end

  defp kernel_io_device_rates(_stats, _previous, _elapsed_ms) do
    %{
      readsPerSecond: nil,
      writesPerSecond: nil,
      readBytesPerSecond: nil,
      writeBytesPerSecond: nil,
      readAwaitMs: nil,
      writeAwaitMs: nil,
      awaitMs: nil,
      aquSz: nil,
      utilPercent: nil
    }
  end

  defp kernel_io_device_sort_value(row) do
    Enum.max([
      (Map.get(row, :writeAwaitMs) || 0) / 20,
      Map.get(row, :aquSz) || 0,
      (Map.get(row, :utilPercent) || 0) / 100,
      (Map.get(row, :writeBytesPerSecond) || 0) / 100_000_000
    ])
  end

  defp kernel_io_totals(devices) do
    %{
      readBytesPerSecond: kernel_io_sum_key(devices, :readBytesPerSecond),
      writeBytesPerSecond: kernel_io_sum_key(devices, :writeBytesPerSecond),
      readsPerSecond: kernel_io_sum_key(devices, :readsPerSecond),
      writesPerSecond: kernel_io_sum_key(devices, :writesPerSecond),
      maxReadAwaitMs: kernel_io_max_key(devices, :readAwaitMs),
      maxWriteAwaitMs: kernel_io_max_key(devices, :writeAwaitMs),
      maxAwaitMs: kernel_io_max_key(devices, :awaitMs),
      maxAquSz: kernel_io_max_key(devices, :aquSz),
      maxUtilPercent: kernel_io_max_key(devices, :utilPercent),
      pressureVolumes: Enum.count(devices, &kernel_io_pressure_device?/1)
    }
  end

  defp kernel_io_pressure_device?(row) do
    (Map.get(row, :writeAwaitMs) || 0) >= 20 or
      (Map.get(row, :aquSz) || 0) >= 1 or
      (Map.get(row, :utilPercent) || 0) >= 80
  end

  defp kernel_io_pressure_snapshot(pressure, previous, elapsed_ms) do
    Map.new([:some, :full], fn key ->
      current = Map.get(pressure, key, %{})
      previous_row = if is_map(previous), do: Map.get(previous, key, %{}), else: %{}
      total_delta = kernel_io_delta(current, previous_row, :totalUs)
      ms_per_second = if elapsed_ms, do: kernel_io_ratio(total_delta, elapsed_ms), else: nil
      {key, Map.put(current, :msPerSecond, ms_per_second)}
    end)
  end

  defp kernel_io_vm_snapshot(vmstat, previous, elapsed_ms) do
    nr_dirty = Map.get(vmstat, "nr_dirty")
    nr_writeback = Map.get(vmstat, "nr_writeback")
    nr_dirtied = Map.get(vmstat, "nr_dirtied")
    nr_written = Map.get(vmstat, "nr_written")
    dirtied_delta = kernel_io_delta(vmstat, previous || %{}, "nr_dirtied")
    written_delta = kernel_io_delta(vmstat, previous || %{}, "nr_written")

    %{
      nrDirty: nr_dirty,
      nrWriteback: nr_writeback,
      dirtyBytes: kernel_io_pages_to_bytes(nr_dirty),
      writebackBytes: kernel_io_pages_to_bytes(nr_writeback),
      nrDirtied: nr_dirtied,
      nrWritten: nr_written,
      nrDirtiedPerSecond:
        if(elapsed_ms, do: kernel_io_rate(dirtied_delta, elapsed_ms), else: nil),
      nrWrittenPerSecond: if(elapsed_ms, do: kernel_io_rate(written_delta, elapsed_ms), else: nil)
    }
  end

  defp kernel_io_memory_snapshot(meminfo) do
    %{
      dirtyBytes: bytes_from_kb(Map.get(meminfo, "Dirty")),
      writebackBytes: bytes_from_kb(Map.get(meminfo, "Writeback")),
      writebackTmpBytes: bytes_from_kb(Map.get(meminfo, "WritebackTmp"))
    }
  end

  defp proc_diskstats do
    Path.join(@proc_root, "diskstats")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.reduce(%{}, fn line, acc ->
          case parse_diskstats_line(line) do
            nil -> acc
            %{device: device} = row -> Map.put(acc, device, row)
          end
        end)

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp parse_diskstats_line(line) when is_binary(line) do
    case String.split(line, ~r/\s+/, trim: true) do
      [_major, _minor, device | fields] when length(fields) >= 11 ->
        %{
          device: device,
          readsCompleted: parse_int(Enum.at(fields, 0)),
          readsMerged: parse_int(Enum.at(fields, 1)),
          sectorsRead: parse_int(Enum.at(fields, 2)),
          readMs: parse_int(Enum.at(fields, 3)),
          writesCompleted: parse_int(Enum.at(fields, 4)),
          writesMerged: parse_int(Enum.at(fields, 5)),
          sectorsWritten: parse_int(Enum.at(fields, 6)),
          writeMs: parse_int(Enum.at(fields, 7)),
          inFlight: parse_int(Enum.at(fields, 8)),
          ioMs: parse_int(Enum.at(fields, 9)),
          weightedIoMs: parse_int(Enum.at(fields, 10))
        }

      _other ->
        nil
    end
  end

  defp parse_diskstats_line(_line), do: nil

  defp proc_pressure_io do
    Path.join([@proc_root, "pressure", "io"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.reduce(%{}, fn line, acc ->
          case parse_pressure_line(line) do
            nil -> acc
            {key, row} -> Map.put(acc, key, row)
          end
        end)

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp parse_pressure_line(line) when is_binary(line) do
    case String.split(line, ~r/\s+/, trim: true) do
      [kind | fields] when kind in ["some", "full"] ->
        row =
          Enum.reduce(fields, %{}, fn field, acc ->
            case String.split(field, "=", parts: 2) do
              ["avg10", value] -> Map.put(acc, :avg10, parse_float(value))
              ["avg60", value] -> Map.put(acc, :avg60, parse_float(value))
              ["avg300", value] -> Map.put(acc, :avg300, parse_float(value))
              ["total", value] -> Map.put(acc, :totalUs, parse_int(value))
              _other -> acc
            end
          end)

        {String.to_atom(kind), row}

      _other ->
        nil
    end
  end

  defp parse_pressure_line(_line), do: nil

  defp proc_vmstat do
    Path.join(@proc_root, "vmstat")
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.reduce(%{}, fn line, acc ->
          case String.split(line, ~r/\s+/, trim: true) do
            [key, value | _rest] -> Map.put(acc, key, parse_int(value))
            _other -> acc
          end
        end)

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp process_samples(%{include_os_processes: false}) do
    cached_process_samples(:beam, fn ->
      RawFileIO.with_source(:system_metrics_beam_process_samples, &current_beam_process_samples/0)
    end)
  end

  defp process_samples(_opts) do
    cached_process_samples(:os, fn ->
      RawFileIO.with_source(:system_metrics_os_process_samples, fn ->
        if RawFileIO.dir?(@proc_root),
          do: linux_process_samples(),
          else: fallback_process_samples()
      end)
    end)
  end

  defp cached_process_samples(kind, fun) when is_function(fun, 0) do
    now_ms = System.monotonic_time(:millisecond)
    cache_key = {@process_samples_cache_key, kind}

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, samples: samples}
      when is_integer(cached_at_ms) and now_ms - cached_at_ms <= @process_samples_cache_ttl_ms ->
        samples

      _other ->
        samples = fun.()
        cache_put(cache_key, %{cached_at_ms: now_ms, samples: samples})
        samples
    end
  end

  defp current_beam_process_samples do
    pid_text = System.pid()
    status = proc_status(pid_text)
    stat = proc_pid_stat(pid_text)

    if map_size(status) == 0 and is_nil(stat) do
      fallback_process_samples()
    else
      [
        %{
          pid: parse_int(pid_text),
          name: Map.get(status, "Name") || if(stat, do: stat.name, else: "beam.smp"),
          state: status |> Map.get("State") |> state_code() || if(stat, do: stat.state),
          stateLabel: Map.get(status, "State"),
          rssBytes: status |> Map.get("VmRSS") |> bytes_from_kb(),
          pssBytes: nil,
          threads: status |> Map.get("Threads") |> parse_int(),
          uid: status |> Map.get("Uid") |> first_integer(),
          cpuTimeJiffies: if(stat, do: stat.cpu_time_jiffies),
          serviceUnit: nil,
          serviceRole: SesameDvr.runtime_role() |> Atom.to_string()
        }
      ]
    end
  rescue
    _error -> fallback_process_samples()
  catch
    :exit, _reason -> fallback_process_samples()
  end

  defp linux_process_samples do
    @proc_root
    |> RawFileIO.ls()
    |> case do
      {:ok, entries} ->
        entries
        |> Enum.filter(&numeric?/1)
        |> Enum.flat_map(&linux_process_sample/1)

      {:error, _reason} ->
        fallback_process_samples()
    end
  end

  defp linux_process_sample(pid_text) do
    status = proc_status(pid_text)
    stat = proc_pid_stat(pid_text)

    if map_size(status) == 0 and is_nil(stat) do
      []
    else
      pid = parse_int(pid_text)
      status_state = status |> Map.get("State") |> state_code()
      stat_state = if stat, do: stat.state, else: nil
      service_unit = proc_service_unit(pid_text)
      service_role = sesame_dvr_service_role(pid, service_unit)
      name = Map.get(status, "Name") || if(stat, do: stat.name, else: nil) || pid_text

      [
        %{
          pid: pid,
          name: name,
          state: status_state || stat_state,
          stateLabel: Map.get(status, "State"),
          rssBytes: status |> Map.get("VmRSS") |> bytes_from_kb(),
          pssBytes: process_pss_bytes(pid_text, name, service_role),
          threads: status |> Map.get("Threads") |> parse_int(),
          uid: status |> Map.get("Uid") |> first_integer(),
          cpuTimeJiffies: if(stat, do: stat.cpu_time_jiffies, else: nil),
          serviceUnit: service_unit,
          serviceRole: service_role
        }
      ]
    end
  end

  defp proc_status(pid_text) do
    Path.join([@proc_root, pid_text, "status"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.flat_map(fn line ->
          case String.split(line, ":", parts: 2) do
            [key, value] -> [{key, String.trim(value)}]
            _other -> []
          end
        end)
        |> Map.new()

      {:error, _reason} ->
        %{}
    end
  end

  defp process_pss_bytes(pid_text, name, service_role) do
    if service_role || name == "nginx" do
      pid_text
      |> proc_smaps_rollup()
      |> Map.get("Pss")
      |> bytes_from_kb()
    end
  end

  defp proc_smaps_rollup(pid_text) do
    Path.join([@proc_root, pid_text, "smaps_rollup"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.flat_map(fn line ->
          case String.split(line, ":", parts: 2) do
            [key, value] -> [{key, String.trim(value)}]
            _other -> []
          end
        end)
        |> Map.new()

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp proc_pid_stat(pid_text) do
    path = Path.join([@proc_root, pid_text, "stat"])

    with {:ok, content} <- RawFileIO.read(path),
         [pid, name, state, rest] <-
           Regex.run(~r/^(\d+) \((.*)\) ([A-Z]) (.*)$/, content, capture: :all_but_first) do
      fields = String.split(rest, ~r/\s+/, trim: true)
      utime = fields |> Enum.at(10) |> parse_int()
      stime = fields |> Enum.at(11) |> parse_int()

      %{
        pid: parse_int(pid),
        name: name,
        state: state,
        cpu_time_jiffies: (utime || 0) + (stime || 0)
      }
    else
      _other -> nil
    end
  end

  defp proc_service_unit(pid_text) do
    Path.join([@proc_root, pid_text, "cgroup"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} -> service_unit_from_cgroup(content)
      {:error, _reason} -> nil
    end
  rescue
    _error -> nil
  end

  defp service_unit_from_cgroup(content) when is_binary(content) do
    Regex.run(~r/((?:sesame-dvr|sesame-dvr)(?:-onvif)?\.service)/, content,
      capture: :all_but_first
    )
    |> case do
      [unit] -> unit
      _other -> nil
    end
  end

  defp sesame_dvr_service_role(pid, unit) when is_integer(pid) do
    current_pid = System.pid() |> parse_int()

    cond do
      pid == current_pid -> SesameDvr.runtime_role() |> Atom.to_string()
      unit in ["sesame-dvr.service", "sesame-dvr.service"] -> "dvr"
      unit in ["sesame-dvr-onvif.service", "sesame-dvr-onvif.service"] -> "onvif"
      true -> nil
    end
  rescue
    _error -> nil
  end

  defp sesame_dvr_service_role(_pid, _unit), do: nil

  defp fallback_process_samples do
    [
      %{
        pid: System.pid() |> parse_int(),
        name: "beam.smp",
        state: "R",
        stateLabel: "R (running)",
        rssBytes: :erlang.memory(:total),
        threads: nil,
        uid: nil,
        cpuTimeJiffies: nil,
        serviceUnit: nil,
        serviceRole: SesameDvr.runtime_role() |> Atom.to_string()
      }
    ]
  end

  defp process_snapshot(processes, opts, sesame_dvr_processes) do
    state_counts =
      processes
      |> Enum.map(&(&1.state || "?"))
      |> Enum.frequencies()

    snapshot = %{
      summary: %{
        total: length(processes),
        threads: processes |> Enum.map(&(&1.threads || 0)) |> Enum.sum(),
        running: Map.get(state_counts, "R", 0),
        sleeping: Map.get(state_counts, "S", 0),
        diskSleep: Map.get(state_counts, "D", 0),
        stopped: Map.get(state_counts, "T", 0),
        zombie: Map.get(state_counts, "Z", 0),
        stateCounts: state_counts
      },
      topCpu: top_by(processes, :cpuPercent, 10),
      topMemory: top_by(processes, :rssBytes, 10),
      topCpuTime: top_by(processes, :cpuTimeJiffies, 10),
      sesameDvr: sesame_dvr_processes,
      beam: beam_process_snapshot(opts)
    }

    if opts.include_process_samples do
      Map.put(snapshot, :samples, processes)
    else
      snapshot
    end
  end

  defp sesame_dvr_process_snapshot(processes) do
    service_processes = Enum.filter(processes, &sesame_dvr_process?/1)
    beam_processes = Enum.filter(service_processes, &beam_os_process?/1)

    %{
      total: length(service_processes),
      beamProcesses: length(beam_processes),
      pids: service_processes |> Enum.map(& &1.pid) |> Enum.reject(&is_nil/1),
      beamPids: beam_processes |> Enum.map(& &1.pid) |> Enum.reject(&is_nil/1),
      units:
        service_processes |> Enum.map(& &1.serviceUnit) |> Enum.reject(&is_nil/1) |> Enum.uniq(),
      roles:
        service_processes |> Enum.map(& &1.serviceRole) |> Enum.reject(&is_nil/1) |> Enum.uniq(),
      totalRssBytes: sum_key(service_processes, :rssBytes),
      beamRssBytes: sum_key(beam_processes, :rssBytes),
      ingestRssBytes: ingest_rss_bytes(service_processes),
      totalMemoryBytes: sum_memory_bytes(service_processes),
      beamMemoryBytes: sum_memory_bytes(beam_processes),
      ingestMemoryBytes: ingest_memory_bytes(service_processes),
      cpuTimeJiffies: sum_key(service_processes, :cpuTimeJiffies),
      beamCpuTimeJiffies: sum_key(beam_processes, :cpuTimeJiffies),
      cpuPercent: sum_key(service_processes, :cpuPercent),
      beamCpuPercent: sum_key(beam_processes, :cpuPercent),
      byRole: %{
        dvr: role_process_snapshot(service_processes, "dvr"),
        onvif: role_process_snapshot(service_processes, "onvif")
      }
    }
  end

  defp role_process_snapshot(processes, role) do
    role_processes = Enum.filter(processes, &service_role_matches?(&1.serviceRole, role))
    beam_processes = Enum.filter(role_processes, &beam_os_process?/1)

    %{
      total: length(role_processes),
      beamProcesses: length(beam_processes),
      pids: role_processes |> Enum.map(& &1.pid) |> Enum.reject(&is_nil/1),
      beamPids: beam_processes |> Enum.map(& &1.pid) |> Enum.reject(&is_nil/1),
      totalRssBytes: sum_key(role_processes, :rssBytes),
      beamRssBytes: sum_key(beam_processes, :rssBytes),
      ingestRssBytes: ingest_rss_bytes(role_processes),
      totalMemoryBytes: sum_memory_bytes(role_processes),
      beamMemoryBytes: sum_memory_bytes(beam_processes),
      ingestMemoryBytes: ingest_memory_bytes(role_processes),
      cpuTimeJiffies: sum_key(role_processes, :cpuTimeJiffies),
      beamCpuTimeJiffies: sum_key(beam_processes, :cpuTimeJiffies),
      cpuPercent: sum_key(role_processes, :cpuPercent),
      beamCpuPercent: sum_key(beam_processes, :cpuPercent)
    }
  end

  defp service_role_matches?("all", "dvr"), do: true
  defp service_role_matches?(role, role), do: true
  defp service_role_matches?(_service_role, _role), do: false

  defp ingest_rss_bytes(processes) do
    processes
    |> Enum.filter(&ingest_os_process?/1)
    |> sum_key(:rssBytes)
  end

  defp ingest_memory_bytes(processes) do
    processes
    |> Enum.filter(&ingest_os_process?/1)
    |> sum_memory_bytes()
  end

  defp sesame_dvr_process?(%{serviceRole: role}) when is_binary(role), do: role != ""

  defp sesame_dvr_process?(%{serviceUnit: unit}) when is_binary(unit) do
    MapSet.member?(@sesame_dvr_units, unit)
  end

  defp sesame_dvr_process?(_process), do: false

  defp beam_os_process?(%{name: name}) when is_binary(name) do
    name == "beam.smp" or name == "beam" or String.starts_with?(name, "beam.")
  end

  defp beam_os_process?(_process), do: false

  defp ingest_os_process?(%{name: name}) when is_binary(name) do
    name == "ffmpeg" or String.starts_with?(name, "ffmpeg.")
  end

  defp ingest_os_process?(_process), do: false

  defp nginx_rss_bytes(processes) do
    processes
    |> Enum.filter(&nginx_process_sample?/1)
    |> sum_key(:rssBytes)
  end

  defp nginx_memory_bytes(processes) do
    processes
    |> Enum.filter(&nginx_process_sample?/1)
    |> sum_memory_bytes()
  end

  defp nginx_process_sample?(%{name: name}) when is_binary(name), do: name == "nginx"
  defp nginx_process_sample?(_process), do: false

  defp beam_process_snapshot(opts) do
    if opts.include_beam_processes do
      beam_process_snapshot_full(opts)
    else
      beam_process_snapshot_summary()
    end
  end

  defp beam_process_snapshot_full(opts) do
    samples = beam_process_samples()
    top_memory = top_by(samples, :memoryBytes, @beam_top_limit)

    snapshot = %{
      summary: %{
        total: length(samples),
        totalMemoryBytes: sum_key(samples, :memoryBytes),
        totalMessageQueueLen: sum_key(samples, :messageQueueLen)
      },
      topMemory: Enum.map(top_memory, &drop_internal_process_fields/1),
      byInitialCall: grouped_by_initial_call(samples),
      countsByModule: counts_by_module(samples)
    }

    if opts.include_beam_state_size do
      Map.put(snapshot, :topStateSize, top_state_size_samples(top_memory))
    else
      snapshot
    end
  end

  defp beam_process_snapshot_summary do
    %{
      summary: %{
        total: :erlang.system_info(:process_count),
        totalMemoryBytes: :erlang.memory(:processes),
        totalMessageQueueLen: nil
      },
      topMemory: [],
      byInitialCall: [],
      countsByModule: []
    }
  end

  defp beam_process_samples do
    Process.list()
    |> Enum.flat_map(&beam_process_sample/1)
  end

  defp beam_process_sample(pid) do
    case Process.info(pid, [
           :memory,
           :initial_call,
           :current_function,
           :registered_name,
           :message_queue_len,
           :reductions,
           :heap_size,
           :total_heap_size,
           :dictionary
         ]) do
      nil ->
        []

      info ->
        initial_call = process_initial_call(info)

        [
          %{
            pid: inspect(pid),
            pidRef: pid,
            registeredName: registered_name(Keyword.get(info, :registered_name)),
            memoryBytes: Keyword.get(info, :memory, 0),
            messageQueueLen: Keyword.get(info, :message_queue_len, 0),
            reductions: Keyword.get(info, :reductions, 0),
            heapSizeWords: Keyword.get(info, :heap_size, 0),
            totalHeapSizeWords: Keyword.get(info, :total_heap_size, 0),
            initialCall: mfa_to_string(initial_call),
            initialCallModule: mfa_module(initial_call),
            currentFunction: mfa_to_string(Keyword.get(info, :current_function))
          }
        ]
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp process_initial_call(info) do
    info
    |> Keyword.get(:dictionary, [])
    |> Keyword.get(:"$initial_call")
    |> case do
      nil -> Keyword.get(info, :initial_call)
      initial_call -> initial_call
    end
  end

  defp registered_name([]), do: nil
  defp registered_name(name) when is_atom(name), do: Atom.to_string(name)
  defp registered_name(name), do: inspect(name)

  defp grouped_by_initial_call(samples) do
    samples
    |> Enum.group_by(& &1.initialCall)
    |> Enum.map(fn {initial_call, items} ->
      %{
        initialCall: initial_call,
        count: length(items),
        memoryBytes: sum_key(items, :memoryBytes),
        messageQueueLen: sum_key(items, :messageQueueLen)
      }
    end)
    |> Enum.sort_by(& &1.memoryBytes, :desc)
  end

  defp counts_by_module(samples) do
    samples
    |> Enum.group_by(&(&1.initialCallModule || "unknown"))
    |> Enum.map(fn {module, items} ->
      %{
        module: module,
        count: length(items),
        memoryBytes: sum_key(items, :memoryBytes)
      }
    end)
    |> Enum.sort_by(& &1.memoryBytes, :desc)
  end

  defp top_state_size_samples(samples) do
    samples
    |> Enum.filter(&state_sample_candidate?/1)
    |> Enum.take(@beam_state_sample_limit)
    |> Enum.flat_map(&state_size_sample/1)
    |> Enum.sort_by(& &1.stateBytes, :desc)
  end

  defp state_sample_candidate?(%{initialCallModule: module}) when is_binary(module) do
    String.starts_with?(module, "Elixir.SesameDvr.")
  end

  defp state_sample_candidate?(_sample), do: false

  defp state_size_sample(%{pidRef: pid} = sample) do
    state = :sys.get_state(pid, @state_get_timeout_ms)
    words = :erts_debug.flat_size(state)

    [
      %{
        pid: sample.pid,
        registeredName: sample.registeredName,
        initialCall: sample.initialCall,
        currentFunction: sample.currentFunction,
        processMemoryBytes: sample.memoryBytes,
        stateWords: words,
        stateBytes: words * :erlang.system_info(:wordsize),
        stateType: state_type(state)
      }
    ]
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp drop_internal_process_fields(sample) do
    Map.drop(sample, [:pidRef, :initialCallModule])
  end

  defp sum_key(items, key) do
    items
    |> Enum.map(&(Map.get(&1, key) || 0))
    |> Enum.sum()
  end

  defp sum_number_field(items, key) do
    Enum.reduce(items, 0, fn item, acc ->
      acc + numeric_value(Map.get(item, key) || Map.get(item, Atom.to_string(key)))
    end)
  end

  defp numeric_value(value) when is_integer(value) and value >= 0, do: value
  defp numeric_value(value) when is_float(value) and value >= 0, do: value
  defp numeric_value(_value), do: 0

  defp sum_memory_bytes(items) do
    items
    |> Enum.map(&process_memory_bytes/1)
    |> Enum.sum()
  end

  defp process_memory_bytes(process) do
    Map.get(process, :pssBytes) || Map.get(process, :rssBytes) || 0
  end

  defp mfa_to_string({module, function, arity})
       when is_atom(module) and is_atom(function) and is_integer(arity) do
    "#{Atom.to_string(module)}.#{function}/#{arity}"
  end

  defp mfa_to_string({module, function, args})
       when is_atom(module) and is_atom(function) and is_list(args) do
    "#{Atom.to_string(module)}.#{function}/#{length(args)}"
  end

  defp mfa_to_string(nil), do: nil
  defp mfa_to_string(value), do: inspect(value)

  defp mfa_module({module, _function, _arity}) when is_atom(module), do: Atom.to_string(module)
  defp mfa_module(_value), do: nil

  defp state_type(%struct{}), do: Atom.to_string(struct)
  defp state_type(state) when is_map(state), do: "map"
  defp state_type(state) when is_list(state), do: "list"
  defp state_type(state) when is_tuple(state), do: "tuple"
  defp state_type(state) when is_binary(state), do: "binary"
  defp state_type(state) when is_atom(state), do: "atom"
  defp state_type(state) when is_pid(state), do: "pid"
  defp state_type(_state), do: "term"

  defp top_by(processes, key, limit) do
    processes
    |> Enum.sort_by(&(Map.get(&1, key) || 0), :desc)
    |> Enum.take(limit)
  end

  defp network_snapshot(%{include_timing: true} = opts) do
    timings = []
    {interfaces, timings} = network_part_timed(:interfaces, timings, &proc_network_interfaces/0)

    {tcp, timings} =
      network_part_timed(:tcp, timings, fn ->
        proc_net_section("snmp", "Tcp", @tcp_snmp_fields)
      end)

    {tcp_ext, timings} =
      network_part_timed(:tcp_ext, timings, fn ->
        proc_net_section("netstat", "TcpExt", @tcp_ext_fields)
      end)

    {softnet, timings} = network_part_timed(:softnet, timings, &proc_softnet_stat/0)

    {tuning, timings} =
      network_part_timed(:tuning, timings, fn -> maybe_network_tuning_snapshot(opts) end)

    %{
      interfaces: interfaces,
      tcp: tcp,
      tcpExt: tcp_ext,
      softnet: softnet,
      tuning: tuning,
      timing: timing_snapshot(timings)
    }
  end

  defp network_snapshot(opts) do
    %{
      interfaces: proc_network_interfaces(),
      tcp: proc_net_section("snmp", "Tcp", @tcp_snmp_fields),
      tcpExt: proc_net_section("netstat", "TcpExt", @tcp_ext_fields),
      softnet: proc_softnet_stat(),
      tuning: maybe_network_tuning_snapshot(opts)
    }
  end

  defp network_part_timed(phase, timings, fun) when is_function(fun, 0) do
    {duration_us, result} = :timer.tc(fun)

    {result,
     [%{phase: phase, durationMs: duration_us / 1_000, durationUs: duration_us} | timings]}
  end

  defp maybe_network_tuning_snapshot(%{include_network_tuning: true}),
    do: network_tuning_snapshot()

  defp maybe_network_tuning_snapshot(_opts), do: %{status: "disabled"}

  defp proc_network_interfaces do
    Path.join([@proc_root, "net", "dev"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.drop(2)
        |> Enum.map(&network_interface_from_line/1)
        |> Enum.reject(&is_nil/1)

      {:error, _reason} ->
        []
    end
  end

  defp network_interface_from_line(line) do
    case String.split(line, ":", parts: 2) do
      [name, values] ->
        counters = values |> String.split(~r/\s+/, trim: true) |> Enum.map(&parse_int/1)

        %{
          name: String.trim(name),
          rxBytes: counter_at(counters, 0),
          rxPackets: counter_at(counters, 1),
          rxErrors: counter_at(counters, 2),
          rxDropped: counter_at(counters, 3),
          txBytes: counter_at(counters, 8),
          txPackets: counter_at(counters, 9),
          txErrors: counter_at(counters, 10),
          txDropped: counter_at(counters, 11)
        }

      _other ->
        nil
    end
  end

  defp proc_net_section(file, section, fields) do
    path = Path.join([@proc_root, "net", file])

    with {:ok, content} <- RawFileIO.read(path),
         lines <- String.split(content, "\n", trim: true),
         [header, values] <- matching_proc_net_lines(lines, section) do
      keys = String.split(header, ~r/\s+/, trim: true) |> tl()
      counters = String.split(values, ~r/\s+/, trim: true) |> tl()
      raw = Enum.zip(keys, counters) |> Map.new(fn {key, value} -> {key, parse_int(value)} end)

      fields
      |> Enum.flat_map(fn {source_key, target_key} ->
        case Map.get(raw, source_key) do
          value when is_integer(value) -> [{target_key, value}]
          _other -> []
        end
      end)
      |> Map.new()
    else
      _other -> %{}
    end
  rescue
    _error -> %{}
  end

  defp matching_proc_net_lines(lines, section) do
    prefix = section <> ":"

    lines
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find(fn [header, values] ->
      String.starts_with?(header, prefix) and String.starts_with?(values, prefix)
    end)
  end

  defp proc_softnet_stat do
    Path.join([@proc_root, "net", "softnet_stat"])
    |> RawFileIO.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.map(&softnet_cpu_sample/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.reduce(empty_softnet_stat(), &merge_softnet_sample/2)

      {:error, _reason} ->
        %{}
    end
  rescue
    _error -> %{}
  end

  defp empty_softnet_stat do
    %{
      processed: 0,
      dropped: 0,
      timeSqueeze: 0,
      cpuCollision: 0,
      receivedRps: 0,
      flowLimitCount: 0
    }
  end

  defp softnet_cpu_sample(line) do
    values = String.split(line, ~r/\s+/, trim: true)

    %{
      processed: softnet_counter_at(values, 0),
      dropped: softnet_counter_at(values, 1),
      timeSqueeze: softnet_counter_at(values, 2),
      cpuCollision: softnet_counter_at(values, 3),
      receivedRps: softnet_counter_at(values, 9),
      flowLimitCount: softnet_counter_at(values, 10)
    }
  end

  defp softnet_counter_at(values, index) do
    values
    |> Enum.at(index)
    |> parse_hex_int()
  end

  defp merge_softnet_sample(sample, acc) do
    Map.merge(acc, sample, fn _key, left, right -> (left || 0) + (right || 0) end)
  end

  defp network_tuning_snapshot do
    %{
      sysctl: network_sysctl_snapshot(),
      interfaces: network_queue_tuning_snapshot()
    }
  end

  defp network_sysctl_snapshot do
    @network_sysctl_fields
    |> Enum.flat_map(fn {path, key} ->
      case proc_sys_value(path) do
        nil -> []
        value -> [{key, value}]
      end
    end)
    |> Map.new()
  end

  defp proc_sys_value(path) do
    Path.join([@proc_root, "sys", path])
    |> RawFileIO.read()
    |> case do
      {:ok, value} ->
        value
        |> String.trim()
        |> parse_sysctl_value()

      {:error, _reason} ->
        nil
    end
  rescue
    _error -> nil
  end

  defp parse_sysctl_value(value) when is_binary(value) do
    tokens = String.split(value, ~r/\s+/, trim: true)

    case tokens do
      [single] ->
        parse_int(single) || single

      values ->
        Enum.map(values, &(parse_int(&1) || &1))
    end
  end

  defp network_queue_tuning_snapshot do
    Path.join([@proc_root, "..", "sys", "class", "net"])
    |> Path.expand()
    |> RawFileIO.ls()
    |> case do
      {:ok, names} ->
        names
        |> Enum.reject(&String.starts_with?(&1, "."))
        |> Enum.map(&network_interface_tuning/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.sort_by(& &1.name)

      {:error, _reason} ->
        []
    end
  rescue
    _error -> []
  end

  defp network_interface_tuning(name) do
    root = Path.expand(Path.join([@proc_root, "..", "sys", "class", "net", name]))
    queues_root = Path.join(root, "queues")

    with true <- RawFileIO.dir?(queues_root),
         {:ok, queues} <- RawFileIO.ls(queues_root) do
      rx_queues = Enum.filter(queues, &String.starts_with?(&1, "rx-"))
      tx_queues = Enum.filter(queues, &String.starts_with?(&1, "tx-"))
      rps_samples = Enum.map(rx_queues, &rps_queue_sample(name, &1))
      xps_samples = Enum.map(tx_queues, &xps_queue_sample(name, &1))

      %{
        name: name,
        rxQueues: length(rx_queues),
        txQueues: length(tx_queues),
        rpsEnabledQueues: Enum.count(rps_samples, &queue_mask_enabled?(&1.rpsCpus)),
        rpsFlowCountTotal: sum_queue_counts(rps_samples, :rpsFlowCount),
        rpsCpuMasks:
          rps_samples |> Enum.map(& &1.rpsCpus) |> Enum.reject(&is_nil/1) |> Enum.uniq(),
        xpsEnabledQueues: Enum.count(xps_samples, &queue_mask_enabled?(&1.xpsCpus)),
        xpsCpuMasks:
          xps_samples |> Enum.map(& &1.xpsCpus) |> Enum.reject(&is_nil/1) |> Enum.uniq(),
        bondSlaves: bond_slaves(root)
      }
    else
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp rps_queue_sample(interface, queue) do
    queue_root =
      Path.expand(
        Path.join([@proc_root, "..", "sys", "class", "net", interface, "queues", queue])
      )

    %{
      rpsCpus: sysfs_trimmed(Path.join(queue_root, "rps_cpus")),
      rpsFlowCount: sysfs_trimmed(Path.join(queue_root, "rps_flow_cnt")) |> parse_int()
    }
  end

  defp xps_queue_sample(interface, queue) do
    queue_root =
      Path.expand(
        Path.join([@proc_root, "..", "sys", "class", "net", interface, "queues", queue])
      )

    %{
      xpsCpus: sysfs_trimmed(Path.join(queue_root, "xps_cpus"))
    }
  end

  defp sysfs_trimmed(path) do
    case RawFileIO.read(path) do
      {:ok, value} -> String.trim(value)
      {:error, _reason} -> nil
    end
  rescue
    _error -> nil
  end

  defp queue_mask_enabled?(mask) when is_binary(mask) do
    mask
    |> String.replace(",", "")
    |> String.trim_leading("0")
    |> Kernel.!=(~s())
  end

  defp queue_mask_enabled?(_mask), do: false

  defp sum_queue_counts(samples, key) do
    samples
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_integer/1)
    |> Enum.sum()
  end

  defp bond_slaves(root) do
    root
    |> Path.join("bonding/slaves")
    |> sysfs_trimmed()
    |> case do
      value when is_binary(value) -> String.split(value, ~r/\s+/, trim: true)
      _other -> []
    end
  end

  defp disk_snapshot(opts) do
    if opts.include_disks == false do
      []
    else
      do_disk_snapshot(opts)
    end
  end

  defp do_disk_snapshot(opts) do
    sources =
      store_config()
      |> disk_sources()
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq_by(&disk_source_key/1)

    cache_ttl_ms = max(opts.disk_cache_ttl_ms || 0, 0)

    if cache_ttl_ms > 0 do
      cached_disk_snapshot(sources, cache_ttl_ms)
    else
      disk_snapshot_uncached(sources)
    end
  end

  defp cached_disk_snapshot(sources, cache_ttl_ms) do
    now_ms = System.monotonic_time(:millisecond)
    key = Enum.map(sources, &disk_source_cache_key/1)
    cache_key = {@disk_snapshot_cache_key, key}

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, disks: disks} when now_ms - cached_at_ms <= cache_ttl_ms ->
        disks

      _other ->
        disks = disk_snapshot_uncached(sources)
        cache_put(cache_key, %{cached_at_ms: now_ms, disks: disks})

        disks
    end
  end

  defp cached_expensive_snapshot(cache_key, ttl_ms, fun)
       when is_integer(ttl_ms) and ttl_ms > 0 and is_function(fun, 0) do
    now_ms = System.monotonic_time(:millisecond)

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, value: value}
      when is_integer(cached_at_ms) and now_ms - cached_at_ms <= ttl_ms ->
        value

      _other ->
        value = fun.()
        cache_put(cache_key, %{cached_at_ms: now_ms, value: value})
        value
    end
  end

  defp cached_expensive_snapshot(_cache_key, _ttl_ms, fun) when is_function(fun, 0), do: fun.()

  defp cache_get(key, default \\ nil) do
    case cache_table() do
      :undefined ->
        default

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] -> value
          [] -> default
        end
    end
  end

  defp cache_put(key, value) do
    case ensure_cache_table() do
      :undefined -> :ok
      table -> :ets.insert(table, {key, value})
    end

    value
  end

  defp cache_delete(key) do
    case cache_table() do
      :undefined -> :ok
      table -> :ets.delete(table, key)
    end
  end

  defp cache_table do
    :ets.whereis(@cache_table)
  end

  defp ensure_cache_table do
    case cache_table() do
      :undefined ->
        try do
          :ets.new(@cache_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> cache_table()
        end

      table ->
        table
    end
  end

  defp disk_snapshot_uncached(sources) do
    # Dashboard/history sampling can run frequently; collect disk usage with a
    # single df invocation across all configured sources instead of one per disk.
    sources
    |> df_snapshots()
    |> case do
      {:ok, disks} -> disks
      :error -> Enum.flat_map(sources, &df_snapshot/1)
    end
  end

  defp disk_sources(%Config{} = config) do
    storage_volume_disk_sources(config) ++
      [
        %{path: "/", diskRole: "root"},
        %{path: config.dvr_root, diskRole: "dvr_root"}
      ]
  end

  defp disk_sources(_config) do
    [
      %{path: "/", diskRole: "root"},
      %{path: dvr_root(), diskRole: "dvr_root"}
    ]
  end

  defp storage_volume_disk_sources(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(fn volume ->
      %{
        path: volume.root,
        diskRole: "storage_volume",
        volumeId: volume.id,
        volumeRoot: volume.root,
        volumeEnabled: volume.enabled,
        volumeWritable: volume.writable,
        volumeMaxUsagePercent: volume.max_usage_percent,
        volumeMinFreeBytes: volume.min_free_bytes
      }
    end)
  end

  defp disk_source_key(%{path: path}) when is_binary(path) do
    Path.expand(path)
  rescue
    _error -> path
  end

  defp disk_source_key(source), do: inspect(source)

  defp disk_source_cache_key(source) do
    {
      disk_source_key(source),
      Map.get(source, :diskRole),
      Map.get(source, :volumeId),
      Map.get(source, :volumeEnabled),
      Map.get(source, :volumeWritable),
      Map.get(source, :volumeMaxUsagePercent),
      Map.get(source, :volumeMinFreeBytes)
    }
  end

  defp store_config do
    Store.get()
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp dvr_root do
    Store.get().dvr_root
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp df_snapshot(%{path: path} = source) when is_binary(path) and path != "" do
    case System.cmd("df", ["-Pk", path], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.drop(1)
        |> List.first()
        |> parse_df_line(source)

      {_output, _status} ->
        fallback_df_snapshot(source)
    end
  rescue
    _error -> fallback_df_snapshot(source)
  end

  defp df_snapshot(_source), do: []

  defp df_snapshots(sources) when is_list(sources) do
    sources =
      Enum.filter(sources, fn
        %{path: path} when is_binary(path) and path != "" -> true
        _source -> false
      end)

    paths = Enum.map(sources, & &1.path)

    case paths do
      [] ->
        {:ok, []}

      paths ->
        case System.cmd("df", ["-Pk" | paths], stderr_to_stdout: true) do
          {output, 0} ->
            lines = output |> String.split("\n", trim: true) |> Enum.drop(1)

            if length(lines) == length(sources) do
              disks =
                sources
                |> Enum.zip(lines)
                |> Enum.flat_map(fn {source, line} -> parse_df_line(line, source) end)

              {:ok, disks}
            else
              :error
            end

          {_output, _status} ->
            :error
        end
    end
  rescue
    _error -> :error
  end

  defp df_snapshots(_sources), do: :error

  defp fallback_df_snapshot(%{volumeId: volume_id} = source)
       when is_binary(volume_id) and volume_id != "" do
    [
      Map.merge(disk_source_metadata(source), %{
        path: source.path,
        mount: nil,
        filesystem: nil,
        totalBytes: nil,
        usedBytes: nil,
        availableBytes: nil,
        usedPercent: nil,
        online: false
      })
    ]
  end

  defp fallback_df_snapshot(_source), do: []

  defp parse_df_line(nil, source), do: fallback_df_snapshot(source)

  defp parse_df_line(line, source) do
    case String.split(line, ~r/\s+/, trim: true) do
      [filesystem, blocks, used, available, capacity, mount | _rest] ->
        total_bytes = blocks |> parse_int() |> blocks_to_bytes()
        used_bytes = used |> parse_int() |> blocks_to_bytes()

        [
          Map.merge(disk_source_metadata(source), %{
            path: source.path,
            mount: mount,
            filesystem: filesystem,
            totalBytes: total_bytes,
            usedBytes: used_bytes,
            availableBytes: available |> parse_int() |> blocks_to_bytes(),
            usedPercent: percent_value(capacity, total_bytes, used_bytes),
            online: true
          })
        ]

      _other ->
        fallback_df_snapshot(source)
    end
  end

  defp disk_source_metadata(source) do
    Map.take(source, [
      :diskRole,
      :volumeId,
      :volumeRoot,
      :volumeEnabled,
      :volumeWritable,
      :volumeMaxUsagePercent,
      :volumeMinFreeBytes
    ])
  end

  defp archive_orphan_snapshot(%{include_archive_orphans: false}), do: nil

  defp archive_orphan_snapshot(_opts) do
    Store.get()
    |> Orphans.stats()
  rescue
    _error -> %{status: "unavailable", error: "archive_orphan_stats_failed"}
  catch
    :exit, _reason -> %{status: "unavailable", error: "archive_orphan_stats_unavailable"}
  end

  defp percent_value(value, _total, _used) when is_binary(value) do
    value |> String.trim_trailing("%") |> parse_float()
  end

  defp percent_value(_value, total, used) when is_integer(total) and total > 0 do
    used / total * 100
  end

  defp percent_value(_value, _total, _used), do: nil

  defp kernel_io_delta(current, previous, key) when is_map(current) and is_map(previous) do
    current_value = Map.get(current, key)
    previous_value = Map.get(previous, key)

    cond do
      is_integer(current_value) and is_integer(previous_value) and current_value >= previous_value ->
        current_value - previous_value

      is_float(current_value) and is_float(previous_value) and current_value >= previous_value ->
        current_value - previous_value

      true ->
        nil
    end
  end

  defp kernel_io_delta(_current, _previous, _key), do: nil

  defp kernel_io_rate(delta, elapsed_ms)
       when is_number(delta) and is_integer(elapsed_ms) and elapsed_ms > 0 do
    delta * 1_000 / elapsed_ms
  end

  defp kernel_io_rate(_delta, _elapsed_ms), do: nil

  defp kernel_io_average_ms(ms_delta, count_delta)
       when is_number(ms_delta) and is_number(count_delta) and count_delta > 0 do
    ms_delta / count_delta
  end

  defp kernel_io_average_ms(_ms_delta, _count_delta), do: nil

  defp kernel_io_ratio(numerator, denominator)
       when is_number(numerator) and is_number(denominator) and denominator > 0 do
    numerator / denominator
  end

  defp kernel_io_ratio(_numerator, _denominator), do: nil

  defp kernel_io_percent(nil), do: nil
  defp kernel_io_percent(value) when is_number(value), do: value * 100

  defp kernel_io_bytes_from_sectors(nil), do: nil

  defp kernel_io_bytes_from_sectors(sectors) when is_number(sectors),
    do: sectors * @diskstat_sector_bytes

  defp kernel_io_pages_to_bytes(nil), do: nil
  defp kernel_io_pages_to_bytes(pages) when is_integer(pages), do: pages * @linux_page_size_bytes

  defp kernel_io_sum(values) do
    values = Enum.filter(values, &is_number/1)
    if values == [], do: nil, else: Enum.sum(values)
  end

  defp kernel_io_sum_key(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> kernel_io_sum()
  end

  defp kernel_io_max_key(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.max(values)
    end
  end

  defp blocks_to_bytes(nil), do: nil
  defp blocks_to_bytes(blocks), do: blocks * 1024

  defp bytes_from_kb(nil), do: nil
  defp bytes_from_kb(value) when is_integer(value), do: value * 1024
  defp bytes_from_kb(value) when is_binary(value), do: value |> parse_int() |> bytes_from_kb()

  defp sum_present(values) do
    if Enum.any?(values, &is_nil/1), do: nil, else: Enum.sum(values)
  end

  defp subtract_present(total, available) when is_integer(total) and is_integer(available) do
    max(total - available, 0)
  end

  defp subtract_present(_total, _available), do: nil

  defp non_negative_or_zero(value) when is_integer(value), do: max(value, 0)
  defp non_negative_or_zero(_value), do: 0

  defp numeric?(value), do: String.match?(value, ~r/^\d+$/)

  defp state_code(nil), do: nil
  defp state_code(<<state::binary-size(1), _rest::binary>>), do: state

  defp first_integer(nil), do: nil

  defp first_integer(value) do
    value
    |> String.split()
    |> List.first()
    |> parse_int()
  end

  defp parse_int(nil), do: nil

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.split()
    |> List.first()
    |> case do
      nil ->
        nil

      token ->
        case Integer.parse(token) do
          {number, _rest} -> number
          :error -> nil
        end
    end
  end

  defp parse_hex_int(nil), do: nil

  defp parse_hex_int(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.split()
    |> List.first()
    |> case do
      nil ->
        nil

      token ->
        case Integer.parse(token, 16) do
          {number, _rest} -> number
          :error -> nil
        end
    end
  end

  defp parse_float(nil), do: nil

  defp parse_float(value) when is_float(value), do: value

  defp parse_float(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, _rest} -> number
      :error -> nil
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(value), do: value
end
