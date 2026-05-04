defmodule SimpleMediaServer.License do
  @moduledoc false

  require Logger

  alias SimpleMediaServer.CanonicalJSON
  alias SimpleMediaServer.HostFingerprint

  @default_license_path "/var/lib/sesame-dvr/license.json"
  @legacy_license_path "/var/lib/simple-dvr/license.json"
  @default_public_key_path Path.expand(
                             "../../priv/license/simple-dvr-license-public.pem",
                             __DIR__
                           )
  @external_resource @default_public_key_path
  default_public_key_pem = File.read!(@default_public_key_path)

  @compiled_public_key_pem System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PEM") ||
                             System.get_env("SIMPLE_DVR_LICENSE_PUBLIC_KEY_PEM") ||
                             (case System.get_env("SESAME_DVR_LICENSE_PUBLIC_KEY_PATH") ||
                                     System.get_env("SIMPLE_DVR_LICENSE_PUBLIC_KEY_PATH") do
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

  def required? do
    case env_bool_any(["SESAME_DVR_LICENSE_REQUIRED", "SIMPLE_DVR_LICENSE_REQUIRED"]) do
      nil -> Application.get_env(:simple_media_server, :license_required, false)
      value -> value
    end
  end

  def license_path do
    env_value("SESAME_DVR_LICENSE_PATH") ||
      env_value("SIMPLE_DVR_LICENSE_PATH") ||
      Application.get_env(:simple_media_server, :license_path) ||
      default_license_path()
  end

  defp default_license_path do
    cond do
      File.exists?(@default_license_path) -> @default_license_path
      File.exists?(@legacy_license_path) -> @legacy_license_path
      true -> @default_license_path
    end
  end

  def compiled_public_key_pem, do: @compiled_public_key_pem

  def verify_file(path, opts \\ []) do
    with {:ok, raw} <- File.read(path),
         {:ok, document} <- Jason.decode(raw),
         {:ok, public_key} <- public_key(),
         fingerprint <- Keyword.get_lazy(opts, :fingerprint, &HostFingerprint.fingerprint/0),
         now <- Keyword.get_lazy(opts, :now, &DateTime.utc_now/0) do
      verify_document(document, public_key, fingerprint, now)
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def verify_document(document, public_key, fingerprint, now \\ DateTime.utc_now())

  def verify_document(
        %{"payload" => payload, "signature" => signature},
        public_key,
        fingerprint,
        now
      )
      when is_map(payload) and is_binary(signature) and is_binary(fingerprint) do
    with {:ok, signature} <- decode_signature(signature),
         :ok <- verify_signature(payload, signature, public_key),
         :ok <- verify_time_window(payload, now),
         :ok <- verify_fingerprint(payload, fingerprint) do
      {:ok, %{payload: payload, fingerprint: fingerprint}}
    end
  end

  def verify_document(_document, _public_key, _fingerprint, _now) do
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
  def format_error({:invalid_signature_encoding, _reason}), do: "invalid signature encoding"
  def format_error(:invalid_signature), do: "invalid signature"
  def format_error(:expired), do: "license expired"
  def format_error(:not_yet_valid), do: "license is not valid yet"
  def format_error(:fingerprint_mismatch), do: "host fingerprint does not match license"
  def format_error(:missing_fingerprint), do: "license has no fingerprints"
  def format_error(:invalid_license_document), do: "invalid license document"
  def format_error(reason), do: inspect(reason)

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

  defp env_bool_any(names) do
    Enum.reduce_while(names, nil, fn name, _acc ->
      case env_bool(name) do
        nil -> {:cont, nil}
        value -> {:halt, value}
      end
    end)
  end

  defp env_value(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
