defmodule SimpleMediaServer.Web.HLSMasterPlaylistTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Web.HLSMasterPlaylist

  setup do
    camera = %Camera{
      name: "hls_master_probe_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    old_config = Store.get()

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)
    FFprobeStore.clear(camera.name)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      FFprobeStore.clear(camera.name)
    end)

    {:ok, camera: camera}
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
end
