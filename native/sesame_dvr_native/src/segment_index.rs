use crate::license_guard;
use rustler::{Encoder, Env, NifResult, Term};
use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

const MICROS_PER_SECOND: f64 = 1_000_000.0;
const MICROS_PER_SECOND_I128: i128 = 1_000_000;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        ignore,
        layout,
        relative,
        unix,
        unix_ms,
        hour_key,
        duration,
        from,
        hls_fmp4_m4s,
        archive_fmp4,
        bad_filename
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
enum SegmentLayout {
    HlsFmp4M4s,
    ArchiveFmp4,
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct SegmentEntry {
    layout: SegmentLayout,
    relative: String,
    unix: i64,
    unix_ms: Option<i64>,
    hour_key: String,
}

#[derive(Clone, Copy, Debug)]
struct RangeEntry {
    unix: i64,
    duration: Option<f64>,
    exact_duration: bool,
}

#[derive(Clone, Copy, Debug)]
struct SegmentRange {
    from: i64,
    duration: f64,
}

#[derive(Clone, Debug)]
struct BoxInfo {
    box_type: [u8; 4],
    offset: u64,
    size: u64,
    header_size: u64,
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_segment_index_scan_hour<'a>(
    env: Env<'a>,
    camera_path: String,
    hour_key: String,
    hour_path: String,
) -> NifResult<Term<'a>> {
    if let Some(error) = segment_index_license_error(env) {
        return Ok(error);
    }

