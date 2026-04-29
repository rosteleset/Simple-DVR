use rustler::{Binary, Encoder, Env, NewBinary, NifResult, ResourceArc, Term};
use std::collections::HashMap;
use std::sync::Mutex;

mod atoms {
    rustler::atoms! {
        ok,
        error
    }
}

struct BitReader<'a> {
    data: &'a [u8],
    bit_pos: usize,
}

impl<'a> BitReader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self { data, bit_pos: 0 }
    }

    fn with_bit_pos(data: &'a [u8], bit_pos: usize) -> Option<Self> {
        if bit_pos > data.len() * 8 {
            None
        } else {
            Some(Self { data, bit_pos })
        }
    }

    fn bit_pos(&self) -> usize {
        self.bit_pos
    }

    fn read_bit(&mut self) -> Option<u8> {
        if self.bit_pos >= self.data.len() * 8 {
            return None;
        }

        let byte = self.data[self.bit_pos / 8];
        let bit = (byte >> (7 - (self.bit_pos % 8))) & 1;
        self.bit_pos += 1;
        Some(bit)
    }

    fn read_bits(&mut self, count: usize) -> Option<u64> {
        let mut value = 0u64;

        for _ in 0..count {
            value = (value << 1) | self.read_bit()? as u64;
        }

        Some(value)
    }

    fn read_ue(&mut self) -> Option<u64> {
        let mut zeros = 0u32;

        loop {
            match self.read_bit()? {
                0 => {
                    zeros += 1;

                    if zeros > 31 {
                        return None;
                    }
                }
                1 => break,
                _ => unreachable!(),
            }
        }

        let suffix = if zeros == 0 {
            0
        } else {
            self.read_bits(zeros as usize)?
        };

        Some((1u64 << zeros) - 1 + suffix)
    }

    fn read_se(&mut self) -> Option<i64> {
        let code_num = self.read_ue()? as i64;

        if code_num % 2 == 0 {
            Some(-(code_num / 2))
        } else {
            Some((code_num + 1) / 2)
        }
    }
}

fn read_checked_bits(reader: &mut BitReader<'_>, count: u64) -> Option<u64> {
    if count > 64 {
        return None;
    }

    reader.read_bits(count as usize)
}

fn parse_h264_prefix(reader: &mut BitReader<'_>) -> Option<(u64, u64, u64)> {
    let first_mb_in_slice = reader.read_ue()?;
    let slice_type = reader.read_ue()?;
    let pic_parameter_set_id = reader.read_ue()?;

    Some((first_mb_in_slice, slice_type, pic_parameter_set_id))
}

fn parse_h264_tail(
    reader: &mut BitReader<'_>,
    nal_unit_type: u64,
    separate_colour_plane_flag: u64,
    log2_max_frame_num_minus4: u64,
    frame_mbs_only_flag: u64,
    pic_order_cnt_type: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
    bottom_field_pic_order_in_frame_present_flag: u64,
) -> Option<(u64, u64, u64, u8, u8, u64, u64, i64)> {
    let mut mask = 0u64;
    let mut colour_plane_id = 0u64;

    if separate_colour_plane_flag == 1 {
        colour_plane_id = reader.read_bits(2)?;
        mask |= 1;
    }

    let frame_num = read_checked_bits(reader, log2_max_frame_num_minus4 + 4)?;

    let mut field_pic_flag = 0u8;
    let mut bottom_field_flag = 0u8;

    if frame_mbs_only_flag != 1 {
        field_pic_flag = reader.read_bit()?;

        if field_pic_flag == 1 {
            bottom_field_flag = reader.read_bit()?;
            mask |= 2;
        }
    }

    let mut idr_pic_id = 0u64;

    if nal_unit_type == 5 {
        idr_pic_id = reader.read_ue()?;
        mask |= 4;
    }

    let mut pic_order_cnt_lsb = 0u64;
    let mut delta_pic_order_cnt_bottom = 0i64;

    if pic_order_cnt_type == 0 {
        pic_order_cnt_lsb = read_checked_bits(reader, log2_max_pic_order_cnt_lsb_minus4 + 4)?;
        mask |= 8;

        if bottom_field_pic_order_in_frame_present_flag == 1 && field_pic_flag == 0 {
            delta_pic_order_cnt_bottom = reader.read_se()?;
            mask |= 16;
        }
    }

    Some((
        mask,
        colour_plane_id,
        frame_num,
        field_pic_flag,
        bottom_field_flag,
        idr_pic_id,
        pic_order_cnt_lsb,
        delta_pic_order_cnt_bottom,
    ))
}

fn parse_h265_prefix(reader: &mut BitReader<'_>, nal_unit_type: u64) -> Option<(u8, u8, u64)> {
    let first_slice_segment_in_pic_flag = reader.read_bit()?;

    let no_output_of_prior_pics_flag = if (16..=23).contains(&nal_unit_type) {
        reader.read_bit()?
    } else {
        0
    };

    let pic_parameter_set_id = reader.read_ue()?;

    Some((
        first_slice_segment_in_pic_flag,
        no_output_of_prior_pics_flag,
        pic_parameter_set_id,
    ))
}

