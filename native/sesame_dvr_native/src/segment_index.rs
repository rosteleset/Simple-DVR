use crate::license_guard;
use rustler::{Atom, Encoder, Env, NifResult, ResourceArc, Term};
use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

const MICROS_PER_SECOND: f64 = 1_000_000.0;
const MICROS_PER_SECOND_I128: i128 = 1_000_000;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        ignore,
        unsupported,
        layout,
        relative,
        unix,
        unix_ms,
        hour_key,
        duration,
        duration_exact,
        init_id,
        flags,
        from,
        to,
        init,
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

#[derive(Clone, Debug, PartialEq)]
struct SegmentEntry {
    layout: SegmentLayout,
    relative: String,
    unix: i64,
    unix_ms: Option<i64>,
    hour_key: String,
    duration: Option<f64>,
    exact_duration: bool,
    init_id: Option<u32>,
    flags: u32,
}

#[derive(Clone, Debug, PartialEq)]
struct CompactSegmentEntry {
    layout: SegmentLayout,
    relative_id: u32,
    unix: i64,
    unix_ms: Option<i64>,
    hour_key: String,
    duration: Option<f64>,
    exact_duration: bool,
    init_id: Option<u32>,
    flags: u32,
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
struct InitRange {
    from: i64,
    to: Option<i64>,
    init: String,
}

#[derive(Clone, Debug)]
struct NativePlaylistEntry {
    segment_uri: String,
    init_uri: String,
    unix: i64,
    duration: f64,
    discontinuity: bool,
}

struct SegmentIndexResource {
    state: Mutex<SegmentIndexResourceState>,
}

#[derive(Clone, Debug)]
struct SegmentIndexResourceState {
    camera_name: String,
    dvr_root: String,
    camera_path: String,
    segment_duration: f64,
    entries: Vec<CompactSegmentEntry>,
    relative_paths: Vec<String>,
    relative_path_ids: BTreeMap<String, u32>,
    ranges: Vec<SegmentRange>,
}

impl SegmentIndexResourceState {
    fn new(
        camera_name: String,
        dvr_root: String,
        segment_duration: f64,
        entries: Vec<SegmentEntry>,
    ) -> Self {
        let camera_path = Path::new(&dvr_root)
            .join(&camera_name)
            .to_string_lossy()
            .replace('\\', "/");
        let mut state = Self {
            camera_name,
            dvr_root,
            camera_path,
            segment_duration: segment_duration.max(1.0),
            entries: Vec::new(),
            relative_paths: Vec::new(),
            relative_path_ids: BTreeMap::new(),
            ranges: Vec::new(),
        };

        state.push_entries(entries);
        rebuild_resource_state(&mut state);
        state
    }

    fn push_entries(&mut self, entries: Vec<SegmentEntry>) {
        for entry in entries {
            self.push_entry(entry);
        }
    }

    fn push_entry(&mut self, entry: SegmentEntry) {
        let relative_id = self.intern_relative(entry.relative);

        self.entries.push(CompactSegmentEntry {
            layout: entry.layout,
            relative_id,
            unix: entry.unix,
            unix_ms: entry.unix_ms,
            hour_key: entry.hour_key,
            duration: entry.duration,
            exact_duration: entry.exact_duration,
            init_id: entry.init_id,
            flags: entry.flags,
        });
    }

    fn intern_relative(&mut self, relative: String) -> u32 {
        if let Some(id) = self.relative_path_ids.get(&relative).copied() {
            return id;
        }

        let id = u32::try_from(self.relative_paths.len()).unwrap_or(u32::MAX);
        self.relative_paths.push(relative.clone());
        self.relative_path_ids.insert(relative, id);
        id
    }