    let entries = scan_hour_entries(&camera_path, &hour_key, Path::new(&hour_path));
    ok_tuple(env, encode_entries(env, &entries)?)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_segment_index_entry_from_path<'a>(
    env: Env<'a>,
    camera_path: String,
    full_path: String,
) -> NifResult<Term<'a>> {
    if let Some(error) = segment_index_license_error(env) {
        return Ok(error);
    }

    match entry_from_path(Path::new(&camera_path), Path::new(&full_path)) {
        Some(entry) => ok_tuple(env, entry_term(env, &entry)?),
        None => Ok(atoms::ignore().encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_segment_index_core_entry_from_path<'a>(
    env: Env<'a>,
    camera_path: String,
    full_path: String,
) -> NifResult<Term<'a>> {
    match entry_from_path(Path::new(&camera_path), Path::new(&full_path)) {
        Some(entry) => ok_tuple(env, entry_term(env, &entry)?),
        None => Ok(atoms::ignore().encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_core_entry_from_relative<'a>(
    env: Env<'a>,
    relative: String,
) -> NifResult<Term<'a>> {
    match parse_relative_entry(&relative, None) {
        Some(entry) => ok_tuple(env, entry_term(env, &entry)?),
        None => Ok(atoms::ignore().encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_core_parse_segment_filename<'a>(
    env: Env<'a>,
    filename: String,
) -> NifResult<Term<'a>> {
    match parse_segment_filename(&filename) {
        Some(unix) => ok_tuple(env, unix.encode(env)),
        None => Ok((atoms::error(), atoms::bad_filename()).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_ranges_from_entries<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    if let Some(error) = segment_index_license_error(env) {
        return Ok(error);
    }

    ranges_from_entry_terms(env, entries, segment_duration, true)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_core_ranges_from_entries<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    ranges_from_entry_terms(env, entries, segment_duration, false)
}

fn ranges_from_entry_terms<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
    use_anchor_boundary: bool,
) -> NifResult<Term<'a>> {
    let decoded = entries
        .into_iter()
        .map(range_entry_from_term)
        .collect::<NifResult<Vec<_>>>()?;

    let mut ranges = ranges_from_entries(&decoded, segment_duration);

    if use_anchor_boundary {
        if let Err(error) = finalize_ranges_with_anchor(&mut ranges) {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    }

    ok_tuple(env, encode_ranges(env, &ranges)?)
}

fn segment_index_license_error<'a>(env: Env<'a>) -> Option<Term<'a>> {
    match license_guard::require_any(&["segment_index", "archive", "protected"]) {
        Ok(()) => None,
        Err(error) => Some((atoms::error(), license_guard::error_term(env, error)).encode(env)),
    }
}

fn finalize_ranges_with_anchor(
    ranges: &mut [SegmentRange],
) -> Result<(), license_guard::NativeLicenseError> {
    if ranges.is_empty() {
        return Ok(());
    }

    let range_from_unix = ranges.iter().map(|range| range.from).collect::<Vec<_>>();
    let range_end_unix_us = ranges
        .iter()
        .map(range_end_unix_us)
        .collect::<Result<Vec<_>, _>>()?;

    if let Some(durations_us) = license_guard::segment_index_finalize_range_durations_us(
        &range_from_unix,
        &range_end_unix_us,
    )? {
        if durations_us.len() != ranges.len() {
            return Err(license_guard::NativeLicenseError::Invalid(
                "segment_index_range_batch_size_mismatch".to_string(),
            ));
        }

        for (range, duration_us) in ranges.iter_mut().zip(durations_us.into_iter()) {
            range.duration = duration_us as f64 / MICROS_PER_SECOND;
        }
    }

    Ok(())
}

fn range_end_unix_us(range: &SegmentRange) -> Result<i64, license_guard::NativeLicenseError> {
    let duration_us = range.duration * MICROS_PER_SECOND;

    if !duration_us.is_finite() || duration_us < 0.0 {
        return Err(license_guard::NativeLicenseError::Invalid(
            "segment_index_range_duration_invalid".to_string(),
        ));
    }

    let start_us = i128::from(range.from)
        .checked_mul(MICROS_PER_SECOND_I128)
        .ok_or_else(|| {
            license_guard::NativeLicenseError::Invalid(
                "segment_index_range_start_overflow".to_string(),
            )
        })?;

    let end_us = start_us + duration_us.round() as i128;

    i64::try_from(end_us).map_err(|_| {
        license_guard::NativeLicenseError::Invalid("segment_index_range_end_overflow".to_string())
    })
}

fn ok_tuple<'a>(env: Env<'a>, value: Term<'a>) -> NifResult<Term<'a>> {
    Ok((atoms::ok(), value).encode(env))
}

fn scan_hour_entries(camera_path: &str, hour_key: &str, hour_path: &Path) -> Vec<SegmentEntry> {
    let Ok(read_dir) = fs::read_dir(hour_path) else {
        return Vec::new();
    };

    let mut filenames = read_dir
        .filter_map(|entry| {
            let entry = entry.ok()?;
            let filename = entry.file_name().into_string().ok()?;
            let full_path = hour_path.join(&filename);

            if fs::metadata(&full_path)
                .map(|metadata| metadata.is_file())
                .unwrap_or(false)
            {
                Some((filename, full_path))
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    filenames.sort_by(|left, right| left.0.cmp(&right.0));

    canonical_entries(
        filenames
            .into_iter()
            .filter_map(|(filename, full_path)| {
                let relative = format!("{}/{}", hour_key, filename);
                parse_relative_entry(&relative, Some(&full_path)).filter(|entry| {
                    archive_entry_valid(entry, Some(&full_path))
                        && hls_entry_inside_camera(camera_path, &relative)
                })
            })
            .collect(),
    )
}

fn entry_from_path(camera_path: &Path, full_path: &Path) -> Option<SegmentEntry> {
    let camera_path = absolute_path(camera_path);
    let full_path = absolute_path(full_path);

    if !fs::metadata(&full_path)
        .map(|metadata| metadata.is_file())
        .unwrap_or(false)
    {
        return None;
    }

    let relative = full_path.strip_prefix(&camera_path).ok()?;
    let relative = relative.to_string_lossy().replace('\\', "/");

    parse_relative_entry(&relative, Some(&full_path))
        .filter(|entry| archive_entry_valid(entry, Some(&full_path)))
}

fn absolute_path(path: &Path) -> PathBuf {
    if path.is_absolute() {
        path.to_path_buf()
    } else {
        std::env::current_dir()
            .unwrap_or_else(|_| PathBuf::from("."))
            .join(path)
    }
}

fn hls_entry_inside_camera(_camera_path: &str, _relative: &str) -> bool {
    true
}

fn parse_relative_entry(relative: &str, full_path: Option<&Path>) -> Option<SegmentEntry> {
    let parts = relative.split('/').collect::<Vec<_>>();

    match parts.as_slice() {
        [day_name, hour_name, filename] => {
            hls_fmp4_m4s_entry(relative, day_name, hour_name, filename)
        }
        [year, month, day, hour_name, filename] => {
            archive_fmp4_entry(relative, year, month, day, hour_name, filename, full_path)
        }
        _ => None,
    }
}

fn hls_fmp4_m4s_entry(
    relative: &str,
    day_name: &str,
    hour_name: &str,
    filename: &str,
) -> Option<SegmentEntry> {
    if !hls_day_dir(day_name) || !hour_dir(hour_name) || !filename_lower_ends_with(filename, ".m4s")
    {
        return None;
    }

    let unix = parse_compact_segment_filename(filename)?;

    Some(SegmentEntry {
        layout: SegmentLayout::HlsFmp4M4s,
        relative: relative.to_string(),
        unix,
        unix_ms: None,
        hour_key: format!("{}/{}", day_name, hour_name),
    })
}

fn archive_fmp4_entry(
    relative: &str,
    year: &str,
    month: &str,
    day: &str,
    hour_name: &str,
    filename: &str,
    _full_path: Option<&Path>,
) -> Option<SegmentEntry> {
    if !year_dir(year) || !month_day_dir(month) || !month_day_dir(day) || !hour_dir(hour_name) {
        return None;
    }

    let year_num = parse_i32_exact(year)?;
    let month_num = parse_i32_exact(month)?;
    let day_num = parse_i32_exact(day)?;

    if !valid_date(year_num, month_num, day_num) {
        return None;
    }

    let unix_ms = archive_fmp4_unix_ms(filename)?;
    let entry = SegmentEntry {
        layout: SegmentLayout::ArchiveFmp4,
        relative: relative.to_string(),
        unix: unix_ms / 1_000,
        unix_ms: Some(unix_ms),
        hour_key: format!("{}/{}/{}/{}", year, month, day, hour_name),
    };

    Some(entry)
}

fn archive_entry_valid(entry: &SegmentEntry, full_path: Option<&Path>) -> bool {
    match entry.layout {
        SegmentLayout::ArchiveFmp4 => full_path.map(validate_archive_mp4).unwrap_or(false),
        SegmentLayout::HlsFmp4M4s => true,
    }
}

fn hls_day_dir(value: &str) -> bool {
    let bytes = value.as_bytes();
    bytes.len() == 10
        && bytes[4] == b'-'
        && bytes[7] == b'-'
        && bytes[..4].iter().all(u8::is_ascii_digit)
        && bytes[5..7].iter().all(u8::is_ascii_digit)
        && bytes[8..10].iter().all(u8::is_ascii_digit)
}

fn hour_dir(value: &str) -> bool {
    value.len() == 2 && value.as_bytes().iter().all(u8::is_ascii_digit)
}

fn year_dir(value: &str) -> bool {
    value.len() == 4 && value.as_bytes().iter().all(u8::is_ascii_digit)
}

fn month_day_dir(value: &str) -> bool {
    value.len() == 2 && value.as_bytes().iter().all(u8::is_ascii_digit)
}

fn filename_lower_ends_with(filename: &str, suffix: &str) -> bool {
    filename.to_ascii_lowercase().ends_with(suffix)
}

fn parse_segment_filename(filename: &str) -> Option<i64> {
    archive_fmp4_unix_ms(filename)
        .map(|unix_ms| unix_ms / 1_000)
        .or_else(|| parse_compact_segment_filename(filename))
}

fn parse_compact_segment_filename(filename: &str) -> Option<i64> {
    let lower = filename.to_ascii_lowercase();
    if !lower.ends_with(".m4s") || filename.len() < 19 {
        return None;
    }

    let start = filename.len() - 19;
    let candidate = &filename[start..];
    let bytes = candidate.as_bytes();

    if bytes[8] != b'_'
        || !bytes[0..8].iter().all(u8::is_ascii_digit)
        || !bytes[9..15].iter().all(u8::is_ascii_digit)
    {
        return None;
    }

    let year = parse_i32_exact(&candidate[0..4])?;
    let month = parse_i32_exact(&candidate[4..6])?;
    let day = parse_i32_exact(&candidate[6..8])?;
    let hour = parse_i32_exact(&candidate[9..11])?;
    let minute = parse_i32_exact(&candidate[11..13])?;
    let second = parse_i32_exact(&candidate[13..15])?;

    local_datetime_to_unix(year, month, day, hour, minute, second)
}

fn local_datetime_to_unix(
    year: i32,
    month: i32,
    day: i32,
    hour: i32,
    minute: i32,
    second: i32,
) -> Option<i64> {
    if !valid_date(year, month, day)
        || !(0..=23).contains(&hour)
        || !(0..=59).contains(&minute)
        || !(0..=59).contains(&second)
    {
        return None;
    }

    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    tm.tm_year = year - 1900;
    tm.tm_mon = month - 1;
    tm.tm_mday = day;
    tm.tm_hour = hour;
    tm.tm_min = minute;
    tm.tm_sec = second;
    tm.tm_isdst = -1;

    let timestamp = unsafe { libc::mktime(&mut tm) };
    if timestamp < 0 {
        None
    } else {
        Some(timestamp as i64)
    }
}

fn archive_fmp4_unix_ms(filename: &str) -> Option<i64> {
    let lower = filename.to_ascii_lowercase();
    let value = lower.strip_suffix(".fmp4")?;
    if value.is_empty() || !value.as_bytes().iter().all(u8::is_ascii_digit) {
        return None;
    }

    value.parse::<i64>().ok().filter(|value| *value >= 0)
}

fn parse_i32_exact(value: &str) -> Option<i32> {
    value.parse::<i32>().ok()
}

fn valid_date(year: i32, month: i32, day: i32) -> bool {
    if month < 1 || month > 12 || day < 1 {
        return false;
    }

    day <= days_in_month(year, month)
}

fn days_in_month(year: i32, month: i32) -> i32 {
    match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if leap_year(year) => 29,
        2 => 28,
        _ => 0,
    }
}

fn leap_year(year: i32) -> bool {
    (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

fn validate_archive_mp4(path: &Path) -> bool {
    let Ok(mut file) = File::open(path) else {
        return false;
    };

    let Ok(metadata) = file.metadata() else {
        return false;
    };

    let size = metadata.len();
    if size == 0 {
        return false;
    }

    let Ok(boxes) = read_boxes(&mut file, 0, size) else {
        return false;
    };

    let Some(moov) = boxes.iter().find(|box_info| &box_info.box_type == b"moov") else {
        return false;
    };

    let moov_end = moov.offset + moov.size;
    if moov_end >= size {
        return false;
    }

    let media_boxes = boxes
        .iter()
        .filter(|box_info| box_info.offset >= moov_end)
        .collect::<Vec<_>>();

    let has_moof = media_boxes
        .iter()
        .any(|box_info| &box_info.box_type == b"moof");

    let has_mdat_payload = media_boxes
        .iter()
        .any(|box_info| &box_info.box_type == b"mdat" && box_info.size > box_info.header_size);

    has_moof && has_mdat_payload
}

fn read_boxes(
    file: &mut File,
    mut offset: u64,
    mut remaining: u64,
) -> std::io::Result<Vec<BoxInfo>> {
    let mut boxes = Vec::new();

    while remaining > 0 {
        if remaining < 8 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                "truncated box",
            ));
        }

        let box_info = read_box(file, offset, remaining)?;
        remaining -= box_info.size;
        offset += box_info.size;
        boxes.push(box_info);
    }

    Ok(boxes)
}

fn read_box(file: &mut File, offset: u64, remaining: u64) -> std::io::Result<BoxInfo> {
    let header = read_exact_at(file, offset, 8)?;
    let size32 = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as u64;
    let box_type = [header[4], header[5], header[6], header[7]];

    let (size, header_size) = match size32 {
        0 => (remaining, 8),
        1 => {
            if remaining < 16 {
                return Err(std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    "truncated large box",
                ));
            }

            let large_header = read_exact_at(file, offset, 16)?;
            let large_size = u64::from_be_bytes([
                large_header[8],
                large_header[9],
                large_header[10],
                large_header[11],
                large_header[12],
                large_header[13],
                large_header[14],
                large_header[15],
            ]);
            (large_size, 16)
        }
        value => (value, 8),
    };

    if size < header_size || size > remaining {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "invalid box size",
        ));
    }

    Ok(BoxInfo {
        box_type,
        offset,
        size,
        header_size,
    })
}

