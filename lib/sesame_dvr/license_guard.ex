defmodule SesameDvr.LicenseGuard do
  @moduledoc false

  use GenServer

  alias SesameDvr.License

  @default_refresh_interval_ms 60_000

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)

    if is_nil(name) do
      GenServer.start_link(__MODULE__, opts)
    else
      GenServer.start_link(__MODULE__, opts, name: name)
    end
  end

  def status(server \\ __MODULE__) do
    case resolve_server(server) do
      nil -> build_status([])
      pid -> GenServer.call(pid, :status)
    end
  end

  def refresh(server \\ __MODULE__) do
    case resolve_server(server) do
      nil -> build_status([])
      pid -> GenServer.call(pid, :refresh)
    end
  end

  def valid?(server \\ __MODULE__) do
    get_in(status(server), [:effective, :valid]) == true
  end

  def require_valid(server \\ __MODULE__) do
    case status(server).effective do
      %{valid: true} -> :ok
      %{reason: reason} -> {:error, reason || "license_invalid"}
    end
  end

  def require_feature(feature, server \\ __MODULE__) do
    current = status(server)

    with :ok <- require_valid_status(current),
         :ok <- feature_allowed?(license_features(current), feature) do
      :ok
    end
  end

  def limit(name, default \\ nil, server \\ __MODULE__) do
    current = status(server)
    limits = get_in(current, [:license, :limits]) || %{}
    Map.get(limits, to_string(name), Map.get(limits, name, default))
  end

  @impl true
  def init(opts) do
    state = %{
      status_opts: Keyword.get(opts, :status_opts, []),
      refresh_interval_ms: refresh_interval_ms(opts),
      status: nil,
      timer: nil
    }

    state =
      state
      |> refresh_state()
      |> schedule_refresh()

    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, state.status, state}
  end

  def handle_call(:refresh, _from, state) do
    state =
      state
      |> cancel_timer()
      |> refresh_state()
      |> schedule_refresh()

    {:reply, state.status, state}
  end

  @impl true
  def handle_info(:refresh, state) do
    state =
      state
      |> refresh_state()
      |> schedule_refresh()

    {:noreply, state}
  end

  defp resolve_server(__MODULE__), do: Process.whereis(__MODULE__)
  defp resolve_server(pid) when is_pid(pid), do: pid
  defp resolve_server(server), do: server

  defp refresh_state(state) do
    Map.put(
      state,
      :status,
      build_status(state.status_opts, state.refresh_interval_ms)
    )
  end

  defp build_status(status_opts, refresh_interval_ms \\ @default_refresh_interval_ms) do
    offline = License.status(status_opts)
    lease = lease_status()
    effective = effective_status(offline, lease)

    offline
    |> Map.merge(%{
      offline: offline,
      lease: lease,
      effective: effective,
      nextRefreshAt: next_refresh_at(refresh_interval_ms)
    })
  end

  defp effective_status(offline, lease) do
    cond do
      offline.valid == true and lease.status == "not_configured" ->
        %{valid: true, reason: nil, message: nil}

      offline.valid == true and lease.valid == true ->
        %{valid: true, reason: nil, message: nil}

      offline.valid == true and is_map(lease.error) ->
        %{valid: false, reason: lease.error.reason, message: lease.error.message}

      is_map(offline.error) ->
        %{valid: false, reason: offline.error.reason, message: offline.error.message}

      true ->
        %{valid: false, reason: "license_invalid", message: "license is invalid"}
    end
  end

  defp lease_status do
    %{
      status: "not_configured",
      valid: nil,
      checkedAt: nil,
      expiresAt: nil,
      error: nil
    }
  end

  defp schedule_refresh(%{refresh_interval_ms: interval} = state)
       when is_integer(interval) and interval > 0 do
    %{state | timer: Process.send_after(self(), :refresh, interval)}
  end

  defp schedule_refresh(state), do: %{state | timer: nil}

  defp cancel_timer(%{timer: nil} = state), do: state

  defp cancel_timer(%{timer: timer} = state) do
    Process.cancel_timer(timer)
    %{state | timer: nil}
  end

  defp refresh_interval_ms(opts) do
    case Keyword.get(opts, :refresh_interval_ms) do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        Application.get_env(
          :sesame_dvr,
          :license_guard_refresh_interval_ms,
          @default_refresh_interval_ms
        )
    end
  end

  defp next_refresh_at(interval) when is_integer(interval) and interval > 0 do
    DateTime.utc_now()
    |> DateTime.add(div(interval, 1000), :second)
    |> DateTime.to_iso8601()
  end

  defp next_refresh_at(_interval), do: nil

  defp require_valid_status(%{effective: %{valid: true}}), do: :ok

  defp require_valid_status(%{effective: %{reason: reason}}) do
    {:error, reason || "license_invalid"}
  end

  defp license_features(current), do: get_in(current, [:license, :features])

  defp feature_allowed?(nil, _feature), do: :ok
  defp feature_allowed?([], _feature), do: :ok

  defp feature_allowed?(features, feature) when is_list(features) do
    feature = to_string(feature)

    if feature in features do
      :ok
    else
      {:error, {:feature_disabled, feature}}
    end
  end

  defp feature_allowed?(features, feature) when is_map(features) do
    feature = to_string(feature)

    case Map.get(features, feature) do
      value when value in [true, "true", "1", 1] -> :ok
      _other -> {:error, {:feature_disabled, feature}}
    end
  end

  defp feature_allowed?(_features, feature), do: {:error, {:feature_disabled, to_string(feature)}}
end
