defmodule SesameDvr.Ingest.PushEndpoint do
  @moduledoc false

  def publish_url(stream_name, token, opts \\ [])
      when is_binary(stream_name) and is_binary(token) and is_list(opts) do
    publish_root_url(opts[:base_url]) <> "/" <> stream_name <> "?token=" <> token
  end

  def pull_url(stream_name, opts \\ []) when is_binary(stream_name) and is_list(opts) do
    pull_root_url(opts[:base_url]) <> "/" <> stream_name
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
end
