defmodule SesameDvr.LicenseGuard do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.License
  alias SesameDvr.LicenseLease
  alias SesameDvr.LicenseRenewal
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Version

  @default_refresh_interval_ms 60_000
  @renew_call_timeout_ms 60_000
  @fast_reads Application.compile_env(:sesame_dvr, :license_guard_fast_reads, true)
  @status_cache_key {__MODULE__, :status}
  @required_anchor_functions [
    "anchorCapabilities",
    "anchorChallengeResponse",
    "anchorInit",
    "codecSamplePlan",
    "hlsPlaylistFinalize",
    "ingestTimestampPlan",
    "segmentIndexNormalizeEntriesBatch",
    "segmentIndexRangeBatchBoundary",
    "segmentIndexRangeBoundary"
  ]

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
      pid -> cached_status(server) || GenServer.call(pid, :status)
    end
  end

  def refresh(server \\ __MODULE__) do
    case resolve_server(server) do
      nil -> build_status([])
      pid -> GenServer.call(pid, :refresh)
    end
  end

  def renew_lease(server \\ __MODULE__, timeout \\ @renew_call_timeout_ms) do
    case resolve_server(server) do
      nil -> LicenseRenewal.renew_now()
      pid -> GenServer.call(pid, :renew_lease, timeout)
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
      any_feature_allowed?(current, license_features(current), features)
    end
  end

  def limit(name, default \\ nil, server \\ __MODULE__) do
    current = status(server)
    limits = license_limits(current) || %{}
    Map.get(limits, to_string(name), Map.get(limits, name, default))
  end

  def retention_days_limit(server \\ __MODULE__) do
    "retentionDays"
    |> limit(nil, server)
    |> normalize_retention_days_limit()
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
      anchor_opts: Keyword.get(opts, :anchor_opts, []),
      blocked_runtime: Keyword.get(opts, :blocked_runtime, default_blocked_runtime(name)),
      refresh_interval_ms: refresh_interval_ms(opts),
      name: name,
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
    publish_status_cache(state)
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

    status = Map.put(status, :anchor, load_anchor(state.anchor_opts))
    status = Map.put(status, :native, native_guard_status())

    state
    |> maybe_apply_blocked_runtime(status)
    |> maybe_apply_disabled_feature_runtime(status, "onvif")
    |> maybe_apply_disabled_feature_runtime(status, "dvr_failover")
    |> Map.put(:status, status)
    |> publish_status_cache()
  end

  defp fast_reads?, do: @fast_reads

  defp cached_status(__MODULE__) do
    if fast_reads?() do
      case :persistent_term.get(@status_cache_key, nil) do
        status when is_map(status) -> status
        _other -> nil
      end
    end
  end

  defp cached_status(_server), do: nil

  defp publish_status_cache(%{name: __MODULE__, status: status} = state) when is_map(status) do
    if fast_reads?(), do: :persistent_term.put(@status_cache_key, status)
    state
  end

  defp publish_status_cache(state), do: state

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

  defp load_anchor(opts) do
    state_dir = anchor_state_dir(opts)
    metadata_path = first_existing_path(anchor_metadata_candidates(opts, state_dir))
    anchor_path = first_existing_path(anchor_path_candidates(opts, state_dir))
    required = anchor_required?(opts)

    with {:ok, path} <- require_anchor_path(anchor_path, required),
         {:ok, metadata_path} <- require_anchor_metadata_path(metadata_path),
         {:ok, metadata} <- read_anchor_metadata(metadata_path),
         {:ok, status} <- load_anchor_path(path, metadata) do
      status
      |> Map.put(:configured, true)
      |> Map.put(:required, required)
      |> Map.put(:metadataPath, metadata_path)
      |> Map.put(:expectedSha256, anchor_metadata_string(metadata, "sha256"))
      |> Map.put(:expectedAnchorKeySha256, anchor_metadata_string(metadata, "anchorKeySha256"))
      |> Map.put(:expectedAbiVersion, anchor_metadata_abi(metadata))
      |> Map.put(
        :anchorId,
        anchor_metadata_string(metadata, "anchorId") || anchor_metadata_string(metadata, "id")
      )
      |> validate_required_anchor_functions(required)
    else
      {:missing, reason} ->
        _ = FFmpegIngest.anchor_clear()

        FFmpegIngest.anchor_status()
        |> Map.merge(%{
          configured: false,
          required: required,
          metadataPath: metadata_path,
          path: anchor_path,
          valid: false,
          reason: reason
        })

      {:error, reason} ->
        FFmpegIngest.anchor_status()
        |> Map.merge(%{
          configured: not is_nil(anchor_path),
          required: required,
          metadataPath: metadata_path,
          path: anchor_path,
          valid: false,
          reason: reason
        })
    end
  end

  defp require_anchor_path(nil, true), do: {:missing, "missing_anchor"}
  defp require_anchor_path(nil, false), do: {:missing, nil}
  defp require_anchor_path(path, _required), do: {:ok, path}

  defp require_anchor_metadata_path(nil), do: {:error, "missing_anchor_metadata"}
  defp require_anchor_metadata_path(path), do: {:ok, path}

  defp load_anchor_path(path, metadata) do
    expected_sha = anchor_metadata_string(metadata, "sha256")
    expected_key = anchor_metadata_string(metadata, "anchorKeySha256")
    expected_abi = anchor_metadata_abi(metadata)

    case load_or_refresh_anchor(path, expected_sha, expected_key) do
      {:ok, status} ->
        if expected_abi && to_string(status[:abiVersion]) != expected_abi do
          _ = FFmpegIngest.anchor_clear()
          {:error, "anchor_abi_mismatch"}
        else
          {:ok, status}
        end

      {:error, reason} ->
        {:error, normalize_anchor_reason(reason)}
    end
  end

  defp load_or_refresh_anchor(path, expected_sha, expected_key) do
    if loaded_anchor_matches?(FFmpegIngest.anchor_status(), path, expected_sha, expected_key) do
      case FFmpegIngest.anchor_refresh_handshake() do
        :ok -> {:ok, FFmpegIngest.anchor_status()}
        {:error, reason} -> {:error, reason}
      end
    else
      case FFmpegIngest.anchor_load(path, expected_sha, expected_key) do
        :ok -> {:ok, FFmpegIngest.anchor_status()}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp loaded_anchor_matches?(
         %{loaded: true, valid: true} = status,
         path,
         expected_sha,
         expected_key
       ) do
    status[:path] == path and
      blank_or_equal?(expected_sha, status[:sha256], true) and
      blank_or_equal?(expected_key, status[:anchorKeySha256], true)
  end

  defp loaded_anchor_matches?(_status, _path, _expected_sha, _expected_key), do: false

  defp blank_or_equal?(nil, _actual, _case_insensitive), do: true
  defp blank_or_equal?("", _actual, _case_insensitive), do: true

  defp blank_or_equal?(expected, actual, true) when is_binary(actual) do
    String.downcase(expected) == String.downcase(actual)
  end

  defp blank_or_equal?(expected, actual, _case_insensitive), do: expected == actual

  defp read_anchor_metadata(nil), do: {:ok, %{}}

  defp read_anchor_metadata(path) do
    with {:ok, body} <- File.read(path),
         {:ok, %{} = metadata} <- Jason.decode(body) do
      {:ok, metadata}
    else
      {:ok, _other} -> {:error, "invalid_anchor_metadata"}
      {:error, %Jason.DecodeError{}} -> {:error, "invalid_anchor_metadata_json"}
      {:error, reason} -> {:error, "anchor_metadata_read_failed:#{inspect(reason)}"}
    end
  end

  defp anchor_metadata_candidates(opts, state_dir) do
    [
      Keyword.get(opts, :metadata_path),
      env_value("SESAME_DVR_LICENSE_ANCHOR_METADATA_PATH"),
      env_value("SESAME_DVR_ANCHOR_METADATA_PATH"),
      Path.join(state_dir, "installed-anchor.json"),
      Path.join(state_dir, "current-anchor.json"),
      Path.join([state_dir, "anchors", "current.json"])
    ]
  end

  defp anchor_path_candidates(opts, state_dir) do
    [
      Keyword.get(opts, :path),
      env_value("SESAME_DVR_LICENSE_ANCHOR_PATH"),
      env_value("SESAME_DVR_ANCHOR_PATH"),
      Path.join(state_dir, "current_anchor.so"),
      Path.join(state_dir, "license_anchor.so")
    ]
  end

  defp anchor_state_dir(opts) do
    Keyword.get(opts, :state_dir) ||
      env_value("SESAME_DVR_STATE_DIR") ||
      SesameDvr.state_dir()
  end

  defp first_existing_path(paths) do
    Enum.find(paths, fn
      path when is_binary(path) and path != "" -> File.exists?(path)
      _other -> false
    end)
  end

  defp anchor_required?(opts) do
    Keyword.get(opts, :required) == true || version_anchor_required?()
  end

  defp version_anchor_required? do
    case Version.info()[:anchor] || Version.info()["anchor"] do
      %{required: true} -> true
      %{"required" => true} -> true
      _other -> false
    end
  rescue
    _error -> false
  end

  defp anchor_metadata_string(metadata, key) do
    case Map.get(metadata, key) do
      value when is_binary(value) and value != "" -> value
      _other -> nil
    end
  end

  defp anchor_metadata_abi(metadata) do
    metadata
    |> Map.get("abiVersion", Map.get(metadata, "anchorAbi", Map.get(metadata, "abi")))
    |> case do
      value when is_integer(value) and value > 0 -> Integer.to_string(value)
      value when is_binary(value) and value != "" -> value
      _other -> nil
    end
  end

  defp normalize_anchor_reason(reason) when is_binary(reason), do: reason
  defp normalize_anchor_reason(reason), do: inspect(reason)

  defp native_guard_status do
    license = FFmpegIngest.license_status()
    anchor = FFmpegIngest.anchor_status()

    capabilities =
      case FFmpegIngest.license_capabilities() do
        features when is_list(features) ->
          %{ok: true, features: features, reason: nil}

        {:error, reason} ->
          %{ok: false, features: [], reason: normalize_anchor_reason(reason)}
      end
      |> validate_native_anchor_capabilities(license, anchor)

    %{
      available: FFmpegIngest.license_api_available?(),
      license: license,
      capabilities: capabilities
    }
  end

  defp validate_required_anchor_functions(status, true) when is_map(status) do
    case missing_anchor_functions(status) do
      [] ->
        status

      missing ->
        status
        |> Map.put(:valid, false)
        |> Map.put(:reason, "anchor_missing_required_symbols:" <> Enum.join(missing, ","))
    end
  end

  defp validate_required_anchor_functions(status, _required), do: status

  defp validate_native_anchor_capabilities(capabilities, %{anchorRequired: true}, anchor)
       when is_map(capabilities) do
    case missing_anchor_functions(anchor) do
      [] ->
        capabilities

      missing ->
        %{
          capabilities
          | ok: false,
            reason: "anchor_missing_required_symbols:" <> Enum.join(missing, ",")
        }
    end
  end

  defp validate_native_anchor_capabilities(capabilities, _license, _anchor), do: capabilities

  defp missing_anchor_functions(%{} = status) do
    functions =
      case Map.get(status, :functions, Map.get(status, "functions")) do
        %{} = functions -> functions
        _other -> %{}
      end

    Enum.reject(@required_anchor_functions, &truthy_map_value?(functions, &1))
  end

  defp missing_anchor_functions(_status), do: @required_anchor_functions

  defp truthy_map_value?(map, key) do
    Map.get(map, key) == true or
      Map.get(map, String.to_atom(key)) == true
  end

  defp env_value(name) do
    case System.get_env(name) do
      value when is_binary(value) and value != "" -> value
      _other -> nil
    end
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

  defp maybe_apply_disabled_feature_runtime(state, status, feature) do
    if disabled_feature_transition?(state.status, status, feature) do
      start_disabled_feature_runtime_task(status, feature)
    end

    state
  end

  defp disabled_feature_transition?(old_status, new_status, feature) do
    feature_allowed_for_status?(old_status, feature) != false and
      feature_allowed_for_status?(new_status, feature) == false
  end

  defp feature_allowed_for_status?(nil, _feature), do: nil

  defp feature_allowed_for_status?(status, feature) when is_map(status) do
    with :ok <- require_valid_status(status),
         :ok <- any_feature_allowed?(status, license_features(status), [to_string(feature)]) do
      true
    else
      {:error, _reason} -> false
      _other -> false
    end
  end

  defp feature_allowed_for_status?(_status, _feature), do: nil

  defp start_disabled_feature_runtime_task(status, feature) do
    _ =
      Task.start(fn ->
        SesameDvr.LicenseBlockedRuntime.apply_disabled_feature(status, feature)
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

  defp normalize_retention_days_limit(value) do
    case RetentionDuration.parse(value) do
      {:ok, days} when is_number(days) and days >= 0 -> days
      _other -> nil
    end
  end

  defp any_feature_allowed?(_current, _current_features, []), do: :ok

  defp any_feature_allowed?(current, nil, features) do
    missing_features_result(current, features)
  end

  defp any_feature_allowed?(current, [], features) do
    missing_features_result(current, features)
  end

  defp any_feature_allowed?(_current, current_features, features)
       when is_list(current_features) do
    if Enum.any?(features, &(&1 in current_features)) do
      :ok
    else
      disabled_features_error(features)
    end
  end

  defp any_feature_allowed?(_current, current_features, features) when is_map(current_features) do
    if Enum.any?(features, &feature_enabled?(current_features, &1)) do
      :ok
    else
      disabled_features_error(features)
    end
  end

  defp any_feature_allowed?(_current, _current_features, features),
    do: disabled_features_error(features)

  defp missing_features_result(current, features) do
    if license_not_required?(current) do
      :ok
    else
      disabled_features_error(features)
    end
  end

  defp license_not_required?(current) do
    current[:status] == "not_required" or get_in(current, [:offline, :status]) == "not_required"
  end

  defp disabled_features_error([feature]), do: {:error, {:feature_disabled, feature}}
  defp disabled_features_error(features), do: {:error, {:feature_disabled, features}}

  defp feature_enabled?(features, feature) do
    case Map.get(features, feature) do
      value when value in [true, "true", "1", 1] -> true
      _other -> false
    end
  end
end
