defmodule SesameDvr.Web.MultiBitrateLiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.MultiBitratePlaylistBuilder
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  def show(conn, %Config{} = config, %MultiBitrateStream{enabled: true} = stream, resource) do
    auth_camera = playback_auth_camera(stream)

    with {:ok, conn} <- PlaybackAuth.authorize(conn, auth_camera, "hls", false),
         {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
         :ok <- PlaybackClientLimit.authorize_hls(conn, stream.name) do
      conn
      |> fetch_query_params()
      |> send_playlist(config, stream, resource)
    else
      {:error, conn, status, body} -> send_resp(conn, status, body)
      {:error, reason} -> ControllerHelpers.send_license_error(conn, reason)
    end
  end

  def show(conn, %Config{}, %MultiBitrateStream{}, _resource) do
    send_resp(conn, 404, "Stream not found")
  end

  defp playback_auth_camera(%MultiBitrateStream{} = stream) do
    %Camera{name: stream.name, auth_mode: stream.auth_mode, auth_token: stream.auth_token}
  end

  defp send_playlist(conn, config, stream, resource) do
    if HLSMasterPlaylist.master_request?(conn, resource) do
      send_master_playlist(conn, config, stream, resource)
    else
      send_variant_media_playlist(conn, config, stream)
    end
  end

  defp send_master_playlist(conn, config, stream, resource) do
    case build_master_playlist(conn, config, stream, resource) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, stream.name, "live-multibitrate-master-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      {:error, :no_variants} ->
        send_resp(conn, 404, "Stream not found")

      {:error, _reason} ->
        send_resp(conn, 503, "Multibitrate stream is not ready")
    end
  end

  defp send_variant_media_playlist(conn, config, stream) do
    case requested_variant(conn, stream) do
      {:ok, %Variant{} = variant} ->
        case Config.fetch_camera(config, variant.stream_name) do
          {:ok, %Camera{}} ->
            send_synchronized_variant_media_playlist(conn, config, stream, variant)

          :error ->
            send_resp(conn, 404, "Variant stream not found")
        end

      :missing ->
        send_resp(conn, 400, "Variant is required")

      :error ->
        send_resp(conn, 404, "Variant not found")
    end
  end

  defp send_synchronized_variant_media_playlist(conn, config, stream, variant) do
    case MultiBitratePlaylistBuilder.live_media_playlist(config, stream, variant) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, stream.name, "live-multibitrate-media-playlist")
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      {:error, :variant_stream_not_found} ->
        send_resp(conn, 404, "Variant stream not found")

      {:error, :variant_not_found} ->
        send_resp(conn, 404, "Variant not found")

      {:error, _reason} ->
        send_resp(conn, 503, "Multibitrate stream is not ready")
    end
  end

  defp requested_variant(conn, %MultiBitrateStream{} = stream) do
    case conn.params["variant"] || conn.params["v"] do
      nil ->
        :missing

      name ->
        case Enum.find(stream.variants, &(&1.name == name)) do
          %Variant{} = variant -> {:ok, variant}
          nil -> :error
        end
    end
  end

  defp build_master_playlist(
         conn,
         config,
         %MultiBitrateStream{variants: variants} = stream,
         resource
       ) do
    variants
    |> Enum.reduce_while({:ok, []}, fn variant, {:ok, acc} ->
      case master_variant(config, stream, variant, conn, resource) do
        {:ok, lines} -> {:cont, {:ok, [lines | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, []} ->
        {:error, :no_variants}

      {:ok, lines} ->
        {:ok, IO.iodata_to_binary(["#EXTM3U\n", "#EXT-X-VERSION:7\n", Enum.reverse(lines)])}

      {:error, _reason} = error ->
        error
    end
  end

  defp master_variant(config, stream, %Variant{} = variant, conn, resource) do
    with {:ok, %Camera{} = camera} <- Config.fetch_camera(config, variant.stream_name),
         {:ok, attributes} <- variant_attributes(camera, variant) do
      {:ok,
       [
         "#EXT-X-STREAM-INF:",
         attributes,
         "\n",
         variant_media_uri(conn, stream.name, resource, variant.name),
         "\n"
       ]}
    else
      :error -> {:error, :variant_stream_not_found}
      {:error, _reason} = error -> error
    end
  end

  defp variant_attributes(%Camera{} = camera, %Variant{} = variant) do
    overrides = attribute_overrides(variant)

    case HLSMasterPlaylist.stream_inf_attributes(camera, attribute_overrides: overrides) do
      {:ok, attributes} -> {:ok, attributes}
      :error -> fallback_attributes(variant)
    end
  end

  defp attribute_overrides(%Variant{} = variant) do
    %{}
    |> maybe_put_attribute("BANDWIDTH", variant.bandwidth)
    |> maybe_put_attribute("AVERAGE-BANDWIDTH", variant.average_bandwidth)
    |> maybe_put_attribute("RESOLUTION", variant.resolution)
    |> maybe_put_attribute("FRAME-RATE", frame_rate_attribute(variant.frame_rate))
    |> maybe_put_attribute("CODECS", codecs_attribute(variant.codecs))
  end

  defp fallback_attributes(%Variant{bandwidth: bandwidth} = variant)
       when is_integer(bandwidth) and bandwidth > 0 do
    attributes =
      [
        {"AVERAGE-BANDWIDTH", variant.average_bandwidth || max(round(bandwidth * 0.75), 1)},
        {"BANDWIDTH", bandwidth},
        {"RESOLUTION", variant.resolution},
        {"FRAME-RATE", frame_rate_attribute(variant.frame_rate)},
        {"CODECS", codecs_attribute(variant.codecs)},
        {"CLOSED-CAPTIONS", "NONE"}
      ]
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Enum.map_join(",", fn {key, value} -> "#{key}=#{value}" end)

    {:ok, attributes}
  end

  defp fallback_attributes(_variant), do: {:error, :variant_metadata_unavailable}

  defp maybe_put_attribute(attributes, _key, nil), do: attributes
  defp maybe_put_attribute(attributes, key, value), do: Map.put(attributes, key, value)

  defp frame_rate_attribute(value) when is_float(value) and value > 0 do
    :erlang.float_to_binary(value, decimals: 3)
  end

  defp frame_rate_attribute(_value), do: nil

  defp codecs_attribute(value) when is_binary(value) do
    ~s("#{value}")
  end

  defp codecs_attribute(_value), do: nil

  defp variant_media_uri(conn, stream_name, resource, variant_name) do
    base = "/#{URI.encode(stream_name)}/#{URI.encode(resource)}"
    base <> "?" <> variant_media_query(conn.query_string, variant_name)
  end

  defp variant_media_query(query, variant_name) do
    params =
      query
      |> String.split("&", trim: true)
      |> Enum.reject(&media_or_variant_query_param?/1)

    Enum.join(["media=1", "variant=#{URI.encode_www_form(variant_name)}" | params], "&")
  end

  defp media_or_variant_query_param?(param) do
    [key | _rest] = String.split(param, "=", parts: 2)
    URI.decode_www_form(key) in ["media", "variant", "v"]
  rescue
    _error -> false
  end
end
