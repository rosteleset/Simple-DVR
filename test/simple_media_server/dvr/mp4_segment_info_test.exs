defmodule SimpleMediaServer.DVR.MP4SegmentInfoTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.DVR.MP4SegmentInfo

  setup do
    MP4SegmentInfo.clear_cache()
    :ok
  end

  test "extracts init and media byte ranges from self-initializing fmp4" do
    path =
      Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4")

    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    styp = box("styp", "msdh")
    sidx = box("sidx", "index")

    moof =
      box(
        "moof",
        box("mfhd", <<0, 0, 0, 0>>) <> box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))
      )

    mdat = box("mdat", "media")

    File.write!(path, [ftyp, moov, styp, sidx, moof, mdat])

    on_exit(fn -> File.rm(path) end)

    init_length = byte_size(ftyp) + byte_size(moov)
    media_length = byte_size(styp) + byte_size(sidx) + byte_size(moof) + byte_size(mdat)

    assert MP4SegmentInfo.for_file(path) ==
             {:ok,
              %{
                init: %{offset: 0, length: init_length},
                media: %{offset: init_length, length: media_length},
                base_decode_time: 123
              }}
  end

  test "caches parsed byte ranges by path size and mtime" do
    path =
      Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4")

    File.write!(path, valid_fmp4())

    on_exit(fn -> File.rm(path) end)

    assert {:ok, info} = MP4SegmentInfo.for_file(path)
    assert :ets.info(MP4SegmentInfo, :size) == 1
    assert MP4SegmentInfo.for_file(path) == {:ok, info}
    assert :ets.info(MP4SegmentInfo, :size) == 1
  end

  test "returns an error when moov is missing" do
    path =
      Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4")

    File.write!(path, [box("ftyp", "isom"), box("mdat", "media")])

    on_exit(fn -> File.rm(path) end)

    assert MP4SegmentInfo.for_file(path) == {:error, :missing_moov}
  end

  test "returns an error for init-only fmp4 without media payload" do
    path =
      Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4")

    File.write!(path, [box("ftyp", "isom"), box("moov", "metadata"), box("styp", "msdh")])

    on_exit(fn -> File.rm(path) end)

    assert MP4SegmentInfo.for_file(path) == {:error, :missing_media_payload}
  end

  defp valid_fmp4 do
    [
      box("ftyp", "isom"),
      box("moov", "metadata"),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))),
      box("mdat", "media")
    ]
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
