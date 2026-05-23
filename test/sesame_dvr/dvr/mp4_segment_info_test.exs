defmodule SesameDvr.DVR.MP4SegmentInfoTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.MP4SegmentInfo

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
    init_signature = init_signature([ftyp, moov])

    assert MP4SegmentInfo.for_file(path) ==
             {:ok,
              %{
                init: %{offset: 0, length: init_length},
                init_signature: init_signature,
                media: %{offset: init_length, length: media_length},
                base_decode_time: 123,
                fragment_count: 1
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

  test "bounds parsed byte range cache size" do
    previous = Application.get_env(:sesame_dvr, :mp4_segment_info_cache_max_entries)
    Application.put_env(:sesame_dvr, :mp4_segment_info_cache_max_entries, 2)

    paths =
      for _index <- 1..3 do
        path =
          Path.join(
            System.tmp_dir!(),
            "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4"
          )

        File.write!(path, valid_fmp4())
        path
      end

    on_exit(fn ->
      restore_env(:mp4_segment_info_cache_max_entries, previous)
      Enum.each(paths, &File.rm/1)
    end)

    Enum.each(paths, fn path ->
      assert {:ok, _info} = MP4SegmentInfo.for_file(path)
    end)

    assert :ets.info(MP4SegmentInfo, :size) <= 2
  end

  test "extracts duration from self-initializing fmp4 media boxes" do
    path =
      Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}.fmp4")

    File.write!(path, valid_duration_fmp4())

    on_exit(fn -> File.rm(path) end)

    assert {:ok, %{duration: 3.0}} = MP4SegmentInfo.for_file(path)
    assert MP4SegmentInfo.duration(path) == {:ok, 3.0}
  end

  test "extracts duration from media-only m4s using init track timescale" do
    root = Path.join(System.tmp_dir!(), "sms_mp4_segment_#{System.unique_integer([:positive])}")
    init_path = Path.join(root, "init.mp4")
    segment_path = Path.join(root, "segment.fmp4")

    File.mkdir_p!(root)
    File.write!(init_path, init_mp4())
    File.write!(segment_path, media_fragment())

    on_exit(fn -> File.rm_rf(root) end)

    assert MP4SegmentInfo.duration(segment_path, init_path) == {:ok, 3.0}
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

  defp restore_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp init_signature(iodata) do
    iodata
    |> IO.iodata_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp valid_duration_fmp4 do
    [
      init_mp4(),
      media_fragment()
    ]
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

  defp media_fragment(track_id \\ 1, default_sample_duration \\ 9_000, sample_count \\ 30) do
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
