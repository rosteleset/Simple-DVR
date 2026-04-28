defmodule SimpleMediaServer.Camera.FFprobeRetryTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeRetry
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  test "retries current failed ffprobe after the scheduled delay" do
    tmp_dir =
      Path.join(System.tmp_dir!(), "sms_ffprobe_retry_test_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp_dir)

    ffprobe_path = Path.join(tmp_dir, "ffprobe")

    File.write!(ffprobe_path, """
    #!/bin/sh
    cat <<'JSON'
    {"programs":[],"streams":[{"codec_type":"video","codec_name":"h264","width":1280,"height":720}],"format":{}}
    JSON
    exit 0
    """)

    File.chmod!(ffprobe_path, 0o755)

    camera = %Camera{
      name: "ffprobe_retry_cam_#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    old_path = System.get_env("PATH")
    old_config = Store.get()

    on_exit(fn ->
      restore_env("PATH", old_path)
      :sys.replace_state(Store, fn _state -> old_config end)
      FFprobeRetry.cancel(camera.name)
      FFprobeStore.clear(camera.name)
      File.rm_rf!(tmp_dir)
    end)

    System.put_env("PATH", "#{tmp_dir}:#{old_path}")
    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)

    assert :ok =
             FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
               status: "error",
               error: "previous ffprobe failed"
             })

    assert :ok = FFprobeRetry.schedule(camera.name, camera.source, camera.ffmpeg_input_args, 1)

    assert eventually(fn ->
             case FFprobeStore.summary(camera.name) do
               %{status: "ok", videoCodec: "h264"} -> true
               _other -> false
             end
           end)
  end

  defp eventually(fun, attempts \\ 30)

  defp eventually(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(20)
      eventually(fun, attempts - 1)
    end
  end

  defp eventually(_fun, 0), do: false

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
