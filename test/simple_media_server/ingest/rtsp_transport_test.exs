defmodule SimpleMediaServer.Ingest.RtspTransportTest do
  use ExUnit.Case, async: true

  alias Membrane.RTSP.Transport

  test "skips interleaved RTP packets that arrive before an RTSP response" do
    response = "RTSP/1.0 200 OK\r\nCSeq: 4\r\nContent-Length: 0\r\n\r\n"

    assert {:ok, ^response} =
             execute_against_server(interleaved_packet(1) <> response)
  end

  test "returns the RTSP response when RTP is already queued after it" do
    response = "RTSP/1.0 200 OK\r\nCSeq: 4\r\nContent-Length: 0\r\n\r\n"

    assert {:ok, ^response} =
             execute_against_server(response <> interleaved_packet(2))
  end

  defp execute_against_server(server_payload) do
    {:ok, listen_socket} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen_socket)

    server =
      Task.async(fn ->
        {:ok, socket} = :gen_tcp.accept(listen_socket)
        {:ok, request} = :gen_tcp.recv(socket, 0, 1_000)
        assert request =~ "PLAY"
        :ok = :gen_tcp.send(socket, server_payload)
        :timer.sleep(50)
        :gen_tcp.close(socket)
        :gen_tcp.close(listen_socket)
      end)

    {:ok, socket} = Transport.connect(%URI{host: "127.0.0.1", port: port}, 1_000)

    result =
      Transport.execute(
        "PLAY rtsp://127.0.0.1:#{port}/stream RTSP/1.0\r\nCSeq: 4\r\n\r\n",
        socket,
        1_000,
        :socket
      )

    Transport.close(socket)
    Task.await(server)
    result
  end

  defp interleaved_packet(sequence_number) do
    payload = <<0x80, 0x60, sequence_number::16, 0, 0, 0, 1, 0x12, 0x34, 0x56, 0x78>>
    <<?$, 0, byte_size(payload)::16, payload::binary>>
  end
end
