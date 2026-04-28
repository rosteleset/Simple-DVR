defmodule SimpleMediaServer.DVR.PlaylistBuilderTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.DVR.PlaylistBuilder

  test "builds playlist with discontinuity when init uri changes" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.m4s",
            init_uri: "/dvr/cam1/init-legacy.mp4"
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161504.m4s",
            init_uri: "/dvr/cam1/init-legacy.mp4"
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161920.m4s",
            init_uri: "/dvr/cam1/init.mp4"
          }
        ],
        :vod,
        4
      )

    assert playlist =~ ~s(#EXT-X-MAP:URI="/dvr/cam1/init-legacy.mp4")
    assert playlist =~ ~s(#EXT-X-DISCONTINUITY)
    assert playlist =~ ~s(#EXT-X-MAP:URI="/dvr/cam1/init.mp4")
    assert playlist =~ "/dvr/cam1/2026-04-20/16/20260420_161500.m4s"
    assert playlist =~ "/dvr/cam1/2026-04-20/16/20260420_161920.m4s"
  end

  test "uses per-entry durations for live playlists" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.m4s",
            init_uri: "/dvr/cam1/init.mp4",
            duration: 10
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161510.m4s",
            init_uri: "/dvr/cam1/init.mp4",
            duration: 10.4
          }
        ],
        :live,
        4,
        12
      )

    assert playlist =~ "#EXT-X-TARGETDURATION:11"
    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:12"
    assert playlist =~ "#EXTINF:10.000,"
    assert playlist =~ "#EXTINF:10.400,"
  end
end
