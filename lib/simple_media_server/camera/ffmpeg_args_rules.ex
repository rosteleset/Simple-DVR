defmodule SimpleMediaServer.Camera.FFmpegArgsRules do
  @moduledoc false

  require Logger

  alias SimpleMediaServer.Config.Camera

  @version 2
  @default_hls_audio %{
    "compatibleCodecs" => ["aac"],
    "incompatibleDisableAudio" => true,
    "incompatibleAudioArgs" => ["-an"],
    "incompatibleWarning" =>
      "Audio codec is not compatible with HLS/fMP4 copy mode; audio will be disabled."
  }

  @default_payload %{
    "version" => @version,
    "hlsAudio" => @default_hls_audio,
    "rules" => [
      %{
        "name" => "h264-rtmp",
        "description" => "H.264 stream with RTMP/SRS publish",
        "match" => %{"videoCodec" => ["h264", "avc1"], "rtmpPush" => true},
        "ffmpegArgs" => ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
      },
      %{
        "name" => "h264-hls",
        "description" => "H.264 HLS/fMP4 archive without RTMP publish",
        "match" => %{"videoCodec" => ["h264", "avc1"], "rtmpPush" => false},
        "ffmpegArgs" => []
      },
      %{
        "name" => "hevc-hls",
        "description" => "HEVC/H.265 HLS/fMP4 archive without RTMP publish",
        "match" => %{"videoCodec" => ["hevc", "h265"], "rtmpPush" => false},
        "ffmpegArgs" => ["-tag:v", "hvc1"]
      },
      %{
        "name" => "hevc-rtmp",
        "description" => "HEVC/H.265 with RTMP publish has no safe copy-only ffmpegArgs",
        "warning" =>
          "HEVC cannot be published to SRS/WebRTC as copy-only RTMP; disable rtmpPushUrl or transcode to H.264.",
        "match" => %{"videoCodec" => ["hevc", "h265"], "rtmpPush" => true},
        "ffmpegArgs" => []
      }
    ]
  }

  def default_payload, do: @default_payload

  def read do
    path = SimpleMediaServer.ffmpeg_args_rules_path()

    case File.read(path) do
      {:ok, raw} ->
        decode_payload(raw)

      {:error, :enoent} ->
        payload = default_payload()

        case persist_payload(path, payload) do
          :ok -> {:ok, payload}
          {:error, _reason} = error -> error
        end

      {:error, reason} ->
        {:error, {:rules_read_failed, reason}}
    end
  end

  def update(payload) do
    with {:ok, normalized} <- normalize_payload(payload),
         :ok <- persist_payload(SimpleMediaServer.ffmpeg_args_rules_path(), normalized) do
      {:ok, normalized}
    end
  end

  def recommend(%Camera{} = _camera, nil), do: {:error, :ffprobe_cache_missing}

  def recommend(%Camera{} = _camera, %{status: "error"}), do: {:error, :ffprobe_cache_not_ok}

  def recommend(%Camera{} = _camera, %{"status" => "error"}),
    do: {:error, :ffprobe_cache_not_ok}

  def recommend(%Camera{} = camera, summary) when is_map(summary) do
    with :ok <- require_ok_summary(summary),
         {:ok, payload} <- read() do
      context =
        camera
        |> recommendation_context(summary)
        |> Map.put("hlsAudio", Map.fetch!(payload, "hlsAudio"))

      if incomplete_video_parameters?(summary) do
        {:ok, disabled_stream_payload(camera, context)}
      else
        case Enum.find(payload["rules"], &rule_matches?(&1, context)) do
          nil -> {:error, :ffmpeg_args_rule_not_found}
          rule -> {:ok, recommendation_payload(camera, context, rule)}
        end
      end
    end
  end

  def recommend(%Camera{} = _camera, _summary), do: {:error, :ffprobe_cache_missing}

  defp decode_payload(raw) do
    with {:ok, decoded} <- Jason.decode(raw),
         {:ok, normalized} <- normalize_payload(decoded) do
      {:ok, normalized}
    else
      {:error, %Jason.DecodeError{} = reason} ->
        {:error, {:invalid_rules_json, Exception.message(reason)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp normalize_payload(rules) when is_list(rules) do
    normalize_payload(%{"version" => @version, "rules" => rules})
  end

  defp normalize_payload(payload) when is_map(payload) do
    case map_get(payload, "rules") do
      rules when is_list(rules) ->
        with {:ok, normalized_rules} <- normalize_rules(rules) do
          {:ok,
           %{
             "version" => normalize_version(map_get(payload, "version")),
             "hlsAudio" => normalize_hls_audio(map_get(payload, "hlsAudio")),
             "rules" => normalized_rules
           }}
        end

      _other ->
        {:error, :invalid_ffmpeg_args_rules}
    end
  end

  defp normalize_payload(_payload), do: {:error, :invalid_ffmpeg_args_rules}

  defp normalize_version(version) when is_integer(version) and version > 0, do: version
  defp normalize_version(_version), do: @version

  defp normalize_rules(rules) do
    rules
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {rule, index}, {:ok, acc} ->
      case normalize_rule(rule) do
        {:ok, normalized} -> {:cont, {:ok, acc ++ [normalized]}}
        {:error, reason} -> {:halt, {:error, {:invalid_ffmpeg_args_rule, index, reason}}}
      end
    end)
  end

  defp normalize_rule(rule) when is_map(rule) do
    rule = stringify_top_level_keys(rule)

    with {:ok, match} <- normalize_match(Map.get(rule, "match", %{})),
         {:ok, ffmpeg_args} <- normalize_string_list(Map.get(rule, "ffmpegArgs")) do
      {:ok,
       rule
       |> Map.put("match", match)
       |> Map.put("ffmpegArgs", ffmpeg_args)}
    end
  end

  defp normalize_rule(_rule), do: {:error, :rule_must_be_object}

  defp normalize_hls_audio(nil), do: @default_hls_audio

  defp normalize_hls_audio(hls_audio) when is_map(hls_audio) do
    hls_audio = stringify_top_level_keys(hls_audio)

    compatible_codecs =
      case normalize_match_strings(Map.get(hls_audio, "compatibleCodecs")) do
        {:ok, codecs} ->
          codecs |> List.wrap() |> Enum.map(&normalize_codec/1) |> Enum.reject(&is_nil/1)

        {:error, _reason} ->
          @default_hls_audio["compatibleCodecs"]
      end

    audio_args =
      case normalize_string_list(Map.get(hls_audio, "incompatibleAudioArgs")) do
        {:ok, args} -> args
        {:error, _reason} -> @default_hls_audio["incompatibleAudioArgs"]
      end

    disable_audio =
      case Map.get(hls_audio, "incompatibleDisableAudio") do
        value when is_boolean(value) -> value
        _other -> @default_hls_audio["incompatibleDisableAudio"]
      end

    warning =
      case Map.get(hls_audio, "incompatibleWarning") do
        value when is_binary(value) -> value
        _other -> @default_hls_audio["incompatibleWarning"]
      end

    %{
      "compatibleCodecs" => compatible_codecs,
      "incompatibleDisableAudio" => disable_audio,
      "incompatibleAudioArgs" => audio_args,
      "incompatibleWarning" => warning
    }
  end

  defp normalize_hls_audio(_hls_audio), do: @default_hls_audio

  defp normalize_match(nil), do: {:ok, %{}}

  defp normalize_match(match) when is_map(match) do
    match
    |> stringify_top_level_keys()
    |> Enum.reduce_while({:ok, %{}}, fn {key, value}, {:ok, acc} ->
      case normalize_match_value(key, value) do
        {:ok, normalized} -> {:cont, {:ok, Map.put(acc, key, normalized)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp normalize_match(_match), do: {:error, :match_must_be_object}

  defp normalize_match_value(key, value) when key in ["videoCodec", "audioCodec"] do
    normalize_match_strings(value)
  end

  defp normalize_match_value("rtmpPush", value) when is_boolean(value), do: {:ok, value}
  defp normalize_match_value("rtmpPush", _value), do: {:error, :rtmp_push_must_be_boolean}
  defp normalize_match_value(_key, value), do: {:ok, value}

  defp normalize_string_list(values) when is_list(values) do
    if Enum.all?(values, &is_binary/1) do
      {:ok, values}
    else
      {:error, :ffmpeg_args_must_be_string_list}
    end
  end

  defp normalize_string_list(_values), do: {:error, :ffmpeg_args_must_be_string_list}

  defp normalize_match_strings(value) when is_binary(value), do: {:ok, value}

  defp normalize_match_strings(values) when is_list(values) do
    if Enum.all?(values, &is_binary/1) do
      {:ok, values}
    else
      {:error, :codec_match_must_be_string_or_string_list}
    end
  end

  defp normalize_match_strings(_value), do: {:error, :codec_match_must_be_string_or_string_list}

  defp persist_payload(path, payload) do
    path = Path.expand(path)
    dir = Path.dirname(path)
    tmp_path = Path.join(dir, ".#{Path.basename(path)}.#{System.unique_integer([:positive])}.tmp")

    with :ok <- File.mkdir_p(dir),
         {:ok, json} <- Jason.encode(payload, pretty: true),
         :ok <- File.write(tmp_path, json <> "\n"),
         :ok <- File.rename(tmp_path, path) do
      :ok
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        Logger.warning("failed to persist ffmpeg args rules #{path}: #{inspect(reason)}")
        {:error, {:rules_persist_failed, reason}}
    end
  end

  defp require_ok_summary(summary) do
    case map_get(summary, "status") do
      "ok" -> :ok
      "error" -> {:error, :ffprobe_cache_not_ok}
      _other -> {:error, :ffprobe_cache_missing}
    end
  end

  defp incomplete_video_parameters?(summary) do
    video_codec = map_get(summary, "videoCodec")
    width = map_get(summary, "videoWidth")
    height = map_get(summary, "videoHeight")

    not is_nil(video_codec) and (width == 0 or height == 0)
  end

  defp recommendation_context(%Camera{} = camera, summary) do
    %{
      "videoCodec" => normalize_codec(map_get(summary, "videoCodec")),
      "audioCodec" => normalize_codec(map_get(summary, "audioCodec")),
      "rtmpPush" => rtmp_push?(camera)
    }
  end

  defp recommendation_payload(%Camera{} = camera, context, rule) do
    audio = audio_recommendation(context)

    %{
      name: camera.name,
      videoCodec: context["videoCodec"],
      audioCodec: context["audioCodec"],
      rtmpPush: context["rtmpPush"],
      ffmpegArgs: Map.fetch!(rule, "ffmpegArgs"),
      disableAudio: audio.disableAudio,
      audioArgs: audio.audioArgs,
      hlsAudioCompatible: audio.hlsAudioCompatible,
      audioWarning: audio.warning,
      rule: rule_summary(rule),
      warning: blank_to_nil(Map.get(rule, "warning"))
    }
  end

  defp disabled_stream_payload(%Camera{} = camera, context) do
    audio = audio_recommendation(context)

    %{
      name: camera.name,
      videoCodec: context["videoCodec"],
      audioCodec: context["audioCodec"],
      rtmpPush: context["rtmpPush"],
      enabled: false,
      ffmpegArgs: [],
      disableAudio: audio.disableAudio,
      audioArgs: audio.audioArgs,
      hlsAudioCompatible: audio.hlsAudioCompatible,
      audioWarning: audio.warning,
      videoParametersComplete: false,
      warning: "Cached ffprobe has incomplete video parameters; Enabled will be unchecked."
    }
  end

  defp audio_recommendation(%{"audioCodec" => nil}) do
    %{
      disableAudio: false,
      audioArgs: [],
      hlsAudioCompatible: true,
      warning: nil
    }
  end

  defp audio_recommendation(%{"audioCodec" => audio_codec, "hlsAudio" => hls_audio}) do
    compatible_codecs = Map.get(hls_audio, "compatibleCodecs", [])

    if audio_codec in compatible_codecs do
      %{
        disableAudio: false,
        audioArgs: [],
        hlsAudioCompatible: true,
        warning: nil
      }
    else
      %{
        disableAudio: Map.get(hls_audio, "incompatibleDisableAudio", true),
        audioArgs: Map.get(hls_audio, "incompatibleAudioArgs", ["-an"]),
        hlsAudioCompatible: false,
        warning: Map.get(hls_audio, "incompatibleWarning")
      }
    end
  end

  defp rule_summary(rule) do
    rule
    |> Map.take(["name", "description", "match", "warning"])
    |> Enum.reject(fn {_key, value} -> is_nil(value) or value == "" end)
    |> Map.new()
  end

  defp rule_matches?(rule, context) do
    rule
    |> Map.get("match", %{})
    |> Enum.all?(fn {key, expected} -> match_value?(key, expected, context) end)
  end

  defp match_value?(key, expected, context) when key in ["videoCodec", "audioCodec"] do
    actual = Map.get(context, key)
    expected |> List.wrap() |> Enum.map(&normalize_codec/1) |> Enum.member?(actual)
  end

  defp match_value?("rtmpPush", expected, context), do: Map.get(context, "rtmpPush") == expected
  defp match_value?(_key, _expected, _context), do: true

  defp normalize_codec(nil), do: nil

  defp normalize_codec(codec) when is_binary(codec) do
    case codec |> String.trim() |> String.downcase() do
      "" -> nil
      "h.264" -> "h264"
      "avc1" -> "h264"
      "h.265" -> "hevc"
      "h265" -> "hevc"
      value -> value
    end
  end

  defp normalize_codec(_codec), do: nil

  defp rtmp_push?(%Camera{rtmp_push_url: url}) when is_binary(url), do: String.trim(url) != ""
  defp rtmp_push?(_camera), do: false

  defp map_get(map, key) when is_map(map),
    do: Map.get(map, key) || Map.get(map, String.to_atom(key))

  defp map_get(_map, _key), do: nil

  defp stringify_top_level_keys(map) do
    Map.new(map, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      {key, value} -> {key, value}
    end)
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
