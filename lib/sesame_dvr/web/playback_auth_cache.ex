defmodule SesameDvr.Web.PlaybackAuthCache do
  @moduledoc false

  use GenServer

  @call_timeout_ms 5_000
  @max_entries 20_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def get_or_authorize(key, ttl_ms, fun)
      when is_integer(ttl_ms) and ttl_ms > 0 and is_function(fun, 0) do
    case acquire(key) do
      :run ->
        result = safe_call(fun)
        finish(key, result, ttl_ms)
        result

      result ->
        result
    end
  end

  def get_or_authorize(_key, _ttl_ms, fun) when is_function(fun, 0), do: safe_call(fun)

  def clear do
    try do
      GenServer.call(__MODULE__, :clear, @call_timeout_ms)
    catch
      :exit, _reason -> :ok
    end
  end

  @impl true
  def init(_opts) do
    {:ok, %{entries: %{}, inflight: %{}}}
  end

  @impl true
  def handle_call({:acquire, key, now_ms}, from, state) do
    case fresh_entry(state.entries, key, now_ms) do
      {:ok, result} ->
        {:reply, result, state}

      :miss ->
        state = delete_entry(state, key)

        case Map.get(state.inflight, key) do
          nil ->
            {:reply, :run, put_in(state.inflight[key], [])}

          waiters when is_list(waiters) ->
            {:noreply, put_in(state.inflight[key], [from | waiters])}
        end
    end
  end

  def handle_call({:finish, key, result, ttl_ms, now_ms}, _from, state) do
    {waiters, inflight} = Map.pop(state.inflight, key, [])
    Enum.each(waiters, &GenServer.reply(&1, result))

    entries =
      if result == :ok do
        state.entries
        |> Map.put(key, %{result: result, expires_at_ms: now_ms + ttl_ms})
        |> limit_entries()
      else
        Map.delete(state.entries, key)
      end

    {:reply, :ok, %{state | entries: entries, inflight: inflight}}
  end

  def handle_call(:clear, _from, _state) do
    {:reply, :ok, %{entries: %{}, inflight: %{}}}
  end

  defp acquire(key) do
    GenServer.call(__MODULE__, {:acquire, key, now_ms()}, @call_timeout_ms)
  catch
    :exit, _reason -> :run
  end

  defp finish(key, result, ttl_ms) do
    GenServer.call(__MODULE__, {:finish, key, result, ttl_ms, now_ms()}, @call_timeout_ms)
  catch
    :exit, _reason -> :ok
  end

  defp fresh_entry(entries, key, now_ms) do
    case Map.get(entries, key) do
      %{result: result, expires_at_ms: expires_at_ms} when expires_at_ms > now_ms ->
        {:ok, result}

      _other ->
        :miss
    end
  end

  defp delete_entry(state, key), do: %{state | entries: Map.delete(state.entries, key)}

  defp limit_entries(entries) when map_size(entries) <= @max_entries, do: entries

  defp limit_entries(entries) do
    entries
    |> Enum.sort_by(fn {_key, entry} -> Map.get(entry, :expires_at_ms, 0) end, :desc)
    |> Enum.take(@max_entries)
    |> Map.new()
  end

  defp safe_call(fun) do
    fun.()
  rescue
    error -> {:error, {:exception, error}}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
