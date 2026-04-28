defmodule SimpleMediaServer.SRS.Client do
  @moduledoc false

  alias SimpleMediaServer.SRS.StreamName

  @client_extra_keys MapSet.new([
                       "args",
                       "flashver",
                       "param",
                       "schema",
                       "server",
                       "service"
                     ])
  @default_stream_count 1_000
  @default_client_count 1_000

  def list_streams(api_url, timeout_ms)
      when is_binary(api_url) and is_integer(timeout_ms) do
    with :ok <- ensure_http_client_started(),
         {:ok, body} <- get(streams_url(api_url), timeout_ms),
         {:ok, decoded} <- Jason.decode(body),
         :ok <- check_srs_response(decoded) do
      streams_in_response(decoded)
    end
  end

  def list_stream_names(api_url, timeout_ms)
      when is_binary(api_url) and is_integer(timeout_ms) do
    with :ok <- ensure_http_client_started(),
         {:ok, body} <- get(streams_url(api_url), timeout_ms),
         {:ok, decoded} <- Jason.decode(body),
         :ok <- check_srs_response(decoded) do
      stream_names_in_response(decoded)
    end
  end

  def list_clients(api_url, timeout_ms)
      when is_binary(api_url) and is_integer(timeout_ms) do
    with :ok <- ensure_http_client_started(),
         {:ok, body} <- get(clients_url(api_url), timeout_ms),
         {:ok, decoded} <- Jason.decode(body),
         :ok <- check_srs_response(decoded) do
      clients_in_response(decoded)
    end
  end

  def stream_present?(api_url, stream_name, timeout_ms)
      when is_binary(api_url) and is_binary(stream_name) and is_integer(timeout_ms) do
    with {:ok, streams} <- list_streams(api_url, timeout_ms) do
      {:ok, Enum.any?(streams, &(&1.name == stream_name))}
    end
  end

  def stream_present_in_response?(%{"streams" => streams}, stream_name)
      when is_list(streams) and is_binary(stream_name) do
    Enum.any?(streams, &stream_matches?(&1, stream_name))
  end

  def stream_present_in_response?(_decoded, _stream_name), do: false

  def streams_in_response(%{"streams" => streams}) when is_list(streams) do
    {:ok,
     streams
     |> Enum.flat_map(&normalize_stream/1)
     |> Enum.sort_by(& &1.name)}
  end

  def streams_in_response(_decoded), do: {:ok, []}

  def stream_names_in_response(%{"streams" => streams}) when is_list(streams) do
    {:ok,
     streams
     |> Enum.flat_map(fn
       %{"name" => name} when is_binary(name) -> [name]
       _stream -> []
     end)
     |> MapSet.new()}
  end

  def stream_names_in_response(_decoded), do: {:ok, MapSet.new()}

  def clients_in_response(%{"clients" => clients}) when is_list(clients) do
    {:ok,
     clients
     |> Enum.flat_map(&normalize_client/1)
     |> Enum.sort_by(&{&1.stream || "", &1.ip || "", &1.id || ""})}
  end

  def clients_in_response(_decoded), do: {:ok, []}

  def playback_sessions(sessions) when is_list(sessions) do
    Enum.reject(sessions, &publisher_session?/1)
  end

  def publisher_session_count(sessions) when is_list(sessions) do
    Enum.count(sessions, &publisher_session?/1)
  end

  def stream_name_from_rtmp_url(url), do: StreamName.from_rtmp_url(url)

  defp stream_matches?(%{"name" => stream_name}, stream_name), do: true
  defp stream_matches?(_stream, _stream_name), do: false

  defp normalize_stream(%{"name" => name} = stream) when is_binary(name) do
    kbps = map_value(stream["kbps"])
    publish = map_value(stream["publish"])
    clients = integer_value(stream["clients"])
    publish_active = boolean_value(publish["active"])
    publisher_clients = if publish_active and clients > 0, do: 1, else: 0

    [
      %{
        name: name,
        id: string_or_nil(stream["id"]),
        app: string_or_nil(stream["app"]),
        url: string_or_nil(stream["url"]),
        clients: clients,
        viewerClients: max(clients - publisher_clients, 0),
        publisherClients: publisher_clients,
        frames: integer_value(stream["frames"]),
        recvBytes: integer_value(stream["recv_bytes"]),
        sendBytes: integer_value(stream["send_bytes"]),
        recvKbps: integer_value(kbps["recv_30s"]),
        sendKbps: integer_value(kbps["send_30s"]),
        publishActive: publish_active,
        liveMs: integer_value(stream["live_ms"]),
        video: normalize_video(stream["video"]),
        audio: normalize_audio(stream["audio"])
      }
    ]
  end

  defp normalize_stream(_stream), do: []

  defp normalize_client(%{} = client) do
    kbps = map_value(client["kbps"])

    [
      %{
        protocol: "srs",
        id: text_or_nil(client["id"]),
        ip: string_or_nil(client["ip"]),
        stream: client_stream_name(client),
        app: client_app(client),
        vhost: string_or_nil(client["vhost"]),
        type: string_or_nil(client["type"]),
        url: string_or_nil(client["url"]),
        pageUrl: string_or_nil(client["pageUrl"]),
        tcUrl: string_or_nil(client["tcUrl"]),
        swfUrl: string_or_nil(client["swfUrl"]),
        publish: client_publish?(client),
        aliveMs: integer_value(client["alive"]),
        recvBytes: integer_value(client["recv_bytes"]),
        sendBytes: integer_value(client["send_bytes"]),
        recvKbps: integer_value(kbps["recv_30s"] || client["recv_kbps"]),
        sendKbps: integer_value(kbps["send_30s"] || client["send_kbps"]),
        extra: client_extra(client)
      }
    ]
  end

  defp normalize_client(_client), do: []

  defp normalize_video(%{} = video) do
    %{
      codec: string_or_nil(video["codec"]),
      profile: string_or_nil(video["profile"]),
      level: string_or_nil(video["level"]),
      width: integer_value(video["width"]),
      height: integer_value(video["height"])
    }
  end

  defp normalize_video(_video), do: nil

  defp normalize_audio(%{} = audio) do
    %{
      codec: string_or_nil(audio["codec"]),
      sampleRate: integer_value(audio["sample_rate"]),
      channel: integer_value(audio["channel"])
    }
  end

  defp normalize_audio(_audio), do: nil

  defp client_stream_name(client) do
    string_or_nil(client["stream"]) ||
      query_param(client["url"], "stream") ||
      query_param(client["pageUrl"], "stream") ||
      StreamName.from_rtmp_url(client["url"]) ||
      stream_from_tc_url(client["tcUrl"])
  end

  defp stream_from_tc_url(url) when is_binary(url) do
    url
    |> URI.parse()
    |> Map.get(:path)
    |> case do
      path when is_binary(path) ->
        path
        |> String.split("/", trim: true)
        |> List.last()

      _other ->
        nil
    end
  rescue
    _error -> nil
  end

  defp stream_from_tc_url(_url), do: nil

  defp client_app(client) do
    string_or_nil(client["app"]) ||
      query_param(client["url"], "app") ||
      query_param(client["pageUrl"], "app") ||
      app_from_url(client["url"]) ||
      app_from_url(client["tcUrl"])
  end

  defp app_from_url(url) when is_binary(url) do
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

  defp app_from_url(_url), do: nil

  defp query_param(url, key) when is_binary(url) do
    url
    |> URI.parse()
    |> Map.get(:query)
    |> case do
      query when is_binary(query) ->
        query
        |> URI.decode_query()
        |> Map.get(key)
        |> string_or_nil()

      _other ->
        nil
    end
  rescue
    _error -> nil
  end

  defp query_param(_url, _key), do: nil

  defp client_publish?(client) do
    boolean_value(client["publish"]) ||
      client["type"]
      |> to_string()
      |> String.downcase()
      |> String.contains?("publish")
  end

  defp publisher_session?(%{publish: true}), do: true

  defp publisher_session?(%{type: type}) when is_binary(type) do
    type
    |> String.downcase()
    |> String.contains?("publish")
  end

  defp publisher_session?(_session), do: false

  defp client_extra(client) do
    client
    |> Enum.filter(fn {key, value} ->
      MapSet.member?(@client_extra_keys, key) and primitive?(value)
    end)
    |> Map.new()
  end

  defp map_value(%{} = value), do: value
  defp map_value(_value), do: %{}

  defp string_or_nil(value) when is_binary(value), do: value
  defp string_or_nil(_value), do: nil

  defp text_or_nil(value) when is_binary(value), do: value
  defp text_or_nil(value) when is_integer(value), do: Integer.to_string(value)
  defp text_or_nil(_value), do: nil

  defp integer_value(value) when is_integer(value), do: value

  defp integer_value(value) when is_float(value), do: trunc(value)

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} -> parsed
      _other -> 0
    end
  end

  defp integer_value(_value), do: 0

  defp boolean_value(value) when is_boolean(value), do: value
  defp boolean_value(_value), do: false

  defp primitive?(value)
       when is_binary(value) or is_integer(value) or is_float(value) or is_boolean(value),
       do: true

  defp primitive?(_value), do: false

  defp check_srs_response(%{"code" => 0}), do: :ok
  defp check_srs_response(%{"code" => code}), do: {:error, {:srs_code, code}}
  defp check_srs_response(_decoded), do: :ok

  defp streams_url(api_url) do
    api_url = String.trim_trailing(api_url, "/")
    "#{api_url}/api/v1/streams/?start=0&count=#{@default_stream_count}"
  end

  defp clients_url(api_url) do
    api_url = String.trim_trailing(api_url, "/")
    "#{api_url}/api/v1/clients/?start=0&count=#{@default_client_count}"
  end

  defp ensure_http_client_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :inets}} -> :ok
      {:error, reason} -> {:error, {:inets, reason}}
    end
  end

  defp get(url, timeout_ms) do
    timeout_ms = max(timeout_ms, 100)

    request = {String.to_charlist(url), []}
    http_options = [timeout: timeout_ms, connect_timeout: timeout_ms]
    options = [body_format: :binary]

    case :httpc.request(:get, request, http_options, options) do
      {:ok, {{_version, status, _reason}, _headers, body}} when status in 200..299 ->
        {:ok, body}

      {:ok, {{_version, status, reason}, _headers, _body}} ->
        {:error, {:http_status, status, reason}}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