fn parse_h265_tail(
    reader: &mut BitReader<'_>,
    nal_unit_type: u64,
    first_slice_segment_in_pic_flag: u64,
    dependent_slice_segments_enabled_flag: u64,
    segment_addr_length: u64,
    num_extra_slice_header_bits: u64,
    output_flag_present_flag: u64,
    separate_colour_plane_flag: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
) -> Option<(u8, u8, u64, u8, u64)> {
    let mut dependent_slice_segment_flag = 0u8;

    if first_slice_segment_in_pic_flag == 0 {
        if dependent_slice_segments_enabled_flag == 1 {
            dependent_slice_segment_flag = reader.read_bit()?;
        }

        read_checked_bits(reader, segment_addr_length)?;
    }

    let independent_fields_present = if dependent_slice_segment_flag == 1 {
        0u8
    } else {
        1u8
    };

    let mut slice_type = 0u64;
    let mut pic_output_flag = 1u8;
    let mut pic_order_cnt_lsb = 0u64;

    if independent_fields_present == 1 {
        read_checked_bits(reader, num_extra_slice_header_bits)?;
        slice_type = reader.read_ue()?;

        if output_flag_present_flag == 1 {
            pic_output_flag = reader.read_bit()?;
        }

        if separate_colour_plane_flag == 1 {
            reader.read_bits(2)?;
        }

        if nal_unit_type != 19 && nal_unit_type != 20 {
            pic_order_cnt_lsb = read_checked_bits(reader, log2_max_pic_order_cnt_lsb_minus4 + 4)?;
        }
    }

    Some((
        dependent_slice_segment_flag,
        independent_fields_present,
        slice_type,
        pic_output_flag,
        pic_order_cnt_lsb,
    ))
}

#[derive(Clone)]
struct H264Sps {
    seq_parameter_set_id: u64,
    profile_idc: u8,
    constraint_set0: u8,
    constraint_set1: u8,
    constraint_set2: u8,
    constraint_set3: u8,
    constraint_set4: u8,
    constraint_set5: u8,
    width: u64,
    height: u64,
    separate_colour_plane_flag: u64,
    log2_max_frame_num_minus4: u64,
    frame_mbs_only_flag: u64,
    pic_order_cnt_type: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
}

#[derive(Clone)]
struct H264Pps {
    pic_parameter_set_id: u64,
    seq_parameter_set_id: u64,
    bottom_field_pic_order_in_frame_present_flag: u64,
}

#[derive(Clone)]
struct H264Slice {
    first_mb_in_slice: u64,
    slice_type: u64,
    pic_parameter_set_id: u64,
    nal_ref_idc: u8,
    nal_unit_type: u8,
    frame_num: u64,
    field_pic_flag: u8,
    bottom_field_flag: u8,
    idr_pic_id: u64,
    pic_order_cnt_type: u64,
    pic_order_cnt_lsb: u64,
    delta_pic_order_cnt_bottom: i64,
}

#[derive(Clone)]
enum H264Parsed {
    Sps(H264Sps),
    Pps(H264Pps),
    Slice(H264Slice),
    Generic { nal_ref_idc: u8, nal_unit_type: u8 },
}

#[derive(Clone)]
struct H264Nalu {
    nal_unit_type: u8,
    payload: Vec<u8>,
    stripped_prefix: Vec<u8>,
    status: u8,
    pts: Option<i64>,
    dts: Option<i64>,
    parsed: H264Parsed,
}

enum H264FsmState {
    First,
    Second,
}

struct H264ParserCore {
    sps: HashMap<u64, H264Sps>,
    pps: HashMap<u64, H264Pps>,
    nalus_acc: Vec<H264Nalu>,
    previous_primary_coded_picture: Option<H264Slice>,
    fsm_state: H264FsmState,
}

struct H264ParserResource {
    inner: Mutex<H264ParserCore>,
}

#[rustler::resource_impl]
impl rustler::Resource for H264ParserResource {}

impl H264ParserCore {
    fn new() -> Self {
        Self {
            sps: HashMap::new(),
            pps: HashMap::new(),
            nalus_acc: Vec::new(),
            previous_primary_coded_picture: None,
            fsm_state: H264FsmState::First,
        }
    }

    fn parse_nalu(
        &mut self,
        payload: &[u8],
        pts: Option<i64>,
        dts: Option<i64>,
    ) -> Vec<Vec<H264Nalu>> {
        let Some(nalu) = self.build_nalu(payload, pts, dts) else {
            return Vec::new();
        };

        self.update_parameter_sets(&nalu);

        let mut access_units = Vec::new();
        self.push_nalu(nalu, &mut access_units);
        access_units
    }

