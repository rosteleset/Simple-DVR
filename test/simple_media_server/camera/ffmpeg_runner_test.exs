defmodule SimpleMediaServer.Camera.FFmpegRunnerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Camera.FFmpegRunner

  test "ignores stale port messages" do
    state = %{port: nil, restart_timer: nil}

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:old_port, {:data, "late log"}}, state)

    assert {:noreply, ^state} =
             FFmpegRunner.handle_info({:old_port, {:exit_status, 1}}, state)

    assert {:noreply, ^state} = FFmpegRunner.handle_info({:EXIT, :old_port, :normal}, state)
  end
end
