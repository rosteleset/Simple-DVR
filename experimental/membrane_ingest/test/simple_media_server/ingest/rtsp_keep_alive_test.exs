defmodule SimpleMediaServer.Ingest.RtspKeepAliveTest do
  use ExUnit.Case, async: true

  alias Membrane.RTSP
  alias Membrane.RTSP.Source.ConnectionManager
  alias Membrane.RTSP.Source.State

  test "falls back from unsupported GET_PARAMETER to OPTIONS" do
    {url, server} =
      start_rtsp_server(fn
        "GET_PARAMETER" -> 501
        "OPTIONS" -> 200
      end)

    {:ok, session} = RTSP.start_link(url, response_timeout: 1_000)

    state =
      url
      |> state(session)
      |> ConnectionManager.keep_alive()

    assert state.keep_alive_method == :options
    assert_receive {:rtsp_request, "GET_PARAMETER"}
    assert_receive {:rtsp_request, "OPTIONS"}

    Process.cancel_timer(state.keep_alive_timer)
    RTSP.close(session)
    stop_rtsp_server(server)
  end

  test "does not crash on non-200 keepalive response" do
    {url, server} = start_rtsp_server(fn "GET_PARAMETER" -> 454 end)
    {:ok, session} = RTSP.start_link(url, response_timeout: 1_000)

    state =
      url
      |> state(session)
      |> ConnectionManager.keep_alive()

    assert state.keep_alive_method == :get_parameter
    assert is_reference(state.keep_alive_timer)
    assert_receive {:rtsp_request, "GET_PARAMETER"}
    refute_receive {:rtsp_request, "OPTIONS"}, 50

    Process.cancel_timer(state.keep_alive_timer)
    RTSP.close(session)
    stop_rtsp_server(server)
  end

  defp state(url, session) do
    %State{
      stream_uri: url,
      allowed_media_types: [:video],
      transport: :tcp,
      timeout: Membrane.Time.seconds(1),
      keep_alive_interval: Membrane.Time.seconds(60),
      on_connection_closed: :send_eos,
      rtsp_session: session
    }
  end

  defp start_rtsp_server(status_for_method) do
    parent = self()

    {:ok, listen_socket} =
      :gen_tcp.listen(0, [
        :binary,
        active: false,
        packet: :raw,
        reuseaddr: true,
        ip: {127, 0, 0, 1}
      ])

    {:ok, port} = :inet.port(listen_socket)

    task =
      Task.async(fn ->
        {:ok, socket} = :gen_tcp.accept(listen_socket)
        serve_rtsp(socket, parent, status_for_method)
      end)

    {"rtsp://127.0.0.1:#{port}/stream", {task, listen_socket}}
  end

  defp stop_rtsp_server({task, listen_socket}) do
    :gen_tcp.close(listen_socket)
    Task.shutdown(task, :brutal_kill)
  end

  defp serve_rtsp(socket, parent, status_for_method) do
    case recv_rtsp_request(socket, "") do
      {:ok, request} ->
        method = request |> String.split(" ", parts: 2) |> hd()
        cseq = header(request, "CSeq") || "0"
        send(parent, {:rtsp_request, method})

        status = status_for_method.(method)
        :ok = :gen_tcp.send(socket, rtsp_response(status, cseq))
        serve_rtsp(socket, parent, status_for_method)

      {:error, _reason} ->
        :ok
    end
  end

  defp recv_rtsp_request(socket, acc) do
    if String.contains?(acc, "\r\n\r\n") do
      {:ok, acc}
    else
      case :gen_tcp.recv(socket, 0, 1_000) do
        {:ok, chunk} -> recv_rtsp_request(socket, acc <> chunk)
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp header(request, name) do
    request
    |> String.split("\r\n")
    |> Enum.find_value(fn line ->
      case String.split(line, ":", parts: 2) do
        [^name, value] -> String.trim(value)
        _other -> nil
      end
    end)
  end

  defp rtsp_response(status, cseq) do
    reason =
      case status do
        200 -> "OK"
        454 -> "Session Not Found"
        501 -> "Not Implemented"
      end

    "RTSP/1.0 #{status} #{reason}\r\nCSeq: #{cseq}\r\nContent-Length: 0\r\n\r\n"
  end
end
