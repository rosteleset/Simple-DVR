defmodule SesameDvr.DVR.PlaylistBuilderTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.PlaylistBuilder

  test "builds playlist with discontinuity when init uri changes" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.fmp4",
            init_uri: "/dvr/cam1/init-legacy.mp4"
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161504.fmp4",
            init_uri: "/dvr/cam1/init-legacy.mp4"
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161920.fmp4",
            init_uri: "/dvr/cam1/init.mp4"
          }
        ],
        :vod,
        4
      )

    assert playlist =~ ~s(#EXT-X-MAP:URI="/dvr/cam1/init-legacy.mp4")
    assert playlist =~ ~s(#EXT-X-DISCONTINUITY)
    assert playlist =~ ~s(#EXT-X-MAP:URI="/dvr/cam1/init.mp4")
    assert playlist =~ "/dvr/cam1/2026-04-20/16/20260420_161500.fmp4"
    assert playlist =~ "/dvr/cam1/2026-04-20/16/20260420_161920.fmp4"
  end

  test "uses per-entry durations for live playlists" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.fmp4",
            init_uri: "/dvr/cam1/init.mp4",
            duration: 10
          },
          %{
            segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161510.fmp4",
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

  test "builds event playlists without endlist" do
    entries = [
      %{
        segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.fmp4",
        init_uri: "/dvr/cam1/init.mp4",
        duration: 4
      }
    ]

    playlist = PlaylistBuilder.build_entries(entries, :event, 4, 7)

    assert playlist =~ "#EXT-X-PLAYLIST-TYPE:EVENT"
    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:7"
    refute playlist =~ "#EXT-X-ENDLIST"
    assert {:ok, checked} = PlaylistBuilder.build_entries_checked(entries, :event, 4, 7)
    assert checked == playlist
  end

  test "emits live discontinuity sequence for sliding all-discontinuity windows" do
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
        segment_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
        init_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
        init_byterange: %{length: 1190, offset: 0},
        segment_byterange: %{length: 7900, offset: 1190},
        init_discontinuity_key: :self_initializing_fmp4,
        discontinuity: true,
        duration: 4
      },
      %{
        segment_uri: "/dvr/cam1/2024/06/15/14/1718461808000.fmp4",
        init_uri: "/dvr/cam1/2024/06/15/14/1718461808000.fmp4",
        init_byterange: %{length: 1180, offset: 0},
        segment_byterange: %{length: 7800, offset: 1180},
        init_discontinuity_key: :self_initializing_fmp4,
        discontinuity: true,
        duration: 4
      }
    ]

    playlist = PlaylistBuilder.build_entries(entries, :live, 4, 42)

    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:42\n#EXT-X-DISCONTINUITY-SEQUENCE:42\n"
    assert playlist |> String.split("#EXT-X-MAP:") |> length() == 4
    assert playlist |> String.split("#EXT-X-BYTERANGE:") |> length() == 4
    assert {:ok, checked} = PlaylistBuilder.build_entries_checked(entries, :live, 4, 42)
    assert checked == playlist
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

  test "checked build preserves program date times" do
    entries = [
      %{
        segment_uri: "/dvr/cam1/2026/06/01/1780280580000.fmp4",
        init_uri: "/dvr/cam1/2026/06/01/1780280580000.fmp4",
        init_byterange: %{length: 760, offset: 0},
        segment_byterange: %{length: 120_000, offset: 760},
        duration: 1.52,
        program_date_time: "2026-06-01T02:23:00.000Z"
      }
    ]

    assert {:ok, checked} = PlaylistBuilder.build_entries_checked(entries, :vod, 1.0)
    assert checked == PlaylistBuilder.build_entries(entries, :vod, 1.0)

    assert checked =~
             "#EXT-X-PROGRAM-DATE-TIME:2026-06-01T02:23:00.000Z\n#EXTINF:1.520,"
  end

  test "checked build matches Elixir builder for live playlist entries" do
    entries = [
      %{
        segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161500.fmp4",
        init_uri: "/dvr/cam1/init.mp4",
        duration: 3.96
      },
      %{
        segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161504.fmp4",
        init_uri: "/dvr/cam1/init.mp4",
        duration: 4.04
      },
      %{
        segment_uri: "/dvr/cam1/2026-04-20/16/20260420_161920.fmp4",
        init_uri: "/dvr/cam1/init-next.mp4",
        discontinuity: true,
        duration: 4.2
      }
    ]

    assert {:ok, checked} = PlaylistBuilder.build_entries_checked(entries, :live, 4, 15)
    assert checked == PlaylistBuilder.build_entries(entries, :live, 4, 15)
  end

  test "checked build falls back to Elixir only for unprotected runtime" do
    entries = [%{segment_uri: "/dvr/cam1/segment.fmp4", duration: 4}]
    native_builder = fn _entries, _mode, _segment_duration, _media_sequence -> :unavailable end

    assert {:ok, checked} =
             PlaylistBuilder.build_entries_checked(entries, :vod, 4, 0,
               native_builder: native_builder
             )

    assert checked == PlaylistBuilder.build_entries(entries, :vod, 4)
  end

  test "checked build fails closed when protected runtime has no native builder" do
    with_protected_version(fn ->
      entries = [%{segment_uri: "/dvr/cam1/segment.fmp4", duration: 4}]
      native_builder = fn _entries, _mode, _segment_duration, _media_sequence -> :unavailable end

      assert PlaylistBuilder.build_entries_checked(entries, :vod, 4, 0,
               native_builder: native_builder
             ) == {:error, "hls_playlist_native_unavailable"}
    end)
  end

  test "checked build does not hide native errors in protected runtime" do
    with_protected_version(fn ->
      entries = [%{segment_uri: "/dvr/cam1/segment.fmp4", duration: 4}]

      native_builder = fn _entries, _mode, _segment_duration, _media_sequence ->
        {:error, "hls_playlist_native_bad_entry"}
      end

      assert PlaylistBuilder.build_entries_checked(entries, :vod, 4, 0,
               native_builder: native_builder
             ) == {:error, "hls_playlist_native_bad_entry"}
    end)
  end

  test "reuses byte-range map across compatible self-initializing fmp4 entries" do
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

    refute playlist =~
             ~s(#EXT-X-MAP:URI="/dvr/cam1/2024/06/15/14/1718461804000.fmp4",BYTERANGE="1190@0")

    assert playlist |> String.split("#EXT-X-MAP:") |> length() == 2
    assert playlist =~ "#EXT-X-BYTERANGE:8100@1200"
    assert playlist =~ "#EXT-X-BYTERANGE:7900@1190"
    assert playlist =~ "#EXT-X-MEDIA-SEQUENCE:7"
    assert playlist =~ "/dvr/cam1/2024/06/15/14/1718461800000.fmp4"
    refute playlist =~ "#EXT-X-DISCONTINUITY"
  end

  test "repeats byte-range map when self-initializing init signature changes" do
    playlist =
      PlaylistBuilder.build_entries(
        [
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461800000.fmp4",
            init_byterange: %{length: 1200, offset: 0},
            segment_byterange: %{length: 8100, offset: 1200},
            init_discontinuity_key: "self_initializing_fmp4:a",
            duration: 4
          },
          %{
            segment_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
            init_uri: "/dvr/cam1/2024/06/15/14/1718461804000.fmp4",
            init_byterange: %{length: 1190, offset: 0},
            segment_byterange: %{length: 7900, offset: 1190},
            init_discontinuity_key: "self_initializing_fmp4:b",
            duration: 4
          }
        ],
        :live,
        4,
        7
      )

    assert playlist =~ ~s(1718461800000.fmp4",BYTERANGE="1200@0")
    assert playlist =~ ~s(1718461804000.fmp4",BYTERANGE="1190@0")
    assert playlist =~ "#EXT-X-BYTERANGE:8100@1200"
    assert playlist =~ "#EXT-X-BYTERANGE:7900@1190"
    assert playlist =~ "#EXT-X-DISCONTINUITY"

    assert playlist =~
             ~r/#EXT-X-MAP:URI="\/dvr\/cam1\/2024\/06\/15\/14\/1718461800000\.fmp4",BYTERANGE="1200@0"\n#EXTINF:4\.000,\n#EXT-X-BYTERANGE:8100@1200\n\/dvr\/cam1\/2024\/06\/15\/14\/1718461800000\.fmp4\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI="\/dvr\/cam1\/2024\/06\/15\/14\/1718461804000\.fmp4",BYTERANGE="1190@0"\n#EXTINF:4\.000,\n#EXT-X-BYTERANGE:7900@1190\n\/dvr\/cam1\/2024\/06\/15\/14\/1718461804000\.fmp4/
  end

  test "repeats byte-range map after explicit self-initializing discontinuity" do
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

    assert playlist =~
             ~r/#EXT-X-MAP:URI="\/dvr\/cam1\/2024\/06\/15\/14\/1718461800000\.fmp4",BYTERANGE="1200@0"\n#EXTINF:4\.000,\n#EXT-X-BYTERANGE:8100@1200\n\/dvr\/cam1\/2024\/06\/15\/14\/1718461800000\.fmp4\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI="\/dvr\/cam1\/2024\/06\/15\/14\/1718461818000\.fmp4",BYTERANGE="1190@0"\n#EXTINF:4\.000,\n#EXT-X-BYTERANGE:7900@1190\n\/dvr\/cam1\/2024\/06\/15\/14\/1718461818000\.fmp4/

    assert playlist =~ ~s(1718461800000.fmp4",BYTERANGE="1200@0")
    assert playlist =~ ~s(1718461818000.fmp4",BYTERANGE="1190@0")
    assert playlist =~ "#EXT-X-BYTERANGE:8100@1200"
    assert playlist =~ "#EXT-X-BYTERANGE:7900@1190"
  end

  defp with_protected_version(fun) when is_function(fun, 0) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_playlist_builder_version_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "buildId" => "build-protected-test",
        "channel" => "protected",
        "protected" => true
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    try do
      fun.()
    after
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
