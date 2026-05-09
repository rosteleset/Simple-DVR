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
  @default_public_keyring_path Path.expand(
                                 "../../priv/license/sesame-dvr-license-public-keys.json",
                                 __DIR__
                               )
  @external_resource @default_public_key_path
  @external_resource @default_public_keyring_path
  default_public_key_pem = File.read!(@default_public_key_path)

  inline_public_keyring_entries = fn keys, base_dir ->
    Enum.map(keys, fn
      %{"publicKeyPath" => path} = entry when is_binary(path) ->
        resolved_path =
          if Path.type(path) == :absolute do
            path
          else
            Path.expand(path, base_dir)
          end

        entry
        |> Map.delete("publicKeyPath")
        |> Map.put("publicKeyPem", File.read!(resolved_path))

      entry ->
        entry
    end)
  end

  inline_public_keyring_paths = fn raw, base_dir ->
    raw
    |> Jason.decode!()
    |> then(fn
      %{"keys" => keys} = keyring when is_list(keys) ->
        %{keyring | "keys" => inline_public_keyring_entries.(keys, base_dir)}

      keys when is_list(keys) ->
        inline_public_keyring_entries.(keys, base_dir)
    end)
    |> Jason.encode!()
  end

  default_public_keyring_json =
    inline_public_keyring_paths.(
      File.read!(@default_public_keyring_path),
      Path.dirname(@default_public_keyring_path)
    )

  @compiled_public_key_pem System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PEM") ||
                             (case System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PATH") do
                                nil -> default_public_key_pem
                                "" -> default_public_key_pem
                                path -> File.read!(path)
                              end)

  @compiled_public_keyring_source (cond do
                                     keyring_json =
                                         System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEYRING_JSON") ->
                                       {:json,
                                        inline_public_keyring_paths.(keyring_json, File.cwd!()),
                                        nil}

                                     keyring_path =
                                         System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEYRING_PATH") ->
                                       {:json,
                                        inline_public_keyring_paths.(
                                          File.read!(keyring_path),
                                          Path.dirname(keyring_path)
                                        ), nil}

                                     System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PEM") ||
                                         System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PATH") ->
                                       {:pem, @compiled_public_key_pem,
                                        System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_ID")}

                                     true ->
                                       {:json, default_public_keyring_json,
                                        Path.dirname(@default_public_keyring_path)}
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
         {:ok, public_keys} <- public_keys(),
         fingerprint <- Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0),
         now <- Keyword.get_lazy(opts, :now, &DateTime.utc_now/0),
         version_info <- Keyword.get_lazy(opts, :version_info, &Version.info/0) do
      verify_document(document, public_keys, fingerprint, now, version_info)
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
         :ok <- verify_payload_signature(payload, signature, public_key, now),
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
    with {:ok, [entry | _rest]} <- public_keys() do
      {:ok, Map.fetch!(entry, :public_key)}
    end
  end

  def public_keys do
    decode_public_keyring(@compiled_public_keyring_source)
  end

  def native_public_keyring_json(opts \\ []) do
    source =
      cond do
        Keyword.has_key?(opts, :public_keys) ->
          opts |> Keyword.fetch!(:public_keys) |> unwrap_ok()

        Keyword.has_key?(opts, :public_key) ->
          opts |> Keyword.fetch!(:public_key) |> unwrap_ok()

        true ->
          @compiled_public_keyring_source
      end

    with {:ok, entries} <- decode_public_keyring(source) do
      {:ok, Jason.encode!(%{"keys" => Enum.map(entries, &native_public_keyring_entry/1)})}
    end
  rescue
    error -> {:error, {:invalid_public_keyring, Exception.message(error)}}
  end

  def decode_public_key(pem) when is_binary(pem) do
    decode_pem(pem, [:RSAPublicKey, :SubjectPublicKeyInfo])
  end

  def decode_public_keyring({:pem, pem, key_id}) when is_binary(pem) do
    with {:ok, public_key} <- decode_public_key(pem) do
      {:ok, [keyring_entry(key_id, [], nil, public_key)]}
    end
  end

  def decode_public_keyring({:json, raw, base_dir}) when is_binary(raw) do
    with {:ok, decoded} <- Jason.decode(raw),
         {:ok, keys} <- keyring_keys(decoded) do
      decode_public_keyring_entries(keys, base_dir)
    end
  rescue
    error -> {:error, {:invalid_public_keyring, Exception.message(error)}}
  end

  def decode_public_keyring(public_key) when is_tuple(public_key) do
    {:ok, [keyring_entry(nil, [], nil, public_key)]}
  end

  def decode_public_keyring(entries) when is_list(entries) do
    entries
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      case normalize_keyring_entry(entry) do
        {:ok, normalized} -> {:cont, {:ok, [normalized | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, []} -> {:error, :empty_public_keyring}
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, reason} -> {:error, reason}
    end
  end

  def decode_public_keyring(_value), do: {:error, :invalid_public_keyring}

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
  def format_error(:empty_public_keyring), do: "license public keyring is empty"
  def format_error(:invalid_public_keyring), do: "invalid license public keyring"

  def format_error({:invalid_public_keyring, reason}),
    do: "invalid license public keyring: #{reason}"

  def format_error({:unknown_license_key_id, key_id}), do: "unknown license key id: #{key_id}"
  def format_error({:license_key_revoked, key_id}), do: "license key is revoked: #{key_id}"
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
         {:ok, public_keys} <- status_public_keys(opts) do
      case verify_payload_signature(payload, signature, public_keys, now) do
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

  defp status_public_keys(opts) do
    cond do
      Keyword.has_key?(opts, :public_keys) ->
        opts
        |> Keyword.fetch!(:public_keys)
        |> unwrap_ok()
        |> decode_public_keyring()

      Keyword.has_key?(opts, :public_key) ->
        opts
        |> Keyword.fetch!(:public_key)
        |> unwrap_ok()
        |> decode_public_keyring()

      true ->
        public_keys()
    end
  end

  defp unwrap_ok({:ok, value}), do: value
  defp unwrap_ok(value), do: value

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

  defp keyring_keys(%{"keys" => keys}) when is_list(keys), do: {:ok, keys}
  defp keyring_keys(keys) when is_list(keys), do: {:ok, keys}
  defp keyring_keys(_decoded), do: {:error, :invalid_public_keyring}

  defp decode_public_keyring_entries(keys, base_dir) do
    keys
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      case decode_public_keyring_entry(entry, base_dir) do
        {:ok, decoded} -> {:cont, {:ok, [decoded | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, []} -> {:error, :empty_public_keyring}
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode_public_keyring_entry(%{} = entry, base_dir) do
    with {:ok, pem} <- keyring_entry_pem(entry, base_dir),
         {:ok, public_key} <- decode_public_key(pem),
         {:ok, revoked_at} <-
           optional_datetime(Map.get(entry, "revokedAt") || Map.get(entry, "revokedAfter")) do
      {:ok,
       keyring_entry(
         string_value(entry, "id") || string_value(entry, "keyId"),
         string_list(entry, "aliases"),
         revoked_at,
         public_key
       )
       |> Map.put(:version, string_value(entry, "version"))
       |> Map.put(:sha256, string_value(entry, "sha256"))}
    end
  end

  defp decode_public_keyring_entry(_entry, _base_dir), do: {:error, :invalid_public_keyring}

  defp keyring_entry_pem(%{"publicKeyPem" => pem}, _base_dir) when is_binary(pem), do: {:ok, pem}

  defp keyring_entry_pem(%{"publicKeyPath" => path}, base_dir) when is_binary(path) do
    resolved_path =
      if Path.type(path) == :absolute do
        path
      else
        Path.expand(path, base_dir)
      end

    File.read(resolved_path)
  end

  defp keyring_entry_pem(_entry, _base_dir), do: {:error, :invalid_public_keyring}

  defp normalize_keyring_entry(%{public_key: public_key} = entry) when is_tuple(public_key) do
    with {:ok, revoked_at} <-
           optional_datetime(
             Map.get(entry, :revoked_at) || Map.get(entry, :revokedAt) ||
               Map.get(entry, "revokedAt")
           ) do
      {:ok,
       keyring_entry(
         Map.get(entry, :id) || Map.get(entry, "id"),
         Map.get(entry, :aliases) || Map.get(entry, "aliases") || [],
         revoked_at,
         public_key
       )}
    end
  end

  defp normalize_keyring_entry(%{"public_key" => public_key} = entry) when is_tuple(public_key) do
    normalize_keyring_entry(%{
      public_key: public_key,
      id: Map.get(entry, "id"),
      aliases: Map.get(entry, "aliases"),
      revokedAt: Map.get(entry, "revokedAt")
    })
  end

  defp normalize_keyring_entry(public_key) when is_tuple(public_key) do
    {:ok, keyring_entry(nil, [], nil, public_key)}
  end

  defp normalize_keyring_entry(_entry), do: {:error, :invalid_public_keyring}

  defp keyring_entry(id, aliases, revoked_at, public_key) do
    %{
      id: normalize_string(id),
      aliases: normalize_string_list(aliases),
      revoked_at: revoked_at,
      public_key: public_key
    }
  end

  defp native_public_keyring_entry(entry) do
    %{
      "id" => entry.id,
      "aliases" => entry.aliases,
      "publicKeyPem" => public_key_pem(entry.public_key)
    }
    |> put_native_keyring_datetime("revokedAt", entry.revoked_at)
    |> Enum.reject(fn {_key, value} -> is_nil(value) or value == [] end)
    |> Map.new()
  end

  defp put_native_keyring_datetime(entry, _key, nil), do: entry

  defp put_native_keyring_datetime(entry, key, %DateTime{} = datetime) do
    Map.put(entry, key, DateTime.to_iso8601(datetime))
  end

  defp public_key_pem(public_key) when is_tuple(public_key) and tuple_size(public_key) > 0 do
    public_key
    |> then(&:public_key.pem_entry_encode(elem(&1, 0), &1))
    |> List.wrap()
    |> :public_key.pem_encode()
  end

  defp keyring_candidates(entries, payload, now) do
    key_id = string_value(payload, "keyId")
    matching = Enum.filter(entries, &keyring_entry_matches?(&1, key_id))

    cond do
      matching == [] and is_binary(key_id) ->
        {:error, {:unknown_license_key_id, key_id}}

      matching == [] ->
        {:error, :empty_public_keyring}

      true ->
        active = Enum.reject(matching, &keyring_entry_revoked?(&1, now))

        if active == [] do
          {:error, {:license_key_revoked, key_id || "unknown"}}
        else
          {:ok, active}
        end
    end
  end

  defp keyring_entry_matches?(_entry, nil), do: true
  defp keyring_entry_matches?(%{id: nil, aliases: []}, _key_id), do: true

  defp keyring_entry_matches?(entry, key_id) do
    entry.id == key_id or key_id in entry.aliases
  end

  defp keyring_entry_revoked?(%{revoked_at: nil}, _now), do: false

  defp keyring_entry_revoked?(%{revoked_at: %DateTime{} = revoked_at}, now) do
    DateTime.compare(now, revoked_at) != :lt
  end

  defp optional_datetime(nil), do: {:ok, nil}
  defp optional_datetime(""), do: {:ok, nil}
  defp optional_datetime(%DateTime{} = datetime), do: {:ok, datetime}

  defp optional_datetime(value) when is_binary(value) do
    parse_datetime(value)
  end

  defp optional_datetime(_value), do: {:error, :invalid_public_keyring}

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

  def verify_payload_signature(
        payload,
        signature,
        public_key_or_keyring,
        now \\ DateTime.utc_now()
      )

  def verify_payload_signature(payload, signature, public_key, _now)
      when is_tuple(public_key) and tuple_size(public_key) > 0 and
             elem(public_key, 0) in [:RSAPublicKey, :SubjectPublicKeyInfo] do
    data = CanonicalJSON.encode!(payload)

    if :public_key.verify(data, :sha256, signature, public_key) do
      :ok
    else
      {:error, :invalid_signature}
    end
  end

  def verify_payload_signature(payload, signature, public_keyring, now)
      when is_list(public_keyring) do
    with {:ok, entries} <- decode_public_keyring(public_keyring),
         {:ok, candidates} <- keyring_candidates(entries, payload, now) do
      data = CanonicalJSON.encode!(payload)

      if Enum.any?(candidates, &:public_key.verify(data, :sha256, signature, &1.public_key)) do
        :ok
      else
        {:error, :invalid_signature}
      end
    end
  end

  def verify_payload_signature(payload, signature, keyring_source, now) do
    with {:ok, entries} <- decode_public_keyring(keyring_source) do
      verify_payload_signature(payload, signature, entries, now)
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
          updateChannels: string_list_value(artifact, "updateChannels", "updateChannel"),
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

  defp string_list(map, key), do: normalize_string_list(Map.get(map, key))

  defp normalize_string(nil), do: nil

  defp normalize_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      normalized -> normalized
    end
  end

  defp normalize_string(value) when is_atom(value),
    do: value |> Atom.to_string() |> normalize_string()

  defp normalize_string(_value), do: nil

  defp normalize_string_list(values) when is_list(values) do
    values
    |> Enum.map(&normalize_string/1)
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_string_list(_values), do: []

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
