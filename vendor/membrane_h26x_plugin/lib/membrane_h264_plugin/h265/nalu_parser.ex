defmodule Membrane.H265.NALuParser do
  @moduledoc """
  This module is an extension to `Membrane.H26x.NALuParser` and contains
  H265 specific functions.
  """

  use Membrane.H26x.NALuParser

  require Membrane.H265.NALuTypes

  alias Membrane.H265.NALuParser.Schemes
  alias Membrane.H265.NALuTypes
  alias Membrane.H26x.ExpGolombConverter
  alias Membrane.H26x.NALuParser.SchemeParser

  @compile {:no_warn_undefined, SimpleMediaServer.Native.H26x}

  @impl true
  def get_nalu_header_and_body(<<nalu_header::binary-size(2), nalu_body::binary>>),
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
      # We throw the scheme parser state since we do need the parsed fields for
      # acess unit splitter even if the parameter sets are not present
      state ->
        {:error, state}
    end
  end

  defp do_parse_proper_nalu_type(nalu_body, nalu_type, state) do
    case nalu_type do
      :vps ->
        nalu_body = remove_emulation_prevention_bytes(nalu_body)
        SchemeParser.parse_with_scheme(nalu_body, Schemes.VPS, state)

      :sps ->
        nalu_body = remove_emulation_prevention_bytes(nalu_body)
        SchemeParser.parse_with_scheme(nalu_body, Schemes.SPS, state)

      :pps ->
        nalu_body = remove_emulation_prevention_bytes(nalu_body)
        SchemeParser.parse_with_scheme(nalu_body, Schemes.PPS, state)

      type ->
        if NALuTypes.is_vcl_nalu_type(type) do
          parse_slice_header_fast(nalu_body, state)
        else
          {SchemeParser.get_local_state(state), state}
        end
    end
  end

  defp parse_slice_header_fast(nalu_body, state) do
    nalu_body = remove_emulation_prevention_bytes(nalu_body)

    try do
      nal_unit_type = Map.fetch!(state.__local__, :nal_unit_type)

      {:ok, first_slice_segment_in_pic_flag, no_output_of_prior_pics_flag, pic_parameter_set_id,
       rest, prefix_bit_offset} =
        parse_slice_prefix!(nalu_body, nal_unit_type, state)

      local_state =
        Schemes.Slice.defaults()
        |> Map.new()
        |> Map.merge(state.__local__)
        |> Map.merge(%{
          first_slice_segment_in_pic_flag: first_slice_segment_in_pic_flag,
          no_output_of_prior_pics_flag: no_output_of_prior_pics_flag,
          pic_parameter_set_id: pic_parameter_set_id
        })

      state = %{state | __local__: local_state}
      {pps, sps} = fetch_slice_parameter_sets!(state, pic_parameter_set_id)

      local_state =
        local_state
        |> Map.merge(
          Map.take(sps, [
            :separate_colour_plane_flag,
            :segment_addr_length,
            :log2_max_pic_order_cnt_lsb_minus4
          ])
        )
        |> Map.merge(
          Map.take(pps, [
            :dependent_slice_segments_enabled_flag,
            :output_flag_present_flag,
            :num_extra_slice_header_bits
          ])
        )

      local_state =
        parse_slice_tail(local_state, nalu_body, rest, prefix_bit_offset, nal_unit_type)

      state = %{state | __local__: local_state}

      {SchemeParser.get_local_state(state), state}
    rescue
      _error -> throw(state)
    end
  end

  defp parse_slice_prefix!(nalu_body, nal_unit_type, state) do
    try do
      initial_bits = bit_size(nalu_body)
      <<first_slice_segment_in_pic_flag::1, rest::bitstring>> = nalu_body

      {no_output_of_prior_pics_flag, rest} =
        if nal_unit_type in 16..23 do
          <<no_output_of_prior_pics_flag::1, rest::bitstring>> = rest
          {no_output_of_prior_pics_flag, rest}
        else
          {0, rest}
        end

      {pic_parameter_set_id, rest} = ExpGolombConverter.to_integer(rest)

      {:ok, first_slice_segment_in_pic_flag, no_output_of_prior_pics_flag, pic_parameter_set_id,
       rest, initial_bits - bit_size(rest)}
    rescue
      _error -> throw(state)
    end
  end

  defp parse_slice_tail(local_state, nalu_body, rest, prefix_bit_offset, nal_unit_type) do
    if SimpleMediaServer.Native.H26x.enabled?() do
      parse_slice_tail_native!(local_state, nalu_body, prefix_bit_offset, nal_unit_type)
    else
      {local_state, rest} = parse_dependent_slice_fields(local_state, rest)
      {local_state, _rest} = parse_independent_slice_fields(local_state, rest, nal_unit_type)
      local_state
    end
  end

  defp parse_slice_tail_native!(local_state, nalu_body, prefix_bit_offset, nal_unit_type) do
    case SimpleMediaServer.Native.H26x.h265_slice_tail_raw(
           nalu_body,
           prefix_bit_offset,
           nal_unit_type,
           Map.fetch!(local_state, :first_slice_segment_in_pic_flag),
           Map.get(local_state, :dependent_slice_segments_enabled_flag, 0),
           Map.get(local_state, :segment_addr_length, 0),
           Map.get(local_state, :num_extra_slice_header_bits, 0),
           Map.get(local_state, :output_flag_present_flag, 0),
           Map.get(local_state, :separate_colour_plane_flag, 0),
           Map.get(local_state, :log2_max_pic_order_cnt_lsb_minus4, 0)
         ) do
      {:ok, {dependent_slice_segment_flag, independent_fields_present},
       {slice_type, pic_output_flag, pic_order_cnt_lsb}} ->
        local_state =
          Map.merge(local_state, %{
            dependent_slice_segment_flag: dependent_slice_segment_flag
          })

        if independent_fields_present == 1 do
          Map.merge(local_state, %{
            slice_type: slice_type,
            pic_output_flag: pic_output_flag,
            pic_order_cnt_lsb: pic_order_cnt_lsb
          })
        else
          local_state
        end

      :error ->
        raise ArgumentError, "native slice parse failed"
    end
  end

  defp fetch_slice_parameter_sets!(state, pic_parameter_set_id) do
    with pps when not is_nil(pps) <- Map.get(state.__global__, {:pps, pic_parameter_set_id}),
         seq_parameter_set_id when not is_nil(seq_parameter_set_id) <-
           Map.get(pps, :seq_parameter_set_id),
         sps when not is_nil(sps) <- Map.get(state.__global__, {:sps, seq_parameter_set_id}) do
      {pps, sps}
    else
      _missing -> throw(state)
    end
  end

  defp parse_dependent_slice_fields(local_state, rest) do
    if Map.fetch!(local_state, :first_slice_segment_in_pic_flag) == 0 do
      {local_state, rest} =
        if Map.get(local_state, :dependent_slice_segments_enabled_flag, 0) == 1 do
          {dependent_slice_segment_flag, rest} = take_bits(rest, 1)

          local_state =
            Map.put(local_state, :dependent_slice_segment_flag, dependent_slice_segment_flag)

          {local_state, rest}
        else
          {local_state, rest}
        end

      {_, rest} = take_bits(rest, Map.get(local_state, :segment_addr_length, 0))
      {local_state, rest}
    else
      {local_state, rest}
    end
  end

  defp parse_independent_slice_fields(
         %{dependent_slice_segment_flag: 1} = local_state,
         rest,
         _nal_unit_type
       ) do
    {local_state, rest}
  end

  defp parse_independent_slice_fields(local_state, rest, nal_unit_type) do
    {_, rest} = take_bits(rest, Map.get(local_state, :num_extra_slice_header_bits, 0))
    {slice_type, rest} = ExpGolombConverter.to_integer(rest)
    local_state = Map.put(local_state, :slice_type, slice_type)

    {pic_output_flag, rest} =
      if Map.get(local_state, :output_flag_present_flag, 0) == 1 do
        take_bits(rest, 1)
      else
        {Map.get(local_state, :pic_output_flag, 1), rest}
      end

    local_state = Map.put(local_state, :pic_output_flag, pic_output_flag)

    rest =
      if Map.get(local_state, :separate_colour_plane_flag, 0) == 1 do
        {_colour_plane_id, rest} = take_bits(rest, 2)
        rest
      else
        rest
      end

    {pic_order_cnt_lsb, rest} =
      if nal_unit_type not in [19, 20] do
        take_bits(rest, Map.get(local_state, :log2_max_pic_order_cnt_lsb_minus4, 0) + 4)
      else
        {Map.get(local_state, :pic_order_cnt_lsb, 0), rest}
      end

    {Map.put(local_state, :pic_order_cnt_lsb, pic_order_cnt_lsb), rest}
  end

  defp take_bits(rest, 0), do: {0, rest}

  defp take_bits(rest, bit_count) do
    <<value::size(bit_count), rest::bitstring>> = rest
    {value, rest}
  end

  defp remove_emulation_prevention_bytes(payload) do
    payload
    |> :binary.split(<<0, 0, 3>>, [:global])
    |> Enum.join(<<0, 0>>)
  end
end
