defmodule SimpleMediaServer.Ingest.RtspResponseSdpTest do
  use ExUnit.Case, async: true

  alias Membrane.RTSP.Response

  test "drops malformed framerate attributes before parsing camera SDP" do
    response = """
    RTSP/1.0 200 OK\r
    Content-Type: application/sdp\r
    Content-Length: 372\r
    \r
    v=0\r
    o=- 38990265062388 38990265062388 IN IP4 100.126.0.88\r
    s=RTSP Session\r
    c=IN IP4 100.126.0.88\r
    t=0 0\r
    a=control:*\r
    a=range:npt=0-\r
    m=video 0 RTP/AVP 96\r
    a=rtpmap:96 H264/90000 \r
    a=range:npt=0-\r
    a=framerate:0S\r
    a=fmtp:96 profile-level-id=4d002a; packetization-mode=1; sprop-parameter-sets=Z00AKpWoHgCJ+WEAAAMAAQAAAwAghA==,aO48gA==\r
    a=framerate:25\r
    a=control:trackID=3\r
    """

    assert {:ok, %Response{status: 200, body: %ExSDP{media: [media]}}} =
             Response.parse(response)

    assert {:framerate, 25.0} = ExSDP.get_attribute(media, :framerate)
  end
end
