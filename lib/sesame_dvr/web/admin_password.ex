defmodule SesameDvr.Web.AdminPassword do
  @moduledoc false

  @algorithm :sha256
  @derived_key_length 32
  @iterations 120_000
  @cookie_name "sesame_svr_admin_session"
  @cookie_max_age 30 * 24 * 60 * 60
  @session_marker "sesame-dvr-admin"
  @default_password "admin"
  @default_password_hash_key {__MODULE__, :default_password_hash}

  def cookie_name, do: @cookie_name
  def cookie_max_age, do: @cookie_max_age

  def password_hash do
    configured_password_hash() || default_password_hash()
  end

  def configured_password_hash do
    case Process.whereis(SesameDvr.Config.Store) do
      pid when is_pid(pid) -> SesameDvr.Config.Store.get().admin_ui_password_hash
      _other -> nil
    end
  rescue
    _error -> nil
  end

  def password_configured? do
    true
  end

  def password_change_required? do
    not match?(value when is_binary(value) and value != "", configured_password_hash())
  end

  def default_password?(password) when is_binary(password) do
    secure_equal?(password, @default_password)
  end

  def default_password?(_password), do: false

  defp default_password_hash do
    case :persistent_term.get(@default_password_hash_key, nil) do
      hash when is_binary(hash) and hash != "" ->
        hash

      _other ->
        hash = hash_password(@default_password)
        :persistent_term.put(@default_password_hash_key, hash)
        hash
    end
  end

  def hash_password(password) when is_binary(password) do
    salt = :crypto.strong_rand_bytes(16)
    hash = derive_key(password, salt, @iterations)

    [
      "pbkdf2_sha256",
      Integer.to_string(@iterations),
      Base.url_encode64(salt, padding: false),
      Base.url_encode64(hash, padding: false)
    ]
    |> Enum.join("$")
  end

  def verify_password(password, stored_hash)
      when is_binary(password) and is_binary(stored_hash) do
    with {:ok, iterations, salt, expected_hash} <- parse_hash(stored_hash),
         derived_hash <- derive_key(password, salt, iterations),
         true <- secure_equal?(derived_hash, expected_hash) do
      true
    else
      _other -> false
    end
  end

  def verify_password(_password, _stored_hash), do: false

  def issue_session_token(password_hash) when is_binary(password_hash) and password_hash != "" do
    Plug.Crypto.MessageVerifier.sign(@session_marker, password_hash)
  end

  def valid_session_token?(token, password_hash)
      when is_binary(token) and is_binary(password_hash) and password_hash != "" do
    case Plug.Crypto.MessageVerifier.verify(token, password_hash) do
      {:ok, @session_marker} -> true
      _other -> false
    end
  end

  def valid_session_token?(_token, _password_hash), do: false

  defp derive_key(password, salt, iterations) do
    :crypto.pbkdf2_hmac(@algorithm, password, salt, iterations, @derived_key_length)
  end

  defp parse_hash("pbkdf2_sha256$" <> rest) do
    case String.split(rest, "$", parts: 3) do
      [iterations_raw, salt_raw, hash_raw] ->
        with {iterations, ""} when iterations > 0 <- Integer.parse(iterations_raw),
             {:ok, salt} <- Base.url_decode64(salt_raw, padding: false),
             {:ok, hash} <- Base.url_decode64(hash_raw, padding: false) do
          {:ok, iterations, salt, hash}
        else
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp parse_hash(_other), do: :error

  defp secure_equal?(left, right)
       when is_binary(left) and is_binary(right) and byte_size(left) == byte_size(right) do
    Plug.Crypto.secure_compare(left, right)
  end

  defp secure_equal?(_left, _right), do: false
end
