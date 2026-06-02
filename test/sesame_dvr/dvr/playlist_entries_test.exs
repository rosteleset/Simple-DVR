defmodule SesameDvr.DVR.PlaylistEntriesTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.PlaylistEntries

  test "builds byte-range playlist entries for independent self-initializing fmp4 segments" do
    {config, camera_name, root} = config_fixture()

    first = write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100)
    second = write_fmp4(root, camera_name, "2024/06/15/14/1004.fmp4", 200)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2024/06/15/14/1000.fmp4", unix: 1000, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1004.fmp4", unix: 1004, duration: 4, layout: :archive_fmp4}
      ])

    first_init_length = first.init_length
    first_media_length = first.media_length
    second_init_length = second.init_length
    second_media_length = second.media_length

    assert [
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_byterange: %{offset: 0, length: ^first_init_length},
               segment_byterange: %{offset: ^first_init_length, length: ^first_media_length},
               fragment_count: 1
             },
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1004.mp4",
               init_uri: "/dvr/cam1/2024/06/15/14/1004.mp4",
               init_byterange: %{offset: 0, length: ^second_init_length},
               segment_byterange: %{offset: ^second_init_length, length: ^second_media_length},
               fragment_count: 1
             }
           ] = entries

    assert Enum.all?(
             entries,
             &String.starts_with?(&1.init_discontinuity_key, "self_initializing_fmp4:")
           )

    assert [first_entry, second_entry] = entries
    refute Map.get(first_entry, :discontinuity)
    assert second_entry.discontinuity == true
  end

  test "can keep self-initializing fmp4 entries continuous for live HLS rewrite" do
    {config, camera_name, root} = config_fixture()

    first = write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100, fragments: 2)
    second = write_fmp4(root, camera_name, "2024/06/15/14/1004.fmp4", 200, fragments: 3)

    entries =
      PlaylistEntries.build(
        config,
        camera_name,
        [
          %{
            relative: "2024/06/15/14/1000.fmp4",
            unix: 1000,
            duration: 4,
            layout: :archive_fmp4
          },
          %{
            relative: "2024/06/15/14/1004.fmp4",
            unix: 1004,
            duration: 5,
            layout: :archive_fmp4
          }
        ],
        self_initializing_fmp4_timeline: :continuous,
        self_initializing_fmp4_rewrite_query: true
      )

    assert [
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4?base_us=0&frag_seq=0",
               segment_byterange: %{offset: first_init_length, length: first_media_length},
               fragment_count: 2
             },
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1004.mp4?base_us=4000000&frag_seq=2",
               segment_byterange: %{offset: second_init_length, length: second_media_length},
               fragment_count: 3
             }
           ] = entries

    assert first_init_length == first.init_length
    assert first_media_length == first.media_length
    assert second_init_length == second.init_length
    assert second_media_length == second.media_length
    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
  end

  test "keeps native-continuous fmp4 entries without live HLS rewrite query by default" do
    {config, camera_name, root} = config_fixture()

    write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100, fragments: 2)

    entries =
      PlaylistEntries.build(
        config,
        camera_name,
        [
          %{
            relative: "2024/06/15/14/1000.fmp4",
            unix: 1000,
            duration: 4,
            layout: :archive_fmp4
          }
        ],
        self_initializing_fmp4_timeline: :continuous
      )

    assert [%{segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4"}] = entries
  end

  test "uses persisted byte-range metadata for self-initializing fmp4 segments" do
    {config, camera_name, _root} = config_fixture()

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{
          relative: "2024/06/15/14/1000.fmp4",
          unix: 1000,
          duration: 4.25,
          duration_exact: true,
          layout: :archive_fmp4,
          init_byterange: %{offset: 0, length: 24},
          segment_byterange: %{offset: 24, length: 92},
          init_signature: "abcdef",
          base_decode_time: 123
        }
      ])

    assert [
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_byterange: %{offset: 0, length: 24},
               segment_byterange: %{offset: 24, length: 92},
               init_discontinuity_key: "self_initializing_fmp4:abcdef",
               base_decode_time: 123,
               duration: 4.25,
               duration_exact: true
             }
           ] = entries
  end

  test "hydrates missing fragment count for persisted fmp4 byte-ranges" do
    {config, camera_name, root} = config_fixture()

    segment = write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100, fragments: 3)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{
          relative: "2024/06/15/14/1000.fmp4",
          unix: 1000,
          duration: 4.25,
          duration_exact: true,
          layout: :archive_fmp4,
          init_byterange: %{offset: 0, length: segment.init_length},
          segment_byterange: %{offset: segment.init_length, length: segment.media_length}
        }
      ])

    assert [%{fragment_count: 3}] = entries
  end

  test "can build self-initializing fmp4 entries from persisted metadata without opening media files" do
    {config, camera_name, _root} = config_fixture()

    entries =
      PlaylistEntries.build(
        config,
        camera_name,
        [
          %{
            relative: "2024/06/15/14/1000.fmp4",
            unix: 1000,
            duration: 4.25,
            duration_exact: true,
            layout: :archive_fmp4,
            init_byterange: %{offset: 0, length: 24},
            segment_byterange: %{offset: 24, length: 92},
            init_signature: "abcdef"
          }
        ],
        hydrate_media_metadata: false
      )

    assert [
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_uri: "/dvr/cam1/2024/06/15/14/1000.mp4",
               init_byterange: %{offset: 0, length: 24},
               segment_byterange: %{offset: 24, length: 92},
               duration: 4.25,
               duration_exact: true
             }
           ] = entries
  end

  test "marks gaps and timeline resets as discontinuities" do
    {config, camera_name, root} = config_fixture()

    write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100)
    write_fmp4(root, camera_name, "2024/06/15/14/1018.fmp4", 200)
    write_fmp4(root, camera_name, "2024/06/15/14/1022.fmp4", 20)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2024/06/15/14/1000.fmp4", unix: 1000, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1018.fmp4", unix: 1018, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1022.fmp4", unix: 1022, duration: 4, layout: :archive_fmp4}
      ])

    assert [first, gap, reset] = entries
    refute Map.get(first, :discontinuity)
    assert gap.discontinuity == true
    assert reset.discontinuity == true
  end

  test "marks repeated fmp4 base decode time as discontinuity" do
    {config, camera_name, root} = config_fixture()

    write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 0)
    write_fmp4(root, camera_name, "2024/06/15/14/1004.fmp4", 0)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2024/06/15/14/1000.fmp4", unix: 1000, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1004.fmp4", unix: 1004, duration: 4, layout: :archive_fmp4}
      ])

    assert [first, repeated] = entries
    refute Map.get(first, :discontinuity)
    assert repeated.discontinuity == true
  end

  test "skips init-only self-initializing fmp4 segments" do
    {config, camera_name, root} = config_fixture()

    write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100)
    write_init_only_fmp4(root, camera_name, "2024/06/15/14/1004.fmp4")

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2024/06/15/14/1000.fmp4", unix: 1000, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1004.fmp4", unix: 1004, duration: 4, layout: :archive_fmp4}
      ])

    assert [%{segment_uri: "/dvr/cam1/2024/06/15/14/1000.mp4"}] = entries
  end

  test "builds volume-addressed entries when segment has volume id" do
    {config, camera_name, root} = config_fixture()
    volume_root = Path.join(root, "volume-a")

    config = %{
      config
      | storage: %Storage{
          mode: "multi_volume",
          volumes: [%Volume{id: "archive-a", root: volume_root}],
          write_policy: %WritePolicy{type: "single", volume_id: "archive-a"}
        }
    }

    first = write_fmp4(volume_root, camera_name, "2026/05/09/19/1778353200000.fmp4", 100)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{
          relative: "2026/05/09/19/1778353200000.fmp4",
          unix: 1_778_353_200,
          duration: 4,
          layout: :archive_fmp4,
          volume_id: "archive-a"
        }
      ])

    first_init_length = first.init_length
    first_media_length = first.media_length

    assert [
             %{
               segment_uri: "/dvr/v/archive-a/cam1/2026/05/09/19/1778353200000.mp4",
               init_uri: "/dvr/v/archive-a/cam1/2026/05/09/19/1778353200000.mp4",
               init_byterange: %{offset: 0, length: ^first_init_length},
               segment_byterange: %{offset: ^first_init_length, length: ^first_media_length}
             }
           ] = entries
  end

  defp config_fixture do
    root =
      Path.join(System.tmp_dir!(), "sms_playlist_entries_#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)
    config = %Config{dvr_root: root, segment_duration: 4}
    {config, "cam1", root}
  end

  defp write_fmp4(root, camera_name, relative, base_decode_time, opts \\ []) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, relative])
    File.mkdir_p!(Path.dirname(path))

    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    styp = box("styp", "msdh")
    fragments = Keyword.get(opts, :fragments, 1)

    moofs =
      Enum.map(0..(fragments - 1), fn index ->
        box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time + index::64>>)))
      end)

    mdat = box("mdat", "media")
    media = [styp, moofs, mdat]

    File.write!(path, [ftyp, moov, media])

    %{
      init_length: byte_size(ftyp) + byte_size(moov),
      media_length: IO.iodata_length(media),
      fragment_count: fragments
    }
  end

  defp write_init_only_fmp4(root, camera_name, relative) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, [box("ftyp", "isom"), box("moov", "metadata"), box("styp", "msdh")])
    path
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
