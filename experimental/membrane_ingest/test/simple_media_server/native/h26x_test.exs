defmodule SimpleMediaServer.Native.H26xTest do
  use ExUnit.Case, async: true

  alias Membrane.H26x.ExpGolombConverter
  alias SimpleMediaServer.Native.H26x

  defp ue(value), do: ExpGolombConverter.to_bitstring(value)

  defp binary_payload(prefix) do
    padding = rem(8 - rem(bit_size(prefix), 8), 8)
    <<prefix::bitstring, 0::size(padding)>>
  end

  defp rbsp(bits) do
    payload = <<bits::bitstring, 1::1>>
    padding = rem(8 - rem(bit_size(payload), 8), 8)
    <<payload::bitstring, 0::size(padding)>>
  end

  defp h264_annexb_nalu(nal_unit_type, body, nal_ref_idc \\ 3) do
    <<0, 0, 0, 1, 0::1, nal_ref_idc::2, nal_unit_type::5, body::binary>>
  end

  defp h264_sps_nalu do
    h264_annexb_nalu(
      7,
      rbsp(<<
        66::8,
        0::1,
        0::1,
        0::1,
        0::1,
        0::1,
        0::1,
        0::2,
        30::8,
        ue(0)::bitstring,
        ue(0)::bitstring,
        ue(0)::bitstring,
        ue(0)::bitstring,
        ue(1)::bitstring,
        0::1,
        ue(1)::bitstring,
        ue(1)::bitstring,
        1::1,
        1::1,
        0::1,
        0::1
      >>)
    )
  end

  defp h264_pps_nalu do
    h264_annexb_nalu(8, rbsp(<<ue(0)::bitstring, ue(0)::bitstring, 0::1, 0::1>>))
  end

  defp h264_idr_nalu do
    h264_annexb_nalu(
      5,
      rbsp(<<ue(0)::bitstring, ue(2)::bitstring, ue(0)::bitstring, 0::4, ue(0)::bitstring, 0::4>>)
    )
  end

  defp h264_non_idr_nalu do
    h264_annexb_nalu(
      1,
      rbsp(<<ue(0)::bitstring, ue(0)::bitstring, ue(0)::bitstring, 1::4, 1::4>>)
    )
  end

  defp parser_ctx(output_stream_format \\ nil) do
    %{
      pads: %{
        input: %{start_of_stream?: true},
        output: %{stream_format: output_stream_format}
      }
    }
  end

  describe "H264 slice prefix" do
    test "fallback parses the prefix and returns the rest offset" do
      prefix = <<ue(0)::bitstring, ue(2)::bitstring, ue(3)::bitstring>>
      payload = <<prefix::bitstring, 0::8>>

      assert {:ok, 0, 2, 3, bit_size(prefix)} == H26x.h264_slice_prefix_fallback(payload)
    end

    test "public parser matches fallback when native library is present or absent" do
      prefix = <<ue(10)::bitstring, ue(7)::bitstring, ue(1)::bitstring>>
      payload = binary_payload(prefix)

      assert H26x.h264_slice_prefix(payload) == H26x.h264_slice_prefix_fallback(payload)
    end

    test "malformed payload returns error" do
      assert :error == H26x.h264_slice_prefix_fallback(<<0::1>>)
    end

    test "native full header parser returns slice boundary fields when available" do
      prefix = <<ue(0)::bitstring, ue(2)::bitstring, ue(3)::bitstring>>
      payload = binary_payload(<<prefix::bitstring, 3::4, 5::4>>)

      opts = %{
        nal_unit_type: 1,
        separate_colour_plane_flag: 0,
        log2_max_frame_num_minus4: 0,
        frame_mbs_only_flag: 1,
        pic_order_cnt_type: 0,
        log2_max_pic_order_cnt_lsb_minus4: 0,
        bottom_field_pic_order_in_frame_present_flag: 0
      }

      if H26x.available?() do
        assert {:ok, mask, {0, 2, 3, 0}, {3, 0, 0, 0, 5, 0}} =
                 H26x.h264_slice_header(payload, opts)

        assert Bitwise.band(mask, 8) != 0
      else
        assert :error == H26x.h264_slice_header(payload, opts)
      end
    end

    test "native tail parser continues from prefix bit offset when available" do
      prefix = <<ue(0)::bitstring, ue(2)::bitstring, ue(3)::bitstring>>
      payload = binary_payload(<<prefix::bitstring, 3::4, 5::4>>)

      opts = %{
        nal_unit_type: 1,
        separate_colour_plane_flag: 0,
        log2_max_frame_num_minus4: 0,
        frame_mbs_only_flag: 1,
        pic_order_cnt_type: 0,
        log2_max_pic_order_cnt_lsb_minus4: 0,
        bottom_field_pic_order_in_frame_present_flag: 0
      }

      if H26x.available?() do
        assert {:ok, mask, 0, {3, 0, 0, 0, 5, 0}} =
                 H26x.h264_slice_tail(payload, bit_size(prefix), opts)

        assert Bitwise.band(mask, 8) != 0
      else
        assert :error == H26x.h264_slice_tail(payload, bit_size(prefix), opts)
      end
    end
  end

  describe "H264 native parser core" do
    test "groups Annex B NAL units into access units and keeps parsed parameter sets" do
      if H26x.h264_native_parser_enabled?() do
        parser = H26x.h264_parser_new()

        assert {:ok, []} = H26x.h264_parser_parse_nalu(parser, h264_sps_nalu(), 10, 10)
        assert {:ok, []} = H26x.h264_parser_parse_nalu(parser, h264_pps_nalu(), 10, 10)
        assert {:ok, []} = H26x.h264_parser_parse_nalu(parser, h264_idr_nalu(), 20, 20)

        assert {:ok, [first_au]} =
                 H26x.h264_parser_parse_nalu(parser, h264_non_idr_nalu(), 30, 30)

        assert Enum.map(first_au, & &1.type) == [:sps, :pps, :idr]

        sps = Enum.find(first_au, &(&1.type == :sps))
        idr = Enum.find(first_au, &(&1.type == :idr))

        assert sps.parsed_fields.width == 32
        assert sps.parsed_fields.height == 32
        assert sps.parsed_fields.profile == :baseline
        assert idr.parsed_fields.frame_num == 0
        assert idr.parsed_fields.pic_order_cnt_lsb == 0
        assert idr.timestamps == {20, 20}

        assert {:ok, [second_au]} = H26x.h264_parser_flush(parser)
        assert Enum.map(second_au, & &1.type) == [:non_idr]

        [non_idr] = second_au
        assert non_idr.parsed_fields.frame_num == 1
        assert non_idr.parsed_fields.pic_order_cnt_lsb == 1
        assert non_idr.timestamps == {30, 30}
      else
        assert :error == H26x.h264_parser_new()
      end
    end
  end

  describe "Membrane.H264.Parser native path" do
    test "uses native parser for nalu-aligned Annex B and flushes the last access unit" do
      if H26x.h264_native_parser_enabled?() do
        stream_format = %Membrane.H264{alignment: :nalu, stream_structure: :annexb}
        opts = %Membrane.H264.Parser{output_stream_structure: :annexb}

        assert {[], state} = Membrane.H264.Parser.handle_init(%{}, opts)

        assert {[], state} =
                 Membrane.H264.Parser.handle_stream_format(
                   :input,
                   stream_format,
                   parser_ctx(),
                   state
                 )

        assert Map.get(state, :native_h264_parser?)

        assert {[], state} =
                 Membrane.H264.Parser.handle_buffer(
                   :input,
                   %Membrane.Buffer{payload: h264_sps_nalu(), pts: 10, dts: 10},
                   parser_ctx(),
                   state
                 )

        assert {[], state} =
                 Membrane.H264.Parser.handle_buffer(
                   :input,
                   %Membrane.Buffer{payload: h264_pps_nalu(), pts: 10, dts: 10},
                   parser_ctx(),
                   state
                 )

        assert {[], state} =
                 Membrane.H264.Parser.handle_buffer(
                   :input,
                   %Membrane.Buffer{payload: h264_idr_nalu(), pts: 20, dts: 20},
                   parser_ctx(),
                   state
                 )

        assert {
                 [
                   stream_format: {:output, %Membrane.H264{} = output_format},
                   buffer: {:output, %Membrane.Buffer{} = buffer}
                 ],
                 state
               } =
                 Membrane.H264.Parser.handle_buffer(
                   :input,
                   %Membrane.Buffer{payload: h264_non_idr_nalu(), pts: 30, dts: 30},
                   parser_ctx(),
                   state
                 )

        assert output_format.width == 32
        assert output_format.height == 32
        assert output_format.alignment == :au
        assert output_format.stream_structure == :annexb

        assert buffer.payload == h264_sps_nalu() <> h264_pps_nalu() <> h264_idr_nalu()
        assert buffer.pts == 20
        assert buffer.dts == 20
        assert buffer.metadata.h264.key_frame?

        assert {
                 [
                   buffer: {:output, %Membrane.Buffer{} = flushed_buffer},
                   end_of_stream: :output
                 ],
                 _state
               } =
                 Membrane.H264.Parser.handle_end_of_stream(
                   :input,
                   parser_ctx(output_format),
                   state
                 )

        assert flushed_buffer.payload == h264_non_idr_nalu()
        assert flushed_buffer.pts == 30
        assert flushed_buffer.dts == 30
        refute flushed_buffer.metadata.h264.key_frame?
      else
        assert true
      end
    end
  end

  describe "H265 slice prefix" do
    test "fallback parses non-IRAP prefix" do
      prefix = <<1::1, ue(5)::bitstring>>
      payload = <<prefix::bitstring, 0::8>>

      assert {:ok, 1, 0, 5, bit_size(prefix)} == H26x.h265_slice_prefix_fallback(payload, 1)
    end

    test "fallback parses IRAP no_output_of_prior_pics_flag" do
      prefix = <<1::1, 1::1, ue(5)::bitstring>>
      payload = <<prefix::bitstring, 0::8>>

      assert {:ok, 1, 1, 5, bit_size(prefix)} == H26x.h265_slice_prefix_fallback(payload, 19)
    end

    test "public parser matches fallback when native library is present or absent" do
      prefix = <<0::1, ue(2)::bitstring>>
      payload = binary_payload(prefix)

      assert H26x.h265_slice_prefix(payload, 1) == H26x.h265_slice_prefix_fallback(payload, 1)
    end

    test "malformed payload returns error" do
      assert :error == H26x.h265_slice_prefix_fallback(<<>>, 1)
    end

    test "native full header parser returns slice boundary fields when available" do
      prefix = <<1::1, ue(2)::bitstring>>
      payload = binary_payload(<<prefix::bitstring, ue(0)::bitstring, 5::4>>)

      opts = %{
        nal_unit_type: 1,
        dependent_slice_segments_enabled_flag: 0,
        segment_addr_length: 0,
        num_extra_slice_header_bits: 0,
        output_flag_present_flag: 0,
        separate_colour_plane_flag: 0,
        log2_max_pic_order_cnt_lsb_minus4: 0
      }

      if H26x.available?() do
        assert {:ok, {1, 0, 2, 0}, {1, 0, 1, 5}} =
                 H26x.h265_slice_header(payload, opts)
      else
        assert :error == H26x.h265_slice_header(payload, opts)
      end
    end

    test "native tail parser continues from prefix bit offset when available" do
      prefix = <<1::1, ue(2)::bitstring>>
      payload = binary_payload(<<prefix::bitstring, ue(0)::bitstring, 5::4>>)

      opts = %{
        nal_unit_type: 1,
        first_slice_segment_in_pic_flag: 1,
        dependent_slice_segments_enabled_flag: 0,
        segment_addr_length: 0,
        num_extra_slice_header_bits: 0,
        output_flag_present_flag: 0,
        separate_colour_plane_flag: 0,
        log2_max_pic_order_cnt_lsb_minus4: 0
      }

      if H26x.available?() do
        assert {:ok, {0, 1}, {0, 1, 5}} =
                 H26x.h265_slice_tail(payload, bit_size(prefix), opts)
      else
        assert :error == H26x.h265_slice_tail(payload, bit_size(prefix), opts)
      end
    end
  end
end
