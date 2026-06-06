defmodule SesameDvr.Retention.IndexMutationQueue do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache

  @flush_delay_ms 30_000
  @force_flush_ms 60_000
  @retry_delay_ms 5_000
  @default_shard_count 64
  # Retention mutations are deliberately low-priority and bursty: a shard can
  # coalesce a large delete/upsert batch, flush it, then sit idle for minutes.
  # Keep the post-flush threshold low and hibernate empty shards so old batch
  # heaps do not stay resident across all 64 retention writers.
  @heap_shrink_threshold_bytes 4 * 1024 * 1024

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def pid, do: Process.whereis(__MODULE__)

  def enqueue(changes) when is_map(changes), do: enqueue(Map.values(changes))

  def enqueue(changes) when is_list(changes) do
    mutations = Enum.flat_map(changes, &split_change/1)

    case pid() do
      nil ->
        {:error, :not_running}

      _pid ->
        mutations
        |> Enum.group_by(&mutation_shard_index(&1, shard_count()))
        |> Enum.each(fn {shard_index, shard_mutations} ->
          cast_shard(shard_index, {:enqueue, shard_mutations})
        end)

        :ok
    end
  end

  def flush(timeout_or_opts \\ 60_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    flush(timeout, opts)
  end

  def flush(timeout) do
    flush(timeout, [])
  end

  def flush(timeout, opts) when is_list(opts) do
    source = Keyword.get(opts, :source, :retention_index_queue_flush)

    case running_shards() do
      [] ->
        flush_materializers(timeout, opts)

      shards ->
        shards
        |> call_shards(:flush, timeout, &shard_flush_fallback/2, source)
        |> Enum.find(fn
          :ok -> false
          {:error, _reason} -> true
          _other -> true
        end)
        |> case do
          nil -> flush_materializers(timeout, opts)
          {:error, _reason} = error -> error
          other -> {:error, other}
        end
    end
  end

  def stats(timeout_or_opts \\ 5_000)

  def stats(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 5_000)
    include_shards? = Keyword.get(opts, :include_shards, true)
    source = Keyword.get(opts, :source, :retention_index_queue_stats)

    case running_shards() do
      [] ->
        %{running: false, pending: 0}

      shards ->
        shards
        |> call_shards(:stats, timeout, &shard_stats_fallback/2, source)
        |> aggregate_stats(include_shards?)
    end
  end

  def stats(timeout), do: stats(timeout: timeout)

  defp flush_materializers(timeout, opts) do
    _ = timeout
    _ = opts
    :ok
  end

  def retention_writer_id_for(%Volume{} = volume, camera) when is_binary(camera) do
    shard_index = mutation_shard_index(%{volume: volume, camera: camera}, shard_count())
    retention_writer_id(volume, shard_index)
  end

  @impl true
  def init(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    shard_count = option_int(opts, :shard_count, shard_count(), 1)
    Process.flag(:trap_exit, shard_index == 0)

    {:ok,
     %{
       shard_index: shard_index,
       shard_count: shard_count,
       auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count),
       mutations: %{},
       timer_ref: nil,
       dirty_since_ms: nil,
       flush_delay_ms:
         option_int(
           opts,
           :flush_delay_ms,
           Application.get_env(:sesame_dvr, :retention_index_mutation_flush_ms, @flush_delay_ms),
           0
         ),
       force_flush_ms:
         option_int(
           opts,
           :force_flush_ms,
           Application.get_env(
             :sesame_dvr,
             :retention_index_mutation_force_flush_ms,
             @force_flush_ms
           ),
           0
         ),
       retry_delay_ms: option_int(opts, :retry_delay_ms, @retry_delay_ms, 0),
       flushes: 0,
       last_flush_ms: 0,
       max_flush_ms: 0,
       flush_ms_total: 0,
       failures: 0,
       applied_mutations: 0,
       camera_materializer_enqueues: 0,
       upserted_hours: 0,
       added_hours: 0,
       updated_hours: 0,
       deleted_hours: 0
     }}
  end

  @impl true
  def terminate(_reason, state) do
    _ = flush_mutations(state)
    :ok
  end

  @impl true
  def handle_cast({:enqueue, []}, state), do: {:noreply, state}

  def handle_cast({:enqueue, mutations}, state) when is_list(mutations) do
    state =
      state
      |> merge_mutations(mutations)
      |> schedule_flush(state.flush_delay_ms)

    {:noreply, state}
  end

  @impl true
  def handle_call(:flush, _from, state) do
    state = cancel_timer(state)

    case flush_mutations(state) do
      {:ok, state} ->
        reply_after_flush(:ok, state)

      {{:error, _reason} = error, state} ->
        {:reply, error,
         schedule_retry(%{state | failures: state.failures + 1}, state.retry_delay_ms)}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       running: true,
       shardIndex: state.shard_index,
       shardCount: state.shard_count,
       pending: map_size(state.mutations),
       flushes: state.flushes,
       failures: state.failures,
       appliedMutations: state.applied_mutations,
       cameraMaterializerEnqueues: state.camera_materializer_enqueues,
       upsertedHours: state.upserted_hours,
       addedHours: state.added_hours,
       updatedHours: state.updated_hours,
       deletedHours: state.deleted_hours,
       netHoursDelta: state.added_hours - state.deleted_hours,
       flushDelayMs: state.flush_delay_ms,
       forceFlushMs: state.force_flush_ms,
       lastFlushMs: state.last_flush_ms,
       maxFlushMs: state.max_flush_ms,
       flushMsTotal: state.flush_ms_total
     }, state}
  end

  @impl true
  def handle_info(:flush_mutations, state) do
    state = %{state | timer_ref: nil}

    case flush_mutations(state) do
      {:ok, state} ->
        noreply_after_flush(state)

      {{:error, reason}, state} ->
        Logger.warning(
          "retention index mutation queue failed to flush shard=#{state.shard_index} reason=#{inspect(reason)} pending=#{map_size(state.mutations)}"
        )

        {:noreply,
         state
         |> Map.update!(:failures, &(&1 + 1))
         |> schedule_retry(state.retry_delay_ms)}
    end
  end

  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
    {:noreply, maybe_restart_auxiliary_shard(state, pid, reason)}
  end

  def handle_info({:EXIT, _port, :normal}, state), do: {:noreply, state}

  defp reply_after_flush(reply, state) do
    state = after_flush(state)

    if map_size(state.mutations) == 0 do
      {:reply, reply, state, :hibernate}
    else
      {:reply, reply, state}
    end
  end

  defp noreply_after_flush(state) do
    state = after_flush(state)

    if map_size(state.mutations) == 0 do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  defp after_flush(state) do
    maybe_shrink_heap()
    state
  end

  defp split_change(%{volume: %Volume{} = volume, deletes_by_camera: deletes, upserts: upserts}) do
    delete_mutations =
      deletes
      |> normalize_deletes_by_camera()
      |> Enum.map(fn {camera, hour_keys} ->
        %{
          volume: volume,
          camera: camera,
          delete_hours: hour_keys,
          upserts: []
        }
      end)

    upsert_mutations =
      upserts
      |> normalize_upserts()
      |> Enum.group_by(& &1.camera)
      |> Enum.map(fn {camera, camera_upserts} ->
        %{
          volume: volume,
          camera: camera,
          delete_hours: MapSet.new(),
          upserts: camera_upserts
        }
      end)

    delete_mutations ++ upsert_mutations
  end

  defp split_change(_other), do: []

  defp normalize_deletes_by_camera(deletes) when is_map(deletes) do
    deletes
    |> Enum.flat_map(fn
      {camera, hour_keys} when is_binary(camera) ->
        hour_keys =
          hour_keys
          |> normalize_hour_keys()
          |> Enum.filter(&is_binary/1)
          |> MapSet.new()

        if MapSet.size(hour_keys) == 0, do: [], else: [{camera, hour_keys}]

      _other ->
        []
    end)
  end

  defp normalize_deletes_by_camera(_deletes), do: []

  defp normalize_upserts(upserts) when is_map(upserts),
    do: upserts |> Map.values() |> normalize_upserts()

  defp normalize_upserts(upserts) when is_list(upserts) do
    Enum.flat_map(upserts, fn
      %{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index} = update
      when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and
             is_map(hour_index) ->
        [update]

      _other ->
        []
    end)
  end

  defp normalize_upserts(_upserts), do: []

  defp normalize_hour_keys(%MapSet{} = hour_keys), do: MapSet.to_list(hour_keys)
  defp normalize_hour_keys(hour_keys) when is_list(hour_keys), do: hour_keys
  defp normalize_hour_keys(hour_key) when is_binary(hour_key), do: [hour_key]
  defp normalize_hour_keys(_hour_keys), do: []

  defp merge_mutations(state, mutations) do
    Map.update!(state, :mutations, fn existing ->
      Enum.reduce(mutations, existing, fn mutation, acc ->
        Map.update(acc, mutation_key(mutation), mutation, &merge_camera_mutation(&1, mutation))
      end)
    end)
  end

  defp merge_camera_mutation(left, right) do
    %{
      left
      | delete_hours: MapSet.union(left.delete_hours, right.delete_hours),
        upserts: coalesce_upserts(left.upserts ++ right.upserts)
    }
  end

  defp coalesce_upserts(upserts) do
    upserts
    |> Enum.reduce(%{}, fn upsert, acc ->
      Map.put(acc, {upsert.camera, upsert.hour_key, upsert.hour_path}, upsert)
    end)
    |> Map.values()
  end

  defp mutation_key(%{volume: %Volume{} = volume, camera: camera}) do
    {volume.id, volume.root, camera}
  end

  defp flush_mutations(%{mutations: mutations} = state) when map_size(mutations) == 0 do
    {:ok, state}
  end

  defp flush_mutations(%{mutations: mutations} = state) do
    started_ms = System.monotonic_time(:millisecond)
    mutations = mutations |> Map.values() |> Enum.sort_by(&mutation_key/1)

    case apply_mutations(mutations, state) do
      {:ok, diagnostics} ->
        {:ok,
         state
         |> record_flush_duration(started_ms)
         |> apply_diagnostics(diagnostics)
         |> Map.merge(%{mutations: %{}, dirty_since_ms: nil, flushes: state.flushes + 1})}

      {:error, _reason} = error ->
        {error, record_flush_duration(state, started_ms)}
    end
  end

  defp record_flush_duration(state, started_ms) when is_integer(started_ms) do
    elapsed_ms = max(System.monotonic_time(:millisecond) - started_ms, 0)

    state
    |> Map.put(:last_flush_ms, elapsed_ms)
    |> Map.update!(:max_flush_ms, &max(&1, elapsed_ms))
    |> Map.update!(:flush_ms_total, &(&1 + elapsed_ms))
  end

  defp apply_mutations(mutations, state) do
    Enum.reduce_while(mutations, {:ok, empty_diagnostics()}, fn mutation, {:ok, diagnostics} ->
      case apply_mutation(mutation, state) do
        {:ok, mutation_diagnostics} ->
          {:cont, {:ok, merge_diagnostics(diagnostics, mutation_diagnostics)}}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp apply_mutation(%{volume: %Volume{} = volume} = mutation, state) do
    DiskIoScheduler.run(
      :retention_index,
      volume,
      fn -> do_apply_mutation(mutation, state) end,
      metrics: &mutation_metrics/1
    )
  end

  defp do_apply_mutation(%{volume: %Volume{} = volume} = mutation, state) do
    writer_id = retention_writer_id(volume, state.shard_index)

    # Retention writes through its own shard writer. Tombstones are merged by the
    # read path, so retention never rewrites the ingest writer's hot index file.
    hour_opts = [
      hour_index_writer_id: writer_id,
      compression_level: 0,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      io_lane: :retention_index,
      io_volume: volume,
      validate_loaded_segments: false
    ]

    with :ok <- tombstone_deleted_segments(mutation.upserts, hour_opts),
         :ok <- cache_latest_hour_states(volume, mutation.upserts, hour_opts),
         :ok <-
           cache_deleted_hour_states(volume, mutation.camera, mutation.delete_hours, hour_opts) do
      {:ok,
       %{
         applied_mutations: 1,
         camera_materializer_enqueues: 1,
         upserted_hours: length(mutation.upserts),
         added_hours: 0,
         updated_hours: 0,
         deleted_hours: MapSet.size(mutation.delete_hours)
       }}
    end
  end

  defp empty_diagnostics do
    %{
      applied_mutations: 0,
      camera_materializer_enqueues: 0,
      upserted_hours: 0,
      added_hours: 0,
      updated_hours: 0,
      deleted_hours: 0
    }
  end

  defp merge_diagnostics(left, right) do
    %{
      applied_mutations:
        Map.get(left, :applied_mutations, 0) + Map.get(right, :applied_mutations, 0),
      camera_materializer_enqueues:
        Map.get(left, :camera_materializer_enqueues, 0) +
          Map.get(right, :camera_materializer_enqueues, 0),
      upserted_hours: Map.get(left, :upserted_hours, 0) + Map.get(right, :upserted_hours, 0),
      added_hours: Map.get(left, :added_hours, 0) + Map.get(right, :added_hours, 0),
      updated_hours: Map.get(left, :updated_hours, 0) + Map.get(right, :updated_hours, 0),
      deleted_hours: Map.get(left, :deleted_hours, 0) + Map.get(right, :deleted_hours, 0)
    }
  end

  defp mutation_metrics({:ok, diagnostics}) when is_map(diagnostics) do
    %{
      files: Map.get(diagnostics, :upserted_hours, 0) + Map.get(diagnostics, :deleted_hours, 0),
      ops:
        Map.get(diagnostics, :applied_mutations, 0) +
          Map.get(diagnostics, :upserted_hours, 0) + Map.get(diagnostics, :deleted_hours, 0)
    }
  end

  defp mutation_metrics(_result), do: %{}

  defp apply_diagnostics(state, diagnostics) do
    state
    |> Map.update!(:applied_mutations, &(&1 + Map.get(diagnostics, :applied_mutations, 0)))
    |> Map.update!(
      :camera_materializer_enqueues,
      &(&1 + Map.get(diagnostics, :camera_materializer_enqueues, 0))
    )
    |> Map.update!(:upserted_hours, &(&1 + Map.get(diagnostics, :upserted_hours, 0)))
    |> Map.update!(:added_hours, &(&1 + Map.get(diagnostics, :added_hours, 0)))
    |> Map.update!(:updated_hours, &(&1 + Map.get(diagnostics, :updated_hours, 0)))
    |> Map.update!(:deleted_hours, &(&1 + Map.get(diagnostics, :deleted_hours, 0)))
  end

  defp tombstone_deleted_segments(upserts, opts) when is_list(upserts) do
    Enum.reduce_while(upserts, :ok, fn update, :ok ->
      deleted_filenames =
        update
        |> Map.get(:deleted_filenames, [])
        |> List.wrap()
        |> Enum.filter(&is_binary/1)

      case HourIndex.tombstone_segments(
             update.camera,
             update.hour_key,
             update.hour_path,
             deleted_filenames,
             opts
           ) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp cache_latest_hour_states(%Volume{id: volume_id}, upserts, opts) when is_list(upserts) do
    Enum.each(upserts, fn
      %{camera: camera, hour_key: hour_key, hour_path: hour_path, hour_index: hour_index} = update
      when is_binary(volume_id) and is_binary(hour_path) and is_map(hour_index) ->
        case latest_hour_index_after_tombstone(
               volume_id,
               camera,
               hour_key,
               hour_path,
               update,
               opts
             ) do
          {:ok, hour_index} ->
            HourIndexCache.put_latest(
              volume_id,
              hour_path,
              hour_index,
              cache_update_opts(opts, update)
            )

          :skip ->
            :ok
        end

      _other ->
        :ok
    end)

    :ok
  end

  defp latest_hour_index_after_tombstone(volume_id, camera, hour_key, hour_path, update, opts) do
    deleted_filenames =
      update
      |> Map.get(:deleted_filenames, [])
      |> List.wrap()
      |> Enum.filter(&is_binary/1)

    case {HourIndexCache.latest_state(volume_id, hour_path, opts), deleted_filenames} do
      {:deleted, _deleted_filenames} ->
        :skip

      {{:present, latest_hour_index}, []} ->
        {:ok, latest_hour_index}

      {{:present, %{segments: segments} = latest_hour_index}, deleted_filenames}
      when is_list(segments) ->
        case HourIndex.delete_segments_from_index(
               camera,
               hour_key,
               hour_path,
               latest_hour_index,
               deleted_filenames,
               Keyword.put(opts, :write, false)
             ) do
          {:ok, hour_index} -> {:ok, hour_index}
          _error -> {:ok, Map.fetch!(update, :hour_index)}
        end

      {{:present, _summary_only_hour_index}, deleted_filenames} ->
        if deleted_filenames == [] do
          {:ok, Map.fetch!(update, :hour_index)}
        else
          latest_hour_index_after_tombstone_from_disk(
            hour_path,
            opts,
            Map.fetch!(update, :hour_index)
          )
        end

      {:miss, _deleted_filenames} ->
        latest_hour_index_after_tombstone_from_update(camera, hour_key, hour_path, update, opts)
    end
  end

  defp latest_hour_index_after_tombstone_from_update(camera, hour_key, hour_path, update, opts) do
    hour_index = Map.fetch!(update, :hour_index)

    deleted_filenames =
      update
      |> Map.get(:deleted_filenames, [])
      |> List.wrap()
      |> Enum.filter(&is_binary/1)

    cond do
      deleted_filenames == [] ->
        {:ok, hour_index}

      is_list(Map.get(hour_index, :segments)) ->
        case HourIndex.delete_segments_from_index(
               camera,
               hour_key,
               hour_path,
               hour_index,
               deleted_filenames,
               Keyword.put(opts, :write, false)
             ) do
          {:ok, hour_index} -> {:ok, hour_index}
          _error -> {:ok, hour_index}
        end

      true ->
        latest_hour_index_after_tombstone_from_disk(hour_path, opts, hour_index)
    end
  end

  defp latest_hour_index_after_tombstone_from_disk(hour_path, opts, fallback) do
    case HourIndex.load_summary(hour_path, opts) do
      {:ok, hour_index} -> {:ok, hour_index}
      :error -> {:ok, fallback}
    end
  end

  defp cache_deleted_hour_states(%Volume{} = volume, camera, hour_keys, opts)
       when is_binary(camera) do
    camera_path = ArchiveStorage.camera_path(volume, camera)

    hour_keys
    |> MapSet.to_list()
    |> Enum.each(fn hour_key ->
      case hour_path_for_deleted_key(camera_path, hour_key) do
        {:ok, hour_path} ->
          HourIndexCache.mark_latest_deleted(
            volume.id,
            hour_path,
            Keyword.merge(opts, camera: camera, hour_key: hour_key)
          )

        _error ->
          :ok
      end
    end)

    :ok
  end

  defp cache_deleted_hour_states(_volume, _camera, _hour_keys, _opts), do: :ok

  defp cache_update_opts(opts, %{skip_volume_index?: true}),
    do: Keyword.put(opts, :skip_volume_index, true)

  defp cache_update_opts(opts, _update), do: opts

  defp hour_path_for_deleted_key(camera_path, hour_key)
       when is_binary(camera_path) and is_binary(hour_key) do
    case StorageLayout.hour_dir_for_key(camera_path, hour_key) do
      {:ok, %{path: hour_path}} ->
        {:ok, hour_path}

      :error ->
        if StorageLayout.valid_hour_key?(hour_key) do
          {:ok, Path.join([camera_path | String.split(hour_key, "/", trim: true)])}
        else
          :error
        end
    end
  end

  defp hour_path_for_deleted_key(_camera_path, _hour_key), do: :error

  defp retention_writer_id(volume, shard_index) do
    "#{HourIndex.writer_id_for_volume(volume)}-retention-shard-#{shard_index}"
  end

  defp schedule_retry(state, delay_ms), do: schedule_flush(state, delay_ms, force_window?: false)

  defp schedule_flush(state, delay_ms, opts \\ [])

  defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
    now_ms = System.monotonic_time(:millisecond)
    dirty_since_ms = state.dirty_since_ms || now_ms

    delay_ms =
      delay_ms
      |> normalize_int(state.flush_delay_ms, 0)
      |> flush_delay_with_force_window(
        now_ms,
        dirty_since_ms,
        state.force_flush_ms,
        Keyword.get(opts, :force_window?, true)
      )
      |> stagger_flush_delay_ms(state, now_ms, dirty_since_ms, opts)

    %{
      state
      | dirty_since_ms: dirty_since_ms,
        timer_ref: Process.send_after(self(), :flush_mutations, delay_ms)
    }
  end

  defp schedule_flush(state, _delay_ms, _opts), do: state

  defp stagger_flush_delay_ms(delay_ms, state, now_ms, dirty_since_ms, opts)
       when is_integer(delay_ms) and delay_ms > 0 do
    if Keyword.get(opts, :force_window?, true) do
      # Retention scheduler ticks are intentionally batched. If many shards
      # receive work in the same tick, waking them all after the same 30 seconds
      # recreates a metadata I/O burst; spread shard flushes across the same
      # delay window while still keeping the queue low priority to ingest.
      offset_window =
        delay_ms
        |> min(force_window_remaining_ms(state.force_flush_ms, now_ms, dirty_since_ms))
        |> max(0)

      delay_ms + div(offset_window * max(state.shard_index, 0), max(state.shard_count, 1))
    else
      delay_ms
    end
  end

  defp stagger_flush_delay_ms(delay_ms, _state, _now_ms, _dirty_since_ms, _opts),
    do: delay_ms

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true)
       when not is_integer(force_ms) or force_ms <= 0,
       do: delay_ms

  defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, _force_ms, false),
    do: delay_ms

  defp flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
    force_delay_ms = max(dirty_since_ms + force_ms - now_ms, 0)
    min(delay_ms, force_delay_ms)
  end

  defp force_window_remaining_ms(force_ms, now_ms, dirty_since_ms)
       when is_integer(force_ms) and force_ms > 0 do
    max(dirty_since_ms + force_ms - now_ms, 0)
  end

  defp force_window_remaining_ms(_force_ms, _now_ms, _dirty_since_ms), do: :infinity

  defp cancel_timer(%{timer_ref: nil} = state), do: state

  defp cancel_timer(%{timer_ref: timer_ref} = state) do
    _ = Process.cancel_timer(timer_ref)
    %{state | timer_ref: nil}
  end

  defp running_shards do
    0..(shard_count() - 1)
    |> Enum.map(fn index -> {index, Process.whereis(shard_name(index))} end)
    |> Enum.filter(fn {_index, pid} -> is_pid(pid) end)
  end

  defp call_shards(shards, message, timeout, fallback_fun, source) do
    task_timeout = normalize_int(timeout, 5_000, 1) + 100

    shards
    |> Task.async_stream(
      fn {index, pid} ->
        safe_call(index, pid, message, timeout, fallback_fun.(index, pid), source)
      end,
      max_concurrency: max(length(shards), 1),
      timeout: task_timeout,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, _reason} -> {:error, :timeout}
    end)
  end

  defp aggregate_stats(shard_stats, include_shards?) do
    stats = Enum.map(shard_stats, &normalize_shard_stats/1)

    aggregate =
      %{
        pending: sum_stats(stats, :pending),
        running: Enum.any?(stats, &Map.get(&1, :running, false)),
        flushes: sum_stats(stats, :flushes),
        failures: sum_stats(stats, :failures),
        appliedMutations: sum_stats(stats, :appliedMutations),
        cameraMaterializerEnqueues: sum_stats(stats, :cameraMaterializerEnqueues),
        upsertedHours: sum_stats(stats, :upsertedHours),
        addedHours: sum_stats(stats, :addedHours),
        updatedHours: sum_stats(stats, :updatedHours),
        deletedHours: sum_stats(stats, :deletedHours),
        netHoursDelta: sum_stats(stats, :netHoursDelta),
        shardCount: length(stats),
        flushDelayMs: max_stats(stats, :flushDelayMs),
        forceFlushMs: max_stats(stats, :forceFlushMs),
        lastFlushMs: max_stats(stats, :lastFlushMs),
        maxFlushMs: max_stats(stats, :maxFlushMs),
        flushMsTotal: sum_stats(stats, :flushMsTotal)
      }
      |> maybe_put_shard_stats(stats, include_shards?)

    case Enum.find(stats, &Map.has_key?(&1, :error)) do
      nil -> aggregate
      error_stats -> Map.put(aggregate, :error, Map.get(error_stats, :error))
    end
  end

  defp maybe_put_shard_stats(aggregate, stats, true), do: Map.put(aggregate, :shards, stats)
  defp maybe_put_shard_stats(aggregate, _stats, false), do: aggregate

  defp normalize_shard_stats(%{} = stats), do: stats
  defp normalize_shard_stats(:ok), do: %{pending: 0, running: true}
  defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}

  defp sum_stats(stats, key) do
    Enum.reduce(stats, 0, fn stat, acc -> acc + int_stat(stat, key) end)
  end

  defp max_stats(stats, key) do
    stats
    |> Enum.map(&int_stat(&1, key))
    |> Enum.max(fn -> 0 end)
  end

  defp int_stat(stat, key) when is_map(stat) do
    case Map.get(stat, key, 0) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp int_stat(_stat, _key), do: 0

  defp shard_stats_fallback(index, pid) do
    %{
      shardIndex: index,
      pending: 0,
      running: is_pid(pid) and Process.alive?(pid),
      error: :timeout,
      mailboxPending: process_info_value(pid, :message_queue_len, 0),
      memory: process_info_value(pid, :memory, 0)
    }
  end

  defp shard_flush_fallback(_index, _pid), do: {:error, :timeout}

  defp process_info_value(pid, key, default) when is_pid(pid) do
    case Process.info(pid, key) do
      {^key, value} -> value
      _other -> default
    end
  end

  defp process_info_value(_pid, _key, default), do: default

  defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
    if Keyword.get(opts, :start_auxiliary_shards, true) do
      1..(shard_count - 1)
      |> Enum.reduce(%{}, fn index, acc ->
        case start_auxiliary_shard(index, shard_count, opts) do
          {:ok, pid} ->
            Map.put(acc, index, pid)

          {:error, reason} ->
            Logger.warning(
              "retention index mutation queue failed to start shard=#{index} reason=#{inspect(reason)}"
            )

            acc
        end
      end)
    else
      %{}
    end
  end

  defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}

  defp start_auxiliary_shard(index, shard_count, opts) do
    shard_opts =
      opts
      |> Keyword.put(:name, shard_name(index))
      |> Keyword.put(:shard_index, index)
      |> Keyword.put(:shard_count, shard_count)
      |> Keyword.put(:start_auxiliary_shards, false)

    case GenServer.start_link(__MODULE__, shard_opts, name: shard_name(index)) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, _reason} = error -> error
    end
  end

  defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
    case Enum.find(shards, fn {_index, shard_pid} -> shard_pid == pid end) do
      {index, _pid} ->
        if reason not in [:normal, :shutdown] do
          Logger.warning(
            "retention index mutation queue shard exited shard=#{index} reason=#{inspect(reason)}, restarting"
          )
        end

        case start_auxiliary_shard(index, state.shard_count, []) do
          {:ok, new_pid} ->
            put_in(state.auxiliary_shards[index], new_pid)

          {:error, start_reason} ->
            Logger.warning(
              "retention index mutation queue failed to restart shard=#{index} reason=#{inspect(start_reason)}"
            )

            update_in(state.auxiliary_shards, &Map.delete(&1, index))
        end

      nil ->
        state
    end
  end

  defp mutation_shard_index(_mutation, shard_count) when shard_count <= 1, do: 0

  defp mutation_shard_index(mutation, shard_count) do
    mutation
    |> mutation_key()
    |> :erlang.phash2(shard_count)
  end

  defp shard_count do
    :sesame_dvr
    |> Application.get_env(:retention_index_mutation_queue_shards, @default_shard_count)
    |> normalize_int(@default_shard_count, 1)
  end

  defp shard_name(0), do: __MODULE__

  defp shard_name(index) when is_integer(index) and index > 0 do
    Module.concat(__MODULE__, "Shard#{index}")
  end

  defp cast_shard(shard_index, message) do
    case Process.whereis(shard_name(shard_index)) || pid() do
      pid when is_pid(pid) -> GenServer.cast(pid, message)
      nil -> :ok
    end
  end

  defp safe_call(index, pid, message, timeout, fallback, source) when is_pid(pid) do
    GenServer.call(pid, message, timeout)
  catch
    :exit, {:timeout, _call} ->
      log_shard_call_fallback(index, pid, message, timeout, :timeout, source)
      fallback

    :exit, reason ->
      {:error, reason}
  end

  defp safe_call(index, pid, message, timeout, fallback, source) do
    log_shard_call_fallback(index, pid, message, timeout, :missing_pid, source)
    fallback
  end

  defp log_shard_call_fallback(index, pid, message, timeout, reason, source) do
    FallbackJournal.record(
      :retention_index_queue_call_fallback,
      "Retention index queue shard call fallback",
      shard_fallback_meta(index, pid, message, timeout, reason, source),
      key: {__MODULE__, :shard_call_fallback, source, message, reason}
    )
  end

  defp shard_fallback_meta(index, pid, message, timeout, reason, source) do
    snapshot = FallbackJournal.process_snapshot(pid)

    %{
      reason: reason,
      callSource: inspect(source),
      message: inspect(message),
      timeoutMs: timeout,
      component: "retention_index_queue",
      shardIndex: index,
      shardPid: Map.get(snapshot, :pid),
      shardAlive: Map.get(snapshot, :alive),
      shardRegisteredName: Map.get(snapshot, :registeredName),
      shardMessageQueueLen: Map.get(snapshot, :messageQueueLen),
      shardCurrentFunction: Map.get(snapshot, :currentFunction),
      shardStatus: Map.get(snapshot, :status),
      shardMemoryBytes: Map.get(snapshot, :memoryBytes),
      shardReductions: Map.get(snapshot, :reductions),
      shardInitialCall: Map.get(snapshot, :initialCall)
    }
  end

  defp option_int(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> max(parsed, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp maybe_shrink_heap do
    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) and bytes >= @heap_shrink_threshold_bytes ->
        :erlang.garbage_collect(self())

      _other ->
        :ok
    end
  end
end