    fn flush(&mut self) -> Vec<Vec<H264Nalu>> {
        let mut aus = Vec::new();

        if !self.nalus_acc.is_empty() {
            aus.push(std::mem::take(&mut self.nalus_acc));
        }

        self.fsm_state = H264FsmState::First;
        aus
    }

    fn build_nalu(&self, payload: &[u8], pts: Option<i64>, dts: Option<i64>) -> Option<H264Nalu> {
        let (stripped_prefix, nalu_payload) = strip_h264_prefix(payload);

        if nalu_payload.is_empty() {
            return None;
        }

        let header = nalu_payload[0];
        let nal_ref_idc = (header >> 5) & 0x03;
        let nal_unit_type = header & 0x1f;

        let parsed = match nal_unit_type {
            1..=5 => self
                .parse_slice(nalu_payload, nal_ref_idc, nal_unit_type)
                .map(H264Parsed::Slice)
                .unwrap_or(H264Parsed::Generic {
                    nal_ref_idc,
                    nal_unit_type,
                }),
            7 => parse_h264_sps_nalu(nalu_payload)
                .map(H264Parsed::Sps)
                .unwrap_or(H264Parsed::Generic {
                    nal_ref_idc,
                    nal_unit_type,
                }),
            8 => parse_h264_pps_nalu(nalu_payload)
                .map(H264Parsed::Pps)
                .unwrap_or(H264Parsed::Generic {
                    nal_ref_idc,
                    nal_unit_type,
                }),
            _ => H264Parsed::Generic {
                nal_ref_idc,
                nal_unit_type,
            },
        };

        let status = match nal_unit_type {
            1..=5 => {
                if matches!(parsed, H264Parsed::Slice(_)) {
                    0
                } else {
                    1
                }
            }
            7 => {
                if matches!(parsed, H264Parsed::Sps(_)) {
                    0
                } else {
                    1
                }
            }
            8 => {
                if matches!(parsed, H264Parsed::Pps(_)) {
                    0
                } else {
                    1
                }
            }
            _ => 0,
        };

        Some(H264Nalu {
            nal_unit_type,
            payload: nalu_payload.to_vec(),
            stripped_prefix: stripped_prefix.to_vec(),
            status,
            pts,
            dts,
            parsed,
        })
    }

    fn parse_slice(&self, payload: &[u8], nal_ref_idc: u8, nal_unit_type: u8) -> Option<H264Slice> {
        if payload.len() <= 1 {
            return None;
        }

        let rbsp = remove_emulation_prevention_bytes(&payload[1..]);
        let mut reader = BitReader::new(&rbsp);
        let (first_mb_in_slice, slice_type, pic_parameter_set_id) = parse_h264_prefix(&mut reader)?;

        let pps = self.pps.get(&pic_parameter_set_id)?;
        let sps = self.sps.get(&pps.seq_parameter_set_id)?;

        let (
            _mask,
            _colour_plane_id,
            frame_num,
            field_pic_flag,
            bottom_field_flag,
            idr_pic_id,
            pic_order_cnt_lsb,
            delta_pic_order_cnt_bottom,
        ) = parse_h264_tail(
            &mut reader,
            nal_unit_type as u64,
            sps.separate_colour_plane_flag,
            sps.log2_max_frame_num_minus4,
            sps.frame_mbs_only_flag,
            sps.pic_order_cnt_type,
            sps.log2_max_pic_order_cnt_lsb_minus4,
            pps.bottom_field_pic_order_in_frame_present_flag,
        )?;

        Some(H264Slice {
            first_mb_in_slice,
            slice_type,
            pic_parameter_set_id,
            nal_ref_idc,
            nal_unit_type,
            frame_num,
            field_pic_flag,
            bottom_field_flag,
            idr_pic_id,
            pic_order_cnt_type: sps.pic_order_cnt_type,
            pic_order_cnt_lsb,
            delta_pic_order_cnt_bottom,
        })
    }

    fn update_parameter_sets(&mut self, nalu: &H264Nalu) {
        match &nalu.parsed {
            H264Parsed::Sps(sps) if nalu.status == 0 => {
                self.sps.insert(sps.seq_parameter_set_id, sps.clone());
            }
            H264Parsed::Pps(pps) if nalu.status == 0 => {
                self.pps.insert(pps.pic_parameter_set_id, pps.clone());
            }
            _ => {}
        }
    }