    fn segment_entry(&self, entry: &CompactSegmentEntry) -> Option<SegmentEntry> {
        let relative = self.relative_paths.get(entry.relative_id as usize)?.clone();

        Some(SegmentEntry {
            layout: entry.layout.clone(),
            relative,
            unix: entry.unix,
            unix_ms: entry.unix_ms,
            hour_key: entry.hour_key.clone(),
            duration: entry.duration,
            exact_duration: entry.exact_duration,
            init_id: entry.init_id,
            flags: entry.flags,
        })
    }

    fn segment_entries<'a>(
        &'a self,
        entries: impl IntoIterator<Item = &'a CompactSegmentEntry>,
    ) -> Vec<SegmentEntry> {
        entries
            .into_iter()
            .filter_map(|entry| self.segment_entry(entry))
            .collect()
    }
}

fn resource_from_state(state: SegmentIndexResourceState) -> ResourceArc<SegmentIndexResource> {
    ResourceArc::new(SegmentIndexResource {
        state: Mutex::new(state),
    })
}

#[derive(Clone, Debug)]
struct BoxInfo {
    box_type: [u8; 4],
    offset: u64,
    size: u64,
    header_size: u64,
}

pub fn register_resources(env: Env) {
    let _ = rustler::resource!(SegmentIndexResource, env);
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

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_infer_entry_durations<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    if let Some(error) = segment_index_license_error(env) {
        return Ok(error);
    }

    inferred_entry_durations_term(env, entries, segment_duration, true)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_core_infer_entry_durations<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    inferred_entry_durations_term(env, entries, segment_duration, false)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_new<'a>(
    env: Env<'a>,
    camera_name: String,
    dvr_root: String,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    let resource = resource_from_state(SegmentIndexResourceState::new(
        camera_name,
        dvr_root,
        segment_duration,
        Vec::new(),
    ));

    ok_tuple(env, resource.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_from_entries<'a>(
    env: Env<'a>,
    camera_name: String,
    dvr_root: String,
    segment_duration: f64,
    entries: Vec<Term<'a>>,
) -> NifResult<Term<'a>> {
    let entries = entries
        .into_iter()
        .map(segment_entry_from_term)
        .collect::<NifResult<Vec<_>>>()?;
    let resource = resource_from_state(SegmentIndexResourceState::new(
        camera_name,
        dvr_root,
        segment_duration,
        entries,
    ));

    ok_tuple(env, resource.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_apply_relative_paths<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    relative_paths: Vec<String>,
) -> NifResult<Term<'a>> {
    let mut state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };
    let parsed = relative_paths
        .iter()
        .filter_map(|relative| parse_relative_entry(relative, None))
        .collect::<Vec<_>>();
    let applied = parsed.len();

    state.push_entries(parsed);
    rebuild_resource_state(&mut state);

    ok_tuple(env, applied.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_apply_entries<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    entries: Vec<Term<'a>>,
) -> NifResult<Term<'a>> {
    let entries = entries
        .into_iter()
        .map(segment_entry_from_term)
        .collect::<NifResult<Vec<_>>>()?;
    let applied = entries.len();
    let replacement_unix = entries.iter().map(|entry| entry.unix).collect::<Vec<_>>();

    let mut state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    state
        .entries
        .retain(|entry| !replacement_unix.contains(&entry.unix));
    state.push_entries(entries);
    rebuild_resource_state(&mut state);

    ok_tuple(env, applied.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_replace_hour<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    hour_key: String,
    relative_paths: Vec<String>,
) -> NifResult<Term<'a>> {
    let mut state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };
    let replacements = relative_paths
        .iter()
        .filter_map(|relative| parse_relative_entry(relative, None))
        .filter(|entry| entry.hour_key == hour_key)
        .collect::<Vec<_>>();
    let applied = replacements.len();

    state.entries.retain(|entry| entry.hour_key != hour_key);
    state.push_entries(replacements);
    rebuild_resource_state(&mut state);

    ok_tuple(env, applied.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_replace_hour_entries<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    hour_key: String,
    entries: Vec<Term<'a>>,
) -> NifResult<Term<'a>> {
    let replacements = entries
        .into_iter()
        .map(segment_entry_from_term)
        .collect::<NifResult<Vec<_>>>()?
        .into_iter()
        .filter(|entry| entry.hour_key == hour_key)
        .collect::<Vec<_>>();
    let applied = replacements.len();

    let mut state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    state.entries.retain(|entry| entry.hour_key != hour_key);
    state.push_entries(replacements);
    rebuild_resource_state(&mut state);

    ok_tuple(env, applied.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_live_entries<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    window: usize,
) -> NifResult<Term<'a>> {
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };
    let start = state.entries.len().saturating_sub(window);
    let entries = state.segment_entries(state.entries[start..].iter());
    let entries = encode_entries(env, &entries)?;

    Ok(Term::map_new(env)
        .map_put("entries", entries)?
        .map_put("totalCount", state.entries.len())?)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_live_playlist<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    camera_name: String,
    init_ranges: Vec<Term<'a>>,
    window: usize,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_hls_playlist_if_loaded() {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    let init_ranges = decode_init_ranges(init_ranges)?;
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    let start = state.entries.len().saturating_sub(window);
    let selected = &state.entries[start..];
    let media_sequence = (state.entries.len() - selected.len()) as i64;

    match build_resource_playlist(
        &state,
        selected,
        &camera_name,
        &init_ranges,
        "live",
        segment_duration,
        media_sequence,
    ) {
        Ok(playlist) => ok_tuple(env, playlist.encode(env)),
        Err(ResourcePlaylistError::Unsupported) => Ok(atoms::unsupported().encode(env)),
        Err(ResourcePlaylistError::License(error)) => {
            Ok((atoms::error(), license_guard::error_term(env, error)).encode(env))
        }
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_entries_in_range<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    from_unix: i64,
    to_unix: i64,
) -> NifResult<Term<'a>> {
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };
    let start = lower_bound_entries(&state.entries, from_unix);
    let end = upper_bound_entries(&state.entries, to_unix);
    let entries = state.segment_entries(state.entries[start..end].iter());

    ok_tuple(env, encode_entries(env, &entries)?)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_archive_playlist<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
    camera_name: String,
    init_ranges: Vec<Term<'a>>,
    from_unix: i64,
    to_unix: i64,
    segment_duration: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_hls_playlist_if_loaded() {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    let init_ranges = decode_init_ranges(init_ranges)?;
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    let start = lower_bound_entries(&state.entries, from_unix);
    let end = upper_bound_entries(&state.entries, to_unix);

    match build_resource_playlist(
        &state,
        &state.entries[start..end],
        &camera_name,
        &init_ranges,
        "vod",
        segment_duration,
        0,
    ) {
        Ok(playlist) => ok_tuple(env, playlist.encode(env)),
        Err(ResourcePlaylistError::Unsupported) => Ok(atoms::unsupported().encode(env)),
        Err(ResourcePlaylistError::License(error)) => {
            Ok((atoms::error(), license_guard::error_term(env, error)).encode(env))
        }
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_ranges<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
) -> NifResult<Term<'a>> {
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    ok_tuple(env, encode_ranges(env, &state.ranges)?)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_latest<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
) -> NifResult<Term<'a>> {
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };

    match state
        .entries
        .last()
        .and_then(|entry| state.segment_entry(entry))
    {
        Some(entry) => ok_tuple(env, entry_term(env, &entry)?),
        None => ok_tuple(env, Option::<String>::None.encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_segment_index_resource_snapshot<'a>(
    env: Env<'a>,
    resource: ResourceArc<SegmentIndexResource>,
) -> NifResult<Term<'a>> {
    let state = match resource.state.lock() {
        Ok(state) => state,
        Err(_) => return Ok((atoms::error(), "segment_index_resource_lock_poisoned").encode(env)),
    };
    let latest = match state
        .entries
        .last()
        .and_then(|entry| state.segment_entry(entry))
    {
        Some(entry) => entry_term(env, &entry)?,
        None => Option::<String>::None.encode(env),
    };
    let entries = state.segment_entries(state.entries.iter());

    Ok(Term::map_new(env)
        .map_put("cameraName", state.camera_name.clone())?
        .map_put("dvrRoot", state.dvr_root.clone())?
        .map_put("cameraPath", state.camera_path.clone())?
        .map_put("segmentDuration", state.segment_duration)?
        .map_put("totalCount", state.entries.len())?
        .map_put("relativePathCount", state.relative_paths.len())?
        .map_put("entries", encode_entries(env, &entries)?)?
        .map_put("ranges", encode_ranges(env, &state.ranges)?)?
        .map_put("latestEntry", latest)?)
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

    let mut ranges = if use_anchor_boundary {
        match ranges_from_entries_with_anchor(&decoded, segment_duration) {
            Ok(ranges) => ranges,
            Err(error) => {
                return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env))
            }
        }
    } else {
        ranges_from_entries(&decoded, segment_duration)
    };

    if use_anchor_boundary {
        if let Err(error) = finalize_ranges_with_anchor(&mut ranges) {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    }

    ok_tuple(env, encode_ranges(env, &ranges)?)
}

