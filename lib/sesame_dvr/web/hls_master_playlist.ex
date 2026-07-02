defmodule SesameDvr.Web.HLSMasterPlaylist do
  @moduledoc false

  import Bitwise

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config.Camera
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Storage.RawFileIO

  @fallback_bandwidth 120_000
  @video_bits_per_pixel 0.07
  @playlist_resources MapSet.new([
                        "dvr.m3u8",
                        "live.m3u8",
                        "index.m3u8",
                        "video.m3u8",
                        "live.fmp4.m3u8",
                        "index.fmp4.m3u8",
                        "video.fmp4.m3u8"
                      ])
  @live_hls_session_param "hls_session"
  @live_hls_session_pattern ~r/\A[A-Za-z0-9_-]{8,64}\z/

  def master_request?(%Plug.Conn{} = conn, resource) do
    playlist_resource?(resource) and conn.params["media"] != "1"
  end

  def media_playlist_uri(%Plug.Conn{} = conn, camera_name, resource, opts \\ [])
      when is_binary(camera_name) and is_binary(resource) do
    base = "/#{URI.encode(camera_name)}/#{URI.encode(resource)}"

    base <> "?" <> media_playlist_query(conn.query_string, opts)
  end

  def live_hls_session_id(%Plug.Conn{} = conn) do
    case Map.get(conn.params, @live_hls_session_param) do
      value when is_binary(value) -> valid_live_hls_session_id(value)
      _other -> nil
    end
  end

  def build(camera, child_uri, opts \\ [])

  def build(%Camera{} = camera, child_uri, opts) when is_binary(child_uri) and is_list(opts) do
    with {:ok, attributes} <- stream_inf_attributes(camera, opts) do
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

  def build(_camera, _child_uri, _opts), do: :error

  def stream_inf_attributes(%Camera{} = camera, opts \\ []) when is_list(opts) do
    with %{status: "ok"} = info <- FFprobeStore.get_current(camera),
         {:ok, attributes} <- stream_inf_attributes(camera, info, opts) do
      {:ok, attributes}
    else
      _other -> :error
    end
  end

  defp playlist_resource?(resource) when is_binary(resource) do
    MapSet.member?(@playlist_resources, resource) or
      String.match?(resource, ~r/^index-\d+-\d+(?:\.fmp4)?\.m3u8$/)
  end

  defp playlist_resource?(_resource), do: false

  defp media_playlist_query("", opts) do
    ["media=1" | live_hls_session_query(opts)]
    |> Enum.join("&")
  end

  defp media_playlist_query(query, opts) do
    params =
      query
      |> String.split("&", trim: true)
      |> Enum.reject(&media_query_param?/1)

    Enum.join(["media=1" | live_hls_session_query(opts) ++ params], "&")
  end

  defp media_query_param?(param) do
    [key | _rest] = String.split(param, "=", parts: 2)
    key = URI.decode_www_form(key)
    key in ["media", @live_hls_session_param]
  rescue
    _error -> false
  end

  defp live_hls_session_query(opts) when is_list(opts) do
    if Keyword.get(opts, :live_hls_session, false) do
      [@live_hls_session_param <> "=" <> new_live_hls_session_id()]
    else
      []
    end
  end

  defp live_hls_session_query(_opts), do: []

  defp new_live_hls_session_id do
    12
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  defp valid_live_hls_session_id(value) do
    if Regex.match?(@live_hls_session_pattern, value), do: value, else: nil
  end

  defp stream_inf_attributes(%Camera{} = camera, info, opts) do
    streams = Map.get(info, :streams, [])
    format = Map.get(info, :format, %{})

    with video when is_map(video) <- find_stream(streams, "video"),
         {:ok, video_codec} <- video_codec_string(camera, video, opts),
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
        |> apply_attribute_overrides(Keyword.get(opts, :attribute_overrides, %{}))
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

  defp apply_attribute_overrides(attributes, overrides) when is_map(overrides) do
    Enum.map(attributes, fn
      {"CODECS", value} -> {"CODECS", codecs_override(value, Map.get(overrides, "CODECS"))}
      {key, value} -> {key, Map.get(overrides, key, value)}
    end)
  end

  defp apply_attribute_overrides(attributes, _overrides), do: attributes

  defp codecs_override(value, nil), do: value

  defp codecs_override(value, override) do
    audio_codecs =
      value
      |> codec_list()
      |> Enum.filter(&audio_codec_string?/1)

    override_codecs = codec_list(override)

    case override_codecs do
      [] -> override
      _other -> codecs_attribute(override_codecs ++ (audio_codecs -- override_codecs))
    end
  end

  defp codec_list(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.trim_leading("\"")
    |> String.trim_trailing("\"")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp codec_list(_value), do: []

  defp audio_codec_string?("mp4a." <> _rest), do: true
  defp audio_codec_string?("ac-3"), do: true
  defp audio_codec_string?("ec-3"), do: true
  defp audio_codec_string?(_codec), do: false

  defp video_codec_string(%Camera{} = camera, stream, opts) do
    case stream |> Map.get("codec_name") |> normalize_codec() do
      codec when codec in ["hevc", "h265"] -> hevc_codec_string(camera, opts)
      codec when codec in ["h264", "avc"] -> {:ok, h264_codec_string(stream)}
      _other -> :error
    end
  end

  defp hevc_codec_string(%Camera{} = camera, opts) do
    hevc_codec_string_from_init(camera, opts)
  end

  defp hevc_codec_string_from_init(%Camera{name: camera_name}, opts)
       when is_binary(camera_name) do
    with path when is_binary(path) <- segment_path_for_master(camera_name, opts),
         {:ok, data} <- RawFileIO.read(path, source: :hls_master_playlist_init_read),
         {:ok, codec} <- hevc_codec_string_from_init_data(data) do
      {:ok, codec}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  end

  defp hevc_codec_string_from_init(_camera, _opts), do: :error

  defp segment_path_for_master(camera_name, opts) do
    case Keyword.get(opts, :at_unix) do
      at_unix when is_integer(at_unix) and at_unix >= 0 ->
        camera_name
        |> SegmentIndex.entries_in_range(at_unix, at_unix + 3_600)
        |> first_entry_path()

      _other ->
        camera_name
        |> SegmentIndex.latest_entry()
        |> entry_path()
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp first_entry_path([entry | _rest]), do: entry_path(entry)
  defp first_entry_path(_entries), do: nil

  defp entry_path(%{full_path: full_path}) when is_binary(full_path), do: full_path
  defp entry_path(_entry), do: nil

  defp hevc_codec_string_from_init_data(data) when is_binary(data) do
    with {pos, 4} <- :binary.match(data, <<"hvcC">>),
         offset = pos + 4,
         <<_prefix::binary-size(offset), 1, profile_byte, compatibility::unsigned-big-32,
           constraint_bytes::binary-size(6), level, _rest::binary>> <- data do
      profile_space = profile_byte >>> 6
      tier_flag = profile_byte >>> 5 &&& 1
      profile_idc = profile_byte &&& 0x1F
      compatibility = compatibility |> reverse_bits_32() |> Integer.to_string(16)
      tier = if tier_flag == 1, do: "H", else: "L"
      constraints = format_hevc_constraints(constraint_bytes)

      {:ok,
       "hvc1.#{hevc_profile_space(profile_space)}#{profile_idc}.#{String.upcase(compatibility)}.#{tier}#{level}.#{constraints}"}
    else
      _other -> :error
    end
  end

  defp hevc_codec_string_from_init_data(_data), do: :error

  defp hevc_profile_space(0), do: ""
  defp hevc_profile_space(1), do: "A"
  defp hevc_profile_space(2), do: "B"
  defp hevc_profile_space(3), do: "C"

  defp format_hevc_constraints(constraint_bytes) do
    constraint_bytes
    |> :binary.bin_to_list()
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == 0))
    |> Enum.reverse()
    |> case do
      [] -> "0"
      bytes -> bytes |> :binary.list_to_bin() |> Base.encode16(case: :upper)
    end
  end

  defp reverse_bits_32(value) do
    Enum.reduce(0..31, 0, fn bit, acc ->
      acc ||| (value >>> bit &&& 1) <<< (31 - bit)
    end)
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

      true ->
        audio_stream_codec_strings(camera, find_stream(streams, "audio"))
    end
  end

  defp audio_stream_codec_strings(%Camera{audio_codec: "aac"}, _audio_stream),
    do: {:ok, ["mp4a.40.2"]}

  defp audio_stream_codec_strings(_camera, nil), do: {:ok, []}

  defp audio_stream_codec_strings(_camera, audio_stream) do
    case audio_stream |> Map.get("codec_name") |> normalize_codec() do
      codec when codec in ["aac", "aac_latm"] -> {:ok, ["mp4a.40.2"]}
      "mp3" -> {:ok, ["mp4a.40.34"]}
      "ac3" -> {:ok, ["ac-3"]}
      "eac3" -> {:ok, ["ec-3"]}
      _other -> {:ok, []}
    end
  end

  defp audio_disabled?(%Camera{disable_audio: true}), do: true
  defp audio_disabled?(_camera), do: false

  defp bandwidth(format, streams) do
    format_bitrate(format) ||
      stream_bitrate(streams) ||
      estimated_stream_bitrate(streams) ||
      @fallback_bandwidth
  end

  defp average_bandwidth(bandwidth) when is_integer(bandwidth) and bandwidth > 0,
    do: max(round(bandwidth * 0.75), 1)

  defp average_bandwidth(_bandwidth), do: nil

  defp format_bitrate(format) when is_map(format), do: parse_int(Map.get(format, "bit_rate"))
  defp format_bitrate(_format), do: nil

  defp stream_bitrate(streams) when is_list(streams) do
    video = find_stream(streams, "video")

    case parse_int(Map.get(video || %{}, "bit_rate")) do
      nil when is_map(video) ->
        nil

      _video_bitrate ->
        streams
        |> Enum.map(&parse_int(Map.get(&1, "bit_rate")))
        |> Enum.reject(&is_nil/1)
        |> case do
          [] -> nil
          values -> Enum.sum(values)
        end
    end
  end

  defp stream_bitrate(_streams), do: nil

  defp estimated_stream_bitrate(streams) when is_list(streams) do
    streams
    |> Enum.map(&estimated_stream_bitrate/1)
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp estimated_stream_bitrate(%{"codec_type" => "video"} = stream) do
    with width when is_integer(width) and width > 0 <- parse_int(Map.get(stream, "width")),
         height when is_integer(height) and height > 0 <- parse_int(Map.get(stream, "height")) do
      fps = stream |> Map.get("avg_frame_rate") |> parse_ratio() || 25.0
      max(round(width * height * fps * @video_bits_per_pixel), @fallback_bandwidth)
    else
      _other -> nil
    end
  end

  defp estimated_stream_bitrate(stream) when is_map(stream),
    do: parse_int(Map.get(stream, "bit_rate"))

  defp estimated_stream_bitrate(_stream), do: nil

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
