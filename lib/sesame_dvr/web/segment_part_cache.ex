defmodule SesameDvr.Web.SegmentPartCache do
  @moduledoc false

  use GenServer

  @cache_table __MODULE__.Cache
  @stats_table __MODULE__.Stats
  @default_max_bytes 512 * 1024 * 1024
  @default_max_entry_bytes 16 * 1024 * 1024
  @default_ttl_ms :timer.minutes(10)
  @live_ttl_ms :timer.seconds(30)
  @call_timeout_ms 5_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def get_or_put(key, opts, builder) when is_function(builder, 0) do
    ttl_ms = ttl_ms(opts)

    case lookup(key, ttl_ms) do
      {:ok, body} ->
        {:ok, body, :hit}

      :miss ->
        bump_counter(:misses)

        case builder.() do
          {:ok, body} when is_binary(body) ->
            put(key, body, opts)
            {:ok, body, :miss}

          {:error, _reason} = error ->
            bump_counter(:failures)
            error

          _other ->
            bump_counter(:failures)
            {:error, :invalid_body}
        end
    end
  end

  def live_opts, do: [ttl_ms: @live_ttl_ms]
  def archive_opts, do: [ttl_ms: @default_ttl_ms]

  def clear do
    try do
      GenServer.call(__MODULE__, :clear, @call_timeout_ms)
    catch
      :exit, _reason ->
        clear_table(@cache_table)
        clear_table(@stats_table)
        :ok
    end
  end

  def stats do
    table = table_id(@cache_table)
    rows = if table, do: :ets.tab2list(table), else: []

    bytes =
      Enum.reduce(rows, 0, fn {_key, _body, byte_size, _expires_at_ms, _last_access_ms}, acc ->
        acc + byte_size
      end)

    %{
      entries: length(rows),
      bytes: bytes,
      memoryBytes: table_memory_bytes(@cache_table),
      maxBytes: @default_max_bytes,
      maxEntryBytes: @default_max_entry_bytes,
      ttlMs: @default_ttl_ms,
      liveTtlMs: @live_ttl_ms,
      hits: counter_value(:hits),
      misses: counter_value(:misses),
      writes: counter_value(:writes),
      rejected: counter_value(:rejected),
      expired: counter_value(:expired),
      evicted: counter_value(:evicted),
      failures: counter_value(:failures)
    }
  end

  @impl true
  def init(_opts) do
    ensure_tables()
    {:ok, %{}}
  end

  @impl true
  def handle_call(:clear, _from, state) do
    clear_table(@cache_table)
    clear_table(@stats_table)
    ensure_tables()
    {:reply, :ok, state}
  end

  defp lookup(key, ttl_ms) when is_integer(ttl_ms) and ttl_ms > 0 do
    now_ms = monotonic_ms()

    case table_id(@cache_table) do
      nil ->
        :miss

      table ->
        case :ets.lookup(table, key) do
          [{^key, body, _bytes, expires_at_ms, _last_access_ms}] when expires_at_ms > now_ms ->
            :ets.update_element(table, key, {5, now_ms})
            bump_counter(:hits)
            {:ok, body}

          [{^key, _body, _bytes, _expires_at_ms, _last_access_ms}] ->
            :ets.delete(table, key)
            bump_counter(:expired)
            :miss

          _missing ->
            :miss
        end
    end
  rescue
    _error -> :miss
  catch
    :exit, _reason -> :miss
  end

  defp lookup(_key, _ttl_ms), do: :miss

  defp put(key, body, opts) do
    bytes = byte_size(body)
    ttl_ms = ttl_ms(opts)
    max_entry_bytes = max_entry_bytes(opts)

    cond do
      ttl_ms <= 0 or bytes > max_entry_bytes ->
        bump_counter(:rejected)
        :ok

      table = table_id(@cache_table) ->
        now_ms = monotonic_ms()
        :ets.insert(table, {key, body, bytes, now_ms + ttl_ms, now_ms})
        bump_counter(:writes)
        prune_cache(table, max_bytes(opts))
        :ok

      true ->
        :ok
    end
  rescue
    _error ->
      bump_counter(:failures)
      :ok
  catch
    :exit, _reason ->
      bump_counter(:failures)
      :ok
  end

  defp prune_cache(table, max_bytes) do
    rows = :ets.tab2list(table)

    bytes =
      Enum.reduce(rows, 0, fn {_key, _body, byte_size, _expires_at_ms, _last_access_ms}, acc ->
        acc + byte_size
      end)

    if bytes > max_bytes do
      target_bytes = max(div(max_bytes * 9, 10), 0)

      rows
      |> Enum.sort_by(fn {_key, _body, _byte_size, expires_at_ms, last_access_ms} ->
        {expires_at_ms, last_access_ms}
      end)
      |> Enum.reduce_while(bytes, fn {key, _body, byte_size, _expires_at_ms, _last_access_ms},
                                     remaining ->
        if remaining <= target_bytes do
          {:halt, remaining}
        else
          :ets.delete(table, key)
          bump_counter(:evicted)
          {:cont, remaining - byte_size}
        end
      end)
    end

    :ok
  end

  defp ttl_ms(opts) do
    opts
    |> Keyword.get(:ttl_ms, @default_ttl_ms)
    |> int_value(@default_ttl_ms, 0)
  end

  defp max_bytes(opts) do
    opts
    |> Keyword.get(:max_bytes, @default_max_bytes)
    |> int_value(@default_max_bytes, 1)
  end

  defp max_entry_bytes(opts) do
    opts
    |> Keyword.get(:max_entry_bytes, @default_max_entry_bytes)
    |> int_value(@default_max_entry_bytes, 1)
  end

  defp int_value(value, _default, min) when is_integer(value), do: max(value, min)
  defp int_value(_value, default, min), do: max(default, min)

  defp bump_counter(key) do
    case table_id(@stats_table) do
      nil -> :ok
      table -> :ets.update_counter(table, key, {2, 1}, {key, 0})
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp counter_value(key) do
    case table_id(@stats_table) do
      nil ->
        0

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] when is_integer(value) -> value
          _missing -> 0
        end
    end
  end

  defp ensure_tables do
    ensure_table(@cache_table, [
      :named_table,
      :public,
      {:read_concurrency, true},
      {:write_concurrency, true}
    ])

    ensure_table(@stats_table, [
      :named_table,
      :public,
      {:read_concurrency, true},
      {:write_concurrency, true}
    ])
  end

  defp ensure_table(name, opts) do
    case :ets.whereis(name) do
      :undefined ->
        try do
          :ets.new(name, opts)
        rescue
          ArgumentError -> name
        end

      _tid ->
        name
    end
  end

  defp clear_table(name) do
    case table_id(name) do
      nil -> :ok
      table -> :ets.delete_all_objects(table)
    end
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp table_id(name) do
    case :ets.whereis(name) do
      :undefined -> nil
      tid -> tid
    end
  end

  defp table_memory_bytes(name) do
    case table_id(name) do
      nil ->
        0

      table ->
        words = :ets.info(table, :memory) || 0
        words * :erlang.system_info(:wordsize)
    end
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)
end
