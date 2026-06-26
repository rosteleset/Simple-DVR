use once_cell::sync::Lazy;
use rustler::{Encoder, Env, NifResult, Term};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Clone, Eq, Hash, PartialEq)]
struct HourKey {
    volume_id: String,
    camera: String,
    hour_key: String,
}

#[derive(Clone, Eq, Hash, PartialEq)]
struct CameraKey {
    volume_id: String,
    camera: String,
}

#[derive(Clone)]
struct SegmentRecord {
    segment_id: String,
    path: String,
    unix_ms: i64,
    duration_ms: i64,
    bytes: u64,
    status: SegmentStatus,
    delete_task_id: Option<String>,
    updated_ms: i64,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum SegmentStatus {
    Present,
    DeleteQueued,
    DeleteActive,
    Deleted,
    DeleteFailed,
}

struct ActualHourState {
    volume_id: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    segments: HashMap<String, SegmentRecord>,
    generation: u64,
    dirty_hidx: bool,
    disk_generation: u64,
    last_materialized_at_ms: i64,
    loaded_from: String,
    expires_at_ms: i64,
    updated_ms: i64,
}

#[derive(Clone)]
struct HourSummary {
    hour_key: String,
    hour_path: String,
    generation: u64,
    count: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    bytes: u64,
    dirty_hidx: bool,
}

struct ActualCameraState {
    volume_id: String,
    camera: String,
    hours: HashMap<String, HourSummary>,
    deleted_hours: HashSet<String>,
    generation: u64,
    dirty_cidx: bool,
    disk_generation: u64,
    last_materialized_at_ms: i64,
    updated_ms: i64,
}

#[derive(Default)]
struct ActualIndexState {
    hours: HashMap<HourKey, ActualHourState>,
    cameras: HashMap<CameraKey, ActualCameraState>,
    committed_segments: u64,
    delete_queued_segments: u64,
    delete_active_segments: u64,
    delete_done_segments: u64,
    delete_failed_segments: u64,
    duplicate_delete_skips: u64,
    missing_delete_marks: u64,
}

pub struct RetentionCandidate {
    pub volume_id: String,
    pub camera: String,
    pub hour_key: String,
    pub hour_path: String,
    pub segment_id: String,
    pub path: String,
    pub unix_ms: i64,
    pub duration_ms: i64,
    pub bytes: u64,
}

static STATE: Lazy<Mutex<ActualIndexState>> = Lazy::new(|| Mutex::new(ActualIndexState::default()));
static GENERATION: AtomicU64 = AtomicU64::new(1);

pub fn segment_committed(
    volume_id: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    segment_id: String,
    path: String,
    unix_ms: i64,
    duration_ms: i64,
    bytes: u64,
    loaded_from: String,
    ttl_ms: i64,
) {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() || segment_id.is_empty() {
        return;
    }

    let now_ms = now_ms();
    let generation = next_generation();
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };

    let mut state = STATE.lock().unwrap();
    let summary = {
        let hour = state
            .hours
            .entry(hour_key_struct)
            .or_insert_with(|| ActualHourState {
                volume_id: volume_id.clone(),
                camera: camera.clone(),
                hour_key: hour_key.clone(),
                hour_path: hour_path.clone(),
                segments: HashMap::new(),
                generation,
                dirty_hidx: false,
                disk_generation: 0,
                last_materialized_at_ms: 0,
                loaded_from: loaded_from.clone(),
                expires_at_ms: 0,
                updated_ms: now_ms,
            });

        hour.hour_path = hour_path.clone();
        hour.loaded_from = loaded_from;
        hour.generation = generation;
        hour.dirty_hidx = true;
        hour.updated_ms = now_ms;
        hour.expires_at_ms = expires_at(now_ms, ttl_ms);
        hour.segments.insert(
            segment_id.clone(),
            SegmentRecord {
                segment_id,
                path,
                unix_ms,
                duration_ms,
                bytes,
                status: SegmentStatus::Present,
                delete_task_id: None,
                updated_ms: now_ms,
            },
        );

        hour_summary(hour)
    };
    put_camera_summary(&mut state, volume_id, camera, summary, now_ms);
    state.committed_segments = state.committed_segments.saturating_add(1);
}