    fn push_nalu(&mut self, nalu: H264Nalu, access_units: &mut Vec<Vec<H264Nalu>>) {
        match self.fsm_state {
            H264FsmState::First => {
                if self.new_primary_coded_vcl_nalu(&nalu) {
                    if let H264Parsed::Slice(slice) = &nalu.parsed {
                        self.previous_primary_coded_picture = Some(slice.clone());
                    }

                    self.nalus_acc.push(nalu);
                    self.fsm_state = H264FsmState::Second;
                } else if h264_non_vcl_at_au_beginning(nalu.nal_unit_type) {
                    self.nalus_acc.push(nalu);
                } else if nalu.nal_unit_type == 12 {
                    // Filler data before the first VCL carries no useful parser state.
                }
            }
            H264FsmState::Second => {
                if h264_non_vcl_at_au_end(nalu.nal_unit_type) {
                    self.nalus_acc.push(nalu);
                } else if h264_non_vcl_at_au_beginning(nalu.nal_unit_type) {
                    if !self.nalus_acc.is_empty() {
                        access_units.push(std::mem::take(&mut self.nalus_acc));
                    }

                    self.nalus_acc.push(nalu);
                    self.fsm_state = H264FsmState::First;
                } else if self.new_primary_coded_vcl_nalu(&nalu) {
                    if !self.nalus_acc.is_empty() {
                        access_units.push(std::mem::take(&mut self.nalus_acc));
                    }

                    if let H264Parsed::Slice(slice) = &nalu.parsed {
                        self.previous_primary_coded_picture = Some(slice.clone());
                    }

                    self.nalus_acc.push(nalu);
                } else if h264_is_vcl(nalu.nal_unit_type) || nalu.nal_unit_type == 12 {
                    self.nalus_acc.push(nalu);
                }
            }
        }
    }

    fn new_primary_coded_vcl_nalu(&self, nalu: &H264Nalu) -> bool {
        let H264Parsed::Slice(slice) = &nalu.parsed else {
            return false;
        };

        let Some(last) = &self.previous_primary_coded_picture else {
            return true;
        };

        (slice.first_mb_in_slice == 0 && matches!(slice.nal_unit_type, 1 | 2 | 5))
            || slice.frame_num != last.frame_num
            || slice.pic_parameter_set_id != last.pic_parameter_set_id
            || slice.field_pic_flag != last.field_pic_flag
            || slice.bottom_field_flag != last.bottom_field_flag
            || ((slice.nal_ref_idc == 0 || last.nal_ref_idc == 0)
                && slice.nal_ref_idc != last.nal_ref_idc)
            || (slice.pic_order_cnt_type == 0
                && last.pic_order_cnt_type == 0
                && (slice.pic_order_cnt_lsb != last.pic_order_cnt_lsb
                    || slice.delta_pic_order_cnt_bottom != last.delta_pic_order_cnt_bottom))
            || ((slice.nal_unit_type == 5 || last.nal_unit_type == 5)
                && slice.nal_unit_type != last.nal_unit_type)
            || (slice.nal_unit_type == 5
                && last.nal_unit_type == 5
                && slice.idr_pic_id != last.idr_pic_id)
    }
}

fn h264_is_vcl(nal_unit_type: u8) -> bool {
    matches!(nal_unit_type, 1..=5)
}

fn h264_non_vcl_at_au_beginning(nal_unit_type: u8) -> bool {
    matches!(nal_unit_type, 6 | 7 | 8 | 9)
}

fn h264_non_vcl_at_au_end(nal_unit_type: u8) -> bool {
    matches!(nal_unit_type, 10 | 11)
}

fn strip_h264_prefix(payload: &[u8]) -> (&[u8], &[u8]) {
    if payload.starts_with(&[0, 0, 0, 1]) {
        (&payload[..4], &payload[4..])
    } else if payload.starts_with(&[0, 0, 1]) {
        (&payload[..3], &payload[3..])
    } else {
        (&[], payload)
    }
}

fn remove_emulation_prevention_bytes(payload: &[u8]) -> Vec<u8> {
    let mut output = Vec::with_capacity(payload.len());
    let mut i = 0;

    while i < payload.len() {
        if i + 2 < payload.len() && payload[i] == 0 && payload[i + 1] == 0 && payload[i + 2] == 3 {
            output.push(0);
            output.push(0);
            i += 3;
        } else {
            output.push(payload[i]);
            i += 1;
        }
    }

    output
}

