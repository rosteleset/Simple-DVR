defmodule SimpleMediaServer.Ingest.RtspSourceTrackFilterTest do
  use ExUnit.Case, async: true

  alias Membrane.RTSP.Response
  alias Membrane.RTSP.Source.ConnectionManager

  test "keeps only accepted RTP encodings before RTSP SETUP" do
    response = response_with_video_pcma_and_aac()

    tracks =
      ConnectionManager.get_tracks(response, [:video, :audio], [
        "H264",
        "MPEG4-GENERIC"
      ])

    assert Enum.map(tracks, & &1.control_path) == ["trackID=1", "trackID=3"]
    assert Enum.map(tracks, & &1.rtpmap.encoding) == ["H264", "MPEG4-GENERIC"]
  end

  test "preserves legacy behavior when accepted RTP encodings are not configured" do
    response = response_with_video_pcma_and_aac()

    tracks = ConnectionManager.get_tracks(response, [:video, :audio])

    assert Enum.map(tracks, & &1.control_path) == ["trackID=1", "trackID=2", "trackID=3"]
  end

  defp response_with_video_pcma_and_aac do
    sdp = """
    v=0\r
    o=- 1 1 IN IP4 127.0.0.1\r
    s=RTSP Session\r
    c=IN IP4 127.0.0.1\r
    t=0 0\r
    m=video 0 RTP/AVP 96\r
    a=rtpmap:96 H264/90000\r
    a=control:trackID=1\r
    m=audio 0 RTP/AVP 8\r
    a=rtpmap:8 PCMA/8000\r
    a=control:trackID=2\r
    m=audio 0 RTP/AVP 97\r
    a=rtpmap:97 MPEG4-GENERIC/44100/2\r
    a=fmtp:97 streamtype=5; profile-level-id=1; mode=AAC-hbr; config=1210; SizeLength=13; IndexLength=3; IndexDeltaLength=3\r
    a=control:trackID=3\r
    """

    raw = """
    RTSP/1.0 200 OK\r
    Content-Type: application/sdp\r
    Content-Length: #{byte_size(sdp)}\r
    \r
    #{sdp}\
    """

    assert {:ok, response} = Response.parse(raw)
    response
  end
end
