defmodule SimpleMediaServer.SRS.ClientTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.SRS.Client

  test "detects streams in SRS API response" do
    response = %{
      "code" => 0,
      "streams" => [
        %{"name" => "cam1", "video" => %{"codec" => "H264"}},
        %{"name" => "cam2", "video" => %{"codec" => "H264"}}
      ]
    }

    assert Client.stream_present_in_response?(response, "cam1")
    assert Client.stream_present_in_response?(response, "cam2")
    refute Client.stream_present_in_response?(response, "cam3")
  end

  test "normalizes SRS stream statistics" do
    response = %{
      "code" => 0,
      "streams" => [
        %{
          "id" => "vid-1",
          "name" => "cam1",
          "app" => "live",
          "url" => "127.0.0.1/live/cam1",
          "clients" => 2,
          "frames" => 100,
          "recv_bytes" => 12_000,
          "send_bytes" => 3_000,
          "live_ms" => 1_777_307_949_678,
          "kbps" => %{"recv_30s" => 948, "send_30s" => 12},
          "publish" => %{"active" => true},
          "video" => %{
            "codec" => "H264",
            "profile" => "Main",
            "level" => "4.1",
            "width" => 1920,
            "height" => 1080
          },
          "audio" => nil
        }
      ]
    }

    assert {:ok,
            [
              %{
                name: "cam1",
                id: "vid-1",
                app: "live",
                clients: 2,
                viewerClients: 1,
                publisherClients: 1,
                frames: 100,
                recvBytes: 12_000,
                sendBytes: 3_000,
                recvKbps: 948,
                sendKbps: 12,
                publishActive: true,
                liveMs: 1_777_307_949_678,
                video: %{codec: "H264", width: 1920, height: 1080},
                audio: nil
              }
            ]} = Client.streams_in_response(response)
  end

  test "extracts stream name from RTMP push URL" do
    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/cam1") == "cam1"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/nested/cam2?token=1") ==
             "cam2"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/vi-pribrejny-cam4") ==
             "vi-pribrejny-cam4"
  end
end
