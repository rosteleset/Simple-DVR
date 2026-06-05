defmodule SesameDvr.Storage.IndexWal do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Storage.IndexWal.Checkpoint
  alias SesameDvr.Storage.IndexWal.Compactor
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.IndexWal.LogicalView
  alias SesameDvr.Storage.IndexWal.Overlay
  alias SesameDvr.Storage.IndexWal.Shard
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.TimelapseCameraIndex

  @default_shard_count 64
  @default_max_append_bytes 0
  @default_max_record_bytes 0
  @default_max_overlay_heap_bytes 0
  @default_startup_max_overlay_heap_bytes 256 * 1024 * 1024
  @default_append_group_concurrency 16
  @default_best_effort_append_timeout_ms 250
  @default_maintain_overlay true
  @default_stats_shard_timeout_ms 100
  @default_stats_shard_concurrency 16
  @replay_chunk_size 1_048_576
  @compaction_archive_hour_types [
    :segment_added,
    :segment_deleted,
    :hour_deleted,
    :hour_summary_upsert
  ]
  @compaction_preview_hour_types [:preview_added, :preview_deleted]
  @compaction_timelapse_hour_types [:timelapse_segment_added, :timelapse_segment_deleted]

  def child_spec(opts) do
    %{
      id: Keyword.get(opts, :name, __MODULE__),
      start: {__MODULE__, :start_link, [opts]}
    }
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def append(mutations) do
    append(__MODULE__, mutations, [])
  end

  def append(server, mutations) when is_atom(server) or is_pid(server) do
    append(server, mutations, [])
  end

  def append(mutations, opts) when is_list(opts) do
    append(Keyword.get(opts, :name, __MODULE__), mutations, opts)
  end

  def append(server, mutations, opts) when is_atom(server) or is_pid(server) do
    timeout = Keyword.get(opts, :timeout, 30_000)

    with {:ok, target} <- append_target(server),
         true <- direct_append_safe?(target) do
      append_direct(target, mutations, timeout)
    else
      _fallback ->
        GenServer.call(server, {:append, List.wrap(mutations)}, timeout)
    end
  end

  def append_required(mutations, opts \\ []) do
    server = Keyword.get(opts, :name, __MODULE__)
    timeout = Keyword.get(opts, :timeout, 30_000)

    case running_pid(server) do
      nil -> {:error, :index_wal_not_running}
      pid -> append(pid, mutations, timeout: timeout)
    end
  catch
    :exit, reason -> {:error, {:index_wal_append_exit, reason}}
  end

  def stats(server \\ __MODULE__, timeout_or_opts \\ 5_000) do
    {timeout, opts} = stats_timeout_and_opts(timeout_or_opts)
    GenServer.call(server, {:stats, opts}, timeout)
  end

  def refresh_overlay(server \\ __MODULE__, opts \\ []) when is_atom(server) or is_pid(server) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    opts = Keyword.delete(opts, :timeout)
    GenServer.call(server, {:refresh_overlay, opts}, timeout)
  end

  def overlay_ready?(server \\ __MODULE__)

  def overlay_ready?(server) when is_atom(server) or is_pid(server) do
    case :persistent_term.get(overlay_status_key(server), nil) do
      %{owner_pid: owner_pid, ready?: ready?}
      when is_pid(owner_pid) and is_boolean(ready?) ->
        Process.alive?(owner_pid) and ready?

      _missing_or_stale ->
        false
    end
  end

  def checkpoints(root_or_server \\ __MODULE__, timeout \\ 5_000)

  def checkpoints(root, _timeout) when is_binary(root), do: Checkpoint.load(root)

  def checkpoints(server, timeout) when is_atom(server) or is_pid(server) do
    GenServer.call(server, :checkpoints, timeout)
  end

  def checkpoint(root_or_server, shard, offset, opts \\ [])

  def checkpoint(root, shard, offset, opts) when is_binary(root) do
    Checkpoint.mark(root, shard, offset, Keyword.get(opts, :metadata, %{}))
  end

  def checkpoint(server, shard, offset, opts) when is_atom(server) or is_pid(server) do
    timeout = Keyword.get(opts, :timeout, 5_000)
    metadata = Keyword.get(opts, :metadata, %{})
    GenServer.call(server, {:checkpoint, shard, offset, metadata}, timeout)
  end

  def compact_once(root, opts \\ []) when is_binary(root) do
    Compactor.compact_once(root, opts)
  end

  def trim_compacted(server \\ __MODULE__, opts \\ []) when is_atom(server) or is_pid(server) do
    GenServer.call(server, {:trim_compacted, opts}, Keyword.get(opts, :timeout, 60_000))
  end

  def apply_camera_index(volume, camera_name, index, opts \\ []) do
    if read_overlay_enabled?(opts) do
      apply_index_overlay({:apply_camera_index, volume, camera_name, index, opts}, index, opts)
    else
      index
    end
  end

  def apply_volume_index(volume, index, opts \\ []) do
    if read_overlay_enabled?(opts) do
      apply_index_overlay({:apply_volume_index, volume, index, opts}, index, opts)
    else
      index
    end
  end

  def apply_hour_index(volume, index, opts \\ []) do
    if read_overlay_enabled?(opts) do
      apply_index_overlay({:apply_hour_index, volume, index, opts}, index, opts)
    else
      index
    end
  end

  def apply_timelapse_camera_index(volume, camera_name, index, opts \\ []) do
    if read_overlay_enabled?(opts) do
      apply_index_overlay(
        {:apply_timelapse_camera_index, volume, camera_name, index, opts},
        index,
        opts
      )
    else
      index
    end
  end

  def append_best_effort(mutations, opts \\ []) do
    server = Keyword.get(opts, :name, __MODULE__)
    timeout = best_effort_append_timeout(opts)

    case running_pid(server) do
      nil ->
        :ok

      pid ->
        case append(pid, mutations, timeout: timeout) do
          {:ok, _result} ->
            :ok

          {:error, reason} ->
            Logger.debug("index WAL mirror append failed reason=#{inspect(reason)}")
            :ok
        end
    end
  catch
    :exit, reason ->
      Logger.debug("index WAL mirror append exited reason=#{inspect(reason)}")
      :ok
  end

  def replay(root, opts \\ []) when is_binary(root) do
    if Keyword.get(opts, :into) == :overlay do
      replay_mutations_with_overlay(root, opts)
    else
      replay_mutations(root, opts)
    end
  end

  defp replay_mutations(root, opts) do
    started_us = System.monotonic_time(:microsecond)
    checkpoints = replay_checkpoints(root, opts)
    max_mutations = replay_max_mutations(opts)
    max_record_bytes = replay_max_record_bytes(opts)

    {mutation_groups, stats, shard_stats, _remaining} =
      root
      |> shard_paths()
      |> Enum.reduce({[], empty_replay_stats(), [], max_mutations}, fn path,
                                                                       {mutations, stats,
                                                                        shard_stats, remaining} ->
        offset = Checkpoint.offset(checkpoints, shard_index_from_path(path))
        {file_mutations, file_stats} = replay_file(path, offset, remaining, max_record_bytes)

        {[Enum.reverse(file_mutations) | mutations], merge_replay_stats(stats, file_stats),
         [file_stats | shard_stats], replay_remaining(remaining, file_stats)}
      end)

    mutations =
      mutation_groups
      |> Enum.reverse()
      |> List.flatten()

    stats =
      stats
      |> Map.put(:replayMicros, System.monotonic_time(:microsecond) - started_us)
      |> Map.put(:files, length(shard_paths(root)))
      |> Map.put(:checkpointedShards, map_size(checkpoints))
      |> Map.put(:shards, Enum.reverse(shard_stats))

    result = %{mutations: mutations, stats: stats}

    {:ok, result}
  end

  defp replay_mutations_with_overlay(root, opts) do
    started_us = System.monotonic_time(:microsecond)
    checkpoints = replay_checkpoints(root, opts)
    max_mutations = replay_max_mutations(opts)
    max_record_bytes = replay_max_record_bytes(opts)
    max_overlay_heap_bytes = replay_max_overlay_heap_bytes(opts)
    compaction_key_budget = replay_compaction_key_budget(opts)
    shard_paths = replay_shard_paths(root, checkpoints, opts)

    initial_acc = %{
      mutations: [],
      overlay: Overlay.new(),
      compaction_key_budget: compaction_key_budget
    }

    {acc, stats, shard_stats, _remaining} =
      shard_paths
      |> Enum.reduce_while({initial_acc, empty_replay_stats(), [], max_mutations}, fn path,
                                                                                      {acc, stats,
                                                                                       shard_stats,
                                                                                       remaining} ->
        offset = Checkpoint.offset(checkpoints, shard_index_from_path(path))
        shard_acc = reset_compaction_key_budget(acc, compaction_key_budget)

        {acc, file_stats} =
          replay_file_mutations_overlay(
            path,
            offset,
            remaining,
            max_record_bytes,
            max_overlay_heap_bytes,
            shard_acc
          )

        next_state =
          {acc, merge_replay_stats(stats, file_stats), [file_stats | shard_stats],
           replay_remaining(remaining, file_stats)}

        # Compaction key budgets are shard-local checkpoint guards, not a global
        # run stop. A budget hit means "checkpoint this shard only up to the
        # materialized prefix"; stopping the whole replay here starves later
        # shards on dense 64-shard nodes where shard-0000 is constantly busy.
        if Map.get(file_stats, :overlayLimitExceeded, false) do
          {:halt, next_state}
        else
          {:cont, next_state}
        end
      end)

    stats =
      stats
      |> Map.put(:replayMicros, System.monotonic_time(:microsecond) - started_us)
      |> Map.put(:files, length(shard_paths))
      |> Map.put(:checkpointedShards, map_size(checkpoints))
      |> Map.put(:shards, Enum.reverse(shard_stats))
      |> put_overlay_replay_stats(acc.overlay, max_overlay_heap_bytes)
      |> put_compaction_key_budget_stats(acc.compaction_key_budget)

    {:ok, %{mutations: Enum.reverse(acc.mutations), overlay: acc.overlay, stats: stats}}
  end

  def replay_overlay(root, opts \\ []) when is_binary(root) do
    started_us = System.monotonic_time(:microsecond)
    checkpoints = replay_checkpoints(root, opts)
    max_mutations = replay_max_mutations(opts)
    max_record_bytes = replay_max_record_bytes(opts)
    max_overlay_heap_bytes = replay_max_overlay_heap_bytes(opts)

    {overlay, stats, shard_stats, _remaining} =
      root
      |> shard_paths()
      |> Enum.reduce_while({Overlay.new(), empty_replay_stats(), [], max_mutations}, fn path,
                                                                                        {overlay,
                                                                                         stats,
                                                                                         shard_stats,
                                                                                         remaining} ->
        offset = Checkpoint.offset(checkpoints, shard_index_from_path(path))

        {overlay, file_stats} =
          replay_file_overlay(
            path,
            offset,
            remaining,
            max_record_bytes,
            max_overlay_heap_bytes,
            overlay
          )

        next_state =
          {overlay, merge_replay_stats(stats, file_stats), [file_stats | shard_stats],
           replay_remaining(remaining, file_stats)}

        if Map.get(file_stats, :overlayLimitExceeded, false) do
          {:halt, next_state}
        else
          {:cont, next_state}
        end
      end)

    stats =
      stats
      |> Map.put(:replayMicros, System.monotonic_time(:microsecond) - started_us)
      |> Map.put(:files, length(shard_paths(root)))
      |> Map.put(:checkpointedShards, map_size(checkpoints))
      |> Map.put(:shards, Enum.reverse(shard_stats))
      |> put_overlay_replay_stats(overlay, max_overlay_heap_bytes)

    {:ok, overlay, stats}
  end

  @impl true
  def init(opts) do
    root = Keyword.get(opts, :root, default_root())
    shard_count = shard_count(opts)

    max_append_bytes =
      option_int(opts, :max_append_bytes, env_int(:max_append_bytes, @default_max_append_bytes))

    max_record_bytes =
      option_int(opts, :max_record_bytes, env_int(:max_record_bytes, @default_max_record_bytes))

    max_replay_record_bytes =
      opts
      |> Keyword.put_new(:max_record_bytes, max_record_bytes)
      |> replay_max_record_bytes()

    max_overlay_heap_bytes =
      option_int(
        opts,
        :max_overlay_heap_bytes,
        env_int(:max_overlay_heap_bytes, @default_max_overlay_heap_bytes)
      )

    startup_max_overlay_heap_bytes =
      startup_max_overlay_heap_bytes(opts, max_overlay_heap_bytes)

    refresh_max_overlay_heap_bytes =
      option_int(
        opts,
        :refresh_max_overlay_heap_bytes,
        env_int(:refresh_max_overlay_heap_bytes, startup_max_overlay_heap_bytes)
      )

    maintain_overlay? =
      option_bool(
        opts,
        :maintain_overlay,
        env_bool(:maintain_overlay, @default_maintain_overlay)
      )

    {overlay, replay_stats} =
      replay_startup_overlay(
        root,
        opts
        |> Keyword.put(:max_overlay_heap_bytes, max_overlay_heap_bytes)
        |> Keyword.put(:startup_max_overlay_heap_bytes, startup_max_overlay_heap_bytes)
        |> Keyword.put(:max_replay_record_bytes, max_replay_record_bytes)
        |> Keyword.put(:maintain_overlay, maintain_overlay?)
      )

    overlay_ready? = maintain_overlay? and replay_overlay_complete?(replay_stats)
    overlay = if overlay_ready?, do: overlay, else: Overlay.new()

    wal_file_bytes_by_shard =
      if overlay_ready? do
        wal_file_bytes_by_shard(replay_stats)
      else
        wal_file_bytes_by_stat(root, shard_count)
      end

    shards =
      Map.new(0..(shard_count - 1), fn index ->
        {:ok, pid} =
          Shard.start_link(
            root: root,
            index: index,
            max_append_bytes: max_append_bytes,
            max_record_bytes: max_record_bytes
          )

        {index, pid}
      end)

    state = %{
      root: root,
      shard_count: shard_count,
      max_append_bytes: max_append_bytes,
      max_record_bytes: max_record_bytes,
      max_replay_record_bytes: max_replay_record_bytes,
      max_overlay_heap_bytes: max_overlay_heap_bytes,
      startup_max_overlay_heap_bytes: startup_max_overlay_heap_bytes,
      refresh_max_overlay_heap_bytes: refresh_max_overlay_heap_bytes,
      append_group_concurrency:
        env_int(:append_group_concurrency, @default_append_group_concurrency),
      maintain_overlay?: maintain_overlay?,
      overlay_ready?: overlay_ready?,
      overlay: overlay,
      replay_stats: replay_stats,
      shards: shards,
      wal_file_bytes_by_shard: wal_file_bytes_by_shard,
      appended_mutations: 0,
      appended_bytes: 0,
      append_errors: 0,
      overlay_limit_errors: 0,
      append_count: 0,
      append_total_us: 0,
      append_max_us: 0,
      last_append_us: 0,
      last_append_at_ms: nil,
      last_append_shards: 0
    }

    name = Keyword.get(opts, :name, __MODULE__)

    state =
      name
      |> publish_append_target(state)
      |> publish_overlay_status()

    {:ok, state}
  end

  @impl true
  def terminate(_reason, state) do
    state
    |> Map.get(:append_target_keys, [])
    |> Enum.each(&:persistent_term.erase/1)

    state
    |> Map.get(:overlay_status_keys, [])
    |> Enum.each(&:persistent_term.erase/1)

    :ok
  end

  @impl true
  def handle_call({:append, mutations}, _from, state) when is_list(mutations) do
    case normalize_mutations(mutations) do
      {:ok, []} ->
        {:reply, {:ok, %{mutations: 0, bytes: 0, shards: 0}}, state}

      {:ok, mutations} ->
        {reply, state} = append_mutations(state, mutations)
        {:reply, reply, state}

      {:error, _reason} = error ->
        {:reply, error, %{state | append_errors: state.append_errors + 1}}
    end
  end

  def handle_call({:finish_direct_append, mutations, results, started_us}, _from, state)
      when is_list(mutations) and is_list(results) and is_integer(started_us) do
    {reply, state} =
      state
      |> finish_append_results(mutations, results, started_us, nil)
      |> normalize_append_reply()

    {:reply, reply, state}
  end

  def handle_call(:record_append_error, _from, state) do
    {:reply, :ok, %{state | append_errors: state.append_errors + 1}}
  end

  def handle_call(:stats, from, state), do: handle_call({:stats, []}, from, state)

  def handle_call({:stats, opts}, _from, state) do
    include_shards? = Keyword.get(opts, :include_shards, true)
    shard_stats = if include_shards?, do: shard_runtime_stats(state.shards, opts), else: []
    checkpoints = Checkpoint.load(state.root)

    overlay_opts =
      Keyword.put_new(opts, :include_heap?, overlay_heap_budget_enabled?(state))

    overlay = overlay_stats(state.overlay, overlay_opts)

    {:reply,
     %{
       running: true,
       root: state.root,
       shardCount: state.shard_count,
       maxAppendBytes: state.max_append_bytes,
       maxRecordBytes: state.max_record_bytes,
       maxReplayRecordBytes: state.max_replay_record_bytes,
       maxOverlayHeapBytes: state.max_overlay_heap_bytes,
       startupMaxOverlayHeapBytes: state.startup_max_overlay_heap_bytes,
       refreshMaxOverlayHeapBytes: state.refresh_max_overlay_heap_bytes,
       appendedMutations: state.appended_mutations,
       appendedBytes: state.appended_bytes,
       appendErrors: state.append_errors,
       overlayLimitErrors: state.overlay_limit_errors,
       overlayLimitExceeded: overlay_limit_exceeded?(state, overlay),
       appendCount: state.append_count,
       appendTotalMicros: state.append_total_us,
       appendAvgMicros: average_us(state.append_total_us, state.append_count),
       appendMaxMicros: state.append_max_us,
       lastAppendMicros: state.last_append_us,
       lastAppendAtMs: state.last_append_at_ms,
       lastAppendShards: state.last_append_shards,
       maintainOverlay: state.maintain_overlay?,
       overlayReady: state.overlay_ready?,
       appendGroupConcurrency: state.append_group_concurrency,
       shardStatsIncluded: include_shards?,
       shardStatsTimeoutMs: stats_shard_timeout(opts),
       shardStatsTimeouts: Enum.count(shard_stats, &Map.get(&1, :timeout, false)),
       walBacklog: wal_backlog_stats(state, checkpoints),
       replay: state.replay_stats,
       checkpoints: Checkpoint.stats(state.root, checkpoints),
       overlay: overlay
     }
     |> maybe_put_shard_stats(shard_stats, include_shards?), state}
  end

  def handle_call(:overlay_ready?, _from, state) do
    {:reply, state.overlay_ready?, state}
  end

  def handle_call({:refresh_overlay, _opts}, _from, %{maintain_overlay?: false} = state) do
    reply = %{
      skipped: true,
      reason: :overlay_not_maintained,
      overlay: overlay_stats(state.overlay, include_heap?: overlay_heap_budget_enabled?(state)),
      replay: empty_replay_stats()
    }

    {:reply, {:ok, reply}, state}
  end

  def handle_call({:refresh_overlay, opts}, _from, state) do
    opts = Keyword.put_new(opts, :from_checkpoint, true)
    opts = Keyword.put_new(opts, :max_overlay_heap_bytes, state.refresh_max_overlay_heap_bytes)
    opts = Keyword.put_new(opts, :max_replay_record_bytes, state.max_replay_record_bytes)
    {:ok, overlay, replay_stats} = replay_overlay(state.root, opts)
    overlay_ready? = replay_overlay_complete?(replay_stats)
    overlay = if overlay_ready?, do: overlay, else: Overlay.new()

    reply = %{
      overlay: overlay_stats(overlay, include_heap?: overlay_heap_budget_enabled?(state)),
      replay: replay_stats
    }

    {:reply, {:ok, reply},
     %{
       state
       | overlay: overlay,
         overlay_ready?: overlay_ready?,
         replay_stats: replay_stats,
         wal_file_bytes_by_shard:
           if(overlay_ready?,
             do: wal_file_bytes_by_shard(replay_stats),
             else: wal_file_bytes_by_stat(state.root, state.shard_count)
           )
     }
     |> publish_overlay_status()}
  end

  def handle_call(:checkpoints, _from, state) do
    {:reply, Checkpoint.load(state.root), state}
  end

  def handle_call({:trim_compacted, opts}, _from, state) do
    case trim_compacted_shards(state, opts) do
      {:ok, result} ->
        {:reply, {:ok, result}, update_wal_file_bytes_from_trim(state, result)}

      {:error, _reason} = error ->
        {:reply, error, state}
    end
  end

  def handle_call({:checkpoint, shard, offset, metadata}, _from, state) do
    {:reply, Checkpoint.mark(state.root, shard, offset, metadata), state}
  end

  def handle_call(
        {:apply_camera_index, _volume, _camera_name, index, _opts},
        _from,
        %{
          overlay_ready?: false
        } = state
      ) do
    {:reply, index, state}
  end

  def handle_call({:apply_camera_index, volume, camera_name, index, opts}, _from, state) do
    {:reply, LogicalView.apply_camera_index(state.overlay, volume, camera_name, index, opts),
     state}
  end

  def handle_call(
        {:apply_volume_index, _volume, index, _opts},
        _from,
        %{
          overlay_ready?: false
        } = state
      ) do
    {:reply, index, state}
  end

  def handle_call({:apply_volume_index, volume, index, opts}, _from, state) do
    {:reply, LogicalView.apply_volume_index(state.overlay, volume, index, opts), state}
  end

  def handle_call(
        {:apply_hour_index, _volume, index, _opts},
        _from,
        %{overlay_ready?: false} = state
      ) do
    {:reply, index, state}
  end

  def handle_call({:apply_hour_index, volume, index, opts}, _from, state) do
    {:reply, LogicalView.apply_hour_index(state.overlay, volume, index, opts), state}
  end

  def handle_call(
        {:apply_timelapse_camera_index, _volume, _camera_name, index, _opts},
        _from,
        %{overlay_ready?: false} = state
      ) do
    {:reply, index, state}
  end

  def handle_call({:apply_timelapse_camera_index, volume, camera_name, index, opts}, _from, state) do
    {:reply, TimelapseCameraIndex.apply_overlay(index, state.overlay, volume, camera_name, opts),
     state}
  end

  defp append_direct(target, mutations, timeout) do
    case normalize_mutations(List.wrap(mutations)) do
      {:ok, []} ->
        {:ok, %{mutations: 0, bytes: 0, shards: 0}}

      {:ok, mutations} ->
        started_us = System.monotonic_time(:microsecond)
        started_ms = System.monotonic_time(:millisecond)
        groups = Enum.group_by(mutations, &shard_index(&1, target.shard_count))
        results = append_groups_direct(target, groups, timeout, started_ms)

        GenServer.call(
          target.owner_pid,
          {:finish_direct_append, mutations, results, started_us},
          remaining_timeout_ms(started_ms, timeout)
        )

      {:error, _reason} = error ->
        record_direct_append_error(target, timeout)
        error
    end
  end

  defp append_groups_direct(target, groups, timeout, started_ms) when map_size(groups) <= 1 do
    Enum.map(groups, fn {index, shard_mutations} ->
      pid = Map.fetch!(target.shards, index)
      safe_shard_append(pid, shard_mutations, remaining_timeout_ms(started_ms, timeout))
    end)
  end

  defp append_groups_direct(target, groups, timeout, started_ms) do
    concurrency =
      target.append_group_concurrency
      |> normalize_int(@default_append_group_concurrency)
      |> min(map_size(groups))
      |> max(1)

    groups
    |> Enum.sort_by(fn {index, _shard_mutations} -> index end)
    |> Task.async_stream(
      fn {index, shard_mutations} ->
        pid = Map.fetch!(target.shards, index)

        {index,
         safe_shard_append(pid, shard_mutations, remaining_timeout_ms(started_ms, timeout))}
      end,
      max_concurrency: concurrency,
      ordered: false,
      timeout: task_timeout_ms(remaining_timeout_ms(started_ms, timeout)),
      on_timeout: :kill_task
    )
    |> Enum.map(fn
      {:ok, {_index, result}} -> result
      {:exit, reason} -> {:error, {:index_wal_shard_append_exit, reason}}
    end)
  end

  defp safe_shard_append(pid, shard_mutations, timeout) do
    Shard.append(pid, shard_mutations, timeout)
  catch
    :exit, reason -> {:error, {:index_wal_shard_append_exit, reason}}
  end

  defp record_direct_append_error(%{owner_pid: owner_pid}, timeout) do
    GenServer.call(owner_pid, :record_append_error, min(normalize_int(timeout, 5_000), 5_000))
  catch
    :exit, _reason -> :ok
  end

  defp append_mutations(state, mutations) do
    started_us = System.monotonic_time(:microsecond)
    groups = Enum.group_by(mutations, &shard_index(&1, state.shard_count))

    case preflight_append_groups(state, groups) do
      :ok ->
        case preflight_overlay_budget(state, mutations) do
          {:ok, overlay} ->
            finish_append_groups(state, mutations, groups, started_us, overlay)

          {:error, _reason} = error ->
            {error,
             %{
               state
               | append_errors: state.append_errors + 1,
                 overlay_limit_errors: state.overlay_limit_errors + 1
             }}
        end

      {:error, _reason} = error ->
        {error, %{state | append_errors: state.append_errors + 1}}
    end
    |> normalize_append_reply()
  end

  defp preflight_append_groups(state, groups) do
    if append_preflight_required?(state, groups) do
      groups
      |> Enum.sort_by(fn {index, _shard_mutations} -> index end)
      |> Enum.reduce_while(:ok, fn {index, shard_mutations}, :ok ->
        pid = Map.fetch!(state.shards, index)

        case Shard.preflight_append(pid, shard_mutations) do
          {:ok, _result} -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    else
      :ok
    end
  end

  defp append_preflight_required?(state, groups) do
    map_size(groups) > 1 and (state.max_append_bytes > 0 or state.max_record_bytes > 0)
  end

  defp preflight_overlay_budget(%{maintain_overlay?: false}, _mutations), do: {:ok, nil}
  defp preflight_overlay_budget(%{overlay_ready?: false}, _mutations), do: {:ok, nil}

  defp preflight_overlay_budget(%{max_overlay_heap_bytes: max_bytes} = state, mutations)
       when is_integer(max_bytes) and max_bytes > 0 do
    overlay = Enum.reduce(mutations, state.overlay, &Overlay.apply(&2, &1))
    heap_bytes = Overlay.heap_bytes(overlay)

    if heap_bytes > max_bytes do
      stats = Overlay.stats(overlay, top_limit: 3)

      {:error,
       {:overlay_too_large,
        %{
          heap_bytes: heap_bytes,
          max_overlay_heap_bytes: max_bytes,
          total_entries: stats.totalEntries,
          applied_ids: stats.appliedIds,
          top_hour_keys: stats.topHourKeys,
          top_camera_keys: stats.topCameraKeys
        }}}
    else
      {:ok, overlay}
    end
  end

  defp preflight_overlay_budget(_state, _mutations), do: {:ok, nil}

  defp finish_append_groups(state, mutations, groups, started_us, preflight_overlay) do
    results = append_groups(state, groups)
    finish_append_results(state, mutations, results, started_us, preflight_overlay)
  end

  defp finish_append_results(state, mutations, results, started_us, preflight_overlay) do
    case Enum.find(results, &match?({:error, _reason}, &1)) do
      nil ->
        duration_us = System.monotonic_time(:microsecond) - started_us
        bytes = Enum.reduce(results, 0, fn {:ok, result}, acc -> acc + result.bytes end)

        reply = %{
          mutations: length(mutations),
          bytes: bytes,
          shards: length(results)
        }

        {:ok, reply,
         %{
           state
           | overlay: finish_append_overlay(state, mutations, preflight_overlay),
             appended_mutations: state.appended_mutations + length(mutations),
             appended_bytes: state.appended_bytes + bytes,
             append_count: state.append_count + 1,
             append_total_us: state.append_total_us + duration_us,
             append_max_us: max(state.append_max_us, duration_us),
             last_append_us: duration_us,
             last_append_at_ms: System.system_time(:millisecond),
             last_append_shards: length(results),
             wal_file_bytes_by_shard: update_wal_file_bytes_from_append(state, results)
         }}

      {:error, _reason} = error ->
        {error, %{state | append_errors: state.append_errors + 1}}
    end
  end

  defp append_groups(state, groups) when map_size(groups) <= 1 do
    Enum.map(groups, fn {index, shard_mutations} ->
      pid = Map.fetch!(state.shards, index)
      Shard.append(pid, shard_mutations)
    end)
  end

  defp append_groups(state, groups) do
    concurrency =
      state.append_group_concurrency
      |> normalize_int(@default_append_group_concurrency)
      |> min(map_size(groups))
      |> max(1)

    groups
    |> Enum.sort_by(fn {index, _shard_mutations} -> index end)
    |> Task.async_stream(
      fn {index, shard_mutations} ->
        pid = Map.fetch!(state.shards, index)
        {index, Shard.append(pid, shard_mutations)}
      end,
      max_concurrency: concurrency,
      ordered: false,
      timeout: 5_100,
      on_timeout: :kill_task
    )
    |> Enum.map(fn
      {:ok, {_index, result}} ->
        result

      {:exit, reason} ->
        {:error, {:index_wal_shard_append_exit, reason}}
    end)
  end

  defp trim_compacted_shards(state, opts) do
    checkpoints = Checkpoint.load(state.root)
    min_bytes = Keyword.get(opts, :min_bytes, 1_048_576)
    timeout = Keyword.get(opts, :shard_timeout, 30_000)

    results =
      state.shards
      |> Enum.sort_by(fn {index, _pid} -> index end)
      |> Enum.map(fn {index, pid} ->
        checkpoint = Map.get(checkpoints, index, %{offset: 0, metadata: %{}})
        Shard.trim_compacted(pid, checkpoint, [min_bytes: min_bytes], timeout)
      end)

    case Enum.find(results, &match?({:error, _reason}, &1)) do
      nil ->
        shard_results = Enum.map(results, fn {:ok, result} -> result end)

        {:ok,
         %{
           shards: length(shard_results),
           checkpointedShards: map_size(checkpoints),
           trimmedShards: Enum.count(shard_results, &(&1.trimmedBytes > 0 or &1.checkpointReset)),
           trimmedBytes: Enum.reduce(shard_results, 0, &(&1.trimmedBytes + &2)),
           tailBytes: Enum.reduce(shard_results, 0, &(&1.tailBytes + &2)),
           results: shard_results
         }}

      {:error, _reason} = error ->
        error
    end
  end

  defp normalize_append_reply({:ok, reply, state}), do: {{:ok, reply}, state}
  defp normalize_append_reply({{:error, _reason} = error, state}), do: {error, state}

  defp finish_append_overlay(%{maintain_overlay?: false} = state, _mutations, _preflight_overlay),
    do: state.overlay

  defp finish_append_overlay(%{overlay_ready?: false} = state, _mutations, _preflight_overlay),
    do: state.overlay

  defp finish_append_overlay(_state, _mutations, %Overlay{} = preflight_overlay),
    do: preflight_overlay

  defp finish_append_overlay(state, mutations, _preflight_overlay),
    do: Enum.reduce(mutations, state.overlay, &Overlay.apply(&2, &1))

  defp update_wal_file_bytes_from_append(state, results) do
    Enum.reduce(results, state.wal_file_bytes_by_shard, fn
      {:ok, %{shard: shard, bytes: bytes}}, acc when is_integer(shard) and is_integer(bytes) ->
        Map.update(acc, shard, bytes, &(&1 + bytes))

      _other, acc ->
        acc
    end)
  end

  defp update_wal_file_bytes_from_trim(state, %{results: results}) when is_list(results) do
    wal_file_bytes_by_shard =
      Enum.reduce(results, state.wal_file_bytes_by_shard, fn
        %{shard: shard, tailBytes: tail_bytes}, acc
        when is_integer(shard) and is_integer(tail_bytes) ->
          Map.put(acc, shard, tail_bytes)

        _other, acc ->
          acc
      end)

    %{state | wal_file_bytes_by_shard: wal_file_bytes_by_shard}
  end

  defp update_wal_file_bytes_from_trim(state, _result), do: state

  defp normalize_mutations(mutations) do
    Enum.reduce_while(mutations, {:ok, []}, fn attrs, {:ok, acc} ->
      case Mutation.normalize(attrs) do
        {:ok, mutation} -> {:cont, {:ok, [mutation | acc]}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
      {:error, _reason} = error -> error
    end
  end

  defp shard_index(%Mutation{} = mutation, shard_count) do
    mutation
    |> Mutation.index_key()
    |> :erlang.phash2(shard_count)
  end

  defp shard_count(opts) do
    opts
    |> Keyword.get(
      :shard_count,
      Application.get_env(:sesame_dvr, :index_wal_shards, @default_shard_count)
    )
    |> case do
      value when is_integer(value) and value > 0 -> value
      _other -> @default_shard_count
    end
  end

  defp env_int(key, default) do
    env_name =
      key
      |> Atom.to_string()
      |> String.upcase()
      |> then(&"SESAME_DVR_INDEX_WAL_#{&1}")

    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, :"index_wal_#{key}", default)
      value -> value
    end
    |> normalize_int(default)
  end

  defp env_bool(key, default) do
    env_name =
      key
      |> Atom.to_string()
      |> String.upcase()
      |> then(&"SESAME_DVR_INDEX_WAL_#{&1}")

    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, :"index_wal_#{key}", default)
      value -> value
    end
    |> normalize_bool(default)
  end

  defp option_int(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default)
  end

  defp option_bool(opts, key, default) do
    opts
    |> Keyword.get(key, default)
    |> normalize_bool(default)
  end

  defp normalize_int(value, _default) when is_integer(value) and value >= 0, do: value

  defp normalize_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed >= 0 -> parsed
      _invalid -> default
    end
  end

  defp normalize_int(_value, default), do: default

  defp normalize_bool(value, _default) when is_boolean(value), do: value

  defp normalize_bool(value, _default) when is_binary(value) do
    value in ["1", "true", "TRUE", "yes", "YES", "on", "ON"]
  end

  defp normalize_bool(_value, default), do: default

  defp default_root do
    Path.join([
      Application.get_env(:sesame_dvr, :dvr_root, "/var/dvr"),
      ".sesame-dvr",
      "index-wal"
    ])
  end

  defp publish_append_target(name, state) do
    target = %{
      owner_pid: self(),
      shard_count: state.shard_count,
      max_append_bytes: state.max_append_bytes,
      max_record_bytes: state.max_record_bytes,
      max_overlay_heap_bytes: state.max_overlay_heap_bytes,
      append_group_concurrency: state.append_group_concurrency,
      shards: state.shards
    }

    keys =
      [append_target_key(self())]
      |> maybe_append_name_target_key(name)

    Enum.each(keys, &:persistent_term.put(&1, target))

    Map.put(state, :append_target_keys, keys)
  end

  defp publish_overlay_status(%{append_target_keys: keys} = state) do
    status = %{
      owner_pid: self(),
      ready?: state.overlay_ready?,
      maintain_overlay?: state.maintain_overlay?,
      replay_truncated?: Map.get(state.replay_stats, :truncated, false),
      overlay_limit_exceeded?: Map.get(state.replay_stats, :overlayLimitExceeded, false),
      compaction_key_budget_exceeded?:
        Map.get(state.replay_stats, :compactionKeyBudgetExceeded, false)
    }

    overlay_status_keys = Enum.map(keys, &overlay_status_key_from_append_target_key/1)
    Enum.each(overlay_status_keys, &:persistent_term.put(&1, status))

    Map.put(state, :overlay_status_keys, overlay_status_keys)
  end

  defp overlay_status_key_from_append_target_key({__MODULE__, :append_target, server}),
    do: overlay_status_key(server)

  defp maybe_append_name_target_key(keys, name) when is_atom(name),
    do: [append_target_key(name) | keys]

  defp maybe_append_name_target_key(keys, _name), do: keys

  defp append_target(server) do
    case running_pid(server) do
      owner_pid when is_pid(owner_pid) ->
        [append_target_key(server), append_target_key(owner_pid)]
        |> Enum.uniq()
        |> Enum.find_value(:error, &lookup_append_target(&1, owner_pid))

      _not_running ->
        :error
    end
  end

  defp lookup_append_target(key, owner_pid) do
    case :persistent_term.get(key, nil) do
      %{owner_pid: ^owner_pid, shards: shards} = target when is_map(shards) ->
        if append_target_alive?(target), do: {:ok, target}, else: nil

      _missing_or_stale ->
        nil
    end
  end

  defp append_target_alive?(%{shards: shards}) do
    Enum.all?(shards, fn {_index, pid} -> is_pid(pid) and Process.alive?(pid) end)
  end

  defp direct_append_safe?(%{
         max_append_bytes: 0,
         max_record_bytes: 0,
         max_overlay_heap_bytes: 0
       }),
       do: true

  defp direct_append_safe?(_target), do: false

  defp append_target_key(server), do: {__MODULE__, :append_target, server}
  defp overlay_status_key(server), do: {__MODULE__, :overlay_status, server}

  defp running_pid(pid) when is_pid(pid), do: if(Process.alive?(pid), do: pid)

  defp running_pid(name) when is_atom(name), do: Process.whereis(name)

  defp running_pid(_other), do: nil

  defp average_us(_total, 0), do: 0
  defp average_us(total, count), do: div(total, count)

  defp wal_file_bytes_by_shard(%{shards: shards}) when is_list(shards) do
    Map.new(shards, fn
      %{shard: shard, fileBytes: file_bytes}
      when is_integer(shard) and shard >= 0 and is_integer(file_bytes) and file_bytes >= 0 ->
        {shard, file_bytes}

      _other ->
        {-1, 0}
    end)
    |> Map.delete(-1)
  end

  defp wal_file_bytes_by_shard(_replay_stats), do: %{}

  defp wal_file_bytes_by_stat(root, shard_count)
       when is_binary(root) and is_integer(shard_count) and shard_count > 0 do
    Map.new(0..(shard_count - 1), fn index ->
      size =
        case RawFileIO.stat(Shard.shard_path(root, index)) do
          {:ok, %{size: size}} when is_integer(size) and size >= 0 -> size
          _missing_or_error -> 0
        end

      {index, size}
    end)
  end

  defp wal_backlog_stats(state, checkpoints) when is_map(checkpoints) do
    shard_indexes =
      state.shards
      |> Map.keys()
      |> MapSet.new()
      |> MapSet.union(MapSet.new(Map.keys(state.wal_file_bytes_by_shard)))
      |> MapSet.union(MapSet.new(Map.keys(checkpoints)))

    shard_backlogs =
      shard_indexes
      |> Enum.sort()
      |> Enum.map(fn shard ->
        file_bytes = Map.get(state.wal_file_bytes_by_shard, shard, 0)
        checkpointed_bytes = min(Checkpoint.offset(checkpoints, shard), file_bytes)
        pending_bytes = max(file_bytes - checkpointed_bytes, 0)

        %{
          shard: shard,
          fileBytes: file_bytes,
          checkpointedBytes: checkpointed_bytes,
          pendingBytes: pending_bytes
        }
      end)

    %{
      shardCount: length(shard_backlogs),
      fileBytes: Enum.reduce(shard_backlogs, 0, &(&1.fileBytes + &2)),
      checkpointedBytes: Enum.reduce(shard_backlogs, 0, &(&1.checkpointedBytes + &2)),
      pendingBytes: Enum.reduce(shard_backlogs, 0, &(&1.pendingBytes + &2)),
      pendingShardCount: Enum.count(shard_backlogs, &(&1.pendingBytes > 0)),
      maxPendingBytes: shard_backlogs |> Enum.map(& &1.pendingBytes) |> Enum.max(fn -> 0 end),
      topShards:
        shard_backlogs
        |> Enum.sort_by(fn shard -> {-shard.pendingBytes, shard.shard} end)
        |> Enum.take(10)
    }
  end

  def read_overlay_enabled?(opts) do
    Keyword.get(opts, :index_wal_overlay, false) == true or
      Application.get_env(:sesame_dvr, :index_wal_read_overlay, false) == true or
      System.get_env("SESAME_DVR_INDEX_WAL_READ_OVERLAY") in [
        "1",
        "true",
        "TRUE",
        "yes",
        "YES"
      ]
  end

  defp apply_index_overlay(message, fallback, opts) do
    server = Keyword.get(opts, :index_wal_name, Keyword.get(opts, :name, __MODULE__))
    timeout = Keyword.get(opts, :index_wal_read_timeout, 1_000)

    case running_pid(server) do
      nil -> fallback
      pid -> GenServer.call(pid, message, timeout)
    end
  catch
    :exit, _reason -> fallback
  end

  defp replay_startup_overlay(root, opts) do
    cond do
      Keyword.get(opts, :maintain_overlay, true) != true ->
        {Overlay.new(), empty_replay_stats()}

      Keyword.get(opts, :replay_on_start, true) ->
        replay_opts = [
          from_checkpoint: Keyword.get(opts, :replay_from_checkpoint, true),
          max_replay_record_bytes: Keyword.get(opts, :max_replay_record_bytes, 0),
          max_overlay_heap_bytes: Keyword.get(opts, :startup_max_overlay_heap_bytes, 0)
        ]

        {:ok, overlay, stats} = replay_overlay(root, replay_opts)
        {overlay, stats}

      true ->
        {Overlay.new(), empty_replay_stats()}
    end
  end

  defp overlay_stats(%Overlay{} = overlay, opts), do: Overlay.stats(overlay, opts)

  defp maybe_put_shard_stats(stats, shard_stats, true), do: Map.put(stats, :shards, shard_stats)
  defp maybe_put_shard_stats(stats, _shard_stats, false), do: stats

  defp best_effort_append_timeout(opts) do
    requested = Keyword.get(opts, :timeout, @default_best_effort_append_timeout_ms)
    cap = env_int(:best_effort_append_timeout_ms, @default_best_effort_append_timeout_ms)

    # Best-effort WAL mirrors must stay a cheap side path. Ingest/retention
    # callers may carry required-write timeouts, but those must not turn a mirror
    # append into a multi-second hot-path wait when a WAL shard is congested.
    min(normalize_int(requested, @default_best_effort_append_timeout_ms), cap)
  end

  defp remaining_timeout_ms(_started_ms, :infinity), do: :infinity

  defp remaining_timeout_ms(started_ms, timeout) do
    timeout
    |> normalize_int(30_000)
    |> Kernel.-(System.monotonic_time(:millisecond) - started_ms)
    |> max(0)
  end

  defp task_timeout_ms(:infinity), do: :infinity
  defp task_timeout_ms(timeout), do: max(normalize_int(timeout, 0), 1)

  defp shard_runtime_stats(shards, opts) do
    timeout = stats_shard_timeout(opts)

    concurrency =
      opts
      |> Keyword.get(:shard_concurrency, @default_stats_shard_concurrency)
      |> normalize_int(@default_stats_shard_concurrency)
      |> max(1)

    shards
    |> Enum.sort_by(fn {index, _pid} -> index end)
    |> Task.async_stream(
      fn {index, pid} -> safe_shard_stats(index, pid, timeout) end,
      max_concurrency: concurrency,
      ordered: true,
      timeout: task_timeout_ms(timeout + 25),
      on_timeout: :kill_task
    )
    |> Enum.map(fn
      {:ok, stats} -> stats
      {:exit, reason} -> unavailable_shard_stats(nil, nil, reason)
    end)
  end

  defp safe_shard_stats(index, pid, timeout) do
    Shard.stats(pid, timeout)
  catch
    :exit, reason -> unavailable_shard_stats(index, pid, reason)
  end

  defp unavailable_shard_stats(index, pid, reason) do
    %{
      shard: index,
      timeout: shard_stats_timeout_reason?(reason),
      status: "unavailable",
      running: is_pid(pid) and Process.alive?(pid),
      error: inspect(reason)
    }
  end

  defp shard_stats_timeout_reason?({:timeout, _details}), do: true
  defp shard_stats_timeout_reason?(:timeout), do: true
  defp shard_stats_timeout_reason?(_reason), do: false

  defp stats_shard_timeout(opts) do
    opts
    |> Keyword.get(:shard_timeout, @default_stats_shard_timeout_ms)
    |> normalize_int(@default_stats_shard_timeout_ms)
  end

  defp stats_timeout_and_opts(timeout) when is_integer(timeout) do
    {timeout, [shard_timeout: min(timeout, @default_stats_shard_timeout_ms)]}
  end

  defp stats_timeout_and_opts(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 5_000)

    shard_timeout =
      opts
      |> Keyword.get(:shard_timeout, Keyword.get(opts, :shard_timeout_ms))
      |> case do
        nil -> min(normalize_int(timeout, 5_000), @default_stats_shard_timeout_ms)
        value -> normalize_int(value, @default_stats_shard_timeout_ms)
      end

    opts =
      opts
      |> Keyword.delete(:timeout)
      |> Keyword.delete(:shard_timeout_ms)
      |> Keyword.put(:shard_timeout, shard_timeout)

    {timeout, opts}
  end

  defp overlay_heap_budget_enabled?(%{max_overlay_heap_bytes: max_bytes}),
    do: overlay_heap_budget_enabled?(max_bytes)

  defp overlay_heap_budget_enabled?(max_bytes) when is_integer(max_bytes) and max_bytes > 0,
    do: true

  defp overlay_heap_budget_enabled?(_max_bytes), do: false

  defp startup_max_overlay_heap_bytes(opts, max_overlay_heap_bytes) do
    case Keyword.fetch(opts, :startup_max_overlay_heap_bytes) do
      {:ok, value} ->
        normalize_int(value, @default_startup_max_overlay_heap_bytes)

      :error when is_integer(max_overlay_heap_bytes) and max_overlay_heap_bytes > 0 ->
        max_overlay_heap_bytes

      :error ->
        env_int(:startup_max_overlay_heap_bytes, @default_startup_max_overlay_heap_bytes)
    end
  end

  defp replay_overlay_complete?(stats) when is_map(stats) do
    Map.get(stats, :truncated, false) != true and
      Map.get(stats, :overlayLimitExceeded, false) != true and
      Map.get(stats, :compactionKeyBudgetExceeded, false) != true and
      Map.get(stats, :invalidRecords, 0) == 0 and
      Map.get(stats, :partialRecords, 0) == 0 and
      Map.get(stats, :oversizedRecords, 0) == 0
  end

  defp replay_overlay_complete?(_stats), do: false

  defp overlay_limit_exceeded?(%{max_overlay_heap_bytes: max_bytes} = state, %{
         heapBytes: heap_bytes
       })
       when is_integer(max_bytes) and max_bytes > 0 and is_integer(heap_bytes) do
    heap_bytes > max_bytes or Map.get(state.replay_stats, :overlayLimitExceeded, false)
  end

  defp overlay_limit_exceeded?(state, _overlay_stats) do
    Map.get(state.replay_stats, :overlayLimitExceeded, false)
  end

  defp shard_paths(root) do
    root
    |> Path.join("shard-*.wal")
    |> Path.wildcard()
    |> Enum.sort()
  end

  defp replay_shard_paths(root, checkpoints, opts) do
    paths = shard_paths(root)

    case replay_max_shards(opts) do
      max_shards when is_integer(max_shards) and max_shards > 0 ->
        paths
        |> Enum.sort_by(fn path ->
          shard = shard_index_from_path(path)
          {-replay_shard_pending_bytes(path, checkpoints, shard), shard}
        end)
        |> Enum.take(max_shards)
        |> Enum.sort()

      _unbounded ->
        paths
    end
  end

  defp replay_shard_pending_bytes(path, checkpoints, shard) do
    with {:ok, stat} <- RawFileIO.stat(path),
         file_bytes when is_integer(file_bytes) <- Map.get(stat, :size) do
      checkpointed_bytes = min(Checkpoint.offset(checkpoints, shard), file_bytes)
      max(file_bytes - checkpointed_bytes, 0)
    else
      _error -> 0
    end
  end

  defp replay_checkpoints(root, opts) do
    if Keyword.get(opts, :from_checkpoint, false), do: Checkpoint.load(root), else: %{}
  end

  defp shard_index_from_path(path) do
    path
    |> Path.basename()
    |> case do
      <<"shard-", number::binary-size(4), ".wal">> ->
        case Integer.parse(number) do
          {index, ""} -> index
          _invalid -> -1
        end

      _other ->
        -1
    end
  end

  defp replay_file(path, offset, max_mutations, max_record_bytes) do
    with {:ok, stat} <- RawFileIO.stat(path),
         file_bytes when is_integer(file_bytes) <- Map.get(stat, :size),
         offset <- clamp_offset(offset, file_bytes),
         {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      replay_open_file(file, path, offset, file_bytes, max_mutations, max_record_bytes)
    else
      _error -> {[], empty_replay_stats()}
    end
  end

  defp replay_file_overlay(
         path,
         offset,
         max_mutations,
         max_record_bytes,
         max_overlay_heap_bytes,
         overlay
       ) do
    with {:ok, stat} <- RawFileIO.stat(path),
         file_bytes when is_integer(file_bytes) <- Map.get(stat, :size),
         offset <- clamp_offset(offset, file_bytes),
         {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      replay_open_file_overlay(
        file,
        path,
        offset,
        file_bytes,
        max_mutations,
        max_record_bytes,
        max_overlay_heap_bytes,
        overlay
      )
    else
      _error -> {overlay, empty_replay_stats()}
    end
  end

  defp replay_file_mutations_overlay(
         path,
         offset,
         max_mutations,
         max_record_bytes,
         max_overlay_heap_bytes,
         acc
       ) do
    with {:ok, stat} <- RawFileIO.stat(path),
         file_bytes when is_integer(file_bytes) <- Map.get(stat, :size),
         offset <- clamp_offset(offset, file_bytes),
         {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      replay_open_file_mutations_overlay(
        file,
        path,
        offset,
        file_bytes,
        max_mutations,
        max_record_bytes,
        max_overlay_heap_bytes,
        acc
      )
    else
      _error -> {acc, empty_replay_stats()}
    end
  end

  defp replay_open_file(file, path, offset, file_bytes, max_mutations, max_record_bytes) do
    result =
      case :file.position(file, offset) do
        {:ok, _position} ->
          stats = %{
            shard: shard_index_from_path(path),
            mutations: 0,
            bytes: max(file_bytes - offset, 0),
            fileBytes: file_bytes,
            skippedBytes: offset,
            completeRecordBytes: 0,
            invalidRecords: 0,
            partialRecords: 0,
            oversizedRecords: 0,
            tailBytes: 0,
            truncated: false,
            maxRecordBytes: max_record_bytes
          }

          file
          |> stream_decode_records(<<>>, [], stats, max_mutations, max_record_bytes)
          |> then(fn {mutations, stats} -> {mutations, finalize_file_replay_stats(stats)} end)

        {:error, _reason} ->
          {[], empty_replay_stats()}
      end

    _ = :file.close(file)
    result
  end

  defp replay_open_file_overlay(
         file,
         path,
         offset,
         file_bytes,
         max_mutations,
         max_record_bytes,
         max_overlay_heap_bytes,
         overlay
       ) do
    result =
      case :file.position(file, offset) do
        {:ok, _position} ->
          stats = %{
            shard: shard_index_from_path(path),
            mutations: 0,
            bytes: max(file_bytes - offset, 0),
            fileBytes: file_bytes,
            skippedBytes: offset,
            completeRecordBytes: 0,
            invalidRecords: 0,
            partialRecords: 0,
            oversizedRecords: 0,
            tailBytes: 0,
            truncated: false,
            maxRecordBytes: max_record_bytes,
            maxOverlayHeapBytes: max_overlay_heap_bytes,
            overlayHeapBytes: maybe_overlay_heap_bytes(overlay, max_overlay_heap_bytes),
            overlayLimitExceeded: false
          }

          file
          |> stream_decode_records(
            <<>>,
            overlay,
            stats,
            max_mutations,
            max_record_bytes,
            overlay_replay_reducer(max_overlay_heap_bytes)
          )
          |> then(fn {overlay, stats} -> {overlay, finalize_file_replay_stats(stats)} end)

        {:error, _reason} ->
          {overlay, empty_replay_stats()}
      end

    _ = :file.close(file)
    result
  end

  defp replay_open_file_mutations_overlay(
         file,
         path,
         offset,
         file_bytes,
         max_mutations,
         max_record_bytes,
         max_overlay_heap_bytes,
         acc
       ) do
    result =
      case :file.position(file, offset) do
        {:ok, _position} ->
          stats = %{
            shard: shard_index_from_path(path),
            mutations: 0,
            bytes: max(file_bytes - offset, 0),
            fileBytes: file_bytes,
            skippedBytes: offset,
            completeRecordBytes: 0,
            invalidRecords: 0,
            partialRecords: 0,
            oversizedRecords: 0,
            tailBytes: 0,
            truncated: false,
            maxRecordBytes: max_record_bytes,
            maxOverlayHeapBytes: max_overlay_heap_bytes,
            overlayHeapBytes: maybe_overlay_heap_bytes(acc.overlay, max_overlay_heap_bytes),
            overlayLimitExceeded: false
          }

          file
          |> stream_decode_records(
            <<>>,
            acc,
            stats,
            max_mutations,
            max_record_bytes,
            mutations_overlay_replay_reducer(max_overlay_heap_bytes)
          )
          |> then(fn {acc, stats} -> {acc, finalize_file_replay_stats(stats)} end)

        {:error, _reason} ->
          {acc, empty_replay_stats()}
      end

    _ = :file.close(file)
    result
  end

  defp stream_decode_records(_file, _buffer, mutations, stats, 0, _max_record_bytes) do
    {mutations, %{stats | truncated: stats.bytes - stats.completeRecordBytes > 0}}
  end

  defp stream_decode_records(file, buffer, mutations, stats, remaining, max_record_bytes) do
    stream_decode_records(
      file,
      buffer,
      mutations,
      stats,
      remaining,
      max_record_bytes,
      fn mutation, mutations -> [mutation | mutations] end
    )
  end

  defp stream_decode_records(_file, _buffer, acc, stats, 0, _max_record_bytes, _reducer) do
    {acc, %{stats | truncated: stats.bytes - stats.completeRecordBytes > 0}}
  end

  defp stream_decode_records(file, buffer, acc, stats, remaining, max_record_bytes, reducer) do
    case decode_record_from_buffer(buffer, max_record_bytes) do
      {:ok, mutation, record_bytes, rest} ->
        case reduce_replay_mutation(reducer, mutation, acc) do
          {:cont, acc} ->
            stats =
              stats
              |> Map.update!(:mutations, &(&1 + 1))
              |> Map.update!(:completeRecordBytes, &(&1 + record_bytes))

            stream_decode_records(
              file,
              rest,
              acc,
              stats,
              decrement_replay_remaining(remaining),
              max_record_bytes,
              reducer
            )

          {:halt, acc, stat_updates} ->
            {acc,
             stats
             |> Map.merge(stat_updates)
             |> Map.put(:truncated, true)}
        end

      {:invalid, record_bytes, rest} ->
        stats =
          stats
          |> Map.update!(:invalidRecords, &(&1 + 1))
          |> Map.update!(:completeRecordBytes, &(&1 + record_bytes))

        stream_decode_records(file, rest, acc, stats, remaining, max_record_bytes, reducer)

      {:oversized, _record_bytes} ->
        stats =
          stats
          |> Map.update!(:oversizedRecords, &(&1 + 1))
          |> Map.put(:truncated, true)

        {acc, stats}

      :need_more ->
        case :file.read(file, @replay_chunk_size) do
          {:ok, chunk} ->
            stream_decode_records(
              file,
              buffer <> chunk,
              acc,
              stats,
              remaining,
              max_record_bytes,
              reducer
            )

          :eof ->
            stats =
              if byte_size(buffer) > 0 do
                Map.update!(stats, :partialRecords, &(&1 + 1))
              else
                stats
              end

            {acc, stats}

          {:error, _reason} ->
            stats =
              if byte_size(buffer) > 0 do
                Map.update!(stats, :partialRecords, &(&1 + 1))
              else
                stats
              end

            {acc, stats}
        end
    end
  end

  defp reduce_replay_mutation(reducer, mutation, acc) do
    case reducer.(mutation, acc) do
      {:cont, acc} -> {:cont, acc}
      {:halt, acc, stat_updates} when is_map(stat_updates) -> {:halt, acc, stat_updates}
      acc -> {:cont, acc}
    end
  end

  defp overlay_replay_reducer(max_overlay_heap_bytes) do
    fn mutation, overlay ->
      candidate = Overlay.apply(overlay, mutation)

      if overlay_heap_limit_exceeded?(candidate, max_overlay_heap_bytes) do
        {:halt, overlay, overlay_replay_limit_stats(candidate, max_overlay_heap_bytes)}
      else
        {:cont, candidate}
      end
    end
  end

  defp mutations_overlay_replay_reducer(max_overlay_heap_bytes) do
    fn mutation, %{mutations: mutations, overlay: overlay} = acc ->
      case reserve_compaction_key_budget(acc, mutation) do
        {:halt, acc, stat_updates} ->
          {:halt, acc, stat_updates}

        {:cont, budgeted_acc} ->
          candidate_overlay = Overlay.apply(overlay, mutation)

          if overlay_heap_limit_exceeded?(candidate_overlay, max_overlay_heap_bytes) do
            {:halt, acc, overlay_replay_limit_stats(candidate_overlay, max_overlay_heap_bytes)}
          else
            {:cont,
             %{budgeted_acc | mutations: [mutation | mutations], overlay: candidate_overlay}}
          end
      end
    end
  end

  defp replay_compaction_key_budget(opts) do
    case Keyword.get(opts, :compaction_key_budget) do
      %{max_hours: max_hours, max_cameras: max_cameras} = budget
      when is_integer(max_hours) and max_hours > 0 and is_integer(max_cameras) and max_cameras > 0 ->
        max_delete_hours =
          case Map.get(budget, :max_delete_hours, max_hours) do
            value when is_integer(value) and value > 0 -> value
            _invalid -> max_hours
          end

        %{
          max_hours: max_hours,
          max_delete_hours: max_delete_hours,
          max_cameras: max_cameras,
          hour_keys: MapSet.new(),
          delete_hour_keys: MapSet.new(),
          camera_keys: MapSet.new()
        }

      _disabled ->
        nil
    end
  end

  defp reset_compaction_key_budget(acc, nil), do: acc

  defp reset_compaction_key_budget(acc, budget) when is_map(budget) do
    %{acc | compaction_key_budget: fresh_compaction_key_budget(budget)}
  end

  defp fresh_compaction_key_budget(%{
         max_hours: max_hours,
         max_delete_hours: max_delete_hours,
         max_cameras: max_cameras
       }) do
    %{
      max_hours: max_hours,
      max_delete_hours: max_delete_hours,
      max_cameras: max_cameras,
      hour_keys: MapSet.new(),
      delete_hour_keys: MapSet.new(),
      camera_keys: MapSet.new()
    }
  end

  defp reserve_compaction_key_budget(%{compaction_key_budget: nil} = acc, _mutation),
    do: {:cont, acc}

  defp reserve_compaction_key_budget(%{compaction_key_budget: budget} = acc, mutation) do
    case compaction_budget_key(mutation) do
      {:hour, key} ->
        reserve_compaction_key(acc, budget, :hour_keys, :max_hours, key)

      {:delete_hour, key} ->
        reserve_compaction_key(acc, budget, :delete_hour_keys, :max_delete_hours, key)

      {:camera, key} ->
        reserve_compaction_key(acc, budget, :camera_keys, :max_cameras, key)

      :skip ->
        {:cont, acc}
    end
  end

  defp reserve_compaction_key(acc, budget, set_key, max_key, key) do
    keys = Map.fetch!(budget, set_key)

    cond do
      MapSet.member?(keys, key) ->
        {:cont, acc}

      MapSet.size(keys) >= Map.fetch!(budget, max_key) ->
        {:halt, acc, compaction_key_budget_limit_stats(budget, set_key, key)}

      true ->
        budget = %{budget | set_key => MapSet.put(keys, key)}
        {:cont, %{acc | compaction_key_budget: budget}}
    end
  end

  defp compaction_budget_key(%Mutation{type: :hour_deleted} = mutation) do
    {:delete_hour, {:archive, mutation.volume_id, mutation.camera_name, mutation.hour_key}}
  end

  defp compaction_budget_key(%Mutation{type: type} = mutation)
       when type in @compaction_archive_hour_types do
    {:hour, {:archive, mutation.volume_id, mutation.camera_name, mutation.hour_key}}
  end

  defp compaction_budget_key(%Mutation{type: type} = mutation)
       when type in @compaction_preview_hour_types do
    {:hour, {:preview, mutation.volume_id, mutation.camera_name, mutation.hour_key}}
  end

  defp compaction_budget_key(%Mutation{type: type} = mutation)
       when type in @compaction_timelapse_hour_types do
    {:hour, {:timelapse, mutation.volume_id, mutation.camera_name, mutation.hour_key}}
  end

  defp compaction_budget_key(%Mutation{type: :camera_summary_upsert} = mutation) do
    {:camera, {mutation.volume_id, mutation.camera_name}}
  end

  defp compaction_budget_key(_mutation), do: :skip

  defp overlay_heap_limit_exceeded?(%Overlay{} = overlay, max_overlay_heap_bytes)
       when is_integer(max_overlay_heap_bytes) and max_overlay_heap_bytes > 0 do
    Overlay.heap_bytes(overlay) > max_overlay_heap_bytes
  end

  defp overlay_heap_limit_exceeded?(_overlay, _max_overlay_heap_bytes), do: false

  defp overlay_replay_limit_stats(%Overlay{} = overlay, max_overlay_heap_bytes) do
    stats = Overlay.stats(overlay, top_limit: 3)

    %{
      overlayLimitExceeded: true,
      maxOverlayHeapBytes: max_overlay_heap_bytes,
      rejectedOverlayHeapBytes: stats.heapBytes,
      rejectedOverlayTotalEntries: stats.totalEntries,
      rejectedOverlayAppliedIds: stats.appliedIds,
      rejectedTopHourKeys: stats.topHourKeys,
      rejectedTopCameraKeys: stats.topCameraKeys
    }
  end

  defp compaction_key_budget_limit_stats(budget, set_key, rejected_key) do
    budget
    |> compaction_key_budget_stats()
    |> Map.merge(%{
      compactionKeyBudgetExceeded: true,
      rejectedCompactionKey: rejected_compaction_key(set_key, rejected_key)
    })
  end

  defp put_compaction_key_budget_stats(stats, nil), do: stats

  defp put_compaction_key_budget_stats(stats, budget) do
    budget_stats = compaction_key_budget_stats(budget)

    stats
    |> Map.merge(Map.drop(budget_stats, [:compactionKeyBudgetExceeded, :rejectedCompactionKey]))
    |> Map.update(
      :compactionKeyBudgetExceeded,
      budget_stats.compactionKeyBudgetExceeded,
      &(&1 or budget_stats.compactionKeyBudgetExceeded)
    )
    |> Map.put_new(:rejectedCompactionKey, budget_stats.rejectedCompactionKey)
  end

  defp compaction_key_budget_stats(nil) do
    %{
      compactionKeyBudgetExceeded: false,
      compactionHourKeys: 0,
      maxCompactionHourKeys: 0,
      compactionDeleteHourKeys: 0,
      maxCompactionDeleteHourKeys: 0,
      compactionCameraKeys: 0,
      maxCompactionCameraKeys: 0,
      rejectedCompactionKey: nil
    }
  end

  defp compaction_key_budget_stats(budget) do
    %{
      compactionKeyBudgetExceeded: false,
      compactionHourKeys: MapSet.size(Map.fetch!(budget, :hour_keys)),
      maxCompactionHourKeys: Map.fetch!(budget, :max_hours),
      compactionDeleteHourKeys: MapSet.size(Map.fetch!(budget, :delete_hour_keys)),
      maxCompactionDeleteHourKeys: Map.fetch!(budget, :max_delete_hours),
      compactionCameraKeys: MapSet.size(Map.fetch!(budget, :camera_keys)),
      maxCompactionCameraKeys: Map.fetch!(budget, :max_cameras),
      rejectedCompactionKey: nil
    }
  end

  defp rejected_compaction_key(:hour_keys, {namespace, volume_id, camera_name, hour_key}) do
    %{
      kind: :hour,
      namespace: namespace,
      volumeId: volume_id,
      cameraName: camera_name,
      hourKey: hour_key
    }
  end

  defp rejected_compaction_key(:delete_hour_keys, {namespace, volume_id, camera_name, hour_key}) do
    %{
      kind: :delete_hour,
      namespace: namespace,
      volumeId: volume_id,
      cameraName: camera_name,
      hourKey: hour_key
    }
  end

  defp rejected_compaction_key(:camera_keys, {volume_id, camera_name}) do
    %{kind: :camera, volumeId: volume_id, cameraName: camera_name}
  end

  defp decode_record_from_buffer(<<size::32, _rest::binary>>, max_record_bytes)
       when max_record_bytes > 0 and 4 + size > max_record_bytes do
    {:oversized, 4 + size}
  end

  defp decode_record_from_buffer(<<size::32, rest::binary>>, _max_record_bytes)
       when byte_size(rest) >= size do
    <<payload::binary-size(size), tail::binary>> = rest
    record_bytes = 4 + size

    case decode_payload(payload) do
      {:ok, mutation} -> {:ok, mutation, record_bytes, tail}
      :error -> {:invalid, record_bytes, tail}
    end
  end

  defp decode_record_from_buffer(_buffer, _max_record_bytes), do: :need_more

  defp finalize_file_replay_stats(stats) do
    tail_bytes = max(stats.bytes - stats.completeRecordBytes, 0)
    %{stats | tailBytes: tail_bytes, truncated: stats.truncated or tail_bytes > 0}
  end

  defp replay_max_mutations(opts) do
    case Keyword.get(opts, :max_mutations) do
      value when is_integer(value) and value >= 0 -> value
      _unbounded -> nil
    end
  end

  defp replay_max_shards(opts) do
    case Keyword.get(opts, :max_shards) do
      value when is_integer(value) and value > 0 -> value
      _unbounded -> nil
    end
  end

  defp replay_max_record_bytes(opts) do
    default =
      env_int(:max_replay_record_bytes, env_int(:max_record_bytes, @default_max_record_bytes))

    opts
    |> Keyword.get(:max_replay_record_bytes, Keyword.get(opts, :max_record_bytes, default))
    |> normalize_int(default)
  end

  defp replay_max_overlay_heap_bytes(opts) do
    default = env_int(:max_overlay_heap_bytes, @default_max_overlay_heap_bytes)

    opts
    |> Keyword.get(:max_overlay_heap_bytes, default)
    |> normalize_int(default)
  end

  defp put_overlay_replay_stats(stats, %Overlay{} = overlay, max_overlay_heap_bytes) do
    overlay_stats =
      Overlay.stats(overlay,
        include_heap?: overlay_heap_budget_enabled?(max_overlay_heap_bytes)
      )

    stats
    |> Map.put(:overlayHeapBytes, overlay_stats.heapBytes)
    |> Map.put(:overlayTotalEntries, overlay_stats.totalEntries)
    |> Map.put(:overlayAppliedIds, overlay_stats.appliedIds)
    |> Map.put(:maxOverlayHeapBytes, max_overlay_heap_bytes)
    |> Map.put(
      :overlayLimitExceeded,
      Map.get(stats, :overlayLimitExceeded, false) or
        overlay_heap_limit_exceeded?(overlay, max_overlay_heap_bytes)
    )
  end

  defp maybe_overlay_heap_bytes(%Overlay{} = overlay, max_overlay_heap_bytes) do
    if overlay_heap_budget_enabled?(max_overlay_heap_bytes),
      do: Overlay.heap_bytes(overlay),
      else: 0
  end

  defp replay_remaining(nil, _file_stats), do: nil

  defp replay_remaining(remaining, %{mutations: mutations})
       when is_integer(remaining) and is_integer(mutations) do
    max(remaining - mutations, 0)
  end

  defp decrement_replay_remaining(nil), do: nil
  defp decrement_replay_remaining(remaining) when is_integer(remaining), do: max(remaining - 1, 0)

  defp decode_payload(payload) do
    case :erlang.binary_to_term(payload, [:safe]) do
      %{version: 1, mutation: mutation} -> Mutation.normalize(mutation)
      _other -> :error
    end
  rescue
    _error -> :error
  end

  defp clamp_offset(offset, file_bytes) when is_integer(offset) and offset > 0,
    do: min(offset, file_bytes)

  defp clamp_offset(_offset, _file_bytes), do: 0

  defp empty_replay_stats do
    %{
      shard: nil,
      mutations: 0,
      bytes: 0,
      fileBytes: 0,
      skippedBytes: 0,
      completeRecordBytes: 0,
      invalidRecords: 0,
      partialRecords: 0,
      oversizedRecords: 0,
      tailBytes: 0,
      truncated: false,
      maxRecordBytes: 0,
      overlayHeapBytes: 0,
      overlayTotalEntries: 0,
      overlayAppliedIds: 0,
      maxOverlayHeapBytes: 0,
      overlayLimitExceeded: false,
      rejectedOverlayHeapBytes: 0,
      rejectedOverlayTotalEntries: 0,
      rejectedOverlayAppliedIds: 0,
      rejectedTopHourKeys: [],
      rejectedTopCameraKeys: [],
      compactionKeyBudgetExceeded: false,
      compactionHourKeys: 0,
      maxCompactionHourKeys: 0,
      compactionDeleteHourKeys: 0,
      maxCompactionDeleteHourKeys: 0,
      compactionCameraKeys: 0,
      maxCompactionCameraKeys: 0,
      rejectedCompactionKey: nil,
      checkpointedShards: 0,
      replayMicros: 0,
      files: 0,
      shards: []
    }
  end

  defp merge_replay_stats(left, right) do
    %{
      shard: nil,
      mutations: left.mutations + right.mutations,
      bytes: left.bytes + right.bytes,
      fileBytes: left.fileBytes + right.fileBytes,
      skippedBytes: left.skippedBytes + right.skippedBytes,
      completeRecordBytes: left.completeRecordBytes + right.completeRecordBytes,
      invalidRecords: left.invalidRecords + right.invalidRecords,
      partialRecords: left.partialRecords + right.partialRecords,
      oversizedRecords:
        Map.get(left, :oversizedRecords, 0) + Map.get(right, :oversizedRecords, 0),
      tailBytes: Map.get(left, :tailBytes, 0) + Map.get(right, :tailBytes, 0),
      truncated: Map.get(left, :truncated, false) or Map.get(right, :truncated, false),
      maxRecordBytes: max(Map.get(left, :maxRecordBytes, 0), Map.get(right, :maxRecordBytes, 0)),
      overlayHeapBytes:
        max(Map.get(left, :overlayHeapBytes, 0), Map.get(right, :overlayHeapBytes, 0)),
      overlayTotalEntries:
        max(Map.get(left, :overlayTotalEntries, 0), Map.get(right, :overlayTotalEntries, 0)),
      overlayAppliedIds:
        max(Map.get(left, :overlayAppliedIds, 0), Map.get(right, :overlayAppliedIds, 0)),
      maxOverlayHeapBytes:
        max(Map.get(left, :maxOverlayHeapBytes, 0), Map.get(right, :maxOverlayHeapBytes, 0)),
      overlayLimitExceeded:
        Map.get(left, :overlayLimitExceeded, false) or
          Map.get(right, :overlayLimitExceeded, false),
      rejectedOverlayHeapBytes:
        max(
          Map.get(left, :rejectedOverlayHeapBytes, 0),
          Map.get(right, :rejectedOverlayHeapBytes, 0)
        ),
      rejectedOverlayTotalEntries:
        max(
          Map.get(left, :rejectedOverlayTotalEntries, 0),
          Map.get(right, :rejectedOverlayTotalEntries, 0)
        ),
      rejectedOverlayAppliedIds:
        max(
          Map.get(left, :rejectedOverlayAppliedIds, 0),
          Map.get(right, :rejectedOverlayAppliedIds, 0)
        ),
      rejectedTopHourKeys:
        if(Map.get(right, :rejectedTopHourKeys, []) == [],
          do: Map.get(left, :rejectedTopHourKeys, []),
          else: Map.get(right, :rejectedTopHourKeys, [])
        ),
      rejectedTopCameraKeys:
        if(Map.get(right, :rejectedTopCameraKeys, []) == [],
          do: Map.get(left, :rejectedTopCameraKeys, []),
          else: Map.get(right, :rejectedTopCameraKeys, [])
        ),
      compactionKeyBudgetExceeded:
        Map.get(left, :compactionKeyBudgetExceeded, false) or
          Map.get(right, :compactionKeyBudgetExceeded, false),
      compactionHourKeys:
        max(Map.get(left, :compactionHourKeys, 0), Map.get(right, :compactionHourKeys, 0)),
      maxCompactionHourKeys:
        max(Map.get(left, :maxCompactionHourKeys, 0), Map.get(right, :maxCompactionHourKeys, 0)),
      compactionDeleteHourKeys:
        max(
          Map.get(left, :compactionDeleteHourKeys, 0),
          Map.get(right, :compactionDeleteHourKeys, 0)
        ),
      maxCompactionDeleteHourKeys:
        max(
          Map.get(left, :maxCompactionDeleteHourKeys, 0),
          Map.get(right, :maxCompactionDeleteHourKeys, 0)
        ),
      compactionCameraKeys:
        max(Map.get(left, :compactionCameraKeys, 0), Map.get(right, :compactionCameraKeys, 0)),
      maxCompactionCameraKeys:
        max(
          Map.get(left, :maxCompactionCameraKeys, 0),
          Map.get(right, :maxCompactionCameraKeys, 0)
        ),
      rejectedCompactionKey:
        Map.get(left, :rejectedCompactionKey) || Map.get(right, :rejectedCompactionKey),
      checkpointedShards: 0,
      replayMicros: 0,
      files: 0,
      shards: []
    }
  end
end
