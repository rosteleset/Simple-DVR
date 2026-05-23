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

  defp tkhd(track_id) do
    <<0::8, 0::24, 0::32, 0::32, track_id::32, 0::32>>
  end

  defp mdhd(timescale) do
    <<0::8, 0::24, 0::32, 0::32, timescale::32, 0::32, 0::16, 0::16>>
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
