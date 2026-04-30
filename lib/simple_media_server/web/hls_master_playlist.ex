defmodule SimpleMediaServer.Web.HLSMasterPlaylist do
  @moduledoc false

  alias SimpleMediaServer.Camera.FFprobe
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config.Camera

  @fallback_bandwidth 120_000
  @probe_retry_interval_ms :timer.hours(1)
  @playlist_resources MapSet.new([
                        "dvr.m3u8",
                        "live.m3u8",
                        "index.m3u8",
                        "video.m3u8",
                        "live.fmp4.m3u8",
                        "index.fmp4.m3u8",
                        "video.fmp4.m3u8"
                      ])
  @video_codec_options ["-c:v", "-codec:v", "-vcodec"]

  def master_request?(%Plug.Conn{} = conn, resource) do
    playlist_resource?(resource) and conn.params["media"] != "1"
  end

  def media_playlist_uri(%Plug.Conn{} = conn, camera_name, resource)
      when is_binary(camera_name) and is_binary(resource) do
    base = "/#{URI.encode(camera_name)}/#{URI.encode(resource)}"

    base <> "?" <> media_playlist_query(conn.query_string)
  end

  def build(%Camera{} = camera, child_uri) when is_binary(child_uri) do
    with true <- output_video_copied?(camera),
         %{status: "ok"} = info <- current_or_refresh(camera),
         {:ok, attributes} <- stream_inf_attributes(camera, info) do
      {:ok,
       IO.iodata_to_binary([
         "#EXTM3U\n",
         "#EXT-X-VERSION:7\n",
         "#EXT-X-STREAM-INF:",
         attributes,
         "\n",
         child_uri,
         "\n"
       ])}
    else
      _other -> :error
    end
  end

  def build(_camera, _child_uri), do: :error

  defp current_or_refresh(%Camera{} = camera) do
    case FFprobeStore.get_current(camera) do
      nil ->
        :ok = FFprobe.start_async(camera, min_interval_ms: @probe_retry_interval_ms)
        nil

      %{status: "error"} = info ->
        :ok = FFprobe.start_async(camera, min_interval_ms: @probe_retry_interval_ms)
        info

      info ->
        info
    end
  end

  defp playlist_resource?(resource) when is_binary(resource) do
    MapSet.member?(@playlist_resources, resource) or
      String.match?(resource, ~r/^index-\d+-\d+(?:\.fmp4)?\.m3u8$/)
  end

  defp playlist_resource?(_resource), do: false

  defp media_playlist_query(""), do: "media=1"

  defp media_playlist_query(query) do
    params =
      query
      |> String.split("&", trim: true)
      |> Enum.reject(&media_query_param?/1)

    Enum.join(["media=1" | params], "&")
  end

  defp media_query_param?(param) do
    [key | _rest] = String.split(param, "=", parts: 2)
    URI.decode_www_form(key) == "media"
  rescue
    _error -> false
  end

  defp stream_inf_attributes(%Camera{} = camera, info) do
    streams = Map.get(info, :streams, [])
    format = Map.get(info, :format, %{})

    with video when is_map(video) <- find_stream(streams, "video"),
         {:ok, video_codec} <- video_codec_string(video),
         {:ok, audio_codecs} <- audio_codec_strings(camera, streams) do
      bandwidth = bandwidth(format, streams)

      attributes =
        [
          {"AVERAGE-BANDWIDTH", average_bandwidth(bandwidth)},
          {"BANDWIDTH", bandwidth},
          {"RESOLUTION", resolution(video)},
          {"FRAME-RATE", frame_rate(video)},
          {"CODECS", codecs_attribute([video_codec | audio_codecs])},
          {"CLOSED-CAPTIONS", "NONE"}
        ]
        |> Enum.reject(fn {_key, value} -> is_nil(value) end)
        |> Enum.map_join(",", fn {key, value} -> "#{key}=#{value}" end)

      {:ok, attributes}
    else
      _other -> :error
    end
  end

  defp find_stream(streams, codec_type) when is_list(streams) do
    Enum.find(streams, &(Map.get(&1, "codec_type") == codec_type))
  end

  defp find_stream(_streams, _codec_type), do: nil

  defp video_codec_string(stream) do
    case stream |> Map.get("codec_name") |> normalize_codec() do
      codec when codec in ["hevc", "h265"] -> {:ok, hevc_codec_string(stream)}
      codec when codec in ["h264", "avc"] -> {:ok, h264_codec_string(stream)}
      _other -> :error
    end
  end

  defp hevc_codec_string(stream) do
    profile = stream |> Map.get("profile") |> to_string() |> String.downcase()
    {profile_idc, compatibility} = hevc_profile(profile)
    level = parse_int(Map.get(stream, "level")) || 123

    "hvc1.#{profile_idc}.#{compatibility}.L#{level}.B0"
  end

  defp hevc_profile(profile) do
    cond do
      String.contains?(profile, "main 10") -> {2, 4}
      String.contains?(profile, "rext") -> {4, 4}
      true -> {1, 6}
    end
  end

  defp h264_codec_string(stream) do
    profile =
      stream
      |> Map.get("profile")
      |> to_string()
      |> String.downcase()

    profile_prefix =
      cond do
        String.contains?(profile, "high") -> "6400"
        String.contains?(profile, "main") -> "4D40"
        true -> "42E0"
      end

    level = parse_int(Map.get(stream, "level")) || 30

    level =
      level
      |> min(255)
      |> Integer.to_string(16)
      |> String.pad_leading(2, "0")
      |> String.upcase()

    "avc1.#{profile_prefix}#{level}"
  end

  defp audio_codec_strings(%Camera{} = camera, streams) do
    cond do
      audio_disabled?(camera) ->
        {:ok, []}

      custom_audio_args?(camera) ->
        :error

      true ->
        audio_stream_codec_strings(find_stream(streams, "audio"))
    end
  end

  defp audio_stream_codec_strings(nil), do: {:ok, []}

  defp audio_stream_codec_strings(audio_stream) do
    case audio_stream |> Map.get("codec_name") |> normalize_codec() do
      codec when codec in ["aac", "aac_latm"] -> {:ok, ["mp4a.40.2"]}
      "mp3" -> {:ok, ["mp4a.40.34"]}
      "ac3" -> {:ok, ["ac-3"]}
      "eac3" -> {:ok, ["ec-3"]}
      _other -> :error
    end
  end

  defp audio_disabled?(%Camera{disable_audio: true}), do: true

  defp audio_disabled?(%Camera{audio_args: args}) when is_list(args) do
    Enum.member?(args, "-an")
  end

  defp audio_disabled?(_camera), do: false

  defp custom_audio_args?(%Camera{audio_args: []}), do: false
  defp custom_audio_args?(%Camera{audio_args: args}) when is_list(args), do: true
  defp custom_audio_args?(_camera), do: false

  defp output_video_copied?(%Camera{ffmpeg_args: args}) when is_list(args) do
    case last_option_value(args, @video_codec_options) do
      nil -> true
      value -> normalize_codec(value) == "copy"
    end
  end

  defp output_video_copied?(_camera), do: true

  defp last_option_value(args, option_names) do
    args
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce(nil, fn [option, value], acc ->
      if option in option_names do
        value
      else
        acc
      end
    end)
  end

  defp bandwidth(format, streams) do
    format_bitrate(format) || stream_bitrate(streams) || @fallback_bandwidth
  end

  defp average_bandwidth(bandwidth) when is_integer(bandwidth) and bandwidth > 0,
    do: max(round(bandwidth * 0.75), 1)

  defp average_bandwidth(_bandwidth), do: nil

  defp format_bitrate(format) when is_map(format), do: parse_int(Map.get(format, "bit_rate"))
  defp format_bitrate(_format), do: nil

  defp stream_bitrate(streams) when is_list(streams) do
    streams
    |> Enum.map(&parse_int(Map.get(&1, "bit_rate")))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp stream_bitrate(_streams), do: nil

  defp resolution(stream) do
    with width when is_integer(width) and width > 0 <- parse_int(Map.get(stream, "width")),
         height when is_integer(height) and height > 0 <- parse_int(Map.get(stream, "height")) do
      "#{width}x#{height}"
    else
      _other -> nil
    end
  end

  defp frame_rate(stream) do
    stream
    |> Map.get("avg_frame_rate")
    |> parse_ratio()
    |> case do
      fps when is_float(fps) and fps > 0 -> :erlang.float_to_binary(fps, decimals: 3)
      _other -> nil
    end
  end

  defp codecs_attribute(codecs) do
    ~s("#{Enum.join(codecs, ",")}")
  end

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp parse_ratio(value) when is_binary(value) do
    case String.split(value, "/", parts: 2) do
      [numerator, denominator] ->
        with {num, ""} <- Float.parse(numerator),
             {den, ""} <- Float.parse(denominator),
             true <- den > 0 do
          num / den
        else
          _other -> nil
        end

      [number] ->
        case Float.parse(number) do
          {fps, ""} when fps > 0 -> fps
          _other -> nil
        end
    end
  end

  defp parse_ratio(_value), do: nil

  defp normalize_codec(value) when is_binary(value),
    do: value |> String.trim() |> String.downcase()

  defp normalize_codec(_value), do: nil
end
