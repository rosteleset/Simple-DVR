defmodule SesameDvr.DVR.PlaylistBuilderTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.PlaylistBuilder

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

  test "checked build matches Elixir builder for media playlist entries" do
    entries = [
      %{
        segment_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
        init_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
        init_byterange: %{length: 1200, offset: 0},
        segment_byterange: %{length: 8100, offset: 1200},
        init_discontinuity_key: :self_initializing_fmp4,
        duration: 4
      },
      %{
        segment_uri: "/dvr/cam1/2024/06/15/14/1718461818000.fmp4",
        init_uri: "/dvr/cam1/2024/06/15/14/1718461818000.fmp4",
        init_byterange: %{length: 1190, offset: 0},
        segment_byterange: %{length: 7900, offset: 1190},
        init_discontinuity_key: :self_initializing_fmp4,
        discontinuity: true,
        duration: 4
      }
    ]

    assert {:ok, checked} = PlaylistBuilder.build_entries_checked(entries, :vod, 4)
    assert checked == PlaylistBuilder.build_entries(entries, :vod, 4)
  end

  test "emits byte-range map and media ranges for self-initializing fmp4 entries" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_byterange: %{length: 1200, offset: 0},
            segment_byterange: %{length: 8100, offset: 1200},
            init_discontinuity_key: :self_initializing_fmp4,
            duration: 4
          },
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
            init_byterange: %{length: 1190, offset: 0},
            segment_byterange: %{length: 7900, offset: 1190},
            init_discontinuity_key: :self_initializing_fmp4,
            duration: 4
          }
        ],
        :live,
        4,
        7
      )

    assert playlist =~
             ~s(#EXT-X-MAP:URI="/dvr/cam1/2024/06/15/14/1718461800000.fmp4",BYTERANGE="1200@0")

    assert playlist =~
             ~s(#EXT-X-MAP:URI="/dvr/cam1/2024/06/15/14/1718461804000.fmp4",BYTERANGE="1190@0")

    assert playlist =~ "#EXT-X-BYTERANGE:8100@1200"
    assert playlist =~ "#EXT-X-BYTERANGE:7900@1190"
    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:7"
    assert playlist =~ "/dvr/cam1/2024/06/15/14/1718461800000.fmp4"
    refute playlist =~ "#EXT-X-DISCONTINUITY"
  end

  test "emits explicit discontinuity before a byte-range segment" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_byterange: %{length: 1200, offset: 0},
            segment_byterange: %{length: 8100, offset: 1200},
            init_discontinuity_key: :self_initializing_fmp4,
            duration: 4
          },
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461818000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461818000.fmp4",
            init_byterange: %{length: 1190, offset: 0},
            segment_byterange: %{length: 7900, offset: 1190},
            init_discontinuity_key: :self_initializing_fmp4,
            discontinuity: true,
            duration: 4
          }
        ],
        :vod,
        4
      )

    assert playlist =~ ~r/1718461800000\.fmp4\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP/
  end
end
