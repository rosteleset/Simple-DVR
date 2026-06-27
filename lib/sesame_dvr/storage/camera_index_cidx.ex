defmodule SesameDvr.Storage.CameraIndexCidx do
  @moduledoc false

  import Bitwise

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @extension ".cidx"
  @term_extension ".term"
  @header_size 65_536
  @header_a_offset 0
  @header_b_offset @header_size
  @blocks_offset @header_size * 2
  @block_size 1_024
  @table_entry_size 64
  @coverage_seconds 3_600
  @coverage_bitmap_bytes div(@coverage_seconds, 8)
  @nil_i64 -1
  @state_present 1
  @state_deleted 2
  @header_magic <<"SESAME_CIDX_HDR1">>
  @block_magic <<"SESAME_CIDX_BLK1">>
  @block_event_summary_magic <<"EVS1">>
  @header_prefix_bytes byte_size(@header_magic) + 2 + 2 + 8 + 4 + 4 + 4 + 8 + 8 + 8 +
                         8 + 8 + 4 + 8 + 8 + 4 + 4 + 4 + 4
  @block_body_bytes byte_size(@block_magic) + 2 + 1 + 1 + 8 + 8 + 8 + 8 + 8 + 4 + 8 +
                      1 + 4 + @coverage_bitmap_bytes
  @metrics_table __MODULE__.Metrics

  def extension, do: @extension

  def path_for_term_path(path) when is_binary(path) do
    if String.ends_with?(path, @term_extension) do
      String.replace_suffix(path, @term_extension, @extension)
    else
      path <> @extension
    end
  end

  def term_path_for_cidx_path(path) when is_binary(path) do
    if String.ends_with?(path, @extension) do
      String.replace_suffix(path, @extension, @term_extension)
    else
      path
    end
  end

  def enqueue_native_intent(entry) when is_map(entry) do
    with {:ok, intent} <- native_intent_from_delta_entry(entry),
         :ok <- FFmpegIngest.cidx_intent_enqueue(intent) do
      :ok
    else
      :unavailable -> :unavailable
      {:error, _reason} -> :unavailable
      _other -> :unavailable
    end
  end

  def enqueue_native_intent(_entry), do: :unavailable

  def flush_native_intents(max_groups, max_workers \\ 1, max_workers_per_volume \\ 1)
      when is_integer(max_groups) and is_integer(max_workers) and
             is_integer(max_workers_per_volume) do
    case FFmpegIngest.cidx_intent_flush(
           max(max_groups, 0),
           max(max_workers, 1),
           max(max_workers_per_volume, 1)
         ) do
      {:ok, results, stats} ->
        {:ok, Enum.map(results, &native_intent_result/1), native_intent_stats_map(stats)}

      :unavailable ->
        :unavailable

      {:error, reason} ->
        {:error, reason}

      _other ->
        :unavailable
    end
  end

  def native_intent_stats do
    case FFmpegIngest.cidx_intent_stats() do
      {:ok, stats} -> {:ok, native_intent_stats_map(stats)}
      :unavailable -> :unavailable
      {:error, reason} -> {:error, reason}
      _other -> :unavailable
    end
  end

  def empty_native_intent_stats, do: native_intent_stats_map(:empty)

  def stats do
    table = ensure_metrics_table()

    %{
      rewrite: metric_op_stats(table, :rewrite),
      patch: metric_op_stats(table, :patch),
      patchBatch: metric_batch_stats(table, :patch_batch),
      patchPhases: %{
        prepare: metric_op_stats(table, :patch_prepare),
        readHeader: metric_op_stats(table, :patch_read_header),
        decodeTable: metric_op_stats(table, :patch_decode_table),
        encode: metric_op_stats(table, :patch_encode),
        pwrite: metric_op_stats(table, :patch_pwrite)
      },
      load: metric_op_stats(table, :load),
      fallbackRewriteCount: metric_value(table, :fallback_rewrite_count),
      corruptCount: metric_value(table, :corrupt_count),
      collisionCount: metric_value(table, :collision_count),
      layoutCache: layout_cache_stats(table)
    }
  end

  def reset_metrics do
    true = :ets.delete_all_objects(ensure_metrics_table())
    :ok
  end

  def clear_layout_cache, do: :ok

  def patch_hour_changes_batch(requests, _opts \\ []) when is_list(requests) do
    case native_patch_hour_changes_batch(requests) do
      {:ok, results} ->
        {:ok, results}

      :unavailable ->
        {:error, :native_cidx_patch_unavailable}
    end
  end

  def load(path, volume_id, camera, writer_id, opts \\ [])
      when is_binary(path) and is_binary(camera) do
    metric_time(:load, 0, fn ->
      with {:ok, body} <- RawFileIO.read(path, source: :camera_index_cidx_load),
           {:ok, header} <- decode_header(body),
           {:ok, index} <- decode_index(body, header, volume_id, camera, writer_id, opts) do
        {:ok, index}
      else
        _other ->
          invalidate_layout_cache(path)
          metric_incr(:corrupt_count)
          :error
      end
    end)
  end

  defp decode_index(body, header, volume_id, camera, writer_id, _opts) do
    block_limit = @blocks_offset + header.capacity * @block_size

    if byte_size(body) < block_limit do
      :error
    else
      with {:ok, table_entries} <- decode_table(header.table) do
        decoded =
          Enum.reduce_while(table_entries, {:ok, %{}, MapSet.new()}, fn
            %{state: @state_present} = entry, {:ok, hours, deleted} ->
              case decode_block(body, entry) do
                {:ok, block} ->
                  hour_key = hour_key_from_epoch_hour(block.epoch_hour)

                  placement =
                    placement_from_block(
                      camera,
                      writer_id,
                      hour_key,
                      block
                    )

                  {:cont, {:ok, Map.put(hours, hour_key, [placement]), deleted}}

                :error ->
                  {:halt, :error}
              end

            %{state: @state_deleted, epoch_hour: epoch_hour}, {:ok, hours, deleted} ->
              {:cont, {:ok, hours, MapSet.put(deleted, hour_key_from_epoch_hour(epoch_hour))}}

            _entry, acc ->
              {:cont, acc}
          end)

        case decoded do
          {:ok, hours, deleted} ->
            index =
              %{
                version: 1,
                volume_id: volume_id,
                writer_id: writer_id,
                camera: camera,
                updated_at_unix: header.updated_at_unix,
                hour_count: header.hour_count,
                segment_count: header.segment_count,
                bytes: header.bytes,
                retention_pending_count: header.retention_pending_count,
                from_unix_ms: nullable_i64(header.from_unix_ms),
                to_unix_ms: nullable_i64(header.to_unix_ms),
                latest_segment_unix_ms: nullable_i64(header.latest_segment_unix_ms),
                generation: header.generation,
                hours: hours
              }
              |> maybe_put_deleted_hours(deleted)
              |> drop_nil_values()

            {:ok, index}

          :error ->
            :error
        end
      end
    end
  end

  defp native_patch_hour_changes_batch(requests) do
    started_us = System.monotonic_time(:microsecond)

    with {:ok, native_requests} <- native_patch_requests(requests),
         {:ok, native_results} <- FFmpegIngest.cidx_patch_batch(native_requests),
         {:ok, native_results} <- normalize_native_patch_results(native_results) do
      elapsed_us = elapsed_us(started_us)

      total_bytes =
        native_results
        |> Enum.reduce(0, fn
          {:ok, result}, acc -> acc + native_patch_written_bytes(result)
          _other, acc -> acc
        end)

      request_count = length(native_results)
      :ok = metric_record_batch(:patch_batch, request_count, total_bytes, elapsed_us)
      :ok = metric_record_many(:patch, request_count, total_bytes, elapsed_us)

      Enum.each(requests, fn request ->
        request
        |> Map.get(:path)
        |> invalidate_layout_cache()
      end)

      {:ok,
       requests
       |> Enum.zip(native_results)
       |> Enum.map(fn {request, result} -> native_patch_result(request, result) end)}
    else
      :unavailable -> :unavailable
      {:error, _reason} -> :unavailable
      _other -> :unavailable
    end
  end

  defp normalize_native_patch_results({:ok, results}) when is_list(results), do: {:ok, results}
  defp normalize_native_patch_results(results) when is_list(results), do: {:ok, results}
  defp normalize_native_patch_results(_other), do: :unavailable

  defp native_patch_written_bytes(
         {{_generation, _hour_count, _segment_count, _bytes, _retention_pending_count},
          {_from_unix_ms, _to_unix_ms, _latest_segment_unix_ms, _updated_at_unix},
          {_added_hours, _updated_hours, _deleted_hours, _upserted_hours, _patched_blocks,
           written_bytes}}
       )
       when is_integer(written_bytes),
       do: written_bytes

  defp native_patch_written_bytes(_result), do: 0

  defp native_intent_from_delta_entry(%{state: state} = entry)
       when state in [:present, :deleted] do
    with {:ok, path} <- native_intent_path(entry),
         {:ok, deleted_hour_keys, updates} <- native_intent_changes(entry) do
      {:ok,
       {
         {
           path,
           Map.get(entry, :volume_id),
           Map.get(entry, :volume_root) || "",
           Map.get(entry, :camera),
           Map.get(entry, :writer_id) || ""
         },
         {
           Map.get(entry, :skip_volume_index?, false) == true,
           native_intent_queued_ms(entry)
         },
         deleted_hour_keys,
         updates
       }}
    end
  end

  defp native_intent_from_delta_entry(_entry), do: :unavailable

  defp native_intent_path(entry) do
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         volume_root when is_binary(volume_root) <- Map.get(entry, :volume_root),
         camera when is_binary(camera) <- Map.get(entry, :camera) do
      writer_id = Map.get(entry, :writer_id) || ""
      volume = %Volume{id: volume_id, root: volume_root}

      term_filename =
        IndexNaming.filename(".camera_index.term", ".camera_index.", ".term", writer_id)

      {:ok,
       volume
       |> ArchiveStorage.camera_path(camera)
       |> Path.join(term_filename)
       |> path_for_term_path()}
    else
      _other -> :unavailable
    end
  end

  defp native_intent_changes(%{state: :deleted, hour_key: hour_key})
       when is_binary(hour_key),
       do: {:ok, [hour_key], []}

  defp native_intent_changes(%{state: :present, hour_key: hour_key, hour_index: hour_index})
       when is_binary(hour_key) and is_map(hour_index) do
    case native_patch_update(%{hour_key: hour_key, hour_index: hour_index}) do
      :unavailable -> :unavailable
      update -> {:ok, [], [update]}
    end
  end

  defp native_intent_changes(_entry), do: :unavailable

  defp native_intent_result({meta, result}) do
    request = native_intent_request_meta(meta)

    case native_patch_result(request, result) do
      {:ok, patch_result} ->
        {:ok,
         patch_result
         |> Map.put(:volume_id, Map.get(request, :volume_id))
         |> Map.put(:volume_root, Map.get(request, :volume_root))
         |> Map.put(:camera, Map.get(request, :camera))
         |> Map.put(:writer_id, Map.get(request, :writer_id))
         |> Map.put(:skip_volume_index?, Map.get(request, :skip_volume_index?, false))
         |> Map.put(:queued_ms, Map.get(request, :queued_ms))
         |> Map.put(:intent_upserts, Map.get(request, :intent_upserts, 0))
         |> Map.put(:intent_deletes, Map.get(request, :intent_deletes, 0))}

      {:error, reason} ->
        {:error, request, reason}
    end
  end

  defp native_intent_result(_other), do: {:error, %{}, :invalid_native_intent_result}

  defp native_intent_request_meta(
         {{path, volume_id, volume_root, camera, writer_id}, {skip_volume_index?, queued_ms},
          {upsert_count, delete_count}}
       ) do
    %{
      path: path,
      volume_id: volume_id,
      volume_root: volume_root,
      camera: camera,
      writer_id: writer_id,
      skip_volume_index?: skip_volume_index? == true,
      queued_ms: queued_ms,
      intent_upserts: upsert_count,
      intent_deletes: delete_count
    }
  end

  defp native_intent_request_meta(_other), do: %{}

  defp native_intent_stats_map(
         {pending_groups, pending_hours, pending_upserts, pending_deletes, oldest_queued_ms}
       ) do
    now_ms = System.system_time(:millisecond)

    native_intent_stats_with_counters(%{
      pending_groups: max(pending_groups, 0),
      pending_hours: max(pending_hours, 0),
      pending_upserts: max(pending_upserts, 0),
      pending_deletes: max(pending_deletes, 0),
      oldest_queued_ms: normalize_oldest_queued_ms(oldest_queued_ms),
      oldest_age_ms: oldest_age_ms(now_ms, oldest_queued_ms)
    })
  end

  defp native_intent_stats_map(
         {pending_groups, pending_hours, pending_upserts, pending_deletes, oldest_queued_ms,
          enqueue_calls, enqueued_groups, enqueued_upserts, enqueued_deletes, coalesced_groups,
          replaced_upserts, flush_calls, flushed_groups, flushed_upserts, flushed_deletes,
          failed_groups}
       ) do
    now_ms = System.system_time(:millisecond)

    %{
      pending_groups: max(pending_groups, 0),
      pending_hours: max(pending_hours, 0),
      pending_upserts: max(pending_upserts, 0),
      pending_deletes: max(pending_deletes, 0),
      oldest_queued_ms: normalize_oldest_queued_ms(oldest_queued_ms),
      oldest_age_ms: oldest_age_ms(now_ms, oldest_queued_ms),
      enqueue_calls: max(enqueue_calls, 0),
      enqueued_groups: max(enqueued_groups, 0),
      enqueued_upserts: max(enqueued_upserts, 0),
      enqueued_deletes: max(enqueued_deletes, 0),
      coalesced_groups: max(coalesced_groups, 0),
      replaced_upserts: max(replaced_upserts, 0),
      flush_calls: max(flush_calls, 0),
      flushed_groups: max(flushed_groups, 0),
      flushed_upserts: max(flushed_upserts, 0),
      flushed_deletes: max(flushed_deletes, 0),
      failed_groups: max(failed_groups, 0)
    }
  end

  defp native_intent_stats_map(
         {{pending_groups, pending_hours, pending_upserts, pending_deletes, oldest_queued_ms},
          {enqueue_calls, enqueued_groups, enqueued_upserts, enqueued_deletes, coalesced_groups,
           replaced_upserts},
          {flush_calls, flushed_groups, flushed_upserts, flushed_deletes, failed_groups}}
       ) do
    native_intent_stats_map({
      pending_groups,
      pending_hours,
      pending_upserts,
      pending_deletes,
      oldest_queued_ms,
      enqueue_calls,
      enqueued_groups,
      enqueued_upserts,
      enqueued_deletes,
      coalesced_groups,
      replaced_upserts,
      flush_calls,
      flushed_groups,
      flushed_upserts,
      flushed_deletes,
      failed_groups
    })
  end

  defp native_intent_stats_map(_other) do
    native_intent_stats_with_counters(%{
      pending_groups: 0,
      pending_hours: 0,
      pending_upserts: 0,
      pending_deletes: 0,
      oldest_queued_ms: nil,
      oldest_age_ms: 0
    })
  end

  defp native_intent_stats_with_counters(stats) when is_map(stats) do
    Map.merge(
      %{
        enqueue_calls: 0,
        enqueued_groups: 0,
        enqueued_upserts: 0,
        enqueued_deletes: 0,
        coalesced_groups: 0,
        replaced_upserts: 0,
        flush_calls: 0,
        flushed_groups: 0,
        flushed_upserts: 0,
        flushed_deletes: 0,
        failed_groups: 0
      },
      stats
    )
  end

  defp native_intent_queued_ms(entry) when is_map(entry) do
    queued_ms = Map.get(entry, :queued_ms)

    if is_integer(queued_ms) and queued_ms >= 1_000_000_000_000 do
      queued_ms
    else
      System.system_time(:millisecond)
    end
  end

  defp normalize_oldest_queued_ms(value) when is_integer(value) and value > 0, do: value
  defp normalize_oldest_queued_ms(_value), do: nil

  defp oldest_age_ms(now_ms, queued_ms) when is_integer(queued_ms) and queued_ms > 0,
    do: max(now_ms - queued_ms, 0)

  defp oldest_age_ms(_now_ms, _queued_ms), do: 0

  defp native_patch_requests(requests) do
    requests
    |> Enum.map(&native_patch_request/1)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, request}, {:ok, acc} -> {:cont, {:ok, [request | acc]}}
      :unavailable, _acc -> {:halt, :unavailable}
    end)
    |> case do
      {:ok, requests} -> {:ok, Enum.reverse(requests)}
      :unavailable -> :unavailable
    end
  end

  defp native_patch_request(request) when is_map(request) do
    path = Map.get(request, :path)
    volume_id = Map.get(request, :volume_id)
    camera = Map.get(request, :camera)
    writer_id = Map.get(request, :writer_id) || ""

    deleted_hour_keys =
      request
      |> Map.get(:deleted_hour_keys, [])
      |> normalize_hour_key_list()
      |> Enum.filter(&is_binary/1)

    updates =
      request
      |> Map.get(:updates, [])
      |> maybe_normalize_patch_updates(Map.get(request, :trusted_updates?) == true)
      |> Enum.map(&native_patch_update/1)

    header_context = native_patch_header_context(request)

    cond do
      not (is_binary(path) and is_binary(volume_id) and is_binary(camera) and
               is_binary(writer_id)) ->
        :unavailable

      header_context == :missing_mirror ->
        :unavailable

      Enum.any?(updates, &match?(:unavailable, &1)) ->
        :unavailable

      true ->
        {:ok,
         case header_context do
           nil -> {path, volume_id, camera, writer_id, deleted_hour_keys, updates}
           context -> {path, volume_id, camera, writer_id, deleted_hour_keys, updates, context}
         end}
    end
  end

  defp native_patch_request(_request), do: :unavailable

  defp native_patch_header_context(request) when is_map(request) do
    case Map.get(request, :disk_state) || Map.get(request, "disk_state") do
      "new" -> "new"
      :new -> "new"
      "missing_mirror" -> :missing_mirror
      :missing_mirror -> :missing_mirror
      _state -> Map.get(request, :disk_header) || Map.get(request, "disk_header")
    end
  end

  defp native_patch_header_context(_request), do: nil

  defp maybe_normalize_patch_updates(updates, true) when is_list(updates), do: updates
  defp maybe_normalize_patch_updates(updates, _trusted?), do: normalize_patch_updates(updates)

  defp native_patch_update(%{hour_key: hour_key, hour_index: hour_index})
       when is_binary(hour_key) and is_map(hour_index) do
    summary = map_value(hour_index, :summary) || %{}

    with generation when is_integer(generation) <-
           integer_value(map_value(hour_index, :generation), 0),
         from_unix_ms when is_integer(from_unix_ms) <-
           native_i64(map_value(summary, :from_unix_ms)),
         to_unix_ms when is_integer(to_unix_ms) <- native_i64(map_value(summary, :to_unix_ms)),
         bytes when is_integer(bytes) <- integer_value(map_value(summary, :bytes), 0),
         count when is_integer(count) <- integer_value(map_value(summary, :count), 0),
         ranges when is_list(ranges) <- native_ranges(map_value(summary, :ranges) || []) do
      {
        hour_key,
        {
          generation,
          from_unix_ms,
          to_unix_ms,
          to_unix_ms,
          max(count, 0),
          max(bytes, 0),
          map_value(hour_index, :retention_pending) == true
        },
        ranges
      }
    else
      _other -> :unavailable
    end
  end

  defp native_patch_update(_update), do: :unavailable

  defp native_i64(value) when is_integer(value), do: value
  defp native_i64(_value), do: @nil_i64

  defp native_ranges(ranges) when is_list(ranges) do
    ranges
    |> Enum.flat_map(fn
      %{from: from, duration: duration} when is_number(from) and is_number(duration) ->
        [{from / 1, duration / 1}]

      _other ->
        []
    end)
  end

  defp native_patch_result(
         request,
         {:ok,
          {{generation, hour_count, segment_count, bytes, retention_pending_count},
           {from_unix_ms, to_unix_ms, latest_segment_unix_ms, updated_at_unix},
           {added_hours, updated_hours, deleted_hours, upserted_hours, patched_blocks,
            written_bytes}, disk_header}}
       ) do
    summary =
      %{
        from_unix_ms: nullable_i64(from_unix_ms),
        to_unix_ms: nullable_i64(to_unix_ms),
        latest_segment_unix_ms: nullable_i64(latest_segment_unix_ms),
        hour_count: hour_count,
        segment_count: segment_count,
        bytes: bytes,
        retention_pending_count: retention_pending_count,
        updated_at_unix: nullable_i64(updated_at_unix),
        generation: generation
      }
      |> drop_nil_values()

    {:ok,
     %{
       index:
         summary
         |> Map.put(:version, 1)
         |> Map.put(:volume_id, Map.get(request, :volume_id))
         |> Map.put(:writer_id, Map.get(request, :writer_id))
         |> Map.put(:camera, Map.get(request, :camera))
         |> Map.put(:hours, %{}),
       summary: summary,
       bytes: written_bytes,
       read_ms: 0,
       encode_ms: 0,
       write_ms: 0,
       added_hours: added_hours,
       updated_hours: updated_hours,
       deleted_hours: deleted_hours,
       upserted_hours: upserted_hours,
       patched_blocks: patched_blocks,
       disk_header: disk_header
     }}
  end

  defp native_patch_result(
         request,
         {:ok,
          {{generation, hour_count, segment_count, bytes, retention_pending_count},
           {from_unix_ms, to_unix_ms, latest_segment_unix_ms, updated_at_unix},
           {added_hours, updated_hours, deleted_hours, upserted_hours, patched_blocks,
            written_bytes}}}
       ) do
    native_patch_result(
      request,
      {:ok,
       {{generation, hour_count, segment_count, bytes, retention_pending_count},
        {from_unix_ms, to_unix_ms, latest_segment_unix_ms, updated_at_unix},
        {added_hours, updated_hours, deleted_hours, upserted_hours, patched_blocks,
         written_bytes}, nil}}
    )
  end

  defp native_patch_result(_request, {:error, reason}), do: {:error, reason}
  defp native_patch_result(_request, _result), do: {:error, :native_cidx_patch_failed}

  defp normalize_hour_key_list(%MapSet{} = changed_hour_keys),
    do: MapSet.to_list(changed_hour_keys)

  defp normalize_hour_key_list(changed_hour_keys) when is_list(changed_hour_keys),
    do: changed_hour_keys

  defp normalize_hour_key_list(changed_hour_key), do: List.wrap(changed_hour_key)

  defp normalize_patch_updates(updates) do
    updates
    |> List.flatten()
    |> Enum.flat_map(fn
      %{hour_key: hour_key, hour_index: hour_index} = update
      when is_binary(hour_key) and is_map(hour_index) ->
        [update]

      _other ->
        []
    end)
  end

  defp decode_header(body) when byte_size(body) >= @blocks_offset do
    body
    |> decode_headers()
    |> case do
      [] -> :error
      [header | _rest] -> {:ok, header}
    end
  end

  defp decode_header(_body), do: :error

  defp decode_headers(body) do
    [@header_a_offset, @header_b_offset]
    |> Enum.flat_map(fn offset ->
      case decode_header_slot(binary_part(body, offset, @header_size)) do
        {:ok, header} -> [header]
        :error -> []
      end
    end)
    |> Enum.sort_by(& &1.generation, :desc)
  end

  defp decode_header_slot(
         <<
           @header_magic::binary,
           @version::unsigned-big-integer-size(16),
           slot::unsigned-big-integer-size(16),
           generation::unsigned-big-integer-size(64),
           capacity::unsigned-big-integer-size(32),
           retention_hours::unsigned-big-integer-size(32),
           @block_size::unsigned-big-integer-size(32),
           created_at_unix::signed-big-integer-size(64),
           updated_at_unix::signed-big-integer-size(64),
           from_unix_ms::signed-big-integer-size(64),
           to_unix_ms::signed-big-integer-size(64),
           latest_segment_unix_ms::signed-big-integer-size(64),
           hour_count::unsigned-big-integer-size(32),
           segment_count::unsigned-big-integer-size(64),
           bytes::unsigned-big-integer-size(64),
           retention_pending_count::unsigned-big-integer-size(32),
           flags::unsigned-big-integer-size(32),
           table_bytes::unsigned-big-integer-size(32),
           table_crc::unsigned-big-integer-size(32),
           rest::binary
         >> = header
       )
       when slot in [0, 1] and capacity > 0 and
              table_bytes == capacity * @table_entry_size and
              byte_size(rest) >= table_bytes + 4 do
    header_body_bytes = @header_prefix_bytes + table_bytes

    <<table::binary-size(table_bytes), crc::unsigned-big-integer-size(32), _padding::binary>> =
      rest

    cond do
      :erlang.crc32(table) != table_crc ->
        :error

      :erlang.crc32(binary_part(header, 0, header_body_bytes)) != crc ->
        :error

      true ->
        {:ok,
         %{
           slot: slot,
           generation: generation,
           capacity: capacity,
           retention_hours: retention_hours,
           block_size: @block_size,
           created_at_unix: created_at_unix,
           updated_at_unix: updated_at_unix,
           from_unix_ms: from_unix_ms,
           to_unix_ms: to_unix_ms,
           latest_segment_unix_ms: latest_segment_unix_ms,
           hour_count: hour_count,
           segment_count: segment_count,
           bytes: bytes,
           retention_pending_count: retention_pending_count,
           flags: flags,
           table: table
         }}
    end
  end

  defp decode_header_slot(_header), do: :error

  defp decode_table(table) when rem(byte_size(table), @table_entry_size) == 0 do
    table
    |> decode_table_entries([])
    |> then(&{:ok, &1})
  end

  defp decode_table(_table), do: :error

  defp decode_table_entries(<<>>, acc), do: Enum.reverse(acc)

  defp decode_table_entries(
         <<
           state::unsigned-big-integer-size(8),
           block_index::unsigned-big-integer-size(32),
           epoch_hour::signed-big-integer-size(64),
           hour_generation::unsigned-big-integer-size(64),
           block_crc::unsigned-big-integer-size(32),
           from_unix_ms::signed-big-integer-size(64),
           to_unix_ms::signed-big-integer-size(64),
           latest_segment_unix_ms::signed-big-integer-size(64),
           segment_count::unsigned-big-integer-size(32),
           retention_pending::unsigned-big-integer-size(8),
           bytes::unsigned-big-integer-size(64),
           _padding::unsigned-big-integer-size(16),
           rest::binary
         >>,
         acc
       ) do
    entry = %{
      state: state,
      block_index: block_index,
      epoch_hour: epoch_hour,
      hour_generation: hour_generation,
      block_crc: block_crc,
      from_unix_ms: nullable_i64(from_unix_ms),
      to_unix_ms: nullable_i64(to_unix_ms),
      latest_segment_unix_ms: nullable_i64(latest_segment_unix_ms),
      segment_count: segment_count,
      retention_pending: retention_pending != 0,
      bytes: bytes
    }

    decode_table_entries(rest, [entry | acc])
  end

  defp decode_block(body, %{block_index: block_index, block_crc: expected_crc})
       when is_integer(block_index) and block_index >= 0 do
    offset = @blocks_offset + block_index * @block_size

    with true <- byte_size(body) >= offset + @block_size,
         block <- binary_part(body, offset, @block_size),
         {:ok, decoded, crc} <- decode_block_payload(block),
         true <- expected_crc == 0 or expected_crc == crc do
      {:ok, decoded}
    else
      _other -> :error
    end
  end

  defp decode_block(_body, _entry), do: :error

  defp decode_block_payload(
         <<
           @block_magic::binary,
           @version::unsigned-big-integer-size(16),
           @state_present::unsigned-big-integer-size(8),
           retention_pending::unsigned-big-integer-size(8),
           epoch_hour::signed-big-integer-size(64),
           generation::unsigned-big-integer-size(64),
           from_unix_ms::signed-big-integer-size(64),
           to_unix_ms::signed-big-integer-size(64),
           latest_segment_unix_ms::signed-big-integer-size(64),
           segment_count::unsigned-big-integer-size(32),
           bytes::unsigned-big-integer-size(64),
           _reserved1::unsigned-big-integer-size(8),
           _reserved2::unsigned-big-integer-size(32),
           coverage_bitmap::binary-size(@coverage_bitmap_bytes),
           crc::unsigned-big-integer-size(32),
           padding::binary
         >> = block
       ) do
    body = binary_part(block, 0, @block_body_bytes)

    if :erlang.crc32(body) == crc do
      {:ok,
       %{
         epoch_hour: epoch_hour,
         generation: generation,
         from_unix_ms: nullable_i64(from_unix_ms),
         to_unix_ms: nullable_i64(to_unix_ms),
         latest_segment_unix_ms: nullable_i64(latest_segment_unix_ms),
         segment_count: segment_count,
         bytes: bytes,
         retention_pending: retention_pending != 0,
         event_summary: decode_block_event_summary(padding),
         coverage_bitmap: coverage_bitmap
       }, crc}
    else
      :error
    end
  end

  defp decode_block_payload(_block), do: :error

  defp decode_block_event_summary(<<
         @block_event_summary_magic::binary,
         size::unsigned-big-integer-size(32),
         rest::binary
       >>)
       when byte_size(rest) >= size do
    <<payload::binary-size(size), _tail::binary>> = rest

    case :erlang.binary_to_term(payload) do
      event_summary when is_map(event_summary) -> normalize_event_summary(event_summary)
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp decode_block_event_summary(_padding), do: nil

  defp normalize_event_summary(%{
         count: count,
         from_unix_ms: from_ms,
         to_unix_ms: to_ms,
         duration_ms: duration_ms,
         bytes: bytes
       })
       when is_integer(count) and count > 0 and is_integer(from_ms) and is_integer(to_ms) and
              to_ms > from_ms do
    %{
      count: count,
      from_unix_ms: from_ms,
      to_unix_ms: to_ms,
      duration_ms: max(integer_value(duration_ms, 0), 0),
      bytes: max(integer_value(bytes, 0), 0)
    }
  end

  defp normalize_event_summary(_event_summary), do: nil

  defp placement_from_block(camera, writer_id, hour_key, block) do
    summary =
      %{
        count: block.segment_count,
        from_unix_ms: block.from_unix_ms,
        to_unix_ms: block.to_unix_ms,
        ranges: ranges_from_coverage_bitmap(hour_key, block.coverage_bitmap),
        bytes: block.bytes
      }
      |> drop_nil_values()

    %{
      hour_key: hour_key,
      hour_path: Path.join(["segments", camera | String.split(hour_key, "/")]),
      index_file: HourIndex.filename(hour_index_writer_id: writer_id),
      from_unix_ms: block.from_unix_ms,
      to_unix_ms: block.to_unix_ms,
      segment_count: block.segment_count,
      bytes: block.bytes,
      latest_segment_unix_ms: block.latest_segment_unix_ms,
      generation: block.generation,
      status: :online,
      retention_pending: block.retention_pending,
      event_summary: Map.get(block, :event_summary),
      summary: summary
    }
    |> drop_nil_values()
  end

  defp invalidate_layout_cache(path) when is_binary(path) do
    _ = path
    metric_incr(:layout_cache_invalidate)
    :ok
  end

  defp invalidate_layout_cache(_path), do: :ok

  defp maybe_put_deleted_hours(index, deleted) do
    if MapSet.size(deleted) == 0 do
      Map.delete(index, :deleted_hours)
    else
      Map.put(index, :deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
    end
  end

  defp ranges_from_coverage_bitmap(hour_key, bitmap) do
    with {:ok, hour_start_unix} <- hour_start_unix(hour_key),
         <<bits::unsigned-big-integer-size(@coverage_seconds)>> <- bitmap do
      ranges_from_coverage_bits(bits, hour_start_unix)
    else
      _other -> []
    end
  end

  defp ranges_from_coverage_bits(bits, hour_start_unix) do
    {ranges, current_start} =
      Enum.reduce(0..(@coverage_seconds - 1), {[], nil}, fn second, {ranges, current_start} ->
        if coverage_bit_set?(bits, second) do
          {ranges, current_start || second}
        else
          close_coverage_range(ranges, current_start, second, hour_start_unix)
        end
      end)

    {ranges, nil} =
      close_coverage_range(ranges, current_start, @coverage_seconds, hour_start_unix)

    Enum.reverse(ranges)
  end

  defp coverage_bit_set?(bits, second),
    do: (bits &&& 1 <<< (@coverage_seconds - 1 - second)) != 0

  defp close_coverage_range(ranges, nil, _end_second, _hour_start_unix), do: {ranges, nil}

  defp close_coverage_range(ranges, start_second, end_second, hour_start_unix) do
    range = %{from: hour_start_unix + start_second, duration: end_second - start_second}
    {[range | ranges], nil}
  end

  defp hour_start_unix(hour_key) when is_binary(hour_key) do
    case String.split(hour_key, "/") do
      [year, month, day, hour] ->
        with {year, ""} <- Integer.parse(year),
             {month, ""} <- Integer.parse(month),
             {day, ""} <- Integer.parse(day),
             {hour, ""} <- Integer.parse(hour),
             {:ok, date} <- Date.new(year, month, day),
             {:ok, time} <- Time.new(hour, 0, 0),
             {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
          {:ok, DateTime.to_unix(datetime)}
        else
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp hour_start_unix(_hour_key), do: :error

  defp hour_key_from_epoch_hour(epoch_hour) when is_integer(epoch_hour) and epoch_hour >= 0 do
    epoch_hour
    |> Kernel.*(3_600)
    |> DateTime.from_unix!()
    |> then(fn datetime ->
      Enum.join(
        [
          pad_int(datetime.year, 4),
          pad_int(datetime.month, 2),
          pad_int(datetime.day, 2),
          pad_int(datetime.hour, 2)
        ],
        "/"
      )
    end)
  end

  defp hour_key_from_epoch_hour(_epoch_hour), do: "1970/01/01/00"

  defp pad_int(value, width), do: value |> Integer.to_string() |> String.pad_leading(width, "0")

  defp nullable_i64(@nil_i64), do: nil
  defp nullable_i64(value), do: value

  defp integer_value(value, _default) when is_integer(value) and value >= 0, do: value
  defp integer_value(_value, default), do: default

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)

  defp map_value(map, key) when is_map(map) and is_atom(key),
    do: Map.get(map, key) || Map.get(map, Atom.to_string(key))

  defp map_value(_map, _key), do: nil

  defp metric_time(op, bytes, fun) when is_function(fun, 0) do
    started_us = System.monotonic_time(:microsecond)
    result = fun.()
    metric_record(op, bytes, elapsed_us(started_us))
    result
  end

  defp metric_record(op, bytes, elapsed_us) when is_atom(op) do
    metric_record_many(op, 1, bytes, elapsed_us)
  end

  defp metric_record_many(_op, count, _bytes, _elapsed_us)
       when not is_integer(count) or count <= 0,
       do: :ok

  defp metric_record_many(op, count, bytes, elapsed_us) when is_atom(op) do
    table = ensure_metrics_table()
    bytes = if is_integer(bytes) and bytes > 0, do: bytes, else: 0
    elapsed_us = if is_integer(elapsed_us) and elapsed_us > 0, do: elapsed_us, else: 0
    per_item_us = div(elapsed_us, count)

    metric_update_counter(table, {op, :count}, count, {{op, :count}, 0})
    metric_update_counter(table, {op, :bytes}, bytes, {{op, :bytes}, 0})
    metric_update_counter(table, {op, :us_total}, elapsed_us, {{op, :us_total}, 0})
    metric_insert(table, {{op, :us_last}, per_item_us})
    metric_put_max(table, {op, :us_max}, per_item_us)
    :ok
  end

  defp metric_record_batch(op, request_count, bytes, elapsed_us) when is_atom(op) do
    table = ensure_metrics_table()
    request_count = if is_integer(request_count) and request_count > 0, do: request_count, else: 0

    metric_record(op, bytes, elapsed_us)

    metric_update_counter(
      table,
      {op, :batch_request_count},
      request_count,
      {{op, :batch_request_count}, 0}
    )

    metric_insert(table, {{op, :batch_request_last}, request_count})
    metric_put_max(table, {op, :batch_request_max}, request_count)
    :ok
  end

  defp metric_incr(key), do: metric_update_counter(ensure_metrics_table(), key, 1, {key, 0})

  defp metric_update_counter(:undefined, _key, _value, _default), do: :ok

  defp metric_update_counter(table, key, value, default) do
    :ets.update_counter(table, key, {2, value}, default)
    :ok
  rescue
    ArgumentError ->
      :ok
  end

  defp metric_insert(:undefined, _object), do: :ok

  defp metric_insert(table, object) do
    :ets.insert(table, object)
    :ok
  rescue
    ArgumentError ->
      :ok
  end

  defp metric_put_max(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, existing}] when existing >= value -> :ok
      _other -> :ets.insert(table, {key, value})
    end
  rescue
    ArgumentError ->
      :ok
  end

  defp metric_op_stats(table, op) do
    count = metric_value(table, {op, :count})
    us_total = metric_value(table, {op, :us_total})

    %{
      count: count,
      bytes: metric_value(table, {op, :bytes}),
      lastMs: us_to_ms(metric_value(table, {op, :us_last})),
      maxMs: us_to_ms(metric_value(table, {op, :us_max})),
      totalMs: us_to_ms(us_total),
      avgMs: if(count > 0, do: us_to_ms(div(us_total, count)), else: 0)
    }
  end

  defp metric_batch_stats(table, op) do
    stats = metric_op_stats(table, op)
    count = Map.get(stats, :count, 0)
    request_count = metric_value(table, {op, :batch_request_count})
    us_total = metric_value(table, {op, :us_total})

    Map.merge(stats, %{
      batchRequestCount: request_count,
      lastRequests: metric_value(table, {op, :batch_request_last}),
      maxRequests: metric_value(table, {op, :batch_request_max}),
      avgRequestsPerBatch: if(count > 0, do: request_count / count, else: 0),
      avgMsPerRequest: if(request_count > 0, do: us_total / request_count / 1_000, else: 0)
    })
  end

  defp metric_value(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _other -> 0
    end
  end

  defp layout_cache_stats(metrics_table) do
    %{
      entries: 0,
      memoryBytes: 0,
      ttlMs: 0,
      maxEntries: 0,
      enabled: false,
      hits: metric_value(metrics_table, :layout_cache_hit),
      misses: metric_value(metrics_table, :layout_cache_miss),
      puts: metric_value(metrics_table, :layout_cache_put),
      skipped: metric_value(metrics_table, :layout_cache_skipped),
      expired: metric_value(metrics_table, :layout_cache_expired),
      prunedExpired: metric_value(metrics_table, :layout_cache_pruned_expired),
      prunedOverLimit: metric_value(metrics_table, :layout_cache_pruned_over_limit),
      invalidations: metric_value(metrics_table, :layout_cache_invalidate)
    }
  end

  defp ensure_metrics_table do
    case :ets.whereis(@metrics_table) do
      :undefined ->
        try do
          :ets.new(@metrics_table, [:named_table, :public, read_concurrency: true])
        rescue
          ArgumentError -> :ets.whereis(@metrics_table)
        end

      table ->
        table
    end
  end

  defp elapsed_us(started_us), do: max(System.monotonic_time(:microsecond) - started_us, 0)
  defp us_to_ms(us) when is_integer(us), do: div(us, 1_000)
end
