defmodule SimpleMediaServer.Camera.FFmpegArgsRulesTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFmpegArgsRules
  alias SimpleMediaServer.Config.Camera

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_ffmpeg_args_rules_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH")
    System.put_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH", path)

    on_exit(fn ->
      restore_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH", old_path)
      File.rm(path)
    end)

    {:ok, path: path}
  end

  test "creates default rules and recommends h264 HLS args", %{path: path} do
    assert {:ok, payload} = FFmpegArgsRules.read()
    assert File.exists?(path)
    assert is_list(payload["rules"])

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream"
    }

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264",
               audioCodec: "aac"
             })

    assert recommendation.ffmpegArgs == []
    assert recommendation.disableAudio == false
    assert recommendation.audioArgs == []
    assert recommendation.hlsAudioCompatible == true
    assert recommendation.rule["name"] == "h264-hls"
  end

  test "updates editable rules and returns first matching rule" do
    payload = %{
      "rules" => [
        %{
          "name" => "custom-hevc",
          "match" => %{"videoCodec" => ["hevc"]},
          "ffmpegArgs" => ["-tag:v", "hvc1"]
        }
      ]
    }

    assert {:ok, _saved} = FFmpegArgsRules.update(payload)

    camera = %Camera{name: "cam2", source: "rtsp://example.invalid/stream"}

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h265"
             })

    assert recommendation.ffmpegArgs == ["-tag:v", "hvc1"]
    assert recommendation.rule["name"] == "custom-hevc"
  end

  test "migrates legacy RTMP/SRS rules on read", %{path: path} do
    legacy_payload = %{
      "version" => 1,
      "rules" => [
        %{
          "name" => "h264-rtmp",
          "description" => "H.264 stream with RTMP/SRS publish",
          "match" => %{"rtmpPush" => true, "videoCodec" => ["h264", "avc1"]},
          "ffmpegArgs" => ["-bsf:v", "dump_extra"]
        },
        %{
          "name" => "h264-hls",
          "description" => "H.264 HLS/fMP4 archive without RTMP publish",
          "match" => %{"rtmpPush" => false, "videoCodec" => ["h264", "avc1"]},
          "ffmpegArgs" => []
        },
        %{
          "name" => "hevc-hls",
          "description" => "HEVC/H.265 HLS/fMP4 archive without RTMP publish",
          "match" => %{"rtmpPush" => false, "videoCodec" => ["hevc", "h265"]},
          "ffmpegArgs" => ["-tag:v", "hvc1"]
        },
        %{
          "name" => "hevc-rtmp",
          "description" => "HEVC/H.265 with RTMP publish has no safe copy-only ffmpegArgs",
          "match" => %{"rtmpPush" => true, "videoCodec" => ["hevc", "h265"]},
          "ffmpegArgs" => [],
          "warning" =>
            "HEVC cannot be published to SRS/WebRTC as copy-only RTMP; disable rtmpPushUrl."
        }
      ]
    }

    File.write!(path, Jason.encode!(legacy_payload))

    assert {:ok, payload} = FFmpegArgsRules.read()

    assert payload["version"] == 2
    assert Enum.map(payload["rules"], & &1["name"]) == ["h264-hls", "hevc-hls"]

    encoded_payload = Jason.encode!(payload)
    refute encoded_payload =~ ~r/(SRS|RTMP|rtmpPush)/i
    refute File.read!(path) =~ ~r/(SRS|RTMP|rtmpPush)/i

    camera = %Camera{name: "cam_legacy", source: "rtsp://example.invalid/stream"}

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264"
             })

    assert recommendation.ffmpegArgs == []
    assert recommendation.rule["name"] == "h264-hls"
  end

  test "recommends disabling audio when codec is not compatible with HLS" do
    camera = %Camera{name: "cam_audio", source: "rtsp://example.invalid/stream"}

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264",
               audioCodec: "pcm_alaw"
             })

    assert recommendation.ffmpegArgs == []
    assert recommendation.disableAudio == true
    assert recommendation.audioArgs == ["-an"]
    assert recommendation.hlsAudioCompatible == false
    assert recommendation.audioWarning =~ "Audio codec is not compatible"
  end

  test "uses editable HLS audio compatibility settings" do
    payload = %{
      "hlsAudio" => %{
        "compatibleCodecs" => ["aac", "pcm_alaw"],
        "incompatibleDisableAudio" => true,
        "incompatibleAudioArgs" => ["-an"],
        "incompatibleWarning" => "custom audio warning"
      },
      "rules" => [
        %{
          "name" => "custom-h264",
          "match" => %{"videoCodec" => "h264"},
          "ffmpegArgs" => []
        }
      ]
    }

    assert {:ok, saved} = FFmpegArgsRules.update(payload)
    assert saved["hlsAudio"]["compatibleCodecs"] == ["aac", "pcm_alaw"]

    camera = %Camera{name: "cam_audio_custom", source: "rtsp://example.invalid/stream"}

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264",
               audioCodec: "pcm_alaw"
             })

    assert recommendation.disableAudio == false
    assert recommendation.audioArgs == []
    assert recommendation.hlsAudioCompatible == true
  end

  test "requires successful cached ffprobe summary" do
    camera = %Camera{name: "cam3", source: "rtsp://example.invalid/stream"}

    assert FFmpegArgsRules.recommend(camera, nil) == {:error, :ffprobe_cache_missing}

    assert FFmpegArgsRules.recommend(camera, %{status: "error", error: "timeout"}) ==
             {:error, :ffprobe_cache_not_ok}
  end

  test "recommends disabling stream when video parameters are incomplete" do
    camera = %Camera{name: "cam4", source: "rtsp://example.invalid/stream"}

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264",
               videoWidth: 0,
               videoHeight: 0
             })

    assert recommendation.enabled == false
    assert recommendation.ffmpegArgs == []
    assert recommendation.videoParametersComplete == false
    assert recommendation.warning =~ "Enabled will be unchecked"
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
