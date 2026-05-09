defmodule SesameDvr.LicenseLease do
  @moduledoc false

  alias SesameDvr.HostFingerprint
  alias SesameDvr.License
  alias SesameDvr.Version

  @schema "sesame-dvr-license-lease-v1"
  @default_lease_path "/var/lib/sesame-dvr/license-lease.json"
  @default_grace_period_seconds 86_400

  def schema, do: @schema

  def required? do
    case env_bool("SESAME_DVR_LICENSE_LEASE_REQUIRED") do
      nil -> Application.get_env(:sesame_dvr, :license_lease_required, false)
      value -> value
    end
  end

  def lease_path do
    env_value("SESAME_DVR_LICENSE_LEASE_PATH") ||
      Application.get_env(:sesame_dvr, :license_lease_path) ||
      @default_lease_path
  end

  def grace_period_seconds do
    case env_value("SESAME_DVR_LICENSE_LEASE_GRACE_SECONDS") do
      nil ->
        Application.get_env(
          :sesame_dvr,
          :license_lease_grace_period_seconds,
          @default_grace_period_seconds
        )

      value ->
        case Integer.parse(String.trim(value)) do
          {seconds, ""} when seconds >= 0 -> seconds
          _other -> @default_grace_period_seconds
        end
    end
  end

  def verify_file(path, opts \\ []) do
    with {:ok, raw} <- File.read(path),
         {:ok, document} <- decode_lease_json(raw),
         {:ok, public_keys} <- status_public_keys(opts) do
      verify_document(document, public_keys, opts)
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def verify_document(document, public_key, opts \\ []) do
    fingerprint = Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0)
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)

    with {:ok, payload, encoded_signature} <- decode_lease_document(document),
         {:ok, signature} <- decode_signature(encoded_signature),
         :ok <- License.verify_payload_signature(payload, signature, public_key, now),
         :ok <- verify_payload(payload, fingerprint, now, version_info, opts) do
      {:ok, %{payload: payload, fingerprint: fingerprint}}
    end
  end

  def status(opts \\ []) do
    path = Keyword.get(opts, :path) || lease_path()
    required? = Keyword.get_lazy(opts, :required, &required?/0)
    fingerprint = Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0)
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)
    grace_seconds = Keyword.get_lazy(opts, :grace_period_seconds, &grace_period_seconds/0)

    base = %{
      status: "unknown",
      valid: false,
      required: required?,
      configured: File.exists?(path),
      path: path,
      checkedAt: DateTime.to_iso8601(now),
      fingerprint: fingerprint,
      validUntil: nil,
      expiresAt: nil,
      graceUntil: nil,
      lease: nil,
      error: nil
    }

    cond do
      not base.configured and required? ->
        put_status_error(base, "missing", :missing_lease)

      not base.configured ->
        %{base | status: "not_configured", valid: nil}

      true ->
        status_from_file(base, path, fingerprint, now, version_info, grace_seconds, opts)
    end
  end

  def format_error({:file_read_failed, reason}), do: "cannot read lease file: #{reason}"
  def format_error({:invalid_lease_json, _message}), do: "invalid lease JSON"
  def format_error(:invalid_lease_document), do: "invalid lease document"
  def format_error(:invalid_signature), do: "invalid lease signature"
  def format_error({:invalid_signature_encoding, _reason}), do: "invalid lease signature encoding"
  def format_error(:invalid_lease_schema), do: "invalid lease schema"
  def format_error(:missing_lease), do: "lease file is missing"
  def format_error(:missing_license_id), do: "lease has no license id"
  def format_error(:license_id_mismatch), do: "lease does not match offline license id"
  def format_error(:missing_key_id), do: "lease has no key id"
  def format_error(:key_id_mismatch), do: "lease does not match offline license key id"
  def format_error(:missing_fingerprint), do: "lease has no fingerprint"
  def format_error(:fingerprint_mismatch), do: "host fingerprint does not match lease"
  def format_error(:missing_valid_until), do: "lease has no validUntil"
  def format_error({:invalid_valid_until, _reason}), do: "invalid lease validUntil"
  def format_error(:lease_expired), do: "license lease expired"
  def format_error(:lease_grace), do: "license lease expired, grace period is active"
  def format_error(:missing_build_channel), do: "lease has no build channel"
  def format_error(:empty_public_keyring), do: License.format_error(:empty_public_keyring)
  def format_error(:invalid_public_keyring), do: License.format_error(:invalid_public_keyring)

  def format_error({:invalid_public_keyring, reason}),
    do: License.format_error({:invalid_public_keyring, reason})

  def format_error({:unknown_license_key_id, key_id}),
    do: License.format_error({:unknown_license_key_id, key_id})

  def format_error({:license_key_revoked, key_id}),
    do: License.format_error({:license_key_revoked, key_id})

  def format_error({:missing_runtime_metadata, field}) do
    "runtime metadata is missing #{field}"
  end

  def format_error({:lease_constraint_mismatch, field}) do
    "lease does not allow this artifact #{field}"
  end

  def format_error(reason), do: inspect(reason)

  defp status_from_file(base, path, fingerprint, now, version_info, grace_seconds, opts) do
    with {:ok, raw} <- read_lease_file(path),
         {:ok, document} <- decode_lease_json(raw),
         {:ok, payload, encoded_signature} <- decode_lease_document(document),
         {:ok, signature} <- decode_signature(encoded_signature),
         {:ok, public_keys} <- status_public_keys(opts) do
      case License.verify_payload_signature(payload, signature, public_keys, now) do
        :ok ->
          summarize_verified_status(
            base,
            payload,
            fingerprint,
            now,
            version_info,
            grace_seconds,
            opts
          )

        {:error, reason} ->
          base
          |> Map.put(:lease, %{trusted: false})
          |> put_status_error("invalid", reason)
      end
    else
      {:error, reason} -> put_status_error(base, "invalid", reason)
    end
  end

  defp summarize_verified_status(
         base,
         payload,
         fingerprint,
         now,
         version_info,
         grace_seconds,
         opts
       ) do
    lease = lease_status_summary(payload, fingerprint, opts, version_info)

    with :ok <- verify_schema(payload),
         :ok <- verify_license_id(payload, Keyword.get(opts, :license_id)),
         :ok <- verify_key_id(payload, Keyword.get(opts, :key_id)),
         :ok <- verify_fingerprint(payload, fingerprint),
         :ok <- verify_build_channel(payload, version_info) do
      case lease_time_status(payload, now, grace_seconds) do
        {:ok, :valid, valid_until, grace_until} ->
          %{
            base
            | status: "valid",
              valid: true,
              validUntil: DateTime.to_iso8601(valid_until),
              expiresAt: DateTime.to_iso8601(valid_until),
              graceUntil: DateTime.to_iso8601(grace_until),
              lease: lease
          }

        {:ok, :grace, valid_until, grace_until} ->
          %{
            base
            | status: "grace",
              valid: true,
              validUntil: DateTime.to_iso8601(valid_until),
              expiresAt: DateTime.to_iso8601(valid_until),
              graceUntil: DateTime.to_iso8601(grace_until),
              lease: lease,
              error: %{reason: "lease_grace", message: format_error(:lease_grace)}
          }

        {:error, reason} ->
          base
          |> Map.put(:lease, lease)
          |> put_status_error("invalid", reason)
      end
    else
      {:error, reason} ->
        base
        |> Map.put(:lease, lease)
        |> put_status_error("invalid", reason)
    end
  end

  defp verify_payload(payload, fingerprint, now, version_info, opts) do
    with :ok <- verify_schema(payload),
         :ok <- verify_license_id(payload, Keyword.get(opts, :license_id)),
         :ok <- verify_key_id(payload, Keyword.get(opts, :key_id)),
         :ok <- verify_fingerprint(payload, fingerprint),
         :ok <- verify_build_channel(payload, version_info),
         {:ok, :valid, _valid_until, _grace_until} <- lease_time_status(payload, now, 0) do
      :ok
    else
      {:ok, :grace, _valid_until, _grace_until} -> {:error, :lease_expired}
      {:error, reason} -> {:error, reason}
    end
  end

  defp read_lease_file(path) do
    case File.read(path) do
      {:ok, raw} -> {:ok, raw}
      {:error, reason} -> {:error, {:file_read_failed, reason}}
    end
  end

  defp decode_lease_json(raw) do
    case Jason.decode(raw) do
      {:ok, document} -> {:ok, document}
      {:error, error} -> {:error, {:invalid_lease_json, Exception.message(error)}}
    end
  end

  defp decode_lease_document(%{"payload" => payload, "signature" => signature})
       when is_map(payload) and is_binary(signature) do
    {:ok, payload, signature}
  end

  defp decode_lease_document(_document), do: {:error, :invalid_lease_document}

  defp status_public_keys(opts) do
    cond do
      Keyword.has_key?(opts, :public_keys) ->
        opts
        |> Keyword.fetch!(:public_keys)
        |> unwrap_ok()
        |> License.decode_public_keyring()

      Keyword.has_key?(opts, :public_key) ->
        opts
        |> Keyword.fetch!(:public_key)
        |> unwrap_ok()
        |> License.decode_public_keyring()

      true ->
        License.public_keys()
    end
  end

  defp unwrap_ok({:ok, value}), do: value
  defp unwrap_ok(value), do: value

  defp decode_signature(signature) do
    case Base.url_decode64(signature, padding: false) do
      {:ok, decoded} ->
        {:ok, decoded}

      :error ->
        case Base.decode64(signature) do
          {:ok, decoded} -> {:ok, decoded}
          :error -> {:error, {:invalid_signature_encoding, :invalid_base64}}
        end
    end
  end

  defp verify_schema(%{"schema" => @schema}), do: :ok
  defp verify_schema(_payload), do: {:error, :invalid_lease_schema}

  defp verify_license_id(payload, expected_license_id) do
    license_id = string_value(payload, "licenseId")

    cond do
      is_nil(license_id) -> {:error, :missing_license_id}
      is_nil(expected_license_id) -> :ok
      license_id == expected_license_id -> :ok
      true -> {:error, :license_id_mismatch}
    end
  end

  defp verify_key_id(payload, expected_key_id) do
    key_id = string_value(payload, "keyId")

    cond do
      is_nil(key_id) -> {:error, :missing_key_id}
      is_nil(expected_key_id) -> :ok
      key_id == expected_key_id -> :ok
      true -> {:error, :key_id_mismatch}
    end
  end

  defp verify_fingerprint(payload, expected_fingerprint) do
    fingerprint = string_value(payload, "fingerprint")

    cond do
      is_nil(fingerprint) -> {:error, :missing_fingerprint}
      fingerprint == expected_fingerprint -> :ok
      true -> {:error, :fingerprint_mismatch}
    end
  end

  defp verify_build_channel(payload, :skip) do
    if is_nil(string_value(payload, "buildChannel")) do
      {:error, :missing_build_channel}
    else
      :ok
    end
  end

  defp verify_build_channel(payload, version_info) do
    build_channel = string_value(payload, "buildChannel")
    runtime_channel = version_value(version_info, :channel)

    cond do
      is_nil(build_channel) -> {:error, :missing_build_channel}
      is_nil(runtime_channel) -> {:error, {:missing_runtime_metadata, "channel"}}
      build_channel == runtime_channel -> :ok
      true -> {:error, {:lease_constraint_mismatch, "channel"}}
    end
  end

  defp lease_time_status(payload, now, grace_seconds) do
    with {:ok, valid_until} <- valid_until(payload) do
      grace_until = DateTime.add(valid_until, max(grace_seconds, 0), :second)

      cond do
        DateTime.compare(now, valid_until) != :gt ->
          {:ok, :valid, valid_until, grace_until}

        DateTime.compare(now, grace_until) != :gt ->
          {:ok, :grace, valid_until, grace_until}

        true ->
          {:error, :lease_expired}
      end
    end
  end

  defp valid_until(payload) do
    case string_value(payload, "validUntil") do
      nil ->
        {:error, :missing_valid_until}

      value ->
        case DateTime.from_iso8601(value) do
          {:ok, datetime, _offset} -> {:ok, datetime}
          {:error, reason} -> {:error, {:invalid_valid_until, reason}}
        end
    end
  end

  defp lease_status_summary(payload, fingerprint, opts, version_info) do
    expected_license_id = Keyword.get(opts, :license_id)
    expected_key_id = Keyword.get(opts, :key_id)

    %{
      trusted: true,
      schema: Map.get(payload, "schema"),
      licenseId: Map.get(payload, "licenseId"),
      activationId: Map.get(payload, "activationId"),
      fingerprint: Map.get(payload, "fingerprint"),
      fingerprintMatched: Map.get(payload, "fingerprint") == fingerprint,
      licenseIdMatched:
        is_nil(expected_license_id) or Map.get(payload, "licenseId") == expected_license_id,
      keyId: Map.get(payload, "keyId"),
      keyIdMatched: is_nil(expected_key_id) or Map.get(payload, "keyId") == expected_key_id,
      issuedAt: Map.get(payload, "issuedAt"),
      validUntil: Map.get(payload, "validUntil"),
      buildChannel: Map.get(payload, "buildChannel"),
      buildChannelMatched: build_channel_matched(payload, version_info),
      features: Map.get(payload, "features"),
      limits: Map.get(payload, "limits"),
      artifact: Map.get(payload, "artifact")
    }
  end

  defp build_channel_matched(_payload, :skip), do: nil

  defp build_channel_matched(payload, version_info) do
    build_channel = Map.get(payload, "buildChannel")
    runtime_channel = version_value(version_info, :channel)

    cond do
      is_nil(build_channel) or is_nil(runtime_channel) -> nil
      true -> build_channel == runtime_channel
    end
  end

  defp put_status_error(status, status_name, reason) do
    %{
      status
      | status: status_name,
        valid: false,
        error: %{reason: reason_code(reason), message: format_error(reason)}
    }
  end

  defp reason_code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_code({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_code(reason), do: inspect(reason)

  defp version_value(nil, _key), do: nil

  defp version_value(%{} = version_info, key) do
    Map.get(version_info, key) || Map.get(version_info, Atom.to_string(key))
  end

  defp string_value(map, key) do
    case Map.get(map, key) do
      value when is_binary(value) ->
        value
        |> String.trim()
        |> case do
          "" -> nil
          value -> value
        end

      _other ->
        nil
    end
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
