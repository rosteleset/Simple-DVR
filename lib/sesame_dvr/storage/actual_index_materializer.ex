defmodule SesameDvr.Storage.ActualIndexMaterializer do
  @moduledoc false

  use GenServer

  alias SesameDvr.Storage.ActualIndexState

  @default_interval_ms 2_000
  @default_hidx_limit 256

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def trigger do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      pid ->
        send(pid, :materialize)
        :ok
    end
  end

  @impl true
  def init(opts) do
    state = %{
      interval_ms: Keyword.get(opts, :interval_ms, @default_interval_ms),
      hidx_limit: Keyword.get(opts, :hidx_limit, @default_hidx_limit),
      timer_ref: nil,
      last_result: empty_result()
    }

    {:ok, schedule(state, 0)}
  end

  @impl true
  def handle_info(:materialize, state) do
    state = %{state | timer_ref: nil}
    result = ActualIndexState.hidx_materialize_pending(state.hidx_limit)

    state =
      state
      |> Map.put(:last_result, normalize_result(result))
      |> schedule(state.interval_ms)

    {:noreply, state, :hibernate}
  end

  def handle_info(_message, state), do: {:noreply, state, :hibernate}

  defp schedule(%{timer_ref: ref} = state, _delay_ms) when is_reference(ref), do: state

  defp schedule(state, delay_ms) do
    ref = Process.send_after(self(), :materialize, max(delay_ms, 0))
    %{state | timer_ref: ref}
  end

  defp normalize_result(%{} = result) do
    %{
      attempted: int_value(result, :attempted),
      written: int_value(result, :written),
      skipped: int_value(result, :skipped),
      failed: int_value(result, :failed),
      errors: Map.get(result, :errors) || Map.get(result, "errors") || []
    }
  end

  defp normalize_result(_result), do: empty_result()

  defp empty_result, do: %{attempted: 0, written: 0, skipped: 0, failed: 0, errors: []}

  defp int_value(map, key) do
    case Map.get(map, key) || Map.get(map, to_string(key)) do
      value when is_integer(value) -> value
      _other -> 0
    end
  end
end
