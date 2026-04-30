defmodule SimpleMediaServer.DVR.PlaylistEntriesTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.DVR.PlaylistEntries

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
               init_uri: "/dvr/cam1/2024/06/15/14/1000.fmp4",
               init_byterange: %{offset: 0, length: ^first_init_length},
               segment_byterange: %{offset: ^first_init_length, length: ^first_media_length},
               init_discontinuity_key: :self_initializing_fmp4
             },
             %{
               init_uri: "/dvr/cam1/2024/06/15/14/1004.fmp4",
               init_byterange: %{offset: 0, length: ^second_init_length},
               segment_byterange: %{offset: ^second_init_length, length: ^second_media_length},
               init_discontinuity_key: :self_initializing_fmp4
             }
           ] = entries

    refute Enum.any?(entries, &Map.get(&1, :discontinuity))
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

  test "skips init-only self-initializing fmp4 segments" do
    {config, camera_name, root} = config_fixture()

    write_fmp4(root, camera_name, "2024/06/15/14/1000.fmp4", 100)
    write_init_only_fmp4(root, camera_name, "2024/06/15/14/1004.fmp4")

    entries =
      PlaylistEntries.build(config, camera_name, [
        %{relative: "2024/06/15/14/1000.fmp4", unix: 1000, duration: 4, layout: :archive_fmp4},
        %{relative: "2024/06/15/14/1004.fmp4", unix: 1004, duration: 4, layout: :archive_fmp4}
      ])

    assert [%{segment_uri: "/dvr/cam1/2024/06/15/14/1000.fmp4"}] = entries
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

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
