defmodule SesameDvr.Web.HLSMasterPlaylistTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Web.HLSMasterPlaylist

  @segment_unix DateTime.to_unix(~U[2024-02-28 10:00:00Z])

  setup do
    dvr_root = Path.join(System.tmp_dir!(), "hls_master_#{System.unique_integer([:positive])}")

    camera = %Camera{
      name: "hls_master_probe_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    old_config = Store.get()
    config = %Config{dvr_root: dvr_root, cameras: [camera]}

    :sys.replace_state(Store, fn _state -> config end)
    FFprobeStore.clear(camera.name)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      FFprobeStore.clear(camera.name)
      File.rm_rf!(dvr_root)
    end)

    {:ok, camera: camera, segments_root: Config.segments_root(config)}
  end

  test "returns error when master playlist cache is empty", %{camera: camera} do
    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1") == :error
    assert FFprobeStore.summary_current(camera) == nil
  end

  test "uses cached stream metadata", %{camera: camera} do
    put_current_metadata(camera)

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1")

    assert playlist =~ "#EXT-X-STREAM-INF:"
    assert playlist =~ ~s(CODECS="avc1.640029")
  end

  test "uses configured AAC audio when cached stream metadata is video-only", %{camera: camera} do
    camera = %{camera | audio_codec: "aac"}
    put_current_metadata(camera)

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1")

    assert playlist =~ ~s(CODECS="avc1.640029,mp4a.40.2")
  end

  test "uses configured AAC audio when cached stream metadata has PCM audio", %{camera: camera} do
    camera = %{camera | audio_codec: "aac"}
    put_current_metadata(camera, [%{"codec_type" => "audio", "codec_name" => "pcm_alaw"}])

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1")

    assert playlist =~ ~s(CODECS="avc1.640029,mp4a.40.2")
  end

  test "estimates video bandwidth when only audio bitrate is cached", %{camera: camera} do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "ok",
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "h264",
          "profile" => "High",
          "level" => 41,
          "width" => 1920,
          "height" => 1080,
          "avg_frame_rate" => "25/1"
        },
        %{
          "codec_type" => "audio",
          "codec_name" => "aac",
          "bit_rate" => "64000"
        }
      ],
      format: %{}
    })

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1")

    assert playlist =~ "BANDWIDTH=3692800"
    assert playlist =~ "AVERAGE-BANDWIDTH=2769600"
  end

  test "uses HEVC hvcC metadata from current init segment", %{
    camera: camera,
    segments_root: segments_root
  } do
    put_hevc_metadata(camera)
    write_segment_with_hvcc(segments_root, camera.name, @segment_unix)
    start_supervised!({SegmentIndex, camera})
    wait_for_latest_entry(camera.name)

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.fmp4.m3u8?media=1")

    assert playlist =~ ~s(CODECS="hvc1.1.2.H150.90,mp4a.40.2")
  end

  test "uses HEVC hvcC metadata from configured storage write volume", %{
    camera: camera,
    segments_root: legacy_segments_root
  } do
    root = Path.dirname(legacy_segments_root)
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    :sys.replace_state(Store, fn _state -> config end)
    put_hevc_metadata(camera)
    segments_root = Path.join(volume.root, "segments")
    segment_path = write_segment_with_hvcc(segments_root, camera.name, @segment_unix)
    start_supervised!({SegmentIndex, camera})

    relative = Path.relative_to(segment_path, Path.join([segments_root, camera.name]))

    SegmentIndex.segment_created(camera.name, segment_path, %{
      writer_committed: true,
      relative: relative,
      volume_id: volume.id,
      layout: :archive_fmp4,
      unix: @segment_unix,
      unix_ms: @segment_unix * 1_000,
      hour_key: Path.dirname(relative),
      duration: 4,
      duration_exact: true
    })

    wait_for_latest_entry(camera.name)

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.fmp4.m3u8?media=1")

    assert playlist =~ ~s(CODECS="hvc1.1.2.H150.90,mp4a.40.2")
  end

  test "returns error for HEVC when current init segment has no hvcC", %{camera: camera} do
    put_hevc_metadata(camera)

    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.fmp4.m3u8?media=1") ==
             :error
  end

  test "does not retry ffprobe after failed cache", %{camera: camera} do
    put_ffprobe_error(camera)

    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1") == :error
  end

  defp put_current_metadata(%Camera{} = camera, audio_streams \\ []) do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "ok",
      streams:
        [
          %{
            "codec_type" => "video",
            "codec_name" => "h264",
            "profile" => "High",
            "level" => 41,
            "width" => 1920,
            "height" => 1080,
            "avg_frame_rate" => "25/1"
          }
        ] ++ audio_streams,
      format: %{"bit_rate" => 3_500_000}
    })
  end

  defp put_ffprobe_error(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "error",
      source: camera.source,
      error: "previous ffprobe failed"
    })
  end

  defp put_hevc_metadata(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "ok",
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "hevc",
          "profile" => "Main",
          "level" => 150,
          "width" => 1920,
          "height" => 1080,
          "avg_frame_rate" => "12/1"
        },
        %{"codec_type" => "audio", "codec_name" => "aac"}
      ],
      format: %{"bit_rate" => 3_500_000}
    })
  end

  defp write_segment_with_hvcc(segments_root, camera_name, unix) do
    datetime = DateTime.from_unix!(unix)

    relative =
      Path.join([
        Integer.to_string(datetime.year),
        pad2(datetime.month),
        pad2(datetime.day),
        pad2(datetime.hour),
        "#{unix * 1_000}.fmp4"
      ])

    path = Path.join([segments_root, camera_name, relative])
    File.mkdir_p!(Path.dirname(path))

    File.write!(path, [
      box("ftyp", "isom"),
      box("moov", ["metadata", hvcc_payload()]),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, 100::64>>))),
      box("mdat", "media")
    ])

    path
  end

  defp wait_for_latest_entry(camera_name, attempts \\ 40)

  defp wait_for_latest_entry(_camera_name, 0), do: flunk("segment did not reach SegmentIndex")

  defp wait_for_latest_entry(camera_name, attempts) do
    case SegmentIndex.latest_entry(camera_name) do
      %{full_path: _path} ->
        :ok

      _other ->
        Process.sleep(25)
        wait_for_latest_entry(camera_name, attempts - 1)
    end
  end

  defp hvcc_payload do
    [
      "hvcC",
      <<
        1,
        0x21,
        0x40,
        0x00,
        0x00,
        0x00,
        0x90,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        150
      >>,
      "suffix"
    ]
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end

  defp pad2(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")
end
