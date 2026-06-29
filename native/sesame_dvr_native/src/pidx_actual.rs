use once_cell::sync::Lazy;
use rustler::{Atom, Encoder, Env, NifResult, Term};
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::hash::Hash;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex, Weak};
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};

const PIDX_VERSION: u16 = 1;
const PIDX_HEADER_SIZE: usize = 4096;
const PIDX_DATA_OFFSET: usize = PIDX_HEADER_SIZE * 2;
const PIDX_HEADER_MAGIC: &[u8; 16] = b"SESAME_PIDX_HDR1";
const PIDX_RECORD_MAGIC: &[u8; 8] = b"PIDXREC1";
const PIDX_KIND_HOUR: u8 = 1;
const PIDX_KIND_CAMERA: u8 = 2;
const DEFAULT_PIDX_ACTUAL_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const DEFAULT_PIDX_DISK_MIRROR_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const DEFAULT_PIDX_MAX_ENTRIES: u64 = 250_000;
const DEFAULT_PIDX_MAX_BYTES: u64 = 256 * 1024 * 1024;
const PIDX_MATERIALIZER_MAX_WORKERS: usize = 8;
const PIDX_MATERIALIZER_MAX_WORKERS_PER_VOLUME: usize = 1;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        ready,
        snapshot,
        upsert_preview,
        upsert_hour,
        delete_hours,
        mp4,
        jpg,
        type_atom = "type",
        index,
        version,
        volume_id,
        writer_id,
        camera,
        hour_key,
        updated_at_unix,
        preview_dir,
        counts,
        from_unix_ms,
        to_unix_ms,
        latest_by_format,
        previews,
        format,
        path,
        unix_ms,
        source_segment_unix_ms,
        source_segment_path,
        settings_hash,
        size,
        status,
        hour_count,
        preview_count,
        hours,
        index_file,
        generation,
        summary,
        entry,
        hour_keys
    }
}

#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd)]
struct HourKey {
    volume_id: String,
    camera: String,
    hour_key: String,
}

#[derive(Clone, Eq, Hash, Ord, PartialEq, PartialOrd)]
struct CameraKey {
    volume_id: String,
    camera: String,
}

#[derive(Clone)]
struct PreviewEntry {
    unix_ms: i64,
    format: String,
    path: String,
    status: String,
    source_segment_unix_ms: Option<i64>,
    source_segment_path: Option<String>,
    settings_hash: Option<String>,
    size: Option<u64>,
}

#[derive(Clone)]
struct PreviewHourSummary {
    hour_key: String,
    preview_dir: String,
    index_file: String,
    counts_mp4: u64,
    counts_jpg: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_mp4: Option<PreviewEntry>,
    latest_jpg: Option<PreviewEntry>,
    generation: u64,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum PidxDiskBaselineState {
    Unknown,
    Present,
    KnownMissing,
    LoadFailed,
}

#[derive(Clone)]
struct PidxHourState {
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_dir: String,
    hour_pidx_path: String,
    previews: HashMap<(i64, String), PreviewEntry>,
    generation: u64,
    disk_generation: u64,
    dirty: bool,
    disk_synced: bool,
    disk_baseline: PidxDiskBaselineState,
    deleted: bool,
    updated_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone)]
struct PidxCameraState {
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    camera_pidx_path: String,
    hours: HashMap<String, PreviewHourSummary>,
    deleted_hours: HashSet<String>,
    generation: u64,
    disk_generation: u64,
    dirty: bool,
    disk_synced: bool,
    disk_baseline: PidxDiskBaselineState,
    updated_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone)]
#[allow(dead_code)]
struct PidxHourDiskMirror {
    generation: u64,
    previews: HashMap<(i64, String), PreviewEntry>,
    bytes: u64,
    loaded_at_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone)]
#[allow(dead_code)]
struct PidxCameraDiskMirror {
    generation: u64,
    hours: HashMap<String, PreviewHourSummary>,
    bytes: u64,
    loaded_at_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone)]
#[allow(dead_code)]
struct PidxHeader {
    generation: u64,
    record_count: u64,
    committed_offset: u64,
}

#[derive(Default)]
struct PidxState {
    hours: HashMap<HourKey, PidxHourState>,
    cameras: HashMap<CameraKey, PidxCameraState>,
    hour_disk_mirror: HashMap<HourKey, PidxHourDiskMirror>,
    camera_disk_mirror: HashMap<CameraKey, PidxCameraDiskMirror>,
    reads: u64,
    hits: u64,
    misses: u64,
    load_failures: u64,
    upserts: u64,
    deleted_previews: u64,
    deleted_hours: u64,
    materializer_reads: u64,
    materializer_writes: u64,
    materializer_acks: u64,
    materializer_failures: u64,
    materializer_last_duration_ms: i64,
    materializer_last_attempted: u64,
    materializer_last_written: u64,
    materializer_last_failed: u64,
}

#[derive(Clone)]
pub(crate) struct PidxMaterializeResult {
    pub(crate) attempted: u64,
    pub(crate) written: u64,
    pub(crate) failed: u64,
    pub(crate) errors: Vec<String>,
}

#[derive(Clone)]
struct PidxRetentionPlanTask {
    path: String,
    bytes: Option<u64>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    format: String,
    unix_ms: i64,
}

impl Default for PidxMaterializeResult {
    fn default() -> Self {
        Self {
            attempted: 0,
            written: 0,
            failed: 0,
            errors: Vec::new(),
        }
    }
}

trait PidxVolumeLimitedJob {
    fn volume_id(&self) -> &str;
}

struct PidxVolumeLimitedWork<T> {
    jobs: VecDeque<T>,
    active_by_volume: HashMap<String, usize>,
    max_workers_per_volume: usize,
}

impl<T: PidxVolumeLimitedJob> PidxVolumeLimitedWork<T> {
    fn new(jobs: Vec<T>, max_workers_per_volume: usize) -> Self {
        Self {
            jobs: jobs.into(),
            active_by_volume: HashMap::new(),
            max_workers_per_volume: max_workers_per_volume.max(1),
        }
    }

    fn take(&mut self) -> Option<T> {
        let position = self.jobs.iter().position(|job| {
            self.active_by_volume
                .get(job.volume_id())
                .copied()
                .unwrap_or(0)
                < self.max_workers_per_volume
        })?;
        let job = self.jobs.remove(position)?;
        let volume_id = job.volume_id().to_string();
        let active = self.active_by_volume.entry(volume_id).or_insert(0);
        *active = active.saturating_add(1);
        Some(job)
    }

    fn finish(&mut self, volume_id: &str) {
        match self.active_by_volume.get_mut(volume_id) {
            Some(active) if *active > 1 => *active -= 1,
            Some(_active) => {
                self.active_by_volume.remove(volume_id);
            }
            None => {}
        }
    }
}

#[derive(Clone, Copy, Eq, PartialEq)]
pub(crate) enum PreviewUpsertMode {
    Append,
    ReplaceLatest,
}

pub(crate) struct PidxUpsertResult {
    generation: u64,
    replaced_previews: u64,
}

#[derive(Clone)]
struct PidxPreviewLookup {
    unix_ms: i64,
    path: String,
}

struct KeyLockPool<K> {
    locks: Mutex<HashMap<K, Weak<Mutex<()>>>>,
}

impl<K> KeyLockPool<K>
where
    K: Eq + Hash + Clone,
{
    fn new() -> Self {
        Self {
            locks: Mutex::new(HashMap::new()),
        }
    }

    fn lock_for(&self, key: &K) -> Arc<Mutex<()>> {
        let mut locks = self.locks.lock().unwrap();
        if locks.len() > 4096 && locks.len() % 1024 == 0 {
            locks.retain(|_key, lock| lock.strong_count() > 0);
        }

        if let Some(lock) = locks.get(key).and_then(Weak::upgrade) {
            return lock;
        }

        let lock = Arc::new(Mutex::new(()));
        locks.insert(key.clone(), Arc::downgrade(&lock));
        lock
    }
}

static STATE: Lazy<Mutex<PidxState>> = Lazy::new(|| Mutex::new(PidxState::default()));
static PIDX_ACTUAL_LOCKS: Lazy<KeyLockPool<CameraKey>> = Lazy::new(KeyLockPool::new);
static GENERATION: AtomicU64 = AtomicU64::new(1);

#[allow(clippy::too_many_arguments)]
pub fn upsert_preview<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    unix_ms: i64,
    format: String,
    source_segment_unix_ms: i64,
    source_segment_path: String,
    settings_hash: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let result = upsert_preview_with_mode(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        unix_ms,
        format,
        source_segment_unix_ms,
        source_segment_path,
        settings_hash,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
        PreviewUpsertMode::Append,
    );

    pidx_upsert_result_term(env, result)
}

#[allow(clippy::too_many_arguments)]
pub fn replace_latest_preview<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    unix_ms: i64,
    format: String,
    source_segment_unix_ms: i64,
    source_segment_path: String,
    settings_hash: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let result = upsert_preview_with_mode(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        unix_ms,
        format,
        source_segment_unix_ms,
        source_segment_path,
        settings_hash,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
        PreviewUpsertMode::ReplaceLatest,
    );

    pidx_upsert_result_term(env, result)
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn upsert_preview_with_mode(
    env: Env<'_>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    unix_ms: i64,
    format: String,
    source_segment_unix_ms: i64,
    source_segment_path: String,
    settings_hash: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
    mode: PreviewUpsertMode,
) -> PidxUpsertResult {
    let now = now_ms();
    let format = normalize_format(&format);
    let writer_id = writer_id.trim().to_string();
    let preview_dir_abs = parent_dir_string(&preview_path);
    let preview_dir_rel = relative_to_root(&volume_root, &preview_dir_abs);
    let entry = PreviewEntry {
        unix_ms,
        format: format.clone(),
        path: relative_to_root(&volume_root, &preview_path),
        status: "ready".to_string(),
        source_segment_unix_ms: if source_segment_unix_ms >= 0 {
            Some(source_segment_unix_ms)
        } else {
            None
        },
        source_segment_path: non_empty_string(source_segment_path),
        settings_hash: non_empty_string(settings_hash),
        size: file_size(&preview_path),
    };
    let hour_pidx_path = preview_hour_pidx_path(&preview_dir_abs, &writer_id);
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    let hour_loaded = ensure_hour_loaded(
        env,
        &mut state,
        &hour_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &hour_key,
        &preview_dir_rel,
        &hour_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    let camera_loaded = ensure_camera_loaded(
        env,
        &mut state,
        &camera_key,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &camera_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    if !hour_loaded || !camera_loaded {
        return PidxUpsertResult {
            generation: 0,
            replaced_previews: 0,
        };
    }
    ensure_hour_mirror_before_mutation(&mut state, &hour_key_struct, now, disk_mirror_ttl_ms);
    ensure_camera_mirror_before_mutation(&mut state, &camera_key, now, disk_mirror_ttl_ms);

    if mode == PreviewUpsertMode::Append {
        let generation = next_generation();
        let detached = state.hours.remove(&hour_key_struct).and_then(|hour| {
            state
                .cameras
                .remove(&camera_key)
                .map(|camera_state| (hour, camera_state))
        });
        drop(state);

        let Some((mut hour, mut camera_state)) = detached else {
            return PidxUpsertResult {
                generation: 0,
                replaced_previews: 0,
            };
        };

        hour.volume_root = volume_root.clone();
        hour.preview_dir = preview_dir_rel;
        hour.hour_pidx_path = hour_pidx_path;
        hour.previews.insert((unix_ms, format.clone()), entry);
        hour.generation = generation;
        hour.dirty = true;
        hour.disk_synced = false;
        hour.deleted = false;
        hour.updated_ms = now;
        hour.expires_at_ms = expires_at(now, actual_ttl_ms);

        let summary = hour_summary(&hour);
        if summary.counts_mp4 + summary.counts_jpg > 0 {
            camera_state.hours.insert(hour_key.clone(), summary);
            camera_state.deleted_hours.remove(&hour_key);
        } else {
            camera_state.hours.remove(&hour_key);
            camera_state.deleted_hours.insert(hour_key.clone());
        }
        camera_state.generation = generation;
        camera_state.dirty = true;
        camera_state.disk_synced = false;
        camera_state.updated_ms = now;
        camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);

        let mut state = STATE.lock().unwrap();
        state.hours.insert(hour_key_struct, hour);
        state.cameras.insert(camera_key, camera_state);
        state.upserts = state.upserts.saturating_add(1);

        return PidxUpsertResult {
            generation,
            replaced_previews: 0,
        };
    }

    let generation = next_generation();
    let (replaced_previews, mut affected_hour_keys) = if mode == PreviewUpsertMode::ReplaceLatest {
        replace_existing_format_previews(
            env,
            &mut state,
            &camera_key,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &format,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
            generation,
        )
    } else {
        (0, HashSet::new())
    };

    if let Some(hour) = state.hours.get_mut(&hour_key_struct) {
        hour.volume_root = volume_root.clone();
        hour.preview_dir = preview_dir_rel.clone();
        hour.hour_pidx_path = hour_pidx_path;
        hour.previews.insert((unix_ms, format.clone()), entry);
        hour.generation = generation;
        hour.dirty = true;
        hour.disk_synced = false;
        hour.deleted = false;
        hour.updated_ms = now;
        hour.expires_at_ms = expires_at(now, actual_ttl_ms);
        affected_hour_keys.insert(hour_key.clone());
    }

    let camera_updates = affected_hour_keys
        .iter()
        .map(|affected_hour_key| {
            let key = HourKey {
                volume_id: volume_id.clone(),
                camera: camera.clone(),
                hour_key: affected_hour_key.clone(),
            };
            (
                affected_hour_key.clone(),
                state.hours.get(&key).map(hour_summary),
            )
        })
        .collect::<Vec<_>>();

    if let Some(camera_state) = state.cameras.get_mut(&camera_key) {
        for (affected_hour_key, summary) in camera_updates {
            match summary {
                Some(summary) if summary.counts_mp4 + summary.counts_jpg > 0 => {
                    camera_state
                        .hours
                        .insert(affected_hour_key.clone(), summary);
                    camera_state.deleted_hours.remove(&affected_hour_key);
                }
                _other => {
                    camera_state.hours.remove(&affected_hour_key);
                    camera_state.deleted_hours.insert(affected_hour_key);
                }
            }
        }
        camera_state.generation = generation;
        camera_state.dirty = true;
        camera_state.disk_synced = false;
        camera_state.updated_ms = now;
        camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
    }
    state.upserts = state.upserts.saturating_add(1);

    PidxUpsertResult {
        generation,
        replaced_previews,
    }
}

fn pidx_upsert_result_term<'a>(env: Env<'a>, result: PidxUpsertResult) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("generation", result.generation)?
        .map_put("replacedPreviews", result.replaced_previews)?
        .map_put("dirty", result.generation > 0)
}

