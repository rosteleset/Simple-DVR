defmodule SimpleMediaServer.Ingest.H26xEmptyNaluTest do
  use ExUnit.Case, async: true

  test "H264 parser skips prefix-only NAL units" do
    state = Membrane.H264.NALuParser.new(:annexb)

    assert {[], ^state} =
             Membrane.H264.NALuParser.parse_nalus([<<0, 0, 0, 1>>], {nil, nil}, true, state)
  end

  test "H264 parser skips empty unprefixed NAL units" do
    state = Membrane.H264.NALuParser.new(:annexb)

    assert {[], ^state} = Membrane.H264.NALuParser.parse_nalus([<<>>], {nil, nil}, false, state)
  end

  test "H264 parser keeps slice boundary fields without full slice parsing" do
    state = h264_parser_with_parameter_sets()
    payload = h264_nalu_payload(1, <<1::1, 1::1, 1::1, 3::4, 5::4, 0::5>>)

    assert {[nalu], _state} =
             Membrane.H264.NALuParser.parse_nalus([payload], {nil, nil}, false, state)

    assert nalu.status == :valid
    assert nalu.type == :non_idr
    assert nalu.parsed_fields.first_mb_in_slice == 0
    assert nalu.parsed_fields.slice_type == 0
    assert nalu.parsed_fields.pic_parameter_set_id == 0
    assert nalu.parsed_fields.frame_num == 3
    assert nalu.parsed_fields.pic_order_cnt_lsb == 5
  end

  test "H264 parser marks slices invalid until matching parameter sets are known" do
    state = Membrane.H264.NALuParser.new(:annexb)
    payload = h264_nalu_payload(1, <<1::1, 1::1, 1::1, 0::5>>)

    assert {[nalu], _state} =
             Membrane.H264.NALuParser.parse_nalus([payload], {nil, nil}, false, state)

    assert nalu.status == :error
    assert nalu.parsed_fields.nal_unit_type == 1
  end

  test "H265 parser skips prefix-only NAL units" do
    state = Membrane.H265.NALuParser.new(:annexb)

    assert {[], ^state} =
             Membrane.H265.NALuParser.parse_nalus([<<0, 0, 0, 1>>], {nil, nil}, true, state)
  end

  test "H265 parser keeps slice boundary fields without full slice parsing" do
    state = h265_parser_with_parameter_sets()
    payload = h265_nalu_payload(1, <<1::1, 0::1, 3::2, 1::1, 5::4, 0::7>>)

    assert {[nalu], _state} =
             Membrane.H265.NALuParser.parse_nalus([payload], {nil, nil}, false, state)

    assert nalu.status == :valid
    assert nalu.type == :trail_r
    assert nalu.parsed_fields.first_slice_segment_in_pic_flag == 1
    assert nalu.parsed_fields.pic_parameter_set_id == 2
    assert nalu.parsed_fields.pic_order_cnt_lsb == 5
  end

  test "H265 parser marks slices invalid until matching parameter sets are known" do
    state = Membrane.H265.NALuParser.new(:annexb)
    payload = h265_nalu_payload(1, <<1::1, 1::1, 0::6>>)

    assert {[nalu], _state} =
             Membrane.H265.NALuParser.parse_nalus([payload], {nil, nil}, false, state)

    assert nalu.status == :error
    assert nalu.parsed_fields.first_slice_segment_in_pic_flag == 1
    assert nalu.parsed_fields.pic_parameter_set_id == 0
  end

  test "H265 AU splitter keeps NAL unit order while accumulating efficiently" do
    state = Membrane.H265.AUSplitter.new()

    nalus = [
      h265_nalu(:vps, 32, "vps"),
      h265_nalu(:sps, 33, "sps"),
      h265_nalu(:pps, 34, "pps"),
      h265_nalu(:trail_r, 1, "slice-1", first_slice?: true),
      h265_nalu(:trail_r, 1, "slice-1-cont", first_slice?: false),
      h265_nalu(:aud, 35, "aud"),
      h265_nalu(:trail_r, 1, "slice-2", first_slice?: true)
    ]

    assert {[first_au], state} = Membrane.H265.AUSplitter.split(nalus, false, state)
    assert Enum.map(first_au, & &1.payload) == ["vps", "sps", "pps", "slice-1", "slice-1-cont"]

    assert {[second_au], _state} = Membrane.H265.AUSplitter.split([], true, state)
    assert Enum.map(second_au, & &1.payload) == ["aud", "slice-2"]
  end

  test "H264 AU splitter keeps NAL unit order while accumulating efficiently" do
    state = Membrane.H264.AUSplitter.new()

    nalus = [
      h264_nalu(:sps, 7, "sps"),
      h264_nalu(:pps, 8, "pps"),
      h264_nalu(:non_idr, 1, "slice-1", first_mb_in_slice: 0),
      h264_nalu(:non_idr, 1, "slice-1-cont", first_mb_in_slice: 1),
      h264_nalu(:aud, 9, "aud"),
      h264_nalu(:non_idr, 1, "slice-2", first_mb_in_slice: 0, frame_num: 1)
    ]

    assert {[first_au], state} = Membrane.H264.AUSplitter.split(nalus, false, state)
    assert Enum.map(first_au, & &1.payload) == ["sps", "pps", "slice-1", "slice-1-cont"]

    assert {[second_au], _state} = Membrane.H264.AUSplitter.split([], true, state)
    assert Enum.map(second_au, & &1.payload) == ["aud", "slice-2"]
  end

  defp h264_parser_with_parameter_sets do
    state = Membrane.H264.NALuParser.new(:annexb)

    scheme_parser_state = %{
      state.scheme_parser_state
      | __global__: %{
          {:pps, 0} => %{
            seq_parameter_set_id: 0,
            bottom_field_pic_order_in_frame_present_flag: 0
          },
          {:sps, 0} => %{
            separate_colour_plane_flag: 0,
            log2_max_frame_num_minus4: 0,
            frame_mbs_only_flag: 1,
            pic_order_cnt_type: 0,
            log2_max_pic_order_cnt_lsb_minus4: 0
          }
        }
    }

    %{state | scheme_parser_state: scheme_parser_state}
  end

  defp h264_nalu_payload(nal_unit_type, body) do
    <<0::1, 1::2, nal_unit_type::5, body::bitstring>>
  end

  defp h265_parser_with_parameter_sets do
    state = Membrane.H265.NALuParser.new(:annexb)

    scheme_parser_state = %{
      state.scheme_parser_state
      | __global__: %{
          {:pps, 2} => %{seq_parameter_set_id: 0},
          {:sps, 0} => %{log2_max_pic_order_cnt_lsb_minus4: 0}
        }
    }

    %{state | scheme_parser_state: scheme_parser_state}
  end

  defp h265_nalu_payload(nal_unit_type, body) do
    <<0::1, nal_unit_type::6, 0::6, 1::3, body::binary>>
  end

  defp h265_nalu(type, int_type, payload, opts \\ []) do
    %Membrane.H26x.NALu{
      parsed_fields: %{
        nal_unit_type: int_type,
        first_slice_segment_in_pic_flag:
          if(Keyword.get(opts, :first_slice?, false), do: 1, else: 0)
      },
      type: type,
      stripped_prefix: <<>>,
      payload: payload,
      status: :valid
    }
  end

  defp h264_nalu(type, int_type, payload, opts \\ []) do
    %Membrane.H26x.NALu{
      parsed_fields: %{
        nal_unit_type: int_type,
        first_mb_in_slice: Keyword.get(opts, :first_mb_in_slice, 0),
        frame_num: Keyword.get(opts, :frame_num, 0),
        pic_parameter_set_id: Keyword.get(opts, :pic_parameter_set_id, 0),
        field_pic_flag: 0,
        bottom_field_flag: 0,
        nal_ref_idc: 1,
        pic_order_cnt_type: 0,
        pic_order_cnt_lsb: Keyword.get(opts, :pic_order_cnt_lsb, 0),
        delta_pic_order_cnt_bottom: 0,
        delta_pic_order_cnt: [0],
        idr_pic_id: 0
      },
      type: type,
      stripped_prefix: <<>>,
      payload: payload,
      status: :valid
    }
  end
end
