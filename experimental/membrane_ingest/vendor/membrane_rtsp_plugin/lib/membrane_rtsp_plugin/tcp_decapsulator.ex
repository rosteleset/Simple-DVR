defmodule Membrane.RTSP.TCP.Decapsulator do
  @moduledoc """
  This element provides functionality of decapsulating RTP Packets and redirecting RTSP messages
  received in the same TCP stream established with RTSP. The encapsulation is described in
  RFC 7826 Section 14.

  Encapsulated RTP packets interleaved in the stream will have the following structure:
  ("$" = 36 :: 1 byte)(Channel id :: 1 byte)(Length :: 2 bytes)(packet :: <Length> bytes)

  RTSP Messages are not encapsulated this way, but can only be present between RTP packets.
  """
  use Membrane.Filter

  alias Membrane.{Buffer, RemoteStream, RTP, RTSP}

  @rtsp_marker "RTSP"
  @interleaved_marker "$"
  @max_interleaved_channel_id 15
  @max_interleaved_payload_length 16_384

  def_options(
    rtsp_session: [
      spec: pid(),
      description: """
      PID of a RTSP Session (returned from Membrane.RTSP.start or Membrane.RTSP.start_link)
      that received RTSP responses will be forwarded to.
      """
    ]
  )

  def_input_pad(:input, accepted_format: %RemoteStream{type: :bytestream})

  def_output_pad(:output, accepted_format: %RemoteStream{type: :packetized, content_format: RTP})

  @impl true
  def handle_init(_ctx, opts) do
    state =
      Map.from_struct(opts)
      |> Map.merge(%{
        unprocessed_data: <<>>
      })

    {[], state}
  end

  @impl true
  def handle_playing(_ctx, state) do
    stream_format = %RemoteStream{type: :packetized, content_format: RTP}
    {[stream_format: {:output, stream_format}], state}
  end

  @impl true
  def handle_stream_format(:input, _stream_format, _ctx, state) do
    {[], state}
  end

  @impl true
  def handle_buffer(:input, %Buffer{payload: payload, metadata: metadata}, _ctx, state) do
    if state.unprocessed_data == <<>> do
      case fast_complete_interleaved_packets(payload) do
        {:ok, complete_packets_binaries} ->
          packets_buffers = packets_to_buffers(complete_packets_binaries, metadata)
          {[buffer: {:output, packets_buffers}], state}

        :fallback ->
          parse_buffer(payload, metadata, state)
      end
    else
      parse_buffer(state.unprocessed_data <> payload, metadata, state)
    end
  end

  defp parse_buffer(packets_binary, metadata, state) do
    {unprocessed_data, complete_packets_binaries} =
      get_complete_packets(packets_binary, state.rtsp_session)

    packets_buffers = packets_to_buffers(complete_packets_binaries, metadata)
    {[buffer: {:output, packets_buffers}], %{state | unprocessed_data: unprocessed_data}}
  end

  defp fast_complete_interleaved_packets(packets_binary) do
    fast_complete_interleaved_packets(packets_binary, [])
  end

  defp fast_complete_interleaved_packets(<<>>, complete_packets) do
    {:ok, Enum.reverse(complete_packets)}
  end

  defp fast_complete_interleaved_packets(
         <<"$", channel_id, payload_length::size(16), packet::binary-size(payload_length),
           rest::binary>>,
         complete_packets
       )
       when channel_id <= @max_interleaved_channel_id and payload_length > 0 and
              payload_length <= @max_interleaved_payload_length do
    if rtp_or_rtcp_packet?(packet) do
      fast_complete_interleaved_packets(rest, [packet | complete_packets])
    else
      :fallback
    end
  end

  defp fast_complete_interleaved_packets(_packets_binary, _complete_packets), do: :fallback

  defp packets_to_buffers(complete_packets_binaries, metadata) do
    Enum.map(complete_packets_binaries, &%Buffer{payload: &1, metadata: metadata})
  end

  @spec get_complete_packets(binary(), RTSP.t() | nil, [binary()]) ::
          {unprocessed_data :: binary(), complete_packets :: [binary()]}
  defp get_complete_packets(packets_binary, rtsp_session, complete_packets \\ [])

  defp get_complete_packets(packets_binary, _rtsp_session, complete_packets)
       when byte_size(packets_binary) <= 4 do
    {packets_binary, Enum.reverse(complete_packets)}
  end

  defp get_complete_packets(
         <<"$", channel_id, payload_length::size(16), rest::binary>> = packets_binary,
         rtsp_session,
         complete_packets
       )
       when channel_id <= @max_interleaved_channel_id and payload_length > 0 and
              payload_length <= @max_interleaved_payload_length do
    case rest do
      <<complete_packet_binary::binary-size(payload_length), rest::binary>> ->
        case normalize_interleaved_packet(complete_packet_binary, rest) do
          {:ok, complete_packet_binary, rest} ->
            get_complete_packets(rest, rtsp_session, [complete_packet_binary | complete_packets])

          {:drop, rest} ->
            get_complete_packets(rest, rtsp_session, complete_packets)
        end

      _incomplete_packet_binary ->
        {packets_binary, Enum.reverse(complete_packets)}
    end
  end

  defp get_complete_packets(
         <<"RTSP", _rest::binary>> = rtsp_message_start,
         rtsp_session,
         complete_packets_binaries
       ) do
    case RTSP.Response.verify_content_length(rtsp_message_start) do
      {:ok, _expected_length, _actual_length} ->
        RTSP.handle_response(rtsp_session, rtsp_message_start)

        {<<>>, complete_packets_binaries}

      {:error, expected_length, actual_length} when actual_length > expected_length ->
        rest_length = actual_length - expected_length
        rtsp_message_length = byte_size(rtsp_message_start) - rest_length

        <<rtsp_message::binary-size(rtsp_message_length)-unit(8), rest::binary>> =
          rtsp_message_start

        RTSP.handle_response(rtsp_session, rtsp_message)

        get_complete_packets(rest, rtsp_session, complete_packets_binaries)

      {:error, expected_length, actual_length} when actual_length <= expected_length ->
        {rtsp_message_start, Enum.reverse(complete_packets_binaries)}
    end
  end

  defp get_complete_packets(packets_binary, rtsp_session, complete_packets) do
    case next_packet_start_offset(packets_binary) do
      {:ok, offset} ->
        <<_dropped::binary-size(offset), rest::binary>> = packets_binary
        get_complete_packets(rest, rtsp_session, complete_packets)

      :not_found ->
        {possible_marker_suffix(packets_binary), Enum.reverse(complete_packets)}
    end
  end

  defp normalize_interleaved_packet(packet, rest) do
    cond do
      rtp_or_rtcp_packet?(packet) ->
        {:ok, packet, rest}

      rtsp_offset = marker_offset(packet, @rtsp_marker) ->
        <<_dropped::binary-size(rtsp_offset), rtsp_message_start::binary>> = packet
        {:drop, rtsp_message_start <> rest}

      true ->
        {:drop, rest}
    end
  end

  defp rtp_or_rtcp_packet?(<<2::2, _rest::bitstring>> = packet) when byte_size(packet) >= 12,
    do: true

  defp rtp_or_rtcp_packet?(<<2::2, _first_byte_rest::6, packet_type, _rest::binary>> = packet)
       when byte_size(packet) >= 4 and packet_type in 192..223,
       do: true

  defp rtp_or_rtcp_packet?(_packet), do: false

  defp next_packet_start_offset(packets_binary) do
    [
      interleaved_packet_offset(packets_binary),
      marker_offset(packets_binary, @rtsp_marker)
    ]
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> :not_found
      offsets -> {:ok, Enum.min(offsets)}
    end
  end

  defp interleaved_packet_offset(packets_binary, skipped_bytes \\ 0) do
    case marker_offset(packets_binary, @interleaved_marker) do
      nil ->
        nil

      offset ->
        <<_before::binary-size(offset), candidate::binary>> = packets_binary

        if possible_interleaved_packet_start?(candidate) do
          skipped_bytes + offset
        else
          skip_bytes = offset + byte_size(@interleaved_marker)
          <<_skipped::binary-size(skip_bytes), rest::binary>> = packets_binary
          interleaved_packet_offset(rest, skipped_bytes + skip_bytes)
        end
    end
  end

  defp possible_interleaved_packet_start?(
         <<"$", channel_id, payload_length::size(16), rest::binary>>
       )
       when channel_id <= @max_interleaved_channel_id and payload_length > 0 and
              payload_length <= @max_interleaved_payload_length do
    case rest do
      <<packet::binary-size(payload_length), _rest::binary>> -> rtp_or_rtcp_packet?(packet)
      _incomplete_packet -> true
    end
  end

  defp possible_interleaved_packet_start?(_other), do: false

  defp marker_offset(packets_binary, marker) do
    case :binary.match(packets_binary, marker) do
      {offset, _length} -> offset
      :nomatch -> nil
    end
  end

  defp possible_marker_suffix(packets_binary) do
    [@rtsp_marker, "RTS", "RT", "R", @interleaved_marker]
    |> Enum.find(<<>>, &binary_ends_with?(packets_binary, &1))
  end

  defp binary_ends_with?(binary, suffix) when byte_size(binary) < byte_size(suffix), do: false

  defp binary_ends_with?(binary, suffix) do
    suffix_size = byte_size(suffix)
    binary_part(binary, byte_size(binary) - suffix_size, suffix_size) == suffix
  end
end