fn inferred_entry_durations_term<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    segment_duration: f64,
    use_anchor_boundary: bool,
) -> NifResult<Term<'a>> {
    let decoded = entries
        .into_iter()
        .map(range_entry_from_term)
        .collect::<NifResult<Vec<_>>>()?;

    let durations = if use_anchor_boundary {
        match normalize_entry_durations_with_anchor(&decoded, segment_duration) {
            Ok(Some(durations)) => durations,
            Ok(None) => inferred_durations(&decoded, segment_duration),
            Err(error) => {
                return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env))
            }
        }
    } else {
        inferred_durations(&decoded, segment_duration)
    };

    ok_tuple(env, durations.encode(env))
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

enum ResourcePlaylistError {
    Unsupported,
    License(license_guard::NativeLicenseError),
}

fn build_resource_playlist(
    state: &SegmentIndexResourceState,
    entries: &[CompactSegmentEntry],
    camera_name: &str,
    init_ranges: &[InitRange],
    mode: &str,
    segment_duration: f64,
    media_sequence: i64,
) -> Result<String, ResourcePlaylistError> {
    if entries
        .iter()
        .any(|entry| entry.layout != SegmentLayout::HlsFmp4M4s)
    {
        return Err(ResourcePlaylistError::Unsupported);
    }

    let range_entries = entries
        .iter()
        .map(|entry| RangeEntry {
            unix: entry.unix,
            duration: entry.duration,
            exact_duration: entry.exact_duration,
        })
        .collect::<Vec<_>>();

    let durations = normalize_entry_durations_with_anchor(&range_entries, segment_duration)
        .map_err(ResourcePlaylistError::License)?
        .unwrap_or_else(|| inferred_durations(&range_entries, segment_duration));

    let playlist_entries = entries
        .iter()
        .zip(durations.iter().copied())
        .map(|(entry, duration)| {
            let relative = state
                .relative_paths
                .get(entry.relative_id as usize)
                .ok_or(ResourcePlaylistError::Unsupported)?;

            Ok(NativePlaylistEntry {
                segment_uri: format!("/dvr/{camera_name}/{relative}"),
                init_uri: format!(
                    "/dvr/{camera_name}/{}",
                    init_file_for_unix(init_ranges, entry.unix)
                ),
                unix: entry.unix,
                duration: duration_value(duration, segment_duration),
                discontinuity: false,
            })
        })
        .collect::<Result<Vec<_>, _>>()?;

    Ok(build_native_playlist(
        mark_native_playlist_discontinuities(playlist_entries, segment_duration),
        mode,
        segment_duration,
        media_sequence,
    ))
}

