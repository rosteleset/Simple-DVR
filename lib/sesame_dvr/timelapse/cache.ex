defmodule SesameDvr.Timelapse.Cache do
  @moduledoc false

  use GenServer

  @tables [
    :sesame_dvr_timelapse_slot_claims,
    :sesame_dvr_timelapse_chunk_claims,
    :sesame_dvr_timelapse_slot_presence,
    :sesame_dvr_timelapse_prepared_dirs
  ]

  def start_link(opts) do
    case GenServer.start_link(__MODULE__, opts, name: __MODULE__) do
      {:error, {:already_started, pid}} -> {:ok, pid}
      other -> other
    end
  end

  def tables, do: @tables

  @impl true
  def init(_opts) do
    Enum.each(@tables, &ensure_owned_table/1)
    {:ok, %{}}
  end

  @impl true
  def handle_call({:ensure_table, table_name}, _from, state) when table_name in @tables do
    table = ensure_owned_table(table_name)
    {:reply, table, state}
  end

  def handle_call(:ensure_tables, _from, state) do
    Enum.each(@tables, &ensure_owned_table/1)
    {:reply, :ok, state}
  end

  def handle_call(:clear, _from, state) do
    clear_owned_tables()
    {:reply, :ok, state}
  end

  def ensure_table(table_name) when table_name in @tables do
    case Process.whereis(__MODULE__) do
      nil ->
        ensure_existing_table(table_name)

      pid when pid == self() ->
        ensure_owned_table(table_name)

      _pid ->
        GenServer.call(__MODULE__, {:ensure_table, table_name})
    end
  catch
    :exit, _reason -> ensure_existing_table(table_name)
  end

  def ensure_tables do
    case Process.whereis(__MODULE__) do
      nil -> Enum.each(@tables, &ensure_existing_table/1)
      pid when pid == self() -> Enum.each(@tables, &ensure_owned_table/1)
      _pid -> GenServer.call(__MODULE__, :ensure_tables)
    end
  catch
    :exit, _reason -> Enum.each(@tables, &ensure_existing_table/1)
  end

  def clear do
    case Process.whereis(__MODULE__) do
      nil -> clear_existing_tables()
      pid when pid == self() -> clear_owned_tables()
      _pid -> GenServer.call(__MODULE__, :clear)
    end
  catch
    :exit, _reason -> clear_existing_tables()
  end

  defp clear_owned_tables do
    Enum.each(@tables, fn table_name ->
      table_name
      |> ensure_owned_table()
      |> :ets.delete_all_objects()
    end)
  end

  defp clear_existing_tables do
    Enum.each(@tables, fn table_name ->
      table_name
      |> ensure_existing_table()
      |> :ets.delete_all_objects()
    end)
  end

  defp ensure_owned_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined ->
        create_table(table_name)

      table ->
        if :ets.info(table, :owner) == self() do
          table
        else
          # These tables used to be created by short-lived timelapse tasks. If
          # one survived until startup, replace it so future lookups are owned
          # by this supervised process instead of disappearing with a worker.
          :ets.delete(table)
          create_table(table_name)
        end
    end
  end

  defp ensure_existing_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> create_table(table_name)
      table -> table
    end
  rescue
    ArgumentError ->
      case :ets.whereis(table_name) do
        :undefined -> create_table(table_name)
        table -> table
      end
  end

  defp create_table(table_name) do
    :ets.new(table_name, [
      :named_table,
      :public,
      :set,
      read_concurrency: true,
      write_concurrency: true
    ])
  rescue
    ArgumentError ->
      case :ets.whereis(table_name) do
        :undefined -> create_table(table_name)
        table -> table
      end
  end
end
