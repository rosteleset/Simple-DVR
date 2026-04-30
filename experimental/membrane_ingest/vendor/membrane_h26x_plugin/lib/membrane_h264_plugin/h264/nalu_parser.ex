defmodule Membrane.H264.NALuParser do
  @moduledoc """
  This module is an extension to `Membrane.H26x.NALuParser` and contains
  H264 specific functions.
  """

  use Membrane.H26x.NALuParser

  alias Membrane.H264.NALuParser.Schemes
  alias Membrane.H264.NALuTypes
  alias Membrane.H26x.ExpGolombConverter
  alias Membrane.H26x.NALuParser.SchemeParser

  @compile {:no_warn_undefined, SimpleMediaServer.Native.H26x}

  @impl true
  def get_nalu_header_and_body(<<nalu_header::binary-size(1), nalu_body::binary>>),
    do: {nalu_header, nalu_body}

  @impl true
  def parse_nalu_header(nalu_header, state) do
    SchemeParser.parse_with_scheme(nalu_header, Schemes.NALuHeader, state)
  end

  @impl true
  def get_nalu_type(nal_unit_type), do: NALuTypes.get_type(nal_unit_type)

  @impl true
  def parse_proper_nalu_type(nalu_body, nalu_type, state) do
    try do
      {parsed_fields, state} = do_parse_proper_nalu_type(nalu_body, nalu_type, state)
      {:ok, parsed_fields, state}
    catch
      "Cannot load information from SPS" ->
        {:error, state}
    end
  end

  defp do_parse_proper_nalu_type(nalu_body, nalu_type, state) do
    case nalu_type do
      :sps ->
        SchemeParser.parse_with_scheme(nalu_body, Schemes.SPS, state)

      :pps ->
        SchemeParser.parse_with_scheme(nalu_body, Schemes.PPS, state)

      type when type in [:idr, :non_idr] ->
        parse_slice_header_fast(nalu_body, state)

      _unknown_nalu_type ->
        {%{}, state}
    end
  end

  defp parse_slice_header_fast(nalu_body, state) do
    nal_unit_type = Map.fetch!(state.__local__, :nal_unit_type)

    {:ok, first_mb_in_slice, slice_type, pic_parameter_set_id, rest, prefix_bit_offset} =
      parse_slice_prefix!(nalu_body)

    {pps, sps} = fetch_slice_parameter_sets!(state, pic_parameter_set_id)

    local_state =
      Schemes.Slice.defaults()
      |> Map.new()
      |> Map.merge(state.__local__)
      |> Map.merge(%{
        first_mb_in_slice: first_mb_in_slice,
        slice_type: slice_type,
        pic_parameter_set_id: pic_parameter_set_id
      })
      |> Map.merge(
        Map.take(sps, [
          :separate_colour_plane_flag,
          :log2_max_frame_num_minus4,
          :frame_mbs_only_flag,
          :pic_order_cnt_type,
          :log2_max_pic_order_cnt_lsb_minus4
        ])
      )
      |> Map.merge(
        Map.take(pps, [
          :bottom_field_pic_order_in_frame_present_flag
        ])
      )

    local_state = parse_slice_tail(local_state, nalu_body, rest, prefix_bit_offset, nal_unit_type)

    state = %{state | __local__: local_state}
    {SchemeParser.get_local_state(state), state}
  end

  defp fetch_slice_parameter_sets!(state, pic_parameter_set_id) do
    with pps when not is_nil(pps) <- Map.get(state.__global__, {:pps, pic_parameter_set_id}),
         seq_parameter_set_id when not is_nil(seq_parameter_set_id) <-
           Map.get(pps, :seq_parameter_set_id),
         sps when not is_nil(sps) <- Map.get(state.__global__, {:sps, seq_parameter_set_id}) do
      {pps, sps}
    else
      _missing -> throw("Cannot load information from SPS")
    end
  end

  defp parse_slice_prefix!(nalu_body) do
    initial_bits = bit_size(nalu_body)
    {first_mb_in_slice, rest} = ExpGolombConverter.to_integer(nalu_body)
    {slice_type, rest} = ExpGolombConverter.to_integer(rest)
    {pic_parameter_set_id, rest} = ExpGolombConverter.to_integer(rest)

    {:ok, first_mb_in_slice, slice_type, pic_parameter_set_id, rest,
     initial_bits - bit_size(rest)}
  end

  defp parse_slice_tail(local_state, nalu_body, rest, prefix_bit_offset, nal_unit_type) do
    if SimpleMediaServer.Native.H26x.enabled?() do
      parse_slice_tail_native!(local_state, nalu_body, prefix_bit_offset, nal_unit_type)
    else
      parse_slice_tail_elixir(local_state, rest, nal_unit_type)
    end
  end

  defp parse_slice_tail_native!(local_state, nalu_body, prefix_bit_offset, nal_unit_type) do
    case SimpleMediaServer.Native.H26x.h264_slice_tail_raw(
           nalu_body,
           prefix_bit_offset,
           nal_unit_type,
           Map.get(local_state, :separate_colour_plane_flag, 0),
           Map.fetch!(local_state, :log2_max_frame_num_minus4),
           Map.get(local_state, :frame_mbs_only_flag, 1),
           Map.get(local_state, :pic_order_cnt_type, 0),
           Map.fetch!(local_state, :log2_max_pic_order_cnt_lsb_minus4),
           Map.get(local_state, :bottom_field_pic_order_in_frame_present_flag, 0)
         ) do
      {:ok, mask, colour_plane_id,
       {frame_num, field_pic_flag, bottom_field_flag, idr_pic_id, pic_order_cnt_lsb,
        delta_pic_order_cnt_bottom}} ->
        local_state =
          Map.merge(local_state, %{
            frame_num: frame_num,
            field_pic_flag: field_pic_flag
          })

        local_state
        |> maybe_put_masked(mask, 1, :colour_plane_id, colour_plane_id)
        |> maybe_put_masked(mask, 2, :bottom_field_flag, bottom_field_flag)
        |> maybe_put_masked(mask, 4, :idr_pic_id, idr_pic_id)
        |> maybe_put_masked(mask, 8, :pic_order_cnt_lsb, pic_order_cnt_lsb)
        |> maybe_put_masked(mask, 16, :delta_pic_order_cnt_bottom, delta_pic_order_cnt_bottom)

      :error ->
        throw("Cannot load information from SPS")
    end
  end

  defp parse_slice_tail_elixir(local_state, rest, nal_unit_type) do
    {local_state, rest} =
      if Map.get(local_state, :separate_colour_plane_flag, 0) == 1 do
        {colour_plane_id, rest} = take_bits(rest, 2)
        {Map.put(local_state, :colour_plane_id, colour_plane_id), rest}
      else
        {local_state, rest}
      end

    {frame_num, rest} = take_bits(rest, Map.fetch!(local_state, :log2_max_frame_num_minus4) + 4)
    local_state = Map.put(local_state, :frame_num, frame_num)

    {local_state, rest} =
      if Map.get(local_state, :frame_mbs_only_flag, 1) != 1 do
        {field_pic_flag, rest} = take_bits(rest, 1)
        local_state = Map.put(local_state, :field_pic_flag, field_pic_flag)

        if field_pic_flag == 1 do
          {bottom_field_flag, rest} = take_bits(rest, 1)
          {Map.put(local_state, :bottom_field_flag, bottom_field_flag), rest}
        else
          {local_state, rest}
        end
      else
        {local_state, rest}
      end

    {local_state, rest} =
      if nal_unit_type == 5 do
        {idr_pic_id, rest} = ExpGolombConverter.to_integer(rest)
        {Map.put(local_state, :idr_pic_id, idr_pic_id), rest}
      else
        {local_state, rest}
      end

    if Map.get(local_state, :pic_order_cnt_type) == 0 do
      {pic_order_cnt_lsb, rest} =
        take_bits(rest, Map.fetch!(local_state, :log2_max_pic_order_cnt_lsb_minus4) + 4)

      local_state = Map.put(local_state, :pic_order_cnt_lsb, pic_order_cnt_lsb)

      if Map.get(local_state, :bottom_field_pic_order_in_frame_present_flag, 0) == 1 and
           Map.get(local_state, :field_pic_flag, 0) == 0 do
        {delta_pic_order_cnt_bottom, _rest} =
          ExpGolombConverter.to_integer(rest, negatives: true)

        Map.put(local_state, :delta_pic_order_cnt_bottom, delta_pic_order_cnt_bottom)
      else
        local_state
      end
    else
      local_state
    end
  end

  defp maybe_put_masked(map, mask, bit, key, value) do
    if Bitwise.band(mask, bit) != 0, do: Map.put(map, key, value), else: map
  end

  defp take_bits(rest, 0), do: {0, rest}

  defp take_bits(rest, bit_count) do
    <<value::size(bit_count), rest::bitstring>> = rest
    {value, rest}
  end
end
