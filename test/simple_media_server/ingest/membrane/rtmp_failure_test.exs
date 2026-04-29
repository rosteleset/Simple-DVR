defmodule SimpleMediaServer.Ingest.Membrane.RtmpFailureTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Ingest.Membrane.RtmpFailure

  test "classifies RTMP sink child crashes separately" do
    reason = {:membrane_child_crash, :rtmp_sink, {%RuntimeError{message: "boom"}, []}}

    assert RtmpFailure.classify_exit(reason) == :rtmp_sink
  end

  test "classifies tuple RTMP sink child crashes separately" do
    reason = {:membrane_child_crash, {:rtmp_sink, make_ref()}, :shutdown}

    assert RtmpFailure.classify_exit(reason) == :rtmp_sink
  end

  test "keeps non RTMP child crashes as media failures" do
    reason = {:membrane_child_crash, :source, {%RuntimeError{message: "boom"}, []}}

    assert RtmpFailure.classify_exit(reason) == :media
  end

  test "uses bounded RTMP reconnect backoff" do
    assert RtmpFailure.reconnect_delay_ms(1) == 30_000
    assert RtmpFailure.reconnect_delay_ms(2) == 60_000
    assert RtmpFailure.reconnect_delay_ms(3) == 120_000
    assert RtmpFailure.reconnect_delay_ms(4) == 240_000
    assert RtmpFailure.reconnect_delay_ms(5) == 300_000
    assert RtmpFailure.reconnect_delay_ms(20) == 300_000
  end
end
