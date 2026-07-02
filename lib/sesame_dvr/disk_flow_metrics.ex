defmodule SesameDvr.DiskFlowMetrics do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest

  @table __MODULE__
  @written_key :written_bytes_total
  @deleted_key :deleted_bytes_total
  @archive_written_key :archive_written_bytes_total
  @archive_segments_key :archive_segments_total
  @preview_written_key :preview_written_bytes_total
  @preview_files_key :preview_files_total
  @timelapse_written_key :timelapse_written_bytes_total
  @timelapse_files_key :timelapse_files_total
  @retention_logical_deleted_key :retention_logical_deleted_bytes_total
  @retention_logical_delete_tasks_key :retention_logical_delete_tasks_total

  def record_archive_segment(camera_name, path, segment_unix_ms \\ nil)
      when is_binary(camera_name) and is_binary(path) do
    case file_size(path) do
      size when is_integer(size) and size > 0 ->
        record_archive_written_bytes(size)
        record_archive_stream_bytes(camera_name, size, segment_unix_ms)

      _other ->
        :ok
    end

    record_archive_commit(camera_name)
  end

  def record_archive_segment_metadata(camera_name, metadata, segment_unix_ms \\ nil)

  def record_archive_segment_metadata(camera_name, metadata, segment_unix_ms)
      when is_binary(camera_name) and is_map(metadata) do
    case metadata_file_size(metadata) do
      size when is_integer(size) and size > 0 ->
        record_archive_written_bytes(size)
        record_archive_stream_bytes(camera_name, size, segment_unix_ms)

      _other ->
        :ok
    end

    record_archive_commit(camera_name)
  end

  def record_archive_segment_metadata(camera_name, _metadata, _segment_unix_ms)
      when is_binary(camera_name) do
    record_archive_commit(camera_name)
  end

  def record_archive_segment_commit(camera_name, path, metadata, segment_unix_ms \\ nil)

  def record_archive_segment_commit(camera_name, path, metadata, segment_unix_ms)
      when is_binary(camera_name) and is_binary(path) and is_map(metadata) do
    case metadata_file_size(metadata) do
      size when is_integer(size) and size > 0 ->
        record_archive_bytes(camera_name, size, segment_unix_ms)

      _other ->
        record_archive_segment(camera_name, path, segment_unix_ms)
    end
  end

  def record_archive_segment_commit(camera_name, path, _metadata, segment_unix_ms)
      when is_binary(camera_name) and is_binary(path) do
    record_archive_segment(camera_name, path, segment_unix_ms)
  end

  def record_archive_segment_commit(camera_name, _path, _metadata, _segment_unix_ms)
      when is_binary(camera_name) do
    record_archive_commit(camera_name)
  end

  def record_archive_commit(camera_name) when is_binary(camera_name) do
    true =
      :ets.insert(
        ensure_table(),
        {archive_commit_key(camera_name), System.system_time(:millisecond)}
      )

    :ok
  end

  def record_archive_commit(_camera_name), do: :ok

  def record_input_retry(camera_name) when is_binary(camera_name) do
    :ets.update_counter(
      ensure_table(),
      input_retry_key(camera_name),
      {2, 1},
      {input_retry_key(camera_name), 0}
    )

    :ok
  end

  def record_input_retry(_camera_name), do: :ok

  def record_file_written(path) when is_binary(path) do
    case file_size(path) do
      size when is_integer(size) and size > 0 -> record_written_bytes(size)
      _other -> :ok
    end
  end

  def record_preview_file_written(path) when is_binary(path) do
    case file_size(path) do
      size when is_integer(size) and size > 0 -> record_preview_written_bytes(size)
      _other -> :ok
    end
  end

  def record_timelapse_file_written(path) when is_binary(path) do
    case file_size(path) do
      size when is_integer(size) and size > 0 -> record_timelapse_written_bytes(size)
      _other -> :ok
    end
  end

  def record_archive_bytes(camera_name, bytes, segment_unix_ms \\ nil)

  def record_archive_bytes(camera_name, bytes, segment_unix_ms)
      when is_binary(camera_name) and is_integer(bytes) and bytes > 0 do
    record_archive_written_bytes(bytes)
    record_archive_stream_bytes(camera_name, bytes, segment_unix_ms)
    record_archive_commit(camera_name)
  end

  def record_archive_bytes(_camera_name, _bytes, _segment_unix_ms), do: :ok

  def record_written_bytes(bytes), do: increment(@written_key, bytes)

  def record_deleted_bytes(bytes), do: increment(@deleted_key, bytes)

  def record_retention_logical_delete(bytes) do
    increment(@retention_logical_delete_tasks_key, 1)
    record_retention_logical_delete_bytes(bytes)
  end

  def record_retention_logical_delete_bytes(bytes) do
    increment(@retention_logical_deleted_key, bytes)
  end

  def counters do
    table = ensure_table()

    %{
      writtenBytes: lookup_counter(table, @written_key),
      deletedBytes: lookup_counter(table, @deleted_key),
      archiveWrittenBytes: lookup_counter(table, @archive_written_key),
      archiveSegments: lookup_counter(table, @archive_segments_key),
      previewWrittenBytes: lookup_counter(table, @preview_written_key),
      previewFiles: lookup_counter(table, @preview_files_key),
      timelapseWrittenBytes: lookup_counter(table, @timelapse_written_key),
      timelapseFiles: lookup_counter(table, @timelapse_files_key),
      retentionLogicalDeletedBytes: lookup_counter(table, @retention_logical_deleted_key),
      retentionLogicalDeleteTasks: lookup_counter(table, @retention_logical_delete_tasks_key)
    }
    |> merge_native_counters(FFmpegIngest.native_disk_flow_counters())
  end

  def archive_stream_counters(opts \\ []) do
    table = ensure_table()
    sort? = Keyword.get(opts, :sort?, true)

    beam_counters =
      table
      |> archive_stream_counter_entries()
      |> Enum.reduce(%{}, &archive_stream_counter_entry/2)

    FFmpegIngest.native_archive_stream_counters()
    |> Enum.reduce(beam_counters, &native_archive_stream_counter_entry/2)
    |> Enum.map(fn {name, stats} ->
      %{
        name: name,
        bytes: Map.get(stats, :bytes, 0),
        segments: Map.get(stats, :segments, 0),
        lastSegmentUnixMs: Map.get(stats, :lastSegmentUnixMs),
        archiveCommitUnixMs: Map.get(stats, :archiveCommitUnixMs),
        volumeId: Map.get(stats, :volumeId),
        path: Map.get(stats, :path)
      }
    end)
    |> maybe_sort_archive_stream_counters(sort?)
  end

  def input_retry_counters do
    ensure_table()
    |> :ets.tab2list()
    |> Enum.flat_map(fn
      {{:input_retries, name}, value} when is_binary(name) and is_integer(value) ->
        [%{name: name, retries: value}]

      _entry ->
        []
    end)
    |> Enum.sort_by(& &1.name)
  end

  def archive_commit_unix_ms(camera_name) when is_binary(camera_name) do
    beam_unix_ms =
      case :ets.lookup(ensure_table(), archive_commit_key(camera_name)) do
        [{_key, unix_ms}] when is_integer(unix_ms) -> unix_ms
        _other -> nil
      end

    native_unix_ms =
      camera_name
      |> FFmpegIngest.native_archive_stream_counter()
      |> native_counter_value(:archiveCommitUnixMs)

    newer_unix_ms(beam_unix_ms, native_unix_ms)
  end

  def archive_stream_last_segment_unix_ms(camera_name) when is_binary(camera_name) do
    beam_unix_ms =
      case :ets.lookup(ensure_table(), archive_stream_last_segment_key(camera_name)) do
        [{_key, unix_ms}] when is_integer(unix_ms) -> unix_ms
        _other -> nil
      end

    native_unix_ms =
      camera_name
      |> FFmpegIngest.native_archive_stream_counter()
      |> native_counter_value(:lastSegmentUnixMs)

    newer_unix_ms(beam_unix_ms, native_unix_ms)
  end

  def archive_writing?(camera_name, stale_ms)
      when is_binary(camera_name) and is_integer(stale_ms) and stale_ms > 0 do
    case archive_commit_unix_ms(camera_name) do
      unix_ms when is_integer(unix_ms) ->
        System.system_time(:millisecond) - unix_ms <= stale_ms

      _other ->
        false
    end
  end

  def archive_writing?(_camera_name, _stale_ms), do: false

  def reset! do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    FFmpegIngest.native_disk_flow_reset!()
    :ok
  end

  defp merge_native_counters(counters, native) when is_map(native) do
    counters
    |> add_native_counter(native, :writtenBytes)
    |> add_native_counter(native, :archiveWrittenBytes)
    |> add_native_counter(native, :archiveSegments)
    |> add_native_counter(native, :previewWrittenBytes)
    |> add_native_counter(native, :previewFiles)
  end

  defp merge_native_counters(counters, _native), do: counters

  defp add_native_counter(counters, native, key) do
    case native_counter_value(native, key) do
      value when is_integer(value) and value > 0 ->
        Map.update(counters, key, value, &(&1 + value))

      _other ->
        counters
    end
  end

  defp record_archive_stream_bytes(camera_name, bytes, segment_unix_ms) do
    table = ensure_table()

    :ets.update_counter(
      table,
      archive_stream_bytes_key(camera_name),
      {2, bytes},
      {archive_stream_bytes_key(camera_name), 0}
    )

    :ets.update_counter(
      table,
      archive_stream_segments_key(camera_name),
      {2, 1},
      {archive_stream_segments_key(camera_name), 0}
    )

    maybe_record_last_segment_unix_ms(table, camera_name, segment_unix_ms)
    :ok
  end

  defp record_archive_written_bytes(bytes) do
    record_written_bytes(bytes)
    increment(@archive_written_key, bytes)
    increment(@archive_segments_key, 1)
  end

  defp record_preview_written_bytes(bytes) do
    record_written_bytes(bytes)
    increment(@preview_written_key, bytes)
    increment(@preview_files_key, 1)
  end

  defp record_timelapse_written_bytes(bytes) do
    record_written_bytes(bytes)
    increment(@timelapse_written_key, bytes)
    increment(@timelapse_files_key, 1)
  end

  defp maybe_record_last_segment_unix_ms(table, camera_name, segment_unix_ms)
       when is_integer(segment_unix_ms) and segment_unix_ms >= 0 do
    true = :ets.insert(table, {archive_stream_last_segment_key(camera_name), segment_unix_ms})
    :ok
  end

  defp maybe_record_last_segment_unix_ms(_table, _camera_name, _segment_unix_ms), do: :ok

  defp increment(key, bytes) when is_integer(bytes) and bytes > 0 do
    :ets.update_counter(ensure_table(), key, {2, bytes}, {key, 0})
    :ok
  end

  defp increment(_key, _bytes), do: :ok

  defp lookup_counter(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _other -> 0
    end
  end

  defp archive_commit_key(camera_name), do: {:archive_commit_unix_ms, camera_name}
  defp input_retry_key(camera_name), do: {:input_retries, camera_name}
  defp archive_stream_bytes_key(camera_name), do: {:archive_stream_bytes, camera_name}
  defp archive_stream_segments_key(camera_name), do: {:archive_stream_segments, camera_name}

  defp archive_stream_last_segment_key(camera_name),
    do: {:archive_stream_last_segment_unix_ms, camera_name}

  defp archive_stream_counter_entries(table) do
    :ets.match_object(table, {{:archive_stream_bytes, :_}, :_}) ++
      :ets.match_object(table, {{:archive_stream_segments, :_}, :_}) ++
      :ets.match_object(table, {{:archive_stream_last_segment_unix_ms, :_}, :_}) ++
      :ets.match_object(table, {{:archive_commit_unix_ms, :_}, :_})
  end

  defp maybe_sort_archive_stream_counters(counters, true), do: Enum.sort_by(counters, & &1.name)
  defp maybe_sort_archive_stream_counters(counters, _sort?), do: counters

  defp native_archive_stream_counter_entry(%{} = counter, acc) do
    name = native_counter_value(counter, :name)

    if is_binary(name) and name != "" do
      acc
      |> add_archive_stream_counter(name, :bytes, native_counter_value(counter, :bytes))
      |> add_archive_stream_counter(name, :segments, native_counter_value(counter, :segments))
      |> add_archive_stream_counter(
        name,
        :lastSegmentUnixMs,
        native_counter_value(counter, :lastSegmentUnixMs)
      )
      |> add_archive_stream_counter(
        name,
        :archiveCommitUnixMs,
        native_counter_value(counter, :archiveCommitUnixMs)
      )
      |> put_archive_stream_counter_if_binary(
        name,
        :volumeId,
        native_counter_value(counter, :volumeId)
      )
      |> put_archive_stream_counter_if_binary(
        name,
        :path,
        native_counter_value(counter, :path)
      )
    else
      acc
    end
  end

  defp native_archive_stream_counter_entry(_counter, acc), do: acc

  defp archive_stream_counter_entry({{:archive_stream_bytes, name}, value}, acc)
       when is_binary(name) and is_integer(value) do
    put_archive_stream_counter(acc, name, :bytes, value)
  end

  defp archive_stream_counter_entry({{:archive_stream_segments, name}, value}, acc)
       when is_binary(name) and is_integer(value) do
    put_archive_stream_counter(acc, name, :segments, value)
  end

  defp archive_stream_counter_entry({{:archive_stream_last_segment_unix_ms, name}, value}, acc)
       when is_binary(name) and is_integer(value) do
    put_archive_stream_counter(acc, name, :lastSegmentUnixMs, value)
  end

  defp archive_stream_counter_entry(_entry, acc), do: acc

  defp add_archive_stream_counter(acc, _name, _key, value)
       when not is_integer(value) or value <= 0,
       do: acc

  defp add_archive_stream_counter(acc, name, key, value)
       when key in [:lastSegmentUnixMs, :archiveCommitUnixMs] do
    Map.update(acc, name, %{key => value}, fn stats ->
      Map.update(stats, key, value, &max(&1 || 0, value))
    end)
  end

  defp add_archive_stream_counter(acc, name, key, value) do
    Map.update(acc, name, %{key => value}, fn stats ->
      Map.update(stats, key, value, &(&1 + value))
    end)
  end

  defp put_archive_stream_counter(acc, name, key, value) do
    Map.update(acc, name, %{key => value}, &Map.put(&1, key, value))
  end

  defp put_archive_stream_counter_if_binary(acc, name, key, value)
       when is_binary(value) and value != "" do
    put_archive_stream_counter(acc, name, key, value)
  end

  defp put_archive_stream_counter_if_binary(acc, _name, _key, _value), do: acc

  defp native_counter_value(nil, _key), do: nil

  defp native_counter_value(map, key) when is_map(map) and is_atom(key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      Map.has_key?(map, string_key) -> Map.get(map, string_key)
      true -> nil
    end
  end

  defp native_counter_value(_map, _key), do: nil

  defp newer_unix_ms(left, right) do
    [left, right]
    |> Enum.filter(&(is_integer(&1) and &1 >= 0))
    |> Enum.max(fn -> nil end)
  end

  defp file_size(path) do
    case File.stat(path) do
      {:ok, %{type: :regular, size: size}} when is_integer(size) -> size
      {:ok, %{size: size}} when is_integer(size) -> size
      _other -> nil
    end
  end

  defp metadata_file_size(%{size: size}) when is_integer(size) and size > 0, do: size
  defp metadata_file_size(%{"size" => size}) when is_integer(size) and size > 0, do: size

  defp metadata_file_size(metadata) when is_map(metadata) do
    metadata
    |> Map.get(:init_byterange)
    |> byterange_end()
    |> max_optional(byterange_end(Map.get(metadata, :segment_byterange)))
    |> max_optional(byterange_end(Map.get(metadata, "init_byterange")))
    |> max_optional(byterange_end(Map.get(metadata, "segment_byterange")))
  end

  defp metadata_file_size(_metadata), do: nil

  defp byterange_end(%{offset: offset, length: length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    offset + length
  end

  defp byterange_end(%{"offset" => offset, "length" => length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    offset + length
  end

  defp byterange_end(_byterange), do: nil

  defp max_optional(left, right) when is_integer(left) and is_integer(right), do: max(left, right)
  defp max_optional(left, _right) when is_integer(left), do: left
  defp max_optional(_left, right) when is_integer(right), do: right
  defp max_optional(_left, _right), do: nil

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
        rescue
          ArgumentError -> :ets.whereis(@table)
        end

      table ->
        table
    end
  end
end