#[allow(clippy::too_many_arguments)]
fn replace_existing_format_previews(
    env: Env<'_>,
    state: &mut PidxState,
    camera_key: &CameraKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    format: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
    generation: u64,
) -> (u64, HashSet<String>) {
    let summaries = state
        .cameras
        .get(camera_key)
        .map(|camera_state| camera_state.hours.values().cloned().collect::<Vec<_>>())
        .unwrap_or_default();
    let mut replaced = 0_u64;
    let mut affected = HashSet::new();

    for summary in summaries {
        if summary.hour_key.is_empty() || !summary_has_format(&summary, format) {
            continue;
        }

        let preview_dir_abs =
            absolute_preview_dir(volume_root, camera, &summary.hour_key, &summary.preview_dir);
        let preview_dir_rel = relative_to_root(volume_root, &preview_dir_abs);
        let hour_pidx_path =
            preview_hour_pidx_path_from_summary(&preview_dir_abs, &summary, writer_id);
        let hour_key_struct = HourKey {
            volume_id: volume_id.to_string(),
            camera: camera.to_string(),
            hour_key: summary.hour_key.clone(),
        };

        if !ensure_hour_loaded(
            env,
            state,
            &hour_key_struct,
            volume_id,
            volume_root,
            writer_id,
            camera,
            &summary.hour_key,
            &preview_dir_rel,
            &hour_pidx_path,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        ) {
            continue;
        }
        ensure_hour_mirror_before_mutation(state, &hour_key_struct, now, disk_mirror_ttl_ms);

        if let Some(hour) = state.hours.get_mut(&hour_key_struct) {
            let before = hour.previews.len();
            hour.previews.retain(|_key, entry| entry.format != format);
            let removed = before.saturating_sub(hour.previews.len()) as u64;

            if removed > 0 {
                hour.generation = generation;
                hour.dirty = true;
                hour.disk_synced = false;
                hour.deleted = false;
                hour.updated_ms = now;
                hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                replaced = replaced.saturating_add(removed);
                affected.insert(summary.hour_key);
            }
        }
    }

    (replaced, affected)
}

fn summary_has_format(summary: &PreviewHourSummary, format: &str) -> bool {
    if format == "mp4" {
        summary.counts_mp4 > 0 || summary.latest_mp4.is_some()
    } else {
        summary.counts_jpg > 0 || summary.latest_jpg.is_some()
    }
}

fn pidx_summary_before_cutoff(summary: &PreviewHourSummary, cutoff_ms: i64) -> bool {
    summary
        .from_unix_ms
        .map(|from_unix_ms| from_unix_ms < cutoff_ms)
        .unwrap_or(false)
}

fn absolute_preview_dir(
    volume_root: &str,
    camera: &str,
    hour_key: &str,
    preview_dir: &str,
) -> String {
    if !preview_dir.is_empty() {
        let path = Path::new(preview_dir);
        if path.is_absolute() {
            return path.to_string_lossy().to_string();
        }

        return Path::new(volume_root)
            .join(path)
            .to_string_lossy()
            .to_string();
    }

    Path::new(volume_root)
        .join("segments")
        .join(camera)
        .join(hour_key)
        .join(".previews")
        .to_string_lossy()
        .to_string()
}

fn preview_hour_pidx_path_from_summary(
    preview_dir_abs: &str,
    summary: &PreviewHourSummary,
    writer_id: &str,
) -> String {
    let filename = if summary.index_file.is_empty() {
        preview_hour_filename(writer_id)
    } else {
        summary.index_file.clone()
    };

    Path::new(preview_dir_abs)
        .join(filename)
        .to_string_lossy()
        .to_string()
}

pub fn retention_cleanup<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    changed_hour_keys: Vec<String>,
    deleted_hour_keys: Vec<String>,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let mut changed = 0_u64;
    let mut deleted = 0_u64;
    let mut state = STATE.lock().unwrap();

    let camera_loaded = ensure_camera_loaded(
        env,
        &mut state,
        &camera_key,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &camera_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    if !camera_loaded {
        return Ok(Term::map_new(env)
            .map_put("status", "error")?
            .map_put("reason", "pidx_camera_baseline_load_failed")?
            .map_put("changedHours", changed)?
            .map_put("deletedHours", deleted)?
            .map_put("generation", 0_u64)?);
    }
    ensure_camera_mirror_before_mutation(&mut state, &camera_key, now, disk_mirror_ttl_ms);

    let generation = next_generation();
    let mut camera_synced_after_cleanup = false;
    let camera_mirror = state.camera_disk_mirror.get(&camera_key).cloned();
    if let Some(camera_state) = state.cameras.get_mut(&camera_key) {
        let cleanup = pidx_apply_retention_cleanup_to_camera(
            camera_state,
            &changed_hour_keys,
            &deleted_hour_keys,
        );
        changed = cleanup.changed_hours;
        deleted = cleanup.deleted_hours;

        if cleanup.serialized_touched {
            camera_state.generation = generation;
            camera_state.updated_ms = now;
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
            camera_state.dirty = camera_mirror
                .as_ref()
                .map(|mirror| pidx_camera_changed_from_mirror(camera_state, Some(mirror)))
                .unwrap_or(true);
            camera_state.disk_synced = !camera_state.dirty;
            camera_synced_after_cleanup = camera_state.disk_synced;
        }
    }
    if camera_synced_after_cleanup {
        state.camera_disk_mirror.remove(&camera_key);
    }

    for hour_key in deleted_hour_keys.iter().filter(|key| !key.is_empty()) {
        let hour_key_struct = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };
        state.hours.remove(&hour_key_struct);
        state.hour_disk_mirror.remove(&hour_key_struct);
    }

    state.deleted_hours = state.deleted_hours.saturating_add(deleted);

    Ok(Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("changedHours", changed)?
        .map_put("deletedHours", deleted)?
        .map_put("generation", generation)?)
}

struct PidxRetentionCleanupResult {
    changed_hours: u64,
    deleted_hours: u64,
    serialized_touched: bool,
}

fn pidx_apply_retention_cleanup_to_camera(
    camera_state: &mut PidxCameraState,
    changed_hour_keys: &[String],
    deleted_hour_keys: &[String],
) -> PidxRetentionCleanupResult {
    let mut changed_hours = 0_u64;
    let mut deleted_hours = 0_u64;
    let mut serialized_touched = false;

    for hour_key in deleted_hour_keys.iter().filter(|key| !key.is_empty()) {
        if camera_state.hours.remove(hour_key).is_some() {
            deleted_hours = deleted_hours.saturating_add(1);
            serialized_touched = true;
        }
        camera_state.deleted_hours.insert(hour_key.clone());
    }

    for hour_key in changed_hour_keys.iter().filter(|key| !key.is_empty()) {
        if camera_state.hours.contains_key(hour_key) {
            changed_hours = changed_hours.saturating_add(1);
            serialized_touched = true;
        }
    }

    PidxRetentionCleanupResult {
        changed_hours,
        deleted_hours,
        serialized_touched,
    }
}

#[allow(clippy::too_many_arguments)]
pub fn retention_plan<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    cutoff_ms: i64,
    limit: u64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    if volume_id.is_empty() || volume_root.is_empty() || camera.is_empty() {
        let empty: Vec<Term<'a>> = Vec::new();
        return Ok(empty.encode(env));
    }

    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    let mut summaries = retention_plan_camera_summaries(
        env,
        &camera_key,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &camera_pidx_path,
        cutoff_ms,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );

    summaries.sort_by(|left, right| {
        left.from_unix_ms
            .unwrap_or(i64::MAX)
            .cmp(&right.from_unix_ms.unwrap_or(i64::MAX))
            .then_with(|| left.hour_key.cmp(&right.hour_key))
    });

    let mut tasks = Vec::new();
    for summary in summaries {
        if tasks.len() >= max {
            break;
        }

        let preview_dir_abs = absolute_from_root(&volume_root, &summary.preview_dir);
        let hour_pidx_path =
            preview_hour_pidx_path_from_summary(&preview_dir_abs, &summary, &writer_id);
        let hour_key_struct = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: summary.hour_key.clone(),
        };

        let Some(hour) = retention_plan_hour_state(
            env,
            &hour_key_struct,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &summary.hour_key,
            &summary.preview_dir,
            &hour_pidx_path,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        ) else {
            continue;
        };

        for entry in sorted_previews(&hour.previews)
            .into_iter()
            .filter(preview_entry_present)
            .filter(|entry| entry.unix_ms < cutoff_ms)
        {
            if tasks.len() >= max {
                break;
            }

            let path = absolute_from_root(&volume_root, &entry.path);
            if path.is_empty() {
                continue;
            }

            tasks.push(PidxRetentionPlanTask {
                path,
                bytes: entry.size,
                volume_id: volume_id.clone(),
                volume_root: volume_root.clone(),
                writer_id: writer_id.clone(),
                camera: camera.clone(),
                hour_key: summary.hour_key.clone(),
                format: entry.format,
                unix_ms: entry.unix_ms,
            });
        }
    }

    tasks.sort_by(|left, right| {
        left.unix_ms
            .cmp(&right.unix_ms)
            .then_with(|| left.path.cmp(&right.path))
    });
    if tasks.len() > max {
        tasks.truncate(max);
    }

    pidx_retention_plan_term(env, tasks)
}

