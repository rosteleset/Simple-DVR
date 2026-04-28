defmodule SimpleMediaServer.Ingest.MembraneProducerTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Ingest.MembraneProducer

  test "reports runtime info from producer handle" do
    started_at_unix = System.system_time(:second) - 5

    assert MembraneProducer.runtime_info(%{
             pid: self(),
             args: ["membrane", "--rtsp-source", "cam1"],
             started_at_unix: started_at_unix
           }) == %{
             port: nil,
             os_pid: nil,
             args: ["membrane", "--rtsp-source", "cam1"],
             started_at_unix: started_at_unix
           }
  end

  test "reports sanitized RTMP publish runtime args" do
    started_at_unix = System.system_time(:second) - 5

    assert MembraneProducer.runtime_info(%{
             pid: self(),
             args: ["membrane", "--rtsp-source", "cam1", "--rtmp-push"],
             started_at_unix: started_at_unix
           }) == %{
             port: nil,
             os_pid: nil,
             args: ["membrane", "--rtsp-source", "cam1", "--rtmp-push"],
             started_at_unix: started_at_unix
           }
  end

  test "reports sanitized HTTP MPEG-TS runtime args" do
    started_at_unix = System.system_time(:second) - 5

    assert MembraneProducer.runtime_info(%{
             pid: self(),
             args: ["membrane", "--http-mpeg-ts-source", "cam3", "--rtmp-push"],
             started_at_unix: started_at_unix
           }) == %{
             port: nil,
             os_pid: nil,
             args: ["membrane", "--http-mpeg-ts-source", "cam3", "--rtmp-push"],
             started_at_unix: started_at_unix
           }
  end

  test "checks producer process liveness" do
    assert MembraneProducer.alive?(%{pid: self()})
    refute MembraneProducer.alive?(nil)
  end
end
