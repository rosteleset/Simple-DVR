defmodule SesameDvr.DiskFlowMetrics do
  @moduledoc false

  @table __MODULE__
  @written_key :written_bytes_total
  @deleted_key :deleted_bytes_total

  def record_archive_segment(camera_name, path, _segment_unix_ms \\ nil)
      when is_binary(camera_name) and is_binary(path) do
    record_file_written(path)
    record_archive_commit(camera_name)
  end

  def record_file_written(path) when is_binary(path) do
    case File.stat(path) do
      {:ok, %{type: :regular, size: size}} -> record_written_bytes(size)
      {:ok, %{size: size}} -> record_written_bytes(size)
      _other -> :ok
    end
  end

  def record_written_bytes(bytes), do: increment(@written_key, bytes)

  def record_deleted_bytes(bytes), do: increment(@deleted_key, bytes)

  def counters do
    table = ensure_table()

    %{
      writtenBytes: lookup_counter(table, @written_key),
      deletedBytes: lookup_counter(table, @deleted_key)
    }
  end

  def archive_commit_unix_ms(camera_name) when is_binary(camera_name) do
    case :ets.lookup(ensure_table(), archive_commit_key(camera_name)) do
      [{_key, unix_ms}] when is_integer(unix_ms) -> unix_ms
      _other -> nil
    end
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

    :ok
  end

  defp record_archive_commit(camera_name) do
    true =
      :ets.insert(
        ensure_table(),
        {archive_commit_key(camera_name), System.system_time(:millisecond)}
      )

    :ok
  end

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
