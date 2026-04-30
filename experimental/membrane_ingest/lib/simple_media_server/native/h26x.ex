defmodule SimpleMediaServer.Native.H26x do
  @moduledoc false

  alias Membrane.H26x.ExpGolombConverter
  alias Membrane.H26x.NALu

  import Bitwise, only: [band: 2]

  @on_load :load_nif
  @loaded_key {__MODULE__, :loaded?}
  @enabled_key {__MODULE__, :enabled?}
  @h264_native_parser_enabled_key {__MODULE__, :h264_native_parser_enabled?}
  @load_error_key {__MODULE__, :load_error}
  @h264_access_units_magic "H264AU1\0"

  def load_nif do
    {loaded?, error} =
      if env_load_enabled?() do
        try_load_nif(nif_candidates())
      else
        {false, :disabled}
      end

    :persistent_term.put(@loaded_key, loaded?)
    :persistent_term.put(@enabled_key, loaded? and env_enabled?())

    :persistent_term.put(
      @h264_native_parser_enabled_key,
      loaded? and env_h264_native_parser_enabled?()
    )

    :persistent_term.put(@load_error_key, error)
    :ok
  end

  def available?, do: :persistent_term.get(@loaded_key, false)
  def enabled?, do: :persistent_term.get(@enabled_key, false)

  def h264_native_parser_enabled?,
    do: :persistent_term.get(@h264_native_parser_enabled_key, false)

  def load_error, do: :persistent_term.get(@load_error_key, nil)

  def h264_slice_prefix(payload) when is_bitstring(payload) do
    if available?() do
      h264_slice_prefix_native(payload)
    else
      h264_slice_prefix_fallback(payload)
    end
  rescue
    _error -> h264_slice_prefix_fallback(payload)
  catch
    :exit, _reason -> h264_slice_prefix_fallback(payload)
  end

  def h265_slice_prefix(payload, nal_unit_type) when is_bitstring(payload) do
    if available?() do
      h265_slice_prefix_native(payload, nal_unit_type)
    else
      h265_slice_prefix_fallback(payload, nal_unit_type)
    end
  rescue
    _error -> h265_slice_prefix_fallback(payload, nal_unit_type)
  catch
    :exit, _reason -> h265_slice_prefix_fallback(payload, nal_unit_type)
  end

  def h264_slice_header(payload, opts) when is_bitstring(payload) and is_map(opts) do
    if available?() do
      h264_slice_header_native(
        payload,
        Map.fetch!(opts, :nal_unit_type),
        Map.get(opts, :separate_colour_plane_flag, 0),
        Map.fetch!(opts, :log2_max_frame_num_minus4),
        Map.get(opts, :frame_mbs_only_flag, 1),
        Map.get(opts, :pic_order_cnt_type, 0),
        Map.fetch!(opts, :log2_max_pic_order_cnt_lsb_minus4),
        Map.get(opts, :bottom_field_pic_order_in_frame_present_flag, 0)
      )
    else
      :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h264_slice_tail(payload, prefix_bit_offset, opts)
      when is_binary(payload) and is_integer(prefix_bit_offset) and prefix_bit_offset >= 0 and
             is_map(opts) do
    h264_slice_tail_raw(
      payload,
      prefix_bit_offset,
      Map.fetch!(opts, :nal_unit_type),
      Map.get(opts, :separate_colour_plane_flag, 0),
      Map.fetch!(opts, :log2_max_frame_num_minus4),
      Map.get(opts, :frame_mbs_only_flag, 1),
      Map.get(opts, :pic_order_cnt_type, 0),
      Map.fetch!(opts, :log2_max_pic_order_cnt_lsb_minus4),
      Map.get(opts, :bottom_field_pic_order_in_frame_present_flag, 0)
    )
  rescue
    _error -> :error
  end

  def h264_slice_tail_raw(
        payload,
        prefix_bit_offset,
        nal_unit_type,
        separate_colour_plane_flag,
        log2_max_frame_num_minus4,
        frame_mbs_only_flag,
        pic_order_cnt_type,
        log2_max_pic_order_cnt_lsb_minus4,
        bottom_field_pic_order_in_frame_present_flag
      )
      when is_binary(payload) and is_integer(prefix_bit_offset) and prefix_bit_offset >= 0 do
    if available?() do
      h264_slice_tail_native(
        payload,
        prefix_bit_offset,
        nal_unit_type,
        separate_colour_plane_flag,
        log2_max_frame_num_minus4,
        frame_mbs_only_flag,
        pic_order_cnt_type,
        log2_max_pic_order_cnt_lsb_minus4,
        bottom_field_pic_order_in_frame_present_flag
      )
    else
      :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h265_slice_header(payload, opts) when is_bitstring(payload) and is_map(opts) do
    if available?() do
      h265_slice_header_native(
        payload,
        Map.fetch!(opts, :nal_unit_type),
        Map.get(opts, :dependent_slice_segments_enabled_flag, 0),
        Map.get(opts, :segment_addr_length, 0),
        Map.get(opts, :num_extra_slice_header_bits, 0),
        Map.get(opts, :output_flag_present_flag, 0),
        Map.get(opts, :separate_colour_plane_flag, 0),
        Map.get(opts, :log2_max_pic_order_cnt_lsb_minus4, 0)
      )
    else
      :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h265_slice_tail(payload, prefix_bit_offset, opts)
      when is_binary(payload) and is_integer(prefix_bit_offset) and prefix_bit_offset >= 0 and
             is_map(opts) do
    h265_slice_tail_raw(
      payload,
      prefix_bit_offset,
      Map.fetch!(opts, :nal_unit_type),
      Map.fetch!(opts, :first_slice_segment_in_pic_flag),
      Map.get(opts, :dependent_slice_segments_enabled_flag, 0),
      Map.get(opts, :segment_addr_length, 0),
      Map.get(opts, :num_extra_slice_header_bits, 0),
      Map.get(opts, :output_flag_present_flag, 0),
      Map.get(opts, :separate_colour_plane_flag, 0),
      Map.get(opts, :log2_max_pic_order_cnt_lsb_minus4, 0)
    )
  rescue
    _error -> :error
  end

  def h265_slice_tail_raw(
        payload,
        prefix_bit_offset,
        nal_unit_type,
        first_slice_segment_in_pic_flag,
        dependent_slice_segments_enabled_flag,
        segment_addr_length,
        num_extra_slice_header_bits,
        output_flag_present_flag,
        separate_colour_plane_flag,
        log2_max_pic_order_cnt_lsb_minus4
      )
      when is_binary(payload) and is_integer(prefix_bit_offset) and prefix_bit_offset >= 0 do
    if available?() do
      h265_slice_tail_native(
        payload,
        prefix_bit_offset,
        nal_unit_type,
        first_slice_segment_in_pic_flag,
        dependent_slice_segments_enabled_flag,
        segment_addr_length,
        num_extra_slice_header_bits,
        output_flag_present_flag,
        separate_colour_plane_flag,
        log2_max_pic_order_cnt_lsb_minus4
      )
    else
      :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h264_parser_new do
    if h264_native_parser_enabled?() do
      h264_parser_new_native()
    else
      :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h264_parser_parse_nalu(parser, payload, pts, dts) when is_binary(payload) do
    case h264_parser_parse_nalu_native(
           parser,
           payload,
           normalize_timestamp(pts),
           normalize_timestamp(dts)
         ) do
      {:ok, access_units} -> decode_native_h264_access_units(access_units)
      _error -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h264_parser_flush(parser) do
    case h264_parser_flush_native(parser) do
      {:ok, access_units} -> decode_native_h264_access_units(access_units)
      _error -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  def h264_slice_prefix_fallback(payload) when is_bitstring(payload) do
    try do
      initial_bits = bit_size(payload)
      {first_mb_in_slice, rest} = ExpGolombConverter.to_integer(payload)
      {slice_type, rest} = ExpGolombConverter.to_integer(rest)
      {pic_parameter_set_id, rest} = ExpGolombConverter.to_integer(rest)

      {:ok, first_mb_in_slice, slice_type, pic_parameter_set_id, initial_bits - bit_size(rest)}
    rescue
      _error -> :error
    catch
      _kind, _reason -> :error
    end
  end

  def h265_slice_prefix_fallback(payload, nal_unit_type) when is_bitstring(payload) do
    try do
      initial_bits = bit_size(payload)
      <<first_slice_segment_in_pic_flag::1, rest::bitstring>> = payload

      {no_output_of_prior_pics_flag, rest} =
        if nal_unit_type in 16..23 do
          <<no_output_of_prior_pics_flag::1, rest::bitstring>> = rest
          {no_output_of_prior_pics_flag, rest}
        else
          {0, rest}
        end

      {pic_parameter_set_id, rest} = ExpGolombConverter.to_integer(rest)

      {:ok, first_slice_segment_in_pic_flag, no_output_of_prior_pics_flag, pic_parameter_set_id,
       initial_bits - bit_size(rest)}
    rescue
      _error -> :error
    catch
      _kind, _reason -> :error
    end
  end

  defp h264_slice_prefix_native(_payload), do: :erlang.nif_error(:nif_not_loaded)
  defp h265_slice_prefix_native(_payload, _nal_unit_type), do: :erlang.nif_error(:nif_not_loaded)
  defp h264_parser_new_native, do: :erlang.nif_error(:nif_not_loaded)

  defp h264_parser_parse_nalu_native(_parser, _payload, _pts, _dts),
    do: :erlang.nif_error(:nif_not_loaded)

  defp h264_parser_flush_native(_parser), do: :erlang.nif_error(:nif_not_loaded)

  defp h264_slice_header_native(
         _payload,
         _nal_unit_type,
         _separate_colour_plane_flag,
         _log2_max_frame_num_minus4,
         _frame_mbs_only_flag,
         _pic_order_cnt_type,
         _log2_max_pic_order_cnt_lsb_minus4,
         _bottom_field_pic_order_in_frame_present_flag
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp h264_slice_tail_native(
         _payload,
         _prefix_bit_offset,
         _nal_unit_type,
         _separate_colour_plane_flag,
         _log2_max_frame_num_minus4,
         _frame_mbs_only_flag,
         _pic_order_cnt_type,
         _log2_max_pic_order_cnt_lsb_minus4,
         _bottom_field_pic_order_in_frame_present_flag
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp h265_slice_header_native(
         _payload,
         _nal_unit_type,
         _dependent_slice_segments_enabled_flag,
         _segment_addr_length,
         _num_extra_slice_header_bits,
         _output_flag_present_flag,
         _separate_colour_plane_flag,
         _log2_max_pic_order_cnt_lsb_minus4
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp h265_slice_tail_native(
         _payload,
         _prefix_bit_offset,
         _nal_unit_type,
         _first_slice_segment_in_pic_flag,
         _dependent_slice_segments_enabled_flag,
         _segment_addr_length,
         _num_extra_slice_header_bits,
         _output_flag_present_flag,
         _separate_colour_plane_flag,
         _log2_max_pic_order_cnt_lsb_minus4
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_candidates do
    env_path =
      "SIMPLE_MEDIA_SERVER_H26X_NIF_PATH"
      |> System.get_env()
      |> blank_to_nil()
      |> normalize_load_path()

    priv_paths =
      case :code.priv_dir(:simple_media_server) do
        {:error, _reason} ->
          []

        priv_dir ->
          base = Path.join(to_string(priv_dir), "native/h26x_nif")

          [
            base,
            Path.join(to_string(priv_dir), "native/libh26x_nif")
          ]
      end

    [env_path | priv_paths]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.filter(&nif_file_exists?/1)
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    value = String.trim(value)
    if value == "", do: nil, else: value
  end

  defp normalize_load_path(nil), do: nil

  defp normalize_load_path(path) do
    if String.ends_with?(path, [".so", ".dylib", ".dll"]) do
      Path.rootname(path)
    else
      path
    end
  end

  defp nif_file_exists?(path) do
    Enum.any?([path, path <> ".so", path <> ".dylib", path <> ".dll"], &File.exists?/1)
  end

  defp native_h264_access_unit(access_unit), do: Enum.map(access_unit, &native_h264_nalu/1)

  defp decode_native_h264_access_units(access_units) when is_list(access_units) do
    {:ok, Enum.map(access_units, &native_h264_access_unit/1)}
  end

  defp decode_native_h264_access_units(
         <<@h264_access_units_magic, au_count::little-unsigned-integer-size(32), rest::binary>>
       ) do
    case decode_native_h264_access_units(rest, au_count, []) do
      {:ok, access_units, <<>>} -> {:ok, Enum.reverse(access_units)}
      _error -> :error
    end
  end

  defp decode_native_h264_access_units(_access_units), do: :error

  defp decode_native_h264_access_units(rest, 0, acc), do: {:ok, acc, rest}

  defp decode_native_h264_access_units(
         <<nalu_count::little-unsigned-integer-size(32), rest::binary>>,
         au_count,
         acc
       )
       when au_count > 0 do
    with {:ok, nalus, rest} <- decode_native_h264_nalus(rest, nalu_count, []) do
      decode_native_h264_access_units(rest, au_count - 1, [Enum.reverse(nalus) | acc])
    end
  end

  defp decode_native_h264_access_units(_rest, _au_count, _acc), do: :error

  defp decode_native_h264_nalus(rest, 0, acc), do: {:ok, acc, rest}

  defp decode_native_h264_nalus(rest, nalu_count, acc) when nalu_count > 0 do
    with {:ok, nalu, rest} <- decode_native_h264_nalu(rest) do
      decode_native_h264_nalus(rest, nalu_count - 1, [nalu | acc])
    end
  end

  defp decode_native_h264_nalus(_rest, _nalu_count, _acc), do: :error

  defp decode_native_h264_nalu(
         <<nal_unit_type, status_id, timestamp_flags, parsed_tag,
           pts_raw::little-signed-integer-size(64), dts_raw::little-signed-integer-size(64),
           prefix_len::little-unsigned-integer-size(32),
           payload_len::little-unsigned-integer-size(32), rest::binary>>
       ) do
    with {:ok, parsed_fields, rest} <- decode_native_h264_parsed_fields(parsed_tag, rest),
         {:ok, stripped_prefix, payload, rest} <-
           decode_native_h264_payloads(nal_unit_type, prefix_len, payload_len, rest) do
      {:ok,
       %NALu{
         parsed_fields: native_h264_parsed_fields(parsed_fields),
         type: h264_nalu_type(nal_unit_type),
         status: native_h264_status(status_id),
         stripped_prefix: stripped_prefix,
         payload: payload,
         timestamps:
           {native_h264_timestamp(timestamp_flags, 1, pts_raw),
            native_h264_timestamp(timestamp_flags, 2, dts_raw)}
       }, rest}
    end
  end

  defp decode_native_h264_nalu(_rest), do: :error

  defp decode_native_h264_payloads(nal_unit_type, prefix_len, payload_len, rest) do
    case rest do
      <<stripped_prefix::binary-size(prefix_len), payload::binary-size(payload_len),
        rest::binary>> ->
        {stripped_prefix, payload} =
          maybe_copy_persistent_h264_payload(nal_unit_type, stripped_prefix, payload)

        {:ok, stripped_prefix, payload, rest}

      _other ->
        :error
    end
  end

  defp maybe_copy_persistent_h264_payload(nal_unit_type, stripped_prefix, payload)
       when nal_unit_type in [7, 8] do
    {:binary.copy(stripped_prefix), :binary.copy(payload)}
  end

  defp maybe_copy_persistent_h264_payload(_nal_unit_type, stripped_prefix, payload) do
    {stripped_prefix, payload}
  end

  defp decode_native_h264_parsed_fields(0, <<nal_ref_idc, nal_unit_type, rest::binary>>) do
    {:ok, {0, nal_ref_idc, nal_unit_type}, rest}
  end

  defp decode_native_h264_parsed_fields(
         1,
         <<seq_parameter_set_id::little-unsigned-integer-size(64), profile_idc, constraint_set0,
           constraint_set1, constraint_set2, constraint_set3, constraint_set4, constraint_set5,
           width::little-unsigned-integer-size(64), height::little-unsigned-integer-size(64),
           separate_colour_plane_flag::little-unsigned-integer-size(64),
           log2_max_frame_num_minus4::little-unsigned-integer-size(64),
           frame_mbs_only_flag::little-unsigned-integer-size(64),
           pic_order_cnt_type::little-unsigned-integer-size(64),
           log2_max_pic_order_cnt_lsb_minus4::little-unsigned-integer-size(64), rest::binary>>
       ) do
    {:ok,
     {1, {seq_parameter_set_id, profile_idc},
      {constraint_set0, constraint_set1, constraint_set2, constraint_set3, constraint_set4,
       constraint_set5},
      {width, height, separate_colour_plane_flag, log2_max_frame_num_minus4, frame_mbs_only_flag,
       pic_order_cnt_type}, log2_max_pic_order_cnt_lsb_minus4}, rest}
  end

  defp decode_native_h264_parsed_fields(
         2,
         <<pic_parameter_set_id::little-unsigned-integer-size(64),
           seq_parameter_set_id::little-unsigned-integer-size(64),
           bottom_field_pic_order_in_frame_present_flag::little-unsigned-integer-size(64),
           rest::binary>>
       ) do
    {:ok,
     {2, pic_parameter_set_id, seq_parameter_set_id,
      bottom_field_pic_order_in_frame_present_flag}, rest}
  end

  defp decode_native_h264_parsed_fields(
         3,
         <<first_mb_in_slice::little-unsigned-integer-size(64),
           slice_type::little-unsigned-integer-size(64),
           pic_parameter_set_id::little-unsigned-integer-size(64),
           nal_ref_idc::little-unsigned-integer-size(64),
           nal_unit_type::little-unsigned-integer-size(64),
           frame_num::little-unsigned-integer-size(64),
           field_pic_flag::little-unsigned-integer-size(64),
           bottom_field_flag::little-unsigned-integer-size(64),
           idr_pic_id::little-unsigned-integer-size(64),
           pic_order_cnt_type::little-unsigned-integer-size(64),
           pic_order_cnt_lsb::little-unsigned-integer-size(64),
           delta_pic_order_cnt_bottom::little-signed-integer-size(64), rest::binary>>
       ) do
    {:ok,
     {3, {first_mb_in_slice, slice_type, pic_parameter_set_id, nal_ref_idc, nal_unit_type},
      {frame_num, field_pic_flag, bottom_field_flag, idr_pic_id, pic_order_cnt_type,
       pic_order_cnt_lsb}, delta_pic_order_cnt_bottom}, rest}
  end

  defp decode_native_h264_parsed_fields(_tag, _rest), do: :error

  defp native_h264_timestamp(flags, mask, value) do
    if band(flags, mask) == mask, do: value, else: nil
  end

  defp native_h264_nalu(
         {nal_unit_type, payload, stripped_prefix, status_id, pts, dts, parsed_fields}
       ) do
    %NALu{
      parsed_fields: native_h264_parsed_fields(parsed_fields),
      type: h264_nalu_type(nal_unit_type),
      status: native_h264_status(status_id),
      stripped_prefix: stripped_prefix,
      payload: payload,
      timestamps: {pts, dts}
    }
  end

  defp native_h264_parsed_fields(
         {1, {seq_parameter_set_id, profile_idc}, constraints,
          {width, height, separate_colour_plane_flag, log2_max_frame_num_minus4,
           frame_mbs_only_flag, pic_order_cnt_type}, log2_max_pic_order_cnt_lsb_minus4}
       ) do
    %{
      nal_unit_type: 7,
      seq_parameter_set_id: seq_parameter_set_id,
      profile_idc: profile_idc,
      width: width,
      height: height,
      profile: h264_profile(profile_idc, constraints),
      separate_colour_plane_flag: separate_colour_plane_flag,
      log2_max_frame_num_minus4: log2_max_frame_num_minus4,
      frame_mbs_only_flag: frame_mbs_only_flag,
      pic_order_cnt_type: pic_order_cnt_type,
      log2_max_pic_order_cnt_lsb_minus4: log2_max_pic_order_cnt_lsb_minus4
    }
  end

  defp native_h264_parsed_fields(
         {2, pic_parameter_set_id, seq_parameter_set_id,
          bottom_field_pic_order_in_frame_present_flag}
       ) do
    %{
      nal_unit_type: 8,
      pic_parameter_set_id: pic_parameter_set_id,
      seq_parameter_set_id: seq_parameter_set_id,
      bottom_field_pic_order_in_frame_present_flag: bottom_field_pic_order_in_frame_present_flag
    }
  end

  defp native_h264_parsed_fields(
         {3, {first_mb_in_slice, slice_type, pic_parameter_set_id, nal_ref_idc, nal_unit_type},
          {frame_num, field_pic_flag, bottom_field_flag, idr_pic_id, pic_order_cnt_type,
           pic_order_cnt_lsb}, delta_pic_order_cnt_bottom}
       ) do
    %{
      nal_unit_type: nal_unit_type,
      nal_ref_idc: nal_ref_idc,
      first_mb_in_slice: first_mb_in_slice,
      slice_type: slice_type,
      pic_parameter_set_id: pic_parameter_set_id,
      frame_num: frame_num,
      field_pic_flag: field_pic_flag,
      bottom_field_flag: bottom_field_flag,
      idr_pic_id: idr_pic_id,
      pic_order_cnt_type: pic_order_cnt_type,
      pic_order_cnt_lsb: pic_order_cnt_lsb,
      delta_pic_order_cnt_bottom: delta_pic_order_cnt_bottom
    }
  end

  defp native_h264_parsed_fields({0, nal_ref_idc, nal_unit_type}) do
    %{nal_ref_idc: nal_ref_idc, nal_unit_type: nal_unit_type}
  end

  defp h264_nalu_type(0), do: :unspecified
  defp h264_nalu_type(1), do: :non_idr
  defp h264_nalu_type(2), do: :part_a
  defp h264_nalu_type(3), do: :part_b
  defp h264_nalu_type(4), do: :part_c
  defp h264_nalu_type(5), do: :idr
  defp h264_nalu_type(6), do: :sei
  defp h264_nalu_type(7), do: :sps
  defp h264_nalu_type(8), do: :pps
  defp h264_nalu_type(9), do: :aud
  defp h264_nalu_type(10), do: :end_of_seq
  defp h264_nalu_type(11), do: :end_of_stream
  defp h264_nalu_type(12), do: :filler_data
  defp h264_nalu_type(13), do: :sps_extension
  defp h264_nalu_type(14), do: :prefix_nal_unit
  defp h264_nalu_type(15), do: :subset_sps
  defp h264_nalu_type(type) when type in 16..18, do: :reserved
  defp h264_nalu_type(19), do: :auxiliary_non_part
  defp h264_nalu_type(20), do: :extension
  defp h264_nalu_type(type) when type in 21..23, do: :reserved
  defp h264_nalu_type(_type), do: :unspecified

  defp native_h264_status(0), do: :valid
  defp native_h264_status(_status), do: :error

  defp h264_profile(44, _constraints), do: :high_cavlc_4_4_4_intra
  defp h264_profile(66, {_c0, 1, _c2, _c3, _c4, _c5}), do: :constrained_baseline
  defp h264_profile(66, _constraints), do: :baseline
  defp h264_profile(77, _constraints), do: :main
  defp h264_profile(88, _constraints), do: :extended
  defp h264_profile(100, {_c0, _c1, _c2, _c3, 1, 1}), do: :constrained_high
  defp h264_profile(100, {_c0, _c1, _c2, _c3, 1, _c5}), do: :progressive_high
  defp h264_profile(100, _constraints), do: :high
  defp h264_profile(110, {_c0, _c1, _c2, 1, _c4, _c5}), do: :high_10_intra
  defp h264_profile(110, _constraints), do: :high_10
  defp h264_profile(122, {_c0, _c1, _c2, 1, _c4, _c5}), do: :high_4_2_2_intra
  defp h264_profile(122, _constraints), do: :high_4_2_2
  defp h264_profile(244, {_c0, _c1, _c2, 1, _c4, _c5}), do: :high_4_4_4_intra
  defp h264_profile(244, _constraints), do: :high_4_4_4_predictive
  defp h264_profile(_profile_idc, _constraints), do: nil

  defp normalize_timestamp(nil), do: nil
  defp normalize_timestamp(timestamp) when is_integer(timestamp), do: timestamp
  defp normalize_timestamp(_timestamp), do: nil

  defp env_load_enabled?, do: env_enabled?() or env_h264_native_parser_enabled?()

  defp env_enabled? do
    "SIMPLE_MEDIA_SERVER_H26X_NIF"
    |> System.get_env("")
    |> String.downcase()
    |> then(&(&1 in ["1", "true", "yes", "on"]))
  end

  defp env_h264_native_parser_enabled? do
    "SIMPLE_MEDIA_SERVER_H264_NATIVE_PARSER"
    |> System.get_env("")
    |> String.downcase()
    |> then(&(&1 in ["1", "true", "yes", "on"]))
  end

  defp try_load_nif([]), do: {false, :not_found}

  defp try_load_nif([path | rest]) do
    case :erlang.load_nif(String.to_charlist(path), 0) do
      :ok -> {true, nil}
      {:error, reason} -> try_load_nif(rest, {path, reason})
    end
  end

  defp try_load_nif([], error), do: {false, error}

  defp try_load_nif([path | rest], _last_error) do
    case :erlang.load_nif(String.to_charlist(path), 0) do
      :ok -> {true, nil}
      {:error, reason} -> try_load_nif(rest, {path, reason})
    end
  end
end
