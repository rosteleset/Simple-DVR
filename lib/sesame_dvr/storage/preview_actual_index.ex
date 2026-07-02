defmodule SesameDvr.Storage.PreviewActualIndex do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewActualIndexStartupMigration

  @source_shard_preview_filename_regex ~r/^(\d+)_preview\.(mp4|jpg)$/
  @default_materializer_limit 128
  @default_actual_ttl_ms 2 * 60 * 60 * 1_000
  @default_disk_mirror_ttl_ms 2 * 60 * 60 * 1_000
  @default_retry_ms 1_000

  def start_link(opts) do
    case GenServer.start_link(__MODULE__, opts, name: __MODULE__) do
      {:error, {:already_started, pid}} -> {:ok, pid}
      other -> other
    end
  end

  def upsert_preview(%Config{} = config, camera_name, entry, format, preview_path, opts \\ [])
      when is_binary(camera_name) and is_map(entry) and format in [:mp4, :jpg] and
             is_binary(preview_path) do
    put_preview(config, camera_name, entry, format, preview_path, opts, :upsert)
  end

  def replace_latest_preview(
        %Config{} = config,
        camera_name,
        entry,
        format,
        preview_path,
        opts \\ []
      )
      when is_binary(camera_name) and is_map(entry) and format in [:mp4, :jpg] and
             is_binary(preview_path) do
    put_preview(config, camera_name, entry, format, preview_path, opts, :replace_latest)
  end

  defp put_preview(config, camera_name, entry, format, preview_path, opts, mode) do
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         %Volume{} = volume <- ArchiveStorage.volume(config, volume_id),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry) do
      result =
        pidx_preview_put_fun(mode).(
          volume.id,
          volume.root,
          writer_id(volume, opts),
          camera_name,
          hour_key,
          preview_path,
          unix_ms,
          Atom.to_string(format),
          Map.get(entry, :unix_ms, unix_ms),
          Map.get(entry, :full_path, ""),
          Keyword.get(opts, :settings_hash, ""),
          actual_ttl_ms(opts),
          disk_mirror_ttl_ms(opts)
        )

      poke_materializer()
      native_result_to_ok(result)
    else
      _other -> {:error, :invalid_preview_entry}
    end
  end

  defp pidx_preview_put_fun(:replace_latest),
    do: &FFmpegIngest.actual_index_pidx_replace_latest_preview/13

  defp pidx_preview_put_fun(_mode), do: &FFmpegIngest.actual_index_pidx_upsert_preview/13

  def preview_generated(
        volume_id,
        volume_root,
        writer_id,
        camera_name,
        hour_key,
        preview_path,
        unix_ms,
        format,
        source_segment_path,
        settings_hash,
        opts \\ []
      )
      when is_binary(volume_id) and is_binary(volume_root) and is_binary(writer_id) and
             is_binary(camera_name) and is_binary(hour_key) and is_binary(preview_path) and
             is_integer(unix_ms) do
    format = normalize_format(format)

    if format in [:mp4, :jpg] do
      result =
        FFmpegIngest.actual_index_pidx_upsert_preview(
          volume_id,
          volume_root,
          writer_id,
          camera_name,
          hour_key,
          preview_path,
          unix_ms,
          Atom.to_string(format),
          unix_ms,
          source_segment_path || "",
          settings_hash || "",
          actual_ttl_ms(opts),
          disk_mirror_ttl_ms(opts)
        )

      poke_materializer()
      native_result_to_ok(result)
    else
      {:error, :invalid_preview_format}
    end
  end

  def enqueue_retention_cleanup(
        %Volume{} = volume,
        camera_name,
        changed_hour_keys,
        deleted_hour_keys,
        opts \\ []
      )
      when is_binary(camera_name) do
    changed_hour_keys = normalize_hour_keys(changed_hour_keys)
    deleted_hour_keys = normalize_hour_keys(deleted_hour_keys)

    if changed_hour_keys == [] and deleted_hour_keys == [] do
      :ok
    else
      case Process.whereis(__MODULE__) do
        nil ->
          materialize_retention_cleanup(
            volume,
            camera_name,
            changed_hour_keys,
            deleted_hour_keys,
            opts
          )

        pid when is_pid(pid) ->
          GenServer.cast(
            pid,
            {:retention_cleanup, volume, camera_name, changed_hour_keys, deleted_hour_keys,
             materializer_opts(opts)}
          )
      end
    end
  end

  def materialize_retention_cleanup(
        %Volume{} = volume,
        camera_name,
        changed_hour_keys,
        deleted_hour_keys,
        opts \\ []
      )
      when is_binary(camera_name) do
    with :ok <-
           put_retention_cleanup_facts(
             volume,
             camera_name,
             normalize_hour_keys(changed_hour_keys),
             normalize_hour_keys(deleted_hour_keys),
             opts
           ),
         result <- materialize_pending(opts),
         true <- native_get(result, :failed, 1) == 0 do
      :ok
    else
      %{errors: errors} -> {:error, {:pidx_materialize_failed, errors}}
      {:error, _reason} = error -> error
      false -> {:error, :pidx_materialize_failed}
      other -> {:error, {:unexpected_pidx_result, other}}
    end
  end

  def retention_plan(volume, camera_name, cutoff_ms, limit \\ 512, opts \\ [])

  def retention_plan(%Volume{} = volume, camera_name, cutoff_ms, limit, opts)
      when is_binary(camera_name) and is_integer(cutoff_ms) do
    case FFmpegIngest.actual_index_pidx_retention_plan(
           volume.id,
           volume.root,
           writer_id(volume, opts),
           camera_name,
           cutoff_ms,
           limit,
           actual_ttl_ms(opts),
           disk_mirror_ttl_ms(opts)
         ) do
      tasks when is_list(tasks) ->
        tasks
        |> Enum.map(&normalize_retention_plan_task/1)
        |> Enum.reject(&is_nil/1)

      _other ->
        []
    end
  end

  def retention_plan(_volume, _camera_name, _cutoff_ms, _limit, _opts), do: []

  def hour_snapshot(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(preview_dir) do
    result =
      FFmpegIngest.actual_index_pidx_hour_snapshot(
        volume.id,
        volume.root,
        writer_id(volume, opts),
        camera_name,
        hour_key,
        preview_dir,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    case native_get(result, :status) do
      "ok" -> {:ok, native_get(result, :index, %{})}
      :ok -> {:ok, native_get(result, :index, %{})}
      "missing" -> :error
      :missing -> :error
      status when not is_nil(status) -> {:error, status}
      nil -> {:error, result}
    end
  end

  def hour_previews(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ []) do
    case hour_snapshot(volume, camera_name, hour_key, preview_dir, opts) do
      {:ok, %{} = index} -> {:ok, native_get(index, :previews, [])}
      :error -> {:ok, []}
      {:error, _reason} = error -> error
    end
  end

  def camera_snapshot(%Volume{} = volume, camera_name, opts \\ [])
      when is_binary(camera_name) do
    result =
      FFmpegIngest.actual_index_pidx_camera_snapshot(
        volume.id,
        volume.root,
        writer_id(volume, opts),
        camera_name,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    case native_get(result, :status) do
      "ok" -> {:ok, native_get(result, :index, %{})}
      :ok -> {:ok, native_get(result, :index, %{})}
      "missing" -> :error
      :missing -> :error
      status when not is_nil(status) -> {:error, status}
      nil -> {:error, result}
    end
  end

  def migrate_legacy_camera(%Volume{} = volume, camera_name, opts \\ [])
      when is_binary(camera_name) do
    result =
      FFmpegIngest.actual_index_pidx_migrate_legacy_camera(
        volume.id,
        volume.root,
        writer_id(volume, opts),
        camera_name,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    case native_get(result, :status) do
      "ok" -> {:ok, result}
      :ok -> {:ok, result}
      "partial" -> {:ok, result}
      :partial -> {:ok, result}
      status when not is_nil(status) -> {:error, result}
      nil -> {:error, result}
    end
  end

  def latest_preview_path(config, camera_name, format, opts \\ [])

  def latest_preview_path(%Config{} = config, camera_name, format, opts)
      when is_binary(camera_name) do
    format = normalize_format(format)

    if format in [:mp4, :jpg] do
      _ = {config, opts}

      camera_name
      |> FFmpegIngest.actual_index_pidx_latest_preview(Atom.to_string(format))
      |> preview_lookup_result()
    else
      {:error, :preview_not_found}
    end
  end

  def latest_preview_path(_config, _camera_name, _format, _opts),
    do: {:error, :preview_not_found}

  def nearest_preview_path(config, camera_name, unix, format, opts \\ [])

  def nearest_preview_path(
        %Config{} = config,
        camera_name,
        unix,
        format,
        opts
      )
      when is_binary(camera_name) and is_integer(unix) do
    format = normalize_format(format)
    requested_ms = unix * 1_000
    window_ms = Keyword.get(opts, :window_seconds, 10 * 60) * 1_000

    if format in [:mp4, :jpg] do
      _ = config

      FFmpegIngest.actual_index_pidx_nearest_preview(
        camera_name,
        requested_ms,
        Atom.to_string(format),
        window_ms
      )
      |> preview_lookup_result()
    else
      {:error, :preview_not_found}
    end
  end

  def nearest_preview_path(_config, _camera_name, _unix, _format, _opts),
    do: {:error, :preview_not_found}

  def rebuild_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
    case preview_rebuild_mode(opts) do
      :daily_index -> rebuild_camera_from_daily_index(volume, camera_name, opts)
      :files -> rebuild_camera_from_files(volume, camera_name, opts)
    end
  end

  def rebuild_camera_from_daily_index(%Volume{} = volume, camera_name, opts \\ [])
      when is_binary(camera_name) do
    result =
      FFmpegIngest.actual_index_pidx_rebuild_camera_from_daily_index(
        volume.id,
        volume.root,
        writer_id(volume, opts),
        camera_name,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    case native_get(result, :status) do
      status when status in ["ok", :ok, "warning", :warning] ->
        {:ok, result}

      _other ->
        {:error, {:pidx_daily_index_rebuild_failed, result}}
    end
  end

  defp rebuild_camera_from_files(%Volume{} = volume, camera_name, opts) do
    camera_root = Path.join(ArchiveStorage.segments_root(volume), camera_name)
    writer_id = writer_id(volume, opts)

    indexed =
      camera_root
      |> Path.join("**/.previews/*_preview.*")
      |> Path.wildcard(match_dot: true)
      |> Enum.reduce(0, fn preview_path, count ->
        case source_shard_preview_file(preview_path, camera_root) do
          {:ok, hour_key, unix_ms, format} ->
            case preview_generated(
                   volume.id,
                   volume.root,
                   writer_id,
                   camera_name,
                   hour_key,
                   preview_path,
                   unix_ms,
                   format,
                   "",
                   "",
                   opts
                 ) do
              :ok -> count + 1
              {:error, _reason} -> count
            end

          :error ->
            count
        end
      end)

    result = materialize_pending(opts)

    if native_get(result, :failed, 0) == 0 do
      {:ok,
       %{
         indexed: indexed,
         materialized: native_get(result, :written, 0),
         materializationPaused: native_get(result, :paused, false)
       }}
    else
      {:error, {:pidx_rebuild_failed, native_get(result, :errors, [])}}
    end
  end

  defp preview_rebuild_mode(opts) do
    case Keyword.get(opts, :preview_rebuild_mode) || Keyword.get(opts, :catalog_rebuild_mode) do
      :daily_index -> :daily_index
      "daily-index" -> :daily_index
      "daily_index" -> :daily_index
      "preview-daily-index" -> :daily_index
      "preview_daily_index" -> :daily_index
      "hour-indexes" -> :daily_index
      "hour_indexes" -> :daily_index
      :files -> :files
      "files" -> :files
      _other -> :files
    end
  end

  def preview_delete_done(%Volume{} = volume, camera_name, hour_key, preview_path, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(preview_path) do
    preview_delete_done(
      volume.id,
      volume.root,
      writer_id(volume, opts),
      camera_name,
      hour_key,
      preview_path,
      opts
    )
  end

  def preview_delete_done(
        volume_id,
        volume_root,
        writer_id,
        camera_name,
        hour_key,
        preview_path,
        opts
      )
      when is_binary(volume_id) and is_binary(volume_root) and is_binary(camera_name) and
             is_binary(hour_key) and is_binary(preview_path) do
    result =
      FFmpegIngest.actual_index_pidx_preview_delete_done(
        volume_id,
        volume_root,
        writer_id,
        camera_name,
        hour_key,
        preview_path,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    poke_materializer()
    native_result_to_ok(result)
  end

  def preview_delete_pending(
        volume_id,
        volume_root,
        writer_id,
        camera_name,
        hour_key,
        preview_path,
        opts \\ []
      ),
      do:
        preview_mark_status(
          volume_id,
          volume_root,
          writer_id,
          camera_name,
          hour_key,
          preview_path,
          "delete_pending",
          opts
        )

  def flush(timeout_or_opts \\ 30_000)

  def flush(opts) when is_list(opts) do
    timeout = Keyword.get(opts, :timeout, 30_000)
    GenServer.call(__MODULE__, {:flush, opts}, timeout)
  catch
    :exit, _reason -> flush_result(materialize_pending(opts))
  end

  def flush(timeout), do: flush(timeout: timeout)

  def startup_migration_completed do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.cast(pid, :startup_migration_completed)
      _other -> :ok
    end
  end

  def stats(timeout \\ 100) do
    case Process.whereis(__MODULE__) do
      nil -> stats_snapshot(nil)
      _pid -> GenServer.call(__MODULE__, :stats, timeout)
    end
  catch
    :exit, _reason -> stats_snapshot(nil)
  end

  if Code.ensure_loaded?(Mix) and Mix.env() == :test do
    def reset_for_test do
      FFmpegIngest.actual_index_pidx_reset_for_test()
    end
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       running_ref: nil,
       running_pid: nil,
       flush_waiters: [],
       counters: %{
         enqueuedJobs: 0,
         coalescedJobs: 0,
         materializedJobs: 0,
         materializationPaused: 0,
         changedHours: 0,
         deletedHours: 0,
         failures: 0,
         batches: 0,
         lastBatchMs: 0,
         maxBatchMs: 0,
         lastPauseReason: nil,
         lastError: nil
       }
     }}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, stats_snapshot(state), state}
  end

  def handle_call({:flush, opts}, from, state) do
    state = %{state | flush_waiters: [from | state.flush_waiters]}
    {:noreply, maybe_start_worker(state, opts)}
  end

  @impl true
  def handle_cast(
        {:retention_cleanup, volume, camera_name, changed_hour_keys, deleted_hour_keys, opts},
        state
      ) do
    result =
      put_retention_cleanup_facts(volume, camera_name, changed_hour_keys, deleted_hour_keys, opts)

    state =
      state
      |> merge_fact_result(result, changed_hour_keys, deleted_hour_keys)
      |> maybe_start_worker(opts)

    {:noreply, state}
  end

  def handle_cast(:materialize, state) do
    {:noreply, maybe_start_worker(state)}
  end

  def handle_cast(:startup_migration_completed, state) do
    {:noreply, maybe_start_worker(state)}
  end

  @impl true
  def handle_info({__MODULE__, :worker_done, pid, result}, %{running_pid: pid} = state) do
    if state.running_ref, do: Process.demonitor(state.running_ref, [:flush])

    state =
      state
      |> Map.put(:running_pid, nil)
      |> Map.put(:running_ref, nil)
      |> merge_materialize_result(result)
      |> maybe_reply_flush_waiters()

    {:noreply, state}
  end

  def handle_info(
        {:DOWN, ref, :process, pid, reason},
        %{running_ref: ref, running_pid: pid} = state
      ) do
    Logger.warning("PreviewActualIndex native materializer crashed reason=#{inspect(reason)}")

    result = %{
      attempted: 0,
      written: 0,
      failed: 1,
      errors: [inspect(reason)],
      batchMs: 0
    }

    state =
      state
      |> Map.put(:running_pid, nil)
      |> Map.put(:running_ref, nil)
      |> merge_materialize_result(result)
      |> schedule_retry()
      |> maybe_reply_flush_waiters()

    {:noreply, state}
  end

  def handle_info(:retry, state) do
    {:noreply, maybe_start_worker(state)}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp put_retention_cleanup_facts(%Volume{} = volume, camera_name, changed, deleted, opts) do
    result =
      FFmpegIngest.actual_index_pidx_retention_cleanup(
        volume.id,
        volume.root,
        writer_id(volume, opts),
        camera_name,
        changed,
        deleted,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    native_result_to_ok(result)
  end

  defp preview_mark_status(
         volume_id,
         volume_root,
         writer_id,
         camera_name,
         hour_key,
         preview_path,
         status,
         opts
       ) do
    result =
      FFmpegIngest.actual_index_pidx_preview_mark_status(
        volume_id,
        volume_root,
        writer_id,
        camera_name,
        hour_key,
        preview_path,
        status,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    poke_materializer()
    native_result_to_ok(result)
  end

  defp materialize_pending(opts) do
    started = System.monotonic_time(:millisecond)
    result = do_materialize_pending(materializer_limit(opts), opts, empty_materialize_result())
    Map.put(result, :batchMs, System.monotonic_time(:millisecond) - started)
  end

  defp do_materialize_pending(limit, opts, acc) do
    result =
      FFmpegIngest.actual_index_pidx_materialize_pending(
        limit,
        actual_ttl_ms(opts),
        disk_mirror_ttl_ms(opts)
      )

    acc = merge_native_materialize_results(acc, result)

    if native_get(result, :attempted, 0) > 0 and native_get(result, :failed, 0) == 0 do
      do_materialize_pending(limit, opts, acc)
    else
      acc
    end
  end

  defp maybe_start_worker(state, opts \\ [])

  defp maybe_start_worker(%{running_pid: pid} = state, _opts) when is_pid(pid), do: state

  defp maybe_start_worker(state, opts), do: start_materialize_worker(state, opts)

  defp start_materialize_worker(state, opts) do
    parent = self()

    case start_worker(fn ->
           send(parent, {__MODULE__, :worker_done, self(), safe_materialize_pending(opts)})
         end) do
      {:ok, pid} ->
        ref = Process.monitor(pid)
        %{state | running_pid: pid, running_ref: ref}

      {:error, reason} ->
        Logger.warning(
          "PreviewActualIndex native materializer start failed reason=#{inspect(reason)}"
        )

        schedule_retry(state)
    end
  end

  defp start_worker(fun) do
    case Process.whereis(SesameDvr.PreviewTaskSupervisor) do
      nil -> Task.start(fun)
      _pid -> Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fun)
    end
  end

  defp safe_materialize_pending(opts) do
    materialize_pending(opts)
  rescue
    error ->
      %{
        empty_materialize_result()
        | failed: 1,
          errors: [Exception.format(:error, error, __STACKTRACE__) |> truncate_error()]
      }
  catch
    kind, reason ->
      %{
        empty_materialize_result()
        | failed: 1,
          errors: [Exception.format(kind, reason, __STACKTRACE__) |> truncate_error()]
      }
  end

  defp merge_fact_result(state, :ok, changed, deleted) do
    counters =
      state.counters
      |> Map.update!(:enqueuedJobs, &(&1 + 1))
      |> Map.update!(:changedHours, &(&1 + length(changed)))
      |> Map.update!(:deletedHours, &(&1 + length(deleted)))

    %{state | counters: counters}
  end

  defp merge_fact_result(state, {:error, reason}, _changed, _deleted) do
    counters =
      state.counters
      |> Map.update!(:enqueuedJobs, &(&1 + 1))
      |> Map.update!(:failures, &(&1 + 1))
      |> Map.put(:lastError, format_reason(reason))

    %{state | counters: counters}
  end

  defp merge_materialize_result(state, result) do
    do_merge_materialize_result(state, result)
  end

  defp do_merge_materialize_result(state, result) do
    counters =
      state.counters
      |> Map.update!(:materializedJobs, &(&1 + native_get(result, :written, 0)))
      |> Map.update!(:failures, &(&1 + native_get(result, :failed, 0)))
      |> Map.update!(:batches, &(&1 + 1))
      |> Map.put(:lastBatchMs, native_get(result, :batchMs, 0))
      |> Map.update!(:maxBatchMs, &max(&1, native_get(result, :batchMs, 0)))
      |> Map.put(:lastError, result_errors(result))

    %{state | counters: counters}
  end

  defp schedule_retry(state) do
    Process.send_after(self(), :retry, @default_retry_ms)
    state
  end

  defp maybe_reply_flush_waiters(%{running_pid: pid} = state) when is_pid(pid), do: state

  defp maybe_reply_flush_waiters(state) do
    Enum.each(state.flush_waiters, &GenServer.reply(&1, :ok))
    %{state | flush_waiters: []}
  end

  defp poke_materializer do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.cast(pid, :materialize)
      _other -> :ok
    end
  end

  defp flush_result(%{} = result) do
    cond do
      native_get(result, :failed, 0) == 0 -> :ok
      true -> {:error, {:pidx_materialize_failed, native_get(result, :errors, [])}}
    end
  end

  defp flush_result(other), do: other

  defp preview_lookup_result(%{} = result) do
    case native_get(result, :status) do
      status when status in ["ok", :ok] ->
        case native_get(result, :path) do
          path when is_binary(path) and path != "" -> {:ok, path}
          _other -> {:error, :preview_not_found}
        end

      _other ->
        {:error, :preview_not_found}
    end
  end

  defp preview_lookup_result(_result), do: {:error, :preview_not_found}

  defp normalize_retention_plan_task(%{} = task) do
    type = retention_plan_task_type(native_get(task, :type))
    path = native_get(task, :path, "")

    if is_nil(type) or path == "" do
      nil
    else
      %{
        type: type,
        path: path,
        bytes: retention_plan_task_bytes(native_get(task, :bytes)),
        metric: retention_plan_task_metric(native_get(task, :metric)),
        source: retention_plan_task_source(native_get(task, :source)),
        pidx_actual: true,
        volume_id: native_get(task, :volumeId),
        volume_root: native_get(task, :volumeRoot),
        writer_id: native_get(task, :writerId),
        camera: native_get(task, :camera),
        hour_key: native_get(task, :hourKey),
        preview_format: native_get(task, :previewFormat),
        preview_unix_ms: native_get(task, :previewUnixMs),
        pidx_delete_task_id: native_get(task, :pidxDeleteTaskId, path)
      }
      |> Enum.reject(fn {_key, value} -> value in [nil, ""] end)
      |> Map.new()
    end
  end

  defp normalize_retention_plan_task(_task), do: nil

  defp retention_plan_task_type("file"), do: :file
  defp retention_plan_task_type(:file), do: :file
  defp retention_plan_task_type(_value), do: nil

  defp retention_plan_task_metric("preview_file"), do: :preview_file
  defp retention_plan_task_metric(:preview_file), do: :preview_file
  defp retention_plan_task_metric(_value), do: :preview_file

  defp retention_plan_task_source("pidx_actual_retention_plan"), do: :pidx_actual_retention_plan
  defp retention_plan_task_source(:pidx_actual_retention_plan), do: :pidx_actual_retention_plan
  defp retention_plan_task_source(_value), do: :pidx_actual_retention_plan

  defp retention_plan_task_bytes("unknown"), do: :unknown
  defp retention_plan_task_bytes(value) when is_integer(value) and value > 0, do: value

  defp retention_plan_task_bytes(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed > 0 -> parsed
      _other -> :unknown
    end
  end

  defp retention_plan_task_bytes(_value), do: :unknown

  defp source_shard_preview_file(preview_path, camera_root) when is_binary(preview_path) do
    with basename <- Path.basename(preview_path),
         [unix_ms, extension] <-
           Regex.run(@source_shard_preview_filename_regex, basename, capture: :all_but_first),
         {unix_ms, ""} <- Integer.parse(unix_ms),
         format <- normalize_format(extension),
         true <- format in [:mp4, :jpg],
         preview_dir <- Path.dirname(preview_path),
         ".previews" <- Path.basename(preview_dir),
         hour_path <- Path.dirname(preview_dir),
         hour_key when is_binary(hour_key) <- Path.relative_to(hour_path, camera_root),
         true <- hour_key != "." and hour_key != "" do
      {:ok, hour_key, unix_ms, format}
    else
      _other -> :error
    end
  end

  defp source_shard_preview_file(_preview_path, _camera_root), do: :error

  defp stats_snapshot(nil) do
    native_stats()
    |> Map.put_new(:status, :ok)
    |> Map.put_new(:running, false)
    |> Map.put(:startupMigration, PreviewActualIndexStartupMigration.status())
  end

  defp stats_snapshot(state) do
    native = native_stats()
    materializer = native_get(native, :materializer, %{})
    actual = native_get(native, :actual, %{})

    state.counters
    |> Map.put(:status, :ok)
    |> Map.put(:running, is_pid(state.running_pid))
    |> Map.put(:pendingJobs, pending_count(materializer))
    |> Map.put(:pendingChangedHours, native_get(actual, :dirtyHours, 0))
    |> Map.put(:pendingDeletedHours, native_get(actual, :deletedHours, 0))
    |> Map.put(:flushWaiters, length(state.flush_waiters))
    |> Map.put(:startupMigration, PreviewActualIndexStartupMigration.status())
    |> Map.put(:native, native)
  end

  defp native_stats do
    FFmpegIngest.actual_index_pidx_stats()
  end

  defp pending_count(%{} = materializer) do
    native_get(materializer, :pendingHours, 0) + native_get(materializer, :pendingCameras, 0)
  end

  defp pending_count(_materializer), do: 0

  defp native_result_to_ok(%{} = result) do
    case native_get(result, :status) do
      "ok" -> :ok
      :ok -> :ok
      status when not is_nil(status) -> {:error, status}
      nil -> {:error, result}
    end
  end

  defp native_result_to_ok(other), do: {:error, other}

  defp merge_native_materialize_results(acc, result) when is_map(result) do
    %{
      acc
      | attempted: acc.attempted + native_get(result, :attempted, 0),
        written: acc.written + native_get(result, :written, 0),
        failed: acc.failed + native_get(result, :failed, 0),
        errors: acc.errors ++ List.wrap(native_get(result, :errors, []))
    }
  end

  defp merge_native_materialize_results(acc, other) do
    %{acc | failed: acc.failed + 1, errors: [inspect(other) | acc.errors]}
  end

  defp empty_materialize_result do
    %{attempted: 0, written: 0, failed: 0, errors: [], batchMs: 0}
  end

  defp result_errors(%{} = result) do
    case List.wrap(native_get(result, :errors, [])) do
      [] -> nil
      errors -> errors |> Enum.join("; ") |> truncate_error()
    end
  end

  defp result_errors(_result), do: nil

  defp native_get(map, key, default \\ nil)

  defp native_get(%{} = map, key, default) when is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key), default))
  end

  defp native_get(_map, _key, default), do: default

  defp format_reason(reason) do
    reason
    |> inspect(limit: 20, printable_limit: 500)
    |> truncate_error()
  end

  defp truncate_error(text) when is_binary(text) do
    if String.length(text) > 1_000 do
      String.slice(text, 0, 1_000) <> "..."
    else
      text
    end
  end

  defp normalize_hour_keys(hour_keys) do
    hour_keys
    |> List.wrap()
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
  end

  defp normalize_format(format) when format in [:mp4, :jpg], do: format
  defp normalize_format("mp4"), do: :mp4
  defp normalize_format("jpg"), do: :jpg
  defp normalize_format(_format), do: :invalid

  defp writer_id(%Volume{} = volume, opts) do
    Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)
  end

  defp actual_ttl_ms(opts), do: Keyword.get(opts, :pidx_actual_ttl_ms, @default_actual_ttl_ms)

  defp disk_mirror_ttl_ms(opts),
    do: Keyword.get(opts, :pidx_disk_mirror_ttl_ms, @default_disk_mirror_ttl_ms)

  defp materializer_limit(opts),
    do: Keyword.get(opts, :pidx_materializer_limit, @default_materializer_limit)

  defp materializer_opts(opts) do
    [
      writer_id: Keyword.get(opts, :writer_id),
      pidx_actual_ttl_ms: actual_ttl_ms(opts),
      pidx_disk_mirror_ttl_ms: disk_mirror_ttl_ms(opts),
      pidx_materializer_limit: materializer_limit(opts)
    ]
  end

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry), do: nil
end
