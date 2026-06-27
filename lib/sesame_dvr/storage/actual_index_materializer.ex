defmodule SesameDvr.Storage.ActualIndexMaterializer do
  @moduledoc false

  use GenServer

  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.ActualIndexState

  @default_enabled true
  @default_interval_ms 2_000
  @default_hidx_limit 256

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def trigger do
    # HIDX materialization is scheduled inside native actual-index state. Keep
    # this function as a no-op compatibility shim for old callers during rolling
    # updates, but do not put BEAM wakeup messages on the hot path.
    :ok
  end

  def stats(_timeout \\ 5_000), do: ActualIndexState.hidx_materializer_stats()

  def configure(opts \\ []) when is_list(opts) do
    case Process.whereis(__MODULE__) do
      nil -> apply_native_config(runtime_config(opts))
      pid -> GenServer.call(pid, {:configure, opts})
    end
  catch
    :exit, _reason -> apply_native_config(runtime_config(opts))
  end

  @impl true
  def init(opts) do
    state = runtime_config(opts)
    _stats = apply_native_config(state)
    {:ok, state, :hibernate}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, ActualIndexState.hidx_materializer_stats(), state, :hibernate}
  end

  def handle_call({:configure, opts}, _from, _state) when is_list(opts) do
    state = runtime_config(opts)
    stats = apply_native_config(state)
    {:reply, stats, state, :hibernate}
  end

  @impl true
  def handle_info(_message, state), do: {:noreply, state, :hibernate}

  defp runtime_config(opts) do
    %{
      enabled:
        option_bool(
          opts,
          :enabled,
          RuntimeEnv.app_env_bool(:actual_index_hidx_materializer_enabled, @default_enabled)
        ),
      interval_ms:
        option_int(
          opts,
          :interval_ms,
          RuntimeEnv.app_env_int(
            :actual_index_hidx_materializer_interval_ms,
            @default_interval_ms,
            1
          ),
          1
        ),
      hidx_limit:
        option_int(
          opts,
          :hidx_limit,
          RuntimeEnv.app_env_int(
            :actual_index_hidx_materializer_limit,
            @default_hidx_limit,
            1
          ),
          1
        )
    }
  end

  defp apply_native_config(%{enabled: enabled, interval_ms: interval_ms, hidx_limit: hidx_limit}) do
    ActualIndexState.configure_hidx_materializer(enabled, interval_ms, hidx_limit)
  end

  defp option_bool(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when value in [true, false] -> value
      _other -> default
    end
  end

  defp option_int(opts, key, default, min) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) -> max(value, min)
      _other -> max(default, min)
    end
  end
end