#[allow(clippy::too_many_arguments)]
fn retention_plan_camera_summaries(
    env: Env<'_>,
    key: &CameraKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_pidx_path: &str,
    cutoff_ms: i64,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> Vec<PreviewHourSummary> {
    {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        let needs_load = state
            .cameras
            .get(key)
            .map(pidx_camera_needs_disk_read)
            .unwrap_or(true);

        if !needs_load {
            state.hits = state.hits.saturating_add(1);
            return state
                .cameras
                .get_mut(key)
                .map(|camera_state| {
                    camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                    camera_state
                        .hours
                        .values()
                        .filter(|summary| pidx_summary_before_cutoff(summary, cutoff_ms))
                        .cloned()
                        .collect::<Vec<_>>()
                })
                .unwrap_or_default();
        }

        state.misses = state.misses.saturating_add(1);
    }

    let loaded = match load_camera_from_pidx(
        env,
        camera_pidx_path,
        volume_id,
        volume_root,
        writer_id,
        camera,
    ) {
        Ok((camera_state, header, _bytes)) => Ok((camera_state, header)),
        Err(_reason) => Err(pidx_failed_load_baseline(camera_pidx_path)),
    };

    let mut state = STATE.lock().unwrap();
    let needs_load = state
        .cameras
        .get(key)
        .map(pidx_camera_needs_disk_read)
        .unwrap_or(true);

    if !needs_load {
        return state
            .cameras
            .get_mut(key)
            .map(|camera_state| {
                camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                camera_state
                    .hours
                    .values()
                    .filter(|summary| pidx_summary_before_cutoff(summary, cutoff_ms))
                    .cloned()
                    .collect::<Vec<_>>()
            })
            .unwrap_or_default();
    }

    match loaded {
        Ok((mut camera_state, header)) => {
            let disk_mirror = pidx_camera_disk_mirror_from_camera(
                &camera_state,
                &header,
                now,
                disk_mirror_ttl_ms,
            );
            if let Some(existing) = state.cameras.get(key).cloned() {
                camera_state.generation = camera_state.generation.max(existing.generation);
                camera_state.updated_ms = camera_state.updated_ms.max(existing.updated_ms);
                camera_state.expires_at_ms = camera_state.expires_at_ms.max(existing.expires_at_ms);
                for (hour_key, summary) in existing.hours {
                    camera_state.hours.insert(hour_key, summary);
                }
                for hour_key in existing.deleted_hours {
                    camera_state.deleted_hours.insert(hour_key);
                }
                camera_state.dirty = existing.dirty;
            }
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
            camera_state.disk_baseline = PidxDiskBaselineState::Present;
            camera_state.disk_generation = header.generation;
            if camera_state.dirty {
                camera_state.dirty =
                    pidx_camera_changed_from_mirror(&camera_state, Some(&disk_mirror));
                camera_state.disk_synced = !camera_state.dirty;
            } else {
                camera_state.disk_synced = true;
            }
            let summaries = camera_state
                .hours
                .values()
                .filter(|summary| pidx_summary_before_cutoff(summary, cutoff_ms))
                .cloned()
                .collect::<Vec<_>>();
            if camera_state.dirty {
                state.camera_disk_mirror.insert(key.clone(), disk_mirror);
            } else {
                state.camera_disk_mirror.remove(key);
            }
            state.cameras.insert(key.clone(), camera_state);
            summaries
        }
        Err(PidxDiskBaselineState::KnownMissing) => {
            let mut mirror_after_load = None;
            let mut remove_mirror = false;
            let summaries = match state.cameras.get_mut(key) {
                Some(camera_state) => {
                    camera_state.disk_baseline = PidxDiskBaselineState::KnownMissing;
                    if camera_state.dirty {
                        let mirror = pidx_empty_camera_disk_mirror(now, disk_mirror_ttl_ms);
                        camera_state.dirty =
                            pidx_camera_changed_from_mirror(camera_state, Some(&mirror));
                        camera_state.disk_synced = !camera_state.dirty;
                        if camera_state.dirty {
                            mirror_after_load = Some(mirror);
                        } else {
                            remove_mirror = true;
                        }
                    } else {
                        camera_state.disk_synced = true;
                        remove_mirror = true;
                    }
                    camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                    camera_state
                        .hours
                        .values()
                        .filter(|summary| pidx_summary_before_cutoff(summary, cutoff_ms))
                        .cloned()
                        .collect::<Vec<_>>()
                }
                None => {
                    let mut camera_state = empty_camera_state(
                        volume_id,
                        volume_root,
                        writer_id,
                        camera,
                        camera_pidx_path,
                        PidxDiskBaselineState::KnownMissing,
                        now,
                        actual_ttl_ms,
                    );
                    camera_state.disk_synced = true;
                    state.cameras.insert(key.clone(), camera_state);
                    Vec::new()
                }
            };
            if let Some(mirror) = mirror_after_load {
                state.camera_disk_mirror.insert(key.clone(), mirror);
            } else if remove_mirror {
                state.camera_disk_mirror.remove(key);
            }
            summaries
        }
        Err(_baseline) => {
            state.load_failures = state.load_failures.saturating_add(1);
            match state.cameras.get_mut(key) {
                Some(camera_state) => {
                    camera_state.disk_baseline = PidxDiskBaselineState::LoadFailed;
                    camera_state.disk_synced = false;
                    camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                }
                None => {
                    state.cameras.insert(
                        key.clone(),
                        empty_camera_state(
                            volume_id,
                            volume_root,
                            writer_id,
                            camera,
                            camera_pidx_path,
                            PidxDiskBaselineState::LoadFailed,
                            now,
                            actual_ttl_ms,
                        ),
                    );
                }
            }
            Vec::new()
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn retention_plan_hour_state(
    env: Env<'_>,
    key: &HourKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    hour_key: &str,
    preview_dir: &str,
    hour_pidx_path: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> Option<PidxHourState> {
    {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        let needs_load = state
            .hours
            .get(key)
            .map(pidx_hour_needs_disk_read)
            .unwrap_or(true);

        if !needs_load {
            state.hits = state.hits.saturating_add(1);
            return state.hours.get_mut(key).map(|hour| {
                hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                hour.clone()
            });
        }

        state.misses = state.misses.saturating_add(1);
    }

    let loaded = match load_hour_from_pidx(
        env,
        hour_pidx_path,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_dir,
    ) {
        Ok((hour, header, _bytes)) => Ok((hour, header)),
        Err(_reason) => Err(pidx_failed_load_baseline(hour_pidx_path)),
    };

    let mut state = STATE.lock().unwrap();
    let needs_load = state
        .hours
        .get(key)
        .map(pidx_hour_needs_disk_read)
        .unwrap_or(true);

    if !needs_load {
        return state.hours.get_mut(key).map(|hour| {
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
            hour.clone()
        });
    }

    match loaded {
        Ok((mut hour, header)) => {
            let disk_mirror =
                pidx_hour_disk_mirror_from_hour(&hour, &header, now, disk_mirror_ttl_ms);
            if let Some(existing) = state.hours.get(key).cloned() {
                hour.generation = hour.generation.max(existing.generation);
                hour.updated_ms = hour.updated_ms.max(existing.updated_ms);
                hour.expires_at_ms = hour.expires_at_ms.max(existing.expires_at_ms);
                hour.deleted = existing.deleted;
                for (preview_key, preview) in existing.previews {
                    hour.previews.insert(preview_key, preview);
                }
                hour.dirty = existing.dirty;
            }
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
            hour.disk_baseline = PidxDiskBaselineState::Present;
            hour.disk_generation = header.generation;
            if hour.dirty {
                hour.dirty = pidx_hour_changed_from_mirror(&hour, Some(&disk_mirror));
                hour.disk_synced = !hour.dirty;
            } else {
                hour.disk_synced = true;
            }
            if hour.dirty {
                state.hour_disk_mirror.insert(key.clone(), disk_mirror);
            } else {
                state.hour_disk_mirror.remove(key);
            }
            state.hours.insert(key.clone(), hour.clone());
            Some(hour)
        }
        Err(PidxDiskBaselineState::KnownMissing) => {
            let mut mirror_after_load = None;
            let mut remove_mirror = false;
            let result = match state.hours.get_mut(key) {
                Some(hour) => {
                    hour.disk_baseline = PidxDiskBaselineState::KnownMissing;
                    if hour.dirty {
                        let mirror = pidx_empty_hour_disk_mirror(now, disk_mirror_ttl_ms);
                        hour.dirty = pidx_hour_changed_from_mirror(hour, Some(&mirror));
                        hour.disk_synced = !hour.dirty;
                        if hour.dirty {
                            mirror_after_load = Some(mirror);
                        } else {
                            remove_mirror = true;
                        }
                    } else {
                        hour.disk_synced = true;
                        remove_mirror = true;
                    }
                    hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                    Some(hour.clone())
                }
                None => {
                    let mut hour = empty_hour_state(
                        volume_id,
                        volume_root,
                        writer_id,
                        camera,
                        hour_key,
                        preview_dir,
                        hour_pidx_path,
                        PidxDiskBaselineState::KnownMissing,
                        now,
                        actual_ttl_ms,
                    );
                    hour.disk_synced = true;
                    state.hours.insert(key.clone(), hour.clone());
                    Some(hour)
                }
            };
            if let Some(mirror) = mirror_after_load {
                state.hour_disk_mirror.insert(key.clone(), mirror);
            } else if remove_mirror {
                state.hour_disk_mirror.remove(key);
            }
            result
        }
        Err(_baseline) => {
            state.load_failures = state.load_failures.saturating_add(1);
            match state.hours.get_mut(key) {
                Some(hour) => {
                    hour.disk_baseline = PidxDiskBaselineState::LoadFailed;
                    hour.disk_synced = false;
                    hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                }
                None => {
                    state.hours.insert(
                        key.clone(),
                        empty_hour_state(
                            volume_id,
                            volume_root,
                            writer_id,
                            camera,
                            hour_key,
                            preview_dir,
                            hour_pidx_path,
                            PidxDiskBaselineState::LoadFailed,
                            now,
                            actual_ttl_ms,
                        ),
                    );
                }
            }
            None
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub fn hour_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_dir_abs: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let preview_dir_rel = relative_to_root(&volume_root, &preview_dir_abs);
    let hour_pidx_path = preview_hour_pidx_path(&preview_dir_abs, &writer_id);
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let hour = {
        let mut state = STATE.lock().unwrap();
        let loaded = ensure_hour_loaded(
            env,
            &mut state,
            &hour_key_struct,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &hour_key,
            &preview_dir_rel,
            &hour_pidx_path,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
        if loaded {
            state.hours.get(&hour_key_struct).cloned()
        } else {
            None
        }
    };

    match hour {
        Some(hour) => Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("index", hour_index_term(env, &hour)?)?),
        None => Ok(Term::map_new(env)
            .map_put("status", "missing")?
            .map_put("index", Term::map_new(env))?),
    }
}

#[allow(clippy::too_many_arguments)]
pub fn camera_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let camera_state = {
        let mut state = STATE.lock().unwrap();
        let loaded = ensure_camera_loaded(
            env,
            &mut state,
            &camera_key,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &camera_pidx_path,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
        if loaded {
            state.cameras.get(&camera_key).cloned()
        } else {
            None
        }
    };

    match camera_state {
        Some(camera_state) => Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("index", camera_index_term(env, &camera_state)?)?),
        None => Ok(Term::map_new(env)
            .map_put("status", "missing")?
            .map_put("index", Term::map_new(env))?),
    }
}

pub fn latest_preview<'a>(env: Env<'a>, camera: String, format: String) -> NifResult<Term<'a>> {
    let format = normalize_format(&format);
    let result = {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        let result = latest_preview_from_actual(&state, &camera, &format);
        if result.is_some() {
            state.hits = state.hits.saturating_add(1);
        } else {
            state.misses = state.misses.saturating_add(1);
        }
        result
    };

    preview_lookup_term(env, result)
}

pub fn nearest_preview<'a>(
    env: Env<'a>,
    camera: String,
    requested_unix_ms: i64,
    format: String,
    window_ms: i64,
) -> NifResult<Term<'a>> {
    let format = normalize_format(&format);
    let window_ms = window_ms.max(0);
    let result = {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        let result =
            nearest_preview_from_actual(&state, &camera, requested_unix_ms, &format, window_ms);
        if result.is_some() {
            state.hits = state.hits.saturating_add(1);
        } else {
            state.misses = state.misses.saturating_add(1);
        }
        result
    };

    preview_lookup_term(env, result)
}

#[allow(clippy::too_many_arguments)]
pub fn preview_mark_status<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    status: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let status = normalize_status(&status);
    let preview_dir_abs = parent_dir_string(&preview_path);
    let preview_dir_rel = relative_to_root(&volume_root, &preview_dir_abs);
    let hour_pidx_path = preview_hour_pidx_path(&preview_dir_abs, &writer_id);
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    let hour_loaded = ensure_hour_loaded(
        env,
        &mut state,
        &hour_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &hour_key,
        &preview_dir_rel,
        &hour_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    let camera_loaded = ensure_camera_loaded(
        env,
        &mut state,
        &camera_key,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &camera_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    if !hour_loaded || !camera_loaded {
        return Ok(Term::map_new(env)
            .map_put("status", "error")?
            .map_put("reason", "pidx_baseline_load_failed")?
            .map_put("updatedPreviews", 0_u64)?
            .map_put("generation", 0_u64)?);
    }
    ensure_hour_mirror_before_mutation(&mut state, &hour_key_struct, now, disk_mirror_ttl_ms);
    ensure_camera_mirror_before_mutation(&mut state, &camera_key, now, disk_mirror_ttl_ms);

    let relative = relative_to_root(&volume_root, &preview_path);
    let generation = next_generation();
    let mut updated = 0_u64;
    if let Some(hour) = state.hours.get_mut(&hour_key_struct) {
        for entry in hour.previews.values_mut() {
            if entry.path == relative && entry.status != status {
                entry.status = status.clone();
                updated = updated.saturating_add(1);
            }
        }
        if updated > 0 {
            hour.generation = generation;
            hour.dirty = true;
            hour.disk_synced = false;
            hour.updated_ms = now;
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
        }
    }

    if updated > 0 {
        let summary = state.hours.get(&hour_key_struct).map(hour_summary);
        if let Some(camera_state) = state.cameras.get_mut(&camera_key) {
            match summary {
                Some(summary) if summary.counts_mp4 + summary.counts_jpg > 0 => {
                    camera_state.hours.insert(hour_key.clone(), summary);
                    camera_state.deleted_hours.remove(&hour_key);
                }
                _other => {
                    camera_state.hours.remove(&hour_key);
                    camera_state.deleted_hours.insert(hour_key.clone());
                }
            }
            camera_state.generation = generation;
            camera_state.dirty = true;
            camera_state.disk_synced = false;
            camera_state.updated_ms = now;
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
        }
    }

    Ok(Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("updatedPreviews", updated)?
        .map_put("generation", generation)?)
}

#[allow(clippy::too_many_arguments)]
pub fn preview_delete_done<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let preview_dir_abs = parent_dir_string(&preview_path);
    let preview_dir_rel = relative_to_root(&volume_root, &preview_dir_abs);
    let hour_pidx_path = preview_hour_pidx_path(&preview_dir_abs, &writer_id);
    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    let hour_loaded = ensure_hour_loaded(
        env,
        &mut state,
        &hour_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &hour_key,
        &preview_dir_rel,
        &hour_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    let camera_loaded = ensure_camera_loaded(
        env,
        &mut state,
        &camera_key,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &camera_pidx_path,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    if !hour_loaded || !camera_loaded {
        return Ok(Term::map_new(env)
            .map_put("status", "error")?
            .map_put("reason", "pidx_baseline_load_failed")?
            .map_put("deletedPreviews", 0_u64)?
            .map_put("generation", 0_u64)?);
    }
    ensure_hour_mirror_before_mutation(&mut state, &hour_key_struct, now, disk_mirror_ttl_ms);
    ensure_camera_mirror_before_mutation(&mut state, &camera_key, now, disk_mirror_ttl_ms);

    let relative = relative_to_root(&volume_root, &preview_path);
    let generation = next_generation();
    let mut removed = 0_u64;
    if let Some(hour) = state.hours.get_mut(&hour_key_struct) {
        let before = hour.previews.len();
        hour.previews.retain(|_key, entry| entry.path != relative);
        removed = before.saturating_sub(hour.previews.len()) as u64;
        if removed > 0 {
            hour.generation = generation;
            hour.dirty = true;
            hour.disk_synced = false;
            hour.updated_ms = now;
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
        }
    }

    if removed > 0 {
        let summary = state.hours.get(&hour_key_struct).map(hour_summary);
        if let Some(camera_state) = state.cameras.get_mut(&camera_key) {
            match summary {
                Some(summary) if summary.counts_mp4 + summary.counts_jpg > 0 => {
                    camera_state.hours.insert(hour_key.clone(), summary);
                    camera_state.deleted_hours.remove(&hour_key);
                }
                _other => {
                    camera_state.hours.remove(&hour_key);
                    camera_state.deleted_hours.insert(hour_key.clone());
                }
            }
            camera_state.generation = generation;
            camera_state.dirty = true;
            camera_state.disk_synced = false;
            camera_state.updated_ms = now;
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
        }
    }
    state.deleted_previews = state.deleted_previews.saturating_add(removed);

    Ok(Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("deletedPreviews", removed)?
        .map_put("generation", generation)?)
}

pub fn materialize_pending_term<'a>(
    env: Env<'a>,
    limit: u64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let result = materialize_pending(env, limit, actual_ttl_ms, disk_mirror_ttl_ms);
    materialize_result_term(env, &result)
}

pub(crate) fn materialize_pending(
    env: Env<'_>,
    limit: u64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxMaterializeResult {
    let started_ms = now_ms();
    let jobs = {
        let mut state = STATE.lock().unwrap();
        state.materializer_reads = state.materializer_reads.saturating_add(1);
        collect_materialize_jobs(&state, limit)
    };

    let mut result = PidxMaterializeResult::default();

    let mut prepared_jobs = Vec::new();
    for job in jobs {
        result.attempted = result.attempted.saturating_add(1);
        match prepare_pidx_materialize_job(env, job) {
            Ok(prepared) => prepared_jobs.push(prepared),
            Err(error) => {
                result.failed = result.failed.saturating_add(1);
                result.errors.push(error);
            }
        }
    }

    let disk_result =
        materialize_prepared_pidx_jobs(prepared_jobs, actual_ttl_ms, disk_mirror_ttl_ms);
    result.written = result.written.saturating_add(disk_result.written);
    result.failed = result.failed.saturating_add(disk_result.failed);
    result.errors.extend(disk_result.errors);

    if result.failed > 0 {
        let mut state = STATE.lock().unwrap();
        state.materializer_failures = state.materializer_failures.saturating_add(result.failed);
    }

    {
        let mut state = STATE.lock().unwrap();
        state.materializer_last_duration_ms = now_ms().saturating_sub(started_ms);
        state.materializer_last_attempted = result.attempted;
        state.materializer_last_written = result.written;
        state.materializer_last_failed = result.failed;
    }

    result
}

pub fn stats_term<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let state = STATE.lock().unwrap();
    let now = now_ms();
    let actual_memory = pidx_actual_memory_bytes(&state);
    let mirror_memory = pidx_mirror_memory_bytes(&state);
    let dirty_hours = state.hours.values().filter(|hour| hour.dirty).count() as u64;
    let dirty_cameras = state.cameras.values().filter(|camera| camera.dirty).count() as u64;
    let synced_hours = state.hours.values().filter(|hour| hour.disk_synced).count() as u64;
    let synced_cameras = state
        .cameras
        .values()
        .filter(|camera| camera.disk_synced)
        .count() as u64;
    let previews = state.hours.values().fold(0_u64, |acc, hour| {
        acc.saturating_add(hour.previews.len() as u64)
    });
    let summaries = state.cameras.values().fold(0_u64, |acc, camera| {
        acc.saturating_add(camera.hours.len() as u64)
    });
    let oldest_dirty = state
        .hours
        .values()
        .filter(|hour| hour.dirty)
        .map(|hour| now.saturating_sub(hour.updated_ms))
        .chain(
            state
                .cameras
                .values()
                .filter(|camera| camera.dirty)
                .map(|camera| now.saturating_sub(camera.updated_ms)),
        )
        .max()
        .unwrap_or(0);

    let actual = Term::map_new(env)
        .map_put("running", true)?
        .map_put("hours", state.hours.len() as u64)?
        .map_put("cameras", state.cameras.len() as u64)?
        .map_put("previews", previews)?
        .map_put("hourSummaries", summaries)?
        .map_put("dirtyHours", dirty_hours)?
        .map_put("dirtyCameras", dirty_cameras)?
        .map_put("syncedHours", synced_hours)?
        .map_put("syncedCameras", synced_cameras)?
        .map_put("oldestDirtyAgeMs", oldest_dirty)?
        .map_put("reads", state.reads)?
        .map_put("hits", state.hits)?
        .map_put("misses", state.misses)?
        .map_put("loadFailures", state.load_failures)?
        .map_put("upserts", state.upserts)?
        .map_put("deletedPreviews", state.deleted_previews)?
        .map_put("deletedHours", state.deleted_hours)?
        .map_put("memoryBytes", actual_memory)?
        .map_put("maxEntries", DEFAULT_PIDX_MAX_ENTRIES)?
        .map_put("maxBytes", DEFAULT_PIDX_MAX_BYTES)?
        .map_put("ttlMs", DEFAULT_PIDX_ACTUAL_TTL_MS)?;

    let mirror_bytes = state
        .hour_disk_mirror
        .values()
        .fold(0_u64, |acc, mirror| acc.saturating_add(mirror.bytes))
        .saturating_add(
            state
                .camera_disk_mirror
                .values()
                .fold(0_u64, |acc, mirror| acc.saturating_add(mirror.bytes)),
        );

    let mirror = Term::map_new(env)
        .map_put("running", true)?
        .map_put("hours", state.hour_disk_mirror.len() as u64)?
        .map_put("cameras", state.camera_disk_mirror.len() as u64)?
        .map_put("bytes", mirror_bytes)?
        .map_put("memoryBytes", mirror_memory)?
        .map_put("maxEntries", DEFAULT_PIDX_MAX_ENTRIES)?
        .map_put("maxBytes", DEFAULT_PIDX_MAX_BYTES)?
        .map_put("ttlMs", DEFAULT_PIDX_DISK_MIRROR_TTL_MS)?;

    let materializer = Term::map_new(env)
        .map_put("running", true)?
        .map_put("pendingHours", dirty_hours)?
        .map_put("pendingCameras", dirty_cameras)?
        .map_put("reads", state.materializer_reads)?
        .map_put("writes", state.materializer_writes)?
        .map_put("acks", state.materializer_acks)?
        .map_put("failures", state.materializer_failures)?
        .map_put("maxWorkers", PIDX_MATERIALIZER_MAX_WORKERS as u64)?
        .map_put(
            "maxWorkersPerVolume",
            PIDX_MATERIALIZER_MAX_WORKERS_PER_VOLUME as u64,
        )?
        .map_put("lastDurationMs", state.materializer_last_duration_ms)?
        .map_put("lastAttempted", state.materializer_last_attempted)?
        .map_put("lastWritten", state.materializer_last_written)?
        .map_put("lastFailed", state.materializer_last_failed)?
        .map_put("lagMs", oldest_dirty)?;

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("actual", actual)?
        .map_put("diskMirror", mirror)?
        .map_put("materializer", materializer)
}

enum PidxJob {
    Hour(PidxHourState),
    Camera(PidxCameraState),
}

struct PidxPreparedSnapshot {
    path: PathBuf,
    body: Vec<u8>,
    header: PidxHeader,
}

struct PidxPreparedJob {
    volume_id: String,
    ack: PidxAck,
    snapshot: PidxPreparedSnapshot,
}

impl PidxVolumeLimitedJob for PidxPreparedJob {
    fn volume_id(&self) -> &str {
        &self.volume_id
    }
}

enum PidxAck {
    Hour(HourKey, PidxHourDiskMirror),
    Camera(CameraKey, PidxCameraDiskMirror),
}

fn prepare_pidx_materialize_job(env: Env<'_>, job: PidxJob) -> Result<PidxPreparedJob, String> {
    match job {
        PidxJob::Hour(hour) => {
            let key = HourKey {
                volume_id: hour.volume_id.clone(),
                camera: hour.camera.clone(),
                hour_key: hour.hour_key.clone(),
            };
            let snapshot = prepare_hour_snapshot(env, &hour)?;
            let mirror = pidx_hour_disk_mirror_from_hour(
                &hour,
                &snapshot.header,
                now_ms(),
                DEFAULT_PIDX_DISK_MIRROR_TTL_MS,
            );
            Ok(PidxPreparedJob {
                volume_id: hour.volume_id,
                ack: PidxAck::Hour(key, mirror),
                snapshot,
            })
        }
        PidxJob::Camera(camera) => {
            let key = CameraKey {
                volume_id: camera.volume_id.clone(),
                camera: camera.camera.clone(),
            };
            let snapshot = prepare_camera_snapshot(env, &camera)?;
            let mirror = pidx_camera_disk_mirror_from_camera(
                &camera,
                &snapshot.header,
                now_ms(),
                DEFAULT_PIDX_DISK_MIRROR_TTL_MS,
            );
            Ok(PidxPreparedJob {
                volume_id: camera.volume_id,
                ack: PidxAck::Camera(key, mirror),
                snapshot,
            })
        }
    }
}

fn materialize_prepared_pidx_jobs(
    jobs: Vec<PidxPreparedJob>,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxMaterializeResult {
    if jobs.is_empty() {
        return PidxMaterializeResult::default();
    }

    let worker_count = PIDX_MATERIALIZER_MAX_WORKERS.min(jobs.len()).max(1);
    if worker_count == 1 {
        let mut result = PidxMaterializeResult::default();
        for job in jobs {
            merge_pidx_materialize_result(
                &mut result,
                materialize_prepared_pidx_job(job, actual_ttl_ms, disk_mirror_ttl_ms),
            );
        }
        return result;
    }

    let work = Arc::new(Mutex::new(PidxVolumeLimitedWork::new(
        jobs,
        PIDX_MATERIALIZER_MAX_WORKERS_PER_VOLUME,
    )));
    let (sender, receiver) = mpsc::channel();

    thread::scope(|scope| {
        for _worker in 0..worker_count {
            let work = Arc::clone(&work);
            let sender = sender.clone();
            scope.spawn(move || loop {
                let job = {
                    let mut work = work.lock().unwrap();
                    work.take()
                };
                let Some(job) = job else {
                    break;
                };
                let volume_id = job.volume_id().to_string();
                let result = materialize_prepared_pidx_job(job, actual_ttl_ms, disk_mirror_ttl_ms);
                {
                    let mut work = work.lock().unwrap();
                    work.finish(&volume_id);
                }
                if sender.send(result).is_err() {
                    break;
                }
            });
        }
        drop(sender);

        let mut result = PidxMaterializeResult::default();
        for worker_result in receiver {
            merge_pidx_materialize_result(&mut result, worker_result);
        }
        result
    })
}

fn merge_pidx_materialize_result(result: &mut PidxMaterializeResult, next: PidxMaterializeResult) {
    result.written = result.written.saturating_add(next.written);
    result.failed = result.failed.saturating_add(next.failed);
    result.errors.extend(next.errors);
}

fn materialize_prepared_pidx_job(
    job: PidxPreparedJob,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxMaterializeResult {
    let mut result = PidxMaterializeResult::default();
    match write_prepared_snapshot(&job.snapshot) {
        Ok(()) => {
            ack_materialized(job.ack, actual_ttl_ms, disk_mirror_ttl_ms);
            result.written = result.written.saturating_add(1);
        }
        Err(error) => {
            result.failed = result.failed.saturating_add(1);
            result.errors.push(error);
        }
    }
    result
}

fn collect_materialize_jobs(state: &PidxState, limit: u64) -> Vec<PidxJob> {
    let limit = limit.max(1) as usize;
    let mut jobs = Vec::new();

    for (key, hour) in state
        .hours
        .iter()
        .filter(|(key, hour)| pidx_hour_has_materializable_diff(state, key, hour))
    {
        jobs.push((
            hour.updated_ms,
            0_u8,
            key.volume_id.clone(),
            key.camera.clone(),
            key.hour_key.clone(),
            PidxJob::Hour(hour.clone()),
        ));
    }

    for (key, camera) in state
        .cameras
        .iter()
        .filter(|(key, camera)| pidx_camera_has_materializable_diff(state, key, camera))
    {
        jobs.push((
            camera.updated_ms,
            1_u8,
            key.volume_id.clone(),
            key.camera.clone(),
            String::new(),
            PidxJob::Camera(camera.clone()),
        ));
    }

    jobs.sort_by(
        |(left_ms, left_kind, left_volume, left_camera, left_hour, _left_job),
         (right_ms, right_kind, right_volume, right_camera, right_hour, _right_job)| {
            left_ms
                .cmp(right_ms)
                .then_with(|| left_kind.cmp(right_kind))
                .then_with(|| left_volume.cmp(right_volume))
                .then_with(|| left_camera.cmp(right_camera))
                .then_with(|| left_hour.cmp(right_hour))
        },
    );

    jobs.into_iter()
        .take(limit)
        .map(|(_updated_ms, _kind, _volume_id, _camera, _hour_key, job)| job)
        .collect()
}

fn ack_materialized(ack: PidxAck, actual_ttl_ms: i64, disk_mirror_ttl_ms: i64) {
    let now = now_ms();

    match ack {
        PidxAck::Hour(key, mut written_mirror) => {
            let camera_key = CameraKey {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
            };
            let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
            let _pidx_guard = pidx_lock.lock().unwrap();
            let mut state = STATE.lock().unwrap();
            if let Some(hour) = state.hours.get_mut(&key) {
                hour.disk_generation = written_mirror.generation;
                hour.disk_baseline = PidxDiskBaselineState::Present;
                hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                hour.dirty = pidx_hour_changed_from_mirror(hour, Some(&written_mirror));
                hour.disk_synced = !hour.dirty;
                if hour.disk_synced {
                    state.hour_disk_mirror.remove(&key);
                } else {
                    written_mirror.expires_at_ms = expires_at(now, disk_mirror_ttl_ms);
                    state.hour_disk_mirror.insert(key.clone(), written_mirror);
                }
                state.materializer_acks = state.materializer_acks.saturating_add(1);
                state.materializer_writes = state.materializer_writes.saturating_add(1);
            }
        }
        PidxAck::Camera(key, mut written_mirror) => {
            let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&key);
            let _pidx_guard = pidx_lock.lock().unwrap();
            let mut state = STATE.lock().unwrap();
            if let Some(camera) = state.cameras.get_mut(&key) {
                camera.disk_generation = written_mirror.generation;
                camera.disk_baseline = PidxDiskBaselineState::Present;
                camera.expires_at_ms = expires_at(now, actual_ttl_ms);
                camera.dirty = pidx_camera_changed_from_mirror(camera, Some(&written_mirror));
                camera.disk_synced = !camera.dirty;
                if camera.disk_synced {
                    state.camera_disk_mirror.remove(&key);
                } else {
                    written_mirror.expires_at_ms = expires_at(now, disk_mirror_ttl_ms);
                    state.camera_disk_mirror.insert(key.clone(), written_mirror);
                }
                state.materializer_acks = state.materializer_acks.saturating_add(1);
                state.materializer_writes = state.materializer_writes.saturating_add(1);
            }
        }
    }
}

fn pidx_hour_needs_disk_read(hour: &PidxHourState) -> bool {
    matches!(
        hour.disk_baseline,
        PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed
    )
}

fn pidx_camera_needs_disk_read(camera: &PidxCameraState) -> bool {
    matches!(
        camera.disk_baseline,
        PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed
    )
}

fn pidx_hour_has_materializable_diff(
    state: &PidxState,
    key: &HourKey,
    hour: &PidxHourState,
) -> bool {
    hour.dirty
        && pidx_hour_baseline_materializable(hour)
        && pidx_hour_changed_from_mirror(hour, state.hour_disk_mirror.get(key))
}

fn pidx_camera_has_materializable_diff(
    state: &PidxState,
    key: &CameraKey,
    camera: &PidxCameraState,
) -> bool {
    camera.dirty
        && pidx_camera_baseline_materializable(camera)
        && pidx_camera_changed_from_mirror(camera, state.camera_disk_mirror.get(key))
}

fn pidx_hour_changed_from_mirror(
    hour: &PidxHourState,
    mirror: Option<&PidxHourDiskMirror>,
) -> bool {
    let Some(mirror) = mirror else {
        return false;
    };

    if hour.deleted {
        return !mirror.previews.is_empty();
    }

    preview_maps_differ(&hour.previews, &mirror.previews)
}

fn pidx_camera_changed_from_mirror(
    camera: &PidxCameraState,
    mirror: Option<&PidxCameraDiskMirror>,
) -> bool {
    let Some(mirror) = mirror else {
        return false;
    };

    hour_summary_maps_differ(&camera.hours, &mirror.hours)
}

fn preview_maps_differ(
    left: &HashMap<(i64, String), PreviewEntry>,
    right: &HashMap<(i64, String), PreviewEntry>,
) -> bool {
    left.len() != right.len()
        || left.iter().any(|(key, left_entry)| match right.get(key) {
            Some(right_entry) => !preview_entries_equal(left_entry, right_entry),
            None => true,
        })
}

fn hour_summary_maps_differ(
    left: &HashMap<String, PreviewHourSummary>,
    right: &HashMap<String, PreviewHourSummary>,
) -> bool {
    left.len() != right.len()
        || left.iter().any(|(key, left_summary)| match right.get(key) {
            Some(right_summary) => !preview_hour_summaries_equal(left_summary, right_summary),
            None => true,
        })
}

fn preview_entries_equal(left: &PreviewEntry, right: &PreviewEntry) -> bool {
    left.unix_ms == right.unix_ms
        && left.format == right.format
        && left.path == right.path
        && left.status == right.status
        && left.source_segment_unix_ms == right.source_segment_unix_ms
        && left.source_segment_path == right.source_segment_path
        && left.settings_hash == right.settings_hash
        && left.size == right.size
}

fn preview_hour_summaries_equal(left: &PreviewHourSummary, right: &PreviewHourSummary) -> bool {
    left.hour_key == right.hour_key
        && left.preview_dir == right.preview_dir
        && left.index_file == right.index_file
        && left.counts_mp4 == right.counts_mp4
        && left.counts_jpg == right.counts_jpg
        && left.from_unix_ms == right.from_unix_ms
        && left.to_unix_ms == right.to_unix_ms
        && preview_options_equal(left.latest_mp4.as_ref(), right.latest_mp4.as_ref())
        && preview_options_equal(left.latest_jpg.as_ref(), right.latest_jpg.as_ref())
}

fn preview_options_equal(left: Option<&PreviewEntry>, right: Option<&PreviewEntry>) -> bool {
    match (left, right) {
        (Some(left), Some(right)) => preview_entries_equal(left, right),
        (None, None) => true,
        _ => false,
    }
}

fn pidx_hour_baseline_materializable(hour: &PidxHourState) -> bool {
    matches!(
        hour.disk_baseline,
        PidxDiskBaselineState::Present | PidxDiskBaselineState::KnownMissing
    )
}

fn pidx_camera_baseline_materializable(camera: &PidxCameraState) -> bool {
    matches!(
        camera.disk_baseline,
        PidxDiskBaselineState::Present | PidxDiskBaselineState::KnownMissing
    )
}

fn pidx_failed_load_baseline(path: &str) -> PidxDiskBaselineState {
    if !path.is_empty() && !Path::new(path).exists() {
        PidxDiskBaselineState::KnownMissing
    } else {
        PidxDiskBaselineState::LoadFailed
    }
}

#[allow(clippy::too_many_arguments)]
fn ensure_hour_loaded(
    env: Env<'_>,
    state: &mut PidxState,
    key: &HourKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    hour_key: &str,
    preview_dir: &str,
    hour_pidx_path: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> bool {
    state.reads = state.reads.saturating_add(1);

    if let Some(hour) = state.hours.get_mut(key) {
        if pidx_hour_needs_disk_read(hour) {
            // Fall through to disk load: partial Actual state is not authoritative.
        } else {
            state.hits = state.hits.saturating_add(1);
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
            return true;
        }
    }

    state.misses = state.misses.saturating_add(1);
    let existing = state.hours.get(key).cloned();

    match load_hour_from_pidx(
        env,
        hour_pidx_path,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_dir,
    ) {
        Ok((hour, header, _bytes)) => {
            let mut hour = hour;
            let disk_mirror =
                pidx_hour_disk_mirror_from_hour(&hour, &header, now, disk_mirror_ttl_ms);
            if let Some(existing) = existing {
                hour.generation = hour.generation.max(existing.generation);
                hour.updated_ms = hour.updated_ms.max(existing.updated_ms);
                hour.expires_at_ms = hour.expires_at_ms.max(existing.expires_at_ms);
                hour.deleted = existing.deleted;
                for (preview_key, preview) in existing.previews {
                    hour.previews.insert(preview_key, preview);
                }
                hour.dirty = existing.dirty;
            }
            hour.expires_at_ms = expires_at(now, actual_ttl_ms);
            hour.disk_baseline = PidxDiskBaselineState::Present;
            hour.disk_generation = header.generation;
            if hour.dirty {
                hour.dirty = pidx_hour_changed_from_mirror(&hour, Some(&disk_mirror));
                hour.disk_synced = !hour.dirty;
            } else {
                hour.disk_synced = true;
            }
            if hour.dirty {
                state.hour_disk_mirror.insert(key.clone(), disk_mirror);
            } else {
                state.hour_disk_mirror.remove(key);
            }
            state.hours.insert(key.clone(), hour);
            true
        }
        Err(_reason) => {
            let baseline = pidx_failed_load_baseline(hour_pidx_path);
            if baseline == PidxDiskBaselineState::KnownMissing {
                let mut mirror_after_load = None;
                let mut remove_mirror = false;
                match state.hours.get_mut(key) {
                    Some(hour) => {
                        hour.disk_baseline = PidxDiskBaselineState::KnownMissing;
                        if hour.dirty {
                            let mirror = pidx_empty_hour_disk_mirror(now, disk_mirror_ttl_ms);
                            hour.dirty = pidx_hour_changed_from_mirror(hour, Some(&mirror));
                            hour.disk_synced = !hour.dirty;
                            if hour.dirty {
                                mirror_after_load = Some(mirror);
                            } else {
                                remove_mirror = true;
                            }
                        } else {
                            hour.disk_synced = true;
                            remove_mirror = true;
                        }
                        hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                    }
                    None => {
                        let mut hour = empty_hour_state(
                            volume_id,
                            volume_root,
                            writer_id,
                            camera,
                            hour_key,
                            preview_dir,
                            hour_pidx_path,
                            PidxDiskBaselineState::KnownMissing,
                            now,
                            actual_ttl_ms,
                        );
                        hour.disk_synced = true;
                        state.hours.insert(key.clone(), hour);
                    }
                }
                if let Some(mirror) = mirror_after_load {
                    state.hour_disk_mirror.insert(key.clone(), mirror);
                } else if remove_mirror {
                    state.hour_disk_mirror.remove(key);
                }
                true
            } else {
                state.load_failures = state.load_failures.saturating_add(1);
                match state.hours.get_mut(key) {
                    Some(hour) => {
                        hour.disk_baseline = PidxDiskBaselineState::LoadFailed;
                        hour.disk_synced = false;
                        hour.expires_at_ms = expires_at(now, actual_ttl_ms);
                    }
                    None => {
                        state.hours.insert(
                            key.clone(),
                            empty_hour_state(
                                volume_id,
                                volume_root,
                                writer_id,
                                camera,
                                hour_key,
                                preview_dir,
                                hour_pidx_path,
                                PidxDiskBaselineState::LoadFailed,
                                now,
                                actual_ttl_ms,
                            ),
                        );
                    }
                }
                false
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn ensure_camera_loaded(
    env: Env<'_>,
    state: &mut PidxState,
    key: &CameraKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_pidx_path: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> bool {
    state.reads = state.reads.saturating_add(1);

    if let Some(camera_state) = state.cameras.get_mut(key) {
        if pidx_camera_needs_disk_read(camera_state) {
            // Fall through to disk load: partial Actual state is not authoritative.
        } else {
            state.hits = state.hits.saturating_add(1);
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
            return true;
        }
    }

    state.misses = state.misses.saturating_add(1);
    let existing = state.cameras.get(key).cloned();

    match load_camera_from_pidx(
        env,
        camera_pidx_path,
        volume_id,
        volume_root,
        writer_id,
        camera,
    ) {
        Ok((camera_state, header, _bytes)) => {
            let mut camera_state = camera_state;
            let disk_mirror = pidx_camera_disk_mirror_from_camera(
                &camera_state,
                &header,
                now,
                disk_mirror_ttl_ms,
            );
            if let Some(existing) = existing {
                camera_state.generation = camera_state.generation.max(existing.generation);
                camera_state.updated_ms = camera_state.updated_ms.max(existing.updated_ms);
                camera_state.expires_at_ms = camera_state.expires_at_ms.max(existing.expires_at_ms);
                for (hour_key, summary) in existing.hours {
                    camera_state.hours.insert(hour_key, summary);
                }
                for hour_key in existing.deleted_hours {
                    camera_state.deleted_hours.insert(hour_key);
                }
                camera_state.dirty = existing.dirty;
            }
            camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
            camera_state.disk_baseline = PidxDiskBaselineState::Present;
            camera_state.disk_generation = header.generation;
            if camera_state.dirty {
                camera_state.dirty =
                    pidx_camera_changed_from_mirror(&camera_state, Some(&disk_mirror));
                camera_state.disk_synced = !camera_state.dirty;
            } else {
                camera_state.disk_synced = true;
            }
            if camera_state.dirty {
                state.camera_disk_mirror.insert(key.clone(), disk_mirror);
            } else {
                state.camera_disk_mirror.remove(key);
            }
            state.cameras.insert(key.clone(), camera_state);
            true
        }
        Err(_reason) => {
            let baseline = pidx_failed_load_baseline(camera_pidx_path);
            if baseline == PidxDiskBaselineState::KnownMissing {
                let mut mirror_after_load = None;
                let mut remove_mirror = false;
                match state.cameras.get_mut(key) {
                    Some(camera_state) => {
                        camera_state.disk_baseline = PidxDiskBaselineState::KnownMissing;
                        if camera_state.dirty {
                            let mirror = pidx_empty_camera_disk_mirror(now, disk_mirror_ttl_ms);
                            camera_state.dirty =
                                pidx_camera_changed_from_mirror(camera_state, Some(&mirror));
                            camera_state.disk_synced = !camera_state.dirty;
                            if camera_state.dirty {
                                mirror_after_load = Some(mirror);
                            } else {
                                remove_mirror = true;
                            }
                        } else {
                            camera_state.disk_synced = true;
                            remove_mirror = true;
                        }
                        camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                    }
                    None => {
                        let mut camera_state = empty_camera_state(
                            volume_id,
                            volume_root,
                            writer_id,
                            camera,
                            camera_pidx_path,
                            PidxDiskBaselineState::KnownMissing,
                            now,
                            actual_ttl_ms,
                        );
                        camera_state.disk_synced = true;
                        state.cameras.insert(key.clone(), camera_state);
                    }
                }
                if let Some(mirror) = mirror_after_load {
                    state.camera_disk_mirror.insert(key.clone(), mirror);
                } else if remove_mirror {
                    state.camera_disk_mirror.remove(key);
                }
                true
            } else {
                state.load_failures = state.load_failures.saturating_add(1);
                match state.cameras.get_mut(key) {
                    Some(camera_state) => {
                        camera_state.disk_baseline = PidxDiskBaselineState::LoadFailed;
                        camera_state.disk_synced = false;
                        camera_state.expires_at_ms = expires_at(now, actual_ttl_ms);
                    }
                    None => {
                        state.cameras.insert(
                            key.clone(),
                            empty_camera_state(
                                volume_id,
                                volume_root,
                                writer_id,
                                camera,
                                camera_pidx_path,
                                PidxDiskBaselineState::LoadFailed,
                                now,
                                actual_ttl_ms,
                            ),
                        );
                    }
                }
                false
            }
        }
    }
}

fn ensure_hour_mirror_before_mutation(
    state: &mut PidxState,
    key: &HourKey,
    now: i64,
    disk_mirror_ttl_ms: i64,
) {
    if state.hour_disk_mirror.contains_key(key) {
        return;
    }

    if let Some(hour) = state.hours.get(key) {
        if hour.disk_synced {
            let mirror = match hour.disk_baseline {
                PidxDiskBaselineState::Present => pidx_hour_disk_mirror_from_hour_state(
                    hour,
                    hour.disk_generation,
                    now,
                    disk_mirror_ttl_ms,
                ),
                PidxDiskBaselineState::KnownMissing => {
                    pidx_empty_hour_disk_mirror(now, disk_mirror_ttl_ms)
                }
                PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed => return,
            };
            state.hour_disk_mirror.insert(key.clone(), mirror);
        }
    }
}

fn ensure_camera_mirror_before_mutation(
    state: &mut PidxState,
    key: &CameraKey,
    now: i64,
    disk_mirror_ttl_ms: i64,
) {
    if state.camera_disk_mirror.contains_key(key) {
        return;
    }

    if let Some(camera) = state.cameras.get(key) {
        if camera.disk_synced {
            let mirror = match camera.disk_baseline {
                PidxDiskBaselineState::Present => pidx_camera_disk_mirror_from_camera_state(
                    camera,
                    camera.disk_generation,
                    now,
                    disk_mirror_ttl_ms,
                ),
                PidxDiskBaselineState::KnownMissing => {
                    pidx_empty_camera_disk_mirror(now, disk_mirror_ttl_ms)
                }
                PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed => return,
            };
            state.camera_disk_mirror.insert(key.clone(), mirror);
        }
    }
}

fn pidx_hour_disk_mirror_from_hour(
    hour: &PidxHourState,
    header: &PidxHeader,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxHourDiskMirror {
    pidx_hour_disk_mirror_from_hour_state(hour, header.generation, now, disk_mirror_ttl_ms)
}

fn pidx_hour_disk_mirror_from_hour_state(
    hour: &PidxHourState,
    generation: u64,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxHourDiskMirror {
    let previews = if hour.deleted {
        HashMap::new()
    } else {
        hour.previews.clone()
    };
    let bytes = previews.len() as u64;
    PidxHourDiskMirror {
        generation,
        previews,
        bytes,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

fn pidx_empty_hour_disk_mirror(now: i64, disk_mirror_ttl_ms: i64) -> PidxHourDiskMirror {
    PidxHourDiskMirror {
        generation: 0,
        previews: HashMap::new(),
        bytes: 0,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

fn pidx_camera_disk_mirror_from_camera(
    camera: &PidxCameraState,
    header: &PidxHeader,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxCameraDiskMirror {
    pidx_camera_disk_mirror_from_camera_state(camera, header.generation, now, disk_mirror_ttl_ms)
}

fn pidx_camera_disk_mirror_from_camera_state(
    camera: &PidxCameraState,
    generation: u64,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxCameraDiskMirror {
    PidxCameraDiskMirror {
        generation,
        hours: camera.hours.clone(),
        bytes: camera.hours.len() as u64,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

fn pidx_empty_camera_disk_mirror(now: i64, disk_mirror_ttl_ms: i64) -> PidxCameraDiskMirror {
    PidxCameraDiskMirror {
        generation: 0,
        hours: HashMap::new(),
        bytes: 0,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

#[allow(clippy::too_many_arguments)]
fn empty_hour_state(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    hour_key: &str,
    preview_dir: &str,
    hour_pidx_path: &str,
    disk_baseline: PidxDiskBaselineState,
    now: i64,
    actual_ttl_ms: i64,
) -> PidxHourState {
    PidxHourState {
        volume_id: volume_id.to_string(),
        volume_root: volume_root.to_string(),
        writer_id: writer_id.to_string(),
        camera: camera.to_string(),
        hour_key: hour_key.to_string(),
        preview_dir: preview_dir.to_string(),
        hour_pidx_path: hour_pidx_path.to_string(),
        previews: HashMap::new(),
        generation: 0,
        disk_generation: 0,
        dirty: false,
        disk_synced: false,
        disk_baseline,
        deleted: false,
        updated_ms: now,
        expires_at_ms: expires_at(now, actual_ttl_ms),
    }
}

#[allow(clippy::too_many_arguments)]
fn empty_camera_state(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_pidx_path: &str,
    disk_baseline: PidxDiskBaselineState,
    now: i64,
    actual_ttl_ms: i64,
) -> PidxCameraState {
    PidxCameraState {
        volume_id: volume_id.to_string(),
        volume_root: volume_root.to_string(),
        writer_id: writer_id.to_string(),
        camera: camera.to_string(),
        camera_pidx_path: camera_pidx_path.to_string(),
        hours: HashMap::new(),
        deleted_hours: HashSet::new(),
        generation: 0,
        disk_generation: 0,
        dirty: false,
        disk_synced: false,
        disk_baseline,
        updated_ms: now,
        expires_at_ms: expires_at(now, actual_ttl_ms),
    }
}

#[allow(clippy::too_many_arguments)]
fn load_hour_from_pidx(
    env: Env<'_>,
    path: &str,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    hour_key: &str,
    preview_dir: &str,
) -> Result<(PidxHourState, PidxHeader, u64), String> {
    let (header, terms, bytes) = load_pidx_record_terms(env, path, PIDX_KIND_HOUR)?;
    let mut hour = empty_hour_state(
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_dir,
        path,
        PidxDiskBaselineState::Unknown,
        now_ms(),
        DEFAULT_PIDX_ACTUAL_TTL_MS,
    );

    for term in terms {
        apply_hour_record(&mut hour, term);
    }
    hour.disk_generation = header.generation;
    hour.generation = header.generation;
    hour.disk_synced = true;
    hour.disk_baseline = PidxDiskBaselineState::Present;
    Ok((hour, header, bytes))
}

fn load_camera_from_pidx(
    env: Env<'_>,
    path: &str,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
) -> Result<(PidxCameraState, PidxHeader, u64), String> {
    let (header, terms, bytes) = load_pidx_record_terms(env, path, PIDX_KIND_CAMERA)?;
    let mut camera_state = empty_camera_state(
        volume_id,
        volume_root,
        writer_id,
        camera,
        path,
        PidxDiskBaselineState::Unknown,
        now_ms(),
        DEFAULT_PIDX_ACTUAL_TTL_MS,
    );

    for term in terms {
        apply_camera_record(&mut camera_state, term);
    }
    camera_state.disk_generation = header.generation;
    camera_state.generation = header.generation;
    camera_state.disk_synced = true;
    camera_state.disk_baseline = PidxDiskBaselineState::Present;
    Ok((camera_state, header, bytes))
}

fn apply_hour_record(hour: &mut PidxHourState, record: Term<'_>) {
    let Some(kind) = record_atom(record, atoms::type_atom()) else {
        return;
    };

    if kind == atoms::snapshot() {
        if let Ok(index) = record.map_get(atoms::index()) {
            apply_hour_snapshot(hour, index);
        }
    } else if kind == atoms::upsert_preview() {
        if let Ok(entry_term) = record.map_get(atoms::entry()) {
            if let Some(entry) = preview_entry_from_term(entry_term) {
                hour.previews
                    .insert((entry.unix_ms, entry.format.clone()), entry);
            }
        }
    }
}

fn apply_camera_record(camera: &mut PidxCameraState, record: Term<'_>) {
    let Some(kind) = record_atom(record, atoms::type_atom()) else {
        return;
    };

    if kind == atoms::snapshot() {
        if let Ok(index) = record.map_get(atoms::index()) {
            apply_camera_snapshot(camera, index);
        }
    } else if kind == atoms::upsert_hour() {
        if let (Some(hour_key), Ok(summary_term)) = (
            record_string(record, atoms::hour_key()),
            record.map_get(atoms::summary()),
        ) {
            if let Some(summary) = hour_summary_from_term(summary_term, &camera.writer_id) {
                camera.hours.insert(hour_key, summary);
            }
        }
    } else if kind == atoms::upsert_preview() {
        if let (Some(hour_key), Ok(entry_term)) = (
            record_string(record, atoms::hour_key()),
            record.map_get(atoms::entry()),
        ) {
            if let Some(entry) = preview_entry_from_term(entry_term) {
                let existing = camera.hours.get(&hour_key).cloned();
                let summary = upsert_preview_summary(existing, record, &entry, &camera.writer_id);
                camera.hours.insert(hour_key, summary);
            }
        }
    } else if kind == atoms::delete_hours() {
        if let Ok(hour_keys_term) = record.map_get(atoms::hour_keys()) {
            if let Ok(hour_keys) = hour_keys_term.decode::<Vec<String>>() {
                for hour_key in hour_keys {
                    camera.hours.remove(&hour_key);
                    camera.deleted_hours.insert(hour_key);
                }
            }
        }
    }
}

fn apply_hour_snapshot(hour: &mut PidxHourState, index: Term<'_>) {
    if let Some(volume_id) = record_string(index, atoms::volume_id()) {
        hour.volume_id = volume_id;
    }
    if let Some(writer_id) = record_string(index, atoms::writer_id()) {
        hour.writer_id = writer_id;
    }
    if let Some(camera) = record_string(index, atoms::camera()) {
        hour.camera = camera;
    }
    if let Some(hour_key) = record_string(index, atoms::hour_key()) {
        hour.hour_key = hour_key;
    }
    if let Some(preview_dir) = record_string(index, atoms::preview_dir()) {
        hour.preview_dir = preview_dir;
    }

    if let Ok(previews_term) = index.map_get(atoms::previews()) {
        if let Ok(previews) = previews_term.decode::<Vec<Term>>() {
            hour.previews.clear();
            for term in previews {
                if let Some(entry) = preview_entry_from_term(term) {
                    hour.previews
                        .insert((entry.unix_ms, entry.format.clone()), entry);
                }
            }
        }
    }
}

fn apply_camera_snapshot(camera: &mut PidxCameraState, index: Term<'_>) {
    if let Some(volume_id) = record_string(index, atoms::volume_id()) {
        camera.volume_id = volume_id;
    }
    if let Some(writer_id) = record_string(index, atoms::writer_id()) {
        camera.writer_id = writer_id;
    }
    if let Some(camera_name) = record_string(index, atoms::camera()) {
        camera.camera = camera_name;
    }

    if let Ok(hours_term) = index.map_get(atoms::hours()) {
        if let Some(hours) = camera_hours_from_term(hours_term, &camera.writer_id) {
            camera.hours = hours;
        }
    }
}

fn camera_hours_from_term(
    term: Term<'_>,
    writer_id: &str,
) -> Option<HashMap<String, PreviewHourSummary>> {
    let iterator = rustler::types::MapIterator::new(term)?;
    let mut hours = HashMap::new();

    for (key_term, value_term) in iterator {
        let hour_key = key_term.decode::<String>().ok()?;
        if let Ok(list) = value_term.decode::<Vec<Term>>() {
            if let Some(summary_term) = list.into_iter().next() {
                if let Some(summary) = hour_summary_from_term(summary_term, writer_id) {
                    hours.insert(hour_key, summary);
                }
            }
        } else if let Some(summary) = hour_summary_from_term(value_term, writer_id) {
            hours.insert(hour_key, summary);
        }
    }

    Some(hours)
}

fn preview_entry_from_term(term: Term<'_>) -> Option<PreviewEntry> {
    let unix_ms = record_i64(term, atoms::unix_ms())?;
    let format = record_format(term, atoms::format())?;
    let path = record_string(term, atoms::path())?;

    Some(PreviewEntry {
        unix_ms,
        format,
        path,
        status: preview_status_from_term(term),
        source_segment_unix_ms: record_i64(term, atoms::source_segment_unix_ms()),
        source_segment_path: record_string(term, atoms::source_segment_path()),
        settings_hash: record_string(term, atoms::settings_hash()),
        size: record_u64(term, atoms::size()),
    })
}

fn hour_summary_from_term(term: Term<'_>, writer_id: &str) -> Option<PreviewHourSummary> {
    let hour_key = record_string(term, atoms::hour_key())?;
    let preview_dir = record_string(term, atoms::preview_dir()).unwrap_or_default();
    let index_file = record_string(term, atoms::index_file())
        .unwrap_or_else(|| preview_hour_filename(writer_id));
    let counts = term.map_get(atoms::counts()).ok();
    let latest = term.map_get(atoms::latest_by_format()).ok();

    Some(PreviewHourSummary {
        hour_key,
        preview_dir,
        index_file,
        counts_mp4: counts
            .and_then(|counts| record_u64(counts, atoms::mp4()))
            .unwrap_or(0),
        counts_jpg: counts
            .and_then(|counts| record_u64(counts, atoms::jpg()))
            .unwrap_or(0),
        from_unix_ms: record_i64(term, atoms::from_unix_ms()),
        to_unix_ms: record_i64(term, atoms::to_unix_ms()),
        latest_mp4: latest
            .and_then(|latest| latest.map_get(atoms::mp4()).ok())
            .and_then(preview_entry_from_term),
        latest_jpg: latest
            .and_then(|latest| latest.map_get(atoms::jpg()).ok())
            .and_then(preview_entry_from_term),
        generation: record_u64(term, atoms::generation()).unwrap_or(0),
    })
}

fn upsert_preview_summary(
    existing: Option<PreviewHourSummary>,
    record: Term<'_>,
    entry: &PreviewEntry,
    writer_id: &str,
) -> PreviewHourSummary {
    let mut summary = existing.unwrap_or_else(|| PreviewHourSummary {
        hour_key: record_string(record, atoms::hour_key()).unwrap_or_default(),
        preview_dir: record_string(record, atoms::preview_dir()).unwrap_or_default(),
        index_file: preview_hour_filename(writer_id),
        counts_mp4: 0,
        counts_jpg: 0,
        from_unix_ms: None,
        to_unix_ms: None,
        latest_mp4: None,
        latest_jpg: None,
        generation: 0,
    });

    if entry.format == "mp4" {
        summary.counts_mp4 = summary.counts_mp4.saturating_add(1);
        if summary
            .latest_mp4
            .as_ref()
            .map(|current| entry.unix_ms >= current.unix_ms)
            .unwrap_or(true)
        {
            summary.latest_mp4 = Some(entry.clone());
        }
    } else if entry.format == "jpg" {
        summary.counts_jpg = summary.counts_jpg.saturating_add(1);
        if summary
            .latest_jpg
            .as_ref()
            .map(|current| entry.unix_ms >= current.unix_ms)
            .unwrap_or(true)
        {
            summary.latest_jpg = Some(entry.clone());
        }
    }
    summary.from_unix_ms = Some(
        summary
            .from_unix_ms
            .map(|value| value.min(entry.unix_ms))
            .unwrap_or(entry.unix_ms),
    );
    summary.to_unix_ms = Some(
        summary
            .to_unix_ms
            .map(|value| value.max(entry.unix_ms))
            .unwrap_or(entry.unix_ms),
    );
    summary
}

fn load_pidx_record_terms<'a>(
    env: Env<'a>,
    path: &str,
    kind_id: u8,
) -> Result<(PidxHeader, Vec<Term<'a>>, u64), String> {
    let body = fs::read(path).map_err(|error| error.to_string())?;
    let header = decode_best_header(&body, kind_id).ok_or_else(|| "bad_pidx_header".to_string())?;
    let limit = header.committed_offset.min(body.len() as u64) as usize;
    let mut offset = PIDX_DATA_OFFSET;
    let mut records = Vec::new();

    while offset < limit {
        if offset + 28 > limit {
            break;
        }
        if &body[offset..offset + 8] != PIDX_RECORD_MAGIC {
            break;
        }
        let version = u16::from_be_bytes([body[offset + 8], body[offset + 9]]);
        let record_kind = body[offset + 10];
        let payload_len = u32::from_be_bytes([
            body[offset + 20],
            body[offset + 21],
            body[offset + 22],
            body[offset + 23],
        ]) as usize;
        let payload_crc = u32::from_be_bytes([
            body[offset + 24],
            body[offset + 25],
            body[offset + 26],
            body[offset + 27],
        ]);
        let payload_offset = offset + 28;
        let next_offset = payload_offset.saturating_add(payload_len);

        if version != PIDX_VERSION || record_kind != kind_id || next_offset > limit {
            break;
        }

        let payload = &body[payload_offset..next_offset];
        if crc32fast::hash(payload) != payload_crc {
            break;
        }

        if let Some((term, _read)) = env.binary_to_term(payload) {
            records.push(term);
        }
        offset = next_offset;
    }

    Ok((header, records, body.len() as u64))
}

fn decode_best_header(body: &[u8], kind_id: u8) -> Option<PidxHeader> {
    let first = decode_header(body.get(0..PIDX_HEADER_SIZE)?, kind_id);
    let second = decode_header(body.get(PIDX_HEADER_SIZE..PIDX_DATA_OFFSET)?, kind_id);

    match (first, second) {
        (Some(header), Some(_alternate)) => Some(header),
        (Some(header), None) | (None, Some(header)) => Some(header),
        (None, None) => None,
    }
}

fn decode_header(header: &[u8], kind_id: u8) -> Option<PidxHeader> {
    if header.len() < PIDX_HEADER_SIZE || &header[0..16] != PIDX_HEADER_MAGIC {
        return None;
    }
    let version = u16::from_be_bytes([header[16], header[17]]);
    let found_kind = header[18];
    let slot = header[19];
    let generation = u64::from_be_bytes(header[20..28].try_into().ok()?);
    let record_count = u64::from_be_bytes(header[36..44].try_into().ok()?);
    let committed_offset = u64::from_be_bytes(header[44..52].try_into().ok()?);
    let crc = u32::from_be_bytes(header[52..56].try_into().ok()?);

    if version != PIDX_VERSION
        || found_kind != kind_id
        || slot > 1
        || committed_offset < PIDX_DATA_OFFSET as u64
    {
        return None;
    }

    if crc32fast::hash(&header[0..52]) != crc {
        return None;
    }

    Some(PidxHeader {
        generation,
        record_count,
        committed_offset,
    })
}

fn prepare_hour_snapshot(
    env: Env<'_>,
    hour: &PidxHourState,
) -> Result<PidxPreparedSnapshot, String> {
    let index = hour_index_term(env, hour).map_err(|_| "encode_hour_index".to_string())?;
    prepare_snapshot(
        env,
        &hour.hour_pidx_path,
        PIDX_KIND_HOUR,
        hour.generation,
        index,
    )
}

fn prepare_camera_snapshot(
    env: Env<'_>,
    camera: &PidxCameraState,
) -> Result<PidxPreparedSnapshot, String> {
    let index = camera_index_term(env, camera).map_err(|_| "encode_camera_index".to_string())?;
    prepare_snapshot(
        env,
        &camera.camera_pidx_path,
        PIDX_KIND_CAMERA,
        camera.generation,
        index,
    )
}

fn prepare_snapshot(
    env: Env<'_>,
    path: &str,
    kind_id: u8,
    generation: u64,
    index: Term<'_>,
) -> Result<PidxPreparedSnapshot, String> {
    let record = Term::map_new(env)
        .map_put(atoms::type_atom(), atoms::snapshot())
        .map_err(|_| "record_type".to_string())?
        .map_put(atoms::index(), index)
        .map_err(|_| "record_index".to_string())?;
    let payload = record.to_binary();
    let record_bytes = encode_record(kind_id, generation, payload.as_slice());
    let committed_offset = PIDX_DATA_OFFSET + record_bytes.len();
    let header_bytes = encode_header(
        kind_id,
        0,
        generation,
        1,
        committed_offset as u64,
        now_unix(),
    );
    let empty_header = vec![0_u8; PIDX_HEADER_SIZE];
    let mut body = Vec::with_capacity(committed_offset);
    body.extend_from_slice(&header_bytes);
    body.extend_from_slice(&empty_header);
    body.extend_from_slice(&record_bytes);

    Ok(PidxPreparedSnapshot {
        path: PathBuf::from(path),
        body,
        header: PidxHeader {
            generation,
            record_count: 1,
            committed_offset: committed_offset as u64,
        },
    })
}

fn write_prepared_snapshot(snapshot: &PidxPreparedSnapshot) -> Result<(), String> {
    if let Some(parent) = snapshot.path.parent() {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    let tmp_path = tmp_path(&snapshot.path);
    fs::write(&tmp_path, &snapshot.body).map_err(|error| error.to_string())?;
    fs::rename(&tmp_path, &snapshot.path).map_err(|error| error.to_string())
}

fn encode_record(kind_id: u8, sequence: u64, payload: &[u8]) -> Vec<u8> {
    let mut record = Vec::with_capacity(28 + payload.len());
    record.extend_from_slice(PIDX_RECORD_MAGIC);
    record.extend_from_slice(&PIDX_VERSION.to_be_bytes());
    record.push(kind_id);
    record.push(0);
    record.extend_from_slice(&sequence.to_be_bytes());
    record.extend_from_slice(&(payload.len() as u32).to_be_bytes());
    record.extend_from_slice(&crc32fast::hash(payload).to_be_bytes());
    record.extend_from_slice(payload);
    record
}

fn encode_header(
    kind_id: u8,
    slot: u8,
    generation: u64,
    record_count: u64,
    committed_offset: u64,
    updated_at_unix: i64,
) -> Vec<u8> {
    let mut prefix = Vec::with_capacity(52);
    prefix.extend_from_slice(PIDX_HEADER_MAGIC);
    prefix.extend_from_slice(&PIDX_VERSION.to_be_bytes());
    prefix.push(kind_id);
    prefix.push(slot);
    prefix.extend_from_slice(&generation.to_be_bytes());
    prefix.extend_from_slice(&updated_at_unix.to_be_bytes());
    prefix.extend_from_slice(&record_count.to_be_bytes());
    prefix.extend_from_slice(&committed_offset.to_be_bytes());
    let crc = crc32fast::hash(&prefix);
    let mut header = Vec::with_capacity(PIDX_HEADER_SIZE);
    header.extend_from_slice(&prefix);
    header.extend_from_slice(&crc.to_be_bytes());
    header.resize(PIDX_HEADER_SIZE, 0);
    header
}

fn hour_index_term<'a>(env: Env<'a>, hour: &PidxHourState) -> NifResult<Term<'a>> {
    let previews = sorted_previews(&hour.previews)
        .iter()
        .map(|entry| preview_entry_term(env, entry))
        .collect::<NifResult<Vec<_>>>()?;
    let summary = hour_summary(hour);
    Term::map_new(env)
        .map_put(atoms::version(), 1_u64)?
        .map_put(atoms::volume_id(), hour.volume_id.clone())?
        .map_put(atoms::writer_id(), hour.writer_id.clone())?
        .map_put(atoms::camera(), hour.camera.clone())?
        .map_put(atoms::hour_key(), hour.hour_key.clone())?
        .map_put(atoms::updated_at_unix(), now_unix())?
        .map_put(atoms::preview_dir(), hour.preview_dir.clone())?
        .map_put(
            atoms::counts(),
            counts_term(env, summary.counts_mp4, summary.counts_jpg)?,
        )?
        .map_put_optional_i64(atoms::from_unix_ms(), summary.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), summary.to_unix_ms)?
        .map_put(
            atoms::latest_by_format(),
            latest_by_format_term(env, &summary)?,
        )?
        .map_put(atoms::previews(), previews)
}

fn camera_index_term<'a>(env: Env<'a>, camera: &PidxCameraState) -> NifResult<Term<'a>> {
    let mut hours_term = Term::map_new(env);
    for (hour_key, summary) in camera.hours.iter() {
        let summary = hour_summary_term(env, summary)?;
        hours_term = hours_term.map_put(hour_key.clone(), vec![summary])?;
    }
    let totals = camera_totals(&camera.hours);

    Term::map_new(env)
        .map_put(atoms::version(), 1_u64)?
        .map_put(atoms::volume_id(), camera.volume_id.clone())?
        .map_put(atoms::writer_id(), camera.writer_id.clone())?
        .map_put(atoms::camera(), camera.camera.clone())?
        .map_put(atoms::updated_at_unix(), now_unix())?
        .map_put(atoms::hour_count(), camera.hours.len() as u64)?
        .map_put(atoms::preview_count(), totals.preview_count)?
        .map_put_optional_i64(atoms::from_unix_ms(), totals.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), totals.to_unix_ms)?
        .map_put(
            atoms::latest_by_format(),
            latest_camera_by_format_term(env, &camera.hours)?,
        )?
        .map_put(atoms::hours(), hours_term)
}

fn hour_summary_term<'a>(env: Env<'a>, summary: &PreviewHourSummary) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put(atoms::hour_key(), summary.hour_key.clone())?
        .map_put(atoms::preview_dir(), summary.preview_dir.clone())?
        .map_put(atoms::index_file(), summary.index_file.clone())?
        .map_put_optional_i64(atoms::from_unix_ms(), summary.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), summary.to_unix_ms)?
        .map_put(
            atoms::counts(),
            counts_term(env, summary.counts_mp4, summary.counts_jpg)?,
        )?
        .map_put(
            atoms::latest_by_format(),
            latest_by_format_term(env, summary)?,
        )?
        .map_put(atoms::generation(), summary.generation)
}

fn preview_entry_term<'a>(env: Env<'a>, entry: &PreviewEntry) -> NifResult<Term<'a>> {
    let format = format_atom(&entry.format);
    let mut term = Term::map_new(env)
        .map_put(atoms::unix_ms(), entry.unix_ms)?
        .map_put(atoms::format(), format)?
        .map_put(atoms::path(), entry.path.clone())?
        .map_put(atoms::status(), entry.status.clone())?;

    if let Some(value) = entry.source_segment_unix_ms {
        term = term.map_put(atoms::source_segment_unix_ms(), value)?;
    }
    if let Some(value) = &entry.source_segment_path {
        term = term.map_put(atoms::source_segment_path(), value.clone())?;
    }
    if let Some(value) = &entry.settings_hash {
        term = term.map_put(atoms::settings_hash(), value.clone())?;
    }
    if let Some(value) = entry.size {
        term = term.map_put(atoms::size(), value)?;
    }
    Ok(term)
}

fn pidx_retention_plan_term<'a>(
    env: Env<'a>,
    tasks: Vec<PidxRetentionPlanTask>,
) -> NifResult<Term<'a>> {
    let terms = tasks
        .into_iter()
        .map(|task| {
            let mut term = Term::map_new(env)
                .map_put("type", "file")?
                .map_put("path", task.path.clone())?
                .map_put("metric", "preview_file")?
                .map_put("source", "pidx_actual_retention_plan")?
                .map_put("volumeId", task.volume_id)?
                .map_put("volumeRoot", task.volume_root)?
                .map_put("writerId", task.writer_id)?
                .map_put("camera", task.camera)?
                .map_put("hourKey", task.hour_key)?
                .map_put("previewFormat", task.format)?
                .map_put("previewUnixMs", task.unix_ms)?
                .map_put("pidxActual", true)?
                .map_put("pidxDeleteTaskId", task.path)?;

            term = match task.bytes {
                Some(bytes) if bytes > 0 => term.map_put("bytes", bytes)?,
                _other => term.map_put("bytes", "unknown")?,
            };

            Ok(term)
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

fn counts_term<'a>(env: Env<'a>, mp4: u64, jpg: u64) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put(atoms::mp4(), mp4)?
        .map_put(atoms::jpg(), jpg)
}

fn latest_by_format_term<'a>(env: Env<'a>, summary: &PreviewHourSummary) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env);
    if let Some(entry) = &summary.latest_mp4 {
        term = term.map_put(atoms::mp4(), preview_entry_term(env, entry)?)?;
    }
    if let Some(entry) = &summary.latest_jpg {
        term = term.map_put(atoms::jpg(), preview_entry_term(env, entry)?)?;
    }
    Ok(term)
}

fn latest_camera_by_format_term<'a>(
    env: Env<'a>,
    hours: &HashMap<String, PreviewHourSummary>,
) -> NifResult<Term<'a>> {
    let mut latest_mp4: Option<PreviewEntry> = None;
    let mut latest_jpg: Option<PreviewEntry> = None;

    for summary in hours.values() {
        if let Some(entry) = &summary.latest_mp4 {
            if latest_mp4
                .as_ref()
                .map(|current| entry.unix_ms >= current.unix_ms)
                .unwrap_or(true)
            {
                latest_mp4 = Some(entry.clone());
            }
        }
        if let Some(entry) = &summary.latest_jpg {
            if latest_jpg
                .as_ref()
                .map(|current| entry.unix_ms >= current.unix_ms)
                .unwrap_or(true)
            {
                latest_jpg = Some(entry.clone());
            }
        }
    }

    let summary = PreviewHourSummary {
        hour_key: String::new(),
        preview_dir: String::new(),
        index_file: String::new(),
        counts_mp4: 0,
        counts_jpg: 0,
        from_unix_ms: None,
        to_unix_ms: None,
        latest_mp4,
        latest_jpg,
        generation: 0,
    };
    latest_by_format_term(env, &summary)
}

fn latest_preview_from_actual(
    state: &PidxState,
    camera: &str,
    format: &str,
) -> Option<PidxPreviewLookup> {
    let mut best: Option<PidxPreviewLookup> = None;

    for (key, camera_state) in state.cameras.iter() {
        if key.camera != camera {
            continue;
        }

        for entry in camera_state
            .hours
            .values()
            .filter_map(|summary| summary_latest_entry(summary, format))
        {
            update_latest_preview_candidate(&mut best, &camera_state.volume_root, entry);
        }
    }

    for (key, hour) in state.hours.iter() {
        if key.camera != camera || hour.deleted {
            continue;
        }

        for entry in hour
            .previews
            .values()
            .filter(|entry| entry.format == format && preview_entry_present(entry))
        {
            update_latest_preview_candidate(&mut best, &hour.volume_root, entry);
        }
    }

    best
}

fn nearest_preview_from_actual(
    state: &PidxState,
    camera: &str,
    requested_unix_ms: i64,
    format: &str,
    window_ms: i64,
) -> Option<PidxPreviewLookup> {
    let mut best: Option<(PidxPreviewLookup, i64)> = None;

    for (key, camera_state) in state.cameras.iter() {
        if key.camera != camera {
            continue;
        }

        for entry in camera_state
            .hours
            .values()
            .filter_map(|summary| summary_latest_entry(summary, format))
        {
            update_nearest_preview_candidate(
                &mut best,
                &camera_state.volume_root,
                entry,
                requested_unix_ms,
                window_ms,
            );
        }
    }

    for (key, hour) in state.hours.iter() {
        if key.camera != camera || hour.deleted {
            continue;
        }

        for entry in hour
            .previews
            .values()
            .filter(|entry| entry.format == format && preview_entry_present(entry))
        {
            update_nearest_preview_candidate(
                &mut best,
                &hour.volume_root,
                entry,
                requested_unix_ms,
                window_ms,
            );
        }
    }

    best.map(|(candidate, _distance)| candidate)
}

fn summary_latest_entry<'a>(
    summary: &'a PreviewHourSummary,
    format: &str,
) -> Option<&'a PreviewEntry> {
    let entry = if format == "mp4" {
        summary.latest_mp4.as_ref()
    } else {
        summary.latest_jpg.as_ref()
    }?;

    if preview_entry_present(entry) {
        Some(entry)
    } else {
        None
    }
}

fn update_latest_preview_candidate(
    best: &mut Option<PidxPreviewLookup>,
    volume_root: &str,
    entry: &PreviewEntry,
) {
    let replace = best
        .as_ref()
        .map(|current| entry.unix_ms >= current.unix_ms)
        .unwrap_or(true);

    if replace {
        *best = Some(PidxPreviewLookup {
            unix_ms: entry.unix_ms,
            path: absolute_from_root(volume_root, &entry.path),
        });
    }
}

fn update_nearest_preview_candidate(
    best: &mut Option<(PidxPreviewLookup, i64)>,
    volume_root: &str,
    entry: &PreviewEntry,
    requested_unix_ms: i64,
    window_ms: i64,
) {
    let distance = preview_distance_ms(entry.unix_ms, requested_unix_ms);
    if distance > window_ms {
        return;
    }

    let replace = best
        .as_ref()
        .map(|(current, current_distance)| {
            distance < *current_distance
                || (distance == *current_distance && entry.unix_ms > current.unix_ms)
        })
        .unwrap_or(true);

    if replace {
        *best = Some((
            PidxPreviewLookup {
                unix_ms: entry.unix_ms,
                path: absolute_from_root(volume_root, &entry.path),
            },
            distance,
        ));
    }
}

fn preview_distance_ms(left: i64, right: i64) -> i64 {
    let distance = (left as i128 - right as i128).abs();
    distance.min(i64::MAX as i128) as i64
}

fn hour_summary(hour: &PidxHourState) -> PreviewHourSummary {
    let previews = sorted_previews(&hour.previews)
        .into_iter()
        .filter(preview_entry_present)
        .collect::<Vec<_>>();
    let counts_mp4 = previews
        .iter()
        .filter(|entry| entry.format == "mp4")
        .count() as u64;
    let counts_jpg = previews
        .iter()
        .filter(|entry| entry.format == "jpg")
        .count() as u64;
    let from_unix_ms = previews.iter().map(|entry| entry.unix_ms).min();
    let to_unix_ms = previews.iter().map(|entry| entry.unix_ms).max();
    let latest_mp4 = previews
        .iter()
        .filter(|entry| entry.format == "mp4")
        .max_by_key(|entry| entry.unix_ms)
        .cloned();
    let latest_jpg = previews
        .iter()
        .filter(|entry| entry.format == "jpg")
        .max_by_key(|entry| entry.unix_ms)
        .cloned();

    PreviewHourSummary {
        hour_key: hour.hour_key.clone(),
        preview_dir: hour.preview_dir.clone(),
        index_file: preview_hour_filename(&hour.writer_id),
        counts_mp4,
        counts_jpg,
        from_unix_ms,
        to_unix_ms,
        latest_mp4,
        latest_jpg,
        generation: hour.generation,
    }
}

fn preview_entry_present(entry: &PreviewEntry) -> bool {
    matches!(entry.status.as_str(), "ready" | "present")
}

struct CameraTotals {
    preview_count: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
}

fn camera_totals(hours: &HashMap<String, PreviewHourSummary>) -> CameraTotals {
    CameraTotals {
        preview_count: hours.values().fold(0_u64, |acc, summary| {
            acc.saturating_add(summary.counts_mp4)
                .saturating_add(summary.counts_jpg)
        }),
        from_unix_ms: hours
            .values()
            .filter_map(|summary| summary.from_unix_ms)
            .min(),
        to_unix_ms: hours
            .values()
            .filter_map(|summary| summary.to_unix_ms)
            .max(),
    }
}

fn sorted_previews(previews: &HashMap<(i64, String), PreviewEntry>) -> Vec<PreviewEntry> {
    let mut entries = previews.values().cloned().collect::<Vec<_>>();
    entries.sort_by(|left, right| {
        (left.unix_ms, left.format.as_str(), left.path.as_str()).cmp(&(
            right.unix_ms,
            right.format.as_str(),
            right.path.as_str(),
        ))
    });
    entries
}

trait MapPutOptional<'a> {
    fn map_put_optional_i64(self, key: Atom, value: Option<i64>) -> NifResult<Term<'a>>;
}

impl<'a> MapPutOptional<'a> for Term<'a> {
    fn map_put_optional_i64(self, key: Atom, value: Option<i64>) -> NifResult<Term<'a>> {
        match value {
            Some(value) => self.map_put(key, value),
            None => Ok(self),
        }
    }
}