fn parse_h264_sps_nalu(payload: &[u8]) -> Option<H264Sps> {
    if payload.len() <= 1 {
        return None;
    }

    let rbsp = remove_emulation_prevention_bytes(&payload[1..]);
    let mut reader = BitReader::new(&rbsp);

    let profile_idc = reader.read_bits(8)? as u8;
    let constraint_set0 = reader.read_bit()?;
    let constraint_set1 = reader.read_bit()?;
    let constraint_set2 = reader.read_bit()?;
    let constraint_set3 = reader.read_bit()?;
    let constraint_set4 = reader.read_bit()?;
    let constraint_set5 = reader.read_bit()?;
    reader.read_bits(2)?;
    reader.read_bits(8)?;
    let seq_parameter_set_id = reader.read_ue()?;

    let mut chroma_format_idc = 1;
    let mut separate_colour_plane_flag = 0;

    if matches!(
        profile_idc,
        100 | 110 | 122 | 244 | 44 | 83 | 86 | 118 | 128
    ) {
        chroma_format_idc = reader.read_ue()?;

        if chroma_format_idc == 3 {
            separate_colour_plane_flag = reader.read_bit()? as u64;
        }

        reader.read_ue()?;
        reader.read_ue()?;
        reader.read_bit()?;

        if reader.read_bit()? == 1 {
            let scaling_list_count = if chroma_format_idc != 3 { 8 } else { 12 };

            for i in 0..scaling_list_count {
                if reader.read_bit()? == 1 {
                    skip_h264_scaling_list(&mut reader, if i < 6 { 16 } else { 64 })?;
                }
            }
        }
    }

    let log2_max_frame_num_minus4 = reader.read_ue()?;
    let pic_order_cnt_type = reader.read_ue()?;
    let mut log2_max_pic_order_cnt_lsb_minus4 = 0;

    if pic_order_cnt_type == 0 {
        log2_max_pic_order_cnt_lsb_minus4 = reader.read_ue()?;
    } else if pic_order_cnt_type == 1 {
        reader.read_bit()?;
        reader.read_se()?;
        reader.read_se()?;
        let num_ref_frames_in_pic_order_cnt_cycle = reader.read_ue()?;

        for _ in 0..num_ref_frames_in_pic_order_cnt_cycle {
            reader.read_se()?;
        }
    }

    reader.read_ue()?;
    reader.read_bit()?;
    let pic_width_in_mbs_minus1 = reader.read_ue()?;
    let pic_height_in_map_units_minus1 = reader.read_ue()?;
    let frame_mbs_only_flag = reader.read_bit()? as u64;

    if frame_mbs_only_flag != 1 {
        reader.read_bit()?;
    }

    reader.read_bit()?;

    let mut frame_crop_left_offset = 0;
    let mut frame_crop_right_offset = 0;
    let mut frame_crop_top_offset = 0;
    let mut frame_crop_bottom_offset = 0;

    if reader.read_bit()? == 1 {
        frame_crop_left_offset = reader.read_ue()?;
        frame_crop_right_offset = reader.read_ue()?;
        frame_crop_top_offset = reader.read_ue()?;
        frame_crop_bottom_offset = reader.read_ue()?;
    }

    let chroma_array_type = if separate_colour_plane_flag == 0 {
        chroma_format_idc
    } else {
        0
    };

    let (crop_unit_x, crop_unit_y) = match chroma_array_type {
        0 => (1, 2 - frame_mbs_only_flag),
        1 => (2, 2 * (2 - frame_mbs_only_flag)),
        2 => (2, 2 - frame_mbs_only_flag),
        3 => (1, 2 - frame_mbs_only_flag),
        _ => (1, 2 - frame_mbs_only_flag),
    };

    let width = (pic_width_in_mbs_minus1 + 1) * 16
        - (frame_crop_left_offset + frame_crop_right_offset) * crop_unit_x;
    let height = (2 - frame_mbs_only_flag) * (pic_height_in_map_units_minus1 + 1) * 16
        - (frame_crop_top_offset + frame_crop_bottom_offset) * crop_unit_y;

    Some(H264Sps {
        seq_parameter_set_id,
        profile_idc,
        constraint_set0,
        constraint_set1,
        constraint_set2,
        constraint_set3,
        constraint_set4,
        constraint_set5,
        width,
        height,
        separate_colour_plane_flag,
        log2_max_frame_num_minus4,
        frame_mbs_only_flag,
        pic_order_cnt_type,
        log2_max_pic_order_cnt_lsb_minus4,
    })
}

fn skip_h264_scaling_list(reader: &mut BitReader<'_>, size: usize) -> Option<()> {
    let mut last_scale = 8i64;
    let mut next_scale = 8i64;

    for _ in 0..size {
        if next_scale != 0 {
            let delta_scale = reader.read_se()?;
            next_scale = (last_scale + delta_scale + 256) % 256;
        }

        if next_scale != 0 {
            last_scale = next_scale;
        }
    }

    Some(())
}

fn parse_h264_pps_nalu(payload: &[u8]) -> Option<H264Pps> {
    if payload.len() <= 1 {
        return None;
    }

    let rbsp = remove_emulation_prevention_bytes(&payload[1..]);
    let mut reader = BitReader::new(&rbsp);

    let pic_parameter_set_id = reader.read_ue()?;
    let seq_parameter_set_id = reader.read_ue()?;
    reader.read_bit()?;
    let bottom_field_pic_order_in_frame_present_flag = reader.read_bit()? as u64;

    Some(H264Pps {
        pic_parameter_set_id,
        seq_parameter_set_id,
        bottom_field_pic_order_in_frame_present_flag,
    })
}

fn make_binary_term<'a>(env: Env<'a>, bytes: &[u8]) -> Term<'a> {
    let mut binary = NewBinary::new(env, bytes.len());
    binary.copy_from_slice(bytes);
    Term::from(binary)
}

