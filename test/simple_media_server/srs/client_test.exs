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

  test "extracts compact stream name set from SRS response" do
    response = %{
      "code" => 0,
      "streams" => [
        %{"name" => "cam1", "video" => %{"codec" => "H264"}},
        %{"name" => "cam2", "publish" => %{"active" => true}},
        %{"id" => "broken"}
      ]
    }

    assert {:ok, names} = Client.stream_names_in_response(response)
    assert MapSet.equal?(names, MapSet.new(["cam1", "cam2"]))
  end

  test "returns empty stream name set for missing SRS streams list" do
    assert {:ok, names} = Client.stream_names_in_response(%{"code" => 0})
    assert MapSet.size(names) == 0
  end

  test "normalizes SRS client sessions" do
    response = %{
      "code" => 0,
      "clients" => [
        %{
          "id" => 42,
          "ip" => "203.0.113.10",
          "stream" => "cam1",
          "app" => "live",
          "vhost" => "127.0.0.1",
          "type" => "rtc-play",
          "url" => "/live/cam1",
          "pageUrl" => "https://example.test/player",
          "tcUrl" => "rtmp://127.0.0.1/live",
          "publish" => false,
          "alive" => 12_000,
          "recv_bytes" => 100,
          "send_bytes" => 20_000,
          "kbps" => %{"recv_30s" => 1, "send_30s" => 850},
          "schema" => "rtc"
        }
      ]
    }

    assert {:ok,
            [
              %{
                protocol: "srs",
                id: "42",
                ip: "203.0.113.10",
                stream: "cam1",
                app: "live",
                vhost: "127.0.0.1",
                type: "rtc-play",
                url: "/live/cam1",
                pageUrl: "https://example.test/player",
                tcUrl: "rtmp://127.0.0.1/live",
                publish: false,
                aliveMs: 12_000,
                recvBytes: 100,
                sendBytes: 20_000,
                recvKbps: 1,
                sendKbps: 850,
                extra: %{"schema" => "rtc"}
              }
            ]} = Client.clients_in_response(response)
  end

  test "extracts SRS client stream from WHEP query url" do
    response = %{
      "code" => 0,
      "clients" => [
        %{
          "id" => "rtc-1",
          "ip" => "203.0.113.20",
          "type" => "rtc-play",
          "url" => "/rtc/v1/whep/?app=live&stream=cam-whep"
        }
      ]
    }

    assert {:ok, [%{stream: "cam-whep", app: "live"}]} = Client.clients_in_response(response)
  end

  test "separates playback sessions from publisher sessions" do
    sessions = [
      %{id: "publisher-1", stream: "cam1", type: "rtmp-publish", publish: true},
      %{id: "viewer-1", stream: "cam1", type: "rtc-play", publish: false},
      %{id: "publisher-2", stream: "cam2", type: "RTMP-PUBLISH", publish: false}
    ]

    assert Client.playback_sessions(sessions) == [
             %{id: "viewer-1", stream: "cam1", type: "rtc-play", publish: false}
           ]

    assert Client.publisher_session_count(sessions) == 2
  end

  test "extracts stream name from RTMP push URL" do
    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/cam1") == "cam1"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/nested/cam2?token=1") ==
             "cam2"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/vi-pribrejny-cam4") ==
             "vi-pribrejny-cam4"
  end
end
