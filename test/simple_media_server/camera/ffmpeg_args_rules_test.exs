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

  test "creates default rules and recommends h264 RTMP args", %{path: path} do
    assert {:ok, payload} = FFmpegArgsRules.read()
    assert File.exists?(path)
    assert is_list(payload["rules"])

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      rtmp_push_url: "rtmp://127.0.0.1/live/cam1"
    }

    assert {:ok, recommendation} =
             FFmpegArgsRules.recommend(camera, %{
               status: "ok",
               videoCodec: "h264",
               audioCodec: "aac"
             })

    assert recommendation.ffmpegArgs == ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    assert recommendation.rule["name"] == "h264-rtmp"
  end

  test "updates editable rules and returns first matching rule" do
    payload = %{
      "rules" => [
        %{
          "name" => "custom-hevc",
          "match" => %{"videoCodec" => ["hevc"], "rtmpPush" => false},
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

  test "requires successful cached ffprobe summary" do
    camera = %Camera{name: "cam3", source: "rtsp://example.invalid/stream"}

    assert FFmpegArgsRules.recommend(camera, nil) == {:error, :ffprobe_cache_missing}

    assert FFmpegArgsRules.recommend(camera, %{status: "error", error: "timeout"}) ==
             {:error, :ffprobe_cache_not_ok}
  end

  test "rejects recommendations from incomplete video parameters" do
    camera = %Camera{name: "cam4", source: "rtsp://example.invalid/stream"}

    assert FFmpegArgsRules.recommend(camera, %{
             status: "ok",
             videoCodec: "h264",
             videoWidth: 0,
             videoHeight: 0
           }) == {:error, :ffprobe_video_parameters_incomplete}
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
