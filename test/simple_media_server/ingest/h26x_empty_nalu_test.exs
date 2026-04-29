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
end