fn read_exact_at(file: &mut File, offset: u64, size: usize) -> std::io::Result<Vec<u8>> {
    let mut buffer = vec![0; size];
    file.seek(SeekFrom::Start(offset))?;
    file.read_exact(&mut buffer)?;
    Ok(buffer)
}

fn canonical_entries(entries: Vec<SegmentEntry>) -> Vec<SegmentEntry> {
    let mut by_unix = BTreeMap::<i64, SegmentEntry>::new();

    for entry in entries {
        by_unix
            .entry(entry.unix)
            .and_modify(|existing| {
                if entry_priority(&entry) > entry_priority(existing) {
                    *existing = entry.clone();
                }
            })
            .or_insert(entry);
    }

    let mut entries = by_unix.into_values().collect::<Vec<_>>();
    entries.sort_by(compare_entries);
    entries
}

fn compare_entries(left: &SegmentEntry, right: &SegmentEntry) -> Ordering {
    left.unix
        .cmp(&right.unix)
        .then_with(|| left.relative.cmp(&right.relative))
}

fn entry_priority(entry: &SegmentEntry) -> i32 {
    match entry.layout {
        SegmentLayout::ArchiveFmp4 => 2,
        SegmentLayout::HlsFmp4M4s => 1,
    }
}

fn ranges_from_entries(entries: &[RangeEntry], segment_duration: f64) -> Vec<SegmentRange> {
    if entries.is_empty() {
        return Vec::new();
    }

    let durations = inferred_durations(entries, segment_duration);
    let mut ranges = Vec::<SegmentRange>::new();
    let mut current_start: Option<i64> = None;
    let mut current_end: Option<f64> = None;

    for (entry, duration) in entries.iter().zip(durations.into_iter()) {
        let entry_start = entry.unix as f64;
        let entry_end = entry_start + duration;

        match (current_start, current_end) {
            (None, _) => {
                current_start = Some(entry.unix);
                current_end = Some(entry_end);
            }
            (Some(start), Some(end))
                if continuous(end, entry_start, duration, segment_duration) =>
            {
                current_start = Some(start);
                current_end = Some(end.max(entry_end));
            }
            (Some(start), Some(end)) => {
                ranges.push(SegmentRange {
                    from: start,
                    duration: end - start as f64,
                });
                current_start = Some(entry.unix);
                current_end = Some(entry_end);
            }
            _ => {}
        }
    }

    if let (Some(start), Some(end)) = (current_start, current_end) {
        ranges.push(SegmentRange {
            from: start,
            duration: end - start as f64,
        });
    }

    ranges
}