pub fn retention_candidates(
    volume_id: String,
    camera: String,
    cutoff_ms: i64,
    limit: u64,
) -> Vec<RetentionCandidate> {
    let state = STATE.lock().unwrap();
    let mut candidates = Vec::new();
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    for (key, hour) in state.hours.iter() {
        if key.volume_id != volume_id || key.camera != camera {
            continue;
        }

        let mut segments = hour.segments.values().collect::<Vec<_>>();
        segments.sort_by(|left, right| {
            (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
        });

        for segment in segments {
            if candidates.len() >= max {
                return candidates;
            }

            if segment.status == SegmentStatus::Present && segment.unix_ms < cutoff_ms {
                candidates.push(RetentionCandidate {
                    volume_id: key.volume_id.clone(),
                    camera: key.camera.clone(),
                    hour_key: key.hour_key.clone(),
                    hour_path: hour.hour_path.clone(),
                    segment_id: segment.segment_id.clone(),
                    path: segment.path.clone(),
                    unix_ms: segment.unix_ms,
                    duration_ms: segment.duration_ms,
                    bytes: segment.bytes,
                });
            }
        }
    }

    candidates
}

pub fn retention_hour_candidates(
    volume_id: String,
    camera: String,
    hour_key: String,
    cutoff_ms: i64,
    limit: u64,
) -> Vec<RetentionCandidate> {
    let state = STATE.lock().unwrap();
    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let Some(hour) = state.hours.get(&key) else {
        return Vec::new();
    };
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };
    let mut segments = hour.segments.values().collect::<Vec<_>>();
    segments.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });

    segments
        .into_iter()
        .filter(|segment| segment.status == SegmentStatus::Present && segment.unix_ms < cutoff_ms)
        .take(max)
        .map(|segment| RetentionCandidate {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
            hour_path: hour.hour_path.clone(),
            segment_id: segment.segment_id.clone(),
            path: segment.path.clone(),
            unix_ms: segment.unix_ms,
            duration_ms: segment.duration_ms,
            bytes: segment.bytes,
        })
        .collect()
}

pub fn hour_known(volume_id: String, camera: String, hour_key: String) -> bool {
    let state = STATE.lock().unwrap();
    state.hours.contains_key(&HourKey {
        volume_id,
        camera,
        hour_key,
    })
}

pub fn mark_delete_queued(
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_ids: Vec<String>,
    delete_task_id: String,
) -> u64 {
    mark_segments(
        volume_id,
        camera,
        hour_key,
        segment_ids,
        SegmentStatus::DeleteQueued,
        Some(delete_task_id),
    )
}

pub fn mark_delete_active(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::DeleteActive)
}

pub fn mark_delete_done(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::Deleted)
}

pub fn mark_delete_failed(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::DeleteFailed)
}

