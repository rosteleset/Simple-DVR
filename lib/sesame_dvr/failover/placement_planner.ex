defmodule SesameDvr.Failover.PlacementPlanner do
  @moduledoc false

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Storage.VolumeStatus
  alias SesameDvr.Streams
  alias SesameDvr.SystemMetrics

  @default_max_covered_downtime_sec 3_600
  @default_safety_factor 1.3
  @default_bitrate_bits_per_sec 2_000_000
  @default_ingests_per_core 8

  def local_resources(opts \\ []) do
    config = Keyword.get_lazy(opts, :config, &Store.get/0)

    metrics =
      Keyword.get_lazy(opts, :system_metrics, fn ->
        SystemMetrics.snapshot(
          cache_ttl_ms: 0,
          include_process_samples: false,
          include_archive_orphans: false,
          include_os_processes: false,
          include_beam_processes: false
        )
      end)

    volume_status =
      Keyword.get_lazy(opts, :volume_status, fn ->
        VolumeStatus.snapshot(config, include_catalog_counts: false)
      end)

    runtime_statuses =
      Keyword.get_lazy(opts, :runtime_statuses, fn ->
        RuntimeState.runtime_statuses(config.cameras)
      end)

    failover_counts = failover_counts(config.cameras, runtime_statuses)

    %{
      nodeId: Keyword.get(opts, :node_id) || node_id(metrics),
      baseUrl: Keyword.get(opts, :base_url),
      physicalHost: Keyword.get(opts, :physical_host) || physical_host(metrics),
      cpuLoad: cpu_load(metrics),
      cpuCores: cpu_cores(metrics),
      memoryTotalBytes: memory_value(metrics, :totalBytes),
      memoryAvailableBytes: memory_value(metrics, :availableBytes),
      storageFreeBytes: storage_sum(volume_status, :freeBytes),
      storageWritableBytes: storage_writable_bytes(volume_status),
      archiveWriteBytesPerSec: archive_write_bytes_per_sec(metrics),
      activeIngestCount: failover_counts.active_ingest_count,
      standbyBackupCount: failover_counts.standby_backup_count,
      activeFailoverCount: failover_counts.active_failover_count,
      estimatedBackupBytesReserved: estimated_backup_bytes_reserved(config.cameras),
      weight: 1
    }
    |> drop_nil_values()
  end

  def plan(payload, opts \\ [])

  def plan(payload, opts) when is_map(payload) do
    config = Keyword.get_lazy(opts, :config, &Store.get/0)
    defaults = planning_defaults(payload)

    with {:ok, nodes} <- normalize_nodes(nodes_payload(payload, opts), opts),
         {:ok, streams} <- normalize_streams(streams_payload(payload), config, defaults, opts) do
      {assignments, node_states, assignment_warnings} = assign_streams(streams, nodes)
      failure_scenarios = failure_scenarios(assignments, node_states)
      warnings = assignment_warnings ++ failure_warnings(failure_scenarios)

      result = %{
        generatedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
        dryRun: true,
        defaults: defaults,
        nodes: Enum.map(node_states, &node_result/1),
        streams: Enum.map(streams, &stream_result/1),
        assignments: assignments,
        failureScenarios: failure_scenarios,
        warnings: warnings,
        patches: build_patches(assignments, nodes)
      }

      {:ok, result}
    end
  end

  def plan(_payload, _opts), do: {:error, :invalid_placement_payload}

  def apply(payload, opts \\ [])

  def apply(payload, opts) when is_map(payload) do
    target_node_id =
      value(payload, "targetNodeId", :targetNodeId) ||
        opts[:target_node_id] ||
        local_resources(opts).nodeId

    dry_run? = truthy?(value(payload, "dryRun", :dryRun))
    patches = extract_patches(payload)

    if is_list(patches) do
      results =
        Enum.map(patches, fn patch ->
          apply_patch_for_node(patch, target_node_id, dry_run?)
        end)

      {:ok,
       %{
         targetNodeId: target_node_id,
         dryRun: dry_run?,
         applied: Enum.count(results, &(&1.status == "applied")),
         skipped: Enum.count(results, &(&1.status == "skipped")),
         failed: Enum.count(results, &(&1.status == "error")),
         results: results
       }}
    else
      {:error, :invalid_placement_patches}
    end
  end

  def apply(_payload, _opts), do: {:error, :invalid_placement_payload}

  defp planning_defaults(payload) do
    %{
      maxCoveredDowntimeSec:
        positive_int(value(payload, "maxCoveredDowntimeSec", :maxCoveredDowntimeSec)) ||
          positive_int(
            value(payload, "defaultMaxCoveredDowntimeSec", :defaultMaxCoveredDowntimeSec)
          ) ||
          @default_max_covered_downtime_sec,
      safetyFactor:
        positive_number(value(payload, "safetyFactor", :safetyFactor)) || @default_safety_factor
    }
  end

  defp nodes_payload(payload, opts) do
    value(payload, "nodes", :nodes) ||
      Keyword.get(opts, :nodes) ||
      [local_resources(opts)]
  end

  defp streams_payload(payload), do: value(payload, "streams", :streams)

  defp normalize_nodes(nodes, _opts) when is_list(nodes) and nodes != [] do
    normalized =
      nodes
      |> Enum.with_index()
      |> Enum.reduce_while([], fn {node, index}, acc ->
        case normalize_node(node, index) do
          {:ok, normalized_node} -> {:cont, [normalized_node | acc]}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)

    case normalized do
      {:error, reason} ->
        {:error, reason}

      nodes ->
        ids = Enum.map(nodes, & &1.nodeId)

        if length(ids) == length(Enum.uniq(ids)) do
          {:ok, Enum.reverse(nodes)}
        else
          {:error, :duplicate_node_id}
        end
    end
  end

  defp normalize_nodes(_nodes, _opts), do: {:error, :missing_nodes}

  defp normalize_node(%{} = node, index) do
    node_id = string_value(node, "nodeId", :nodeId) || string_value(node, "id", :id)

    if blank?(node_id) do
      {:error, {:missing_node_id, index}}
    else
      cpu_cores = positive_int(value(node, "cpuCores", :cpuCores)) || 1

      {:ok,
       %{
         nodeId: node_id,
         baseUrl: normalized_base_url(string_value(node, "baseUrl", :baseUrl)),
         physicalHost: string_value(node, "physicalHost", :physicalHost),
         weight: positive_number(value(node, "weight", :weight)) || 1,
         cpuLoad: non_negative_number(value(node, "cpuLoad", :cpuLoad)) || 0,
         cpuCores: cpu_cores,
         memoryTotalBytes: non_negative_int(value(node, "memoryTotalBytes", :memoryTotalBytes)),
         memoryAvailableBytes:
           non_negative_int(value(node, "memoryAvailableBytes", :memoryAvailableBytes)),
         storageFreeBytes: non_negative_int(value(node, "storageFreeBytes", :storageFreeBytes)),
         storageWritableBytes:
           non_negative_int(value(node, "storageWritableBytes", :storageWritableBytes)) ||
             non_negative_int(value(node, "storageFreeBytes", :storageFreeBytes)) || 0,
         archiveWriteBytesPerSec:
           non_negative_int(value(node, "archiveWriteBytesPerSec", :archiveWriteBytesPerSec)),
         activeIngestCount:
           non_negative_int(value(node, "activeIngestCount", :activeIngestCount)) || 0,
         standbyBackupCount:
           non_negative_int(value(node, "standbyBackupCount", :standbyBackupCount)) || 0,
         activeFailoverCount:
           non_negative_int(value(node, "activeFailoverCount", :activeFailoverCount)) || 0,
         estimatedBackupBytesReserved:
           non_negative_int(
             value(node, "estimatedBackupBytesReserved", :estimatedBackupBytesReserved)
           ) || 0,
         maxIngestCount:
           positive_int(value(node, "maxIngestCount", :maxIngestCount)) ||
             max(cpu_cores * @default_ingests_per_core, 1),
         maxArchiveWriteBytesPerSec:
           non_negative_int(
             value(node, "maxArchiveWriteBytesPerSec", :maxArchiveWriteBytesPerSec)
           )
       }}
    end
  end

  defp normalize_node(_node, index), do: {:error, {:invalid_node, index}}

  defp normalize_streams(nil, %Config{} = config, defaults, opts) do
    local_node_id = Keyword.get(opts, :node_id) || local_resources(config: config).nodeId

    streams =
      config.cameras
      |> Enum.filter(&(failover_mode(&1) == "master"))
      |> Enum.map(&stream_from_camera(&1, local_node_id, defaults))

    {:ok, streams}
  end

  defp normalize_streams(streams, _config, defaults, _opts)
       when is_list(streams) and streams != [] do
    streams
    |> Enum.with_index()
    |> Enum.reduce_while([], fn {stream, index}, acc ->
      case normalize_stream(stream, index, defaults) do
        {:ok, normalized} -> {:cont, [normalized | acc]}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:error, reason} -> {:error, reason}
      built -> {:ok, Enum.reverse(built)}
    end
  end

  defp normalize_streams(_streams, _config, _defaults, _opts), do: {:error, :missing_streams}

  defp stream_from_camera(%Camera{} = camera, local_node_id, defaults) do
    bitrate_bits = ffprobe_bitrate(camera) || @default_bitrate_bits_per_sec
    bitrate_bytes = ceil(bitrate_bits / 8)

    %{
      streamName: camera.name,
      backupStreamName: "#{camera.name}-backup",
      masterNodeId: local_node_id,
      bitrateBytesPerSec: bitrate_bytes,
      bitrateEstimated: is_nil(ffprobe_bitrate(camera)),
      maxCoveredDowntimeSec: defaults.maxCoveredDowntimeSec,
      safetyFactor: defaults.safetyFactor,
      requiredBackupBytes: required_backup_bytes(bitrate_bytes, defaults),
      source: camera.source,
      priority: 0,
      masterPlaybackToken: camera.auth_token,
      backupPlaybackToken: nil
    }
  end

  defp normalize_stream(%{} = stream, index, defaults) do
    stream_name =
      string_value(stream, "streamName", :streamName) || string_value(stream, "name", :name)

    master_node_id = string_value(stream, "masterNodeId", :masterNodeId)

    cond do
      blank?(stream_name) ->
        {:error, {:missing_stream_name, index}}

      blank?(master_node_id) ->
        {:error, {:missing_master_node_id, stream_name}}

      true ->
        bitrate_bytes = stream_bitrate_bytes(stream)

        downtime_sec =
          positive_int(value(stream, "maxCoveredDowntimeSec", :maxCoveredDowntimeSec)) ||
            defaults.maxCoveredDowntimeSec

        safety_factor =
          positive_number(value(stream, "safetyFactor", :safetyFactor)) || defaults.safetyFactor

        required =
          positive_int(value(stream, "requiredBackupBytes", :requiredBackupBytes)) ||
            required_backup_bytes(bitrate_bytes, %{
              maxCoveredDowntimeSec: downtime_sec,
              safetyFactor: safety_factor
            })

        {:ok,
         %{
           streamName: stream_name,
           backupStreamName:
             string_value(stream, "backupStreamName", :backupStreamName) ||
               "#{stream_name}-backup",
           masterNodeId: master_node_id,
           bitrateBytesPerSec: bitrate_bytes,
           bitrateEstimated: bitrate_estimated?(stream),
           maxCoveredDowntimeSec: downtime_sec,
           safetyFactor: safety_factor,
           requiredBackupBytes: required,
           source: string_value(stream, "source", :source),
           priority: non_negative_int(value(stream, "priority", :priority)) || 0,
           masterPlaybackToken: string_value(stream, "masterPlaybackToken", :masterPlaybackToken),
           backupPlaybackToken: string_value(stream, "backupPlaybackToken", :backupPlaybackToken)
         }}
    end
  end

  defp normalize_stream(_stream, index, _defaults), do: {:error, {:invalid_stream, index}}

  defp assign_streams(streams, nodes) do
    node_states =
      nodes
      |> Enum.map(fn node ->
        node
        |> Map.put(:plannedBackupBytes, 0)
        |> Map.put(:plannedBackupStreams, 0)
        |> Map.put(:plannedBackupWriteBytesPerSec, 0)
      end)

    streams
    |> Enum.sort_by(&{-&1.requiredBackupBytes, &1.streamName})
    |> Enum.reduce({[], node_states, []}, fn stream, {assignments, states, warnings} ->
      {assignment, next_states, next_warnings} = assign_stream(stream, states)
      {[assignment | assignments], next_states, warnings ++ next_warnings}
    end)
    |> then(fn {assignments, states, warnings} ->
      {Enum.reverse(assignments), states, warnings}
    end)
  end

  defp assign_stream(stream, node_states) do
    master_node = Enum.find(node_states, &(&1.nodeId == stream.masterNodeId))

    candidates =
      node_states
      |> Enum.reject(&(&1.nodeId == stream.masterNodeId))
      |> Enum.reject(&same_physical_host?(&1, master_node))

    writable_candidates = Enum.filter(candidates, &writable_candidate?/1)

    {candidate_pool, base_warnings} =
      cond do
        is_nil(master_node) ->
          {writable_candidates, [warning("unknown_master_node", stream, nil, :error)]}

        writable_candidates == [] and candidates != [] ->
          {candidates, [warning("no_writable_backup_candidate", stream, nil, :error)]}

        writable_candidates == [] ->
          {[], [warning("no_backup_candidate", stream, nil, :error)]}

        true ->
          {writable_candidates, []}
      end

    case best_candidate(candidate_pool, stream) do
      nil ->
        {assignment(stream, nil, base_warnings), node_states, base_warnings}

      candidate ->
        candidate_warnings = candidate_warnings(candidate, stream)
        warnings = base_warnings ++ candidate_warnings
        assignment = assignment(stream, candidate, warnings)

        next_states =
          Enum.map(node_states, fn
            %{nodeId: node_id} = node when node_id == candidate.nodeId ->
              node
              |> Map.update!(:plannedBackupBytes, &(&1 + stream.requiredBackupBytes))
              |> Map.update!(:plannedBackupStreams, &(&1 + 1))
              |> Map.update!(
                :plannedBackupWriteBytesPerSec,
                &(&1 + stream.bitrateBytesPerSec)
              )

            node ->
              node
          end)

        {assignment, next_states, warnings}
    end
  end

  defp assignment(stream, nil, warnings) do
    %{
      streamName: stream.streamName,
      backupStreamName: stream.backupStreamName,
      masterNodeId: stream.masterNodeId,
      backupNodeId: nil,
      bitrateBytesPerSec: stream.bitrateBytesPerSec,
      requiredBackupBytes: stream.requiredBackupBytes,
      maxCoveredDowntimeSec: stream.maxCoveredDowntimeSec,
      safetyFactor: stream.safetyFactor,
      source: stream.source,
      masterPlaybackToken: stream.masterPlaybackToken,
      backupPlaybackToken: stream.backupPlaybackToken,
      status: "unassigned",
      warnings: warning_codes(warnings)
    }
  end

  defp assignment(stream, candidate, warnings) do
    %{
      streamName: stream.streamName,
      backupStreamName: stream.backupStreamName,
      masterNodeId: stream.masterNodeId,
      backupNodeId: candidate.nodeId,
      bitrateBytesPerSec: stream.bitrateBytesPerSec,
      requiredBackupBytes: stream.requiredBackupBytes,
      maxCoveredDowntimeSec: stream.maxCoveredDowntimeSec,
      safetyFactor: stream.safetyFactor,
      source: stream.source,
      masterPlaybackToken: stream.masterPlaybackToken,
      backupPlaybackToken: stream.backupPlaybackToken,
      status:
        if(candidate_warnings(candidate, stream) == [],
          do: "assigned",
          else: "assigned_with_warnings"
        ),
      warnings: warning_codes(warnings)
    }
  end

  defp best_candidate([], _stream), do: nil

  defp best_candidate(candidates, stream) do
    Enum.max_by(candidates, &candidate_score(&1, stream), fn -> nil end)
  end

  defp candidate_score(node, stream) do
    writable_remaining = writable_remaining_bytes(node)

    storage_score =
      (writable_remaining - stream.requiredBackupBytes) / max(stream.requiredBackupBytes, 1)

    ingest_pressure =
      (node.activeIngestCount + node.activeFailoverCount + node.plannedBackupStreams) /
        max(node.maxIngestCount, 1)

    cpu_pressure = cpu_pressure(node)

    node.weight * 100 + storage_score * 10 - ingest_pressure * 20 - cpu_pressure * 10
  end

  defp candidate_warnings(node, stream) do
    []
    |> maybe_warning(
      writable_remaining_bytes(node) < stream.requiredBackupBytes,
      "insufficient_storage",
      stream,
      node,
      :warning
    )
    |> maybe_warning(
      node.activeIngestCount + node.activeFailoverCount + node.plannedBackupStreams + 1 >
        node.maxIngestCount,
      "ingest_capacity_exceeded",
      stream,
      node,
      :warning
    )
    |> maybe_warning(
      write_limit_exceeded?(node, stream.bitrateBytesPerSec),
      "write_throughput_capacity_exceeded",
      stream,
      node,
      :warning
    )
  end

  defp failure_scenarios(assignments, node_states) do
    assignments
    |> Enum.reject(&is_nil(&1.backupNodeId))
    |> Enum.group_by(& &1.masterNodeId)
    |> Enum.map(fn {failed_node_id, grouped} ->
      backup_impacts =
        grouped
        |> Enum.group_by(& &1.backupNodeId)
        |> Enum.map(fn {backup_node_id, backup_assignments} ->
          node = Enum.find(node_states, &(&1.nodeId == backup_node_id)) || %{}
          required_bytes = Enum.map(backup_assignments, & &1.requiredBackupBytes) |> Enum.sum()
          write_bps = Enum.map(backup_assignments, & &1.bitrateBytesPerSec) |> Enum.sum()
          streams = Enum.map(backup_assignments, & &1.streamName)

          %{
            nodeId: backup_node_id,
            streams: streams,
            streamCount: length(streams),
            requiredBackupBytes: required_bytes,
            writeBytesPerSec: write_bps,
            storageWritableBytes: Map.get(node, :storageWritableBytes, 0),
            storageRemainingAfterFailureBytes:
              Map.get(node, :storageWritableBytes, 0) -
                Map.get(node, :estimatedBackupBytesReserved, 0) - required_bytes,
            projectedActiveIngestCount:
              Map.get(node, :activeIngestCount, 0) + Map.get(node, :activeFailoverCount, 0) +
                length(streams),
            maxIngestCount: Map.get(node, :maxIngestCount),
            maxArchiveWriteBytesPerSec: Map.get(node, :maxArchiveWriteBytesPerSec)
          }
        end)

      %{
        failedNodeId: failed_node_id,
        backupImpacts: backup_impacts,
        safe: Enum.all?(backup_impacts, &failure_impact_safe?/1)
      }
    end)
    |> Enum.sort_by(& &1.failedNodeId)
  end

  defp failure_warnings(failure_scenarios) do
    Enum.flat_map(failure_scenarios, fn scenario ->
      Enum.flat_map(scenario.backupImpacts, fn impact ->
        []
        |> maybe_failure_warning(
          impact.storageRemainingAfterFailureBytes < 0,
          "single_node_failure_storage_overload",
          scenario,
          impact
        )
        |> maybe_failure_warning(
          is_integer(impact.maxIngestCount) and
            impact.projectedActiveIngestCount > impact.maxIngestCount,
          "single_node_failure_ingest_overload",
          scenario,
          impact
        )
        |> maybe_failure_warning(
          is_integer(impact.maxArchiveWriteBytesPerSec) and
            impact.writeBytesPerSec > impact.maxArchiveWriteBytesPerSec,
          "single_node_failure_write_overload",
          scenario,
          impact
        )
      end)
    end)
  end

  defp build_patches(assignments, nodes) do
    node_by_id = Map.new(nodes, &{&1.nodeId, &1})

    assignments
    |> Enum.reject(&is_nil(&1.backupNodeId))
    |> Enum.flat_map(fn assignment ->
      master_node = Map.get(node_by_id, assignment.masterNodeId)
      backup_node = Map.get(node_by_id, assignment.backupNodeId)

      with {:ok, master_peer_url} <-
             peer_url(master_node, assignment.streamName, assignment.masterPlaybackToken),
           {:ok, backup_peer_url} <-
             peer_url(backup_node, assignment.backupStreamName, assignment.backupPlaybackToken) do
        [
          %{
            nodeId: assignment.masterNodeId,
            operation: "updateStream",
            streamName: assignment.streamName,
            patch: %{
              confirmFailoverIdentityChange: true,
              failover: %{
                mode: "master",
                peerUrl: backup_peer_url,
                repairEnabled: true
              }
            }
          },
          %{
            nodeId: assignment.backupNodeId,
            operation: "upsertStream",
            streamName: assignment.backupStreamName,
            patch: %{
              name: assignment.backupStreamName,
              source: assignment.source,
              enabled: true,
              archiveEnabled: true,
              confirmFailoverIdentityChange: true,
              failover: %{
                mode: "backup",
                peerUrl: master_peer_url
              }
            }
          }
        ]
      else
        _error -> []
      end
    end)
  end

  defp peer_url(%{baseUrl: base_url}, stream_name, token) when is_binary(base_url) do
    url = base_url <> "/api/failover/streams/" <> URI.encode(stream_name)

    url =
      case token do
        token when is_binary(token) and token != "" -> url <> "?token=" <> URI.encode_www_form(token)
        _other -> url
      end

    {:ok, url}
  end

  defp peer_url(_node, _stream_name, _token), do: {:error, :missing_base_url}

  defp apply_patch_for_node(%{} = patch, target_node_id, dry_run?) do
    node_id = string_value(patch, "nodeId", :nodeId)

    if node_id != target_node_id do
      %{
        nodeId: node_id,
        streamName: string_value(patch, "streamName", :streamName),
        operation: string_value(patch, "operation", :operation),
        status: "skipped",
        reason: "different_node"
      }
    else
      do_apply_patch(patch, dry_run?)
    end
  end

  defp apply_patch_for_node(_patch, _target_node_id, _dry_run?) do
    %{status: "error", reason: "invalid_patch"}
  end

  defp do_apply_patch(patch, true) do
    %{
      nodeId: string_value(patch, "nodeId", :nodeId),
      streamName: string_value(patch, "streamName", :streamName),
      operation: string_value(patch, "operation", :operation),
      status: "applied",
      dryRun: true
    }
  end

  defp do_apply_patch(patch, false) do
    operation = string_value(patch, "operation", :operation)
    stream_name = string_value(patch, "streamName", :streamName)
    patch_payload = value(patch, "patch", :patch)

    result =
      case operation do
        "updateStream" ->
          Streams.modify(stream_name, patch_payload || %{})

        "upsertStream" ->
          case Store.fetch_camera(stream_name) do
            {:ok, _camera} -> Streams.modify(stream_name, patch_payload || %{})
            :error -> Streams.add(patch_payload || %{})
          end

        "createStream" ->
          Streams.add(patch_payload || %{})

        _other ->
          {:error, :unsupported_patch_operation}
      end

    case result do
      {:ok, stream} ->
        %{
          nodeId: string_value(patch, "nodeId", :nodeId),
          streamName: stream_name,
          operation: operation,
          status: "applied",
          stream: stream
        }

      {:error, reason} ->
        %{
          nodeId: string_value(patch, "nodeId", :nodeId),
          streamName: stream_name,
          operation: operation,
          status: "error",
          reason: inspect(reason)
        }
    end
  end

  defp extract_patches(payload) do
    value(payload, "patches", :patches) ||
      value(payload, "plan", :plan)
      |> case do
        %{} = plan -> value(plan, "patches", :patches)
        _other -> nil
      end
  end

  defp stream_result(stream) do
    stream
    |> Map.take([
      :streamName,
      :backupStreamName,
      :masterNodeId,
      :bitrateBytesPerSec,
      :bitrateEstimated,
      :maxCoveredDowntimeSec,
      :safetyFactor,
      :requiredBackupBytes,
      :priority
    ])
    |> drop_nil_values()
  end

  defp node_result(node) do
    node
    |> Map.take([
      :nodeId,
      :baseUrl,
      :physicalHost,
      :weight,
      :cpuLoad,
      :cpuCores,
      :memoryTotalBytes,
      :memoryAvailableBytes,
      :storageFreeBytes,
      :storageWritableBytes,
      :archiveWriteBytesPerSec,
      :activeIngestCount,
      :standbyBackupCount,
      :activeFailoverCount,
      :estimatedBackupBytesReserved,
      :plannedBackupBytes,
      :plannedBackupStreams,
      :plannedBackupWriteBytesPerSec,
      :maxIngestCount,
      :maxArchiveWriteBytesPerSec
    ])
    |> Map.put(:storageRemainingAfterPlanBytes, writable_remaining_bytes(node))
    |> drop_nil_values()
  end

  defp failover_counts(cameras, runtime_statuses) do
    Enum.reduce(
      cameras,
      %{active_ingest_count: 0, standby_backup_count: 0, active_failover_count: 0},
      fn
        %Camera{name: name, failover: %{mode: mode}}, acc ->
          runtime = Map.get(runtime_statuses, name, %{})
          running? = Map.get(runtime, :running) == true

          acc
          |> update_count(:active_ingest_count, running?)
          |> update_count(:standby_backup_count, mode == "backup" and not running?)
          |> update_count(:active_failover_count, mode == "backup" and running?)

        _camera, acc ->
          acc
      end
    )
  end

  defp update_count(acc, key, true), do: Map.update!(acc, key, &(&1 + 1))
  defp update_count(acc, _key, false), do: acc

  defp estimated_backup_bytes_reserved(cameras) do
    cameras
    |> Enum.filter(&(failover_mode(&1) == "backup"))
    |> Enum.map(fn %Camera{failover: failover} ->
      failover.backup_retention_max_bytes || failover.hot_buffer_max_bytes || 0
    end)
    |> Enum.sum()
  end

  defp failover_mode(%Camera{failover: %{mode: mode}}) when is_binary(mode), do: mode
  defp failover_mode(_camera), do: "none"

  defp ffprobe_bitrate(%Camera{} = camera) do
    camera
    |> FFprobeStore.summary_current()
    |> case do
      %{bitRate: bitrate} when is_integer(bitrate) and bitrate > 0 -> bitrate
      %{bitRate: bitrate} when is_float(bitrate) and bitrate > 0 -> round(bitrate)
      _other -> nil
    end
  end

  defp required_backup_bytes(bitrate_bytes_per_sec, defaults) do
    ceil(bitrate_bytes_per_sec * defaults.maxCoveredDowntimeSec * defaults.safetyFactor)
  end

  defp stream_bitrate_bytes(stream) do
    positive_int(value(stream, "bitrateBytesPerSec", :bitrateBytesPerSec)) ||
      bits_to_bytes(positive_int(value(stream, "bitrateBitsPerSec", :bitrateBitsPerSec))) ||
      bits_to_bytes(positive_int(value(stream, "bitrate", :bitrate))) ||
      ceil(@default_bitrate_bits_per_sec / 8)
  end

  defp bitrate_estimated?(stream) do
    is_nil(positive_int(value(stream, "bitrateBytesPerSec", :bitrateBytesPerSec))) and
      is_nil(positive_int(value(stream, "bitrateBitsPerSec", :bitrateBitsPerSec))) and
      is_nil(positive_int(value(stream, "bitrate", :bitrate)))
  end

  defp bits_to_bytes(nil), do: nil
  defp bits_to_bytes(bits), do: ceil(bits / 8)

  defp writable_candidate?(node), do: writable_remaining_bytes(node) > 0

  defp writable_remaining_bytes(node) do
    node.storageWritableBytes - node.estimatedBackupBytesReserved - node.plannedBackupBytes
  end

  defp write_limit_exceeded?(%{maxArchiveWriteBytesPerSec: nil}, _additional), do: false

  defp write_limit_exceeded?(node, additional) do
    node.plannedBackupWriteBytesPerSec + additional > node.maxArchiveWriteBytesPerSec
  end

  defp cpu_pressure(%{cpuLoad: load, cpuCores: cores})
       when is_number(load) and is_integer(cores) do
    load / max(cores, 1)
  end

  defp cpu_pressure(_node), do: 0

  defp same_physical_host?(_node, nil), do: false

  defp same_physical_host?(node, master_node) do
    host = Map.get(node, :physicalHost)
    master_host = Map.get(master_node, :physicalHost)
    is_binary(host) and host != "" and host == master_host
  end

  defp warning(code, stream, node, severity) do
    %{
      code: code,
      severity: Atom.to_string(severity),
      streamName: stream.streamName,
      nodeId: node && node.nodeId,
      message: warning_message(code)
    }
    |> drop_nil_values()
  end

  defp maybe_warning(warnings, false, _code, _stream, _node, _severity), do: warnings

  defp maybe_warning(warnings, true, code, stream, node, severity) do
    [warning(code, stream, node, severity) | warnings]
  end

  defp warning_codes(warnings) do
    warnings
    |> Enum.map(& &1.code)
    |> Enum.uniq()
  end

  defp maybe_failure_warning(warnings, false, _code, _scenario, _impact), do: warnings

  defp maybe_failure_warning(warnings, true, code, scenario, impact) do
    [
      %{
        code: code,
        severity: "warning",
        failedNodeId: scenario.failedNodeId,
        nodeId: impact.nodeId,
        message: warning_message(code)
      }
      | warnings
    ]
  end

  defp failure_impact_safe?(impact) do
    impact.storageRemainingAfterFailureBytes >= 0 and
      (not is_integer(impact.maxIngestCount) or
         impact.projectedActiveIngestCount <= impact.maxIngestCount) and
      (not is_integer(impact.maxArchiveWriteBytesPerSec) or
         impact.writeBytesPerSec <= impact.maxArchiveWriteBytesPerSec)
  end

  defp warning_message("unknown_master_node"), do: "Master node is not present in planner input."
  defp warning_message("no_writable_backup_candidate"), do: "No writable backup node candidate."

  defp warning_message("no_backup_candidate"),
    do: "No backup node candidate outside the master host."

  defp warning_message("insufficient_storage"),
    do: "Backup node does not have enough writable storage."

  defp warning_message("ingest_capacity_exceeded"), do: "Backup node ingest capacity is exceeded."

  defp warning_message("write_throughput_capacity_exceeded"),
    do: "Backup node write throughput is exceeded."

  defp warning_message("single_node_failure_storage_overload"),
    do: "A single node failure can exhaust backup storage on this node."

  defp warning_message("single_node_failure_ingest_overload"),
    do: "A single node failure can exceed ingest capacity on this node."

  defp warning_message("single_node_failure_write_overload"),
    do: "A single node failure can exceed write throughput on this node."

  defp warning_message(_code), do: "Placement planner warning."

  defp node_id(metrics) do
    System.get_env("SESAME_DVR_NODE_ID") ||
      metrics |> map_value(:host) |> map_value(:hostname) ||
      hostname()
  end

  defp physical_host(metrics) do
    metrics |> map_value(:hardware) |> map_value(:system) |> map_value(:product)
  end

  defp hostname do
    case :inet.gethostname() do
      {:ok, hostname} -> hostname |> to_string() |> String.trim()
      {:error, _reason} -> System.get_env("HOSTNAME") || "unknown"
    end
  end

  defp cpu_cores(metrics) do
    metrics |> map_value(:cpu) |> map_value(:logicalCores) |> positive_int() ||
      metrics
      |> map_value(:hardware)
      |> map_value(:cpu)
      |> map_value(:logicalCores)
      |> positive_int() ||
      :erlang.system_info(:schedulers_online)
  end

  defp cpu_load(metrics) do
    load_average = metrics |> map_value(:cpu) |> map_value(:loadAverage)

    cond do
      is_list(load_average) ->
        load_average |> List.first() |> non_negative_number()

      is_number(load_average) ->
        load_average

      true ->
        nil
    end
  end

  defp memory_value(metrics, key) do
    metrics |> map_value(:memory) |> map_value(key) |> non_negative_int()
  end

  defp storage_sum(%{volumes: volumes}, key) when is_list(volumes) do
    volumes
    |> Enum.map(&(Map.get(&1, key) || Map.get(&1, Atom.to_string(key))))
    |> Enum.map(&non_negative_int/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sum()
  end

  defp storage_sum(_volume_status, _key), do: nil

  defp storage_writable_bytes(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&(Map.get(&1, :writable) == true or Map.get(&1, "writable") == true))
    |> Enum.map(&(Map.get(&1, :freeBytes) || Map.get(&1, "freeBytes")))
    |> Enum.map(&non_negative_int/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sum()
  end

  defp storage_writable_bytes(_volume_status), do: nil

  defp archive_write_bytes_per_sec(metrics) do
    metrics
    |> map_value(:diskFlow)
    |> map_value(:archiveWriteBytesPerSec)
    |> non_negative_int()
  end

  defp normalized_base_url(nil), do: nil

  defp normalized_base_url(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.trim_trailing("/")
    |> blank_to_nil()
  end

  defp normalized_base_url(_value), do: nil

  defp value(%{} = map, string_key, atom_key) do
    Map.get(map, string_key) || Map.get(map, atom_key)
  end

  defp value(_map, _string_key, _atom_key), do: nil

  defp string_value(map, string_key, atom_key) do
    case value(map, string_key, atom_key) do
      value when is_binary(value) -> value |> String.trim() |> blank_to_nil()
      value when is_atom(value) -> value |> Atom.to_string() |> blank_to_nil()
      _other -> nil
    end
  end

  defp map_value(%{} = map, key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
  defp map_value(_map, _key), do: nil

  defp non_negative_int(value) when is_integer(value) and value >= 0, do: value

  defp non_negative_int(value) when is_float(value) and value >= 0, do: round(value)

  defp non_negative_int(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} when int >= 0 -> int
      _other -> nil
    end
  end

  defp non_negative_int(_value), do: nil

  defp positive_int(value) do
    case non_negative_int(value) do
      int when is_integer(int) and int > 0 -> int
      _other -> nil
    end
  end

  defp non_negative_number(value) when is_number(value) and value >= 0, do: value

  defp non_negative_number(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} when number >= 0 -> number
      _other -> nil
    end
  end

  defp non_negative_number(_value), do: nil

  defp positive_number(value) do
    case non_negative_number(value) do
      number when is_number(number) and number > 0 -> number
      _other -> nil
    end
  end

  defp truthy?(value) when value in [true, "true", "1", "yes", "on"], do: true
  defp truthy?(_value), do: false

  defp blank?(value), do: is_nil(blank_to_nil(value))

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_value), do: nil

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
