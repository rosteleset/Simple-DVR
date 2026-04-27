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

  test "extracts stream name from RTMP push URL" do
    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/cam1") == "cam1"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/nested/cam2?token=1") ==
             "cam2"

    assert Client.stream_name_from_rtmp_url("rtmp://127.0.0.1/live/vi-pribrejny-cam4") ==
             "vi-pribrejny-cam4"
  end
end
