defmodule SesameDvr.Camera.FFmpegStartGateTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Camera.FFmpegStartGate

  test "grants new start slots as soon as running slots are released" do
    name = :"ffmpeg_start_gate_#{System.unique_integer([:positive])}"
    start_supervised!({FFmpegStartGate, name: name, max_concurrent: 2})

    first_ref = FFmpegStartGate.request("cam1", self(), name)
    second_ref = FFmpegStartGate.request("cam2", self(), name)
    third_ref = FFmpegStartGate.request("cam3", self(), name)

    assert_receive {:ffmpeg_start_gate_granted, ^first_ref}
    assert_receive {:ffmpeg_start_gate_granted, ^second_ref}
    refute_receive {:ffmpeg_start_gate_granted, ^third_ref}, 25

    FFmpegStartGate.release(first_ref, name)

    assert_receive {:ffmpeg_start_gate_granted, ^third_ref}
  end
end
