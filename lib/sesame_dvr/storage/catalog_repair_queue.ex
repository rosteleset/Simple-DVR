defmodule SesameDvr.Storage.CatalogRepairQueue do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.VolumeIndex

  @default_dedupe_ttl_ms 15 * 60 * 1_000
  @default_repair_interval_ms 10_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def enqueue(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    if enabled?() do
      server = Keyword.get(opts, :server, __MODULE__)
      timeout = Keyword.get(opts, :timeout, 50)

      GenServer.call(server, {:enqueue, volume, camera_name, opts}, timeout)
    else
      {:ok, :disabled}
    end
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def stats(opts \\ []) do
    server = Keyword.get(opts, :server, __MODULE__)
    timeout = Keyword.get(opts, :timeout, 1_000)

    GenServer.call(server, :stats, timeout)
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def repair_one(opts \\ []) do
    server = Keyword.get(opts, :server, __MODULE__)
    timeout = Keyword.get(opts, :timeout, 30_000)

    GenServer.call(server, :repair_one, timeout)
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  def repair(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    if File.dir?(ArchiveStorage.camera_path(volume, camera_name)) do
      with {:ok, camera_index, source} <- load_or_rebuild_camera_index(volume, camera_name, opts),
           {:ok, _volume_index} <-
             VolumeIndex.upsert_cameras(
               volume,
               %{camera_name => camera_index},
               repair_index_opts(opts)
             ) do
        _ = SesameDvr.Retention.Cleaner.clear_retention_catalog_cache(volume)

        {:ok,
         %{
           camera: camera_name,
           volumeId: volume.id,
           source: source,
           hours: Map.get(camera_index, :hour_count, 0),
           segments: Map.get(camera_index, :segment_count, 0)
         }}
      else
        {:error, _reason} = error -> error
        :error -> {:error, :camera_index_missing}
      end
    else
      {:error, :camera_dir_missing}
    end
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       queue: :queue.new(),
       queued: MapSet.new(),
       recent: %{},
       timer: nil,
       active: nil,
       opts: opts,
       stats: %{
         enqueued: 0,
         duplicates: 0,
         completed: 0,
         failed: 0
       }
     }}
  end

  @impl true
  def handle_call({:enqueue, %Volume{} = volume, camera_name, opts}, _from, state) do
    now_ms = System.monotonic_time(:millisecond)
    state = prune_recent(state, now_ms)
    key = repair_key(volume, camera_name)

    if duplicate?(state, key, now_ms) do
      state = update_in(state.stats.duplicates, &(&1 + 1))
      {:reply, {:ok, :duplicate}, state}
    else
      task = %{key: key, volume: volume, camera: camera_name, opts: repair_task_opts(opts)}

      state =
        state
        |> Map.update!(:queue, &:queue.in(task, &1))
        |> Map.update!(:queued, &MapSet.put(&1, key))
        |> put_in([:recent, key], now_ms + dedupe_ttl_ms(state))
        |> update_in([:stats, :enqueued], &(&1 + 1))
        |> maybe_schedule_repair(repair_interval_ms(state))

      log_enqueued(task)
      {:reply, {:ok, :queued}, state}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply, public_stats(state), state}
  end

  def handle_call(:repair_one, _from, %{active: nil} = state) do
    {reply, state} = repair_next_sync(state)
    {:reply, reply, state}
  end

  def handle_call(:repair_one, _from, state) do
    {:reply, {:error, :busy}, state}
  end

  @impl true
  def handle_info(:repair_next, %{active: nil} = state) do
    state =
      state
      |> Map.put(:timer, nil)
      |> start_next_repair()

    {:noreply, state}
  end

  def handle_info(:repair_next, state) do
    {:noreply, Map.put(state, :timer, nil)}
  end

  def handle_info({ref, result}, %{active: %{ref: ref} = active} = state) do
    Process.demonitor(ref, [:flush])

    state =
      state
      |> Map.put(:active, nil)
      |> finish_repair(active.task, result)
      |> maybe_schedule_repair(repair_interval_ms(state))

    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{active: %{ref: ref} = active} = state) do
    state =
      state
      |> Map.put(:active, nil)
      |> finish_repair(active.task, {:error, reason})
      |> maybe_schedule_repair(repair_interval_ms(state))

    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp enabled? do
    Application.get_env(:sesame_dvr, :storage_catalog_repair_enabled, true) == true
  end

  defp load_or_rebuild_camera_index(volume, camera_name, opts) do
    case CameraIndex.load(volume, camera_name, opts) do
      {:ok, camera_index} ->
        {:ok, camera_index, "camera_index"}

      :error ->
        if rebuild_missing_camera_index?(opts) do
          case CameraIndex.rebuild(volume, camera_name, repair_index_opts(opts)) do
            {:ok, camera_index} -> {:ok, camera_index, "rebuild"}
            {:error, _reason} = error -> error
            :error -> {:error, :camera_index_rebuild_failed}
          end
        else
          {:error, :camera_index_missing}
        end
    end
  end

  defp repair_index_opts(opts) do
    opts
    |> Keyword.drop([:server, :timeout, :reason, :rebuild_missing_camera_index])
    |> Keyword.put_new(:compression_level, 0)
  end

  defp repair_task_opts(opts) do
    opts
    |> Keyword.take([:reason, :rebuild_missing_camera_index])
    |> Keyword.put_new(:reason, :missing_volume_index_entry)
  end

  defp rebuild_missing_camera_index?(opts) do
    case Keyword.get(opts, :rebuild_missing_camera_index) do
      value when is_boolean(value) ->
        value

      _other ->
        Application.get_env(
          :sesame_dvr,
          :storage_catalog_repair_rebuild_missing_camera_index,
          true
        ) ==
          true
    end
  end

  defp duplicate?(state, key, now_ms) do
    MapSet.member?(state.queued, key) or active_key(state) == key or
      Map.get(state.recent, key, 0) > now_ms
  end

  defp repair_next_sync(state) do
    case pop_next_repair(state) do
      {:empty, state} ->
        {{:error, :empty}, state}

      {task, state} ->
        result = repair(task.volume, task.camera, task.opts)
        {result, finish_repair(state, task, result)}
    end
  end

  defp start_next_repair(state) do
    case pop_next_repair(state) do
      {:empty, state} ->
        state

      {task, state} ->
        case Process.whereis(SesameDvr.ArchiveTaskSupervisor) do
          nil ->
            state
            |> finish_repair(task, {:error, :task_supervisor_unavailable})
            |> maybe_schedule_repair(repair_interval_ms(state))

          _pid ->
            task_ref =
              Task.Supervisor.async_nolink(SesameDvr.ArchiveTaskSupervisor, fn ->
                Process.flag(:priority, :low)
                repair(task.volume, task.camera, task.opts)
              end)

            log_started(task)
            %{state | active: %{ref: task_ref.ref, task: task}}
        end
    end
  end

  defp pop_next_repair(state) do
    case :queue.out(state.queue) do
      {{:value, task}, queue} ->
        state =
          state
          |> Map.put(:queue, queue)
          |> Map.update!(:queued, &MapSet.delete(&1, task.key))

        {task, state}

      {:empty, _queue} ->
        {:empty, state}
    end
  end

  defp finish_repair(state, task, {:ok, result}) do
    log_completed(task, result)
    update_in(state.stats.completed, &(&1 + 1))
  end

  defp finish_repair(state, task, {:error, reason}) do
    log_failed(task, reason)
    update_in(state.stats.failed, &(&1 + 1))
  end

  defp finish_repair(state, task, other) do
    log_failed(task, other)
    update_in(state.stats.failed, &(&1 + 1))
  end

  defp maybe_schedule_repair(%{active: nil, timer: nil} = state, delay_ms) do
    if :queue.is_empty(state.queue) do
      state
    else
      %{state | timer: Process.send_after(self(), :repair_next, max(delay_ms, 0))}
    end
  end

  defp maybe_schedule_repair(state, _delay_ms), do: state

  defp prune_recent(state, now_ms) do
    recent =
      Map.reject(state.recent, fn {_key, expires_at_ms} ->
        expires_at_ms <= now_ms
      end)

    %{state | recent: recent}
  end

  defp repair_key(%Volume{id: id, root: root}, camera_name) do
    {id || "default", Path.expand(root || ""), camera_name}
  end

  defp active_key(%{active: %{task: %{key: key}}}), do: key
  defp active_key(_state), do: nil

  defp dedupe_ttl_ms(state) do
    state.opts
    |> Keyword.get_lazy(:dedupe_ttl_ms, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_catalog_repair_dedupe_ttl_ms,
        @default_dedupe_ttl_ms
      )
    end)
    |> normalize_non_negative(@default_dedupe_ttl_ms)
  end

  defp repair_interval_ms(state) do
    state.opts
    |> Keyword.get_lazy(:repair_interval_ms, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_catalog_repair_interval_ms,
        @default_repair_interval_ms
      )
    end)
    |> normalize_non_negative(@default_repair_interval_ms)
  end

  defp normalize_non_negative(value, _default) when is_integer(value) and value >= 0, do: value
  defp normalize_non_negative(_value, default), do: default

  defp public_stats(state) do
    state.stats
    |> Map.merge(%{
      status: "ok",
      queued: :queue.len(state.queue),
      active: not is_nil(state.active),
      recent: map_size(state.recent),
      repairIntervalMs: repair_interval_ms(state),
      dedupeTtlMs: dedupe_ttl_ms(state)
    })
  end

  defp log_enqueued(task) do
    append_event(:info, "Catalog repair queued: #{task.camera}", %{
      event: "storage_catalog_repair_queued",
      cameraName: task.camera,
      volumeId: task.volume.id,
      reason: task.opts[:reason]
    })
  end

  defp log_started(task) do
    append_event(:info, "Catalog repair started: #{task.camera}", %{
      event: "storage_catalog_repair_started",
      cameraName: task.camera,
      volumeId: task.volume.id,
      reason: task.opts[:reason]
    })
  end

  defp log_completed(task, result) do
    append_event(:info, "Catalog repair completed: #{task.camera}", %{
      event: "storage_catalog_repair_completed",
      cameraName: task.camera,
      volumeId: task.volume.id,
      reason: task.opts[:reason],
      source: Map.get(result, :source),
      hours: Map.get(result, :hours),
      segments: Map.get(result, :segments)
    })
  end

  defp log_failed(task, reason) do
    append_event(:warning, "Catalog repair failed: #{task.camera}", %{
      event: "storage_catalog_repair_failed",
      cameraName: task.camera,
      volumeId: task.volume.id,
      reason: task.opts[:reason],
      error: inspect(reason)
    })
  end

  defp append_event(level, message, metadata) do
    EventLogStore.append(level, message, Map.put(metadata, :source, "storage"))
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end
end
