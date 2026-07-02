defmodule SesameDvr.Web.MultiBitrateLiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant
  alias SesameDvr.DVR.FMP4TimelineRewriter
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.MultiBitratePlaylistBuilder
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  @immutable_cache_control "public, max-age=31536000, immutable"
  @default_video_timescale 90_000
  @hour_ms 3_600_000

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

  def segment(conn, stream_name, variant_name, relative_parts) do
    conn = fetch_query_params(conn)

    with {:ok, config, {:multi_bitrate_stream, %MultiBitrateStream{} = stream}} <-
           ControllerHelpers.fetch_playback_stream(stream_name),
         {:ok, %Variant{} = variant} <- variant_for_name(stream, variant_name),
         {:ok, %Camera{} = camera} <- Config.fetch_camera(config, variant.stream_name),
         :ok <- PlaybackClientLimit.authorize_hls(conn, stream.name),
         {:ok, full_path, relative} <-
           proxy_segment_path(config, camera, relative_parts, conn.query_params) do
      send_segment_response(conn, full_path, relative)
    else
      :error ->
        send_resp(conn, 404, "Stream not found")

      {:error, :variant_not_found} ->
        send_resp(conn, 404, "Variant not found")

      {:error, :invalid_path} ->
        send_resp(conn, 404, "Not found")

      {:error, :not_found} ->
        send_resp(conn, 404, "Not found")

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end

  defp playback_auth_camera(%MultiBitrateStream{} = stream) do
    %Camera{name: stream.name, auth_mode: stream.auth_mode, auth_token: stream.auth_token}
  end

  defp variant_for_name(%MultiBitrateStream{variants: variants}, variant_name) do
    case Enum.find(variants, &(&1.name == variant_name)) do
      %Variant{} = variant -> {:ok, variant}
      nil -> {:error, :variant_not_found}
    end
  end

  defp proxy_segment_path(config, %Camera{} = camera, relative_parts, query_params)
       when is_list(relative_parts) do
    with {:ok, relative} <- proxy_segment_relative(relative_parts),
         {:ok, full_path} <- resolve_proxy_segment_path(config, camera, relative, query_params) do
      {:ok, full_path, relative}
    else
      {:error, _reason} = error -> error
    end
  end

  defp proxy_segment_path(_config, _camera, _relative_parts, _query_params),
    do: {:error, :invalid_path}

  defp proxy_segment_relative([]), do: {:error, :invalid_path}

  defp proxy_segment_relative(relative_parts) do
    if Enum.any?(relative_parts, &(&1 in ["", ".", "..", "_ingest"])) do
      {:error, :invalid_path}
    else
      relative =
        relative_parts
        |> Path.join()
        |> String.replace_suffix(".mp4", ".fmp4")

      {:ok, relative}
    end
  end

  defp resolve_proxy_segment_path(config, camera, relative, %{"volume" => volume_id})
       when is_binary(volume_id) and volume_id != "" do
    case ArchiveStorage.volume(config, volume_id) do
      nil ->
        {:error, :not_found}

      volume ->
        case ArchiveStorage.segment_path(volume, camera.name, relative) do
          nil -> {:error, :invalid_path}
          full_path -> {:ok, full_path}
        end
    end
  end

  defp resolve_proxy_segment_path(config, camera, relative, _query_params) do
    root = Path.join(ArchiveStorage.segments_root(config), camera.name)

    case ArchiveStorage.safe_join(root, relative) do
      nil -> {:error, :invalid_path}
      full_path -> {:ok, full_path}
    end
  end

  defp send_segment_response(conn, full_path, relative) do
    with {:ok, %{size: size}} when size > 0 <-
           RawFileIO.stat(full_path, source: :multi_bitrate_live_segment_stat) do
      if hls_init_request?(conn) do
        send_proxy_init_file(conn, full_path)
      else
        send_rewritten_media_file(conn, full_path, relative, size)
      end
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp send_proxy_init_file(conn, full_path) do
    case MP4SegmentInfo.for_file(full_path) do
      {:ok, %{init: %{offset: offset, length: length}}} when length > 0 ->
        conn
        |> put_mp4_content_headers()
        |> put_resp_header("cache-control", @immutable_cache_control)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(200, full_path, offset, length)

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_rewritten_media_file(conn, full_path, relative, size) do
    case ControllerHelpers.range_request(conn, size) do
      :full ->
        send_rewritten_media_range(conn, full_path, relative, size, 0, size, nil, 200)

      {:ok, offset, length, content_range} ->
        send_rewritten_media_range(
          conn,
          full_path,
          relative,
          size,
          offset,
          length,
          content_range,
          206
        )

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_rewritten_media_range(
         conn,
         full_path,
         relative,
         _size,
         offset,
         length,
         content_range,
         status
       ) do
    with {:ok, data} <- RawFileIO.read(full_path, source: :multi_bitrate_live_rewrite_read),
         true <- offset + length <= byte_size(data),
         chunk = binary_part(data, offset, length),
         rewritten <- rewrite_media_chunk(conn, data, chunk, relative) do
      conn
      |> put_mp4_content_headers()
      |> put_resp_header("cache-control", @immutable_cache_control)
      |> put_resp_header("accept-ranges", "bytes")
      |> maybe_put_content_range(content_range)
      |> put_resp_header("content-length", Integer.to_string(byte_size(rewritten)))
      |> send_resp(status, rewritten)
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp rewrite_media_chunk(conn, data, chunk, relative) do
    timescale = FMP4TimelineRewriter.first_track_timescale(data) || @default_video_timescale
    track_timescales = FMP4TimelineRewriter.track_timescales(data)

    opts =
      []
      |> maybe_put_track_timescales(track_timescales)
      |> maybe_put_sequence_number(conn.query_params)
      |> maybe_put_base_decode_time(relative, timescale, conn.query_params)

    case FMP4TimelineRewriter.rewrite_media_timeline(chunk, opts) do
      {:ok, rewritten} -> rewritten
      {:error, _reason} -> chunk
    end
  end

  defp maybe_put_sequence_number(opts, %{"frag_seq" => value}) do
    case Integer.parse(value) do
      {sequence_number, ""} when sequence_number >= 0 and sequence_number <= 0xFFFFFFFF ->
        Keyword.put(opts, :sequence_number, sequence_number)

      _other ->
        opts
    end
  end

  defp maybe_put_sequence_number(opts, _query_params), do: opts

  defp maybe_put_track_timescales(opts, track_timescales)
       when is_map(track_timescales) and map_size(track_timescales) > 0 do
    Keyword.put(opts, :track_timescales, track_timescales)
  end

  defp maybe_put_track_timescales(opts, _track_timescales), do: opts

  defp maybe_put_base_decode_time(opts, _relative, timescale, %{"base_us" => value})
       when is_integer(timescale) and timescale > 0 do
    case Integer.parse(value) do
      {base_time_us, ""} when base_time_us >= 0 ->
        opts
        |> Keyword.put(:base_time_us, base_time_us)
        |> Keyword.put(:base_decode_time, div(base_time_us * timescale, 1_000_000))

      _other ->
        opts
    end
  end

  defp maybe_put_base_decode_time(opts, relative, timescale, _query_params)
       when is_integer(timescale) and timescale > 0 do
    case Timestamps.parse_segment_filename_unix_ms(Path.basename(relative)) do
      {:ok, unix_ms} ->
        base_decode_time =
          unix_ms
          |> rem(@hour_ms)
          |> Kernel.*(timescale)
          |> div(1_000)

        opts
        |> Keyword.put(:base_time_us, rem(unix_ms, @hour_ms) * 1_000)
        |> Keyword.put(:base_decode_time, base_decode_time)

      {:error, _reason} ->
        opts
    end
  end

  defp maybe_put_base_decode_time(opts, _relative, _timescale, _query_params), do: opts

  defp put_mp4_content_headers(conn) do
    conn
    |> put_resp_content_type("video/mp4", nil)
    |> put_resp_header("content-encoding", "identity")
  end

  defp maybe_put_content_range(conn, nil), do: conn

  defp maybe_put_content_range(conn, content_range),
    do: put_resp_header(conn, "content-range", content_range)

  defp hls_init_request?(conn) do
    Map.get(conn.query_params, "init") in ["1", "true"]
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
    opts =
      case requested_anchor_ms(conn) do
        nil -> []
        anchor_ms -> [anchor_ms: anchor_ms]
      end

    case MultiBitratePlaylistBuilder.live_media_playlist(config, stream, variant, opts) do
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

  defp requested_anchor_ms(conn) do
    case Map.get(conn.query_params, "anchor_ms") do
      value when is_binary(value) ->
        case Integer.parse(value) do
          {anchor_ms, ""} when anchor_ms >= 0 -> anchor_ms
          _other -> nil
        end

      _other ->
        nil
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
    with {:ok, anchors} <- MultiBitratePlaylistBuilder.live_media_anchors(config, stream) do
      variants
      |> Enum.reduce_while({:ok, []}, fn variant, {:ok, acc} ->
        case master_variant(
               config,
               stream,
               variant,
               conn,
               resource,
               Map.get(anchors, variant.name)
             ) do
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
  end

  defp master_variant(config, stream, %Variant{} = variant, conn, resource, anchor_ms)
       when is_integer(anchor_ms) and anchor_ms >= 0 do
    with {:ok, %Camera{} = camera} <- Config.fetch_camera(config, variant.stream_name),
         {:ok, attributes} <- variant_attributes(camera, variant) do
      {:ok,
       [
         "#EXT-X-STREAM-INF:",
         attributes,
         "\n",
         variant_media_uri(conn, stream.name, resource, variant.name, anchor_ms),
         "\n"
       ]}
    else
      :error -> {:error, :variant_stream_not_found}
      {:error, _reason} = error -> error
    end
  end

  defp master_variant(_config, _stream, %Variant{}, _conn, _resource, _anchor_ms),
    do: {:error, :variant_not_ready}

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

  defp variant_media_uri(conn, stream_name, resource, variant_name, anchor_ms) do
    base = "/#{URI.encode(stream_name)}/#{URI.encode(resource)}"
    base <> "?" <> variant_media_query(conn.query_string, variant_name, anchor_ms)
  end

  defp variant_media_query(query, variant_name, anchor_ms) do
    params =
      query
      |> String.split("&", trim: true)
      |> Enum.reject(&media_or_variant_query_param?/1)

    Enum.join(
      [
        "media=1",
        "variant=#{URI.encode_www_form(variant_name)}",
        "anchor_ms=#{anchor_ms}" | params
      ],
      "&"
    )
  end

  defp media_or_variant_query_param?(param) do
    [key | _rest] = String.split(param, "=", parts: 2)
    URI.decode_www_form(key) in ["media", "variant", "v", "anchor_ms"]
  rescue
    _error -> false
  end
end
