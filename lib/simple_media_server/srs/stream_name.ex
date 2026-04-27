defmodule SimpleMediaServer.SRS.StreamName do
  @moduledoc false

  @safe_segment ~r/^[A-Za-z0-9_-]+$/

  def safe(camera_name) when is_binary(camera_name) do
    slug =
      camera_name
      |> String.trim()
      |> String.replace(~r/[^A-Za-z0-9_-]+/, "-")
      |> String.trim("-")

    if slug == "" do
      "s_#{hash(camera_name)}"
    else
      slug
    end
  end

  def safe(_camera_name), do: "s_unknown"

  def normalize_rtmp_push_url(nil, _camera_name), do: nil
  def normalize_rtmp_push_url("", _camera_name), do: nil

  def normalize_rtmp_push_url(url, camera_name) when is_binary(url) do
    stream_name = from_rtmp_url(url)

    if is_binary(stream_name) and safe_segment?(stream_name) do
      url
    else
      replace_stream_name(url, safe(camera_name))
    end
  end

  def normalize_rtmp_push_url(_url, _camera_name), do: nil

  def from_rtmp_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{path: path} when is_binary(path) ->
        path
        |> String.split("/", trim: true)
        |> List.last()

      _other ->
        nil
    end
  end

  def from_rtmp_url(_url), do: nil

  def safe_segment?(value) when is_binary(value), do: Regex.match?(@safe_segment, value)
  def safe_segment?(_value), do: false

  defp replace_stream_name(url, stream_name) do
    uri = URI.parse(url)
    parts = String.split(uri.path || "", "/", trim: true)

    if parts == [] do
      url
    else
      path =
        parts
        |> List.replace_at(-1, stream_name)
        |> Enum.join("/")

      URI.to_string(%{uri | path: "/" <> path})
    end
  rescue
    _error -> url
  end

  defp hash(value) do
    :crypto.hash(:sha256, value)
    |> Base.url_encode64(padding: false)
    |> binary_part(0, 10)
  end
end
