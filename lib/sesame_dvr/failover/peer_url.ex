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

  defp endpoint_url(%__MODULE__{} = peer, suffix_parts) do
    path =
      ["api", "failover", "streams", URI.encode(peer.stream_name, &URI.char_unreserved?/1)] ++
        suffix_parts

    append_token("#{peer.base_url}/#{Enum.join(path, "/")}", peer.token)
  end

  defp camera_url(%__MODULE__{} = peer, resource) do
    camera = URI.encode(peer.stream_name, &URI.char_unreserved?/1)

    append_token("#{peer.base_url}/#{camera}/#{resource}", peer.token)
  end

  defp append_token(url, nil), do: url
  defp append_token(url, ""), do: url
  defp append_token(url, token), do: "#{url}?token=#{URI.encode_www_form(token)}"

  defp empty_to_nil(nil), do: nil
  defp empty_to_nil(""), do: nil
  defp empty_to_nil(value), do: value
end