pub fn stats_term<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let state = STATE.lock().unwrap();
    let mut actual_hour_entries = 0_u64;
    let mut actual_camera_entries = 0_u64;
    let mut segment_entries = 0_u64;
    let mut present = 0_u64;
    let mut delete_queued = 0_u64;
    let mut delete_active = 0_u64;
    let mut deleted = 0_u64;
    let mut delete_failed = 0_u64;
    let mut dirty_hidx_hours = 0_u64;
    let mut dirty_cidx_cameras = 0_u64;
    let mut dirty_cidx_hours = 0_u64;
    let mut materialized_hidx_hours = 0_u64;
    let mut tagged_actual_hours = 0_u64;
    let mut hidx_disk_generation_lag = 0_u64;
    let mut actual_camera_hour_entries = 0_u64;
    let mut actual_camera_segment_entries = 0_u64;
    let mut actual_camera_bytes = 0_u64;
    let mut dirty_hidx_camera_hours = 0_u64;
    let mut camera_summary_paths = 0_u64;
    let mut camera_summary_ranges = 0_u64;
    let mut max_camera_summary_generation = 0_u64;
    let mut materialized_cidx_cameras = 0_u64;
    let mut tagged_actual_cameras = 0_u64;
    let mut cidx_disk_generation_lag = 0_u64;
    let mut oldest_actual_change_age_ms: Option<i64> = None;
    let mut oldest_hidx_materialized_age_ms: Option<i64> = None;
    let mut oldest_cidx_materialized_age_ms: Option<i64> = None;
    let now = now_ms();

    for hour in state.hours.values() {
        actual_hour_entries = actual_hour_entries.saturating_add(1);
        segment_entries = segment_entries.saturating_add(hour.segments.len() as u64);
        if !hour.volume_id.is_empty() && !hour.camera.is_empty() {
            tagged_actual_hours = tagged_actual_hours.saturating_add(1);
        }

        if hour.dirty_hidx {
            dirty_hidx_hours = dirty_hidx_hours.saturating_add(1);
        }

        if hour.disk_generation >= hour.generation {
            materialized_hidx_hours = materialized_hidx_hours.saturating_add(1);
        } else {
            hidx_disk_generation_lag =
                hidx_disk_generation_lag.saturating_add(hour.generation - hour.disk_generation);
        }
        update_oldest_age(
            &mut oldest_hidx_materialized_age_ms,
            now,
            hour.last_materialized_at_ms,
        );
        update_oldest_age(&mut oldest_actual_change_age_ms, now, hour.updated_ms);

        for segment in hour.segments.values() {
            match segment.status {
                SegmentStatus::Present => present = present.saturating_add(1),
                SegmentStatus::DeleteQueued => delete_queued = delete_queued.saturating_add(1),
                SegmentStatus::DeleteActive => delete_active = delete_active.saturating_add(1),
                SegmentStatus::Deleted => deleted = deleted.saturating_add(1),
                SegmentStatus::DeleteFailed => delete_failed = delete_failed.saturating_add(1),
            }
            update_oldest_age(&mut oldest_actual_change_age_ms, now, segment.updated_ms);
        }
    }

    for camera in state.cameras.values() {
        actual_camera_entries = actual_camera_entries.saturating_add(1);
        if !camera.volume_id.is_empty() && !camera.camera.is_empty() {
            tagged_actual_cameras = tagged_actual_cameras.saturating_add(1);
        }
        if camera.dirty_cidx {
            dirty_cidx_cameras = dirty_cidx_cameras.saturating_add(1);
            dirty_cidx_hours = dirty_cidx_hours.saturating_add(camera.hours.len() as u64);
        }
        if camera.disk_generation >= camera.generation {
            materialized_cidx_cameras = materialized_cidx_cameras.saturating_add(1);
        } else {
            cidx_disk_generation_lag =
                cidx_disk_generation_lag.saturating_add(camera.generation - camera.disk_generation);
        }

        update_oldest_age(
            &mut oldest_cidx_materialized_age_ms,
            now,
            camera.last_materialized_at_ms,
        );
        update_oldest_age(&mut oldest_actual_change_age_ms, now, camera.updated_ms);

        for summary in camera.hours.values() {
            actual_camera_hour_entries = actual_camera_hour_entries.saturating_add(1);
            actual_camera_segment_entries =
                actual_camera_segment_entries.saturating_add(summary.count);
            actual_camera_bytes = actual_camera_bytes.saturating_add(summary.bytes);
            max_camera_summary_generation = max_camera_summary_generation.max(summary.generation);
            if summary.dirty_hidx {
                dirty_hidx_camera_hours = dirty_hidx_camera_hours.saturating_add(1);
            }
            if !summary.hour_path.is_empty() {
                camera_summary_paths = camera_summary_paths.saturating_add(1);
            }
            if summary.from_unix_ms.is_some() || summary.to_unix_ms.is_some() {
                camera_summary_ranges = camera_summary_ranges.saturating_add(1);
            }
        }
    }

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("actualHourEntries", actual_hour_entries)?
        .map_put("actualCameraEntries", actual_camera_entries)?
        .map_put("segmentEntries", segment_entries)?
        .map_put("presentSegments", present)?
        .map_put("deleteQueuedSegments", delete_queued)?
        .map_put("deleteActiveSegments", delete_active)?
        .map_put("deletedSegments", deleted)?
        .map_put("deleteFailedSegments", delete_failed)?
        .map_put("dirtyHidxHours", dirty_hidx_hours)?
        .map_put("dirtyCidxCameras", dirty_cidx_cameras)?
        .map_put("dirtyCidxHours", dirty_cidx_hours)?
        .map_put("materializedHidxHours", materialized_hidx_hours)?
        .map_put("taggedActualHours", tagged_actual_hours)?
        .map_put("hidxDiskGenerationLag", hidx_disk_generation_lag)?
        .map_put("actualCameraHourEntries", actual_camera_hour_entries)?
        .map_put("actualCameraSegmentEntries", actual_camera_segment_entries)?
        .map_put("actualCameraBytes", actual_camera_bytes)?
        .map_put("dirtyHidxCameraHours", dirty_hidx_camera_hours)?
        .map_put("cameraSummaryPaths", camera_summary_paths)?
        .map_put("cameraSummaryRanges", camera_summary_ranges)?
        .map_put("maxCameraSummaryGeneration", max_camera_summary_generation)?
        .map_put("materializedCidxCameras", materialized_cidx_cameras)?
        .map_put("taggedActualCameras", tagged_actual_cameras)?
        .map_put("cidxDiskGenerationLag", cidx_disk_generation_lag)?
        .map_put(
            "oldestActualChangeAgeMs",
            oldest_actual_change_age_ms.unwrap_or(0),
        )?
        .map_put(
            "oldestHidxMaterializedAgeMs",
            oldest_hidx_materialized_age_ms.unwrap_or(0),
        )?
        .map_put(
            "oldestCidxMaterializedAgeMs",
            oldest_cidx_materialized_age_ms.unwrap_or(0),
        )?
        .map_put("committedSegments", state.committed_segments)?
        .map_put("deleteQueuedTransitions", state.delete_queued_segments)?
        .map_put("deleteActiveTransitions", state.delete_active_segments)?
        .map_put("deleteDoneTransitions", state.delete_done_segments)?
        .map_put("deleteFailedTransitions", state.delete_failed_segments)?
        .map_put("duplicatePlannerSkips", state.duplicate_delete_skips)?
        .map_put("missingDeleteMarks", state.missing_delete_marks)
}