fn encode_h264_access_units<'a>(env: Env<'a>, access_units: Vec<Vec<H264Nalu>>) -> Term<'a> {
    let packed = pack_h264_access_units(&access_units);
    make_binary_term(env, &packed)
}

const H264_ACCESS_UNITS_MAGIC: &[u8; 8] = b"H264AU1\0";

fn pack_h264_access_units(access_units: &[Vec<H264Nalu>]) -> Vec<u8> {
    let mut output = Vec::with_capacity(h264_access_units_packed_capacity(access_units));
    output.extend_from_slice(H264_ACCESS_UNITS_MAGIC);
    push_u32(&mut output, access_units.len() as u32);

    for au in access_units {
        push_u32(&mut output, au.len() as u32);

        for nalu in au {
            pack_h264_nalu(&mut output, nalu);
        }
    }

    output
}

fn h264_access_units_packed_capacity(access_units: &[Vec<H264Nalu>]) -> usize {
    let fixed_header_len = H264_ACCESS_UNITS_MAGIC.len() + 4;
    let fixed_nalu_len = 4 + 16 + 8;

    access_units.iter().fold(fixed_header_len, |acc, au| {
        acc + 4
            + au.iter().fold(0, |nalu_acc, nalu| {
                nalu_acc
                    + fixed_nalu_len
                    + h264_parsed_packed_len(&nalu.parsed)
                    + nalu.stripped_prefix.len()
                    + nalu.payload.len()
            })
    })
}

fn h264_parsed_packed_len(parsed: &H264Parsed) -> usize {
    match parsed {
        H264Parsed::Generic { .. } => 2,
        H264Parsed::Sps(_) => 2 + 6 + (8 * 8),
        H264Parsed::Pps(_) => 8 * 3,
        H264Parsed::Slice(_) => (8 * 11) + 8,
    }
}

fn pack_h264_nalu(output: &mut Vec<u8>, nalu: &H264Nalu) {
    push_u8(output, nalu.nal_unit_type);
    push_u8(output, nalu.status);
    push_u8(output, timestamp_flags(nalu.pts, nalu.dts));
    push_u8(output, h264_parsed_tag(&nalu.parsed));
    push_i64(output, nalu.pts.unwrap_or(0));
    push_i64(output, nalu.dts.unwrap_or(0));
    push_u32(output, nalu.stripped_prefix.len() as u32);
    push_u32(output, nalu.payload.len() as u32);

    pack_h264_parsed(output, &nalu.parsed);

    output.extend_from_slice(&nalu.stripped_prefix);
    output.extend_from_slice(&nalu.payload);
}

fn h264_parsed_tag(parsed: &H264Parsed) -> u8 {
    match parsed {
        H264Parsed::Generic { .. } => 0,
        H264Parsed::Sps(_) => 1,
        H264Parsed::Pps(_) => 2,
        H264Parsed::Slice(_) => 3,
    }
}

fn timestamp_flags(pts: Option<i64>, dts: Option<i64>) -> u8 {
    let mut flags = 0u8;

    if pts.is_some() {
        flags |= 1;
    }

    if dts.is_some() {
        flags |= 2;
    }

    flags
}

fn pack_h264_parsed(output: &mut Vec<u8>, parsed: &H264Parsed) {
    match parsed {
        H264Parsed::Generic {
            nal_ref_idc,
            nal_unit_type,
        } => {
            push_u8(output, *nal_ref_idc);
            push_u8(output, *nal_unit_type);
        }
        H264Parsed::Sps(sps) => {
            push_u64(output, sps.seq_parameter_set_id);
            push_u8(output, sps.profile_idc);
            push_u8(output, sps.constraint_set0);
            push_u8(output, sps.constraint_set1);
            push_u8(output, sps.constraint_set2);
            push_u8(output, sps.constraint_set3);
            push_u8(output, sps.constraint_set4);
            push_u8(output, sps.constraint_set5);
            push_u64(output, sps.width);
            push_u64(output, sps.height);
            push_u64(output, sps.separate_colour_plane_flag);
            push_u64(output, sps.log2_max_frame_num_minus4);
            push_u64(output, sps.frame_mbs_only_flag);
            push_u64(output, sps.pic_order_cnt_type);
            push_u64(output, sps.log2_max_pic_order_cnt_lsb_minus4);
        }
        H264Parsed::Pps(pps) => {
            push_u64(output, pps.pic_parameter_set_id);
            push_u64(output, pps.seq_parameter_set_id);
            push_u64(output, pps.bottom_field_pic_order_in_frame_present_flag);
        }
        H264Parsed::Slice(slice) => {
            push_u64(output, slice.first_mb_in_slice);
            push_u64(output, slice.slice_type);
            push_u64(output, slice.pic_parameter_set_id);
            push_u64(output, slice.nal_ref_idc as u64);
            push_u64(output, slice.nal_unit_type as u64);
            push_u64(output, slice.frame_num);
            push_u64(output, slice.field_pic_flag as u64);
            push_u64(output, slice.bottom_field_flag as u64);
            push_u64(output, slice.idr_pic_id);
            push_u64(output, slice.pic_order_cnt_type);
            push_u64(output, slice.pic_order_cnt_lsb);
            push_i64(output, slice.delta_pic_order_cnt_bottom);
        }
    }
}

