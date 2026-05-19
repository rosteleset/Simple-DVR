defmodule SesameDvr.Web.PushIngestController do
  @moduledoc false

  import Plug.Conn, except: [read_body: 2]

  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.Web.ControllerHelpers

  @max_callback_body_bytes 64_000

  def sessions(conn) do
    ControllerHelpers.send_json(conn, 200, PushSessionRegistry.snapshot())
  end

  def rtmp_publish(conn) do
    with {:ok, params, conn} <- callback_params(conn),
         {:ok, stream_name} <- stream_name(params),
         {:ok, token} <- publish_token(params),
         {:ok, session} <-
           PushSessionRegistry.authorize(stream_name, token, callback_attrs(conn, params)) do
      ControllerHelpers.send_json(conn, 200, %{ok: true, session: session})
    else
      {:error, reason, conn} -> send_callback_error(conn, reason)
      {:error, reason} -> send_callback_error(conn, reason)
    end
  end

  def rtmp_update(conn) do
    with {:ok, params, conn} <- callback_params(conn),
         {:ok, session} <- active_session(params),
         {:ok, session} <-
           PushSessionRegistry.heartbeat(session.sessionId, callback_stats(params)) do
      ControllerHelpers.send_json(conn, 200, %{ok: true, session: session})
    else
      {:error, reason, conn} -> send_callback_error(conn, reason)
      {:error, reason} -> send_callback_error(conn, reason)
    end
  end

  def rtmp_done(conn) do
    with {:ok, params, conn} <- callback_params(conn),
         {:ok, session} <- active_session(params),
         {:ok, session} <- PushSessionRegistry.finish(session.sessionId, close_reason(params)) do
      ControllerHelpers.send_json(conn, 200, %{ok: true, session: session})
    else
      {:error, reason, conn} -> send_callback_error(conn, reason)
      {:error, reason} -> send_callback_error(conn, reason)
    end
  end

  defp callback_params(conn) do
    conn = fetch_query_params(conn)

    with {:ok, body, conn} <- read_body(conn, ""),
         {:ok, body_params} <- decode_callback_body(body, content_type(conn)) do
      params =
        conn.query_params
        |> Map.merge(body_params)
        |> expand_rtmp_args()

      {:ok, params, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, reason} -> {:error, reason, conn}
    end
  end

  defp read_body(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_callback_body_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_callback_body_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_callback_body_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp decode_callback_body("", _content_type), do: {:ok, %{}}

  defp decode_callback_body(body, content_type) do
    cond do
      String.contains?(content_type, "json") or
          String.starts_with?(String.trim_leading(body), "{") ->
        case Jason.decode(body) do
          {:ok, params} when is_map(params) -> {:ok, stringify_keys(params)}
          _other -> {:error, :invalid_callback_body}
        end

      true ->
        {:ok, URI.decode_query(body)}
    end
  rescue
    _error -> {:error, :invalid_callback_body}
  end

  defp content_type(conn) do
    conn
    |> get_req_header("content-type")
    |> List.first()
    |> to_string()
    |> String.downcase()
  end

  defp expand_rtmp_args(params) do
    args =
      params
      |> Map.get("args")
      |> case do
        value when is_binary(value) ->
          URI.decode_query(value)

        _other ->
          %{}
      end

    Map.merge(args, params)
  rescue
    _error -> params
  end

  defp stringify_keys(map) do
    Map.new(map, fn {key, value} -> {to_string(key), value} end)
  end

  defp stream_name(params) do
    params
    |> first_param(["streamName", "stream_name", "stream", "name"])
    |> normalize_string()
    |> case do
      nil -> {:error, :missing_stream_name}
      value -> {:ok, String.trim_leading(value, "/")}
    end
  end

  defp publish_token(params) do
    params
    |> first_param(["token", "publishToken", "publish_token"])
    |> normalize_string()
    |> case do
      nil -> {:error, :missing_publish_token}
      value -> {:ok, value}
    end
  end

  defp active_session(params) do
    with nil <- normalize_string(first_param(params, ["sessionId", "session_id"])),
         {:ok, stream_name} <- stream_name(params) do
      case PushSessionRegistry.stream_session(stream_name) do
        %{sessionId: _session_id} = session -> {:ok, session}
        nil -> {:error, :push_session_not_found}
      end
    else
      session_id when is_binary(session_id) ->
        case PushSessionRegistry.session(session_id) do
          %{status: "active"} = session -> {:ok, session}
          %{status: status} -> {:error, {:push_session_not_active, status}}
          nil -> {:error, :push_session_not_found}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp callback_attrs(conn, params) do
    []
    |> maybe_put(:transport, "rtmp")
    |> maybe_put(:publisher_kind, first_param(params, ["publisherKind", "publisher_kind"]))
    |> maybe_put(:agent_id, first_param(params, ["agentId", "agent_id"]))
    |> maybe_put(:agent_camera_id, first_param(params, ["agentCameraId", "agent_camera_id"]))
    |> maybe_put(:camera_name, first_param(params, ["cameraName", "camera_name"]))
    |> maybe_put(:remote_addr, first_param(params, ["addr", "remoteAddress"]) || remote_ip(conn))
    |> maybe_put(:user_agent, first_header(conn, "user-agent"))
    |> maybe_put(:stale_after_ms, first_param(params, ["staleAfterMs", "stale_after_ms"]))
  end

  defp callback_stats(params) do
    %{}
    |> maybe_map_put("bytesReceived", first_param(params, ["bytesReceived", "bytes", "bytes_in"]))
    |> maybe_map_put("packetsReceived", first_param(params, ["packetsReceived", "packets"]))
    |> maybe_map_put(
      "bytesPerSecond",
      first_param(params, ["bytesPerSecond", "bytes_per_second"])
    )
    |> maybe_map_put(
      "packetsPerSecond",
      first_param(params, ["packetsPerSecond", "packets_per_second"])
    )
    |> maybe_map_put("videoCodec", first_param(params, ["videoCodec", "vcodec", "video_codec"]))
    |> maybe_map_put("audioCodec", first_param(params, ["audioCodec", "acodec", "audio_codec"]))
  end

  defp close_reason(params) do
    normalize_string(first_param(params, ["reason", "closeReason", "close_reason"])) ||
      "disconnect"
  end

  defp first_param(params, keys) do
    Enum.find_value(keys, fn key ->
      case Map.get(params, key) do
        value when value in [nil, ""] -> nil
        value -> value
      end
    end)
  end

  defp normalize_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_string(nil), do: nil
  defp normalize_string(value), do: value |> to_string() |> normalize_string()

  defp remote_ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  defp first_header(conn, name) do
    conn
    |> get_req_header(name)
    |> List.first()
    |> normalize_string()
  end

  defp maybe_put(acc, _key, nil), do: acc
  defp maybe_put(acc, _key, ""), do: acc
  defp maybe_put(acc, key, value), do: [{key, value} | acc]

  defp maybe_map_put(map, _key, nil), do: map
  defp maybe_map_put(map, _key, ""), do: map
  defp maybe_map_put(map, key, value), do: Map.put(map, key, value)

  defp send_callback_error(conn, {:push_session_already_active, session}) do
    ControllerHelpers.send_json(conn, 409, %{
      ok: false,
      error: "push_session_already_active",
      session: session
    })
  end

  defp send_callback_error(conn, {:push_session_not_active, status}) do
    ControllerHelpers.send_json(conn, 409, %{
      ok: false,
      error: "push_session_not_active",
      status: status
    })
  end

  defp send_callback_error(conn, reason) do
    status =
      case reason do
        :missing_stream_name -> 400
        :missing_publish_token -> 400
        :invalid_callback_body -> 400
        :body_too_large -> 413
        :push_session_not_found -> 404
        :push_stream_not_found -> 404
        :publish_token_not_configured -> 403
        :invalid_publish_token -> 403
        {:feature_disabled, _feature} -> 403
        _other -> 500
      end

    ControllerHelpers.send_json(conn, status, %{ok: false, error: error_code(reason)})
  end

  defp error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error_code({:feature_disabled, feature}), do: "license_feature_disabled:#{feature}"
  defp error_code(reason), do: inspect(reason)
end
