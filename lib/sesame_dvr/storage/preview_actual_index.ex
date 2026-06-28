defmodule SesameDvr.Storage.PreviewActualIndex do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.HourIndex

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
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         %Volume{} = volume <- Config.storage_volume(config, volume_id),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry) do
      result =
        FFmpegIngest.actual_index_pidx_upsert_preview(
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

  def flush(timeout \\ 30_000) do
    GenServer.call(__MODULE__, :flush, timeout)
  catch
    :exit, _reason -> materialize_pending()
  end

  def stats(timeout \\ 100) do
    case Process.whereis(__MODULE__) do
      nil -> stats_snapshot(nil)
      _pid -> GenServer.call(__MODULE__, :stats, timeout)
    end
  catch
    :exit, _reason -> stats_snapshot(nil)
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
         changedHours: 0,
         deletedHours: 0,
         failures: 0,
         batches: 0,
         lastBatchMs: 0,
         maxBatchMs: 0,
         lastError: nil
       }
     }}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, stats_snapshot(state), state}
  end

  def handle_call(:flush, from, state) do
    state = %{state | flush_waiters: [from | state.flush_waiters]}
    {:noreply, maybe_start_worker(state)}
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
      |> maybe_start_worker()

    {:noreply, state}
  end

  def handle_cast(:materialize, state) do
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

  defp materialize_pending(opts \\ []) do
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

  defp maybe_start_worker(%{running_pid: pid} = state) when is_pid(pid), do: state

  defp maybe_start_worker(state) do
    parent = self()

    case start_worker(fn ->
           send(parent, {__MODULE__, :worker_done, self(), safe_materialize_pending()})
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

  defp safe_materialize_pending do
    materialize_pending()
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

  defp stats_snapshot(nil) do
    native_stats()
    |> Map.put_new(:status, :ok)
    |> Map.put_new(:running, false)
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
