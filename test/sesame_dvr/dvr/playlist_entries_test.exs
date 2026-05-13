defmodule SesameDvr.DVR.PlaylistEntriesTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.PlaylistEntries

  test "builds byte-range playlist entries for self-initializing fmp4 segments" do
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
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.m4s",
               init_uri: "/dvr/cam1/2024/06/15/14/1000.m4s",
               init_byterange: %{offset: 0, length: ^first_init_length},
               segment_byterange: %{offset: ^first_init_length, length: ^first_media_length}
             },
             %{
               segment_uri: "/dvr/cam1/2024/06/15/14/1004.m4s",
               init_uri: "/dvr/cam1/2024/06/15/14/1004.m4s",
               init_byterange: %{offset: 0, length: ^second_init_length},
               segment_byterange: %{offset: ^second_init_length, length: ^second_media_length}
             }
           ] = entries

    assert Enum.all?(
             entries,
             &String.starts_with?(&1.init_discontinuity_key, "self_initializing_fmp4:")
           )

    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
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
               segment_uri: "/dvr/cam1/2024/06/15/14/1000.m4s",
               init_uri: "/dvr/cam1/2024/06/15/14/1000.m4s",
               init_byterange: %{offset: 0, length: 24},
               segment_byterange: %{offset: 24, length: 92},
               init_discontinuity_key: "self_initializing_fmp4:abcdef",
               base_decode_time: 123,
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

  test "infers archive hls durations from segment timestamp cadence" do
    {config, camera_name, _root} = config_fixture()

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2026-04-30/16/20260430_164001.m4s", unix: 1_777_556_401},
        %{relative: "2026-04-30/16/20260430_164011.m4s", unix: 1_777_556_411},
        %{relative: "2026-04-30/16/20260430_164021.m4s", unix: 1_777_556_421},
        %{relative: "2026-04-30/16/20260430_164031.m4s", unix: 1_777_556_431}
      ])

    assert Enum.map(entries, & &1.duration) == [10, 10, 10, 10]
    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
  end

  test "overrides stale fallback hls durations when timestamp cadence is longer" do
    {config, camera_name, _root} = config_fixture()

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2026-04-30/17/20260430_170300.m4s", unix: 1_777_557_780, duration: 4.0},
        %{relative: "2026-04-30/17/20260430_170310.m4s", unix: 1_777_557_790, duration: 4.0},
        %{relative: "2026-04-30/17/20260430_170320.m4s", unix: 1_777_557_800, duration: 4.0},
        %{relative: "2026-04-30/17/20260430_170330.m4s", unix: 1_777_557_810, duration: 4.0}
      ])

    assert Enum.map(entries, & &1.duration) == [10, 10, 10, 10]
    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
  end

  test "uses exact fmp4 fragment duration for archive hls playlist entries" do
    {config, camera_name, root} = config_fixture()

    write_hls_init(root, camera_name)
    write_hls_m4s(root, camera_name, "2026-04-30/17/20260430_170300.m4s", 6.0)
    write_hls_m4s(root, camera_name, "2026-04-30/17/20260430_170307.m4s", 3.0)

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2026-04-30/17/20260430_170300.m4s", unix: 1_777_557_780},
        %{relative: "2026-04-30/17/20260430_170307.m4s", unix: 1_777_557_787}
      ])

    assert Enum.map(entries, & &1.duration) == [6.0, 3.0]
    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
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

    assert [%{segment_uri: "/dvr/cam1/2024/06/15/14/1000.m4s"}] = entries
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
               segment_uri: "/dvr/v/archive-a/cam1/2026/05/09/19/1778353200000.m4s",
               init_uri: "/dvr/v/archive-a/cam1/2026/05/09/19/1778353200000.m4s",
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

  defp write_fmp4(root, camera_name, relative, base_decode_time) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, relative])
    File.mkdir_p!(Path.dirname(path))

    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    styp = box("styp", "msdh")
    moof = box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>)))
    mdat = box("mdat", "media")

    File.write!(path, [ftyp, moov, styp, moof, mdat])

    %{
      init_length: byte_size(ftyp) + byte_size(moov),
      media_length: byte_size(styp) + byte_size(moof) + byte_size(mdat)
    }
  end

  defp write_init_only_fmp4(root, camera_name, relative) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, [box("ftyp", "isom"), box("moov", "metadata"), box("styp", "msdh")])
    path
  end

  defp write_hls_init(root, camera_name) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, "init.mp4"])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, init_mp4())
    path
  end

  defp write_hls_m4s(root, camera_name, relative, duration_seconds) do
    path = Path.join([Config.segments_root(%Config{dvr_root: root}), camera_name, relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, media_fragment(duration_seconds))
    path
  end

  defp init_mp4(track_id \\ 1, timescale \\ 90_000) do
    [
      box("ftyp", "isom"),
      box(
        "moov",
        box(
          "trak",
          box("tkhd", tkhd(track_id)) <>
            box("mdia", box("mdhd", mdhd(timescale)))
        )
      )
    ]
  end

  defp media_fragment(duration_seconds, track_id \\ 1, timescale \\ 90_000) do
    sample_count = 30
    default_sample_duration = round(duration_seconds * timescale / sample_count)

    [
      box("styp", "msdh"),
      box(
        "moof",
        box(
          "traf",
          box("tfhd", tfhd_default_duration(track_id, default_sample_duration)) <>
            box("trun", trun_default_samples(sample_count))
        )
      ),
      box("mdat", "media")
    ]
  end

  defp tkhd(track_id) do
    <<0::8, 0::24, 0::32, 0::32, track_id::32, 0::32>>
  end

  defp mdhd(timescale) do
    <<0::8, 0::24, 0::32, 0::32, timescale::32, 0::32, 0::16, 0::16>>
  end

  defp tfhd_default_duration(track_id, default_sample_duration) do
    <<0::8, 0x000008::24, track_id::32, default_sample_duration::32>>
  end

  defp trun_default_samples(sample_count) do
    <<0::8, 0::24, sample_count::32>>
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