fn mark_native_playlist_discontinuities(
    entries: Vec<NativePlaylistEntry>,
    segment_duration: f64,
) -> Vec<NativePlaylistEntry> {
    let mut previous: Option<NativePlaylistEntry> = None;

    entries
        .into_iter()
        .map(|mut entry| {
            if let Some(previous_entry) = &previous {
                entry.discontinuity = native_playlist_gap(previous_entry, &entry, segment_duration);
            }

            previous = Some(entry.clone());
            entry
        })
        .collect()
}

fn native_playlist_gap(
    previous: &NativePlaylistEntry,
    current: &NativePlaylistEntry,
    segment_duration: f64,
) -> bool {
    let previous_end = previous.unix as f64 + previous.duration;
    let gap = current.unix as f64 - previous_end;
    let allowed_gap = (current.duration.max(segment_duration.max(1.0)) * 0.5).max(2.0);

    gap > allowed_gap
}

fn build_native_playlist(
    entries: Vec<NativePlaylistEntry>,
    mode: &str,
    segment_duration: f64,
    media_sequence: i64,
) -> String {
    let mut playlist = String::new();
    playlist.push_str("#EXTM3U\n");
    playlist.push_str("#EXT-X-VERSION:7\n");
    playlist.push_str("#EXT-X-TARGETDURATION:");
    playlist.push_str(&native_playlist_target_duration(&entries, segment_duration).to_string());
    playlist.push('\n');

    if mode == "live" {
        playlist.push_str("#EXT-X-MEDIA-SEQUENCE:");
        playlist.push_str(&media_sequence.to_string());
        playlist.push('\n');
        if media_sequence > 0 && native_continuous_live_discontinuities(&entries) {
            playlist.push_str("#EXT-X-DISCONTINUITY-SEQUENCE:");
            playlist.push_str(&media_sequence.to_string());
            playlist.push('\n');
        }
    } else {
        playlist.push_str("#EXT-X-PLAYLIST-TYPE:VOD\n");
    }

    let mut previous_init_uri: Option<String> = None;

    for (index, entry) in entries.iter().enumerate() {
        let init_changed = previous_init_uri.as_deref() != Some(entry.init_uri.as_str());

        if index > 0 && (entry.discontinuity || init_changed) {
            playlist.push_str("#EXT-X-DISCONTINUITY\n");
        }

        if init_changed {
            playlist.push_str("#EXT-X-MAP:URI=\"");
            playlist.push_str(&entry.init_uri);
            playlist.push_str("\"\n");
        }

        playlist.push_str("#EXTINF:");
        playlist.push_str(&format!(
            "{:.3}",
            duration_value(entry.duration, segment_duration)
        ));
        playlist.push_str(",\n");
        playlist.push_str(&entry.segment_uri);
        playlist.push('\n');

        previous_init_uri = Some(entry.init_uri.clone());
    }

    if mode != "live" {
        playlist.push_str("#EXT-X-ENDLIST");
    }

    playlist
}

