defmodule SesameDvr.License do
  @moduledoc false

  require Logger

  alias SesameDvr.CanonicalJSON
  alias SesameDvr.HostFingerprint
  alias SesameDvr.Version

  @default_license_path "/var/lib/sesame-dvr/license.json"
  @default_public_key_path Path.expand(
                             "../../priv/license/sesame-dvr-license-public.pem",
                             __DIR__
                           )
  @external_resource @default_public_key_path
  default_public_key_pem = File.read!(@default_public_key_path)

  @compiled_public_key_pem System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PEM") ||
                             (case System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PATH") do
                                nil -> default_public_key_pem
                                "" -> default_public_key_pem
                                path -> File.read!(path)
                              end)

  def check_startup! do
    path = license_path()

    cond do
      File.exists?(path) ->
        case verify_file(path) do
          {:ok, %{payload: payload, fingerprint: fingerprint}} ->
            Logger.info(
              "Sesame DVR license verified: #{license_label(payload)}; fingerprint=#{fingerprint}"
            )

            :ok

          {:error, reason} ->
            raise "Sesame DVR license check failed for #{path}: #{format_error(reason)}"
        end

      required?() ->
        raise "Sesame DVR license is required, but #{path} does not exist"

      true ->
        :ok
    end
  end

  def required?(opts \\ []) do
    version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)

    if protected_build?(version_info) do
      true
    else
      configured_required?()
    end
  end

  defp configured_required? do
    case env_bool("SESAME_DVR_LICENSE_REQUIRED") do
      nil -> Application.get_env(:sesame_dvr, :license_required, false)
      value -> value
    end
  end

  def license_path do
    env_value("SESAME_DVR_LICENSE_PATH") ||
      Application.get_env(:sesame_dvr, :license_path) ||
      default_license_path()
  end

  defp default_license_path, do: @default_license_path

  def compiled_public_key_pem, do: @compiled_public_key_pem

  def verify_file(path, opts \\ []) do
    with {:ok, raw} <- File.read(path),
         {:ok, document} <- Jason.decode(raw),
         {:ok, public_key} <- public_key(),
         fingerprint <- Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0),
         now <- Keyword.get_lazy(opts, :now, &DateTime.utc_now/0),
         version_info <- Keyword.get_lazy(opts, :version_info, &Version.info/0) do
      verify_document(document, public_key, fingerprint, now, version_info)
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def status(opts \\ []) do
    path = Keyword.get(opts, :path) || license_path()
    fingerprint = Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0)
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)
    required? = effective_required?(Keyword.fetch(opts, :required), version_info)

    base = %{
      status: "unknown",
      valid: false,
      required: required?,
      configured: File.exists?(path),
      path: path,
      checkedAt: DateTime.to_iso8601(now),
      fingerprint: fingerprint,
      license: nil,
      error: nil
    }

    cond do
      not base.configured and required? ->
        put_status_error(base, "missing", :missing_license)

      not base.configured ->
        %{base | status: "not_required", valid: true}

      true ->
        status_from_file(base, path, fingerprint, now, version_info, opts)
    end
  end

  def verify_document(
        document,
        public_key,
        fingerprint,
        now \\ DateTime.utc_now(),
        version_info \\ Version.info()
      )

  def verify_document(
        %{"payload" => payload, "signature" => signature},
        public_key,
        fingerprint,
        now,
        version_info
      )
      when is_map(payload) and is_binary(signature) and is_binary(fingerprint) do
    with {:ok, signature} <- decode_signature(signature),
         :ok <- verify_signature(payload, signature, public_key),
         :ok <- verify_time_window(payload, now),
         :ok <- verify_fingerprint(payload, fingerprint),
         :ok <- verify_artifact_constraints(payload, version_info) do
      {:ok, %{payload: payload, fingerprint: fingerprint}}
    end
  end

  def verify_document(_document, _public_key, _fingerprint, _now, _version_info) do
    {:error, :invalid_license_document}
  end

  def build_document(%{} = payload, private_key) do
    signature =
      payload
      |> CanonicalJSON.encode!()
      |> :public_key.sign(:sha256, private_key)
      |> Base.url_encode64(padding: false)

    %{
      "payload" => payload,
      "signature" => signature
    }
  end

  def public_key do
    decode_public_key(@compiled_public_key_pem)
  end

  def decode_public_key(pem) when is_binary(pem) do
    decode_pem(pem, [:RSAPublicKey, :SubjectPublicKeyInfo])
  end

  def decode_private_key(pem) when is_binary(pem) do
    decode_pem(pem, [:RSAPrivateKey, :PrivateKeyInfo])
  end

  def load_private_key(path) do
    with {:ok, pem} <- File.read(path) do
      decode_private_key(pem)
    end
  end

  def public_key_from_private(
        {:RSAPrivateKey, _version, modulus, public_exponent, _private_exponent, _prime1, _prime2,
         _exponent1, _exponent2, _coefficient, _other}
      ) do
    {:RSAPublicKey, modulus, public_exponent}
  end

  def public_key_from_private(_private_key), do: nil

  def format_error({:file_error, reason}), do: inspect(reason)
  def format_error({:file_read_failed, reason}), do: "cannot read license file: #{reason}"
  def format_error({:invalid_license_json, _message}), do: "invalid license JSON"
  def format_error({:invalid_signature_encoding, _reason}), do: "invalid signature encoding"
  def format_error(:invalid_signature), do: "invalid signature"
  def format_error(:expired), do: "license expired"
  def format_error(:not_yet_valid), do: "license is not valid yet"
  def format_error(:fingerprint_mismatch), do: "host fingerprint does not match license"
  def format_error(:missing_fingerprint), do: "license has no fingerprints"
  def format_error(:missing_license), do: "license file is missing"
  def format_error(:invalid_license_document), do: "invalid license document"
  def format_error({:missing_runtime_metadata, field}), do: "runtime metadata is missing #{field}"

  def format_error({:artifact_constraint_mismatch, field}) do
    "license does not allow this artifact #{field}"
  end

  def format_error(reason), do: inspect(reason)

  defp status_from_file(base, path, fingerprint, now, version_info, opts) do
    with {:ok, raw} <- read_license_file(path),
         {:ok, document} <- decode_license_json(raw),
         {:ok, payload, encoded_signature} <- decode_license_document(document),
         {:ok, signature} <- decode_signature(encoded_signature),
         {:ok, public_key} <- status_public_key(opts) do
      case verify_signature(payload, signature, public_key) do
        :ok ->
          summarize_verified_status(base, payload, fingerprint, now, version_info)

        {:error, reason} ->
          base
          |> Map.put(:license, %{trusted: false})
          |> put_status_error("invalid", reason)
      end
    else
      {:error, reason} -> put_status_error(base, "invalid", reason)
    end
  end

  defp summarize_verified_status(base, payload, fingerprint, now, version_info) do
    license = license_status_summary(payload, fingerprint, version_info)

    with :ok <- verify_time_window(payload, now),
         :ok <- verify_fingerprint(payload, fingerprint),
         :ok <- verify_artifact_constraints(payload, version_info) do
      %{base | status: "valid", valid: true, license: license}
    else
      {:error, reason} ->
        base
        |> Map.put(:license, license)
        |> put_status_error("invalid", reason)
    end
  end

  defp read_license_file(path) do
    case File.read(path) do
      {:ok, raw} -> {:ok, raw}
      {:error, reason} -> {:error, {:file_read_failed, reason}}
    end
  end

  defp decode_license_json(raw) do
    case Jason.decode(raw) do
      {:ok, document} -> {:ok, document}
      {:error, error} -> {:error, {:invalid_license_json, Exception.message(error)}}
    end
  end

  defp decode_license_document(%{"payload" => payload, "signature" => signature})
       when is_map(payload) and is_binary(signature) do
    {:ok, payload, signature}
  end

  defp decode_license_document(_document), do: {:error, :invalid_license_document}

  defp status_public_key(opts) do
    case Keyword.fetch(opts, :public_key) do
      {:ok, {:ok, public_key}} -> {:ok, public_key}
      {:ok, public_key} -> {:ok, public_key}
      :error -> public_key()
    end
  end

  defp license_status_summary(payload, fingerprint, version_info) do
    fingerprints = payload_fingerprints(payload)
    artifact_constraints = artifact_constraints(payload)

    %{
      trusted: true,
      schema: Map.get(payload, "schema"),
      licenseId: Map.get(payload, "licenseId"),
      customerId: Map.get(payload, "customerId"),
      serverName: Map.get(payload, "serverName"),
      issuedAt: Map.get(payload, "issuedAt"),
      notBefore: Map.get(payload, "notBefore"),
      expiresAt: Map.get(payload, "expiresAt"),
      keyId: Map.get(payload, "keyId"),
      features: Map.get(payload, "features"),
      limits: Map.get(payload, "limits"),
      artifactConstraints: empty_to_nil(artifact_constraints),
      artifactMatched: artifact_matched(artifact_constraints, payload, version_info),
      fingerprintCount: length(fingerprints),
      fingerprintMatched: fingerprint in fingerprints
    }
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

  defp effective_required?(required_option, version_info) do
    if protected_build?(version_info) do
      true
    else
      case required_option do
        {:ok, value} -> value
        :error -> configured_required?()
      end
    end
  end

  defp protected_build?(version_info) do
    version_value(version_info, :protected) == true
  rescue
    _error -> false
  end

  defp decode_pem(pem, accepted_types) do
    case :public_key.pem_decode(pem) do
      [] ->
        {:error, :invalid_pem}

      [entry | _rest] ->
        decoded = :public_key.pem_entry_decode(entry)

        if elem(decoded, 0) in accepted_types do
          {:ok, decoded}
        else
          {:error, {:unexpected_key_type, elem(decoded, 0)}}
        end
    end
  rescue
    error -> {:error, {:pem_decode_failed, Exception.message(error)}}
  end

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

  defp verify_signature(payload, signature, public_key) do
    data = CanonicalJSON.encode!(payload)

    if :public_key.verify(data, :sha256, signature, public_key) do
      :ok
    else
      {:error, :invalid_signature}
    end
  end

  defp verify_time_window(payload, now) do
    with :ok <- verify_not_before(Map.get(payload, "notBefore"), now) do
      verify_expires_at(Map.get(payload, "expiresAt"), now)
    end
  end

  defp verify_not_before(nil, _now), do: :ok
  defp verify_not_before("", _now), do: :ok

  defp verify_not_before(value, now) when is_binary(value) do
    case parse_datetime(value) do
      {:ok, not_before} ->
        if DateTime.compare(now, not_before) == :lt, do: {:error, :not_yet_valid}, else: :ok

      {:error, reason} ->
        {:error, {:invalid_not_before, reason}}
    end
  end

  defp verify_expires_at(nil, _now), do: :ok
  defp verify_expires_at("", _now), do: :ok

  defp verify_expires_at(value, now) when is_binary(value) do
    case parse_datetime(value) do
      {:ok, expires_at} ->
        if DateTime.compare(now, expires_at) == :gt, do: {:error, :expired}, else: :ok

      {:error, reason} ->
        {:error, {:invalid_expires_at, reason}}
    end
  end

  defp parse_datetime(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      {:error, reason} -> {:error, reason}
    end
  end

  defp verify_fingerprint(payload, fingerprint) do
    fingerprints = payload_fingerprints(payload)

    cond do
      fingerprints == [] -> {:error, :missing_fingerprint}
      fingerprint in fingerprints -> :ok
      true -> {:error, :fingerprint_mismatch}
    end
  end

  defp verify_artifact_constraints(_payload, :skip), do: :ok

  defp verify_artifact_constraints(payload, version_info) do
    constraints = artifact_constraints(payload)

    if map_size(constraints) == 0 do
      :ok
    else
      target = Map.get(constraints, :target) || %{}

      with :ok <-
             verify_allowed(
               "channel",
               version_value(version_info, :channel),
               Map.get(constraints, :channels, [])
             ),
           :ok <-
             verify_allowed(
               "build id",
               version_value(version_info, :buildId),
               Map.get(constraints, :buildIds, [])
             ),
           :ok <-
             verify_commit_allowed(
               version_value(version_info, :commitSha),
               Map.get(constraints, :commitShas, [])
             ),
           :ok <-
             verify_boolean(
               "protected flag",
               version_value(version_info, :protected),
               Map.get(constraints, :protected)
             ),
           :ok <-
             verify_expected(
               "target os",
               nested_version_value(version_info, [:target, :os]),
               Map.get(target, :os)
             ),
           :ok <-
             verify_expected(
               "target arch",
               nested_version_value(version_info, [:target, :arch]),
               Map.get(target, :arch)
             ) do
        :ok
      end
    end
  end

  defp artifact_matched(constraints, _payload, _version_info) when map_size(constraints) == 0,
    do: nil

  defp artifact_matched(_constraints, payload, version_info) do
    verify_artifact_constraints(payload, version_info) == :ok
  end

  defp artifact_constraints(payload) do
    case Map.get(payload, "artifact") do
      %{} = artifact ->
        target = normalized_target_constraints(Map.get(artifact, "target"))

        %{
          channels: string_list_value(artifact, "channels", "channel"),
          buildIds: string_list_value(artifact, "buildIds", "buildId"),
          commitShas: string_list_value(artifact, "commitShas", "commitSha"),
          protected: boolean_value(artifact, "protected"),
          target: target
        }
        |> reject_empty_values()

      _other ->
        %{}
    end
  end

  defp normalized_target_constraints(%{} = target) do
    %{
      os: string_value(target, "os"),
      arch: string_value(target, "arch")
    }
    |> reject_empty_values()
  end

  defp normalized_target_constraints(_target), do: %{}

  defp verify_allowed(_field, _actual, []), do: :ok

  defp verify_allowed(field, actual, allowed) do
    cond do
      is_nil(actual) -> {:error, {:missing_runtime_metadata, field}}
      actual in allowed -> :ok
      true -> {:error, {:artifact_constraint_mismatch, field}}
    end
  end

  defp verify_commit_allowed(_actual, []), do: :ok

  defp verify_commit_allowed(actual, allowed) do
    cond do
      is_nil(actual) ->
        {:error, {:missing_runtime_metadata, "commit sha"}}

      Enum.any?(allowed, &commit_matches?(actual, &1)) ->
        :ok

      true ->
        {:error, {:artifact_constraint_mismatch, "commit sha"}}
    end
  end

  defp commit_matches?(actual, allowed) do
    actual == allowed or String.starts_with?(actual, allowed) or
      String.starts_with?(allowed, actual)
  end

  defp verify_boolean(_field, _actual, nil), do: :ok

  defp verify_boolean(field, actual, expected) do
    cond do
      not is_boolean(actual) -> {:error, {:missing_runtime_metadata, field}}
      actual == expected -> :ok
      true -> {:error, {:artifact_constraint_mismatch, field}}
    end
  end

  defp verify_expected(_field, _actual, nil), do: :ok

  defp verify_expected(field, actual, expected) do
    cond do
      is_nil(actual) -> {:error, {:missing_runtime_metadata, field}}
      actual == expected -> :ok
      true -> {:error, {:artifact_constraint_mismatch, field}}
    end
  end

  defp version_value(:skip, _key), do: nil
  defp version_value(nil, _key), do: nil

  defp version_value(%{} = version_info, key) do
    Map.get(version_info, key) || Map.get(version_info, Atom.to_string(key))
  end

  defp nested_version_value(version_info, keys) do
    Enum.reduce_while(keys, version_info, fn key, acc ->
      case version_value(acc, key) do
        nil -> {:halt, nil}
        value -> {:cont, value}
      end
    end)
  end

  defp string_list_value(map, plural_key, singular_key) do
    cond do
      is_list(Map.get(map, plural_key)) ->
        map
        |> Map.get(plural_key)
        |> Enum.filter(&non_empty_string?/1)

      non_empty_string?(Map.get(map, singular_key)) ->
        [Map.get(map, singular_key)]

      true ->
        []
    end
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

  defp boolean_value(map, key) do
    case Map.get(map, key) do
      value when is_boolean(value) -> value
      _other -> nil
    end
  end

  defp reject_empty_values(map) do
    map
    |> Enum.reject(fn
      {_key, nil} -> true
      {_key, ""} -> true
      {_key, []} -> true
      {_key, value} when is_map(value) -> map_size(value) == 0
      _entry -> false
    end)
    |> Map.new()
  end

  defp empty_to_nil(value) when is_map(value) do
    if map_size(value) == 0, do: nil, else: value
  end

  defp non_empty_string?(value), do: is_binary(value) and String.trim(value) != ""

  defp payload_fingerprints(payload) do
    cond do
      is_list(Map.get(payload, "fingerprints")) ->
        payload
        |> Map.get("fingerprints")
        |> Enum.filter(&is_binary/1)

      is_binary(Map.get(payload, "fingerprint")) ->
        [Map.get(payload, "fingerprint")]

      true ->
        []
    end
  end

  defp license_label(payload) do
    [Map.get(payload, "licenseId"), Map.get(payload, "serverName")]
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> case do
      [] -> "unnamed"
      parts -> Enum.join(parts, " / ")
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
