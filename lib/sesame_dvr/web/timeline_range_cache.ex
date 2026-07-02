defmodule SesameDvr.Web.TimelineRangeCache do
  @moduledoc """
  Small TTL cache for the per-camera timeline range bounds served by
  `SesameDvr.Web.StatusController.timeline_ranges/2`.

  Building those bounds fans out over every storage volume (per-volume metadata
  reads + CIDX snapshot lookups + merge), which is cheap when the filesystem
  caches are warm but seconds-slow when they are not (cold dentry/inode cache on
  spinning disks) — and the playback UI polls the endpoint continuously. Caching
  the computed bounds per camera for a few seconds short-circuits the whole
  fan-out and makes the endpoint insensitive to that per-request I/O cost, at the
  cost of at most `ttl_ms` of staleness on the timeline extent.

  The ETS table is owned by this long-lived process (a Plug request process is
  ephemeral and must not own the table). The hot path reads/writes ETS directly;
  a periodic sweep drops entries older than any plausible TTL so memory stays
  bounded even if many cameras are viewed.
  """

  use GenServer

  @table :sesame_dvr_web_timeline_range_cache
  @sweep_interval_ms 30_000
  # Anything this old is far past any timeline TTL and can be reclaimed.
  @max_age_ms 60_000

  def start_link(opts) do
    case GenServer.start_link(__MODULE__, opts, name: __MODULE__) do
      {:error, {:already_started, pid}} -> {:ok, pid}
      other -> other
    end
  end

  @doc """
  Return the cached value for `key` when it was stored within `ttl_ms`, otherwise
  compute it via `fun`, store it (only when `cacheable?.(value)` is true), and
  return it. Degrades to a plain `fun.()` (no caching) if the table is
  unavailable.

  The `cacheable?` guard lets callers avoid caching failure/empty results — e.g.
  a timeline fan-out that transiently returns `[]` under load must not pin an
  empty timeline for the whole TTL.
  """
  def get_or_compute(key, ttl_ms, fun, cacheable? \\ fn _value -> true end)
      when is_integer(ttl_ms) and ttl_ms > 0 and is_function(fun, 0) and
             is_function(cacheable?, 1) do
    now_ms = System.monotonic_time(:millisecond)

    case lookup(key) do
      {value, inserted_at_ms} when now_ms - inserted_at_ms <= ttl_ms ->
        value

      _miss_or_expired ->
        value = fun.()
        if cacheable?.(value), do: insert(key, value, now_ms)
        value
    end
  end

  def get_or_compute(_key, _ttl_ms, fun, _cacheable?) when is_function(fun, 0), do: fun.()

  @impl true
  def init(_opts) do
    create_table()
    schedule_sweep()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    sweep()
    schedule_sweep()
    {:noreply, state}
  end

  defp lookup(key) do
    case :ets.whereis(@table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, key) do
          [{^key, value, inserted_at_ms}] -> {value, inserted_at_ms}
          [] -> nil
        end
    end
  end

  defp insert(key, value, now_ms) do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.insert(table, {key, value, now_ms})
    end

    :ok
  end

  defp sweep do
    case :ets.whereis(@table) do
      :undefined ->
        :ok

      table ->
        cutoff = System.monotonic_time(:millisecond) - @max_age_ms
        :ets.select_delete(table, [{{:_, :_, :"$1"}, [{:<, :"$1", cutoff}], [true]}])
        :ok
    end
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_interval_ms)

  defp create_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])

          :ok
        rescue
          ArgumentError -> :ok
        end

      _table ->
        :ok
    end
  end
end
