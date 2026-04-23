defmodule SimpleMediaServer.SRS.Client do
  @moduledoc false

  @default_stream_count 1_000

  def stream_present?(api_url, stream_name, timeout_ms)
      when is_binary(api_url) and is_binary(stream_name) and is_integer(timeout_ms) do
    with :ok <- ensure_http_client_started(),
         {:ok, body} <- get(streams_url(api_url), timeout_ms),
         {:ok, decoded} <- Jason.decode(body),
         :ok <- check_srs_response(decoded) do
      {:ok, stream_present_in_response?(decoded, stream_name)}
    end
  end

  def stream_present_in_response?(%{"streams" => streams}, stream_name)
      when is_list(streams) and is_binary(stream_name) do
    Enum.any?(streams, &stream_matches?(&1, stream_name))
  end

  def stream_present_in_response?(_decoded, _stream_name), do: false

  def stream_name_from_rtmp_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{path: path} when is_binary(path) ->
        path
        |> String.split("/", trim: true)
        |> List.last()

      _other ->
        nil
    end
  end

  def stream_name_from_rtmp_url(_url), do: nil

  defp stream_matches?(%{"name" => stream_name}, stream_name), do: true
  defp stream_matches?(_stream, _stream_name), do: false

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
