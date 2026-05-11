defmodule SesameDvr.Ingest.ArchiveFMP4CommitterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.ArchiveFMP4Committer
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

  test "commits native self-initializing fMP4 segment from staging" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:00:00Z], :millisecond)
    source_path = Path.join(producer_dir, "#{unix_ms}.fmp4")

    File.mkdir_p!(producer_dir)
    File.write!(source_path, valid_duration_fmp4())

    assert {committed, [%{status: :committed, target: target_path, volume_id: "archive-a"}]} =
             ArchiveFMP4Committer.commit_once(
               config,
               camera,
               producer_dir,
               MapSet.new(),
               min_age_ms: 0,
               codecs: %{video: "h264", audio: "aac"},
               volume: volume
             )

    assert MapSet.size(committed) == 0
    assert File.regular?(target_path)
    refute File.exists?(source_path)
    assert String.ends_with?(target_path, "/2026/05/10/07/#{unix_ms}.fmp4")

    assert {:ok, hour_index} = HourIndex.load(Path.dirname(target_path))
    expected_filename = "#{unix_ms}.fmp4"

    assert [
             %{
               filename: ^expected_filename,
               duration: 3.0,
               duration_exact: true,
               codecs: %{video: "h264", audio: "aac"},
               layout: :archive_fmp4
             }
           ] = hour_index.segments

    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"]["2026/05/10/07"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "uses native segment playlist duration before parsing archive fMP4" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    first_ms = DateTime.to_unix(~U[2026-05-10 07:10:00Z], :millisecond)
    second_ms = first_ms + 4_000

    File.mkdir_p!(producer_dir)
    File.write!(Path.join(producer_dir, "#{first_ms}.fmp4"), valid_duration_fmp4())
    File.write!(Path.join(producer_dir, "#{second_ms}.fmp4"), valid_duration_fmp4())
    File.write!(Path.join(producer_dir, "index.m3u8"), segment_playlist(first_ms, 4.25))

    assert {_committed, [%{status: :committed}, %{status: :committed}]} =
             ArchiveFMP4Committer.commit_once(
               config,
               camera,
               producer_dir,
               MapSet.new(),
               min_age_ms: 0,
               codecs: %{video: "h264"},
               volume: volume
             )

    {:ok, hour_index} =
      HourIndex.load(
        Path.join([
          volume.root,
          "segments",
          "cam1",
          "2026",
          "05",
          "10",
          "07"
        ])
      )

    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"

    assert [
             %{filename: ^first_filename, duration: 4.25, duration_exact: true},
             %{filename: ^second_filename, duration: 3.0, duration_exact: true}
           ] = hour_index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "keeps source uncommitted when no writable volume is available" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:00:00Z], :millisecond)
    source_path = Path.join(producer_dir, "#{unix_ms}.fmp4")

    File.mkdir_p!(producer_dir)
    File.write!(source_path, valid_duration_fmp4())

    assert {committed, [%{status: :error, source: ^source_path}]} =
             ArchiveFMP4Committer.commit_once(
               config,
               camera,
               producer_dir,
               MapSet.new(),
               min_age_ms: 0,
               volume_selector: fn _config, _camera -> {:error, :no_writable_volume} end
             )

    assert MapSet.size(committed) == 0
    assert File.exists?(source_path)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "waits for segment muxer placeholders to become readable MP4 files" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:00:00Z], :millisecond)
    placeholder_path = Path.join(producer_dir, "#{unix_ms}.fmp4")
    literal_pattern_path = Path.join(producer_dir, "%s000.fmp4")

    File.mkdir_p!(producer_dir)
    File.write!(placeholder_path, mp4_placeholder())
    File.write!(literal_pattern_path, valid_duration_fmp4())

    assert {committed, []} =
             ArchiveFMP4Committer.commit_once(
               config,
               camera,
               producer_dir,
               MapSet.new(),
               min_age_ms: 0,
               volume: volume
             )

    assert MapSet.size(committed) == 0
    assert File.exists?(placeholder_path)
    assert File.exists?(literal_pattern_path)
    refute File.exists?(Path.join(volume.root, "segments/cam1"))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "removes completed producer staging files on stop" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2026-05-10 07:00:00Z], :millisecond)
    source_path = Path.join(producer_dir, "#{unix_ms}.fmp4")

    File.mkdir_p!(producer_dir)
    File.write!(source_path, valid_duration_fmp4())

    {:ok, pid} =
      ArchiveFMP4Committer.start_link(config, camera, producer_dir,
        volume: volume,
        min_age_ms: 0,
        scan_interval_ms: 10_000
      )

    assert :ok = ArchiveFMP4Committer.stop(pid)

    refute File.exists?(source_path)
    refute File.exists?(producer_dir)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "stores compact config in process state" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    File.mkdir_p!(producer_dir)

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ffmpeg_input_args: ["-rtsp_transport", "tcp"],
      retention_days: 7
    }

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      cameras: [camera, %Camera{name: "cam2", source: "rtsp://example.invalid/2"}],
      onvif_devices: [%OnvifDevice{id: "dev1", name: "dev1"}]
    }

    {:ok, pid} =
      ArchiveFMP4Committer.start_link(config, camera, producer_dir, scan_interval_ms: 10_000)

    state = :sys.get_state(pid)

    assert state.config.cameras == []
    assert state.config.onvif_devices == []
    assert state.config.dvr_root == config.dvr_root
    assert state.camera.name == camera.name
    assert state.camera.source == camera.source
    assert state.camera.ffmpeg_input_args == camera.ffmpeg_input_args
    assert state.camera.retention_days == nil

    assert :ok = ArchiveFMP4Committer.stop(pid)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_archive_fmp4_committer_#{System.system_time(:nanosecond)}_#{System.unique_integer([:positive])}"
    )
  end

  defp valid_duration_fmp4 do
    [
      init_mp4(),
      media_fragment()
    ]
  end

  defp segment_playlist(unix_ms, duration) do
    """
    #EXTM3U
    #EXT-X-VERSION:3
    #EXTINF:#{duration},
    #{unix_ms}.fmp4
    """
  end

  defp mp4_placeholder do
    <<28::32, "ftyp", "iso5", 0::32, "iso5", "iso6", "mp41">>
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
