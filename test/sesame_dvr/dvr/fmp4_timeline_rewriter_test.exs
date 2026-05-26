defmodule SesameDvr.DVR.FMP4TimelineRewriterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.DVR.FMP4TimelineRewriter

  test "rewrites mfhd sequence number and version 1 tfdt base decode time" do
    fragment =
      [
        box(
          "moof",
          box("mfhd", <<0, 0, 0, 0, 1::32>>) <>
            box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))
        ),
        box(
          "moof",
          box("mfhd", <<0, 0, 0, 0, 2::32>>) <>
            box("traf", box("tfdt", <<1, 0, 0, 0, 213::64>>))
        )
      ]
      |> IO.iodata_to_binary()

    assert {:ok, rewritten} =
             FMP4TimelineRewriter.rewrite_media_timeline(fragment,
               sequence_number: 42,
               base_decode_time: 9_000
             )

    assert rewritten =~ <<42::32>>
    assert rewritten =~ <<43::32>>
    assert rewritten =~ <<9_000::64>>
    assert rewritten =~ <<9_090::64>>
    refute rewritten =~ <<123::64>>
    refute rewritten =~ <<213::64>>
  end

  test "extracts first track timescale from init boxes" do
    init =
      box(
        "moov",
        box(
          "trak",
          box("tkhd", tkhd(1)) <>
            box("mdia", box("mdhd", mdhd(90_000)))
        )
      )

    assert FMP4TimelineRewriter.first_track_timescale(init) == 90_000
  end

  test "rewrites tfdt per track timescale" do
    fragment =
      [
        box(
          "moof",
          box("mfhd", <<0, 0, 0, 0, 1::32>>) <>
            traf(1, 9_000) <>
            traf(2, 480)
        ),
        box(
          "moof",
          box("mfhd", <<0, 0, 0, 0, 2::32>>) <>
            traf(1, 18_000) <>
            traf(2, 960)
        )
      ]
      |> IO.iodata_to_binary()

    assert {:ok, rewritten} =
             FMP4TimelineRewriter.rewrite_media_timeline(fragment,
               sequence_number: 42,
               base_time_us: 5_000_000,
               track_timescales: %{1 => 90_000, 2 => 48_000}
             )

    assert rewritten =~ <<42::32>>
    assert rewritten =~ <<43::32>>
    assert rewritten =~ <<450_000::64>>
    assert rewritten =~ <<459_000::64>>
    assert rewritten =~ <<240_000::64>>
    assert rewritten =~ <<240_480::64>>
    refute rewritten =~ <<9_000::64>>
    refute rewritten =~ <<480::64>>
  end

  test "extracts timescales keyed by track id" do
    init =
      box(
        "moov",
        track(1, 90_000) <>
          track(2, 48_000)
      )

    assert FMP4TimelineRewriter.track_timescales(init) == %{1 => 90_000, 2 => 48_000}
  end

  defp tkhd(track_id) do
    <<0::8, 0::24, 0::32, 0::32, track_id::32, 0::32>>
  end

  defp mdhd(timescale) do
    <<0::8, 0::24, 0::32, 0::32, timescale::32, 0::32, 0::16, 0::16>>
  end

  defp track(track_id, timescale) do
    box(
      "trak",
      box("tkhd", tkhd(track_id)) <>
        box("mdia", box("mdhd", mdhd(timescale)))
    )
  end

  defp traf(track_id, base_decode_time) do
    box(
      "traf",
      box("tfhd", <<0, 0, 0, 0, track_id::32>>) <>
        box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>)
    )
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
