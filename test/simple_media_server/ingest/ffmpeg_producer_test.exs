defmodule SimpleMediaServer.Ingest.FFmpegProducerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Ingest.FFmpegProducer

  test "reports runtime info and stops process handles" do
    cat = System.find_executable("cat")
    assert is_binary(cat)

    started_at_unix = System.system_time(:second) - 10
    port = Port.open({:spawn_executable, cat}, [:binary, :exit_status])

    os_pid =
      case Port.info(port, :os_pid) do
        {:os_pid, pid} -> pid
        _other -> nil
      end

    handle = %{
      port: port,
      os_pid: os_pid,
      args: ["-demo"],
      started_at_unix: started_at_unix
    }

    assert FFmpegProducer.alive?(handle)

    assert FFmpegProducer.runtime_info(handle) == %{
             port: port,
             os_pid: os_pid,
             args: ["-demo"],
             started_at_unix: started_at_unix
           }

    assert FFmpegProducer.stop(handle, 100, 10) == :ok
    refute FFmpegProducer.alive?(handle)
  end

  test "returns empty runtime info for missing handles" do
    assert FFmpegProducer.runtime_info(nil) == %{
             port: nil,
             os_pid: nil,
             args: [],
             started_at_unix: nil
           }

    refute FFmpegProducer.alive?(nil)
  end
end
