defmodule SesameDvr.LicenseRenewal do
  @moduledoc false

  require Logger

  alias SesameDvr.License
  alias SesameDvr.LicenseLease
  alias SesameDvr.LicenseTelemetry
  alias SesameDvr.Version

  @default_min_interval_seconds 6 * 60 * 60
  @default_state_path "/var/lib/sesame-dvr/license-renewal.json"
  @default_timeout_ms 15_000

  def maybe_renew(status_opts \\ [], lease_opts \\ [], opts \\ []) do
    if enabled?(opts) do
      offline = License.status(status_opts)
      lease_opts = inherited_lease_opts(lease_opts, status_opts, offline)
      lease = LicenseLease.status(lease_opts)
      now = renewal_now(opts, status_opts)

      cond do
        not renewable_offline?(offline) ->
          {:ok, :offline_invalid}

        offline.valid != true ->
          renew_now(status_opts, lease_opts, opts)

        renewal_due?(lease, now, opts) ->
          renew_now(status_opts, lease_opts, opts)

        true ->
          {:ok, :throttled}
      end
    else
      {:ok, :not_configured}
    end
  end

  def renew_now(status_opts \\ [], lease_opts \\ [], opts \\ []) do
    with {:ok, urls} <- fetch_renewal_urls(opts),
         offline = License.status(status_opts),
         true <- renewable_offline?(offline) || {:error, :offline_license_invalid},
         license = offline.license || %{},
         {:ok, license_id} <- required_string(Map.get(license, :licenseId), :missing_license_id),
         {:ok, key_id} <- required_string(Map.get(license, :keyId), :missing_key_id),
         {:ok, fingerprint} <-
           required_string(Map.get(offline, :fingerprint), :missing_fingerprint),
         version_info <- renewal_version_info(opts, status_opts),
         {:ok, build_channel} <-
           required_string(version_value(version_info, :channel), :missing_build_channel),
         request <- renewal_request(license_id, fingerprint, build_channel, version_info, opts),
         now <- renewal_now(opts, status_opts),
         {:ok, public_key} <- renewal_public_key(opts, status_opts),
         license_path <- Keyword.get(status_opts, :path) || License.license_path(),
         replacement_required? <- offline.valid != true,
         {:ok, state} <-
           renew_against_urls(
             urls,
             request,
             public_key,
             fingerprint,
             license_id,
             key_id,
             version_info,
             now,
             lease_path(lease_opts, opts),
             license_path,
             replacement_required?,
             opts
           ) do
      Logger.info(
        "Sesame DVR license lease renewed: license_id=#{license_id} url=#{state["url"]}"
      )

      {:ok, state}
    else
      {:error, {:renewal_attempt_failed, url, reason}} ->
        now = renewal_now(opts, status_opts)
        _ = write_error_state(url, reason, now, opts)
        Logger.warning("Sesame DVR license lease renewal failed: #{inspect(reason)}")
        {:error, reason}

      {:error, reason} ->
        now = renewal_now(opts, status_opts)
        url = renewal_url(opts)
        _ = write_error_state(url, reason, now, opts)
        Logger.warning("Sesame DVR license lease renewal failed: #{inspect(reason)}")
        {:error, reason}

      false ->
        {:error, :offline_license_invalid}
    end
  end

  def status(opts \\ []) do
    path = renewal_state_path(opts)
    now = DateTime.utc_now()

    base = %{
      enabled: enabled?(opts),
      url: renewal_url(opts),
      urls: renewal_urls(opts),
      path: path,
      configured: File.exists?(path),
      checkedAt: DateTime.to_iso8601(now),
      status: "not_configured",
      lastAttemptAt: nil,
      lastSuccessAt: nil,
      nextAttemptAt: nil,
      leaseValidUntil: nil,
      renewalIntervalSeconds: nil,
      failureCount: 0,
      lastErrorAt: nil,
      lastError: nil
    }

    with true <- base.configured,
         {:ok, raw} <- File.read(path),
         {:ok, doc} <- Jason.decode(raw) do
      %{
        base
        | status: Map.get(doc, "status") || "unknown",
          lastAttemptAt: Map.get(doc, "lastAttemptAt"),
          lastSuccessAt: Map.get(doc, "lastSuccessAt"),
          nextAttemptAt: Map.get(doc, "nextAttemptAt"),
          leaseValidUntil: Map.get(doc, "leaseValidUntil"),
          renewalIntervalSeconds: Map.get(doc, "renewalIntervalSeconds"),
          failureCount: parse_integer(Map.get(doc, "failureCount")) || 0,
          lastErrorAt: Map.get(doc, "lastErrorAt"),
          lastError: Map.get(doc, "lastError")
      }
    else
      false -> base
      _other -> %{base | status: "invalid_state"}
    end
  end

  defp renewable_offline?(%{valid: true}), do: true

  defp renewable_offline?(%{
         license: %{trusted: true, fingerprintMatched: true} = license,
         error: %{reason: "expired"}
       }) do
    Map.get(license, :artifactMatched) != false
  end

  defp renewable_offline?(_offline), do: false

  defp renewal_request(license_id, fingerprint, build_channel, version_info, opts) do
    request = %{
      "licenseId" => license_id,
      "fingerprint" => fingerprint,
      "buildChannel" => build_channel,
      "version" => version_info
    }

    case version_value(version_info, :buildId) do
      nil -> request
      build_id -> Map.put(request, "buildId", build_id)
    end
    |> maybe_put_telemetry(opts, version_info)
  end

  defp maybe_put_telemetry(request, opts, version_info) do
    cond do
      Keyword.get(opts, :include_telemetry, true) == false ->
        request

      Keyword.has_key?(opts, :telemetry_payload) ->
        put_telemetry(request, Keyword.get(opts, :telemetry_payload))

      true ->
        put_telemetry(request, LicenseTelemetry.snapshot(version_info: version_info))
    end
  end

  defp put_telemetry(request, telemetry) when is_map(telemetry) do
    Map.put(request, "telemetry", telemetry)
  end

  defp put_telemetry(request, _telemetry), do: request

  defp renewal_due?(lease, now, opts) do
    state = read_state(opts)
    interval = renewal_interval_seconds(opts, state)

    case last_renewal_reference(lease, state) do
      nil ->
        true

      last_at ->
        DateTime.compare(now, DateTime.add(last_at, interval, :second)) != :lt
    end
  end

  defp last_renewal_reference(lease, state) do
    parse_datetime(Map.get(state, "lastAttemptAt")) ||
      parse_datetime(Map.get(state, "lastSuccessAt")) ||
      parse_datetime(get_in(lease, [:lease, :issuedAt]))
  end

  defp post_json(url, request, opts) do
    case Keyword.get(opts, :http_client) do
      client when is_function(client, 3) ->
        client.(url, request, opts)

      client when is_function(client, 2) ->
        client.(url, request)

      _other ->
        httpc_post_json(url, request, opts)
    end
  end

  defp renew_against_urls(
         urls,
         request,
         public_key,
         fingerprint,
         license_id,
         key_id,
         version_info,
         now,
         lease_path,
         license_path,
         replacement_required?,
         opts
       ) do
    do_renew_against_urls(
      urls,
      nil,
      request,
      public_key,
      fingerprint,
      license_id,
      key_id,
      version_info,
      now,
      lease_path,
      license_path,
      replacement_required?,
      opts
    )
  end

  defp do_renew_against_urls(
         [],
         last_error,
         _request,
         _public_key,
         _fingerprint,
         _license_id,
         _key_id,
         _version_info,
         _now,
         _lease_path,
         _license_path,
         _replacement_required?,
         _opts
       ) do
    {:error, last_error || :renewal_url_not_configured}
  end

  defp do_renew_against_urls(
         [url | remaining],
         _last_error,
         request,
         public_key,
         fingerprint,
         license_id,
         key_id,
         version_info,
         now,
         lease_path,
         license_path,
         replacement_required?,
         opts
       ) do
    result =
      with :ok <- write_attempt_state(url, now, opts),
           {:ok, response} <- post_json(url, request, opts),
           {:ok, lease_document} <- response_lease(response),
           {:ok, _verified} <-
             LicenseLease.verify_document(
               lease_document,
               public_key,
               fingerprint: fingerprint,
               license_id: license_id,
               key_id: key_id,
               now: now,
               version_info: version_info
             ),
           :ok <-
             maybe_install_replacement_license(
               response,
               public_key,
               fingerprint,
               license_id,
               key_id,
               version_info,
               now,
               license_path,
               replacement_required?
             ),
           :ok <- write_lease_document(lease_path, lease_document),
           {:ok, state} <- write_success_state(url, response, lease_document, now, opts) do
        {:ok, state}
      end

    case result do
      {:ok, state} ->
        {:ok, state}

      {:error, reason} ->
        if remaining != [] and retryable_renewal_error?(reason) do
          Logger.warning(
            "Sesame DVR license lease renewal failed on #{url}, trying next URL: #{inspect(reason)}"
          )

          do_renew_against_urls(
            remaining,
            reason,
            request,
            public_key,
            fingerprint,
            license_id,
            key_id,
            version_info,
            now,
            lease_path,
            license_path,
            replacement_required?,
            opts
          )
        else
          {:error, {:renewal_attempt_failed, url, reason}}
        end
    end
  end

  defp httpc_post_json(url, request, opts) do
    with :ok <- ensure_http_started() do
      body = Jason.encode!(request)
      timeout = Keyword.get(opts, :timeout_ms, @default_timeout_ms)

      http_options =
        [
          timeout: timeout,
          connect_timeout: timeout,
          autoredirect: false
        ] ++ ssl_options(url)

      request = {
        String.to_charlist(url),
        [{~c"Accept", ~c"application/json"}],
        ~c"application/json",
        body
      }

      case :httpc.request(:post, request, http_options, body_format: :binary) do
        {:ok, {{_version, status, _reason}, _headers, response_body}}
        when status in 200..299 ->
          decode_response(response_body)

        {:ok, {{_version, status, _reason}, _headers, response_body}} ->
          {:error, {:http_status, status, response_error(response_body)}}

        {:error, reason} ->
          {:error, {:http_error, reason}}
      end
    end
  end

  defp ensure_http_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, _app}} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp ssl_options("https://" <> _rest) do
    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4,
        customize_hostname_check: [
          match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
        ]
      ]
    ]
  rescue
    _error -> [ssl: [verify: :verify_none]]
  end

  defp ssl_options(_url), do: []

  defp decode_response(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = decoded} -> {:ok, decoded}
      {:ok, _other} -> {:error, :invalid_response}
      {:error, error} -> {:error, {:invalid_response_json, Exception.message(error)}}
    end
  end

  defp response_error(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = decoded} -> decoded
      _other -> String.slice(body, 0, 500)
    end
  end

  defp response_lease(%{"lease" => %{} = lease}), do: {:ok, lease}
  defp response_lease(%{"licenseLease" => %{} = lease}), do: {:ok, lease}
  defp response_lease(_response), do: {:error, :missing_lease}

  defp maybe_install_replacement_license(
         response,
         public_key,
         fingerprint,
         license_id,
         key_id,
         version_info,
         now,
         license_path,
         replacement_required?
       ) do
    case response_replacement_license(response) do
      {:ok, document} ->
        install_replacement_license(
          document,
          public_key,
          fingerprint,
          license_id,
          key_id,
          version_info,
          now,
          license_path
        )

      :none when replacement_required? ->
        {:error, :missing_replacement_license}

      :none ->
        :ok
    end
  end

  defp response_replacement_license(%{"replacementLicense" => %{} = license}), do: {:ok, license}
  defp response_replacement_license(%{"license" => %{} = license}), do: {:ok, license}
  defp response_replacement_license(_response), do: :none

  defp install_replacement_license(
         document,
         public_key,
         fingerprint,
         license_id,
         key_id,
         version_info,
         now,
         license_path
       ) do
    with {:ok, %{payload: payload}} <-
           License.verify_document(document, public_key, fingerprint, now, version_info),
         :ok <- verify_replacement_license_identity(payload, license_id, key_id),
         :ok <- write_license_document_if_changed(license_path, document) do
      :ok
    end
  end

  defp verify_replacement_license_identity(payload, license_id, key_id) do
    cond do
      Map.get(payload, "licenseId") != license_id ->
        {:error, :replacement_license_id_mismatch}

      Map.get(payload, "keyId") != key_id ->
        {:error, :replacement_key_id_mismatch}

      true ->
        :ok
    end
  end

  defp write_attempt_state(nil, _now, _opts), do: :ok

  defp write_attempt_state(url, now, opts) do
    state = read_state(opts)

    write_state(
      %{
        "status" => "attempting",
        "url" => url,
        "lastAttemptAt" => DateTime.to_iso8601(now),
        "lastSuccessAt" => Map.get(state, "lastSuccessAt"),
        "leaseValidUntil" => Map.get(state, "leaseValidUntil"),
        "nextAttemptAt" => next_attempt_at(now, opts, state),
        "renewalIntervalSeconds" => renewal_interval_seconds(opts, state),
        "failureCount" => parse_integer(Map.get(state, "failureCount")) || 0,
        "lastErrorAt" => Map.get(state, "lastErrorAt"),
        "lastError" => Map.get(state, "lastError")
      },
      opts
    )
  end

  defp write_success_state(url, response, lease_document, now, opts) do
    payload = Map.get(lease_document, "payload") || %{}

    state = %{
      "status" => "ok",
      "url" => url,
      "lastAttemptAt" => DateTime.to_iso8601(now),
      "lastSuccessAt" => DateTime.to_iso8601(now),
      "nextAttemptAt" => next_attempt_at(now, opts, response),
      "leaseValidUntil" => Map.get(payload, "validUntil"),
      "renewalIntervalSeconds" => renewal_interval_seconds(opts, response),
      "failureCount" => 0,
      "lastErrorAt" => nil,
      "lastError" => nil
    }

    with :ok <- write_state(state, opts), do: {:ok, state}
  end

  defp write_error_state(nil, _reason, _now, _opts), do: :ok

  defp write_error_state(url, reason, now, opts) do
    state = read_state(opts)
    failure_count = (parse_integer(Map.get(state, "failureCount")) || 0) + 1

    write_state(
      %{
        "status" => "error",
        "url" => url,
        "lastAttemptAt" => DateTime.to_iso8601(now),
        "lastSuccessAt" => Map.get(state, "lastSuccessAt"),
        "leaseValidUntil" => Map.get(state, "leaseValidUntil"),
        "nextAttemptAt" => next_attempt_at(now, opts, state),
        "renewalIntervalSeconds" => renewal_interval_seconds(opts, state),
        "failureCount" => failure_count,
        "lastErrorAt" => DateTime.to_iso8601(now),
        "lastError" => error_summary(reason)
      },
      opts
    )
  end

  defp error_summary({:http_status, status, detail}) do
    %{
      "reason" => "http_status",
      "message" => "license server returned HTTP #{status}",
      "httpStatus" => status,
      "detail" => error_detail(detail),
      "retryable" => retryable_http_status?(status)
    }
  end

  defp error_summary({:http_error, reason}) do
    %{
      "reason" => "http_error",
      "message" => "license server request failed: #{inspect(reason)}",
      "retryable" => true
    }
  end

  defp error_summary({:invalid_response_json, message}) do
    %{
      "reason" => "invalid_response_json",
      "message" => "license server returned invalid JSON: #{message}",
      "retryable" => true
    }
  end

  defp error_summary(:invalid_response) do
    %{
      "reason" => "invalid_response",
      "message" => "license server returned an invalid response",
      "retryable" => true
    }
  end

  defp error_summary(:missing_lease) do
    %{
      "reason" => "missing_lease",
      "message" => "license server response did not contain a lease",
      "retryable" => true
    }
  end

  defp error_summary(:missing_replacement_license) do
    %{
      "reason" => "missing_replacement_license",
      "message" => "license server response did not contain a replacement license",
      "retryable" => false
    }
  end

  defp error_summary(:replacement_license_id_mismatch) do
    %{
      "reason" => "replacement_license_id_mismatch",
      "message" => "license server returned a replacement license for another license id",
      "retryable" => false
    }
  end

  defp error_summary(:replacement_key_id_mismatch) do
    %{
      "reason" => "replacement_key_id_mismatch",
      "message" => "license server returned a replacement license signed with another key id",
      "retryable" => false
    }
  end

  defp error_summary(reason) when is_atom(reason) do
    %{
      "reason" => Atom.to_string(reason),
      "message" => inspect(reason),
      "retryable" => false
    }
  end

  defp error_summary(reason) do
    %{
      "reason" => "renewal_failed",
      "message" => inspect(reason),
      "retryable" => false
    }
  end

  defp error_detail(nil), do: nil

  defp error_detail(detail) when is_binary(detail) do
    String.slice(detail, 0, 500)
  end

  defp error_detail(%{} = detail) do
    detail
    |> Map.take(["error", "message", "code"])
    |> case do
      empty when empty == %{} -> inspect(detail)
      value -> value
    end
  end

  defp error_detail(detail), do: inspect(detail)

  defp retryable_http_status?(status) when is_integer(status) do
    status in [408, 425, 429] or status >= 500
  end

  defp retryable_http_status?(_status), do: true

  defp retryable_renewal_error?({:http_status, status, _detail}) do
    retryable_http_status?(status)
  end

  defp retryable_renewal_error?({:http_error, _reason}), do: true
  defp retryable_renewal_error?({:invalid_response_json, _message}), do: true
  defp retryable_renewal_error?(:invalid_response), do: true
  defp retryable_renewal_error?(:missing_lease), do: true
  defp retryable_renewal_error?(_reason), do: false

  defp write_state(state, opts) do
    state =
      state
      |> Map.put("schema", "sesame-dvr-license-renewal-state-v1")
      |> Map.put_new("generatedAt", DateTime.utc_now() |> DateTime.to_iso8601())

    write_json_atomic(renewal_state_path(opts), state)
  end

  defp write_lease_document(path, document), do: write_json_atomic(path, document)

  defp write_license_document_if_changed(path, document) do
    with {:ok, raw} <- File.read(path),
         {:ok, ^document} <- Jason.decode(raw) do
      :ok
    else
      _other -> write_json_atomic(path, document)
    end
  end

  defp write_json_atomic(path, value) do
    raw = Jason.encode!(value, pretty: true) <> "\n"
    dir = Path.dirname(path)
    tmp = Path.join(dir, ".#{Path.basename(path)}.#{System.unique_integer([:positive])}.tmp")

    with :ok <- File.mkdir_p(dir),
         :ok <- File.write(tmp, raw),
         :ok <- File.chmod(tmp, 0o640),
         :ok <- File.rename(tmp, path) do
      :ok
    else
      {:error, reason} ->
        _ = File.rm(tmp)
        {:error, {:write_failed, path, reason}}
    end
  end

  defp read_state(opts) do
    path = renewal_state_path(opts)

    with true <- File.exists?(path),
         {:ok, raw} <- File.read(path),
         {:ok, %{} = state} <- Jason.decode(raw) do
      state
    else
      _other -> %{}
    end
  end

  defp fetch_renewal_urls(opts) do
    case renewal_urls(opts) do
      [] -> {:error, :renewal_url_not_configured}
      urls -> {:ok, urls}
    end
  end

  defp enabled?(opts) do
    case env_bool("SESAME_DVR_LICENSE_LEASE_RENEW_ENABLED") do
      false ->
        false

      true ->
        renewal_urls(opts) != []

      nil ->
        Keyword.get(
          opts,
          :enabled,
          Application.get_env(:sesame_dvr, :license_lease_renew_enabled, true)
        ) && renewal_urls(opts) != []
    end
  end

  defp renewal_url(opts) do
    renewal_urls(opts) |> List.first()
  end

  defp renewal_urls(opts) do
    [
      Keyword.get(opts, :renew_urls),
      env_value("SESAME_DVR_LICENSE_LEASE_RENEW_URLS"),
      Application.get_env(:sesame_dvr, :license_lease_renew_urls),
      Keyword.get(opts, :renew_url),
      env_value("SESAME_DVR_LICENSE_LEASE_RENEW_URL"),
      Application.get_env(:sesame_dvr, :license_lease_renew_url),
      renewal_urls_from_server_urls(opts)
    ]
    |> Enum.reduce([], fn value, acc ->
      case acc do
        [] -> normalize_url_list(value)
        urls -> urls
      end
    end)
    |> dedupe_urls()
  end

  defp renewal_urls_from_server_urls(opts) do
    value =
      Keyword.get(opts, :server_urls) ||
        env_value("SESAME_DVR_LICENSE_SERVER_URLS") ||
        Application.get_env(:sesame_dvr, :license_server_urls) ||
        Keyword.get(opts, :server_url) ||
        env_value("SESAME_DVR_LICENSE_SERVER_URL") ||
        Application.get_env(:sesame_dvr, :license_server_url)

    value
    |> normalize_url_list()
    |> Enum.map(&(String.trim_trailing(&1, "/") <> "/v1/lease/renew"))
  end

  defp lease_path(lease_opts, opts) do
    Keyword.get(opts, :lease_path) ||
      Keyword.get(lease_opts, :path) ||
      LicenseLease.lease_path()
  end

  defp renewal_state_path(opts) do
    Keyword.get(opts, :state_path) ||
      env_value("SESAME_DVR_LICENSE_RENEWAL_STATE_PATH") ||
      Application.get_env(:sesame_dvr, :license_renewal_state_path) ||
      default_state_path()
  end

  defp default_state_path do
    case env_value("SESAME_DVR_STATE_DIR") do
      nil -> @default_state_path
      state_dir -> Path.join(state_dir, "license-renewal.json")
    end
  end

  defp min_interval_seconds(opts) do
    value =
      Keyword.get(opts, :min_interval_seconds) ||
        env_value("SESAME_DVR_LICENSE_LEASE_RENEW_MIN_INTERVAL_SECONDS") ||
        Application.get_env(
          :sesame_dvr,
          :license_lease_renew_min_interval_seconds,
          @default_min_interval_seconds
        )

    case parse_integer(value) do
      seconds when is_integer(seconds) and seconds >= 60 -> seconds
      _other -> @default_min_interval_seconds
    end
  end

  defp next_attempt_at(now, opts, response) do
    interval = renewal_interval_seconds(opts, response)
    DateTime.add(now, max(interval, 60), :second) |> DateTime.to_iso8601()
  end

  defp renewal_interval_seconds(opts, state_or_response) do
    case parse_integer(Map.get(state_or_response, "renewalIntervalSeconds")) do
      seconds when is_integer(seconds) and seconds >= 60 -> seconds
      _other -> min_interval_seconds(opts)
    end
  end

  defp renewal_now(opts, status_opts) do
    Keyword.get(opts, :now) || Keyword.get(status_opts, :now) || DateTime.utc_now()
  end

  defp renewal_version_info(opts, status_opts) do
    Keyword.get(opts, :version_info) || Keyword.get(status_opts, :version_info) || Version.info()
  end

  defp renewal_public_key(opts, status_opts) do
    case Keyword.get(opts, :public_keys) ||
           Keyword.get(status_opts, :public_keys) ||
           Keyword.get(opts, :public_key) ||
           Keyword.get(status_opts, :public_key) do
      nil -> License.public_key()
      {:ok, public_key} -> {:ok, public_key}
      public_key -> {:ok, public_key}
    end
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

  defp required_string(value, reason) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: {:error, reason}, else: {:ok, value}
  end

  defp required_string(_value, reason), do: {:error, reason}

  defp version_value(nil, _key), do: nil

  defp version_value(%{} = version_info, key) do
    Map.get(version_info, key) || Map.get(version_info, Atom.to_string(key))
  end

  defp parse_datetime(nil), do: nil
  defp parse_datetime(""), do: nil

  defp parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      {:error, _reason} -> nil
    end
  end

  defp parse_datetime(_value), do: nil

  defp parse_integer(value) when is_integer(value), do: value

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp parse_integer(_value), do: nil

  defp normalize_blank(nil), do: nil
  defp normalize_blank(""), do: nil

  defp normalize_blank(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp normalize_blank(value), do: value

  defp normalize_url_list(nil), do: []

  defp normalize_url_list(values) when is_list(values) do
    values
    |> Enum.flat_map(&normalize_url_list/1)
  end

  defp normalize_url_list(value) when is_binary(value) do
    value
    |> String.split(~r/[\s,;]+/, trim: true)
    |> Enum.map(&normalize_blank/1)
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_url_list(value) do
    case normalize_blank(value) do
      nil -> []
      url -> [url]
    end
  end

  defp dedupe_urls(urls) do
    Enum.reduce(urls, [], fn url, acc ->
      if url in acc, do: acc, else: acc ++ [url]
    end)
  end

  defp env_bool(name) do
    case env_value(name) do
      nil ->
        nil

      value ->
        case value |> String.trim() |> String.downcase() do
          "1" -> true
          "true" -> true
          "yes" -> true
          "on" -> true
          "0" -> false
          "false" -> false
          "no" -> false
          "off" -> false
          _other -> nil
        end
    end
  end

  defp env_value(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
