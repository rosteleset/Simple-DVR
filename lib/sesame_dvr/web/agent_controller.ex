defmodule SesameDvr.Web.AgentController do
  @moduledoc false

  import Plug.Conn, except: [read_body: 2]

  alias SesameDvr.EdgeAgents
  alias SesameDvr.EdgeAgents.AuthRateLimiter
  alias SesameDvr.Web.ControllerHelpers

  @max_body_bytes 1_000_000

  def index(conn) do
    with {:ok, conn} <- authorize(conn) do
      ControllerHelpers.send_json(conn, 200, %{agents: EdgeAgents.list()})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
    end
  end

  def show(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, agent} <- EdgeAgents.fetch(id) do
      ControllerHelpers.send_json(conn, 200, %{agent: agent})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def create(conn) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, agent, enrollment} <- EdgeAgents.create(body) do
      ControllerHelpers.send_json(conn, 201, %{agent: agent, enrollment: enrollment})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def update(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, agent} <- EdgeAgents.update(id, body) do
      ControllerHelpers.send_json(conn, 200, %{agent: agent})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def delete(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, result} <- EdgeAgents.delete(id) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def set_enrollment_password(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, agent} <- EdgeAgents.set_enrollment_password(id, body["password"]) do
      ControllerHelpers.send_json(conn, 200, %{agent: agent})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def revoke(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, agent} <- EdgeAgents.revoke(id) do
      ControllerHelpers.send_json(conn, 200, %{agent: agent})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def rotate_secret(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, result} <- EdgeAgents.rotate_secret(id) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def cameras(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, cameras} <- EdgeAgents.cameras(id) do
      ControllerHelpers.send_json(conn, 200, %{agentId: id, cameras: cameras})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def snapshot(conn, id, camera_id) do
    conn = fetch_query_params(conn)
    timeout_ms = snapshot_timeout_ms(conn.params["timeoutMs"])
    fresh? = truthy_param?(conn.params["fresh"])

    payload = %{
      "cameraId" => camera_id,
      "fresh" => fresh?,
      "snapshotTimeoutMs" => timeout_ms,
      "timeoutMs" => timeout_ms
    }

    opts = [
      timeout_ms: timeout_ms + 500,
      await_timeout_ms: timeout_ms + 1_000,
      idempotency_key: snapshot_idempotency_key(id, camera_id, fresh?)
    ]

    with {:ok, conn} <- authorize(conn),
         {:ok, command} <- EdgeAgents.command_await(id, "get_snapshot", payload, opts),
         {:ok, snapshot} <- snapshot_result(command) do
      conn
      |> put_resp_content_type(snapshot.content_type)
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("x-sesame-snapshot-source", snapshot.source)
      |> put_resp_header("x-sesame-snapshot-cache", snapshot.cache)
      |> send_resp(200, snapshot.data)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def camera_onvif_events(conn, id, camera_id) do
    conn = fetch_query_params(conn)

    with {:ok, conn} <- authorize(conn),
         {:ok, result} <- EdgeAgents.onvif_events(id, camera_id, conn.params) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def replace_cameras(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         cameras when is_list(cameras) <- body["cameras"],
         {:ok, cameras} <- EdgeAgents.replace_cameras(id, cameras) do
      ControllerHelpers.send_json(conn, 200, %{agentId: id, cameras: cameras})
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_agent_cameras)
    end
  end

  def update_remote_config(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, reason} <- required_reason(body),
         {:ok, config} <- remote_config_payload(body),
         {:ok, result} <-
           EdgeAgents.update_agent_config(id, config, reason, awaited_command_opts(conn, body)) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_agent_remote_config)
    end
  end

  def update_camera_config(conn, id, camera_id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, reason} <- required_reason(body),
         {:ok, camera} <- camera_config_payload(body, camera_id),
         {:ok, result} <-
           EdgeAgents.update_camera_config(
             id,
             camera_id,
             camera,
             reason,
             awaited_command_opts(conn, body)
           ) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_agent_camera_config)
    end
  end

  def delete_camera_config(conn, id, camera_id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_optional_json_object(conn),
         {:ok, reason} <- required_reason(body),
         :ok <- require_delete_confirmation(body, camera_id),
         {:ok, result} <-
           EdgeAgents.delete_camera_config(
             id,
             camera_id,
             reason,
             awaited_command_opts(conn, body)
           ) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def onvif_events_batch(conn, id) do
    with {:ok, conn} <- authorize(conn),
         agent_secret <- bearer_token(conn) || first_header(conn, "x-agent-secret"),
         {:ok, _agent} <- authenticate_agent(conn, "onvif_events", id, agent_secret),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, result} <- EdgeAgents.ingest_onvif_events(id, body) do
      ControllerHelpers.send_json(conn, 202, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :unauthorized)
    end
  end

  def scan_cameras(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_optional_json_object(conn),
         {:ok, result} <- EdgeAgents.command(id, "scan_onvif", body, command_opts(conn, body)) do
      ControllerHelpers.send_json(conn, 202, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def diagnostics(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_optional_json_object(conn),
         {:ok, result} <-
           EdgeAgents.command(id, "collect_diagnostics", body, command_opts(conn, body)) do
      ControllerHelpers.send_json(conn, 202, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def logs(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, result} <- EdgeAgents.logs(id) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def commands(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, result} <- EdgeAgents.commands(id) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def command(conn, id) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         command when is_binary(command) <- body["command"],
         payload <- Map.get(body, "payload", %{}),
         {:ok, result} <- EdgeAgents.command(id, command, payload, command_opts(conn, body)) do
      ControllerHelpers.send_json(conn, 202, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_agent_command)
    end
  end

  def enroll(conn) do
    with {:ok, conn} <- authorize(conn),
         {:ok, body, conn} <- read_json_object(conn),
         {:ok, result} <- enroll_agent(conn, body) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def connect(conn) do
    with {:ok, conn} <- authorize(conn),
         conn <- fetch_query_params(conn),
         agent_id <- first_header(conn, "x-agent-id") || conn.params["agentId"],
         agent_secret <-
           bearer_token(conn) || first_header(conn, "x-agent-secret") ||
             conn.params["agentSecret"],
         {:ok, agent} <- authenticate_agent(conn, "connect", agent_id, agent_secret),
         :ok <- require_websocket_request(conn) do
      socket_opts = %{
        agent: agent,
        remote_address: remote_address(conn),
        user_agent: first_header(conn, "user-agent"),
        base_url: base_url(conn)
      }

      conn
      |> upgrade_adapter(:websocket, {SesameDvr.Web.AgentSocket, socket_opts, timeout: 120_000})
      |> halt()
    else
      {:error, conn, status, message} -> send_license_error(conn, status, message)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :unauthorized)
    end
  end

  defp authorize(conn),
    do: ControllerHelpers.authorize_license(conn, EdgeAgents.license_features())

  defp enroll_agent(conn, body) when is_map(body) do
    key = auth_rate_key(conn, "enroll", body["agentId"] || body["agentName"])

    with :ok <- AuthRateLimiter.check(key),
         {:ok, result} <- EdgeAgents.enroll(body, base_url: base_url(conn)) do
      _ = AuthRateLimiter.record_success(key)
      {:ok, result}
    else
      {:error, reason} = error ->
        if auth_failure_reason?(reason), do: AuthRateLimiter.record_failure(key)
        error
    end
  end

  defp authenticate_agent(conn, scope, agent_id, secret) do
    key = auth_rate_key(conn, scope, agent_id)

    with :ok <- AuthRateLimiter.check(key),
         {:ok, agent} <- EdgeAgents.authenticate(agent_id, secret) do
      _ = AuthRateLimiter.record_success(key)
      {:ok, agent}
    else
      {:error, reason} = error ->
        if auth_failure_reason?(reason), do: AuthRateLimiter.record_failure(key)
        error
    end
  end

  defp auth_rate_key(conn, scope, agent_id) do
    remote = remote_address(conn) || "unknown"
    agent = normalize_rate_key_part(agent_id)
    "#{scope}:#{remote}:#{agent}"
  end

  defp normalize_rate_key_part(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: "-", else: value
  end

  defp normalize_rate_key_part(_value), do: "-"

  defp auth_failure_reason?(reason),
    do:
      reason in [
        :unauthorized,
        :not_found,
        :missing_agent,
        :disabled,
        :enrollment_password_required,
        :agent_not_enrolled
      ]

  defp command_opts(conn, body) when is_map(body) do
    [
      idempotency_key: body["idempotencyKey"] || body[:idempotencyKey],
      timeout_ms: body["timeoutMs"] || body[:timeoutMs],
      base_url: base_url(conn)
    ]
  end

  defp awaited_command_opts(conn, body) when is_map(body) do
    Keyword.put_new(command_opts(conn, body), :await_timeout_ms, 15_000)
  end

  defp required_reason(body) when is_map(body) do
    body
    |> map_get(:reason)
    |> normalized_string()
    |> case do
      nil -> {:error, :agent_config_reason_required}
      reason -> {:ok, reason}
    end
  end

  defp remote_config_payload(body) when is_map(body) do
    config =
      case map_get(body, :config) || map_get(body, :settings) do
        value when is_map(value) -> value
        _other -> Map.drop(body, ["reason", :reason, "confirm", :confirm])
      end

    config =
      Map.drop(config, [
        "idempotencyKey",
        :idempotencyKey,
        "timeoutMs",
        :timeoutMs,
        "awaitTimeoutMs",
        :awaitTimeoutMs
      ])

    if map_size(config) > 0, do: {:ok, config}, else: {:error, :invalid_agent_remote_config}
  end

  defp camera_config_payload(body, camera_id) when is_map(body) and is_binary(camera_id) do
    camera =
      case map_get(body, :camera) do
        value when is_map(value) -> value
        _other -> Map.drop(body, ["reason", :reason, "confirm", :confirm])
      end

    camera =
      camera
      |> Map.drop([
        "idempotencyKey",
        :idempotencyKey,
        "timeoutMs",
        :timeoutMs,
        "awaitTimeoutMs",
        :awaitTimeoutMs
      ])
      |> Map.put("id", camera_id)
      |> Map.put("agentCameraId", camera_id)

    if map_size(camera) > 2, do: {:ok, camera}, else: {:error, :invalid_agent_camera_config}
  end

  defp require_delete_confirmation(body, camera_id) do
    expected = "delete #{camera_id}"

    case normalized_string(map_get(body, :confirm)) do
      ^expected -> :ok
      _other -> {:error, :agent_config_delete_confirmation_required}
    end
  end

  defp snapshot_timeout_ms(value) do
    value
    |> integer_param()
    |> case do
      nil -> 1_500
      ms -> ms
    end
    |> max(100)
    |> min(5_000)
  end

  defp truthy_param?(value) when is_binary(value) do
    normalized = value |> String.trim() |> String.downcase()
    normalized in ["1", "true", "yes", "on"]
  end

  defp truthy_param?(true), do: true
  defp truthy_param?(_value), do: false

  defp integer_param(value) when is_integer(value), do: value

  defp integer_param(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp integer_param(_value), do: nil

  defp normalized_string(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp normalized_string(_value), do: nil

  defp snapshot_idempotency_key(_agent_id, _camera_id, true), do: nil

  defp snapshot_idempotency_key(agent_id, camera_id, false) do
    bucket = System.system_time(:second)
    "snapshot:#{agent_id}:#{camera_id}:#{bucket}"
  end

  defp snapshot_result(command) when is_map(command) do
    attrs = map_get(command, :result) || %{}
    payload = map_get(attrs, :result) || attrs

    with data_base64 when is_binary(data_base64) <- map_get(payload, :dataBase64),
         {:ok, data} <- Base.decode64(data_base64),
         content_type <- snapshot_content_type(map_get(payload, :contentType)),
         true <- String.starts_with?(content_type, "image/") do
      {:ok,
       %{
         data: data,
         content_type: content_type,
         source: to_string(map_get(payload, :source) || "agent"),
         cache: if(map_get(payload, :cacheHit) == true, do: "hit", else: "miss")
       }}
    else
      false -> {:error, :invalid_agent_snapshot}
      _other -> {:error, :invalid_agent_snapshot}
    end
  end

  defp snapshot_result(_command), do: {:error, :invalid_agent_snapshot}

  defp snapshot_content_type(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.split(";", parts: 2)
    |> List.first()
    |> String.downcase()
    |> case do
      "" -> "image/jpeg"
      content_type -> content_type
    end
  end

  defp snapshot_content_type(_value), do: "image/jpeg"

  defp map_get(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp read_json_object(conn) do
    with {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp read_optional_json_object(%{method: "GET"} = conn), do: {:ok, %{}, conn}

  defp read_optional_json_object(conn) do
    case read_body(conn, "") do
      {:ok, "", conn} -> {:ok, %{}, conn}
      {:ok, body, conn} -> decode_json_object(body, conn)
      {:error, reason, conn} -> {:error, reason, conn}
    end
  end

  defp read_body(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_body_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp decode_json_object(body, conn) do
    with {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp base_url(conn) do
    scheme = forwarded_header(conn, "x-forwarded-proto") || Atom.to_string(conn.scheme)
    host = forwarded_header(conn, "x-forwarded-host") || host_with_port(conn)
    scheme <> "://" <> host
  end

  defp host_with_port(conn) do
    default_port? =
      (conn.scheme == :http and conn.port == 80) or (conn.scheme == :https and conn.port == 443)

    if default_port?, do: conn.host, else: "#{conn.host}:#{conn.port}"
  end

  defp forwarded_header(conn, name) do
    conn
    |> get_req_header(name)
    |> List.first()
    |> case do
      value when is_binary(value) ->
        value
        |> String.split(",", parts: 2)
        |> List.first()
        |> String.trim()
        |> case do
          "" -> nil
          header -> header
        end

      _other ->
        nil
    end
  end

  defp first_header(conn, name) do
    conn
    |> get_req_header(name)
    |> List.first()
    |> case do
      value when is_binary(value) ->
        value = String.trim(value)
        if value == "", do: nil, else: value

      _other ->
        nil
    end
  end

  defp bearer_token(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.find_value(fn
      "Bearer " <> token -> String.trim(token)
      "bearer " <> token -> String.trim(token)
      _other -> nil
    end)
  end

  defp require_websocket_request(conn) do
    cond do
      conn.method != "GET" ->
        {:error, :websocket_required}

      not header_contains?(conn, "connection", "upgrade") ->
        {:error, :websocket_required}

      not header_contains?(conn, "upgrade", "websocket") ->
        {:error, :websocket_required}

      first_header(conn, "sec-websocket-key") in [nil, ""] ->
        {:error, :websocket_required}

      first_header(conn, "sec-websocket-version") != "13" ->
        {:error, :websocket_required}

      true ->
        :ok
    end
  end

  defp header_contains?(conn, name, expected) do
    expected = String.downcase(expected)

    conn
    |> get_req_header(name)
    |> Enum.flat_map(fn value ->
      value
      |> String.split(",")
      |> Enum.map(&String.trim/1)
    end)
    |> Enum.any?(&(String.downcase(&1) == expected))
  end

  defp remote_address(conn) do
    forwarded_header(conn, "x-forwarded-for") ||
      forwarded_header(conn, "x-real-ip") ||
      format_remote_ip(conn.remote_ip)
  end

  defp format_remote_ip(nil), do: nil

  defp format_remote_ip(remote_ip) do
    remote_ip
    |> :inet.ntoa()
    |> to_string()
  rescue
    _error -> nil
  end

  defp send_license_error(conn, status, message) do
    ControllerHelpers.send_json(conn, status, %{error: "license_blocked", message: message})
  end

  defp send_error(conn, :not_found),
    do: ControllerHelpers.send_json(conn, 404, %{error: "agent_not_found"})

  defp send_error(conn, :already_exists),
    do: ControllerHelpers.send_json(conn, 409, %{error: "agent_already_exists"})

  defp send_error(conn, :unauthorized),
    do: ControllerHelpers.send_json(conn, 401, %{error: "agent_unauthorized"})

  defp send_error(conn, {:rate_limited, retry_after_seconds}) do
    conn
    |> put_resp_header("retry-after", Integer.to_string(retry_after_seconds))
    |> ControllerHelpers.send_json(429, %{
      error: "agent_auth_rate_limited",
      retryAfterSeconds: retry_after_seconds
    })
  end

  defp send_error(conn, :disabled),
    do: ControllerHelpers.send_json(conn, 403, %{error: "agent_disabled"})

  defp send_error(conn, {:capability_disabled, capability}) do
    ControllerHelpers.send_json(conn, 403, %{
      error: "agent_capability_disabled",
      capability: capability
    })
  end

  defp send_error(conn, :missing_agent),
    do: ControllerHelpers.send_json(conn, 422, %{error: "agent_required"})

  defp send_error(conn, :enrollment_password_required),
    do: ControllerHelpers.send_json(conn, 403, %{error: "agent_enrollment_password_required"})

  defp send_error(conn, :agent_not_enrolled),
    do: ControllerHelpers.send_json(conn, 409, %{error: "agent_not_enrolled"})

  defp send_error(conn, :offline),
    do: ControllerHelpers.send_json(conn, 503, %{error: "agent_offline"})

  defp send_error(conn, :agent_command_timeout),
    do: ControllerHelpers.send_json(conn, 504, %{error: "agent_command_timeout"})

  defp send_error(conn, :invalid_agent_snapshot),
    do: ControllerHelpers.send_json(conn, 502, %{error: "invalid_agent_snapshot"})

  defp send_error(conn, {:agent_command_failed, command}) do
    ControllerHelpers.send_json(conn, 502, %{
      error: "agent_command_failed",
      command: command
    })
  end

  defp send_error(conn, :invalid_json),
    do: ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

  defp send_error(conn, :invalid_json_object),
    do: ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})

  defp send_error(conn, :body_too_large),
    do: ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})

  defp send_error(conn, :invalid_password),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_password"})

  defp send_error(conn, :invalid_agent_cameras),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_cameras"})

  defp send_error(conn, :invalid_agent_camera_config),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_camera_config"})

  defp send_error(conn, :invalid_agent_remote_config),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_remote_config"})

  defp send_error(conn, :agent_config_reason_required),
    do: ControllerHelpers.send_json(conn, 422, %{error: "agent_config_reason_required"})

  defp send_error(conn, :agent_config_delete_confirmation_required),
    do:
      ControllerHelpers.send_json(conn, 422, %{
        error: "agent_config_delete_confirmation_required"
      })

  defp send_error(conn, :invalid_agent_command),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_command"})

  defp send_error(conn, :invalid_agent_onvif_events),
    do: ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent_onvif_events"})

  defp send_error(conn, :agent_onvif_batch_too_large),
    do: ControllerHelpers.send_json(conn, 413, %{error: "agent_onvif_batch_too_large"})

  defp send_error(conn, :websocket_required),
    do: ControllerHelpers.send_json(conn, 426, %{error: "websocket_upgrade_required"})

  defp send_error(conn, {:invalid_agent_onvif_event, index, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_agent_onvif_event",
      index: index,
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:invalid_agent, reason}) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_agent", reason: inspect(reason)})
  end

  defp send_error(conn, {:invalid_agent_camera, index, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_agent_camera",
      index: index,
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:unknown_agent_fields, fields}) do
    ControllerHelpers.send_json(conn, 422, %{error: "unknown_agent_fields", fields: fields})
  end

  defp send_error(conn, {:persist_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "config_persist_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end

  defp send_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "agent_management_failed",
      reason: inspect(reason)
    })
  end
end
