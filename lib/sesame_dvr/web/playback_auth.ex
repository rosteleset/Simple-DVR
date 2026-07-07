defmodule SesameDvr.Web.PlaybackAuth do
  @moduledoc false

  @non_available "NonAvailable"
  @request_timeout_ms 2_000

  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.InternalPlaybackToken
  alias SesameDvr.Web.ManagementAuth
  alias SesameDvr.Web.PlaybackAuthCache

  def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "none"}, _proto, _dvr), do: {:ok, conn}

  def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "static"} = camera, _proto, _dvr) do
    conn = Plug.Conn.fetch_query_params(conn)
    expected = camera.auth_token || ""
    provided = conn.params["token"] || ""

    if management_playback_bypass?(conn) or internal_playback_bypass?(conn, camera) or
         static_token_valid?(provided, expected) do
      {:ok, conn}
    else
      {:error, conn, 403, "Forbidden"}
    end
  end

  def authorize(%Plug.Conn{} = conn, %Camera{auth_mode: "authBackend"} = camera, proto, dvr) do
    conn = Plug.Conn.fetch_query_params(conn)

    if management_playback_bypass?(conn) or internal_playback_bypass?(conn, camera) do
      {:ok, conn}
    else
      case Store.get().auth_backend_url do
        url when is_binary(url) ->
          params = auth_backend_params(conn, camera, proto, dvr)

          authorize_with_backend_cache(url, params)
          |> case do
            :ok ->
              {:ok, conn}

            {:ok, capabilities} when is_map(capabilities) ->
              conn = Plug.Conn.put_private(conn, :sesame_dvr_playback_auth, capabilities)

              if dvr == true and proto != "player" and archive_allowed?(conn) == false do
                {:error, conn, 403, "Forbidden"}
              else
                {:ok, conn}
              end

            {:error, _reason} ->
              {:error, conn, 403, "Forbidden"}
          end

        _other ->
          {:error, conn, 403, "Forbidden"}
      end
    end
  end

  def authorize(%Plug.Conn{} = conn, _camera, _proto, _dvr), do: {:error, conn, 403, "Forbidden"}

  def archive_allowed?(%Plug.Conn{} = conn) do
    case conn.private[:sesame_dvr_playback_auth] do
      %{archive_allowed: false} -> false
      _other -> true
    end
  end

  def auth_backend_params(%Plug.Conn{} = conn, %Camera{} = camera, proto, dvr) do
    conn = Plug.Conn.fetch_query_params(conn)
    token = conn.params["token"] || ""
    ip = client_ip(conn)

    %{
      "name" => camera.name,
      "proto" => proto,
      "ip" => ip,
      "request_type" => "new_session",
      "request_number" => "0",
      "session_id" => session_id(camera.name, ip, proto, token),
      "stream_clients" => @non_available,
      "total_clients" => @non_available,
      "token" => value_or_stub(token),
      "duration" => @non_available,
      "bytes" => @non_available,
      "qs" => value_or_stub(conn.query_string),
      "dvr" => dvr_value(dvr),
      "user_agent" => header_or_stub(conn, "user-agent"),
      "referer" => header_or_stub(conn, "referer"),
      "host" => header_or_stub(conn, "host")
    }
  end

  defp static_token_valid?(provided, expected)
       when is_binary(provided) and is_binary(expected) and expected != "" and
              byte_size(provided) == byte_size(expected) do
    Plug.Crypto.secure_compare(provided, expected)
  end

  defp static_token_valid?(_provided, _expected), do: false

  defp management_playback_bypass?(%Plug.Conn{} = conn) do
    ManagementAuth.admin_session_or_token_authorized?(conn)
  end

  defp internal_playback_bypass?(%Plug.Conn{} = conn, %Camera{} = camera) do
    InternalPlaybackToken.authorized?(conn, camera.name)
  end

  defp call_auth_backend(url, params) do
    with :ok <- ensure_http_client_started() do
      url = append_query(url, URI.encode_query(params))
      request = {String.to_charlist(url), []}
      http_options = [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms]
      options = [body_format: :binary]

      case :httpc.request(:get, request, http_options, options) do
        {:ok, {{_version, status, _reason}, _headers, body}} when status in 200..299 ->
          parse_auth_backend_body(body)

        {:ok, {{_version, status, reason}, _headers, _body}} ->
          {:error, {:http_status, status, reason}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp authorize_with_backend_cache(url, params) do
    ttl_ms = auth_backend_cache_ttl_ms()
    key = auth_backend_cache_key(url, params)

    PlaybackAuthCache.get_or_authorize(key, ttl_ms, fn ->
      call_auth_backend(url, params)
    end)
  end

  defp parse_auth_backend_body(body) when is_binary(body) do
    trimmed = String.trim(body)

    cond do
      trimmed in ["", "ok", "OK"] ->
        :ok

      true ->
        case Jason.decode(trimmed) do
          {:ok, %{} = payload} -> normalize_auth_backend_payload(payload)
          _other -> :ok
        end
    end
  end

  defp parse_auth_backend_body(_body), do: :ok

  defp normalize_auth_backend_payload(payload) do
    case Map.get(payload, "allowed_dvr_ranges", :not_set) do
      [] -> {:ok, %{archive_allowed: false}}
      _other -> :ok
    end
  end

  defp auth_backend_cache_key(url, params) do
    {url,
     params
     |> Map.take(["name", "proto", "ip", "token", "dvr", "user_agent", "referer", "host"])
     |> Enum.sort()}
  end

  defp auth_backend_cache_ttl_ms do
    Application.get_env(:sesame_dvr, :playback_auth_backend_cache_ttl_ms, 5_000)
    |> normalize_cache_ttl_ms()
  end

  defp normalize_cache_ttl_ms(value) when is_integer(value), do: value |> max(0) |> min(60_000)

  defp normalize_cache_ttl_ms(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> normalize_cache_ttl_ms(int)
      _other -> 5_000
    end
  end

  defp normalize_cache_ttl_ms(_value), do: 5_000

  defp append_query(path_or_url, query) do
    separator = if String.contains?(path_or_url, "?"), do: "&", else: "?"
    path_or_url <> separator <> query
  end

  defp client_ip(conn) do
    forwarded_ip(conn, "x-forwarded-for") ||
      forwarded_ip(conn, "x-real-ip") ||
      remote_ip(conn.remote_ip)
  end

  defp forwarded_ip(conn, header) do
    conn
    |> Plug.Conn.get_req_header(header)
    |> Enum.flat_map(fn value ->
      value
      |> String.split(",")
      |> Enum.map(&String.trim/1)
    end)
    |> Enum.reject(&(&1 == ""))
    |> List.first()
  end

  defp remote_ip(ip) do
    ip
    |> :inet.ntoa()
    |> to_string()
  rescue
    _error -> @non_available
  end

  defp header_or_stub(conn, "host") do
    value_or_stub(conn.host)
  end

  defp header_or_stub(conn, header) do
    conn
    |> Plug.Conn.get_req_header(header)
    |> List.first()
    |> value_or_stub()
  end

  defp value_or_stub(nil), do: @non_available
  defp value_or_stub(""), do: @non_available
  defp value_or_stub(value), do: value

  defp dvr_value(true), do: "true"
  defp dvr_value(false), do: "false"
  defp dvr_value(_unknown), do: @non_available

  defp session_id(name, ip, proto, token) do
    :crypto.hash(:sha256, "#{name}:#{ip}:#{proto}:#{token}")
    |> binary_part(0, 16)
    |> Base.encode16(case: :lower)
    |> format_uuid()
  end

  defp format_uuid(
         <<a::binary-size(8), b::binary-size(4), c::binary-size(4), d::binary-size(4),
           e::binary-size(12)>>
       ) do
    Enum.join([a, b, c, d, e], "-")
  end

  defp ensure_http_client_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :inets}} -> :ok
      {:error, reason} -> {:error, {:inets, reason}}
    end
  end
end
