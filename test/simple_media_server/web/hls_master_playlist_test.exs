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
    old_path = System.get_env("PATH")
    tmp_dir = Path.join(System.tmp_dir!(), "sms_hls_master_probe_#{camera.name}")
    marker_path = Path.join(tmp_dir, "ffprobe-started")

    File.mkdir_p!(tmp_dir)
    install_fake_ffprobe(tmp_dir, marker_path)
    System.put_env("PATH", test_path(tmp_dir, old_path))

    :sys.replace_state(Store, fn _state -> %Config{cameras: [camera]} end)
    FFprobeStore.clear(camera.name)

    on_exit(fn ->
      restore_env("PATH", old_path)
      :sys.replace_state(Store, fn _state -> old_config end)
      FFprobeStore.clear(camera.name)
      File.rm_rf!(tmp_dir)
    end)

    {:ok, camera: camera, marker_path: marker_path}
  end

  test "queues ffprobe when master playlist cache is empty", %{
    camera: camera,
    marker_path: marker_path
  } do
    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1") == :error

    assert eventually(fn ->
             case FFprobeStore.summary_current(camera) do
               %{status: "ok", videoCodec: "h264"} -> true
               _other -> false
             end
           end)

    assert File.read!(marker_path) =~ "started"

    assert {:ok, playlist} =
             HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1")

    assert playlist =~ "#EXT-X-STREAM-INF:"
    assert playlist =~ ~s(CODECS="avc1.640029")
  end

  test "does not retry ffprobe while a failed attempt is still recent", %{
    camera: camera,
    marker_path: marker_path
  } do
    put_ffprobe_error(camera)

    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1") == :error

    Process.sleep(100)
    refute File.exists?(marker_path)
  end

  test "retries ffprobe after a failed attempt is older than one hour", %{
    camera: camera,
    marker_path: marker_path
  } do
    put_ffprobe_error(camera)
    age_ffprobe_completion(camera, :timer.hours(2))

    assert HLSMasterPlaylist.build(camera, "/#{camera.name}/index.m3u8?media=1") == :error
    assert eventually(fn -> File.exists?(marker_path) end)
  end

  defp install_fake_ffprobe(tmp_dir, marker_path) do
    ffprobe_path = Path.join(tmp_dir, "ffprobe")

    File.write!(ffprobe_path, """
    #!/bin/sh
    printf 'started\\n' >> "#{marker_path}"
    cat <<'JSON'
    {"programs":[],"streams":[{"codec_type":"video","codec_name":"h264","profile":"High","level":41,"width":1920,"height":1080,"avg_frame_rate":"25/1"}],"format":{"bit_rate":"3500000"}}
    JSON
    exit 0
    """)

    File.chmod!(ffprobe_path, 0o755)
  end

  defp put_ffprobe_error(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
      status: "error",
      source: camera.source,
      error: "previous ffprobe failed"
    })
  end

  defp age_ffprobe_completion(%Camera{} = camera, age_ms) do
    completed_at_ms = System.monotonic_time(:millisecond) - age_ms

    :sys.replace_state(FFprobeStore, fn %{entries: entries} = state ->
      entry =
        entries
        |> Map.fetch!(camera.name)
        |> Map.put(:completed_at_ms, completed_at_ms)

      %{state | entries: Map.put(entries, camera.name, entry)}
    end)
  end

  defp eventually(fun, attempts \\ 50)
  defp eventually(_fun, 0), do: false

  defp eventually(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(20)
      eventually(fun, attempts - 1)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp test_path(tmp_dir, nil), do: tmp_dir
  defp test_path(tmp_dir, old_path), do: "#{tmp_dir}:#{old_path}"
end
