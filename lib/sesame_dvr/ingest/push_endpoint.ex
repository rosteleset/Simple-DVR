defmodule SesameDvr.Ingest.PushEndpoint do
  @moduledoc false

  @default_srt_base_port 10_080
  @default_srt_port_range 20_000
  @default_srt_latency_ms 120

  def publish_url(stream_name, token, opts \\ [])
      when is_binary(stream_name) and is_binary(token) and is_list(opts) do
    case transport(opts) do
      "srt" -> srt_url(stream_name, :caller, opts)
      _rtmp -> publish_root_url(opts[:base_url]) <> "/" <> stream_name <> "?token=" <> token
    end
  end

  def pull_url(stream_name, opts \\ []) when is_binary(stream_name) and is_list(opts) do
    case transport(opts) do
      "srt" -> srt_url(stream_name, :listener, opts)
      _rtmp -> pull_root_url(opts[:base_url]) <> "/" <> stream_name
    end
  end

  def publish_root_url(base_url \\ nil) do
    case configured_publish_root_url() do
      root when is_binary(root) ->
        root

      nil ->
        base_url_to_rtmp_root(base_url)
    end
  end

  def pull_root_url(base_url \\ nil) do
    case configured_pull_root_url() do
      root when is_binary(root) ->
        root

      nil ->
        publish_root_url(base_url)
    end
  end

  defp configured_publish_root_url do
    [
      System.get_env("SESAME_DVR_RTMP_PUBLISH_BASE_URL"),
      Application.get_env(:sesame_dvr, :rtmp_publish_base_url)
    ]
    |> Enum.find_value(fn
      value when is_binary(value) ->
        normalize_root_url(value)

      _other ->
        nil
    end)
  end

  defp configured_pull_root_url do
    [
      System.get_env("SESAME_DVR_RTMP_PULL_BASE_URL"),
      Application.get_env(:sesame_dvr, :rtmp_pull_base_url)
    ]
    |> Enum.find_value(fn
      value when is_binary(value) ->
        normalize_root_url(value)

      _other ->
        nil
    end)
  end

  defp normalize_root_url(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.trim_trailing("/")
    |> case do
      "" -> nil
      root -> root
    end
  end

  defp base_url_to_rtmp_root(base_url) when is_binary(base_url) do
    case URI.parse(base_url) do
      %URI{host: host} when is_binary(host) and host != "" -> "rtmp://#{host}/push"
      _other -> default_publish_root_url()
    end
  rescue
    _error -> default_publish_root_url()
  end

  defp base_url_to_rtmp_root(_base_url), do: default_publish_root_url()

  defp default_publish_root_url do
    "rtmp://127.0.0.1/push"
  end

  defp transport(opts) do
    opts
    |> Keyword.get(:transport, "rtmp")
    |> to_string()
    |> String.trim()
    |> String.downcase()
    |> case do
      "srt" -> "srt"
      _other -> "rtmp"
    end
  end

  defp srt_url(stream_name, mode, opts) do
    host = srt_host(mode, opts[:base_url])
    port = srt_port(stream_name)

    query =
      [
        {"mode", Atom.to_string(mode)},
        {"transtype", "live"},
        {"latency", Integer.to_string(srt_latency_ms() * 1_000)},
        {"pkt_size", "1316"},
        {"streamid", "sesame:stream=#{stream_name}"}
      ]
      |> maybe_add_srt_passphrase()
      |> URI.encode_query()

    URI.to_string(%URI{scheme: "srt", host: host, port: port, query: query})
  end

  defp srt_host(:listener, _base_url), do: configured_srt_bind_host() || "0.0.0.0"

  defp srt_host(:caller, base_url) do
    configured_srt_publish_host() || host_from_base_url(base_url) || "127.0.0.1"
  end

  defp srt_port(stream_name) do
    base = configured_srt_base_port()
    range = configured_srt_port_range()

    case srt_stream_index(stream_name) do
      index when is_integer(index) and index >= 0 and index < range ->
        base + index

      _other ->
        base + rem(stable_stream_hash(stream_name), range)
    end
  end

  defp srt_stream_index(stream_name) do
    SesameDvr.Config.Store.get().cameras
    |> Enum.flat_map(fn
      %{source_type: "push", push: %{transport: "srt", stream_name: name}} when is_binary(name) ->
        [name]

      _other ->
        []
    end)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.find_index(&(&1 == stream_name))
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp stable_stream_hash(stream_name) do
    :sha256
    |> :crypto.hash(stream_name)
    |> binary_part(0, 4)
    |> :binary.decode_unsigned()
  end

  defp maybe_add_srt_passphrase(query) do
    case configured_srt_passphrase() do
      passphrase when is_binary(passphrase) ->
        query ++
          [{"passphrase", passphrase}, {"pbkeylen", Integer.to_string(configured_srt_pbkeylen())}]

      nil ->
        query
    end
  end

  defp configured_srt_publish_host do
    configured_string([
      System.get_env("SESAME_DVR_SRT_PUBLISH_HOST"),
      Application.get_env(:sesame_dvr, :srt_publish_host)
    ])
  end

  defp configured_srt_bind_host do
    configured_string([
      System.get_env("SESAME_DVR_SRT_BIND_HOST"),
      Application.get_env(:sesame_dvr, :srt_bind_host)
    ])
  end

  defp configured_srt_passphrase do
    configured_string([
      System.get_env("SESAME_DVR_SRT_PASSPHRASE"),
      Application.get_env(:sesame_dvr, :srt_passphrase)
    ])
  end

  defp configured_srt_base_port do
    configured_integer(
      [
        System.get_env("SESAME_DVR_SRT_BASE_PORT"),
        Application.get_env(:sesame_dvr, :srt_base_port)
      ],
      @default_srt_base_port
    )
  end

  defp configured_srt_port_range do
    configured_integer(
      [
        System.get_env("SESAME_DVR_SRT_PORT_RANGE"),
        Application.get_env(:sesame_dvr, :srt_port_range)
      ],
      @default_srt_port_range
    )
    |> max(1)
  end

  defp srt_latency_ms do
    configured_integer(
      [
        System.get_env("SESAME_DVR_SRT_LATENCY_MS"),
        Application.get_env(:sesame_dvr, :srt_latency_ms)
      ],
      @default_srt_latency_ms
    )
    |> max(20)
  end

  defp configured_srt_pbkeylen do
    configured_integer(
      [
        System.get_env("SESAME_DVR_SRT_PBKEYLEN"),
        Application.get_env(:sesame_dvr, :srt_pbkeylen)
      ],
      16
    )
    |> case do
      value when value in [16, 24, 32] -> value
      _other -> 16
    end
  end

  defp configured_string(values) do
    Enum.find_value(values, fn
      value when is_binary(value) ->
        value
        |> String.trim()
        |> case do
          "" -> nil
          trimmed -> trimmed
        end

      _other ->
        nil
    end)
  end

  defp configured_integer(values, default) do
    Enum.find_value(values, fn
      value when is_integer(value) ->
        value

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} -> parsed
          _other -> nil
        end

      _other ->
        nil
    end) || default
  end

  defp host_from_base_url(base_url) when is_binary(base_url) do
    case URI.parse(base_url) do
      %URI{host: host} when is_binary(host) and host != "" -> host
      _other -> nil
    end
  rescue
    _error -> nil
  end

  defp host_from_base_url(_base_url), do: nil
end
