defmodule SesameDvr.EdgeAgents.AuthRateLimiter do
  @moduledoc false

  use GenServer

  @default_max_failures 10
  @default_window_ms 300_000
  @default_block_ms 900_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def check(key, opts \\ []) when is_binary(key) do
    call({:check, key, opts}, :ok)
  end

  def record_failure(key, opts \\ []) when is_binary(key) do
    call({:record_failure, key, opts}, :ok)
  end

  def record_success(key) when is_binary(key) do
    call({:record_success, key}, :ok)
  end

  def reset do
    call(:reset, :ok)
  end

  @impl true
  def init(_opts), do: {:ok, %{}}

  @impl true
  def handle_call({:check, key, _opts}, _from, state) do
    now = now_ms()
    state = prune(state, now)

    case rate_limited?(Map.get(state, key), now) do
      {:error, _reason} = error -> {:reply, error, state}
      :ok -> {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:record_failure, key, opts}, _from, state) do
    now = now_ms()
    limits = limits(opts)
    state = prune(state, now)
    entry = next_failure_entry(Map.get(state, key), limits, now)
    {:reply, :ok, Map.put(state, key, entry)}
  end

  @impl true
  def handle_call({:record_success, key}, _from, state) do
    {:reply, :ok, Map.delete(state, key)}
  end

  @impl true
  def handle_call(:reset, _from, _state), do: {:reply, :ok, %{}}

  defp call(message, fallback) do
    GenServer.call(__MODULE__, message)
  catch
    :exit, _reason -> fallback
  end

  defp next_failure_entry(nil, limits, now), do: new_failure_entry(1, limits, now)

  defp next_failure_entry(%{blocked_until_ms: blocked_until} = entry, _limits, now)
       when is_integer(blocked_until) and blocked_until > now do
    entry
  end

  defp next_failure_entry(%{first_ms: first_ms, count: count}, limits, now)
       when is_integer(first_ms) and now - first_ms <= limits.window_ms do
    new_failure_entry(count + 1, limits, now, first_ms)
  end

  defp next_failure_entry(_entry, limits, now), do: new_failure_entry(1, limits, now)

  defp new_failure_entry(count, limits, now, first_ms \\ nil) do
    first_ms = first_ms || now
    blocked_until_ms = if count >= limits.max_failures, do: now + limits.block_ms

    %{
      count: count,
      first_ms: first_ms,
      updated_ms: now,
      expires_ms: max(first_ms + limits.window_ms, blocked_until_ms || 0),
      blocked_until_ms: blocked_until_ms
    }
  end

  defp rate_limited?(%{blocked_until_ms: blocked_until}, now)
       when is_integer(blocked_until) and blocked_until > now do
    retry_after = ceil((blocked_until - now) / 1000)
    {:error, {:rate_limited, max(retry_after, 1)}}
  end

  defp rate_limited?(_entry, _now), do: :ok

  defp prune(state, now) do
    Map.reject(state, fn {_key, entry} ->
      expires = Map.get(entry, :expires_ms, 0)
      is_integer(expires) and expires <= now
    end)
  end

  defp limits(opts) do
    %{
      max_failures:
        positive_integer(
          opts[:max_failures] ||
            Application.get_env(:sesame_dvr, :agent_auth_rate_limit_max_failures),
          @default_max_failures
        ),
      window_ms:
        positive_integer(
          opts[:window_ms] || Application.get_env(:sesame_dvr, :agent_auth_rate_limit_window_ms),
          @default_window_ms
        ),
      block_ms:
        positive_integer(
          opts[:block_ms] || Application.get_env(:sesame_dvr, :agent_auth_rate_limit_block_ms),
          @default_block_ms
        )
    }
  end

  defp positive_integer(value, _default) when is_integer(value) and value > 0, do: value

  defp positive_integer(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed > 0 -> parsed
      _other -> default
    end
  end

  defp positive_integer(_value, default), do: default

  defp now_ms, do: System.monotonic_time(:millisecond)
end