pub fn candidates_term<'a>(
    env: Env<'a>,
    candidates: Vec<RetentionCandidate>,
) -> NifResult<Term<'a>> {
    let terms = candidates
        .into_iter()
        .map(|candidate| {
            Term::map_new(env)
                .map_put("volumeId", candidate.volume_id)?
                .map_put("camera", candidate.camera)?
                .map_put("hourKey", candidate.hour_key)?
                .map_put("hourPath", candidate.hour_path)?
                .map_put("segmentId", candidate.segment_id)?
                .map_put("path", candidate.path)?
                .map_put("unixMs", candidate.unix_ms)?
                .map_put("durationMs", candidate.duration_ms)?
                .map_put("bytes", candidate.bytes)
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

fn mark_segments(
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_ids: Vec<String>,
    status: SegmentStatus,
    delete_task_id: Option<String>,
) -> u64 {
    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key,
    };

    let now = now_ms();
    let generation = next_generation();
    let mut marked = 0_u64;
    let mut missing = 0_u64;
    let mut duplicate = 0_u64;
    let mut state = STATE.lock().unwrap();

    let summary = if let Some(hour) = state.hours.get_mut(&key) {
        for segment_id in segment_ids {
            match hour.segments.get_mut(&segment_id) {
                Some(segment) if segment.status == SegmentStatus::Present => {
                    segment.status = status;
                    segment.delete_task_id = delete_task_id.clone();
                    segment.updated_ms = now;
                    marked = marked.saturating_add(1);
                }
                Some(_segment) => {
                    duplicate = duplicate.saturating_add(1);
                }
                None => {
                    missing = missing.saturating_add(1);
                }
            }
        }

        hour.generation = generation;
        hour.updated_ms = now;
        if marked > 0 {
            hour.dirty_hidx = true;
        }
        Some(hour_summary(hour))
    } else {
        missing = missing.saturating_add(segment_ids.len() as u64);
        None
    };

    if let Some(summary) = summary {
        put_camera_summary(&mut state, volume_id, camera, summary, now);
    }

    match status {
        SegmentStatus::DeleteQueued => {
            state.delete_queued_segments = state.delete_queued_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteActive => {
            state.delete_active_segments = state.delete_active_segments.saturating_add(marked)
        }
        SegmentStatus::Deleted => {
            state.delete_done_segments = state.delete_done_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteFailed => {
            state.delete_failed_segments = state.delete_failed_segments.saturating_add(marked)
        }
        SegmentStatus::Present => {}
    }
    state.duplicate_delete_skips = state.duplicate_delete_skips.saturating_add(duplicate);
    state.missing_delete_marks = state.missing_delete_marks.saturating_add(missing);
    marked
}

fn mark_segments_by_task(delete_task_id: String, status: SegmentStatus) -> u64 {
    if delete_task_id.is_empty() {
        return 0;
    }

    let now = now_ms();
    let mut marked = 0_u64;
    let mut changed = Vec::new();
    let mut state = STATE.lock().unwrap();

    for (key, hour) in state.hours.iter_mut() {
        let mut hour_changed = false;

        for segment in hour.segments.values_mut() {
            if segment.delete_task_id.as_deref() == Some(delete_task_id.as_str()) {
                segment.status = status;
                segment.updated_ms = now;
                marked = marked.saturating_add(1);
                hour_changed = true;
            }
        }

        if hour_changed {
            hour.generation = next_generation();
            hour.updated_ms = now;
            if status == SegmentStatus::Deleted {
                hour.dirty_hidx = true;
            }
            changed.push((
                key.volume_id.clone(),
                key.camera.clone(),
                hour_summary(hour),
            ));
        }
    }

    for (volume_id, camera, summary) in changed {
        put_camera_summary(&mut state, volume_id, camera, summary, now);
    }

    match status {
        SegmentStatus::DeleteActive => {
            state.delete_active_segments = state.delete_active_segments.saturating_add(marked)
        }
        SegmentStatus::Deleted => {
            state.delete_done_segments = state.delete_done_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteFailed => {
            state.delete_failed_segments = state.delete_failed_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteQueued | SegmentStatus::Present => {}
    }
    marked
}

fn put_camera_summary(
    state: &mut ActualIndexState,
    volume_id: String,
    camera: String,
    summary: HourSummary,
    now_ms: i64,
) {
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let camera_state = state
        .cameras
        .entry(key)
        .or_insert_with(|| ActualCameraState {
            volume_id,
            camera,
            hours: HashMap::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            disk_generation: 0,
            last_materialized_at_ms: 0,
            updated_ms: now_ms,
        });

    camera_state.generation = next_generation();
    camera_state.dirty_cidx = true;
    camera_state.updated_ms = now_ms;

    if summary.count == 0 {
        camera_state.deleted_hours.insert(summary.hour_key.clone());
    } else {
        camera_state.deleted_hours.remove(&summary.hour_key);
    }

    camera_state.hours.insert(summary.hour_key.clone(), summary);
}

fn hour_summary(hour: &ActualHourState) -> HourSummary {
    let mut present = hour
        .segments
        .values()
        .filter(|segment| segment.status == SegmentStatus::Present)
        .collect::<Vec<_>>();
    present.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });

    HourSummary {
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        generation: hour.generation,
        count: present.len() as u64,
        from_unix_ms: present.first().map(|segment| segment.unix_ms),
        to_unix_ms: present.last().map(|segment| segment.unix_ms),
        bytes: present
            .iter()
            .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes)),
        dirty_hidx: hour.dirty_hidx,
    }
}

fn update_oldest_age(target: &mut Option<i64>, now_ms: i64, updated_ms: i64) {
    if updated_ms <= 0 {
        return;
    }

    let age = now_ms.saturating_sub(updated_ms);
    match target {
        Some(current) if *current >= age => {}
        _ => *target = Some(age),
    }
}

fn expires_at(now_ms: i64, ttl_ms: i64) -> i64 {
    if ttl_ms > 0 {
        now_ms.saturating_add(ttl_ms)
    } else {
        0
    }
}

fn next_generation() -> u64 {
    GENERATION.fetch_add(1, Ordering::Relaxed)
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(i64::MAX as u128) as i64)
        .unwrap_or(0)
}
