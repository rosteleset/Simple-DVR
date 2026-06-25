defmodule SesameDvr.DVR.SegmentIndexStateStore do
  @moduledoc false

  use GenServer

  @table __MODULE__
  @stats_table :"#{__MODULE__}.Stats"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def fetch(camera_name) when is_binary(camera_name) do
    case table_lookup(camera_name) do
      [{^camera_name, state}] -> {:ok, state}
      [] -> :error
    end
  end

  def put(camera_name, state) when is_binary(camera_name) and is_map(state) do
    true = :ets.insert(@table, {camera_name, state})
    true = :ets.insert(@stats_table, {camera_name, compact_stats(state)})
    :ok
  end

  def delete(camera_name) when is_binary(camera_name) do
    true = :ets.delete(@table, camera_name)
    true = :ets.delete(@stats_table, camera_name)
    :ok
  end

  def exists?(camera_name) when is_binary(camera_name) do
    :ets.member(@table, camera_name)
  rescue
    ArgumentError -> false
  end

  def camera_names do
    @table
    |> :ets.tab2list()
    |> Enum.map(fn {camera_name, _state} -> camera_name end)
  rescue
    ArgumentError -> []
  end

  def stats do
    rows = :ets.tab2list(@stats_table)

    entries = Enum.map(rows, fn {_camera_name, stats} -> stats end)

    entries_counts = Enum.map(entries, &Map.get(&1, :entries, 0))
    pending_counts = Enum.map(entries, &Map.get(&1, :pending_segment_paths, 0))

    latest_lags =
      entries
      |> Enum.map(&latest_lag_ms/1)
      |> Enum.reject(&is_nil/1)

    shard_stats = shard_process_stats()

    %{
      status: "ok",
      processModel: "sharded",
      backend: SesameDvr.segment_index_backend(),
      cameras: length(entries),
      entriesTotal: Enum.sum(entries_counts),
      entriesAvg: avg(entries_counts),
      entriesP95: percentile(entries_counts, 0.95),
      entriesMax: max_value(entries_counts),
      pendingSegmentPathsTotal: Enum.sum(pending_counts),
      pendingSegmentPathsAvg: avg(pending_counts),
      pendingSegmentPathsP95: percentile(pending_counts, 0.95),
      pendingSegmentPathsMax: max_value(pending_counts),
      latestLagSampleCameras: length(latest_lags),
      latestLagMsAvg: avg(latest_lags),
      latestLagMsP95: percentile(latest_lags, 0.95),
      latestLagMsMax: max_value(latest_lags),
      latestLagTop: latest_lag_top(rows),
      memoryBytes: table_memory_bytes(@table) + table_memory_bytes(@stats_table),
      stateTableMemoryBytes: table_memory_bytes(@table),
      statsTableMemoryBytes: table_memory_bytes(@stats_table),
      shardCount: SesameDvr.segment_index_shards(),
      runningShards: shard_stats.running,
      shardQueueTotal: shard_stats.queue_total,
      shardQueueMax: shard_stats.queue_max,
      shardProcessMemoryBytes: shard_stats.memory_total,
      shardProcessMemoryMaxBytes: shard_stats.memory_max
    }
  rescue
    ArgumentError -> %{status: "unavailable"}
  catch
    :exit, _reason -> %{status: "unavailable"}
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [
      :named_table,
      :public,
      read_concurrency: true,
      write_concurrency: true
    ])

    :ets.new(@stats_table, [
      :named_table,
      :public,
      read_concurrency: true,
      write_concurrency: true
    ])

    {:ok, %{}}
  end

  defp table_lookup(camera_name) do
    :ets.lookup(@table, camera_name)
  rescue
    ArgumentError -> []
  end

  defp compact_stats(state) do
    %{
      entries: positive_int(Map.get(state, :total_count)),
      pending_segment_paths:
        state
        |> Map.get(:pending_segment_paths)
        |> map_size_or_zero(),
      latest_unix_ms: latest_unix_ms(Map.get(state, :latest_entry)),
      updated_at_ms: System.system_time(:millisecond)
    }
  end

  defp positive_int(value) when is_integer(value) and value > 0, do: value
  defp positive_int(_value), do: 0

  defp map_size_or_zero(value) when is_map(value), do: map_size(value)
  defp map_size_or_zero(_value), do: 0

  defp latest_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms > 0,
    do: unix_ms

  defp latest_unix_ms(%{unix: unix}) when is_integer(unix) and unix > 0,
    do: unix * 1_000

  defp latest_unix_ms(_entry), do: nil

  defp latest_lag_ms(%{latest_unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms > 0 do
    max(System.system_time(:millisecond) - unix_ms, 0)
  end

  defp latest_lag_ms(_stats), do: nil

  defp latest_lag_top(rows) do
    rows
    |> Enum.flat_map(fn {camera_name, stats} ->
      case latest_lag_ms(stats) do
        lag_ms when is_integer(lag_ms) ->
          [
            %{
              camera: camera_name,
              lagMs: lag_ms,
              latestUnixMs: Map.get(stats, :latest_unix_ms),
              entries: Map.get(stats, :entries, 0),
              pendingSegmentPaths: Map.get(stats, :pending_segment_paths, 0)
            }
          ]

        _other ->
          []
      end
    end)
    |> Enum.sort_by(& &1.lagMs, :desc)
    |> Enum.take(10)
  end

  defp table_memory_bytes(table) do
    case :ets.info(table, :memory) do
      words when is_integer(words) -> words * :erlang.system_info(:wordsize)
      _other -> 0
    end
  rescue
    ArgumentError -> 0
  end

  defp shard_process_stats do
    0..(SesameDvr.segment_index_shards() - 1)
    |> Enum.reduce(
      %{running: 0, queue_total: 0, queue_max: 0, memory_total: 0, memory_max: 0},
      fn index, acc ->
        case Process.whereis(shard_name(index)) do
          pid when is_pid(pid) ->
            info = Process.info(pid, [:message_queue_len, :memory]) || []
            queue = Keyword.get(info, :message_queue_len, 0)
            memory = Keyword.get(info, :memory, 0)

            %{
              acc
              | running: acc.running + 1,
                queue_total: acc.queue_total + queue,
                queue_max: max(acc.queue_max, queue),
                memory_total: acc.memory_total + memory,
                memory_max: max(acc.memory_max, memory)
            }

          _other ->
            acc
        end
      end
    )
  end

  defp shard_name(0), do: SesameDvr.DVR.SegmentIndexShard
  defp shard_name(index), do: :"#{SesameDvr.DVR.SegmentIndexShard}.#{index}"

  defp avg([]), do: nil

  defp avg(values) do
    Enum.sum(values) / length(values)
  end

  defp max_value([]), do: nil
  defp max_value(values), do: Enum.max(values)

  defp percentile([], _ratio), do: nil

  defp percentile(values, ratio) do
    sorted = Enum.sort(values)
    index = ceil(length(sorted) * ratio) - 1
    Enum.at(sorted, max(index, 0))
  end
end