fn push_u8(output: &mut Vec<u8>, value: u8) {
    output.push(value);
}

fn push_u32(output: &mut Vec<u8>, value: u32) {
    output.extend_from_slice(&value.to_le_bytes());
}

fn push_u64(output: &mut Vec<u8>, value: u64) {
    output.extend_from_slice(&value.to_le_bytes());
}

fn push_i64(output: &mut Vec<u8>, value: i64) {
    output.extend_from_slice(&value.to_le_bytes());
}

#[rustler::nif]
fn h264_slice_prefix_native<'a>(env: Env<'a>, payload: Binary<'a>) -> NifResult<Term<'a>> {
    let mut reader = BitReader::new(payload.as_slice());
    let Some((first_mb_in_slice, slice_type, pic_parameter_set_id)) =
        parse_h264_prefix(&mut reader)
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        first_mb_in_slice,
        slice_type,
        pic_parameter_set_id,
        reader.bit_pos() as u64,
    )
        .encode(env))
}

#[rustler::nif]
fn h265_slice_prefix_native<'a>(
    env: Env<'a>,
    payload: Binary<'a>,
    nal_unit_type: u64,
) -> NifResult<Term<'a>> {
    let mut reader = BitReader::new(payload.as_slice());
    let Some((first_slice_segment_in_pic_flag, no_output_of_prior_pics_flag, pic_parameter_set_id)) =
        parse_h265_prefix(&mut reader, nal_unit_type)
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        first_slice_segment_in_pic_flag,
        no_output_of_prior_pics_flag,
        pic_parameter_set_id,
        reader.bit_pos() as u64,
    )
        .encode(env))
}

#[rustler::nif]
fn h264_slice_header_native<'a>(
    env: Env<'a>,
    payload: Binary<'a>,
    nal_unit_type: u64,
    separate_colour_plane_flag: u64,
    log2_max_frame_num_minus4: u64,
    frame_mbs_only_flag: u64,
    pic_order_cnt_type: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
    bottom_field_pic_order_in_frame_present_flag: u64,
) -> NifResult<Term<'a>> {
    let mut reader = BitReader::new(payload.as_slice());
    let Some((first_mb_in_slice, slice_type, pic_parameter_set_id)) =
        parse_h264_prefix(&mut reader)
    else {
        return Ok(atoms::error().encode(env));
    };

    let Some((
        mask,
        colour_plane_id,
        frame_num,
        field_pic_flag,
        bottom_field_flag,
        idr_pic_id,
        pic_order_cnt_lsb,
        delta_pic_order_cnt_bottom,
    )) = parse_h264_tail(
        &mut reader,
        nal_unit_type,
        separate_colour_plane_flag,
        log2_max_frame_num_minus4,
        frame_mbs_only_flag,
        pic_order_cnt_type,
        log2_max_pic_order_cnt_lsb_minus4,
        bottom_field_pic_order_in_frame_present_flag,
    )
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        mask,
        (
            first_mb_in_slice,
            slice_type,
            pic_parameter_set_id,
            colour_plane_id,
        ),
        (
            frame_num,
            field_pic_flag,
            bottom_field_flag,
            idr_pic_id,
            pic_order_cnt_lsb,
            delta_pic_order_cnt_bottom,
        ),
    )
        .encode(env))
}

#[rustler::nif]
fn h264_slice_tail_native<'a>(
    env: Env<'a>,
    payload: Binary<'a>,
    prefix_bit_offset: u64,
    nal_unit_type: u64,
    separate_colour_plane_flag: u64,
    log2_max_frame_num_minus4: u64,
    frame_mbs_only_flag: u64,
    pic_order_cnt_type: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
    bottom_field_pic_order_in_frame_present_flag: u64,
) -> NifResult<Term<'a>> {
    let Some(mut reader) = BitReader::with_bit_pos(payload.as_slice(), prefix_bit_offset as usize)
    else {
        return Ok(atoms::error().encode(env));
    };

    let Some((
        mask,
        colour_plane_id,
        frame_num,
        field_pic_flag,
        bottom_field_flag,
        idr_pic_id,
        pic_order_cnt_lsb,
        delta_pic_order_cnt_bottom,
    )) = parse_h264_tail(
        &mut reader,
        nal_unit_type,
        separate_colour_plane_flag,
        log2_max_frame_num_minus4,
        frame_mbs_only_flag,
        pic_order_cnt_type,
        log2_max_pic_order_cnt_lsb_minus4,
        bottom_field_pic_order_in_frame_present_flag,
    )
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        mask,
        colour_plane_id,
        (
            frame_num,
            field_pic_flag,
            bottom_field_flag,
            idr_pic_id,
            pic_order_cnt_lsb,
            delta_pic_order_cnt_bottom,
        ),
    )
        .encode(env))
}

