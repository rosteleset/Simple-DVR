defmodule SimpleMediaServer.MembraneRtpJitterBufferTest do
  use ExUnit.Case, async: true

  alias Membrane.Buffer
  alias Membrane.RTP.Demuxer.JitterBuffer

  test "zero-latency output bypasses buffer store and keeps RTP timestamp conversion" do
    state = %JitterBuffer.State{
      ssrc: 1,
      payload_type: 96,
      pad: :output,
      clock_rate: 90_000,
      latency: 0,
      initial_latency_waiting: false,
      initialization_time: 0,
      timestamp_base: 90_000,
      previous_timestamp: 90_000
    }

    buffer = %Buffer{
      payload: <<1, 2, 3>>,
      metadata: %{rtp: %{timestamp: 180_000}}
    }

    assert {[buffer: {:output, %Buffer{payload: <<1, 2, 3>>, pts: pts}}], next_state} =
             JitterBuffer.output_buffer(state, buffer)

    assert pts == Membrane.Time.seconds(1)
    assert next_state.previous_timestamp == 180_000
    assert next_state.buffer_store == state.buffer_store
  end
end
