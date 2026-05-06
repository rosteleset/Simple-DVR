defmodule SesameDvr.LicenseGuard do
  @moduledoc false

  use GenServer

  alias SesameDvr.License
  alias SesameDvr.LicenseLease
  alias SesameDvr.LicenseRenewal
  alias SesameDvr.Native.FFmpegIngest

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

  def renew_lease(server \\ __MODULE__) do
    case resolve_server(server) do
      nil -> LicenseRenewal.renew_now()
      pid -> GenServer.call(pid, :renew_lease)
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
    require_any_feature([feature], server)
  end

  def require_any_feature(features, server \\ __MODULE__)

  def require_any_feature(feature, server) when is_binary(feature) or is_atom(feature) do
    require_any_feature([feature], server)
  end

  def require_any_feature(features, server) when is_list(features) do
    current = status(server)

    with :ok <- require_valid_status(current) do
      features = Enum.map(features, &to_string/1)
      any_feature_allowed?(license_features(current), features)
    end
  end

  def limit(name, default \\ nil, server \\ __MODULE__) do
    current = status(server)
    limits = license_limits(current) || %{}
    Map.get(limits, to_string(name), Map.get(limits, name, default))
  end

  def require_limit_available(name, used, server \\ __MODULE__)
      when is_integer(used) and used >= 0 do
    case limit(name, nil, server) do
      limit when is_integer(limit) and used >= limit -> {:error, :max_streams_exceeded}
      limit when is_binary(limit) -> require_parsed_limit_available(limit, used)
      _other -> :ok
    end
  end

  @impl true
  def init(opts) do
    name = Keyword.get(opts, :name, __MODULE__)

    state = %{
      status_opts: Keyword.get(opts, :status_opts, []),
      lease_opts: Keyword.get(opts, :lease_opts, []),
      renewal_opts: Keyword.get(opts, :renewal_opts, []),
      blocked_runtime: Keyword.get(opts, :blocked_runtime, default_blocked_runtime(name)),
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

  def handle_call(:renew_lease, _from, state) do
    _ =
      LicenseRenewal.renew_now(
        state.status_opts,
        inherited_lease_opts(
          state.lease_opts,
          state.status_opts,
          License.status(state.status_opts)
        ),
        state.renewal_opts
      )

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
    _ = LicenseRenewal.maybe_renew(state.status_opts, state.lease_opts, state.renewal_opts)

    status =
      build_status(
        state.status_opts,
        state.lease_opts,
        state.refresh_interval_ms,
        state.renewal_opts
      )

    _ =
      FFmpegIngest.license_load(status,
        status_opts: state.status_opts,
        lease_opts: state.lease_opts
      )

    state
    |> maybe_apply_blocked_runtime(status)
    |> Map.put(:status, status)
  end

  defp build_status(
         status_opts,
         lease_opts \\ [],
         refresh_interval_ms \\ @default_refresh_interval_ms,
         renewal_opts \\ []
       ) do
    offline = License.status(status_opts)
    lease = LicenseLease.status(inherited_lease_opts(lease_opts, status_opts, offline))
    effective = effective_status(offline, lease)
    renewal = LicenseRenewal.status(renewal_opts)

    offline
    |> Map.merge(%{
      status: status_name(offline, lease, effective),
      valid: effective.valid,
      error: top_level_error(effective),
      offline: offline,
      lease: lease,
      renewal: renewal,
      effective: effective,
      nextRefreshAt: next_refresh_at(refresh_interval_ms)
    })
  end

  defp effective_status(offline, lease) do
    cond do
      offline.valid == true and lease.status == "not_configured" ->
        %{valid: true, reason: nil, message: nil}

      offline.valid == true and lease.valid == true ->
        effective_valid_status(lease)

      offline.valid == true and is_map(lease.error) ->
        %{valid: false, reason: lease.error.reason, message: lease.error.message}

      is_map(offline.error) ->
        %{valid: false, reason: offline.error.reason, message: offline.error.message}

      true ->
        %{valid: false, reason: "license_invalid", message: "license is invalid"}
    end
  end

  defp effective_valid_status(%{status: "grace"} = lease) do
    message =
      case lease.error do
        %{message: message} when is_binary(message) -> message
        _other -> "license lease grace period is active"
      end

    %{valid: true, reason: "lease_grace", message: message}
  end

  defp effective_valid_status(_lease), do: %{valid: true, reason: nil, message: nil}

  defp status_name(offline, _lease, %{valid: false}) do
    cond do
      offline.status in ["missing", "not_required"] -> offline.status
      true -> "invalid"
    end
  end

  defp status_name(offline, _lease, %{valid: true}), do: offline.status

  defp top_level_error(%{valid: false, reason: reason, message: message}) do
    %{reason: reason, message: message}
  end

  defp top_level_error(_effective), do: nil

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

  defp maybe_apply_blocked_runtime(state, status) do
    if blocked_transition?(state.status, status) do
      start_blocked_runtime_task(state.blocked_runtime, status)
    end

    state
  end

  defp blocked_transition?(old_status, new_status) do
    effective_valid?(old_status) != false and effective_valid?(new_status) == false
  end

  defp effective_valid?(%{effective: %{valid: valid}}), do: valid
  defp effective_valid?(%{valid: valid}), do: valid
  defp effective_valid?(_status), do: nil

  defp start_blocked_runtime_task(nil, _status), do: :ok

  defp start_blocked_runtime_task(blocked_runtime, status) do
    _ =
      Task.start(fn ->
        invoke_blocked_runtime(blocked_runtime, status)
      end)

    :ok
  end

  defp invoke_blocked_runtime(blocked_runtime, status) when is_function(blocked_runtime, 1) do
    blocked_runtime.(status)
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp invoke_blocked_runtime({module, function, extra_args}, status)
       when is_atom(module) and is_atom(function) and is_list(extra_args) do
    apply(module, function, [status | extra_args])
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp invoke_blocked_runtime(_blocked_runtime, _status), do: :ok

  defp default_blocked_runtime(__MODULE__) do
    {SesameDvr.LicenseBlockedRuntime, :apply, []}
  end

  defp default_blocked_runtime(_name), do: nil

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

  defp license_features(current) do
    lease_value_or_offline(current, :features, get_in(current, [:license, :features]))
  end

  defp license_limits(current) do
    lease_value_or_offline(current, :limits, get_in(current, [:license, :limits]))
  end

  defp inherited_lease_opts(lease_opts, status_opts, offline) do
    license = offline.license || %{}

    lease_opts
    |> put_if_missing(:fingerprint, Map.get(offline, :fingerprint))
    |> put_if_missing(:license_id, Map.get(license, :licenseId))
    |> put_if_missing(:key_id, Map.get(license, :keyId))
    |> put_if_missing(:now, Keyword.get(status_opts, :now))
    |> put_if_missing(:version_info, Keyword.get(status_opts, :version_info))
    |> put_if_missing(:public_keys, Keyword.get(status_opts, :public_keys))
    |> put_if_missing(:public_key, Keyword.get(status_opts, :public_key))
  end

  defp put_if_missing(opts, _key, nil), do: opts

  defp put_if_missing(opts, key, value) do
    if Keyword.has_key?(opts, key), do: opts, else: Keyword.put(opts, key, value)
  end

  defp lease_value_or_offline(current, key, offline_value) do
    if lease_active_for_capabilities?(current) do
      case get_in(current, [:lease, :lease, key]) do
        nil -> offline_value
        value -> value
      end
    else
      offline_value
    end
  end

  defp lease_active_for_capabilities?(current) do
    get_in(current, [:lease, :valid]) == true and
      get_in(current, [:lease, :status]) in ["valid", "grace"]
  end

  defp require_parsed_limit_available(limit, used) do
    case Integer.parse(String.trim(limit)) do
      {limit, ""} when used >= limit -> {:error, :max_streams_exceeded}
      {_limit, ""} -> :ok
      _other -> :ok
    end
  end

  defp any_feature_allowed?(_current_features, []), do: :ok
  defp any_feature_allowed?(nil, _features), do: :ok
  defp any_feature_allowed?([], _features), do: :ok

  defp any_feature_allowed?(current_features, features) when is_list(current_features) do
    if Enum.any?(features, &(&1 in current_features)) do
      :ok
    else
      disabled_features_error(features)
    end
  end

  defp any_feature_allowed?(current_features, features) when is_map(current_features) do
    if Enum.any?(features, &feature_enabled?(current_features, &1)) do
      :ok
    else
      disabled_features_error(features)
    end
  end

  defp any_feature_allowed?(_current_features, features), do: disabled_features_error(features)

  defp disabled_features_error([feature]), do: {:error, {:feature_disabled, feature}}
  defp disabled_features_error(features), do: {:error, {:feature_disabled, features}}

  defp feature_enabled?(features, feature) do
    case Map.get(features, feature) do
      value when value in [true, "true", "1", 1] -> true
      _other -> false
    end
  end
end
