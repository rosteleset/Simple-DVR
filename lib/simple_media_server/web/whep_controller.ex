defmodule SimpleMediaServer.Web.WhepController do
  @moduledoc false

  import Plug.Conn

  alias SimpleMediaServer.SRS.Client, as: SRSClient
  alias SimpleMediaServer.Web.ControllerHelpers
  alias SimpleMediaServer.Web.PlaybackAuth

  @max_sdp_bytes 1_000_000
  @request_timeout_ms 5_000

  def play(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "webrtc", false),
             {:ok, body, conn} <- read_sdp(conn, ""),
             {:ok, status, headers, response_body} <-
               post_whep(config, camera.rtmp_push_url, body) do
          conn
          |> put_whep_headers(headers)
          |> send_resp(status, response_body)
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
          {:error, reason, conn} -> send_error(conn, reason)
          {:error, reason} -> send_error(conn, reason)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp read_sdp(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_sdp_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_sdp_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_sdp_bytes do
          {:error, :body_too_large, conn}
        else
          read_sdp(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp post_whep(%{rtmp_push_enabled: false}, _rtmp_push_url, _body),
    do: {:error, :whep_disabled}

  defp post_whep(_config, nil, _body), do: {:error, :whep_not_configured}

  defp post_whep(config, rtmp_push_url, body) do
    with :ok <- ensure_http_client_started() do
      url = whep_url(config.srs_api_url, rtmp_push_url)

      request = {
        String.to_charlist(url),
        [
          {~c"content-type", ~c"application/sdp"},
          {~c"accept", ~c"application/sdp"}
        ],
        ~c"application/sdp",
        body
      }

      http_options = [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms]
      options = [body_format: :binary]

      case :httpc.request(:post, request, http_options, options) do
        {:ok, {{_version, status, _reason}, headers, response_body}} when status in 200..299 ->
          {:ok, status, headers, response_body}

        {:ok, {{_version, status, reason}, _headers, response_body}} ->
          {:error, {:srs_whep_status, status, reason, response_body}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp whep_url(srs_api_url, rtmp_push_url) do
    stream = SRSClient.stream_name_from_rtmp_url(rtmp_push_url)
    app = rtmp_app_from_url(rtmp_push_url) || "live"

    query = URI.encode_query(%{app: app, stream: stream})
    "#{String.trim_trailing(srs_api_url, "/")}/rtc/v1/whep/?#{query}"
  end

  defp rtmp_app_from_url(url) when is_binary(url) do
    url
    |> URI.parse()
    |> Map.get(:path)
    |> case do
      path when is_binary(path) ->
        path
        |> String.split("/", trim: true)
        |> List.first()

      _other ->
        nil
    end
  rescue
    _error -> nil
  end

  defp rtmp_app_from_url(_url), do: nil

  defp put_whep_headers(conn, headers) do
    headers
    |> Enum.reduce(conn, fn {name, value}, conn ->
      normalized = name |> to_string() |> String.downcase()

      if normalized in ["content-type", "location", "etag"] do
        put_resp_header(conn, normalized, to_string(value))
      else
        conn
      end
    end)
    |> put_resp_content_type("application/sdp")
  end

  defp send_error(conn, :whep_not_configured) do
    send_resp(conn, 404, "WHEP is not configured for this camera")
  end

  defp send_error(conn, :whep_disabled) do
    send_resp(conn, 404, "WHEP is disabled because RTMP push is disabled")
  end

  defp send_error(conn, :body_too_large) do
    send_resp(conn, 413, "SDP body too large")
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    send_resp(conn, 400, "Body read failed: #{inspect(reason)}")
  end

  defp send_error(conn, {:srs_whep_status, status, reason, body}) do
    send_resp(conn, status, body || "SRS WHEP failed: #{inspect(reason)}")
  end

  defp send_error(conn, reason) do
    send_resp(conn, 502, "SRS WHEP proxy failed: #{inspect(reason)}")
  end

  defp ensure_http_client_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :inets}} -> :ok
      {:error, reason} -> {:error, {:inets, reason}}
    end
  end
end
