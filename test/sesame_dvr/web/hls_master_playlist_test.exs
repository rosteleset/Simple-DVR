defmodule SesameDvr.Web.HLSMasterPlaylistTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.HLSMasterPlaylist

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

  test "uses HEVC hvcC metadata from current init segment", %{
    camera: camera,
    segments_root: segments_root
  } do
    put_hevc_metadata(camera)
    write_init_with_hvcc(segments_root, camera.name)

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
    write_init_with_hvcc(Path.join(volume.root, "segments"), camera.name)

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

  defp put_current_metadata(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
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
        }
      ],
      format: %{"bit_rate" => 3_500_000}
    })
  end

  defp put_ffprobe_error(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
      status: "error",
      source: camera.source,
      error: "previous ffprobe failed"
    })
  end

  defp put_hevc_metadata(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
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

  defp write_init_with_hvcc(segments_root, camera_name) do
    path = Path.join([segments_root, camera_name, "init.mp4"])
    File.mkdir_p!(Path.dirname(path))

    File.write!(path, [
      "prefix",
      <<0, 0, 0, 17>>,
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
    ])
  end
end
