defmodule SimpleMediaServer.Ingest.RtspTcpDecapsulatorTest do
  use ExUnit.Case, async: true

  alias Membrane.Buffer
  alias Membrane.RTSP.TCP.Decapsulator

  test "resynchronizes after junk before an interleaved RTP packet" do
    rtp_payload = rtp_payload(1)
    payload = <<"junk", interleaved_packet(rtp_payload)::binary>>

    {actions, state} = handle_payload(payload)

    assert [buffer: {:output, [%Buffer{payload: ^rtp_payload, metadata: %{camera: "cam1"}}]}] =
             actions

    assert state.unprocessed_data == <<>>
  end

  test "skips false interleaved markers inside junk" do
    rtp_payload = rtp_payload(2)
    false_markers = <<0x7F, "$", 21, 131, 48, 0x01, 0x02, "$">>
    payload = false_markers <> interleaved_packet(rtp_payload)

    {actions, state} = handle_payload(payload)

    assert [buffer: {:output, [%Buffer{payload: ^rtp_payload}]}] = actions
    assert state.unprocessed_data == <<>>
  end

  test "handles consecutive clean interleaved RTP packets" do
    first_payload = rtp_payload(10)
    second_payload = rtp_payload(11)
    payload = interleaved_packet(first_payload) <> interleaved_packet(second_payload)

    {actions, state} = handle_payload(payload)

    assert [
             buffer:
               {:output,
                [
                  %Buffer{payload: ^first_payload, metadata: %{camera: "cam1"}},
                  %Buffer{payload: ^second_payload, metadata: %{camera: "cam1"}}
                ]}
           ] = actions

    assert state.unprocessed_data == <<>>
  end

  test "keeps partial RTSP marker while dropping unrelated bytes" do
    {[], state} = Decapsulator.handle_init(%{}, %Decapsulator{rtsp_session: self()})

    {actions, state} =
      Decapsulator.handle_buffer(:input, %Buffer{payload: <<"noiseRT">>}, %{}, state)

    assert [buffer: {:output, []}] = actions
    assert state.unprocessed_data == "RT"
  end

  test "resynchronizes a split RTSP response followed by RTP packet" do
    rtp_payload = rtp_payload(3)
    rtsp_response = "SP/1.0 200 OK\r\nCSeq: 3\r\nContent-Length: 0\r\n\r\n"

    {[], state} = Decapsulator.handle_init(%{}, %Decapsulator{rtsp_session: self()})

    {_actions, state} =
      Decapsulator.handle_buffer(:input, %Buffer{payload: <<"noiseRT">>}, %{}, state)

    {actions, state} =
      Decapsulator.handle_buffer(
        :input,
        %Buffer{payload: rtsp_response <> interleaved_packet(rtp_payload)},
        %{},
        state
      )

    assert_receive {:raw_response, "RTSP/1.0 200 OK\r\nCSeq: 3\r\nContent-Length: 0\r\n\r\n"}
    assert [buffer: {:output, [%Buffer{payload: ^rtp_payload}]}] = actions
    assert state.unprocessed_data == <<>>
  end

  test "drops malformed interleaved packet instead of forwarding it as RTP" do
    malformed_payload = <<0x7F, 0x00, 0x01>>

    {actions, state} = handle_payload(interleaved_packet(malformed_payload))

    assert [buffer: {:output, []}] = actions
    assert state.unprocessed_data == <<>>
  end

  defp handle_payload(payload) do
    {[], state} = Decapsulator.handle_init(%{}, %Decapsulator{rtsp_session: self()})

    Decapsulator.handle_buffer(
      :input,
      %Buffer{payload: payload, metadata: %{camera: "cam1"}},
      %{},
      state
    )
  end

  defp interleaved_packet(payload) do
    <<"$", 0, byte_size(payload)::16, payload::binary>>
  end

  defp rtp_payload(sequence_number) do
    <<0x80, 0x60, sequence_number::16, 0x00, 0x00, 0x00, 0x01, 0x12, 0x34, 0x56, 0x78>>
  end
end