fn inferred_durations(entries: &[RangeEntry], segment_duration: f64) -> Vec<f64> {
    let expected = expected_duration(entries, segment_duration);

    entries
        .iter()
        .enumerate()
        .map(|(index, entry)| {
            if entry.exact_duration {
                return entry.duration.unwrap_or(expected);
            }

            if let Some(next_entry) = entries.get(index + 1) {
                let delta = next_entry.unix - entry.unix;
                if normal_delta(delta as f64, expected) {
                    return delta as f64;
                }
            }

            entry.duration.unwrap_or(expected)
        })
        .collect()
}

fn expected_duration(entries: &[RangeEntry], segment_duration: f64) -> f64 {
    let fallback = segment_duration.max(1.0);
    let max_candidate = (fallback * 6.0).max(30.0);

    let mut candidates = entries
        .windows(2)
        .filter_map(|window| {
            let delta = window[1].unix - window[0].unix;
            if delta > 0 && (delta as f64) <= max_candidate {
                Some(delta)
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    candidates.sort_unstable();

    match candidates.len() {
        0 | 1 => fallback,
        len => fallback.max(candidates[(len - 1) / 4] as f64),
    }
}

fn normal_delta(delta: f64, expected_duration: f64) -> bool {
    delta > 0.0 && delta <= expected_duration * 1.5
}

fn continuous(
    current_end: f64,
    next_start: f64,
    next_duration: f64,
    segment_duration: f64,
) -> bool {
    let allowed_gap = (next_duration.max(segment_duration) * 0.5).max(2.0);
    next_start - current_end <= allowed_gap
}

fn range_entry_from_term(term: Term) -> NifResult<RangeEntry> {
    let unix_term = term.map_get(atoms::unix())?;
    let unix = unix_term.decode::<i64>()?;
    let duration_term = term.map_get(atoms::duration()).ok();
    let duration = optional_number(duration_term);
    let exact_duration = optional_exact_float(duration_term)
        .map(|value| value > 0.0)
        .unwrap_or(false);

    Ok(RangeEntry {
        unix,
        duration,
        exact_duration,
    })
}

fn optional_exact_float(term: Option<Term>) -> Option<f64> {
    term.and_then(|term| {
        if term.decode::<i64>().is_ok() {
            None
        } else {
            term.decode::<f64>().ok()
        }
    })
}

fn optional_number(term: Option<Term>) -> Option<f64> {
    term.and_then(|term| {
        term.decode::<f64>()
            .ok()
            .or_else(|| term.decode::<i64>().ok().map(|value| value as f64))
    })
    .filter(|value| *value > 0.0)
}

fn encode_entries<'a>(env: Env<'a>, entries: &[SegmentEntry]) -> NifResult<Term<'a>> {
    entries
        .iter()
        .map(|entry| entry_term(env, entry))
        .collect::<NifResult<Vec<_>>>()
        .map(|entries| entries.encode(env))
}

fn entry_term<'a>(env: Env<'a>, entry: &SegmentEntry) -> NifResult<Term<'a>> {
    let layout = match entry.layout {
        SegmentLayout::HlsFmp4M4s => atoms::hls_fmp4_m4s(),
        SegmentLayout::ArchiveFmp4 => atoms::archive_fmp4(),
    };

    let mut term = Term::map_new(env)
        .map_put(atoms::layout(), layout)?
        .map_put(atoms::relative(), entry.relative.clone())?
        .map_put(atoms::unix(), entry.unix)?
        .map_put(atoms::hour_key(), entry.hour_key.clone())?;

    if let Some(unix_ms) = entry.unix_ms {
        term = term.map_put(atoms::unix_ms(), unix_ms)?;
    }

    Ok(term)
}

