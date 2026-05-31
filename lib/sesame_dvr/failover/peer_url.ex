defmodule SesameDvr.Failover.PeerUrl do
  @moduledoc false

  @sensitive_query_keys MapSet.new(["token", "auth", "access_token", "management_token"])

  defstruct url: nil,
            scheme: nil,
            host: nil,
            port: nil,
            base_url: nil,
            stream_name: nil,
            token: nil

  def parse(nil), do: {:ok, nil}
  def parse(""), do: {:ok, nil}

  def parse(url) when is_binary(url) do
    uri = URI.parse(url)

    with :ok <- validate_scheme(uri.scheme),
         :ok <- validate_host(uri.host),
         {:ok, stream_name} <- stream_name_from_path(uri.path) do
      {:ok,
       %__MODULE__{
         url: url,
         scheme: uri.scheme,
         host: uri.host,
         port: uri.port,
         base_url: base_url(uri),
         stream_name: stream_name,
         token: query_token(uri.query)
       }}
    end
  rescue
    _error -> {:error, :invalid_failover_peer_url}
  end

  def parse(_url), do: {:error, :invalid_failover_peer_url}

  def health_url(%__MODULE__{} = peer), do: endpoint_url(peer, ["health"])

  def recording_status_url(%__MODULE__{} = peer), do: camera_url(peer, "recording_status.json")

  def timeline_ranges_url(%__MODULE__{} = peer), do: camera_url(peer, "timeline_ranges.json")

  def dvr_playlist_url(%__MODULE__{} = peer), do: camera_url(peer, "dvr.m3u8")

  def dvr_playlist_url(%__MODULE__{} = peer, from_unix, to_unix)
      when is_integer(from_unix) and is_integer(to_unix) do
    peer
    |> dvr_playlist_url()
    |> append_query([
      {"start", iso8601(from_unix)},
      {"end", iso8601(to_unix)}
    ])
  end

  def segments_url(%__MODULE__{} = peer, from_unix, to_unix)
      when is_integer(from_unix) and is_integer(to_unix) do
    endpoint_url(peer, ["segments"], [
      {"from", Integer.to_string(from_unix)},
      {"to", Integer.to_string(to_unix)}
    ])
  end

  def repair_ack_url(%__MODULE__{} = peer), do: endpoint_url(peer, ["repair-ack"])

  def media_url(%__MODULE__{} = peer, path_or_url) when is_binary(path_or_url) do
    url =
      case URI.parse(path_or_url) do
        %URI{scheme: scheme} when scheme in ["http", "https"] ->
          path_or_url

        %URI{path: "/" <> _rest} ->
          peer.base_url <> path_or_url

        _other ->
          peer.base_url <> "/" <> path_or_url
      end

    append_token_once(url, peer.token)
  end

  def mask(url) when is_binary(url) do
    uri = URI.parse(url)

    query =
      uri.query
      |> URI.decode_query()
      |> Enum.map(fn {key, value} ->
        if MapSet.member?(@sensitive_query_keys, String.downcase(key)) do
          {key, "***"}
        else
          {key, value}
        end
      end)
      |> URI.encode_query()

    %{uri | query: empty_to_nil(query)}
    |> URI.to_string()
  rescue
    _error -> url
  end

  def mask(url), do: url

  defp validate_scheme(scheme) when scheme in ["http", "https"], do: :ok
  defp validate_scheme(_scheme), do: {:error, :invalid_failover_peer_url}

  defp validate_host(host) when is_binary(host) and host != "", do: :ok
  defp validate_host(_host), do: {:error, :invalid_failover_peer_url}

  defp stream_name_from_path(path) when is_binary(path) do
    parts =
      path
      |> String.trim_leading("/")
      |> String.split("/", trim: true)

    case parts do
      ["api", "failover", "streams", stream_name] ->
        stream_name = URI.decode(stream_name)

        if stream_name != "" do
          {:ok, stream_name}
        else
          {:error, :invalid_failover_peer_url}
        end

      _other ->
        {:error, :invalid_failover_peer_url}
    end
  end

  defp stream_name_from_path(_path), do: {:error, :invalid_failover_peer_url}

  defp base_url(%URI{} = uri) do
    default_port? =
      (uri.scheme == "http" and uri.port in [nil, 80]) or
        (uri.scheme == "https" and uri.port in [nil, 443])

    if default_port? do
      "#{uri.scheme}://#{uri.host}"
    else
      "#{uri.scheme}://#{uri.host}:#{uri.port}"
    end
  end

  defp query_token(nil), do: nil

  defp query_token(query) do
    query
    |> URI.decode_query()
    |> then(&(Map.get(&1, "token") || Map.get(&1, "auth") || Map.get(&1, "access_token")))
    |> empty_to_nil()
  end

  defp endpoint_url(%__MODULE__{} = peer, suffix_parts, extra_query \\ []) do
    path =
      ["api", "failover", "streams", URI.encode(peer.stream_name, &URI.char_unreserved?/1)] ++
        suffix_parts

    "#{peer.base_url}/#{Enum.join(path, "/")}"
    |> append_query(extra_query)
    |> append_token(peer.token)
  end

  defp camera_url(%__MODULE__{} = peer, resource) do
    camera = URI.encode(peer.stream_name, &URI.char_unreserved?/1)

    append_token("#{peer.base_url}/#{camera}/#{resource}", peer.token)
  end

  defp append_token(url, nil), do: url
  defp append_token(url, ""), do: url

  defp append_token(url, token) do
    separator = if String.contains?(url, "?"), do: "&", else: "?"
    "#{url}#{separator}token=#{URI.encode_www_form(token)}"
  end

  defp append_token_once(url, nil), do: url
  defp append_token_once(url, ""), do: url

  defp append_token_once(url, token) do
    if token_query_present?(url) do
      url
    else
      append_token(url, token)
    end
  end

  defp token_query_present?(url) do
    url
    |> URI.parse()
    |> Map.get(:query)
    |> case do
      query when is_binary(query) ->
        query
        |> URI.decode_query()
        |> Map.keys()
        |> Enum.any?(&(String.downcase(&1) in ["token", "auth", "access_token"]))

      _other ->
        false
    end
  rescue
    _error -> false
  end

  defp append_query(url, []), do: url

  defp append_query(url, query) do
    separator = if String.contains?(url, "?"), do: "&", else: "?"
    url <> separator <> URI.encode_query(query)
  end

  defp iso8601(unix) when is_integer(unix) do
    unix
    |> DateTime.from_unix!()
    |> DateTime.to_iso8601()
  end

  defp empty_to_nil(nil), do: nil
  defp empty_to_nil(""), do: nil
  defp empty_to_nil(value), do: value
end