fn native_continuous_live_discontinuities(entries: &[NativePlaylistEntry]) -> bool {
    entries.len() > 1 && entries.iter().skip(1).all(|entry| entry.discontinuity)
}

fn native_playlist_target_duration(entries: &[NativePlaylistEntry], segment_duration: f64) -> i64 {
    let target = if entries.is_empty() {
        segment_duration.max(1.0)
    } else {
        entries
            .iter()
            .map(|entry| duration_value(entry.duration, segment_duration))
            .fold(0.0, f64::max)
    };

    target.ceil().max(1.0) as i64
}

fn duration_value(duration: f64, fallback: f64) -> f64 {
    if duration.is_finite() && duration > 0.0 {
        duration
    } else {
        fallback.max(1.0)
    }
}

fn init_file_for_unix(init_ranges: &[InitRange], unix: i64) -> String {
    init_ranges
        .iter()
        .find(|range| unix >= range.from && range.to.map(|to| unix <= to).unwrap_or(true))
        .map(|range| range.init.clone())
        .unwrap_or_else(|| "init.mp4".to_string())
}

fn decode_init_ranges(init_ranges: Vec<Term>) -> NifResult<Vec<InitRange>> {
    init_ranges
        .into_iter()
        .map(|term| {
            Ok(InitRange {
                from: term.map_get(atoms::from())?.decode::<i64>()?,
                to: optional_i64(term.map_get(atoms::to()).ok()),
                init: term.map_get(atoms::init())?.decode::<String>()?,
            })
        })
        .collect()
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
        duration: None,
        exact_duration: false,
        flags: 0,
        init_id: None,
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
        duration: None,
        exact_duration: false,
        flags: 0,
        init_id: None,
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

    let stem = &filename[..filename.len() - 4];
    match stem.rsplit_once('_') {
        Some((prefix, suffix))
            if !suffix.is_empty() && suffix.as_bytes().iter().all(u8::is_ascii_digit) =>
        {
            parse_compact_timestamp_at_end(prefix).or_else(|| parse_compact_timestamp_at_end(stem))
        }
        _ => parse_compact_timestamp_at_end(stem),
    }
}