fn materialize_result_term<'a>(
    env: Env<'a>,
    result: &PidxMaterializeResult,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("attempted", result.attempted)?
        .map_put("written", result.written)?
        .map_put("failed", result.failed)?
        .map_put("errors", result.errors.clone())
}

fn preview_lookup_term<'a>(env: Env<'a>, result: Option<PidxPreviewLookup>) -> NifResult<Term<'a>> {
    match result {
        Some(result) => Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("path", result.path)?
            .map_put("unixMs", result.unix_ms)?),
        None => Ok(Term::map_new(env)
            .map_put("status", "missing")?
            .map_put("path", "")?),
    }
}

fn record_atom(term: Term<'_>, key: Atom) -> Option<Atom> {
    term.map_get(key).ok()?.decode::<Atom>().ok()
}

fn record_string(term: Term<'_>, key: Atom) -> Option<String> {
    term.map_get(key).ok()?.decode::<String>().ok()
}

fn record_i64(term: Term<'_>, key: Atom) -> Option<i64> {
    term.map_get(key).ok()?.decode::<i64>().ok()
}

fn record_u64(term: Term<'_>, key: Atom) -> Option<u64> {
    term.map_get(key).ok().and_then(|term| {
        term.decode::<u64>().ok().or_else(|| {
            term.decode::<i64>()
                .ok()
                .and_then(|v| u64::try_from(v).ok())
        })
    })
}