fn encode_ranges<'a>(env: Env<'a>, ranges: &[SegmentRange]) -> NifResult<Term<'a>> {
    ranges
        .iter()
        .map(|range| range_term(env, range))
        .collect::<NifResult<Vec<_>>>()
        .map(|ranges| ranges.encode(env))
}

fn range_term<'a>(env: Env<'a>, range: &SegmentRange) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env).map_put(atoms::from(), range.from)?;

    if range.duration.fract() == 0.0 {
        term = term.map_put(atoms::duration(), range.duration as i64)?;
    } else {
        term = term.map_put(atoms::duration(), range.duration)?;
    }

    Ok(term)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_compact_m4s_suffix() {
        assert!(parse_compact_segment_filename("20260504_120102.m4s").is_some());
        assert!(parse_compact_segment_filename("prefix-20260504_120102.m4s").is_some());
        assert_eq!(parse_compact_segment_filename("20260504_250102.m4s"), None);
    }

    #[test]
    fn parses_segment_filename_variants() {
        assert_eq!(
            parse_segment_filename("1777896062123.fmp4"),
            Some(1_777_896_062)
        );
        assert!(parse_segment_filename("20260504_120102.m4s").is_some());
        assert_eq!(parse_segment_filename("bad.txt"), None);
    }

    #[test]
    fn parses_relative_entries_without_file_io() {
        let hls = parse_relative_entry("2026-05-04/12/20260504_120102.m4s", None).unwrap();
        assert_eq!(hls.layout, SegmentLayout::HlsFmp4M4s);
        assert_eq!(hls.relative, "2026-05-04/12/20260504_120102.m4s");
        assert_eq!(hls.hour_key, "2026-05-04/12");

        let archive = parse_relative_entry("2026/05/04/12/1777896062123.fmp4", None).unwrap();
        assert_eq!(archive.layout, SegmentLayout::ArchiveFmp4);
        assert_eq!(archive.relative, "2026/05/04/12/1777896062123.fmp4");
        assert_eq!(archive.unix, 1_777_896_062);
        assert_eq!(archive.unix_ms, Some(1_777_896_062_123));
        assert_eq!(archive.hour_key, "2026/05/04/12");
    }

    #[test]
    fn builds_ranges_like_elixir_builder_for_long_gop() {
        let entries = [0, 10, 20, 30]
            .into_iter()
            .map(|unix| RangeEntry {
                unix,
                duration: None,
                exact_duration: false,
            })
            .collect::<Vec<_>>();

        let ranges = ranges_from_entries(&entries, 4.0);
        assert_eq!(ranges.len(), 1);
        assert_eq!(ranges[0].from, 0);
        assert_eq!(ranges[0].duration, 40.0);
    }

    #[test]
    fn re_infers_integer_fallback_durations() {
        let entries = [0, 10, 20, 30]
            .into_iter()
            .map(|unix| RangeEntry {
                unix,
                duration: Some(4.0),
                exact_duration: false,
            })
            .collect::<Vec<_>>();

        let ranges = ranges_from_entries(&entries, 4.0);
        assert_eq!(ranges.len(), 1);
        assert_eq!(ranges[0].from, 0);
        assert_eq!(ranges[0].duration, 34.0);
    }

    #[test]
    fn keeps_exact_float_durations() {
        let entries = [
            RangeEntry {
                unix: 0,
                duration: Some(3.5),
                exact_duration: true,
            },
            RangeEntry {
                unix: 4,
                duration: Some(4.25),
                exact_duration: true,
            },
        ];

        let ranges = ranges_from_entries(&entries, 4.0);
        assert_eq!(ranges.len(), 1);
        assert_eq!(ranges[0].from, 0);
        assert_eq!(ranges[0].duration, 8.25);
    }

    #[test]
    fn keeps_real_gaps_when_cadence_matches_config() {
        let entries = [0, 4, 8, 20, 24, 28]
            .into_iter()
            .map(|unix| RangeEntry {
                unix,
                duration: None,
                exact_duration: false,
            })
            .collect::<Vec<_>>();

        let ranges = ranges_from_entries(&entries, 4.0);
        assert_eq!(ranges.len(), 2);
        assert_eq!(ranges[0].from, 0);
        assert_eq!(ranges[0].duration, 12.0);
        assert_eq!(ranges[1].from, 20);
        assert_eq!(ranges[1].duration, 12.0);
    }
}
