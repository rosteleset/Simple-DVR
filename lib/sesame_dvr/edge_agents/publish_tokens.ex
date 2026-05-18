defmodule SesameDvr.EdgeAgents.PublishTokens do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.Camera
  alias SesameDvr.Web.ManagementToken

  @default_ttl_ms 10 * 60_000
  @max_ttl_ms 24 * 60 * 60_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{tokens: %{}, stream_index: %{}}, name: __MODULE__)
  end

  def issue_agent_token(%Camera{} = camera, opts \\ []) when is_list(opts) do
    GenServer.call(__MODULE__, {:issue_agent_token, camera, opts})
  end

  def verify(stream_name, token, attrs \\ [])
      when is_binary(stream_name) and is_binary(token) and is_list(attrs) do
    GenServer.call(__MODULE__, {:verify, stream_name, token, attrs})
  catch
    :exit, _reason -> {:error, :publish_token_store_unavailable}
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:issue_agent_token, camera, opts}, _from, state) do
    ttl_ms = ttl_ms(opts[:ttl_ms])
    now_ms = System.system_time(:millisecond)
    expires_at_ms = now_ms + ttl_ms
    token = ManagementToken.generate()
    token_hash = token_hash(token)
    stream_name = camera.push.stream_name
    session_key = session_key(camera)

    entry = %{
      tokenHash: token_hash,
      cameraName: camera.name,
      streamName: stream_name,
      publisherKind: "agent",
      agentId: camera.push.agent_id,
      agentCameraId: camera.push.agent_camera_id,
      issuedAt: now_iso8601(),
      expiresAt: iso8601_from_ms(expires_at_ms),
      expiresAtMs: expires_at_ms,
      ttlMs: ttl_ms
    }

    state =
      state
      |> drop_expired(now_ms)
      |> replace_session_token(session_key, token_hash)
      |> put_in([:tokens, token_hash], entry)
      |> put_in([:stream_index, session_key], token_hash)

    {:reply, {:ok, Map.put(entry, :token, token)}, state}
  end

  @impl true
  def handle_call({:verify, stream_name, token, attrs}, _from, state) do
    now_ms = System.system_time(:millisecond)
    state = drop_expired(state, now_ms)
    token_hash = token_hash(token)

    result =
      case Map.get(state.tokens, token_hash) do
        nil ->
          {:error, :invalid_publish_token}

        %{streamName: ^stream_name, expiresAtMs: expires_at_ms} = entry
        when expires_at_ms >= now_ms ->
          if attrs_match?(entry, attrs) do
            {:ok, public_entry(entry)}
          else
            {:error, :publish_token_scope_mismatch}
          end

        %{streamName: ^stream_name} ->
          {:error, :expired_publish_token}

        _entry ->
          {:error, :publish_token_scope_mismatch}
      end

    {:reply, result, state}
  end

  defp replace_session_token(state, session_key, token_hash) do
    case Map.get(state.stream_index, session_key) do
      old_hash when is_binary(old_hash) and old_hash != token_hash ->
        update_in(state.tokens, &Map.delete(&1, old_hash))

      _other ->
        state
    end
  end

  defp drop_expired(state, now_ms) do
    tokens =
      Map.reject(state.tokens, fn {_hash, entry} ->
        Map.get(entry, :expiresAtMs, 0) < now_ms
      end)

    stream_index =
      Map.reject(state.stream_index, fn {_session_key, hash} ->
        not Map.has_key?(tokens, hash)
      end)

    %{state | tokens: tokens, stream_index: stream_index}
  end

  defp attrs_match?(entry, attrs) do
    Enum.all?(attrs, fn
      {:publisher_kind, value} -> blank_or_match?(value, entry.publisherKind)
      {:agent_id, value} -> blank_or_match?(value, entry.agentId)
      {:agent_camera_id, value} -> blank_or_match?(value, entry.agentCameraId)
      {:camera_name, value} -> blank_or_match?(value, entry.cameraName)
      _other -> true
    end)
  end

  defp blank_or_match?(nil, _expected), do: true
  defp blank_or_match?("", _expected), do: true
  defp blank_or_match?(value, expected), do: to_string(value) == to_string(expected)

  defp public_entry(entry) do
    entry
    |> Map.drop([:tokenHash, :expiresAtMs])
    |> Map.new()
  end

  defp ttl_ms(nil), do: configured_ttl_ms()
  defp ttl_ms(value) when is_integer(value), do: value |> max(30_000) |> min(@max_ttl_ms)

  defp ttl_ms(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> ttl_ms(int)
      _other -> configured_ttl_ms()
    end
  end

  defp ttl_ms(_value), do: configured_ttl_ms()

  defp configured_ttl_ms do
    Application.get_env(:sesame_dvr, :edge_agent_publish_token_ttl_ms, @default_ttl_ms)
    |> ttl_ms_from_config()
  end

  defp ttl_ms_from_config(value) when is_integer(value),
    do: value |> max(30_000) |> min(@max_ttl_ms)

  defp ttl_ms_from_config(_value), do: @default_ttl_ms

  defp session_key(%Camera{} = camera) do
    Enum.join([camera.push.agent_id, camera.push.agent_camera_id, camera.push.stream_name], "|")
  end

  defp token_hash(token) do
    :crypto.hash(:sha256, token)
    |> Base.url_encode64(padding: false)
  end

  defp iso8601_from_ms(ms) do
    ms
    |> DateTime.from_unix!(:millisecond)
    |> DateTime.to_iso8601()
  end

  defp now_iso8601 do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
