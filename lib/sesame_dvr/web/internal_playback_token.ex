defmodule SesameDvr.Web.InternalPlaybackToken do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Web.ManagementAuth

  @param "_sesame_internal_playback"
  @purpose "archive_export"
  @default_ttl_ms :timer.minutes(10)
  @secret_key {__MODULE__, :secret}

  def query_param, do: @param

  def append_query(query_string, camera_name, opts \\ [])
      when is_binary(camera_name) and is_list(opts) do
    token_query = URI.encode_query([{query_param(), issue(camera_name, opts)}])

    case query_string do
      value when is_binary(value) and value != "" -> value <> "&" <> token_query
      _other -> token_query
    end
  end

  def authorized?(%Plug.Conn{} = conn, camera_name) when is_binary(camera_name) do
    conn = fetch_query_params(conn)

    with true <- ManagementAuth.local_request?(conn),
         token when is_binary(token) <- Map.get(conn.params, query_param()),
         {:ok, payload} <- Plug.Crypto.MessageVerifier.verify(token, secret()),
         {:ok, attrs} <- Jason.decode(payload),
         true <- valid_payload?(attrs, camera_name, now_ms()) do
      true
    else
      _other -> false
    end
  end

  def authorized?(_conn, _camera_name), do: false

  defp issue(camera_name, opts) do
    ttl_ms = opts |> Keyword.get(:ttl_ms, @default_ttl_ms) |> ttl_ms()
    expires_at_ms = now_ms() + ttl_ms

    # MP4 export is performed by the native runtime through local HTTP. The browser
    # request may be authorized by an admin header/cookie, but ffmpeg can only pass a
    # URL, so we mint a short-lived local token instead of leaking management auth.
    payload =
      Jason.encode!(%{
        "purpose" => @purpose,
        "camera" => camera_name,
        "expiresAtMs" => expires_at_ms,
        "nonce" => Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
      })

    Plug.Crypto.MessageVerifier.sign(payload, secret())
  end

  defp ttl_ms(value) when is_integer(value) and value > 0, do: value
  defp ttl_ms(_value), do: @default_ttl_ms

  defp valid_payload?(attrs, camera_name, now_ms) when is_map(attrs) do
    Map.get(attrs, "purpose") == @purpose and
      Map.get(attrs, "camera") == camera_name and
      expires_at_valid?(Map.get(attrs, "expiresAtMs"), now_ms)
  end

  defp valid_payload?(_attrs, _camera_name, _now_ms), do: false

  defp expires_at_valid?(expires_at_ms, now_ms)
       when is_integer(expires_at_ms) and expires_at_ms >= now_ms,
       do: true

  defp expires_at_valid?(_expires_at_ms, _now_ms), do: false

  defp now_ms, do: System.system_time(:millisecond)

  defp secret do
    case :persistent_term.get(@secret_key, nil) do
      secret when is_binary(secret) ->
        secret

      _other ->
        secret = :crypto.strong_rand_bytes(32)
        :persistent_term.put(@secret_key, secret)
        secret
    end
  end
end
