defmodule SesameDvr.Storage.HourIndexHidx do
  @moduledoc false

  import Bitwise

  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @extension ".hidx"
  @term_extension ".term"
  @superblock_size 4096
  @superblock_a_offset 0
  @superblock_b_offset @superblock_size
  @records_offset @superblock_size * 2
  @coverage_seconds 3_600
  @coverage_bitmap_bytes div(@coverage_seconds, 8)
  @superblock_magic <<"SESAME_HIDX_SB1", 0>>
  @superblock_body_bytes byte_size(@superblock_magic) + 2 + 2 + 8 * 11 + 4 + 2 +
                           @coverage_bitmap_bytes
  @frame_magic <<"HIDX">>
  @metadata_record 1
  @segment_append_record 2
  @metadata_version_v1 1
  @metadata_version_v2 2
  @metadata_version_v3 3
  @metadata_version 4
  @segment_version 1
  @flag_duration_exact 0x01
  @flag_has_duration 0x02
  @flag_has_init_byterange 0x04
  @flag_has_segment_byterange 0x08
  @flag_has_base_decode_time 0x10
  @flag_has_init_signature 0x20
  @flag_has_fragment_count 0x40
  @header_flag_has_deleted_filenames 0x01
  @nil_i64 -1
  @metrics_table __MODULE__.Metrics
  @header_cache_table __MODULE__.HeaderCache
  @header_cache_enabled_env :storage_hidx_header_cache_enabled

  def extension, do: @extension

  def stats do
    table = ensure_metrics_table()

    %{
      appendCommit: metric_op_stats(table, :append_commit),
      fastAppend: metric_op_stats(table, :fast_append),
      append: metric_op_stats(table, :append),
      headerPatch: metric_op_stats(table, :header_patch),
      replay: metric_op_stats(table, :replay),
      loadSummaryHeader: metric_op_stats(table, :load_summary_header),
      rewrite:
        table
        |> metric_op_stats(:rewrite)
        |> Map.put(:reasons, metric_reason_stats(table, :rewrite)),
      fallbackRewriteCount: metric_value(table, :fallback_rewrite_count),
      corruptTailRecoveries: metric_value(table, :corrupt_tail_recoveries),
      native: native_stats(),
      headerCache: header_cache_stats(table)
    }
  end

  defp native_stats do
    case FFmpegIngest.native_hour_index_stats() do
      %{} = stats -> stats
      other -> %{status: "unavailable", reason: inspect(other)}
    end
  rescue
    _error -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  def reset_metrics do
    table = ensure_metrics_table()
    true = :ets.delete_all_objects(table)
    :ok
  end

  def clear_header_cache do
    clear_header_cache_if_present()
    :ok
  end

  defp metric_time(op, bytes, fun) when is_function(fun, 0),
    do: metric_time(op, bytes, [], fun)

  defp metric_time(op, bytes, metadata, fun) when is_function(fun, 0) do
    started_us = System.monotonic_time(:microsecond)
    result = fun.()
    elapsed_us = max(System.monotonic_time(:microsecond) - started_us, 0)
    metric_record(op, bytes, elapsed_us, metadata)
    result
  end

  defp metric_record(op, bytes, elapsed_us, metadata) when is_atom(op) do
    table = ensure_metrics_table()
    bytes = if is_integer(bytes) and bytes > 0, do: bytes, else: 0

    :ets.update_counter(table, {op, :count}, {2, 1}, {{op, :count}, 0})
    :ets.update_counter(table, {op, :bytes}, {2, bytes}, {{op, :bytes}, 0})
    :ets.update_counter(table, {op, :us_total}, {2, elapsed_us}, {{op, :us_total}, 0})
    :ets.insert(table, {{op, :us_last}, elapsed_us})
    metric_put_max(table, {op, :us_max}, elapsed_us)

    case Keyword.get(metadata, :reason) do
      reason when is_atom(reason) -> metric_record_reason(table, op, reason, bytes, elapsed_us)
      reason when is_binary(reason) -> metric_record_reason(table, op, reason, bytes, elapsed_us)
      _other -> :ok
    end
  end

  defp metric_incr(key, amount \\ 1) do
    :ets.update_counter(ensure_metrics_table(), key, {2, amount}, {key, 0})
    :ok
  end

  defp metric_op_stats(table, op) do
    count = metric_value(table, {op, :count})
    bytes = metric_value(table, {op, :bytes})
    total_us = metric_value(table, {op, :us_total})

    %{
      count: count,
      bytes: bytes,
      avgBytes: safe_div(bytes, count),
      totalMs: metric_ms(total_us),
      lastMs: metric_ms(metric_value(table, {op, :us_last})),
      maxMs: metric_ms(metric_value(table, {op, :us_max})),
      avgMs: metric_ms(safe_div(total_us, count))
    }
  end

  defp metric_record_reason(table, op, reason, bytes, elapsed_us) do
    :ets.update_counter(
      table,
      {op, :reason, reason, :count},
      {2, 1},
      {{op, :reason, reason, :count}, 0}
    )

    :ets.update_counter(
      table,
      {op, :reason, reason, :bytes},
      {2, bytes},
      {{op, :reason, reason, :bytes}, 0}
    )

    :ets.update_counter(
      table,
      {op, :reason, reason, :us_total},
      {2, elapsed_us},
      {{op, :reason, reason, :us_total}, 0}
    )

    :ets.insert(table, {{op, :reason, reason, :us_last}, elapsed_us})
    metric_put_max(table, {op, :reason, reason, :us_max}, elapsed_us)
  end

  defp metric_reason_stats(table, op) do
    table
    |> :ets.tab2list()
    |> Enum.reduce(MapSet.new(), fn
      {{^op, :reason, reason, :count}, _value}, acc -> MapSet.put(acc, reason)
      _entry, acc -> acc
    end)
    |> Enum.map(fn reason ->
      count = metric_value(table, {op, :reason, reason, :count})
      bytes = metric_value(table, {op, :reason, reason, :bytes})
      total_us = metric_value(table, {op, :reason, reason, :us_total})

      {reason,
       %{
         count: count,
         bytes: bytes,
         avgBytes: safe_div(bytes, count),
         totalMs: metric_ms(total_us),
         lastMs: metric_ms(metric_value(table, {op, :reason, reason, :us_last})),
         maxMs: metric_ms(metric_value(table, {op, :reason, reason, :us_max})),
         avgMs: metric_ms(safe_div(total_us, count))
       }}
    end)
    |> Map.new()
  end

  defp metric_value(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_number(value) -> value
      _other -> 0
    end
  end

  defp header_cache_stats(metrics_table) do
    if not header_cache_enabled?() do
      clear_header_cache_if_present()

      %{
        enabled: false,
        status: "disabled",
        entries: 0,
        memoryBytes: 0,
        hits: 0,
        misses: 0,
        puts: 0,
        invalidations: 0
      }
    else
      header_cache_stats_enabled(metrics_table)
    end
  end

  defp header_cache_stats_enabled(metrics_table) do
    cache_table = ensure_header_cache_table()

    %{
      enabled: true,
      status: "enabled",
      entries: :ets.info(cache_table, :size) || 0,
      memoryBytes: table_memory_bytes(cache_table),
      hits: metric_value(metrics_table, :header_cache_hit),
      misses: metric_value(metrics_table, :header_cache_miss),
      puts: metric_value(metrics_table, :header_cache_put),
      invalidations: metric_value(metrics_table, :header_cache_invalidate)
    }
  end

  defp table_memory_bytes(table) do
    case :ets.info(table, :memory) do
      words when is_integer(words) -> words * :erlang.system_info(:wordsize)
      _other -> 0
    end
  end

  defp metric_ms(value) when is_integer(value), do: Float.round(value / 1_000, 3)
  defp metric_ms(value) when is_float(value), do: Float.round(value / 1_000, 3)
  defp metric_ms(_value), do: 0.0

  defp safe_div(_value, 0), do: 0
  defp safe_div(value, count) when is_integer(count) and count > 0, do: value / count

  defp metric_put_max(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, current}] when is_number(current) and current >= value ->
        :ok

      _other ->
        :ets.insert(table, {key, value})
        :ok
    end
  end

  defp ensure_metrics_table do
    case :ets.whereis(@metrics_table) do
      :undefined ->
        try do
          :ets.new(@metrics_table, [
            :named_table,
            :public,
            :set,
            {:read_concurrency, true},
            {:write_concurrency, true}
          ])
        rescue
          ArgumentError -> @metrics_table
        end

      _tid ->
        @metrics_table
    end
  end

  defp ensure_header_cache_table do
    case :ets.whereis(@header_cache_table) do
      :undefined ->
        try do
          :ets.new(@header_cache_table, [
            :named_table,
            :public,
            :set,
            {:read_concurrency, true},
            {:write_concurrency, true}
          ])
        rescue
          ArgumentError -> @header_cache_table
        end

      _tid ->
        @header_cache_table
    end
  end

  defp clear_header_cache_if_present do
    case :ets.whereis(@header_cache_table) do
      :undefined ->
        :ok

      table ->
        true = :ets.delete_all_objects(table)
        :ok
    end
  end

  defp header_cache_enabled? do
    Application.get_env(:sesame_dvr, @header_cache_enabled_env, false) == true
  end

  def path_for_term_path(path) when is_binary(path) do
    if String.ends_with?(path, @term_extension) do
      String.replace_suffix(path, @term_extension, @extension)
    else
      path <> @extension
    end
  end

  def invalidate_cache(path) when is_binary(path), do: invalidate_header_cache(path)

  def hidx_path?(path) when is_binary(path), do: String.ends_with?(path, @extension)
  def hidx_path?(_path), do: false

  def load(path, opts \\ []) when is_binary(path) do
    source = Keyword.get(opts, :hour_index_hidx_load_source, :hour_index_hidx_load)

    with {:ok, body} <- RawFileIO.read(path, raw_source_opts(opts, source)) do
      metric_time(:replay, byte_size(body), fn -> load_from_body(body, opts) end)
    else
      _other ->
        :error
    end
  end

  def load_summary(path, opts \\ []) when is_binary(path) do
    case metric_time(:load_summary_header, @records_offset, fn -> load_header_summary(path) end) do
      {:ok, index} ->
        {:ok, index}

      :error ->
        load_summary_from_records(path, opts)
    end
  end

  defp load_summary_from_records(path, opts) do
    case load(path, opts) do
      {:ok, index} -> {:ok, Map.drop(index, [:segments])}
      :error -> :error
    end
  end

  defp load_header_summary(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      try do
        with {:ok, header} <- read_header(file),
             false <- header_has_deleted_filenames?(header),
             {:ok, {camera, hour_key}} <- camera_hour_from_path(path) do
          {:ok, header_to_summary_index(header, camera, hour_key)}
        else
          _other -> :error
        end
      after
        _ = :file.close(file)
      end
    else
      _other -> :error
    end
  end

  def rewrite(path, index, opts \\ []) when is_binary(path) and is_map(index) do
    reason = Keyword.get(opts, :hour_index_hidx_rewrite_reason, :save)
    rewrite(path, index, opts, reason)
  end

  def rewrite(path, index, opts, reason) when is_binary(path) and is_map(index) do
    {payload, header} = encode_file(index)
    tmp_path = RawFileIO.tmp_path(path)
    raw_opts = raw_source_opts(opts, :hour_index_hidx_rewrite)

    metric_time(:rewrite, byte_size(payload), [reason: reason], fn ->
      with :ok <- write_tmp_index(path, tmp_path, payload, raw_opts),
           :ok <- RawFileIO.rename(tmp_path, path, raw_opts) do
        put_header_cache(path, header)
        :ok
      else
        {:error, _reason} = error ->
          invalidate_header_cache(path)
          _ = RawFileIO.rm(tmp_path, raw_opts)
          error

        :error ->
          invalidate_header_cache(path)
          _ = RawFileIO.rm(tmp_path, raw_opts)
          :error
      end
    end)
  end

  defp load_from_body(body, opts) do
    case decode_headers(body) do
      [] -> :error
      headers -> load_from_headers(body, headers, opts, 0)
    end
  end

  defp load_from_headers(_body, [], _opts, _skipped), do: :error

  defp load_from_headers(body, [header | rest], opts, skipped) do
    with {:ok, records} <- decode_records(body, header.committed_offset),
         {:ok, index} <- records_to_index(records, header, opts) do
      if skipped > 0 do
        metric_incr(:corrupt_tail_recoveries)
      end

      {:ok, index}
    else
      _other -> load_from_headers(body, rest, opts, skipped + 1)
    end
  end

  def append_segments(path, index, segments_to_append, opts \\ [])
      when is_binary(path) and is_map(index) and is_list(segments_to_append) do
    if segments_to_append == [] do
      :ok
    else
      # Do not stat the file before every append. The common ingest path has a
      # valid hidx and pays this cost for each segment otherwise. If the file is
      # absent, return ENOENT to the caller so the higher-level HourIndex path
      # can do the full first-write rewrite with its normal write-budget charge.
      case append_existing(path, index, segments_to_append, opts) do
        :ok -> :ok
        {:error, :enoent} = error -> error
        {:error, _reason} -> fallback_rewrite(path, index, opts, :appendExistingError)
        :error -> fallback_rewrite(path, index, opts, :appendExistingError)
      end
    end
  end

  def append_segments_fast(path, camera, hour_key, segments_to_append, opts \\ [])
      when is_binary(path) and is_binary(camera) and is_binary(hour_key) and
             is_list(segments_to_append) do
    cond do
      segments_to_append == [] ->
        :fallback

      not sorted_segments?(segments_to_append) ->
        :fallback

      true ->
        append_segments_fast_existing(path, camera, hour_key, segments_to_append, opts)
    end
  end

  def prefix_trim(path, index, deleted_count, opts \\ [])
      when is_binary(path) and is_map(index) and is_integer(deleted_count) do
    cond do
      deleted_count <= 0 ->
        :ok

      true ->
        case update_prefix_trim_header(path, index, deleted_count, opts) do
          :ok -> :ok
          {:error, :missing_hidx} -> rewrite(path, index, opts, :prefixTrimMissingHidx)
          {:error, _reason} -> fallback_rewrite(path, index, opts, :prefixTrimError)
          :error -> fallback_rewrite(path, index, opts, :prefixTrimError)
        end
    end
  end

  defp fallback_rewrite(path, index, opts, reason) do
    invalidate_header_cache(path)
    metric_incr(:fallback_rewrite_count)
    metric_incr(:corrupt_tail_recoveries)
    rewrite(path, index, opts, reason)
  end

  defp append_existing(path, index, segments_to_append, opts) do
    with {:ok, previous_header, _cached?} <- patch_header(path) do
      start_seq = previous_header.record_count + 1
      record_payload = encode_segment_records(segments_to_append, start_seq)
      append_offset = previous_header.committed_offset
      committed_offset = append_offset + byte_size(record_payload)

      header =
        index
        |> header_from_index(
          committed_offset,
          previous_header.record_count + length(segments_to_append),
          deleted_through_seq: Map.get(previous_header, :deleted_through_seq, 0)
        )
        |> Map.put(:slot, next_slot(previous_header.slot))

      header_writes = encode_patch_superblock_writes(header)

      combined_writes = [{append_offset, record_payload} | header_writes]
      combined_bytes = byte_size(record_payload) + pwrite_bytes(header_writes)

      with :ok <-
             metric_time(:append_commit, combined_bytes, fn ->
               RawFileIO.pwrite(
                 path,
                 combined_writes,
                 raw_source_opts(opts, :hour_index_hidx_append)
               )
             end) do
        put_header_cache(path, header)
        :ok
      else
        {:error, _reason} = error ->
          invalidate_header_cache(path)
          error

        :error ->
          invalidate_header_cache(path)
          :error
      end
    else
      {:error, _reason} = error ->
        invalidate_header_cache(path)
        error

      _other ->
        invalidate_header_cache(path)
        :error
    end
  end

  defp append_segments_fast_existing(path, camera, hour_key, segments_to_append, opts) do
    with {:ok, previous_header, _cached?} <- patch_header(path),
         false <- header_has_deleted_filenames?(previous_header),
         true <- append_after_header?(previous_header, segments_to_append) do
      start_seq = previous_header.record_count + 1
      record_payload = encode_segment_records(segments_to_append, start_seq)
      append_offset = previous_header.committed_offset
      committed_offset = append_offset + byte_size(record_payload)

      header =
        fast_append_header(
          previous_header,
          hour_key,
          segments_to_append,
          generation_now(),
          committed_offset
        )

      header_writes = encode_patch_superblock_writes(header)
      combined_writes = [{append_offset, record_payload} | header_writes]
      combined_bytes = byte_size(record_payload) + pwrite_bytes(header_writes)

      case metric_time(:fast_append, combined_bytes, fn ->
             RawFileIO.pwrite(
               path,
               combined_writes,
               raw_source_opts(opts, :hour_index_hidx_fast_append)
             )
           end) do
        :ok ->
          put_header_cache(path, header)
          {:ok, header_to_summary_index(header, camera, hour_key)}

        {:error, :enoent} ->
          invalidate_header_cache(path)
          :fallback

        {:error, _reason} = error ->
          invalidate_header_cache(path)
          error

        :error ->
          invalidate_header_cache(path)
          :fallback
      end
    else
      {:error, :enoent} ->
        invalidate_header_cache(path)
        :fallback

      {:error, _reason} = error ->
        invalidate_header_cache(path)
        error

      _not_fast_append ->
        :fallback
    end
  end

  defp append_after_header?(%{live_count: live_count}, _segments)
       when is_integer(live_count) and live_count <= 0,
       do: true

  defp append_after_header?(%{to_unix_ms: to_unix_ms}, [%{unix_ms: first_unix_ms} | _rest])
       when is_integer(to_unix_ms) and is_integer(first_unix_ms),
       do: to_unix_ms < first_unix_ms

  defp append_after_header?(_header, _segments), do: false

  defp fast_append_header(
         previous_header,
         hour_key,
         segments_to_append,
         generation,
         committed_offset
       ) do
    now = System.system_time(:second)
    segment_count = length(segments_to_append)
    live_count = integer_value(Map.get(previous_header, :live_count), 0) + segment_count

    bytes_total =
      integer_value(Map.get(previous_header, :bytes_total), 0) +
        segments_bytes(segments_to_append)

    last_unix_ms = last_segment_unix_ms(segments_to_append)

    %{
      slot: next_slot(previous_header.slot),
      generation: generation,
      committed_offset: committed_offset,
      record_count: previous_header.record_count + segment_count,
      live_count: live_count,
      deleted_through_seq: Map.get(previous_header, :deleted_through_seq, 0),
      created_at_unix: Map.get(previous_header, :created_at_unix, now),
      updated_at_unix: now,
      from_unix_ms:
        Map.get(previous_header, :from_unix_ms) || first_segment_unix_ms(segments_to_append),
      to_unix_ms: last_unix_ms,
      latest_segment_unix_ms: last_unix_ms,
      bytes_total: bytes_total,
      flags: Map.get(previous_header, :flags, 0),
      layout:
        layout_code(
          merge_layouts(
            header_layout_atom(Map.get(previous_header, :layout)),
            layout_for_segments(segments_to_append)
          )
        ),
      coverage_bitmap:
        merge_coverage_bitmaps(
          Map.get(previous_header, :coverage_bitmap),
          coverage_bitmap_from_segments(hour_key, segments_to_append)
        )
    }
  end

  defp update_prefix_trim_header(path, index, deleted_count, opts) do
    case enqueue_native_prefix_trim_header(path, index, deleted_count, opts) do
      {:ok, header} ->
        put_header_cache(path, header)
        :ok

      {:error, "hidx_missing_header"} ->
        {:error, :missing_hidx}

      :unavailable ->
        sync_update_prefix_trim_header(path, index, deleted_count, opts)

      {:error, _reason} ->
        sync_update_prefix_trim_header(path, index, deleted_count, opts)
    end
  end

  defp enqueue_native_prefix_trim_header(path, index, deleted_count, opts) do
    # Native archive commits update HIDX_ACTUAL_HEADERS before the physical
    # .hidx write reaches disk. Prefix trim must therefore be based on native's
    # actual header, not on a possibly stale BEAM header cache/disk read.
    header = header_from_index(index, 0, 0)

    FFmpegIngest.hidx_prefix_trim_enqueue(
      path,
      native_volume_id(opts),
      header,
      deleted_count
    )
  end

  defp sync_update_prefix_trim_header(path, index, deleted_count, opts) do
    with {:ok, previous_header, _cached?} <- patch_header(path),
         {:ok, deleted_through_seq} <-
           prefix_trim_deleted_through_seq(previous_header, deleted_count) do
      header =
        index
        |> header_from_index(previous_header.committed_offset, previous_header.record_count,
          deleted_through_seq: deleted_through_seq
        )
        |> Map.put(:slot, next_slot(previous_header.slot))

      header_writes = encode_patch_superblock_writes(header)

      with :ok <-
             metric_time(:header_patch, pwrite_bytes(header_writes), fn ->
               RawFileIO.pwrite(
                 path,
                 header_writes,
                 raw_source_opts(opts, :hour_index_hidx_header_patch)
               )
             end) do
        put_header_cache(path, header)
        :ok
      else
        {:error, _reason} = error ->
          invalidate_header_cache(path)
          normalize_prefix_trim_header_error(error)

        :error ->
          invalidate_header_cache(path)
          :error
      end
    else
      {:error, _reason} = error ->
        invalidate_header_cache(path)
        normalize_prefix_trim_header_error(error)

      _other ->
        invalidate_header_cache(path)
        :error
    end
  end

  defp native_volume_id(opts) when is_list(opts) do
    # NativeIoGateway is keyed by physical storage volumes. The hour index
    # writer id can include a root hash, e.g. hdd01-608ec4329739, and must only
    # be used for index filenames; using it here splits one disk into aliases.
    Keyword.get(opts, :volume_id) ||
      volume_id(Keyword.get(opts, :io_volume)) ||
      ""
  end

  defp volume_id(%{id: id}) when is_binary(id), do: id
  defp volume_id(_volume), do: nil

  defp normalize_prefix_trim_header_error({:error, :enoent}), do: {:error, :missing_hidx}
  defp normalize_prefix_trim_header_error(error), do: error

  defp patch_header(path) do
    if header_cache_enabled?() do
      case get_header_cache(path) do
        {:ok, header} ->
          metric_incr(:header_cache_hit)
          {:ok, header, true}

        :miss ->
          metric_incr(:header_cache_miss)
          read_patch_header(path)
      end
    else
      read_patch_header(path)
    end
  end

  defp read_patch_header(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      try do
        with {:ok, header} <- read_header(file),
             {:ok, file_size} <- :file.position(file, :eof),
             true <- file_size >= header.committed_offset do
          put_header_cache(path, header)
          {:ok, header, false}
        else
          false -> :error
          {:error, _reason} = error -> error
          _other -> :error
        end
      after
        _ = :file.close(file)
      end
    end
  end

  defp get_header_cache(path) when is_binary(path) do
    if header_cache_enabled?() do
      case :ets.lookup(ensure_header_cache_table(), path) do
        [{^path, header}] -> {:ok, header}
        _other -> :miss
      end
    else
      :miss
    end
  end

  defp put_header_cache(path, header) when is_binary(path) and is_map(header) do
    if header_cache_enabled?() do
      :ets.insert(ensure_header_cache_table(), {path, header})
      metric_incr(:header_cache_put)
    end

    :ok
  end

  defp invalidate_header_cache(path) when is_binary(path) do
    if header_cache_enabled?() do
      :ets.delete(ensure_header_cache_table(), path)
      metric_incr(:header_cache_invalidate)
    end

    :ok
  end

  defp prefix_trim_deleted_through_seq(previous_header, deleted_count) do
    previous_live_count = Map.get(previous_header, :live_count, 0)
    first_live_seq = first_live_seq(previous_header)

    cond do
      first_live_seq <= 0 ->
        :error

      deleted_count > previous_live_count ->
        :error

      true ->
        {:ok, first_live_seq + deleted_count - 1}
    end
  end

  defp first_live_seq(%{live_count: live_count}) when is_integer(live_count) and live_count <= 0,
    do: 0

  defp first_live_seq(%{deleted_through_seq: deleted_through_seq})
       when is_integer(deleted_through_seq) and deleted_through_seq > 0,
       do: deleted_through_seq + 1

  defp first_live_seq(_header), do: 2

  defp read_header(file) do
    case :file.pread(file, 0, @records_offset) do
      {:ok, body} -> decode_header(body)
      :eof -> :error
      {:error, _reason} = error -> error
    end
  end

  defp encode_file(index) do
    records =
      encode_metadata_record(index, 1) <> encode_segment_records(Map.get(index, :segments, []), 2)

    header =
      index
      |> header_from_index(@records_offset + byte_size(records), record_count(index))
      |> Map.put(:slot, 0)

    {encode_superblock(header) <> empty_superblock() <> records, header}
  end

  defp record_count(index), do: 1 + length(Map.get(index, :segments, []))

  defp header_from_index(index, committed_offset, record_count, opts \\ []) do
    summary = Map.get(index, :summary, %{})
    deleted_through_seq = Keyword.get(opts, :deleted_through_seq, 0)

    %{
      slot: 0,
      generation: integer_value(Map.get(index, :generation), 0),
      committed_offset: committed_offset,
      record_count: record_count,
      live_count: integer_value(Map.get(summary, :count), length(Map.get(index, :segments, []))),
      deleted_through_seq: integer_value(deleted_through_seq, 0),
      created_at_unix: integer_value(Map.get(index, :created_at_unix), 0),
      updated_at_unix: integer_value(Map.get(index, :updated_at_unix), 0),
      from_unix_ms: optional_i64(Map.get(summary, :from_unix_ms)),
      to_unix_ms: optional_i64(Map.get(summary, :to_unix_ms)),
      latest_segment_unix_ms: optional_i64(Map.get(summary, :to_unix_ms)),
      bytes_total: integer_value(Map.get(summary, :bytes), 0),
      layout: layout_code(Map.get(index, :layout)),
      coverage_bitmap: coverage_bitmap_from_index(index),
      flags: header_flags(index)
    }
  end

  defp encode_superblock(header) do
    {body, crc} = encode_superblock_body(header)
    payload = <<body::binary, crc::unsigned-big-integer-size(32)>>
    padding = @superblock_size - byte_size(payload)

    if padding >= 0 do
      payload <> :binary.copy(<<0>>, padding)
    else
      raise ArgumentError, "HourIndexHidx superblock is larger than #{@superblock_size} bytes"
    end
  end

  defp encode_patch_superblock_writes(header) do
    {body, crc} = encode_superblock_body(header)
    payload_bytes = byte_size(body) + 4

    if payload_bytes > @superblock_size do
      raise ArgumentError, "HourIndexHidx superblock is larger than #{@superblock_size} bytes"
    end

    offset = superblock_offset(header.slot)
    payload = <<body::binary, crc::unsigned-big-integer-size(32)>>

    [
      {offset, payload}
    ]
  end

  defp encode_superblock_body(header) do
    body =
      <<
        @superblock_magic::binary,
        @version::unsigned-big-integer-size(16),
        Map.fetch!(header, :slot)::unsigned-big-integer-size(16),
        Map.fetch!(header, :generation)::unsigned-big-integer-size(64),
        Map.fetch!(header, :committed_offset)::unsigned-big-integer-size(64),
        Map.fetch!(header, :record_count)::unsigned-big-integer-size(64),
        Map.fetch!(header, :live_count)::unsigned-big-integer-size(64),
        Map.fetch!(header, :deleted_through_seq)::unsigned-big-integer-size(64),
        Map.fetch!(header, :created_at_unix)::signed-big-integer-size(64),
        Map.fetch!(header, :updated_at_unix)::signed-big-integer-size(64),
        Map.fetch!(header, :from_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :to_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :latest_segment_unix_ms)::signed-big-integer-size(64),
        Map.fetch!(header, :bytes_total)::unsigned-big-integer-size(64),
        Map.fetch!(header, :flags)::unsigned-big-integer-size(32),
        Map.fetch!(header, :layout)::unsigned-big-integer-size(16),
        Map.fetch!(header, :coverage_bitmap)::binary-size(@coverage_bitmap_bytes)
      >>

    {body, :erlang.crc32(body)}
  end

  defp empty_superblock, do: :binary.copy(<<0>>, @superblock_size)

  defp decode_header(body) when byte_size(body) >= @records_offset do
    body
    |> decode_headers()
    |> case do
      [] -> :error
      [header | _rest] -> {:ok, header}
    end
  end

  defp decode_header(_body), do: :error

  defp decode_headers(body) when byte_size(body) >= @records_offset do
    [@superblock_a_offset, @superblock_b_offset]
    |> Enum.flat_map(fn offset ->
      case decode_superblock(binary_part(body, offset, @superblock_size)) do
        {:ok, header} -> [header]
        :error -> []
      end
    end)
    |> Enum.sort_by(& &1.generation, :desc)
  end

  defp decode_headers(_body), do: []

  defp decode_superblock(
         <<
           @superblock_magic::binary,
           @version::unsigned-big-integer-size(16),
           slot::unsigned-big-integer-size(16),
           generation::unsigned-big-integer-size(64),
           committed_offset::unsigned-big-integer-size(64),
           record_count::unsigned-big-integer-size(64),
           live_count::unsigned-big-integer-size(64),
           deleted_through_seq::unsigned-big-integer-size(64),
           created_at_unix::signed-big-integer-size(64),
           updated_at_unix::signed-big-integer-size(64),
           from_unix_ms::signed-big-integer-size(64),
           to_unix_ms::signed-big-integer-size(64),
           latest_segment_unix_ms::signed-big-integer-size(64),
           bytes_total::unsigned-big-integer-size(64),
           flags::unsigned-big-integer-size(32),
           layout::unsigned-big-integer-size(16),
           coverage_bitmap::binary-size(@coverage_bitmap_bytes),
           crc::unsigned-big-integer-size(32),
           _padding::binary
         >> = superblock
       )
       when slot in [0, 1] and committed_offset >= @records_offset do
    crc_body = binary_part(superblock, 0, @superblock_body_bytes)

    if :erlang.crc32(crc_body) == crc do
      {:ok,
       %{
         slot: slot,
         generation: generation,
         committed_offset: committed_offset,
         record_count: record_count,
         live_count: live_count,
         deleted_through_seq: deleted_through_seq,
         created_at_unix: created_at_unix,
         updated_at_unix: updated_at_unix,
         from_unix_ms: nullable_i64(from_unix_ms),
         to_unix_ms: nullable_i64(to_unix_ms),
         latest_segment_unix_ms: nullable_i64(latest_segment_unix_ms),
         bytes_total: bytes_total,
         layout: layout_atom(layout),
         coverage_bitmap: coverage_bitmap,
         flags: flags
       }}
    else
      :error
    end
  end

  defp decode_superblock(_superblock), do: :error

  defp header_to_summary_index(header, camera, hour_key) do
    %{
      version: 1,
      camera: camera,
      hour_key: hour_key,
      layout: header_layout_atom(Map.get(header, :layout)),
      generation: header.generation,
      created_at_unix: header.created_at_unix,
      updated_at_unix: header.updated_at_unix,
      folder_fingerprint: folder_fingerprint_from_header(header),
      summary: %{
        count: header.live_count,
        from_unix_ms: header.from_unix_ms,
        to_unix_ms: header.to_unix_ms,
        ranges: ranges_from_coverage_bitmap(hour_key, header.coverage_bitmap),
        bytes: header.bytes_total
      }
    }
  end

  defp header_flags(index) do
    0
    |> put_flag(
      normalize_deleted_filenames(Map.get(index, :deleted_filenames)) != [],
      @header_flag_has_deleted_filenames
    )
  end

  defp header_has_deleted_filenames?(%{flags: flags}) when is_integer(flags) do
    (flags &&& @header_flag_has_deleted_filenames) != 0
  end

  defp header_has_deleted_filenames?(_header), do: false

  defp encode_metadata_record(index, seq) do
    payload =
      <<
        integer_value(Map.get(index, :created_at_unix), 0)::signed-big-integer-size(64),
        layout_code(Map.get(index, :layout))::unsigned-big-integer-size(16),
        sized_binary(Map.get(index, :camera))::binary,
        sized_binary(Map.get(index, :hour_key))::binary,
        encode_fingerprint(Map.get(index, :folder_fingerprint))::binary,
        encode_deleted_filenames(Map.get(index, :deleted_filenames))::binary
      >>

    encode_frame(@metadata_record, @metadata_version, seq, payload)
  end

  defp encode_segment_records(segments, start_seq) do
    segments
    |> Enum.with_index(start_seq)
    |> Enum.map(fn {segment, seq} -> encode_segment_record(segment, seq) end)
    |> IO.iodata_to_binary()
  end

  defp encode_segment_record(segment, seq) do
    flags = segment_flags(segment)

    payload =
      <<
        integer_value(Map.get(segment, :unix_ms), 0)::signed-big-integer-size(64),
        integer_value(Map.get(segment, :unix), 0)::signed-big-integer-size(64),
        duration_us(segment)::signed-big-integer-size(64),
        integer_value(Map.get(segment, :size), 0)::unsigned-big-integer-size(64),
        layout_code(Map.get(segment, :layout))::unsigned-big-integer-size(16),
        flags::unsigned-big-integer-size(32),
        byterange_offset(Map.get(segment, :init_byterange))::unsigned-big-integer-size(64),
        byterange_length(Map.get(segment, :init_byterange))::unsigned-big-integer-size(32),
        byterange_offset(Map.get(segment, :segment_byterange))::unsigned-big-integer-size(64),
        byterange_length(Map.get(segment, :segment_byterange))::unsigned-big-integer-size(32),
        integer_value(Map.get(segment, :base_decode_time), 0)::unsigned-big-integer-size(64),
        integer_value(Map.get(segment, :fragment_count), 0)::unsigned-big-integer-size(32),
        sized_binary(Map.get(segment, :filename))::binary,
        sized_binary(Map.get(segment, :init_signature))::binary
      >>

    encode_frame(@segment_append_record, @segment_version, seq, payload)
  end

  defp encode_frame(record_type, record_version, seq, payload) do
    crc = :erlang.crc32(payload)

    <<
      @frame_magic::binary,
      record_type::unsigned-big-integer-size(16),
      record_version::unsigned-big-integer-size(16),
      seq::unsigned-big-integer-size(64),
      byte_size(payload)::unsigned-big-integer-size(32),
      crc::unsigned-big-integer-size(32),
      payload::binary
    >>
  end

  defp decode_records(body, committed_offset)
       when is_integer(committed_offset) and committed_offset >= @records_offset and
              byte_size(body) >= committed_offset do
    body
    |> binary_part(@records_offset, committed_offset - @records_offset)
    |> decode_frames([])
  end

  defp decode_records(_body, _committed_offset), do: :error

  defp decode_frames(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp decode_frames(
         <<
           @frame_magic::binary,
           record_type::unsigned-big-integer-size(16),
           record_version::unsigned-big-integer-size(16),
           seq::unsigned-big-integer-size(64),
           payload_len::unsigned-big-integer-size(32),
           crc::unsigned-big-integer-size(32),
           rest::binary
         >>,
         acc
       )
       when byte_size(rest) >= payload_len do
    <<payload::binary-size(payload_len), tail::binary>> = rest

    if :erlang.crc32(payload) == crc do
      decode_frames(tail, [
        %{type: record_type, version: record_version, seq: seq, payload: payload} | acc
      ])
    else
      :error
    end
  end

  defp decode_frames(_tail, _acc), do: :error

  defp records_to_index(records, header, opts) do
    records
    |> Enum.reduce_while({nil, []}, fn record, {metadata, segments} ->
      case decode_record(record) do
        {:ok, {:metadata, metadata}} ->
          {:cont, {metadata, segments}}

        {:ok, {:segment, segment}} ->
          {:cont, {metadata, [{record.seq, segment} | segments]}}

        :skip ->
          {:cont, {metadata, segments}}

        :error ->
          {:halt, :error}
      end
    end)
    |> case do
      :error ->
        :error

      {metadata, segments} when is_map(metadata) ->
        deleted_through_seq = Map.get(header, :deleted_through_seq, 0)

        segments =
          segments
          |> Enum.reverse()
          |> Enum.reject(fn {seq, _segment} -> seq <= deleted_through_seq end)
          |> Enum.map(fn {_seq, segment} -> segment end)

        segment_duration = Keyword.get(opts, :segment_duration, 4)
        ranges = ranges_for_segments(Map.fetch!(metadata, :hour_key), segments, segment_duration)

        index =
          %{
            version: 1,
            camera: Map.fetch!(metadata, :camera),
            hour_key: Map.fetch!(metadata, :hour_key),
            layout: Map.get(metadata, :layout) || layout_for_segments(segments),
            generation: header.generation,
            created_at_unix: metadata.created_at_unix,
            updated_at_unix: header.updated_at_unix,
            folder_fingerprint:
              Map.get(metadata, :folder_fingerprint) || folder_fingerprint_from_header(header),
            summary: %{
              count: length(segments),
              from_unix_ms: first_segment_unix_ms(segments) || header.from_unix_ms,
              to_unix_ms: last_segment_unix_ms(segments) || header.to_unix_ms,
              ranges: ranges,
              bytes: segments_bytes(segments)
            },
            segments: segments
          }
          |> maybe_put_deleted_filenames(Map.get(metadata, :deleted_filenames, []))

        {:ok, index}

      _other ->
        :error
    end
  end

  defp decode_record(%{type: @metadata_record, version: @metadata_version_v1, payload: payload}),
    do: decode_metadata_v1(payload)

  defp decode_record(%{type: @metadata_record, version: @metadata_version_v2, payload: payload}),
    do: decode_metadata_v2(payload)

  defp decode_record(%{type: @metadata_record, version: @metadata_version_v3, payload: payload}),
    do: decode_metadata_v3(payload)

  defp decode_record(%{type: @metadata_record, version: @metadata_version, payload: payload}),
    do: decode_metadata_v4(payload)

  defp decode_record(%{
         type: @segment_append_record,
         version: @segment_version,
         payload: payload
       }),
       do: decode_segment_v1(payload)

  defp decode_record(_record), do: :skip

  defp decode_metadata_v1(<<
         created_at_unix::signed-big-integer-size(64),
         layout::unsigned-big-integer-size(16),
         rest::binary
       >>) do
    with {:ok, camera, rest} <- take_sized_binary(rest),
         {:ok, hour_key, rest} <- take_sized_binary(rest),
         {:ok, fingerprint, <<>>} <- decode_fingerprint(rest) do
      {:ok,
       {:metadata,
        %{
          created_at_unix: created_at_unix,
          layout: layout_atom(layout),
          camera: camera,
          hour_key: hour_key,
          folder_fingerprint: fingerprint
        }}}
    else
      _other -> :error
    end
  end

  defp decode_metadata_v1(_payload), do: :error

  defp decode_metadata_v2(<<
         created_at_unix::signed-big-integer-size(64),
         layout::unsigned-big-integer-size(16),
         rest::binary
       >>) do
    with {:ok, camera, rest} <- take_sized_binary(rest),
         {:ok, hour_key, rest} <- take_sized_binary(rest),
         {:ok, fingerprint, rest} <- decode_fingerprint(rest),
         {:ok, deleted_filenames, <<>>} <- decode_deleted_filenames(rest) do
      metadata =
        %{
          created_at_unix: created_at_unix,
          layout: layout_atom(layout),
          camera: camera,
          hour_key: hour_key,
          folder_fingerprint: fingerprint
        }
        |> maybe_put_deleted_filenames(deleted_filenames)

      {:ok, {:metadata, metadata}}
    else
      _other -> :error
    end
  end

  defp decode_metadata_v2(_payload), do: :error

  defp decode_metadata_v3(<<
         created_at_unix::signed-big-integer-size(64),
         layout::unsigned-big-integer-size(16),
         rest::binary
       >>) do
    with {:ok, camera, rest} <- take_sized_binary(rest),
         {:ok, hour_key, rest} <- take_sized_binary(rest),
         {:ok, fingerprint, rest} <- decode_fingerprint(rest),
         {:ok, deleted_filenames, rest} <- decode_deleted_filenames(rest),
         {:ok, _event_ranges, <<>>} <- decode_event_ranges(rest) do
      metadata =
        %{
          created_at_unix: created_at_unix,
          layout: layout_atom(layout),
          camera: camera,
          hour_key: hour_key,
          folder_fingerprint: fingerprint
        }
        |> maybe_put_deleted_filenames(deleted_filenames)

      {:ok, {:metadata, metadata}}
    else
      _other -> :error
    end
  end

  defp decode_metadata_v3(_payload), do: :error

  defp decode_metadata_v4(<<
         created_at_unix::signed-big-integer-size(64),
         layout::unsigned-big-integer-size(16),
         rest::binary
       >>) do
    with {:ok, camera, rest} <- take_sized_binary(rest),
         {:ok, hour_key, rest} <- take_sized_binary(rest),
         {:ok, fingerprint, rest} <- decode_fingerprint(rest),
         {:ok, deleted_filenames, <<>>} <- decode_deleted_filenames(rest) do
      metadata =
        %{
          created_at_unix: created_at_unix,
          layout: layout_atom(layout),
          camera: camera,
          hour_key: hour_key,
          folder_fingerprint: fingerprint
        }
        |> maybe_put_deleted_filenames(deleted_filenames)

      {:ok, {:metadata, metadata}}
    else
      _other -> :error
    end
  end

  defp decode_metadata_v4(_payload), do: :error

  defp decode_segment_v1(<<
         unix_ms::signed-big-integer-size(64),
         unix::signed-big-integer-size(64),
         duration_us::signed-big-integer-size(64),
         size::unsigned-big-integer-size(64),
         layout::unsigned-big-integer-size(16),
         flags::unsigned-big-integer-size(32),
         init_offset::unsigned-big-integer-size(64),
         init_length::unsigned-big-integer-size(32),
         media_offset::unsigned-big-integer-size(64),
         media_length::unsigned-big-integer-size(32),
         base_decode_time::unsigned-big-integer-size(64),
         fragment_count::unsigned-big-integer-size(32),
         rest::binary
       >>) do
    with {:ok, filename, rest} <- take_sized_binary(rest),
         {:ok, init_signature, <<>>} <- take_sized_binary(rest) do
      segment =
        %{
          filename: filename,
          unix: unix,
          unix_ms: unix_ms,
          size: size,
          layout: layout_atom(layout)
        }
        |> maybe_put_duration(flags, duration_us)
        |> maybe_put_byterange(
          flags,
          :init_byterange,
          @flag_has_init_byterange,
          init_offset,
          init_length
        )
        |> maybe_put_byterange(
          flags,
          :segment_byterange,
          @flag_has_segment_byterange,
          media_offset,
          media_length
        )
        |> maybe_put_base_decode_time(flags, base_decode_time)
        |> maybe_put_fragment_count(flags, fragment_count)
        |> maybe_put_init_signature(flags, init_signature)

      {:ok, {:segment, segment}}
    else
      _other -> :error
    end
  end

  defp decode_segment_v1(_payload), do: :error

  defp maybe_put_duration(segment, flags, duration_us) do
    cond do
      (flags &&& @flag_has_duration) == 0 ->
        segment

      (flags &&& @flag_duration_exact) != 0 ->
        segment
        |> Map.put(:duration, duration_us / 1_000_000)
        |> Map.put(:duration_exact, true)

      true ->
        Map.put(segment, :duration, duration_us / 1_000_000)
    end
  end

  defp maybe_put_byterange(segment, flags, key, flag, offset, length) do
    if (flags &&& flag) != 0 do
      Map.put(segment, key, %{offset: offset, length: length})
    else
      segment
    end
  end

  defp maybe_put_base_decode_time(segment, flags, base_decode_time) do
    if (flags &&& @flag_has_base_decode_time) != 0 do
      Map.put(segment, :base_decode_time, base_decode_time)
    else
      segment
    end
  end

  defp maybe_put_init_signature(segment, flags, init_signature) do
    if (flags &&& @flag_has_init_signature) != 0 do
      Map.put(segment, :init_signature, init_signature)
    else
      segment
    end
  end

  defp maybe_put_fragment_count(segment, flags, fragment_count) do
    if (flags &&& @flag_has_fragment_count) != 0 do
      Map.put(segment, :fragment_count, fragment_count)
    else
      segment
    end
  end

  defp encode_fingerprint(%{mtime: mtime, size: size, file_count: file_count}) do
    <<
      1::unsigned-big-integer-size(8),
      encode_mtime(mtime)::binary,
      optional_i64(size)::signed-big-integer-size(64),
      integer_value(file_count, 0)::unsigned-big-integer-size(64)
    >>
  end

  defp encode_fingerprint(_fingerprint), do: <<0::unsigned-big-integer-size(8)>>

  defp encode_deleted_filenames(value) do
    filenames =
      value
      |> normalize_deleted_filenames()
      |> Enum.sort()

    payload =
      filenames
      |> Enum.map(&sized_binary/1)
      |> IO.iodata_to_binary()

    <<length(filenames)::unsigned-big-integer-size(32), payload::binary>>
  end

  defp decode_fingerprint(<<0::unsigned-big-integer-size(8), rest::binary>>),
    do: {:ok, nil, rest}

  defp decode_fingerprint(<<
         1::unsigned-big-integer-size(8),
         year::unsigned-big-integer-size(16),
         month::unsigned-big-integer-size(8),
         day::unsigned-big-integer-size(8),
         hour::unsigned-big-integer-size(8),
         minute::unsigned-big-integer-size(8),
         second::unsigned-big-integer-size(8),
         size::signed-big-integer-size(64),
         file_count::unsigned-big-integer-size(64),
         rest::binary
       >>) do
    mtime =
      if year == 0 do
        nil
      else
        {{year, month, day}, {hour, minute, second}}
      end

    {:ok, %{mtime: mtime, size: nullable_i64(size), file_count: file_count, samples: []}, rest}
  end

  defp decode_fingerprint(_payload), do: :error

  defp decode_deleted_filenames(<<count::unsigned-big-integer-size(32), rest::binary>>) do
    decode_deleted_filenames(rest, count, [])
  end

  defp decode_deleted_filenames(_payload), do: :error

  defp decode_deleted_filenames(rest, 0, acc), do: {:ok, Enum.reverse(acc), rest}

  defp decode_deleted_filenames(rest, count, acc) when count > 0 do
    case take_sized_binary(rest) do
      {:ok, filename, tail} when is_binary(filename) ->
        decode_deleted_filenames(tail, count - 1, [filename | acc])

      _other ->
        :error
    end
  end

  defp decode_event_ranges(<<size::unsigned-big-integer-size(32), rest::binary>>)
       when byte_size(rest) >= size do
    <<payload::binary-size(size), tail::binary>> = rest

    case :erlang.binary_to_term(payload) do
      ranges when is_list(ranges) -> {:ok, normalize_event_ranges(ranges), tail}
      _other -> :error
    end
  rescue
    _error -> :error
  end

  defp decode_event_ranges(_payload), do: :error

  defp normalize_event_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      %{from_unix_ms: from_ms, to_unix_ms: to_ms}
      when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms ->
        [%{from_unix_ms: from_ms, to_unix_ms: to_ms}]

      %{"fromUnixMs" => from_ms, "toUnixMs" => to_ms}
      when is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms ->
        [%{from_unix_ms: from_ms, to_unix_ms: to_ms}]

      _other ->
        []
    end)
  end

  defp normalize_event_ranges(_ranges), do: []

  defp normalize_deleted_filenames(%MapSet{} = filenames), do: MapSet.to_list(filenames)

  defp normalize_deleted_filenames(filenames) when is_list(filenames) do
    Enum.filter(filenames, &is_binary/1)
  end

  defp normalize_deleted_filenames(_value), do: []

  defp maybe_put_deleted_filenames(metadata, []), do: metadata

  defp maybe_put_deleted_filenames(metadata, filenames) when is_list(filenames) do
    Map.put(metadata, :deleted_filenames, Enum.sort(filenames))
  end

  defp encode_mtime({{year, month, day}, {hour, minute, second}}) do
    <<
      year::unsigned-big-integer-size(16),
      month::unsigned-big-integer-size(8),
      day::unsigned-big-integer-size(8),
      hour::unsigned-big-integer-size(8),
      minute::unsigned-big-integer-size(8),
      second::unsigned-big-integer-size(8)
    >>
  end

  defp encode_mtime(_mtime), do: <<0::unsigned-big-integer-size(16), 0, 0, 0, 0, 0>>

  defp folder_fingerprint_from_header(header) do
    %{mtime: nil, size: nil, file_count: header.live_count, samples: []}
  end

  defp coverage_bitmap_from_index(index) do
    hour_key = Map.get(index, :hour_key)
    segments = Map.get(index, :segments, [])
    ranges = get_in(index, [:summary, :ranges])

    cond do
      is_list(ranges) and ranges != [] ->
        coverage_bitmap_from_ranges(hour_key, ranges)

      is_list(segments) and segments != [] ->
        coverage_bitmap_from_segments(hour_key, segments)

      true ->
        empty_coverage_bitmap()
    end
  end

  defp coverage_bitmap_from_ranges(hour_key, ranges) do
    with {:ok, hour_start_unix} <- hour_start_unix(hour_key) do
      ranges
      |> Enum.flat_map(&range_second_bounds(&1, hour_start_unix))
      |> coverage_bitmap_from_second_bounds()
    else
      _other -> empty_coverage_bitmap()
    end
  end

  defp coverage_bitmap_from_segments(hour_key, segments) do
    with {:ok, hour_start_unix} <- hour_start_unix(hour_key) do
      segments
      |> Enum.flat_map(&segment_second_bounds(&1, hour_start_unix))
      |> coverage_bitmap_from_second_bounds()
    else
      _other -> empty_coverage_bitmap()
    end
  end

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

  defp set_coverage_bit(second, bits) do
    bits ||| 1 <<< (@coverage_seconds - 1 - second)
  end

  defp range_second_bounds(%{from: from, duration: duration}, hour_start_unix)
       when is_number(from) and is_number(duration) and duration > 0 do
    start_second = floor_number(from - hour_start_unix)
    end_second = ceil_number(from + duration - hour_start_unix)
    [{start_second, end_second}]
  end

  defp range_second_bounds(_range, _hour_start_unix), do: []

  defp segment_second_bounds(segment, hour_start_unix) do
    unix_ms = Map.get(segment, :unix_ms)
    duration = Map.get(segment, :duration, 4)

    if is_integer(unix_ms) and is_number(duration) and duration > 0 do
      start_second = floor_number(unix_ms / 1_000 - hour_start_unix)
      end_second = ceil_number(unix_ms / 1_000 + duration - hour_start_unix)
      [{start_second, end_second}]
    else
      []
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

  defp coverage_bit_set?(bits, second) do
    (bits &&& 1 <<< (@coverage_seconds - 1 - second)) != 0
  end

  defp close_coverage_range(ranges, nil, _end_second, _hour_start_unix), do: {ranges, nil}

  defp close_coverage_range(ranges, start_second, end_second, hour_start_unix) do
    range = %{from: hour_start_unix + start_second, duration: end_second - start_second}
    {[range | ranges], nil}
  end

  defp camera_hour_from_path(path) do
    path
    |> Path.dirname()
    |> Path.split()
    |> Enum.take(-5)
    |> case do
      [camera, year, month, day, hour] ->
        hour_key = Enum.join([year, month, day, hour], "/")

        case hour_start_unix(hour_key) do
          {:ok, _unix} -> {:ok, {camera, hour_key}}
          :error -> :error
        end

      _other ->
        :error
    end
  end

  defp hour_start_unix(hour_key) when is_binary(hour_key) do
    with [year, month, day, hour] <- String.split(hour_key, "/"),
         {:ok, year} <- parse_int(year),
         {:ok, month} <- parse_int(month),
         {:ok, day} <- parse_int(day),
         {:ok, hour} <- parse_int(hour),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, 0, 0),
         {:ok, datetime} <- DateTime.from_naive(naive, "Etc/UTC") do
      {:ok, DateTime.to_unix(datetime)}
    else
      _other -> :error
    end
  end

  defp hour_start_unix(_hour_key), do: :error

  defp parse_int(value) do
    case Integer.parse(value) do
      {integer, ""} -> {:ok, integer}
      _other -> :error
    end
  end

  defp empty_coverage_bitmap, do: :binary.copy(<<0>>, @coverage_bitmap_bytes)

  defp floor_number(value) when is_integer(value), do: value
  defp floor_number(value) when is_float(value), do: floor(value)

  defp ceil_number(value) when is_integer(value), do: value
  defp ceil_number(value) when is_float(value), do: ceil(value)

  defp ranges_for_segments(_hour_key, [], _segment_duration), do: []

  defp ranges_for_segments(hour_key, segments, segment_duration) do
    segments
    |> Enum.map(&segment_to_entry(hour_key, &1))
    |> RangeBuilder.from_entries(segment_duration)
    |> case do
      nil -> []
      ranges -> ranges
    end
  end

  defp segment_to_entry(hour_key, segment) do
    %{
      relative: Path.join(hour_key, segment.filename),
      unix: segment.unix,
      unix_ms: segment.unix_ms,
      hour_key: hour_key,
      duration: Map.get(segment, :duration),
      layout: Map.get(segment, :layout),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time),
      fragment_count: Map.get(segment, :fragment_count)
    }
    |> drop_nil_values()
  end

  defp layout_for_segments(segments) when is_list(segments) do
    segments
    |> Enum.map(&Map.get(&1, :layout))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> case do
      [layout] -> layout
      [] -> nil
      _mixed -> :mixed
    end
  end

  defp merge_layouts(:mixed, _layout), do: :mixed
  defp merge_layouts(_layout, :mixed), do: :mixed
  defp merge_layouts(nil, layout), do: layout
  defp merge_layouts(layout, nil), do: layout
  defp merge_layouts(layout, layout), do: layout
  defp merge_layouts(_left, _right), do: :mixed

  defp sorted_segments?([]), do: true
  defp sorted_segments?([_single]), do: true

  defp sorted_segments?(segments) do
    segments
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [left, right] -> segment_sort_key(left) < segment_sort_key(right) end)
  end

  defp segment_sort_key(segment) do
    {Map.get(segment, :unix_ms, Map.get(segment, :unix, 0) * 1_000), Map.get(segment, :filename)}
  end

  defp merge_coverage_bitmaps(left, right)
       when is_binary(left) and byte_size(left) == @coverage_bitmap_bytes and
              is_binary(right) and byte_size(right) == @coverage_bitmap_bytes do
    <<left_bits::unsigned-big-integer-size(@coverage_seconds)>> = left
    <<right_bits::unsigned-big-integer-size(@coverage_seconds)>> = right
    <<left_bits ||| right_bits::unsigned-big-integer-size(@coverage_seconds)>>
  end

  defp merge_coverage_bitmaps(_left, right)
       when is_binary(right) and byte_size(right) == @coverage_bitmap_bytes,
       do: right

  defp merge_coverage_bitmaps(_left, _right), do: empty_coverage_bitmap()

  defp generation_now do
    System.system_time(:millisecond) * 1_000_000 +
      System.unique_integer([:positive, :monotonic])
  end

  defp segments_bytes(segments) when is_list(segments) do
    Enum.reduce(segments, 0, fn segment, acc ->
      case Map.get(segment, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _other -> acc
      end
    end)
  end

  defp first_segment_unix_ms([segment | _rest]), do: Map.get(segment, :unix_ms)
  defp first_segment_unix_ms([]), do: nil

  defp last_segment_unix_ms(segments) when is_list(segments) and segments != [] do
    segments |> :lists.last() |> Map.get(:unix_ms)
  end

  defp last_segment_unix_ms(_segments), do: nil

  defp sized_binary(value) when is_binary(value) do
    <<byte_size(value)::unsigned-big-integer-size(16), value::binary>>
  end

  defp sized_binary(_value), do: <<0::unsigned-big-integer-size(16)>>

  defp take_sized_binary(<<size::unsigned-big-integer-size(16), rest::binary>>)
       when byte_size(rest) >= size do
    <<value::binary-size(size), tail::binary>> = rest
    {:ok, value, tail}
  end

  defp take_sized_binary(_payload), do: :error

  defp segment_flags(segment) do
    0
    |> put_flag(Map.get(segment, :duration_exact) == true, @flag_duration_exact)
    |> put_flag(is_number(Map.get(segment, :duration)), @flag_has_duration)
    |> put_flag(is_map(Map.get(segment, :init_byterange)), @flag_has_init_byterange)
    |> put_flag(is_map(Map.get(segment, :segment_byterange)), @flag_has_segment_byterange)
    |> put_flag(is_integer(Map.get(segment, :base_decode_time)), @flag_has_base_decode_time)
    |> put_flag(is_binary(Map.get(segment, :init_signature)), @flag_has_init_signature)
    |> put_flag(is_integer(Map.get(segment, :fragment_count)), @flag_has_fragment_count)
  end

  defp put_flag(flags, true, flag), do: flags ||| flag
  defp put_flag(flags, false, _flag), do: flags

  defp duration_us(segment) do
    case Map.get(segment, :duration) do
      duration when is_number(duration) and duration > 0 -> round(duration * 1_000_000)
      _other -> 0
    end
  end

  defp byterange_offset(%{offset: offset}) when is_integer(offset) and offset >= 0, do: offset
  defp byterange_offset(%{"offset" => offset}) when is_integer(offset) and offset >= 0, do: offset
  defp byterange_offset(_byterange), do: 0

  defp byterange_length(%{length: length}) when is_integer(length) and length >= 0, do: length
  defp byterange_length(%{"length" => length}) when is_integer(length) and length >= 0, do: length
  defp byterange_length(_byterange), do: 0

  defp layout_code(:archive_fmp4), do: 1
  defp layout_code(:hls_passthrough), do: 2
  defp layout_code(:mixed), do: 65_535
  defp layout_code(_layout), do: 0

  defp layout_atom(1), do: :archive_fmp4
  defp layout_atom(2), do: :hls_passthrough
  defp layout_atom(65_535), do: :mixed
  defp layout_atom(_code), do: nil

  defp header_layout_atom(layout) when is_integer(layout), do: layout_atom(layout)
  defp header_layout_atom(layout), do: layout

  defp integer_value(value, _default) when is_integer(value) and value >= 0, do: value
  defp integer_value(_value, default), do: default

  defp optional_i64(value) when is_integer(value), do: value
  defp optional_i64(_value), do: @nil_i64

  defp nullable_i64(@nil_i64), do: nil
  defp nullable_i64(value), do: value

  defp write_tmp_index(path, tmp_path, payload, opts) do
    if Keyword.get(opts, :assume_index_dir_exists, false) do
      write_tmp_index_assuming_dir(path, tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(Path.dirname(path), opts) do
        RawFileIO.write(tmp_path, payload, opts)
      end
    end
  end

  defp write_tmp_index_assuming_dir(path, tmp_path, payload, opts) do
    case RawFileIO.write(tmp_path, payload, opts) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(Path.dirname(path), opts) do
          RawFileIO.write(tmp_path, payload, opts)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp next_slot(0), do: 1
  defp next_slot(_slot), do: 0

  defp superblock_offset(0), do: @superblock_a_offset
  defp superblock_offset(_slot), do: @superblock_b_offset

  defp pwrite_bytes(writes) when is_list(writes) do
    Enum.reduce(writes, 0, fn
      {_offset, payload}, acc when is_binary(payload) -> acc + byte_size(payload)
      _other, acc -> acc
    end)
  end

  defp raw_source_opts(opts, source) when is_list(opts),
    do: Keyword.put_new(opts, :source, source)

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