fn preview_status_from_term(term: Term<'_>) -> String {
    if let Ok(status_term) = term.map_get(atoms::status()) {
        if let Ok(status) = status_term.decode::<String>() {
            return normalize_status(&status);
        }
        if let Ok(atom) = status_term.decode::<Atom>() {
            if atom == atoms::ready() {
                return "ready".to_string();
            }
        }
    }

    "ready".to_string()
}

fn normalize_status(status: &str) -> String {
    match status {
        "ready" | "present" | "delete_pending" => status.to_string(),
        _other => "ready".to_string(),
    }
}

fn record_format(term: Term<'_>, key: Atom) -> Option<String> {
    let term = term.map_get(key).ok()?;
    if let Ok(value) = term.decode::<String>() {
        return Some(normalize_format(&value));
    }
    let atom = term.decode::<Atom>().ok()?;
    if atom == atoms::mp4() {
        Some("mp4".to_string())
    } else if atom == atoms::jpg() {
        Some("jpg".to_string())
    } else {
        None
    }
}

fn format_atom(format: &str) -> Atom {
    if format == "mp4" {
        atoms::mp4()
    } else {
        atoms::jpg()
    }
}

fn normalize_format(format: &str) -> String {
    match format {
        "mp4" => "mp4".to_string(),
        _ => "jpg".to_string(),
    }
}

