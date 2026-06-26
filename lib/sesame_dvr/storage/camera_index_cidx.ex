defmodule SesameDvr.Storage.CameraIndexCidx do
  @moduledoc false

  import Bitwise

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.RuntimeEnv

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
  @default_retention_hours 72
  @default_safety_hours 4
  @default_layout_cache_ttl_ms 15 * 60 * 1_000
  @default_layout_cache_max_size 8_192
  @state_empty 0
  @state_present 1
  @state_deleted 2
  @header_magic <<"SESAME_CIDX_HDR1">>
  @block_magic <<"SESAME_CIDX_BLK1">>
  @block_event_summary_magic <<"EVS1">>
  @layout_cache_marker :cidx_layout_cache_v1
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

  def clear_layout_cache do
    CameraIndexCache.clear_layout_cache()
  end

  def rewrite(path, index, opts \\ []) when is_binary(path) and is_map(index) do
    started_us = System.monotonic_time(:microsecond)

    case encode_file(index, opts) do
      {:ok, payload, encoded_index, layout} ->
        encode_ms = us_to_ms(elapsed_us(started_us))
        write_started_us = System.monotonic_time(:microsecond)
        raw_opts = raw_source_opts(opts, :camera_index_cidx_rewrite)

        with :ok <- IndexWriteBudget.charge(opts, :camera_index, byte_size(payload)),
             :ok <- ensure_parent(path, raw_opts),
             :ok <- write_payload(path, payload, raw_opts) do
          write_ms = us_to_ms(elapsed_us(write_started_us))
          put_layout_cache(path, layout)
          metric_record(:rewrite, byte_size(payload), elapsed_us(started_us))

          {:ok,
           %{
             index: encoded_index,
             bytes: byte_size(payload),
             encode_ms: encode_ms,
             write_ms: write_ms
           }}
        else
          {:error, _reason} = error ->
            invalidate_layout_cache(path)
            error

          :error ->
            invalidate_layout_cache(path)
            :error
        end

      {:error, _reason} = error ->
        error
    end
  end

  def patch_hours(path, index, changed_hour_keys, opts \\ [])
      when is_binary(path) and is_map(index) do
    changed_hour_keys =
      changed_hour_keys
      |> normalize_hour_key_list()
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    if MapSet.size(changed_hour_keys) == 0 do
      {:ok, %{index: index, bytes: 0, encode_ms: 0, write_ms: 0, patched_blocks: 0}}
    else
      started_us = System.monotonic_time(:microsecond)

      case prepare_patch(path, index, changed_hour_keys, opts) do
        {:ok, writes, patched_blocks, encoded_index, layout} ->
          prepare_us = elapsed_us(started_us)
          encode_ms = us_to_ms(prepare_us)

          bytes =
            Enum.reduce(writes, 0, fn {_offset, payload}, acc -> acc + byte_size(payload) end)

          write_started_us = System.monotonic_time(:microsecond)
          raw_opts = raw_source_opts(opts, :camera_index_cidx_patch)

          case RawFileIO.pwrite_batch([{path, writes}], raw_opts) do
            :ok ->
              write_us = elapsed_us(write_started_us)
              write_ms = us_to_ms(write_us)

              put_layout_cache(path, layout)
              metric_record(:patch_prepare, bytes, prepare_us)
              metric_record(:patch_pwrite, bytes, write_us)
              metric_record(:patch, bytes, elapsed_us(started_us))

              {:ok,
               %{
                 index: encoded_index,
                 bytes: bytes,
                 encode_ms: encode_ms,
                 write_ms: write_ms,
                 patched_blocks: patched_blocks
               }}

            {:error, _reason} = error ->
              invalidate_layout_cache(path)
              error
          end

        {:rewrite, {:ok, result}} ->
          {:ok, Map.merge(%{write_ms: 0, patched_blocks: 0}, result)}

        {:rewrite, {:error, _reason} = error} ->
          error

        {:rewrite, :error} ->
          :error

        {:error, _reason} = error ->
          error
      end
    end
  end

  def patch_hour_changes(
        path,
        volume_id,
        camera,
        writer_id,
        deleted_hour_keys,
        updates,
        opts \\ []
      )
      when is_binary(path) and is_binary(volume_id) and is_binary(camera) do
    deleted_hour_keys =
      deleted_hour_keys
      |> normalize_hour_key_list()
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    updates = normalize_patch_updates(updates)

    if MapSet.size(deleted_hour_keys) == 0 and updates == [] do
      with {:ok, %{header: header}, _read_ms} <- patch_layout(path) do
        {:ok,
         %{
           index: summary_index_from_header(header, volume_id, camera, writer_id),
           summary: summary_from_header(header, camera),
           bytes: 0,
           read_ms: 0,
           encode_ms: 0,
           write_ms: 0,
           added_hours: 0,
           updated_hours: 0,
           deleted_hours: 0,
           upserted_hours: 0,
           patched_blocks: 0
         }}
      else
        _other ->
          invalidate_layout_cache(path)
          {:error, :invalid_cidx}
      end
    else
      started_us = System.monotonic_time(:microsecond)

      case prepare_hour_change_patch(
             path,
             volume_id,
             camera,
             writer_id,
             deleted_hour_keys,
             updates,
             opts
           ) do
        {:ok, writes, result, layout} ->
          prepare_us = elapsed_us(started_us)

          bytes =
            Enum.reduce(writes, 0, fn {_offset, payload}, acc -> acc + byte_size(payload) end)

          write_started_us = System.monotonic_time(:microsecond)
          raw_opts = raw_source_opts(opts, :camera_index_cidx_hour_change_patch)

          case RawFileIO.pwrite_batch([{path, writes}], raw_opts) do
            :ok ->
              write_us = elapsed_us(write_started_us)
              write_ms = us_to_ms(write_us)

              put_layout_cache(path, layout)
              metric_record(:patch_prepare, bytes, prepare_us)
              metric_record(:patch_pwrite, bytes, write_us)
              metric_record(:patch, bytes, elapsed_us(started_us))

              {:ok, %{result | bytes: bytes, write_ms: write_ms}}

            {:error, _reason} = error ->
              invalidate_layout_cache(path)
              error
          end

        {:error, _reason} = error ->
          invalidate_layout_cache(path)
          error
      end
    end
  end

  def patch_hour_changes_batch(requests, opts \\ []) when is_list(requests) do
    case native_patch_hour_changes_batch(requests) do
      {:ok, results} ->
        {:ok, results}

      :unavailable ->
        requests
        |> Enum.with_index()
        |> Enum.map(fn {request, index} ->
          prepare_hour_change_batch_request(request, index)
        end)
        |> flush_prepared_hour_change_batch(opts)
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

  def summary(path, _volume_id, camera, _writer_id, _opts \\ [])
      when is_binary(path) and is_binary(camera) do
    metric_time(:load, @blocks_offset, fn ->
      with {:ok, body} <- read_header_slots(path),
           {:ok, header} <- decode_header(body) do
        {:ok, summary_from_header(header, camera)}
      else
        _other ->
          invalidate_layout_cache(path)
          metric_incr(:corrupt_count)
          :error
      end
    end)
  end

  def hours(path, _volume_id, camera, writer_id, hour_keys, _opts \\ [])
      when is_binary(path) and is_binary(camera) do
    hour_keys =
      hour_keys
      |> normalize_hour_key_list()
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    if MapSet.size(hour_keys) == 0 do
      {:ok, %{}}
    else
      started_us = System.monotonic_time(:microsecond)

      {result, bytes} =
        with {:ok, %{table_entries: table_entries}, layout_bytes} <- load_hours_layout(path),
             entries <- present_entries_for_hour_keys(table_entries, hour_keys),
             {:ok, hours} <- read_present_entry_blocks(path, entries, camera, writer_id) do
          {{:ok, hours}, layout_bytes + length(entries) * @block_size}
        else
          _other ->
            invalidate_layout_cache(path)
            metric_incr(:corrupt_count)
            {:error, @blocks_offset + MapSet.size(hour_keys) * @block_size}
        end

      metric_record(:load, bytes, elapsed_us(started_us))
      result
    end
  end

  def retention_candidate_entries(path, cutoff_hour_key, _opts \\ [])
      when is_binary(path) and is_binary(cutoff_hour_key) do
    started_us = System.monotonic_time(:microsecond)

    with {:ok, %{table_entries: table_entries}, layout_bytes} <- load_hours_layout(path) do
      entries =
        table_entries
        |> Enum.flat_map(fn
          %{state: @state_present, retention_pending: false, epoch_hour: epoch_hour} = entry ->
            hour_key = hour_key_from_epoch_hour(epoch_hour)

            if hour_key <= cutoff_hour_key do
              [{hour_key, entry}]
            else
              []
            end

          _other ->
            []
        end)
        |> Enum.sort_by(fn {hour_key, _entry} -> hour_key end)

      metric_record(:load, layout_bytes, elapsed_us(started_us))
      {:ok, entries}
    else
      _other ->
        invalidate_layout_cache(path)
        :error
    end
  end

  defp load_hours_layout(path) do
    case get_layout_cache(path) do
      {:ok, %{header: _header, table_entries: _table_entries} = layout} ->
        metric_incr(:layout_cache_hit)
        {:ok, layout, 0}

      :miss ->
        metric_incr(:layout_cache_miss)
        read_hours_layout(path)
    end
  end

  defp read_hours_layout(path) do
    with {:ok, body} <- read_header_slots(path),
         {:ok, header} <- decode_header(body),
         {:ok, table_entries} <- decode_table(header.table) do
      layout = layout_from(header, table_entries)
      put_layout_cache(path, layout)
      {:ok, layout, byte_size(body)}
    else
      _other ->
        invalidate_layout_cache(path)
        :error
    end
  end

  defp read_header_slots(path) do
    case :file.open(path, [:read, :raw, :binary]) do
      {:ok, file} ->
        result = :file.pread(file, 0, @blocks_offset)
        _ = :file.close(file)
        result

      {:error, _reason} = error ->
        error
    end
  end

  defp present_entries_for_hour_keys(table_entries, hour_keys) do
    Enum.filter(table_entries, fn
      %{state: @state_present, epoch_hour: epoch_hour} ->
        MapSet.member?(hour_keys, hour_key_from_epoch_hour(epoch_hour))

      _other ->
        false
    end)
  end

  defp read_present_entry_blocks(_path, [], _camera, _writer_id), do: {:ok, %{}}

  defp read_present_entry_blocks(path, entries, camera, writer_id) do
    case :file.open(path, [:read, :raw, :binary]) do
      {:ok, file} ->
        result =
          Enum.reduce_while(entries, {:ok, %{}}, fn entry, {:ok, hours} ->
            case read_present_entry_block(file, entry, camera, writer_id) do
              {:ok, hour_key, placement} ->
                {:cont, {:ok, Map.put(hours, hour_key, [placement])}}

              :error ->
                {:halt, :error}
            end
          end)

        _ = :file.close(file)
        result

      {:error, _reason} ->
        :error
    end
  end

  defp read_present_entry_block(file, entry, camera, writer_id) do
    offset = @blocks_offset + entry.block_index * @block_size

    with {:ok, payload} <- :file.pread(file, offset, @block_size),
         {:ok, block, crc} <- decode_block_payload(payload),
         true <- entry.block_crc == 0 or entry.block_crc == crc do
      hour_key = hour_key_from_epoch_hour(block.epoch_hour)
      {:ok, hour_key, placement_from_block(camera, writer_id, hour_key, block)}
    else
      _other -> :error
    end
  end

  defp summary_from_header(header, camera) do
    %{
      camera: camera,
      from_unix_ms: nullable_i64(header.from_unix_ms),
      to_unix_ms: nullable_i64(header.to_unix_ms),
      latest_segment_unix_ms: nullable_i64(header.latest_segment_unix_ms),
      hour_count: header.hour_count,
      segment_count: header.segment_count,
      bytes: header.bytes,
      retention_pending_count: header.retention_pending_count,
      updated_at_unix: nullable_i64(header.updated_at_unix),
      generation: header.generation
    }
    |> drop_nil_values()
  end

  defp encode_file(index, opts) do
    hours = normalize_hours(Map.get(index, :hours, %{}))
    deleted_hours = deleted_hour_keys(index)

    entries =
      hours
      |> Enum.map(fn {hour_key, placement} -> {:present, hour_key, placement} end)
      |> Kernel.++(
        deleted_hours
        |> MapSet.difference(MapSet.new(Map.keys(hours)))
        |> Enum.map(&{:deleted, &1, nil})
      )
      |> Enum.sort_by(fn {_state, hour_key, _placement} -> hour_key end)

    capacity = capacity_for(entries, opts)

    case assign_slots(entries, capacity) do
      {:ok, table_entries, blocks} ->
        header = header_from_index(index, table_entries, capacity, opts)
        header = %{header | slot: 0}
        payload = encode_header(header) <> empty_header() <> encode_blocks(blocks, capacity)

        {:ok, payload, index_from_layout(index, header, table_entries, blocks),
         layout_from(header, table_entries)}

      {:error, :capacity_collision} = error ->
        metric_incr(:collision_count)
        error
    end
  end

  defp assign_slots(entries, capacity) do
    if length(entries) > capacity do
      {:error, :capacity_collision}
    else
      {table_entries, blocks, _slot} =
        Enum.reduce(entries, {[], %{}, 0}, fn
          {:present, hour_key, placement}, {table_entries, blocks, slot} ->
            epoch_hour = epoch_hour_for_key(hour_key)
            block = block_from_placement(hour_key, epoch_hour, placement)
            table_entry = table_entry_from_block(@state_present, slot, block)
            {[table_entry | table_entries], Map.put(blocks, slot, block), slot + 1}

          {:deleted, hour_key, _placement}, {table_entries, blocks, slot} ->
            epoch_hour = epoch_hour_for_key(hour_key)
            table_entry = deleted_table_entry(epoch_hour, slot)
            {[table_entry | table_entries], blocks, slot + 1}
        end)

      {:ok, Enum.reverse(table_entries), blocks}
    end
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

  defp prepare_patch(path, index, changed_hour_keys, opts) do
    with {:ok, %{header: header} = layout, _read_ms} <- patch_layout(path),
         encode_started_us <- System.monotonic_time(:microsecond),
         {:ok, table_entries, blocks, patched_blocks} <-
           patch_table_entries(layout, index, changed_hour_keys) do
      index =
        Map.put(
          index,
          :generation,
          max(integer_value(Map.get(index, :generation), 0), header.generation + 1)
        )

      header =
        index
        |> header_from_index(table_entries, header.capacity, opts)
        |> Map.put(:slot, next_slot(header.slot))

      block_writes =
        blocks
        |> Enum.map(fn {slot, block} ->
          {@blocks_offset + slot * @block_size, encode_block(block)}
        end)

      writes = block_writes ++ encode_patch_header_writes(header)
      encoded_index = drop_nil_values(index)
      metric_record(:patch_encode, 0, elapsed_us(encode_started_us))
      {:ok, writes, patched_blocks, encoded_index, layout_from(header, table_entries)}
    else
      _other ->
        metric_incr(:fallback_rewrite_count)
        {:rewrite, rewrite(path, index, opts)}
    end
  end

  defp prepare_hour_change_patch(
         path,
         volume_id,
         camera,
         writer_id,
         deleted_hour_keys,
         updates,
         opts
       ) do
    with {:ok, %{header: header} = layout, read_ms} <- patch_layout(path),
         encode_started_us <- System.monotonic_time(:microsecond),
         {:ok, table_entries, blocks, patch_stats} <-
           patch_table_entries_from_changes(
             layout,
             deleted_hour_keys,
             updates
           ) do
      index = %{
        version: 1,
        volume_id: volume_id,
        writer_id: writer_id,
        camera: camera,
        created_at_unix: header.created_at_unix,
        updated_at_unix: System.system_time(:second),
        generation: header.generation + 1
      }

      header =
        index
        |> header_from_index(table_entries, header.capacity, opts)
        |> Map.put(:slot, next_slot(header.slot))

      block_writes =
        blocks
        |> Enum.map(fn {slot, block} ->
          {@blocks_offset + slot * @block_size, encode_block(block)}
        end)

      writes = block_writes ++ encode_patch_header_writes(header)
      encode_us = elapsed_us(encode_started_us)
      encode_ms = us_to_ms(encode_us)
      summary = summary_from_header(header, camera)
      metric_record(:patch_encode, 0, encode_us)

      {:ok, writes,
       %{
         index: summary_index_from_header(header, volume_id, camera, writer_id),
         summary: summary,
         bytes: 0,
         read_ms: read_ms,
         encode_ms: encode_ms,
         write_ms: 0,
         added_hours: patch_stats.added_hours,
         updated_hours: patch_stats.updated_hours,
         deleted_hours: MapSet.size(deleted_hour_keys),
         upserted_hours: map_size(patch_stats.update_hours),
         patched_blocks: patch_stats.patched_blocks
       }, layout_from(header, table_entries)}
    else
      _other ->
        {:error, :patch_failed}
    end
  end

  defp prepare_hour_change_batch_request(request, index) when is_map(request) do
    path = Map.get(request, :path)
    volume_id = Map.get(request, :volume_id)
    camera = Map.get(request, :camera)
    writer_id = Map.get(request, :writer_id)

    deleted_hour_keys =
      request
      |> Map.get(:deleted_hour_keys, [])
      |> normalize_hour_key_list()
      |> Enum.filter(&is_binary/1)
      |> MapSet.new()

    updates =
      request
      |> Map.get(:updates, [])
      |> normalize_patch_updates()

    opts = Map.get(request, :opts, [])
    started_us = System.monotonic_time(:microsecond)

    cond do
      not (is_binary(path) and is_binary(volume_id) and is_binary(camera)) ->
        {:error, index, :invalid_request}

      MapSet.size(deleted_hour_keys) == 0 and updates == [] ->
        case patch_layout(path) do
          {:ok, %{header: header}, _read_ms} ->
            {:noop, index,
             %{
               index: summary_index_from_header(header, volume_id, camera, writer_id),
               summary: summary_from_header(header, camera),
               bytes: 0,
               read_ms: 0,
               encode_ms: 0,
               write_ms: 0,
               added_hours: 0,
               updated_hours: 0,
               deleted_hours: 0,
               upserted_hours: 0,
               patched_blocks: 0
             }}

          _other ->
            invalidate_layout_cache(path)
            {:error, index, :invalid_cidx}
        end

      true ->
        case prepare_hour_change_patch(
               path,
               volume_id,
               camera,
               writer_id,
               deleted_hour_keys,
               updates,
               opts
             ) do
          {:ok, writes, result, layout} ->
            prepare_us = elapsed_us(started_us)

            bytes =
              Enum.reduce(writes, 0, fn {_offset, payload}, acc -> acc + byte_size(payload) end)

            {:prepared, index, path, writes, result, layout, bytes, prepare_us, started_us}

          {:error, reason} ->
            invalidate_layout_cache(path)
            {:error, index, reason}
        end
    end
  end

  defp prepare_hour_change_batch_request(_request, index), do: {:error, index, :invalid_request}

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

    cond do
      not (is_binary(path) and is_binary(volume_id) and is_binary(camera) and
               is_binary(writer_id)) ->
        :unavailable

      Enum.any?(updates, &match?(:unavailable, &1)) ->
        :unavailable

      true ->
        {:ok, {path, volume_id, camera, writer_id, deleted_hour_keys, updates}}
    end
  end

  defp native_patch_request(_request), do: :unavailable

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
            written_bytes}}}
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
       patched_blocks: patched_blocks
     }}
  end

  defp native_patch_result(_request, {:error, reason}), do: {:error, reason}
  defp native_patch_result(_request, _result), do: {:error, :native_cidx_patch_failed}

  defp flush_prepared_hour_change_batch(prepared_results, opts) do
    initial_results =
      List.duplicate(nil, length(prepared_results))

    {prepared, results} =
      Enum.reduce(prepared_results, {[], initial_results}, fn
        {:prepared, index, path, writes, result, layout, bytes, prepare_us, started_us},
        {prepared, results} ->
          item = {index, path, writes, result, layout, bytes, prepare_us, started_us}
          {[item | prepared], results}

        {:noop, index, result}, {prepared, results} ->
          {prepared, List.replace_at(results, index, {:ok, result})}

        {:error, index, reason}, {prepared, results} ->
          {prepared, List.replace_at(results, index, {:error, reason})}
      end)

    prepared = Enum.reverse(prepared)

    if prepared == [] do
      {:ok, results}
    else
      batch =
        Enum.map(prepared, fn {_index, path, writes, _result, _layout, _bytes, _prepare_us,
                               _started_us} ->
          {path, writes}
        end)

      write_started_us = System.monotonic_time(:microsecond)
      raw_opts = raw_source_opts(opts, :camera_index_cidx_batch_patch)

      case RawFileIO.pwrite_batch(batch, raw_opts) do
        :ok ->
          write_us = elapsed_us(write_started_us)
          write_ms = us_to_ms(write_us)
          total_bytes = Enum.reduce(prepared, 0, fn item, acc -> acc + elem(item, 5) end)

          metric_record(:patch_pwrite, total_bytes, write_us)
          metric_record_batch(:patch_batch, length(prepared), total_bytes, write_us)

          results =
            Enum.reduce(prepared, results, fn
              {index, path, _writes, result, layout, bytes, prepare_us, started_us}, results ->
                put_layout_cache(path, layout)
                metric_record(:patch_prepare, bytes, prepare_us)
                metric_record(:patch, bytes, elapsed_us(started_us))

                List.replace_at(
                  results,
                  index,
                  {:ok, %{result | bytes: bytes, write_ms: write_ms}}
                )
            end)

          {:ok, results}

        {:error, reason} ->
          Enum.each(prepared, fn {_index, path, _writes, _result, _layout, _bytes, _prepare_us,
                                  _started_us} ->
            invalidate_layout_cache(path)
          end)

          {:error, reason}
      end
    end
  end

  defp patch_layout(path) do
    case get_layout_cache(path) do
      {:ok, %{header: _header, table_entries: _table_entries} = layout} ->
        metric_incr(:layout_cache_hit)
        {:ok, layout, 0}

      :miss ->
        metric_incr(:layout_cache_miss)
        read_patch_layout(path)
    end
  end

  defp read_patch_layout(path) do
    read_started_us = System.monotonic_time(:microsecond)

    with {:ok, body} <- read_header_slots(path),
         read_us <- elapsed_us(read_started_us),
         read_ms <- us_to_ms(read_us),
         :ok <- metric_record(:patch_read_header, byte_size(body), read_us),
         decode_started_us <- System.monotonic_time(:microsecond),
         {:ok, header} <- decode_header(body),
         {:ok, table_entries} <- decode_table(header.table),
         decode_us <- elapsed_us(decode_started_us),
         :ok <- metric_record(:patch_decode_table, 0, decode_us) do
      layout = layout_from(header, table_entries)
      put_layout_cache(path, layout)
      {:ok, layout, read_ms}
    else
      _other ->
        invalidate_layout_cache(path)
        :error
    end
  end

  defp patch_table_entries_from_changes(layout, deleted_hour_keys, updates) do
    updates_by_hour = Map.new(updates, &{&1.hour_key, &1})
    update_hour_keys = MapSet.new(Map.keys(updates_by_hour))
    changed_hour_keys = update_hour_keys |> MapSet.union(deleted_hour_keys) |> MapSet.to_list()
    capacity = layout.header.capacity
    by_slot = layout.by_slot
    by_epoch = layout.by_epoch

    initial_stats = %{
      added_hours: 0,
      updated_hours: 0,
      patched_blocks: 0,
      update_hours: update_hour_keys
    }

    Enum.reduce_while(
      changed_hour_keys,
      {:ok, by_slot, by_epoch, %{}, initial_stats},
      fn hour_key, {:ok, by_slot, by_epoch, blocks, stats} ->
        epoch_hour = epoch_hour_for_key(hour_key)
        existing_entry = Map.get(by_epoch, epoch_hour)
        existing_slot = if is_map(existing_entry), do: existing_entry.block_index, else: nil

        cond do
          update = Map.get(updates_by_hour, hour_key) ->
            case existing_slot || reusable_slot(layout, by_slot) do
              nil ->
                {:halt, {:error, :capacity_collision}}

              slot ->
                block = block_from_update(hour_key, epoch_hour, update)
                table_entry = table_entry_from_block(@state_present, slot, block)

                stats =
                  if is_map(existing_entry) and existing_entry.state == @state_present do
                    %{stats | updated_hours: stats.updated_hours + 1}
                  else
                    %{stats | added_hours: stats.added_hours + 1}
                  end

                {:cont,
                 {:ok, put_slot_entry(by_slot, slot, table_entry),
                  put_epoch_entry(by_epoch, table_entry), Map.put(blocks, slot, block),
                  %{stats | patched_blocks: stats.patched_blocks + 1}}}
            end

          MapSet.member?(deleted_hour_keys, hour_key) ->
            case existing_slot || reusable_slot(layout, by_slot) do
              nil ->
                {:halt, {:error, :capacity_collision}}

              slot ->
                table_entry = deleted_table_entry(epoch_hour, slot)

                {:cont,
                 {:ok, put_slot_entry(by_slot, slot, table_entry),
                  put_epoch_entry(by_epoch, table_entry), blocks, stats}}
            end

          is_integer(existing_slot) ->
            table_entry = empty_table_entry(existing_slot)

            {:cont,
             {:ok, put_slot_entry(by_slot, existing_slot, table_entry),
              delete_epoch_entry(by_epoch, existing_entry), blocks, stats}}

          true ->
            {:cont, {:ok, by_slot, by_epoch, blocks, stats}}
        end
      end
    )
    |> case do
      {:ok, by_slot, _by_epoch, blocks, stats} ->
        {:ok, table_entries_from_by_slot(by_slot, capacity), blocks, stats}

      {:error, _reason} = error ->
        error
    end
  end

  defp patch_table_entries(layout, index, changed_hour_keys) do
    hours = normalize_hours(Map.get(index, :hours, %{}))
    deleted = deleted_hour_keys(index)
    capacity = layout.header.capacity
    by_slot = layout.by_slot
    by_epoch = layout.by_epoch

    Enum.reduce_while(changed_hour_keys, {:ok, by_slot, by_epoch, %{}, 0}, fn hour_key,
                                                                              {:ok, by_slot,
                                                                               by_epoch, blocks,
                                                                               patched_blocks} ->
      epoch_hour = epoch_hour_for_key(hour_key)
      existing_entry = Map.get(by_epoch, epoch_hour)
      existing_slot = if is_map(existing_entry), do: existing_entry.block_index, else: nil

      cond do
        placement = Map.get(hours, hour_key) ->
          case existing_slot || reusable_slot(layout, by_slot) do
            nil ->
              {:halt, {:error, :capacity_collision}}

            slot ->
              block = block_from_placement(hour_key, epoch_hour, placement)
              table_entry = table_entry_from_block(@state_present, slot, block)

              {:cont,
               {:ok, put_slot_entry(by_slot, slot, table_entry),
                put_epoch_entry(by_epoch, table_entry), Map.put(blocks, slot, block),
                patched_blocks + 1}}
          end

        MapSet.member?(deleted, hour_key) ->
          case existing_slot || reusable_slot(layout, by_slot) do
            nil ->
              {:halt, {:error, :capacity_collision}}

            slot ->
              table_entry = deleted_table_entry(epoch_hour, slot)

              {:cont,
               {:ok, put_slot_entry(by_slot, slot, table_entry),
                put_epoch_entry(by_epoch, table_entry), blocks, patched_blocks}}
          end

        is_integer(existing_slot) ->
          table_entry = empty_table_entry(existing_slot)

          {:cont,
           {:ok, put_slot_entry(by_slot, existing_slot, table_entry),
            delete_epoch_entry(by_epoch, existing_entry), blocks, patched_blocks}}

        true ->
          {:cont, {:ok, by_slot, by_epoch, blocks, patched_blocks}}
      end
    end)
    |> case do
      {:ok, by_slot, _by_epoch, blocks, patched_blocks} ->
        {:ok, table_entries_from_by_slot(by_slot, capacity), blocks, patched_blocks}

      {:error, _reason} = error ->
        error
    end
  end

  defp table_entries_from_by_slot(by_slot, capacity) do
    0..(capacity - 1)
    |> Enum.map(&Map.get(by_slot, &1, empty_table_entry(&1)))
  end

  defp put_slot_entry(by_slot, slot, entry), do: Map.put(by_slot, slot, entry)

  defp put_epoch_entry(by_epoch, %{state: state, epoch_hour: epoch_hour} = entry)
       when state in [@state_present, @state_deleted] and is_integer(epoch_hour) and
              epoch_hour >= 0 do
    Map.put(by_epoch, epoch_hour, entry)
  end

  defp put_epoch_entry(by_epoch, _entry), do: by_epoch

  defp delete_epoch_entry(by_epoch, %{epoch_hour: epoch_hour})
       when is_integer(epoch_hour) and epoch_hour >= 0 do
    Map.delete(by_epoch, epoch_hour)
  end

  defp delete_epoch_entry(by_epoch, _entry), do: by_epoch

  defp reusable_slot(%{empty_slots: empty_slots, deleted_slots: deleted_slots}, by_slot) do
    Enum.find(empty_slots, fn slot -> reusable_slot_state?(by_slot, slot, @state_empty) end) ||
      Enum.find(deleted_slots, fn slot -> reusable_slot_state?(by_slot, slot, @state_deleted) end) ||
      reusable_slot_from_by_slot(by_slot)
  end

  defp reusable_slot(_layout, by_slot), do: reusable_slot_from_by_slot(by_slot)

  defp reusable_slot_state?(by_slot, slot, state) do
    match?(%{state: ^state}, Map.get(by_slot, slot))
  end

  defp reusable_slot_from_by_slot(by_slot) do
    sorted = Enum.sort_by(by_slot, fn {slot, _entry} -> slot end)

    Enum.find_value(sorted, fn
      {slot, %{state: @state_empty}} -> slot
      _other -> nil
    end) ||
      Enum.find_value(sorted, fn
        {slot, %{state: @state_deleted}} -> slot
        _other -> nil
      end)
  end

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

  defp header_from_index(index, table_entries, capacity, opts) do
    present = Enum.filter(table_entries, &(&1.state == @state_present))

    %{
      slot: 0,
      generation: integer_value(Map.get(index, :generation), generation_now()),
      capacity: capacity,
      retention_hours: retention_hours(opts),
      block_size: @block_size,
      created_at_unix: integer_value(Map.get(index, :created_at_unix), 0),
      updated_at_unix:
        integer_value(Map.get(index, :updated_at_unix), System.system_time(:second)),
      from_unix_ms: optional_i64(min_present_value(present, :from_unix_ms)),
      to_unix_ms: optional_i64(max_present_value(present, :to_unix_ms)),
      latest_segment_unix_ms: optional_i64(max_present_value(present, :latest_segment_unix_ms)),
      hour_count: length(present),
      segment_count: sum_present_value(present, :segment_count),
      bytes: sum_present_value(present, :bytes),
      retention_pending_count: Enum.count(present, & &1.retention_pending),
      flags: 0,
      table: encode_table_entries(table_entries, capacity)
    }
  end

  defp encode_header(header) do
    {body, crc} = encode_header_body(header)
    payload = <<body::binary, crc::unsigned-big-integer-size(32)>>
    padding = @header_size - byte_size(payload)

    if padding >= 0 do
      payload <> :binary.copy(<<0>>, padding)
    else
      raise ArgumentError, "CameraIndexCidx header is larger than #{@header_size} bytes"
    end
  end

  defp encode_patch_header_writes(header) do
    {body, crc} = encode_header_body(header)
    payload_bytes = byte_size(body) + 4

    if payload_bytes > @header_size do
      raise ArgumentError, "CameraIndexCidx header is larger than #{@header_size} bytes"
    end

    offset = header_offset(header.slot)
    payload = <<body::binary, crc::unsigned-big-integer-size(32)>>

    [
      {offset, payload}
    ]
  end

  defp encode_header_body(header) do
    table = Map.fetch!(header, :table)
    table_bytes = byte_size(table)

    body =
      <<
        @header_magic::binary,
        @version::unsigned-big-integer-size(16),
        Map.fetch!(header, :slot)::unsigned-big-integer-size(16),
        Map.fetch!(header, :generation)::unsigned-big-integer-size(64),
        Map.fetch!(header, :capacity)::unsigned-big-integer-size(32),
        Map.fetch!(header, :retention_hours)::unsigned-big-integer-size(32),
        Map.fetch!(header, :block_size)::unsigned-big-integer-size(32),
        Map.fetch!(header, :created_at_unix)::signed-big-integer-size(64),
        Map.fetch!(header, :updated_at_unix)::signed-big-integer-size(64),
        Map.fetch!(header, :from_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :to_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :latest_segment_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :hour_count)::unsigned-big-integer-size(32),
        Map.fetch!(header, :segment_count)::unsigned-big-integer-size(64),
        Map.fetch!(header, :bytes)::unsigned-big-integer-size(64),
        Map.fetch!(header, :retention_pending_count)::unsigned-big-integer-size(32),
        Map.fetch!(header, :flags)::unsigned-big-integer-size(32),
        table_bytes::unsigned-big-integer-size(32),
        :erlang.crc32(table)::unsigned-big-integer-size(32),
        table::binary
      >>

    {body, :erlang.crc32(body)}
  end

  defp empty_header, do: :binary.copy(<<0>>, @header_size)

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

  defp encode_table_entries(entries, capacity) do
    entries_by_slot = Map.new(entries, &{&1.block_index, &1})

    0..(capacity - 1)
    |> Enum.map(fn slot ->
      entries_by_slot
      |> Map.get(slot, empty_table_entry(slot))
      |> encode_table_entry()
    end)
    |> IO.iodata_to_binary()
  end

  defp encode_table_entry(entry) do
    <<
      entry.state::unsigned-big-integer-size(8),
      entry.block_index::unsigned-big-integer-size(32),
      entry.epoch_hour::signed-big-integer-size(64),
      entry.hour_generation::unsigned-big-integer-size(64),
      entry.block_crc::unsigned-big-integer-size(32),
      optional_i64(entry.from_unix_ms)::signed-big-integer-size(64),
      optional_i64(entry.to_unix_ms)::signed-big-integer-size(64),
      optional_i64(entry.latest_segment_unix_ms)::signed-big-integer-size(64),
      entry.segment_count::unsigned-big-integer-size(32),
      bool_u8(entry.retention_pending)::unsigned-big-integer-size(8),
      entry.bytes::unsigned-big-integer-size(64),
      0::unsigned-big-integer-size(16)
    >>
  end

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

  defp encode_blocks(blocks, capacity) do
    0..(capacity - 1)
    |> Enum.map(fn slot ->
      blocks
      |> Map.get(slot)
      |> encode_block()
    end)
    |> IO.iodata_to_binary()
  end

  defp encode_block(nil), do: empty_block()

  defp encode_block(block) do
    body =
      <<
        @block_magic::binary,
        @version::unsigned-big-integer-size(16),
        @state_present::unsigned-big-integer-size(8),
        bool_u8(block.retention_pending)::unsigned-big-integer-size(8),
        block.epoch_hour::signed-big-integer-size(64),
        block.generation::unsigned-big-integer-size(64),
        optional_i64(block.from_unix_ms)::signed-big-integer-size(64),
        optional_i64(block.to_unix_ms)::signed-big-integer-size(64),
        optional_i64(block.latest_segment_unix_ms)::signed-big-integer-size(64),
        block.segment_count::unsigned-big-integer-size(32),
        block.bytes::unsigned-big-integer-size(64),
        0::unsigned-big-integer-size(8),
        0::unsigned-big-integer-size(32),
        block.coverage_bitmap::binary-size(@coverage_bitmap_bytes)
      >>

    crc = :erlang.crc32(body)
    payload = <<body::binary, crc::unsigned-big-integer-size(32)>>
    padding = @block_size - byte_size(payload)

    if padding >= 0 do
      payload <> :binary.copy(<<0>>, padding)
    else
      raise ArgumentError, "CameraIndexCidx block is larger than #{@block_size} bytes"
    end
  end

  defp empty_block, do: :binary.copy(<<0>>, @block_size)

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

  defp block_from_placement(hour_key, epoch_hour, placement) do
    summary = Map.get(placement, :summary, %{})

    %{
      epoch_hour: epoch_hour,
      generation: integer_value(Map.get(placement, :generation), 0),
      from_unix_ms: Map.get(placement, :from_unix_ms) || Map.get(summary, :from_unix_ms),
      to_unix_ms: Map.get(placement, :to_unix_ms) || Map.get(summary, :to_unix_ms),
      latest_segment_unix_ms:
        Map.get(placement, :latest_segment_unix_ms) || Map.get(summary, :to_unix_ms),
      segment_count:
        integer_value(Map.get(placement, :segment_count) || Map.get(summary, :count), 0),
      bytes: integer_value(Map.get(placement, :bytes) || Map.get(summary, :bytes), 0),
      retention_pending: Map.get(placement, :retention_pending) == true,
      coverage_bitmap: coverage_bitmap_from_ranges(hour_key, Map.get(summary, :ranges, []))
    }
  end

  defp block_from_update(hour_key, epoch_hour, %{hour_index: hour_index}) do
    summary = Map.get(hour_index, :summary, %{})

    %{
      epoch_hour: epoch_hour,
      generation: integer_value(map_value(hour_index, :generation), 0),
      from_unix_ms: map_value(summary, :from_unix_ms),
      to_unix_ms: map_value(summary, :to_unix_ms),
      latest_segment_unix_ms: map_value(summary, :to_unix_ms),
      segment_count: integer_value(map_value(summary, :count), 0),
      bytes: integer_value(map_value(summary, :bytes), 0),
      retention_pending: map_value(hour_index, :retention_pending) == true,
      coverage_bitmap: coverage_bitmap_from_ranges(hour_key, map_value(summary, :ranges) || [])
    }
  end

  defp table_entry_from_block(state, slot, block) do
    encoded_block = encode_block(block)

    %{
      state: state,
      block_index: slot,
      epoch_hour: block.epoch_hour,
      hour_generation: block.generation,
      block_crc: block_crc(encoded_block),
      from_unix_ms: block.from_unix_ms,
      to_unix_ms: block.to_unix_ms,
      latest_segment_unix_ms: block.latest_segment_unix_ms,
      segment_count: block.segment_count,
      retention_pending: block.retention_pending,
      bytes: block.bytes
    }
  end

  defp deleted_table_entry(epoch_hour, slot) do
    %{
      state: @state_deleted,
      block_index: slot,
      epoch_hour: epoch_hour,
      hour_generation: 0,
      block_crc: 0,
      from_unix_ms: nil,
      to_unix_ms: nil,
      latest_segment_unix_ms: nil,
      segment_count: 0,
      retention_pending: false,
      bytes: 0
    }
  end

  defp empty_table_entry(slot) do
    %{
      state: @state_empty,
      block_index: slot,
      epoch_hour: @nil_i64,
      hour_generation: 0,
      block_crc: 0,
      from_unix_ms: nil,
      to_unix_ms: nil,
      latest_segment_unix_ms: nil,
      segment_count: 0,
      retention_pending: false,
      bytes: 0
    }
  end

  defp block_crc(encoded_block) do
    <<_body::binary-size(@block_body_bytes), crc::unsigned-big-integer-size(32),
      _padding::binary>> =
      encoded_block

    crc
  end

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

  defp index_from_layout(index, header, table_entries, blocks) do
    hours =
      table_entries
      |> Enum.filter(&(&1.state == @state_present))
      |> Map.new(fn entry ->
        hour_key = hour_key_from_epoch_hour(entry.epoch_hour)
        block = Map.fetch!(blocks, entry.block_index)

        {hour_key,
         [
           placement_from_block(
             Map.fetch!(index, :camera),
             Map.get(index, :writer_id),
             hour_key,
             block
           )
         ]}
      end)

    deleted =
      table_entries
      |> Enum.filter(&(&1.state == @state_deleted))
      |> Enum.map(&hour_key_from_epoch_hour(&1.epoch_hour))
      |> MapSet.new()

    index
    |> Map.put(:updated_at_unix, header.updated_at_unix)
    |> Map.put(:hour_count, header.hour_count)
    |> Map.put(:segment_count, header.segment_count)
    |> Map.put(:bytes, header.bytes)
    |> Map.put(:retention_pending_count, header.retention_pending_count)
    |> Map.put(:from_unix_ms, nullable_i64(header.from_unix_ms))
    |> Map.put(:to_unix_ms, nullable_i64(header.to_unix_ms))
    |> Map.put(:latest_segment_unix_ms, nullable_i64(header.latest_segment_unix_ms))
    |> Map.put(:generation, header.generation)
    |> Map.put(:hours, hours)
    |> maybe_put_deleted_hours(deleted)
    |> drop_nil_values()
  end

  defp summary_index_from_header(header, volume_id, camera, writer_id) do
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
      hours: %{}
    }
    |> drop_nil_values()
  end

  defp layout_from(header, table_entries) when is_map(header) and is_list(table_entries) do
    by_slot = Map.new(table_entries, &{&1.block_index, &1})

    %{
      header: header,
      table_entries: table_entries,
      by_slot: by_slot,
      by_epoch: by_epoch(table_entries),
      empty_slots: reusable_slots(table_entries, @state_empty),
      deleted_slots: reusable_slots(table_entries, @state_deleted)
    }
  end

  defp by_epoch(table_entries) do
    Enum.reduce(table_entries, %{}, fn
      %{state: state, epoch_hour: epoch_hour} = entry, acc
      when state in [@state_present, @state_deleted] and is_integer(epoch_hour) and
             epoch_hour >= 0 ->
        Map.put(acc, epoch_hour, entry)

      _entry, acc ->
        acc
    end)
  end

  defp reusable_slots(table_entries, state) do
    table_entries
    |> Enum.flat_map(fn
      %{state: ^state, block_index: slot} when is_integer(slot) -> [slot]
      _entry -> []
    end)
    |> Enum.sort()
  end

  defp get_layout_cache(path) when is_binary(path) do
    if layout_cache_enabled?() do
      case CameraIndexCache.get_layout(path, ttl_ms: layout_cache_ttl_ms()) do
        :expired ->
          metric_incr(:layout_cache_expired)
          :miss

        {:ok, cached_layout} ->
          case expand_cached_layout(cached_layout) do
            {:ok, layout} ->
              {:ok, layout}

            :error ->
              invalidate_layout_cache(path)
              :miss
          end

        other ->
          other
      end
    else
      :miss
    end
  end

  defp put_layout_cache(path, %{header: header, table_entries: table_entries} = layout)
       when is_binary(path) and is_map(header) and is_list(table_entries) do
    if layout_cache_enabled?() do
      case compact_layout_cache(layout) do
        {:ok, cached_layout} ->
          {:ok, prune_stats} =
            CameraIndexCache.put_layout(path, cached_layout,
              ttl_ms: layout_cache_ttl_ms(),
              max_size: layout_cache_max_size()
            )

          metric_incr(:layout_cache_put)
          metric_incr_by(:layout_cache_pruned_expired, Map.get(prune_stats, :expired, 0))
          metric_incr_by(:layout_cache_pruned_over_limit, Map.get(prune_stats, :overLimit, 0))

        :error ->
          CameraIndexCache.invalidate_layout(path)
          metric_incr(:layout_cache_skipped)
      end
    else
      CameraIndexCache.invalidate_layout(path)
      metric_incr(:layout_cache_skipped)
    end

    :ok
  end

  defp invalidate_layout_cache(path) when is_binary(path) do
    CameraIndexCache.invalidate_layout(path)
    metric_incr(:layout_cache_invalidate)
    :ok
  end

  defp invalidate_layout_cache(_path), do: :ok

  defp compact_layout_cache(%{header: %{table: table} = header}) when is_binary(table) do
    {:ok,
     {@layout_cache_marker, 1, Map.fetch!(header, :slot), Map.fetch!(header, :generation),
      Map.fetch!(header, :capacity), Map.fetch!(header, :retention_hours),
      Map.get(header, :created_at_unix, 0), Map.fetch!(header, :updated_at_unix),
      Map.fetch!(header, :from_unix_ms), Map.fetch!(header, :to_unix_ms),
      Map.fetch!(header, :latest_segment_unix_ms), Map.fetch!(header, :hour_count),
      Map.fetch!(header, :segment_count), Map.fetch!(header, :bytes),
      Map.fetch!(header, :retention_pending_count), Map.get(header, :flags, 0), table}}
  rescue
    _error -> :error
  end

  defp compact_layout_cache(_layout), do: :error

  defp expand_cached_layout(%{header: _header, table_entries: _table_entries} = layout) do
    {:ok, layout}
  end

  defp expand_cached_layout(
         {@layout_cache_marker, 1, slot, generation, capacity, retention_hours, created_at_unix,
          updated_at_unix, from_unix_ms, to_unix_ms, latest_segment_unix_ms, hour_count,
          segment_count, bytes, retention_pending_count, flags, table}
       )
       when is_integer(slot) and slot in [0, 1] and is_integer(capacity) and capacity > 0 and
              is_binary(table) do
    header = %{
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
    }

    with {:ok, table_entries} <- decode_table(table) do
      {:ok, layout_from(header, table_entries)}
    end
  end

  defp expand_cached_layout(_cached_layout), do: :error

  defp normalize_hours(hours) when is_map(hours) do
    Map.new(hours, fn {hour_key, placements} ->
      {hour_key, placements |> List.wrap() |> List.first()}
    end)
    |> Enum.reject(fn {_hour_key, placement} -> is_nil(placement) end)
    |> Map.new()
  end

  defp normalize_hours(_hours), do: %{}

  defp deleted_hour_keys(%{deleted_hours: %MapSet{} = hour_keys}), do: hour_keys

  defp deleted_hour_keys(%{deleted_hours: hour_keys}) when is_list(hour_keys),
    do: MapSet.new(hour_keys)

  defp deleted_hour_keys(_index), do: MapSet.new()

  defp maybe_put_deleted_hours(index, deleted) do
    if MapSet.size(deleted) == 0 do
      Map.delete(index, :deleted_hours)
    else
      Map.put(index, :deleted_hours, deleted |> MapSet.to_list() |> Enum.sort())
    end
  end

  defp capacity_for(entries, opts) do
    min_capacity =
      max(length(entries) + safety_hours(opts), retention_hours(opts) + safety_hours(opts))

    min_capacity = max(min_capacity, 1)

    max_by_header = div(@header_size - @header_prefix_bytes - 4, @table_entry_size)

    if min_capacity > max_by_header do
      max_by_header
    else
      min_capacity
    end
  end

  defp retention_hours(opts) do
    opts
    |> Keyword.get(:camera_index_cidx_retention_hours, @default_retention_hours)
    |> integer_value(@default_retention_hours)
    |> max(1)
  end

  defp safety_hours(opts) do
    opts
    |> Keyword.get_lazy(:camera_index_cidx_safety_hours, fn ->
      RuntimeEnv.app_env_int(
        :storage_camera_index_cidx_safety_hours,
        @default_safety_hours,
        0
      )
    end)
    |> integer_value(@default_safety_hours)
    |> max(0)
  end

  defp layout_cache_enabled? do
    layout_cache_ttl_ms() > 0 and layout_cache_max_size() > 0
  end

  defp layout_cache_ttl_ms do
    RuntimeEnv.app_env_int(
      :storage_camera_index_cidx_layout_cache_ttl_ms,
      @default_layout_cache_ttl_ms,
      0
    )
  end

  defp layout_cache_max_size do
    RuntimeEnv.app_env_int(
      :storage_camera_index_cidx_layout_cache_max_size,
      @default_layout_cache_max_size,
      0
    )
  end

  defp coverage_bitmap_from_ranges(hour_key, ranges) when is_list(ranges) do
    with {:ok, hour_start_unix} <- hour_start_unix(hour_key) do
      ranges
      |> Enum.flat_map(&range_second_bounds(&1, hour_start_unix))
      |> coverage_bitmap_from_second_bounds()
    else
      _other -> empty_coverage_bitmap()
    end
  end

  defp coverage_bitmap_from_ranges(_hour_key, _ranges), do: empty_coverage_bitmap()

  defp coverage_bitmap_from_second_bounds(bounds) do
    bits =
      Enum.reduce(bounds, 0, fn {start_second, end_second}, acc ->
        start_second = min(max(start_second, 0), @coverage_seconds)
        end_second = min(max(end_second, 0), @coverage_seconds)

        if end_second <= start_second do
          acc
        else
          Enum.reduce(start_second..(end_second - 1), acc, &set_coverage_bit/2)
        end
      end)

    <<bits::unsigned-big-integer-size(@coverage_seconds)>>
  end

  defp set_coverage_bit(second, bits), do: bits ||| 1 <<< (@coverage_seconds - 1 - second)

  defp range_second_bounds(%{from: from, duration: duration}, hour_start_unix)
       when is_number(from) and is_number(duration) and duration > 0 do
    [{floor_number(from - hour_start_unix), ceil_number(from + duration - hour_start_unix)}]
  end

  defp range_second_bounds(_range, _hour_start_unix), do: []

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

  defp epoch_hour_for_key(hour_key) do
    case hour_start_unix(hour_key) do
      {:ok, unix} -> div(unix, 3_600)
      :error -> @nil_i64
    end
  end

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

  defp write_payload(path, payload, opts) do
    tmp_path = RawFileIO.tmp_path(path)

    with :ok <- RawFileIO.write(tmp_path, payload, opts),
         :ok <- RawFileIO.rename(tmp_path, path, opts) do
      :ok
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, opts)
        error

      :error ->
        _ = RawFileIO.rm(tmp_path, opts)
        :error
    end
  end

  defp ensure_parent(path, opts) do
    if Keyword.get(opts, :assume_index_dir_exists, false) do
      :ok
    else
      RawFileIO.mkdir_p(Path.dirname(path), opts)
    end
  end

  defp raw_source_opts(opts, source) do
    Keyword.put_new(opts, :source, source)
  end

  defp empty_coverage_bitmap, do: :binary.copy(<<0>>, @coverage_bitmap_bytes)

  defp min_present_value(entries, key) do
    entries
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_integer/1)
    |> Enum.min(fn -> nil end)
  end

  defp max_present_value(entries, key) do
    entries
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp sum_present_value(entries, key) do
    Enum.reduce(entries, 0, fn entry, acc -> acc + integer_value(Map.get(entry, key), 0) end)
  end

  defp bool_u8(true), do: 1
  defp bool_u8(false), do: 0

  defp next_slot(0), do: 1
  defp next_slot(_slot), do: 0

  defp header_offset(0), do: @header_a_offset
  defp header_offset(_slot), do: @header_b_offset

  defp optional_i64(value) when is_integer(value), do: value
  defp optional_i64(_value), do: @nil_i64

  defp nullable_i64(@nil_i64), do: nil
  defp nullable_i64(value), do: value

  defp integer_value(value, _default) when is_integer(value) and value >= 0, do: value
  defp integer_value(_value, default), do: default

  defp generation_now, do: System.system_time(:millisecond)

  defp floor_number(value) when is_integer(value), do: value
  defp floor_number(value) when is_float(value), do: floor(value)

  defp ceil_number(value) when is_integer(value), do: value
  defp ceil_number(value) when is_float(value), do: ceil(value)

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

  defp metric_incr_by(_key, value) when not is_integer(value) or value <= 0, do: :ok

  defp metric_incr_by(key, value),
    do: metric_update_counter(ensure_metrics_table(), key, value, {key, 0})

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
    layout_stats = CameraIndexCache.layout_cache_stats()

    %{
      entries: Map.get(layout_stats, :entries, 0),
      memoryBytes: Map.get(layout_stats, :memoryBytes, 0),
      ttlMs: layout_cache_ttl_ms(),
      maxEntries: layout_cache_max_size(),
      enabled: layout_cache_enabled?(),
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
