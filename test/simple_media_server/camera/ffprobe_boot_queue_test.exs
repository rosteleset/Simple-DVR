defmodule SimpleMediaServer.Camera.FFprobeBootQueueTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Camera.FFprobeBootQueue
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  test "queues boot ffprobe only for cameras without current cache" do
    tmp_dir =
      Path.join(System.tmp_dir!(), "sms_ffprobe_boot_queue_#{System.unique_integer([:positive])}")

    marker_path = Path.join(tmp_dir, "ffprobe-started")
    File.mkdir_p!(tmp_dir)
    install_fake_ffprobe(tmp_dir, marker_path)

    cached = camera("ffprobe_boot_cached")
    first = camera("ffprobe_boot_first")
    second = camera("ffprobe_boot_second")
    old_path = System.get_env("PATH")
    old_config = Store.get()

    start_supervised!(FFprobeBootQueue)

    on_exit(fn ->
      restore_env("PATH", old_path)
      :sys.replace_state(Store, fn _state -> old_config end)
      Enum.each([cached, first, second], &FFprobeStore.clear(&1.name))
      File.rm_rf!(tmp_dir)
    end)

    System.put_env("PATH", "#{tmp_dir}:#{old_path}")

    :sys.replace_state(Store, fn _state ->
      %Config{cameras: [cached, first, second], ffprobe_max_concurrency: 1}
    end)

    :ok =
      FFprobeStore.complete(cached.name, cached.source, cached.ffmpeg_input_args, %{
        status: "error",
        source: cached.source,
        error: "cached failure"
      })

    status = FFprobeBootQueue.enqueue_missing([cached, first, second])

    assert status.started == 1
    refute cached.name in status.pending
    refute cached.name in status.running

    assert eventually(fn ->
             if File.exists?(marker_path) do
               lines = File.read!(marker_path) |> String.split("\n", trim: true)
               first_summary = FFprobeStore.summary_current(first)
               second_summary = FFprobeStore.summary_current(second)

               lines == [first.source, second.source] and
                 match?(%{videoCodec: "h264"}, first_summary) and
                 match?(%{videoCodec: "h264"}, second_summary)
             else
               false
             end
           end)

    assert FFprobeStore.summary_current(first).videoCodec == "h264"
    assert FFprobeStore.summary_current(second).videoCodec == "h264"
    assert FFprobeStore.summary_current(cached).status == "error"
  end

  defp camera(name) do
    unique = System.unique_integer([:positive])

    %Camera{
      name: "#{name}_#{unique}",
      source: "rtsp://example.invalid/#{name}_#{unique}",
      ffmpeg_input_args: []
    }
  end

  defp install_fake_ffprobe(tmp_dir, marker_path) do
    ffprobe_path = Path.join(tmp_dir, "ffprobe")

    File.write!(ffprobe_path, """
    #!/bin/sh
    last=""
    for arg in "$@"; do
      last="$arg"
    done
    printf '%s\\n' "$last" >> "#{marker_path}"
    cat <<'JSON'
    {"programs":[],"streams":[{"codec_type":"video","codec_name":"h264","profile":"High","level":41,"width":1920,"height":1080,"avg_frame_rate":"25/1"}],"format":{"bit_rate":"3500000"}}
    JSON
    exit 0
    """)

    File.chmod!(ffprobe_path, 0o755)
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
end
