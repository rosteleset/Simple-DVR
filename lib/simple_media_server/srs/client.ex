defmodule SimpleMediaServer.SRS.Client do
  @moduledoc false

  alias SimpleMediaServer.SRS.StreamName

  @default_stream_count 1_000

  def list_streams(api_url, timeout_ms)
      when is_binary(api_url) and is_integer(timeout_ms) do
    with :ok <- ensure_http_client_started(),
         {:ok, body} <- get(streams_url(api_url), timeout_ms),
         {:ok, decoded} <- Jason.decode(body),
         :ok <- check_srs_response(decoded) do
      streams_in_response(decoded)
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

  defp map_value(%{} = value), do: value
  defp map_value(_value), do: %{}

  defp string_or_nil(value) when is_binary(value), do: value
  defp string_or_nil(_value), do: nil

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

  defp check_srs_response(%{"code" => 0}), do: :ok
  defp check_srs_response(%{"code" => code}), do: {:error, {:srs_code, code}}
  defp check_srs_response(_decoded), do: :ok

  defp streams_url(api_url) do
    api_url = String.trim_trailing(api_url, "/")
    "#{api_url}/api/v1/streams/?start=0&count=#{@default_stream_count}"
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
