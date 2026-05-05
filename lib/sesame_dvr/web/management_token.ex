defmodule SesameDvr.Web.ManagementToken do
  @moduledoc false

  @algorithm :sha256
  @derived_key_length 32
  @iterations 120_000
  @token_bytes 48

  def generate do
    @token_bytes
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  def hash_token(token) when is_binary(token) do
    salt = :crypto.strong_rand_bytes(16)
    hash = derive_key(token, salt, @iterations)

    [
      "pbkdf2_sha256",
      Integer.to_string(@iterations),
      Base.url_encode64(salt, padding: false),
      Base.url_encode64(hash, padding: false)
    ]
    |> Enum.join("$")
  end

  def verify_token(token, stored_hash)
      when is_binary(token) and is_binary(stored_hash) do
    with {:ok, iterations, salt, expected_hash} <- parse_hash(stored_hash),
         derived_hash <- derive_key(token, salt, iterations),
         true <- secure_equal?(derived_hash, expected_hash) do
      true
    else
      _other -> false
    end
  end

  def verify_token(_token, _stored_hash), do: false

  defp derive_key(token, salt, iterations) do
    :crypto.pbkdf2_hmac(@algorithm, token, salt, iterations, @derived_key_length)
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
