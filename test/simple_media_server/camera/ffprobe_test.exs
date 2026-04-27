defmodule SimpleMediaServer.Camera.FFprobeTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobe
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  test "parses JSON stdout even when ffprobe writes decoder warnings to stderr" do
    tmp_dir =
      Path.join(System.tmp_dir!(), "sms_ffprobe_test_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp_dir)

    ffprobe_path = Path.join(tmp_dir, "ffprobe")

    File.write!(ffprobe_path, """
    #!/bin/sh
    printf '%s\\n' '[h264 @ 0x123] SEI type 5 size 24 truncated at 23' >&2
    cat <<'JSON'
    {"programs":[],"streams":[{"codec_type":"video","codec_name":"h264","width":1920,"height":1080}],"format":{"bit_rate":"3500000"}}
    JSON
    exit 0
    """)

    File.chmod!(ffprobe_path, 0o755)

    camera = %Camera{
      name: "ffprobe_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    old_path = System.get_env("PATH")
    old_config = Store.get()

    on_exit(fn ->
      restore_env("PATH", old_path)
      :sys.replace_state(Store, fn _state -> old_config end)
      FFprobeStore.clear(camera.name)
      File.rm_rf!(tmp_dir)
    end)

    System.put_env("PATH", "#{tmp_dir}:#{old_path}")
    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    result = FFprobe.run(camera, timeout_ms: 5_000)

    assert result.status == "ok"
    assert [%{"codec_name" => "h264"}] = result.streams
    assert result.format["bit_rate"] == "3500000"
    assert result.stderr =~ "SEI type 5"
    assert FFprobeStore.summary(camera.name).videoCodec == "h264"
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
