defmodule SesameDvr.Native.FFmpegIngest do
  @moduledoc false

  alias SesameDvr.License
  alias SesameDvr.Version

  @on_load :load_nif
  @raw_file_io_async_timeout_ms 120_000

  @type ingest_ref :: reference()

  def available? do
    case version() do
      version when is_binary(version) -> version != ""
      _other -> false
    end
  rescue
    _error -> false
  end

  def version, do: nif_version()

  def native_io_gateway_acquire(class, volume_id, bytes)
      when (is_atom(class) or is_binary(class)) and is_integer(bytes) do
    case nif_native_io_gateway_acquire(
           to_string(class),
           to_string(volume_id || ""),
           max(bytes, 1)
         ) do
      {:ok, permit} -> {:ok, permit}
      :busy -> :busy
      :disabled -> :disabled
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :disabled
  catch
    :exit, _reason -> :disabled
  end

  def native_io_gateway_release(permit) do
    nif_native_io_gateway_release(permit)
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  # Teaches the native gateway which physical device each volume id lives on
  # (st_dev of the volume root), so per-volume pressure caps follow physical
  # disks instead of config names. Fail-open: ids whose root does not stat
  # keep string-keyed accounting.
  def native_io_gateway_register_volumes(volumes) when is_list(volumes) do
    volumes =
      for {id, root} <- volumes, is_binary(id) and id != "" and is_binary(root) and root != "" do
        {id, root}
      end

    case nif_native_io_gateway_register_volumes(volumes) do
      {:ok, registered} when is_integer(registered) -> {:ok, registered}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :disabled
  catch
    :exit, _reason -> :disabled
  end

  def native_io_gateway_stats do
    case nif_native_io_gateway_stats() do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def native_disk_flow_counters do
    case nif_native_disk_flow_counters() do
      %{} = counters -> counters
      _other -> %{}
    end
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  def native_archive_stream_counters do
    case nif_native_archive_stream_counters() do
      counters when is_list(counters) -> counters
      _other -> []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  def native_archive_stream_counter(camera_name) when is_binary(camera_name) do
    case nif_native_archive_stream_counter(camera_name) do
      %{} = counter -> counter
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  def native_archive_stream_counter(_camera_name), do: nil

  def update_archive_target_plan(camera_name, archive_target_plan_json)
      when is_binary(camera_name) and is_binary(archive_target_plan_json) do
    case nif_update_archive_target_plan(camera_name, archive_target_plan_json) do
      %{} = result -> {:ok, result}
      {:error, reason} -> {:error, reason}
      other -> {:error, other}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def update_archive_target_plan(_camera_name, _archive_target_plan_json),
    do: {:error, :invalid_arguments}

  def native_disk_flow_reset! do
    nif_native_disk_flow_reset()
    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def native_hour_index_stats do
    case nif_native_hour_index_stats() do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_state_stats(ttl_config \\ %{}) do
    case nif_actual_index_state_stats(
           normalize_int(Map.get(ttl_config, :hidx_actual_head_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_tail_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_max_entries), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_max_entries), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_max_entries), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_max_entries), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_max_bytes), 0)
         ) do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_configure_hidx_materializer(config) when is_map(config) do
    case nif_actual_index_configure_hidx_materializer(
           bool_value(config, :actual_index_hidx_materializer_enabled, true),
           int_value(config, :actual_index_hidx_materializer_interval_ms, 2_000),
           int_value(config, :actual_index_hidx_materializer_limit, 256),
           int_value(config, :actual_index_hidx_actual_tail_ttl_ms, 0),
           int_value(config, :actual_index_hidx_disk_mirror_ttl_ms, 0),
           bool_value(config, :actual_index_cidx_recovery_hint_enabled, true)
         ) do
      :ok -> :ok
      other -> {:error, other}
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def actual_index_configure_cidx_materializer(config) when is_map(config) do
    case nif_actual_index_configure_cidx_materializer(
           bool_value(config, :actual_index_cidx_materializer_enabled, true),
           int_value(config, :actual_index_cidx_materializer_interval_ms, 5_000),
           int_value(config, :actual_index_cidx_materializer_limit, 512)
         ) do
      :ok -> :ok
      other -> {:error, other}
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def actual_index_drain_materializers(timeout_ms, config \\ %{}) when is_map(config) do
    case nif_actual_index_drain_materializers(
           normalize_int(timeout_ms, 60_000),
           int_value(config, :actual_index_hidx_materializer_limit, 256),
           int_value(config, :actual_index_hidx_actual_tail_ttl_ms, 0),
           int_value(config, :actual_index_hidx_disk_mirror_ttl_ms, 0),
           int_value(config, :actual_index_cidx_materializer_limit, 512)
         ) do
      %{} = result -> result
      other -> %{status: "error", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_segment_committed(
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        segment_id,
        path,
        unix_ms,
        duration_ms,
        bytes,
        duration_exact \\ true,
        duration_from_wall_clock \\ false,
        layout \\ "archive_fmp4",
        init_byterange_offset \\ -1,
        init_byterange_length \\ -1,
        segment_byterange_offset \\ -1,
        segment_byterange_length \\ -1,
        base_decode_time \\ -1,
        fragment_count \\ 0,
        init_signature \\ "",
        loaded_from \\ "ingest",
        hidx_actual_ttl_ms \\ 0,
        cidx_actual_ttl_ms \\ 0,
        durable_indexed \\ true,
        payload_ref \\ "",
        payload_bytes \\ 0,
        writer_id \\ "",
        cidx_path \\ ""
      ) do
    case nif_actual_index_segment_committed(
           to_string(volume_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(volume_root || ""),
           to_string(hour_path || ""),
           to_string(hidx_path || ""),
           to_string(segment_id || ""),
           to_string(path || ""),
           normalize_int(unix_ms, 0),
           normalize_int(duration_ms, 0),
           normalize_int(bytes, 0),
           duration_exact == true,
           duration_from_wall_clock == true,
           to_string(layout || "archive_fmp4"),
           normalize_int(init_byterange_offset, -1),
           normalize_int(init_byterange_length, -1),
           normalize_int(segment_byterange_offset, -1),
           normalize_int(segment_byterange_length, -1),
           normalize_int(base_decode_time, -1),
           normalize_int(fragment_count, 0),
           to_string(init_signature || ""),
           to_string(loaded_from || "ingest"),
           0,
           normalize_hidx_header_context(nil),
           normalize_int(hidx_actual_ttl_ms, 0),
           normalize_int(cidx_actual_ttl_ms, 0),
           0,
           0,
           0,
           0,
           [],
           %{
             durable_indexed: durable_indexed == true,
             payload_ref: to_string(payload_ref || ""),
             payload_bytes: normalize_int(payload_bytes, 0),
             writer_id: to_string(writer_id || ""),
             cidx_path: to_string(cidx_path || "")
           }
         ) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def segment_commit(
        volume_id,
        camera,
        hour_key,
        volume_root,
        writer_id,
        cidx_path,
        hour_path,
        hidx_path,
        segment_id,
        path,
        unix_ms,
        duration_ms,
        bytes,
        duration_exact \\ true,
        duration_from_wall_clock \\ false,
        layout \\ "archive_fmp4",
        init_byterange_offset \\ -1,
        init_byterange_length \\ -1,
        segment_byterange_offset \\ -1,
        segment_byterange_length \\ -1,
        base_decode_time \\ -1,
        fragment_count \\ 0,
        init_signature \\ "",
        loaded_from \\ "ingest",
        hidx_actual_ttl_ms \\ 0,
        cidx_actual_ttl_ms \\ 0,
        durable_indexed \\ true,
        payload_ref \\ "",
        payload_bytes \\ 0,
        payload \\ ""
      ) do
    payload = if is_binary(payload), do: payload, else: ""

    case nif_segment_commit(
           to_string(volume_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(cidx_path || ""),
           to_string(hour_path || ""),
           to_string(hidx_path || ""),
           to_string(segment_id || ""),
           to_string(path || ""),
           normalize_int(unix_ms, 0),
           normalize_int(duration_ms, 0),
           normalize_int(bytes, 0),
           duration_exact == true,
           duration_from_wall_clock == true,
           to_string(layout || "archive_fmp4"),
           normalize_int(init_byterange_offset, -1),
           normalize_int(init_byterange_length, -1),
           normalize_int(segment_byterange_offset, -1),
           normalize_int(segment_byterange_length, -1),
           normalize_int(base_decode_time, -1),
           normalize_int(fragment_count, 0),
           to_string(init_signature || ""),
           to_string(loaded_from || "ingest"),
           0,
           normalize_hidx_header_context(nil),
           normalize_int(hidx_actual_ttl_ms, 0),
           normalize_int(cidx_actual_ttl_ms, 0),
           0,
           0,
           0,
           0,
           [],
           durable_indexed == true,
           to_string(payload_ref || ""),
           normalize_int(payload_bytes, 0),
           payload
         ) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_hidx_hour_snapshot(
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        writer_id \\ "",
        cidx_path \\ "",
        hidx_actual_ttl_ms \\ 0,
        hidx_disk_mirror_ttl_ms \\ 0,
        cidx_actual_ttl_ms \\ 0,
        hidx_absent_as_deleted? \\ false
      ) do
    case nif_actual_index_hidx_hour_snapshot(
           to_string(volume_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(volume_root || ""),
           to_string(hour_path || ""),
           to_string(hidx_path || ""),
           to_string(writer_id || ""),
           to_string(cidx_path || ""),
           normalize_int(hidx_actual_ttl_ms, 0),
           normalize_int(hidx_disk_mirror_ttl_ms, 0),
           normalize_int(cidx_actual_ttl_ms, 0),
           hidx_absent_as_deleted? == true
         ) do
      %{} = snapshot -> snapshot
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error in ErlangError ->
      case error.original do
        :nif_not_loaded -> :unavailable
        reason -> {:error, {:native_actual_index_repair_failed, reason}}
      end

    error ->
      {:error, {:native_actual_index_repair_failed, Exception.message(error)}}
  catch
    :exit, {:nif_not_loaded, _} -> :unavailable
    :exit, reason -> {:error, {:native_actual_index_repair_exit, reason}}
  end

  def actual_index_retention_candidates(volume_id, camera, cutoff_ms, limit) do
    case nif_actual_index_retention_candidates(
           to_string(volume_id || ""),
           to_string(camera || ""),
           normalize_int(cutoff_ms, 0),
           normalize_int(limit, 0)
         ) do
      candidates when is_list(candidates) -> candidates
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_retention_hour_candidates(volume_id, camera, hour_key, cutoff_ms, limit) do
    case nif_actual_index_retention_hour_candidates(
           to_string(volume_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           normalize_int(cutoff_ms, 0),
           normalize_int(limit, 0)
         ) do
      candidates when is_list(candidates) -> candidates
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_retention_plan(requests, ttl_config \\ %{}) when is_list(requests) do
    case nif_actual_index_retention_plan(
           requests,
           normalize_int(Map.get(ttl_config, :hidx_actual_head_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_tail_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_max_entries), 0),
           normalize_int(Map.get(ttl_config, :hidx_actual_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_max_entries), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_max_entries), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_max_bytes), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_max_entries), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_max_bytes), 0)
         ) do
      plan when is_list(plan) -> plan
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_hour_known?(volume_id, camera, hour_key) do
    nif_actual_index_hour_known(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(hour_key || "")
    )
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def actual_index_mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id) do
    nif_actual_index_mark_delete_queued(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(hour_key || ""),
      segment_ids |> List.wrap() |> Enum.filter(&is_binary/1),
      to_string(delete_task_id || "")
    )
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_mark_hour_delete_queued(
        volume_id,
        camera,
        hour_key,
        delete_task_id,
        cidx_actual_ttl_ms \\ 0
      ) do
    nif_actual_index_mark_hour_delete_queued(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(hour_key || ""),
      to_string(delete_task_id || ""),
      normalize_int(cidx_actual_ttl_ms, 0)
    )
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_mark_delete_queued_batch(entries, cidx_actual_ttl_ms \\ 0)

  def actual_index_mark_delete_queued_batch(entries, cidx_actual_ttl_ms) when is_list(entries) do
    nif_actual_index_mark_delete_queued_batch(entries, normalize_int(cidx_actual_ttl_ms, 0))
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_mark_delete_queued_batch(_entries, _cidx_actual_ttl_ms), do: 0

  def actual_index_mark_delete_active(delete_task_id) do
    nif_actual_index_mark_delete_active(to_string(delete_task_id || ""))
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_mark_delete_done(delete_task_id) do
    nif_actual_index_mark_delete_done(to_string(delete_task_id || ""))
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_retention_delete_batch(
        entries,
        hidx_actual_tail_ttl_ms \\ 0,
        cidx_actual_ttl_ms \\ 0
      )

  def actual_index_retention_delete_batch(entries, hidx_actual_tail_ttl_ms, cidx_actual_ttl_ms)
      when is_list(entries) do
    hidx_actual_tail_ttl_ms = normalize_int(hidx_actual_tail_ttl_ms, 0)
    cidx_actual_ttl_ms = normalize_int(cidx_actual_ttl_ms, 0)

    case actual_index_retention_delete_batch_async(
           entries,
           hidx_actual_tail_ttl_ms,
           cidx_actual_ttl_ms
         ) do
      :unavailable ->
        normalize_actual_index_retention_delete_batch_result(
          nif_actual_index_retention_delete_batch(
            entries,
            hidx_actual_tail_ttl_ms,
            cidx_actual_ttl_ms
          )
        )

      result ->
        result
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_retention_delete_batch(
        _entries,
        _hidx_actual_tail_ttl_ms,
        _cidx_actual_ttl_ms
      ),
      do: :unavailable

  defp normalize_actual_index_retention_delete_batch_result({:ok, marked, failures})
       when is_integer(marked) and is_list(failures),
       do: {:ok, %{marked: marked, failures: failures}}

  defp normalize_actual_index_retention_delete_batch_result({:error, reason}),
    do: {:error, reason}

  defp normalize_actual_index_retention_delete_batch_result(other),
    do: {:error, {:unexpected_result, other}}

  def actual_index_mark_delete_failed(delete_task_id) do
    nif_actual_index_mark_delete_failed(to_string(delete_task_id || ""))
  rescue
    _error -> 0
  catch
    :exit, _reason -> 0
  end

  def actual_index_mark_hour_deleted(
        volume_id,
        camera,
        hour_key,
        hidx_actual_tail_ttl_ms \\ 0,
        cidx_actual_ttl_ms \\ 0
      ) do
    nif_actual_index_mark_hour_deleted(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(hour_key || ""),
      normalize_int(hidx_actual_tail_ttl_ms, 0),
      normalize_int(cidx_actual_ttl_ms, 0)
    )
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def actual_index_cidx_restore_entries(entries) when is_list(entries) do
    nif_actual_index_cidx_restore_entries(entries)
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_cidx_camera_snapshot(
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms \\ 0,
        cidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_cidx_camera_snapshot(
           to_string(volume_id || ""),
           to_string(camera || ""),
           to_string(volume_root || ""),
           to_string(camera_path || ""),
           to_string(cidx_path || ""),
           normalize_int(cidx_actual_ttl_ms, 0),
           normalize_int(cidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = snapshot -> snapshot
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_cidx_latest_by_camera(camera_names) when is_list(camera_names) do
    case nif_actual_index_cidx_latest_by_camera(Enum.filter(camera_names, &is_binary/1)) do
      %{} = latest -> latest
      _other -> %{}
    end
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  def actual_index_cidx_latest_by_camera(_camera_names), do: %{}

  def actual_index_cidx_ensure_loaded(
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms \\ 0,
        cidx_disk_mirror_ttl_ms \\ 0
      ) do
    nif_actual_index_cidx_ensure_loaded(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(volume_root || ""),
      to_string(camera_path || ""),
      to_string(cidx_path || ""),
      normalize_int(cidx_actual_ttl_ms, 0),
      normalize_int(cidx_disk_mirror_ttl_ms, 0)
    )
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def actual_index_cidx_ensure_disk_baseline(
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms \\ 0,
        cidx_disk_mirror_ttl_ms \\ 0
      ) do
    nif_actual_index_cidx_ensure_disk_baseline(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(volume_root || ""),
      to_string(camera_path || ""),
      to_string(cidx_path || ""),
      normalize_int(cidx_actual_ttl_ms, 0),
      normalize_int(cidx_disk_mirror_ttl_ms, 0)
    )
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def actual_index_cidx_recovery_hint_rotate(volume_root) do
    case nif_actual_index_cidx_recovery_hint_rotate(to_string(volume_root || "")) do
      files when is_list(files) -> Enum.filter(files, &is_binary/1)
      _other -> []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  def actual_index_hidx_ack_materialized(
        volume_id,
        camera,
        hour_key,
        generation,
        disk_header \\ nil,
        hidx_disk_mirror_ttl_ms \\ 0
      ) do
    nif_actual_index_hidx_ack_materialized(
      to_string(volume_id || ""),
      to_string(camera || ""),
      to_string(hour_key || ""),
      normalize_int(generation, 0),
      normalize_hidx_header_context(disk_header),
      normalize_int(hidx_disk_mirror_ttl_ms, 0)
    )
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def actual_index_pidx_upsert_preview(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        unix_ms,
        format,
        source_segment_unix_ms \\ -1,
        source_segment_path \\ "",
        settings_hash \\ "",
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_upsert_preview(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(preview_path || ""),
           normalize_int(unix_ms, 0),
           to_string(format || "jpg"),
           normalize_int(source_segment_unix_ms, -1),
           to_string(source_segment_path || ""),
           to_string(settings_hash || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_replace_latest_preview(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        unix_ms,
        format,
        source_segment_unix_ms \\ -1,
        source_segment_path \\ "",
        settings_hash \\ "",
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_replace_latest_preview(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(preview_path || ""),
           normalize_int(unix_ms, 0),
           to_string(format || "jpg"),
           normalize_int(source_segment_unix_ms, -1),
           to_string(source_segment_path || ""),
           to_string(settings_hash || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_retention_cleanup(
        volume_id,
        volume_root,
        writer_id,
        camera,
        changed_hour_keys,
        deleted_hour_keys,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_retention_cleanup(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           normalize_string_list(changed_hour_keys),
           normalize_string_list(deleted_hour_keys),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_retention_plan(
        volume_id,
        volume_root,
        writer_id,
        camera,
        cutoff_ms,
        limit,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_retention_plan(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           normalize_int(cutoff_ms, 0),
           normalize_int(limit, 0),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      tasks when is_list(tasks) -> tasks
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def actual_index_pidx_hour_snapshot(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_dir_abs,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_hour_snapshot(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(preview_dir_abs || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_camera_snapshot(
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_camera_snapshot(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_migrate_legacy_camera(
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_migrate_legacy_camera(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_latest_preview(camera, format) do
    case nif_actual_index_pidx_latest_preview(
           to_string(camera || ""),
           to_string(format || "jpg")
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_nearest_preview(camera, unix_ms, format, window_ms) do
    case nif_actual_index_pidx_nearest_preview(
           to_string(camera || ""),
           normalize_int(unix_ms, 0),
           to_string(format || "jpg"),
           normalize_int(window_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_preview_delete_done(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_preview_delete_done(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(preview_path || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_preview_mark_status(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        status,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_preview_mark_status(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           to_string(hour_key || ""),
           to_string(preview_path || ""),
           to_string(status || "ready"),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_materialize_pending(
        limit \\ 128,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_materialize_pending(
           normalize_int(limit, 128),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{attempted: 0, written: 0, failed: 0, errors: [inspect(other)]}
    end
  rescue
    _error -> %{attempted: 0, written: 0, failed: 0, errors: ["unavailable"]}
  catch
    :exit, _reason -> %{attempted: 0, written: 0, failed: 0, errors: ["unavailable"]}
  end

  def actual_index_pidx_stats do
    case nif_actual_index_pidx_stats() do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_rebuild_camera_from_daily_index(
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms \\ 0,
        pidx_disk_mirror_ttl_ms \\ 0
      ) do
    case nif_actual_index_pidx_rebuild_camera_from_daily_index(
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           to_string(camera || ""),
           normalize_int(pidx_actual_ttl_ms, 0),
           normalize_int(pidx_disk_mirror_ttl_ms, 0)
         ) do
      %{} = result -> result
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def actual_index_pidx_reset_for_test do
    nif_actual_index_pidx_reset_for_test()
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def actual_index_note_legacy_direct_usage(kind) do
    nif_actual_index_note_legacy_direct_usage(to_string(kind || "read"))
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def actual_index_repair_volume(
        mode,
        volume_id,
        volume_root,
        writer_id,
        camera_names,
        progress_pid,
        progress_ref,
        segment_duration_ms,
        ttl_config \\ %{}
      )
      when is_list(camera_names) and is_pid(progress_pid) do
    case nif_actual_index_repair_volume(
           to_string(mode || "hour-indexes"),
           to_string(volume_id || ""),
           to_string(volume_root || ""),
           to_string(writer_id || ""),
           Enum.filter(camera_names, &is_binary/1),
           progress_pid,
           to_string(progress_ref || ""),
           normalize_int(segment_duration_ms, 4_000),
           normalize_int(Map.get(ttl_config, :hidx_actual_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :hidx_disk_mirror_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_actual_ttl_ms), 0),
           normalize_int(Map.get(ttl_config, :cidx_disk_mirror_ttl_ms), 0)
         ) do
      %{} = report -> report
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def configure_native_io_gateway(config) when is_map(config) do
    case nif_native_io_gateway_configure(
           int_value(config, :native_io_gateway_global_max_active_writes, 256),
           int_value(config, :native_io_gateway_volume_max_active_writes, 32),
           int_value(config, :native_io_gateway_global_max_queued, 0),
           int_value(config, :native_io_gateway_volume_max_queued, 0),
           int_value(config, :native_io_gateway_global_max_queued_bytes, 0),
           int_value(config, :native_io_gateway_volume_max_queued_bytes, 0),
           int_value(config, :native_io_gateway_global_max_inflight_bytes, 64 * 1024 * 1024),
           int_value(config, :native_io_gateway_volume_max_inflight_bytes, 8 * 1024 * 1024),
           int_value(config, :native_io_gateway_archive_write_acquire_timeout_ms, 0),
           int_value(config, :native_io_gateway_archive_write_weight, 16),
           int_value(config, :native_io_gateway_archive_commit_weight, 4),
           int_value(config, :native_io_gateway_index_write_weight, 3),
           int_value(config, :native_io_gateway_delete_file_weight, 2),
           int_value(config, :native_io_gateway_delete_dir_weight, 1),
           int_value(config, :native_io_gateway_repair_background_weight, 1),
           int_value(config, :native_io_gateway_preview_jpeg_weight, 1)
         ) do
      :ok -> :ok
      other -> {:error, other}
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def configure_direct_archive(config) when is_map(config) do
    case nif_direct_archive_configure(
           config_value(config, :direct_archive_video_timeline_repair_mode, "auto")
           |> to_string(),
           int_value(config, :direct_archive_segment_close_jitter_ms, 0),
           bool_value(config, :native_direct_write_cpu_profile_enabled, false),
           bool_value(config, :native_direct_archive_mux_guard_enabled, true),
           bool_value(config, :direct_archive_writeback_pipeline_enabled, true),
           int_value(config, :direct_archive_writeback_chunk_bytes, 16 * 1024 * 1024)
         ) do
      :ok -> :ok
      other -> {:error, other}
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  def live_buffer_payload_get(payload_ref) when is_binary(payload_ref) do
    case nif_live_buffer_payload_get(payload_ref) do
      {:ok, payload} when is_binary(payload) -> {:ok, payload}
      :missing -> :missing
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def live_buffer_payload_put(payload) when is_binary(payload) do
    case nif_live_buffer_payload_put(payload) do
      {:ok, payload_ref, payload_bytes} when is_binary(payload_ref) ->
        {:ok, %{payload_ref: payload_ref, payload_bytes: normalize_int(payload_bytes, 0)}}

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def live_buffer_payload_release(payload_ref) when is_binary(payload_ref) do
    emit_live_buffer_payload_release_probe(payload_ref)

    case nif_live_buffer_payload_release(payload_ref) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  if Code.ensure_loaded?(Mix) and Mix.env() == :test do
    defp emit_live_buffer_payload_release_probe(payload_ref) do
      probe =
        Process.get({__MODULE__, :live_buffer_payload_release_probe}) ||
          Application.get_env(:sesame_dvr, :live_buffer_payload_release_probe)

      case probe do
        pid when is_pid(pid) ->
          send(pid, {__MODULE__, :live_buffer_payload_release, payload_ref})

        _other ->
          :ok
      end

      :ok
    end
  else
    defp emit_live_buffer_payload_release_probe(_payload_ref), do: :ok
  end

  def live_buffer_payload_stats do
    case nif_live_buffer_payload_stats() do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def raw_file_write(path, payload, append? \\ false)
      when is_binary(path) and is_binary(payload) and is_boolean(append?) do
    normalize_raw_file_result(nif_raw_file_write(path, payload, append?))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_pwrite(path, writes) when is_binary(path) and is_list(writes) do
    case raw_file_pwrite_async(path, writes) do
      :unavailable -> normalize_raw_file_result(nif_raw_file_pwrite(path, writes))
      result -> result
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_pwrite_batch(batch) when is_list(batch) do
    case nif_raw_file_pwrite_batch_async(batch) do
      {:ok, request_id} when is_integer(request_id) ->
        receive do
          {:sesame_dvr_raw_file_io_result, ^request_id, result} ->
            normalize_raw_file_result(result)
        after
          @raw_file_io_async_timeout_ms ->
            {:error, :timeout}
        end

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def cidx_patch_batch(requests) when is_list(requests) do
    normalize_cidx_patch_result(nif_cidx_patch_batch(requests))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def hidx_prefix_trim_enqueue(path, volume_id, header, deleted_count)
      when is_binary(path) and is_map(header) and is_integer(deleted_count) do
    case nif_hidx_prefix_trim_enqueue(
           path,
           normalize_hidx_volume_id(volume_id),
           hidx_uint(header, :generation),
           hidx_uint(header, :live_count),
           hidx_i64(header, :created_at_unix),
           hidx_i64(header, :updated_at_unix),
           hidx_optional_i64(header, :from_unix_ms),
           hidx_optional_i64(header, :to_unix_ms),
           hidx_optional_i64(header, :latest_segment_unix_ms),
           hidx_uint(header, :bytes_total),
           hidx_uint(header, :flags),
           hidx_uint(header, :layout),
           Map.fetch!(header, :coverage_bitmap),
           deleted_count
         ) do
      {:ok, returned_header} ->
        {:ok, hidx_header_from_native(returned_header)}

      :ok ->
        :ok

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def cidx_intent_enqueue(intent) do
    case nif_cidx_intent_enqueue(intent) do
      :ok -> :ok
      {:ok, _result} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def cidx_intent_flush(max_groups, max_workers \\ 1, max_workers_per_volume \\ 1)
      when is_integer(max_groups) and is_integer(max_workers) and
             is_integer(max_workers_per_volume) do
    case nif_cidx_intent_flush(max_groups, max(max_workers, 1), max(max_workers_per_volume, 1)) do
      {:ok, results, stats} when is_list(results) -> {:ok, results, stats}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def cidx_intent_stats do
    case nif_cidx_intent_stats() do
      {:ok, stats} -> {:ok, stats}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def preview_intent_enqueue(intent) do
    case nif_preview_intent_enqueue(intent) do
      :ok -> :ok
      {:ok, _result} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def preview_intent_configure(max_workers, max_workers_per_volume \\ 1, max_retries \\ 1)
      when is_integer(max_workers) and is_integer(max_workers_per_volume) and
             is_integer(max_retries) do
    case nif_preview_intent_configure(
           max(max_workers, 1),
           max(max_workers_per_volume, 1),
           max(max_retries, 0)
         ) do
      :ok -> :ok
      {:ok, _result} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def preview_intent_flush(max_jobs, max_workers \\ 1, max_workers_per_volume \\ 1)
      when is_integer(max_jobs) and is_integer(max_workers) and
             is_integer(max_workers_per_volume) do
    case nif_preview_intent_flush(max_jobs, max(max_workers, 1), max(max_workers_per_volume, 1)) do
      {:ok, results, stats} when is_list(results) -> {:ok, results, stats}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def preview_intent_stats do
    case nif_preview_intent_stats() do
      {:ok, stats} -> {:ok, decode_preview_intent_stats(stats)}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rename(source, target) when is_binary(source) and is_binary(target) do
    normalize_raw_file_result(nif_raw_file_rename(source, target))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rename_noreplace(source, target) when is_binary(source) and is_binary(target) do
    normalize_raw_file_result(nif_raw_file_rename_noreplace(source, target))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rm(path) when is_binary(path) do
    normalize_raw_file_result(nif_raw_file_rm(path))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rmdir(path) when is_binary(path) do
    normalize_raw_file_result(nif_raw_file_rmdir(path))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rm_rf(path) when is_binary(path) do
    normalize_raw_file_result(nif_raw_file_rm_rf(path))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def raw_file_rm_batch(paths, recursive?) when is_list(paths) and is_boolean(recursive?) do
    paths = Enum.map(paths, &to_string/1)

    case raw_file_rm_batch_async(paths, recursive?) do
      :unavailable -> normalize_raw_file_result(nif_raw_file_rm_batch(paths, recursive?))
      result -> result
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp normalize_raw_file_result(:ok), do: :ok
  defp normalize_raw_file_result(:missing), do: :missing
  defp normalize_raw_file_result({:error, reason}), do: {:error, reason}
  defp normalize_raw_file_result(other), do: {:error, {:unexpected_result, other}}

  defp normalize_cidx_patch_result({:ok, {:ok, results}}) when is_list(results),
    do: {:ok, results}

  defp normalize_cidx_patch_result({:ok, results}) when is_list(results), do: {:ok, results}
  defp normalize_cidx_patch_result({:error, reason}), do: {:error, reason}
  defp normalize_cidx_patch_result(other), do: {:error, {:unexpected_result, other}}

  defp normalize_hidx_volume_id(value) when is_binary(value), do: value
  defp normalize_hidx_volume_id(value) when is_atom(value), do: Atom.to_string(value)
  defp normalize_hidx_volume_id(value), do: to_string(value || "")

  defp hidx_uint(header, key) do
    case Map.get(header, key) do
      value when is_integer(value) and value >= 0 -> value
      _other -> 0
    end
  end

  defp hidx_i64(header, key) do
    case Map.get(header, key) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end

  defp hidx_optional_i64(header, key) do
    case Map.get(header, key) do
      value when is_integer(value) -> value
      _other -> -1
    end
  end

  defp hidx_header_from_native(
         {slot, generation, committed_offset, record_count, live_count, deleted_through_seq,
          created_at_unix, updated_at_unix, from_unix_ms, to_unix_ms, latest_segment_unix_ms,
          bytes_total, flags, layout, coverage_bitmap}
       )
       when is_binary(coverage_bitmap) do
    %{
      slot: slot,
      generation: generation,
      committed_offset: committed_offset,
      record_count: record_count,
      live_count: live_count,
      deleted_through_seq: deleted_through_seq,
      created_at_unix: created_at_unix,
      updated_at_unix: updated_at_unix,
      from_unix_ms: hidx_nullable_i64(from_unix_ms),
      to_unix_ms: hidx_nullable_i64(to_unix_ms),
      latest_segment_unix_ms: hidx_nullable_i64(latest_segment_unix_ms),
      bytes_total: bytes_total,
      flags: flags,
      layout: layout,
      coverage_bitmap: coverage_bitmap
    }
  end

  defp hidx_header_from_native(other),
    do: raise(ArgumentError, "invalid native hidx header: #{inspect(other)}")

  defp hidx_nullable_i64(-1), do: nil
  defp hidx_nullable_i64(value) when is_integer(value), do: value

  defp raw_file_pwrite_async(path, writes) do
    case nif_raw_file_pwrite_async(path, writes) do
      {:ok, request_id} when is_integer(request_id) ->
        receive do
          {:sesame_dvr_raw_file_io_result, ^request_id, result} ->
            normalize_raw_file_result(result)
        after
          @raw_file_io_async_timeout_ms ->
            {:error, :timeout}
        end

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp raw_file_rm_batch_async(paths, recursive?) do
    case nif_raw_file_rm_batch_async(paths, recursive?) do
      {:ok, request_id} when is_integer(request_id) ->
        receive do
          {:sesame_dvr_raw_file_io_result, ^request_id, result} ->
            normalize_raw_file_result(result)
        after
          @raw_file_io_async_timeout_ms ->
            {:error, :timeout}
        end

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp actual_index_retention_delete_batch_async(
         entries,
         hidx_actual_tail_ttl_ms,
         cidx_actual_ttl_ms
       ) do
    case nif_actual_index_retention_delete_batch_async(
           entries,
           hidx_actual_tail_ttl_ms,
           cidx_actual_ttl_ms
         ) do
      {:ok, request_id} when is_integer(request_id) ->
        receive do
          {:sesame_dvr_raw_file_io_result, ^request_id, result} ->
            normalize_actual_index_retention_delete_batch_result(result)
        after
          @raw_file_io_async_timeout_ms ->
            {:error, :timeout}
        end

      {:error, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def license_api_available? do
    case nif_license_status() do
      %{} -> true
      _other -> false
    end
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def anchor_api_available? do
    case nif_anchor_status() do
      %{} -> true
      _other -> false
    end
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def license_load(%{} = status, opts \\ []) do
    case license_load_json(status, opts) do
      :ok -> :ok
      :unavailable -> license_load_from_status(status)
      {:error, :native_context_unavailable} -> license_load_from_status(status)
      other -> other
    end
  end

  defp license_load_from_status(%{} = status) do
    state = license_state_from_status(status)

    case license_load_guard(state) do
      :ok ->
        :ok

      :unavailable ->
        nif_license_load(
          Map.fetch!(state, :valid),
          Map.fetch!(state, :reason),
          Map.fetch!(state, :license_id),
          Map.fetch!(state, :features)
        )

      other ->
        other
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp license_load_json(status, opts) do
    with {:ok, context} <- native_license_context(status, opts) do
      nif_license_load_json(
        Map.fetch!(context, :license_json),
        Map.fetch!(context, :lease_json),
        Map.fetch!(context, :fingerprint),
        Map.fetch!(context, :now),
        Map.fetch!(context, :version_json),
        Map.fetch!(context, :public_keyring_json),
        Map.fetch!(context, :license_required),
        Map.fetch!(context, :lease_required),
        Map.fetch!(context, :lease_grace_seconds),
        Map.fetch!(context, :anchor_required)
      )
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp license_load_guard(state) do
    nif_license_load_guard(
      Map.fetch!(state, :valid),
      Map.fetch!(state, :reason),
      Map.fetch!(state, :license_id),
      Map.fetch!(state, :features),
      Map.fetch!(state, :anchor_required)
    )
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def license_status do
    case nif_license_status() do
      %{} = status -> decode_license_status(status)
      other -> %{loaded: false, valid: false, reason: {:unexpected_result, other}, features: []}
    end
  rescue
    _error -> %{loaded: false, valid: false, reason: "nif_not_loaded", features: []}
  catch
    :exit, _reason -> %{loaded: false, valid: false, reason: "nif_not_loaded", features: []}
  end

  def license_clear do
    nif_license_clear()
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def license_capabilities do
    case nif_license_capabilities() do
      features when is_list(features) -> normalize_license_features(features)
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def license_require_feature(feature) when is_binary(feature) or is_atom(feature) do
    case license_require_any_feature([feature]) do
      {:error, {:feature_disabled, [feature]}} -> {:error, {:feature_disabled, feature}}
      other -> other
    end
  end

  def license_require_any_feature(features) when is_list(features) do
    features = Enum.map(features, &to_string/1)

    case nif_license_require_any_feature(features) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def license_require_limit_available(name, used)
      when (is_binary(name) or is_atom(name)) and is_integer(used) and used >= 0 do
    case nif_license_require_limit_available(to_string(name), used) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def license_error?(reason) when is_binary(reason) do
    reason in [
      "license_not_loaded",
      "license_invalid",
      "license_state_lock_poisoned",
      "missing_license",
      "expired",
      "not_yet_valid",
      "fingerprint_mismatch",
      "license_lease_expired",
      "lease_expired"
    ] or
      String.starts_with?(reason, "feature_disabled:")
  end

  def license_error?({:feature_disabled, _features}), do: true
  def license_error?(_reason), do: false

  def anchor_load(path, expected_sha256 \\ nil, expected_anchor_key_sha256 \\ nil)
      when is_binary(path) do
    result =
      case expected_anchor_key_sha256 do
        key when is_binary(key) and key != "" ->
          nif_anchor_load_with_key(path, expected_sha256 || "", key)

        _other ->
          nif_anchor_load(path, expected_sha256 || "")
      end

    case result do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def anchor_clear do
    nif_anchor_clear()
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def anchor_refresh_handshake do
    case nif_anchor_refresh_handshake() do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def anchor_status do
    case nif_anchor_status() do
      %{} = status -> decode_anchor_status(status)
      other -> %{loaded: false, valid: false, reason: {:unexpected_result, other}}
    end
  rescue
    _error -> %{loaded: false, valid: false, reason: "nif_not_loaded"}
  catch
    :exit, _reason -> %{loaded: false, valid: false, reason: "nif_not_loaded"}
  end

  def hls_playlist_finalize(playlist) when is_binary(playlist) do
    case nif_hls_playlist_finalize(playlist) do
      {:ok, finalized} when is_binary(finalized) -> {:ok, finalized}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> {:ok, playlist}
  catch
    :exit, _reason -> {:ok, playlist}
  end

  def hls_playlist_build_entries(entries, mode, segment_duration, media_sequence)
      when is_list(entries) and is_number(segment_duration) and is_integer(media_sequence) do
    case nif_hls_playlist_build_entries(
           entries,
           to_string(mode),
           segment_duration * 1.0,
           media_sequence
         ) do
      {:ok, playlist} when is_binary(playlist) -> {:ok, playlist}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def start(opts) when is_map(opts) do
    nif_start(
      Map.fetch!(opts, :camera_name),
      Map.fetch!(opts, :source),
      Map.get(opts, :source_type, "direct"),
      Map.get(opts, :fallback_source),
      Map.fetch!(opts, :playlist_path),
      Map.fetch!(opts, :segment_pattern),
      Map.fetch!(opts, :init_filename),
      Map.fetch!(opts, :segment_duration),
      Map.get(opts, :rtsp_transport, legacy_rtsp_transport(opts)),
      Map.get(opts, :copy_audio, true),
      Map.get(opts, :webrtc_fast_start, false),
      Map.get(opts, :audio_codec, "copy"),
      Map.get(opts, :direct_archive_video_timeline_repair_mode, "default"),
      Map.get(opts, :output_mode, "archive_fmp4_direct"),
      Map.get(opts, :archive_target_plan_json, ""),
      Map.get(opts, :target_request_pid),
      Map.get(opts, :commit_event_pid)
    )
  rescue
    error -> {:error, error}
  end

  defp legacy_rtsp_transport(opts) do
    if Map.get(opts, :rtsp_transport_tcp, false), do: "tcp", else: "udp"
  end

  def srt_router_start(opts) when is_map(opts) do
    case nif_srt_router_start(
           Map.get(opts, :bind_host, "0.0.0.0"),
           Map.get(opts, :port, 10_080),
           Map.get(opts, :latency_ms, 120),
           Map.get(opts, :passphrase),
           Map.get(opts, :pbkeylen, 16),
           Map.get(opts, :local_connect_timeout_ms, 10_000),
           Map.get(opts, :event_pid, self())
         ) do
      {:ok, ref} -> {:ok, ref}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def srt_router_set_routes(ref, routes) when is_list(routes) do
    case nif_srt_router_set_routes(ref, routes) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def srt_router_stop(ref, timeout_ms \\ 3_000) do
    case nif_srt_router_stop(ref, timeout_ms) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def srt_router_stats(ref) do
    case nif_srt_router_stats(ref) do
      %{} = stats -> stats
      other -> %{error: inspect(other)}
    end
  rescue
    error -> %{error: inspect(error)}
  catch
    :exit, reason -> %{error: inspect(reason)}
  end

  def stop(ref, timeout_ms \\ 3_000) do
    case nif_stop(ref, timeout_ms) do
      {:ok, _message} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def request_stop(ref) do
    case nif_request_stop(ref) do
      {:ok, _message} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def alive?(ref), do: nif_alive(ref)
  def status(ref), do: nif_status(ref)
  def health(ref), do: decode_health(nif_health(ref))
  def stats(ref), do: decode_stats(nif_stats(ref))

  def ingest_threads do
    nif_ingest_threads()
    |> Enum.flat_map(&decode_ingest_thread/1)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  def ingest_metrics_snapshot do
    nif_ingest_metrics_snapshot()
    |> Enum.map(&decode_stats/1)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  def stop_ingest_thread(native_thread_id) when is_integer(native_thread_id) do
    case nif_stop_ingest_thread(native_thread_id) do
      {:ok, _message} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def resolve_archive_target(request_id, {:ok, target})
      when is_integer(request_id) and is_map(target) do
    nif_resolve_archive_target(
      request_id,
      true,
      Map.get(target, :volume_id) || "",
      Map.get(target, :tmp_path) || "",
      Map.get(target, :segment_path) || "",
      Map.get(target, :relative) || "",
      Map.get(target, :hour_key) || "",
      preview_target_json(Map.get(target, :preview_target) || Map.get(target, "previewTarget")),
      ""
    )
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  def resolve_archive_target(request_id, {:error, reason}) when is_integer(request_id) do
    nif_resolve_archive_target(request_id, false, "", "", "", "", "", "", inspect(reason))
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end

  defp preview_target_json(%{} = target) do
    Jason.encode!(%{
      "mode" => preview_target_string(target, :mode),
      "format" => preview_target_string(target, :format),
      "path" => preview_target_string(target, :path),
      "tmpPath" => preview_target_string(target, :tmp_path),
      "settingsHash" => preview_target_string(target, :settings_hash),
      "duration" => preview_target_number(target, :duration, 0.0),
      "minIntervalMs" => normalize_int(preview_target_value(target, :min_interval_ms), 0),
      "jpegWidth" => normalize_int(preview_target_value(target, :jpeg_width), 0)
    })
  rescue
    _error -> ""
  end

  defp preview_target_json(_target), do: ""

  defp preview_target_string(target, key) do
    case preview_target_value(target, key) do
      value when is_atom(value) -> Atom.to_string(value)
      value when is_binary(value) -> value
      value when is_integer(value) -> Integer.to_string(value)
      value when is_float(value) -> Float.to_string(value)
      _other -> ""
    end
  end

  defp preview_target_number(target, key, default) do
    case preview_target_value(target, key) do
      value when is_integer(value) ->
        value * 1.0

      value when is_float(value) and value == value ->
        value

      value when is_binary(value) ->
        case Float.parse(String.trim(value)) do
          {parsed, ""} -> parsed
          _other -> default
        end

      _other ->
        default
    end
  end

  defp preview_target_value(target, key) do
    camel_key =
      key
      |> Atom.to_string()
      |> Macro.camelize()
      |> then(fn <<first::binary-size(1), rest::binary>> -> String.downcase(first) <> rest end)

    Map.get(target, key) ||
      Map.get(target, Atom.to_string(key)) ||
      Map.get(target, camel_key)
  end

  def export_mp4(input_url, output_path) when is_binary(input_url) and is_binary(output_path) do
    case nif_export_mp4(input_url, output_path) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_mp4_preview(input_url, output_path, duration_seconds)
      when is_binary(input_url) and is_binary(output_path) and
             (is_integer(duration_seconds) or is_float(duration_seconds)) do
    duration_seconds = max(duration_seconds * 1.0, 0.0)

    case nif_export_mp4_preview(input_url, output_path, duration_seconds) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_mp4_preview_from_live_buffer(payload_ref, input_label, duration_seconds)
      when is_binary(payload_ref) and is_binary(input_label) and
             (is_integer(duration_seconds) or is_float(duration_seconds)) do
    duration_seconds = max(duration_seconds * 1.0, 0.0)

    case nif_export_mp4_preview_from_live_buffer(payload_ref, input_label, duration_seconds) do
      {:ok, payload} when is_binary(payload) -> {:ok, payload}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_fmp4_preview(input_url, output_path, duration_seconds)
      when is_binary(input_url) and is_binary(output_path) and
             (is_integer(duration_seconds) or is_float(duration_seconds)) do
    duration_seconds = max(duration_seconds * 1.0, 0.0)

    case nif_export_fmp4_preview(input_url, output_path, duration_seconds) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_fmp4_concat(input_paths, output_path, frame_duration_seconds)
      when is_list(input_paths) and is_binary(output_path) and
             (is_integer(frame_duration_seconds) or is_float(frame_duration_seconds)) do
    input_paths = Enum.filter(input_paths, &is_binary/1)
    frame_duration_seconds = max(frame_duration_seconds * 1.0, 0.0)

    case nif_export_fmp4_concat(input_paths, output_path, frame_duration_seconds) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_fmp4_timelapse_transcode(
        input_paths,
        output_path,
        frame_duration_seconds,
        opts \\ []
      )

  def export_fmp4_timelapse_transcode(input_paths, output_path, frame_duration_seconds, opts)
      when is_list(input_paths) and is_binary(output_path) and
             (is_integer(frame_duration_seconds) or is_float(frame_duration_seconds)) and
             is_list(opts) do
    input_paths = Enum.filter(input_paths, &is_binary/1)
    frame_duration_seconds = max(frame_duration_seconds * 1.0, 0.0)
    max_width = opts |> Keyword.get(:max_width, 1280) |> non_negative_int()
    bit_rate = opts |> Keyword.get(:bit_rate, 0) |> non_negative_int()
    crf = opts |> Keyword.get(:crf, 30) |> non_negative_int() |> min(51)

    case nif_export_fmp4_timelapse_transcode(
           input_paths,
           output_path,
           frame_duration_seconds,
           max_width,
           bit_rate,
           crf
         ) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_jpeg(input_url, output_path, target_width \\ 0)

  def export_jpeg(input_url, output_path, target_width)
      when is_binary(input_url) and is_binary(output_path) and is_integer(target_width) do
    target_width = max(target_width, 0)

    case nif_export_jpeg(input_url, output_path, target_width) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_jpeg_from_live_buffer(payload_ref, input_label, target_width \\ 0)

  def export_jpeg_from_live_buffer(payload_ref, input_label, target_width)
      when is_binary(payload_ref) and is_binary(input_label) and is_integer(target_width) do
    target_width = max(target_width, 0)

    case nif_export_jpeg_from_live_buffer(payload_ref, input_label, target_width) do
      {:ok, payload} when is_binary(payload) -> {:ok, payload}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def segment_index_scan_hour(camera_path, hour_key, hour_path)
      when is_binary(camera_path) and is_binary(hour_key) and is_binary(hour_path) do
    nif_segment_index_scan_hour(camera_path, hour_key, hour_path)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_entry_from_path(camera_path, full_path)
      when is_binary(camera_path) and is_binary(full_path) do
    nif_segment_index_entry_from_path(camera_path, full_path)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_core_entry_from_path(camera_path, full_path)
      when is_binary(camera_path) and is_binary(full_path) do
    nif_segment_index_core_entry_from_path(camera_path, full_path)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_core_entry_from_relative(relative) when is_binary(relative) do
    nif_segment_index_core_entry_from_relative(relative)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_core_parse_segment_filename(filename) when is_binary(filename) do
    nif_segment_index_core_parse_segment_filename(filename)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_ranges_from_entries(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    nif_segment_index_ranges_from_entries(entries, segment_duration * 1.0)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_core_ranges_from_entries(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    nif_segment_index_core_ranges_from_entries(entries, segment_duration * 1.0)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_infer_entry_durations(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    nif_segment_index_infer_entry_durations(entries, segment_duration * 1.0)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_core_infer_entry_durations(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    nif_segment_index_core_infer_entry_durations(entries, segment_duration * 1.0)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_new(camera_name, dvr_root, segment_duration)
      when is_binary(camera_name) and is_binary(dvr_root) and is_number(segment_duration) do
    nif_segment_index_resource_new(camera_name, dvr_root, segment_duration * 1.0)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_from_entries(camera_name, dvr_root, segment_duration, entries)
      when is_binary(camera_name) and is_binary(dvr_root) and is_number(segment_duration) and
             is_list(entries) do
    nif_segment_index_resource_from_entries(
      camera_name,
      dvr_root,
      segment_duration * 1.0,
      entries
    )
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_apply_relative_paths(resource, relative_paths)
      when is_list(relative_paths) do
    nif_segment_index_resource_apply_relative_paths(resource, relative_paths)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_apply_entries(resource, entries) when is_list(entries) do
    nif_segment_index_resource_apply_entries(resource, entries)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_replace_hour(resource, hour_key, relative_paths)
      when is_binary(hour_key) and is_list(relative_paths) do
    nif_segment_index_resource_replace_hour(resource, hour_key, relative_paths)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_replace_hour_entries(resource, hour_key, entries)
      when is_binary(hour_key) and is_list(entries) do
    nif_segment_index_resource_replace_hour_entries(resource, hour_key, entries)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_live_entries(resource, window)
      when is_integer(window) and window >= 0 do
    nif_segment_index_resource_live_entries(resource, window)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_live_playlist(
        resource,
        camera_name,
        init_ranges,
        window,
        segment_duration
      )
      when is_binary(camera_name) and is_list(init_ranges) and is_integer(window) and
             window >= 0 and is_number(segment_duration) do
    nif_segment_index_resource_live_playlist(
      resource,
      camera_name,
      init_ranges,
      window,
      segment_duration * 1.0
    )
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_entries_in_range(resource, from_unix, to_unix)
      when is_integer(from_unix) and is_integer(to_unix) do
    nif_segment_index_resource_entries_in_range(resource, from_unix, to_unix)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_archive_playlist(
        resource,
        camera_name,
        init_ranges,
        from_unix,
        to_unix,
        segment_duration
      )
      when is_binary(camera_name) and is_list(init_ranges) and is_integer(from_unix) and
             is_integer(to_unix) and is_number(segment_duration) do
    nif_segment_index_resource_archive_playlist(
      resource,
      camera_name,
      init_ranges,
      from_unix,
      to_unix,
      segment_duration * 1.0
    )
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_ranges(resource) do
    nif_segment_index_resource_ranges(resource)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_latest(resource) do
    nif_segment_index_resource_latest(resource)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def segment_index_resource_snapshot(resource) do
    nif_segment_index_resource_snapshot(resource)
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def static_image_fmp4_segment(
        camera_name,
        source,
        segment_duration,
        base_decode_time_ms,
        fragment_sequence
      )
      when is_binary(camera_name) and is_binary(source) and is_number(segment_duration) and
             is_integer(base_decode_time_ms) and is_integer(fragment_sequence) do
    case Application.get_env(:sesame_dvr, :static_image_fmp4_segment_fun) do
      fun when is_function(fun, 5) ->
        fun.(camera_name, source, segment_duration, base_decode_time_ms, fragment_sequence)

      _other ->
        case nif_static_image_fmp4_segment(
               camera_name,
               source,
               max(segment_duration * 1.0, 0.1),
               max(base_decode_time_ms, 0),
               fragment_sequence |> max(0) |> min(0xFFFF_FFFF)
             ) do
          {:ok, data} when is_binary(data) -> {:ok, data}
          {:error, reason} -> {:error, reason}
          other -> {:error, {:unexpected_result, other}}
        end
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def webrtc_whep_offer(camera_name, offer_sdp) do
    webrtc_whep_offer(camera_name, offer_sdp, "h264", "none", nil)
  end

  def webrtc_whep_offer(camera_name, offer_sdp, video_codec)
      when is_binary(camera_name) and is_binary(offer_sdp) and is_binary(video_codec) do
    webrtc_whep_offer(camera_name, offer_sdp, video_codec, "none", nil)
  end

  def webrtc_whep_offer(camera_name, offer_sdp, video_codec, audio_codec)
      when is_binary(camera_name) and is_binary(offer_sdp) and is_binary(video_codec) and
             is_binary(audio_codec) do
    webrtc_whep_offer(camera_name, offer_sdp, video_codec, audio_codec, nil)
  end

  def webrtc_whep_offer(camera_name, offer_sdp, video_codec, audio_codec, udp_port_range)
      when is_binary(camera_name) and is_binary(offer_sdp) and is_binary(video_codec) and
             is_binary(audio_codec) do
    {udp_port_min, udp_port_max} = udp_port_range_tuple(udp_port_range)

    case nif_webrtc_whep_offer(
           camera_name,
           offer_sdp,
           video_codec,
           audio_codec,
           udp_port_min,
           udp_port_max
         ) do
      {:ok, session_id, answer_sdp}
      when is_binary(session_id) and is_binary(answer_sdp) and session_id != "" ->
        {:ok, %{session_id: session_id, answer_sdp: answer_sdp}}

      {:error, _session_id, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def webrtc_static_image_whep_offer(camera_name, source, offer_sdp, udp_port_range \\ nil)
      when is_binary(camera_name) and is_binary(source) and is_binary(offer_sdp) do
    {udp_port_min, udp_port_max} = udp_port_range_tuple(udp_port_range)

    case nif_webrtc_static_image_whep_offer(
           camera_name,
           source,
           offer_sdp,
           udp_port_min,
           udp_port_max
         ) do
      {:ok, session_id, answer_sdp}
      when is_binary(session_id) and is_binary(answer_sdp) and session_id != "" ->
        {:ok, %{session_id: session_id, answer_sdp: answer_sdp}}

      {:error, _session_id, reason} ->
        {:error, reason}

      other ->
        {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def webrtc_add_ice_candidate(camera_name, session_id, candidate, opts \\ [])
      when is_binary(camera_name) and is_binary(session_id) and is_binary(candidate) and
             is_list(opts) do
    case nif_webrtc_add_ice_candidate(
           camera_name,
           session_id,
           candidate,
           optional_string(Keyword.get(opts, :sdp_mid)),
           optional_mline_index(Keyword.get(opts, :sdp_mline_index)),
           optional_string(Keyword.get(opts, :username_fragment))
         ) do
      {:ok, ""} -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  defp optional_string(value) when is_binary(value), do: value
  defp optional_string(_value), do: ""

  defp optional_mline_index(value) when is_integer(value) and value >= 0 and value <= 65_535,
    do: value

  defp optional_mline_index(_value), do: -1

  defp udp_port_range_tuple(nil), do: {0, 0}

  defp udp_port_range_tuple({min, max})
       when is_integer(min) and is_integer(max) and min > 0 and max <= 65_535 and min <= max do
    {min, max}
  end

  defp udp_port_range_tuple(_range), do: {0, 0}

  def webrtc_close(session_id) when is_binary(session_id) do
    case nif_webrtc_close(session_id) do
      :ok -> :ok
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  def webrtc_sessions do
    nif_webrtc_sessions()
    |> Enum.map(&decode_webrtc_session/1)
    |> Enum.reject(&is_nil/1)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp load_nif do
    Enum.find_value(nif_paths(), fn path ->
      case load_nif_path(path) do
        :ok -> :ok
        :error -> nil
      end
    end) || :ok
  rescue
    _error -> :ok
  end

  defp load_nif_path(path) do
    case :erlang.load_nif(path, 0) do
      :ok -> :ok
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp config_value(config, key, default) do
    Map.get(config, key, Map.get(config, to_string(key), default))
  end

  defp normalize_string_list(values) when is_list(values) do
    values
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
  end

  defp normalize_string_list(_values), do: []

  defp decode_preview_intent_stats({
         {pending_jobs, oldest_queued_ms},
         {enqueue_calls, enqueued_jobs, coalesced_jobs},
         {flush_calls, flushed_jobs, generated_jpg, generated_mp4, indexed_hour, indexed_camera},
         {failed_jobs, failed_jpg, failed_mp4, failed_index},
         {retried_jobs, dropped_jobs, dropped_jpg, dropped_mp4, dropped_index},
         {max_workers, max_workers_per_volume, max_retries}
       }) do
    %{
      pending: normalize_int(pending_jobs, 0),
      oldestQueuedMs: normalize_int(oldest_queued_ms, 0),
      enqueueCalls: normalize_int(enqueue_calls, 0),
      enqueued: normalize_int(enqueued_jobs, 0),
      coalesced: normalize_int(coalesced_jobs, 0),
      flushCalls: normalize_int(flush_calls, 0),
      flushed: normalize_int(flushed_jobs, 0),
      generatedJpg: normalize_int(generated_jpg, 0),
      generatedMp4: normalize_int(generated_mp4, 0),
      indexedHour: normalize_int(indexed_hour, 0),
      indexedCamera: normalize_int(indexed_camera, 0),
      failed: normalize_int(failed_jobs, 0),
      failedJpg: normalize_int(failed_jpg, 0),
      failedMp4: normalize_int(failed_mp4, 0),
      failedIndex: normalize_int(failed_index, 0),
      retried: normalize_int(retried_jobs, 0),
      dropped: normalize_int(dropped_jobs, 0),
      droppedJpg: normalize_int(dropped_jpg, 0),
      droppedMp4: normalize_int(dropped_mp4, 0),
      droppedIndex: normalize_int(dropped_index, 0),
      maxWorkers: normalize_int(max_workers, 1),
      maxWorkersPerVolume: normalize_int(max_workers_per_volume, 1),
      maxRetries: normalize_int(max_retries, 1)
    }
  end

  defp decode_preview_intent_stats({
         {pending_jobs, oldest_queued_ms},
         {enqueue_calls, enqueued_jobs, coalesced_jobs},
         {flush_calls, flushed_jobs, generated_jpg, generated_mp4, indexed_hour, indexed_camera},
         {failed_jobs, failed_jpg, failed_mp4, failed_index}
       }) do
    %{
      pending: normalize_int(pending_jobs, 0),
      oldestQueuedMs: normalize_int(oldest_queued_ms, 0),
      enqueueCalls: normalize_int(enqueue_calls, 0),
      enqueued: normalize_int(enqueued_jobs, 0),
      coalesced: normalize_int(coalesced_jobs, 0),
      flushCalls: normalize_int(flush_calls, 0),
      flushed: normalize_int(flushed_jobs, 0),
      generatedJpg: normalize_int(generated_jpg, 0),
      generatedMp4: normalize_int(generated_mp4, 0),
      indexedHour: normalize_int(indexed_hour, 0),
      indexedCamera: normalize_int(indexed_camera, 0),
      failed: normalize_int(failed_jobs, 0),
      failedJpg: normalize_int(failed_jpg, 0),
      failedMp4: normalize_int(failed_mp4, 0),
      failedIndex: normalize_int(failed_index, 0)
    }
  end

  defp decode_preview_intent_stats(other), do: %{status: "unexpected", raw: inspect(other)}

  defp normalize_int(value, _default) when is_integer(value), do: value

  defp normalize_int(value, default) when is_float(value) do
    if value == value and value < 9_000_000_000_000_000_000 and
         value > -9_000_000_000_000_000_000,
       do: round(value),
       else: default
  end

  defp normalize_int(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> parsed
      _other -> default
    end
  end

  defp normalize_int(_value, default), do: default

  defp normalize_hidx_header_context(nil), do: "none"
  defp normalize_hidx_header_context(header), do: header

  defp int_value(config, key, default) do
    case config_value(config, key, default) do
      value when is_integer(value) ->
        max(value, 0)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} -> max(parsed, 0)
          _other -> default
        end

      _other ->
        default
    end
  end

  defp bool_value(config, key, default) do
    case config_value(config, key, default) do
      value when is_boolean(value) ->
        value

      value when is_integer(value) ->
        value != 0

      value when is_binary(value) ->
        String.downcase(String.trim(value)) in ["1", "true", "yes", "on", "enabled"]

      _other ->
        default
    end
  end

  defp nif_paths do
    case :code.priv_dir(:sesame_dvr) do
      priv when is_list(priv) ->
        [
          :filename.join(priv, ~c"native/sesame_dvr_native")
        ]

      _other ->
        root = Path.expand("../../..", __DIR__)

        [
          Path.join(root, "priv/native/sesame_dvr_native")
        ]
        |> Enum.map(&String.to_charlist/1)
    end
  end

  defp nif_version, do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_io_gateway_acquire(_class, _volume_id, _bytes),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_io_gateway_release(_permit), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_io_gateway_register_volumes(_volumes),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_io_gateway_stats, do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_hour_index_stats, do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_state_stats(
         _hidx_actual_head_ttl_ms,
         _hidx_actual_tail_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms,
         _hidx_actual_max_entries,
         _hidx_actual_max_bytes,
         _hidx_disk_mirror_max_entries,
         _hidx_disk_mirror_max_bytes,
         _cidx_actual_max_entries,
         _cidx_actual_max_bytes,
         _cidx_disk_mirror_max_entries,
         _cidx_disk_mirror_max_bytes
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_configure_hidx_materializer(
         _enabled,
         _interval_ms,
         _limit,
         _hidx_actual_tail_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_recovery_hint_enabled
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_configure_cidx_materializer(_enabled, _interval_ms, _limit),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_drain_materializers(
         _timeout_ms,
         _hidx_limit,
         _hidx_actual_tail_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_limit
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_segment_committed(
         _volume_id,
         _camera,
         _hour_key,
         _volume_root,
         _hour_path,
         _hidx_path,
         _segment_id,
         _path,
         _unix_ms,
         _duration_ms,
         _bytes,
         _duration_exact,
         _duration_from_wall_clock,
         _layout,
         _init_byterange_offset,
         _init_byterange_length,
         _segment_byterange_offset,
         _segment_byterange_length,
         _base_decode_time,
         _fragment_count,
         _init_signature,
         _loaded_from,
         _materialized_hidx_generation,
         _materialized_hidx_header,
         _hidx_actual_ttl_ms,
         _cidx_actual_ttl_ms,
         _materialized_summary_count,
         _materialized_summary_from_unix_ms,
         _materialized_summary_to_unix_ms,
         _materialized_summary_bytes,
         _materialized_summary_ranges,
         _commit_context
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_commit(
         _volume_id,
         _camera,
         _hour_key,
         _volume_root,
         _writer_id,
         _cidx_path,
         _hour_path,
         _hidx_path,
         _segment_id,
         _path,
         _unix_ms,
         _duration_ms,
         _bytes,
         _duration_exact,
         _duration_from_wall_clock,
         _layout,
         _init_byterange_offset,
         _init_byterange_length,
         _segment_byterange_offset,
         _segment_byterange_length,
         _base_decode_time,
         _fragment_count,
         _init_signature,
         _loaded_from,
         _materialized_hidx_generation,
         _materialized_hidx_header,
         _hidx_actual_ttl_ms,
         _cidx_actual_ttl_ms,
         _materialized_summary_count,
         _materialized_summary_from_unix_ms,
         _materialized_summary_to_unix_ms,
         _materialized_summary_bytes,
         _materialized_summary_ranges,
         _durable_indexed,
         _payload_ref,
         _payload_bytes,
         _payload
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_hidx_hour_snapshot(
         _volume_id,
         _camera,
         _hour_key,
         _volume_root,
         _hour_path,
         _hidx_path,
         _writer_id,
         _cidx_path,
         _hidx_actual_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_actual_ttl_ms,
         _hidx_absent_as_deleted?
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_retention_candidates(_volume_id, _camera, _cutoff_ms, _limit),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_retention_hour_candidates(
         _volume_id,
         _camera,
         _hour_key,
         _cutoff_ms,
         _limit
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_retention_plan(
         _requests,
         _hidx_actual_head_ttl_ms,
         _hidx_actual_tail_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms,
         _hidx_actual_max_entries,
         _hidx_actual_max_bytes,
         _hidx_disk_mirror_max_entries,
         _hidx_disk_mirror_max_bytes,
         _cidx_actual_max_entries,
         _cidx_actual_max_bytes,
         _cidx_disk_mirror_max_entries,
         _cidx_disk_mirror_max_bytes
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_hour_known(_volume_id, _camera, _hour_key),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_delete_queued(
         _volume_id,
         _camera,
         _hour_key,
         _segment_ids,
         _delete_task_id
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_hour_delete_queued(
         _volume_id,
         _camera,
         _hour_key,
         _delete_task_id,
         _cidx_actual_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_delete_queued_batch(_entries, _cidx_actual_ttl_ms),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_delete_active(_delete_task_id),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_delete_done(_delete_task_id),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_retention_delete_batch(
         _entries,
         _hidx_actual_tail_ttl_ms,
         _cidx_actual_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_retention_delete_batch_async(
         _entries,
         _hidx_actual_tail_ttl_ms,
         _cidx_actual_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_delete_failed(_delete_task_id),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_mark_hour_deleted(
         _volume_id,
         _camera,
         _hour_key,
         _hidx_actual_tail_ttl_ms,
         _cidx_actual_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_restore_entries(_entries),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_camera_snapshot(
         _volume_id,
         _camera,
         _volume_root,
         _camera_path,
         _cidx_path,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_latest_by_camera(_camera_names),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_ensure_loaded(
         _volume_id,
         _camera,
         _volume_root,
         _camera_path,
         _cidx_path,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_ensure_disk_baseline(
         _volume_id,
         _camera,
         _volume_root,
         _camera_path,
         _cidx_path,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_cidx_recovery_hint_rotate(_volume_root),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_hidx_ack_materialized(
         _volume_id,
         _camera,
         _hour_key,
         _generation,
         _disk_header,
         _hidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_upsert_preview(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _hour_key,
         _preview_path,
         _unix_ms,
         _format,
         _source_segment_unix_ms,
         _source_segment_path,
         _settings_hash,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_replace_latest_preview(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _hour_key,
         _preview_path,
         _unix_ms,
         _format,
         _source_segment_unix_ms,
         _source_segment_path,
         _settings_hash,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_retention_cleanup(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _changed_hour_keys,
         _deleted_hour_keys,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_retention_plan(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _cutoff_ms,
         _limit,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_hour_snapshot(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _hour_key,
         _preview_dir_abs,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_camera_snapshot(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_migrate_legacy_camera(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_latest_preview(_camera, _format),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_nearest_preview(_camera, _unix_ms, _format, _window_ms),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_preview_delete_done(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _hour_key,
         _preview_path,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_preview_mark_status(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _hour_key,
         _preview_path,
         _status,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_materialize_pending(
         _limit,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_rebuild_camera_from_daily_index(
         _volume_id,
         _volume_root,
         _writer_id,
         _camera,
         _pidx_actual_ttl_ms,
         _pidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_stats,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_pidx_reset_for_test,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_note_legacy_direct_usage(_kind),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_actual_index_repair_volume(
         _mode,
         _volume_id,
         _volume_root,
         _writer_id,
         _camera_names,
         _progress_pid,
         _progress_ref,
         _segment_duration_ms,
         _hidx_actual_ttl_ms,
         _hidx_disk_mirror_ttl_ms,
         _cidx_actual_ttl_ms,
         _cidx_disk_mirror_ttl_ms
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_io_gateway_configure(
         _global_max_active,
         _volume_max_active,
         _global_max_queued,
         _volume_max_queued,
         _global_max_queued_bytes,
         _volume_max_queued_bytes,
         _global_max_inflight_bytes,
         _volume_max_inflight_bytes,
         _archive_write_acquire_timeout_ms,
         _archive_write_weight,
         _archive_commit_weight,
         _index_write_weight,
         _delete_file_weight,
         _delete_dir_weight,
         _repair_background_weight,
         _preview_jpeg_weight
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_direct_archive_configure(
         _video_timeline_repair_mode,
         _direct_archive_segment_close_jitter_ms,
         _direct_write_cpu_profile_enabled,
         _direct_archive_mux_guard_enabled,
         _writeback_pipeline_enabled,
         _writeback_chunk_bytes
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_write(_path, _payload, _append?),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_live_buffer_payload_get(_payload_ref),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_live_buffer_payload_put(_payload),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_live_buffer_payload_release(_payload_ref),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_live_buffer_payload_stats,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_disk_flow_counters,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_archive_stream_counters,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_archive_stream_counter(_camera_name),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_update_archive_target_plan(_camera_name, _archive_target_plan_json),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_native_disk_flow_reset,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_pwrite_async(_path, _writes),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_pwrite_batch_async(_batch),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rm_batch_async(_paths, _recursive?),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_cidx_patch_batch(_requests),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_hidx_prefix_trim_enqueue(
         _path,
         _volume_id,
         _generation,
         _live_count,
         _created_at_unix,
         _updated_at_unix,
         _from_unix_ms,
         _to_unix_ms,
         _latest_segment_unix_ms,
         _bytes_total,
         _flags,
         _layout,
         _coverage_bitmap,
         _deleted_count
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_cidx_intent_enqueue(_intent),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_cidx_intent_flush(_max_groups, _max_workers, _max_workers_per_volume),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_cidx_intent_stats,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_preview_intent_enqueue(_intent),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_preview_intent_configure(_max_workers, _max_workers_per_volume, _max_retries),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_preview_intent_flush(_max_jobs, _max_workers, _max_workers_per_volume),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_preview_intent_stats,
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_pwrite(_path, _writes),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rename(_source, _target),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rename_noreplace(_source, _target),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rm(_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rmdir(_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rm_rf(_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_raw_file_rm_batch(_paths, _recursive?),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_license_load(_valid, _reason, _license_id, _features),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_license_load_guard(_valid, _reason, _license_id, _features, _anchor_required),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_license_load_json(
         _license_json,
         _lease_json,
         _fingerprint,
         _now,
         _version_json,
         _public_keyring_json,
         _license_required,
         _lease_required,
         _lease_grace_seconds,
         _anchor_required
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_license_clear, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_license_status, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_license_require_any_feature(_features), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_license_require_limit_available(_name, _used), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_license_capabilities, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_anchor_load(_path, _expected_sha256), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_anchor_load_with_key(_path, _expected_sha256, _expected_anchor_key_sha256),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_anchor_clear, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_anchor_refresh_handshake, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_anchor_status, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_hls_playlist_finalize(_playlist), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_hls_playlist_build_entries(_entries, _mode, _segment_duration, _media_sequence),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_start(
         _camera_name,
         _source,
         _source_type,
         _fallback_source,
         _playlist_path,
         _segment_pattern,
         _init_filename,
         _duration,
         _rtsp,
         _audio,
         _webrtc_fast_start,
         _audio_codec,
         _direct_archive_video_timeline_repair_mode,
         _output_mode,
         _archive_target_plan_json,
         _target_request_pid,
         _commit_event_pid
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_srt_router_start(
         _bind_host,
         _port,
         _latency_ms,
         _passphrase,
         _pbkeylen,
         _local_connect_timeout_ms,
         _event_pid
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_srt_router_set_routes(_ref, _routes), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_srt_router_stop(_ref, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_srt_router_stats(_ref), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_resolve_archive_target(
         _request_id,
         _ok,
         _volume_id,
         _tmp_path,
         _segment_path,
         _relative,
         _hour_key,
         _preview_target_json,
         _reason
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_stop(_ref, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_request_stop(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_ingest_threads, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_ingest_metrics_snapshot, do: :erlang.nif_error(:nif_not_loaded)
  defp nif_stop_ingest_thread(_native_thread_id), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_alive(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_status(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_health(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_stats(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_export_mp4(_input_url, _output_path), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_mp4_preview(_input_url, _output_path, _duration_seconds),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_mp4_preview_from_live_buffer(_payload_ref, _input_label, _duration_seconds),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_fmp4_preview(_input_url, _output_path, _duration_seconds),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_fmp4_concat(_input_paths, _output_path, _frame_duration_seconds),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_fmp4_timelapse_transcode(
         _input_paths,
         _output_path,
         _frame_duration_seconds,
         _max_width,
         _bit_rate,
         _crf
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_jpeg(_input_url, _output_path, _target_width),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_export_jpeg_from_live_buffer(_payload_ref, _input_label, _target_width),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_scan_hour(_camera_path, _hour_key, _hour_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_entry_from_path(_camera_path, _full_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_core_entry_from_path(_camera_path, _full_path),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_core_entry_from_relative(_relative),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_core_parse_segment_filename(_filename),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_ranges_from_entries(_entries, _segment_duration),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_core_ranges_from_entries(_entries, _segment_duration),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_infer_entry_durations(_entries, _segment_duration),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_core_infer_entry_durations(_entries, _segment_duration),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_new(_camera_name, _dvr_root, _segment_duration),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_from_entries(
         _camera_name,
         _dvr_root,
         _segment_duration,
         _entries
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_apply_relative_paths(_resource, _relative_paths),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_apply_entries(_resource, _entries),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_replace_hour(_resource, _hour_key, _relative_paths),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_replace_hour_entries(_resource, _hour_key, _entries),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_live_entries(_resource, _window),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_live_playlist(
         _resource,
         _camera_name,
         _init_ranges,
         _window,
         _segment_duration
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_entries_in_range(_resource, _from_unix, _to_unix),
    do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_archive_playlist(
         _resource,
         _camera_name,
         _init_ranges,
         _from_unix,
         _to_unix,
         _segment_duration
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_segment_index_resource_ranges(_resource), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_segment_index_resource_latest(_resource), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_segment_index_resource_snapshot(_resource), do: :erlang.nif_error(:nif_not_loaded)

  defp nif_static_image_fmp4_segment(
         _camera_name,
         _source,
         _segment_duration,
         _base_decode_time_ms,
         _fragment_sequence
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_webrtc_whep_offer(
         _camera_name,
         _offer_sdp,
         _video_codec,
         _audio_codec,
         _udp_port_min,
         _udp_port_max
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_webrtc_static_image_whep_offer(
         _camera_name,
         _source,
         _offer_sdp,
         _udp_port_min,
         _udp_port_max
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_webrtc_add_ice_candidate(
         _camera_name,
         _session_id,
         _candidate,
         _sdp_mid,
         _sdp_mline_index,
         _username_fragment
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_webrtc_close(_session_id), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_webrtc_sessions, do: :erlang.nif_error(:nif_not_loaded)

  defp license_state_from_status(status) do
    valid = get_any_path(status, [:effective, :valid]) == true

    reason =
      if valid, do: "", else: get_any_path(status, [:effective, :reason]) || "license_invalid"

    license_id = get_any_path(status, [:license, :licenseId]) || ""

    %{
      valid: valid,
      reason: to_string(reason),
      license_id: to_string(license_id),
      features: status |> license_features_from_status() |> normalize_license_features(),
      anchor_required: anchor_required_from_status(status)
    }
  end

  defp native_license_context(status, opts) do
    status_opts = Keyword.get(opts, :status_opts, [])
    lease_opts = Keyword.get(opts, :lease_opts, [])
    license_required = get_any(status, :required) == true
    lease_status = get_any(status, :lease) || %{}
    lease_required = get_any(lease_status, :required) == true
    fingerprint = get_any(status, :fingerprint)

    with fingerprint when is_binary(fingerprint) and fingerprint != "" <- fingerprint,
         {:ok, public_keyring_json} <- License.native_public_keyring_json(status_opts),
         {:ok, license_json} <- read_native_json(status_path(status, status_opts)),
         {:ok, lease_json} <- read_native_json(status_path(lease_status, lease_opts)) do
      {:ok,
       %{
         license_json: license_json,
         lease_json: lease_json,
         fingerprint: fingerprint,
         now: native_now(status, status_opts),
         version_json: native_version_json(status_opts),
         public_keyring_json: public_keyring_json,
         license_required: license_required,
         lease_required: lease_required,
         lease_grace_seconds: native_lease_grace_seconds(lease_opts),
         anchor_required: anchor_required_from_status(status)
       }}
    else
      _other -> {:error, :native_context_unavailable}
    end
  end

  defp status_path(status, opts) do
    get_any(status, :path) || Keyword.get(opts, :path)
  end

  defp read_native_json(nil), do: {:ok, ""}
  defp read_native_json(""), do: {:ok, ""}

  defp read_native_json(path) when is_binary(path) do
    case File.read(path) do
      {:ok, raw} -> {:ok, raw}
      {:error, :enoent} -> {:ok, ""}
      {:error, reason} -> {:error, reason}
    end
  end

  defp read_native_json(_path), do: {:ok, ""}

  defp native_now(status, status_opts) do
    get_any(status, :checkedAt) ||
      case Keyword.get(status_opts, :now) do
        %DateTime{} = now -> DateTime.to_iso8601(now)
        now when is_binary(now) -> now
        _other -> DateTime.utc_now() |> DateTime.to_iso8601()
      end
  end

  defp native_version_json(status_opts) do
    status_opts
    |> Keyword.get_lazy(:version_info, &Version.info/0)
    |> Jason.encode!()
  end

  defp native_lease_grace_seconds(lease_opts) do
    case Keyword.get(lease_opts, :grace_period_seconds) do
      seconds when is_integer(seconds) and seconds >= 0 -> seconds
      _other -> SesameDvr.LicenseLease.grace_period_seconds()
    end
  rescue
    _error -> 86_400
  end

  defp license_features_from_status(status) do
    if lease_active_for_capabilities?(status) do
      case get_any_path(status, [:lease, :lease, :features]) do
        nil -> get_any_path(status, [:license, :features])
        features -> features
      end
    else
      get_any_path(status, [:license, :features])
    end
  end

  defp lease_active_for_capabilities?(status) do
    get_any_path(status, [:lease, :valid]) == true and
      get_any_path(status, [:lease, :status]) in ["valid", "grace"]
  end

  defp normalize_license_features(nil), do: []

  defp normalize_license_features(features) when is_list(features) do
    features
    |> Enum.map(&to_string/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp normalize_license_features(features) when is_map(features) do
    features
    |> Enum.filter(fn {_feature, enabled} -> enabled in [true, "true", "1", 1] end)
    |> Enum.map(fn {feature, _enabled} -> to_string(feature) end)
    |> normalize_license_features()
  end

  defp normalize_license_features(_features), do: []

  defp anchor_required_from_status(status) do
    case get_any_path(status, [:version, :anchor, :required]) ||
           get_any_path(status, [:versionInfo, :anchor, :required]) ||
           get_any_path(status, [:runtime, :anchor, :required]) do
      true ->
        true

      false ->
        false

      _other ->
        case Version.info() do
          %{anchor: %{required: true}} -> true
          _other -> false
        end
    end
  end

  defp decode_license_status(status) when is_map(status) do
    %{
      loaded: get_stat(status, "loaded") == true,
      valid: get_stat(status, "valid") == true,
      reason: blank_to_nil(get_stat(status, "reason")),
      licenseId: blank_to_nil(get_stat(status, "licenseId")),
      features: normalize_license_features(get_stat(status, "features")),
      anchorRequired: get_stat(status, "anchorRequired") == true
    }
  end

  defp decode_anchor_status(status) when is_map(status) do
    %{
      loaded: get_stat(status, "loaded") == true,
      valid: get_stat(status, "valid") == true,
      reason: blank_to_nil(get_stat(status, "reason")),
      path: blank_to_nil(get_stat(status, "path")),
      sha256: blank_to_nil(get_stat(status, "sha256")),
      abiVersion: get_stat(status, "abiVersion"),
      handshake: blank_to_nil(get_stat(status, "handshake")),
      anchorKeySha256: blank_to_nil(get_stat(status, "anchorKeySha256")),
      fingerprintSha256: blank_to_nil(get_stat(status, "fingerprintSha256")),
      activationId: blank_to_nil(get_stat(status, "activationId")),
      licenseId: blank_to_nil(get_stat(status, "licenseId")),
      buildId: blank_to_nil(get_stat(status, "buildId")),
      buildChannel: blank_to_nil(get_stat(status, "buildChannel")),
      policyId: blank_to_nil(get_stat(status, "policyId")),
      developmentKey: get_stat(status, "developmentKey") == true,
      initOk: get_stat(status, "initOk") == true,
      initReason: blank_to_nil(get_stat(status, "initReason")),
      initPlanKey: blank_to_nil(get_stat(status, "initPlanKey")),
      initJson: blank_to_nil(get_stat(status, "initJson")),
      handshakeOk: get_stat(status, "handshakeOk") == true,
      handshakeReason: blank_to_nil(get_stat(status, "handshakeReason")),
      handshakeChallengeSha256: blank_to_nil(get_stat(status, "handshakeChallengeSha256")),
      handshakeResponseSha256: blank_to_nil(get_stat(status, "handshakeResponseSha256")),
      functions: decode_anchor_functions(get_stat(status, "functions")),
      capabilitiesJson: blank_to_nil(get_stat(status, "capabilitiesJson")),
      metadataJson: blank_to_nil(get_stat(status, "metadataJson"))
    }
  end

  defp decode_anchor_functions(functions) when is_map(functions) do
    %{
      segmentIndexRangeBoundary: get_stat(functions, "segmentIndexRangeBoundary") == true,
      segmentIndexRangeBatchBoundary:
        get_stat(functions, "segmentIndexRangeBatchBoundary") == true,
      segmentIndexNormalizeEntriesBatch:
        get_stat(functions, "segmentIndexNormalizeEntriesBatch") == true,
      hlsPlaylistFinalize: get_stat(functions, "hlsPlaylistFinalize") == true,
      ingestTimestampPlan: get_stat(functions, "ingestTimestampPlan") == true,
      codecSamplePlan: get_stat(functions, "codecSamplePlan") == true,
      anchorChallengeResponse: get_stat(functions, "anchorChallengeResponse") == true,
      anchorInit: get_stat(functions, "anchorInit") == true,
      anchorCapabilities: get_stat(functions, "anchorCapabilities") == true
    }
  end

  defp decode_anchor_functions(_functions) do
    %{
      segmentIndexRangeBoundary: false,
      segmentIndexRangeBatchBoundary: false,
      segmentIndexNormalizeEntriesBatch: false,
      hlsPlaylistFinalize: false,
      ingestTimestampPlan: false,
      codecSamplePlan: false,
      anchorChallengeResponse: false,
      anchorInit: false,
      anchorCapabilities: false
    }
  end

  defp get_any_path(value, keys) do
    Enum.reduce_while(keys, value, fn key, acc ->
      case get_any(acc, key) do
        nil -> {:halt, nil}
        value -> {:cont, value}
      end
    end)
  end

  defp get_any(map, key) when is_map(map) do
    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      is_atom(key) and Map.has_key?(map, Atom.to_string(key)) -> Map.get(map, Atom.to_string(key))
      true -> nil
    end
  end

  defp get_any(_value, _key), do: nil

  defp decode_webrtc_session(
         {id, camera_name, created_unix_ms, age_ms, closed, sample_plan_key,
          sample_plan_anchor_backed}
       )
       when is_binary(id) and is_binary(camera_name) and is_integer(created_unix_ms) and
              is_integer(age_ms) and is_boolean(closed) and is_binary(sample_plan_key) and
              is_boolean(sample_plan_anchor_backed) do
    %{
      id: id,
      stream: camera_name,
      createdUnixMs: created_unix_ms,
      ageMs: age_ms,
      closed: closed,
      samplePlanKey: blank_to_nil(sample_plan_key),
      samplePlanAnchorBacked: sample_plan_anchor_backed
    }
  end

  defp decode_webrtc_session({id, camera_name, created_unix_ms, age_ms, closed})
       when is_binary(id) and is_binary(camera_name) and is_integer(created_unix_ms) and
              is_integer(age_ms) and is_boolean(closed) do
    %{
      id: id,
      stream: camera_name,
      createdUnixMs: created_unix_ms,
      ageMs: age_ms,
      closed: closed,
      samplePlanKey: nil,
      samplePlanAnchorBacked: false
    }
  end

  defp decode_webrtc_session(_other), do: nil

  defp decode_stats(stats) when is_map(stats) do
    %{
      cameraName: get_stat(stats, "cameraName"),
      nativeThreadId: positive_int(get_stat(stats, "nativeThreadId")),
      nativeThreadName: blank_to_nil(get_stat(stats, "nativeThreadName")),
      copyAudio: get_stat(stats, "copyAudio") == true,
      webrtcFastStart: get_stat(stats, "webrtcFastStart") == true,
      audioCodec: blank_to_nil(get_stat(stats, "audioCodec")),
      rtspTransport: blank_to_nil(get_stat(stats, "rtspTransport")),
      lossyInput: get_stat(stats, "lossyInput") == true,
      inputOptions: decode_string_map(get_stat(stats, "inputOptions")),
      outputMode: blank_to_nil(get_stat(stats, "outputMode")),
      archiveWritesSuppressed: get_stat(stats, "archiveWritesSuppressed") == true,
      archiveTempOnly: get_stat(stats, "archiveTempOnly") == true,
      timestampPlanKey: blank_to_nil(get_stat(stats, "timestampPlanKey")),
      timestampAnchorBacked: get_stat(stats, "timestampAnchorBacked") == true,
      timestampNormalize: get_stat(stats, "timestampNormalize") == true,
      packetsTotal: non_negative_int(get_stat(stats, "packetsTotal")),
      bytesIn: non_negative_int(get_stat(stats, "bytesIn")),
      videoPackets: non_negative_int(get_stat(stats, "videoPackets")),
      audioPackets: non_negative_int(get_stat(stats, "audioPackets")),
      skippedPackets: non_negative_int(get_stat(stats, "skippedPackets")),
      audioBitstreamFilterDroppedPackets:
        non_negative_int(get_stat(stats, "audioBitstreamFilterDroppedPackets")),
      audioTranscodeDroppedPackets:
        non_negative_int(get_stat(stats, "audioTranscodeDroppedPackets")),
      packetSizeBuckets: decode_int_map(get_stat(stats, "packetSizeBuckets")),
      inputOpenNs: non_negative_int(get_stat(stats, "inputOpenNs")),
      outputSetupNs: non_negative_int(get_stat(stats, "outputSetupNs")),
      writeHeaderNs: non_negative_int(get_stat(stats, "writeHeaderNs")),
      inputReadNs: non_negative_int(get_stat(stats, "inputReadNs")),
      inputReadThreadCpuNs: non_negative_int(get_stat(stats, "inputReadThreadCpuNs")),
      inputReadCalls: non_negative_int(get_stat(stats, "inputReadCalls")),
      inputReadPackets: non_negative_int(get_stat(stats, "inputReadPackets")),
      inputReadEmpty: non_negative_int(get_stat(stats, "inputReadEmpty")),
      inputReadErrors: non_negative_int(get_stat(stats, "inputReadErrors")),
      inputRecoverableReadErrors: non_negative_int(get_stat(stats, "inputRecoverableReadErrors")),
      packetProcessNs: non_negative_int(get_stat(stats, "packetProcessNs")),
      packetProcessThreadCpuNs: non_negative_int(get_stat(stats, "packetProcessThreadCpuNs")),
      directPacketTimestampFillNs:
        non_negative_int(get_stat(stats, "directPacketTimestampFillNs")),
      directPacketWebrtcSampleNs: non_negative_int(get_stat(stats, "directPacketWebrtcSampleNs")),
      directPacketTemplateRepairNs:
        non_negative_int(get_stat(stats, "directPacketTemplateRepairNs")),
      directPacketHeaderReadyCheckNs:
        non_negative_int(get_stat(stats, "directPacketHeaderReadyCheckNs")),
      directPacketRotateCheckNs: non_negative_int(get_stat(stats, "directPacketRotateCheckNs")),
      directPacketHevcProbeNs: non_negative_int(get_stat(stats, "directPacketHevcProbeNs")),
      timestampNormalizeNs: non_negative_int(get_stat(stats, "timestampNormalizeNs")),
      writePacketNs: non_negative_int(get_stat(stats, "writePacketNs")),
      bitstreamFilterNs: non_negative_int(get_stat(stats, "bitstreamFilterNs")),
      audioTranscodeNs: non_negative_int(get_stat(stats, "audioTranscodeNs")),
      webrtcBroadcastNs: non_negative_int(get_stat(stats, "webrtcBroadcastNs")),
      archiveTargetRequests: non_negative_int(get_stat(stats, "archiveTargetRequests")),
      archiveTargetPlanEnabled: get_stat(stats, "archiveTargetPlanEnabled") == true,
      archiveTargetLocalRequests: non_negative_int(get_stat(stats, "archiveTargetLocalRequests")),
      archiveTargetWaitNs: non_negative_int(get_stat(stats, "archiveTargetWaitNs")),
      archiveTargetTimeouts: non_negative_int(get_stat(stats, "archiveTargetTimeouts")),
      archiveTargetMaxWaitNs: non_negative_int(get_stat(stats, "archiveTargetMaxWaitNs")),
      archiveTargetMkdirNs: non_negative_int(get_stat(stats, "archiveTargetMkdirNs")),
      archiveCommitEvents: non_negative_int(get_stat(stats, "archiveCommitEvents")),
      archiveCommitNotifyNs: non_negative_int(get_stat(stats, "archiveCommitNotifyNs")),
      directSegmentOpens: non_negative_int(get_stat(stats, "directSegmentOpens")),
      directSegmentOpenNs: non_negative_int(get_stat(stats, "directSegmentOpenNs")),
      directOutputOpenNs: non_negative_int(get_stat(stats, "directOutputOpenNs")),
      directWriteHeaderNs: non_negative_int(get_stat(stats, "directWriteHeaderNs")),
      directSegmentCloseNs: non_negative_int(get_stat(stats, "directSegmentCloseNs")),
      directReorderNs: non_negative_int(get_stat(stats, "directReorderNs")),
      directOutputWriteNs: non_negative_int(get_stat(stats, "directOutputWriteNs")),
      directOutputWriteCalls: non_negative_int(get_stat(stats, "directOutputWriteCalls")),
      directOutputWriteBytes: non_negative_int(get_stat(stats, "directOutputWriteBytes")),
      directOutputWriteThreadCpuNs:
        non_negative_int(get_stat(stats, "directOutputWriteThreadCpuNs")),
      directOutputWriteSelfNs: non_negative_int(get_stat(stats, "directOutputWriteSelfNs")),
      directOutputWriteFileNs: non_negative_int(get_stat(stats, "directOutputWriteFileNs")),
      directOutputWriteGatewayWaitNs:
        non_negative_int(get_stat(stats, "directOutputWriteGatewayWaitNs")),
      directOutputWriteAvioCallbacks:
        non_negative_int(get_stat(stats, "directOutputWriteAvioCallbacks")),
      directOutputWriteAvioBytes: non_negative_int(get_stat(stats, "directOutputWriteAvioBytes")),
      directOutputWriteSlowCalls: non_negative_int(get_stat(stats, "directOutputWriteSlowCalls")),
      directOutputWriteMaxNs: non_negative_int(get_stat(stats, "directOutputWriteMaxNs")),
      directOutputWriteDurationBucketUpperBoundsNs:
        non_negative_int_list(get_stat(stats, "directOutputWriteDurationBucketUpperBoundsNs")),
      directOutputWriteDurationBuckets:
        non_negative_int_list(get_stat(stats, "directOutputWriteDurationBuckets")),
      directOutputWriteSingleStreamNs:
        non_negative_int(get_stat(stats, "directOutputWriteSingleStreamNs")),
      directOutputWriteSingleStreamThreadCpuNs:
        non_negative_int(get_stat(stats, "directOutputWriteSingleStreamThreadCpuNs")),
      directOutputWriteFastMultiStreamNs:
        non_negative_int(get_stat(stats, "directOutputWriteFastMultiStreamNs")),
      directOutputWriteFastMultiStreamThreadCpuNs:
        non_negative_int(get_stat(stats, "directOutputWriteFastMultiStreamThreadCpuNs")),
      directOutputWriteReorderFallbackNs:
        non_negative_int(get_stat(stats, "directOutputWriteReorderFallbackNs")),
      directOutputWriteReorderFallbackThreadCpuNs:
        non_negative_int(get_stat(stats, "directOutputWriteReorderFallbackThreadCpuNs")),
      directMuxGuardChecks: non_negative_int(get_stat(stats, "directMuxGuardChecks")),
      directMuxGuardAdjustments: non_negative_int(get_stat(stats, "directMuxGuardAdjustments")),
      directMuxGuardShiftTicks: non_negative_int(get_stat(stats, "directMuxGuardShiftTicks")),
      directMuxGuardMaxShiftTicks:
        non_negative_int(get_stat(stats, "directMuxGuardMaxShiftTicks")),
      directFileWriteNs: non_negative_int(get_stat(stats, "directFileWriteNs")),
      directFileWriteCalls: non_negative_int(get_stat(stats, "directFileWriteCalls")),
      directFileWriteBytes: non_negative_int(get_stat(stats, "directFileWriteBytes")),
      directFileSeekNs: non_negative_int(get_stat(stats, "directFileSeekNs")),
      directFileSeekCalls: non_negative_int(get_stat(stats, "directFileSeekCalls")),
      directFileFlushNs: non_negative_int(get_stat(stats, "directFileFlushNs")),
      directFileFlushCalls: non_negative_int(get_stat(stats, "directFileFlushCalls")),
      directFileOpenNs: non_negative_int(get_stat(stats, "directFileOpenNs")),
      directFileCloseNs: non_negative_int(get_stat(stats, "directFileCloseNs")),
      directFileAvioBufferSize: non_negative_int(get_stat(stats, "directFileAvioBufferSize")),
      directIoGatewayEnabled: get_stat(stats, "directIoGatewayEnabled") == true,
      directIoGatewayPermits: non_negative_int(get_stat(stats, "directIoGatewayPermits")),
      directIoGatewayWaits: non_negative_int(get_stat(stats, "directIoGatewayWaits")),
      directIoGatewayWaitNs: non_negative_int(get_stat(stats, "directIoGatewayWaitNs")),
      directIoGatewayWritePermits:
        non_negative_int(get_stat(stats, "directIoGatewayWritePermits")),
      directIoGatewayWriteWaits: non_negative_int(get_stat(stats, "directIoGatewayWriteWaits")),
      directIoGatewayWriteWaitNs: non_negative_int(get_stat(stats, "directIoGatewayWriteWaitNs")),
      directIoGatewayWriteTimeouts:
        non_negative_int(get_stat(stats, "directIoGatewayWriteTimeouts")),
      directArchiveDroppedSegments:
        non_negative_int(get_stat(stats, "directArchiveDroppedSegments")),
      directArchiveDroppedBytes: non_negative_int(get_stat(stats, "directArchiveDroppedBytes")),
      directWritebackKicks: non_negative_int(get_stat(stats, "directWritebackKicks")),
      directWritebackWaits: non_negative_int(get_stat(stats, "directWritebackWaits")),
      directWritebackWaitNs: non_negative_int(get_stat(stats, "directWritebackWaitNs")),
      directIoGatewayCommitPermits:
        non_negative_int(get_stat(stats, "directIoGatewayCommitPermits")),
      directIoGatewayCommitWaits: non_negative_int(get_stat(stats, "directIoGatewayCommitWaits")),
      directIoGatewayCommitWaitNs:
        non_negative_int(get_stat(stats, "directIoGatewayCommitWaitNs")),
      directIoGatewayGlobalQueuedBytesMax:
        non_negative_int(get_stat(stats, "directIoGatewayGlobalQueuedBytesMax")),
      directIoGatewayVolumeQueuedBytesMax:
        non_negative_int(get_stat(stats, "directIoGatewayVolumeQueuedBytesMax")),
      directIoGatewayGlobalInflightBytesMax:
        non_negative_int(get_stat(stats, "directIoGatewayGlobalInflightBytesMax")),
      directIoGatewayVolumeInflightBytesMax:
        non_negative_int(get_stat(stats, "directIoGatewayVolumeInflightBytesMax")),
      directOutputWriteCpuProfileEnabled:
        get_stat(stats, "directOutputWriteCpuProfileEnabled") == true,
      directMuxSingleStreamNs: non_negative_int(get_stat(stats, "directMuxSingleStreamNs")),
      directMuxSingleStreamThreadCpuNs:
        non_negative_int(get_stat(stats, "directMuxSingleStreamThreadCpuNs")),
      directMuxFastMultiStreamNs: non_negative_int(get_stat(stats, "directMuxFastMultiStreamNs")),
      directMuxFastMultiStreamThreadCpuNs:
        non_negative_int(get_stat(stats, "directMuxFastMultiStreamThreadCpuNs")),
      directMuxReorderFallbackNs: non_negative_int(get_stat(stats, "directMuxReorderFallbackNs")),
      directMuxReorderFallbackThreadCpuNs:
        non_negative_int(get_stat(stats, "directMuxReorderFallbackThreadCpuNs")),
      directMuxMode: blank_to_nil(get_stat(stats, "directMuxMode")),
      directMp4FragmentMode: blank_to_nil(get_stat(stats, "directMp4FragmentMode")),
      directReorderFallbacks: non_negative_int(get_stat(stats, "directReorderFallbacks")),
      directReorderFallbackMaxGapUs:
        non_negative_int(get_stat(stats, "directReorderFallbackMaxGapUs")),
      directWriteTrailerNs: non_negative_int(get_stat(stats, "directWriteTrailerNs")),
      directVideoTimelineRepairMode:
        blank_to_nil(get_stat(stats, "directVideoTimelineRepairMode")),
      directVideoTimelineRepairModeSource:
        blank_to_nil(get_stat(stats, "directVideoTimelineRepairModeSource")),
      directMp4PatchNs: non_negative_int(get_stat(stats, "directMp4PatchNs")),
      directTfdtPatchNs: non_negative_int(get_stat(stats, "directTfdtPatchNs")),
      directVideoTimelinePatchNs: non_negative_int(get_stat(stats, "directVideoTimelinePatchNs")),
      directContinuousTimelinePatchNs:
        non_negative_int(get_stat(stats, "directContinuousTimelinePatchNs")),
      directVideoTimelineRepairRuns:
        non_negative_int(get_stat(stats, "directVideoTimelineRepairRuns")),
      directVideoTimelineRepairSkipped:
        non_negative_int(get_stat(stats, "directVideoTimelineRepairSkipped")),
      directVideoTimelineRepairSignals:
        non_negative_int(get_stat(stats, "directVideoTimelineRepairSignals")),
      directRenameNs: non_negative_int(get_stat(stats, "directRenameNs")),
      finishNs: non_negative_int(get_stat(stats, "finishNs")),
      lastPacketUnixMs: zero_to_nil(get_stat(stats, "lastPacketUnixMs")),
      metadata: decode_metadata(get_stat(stats, "metadata"))
    }
  end

  defp decode_stats(_other), do: %{}

  defp decode_health(health) when is_map(health) do
    %{
      alive: get_stat(health, "alive") == true,
      status: blank_to_nil(get_stat(health, "status")),
      failureReason: blank_to_nil(get_stat(health, "failureReason")),
      nativeThreadId: positive_int(get_stat(health, "nativeThreadId")),
      nativeThreadName: blank_to_nil(get_stat(health, "nativeThreadName")),
      packetsTotal: non_negative_int(get_stat(health, "packetsTotal")),
      bytesIn: non_negative_int(get_stat(health, "bytesIn")),
      videoPackets: non_negative_int(get_stat(health, "videoPackets")),
      audioPackets: non_negative_int(get_stat(health, "audioPackets")),
      lastPacketUnixMs: zero_to_nil(get_stat(health, "lastPacketUnixMs"))
    }
  end

  defp decode_health(_other), do: %{alive: false, ingest_stats: %{}}

  defp decode_string_map(%{} = map) do
    Enum.reduce(map, %{}, fn
      {key, value}, acc when is_binary(value) ->
        case string_key(key) do
          nil -> acc
          key -> Map.put(acc, key, value)
        end

      _entry, acc ->
        acc
    end)
  end

  defp decode_string_map(_other), do: %{}

  defp string_key(key) when is_binary(key) and key != "", do: key
  defp string_key(key) when is_atom(key), do: Atom.to_string(key)
  defp string_key(_key), do: nil

  defp decode_int_map(%{} = map) do
    Enum.reduce(map, %{}, fn
      {key, value}, acc when is_integer(value) and value >= 0 ->
        case string_key(key) do
          nil -> acc
          key -> Map.put(acc, key, value)
        end

      _entry, acc ->
        acc
    end)
  end

  defp decode_int_map(_other), do: %{}

  defp decode_ingest_thread({native_thread_id, camera_name, native_thread_name, status})
       when is_integer(native_thread_id) and native_thread_id > 0 and is_binary(camera_name) and
              is_binary(native_thread_name) and is_binary(status) do
    [
      %{
        nativeThreadId: native_thread_id,
        cameraName: blank_to_nil(camera_name),
        nativeThreadName: blank_to_nil(native_thread_name),
        status: blank_to_nil(status)
      }
    ]
  end

  defp decode_ingest_thread(_thread), do: []

  defp decode_metadata(%{} = metadata) do
    %{
      streams:
        metadata
        |> get_stat("streams")
        |> decode_streams(),
      format:
        metadata
        |> get_stat("format")
        |> decode_format()
    }
  end

  defp decode_metadata(_metadata), do: %{streams: [], format: %{}}

  defp decode_streams(streams) when is_list(streams) do
    streams
    |> Enum.map(&decode_stream/1)
    |> Enum.reject(&(&1 == %{}))
  end

  defp decode_streams(_streams), do: []

  defp decode_stream(%{} = stream) do
    [
      {"index", ["index"], &non_negative_int/1},
      {"codec_type", ["codec_type", "codecType"], &blank_to_nil/1},
      {"codec_name", ["codec_name", "codecName"], &blank_to_nil/1},
      {"profile", ["profile"], &blank_to_nil/1},
      {"level", ["level"], &positive_int/1},
      {"width", ["width"], &positive_int/1},
      {"height", ["height"], &positive_int/1},
      {"avg_frame_rate", ["avg_frame_rate", "avgFrameRate"], &blank_to_nil/1},
      {"r_frame_rate", ["r_frame_rate", "rFrameRate"], &blank_to_nil/1},
      {"bit_rate", ["bit_rate", "bitRate"], &positive_int/1},
      {"sample_rate", ["sample_rate", "sampleRate"], &positive_int/1}
    ]
    |> Enum.reduce(%{}, fn {target_key, source_keys, normalizer}, acc ->
      case normalizer.(first_stat(stream, source_keys)) do
        nil -> acc
        value -> Map.put(acc, target_key, value)
      end
    end)
  end

  defp decode_stream(_stream), do: %{}

  defp decode_format(%{} = format) do
    case positive_int(get_stat(format, "bitRate") || get_stat(format, "bit_rate")) do
      nil -> %{}
      bit_rate -> %{"bit_rate" => bit_rate}
    end
  end

  defp decode_format(_format), do: %{}

  defp get_stat(stats, key), do: Map.get(stats, key) || Map.get(stats, String.to_atom(key))

  defp first_stat(stats, keys) when is_list(keys) do
    Enum.find_value(keys, &get_stat(stats, &1))
  end

  defp positive_int(value) when is_integer(value) and value > 0, do: value
  defp positive_int(_value), do: nil

  defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_int(_value), do: 0

  defp non_negative_int_list(values) when is_list(values) do
    Enum.map(values, &non_negative_int/1)
  end

  defp non_negative_int_list(_values), do: []

  defp zero_to_nil(value) when is_integer(value) and value > 0, do: value
  defp zero_to_nil(_value), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_value), do: nil
end