fn preview_hour_filename(writer_id: &str) -> String {
    index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
}

fn preview_camera_filename(writer_id: &str) -> String {
    index_filename(
        ".preview_camera_index.pidx",
        ".preview_camera_index.",
        ".pidx",
        writer_id,
    )
}

fn index_filename(base: &str, prefix: &str, suffix: &str, writer_id: &str) -> String {
    let writer_id = writer_id.trim();
    if writer_id.is_empty() {
        base.to_string()
    } else {
        format!("{}{}{}", prefix, writer_id, suffix)
    }
}

fn preview_hour_pidx_path(preview_dir: &str, writer_id: &str) -> String {
    Path::new(preview_dir)
        .join(preview_hour_filename(writer_id))
        .to_string_lossy()
        .to_string()
}

fn preview_camera_pidx_path(volume_root: &str, camera: &str, writer_id: &str) -> String {
    Path::new(volume_root)
        .join("segments")
        .join(camera)
        .join(preview_camera_filename(writer_id))
        .to_string_lossy()
        .to_string()
}

fn parent_dir_string(path: &str) -> String {
    Path::new(path)
        .parent()
        .unwrap_or_else(|| Path::new(""))
        .to_string_lossy()
        .to_string()
}

fn relative_to_root(volume_root: &str, path: &str) -> String {
    let root = Path::new(volume_root);
    let path = Path::new(path);
    path.strip_prefix(root)
        .unwrap_or(path)
        .to_string_lossy()
        .trim_start_matches('/')
        .to_string()
}

