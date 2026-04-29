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
end
