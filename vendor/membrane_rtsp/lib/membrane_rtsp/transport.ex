defmodule Membrane.RTSP.Transport do
  @moduledoc false
  import Mockery.Macro

  @connection_timeout 1000
  @response_timeout 5000
  @rtsp_prefix "RTSP/"
  @header_delimiters ["\r\n\r\n", "\n\n", "\r\r"]

  @spec connect(URI.t(), non_neg_integer() | nil) ::
          {:ok, :gen_tcp.socket()} | {:error, :timeout | :inet.posix()}
  def connect(%URI{host: host, port: port}, connection_timeout \\ @connection_timeout) do
    mockable(:gen_tcp).connect(
      to_charlist(host),
      port,
      [:binary, active: true],
      connection_timeout || @connection_timeout
    )
  end

  @spec execute(binary(), :gen_tcp.socket(), non_neg_integer() | nil, :socket | :external_process) ::
          {:ok, binary()} | {:error, :closed | :timeout | :inet.posix()}
  def execute(request, socket, response_timeout, :socket) do
    :inet.setopts(socket, active: false)

    result =
      with :ok <- mockable(:gen_tcp).send(socket, request) do
        recv(socket, response_timeout)
      end

    :inet.setopts(socket, active: true)
    result
  end

  def execute(request, socket, response_timeout, :external_process) do
    with :ok <- mockable(:gen_tcp).send(socket, request) do
      receive do
        {:raw_response, response} -> {:ok, response}
      after
        response_timeout || @response_timeout -> {:error, :timeout}
      end
    end
  end

  @spec close(:gen_tcp.socket()) :: :ok
  def close(socket) do
    :gen_tcp.close(socket)
  end

  defp recv(socket, response_timeout, length \\ 0, acc \\ <<>>) do
    response_timeout = response_timeout || @response_timeout
    deadline = System.monotonic_time(:millisecond) + response_timeout

    case recv_response(socket, deadline, length, acc) do
      {:ok, response} -> {:ok, response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp recv_response(socket, deadline, length, acc) do
    with {:ok, data} <- do_recv(socket, deadline, length, acc) do
      extract_response(socket, deadline, data)
    end
  end

  defp extract_response(socket, deadline, <<@rtsp_prefix, _rest::binary>> = data) do
    case response_frame(data) do
      {:ok, data} ->
        {:ok, data}

      {:more, length} ->
        recv_response(socket, deadline, length, data)
    end
  end

  defp extract_response(socket, deadline, <<?$, _channel, packet_size::16, _rest::binary>> = data) do
    frame_size = 4 + packet_size

    if byte_size(data) >= frame_size do
      <<_interleaved_frame::binary-size(frame_size), next::binary>> = data
      extract_response(socket, deadline, next)
    else
      recv_response(socket, deadline, frame_size - byte_size(data), data)
    end
  end

  defp extract_response(socket, deadline, data) do
    case :binary.match(data, @rtsp_prefix) do
      {0, _length} ->
        extract_response(socket, deadline, data)

      {offset, _length} ->
        <<_junk::binary-size(offset), response::binary>> = data
        extract_response(socket, deadline, response)

      :nomatch ->
        # Keep a short suffix so a split "RTSP/" prefix can be recognized after the next recv.
        suffix_size = min(byte_size(data), byte_size(@rtsp_prefix) - 1)
        suffix = binary_part(data, byte_size(data) - suffix_size, suffix_size)
        recv_response(socket, deadline, 0, suffix)
    end
  end

  defp response_frame(data) do
    with {:ok, header_end, delimiter_size} <- header_boundary(data) do
      headers = binary_part(data, 0, header_end)
      response_size = header_end + delimiter_size + content_length(headers)

      if byte_size(data) >= response_size do
        {:ok, binary_part(data, 0, response_size)}
      else
        {:more, response_size - byte_size(data)}
      end
    else
      :error -> {:more, 0}
    end
  end

  defp header_boundary(data) do
    @header_delimiters
    |> Enum.reduce(nil, fn delimiter, best ->
      case :binary.match(data, delimiter) do
        {offset, size} ->
          case best do
            nil -> {offset, size}
            {best_offset, _size} when offset < best_offset -> {offset, size}
            best -> best
          end

        :nomatch ->
          best
      end
    end)
    |> case do
      nil -> :error
      {offset, size} -> {:ok, offset, size}
    end
  end

  defp content_length(headers) do
    headers
    |> String.split(["\r\n", "\n", "\r"])
    |> Enum.find_value(0, fn line ->
      case String.split(line, ":", parts: 2) do
        [name, value] ->
          if String.downcase(String.trim(name)) == "content-length" do
            value
            |> String.trim()
            |> Integer.parse()
            |> case do
              {length, _rest} when length >= 0 -> length
              _other -> 0
            end
          end

        _other ->
          nil
      end
    end)
  end

  defp do_recv(socket, deadline, length, acc) do
    case mockable(:gen_tcp).recv(
           socket,
           length,
           remaining_timeout(deadline)
         ) do
      {:ok, data} -> {:ok, acc <> data}
      {:error, reason} -> {:error, reason}
    end
  end

  defp remaining_timeout(deadline) do
    max(deadline - System.monotonic_time(:millisecond), 0)
  end
end
