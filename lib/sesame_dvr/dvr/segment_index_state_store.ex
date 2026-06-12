defmodule SesameDvr.DVR.SegmentIndexStateStore do
  @moduledoc false

  use GenServer

  @table __MODULE__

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
    :ok
  end

  def delete(camera_name) when is_binary(camera_name) do
    true = :ets.delete(@table, camera_name)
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

  @impl true
  def init(_opts) do
    :ets.new(@table, [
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
end
