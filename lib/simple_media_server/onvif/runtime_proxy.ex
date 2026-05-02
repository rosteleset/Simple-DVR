defmodule SimpleMediaServer.Onvif.RuntimeProxy do
  @moduledoc false

  @timeout_ms 15_000

  def enabled? do
    is_binary(base_url()) and SimpleMediaServer.runtime_role() == :dvr
  end

  def list_event_collectors do
    get_json("/api/onvif/events/subscriptions")
  end

  def list_logs(limit) do
    query = URI.encode_query(%{"limit" => to_string(limit)})
    get_json("/api/logs?#{query}")
  end

  def events_status(id) when is_binary(id) do
    get_json("/api/onvif/devices/#{URI.encode_www_form(id)}/events/status")
  end

  def reload_config do
    post_json("/api/onvif/runtime/config/reload", %{})
  end

  def subscribe_events(id) when is_binary(id) do
    post_json("/api/onvif/runtime/devices/#{URI.encode_www_form(id)}/events/subscribe", %{})
  end

  def unsubscribe_events(id) when is_binary(id) do
    post_json("/api/onvif/runtime/devices/#{URI.encode_www_form(id)}/events/unsubscribe", %{})
  end

  defp get_json(path), do: request_json(:get, path, nil)

  defp post_json(path, body), do: request_json(:post, path, Jason.encode!(body))

  defp request_json(method, path, body) do
    with {:ok, url} <- url(path),
         :ok <- ensure_http_started() do
      headers = headers()
      http_options = [timeout: @timeout_ms, connect_timeout: @timeout_ms]
      options = [body_format: :binary]

      request =
        case method do
          :get -> {String.to_charlist(url), headers}
          :post -> {String.to_charlist(url), headers, ~c"application/json", body || ""}
        end

      case :httpc.request(method, request, http_options, options) do
        {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
          Jason.decode(response_body)

        {:ok, {{_version, status, _reason}, _headers, response_body}} ->
          {:error, {:onvif_runtime_status, status, decode_error_body(response_body)}}

        {:error, reason} ->
          {:error, {:onvif_runtime_unavailable, reason}}
      end
    end
  catch
    :exit, reason -> {:error, {:onvif_runtime_exit, reason}}
  end

  defp url(path) do
    case base_url() do
      nil -> {:error, :onvif_runtime_url_missing}
      base -> {:ok, String.trim_trailing(base, "/") <> path}
    end
  end

  defp base_url do
    case SimpleMediaServer.onvif_runtime_url() do
      url when is_binary(url) ->
        url = String.trim(url)
        if url == "", do: nil, else: url

      _other ->
        nil
    end
  end

  defp headers do
    base = [{~c"accept", ~c"application/json"}]

    case SimpleMediaServer.management_token() do
      token when is_binary(token) and token != "" ->
        [{~c"x-management-token", String.to_charlist(token)} | base]

      _other ->
        base
    end
  end

  defp ensure_http_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, reason} -> {:error, {:inets_start_failed, reason}}
    end
  end

  defp decode_error_body(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      {:error, _reason} -> body
    end
  end
end