fn absolute_from_root(volume_root: &str, path: &str) -> String {
    if path.is_empty() {
        return String::new();
    }

    let path_ref = Path::new(path);
    if path_ref.is_absolute() {
        path.to_string()
    } else {
        Path::new(volume_root)
            .join(path_ref)
            .to_string_lossy()
            .to_string()
    }
}

fn non_empty_string(value: String) -> Option<String> {
    if value.is_empty() {
        None
    } else {
        Some(value)
    }
}

fn file_size(path: &str) -> Option<u64> {
    fs::metadata(path).ok().map(|metadata| metadata.len())
}

fn tmp_path(path: &Path) -> PathBuf {
    let suffix = format!(
        ".tmp.{}.{}",
        std::process::id(),
        GENERATION.fetch_add(1, Ordering::SeqCst)
    );
    let filename = path
        .file_name()
        .map(|name| format!("{}{}", name.to_string_lossy(), suffix))
        .unwrap_or_else(|| format!("pidx{}", suffix));
    path.with_file_name(filename)
}

fn next_generation() -> u64 {
    GENERATION.fetch_add(1, Ordering::SeqCst)
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis() as i64)
        .unwrap_or(0)
}

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs() as i64)
        .unwrap_or(0)
}

fn expires_at(now: i64, ttl_ms: i64) -> i64 {
    let ttl_ms = if ttl_ms > 0 {
        ttl_ms
    } else {
        DEFAULT_PIDX_ACTUAL_TTL_MS
    };
    now.saturating_add(ttl_ms)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_dirty_hour(
        volume_id: &str,
        camera: &str,
        hour_key: &str,
        updated_ms: i64,
    ) -> PidxHourState {
        let preview = test_preview_entry(updated_ms);
        PidxHourState {
            volume_id: volume_id.to_string(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: volume_id.to_string(),
            camera: camera.to_string(),
            hour_key: hour_key.to_string(),
            preview_dir: format!("/tmp/test-volume/{camera}/{hour_key}/.preview"),
            hour_pidx_path: format!(
                "/tmp/test-volume/{camera}/{hour_key}/.preview/.preview_index.pidx"
            ),
            previews: HashMap::from([((preview.unix_ms, preview.format.clone()), preview)]),
            generation: 1,
            disk_generation: 0,
            dirty: true,
            disk_synced: false,
            disk_baseline: PidxDiskBaselineState::KnownMissing,
            deleted: false,
            updated_ms,
            expires_at_ms: DEFAULT_PIDX_ACTUAL_TTL_MS,
        }
    }

    fn test_dirty_camera(volume_id: &str, camera: &str, updated_ms: i64) -> PidxCameraState {
        let hour_key = "2026/06/29/10";
        PidxCameraState {
            volume_id: volume_id.to_string(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: volume_id.to_string(),
            camera: camera.to_string(),
            camera_pidx_path: format!("/tmp/test-volume/{camera}/.preview_index.pidx"),
            hours: HashMap::from([(
                hour_key.to_string(),
                test_preview_hour_summary(hour_key, updated_ms),
            )]),
            deleted_hours: HashSet::new(),
            generation: 1,
            disk_generation: 0,
            dirty: true,
            disk_synced: false,
            disk_baseline: PidxDiskBaselineState::KnownMissing,
            updated_ms,
            expires_at_ms: DEFAULT_PIDX_ACTUAL_TTL_MS,
        }
    }

    fn test_preview_entry(unix_ms: i64) -> PreviewEntry {
        PreviewEntry {
            unix_ms,
            format: "mp4".to_string(),
            path: format!("segments/cam/2026/06/29/10/.preview/{unix_ms}.mp4"),
            status: "ready".to_string(),
            source_segment_unix_ms: Some(unix_ms),
            source_segment_path: Some(format!("segments/cam/2026/06/29/10/{unix_ms}.fmp4")),
            settings_hash: Some("settings".to_string()),
            size: Some(1024),
        }
    }

    fn test_preview_hour_summary(hour_key: &str, unix_ms: i64) -> PreviewHourSummary {
        PreviewHourSummary {
            hour_key: hour_key.to_string(),
            preview_dir: format!("segments/cam/{hour_key}/.preview"),
            index_file: ".preview_index.pidx".to_string(),
            counts_mp4: 1,
            counts_jpg: 0,
            from_unix_ms: Some(unix_ms),
            to_unix_ms: Some(unix_ms),
            latest_mp4: Some(test_preview_entry(unix_ms)),
            latest_jpg: None,
            generation: 1,
        }
    }

    #[test]
    fn pidx_retention_cleanup_missing_deleted_hour_does_not_touch_serialized_camera() {
        let mut camera = test_dirty_camera("vol", "cam-a", 1_000);
        camera.hours.clear();
        camera.deleted_hours.clear();
        let deleted_hour = "2026/06/29/09".to_string();

        let cleanup =
            pidx_apply_retention_cleanup_to_camera(&mut camera, &[], &[deleted_hour.clone()]);

        assert_eq!(cleanup.changed_hours, 0);
        assert_eq!(cleanup.deleted_hours, 0);
        assert!(!cleanup.serialized_touched);
        assert!(camera.deleted_hours.contains(&deleted_hour));
    }

    #[test]
    fn pidx_retention_cleanup_existing_deleted_hour_touches_serialized_camera() {
        let mut camera = test_dirty_camera("vol", "cam-a", 1_000);
        let deleted_hour = "2026/06/29/10".to_string();

        let cleanup =
            pidx_apply_retention_cleanup_to_camera(&mut camera, &[], &[deleted_hour.clone()]);

        assert_eq!(cleanup.changed_hours, 0);
        assert_eq!(cleanup.deleted_hours, 1);
        assert!(cleanup.serialized_touched);
        assert!(!camera.hours.contains_key(&deleted_hour));
        assert!(camera.deleted_hours.contains(&deleted_hour));
    }

    #[test]
    fn pidx_materializer_selects_oldest_jobs_first() {
        let mut state = PidxState::default();
        let newest_hour = HourKey {
            volume_id: "vol".to_string(),
            camera: "cam-b".to_string(),
            hour_key: "2026/06/29/12".to_string(),
        };
        let middle_hour = HourKey {
            volume_id: "vol".to_string(),
            camera: "cam-a".to_string(),
            hour_key: "2026/06/29/11".to_string(),
        };
        let oldest_camera = CameraKey {
            volume_id: "vol".to_string(),
            camera: "cam-a".to_string(),
        };

        state.hours.insert(
            newest_hour.clone(),
            test_dirty_hour(
                &newest_hour.volume_id,
                &newest_hour.camera,
                &newest_hour.hour_key,
                3_000,
            ),
        );
        state
            .hour_disk_mirror
            .insert(newest_hour.clone(), pidx_empty_hour_disk_mirror(0, 60_000));
        state.hours.insert(
            middle_hour.clone(),
            test_dirty_hour(
                &middle_hour.volume_id,
                &middle_hour.camera,
                &middle_hour.hour_key,
                2_000,
            ),
        );
        state
            .hour_disk_mirror
            .insert(middle_hour.clone(), pidx_empty_hour_disk_mirror(0, 60_000));
        state.cameras.insert(
            oldest_camera.clone(),
            test_dirty_camera(&oldest_camera.volume_id, &oldest_camera.camera, 1_000),
        );
        state.camera_disk_mirror.insert(
            oldest_camera.clone(),
            pidx_empty_camera_disk_mirror(0, 60_000),
        );

        let jobs = collect_materialize_jobs(&state, 2);
        assert_eq!(jobs.len(), 2);
        match &jobs[0] {
            PidxJob::Camera(camera) => assert_eq!(camera.camera, oldest_camera.camera),
            PidxJob::Hour(_) => panic!("expected oldest camera job first"),
        }
        match &jobs[1] {
            PidxJob::Hour(hour) => assert_eq!(hour.hour_key, middle_hour.hour_key),
            PidxJob::Camera(_) => panic!("expected middle hour job second"),
        }
    }

    #[test]
    fn pidx_materializer_requires_disk_mirror_diff_not_generation() {
        let key = HourKey {
            volume_id: "vol".to_string(),
            camera: "cam-a".to_string(),
            hour_key: "2026/06/29/11".to_string(),
        };
        let mut state = PidxState::default();
        state.hours.insert(
            key.clone(),
            test_dirty_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000),
        );

        assert!(collect_materialize_jobs(&state, 10).is_empty());

        state
            .hour_disk_mirror
            .insert(key.clone(), pidx_empty_hour_disk_mirror(0, 60_000));
        assert_eq!(collect_materialize_jobs(&state, 10).len(), 1);
    }

    #[test]
    fn pidx_ack_keeps_dirty_when_actual_changed_after_snapshot() {
        let key = HourKey {
            volume_id: "vol".to_string(),
            camera: "cam-a".to_string(),
            hour_key: "2026/06/29/12".to_string(),
        };
        let camera_key = CameraKey {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
        };
        let mut written = test_dirty_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        written.dirty = false;
        written.disk_synced = true;
        written.disk_baseline = PidxDiskBaselineState::Present;
        let written_mirror = pidx_hour_disk_mirror_from_hour_state(&written, 10, 0, 60_000);
        let mut actual = written.clone();
        let newer = test_preview_entry(2_000);
        actual
            .previews
            .insert((newer.unix_ms, newer.format.clone()), newer);
        actual.generation = 11;
        actual.dirty = true;
        actual.disk_synced = false;

        {
            let mut state = STATE.lock().unwrap();
            state.hours.insert(key.clone(), actual);
            state
                .hour_disk_mirror
                .insert(key.clone(), pidx_empty_hour_disk_mirror(0, 60_000));
        }

        ack_materialized(PidxAck::Hour(key.clone(), written_mirror), 60_000, 60_000);

        {
            let mut state = STATE.lock().unwrap();
            let hour = state.hours.get(&key).unwrap();
            assert!(hour.dirty);
            assert!(!hour.disk_synced);
            let mirror = state.hour_disk_mirror.get(&key).unwrap();
            assert_eq!(mirror.previews.len(), 1);
            state.hours.remove(&key);
            state.hour_disk_mirror.remove(&key);
            state.cameras.remove(&camera_key);
        }
    }
}

fn pidx_actual_memory_bytes(state: &PidxState) -> u64 {
    let hours = state.hours.values().fold(0_u64, |acc, hour| {
        acc.saturating_add(hour_state_memory_bytes(hour))
    });
    let cameras = state.cameras.values().fold(0_u64, |acc, camera| {
        acc.saturating_add(camera_state_memory_bytes(camera))
    });
    hours.saturating_add(cameras)
}

fn pidx_mirror_memory_bytes(state: &PidxState) -> u64 {
    let hours = state.hour_disk_mirror.values().fold(0_u64, |acc, mirror| {
        acc.saturating_add(mirror.bytes)
            .saturating_add(mirror.previews.len() as u64 * 128)
    });
    let cameras = state
        .camera_disk_mirror
        .values()
        .fold(0_u64, |acc, mirror| {
            acc.saturating_add(mirror.bytes)
                .saturating_add(mirror.hours.len() as u64 * 192)
        });
    hours.saturating_add(cameras)
}

fn hour_state_memory_bytes(hour: &PidxHourState) -> u64 {
    string_bytes(&hour.volume_id)
        + string_bytes(&hour.volume_root)
        + string_bytes(&hour.writer_id)
        + string_bytes(&hour.camera)
        + string_bytes(&hour.hour_key)
        + string_bytes(&hour.preview_dir)
        + string_bytes(&hour.hour_pidx_path)
        + hour.previews.values().fold(0_u64, |acc, entry| {
            acc.saturating_add(preview_entry_memory_bytes(entry))
        })
}

fn camera_state_memory_bytes(camera: &PidxCameraState) -> u64 {
    string_bytes(&camera.volume_id)
        + string_bytes(&camera.volume_root)
        + string_bytes(&camera.writer_id)
        + string_bytes(&camera.camera)
        + string_bytes(&camera.camera_pidx_path)
        + camera.hours.values().fold(0_u64, |acc, summary| {
            acc.saturating_add(hour_summary_memory_bytes(summary))
        })
}

fn preview_entry_memory_bytes(entry: &PreviewEntry) -> u64 {
    string_bytes(&entry.format)
        + string_bytes(&entry.path)
        + entry
            .source_segment_path
            .as_ref()
            .map(string_bytes)
            .unwrap_or(0)
        + entry.settings_hash.as_ref().map(string_bytes).unwrap_or(0)
}

fn hour_summary_memory_bytes(summary: &PreviewHourSummary) -> u64 {
    string_bytes(&summary.hour_key)
        + string_bytes(&summary.preview_dir)
        + string_bytes(&summary.index_file)
        + summary
            .latest_mp4
            .as_ref()
            .map(preview_entry_memory_bytes)
            .unwrap_or(0)
        + summary
            .latest_jpg
            .as_ref()
            .map(preview_entry_memory_bytes)
            .unwrap_or(0)
}

fn string_bytes(value: &String) -> u64 {
    value.capacity() as u64
}