fn parse_compact_timestamp_at_end(value: &str) -> Option<i64> {
    if value.len() < 15 {
        return None;
    }

    parse_compact_timestamp(&value[value.len() - 15..])
}

fn parse_compact_timestamp(candidate: &str) -> Option<i64> {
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

fn rebuild_resource_state(state: &mut SegmentIndexResourceState) {
    let expanded = state.segment_entries(state.entries.iter());
    let canonical = canonical_entries(expanded);

    state.entries.clear();
    state.relative_paths.clear();
    state.relative_path_ids.clear();
    state.push_entries(canonical);
    state.ranges = ranges_from_compact_entries(&state.entries, state.segment_duration);
}

fn ranges_from_compact_entries(
    entries: &[CompactSegmentEntry],
    segment_duration: f64,
) -> Vec<SegmentRange> {
    let range_entries = entries
        .iter()
        .map(|entry| RangeEntry {
            unix: entry.unix,
            duration: entry.duration,
            exact_duration: entry.exact_duration,
        })
        .collect::<Vec<_>>();

    ranges_from_entries(&range_entries, segment_duration)
}

fn lower_bound_entries(entries: &[CompactSegmentEntry], target_unix: i64) -> usize {
    let mut left = 0;
    let mut right = entries.len();

    while left < right {
        let mid = (left + right) / 2;

        if entries[mid].unix < target_unix {
            left = mid + 1;
        } else {
            right = mid;
        }
    }

    left
}

fn upper_bound_entries(entries: &[CompactSegmentEntry], target_unix: i64) -> usize {
    let mut left = 0;
    let mut right = entries.len();

    while left < right {
        let mid = (left + right) / 2;

        if entries[mid].unix <= target_unix {
            left = mid + 1;
        } else {
            right = mid;
        }
    }

    left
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
    ranges_from_entries_with_durations(entries, &durations, segment_duration)
}

fn ranges_from_entries_with_durations(
    entries: &[RangeEntry],
    durations: &[f64],
    segment_duration: f64,
) -> Vec<SegmentRange> {
    let mut ranges = Vec::<SegmentRange>::new();
    let mut current_start: Option<i64> = None;
    let mut current_end: Option<f64> = None;

    for (entry, duration) in entries.iter().zip(durations.iter().copied()) {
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

fn ranges_from_entries_with_anchor(
    entries: &[RangeEntry],
    segment_duration: f64,
) -> Result<Vec<SegmentRange>, license_guard::NativeLicenseError> {
    let Some(durations) = normalize_entry_durations_with_anchor(entries, segment_duration)? else {
        return Ok(ranges_from_entries(entries, segment_duration));
    };

    Ok(ranges_from_entries_with_durations(
        entries,
        &durations,
        segment_duration,
    ))
}

fn normalize_entry_durations_with_anchor(
    entries: &[RangeEntry],
    segment_duration: f64,
) -> Result<Option<Vec<f64>>, license_guard::NativeLicenseError> {
    if entries.is_empty() {
        return Ok(Some(Vec::new()));
    }

    let entry_unix = entries.iter().map(|entry| entry.unix).collect::<Vec<_>>();
    let entry_duration_us = entries
        .iter()
        .map(|entry| match entry.duration {
            Some(duration) if duration.is_finite() && duration > 0.0 => {
                (duration * MICROS_PER_SECOND).round() as i64
            }
            _other => -1,
        })
        .collect::<Vec<_>>();
    let entry_exact = entries
        .iter()
        .map(|entry| if entry.exact_duration { 1_u8 } else { 0_u8 })
        .collect::<Vec<_>>();
    let segment_duration_us = (segment_duration.max(1.0) * MICROS_PER_SECOND).round() as u64;

    license_guard::segment_index_normalize_entry_durations_us(
        &entry_unix,
        &entry_duration_us,
        &entry_exact,
        segment_duration_us,
    )
    .map(|durations| {
        durations.map(|durations| {
            durations
                .into_iter()
                .map(|duration| duration as f64 / MICROS_PER_SECOND)
                .collect()
        })
    })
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

fn segment_entry_from_term(term: Term) -> NifResult<SegmentEntry> {
    let layout_atom = term.map_get(atoms::layout())?.decode::<Atom>()?;
    let relative = term.map_get(atoms::relative())?.decode::<String>()?;
    let mut entry = parse_relative_entry(&relative, None).ok_or(rustler::Error::BadArg)?;

    entry.layout = match layout_atom {
        atom if atom == atoms::hls_fmp4_m4s() => SegmentLayout::HlsFmp4M4s,
        atom if atom == atoms::archive_fmp4() => SegmentLayout::ArchiveFmp4,
        _other => return Err(rustler::Error::BadArg),
    };
    entry.unix = term.map_get(atoms::unix())?.decode::<i64>()?;
    entry.unix_ms = optional_i64(term.map_get(atoms::unix_ms()).ok());
    entry.duration = optional_number(term.map_get(atoms::duration()).ok());
    entry.exact_duration = term
        .map_get(atoms::duration_exact())
        .ok()
        .and_then(|term| term.decode::<bool>().ok())
        .unwrap_or(false);
    entry.flags = optional_i64(term.map_get(atoms::flags()).ok())
        .and_then(|value| u32::try_from(value).ok())
        .unwrap_or(0);
    entry.init_id = optional_i64(term.map_get(atoms::init_id()).ok())
        .and_then(|value| u32::try_from(value).ok());

    Ok(entry)
}

fn optional_i64(term: Option<Term>) -> Option<i64> {
    term.and_then(|term| term.decode::<i64>().ok())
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

    if let Some(duration) = entry.duration {
        term = term.map_put(atoms::duration(), duration)?;
    }

    if entry.exact_duration {
        term = term.map_put(atoms::duration_exact(), true)?;
    }

    if entry.flags != 0 {
        term = term.map_put(atoms::flags(), entry.flags)?;
    }

    if let Some(init_id) = entry.init_id {
        term = term.map_put(atoms::init_id(), init_id)?;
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
        assert!(parse_compact_segment_filename("20260504_120102_00042.m4s").is_some());
        assert!(parse_compact_segment_filename("prefix-20260504_120102.m4s").is_some());
        assert!(parse_compact_segment_filename("prefix-20260504_120102_00042.m4s").is_some());
        assert_eq!(parse_compact_segment_filename("20260504_250102.m4s"), None);
    }

    #[test]
    fn parses_segment_filename_variants() {
        assert_eq!(
            parse_segment_filename("1777896062123.fmp4"),
            Some(1_777_896_062)
        );
        assert!(parse_segment_filename("20260504_120102.m4s").is_some());
        assert!(parse_segment_filename("20260504_120102_00042.m4s").is_some());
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