#[rustler::nif]
fn h265_slice_header_native<'a>(
    env: Env<'a>,
    payload: Binary<'a>,
    nal_unit_type: u64,
    dependent_slice_segments_enabled_flag: u64,
    segment_addr_length: u64,
    num_extra_slice_header_bits: u64,
    output_flag_present_flag: u64,
    separate_colour_plane_flag: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
) -> NifResult<Term<'a>> {
    let mut reader = BitReader::new(payload.as_slice());
    let Some((first_slice_segment_in_pic_flag, no_output_of_prior_pics_flag, pic_parameter_set_id)) =
        parse_h265_prefix(&mut reader, nal_unit_type)
    else {
        return Ok(atoms::error().encode(env));
    };

    let Some((
        dependent_slice_segment_flag,
        independent_fields_present,
        slice_type,
        pic_output_flag,
        pic_order_cnt_lsb,
    )) = parse_h265_tail(
        &mut reader,
        nal_unit_type,
        first_slice_segment_in_pic_flag as u64,
        dependent_slice_segments_enabled_flag,
        segment_addr_length,
        num_extra_slice_header_bits,
        output_flag_present_flag,
        separate_colour_plane_flag,
        log2_max_pic_order_cnt_lsb_minus4,
    )
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        (
            first_slice_segment_in_pic_flag,
            no_output_of_prior_pics_flag,
            pic_parameter_set_id,
            dependent_slice_segment_flag,
        ),
        (
            independent_fields_present,
            slice_type,
            pic_output_flag,
            pic_order_cnt_lsb,
        ),
    )
        .encode(env))
}

#[rustler::nif]
fn h265_slice_tail_native<'a>(
    env: Env<'a>,
    payload: Binary<'a>,
    prefix_bit_offset: u64,
    nal_unit_type: u64,
    first_slice_segment_in_pic_flag: u64,
    dependent_slice_segments_enabled_flag: u64,
    segment_addr_length: u64,
    num_extra_slice_header_bits: u64,
    output_flag_present_flag: u64,
    separate_colour_plane_flag: u64,
    log2_max_pic_order_cnt_lsb_minus4: u64,
) -> NifResult<Term<'a>> {
    let Some(mut reader) = BitReader::with_bit_pos(payload.as_slice(), prefix_bit_offset as usize)
    else {
        return Ok(atoms::error().encode(env));
    };

    let Some((
        dependent_slice_segment_flag,
        independent_fields_present,
        slice_type,
        pic_output_flag,
        pic_order_cnt_lsb,
    )) = parse_h265_tail(
        &mut reader,
        nal_unit_type,
        first_slice_segment_in_pic_flag,
        dependent_slice_segments_enabled_flag,
        segment_addr_length,
        num_extra_slice_header_bits,
        output_flag_present_flag,
        separate_colour_plane_flag,
        log2_max_pic_order_cnt_lsb_minus4,
    )
    else {
        return Ok(atoms::error().encode(env));
    };

    Ok((
        atoms::ok(),
        (dependent_slice_segment_flag, independent_fields_present),
        (slice_type, pic_output_flag, pic_order_cnt_lsb),
    )
        .encode(env))
}

#[rustler::nif]
fn h264_parser_new_native() -> ResourceArc<H264ParserResource> {
    ResourceArc::new(H264ParserResource {
        inner: Mutex::new(H264ParserCore::new()),
    })
}

#[rustler::nif]
fn h264_parser_parse_nalu_native<'a>(
    env: Env<'a>,
    parser: ResourceArc<H264ParserResource>,
    payload: Binary<'a>,
    pts: Option<i64>,
    dts: Option<i64>,
) -> NifResult<Term<'a>> {
    let Ok(mut parser) = parser.inner.lock() else {
        return Ok(atoms::error().encode(env));
    };

    let access_units = parser.parse_nalu(payload.as_slice(), pts, dts);
    Ok((atoms::ok(), encode_h264_access_units(env, access_units)).encode(env))
}

#[rustler::nif]
fn h264_parser_flush_native<'a>(
    env: Env<'a>,
    parser: ResourceArc<H264ParserResource>,
) -> NifResult<Term<'a>> {
    let Ok(mut parser) = parser.inner.lock() else {
        return Ok(atoms::error().encode(env));
    };

    let access_units = parser.flush();
    Ok((atoms::ok(), encode_h264_access_units(env, access_units)).encode(env))
}

rustler::init!("Elixir.SimpleMediaServer.Native.H26x");
