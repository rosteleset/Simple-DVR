use once_cell::sync::Lazy;
use rustler::{Atom, Encoder, Env, NifResult, Term};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::fs;
use std::hash::Hash;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};

const PIDX_DAY_VERSION: u16 = 2;
const PIDX_DAY_MAGIC: &[u8; 16] = b"SESAME_PIDX_DY02";
const PIDX_DAY_HEADER_SIZE: usize = 48;
const PIDX_DAY_ENTRY_FIXED_SIZE: usize = 8 + 1 + 1 + 8 + 4 + 2;
const PIDX_CAMERA_VERSION: u16 = 2;
const PIDX_CAMERA_MAGIC: &[u8; 16] = b"SESAME_PIDX_CM02";
const PIDX_CAMERA_HEADER_SIZE: usize = 48;
const PIDX_CAMERA_ENTRY_FIXED_SIZE: usize = 2;
const PIDX_FORMAT_MP4: u8 = 1;
const PIDX_FORMAT_JPG: u8 = 2;
const PIDX_STATUS_READY: u8 = 1;
const DEFAULT_PIDX_ACTUAL_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const DEFAULT_PIDX_DISK_MIRROR_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const DEFAULT_PIDX_MAX_ENTRIES: u64 = 2_000_000;
const DEFAULT_PIDX_MAX_BYTES: u64 = 1024 * 1024 * 1024;
const PIDX_MAX_ENTRIES_ENV: &str = "SESAME_DVR_PIDX_ACTUAL_MAX_ENTRIES";
const PIDX_MAX_BYTES_ENV: &str = "SESAME_DVR_PIDX_ACTUAL_MAX_BYTES";
const PIDX_MATERIALIZER_MAX_WORKERS: usize = 8;
const PIDX_MATERIALIZER_MAX_WORKERS_PER_VOLUME: usize = 1;

const LEGACY_PIDX_VERSION: u16 = 1;
const LEGACY_PIDX_HEADER_SIZE: usize = 4096;
const LEGACY_PIDX_DATA_OFFSET: usize = LEGACY_PIDX_HEADER_SIZE * 2;
const LEGACY_PIDX_HEADER_MAGIC: &[u8; 16] = b"SESAME_PIDX_HDR1";
const LEGACY_PIDX_RECORD_MAGIC: &[u8; 8] = b"PIDXREC1";
const LEGACY_PIDX_KIND_HOUR: u8 = 1;
const LEGACY_PIDX_KIND_CAMERA: u8 = 2;

mod atoms {
    rustler::atoms! {
        ok,
        error,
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
struct DayKey {
    volume_id: String,
    camera: String,
    day_key: String,
}

#[derive(Clone, Eq, Hash, PartialEq)]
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

#[derive(Clone)]
struct LegacyMigrationHour {
    entries: Vec<PreviewEntry>,
}

#[derive(Clone)]
struct LegacyReadFailure {
    path: String,
    reason: String,
}

#[derive(Clone)]
struct PreparedLegacyMigrationDay {
    key: DayKey,
    day: PidxDayState,
    legacy_entries: Vec<PreviewEntry>,
    legacy_hours: Vec<LegacyMigrationHour>,
}

struct PreparedLegacyMigration {
    days: Vec<PreparedLegacyMigrationDay>,
    camera_paths: Vec<String>,
    legacy_paths: Vec<String>,
    read_failure_paths: Vec<LegacyReadFailure>,
    total_hours: u64,
    read_failures: u64,
    write_failures: u64,
}

struct LegacyMigrationReport {
    status: &'static str,
    migrated_days: u64,
    hours: u64,
    read_failures: u64,
    write_failures: u64,
    cleanup_failures: u64,
    verify_failures: u64,
    legacy_paths: Vec<String>,
    read_failure_paths: Vec<LegacyReadFailure>,
}

#[allow(dead_code)]
#[derive(Clone, Copy, Eq, PartialEq)]
enum PidxDiskBaselineState {
    Unknown,
    Present,
    KnownMissing,
    LoadFailed,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum PidxActualDiskState {
    Synced,
    Missing,
    New,
    Changed,
    LoadFailed,
    RepairRequired,
}

#[derive(Clone)]
struct PidxDayState {
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    day_key: String,
    day_pidx_path: String,
    entries: Vec<PreviewEntry>,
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
struct PidxDayDiskMirror {
    generation: u64,
    entries: Vec<PreviewEntry>,
    bytes: u64,
    loaded_at_ms: i64,
    expires_at_ms: i64,
}

#[derive(Default)]
struct PidxState {
    days: HashMap<DayKey, PidxDayState>,
    day_disk_mirror: HashMap<DayKey, PidxDayDiskMirror>,
    // Days known to exist ON DISK per (volume, camera), plus the root and
    // writer id a cold load needs. The camera catalog snapshot is built from
    // this union so evicting a resident day (a pure read-cache drop) cannot
    // rewrite the on-disk catalog to a subset, and the preview lookups use
    // it to reload evicted days on demand. Maintained from catalog/day
    // loads and materialization acks; a day is removed when its disk
    // content empties.
    catalog_day_keys: HashMap<(String, String), PidxCameraCatalogDays>,
    reads: u64,
    hits: u64,
    misses: u64,
    load_failures: u64,
    upserts: u64,
    deleted_previews: u64,
    deleted_hours: u64,
    migrated_legacy_cameras: u64,
    migrated_legacy_days: u64,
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
        *self
            .active_by_volume
            .entry(job.volume_id().to_string())
            .or_insert(0) += 1;
        Some(job)
    }

    fn finish(&mut self, volume_id: &str) {
        if let Some(active) = self.active_by_volume.get_mut(volume_id) {
            *active = active.saturating_sub(1);
            if *active == 0 {
                self.active_by_volume.remove(volume_id);
            }
        }
    }
}

#[derive(Clone, Copy, Eq, PartialEq)]
pub(crate) enum PreviewUpsertMode {
    Append,
    ReplaceLatest,
}

#[derive(Clone)]
pub(crate) struct PidxUpsertResult {
    generation: u64,
    replaced_previews: u64,
}

struct PidxPreviewLookup {
    unix_ms: i64,
    path: String,
}

static GENERATION: AtomicU64 = AtomicU64::new(1);
static STATE: Lazy<Mutex<PidxState>> = Lazy::new(|| Mutex::new(PidxState::default()));
static MATERIALIZE_LOCK: Lazy<Mutex<()>> = Lazy::new(|| Mutex::new(()));
static PIDX_ACTUAL_LOCKS: Lazy<KeyLockPool<CameraKey>> = Lazy::new(KeyLockPool::new);
static PIDX_MAX_ENTRIES: Lazy<u64> =
    Lazy::new(|| env_u64(PIDX_MAX_ENTRIES_ENV, DEFAULT_PIDX_MAX_ENTRIES));
static PIDX_MAX_BYTES: Lazy<u64> =
    Lazy::new(|| env_u64(PIDX_MAX_BYTES_ENV, DEFAULT_PIDX_MAX_BYTES));

struct KeyLockPool<K: Eq + Hash + Clone> {
    locks: Mutex<HashMap<K, std::sync::Weak<Mutex<()>>>>,
}

impl<K: Eq + Hash + Clone> KeyLockPool<K> {
    fn new() -> Self {
        Self {
            locks: Mutex::new(HashMap::new()),
        }
    }

    fn lock_for(&self, key: &K) -> Arc<Mutex<()>> {
        let mut locks = self.locks.lock().unwrap();
        if let Some(lock) = locks.get(key).and_then(|lock| lock.upgrade()) {
            return lock;
        }

        let lock = Arc::new(Mutex::new(()));
        locks.insert(key.clone(), Arc::downgrade(&lock));
        lock
    }
}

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
    _env: Env<'_>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    unix_ms: i64,
    format: String,
    _source_segment_unix_ms: i64,
    _source_segment_path: String,
    settings_hash: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
    mode: PreviewUpsertMode,
) -> PidxUpsertResult {
    if volume_id.is_empty() || volume_root.is_empty() || camera.is_empty() || unix_ms < 0 {
        return PidxUpsertResult {
            generation: 0,
            replaced_previews: 0,
        };
    }

    let now = now_ms();
    let format = normalize_format(&format);
    let writer_id = writer_id.trim().to_string();
    let day_key = day_key_from_hour_key(&hour_key).unwrap_or_else(|| day_key_from_unix_ms(unix_ms));
    let day_key_struct = DayKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        day_key: day_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let entry = PreviewEntry {
        unix_ms,
        format: format.clone(),
        path: relative_to_camera_root(&volume_root, &camera, &preview_path),
        status: "ready".to_string(),
        settings_hash: non_empty_string(settings_hash),
        size: file_size(&preview_path),
    };

    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    if !ensure_day_loaded(
        &mut state,
        &day_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &day_key,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    ) {
        return PidxUpsertResult {
            generation: 0,
            replaced_previews: 0,
        };
    }

    let generation = next_generation();
    let mut replaced_previews = 0_u64;

    if mode == PreviewUpsertMode::ReplaceLatest {
        let affected = state
            .days
            .iter()
            .filter(|(key, day)| {
                key.volume_id == volume_id
                    && key.camera == camera
                    && day
                        .entries
                        .iter()
                        .any(|entry| entry.format == format && preview_entry_present(entry))
            })
            .map(|(key, _day)| key.clone())
            .collect::<Vec<_>>();

        for affected_key in affected {
            ensure_day_mirror_before_mutation(&mut state, &affected_key, now, disk_mirror_ttl_ms);
            if let Some(day) = state.days.get_mut(&affected_key) {
                for old in day.entries.iter_mut() {
                    if old.format == format && preview_entry_present(old) {
                        old.status = "deleted".to_string();
                        replaced_previews = replaced_previews.saturating_add(1);
                    }
                }
                mark_day_dirty(day, generation, now, actual_ttl_ms);
            }
        }
    }

    ensure_day_mirror_before_mutation(&mut state, &day_key_struct, now, disk_mirror_ttl_ms);
    if let Some(day) = state.days.get_mut(&day_key_struct) {
        upsert_entry(&mut day.entries, entry);
        mark_day_dirty(day, generation, now, actual_ttl_ms);
        state.upserts = state.upserts.saturating_add(1);
    }

    PidxUpsertResult {
        generation,
        replaced_previews,
    }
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
    let mut state = STATE.lock().unwrap();

    let generation = next_generation();
    let mut changed = 0_u64;
    let mut deleted = 0_u64;
    let mut day_keys = HashSet::new();
    for hour_key in changed_hour_keys.iter().chain(deleted_hour_keys.iter()) {
        if let Some(day_key) = day_key_from_hour_key(hour_key) {
            day_keys.insert(day_key);
        }
    }

    for day_key in day_keys {
        let key = DayKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            day_key: day_key.clone(),
        };
        ensure_day_loaded(
            &mut state,
            &key,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &day_key,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
    }

    for hour_key in deleted_hour_keys.iter().filter(|key| !key.is_empty()) {
        let Some(day_key) = day_key_from_hour_key(hour_key) else {
            continue;
        };
        let key = DayKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            day_key,
        };
        ensure_day_mirror_before_mutation(&mut state, &key, now, disk_mirror_ttl_ms);
        if let Some(day) = state.days.get_mut(&key) {
            let before = day.entries.len();
            day.entries
                .retain(|entry| hour_key_from_entry(entry) != *hour_key);
            let removed = before.saturating_sub(day.entries.len()) as u64;
            if removed > 0 {
                mark_day_dirty(day, generation, now, actual_ttl_ms);
                deleted = deleted.saturating_add(1);
            }
        }
    }

    for hour_key in changed_hour_keys.iter().filter(|key| !key.is_empty()) {
        let Some(day_key) = day_key_from_hour_key(hour_key) else {
            continue;
        };
        let key = DayKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            day_key,
        };
        if state.days.contains_key(&key) {
            changed = changed.saturating_add(1);
        }
    }

    state.deleted_hours = state.deleted_hours.saturating_add(deleted);

    Ok(Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("changedHours", changed)?
        .map_put("deletedHours", deleted)?
        .map_put("generation", generation)?)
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
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    let (mut tasks, camera_catalog_backfill) = {
        let mut state = STATE.lock().unwrap();
        let camera_catalog_backfill = load_camera_catalog_days_for_camera(
            &mut state,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );

        let mut tasks = Vec::new();
        for (key, day) in state.days.iter() {
            if key.volume_id != volume_id || key.camera != camera {
                continue;
            }
            for entry in day
                .entries
                .iter()
                .filter(|entry| preview_entry_present(entry))
                .filter(|entry| entry.unix_ms < cutoff_ms)
            {
                if tasks.len() >= max {
                    break;
                }
                tasks.push(PidxRetentionPlanTask {
                    path: absolute_from_camera_root(&volume_root, &camera, &entry.path),
                    bytes: entry.size,
                    volume_id: volume_id.clone(),
                    volume_root: volume_root.clone(),
                    writer_id: writer_id.clone(),
                    camera: camera.clone(),
                    hour_key: hour_key_from_entry(entry),
                    format: entry.format.clone(),
                    unix_ms: entry.unix_ms,
                });
            }
        }
        (tasks, camera_catalog_backfill)
    };

    if let Some(snapshot) = camera_catalog_backfill {
        write_camera_catalog_backfill(snapshot);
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
pub fn hour_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    _preview_dir_abs: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let Some(day_key) = day_key_from_hour_key(&hour_key) else {
        return Ok(Term::map_new(env)
            .map_put("status", "missing")?
            .map_put("index", Term::map_new(env))?);
    };
    let key = DayKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        day_key: day_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let day = {
        let mut state = STATE.lock().unwrap();
        ensure_day_loaded(
            &mut state,
            &key,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            &day_key,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
        state.days.get(&key).cloned()
    };

    match day {
        Some(day) => Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("index", hour_index_term(env, &day, &hour_key)?)?),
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
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let (days, camera_catalog_backfill) = {
        let mut state = STATE.lock().unwrap();
        let camera_catalog_backfill = load_camera_catalog_days_for_camera(
            &mut state,
            &volume_id,
            &volume_root,
            &writer_id,
            &camera,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
        let days = state
            .days
            .iter()
            .filter(|(key, _day)| key.volume_id == volume_id && key.camera == camera)
            .map(|(_key, day)| day.clone())
            .collect::<Vec<_>>();
        (days, camera_catalog_backfill)
    };

    if let Some(snapshot) = camera_catalog_backfill {
        write_camera_catalog_backfill(snapshot);
    }

    Ok(Term::map_new(env).map_put("status", "ok")?.map_put(
        "index",
        camera_index_term(env, &volume_id, &writer_id, &camera, &days)?,
    )?)
}

#[allow(clippy::too_many_arguments)]
pub fn rebuild_camera_from_daily_index_term<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let writer_id = writer_id.trim().to_string();
    let mut errors = Vec::<String>::new();
    let mut read_failures = 0_u64;
    let mut write_failures = 0_u64;

    if volume_id.is_empty() || volume_root.is_empty() || camera.is_empty() {
        return Term::map_new(env)
            .map_put("status", "error")?
            .map_put("source", "pidx_daily_index_repair")?
            .map_put("camera", camera)?
            .map_put("candidateDays", 0_u64)?
            .map_put("days", 0_u64)?
            .map_put("previews", 0_u64)?
            .map_put("readFailures", 0_u64)?
            .map_put("writeFailures", 1_u64)?
            .map_put("errors", vec!["bad_arguments".to_string()]);
    }

    let now = now_ms();
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let camera_pidx_path = preview_camera_pidx_path(&volume_root, &camera, &writer_id);
    let mut day_keys = Vec::<String>::new();

    match load_camera_day_keys_from_pidx(&volume_id, &camera_pidx_path) {
        Ok((_generation, loaded_day_keys, _bytes)) => {
            for day_key in loaded_day_keys {
                push_unique(&mut day_keys, day_key);
            }
        }
        Err(reason) if reason == "not_found" => {}
        Err(reason) => {
            read_failures = read_failures.saturating_add(1);
            errors.push(format!("camera_pidx_load_failed:{reason}"));
        }
    }

    for hour_key in
        load_cidx_hour_summaries(&volume_id, &volume_root, &camera, &writer_id).into_keys()
    {
        if let Some(day_key) = day_key_from_hour_key(&hour_key) {
            push_unique(&mut day_keys, day_key);
        }
    }

    let (snapshot, loaded_days, preview_count) = {
        let mut state = STATE.lock().unwrap();

        let existing_day_keys = state
            .days
            .keys()
            .filter(|key| key.volume_id == volume_id && key.camera == camera)
            .map(|key| key.day_key.clone())
            .collect::<Vec<_>>();
        for day_key in existing_day_keys {
            push_unique(&mut day_keys, day_key);
        }

        day_keys.sort();
        day_keys.retain(|day_key| valid_day_key(day_key));
        day_keys.dedup();

        for day_key in day_keys.iter() {
            let key = DayKey {
                volume_id: volume_id.clone(),
                camera: camera.clone(),
                day_key: day_key.clone(),
            };
            ensure_day_loaded(
                &mut state,
                &key,
                &volume_id,
                &volume_root,
                &writer_id,
                &camera,
                day_key,
                now,
                actual_ttl_ms,
                disk_mirror_ttl_ms,
            );
        }

        let mut loaded_days = 0_u64;
        let mut preview_count = 0_u64;
        for (_key, day) in state
            .days
            .iter()
            .filter(|(key, _day)| key.volume_id == volume_id && key.camera == camera)
        {
            let entries = disk_entries(day);
            if !entries.is_empty() {
                loaded_days = loaded_days.saturating_add(1);
                preview_count = preview_count.saturating_add(entries.len() as u64);
            }
        }

        let snapshot = prepare_camera_catalog_snapshot_for_camera(&state, &volume_id, &camera)
            .unwrap_or_else(|| PidxCameraCatalogSnapshot {
                path: PathBuf::from(&camera_pidx_path),
                body: None,
                volume_id: volume_id.clone(),
            });

        (snapshot, loaded_days, preview_count)
    };

    if let Err(error) = write_camera_catalog_snapshot(&snapshot) {
        write_failures = write_failures.saturating_add(1);
        errors.push(format!("camera_pidx_write_failed:{error}"));
    }

    let status = if write_failures > 0 {
        "error"
    } else if read_failures > 0 {
        "warning"
    } else {
        "ok"
    };

    Term::map_new(env)
        .map_put("status", status)?
        .map_put("source", "pidx_daily_index_repair")?
        .map_put("camera", camera)?
        .map_put("cameraPidxPath", camera_pidx_path)?
        .map_put("candidateDays", day_keys.len() as u64)?
        .map_put("days", loaded_days)?
        .map_put("previews", preview_count)?
        .map_put("readFailures", read_failures)?
        .map_put("writeFailures", write_failures)?
        .map_put("errors", errors)
}

fn legacy_migration_report_term<'a>(
    env: Env<'a>,
    report: LegacyMigrationReport,
) -> NifResult<Term<'a>> {
    let read_failure_paths = report
        .read_failure_paths
        .into_iter()
        .map(|failure| {
            Term::map_new(env)
                .map_put("path", failure.path)?
                .map_put("reason", failure.reason)
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(Term::map_new(env)
        .map_put("status", report.status)?
        .map_put("migratedDays", report.migrated_days)?
        .map_put("hours", report.hours)?
        .map_put("readFailures", report.read_failures)?
        .map_put("writeFailures", report.write_failures)?
        .map_put("cleanupFailures", report.cleanup_failures)?
        .map_put("verifyFailures", report.verify_failures)?
        .map_put("legacyPaths", report.legacy_paths)?
        .map_put("readFailurePaths", read_failure_paths)?)
}

pub fn migrate_legacy_camera_term<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    if volume_id.is_empty() || volume_root.is_empty() || camera.is_empty() {
        return legacy_migration_report_term(
            env,
            LegacyMigrationReport {
                status: "error",
                migrated_days: 0,
                hours: 0,
                read_failures: 0,
                write_failures: 1,
                cleanup_failures: 0,
                verify_failures: 0,
                legacy_paths: Vec::new(),
                read_failure_paths: Vec::new(),
            },
        );
    }

    let now = now_ms();
    let writer_id = writer_id.trim().to_string();
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };

    let prepared = prepare_legacy_camera_migration(
        env,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        now,
        actual_ttl_ms,
    );

    let mut materialize_failures = 0_u64;
    let mut verify_failures = 0_u64;

    if prepared.write_failures == 0 && !prepared.days.is_empty() {
        let _materialize_guard = MATERIALIZE_LOCK.lock().unwrap();
        let jobs = {
            let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
            let _pidx_guard = pidx_lock.lock().unwrap();
            let mut state = STATE.lock().unwrap();
            for prepared_day in prepared.days.iter().cloned() {
                import_prepared_legacy_day(
                    &mut state,
                    prepared_day,
                    now,
                    actual_ttl_ms,
                    disk_mirror_ttl_ms,
                );
            }
            if !prepared.days.is_empty() {
                state.migrated_legacy_cameras = state.migrated_legacy_cameras.saturating_add(1);
                state.migrated_legacy_days = state
                    .migrated_legacy_days
                    .saturating_add(prepared.days.len() as u64);
            }
            let keys = prepared
                .days
                .iter()
                .map(|prepared_day| prepared_day.key.clone())
                .collect::<Vec<_>>();
            collect_materialize_jobs_for_keys(&state, &keys)
        };

        let mut materialize_result =
            materialize_prepared_pidx_jobs(jobs, actual_ttl_ms, disk_mirror_ttl_ms);
        materialize_result.attempted = materialize_result.attempted.saturating_add(
            materialize_result
                .written
                .saturating_add(materialize_result.failed),
        );
        materialize_failures = materialize_result.failed;

        if materialize_failures == 0 {
            for prepared_day in prepared.days.iter() {
                if !day_file_contains_legacy_hours(
                    &prepared_day.day.day_pidx_path,
                    &volume_id,
                    &volume_root,
                    &writer_id,
                    &camera,
                    &prepared_day.key.day_key,
                    &prepared_day.legacy_hours,
                ) {
                    verify_failures = verify_failures.saturating_add(1);
                }
            }
        }
    }

    let status = if prepared.write_failures > 0 || materialize_failures > 0 || verify_failures > 0 {
        "error"
    } else if prepared.read_failures > 0 {
        "partial"
    } else {
        "ok"
    };

    let legacy_paths = if status == "ok" {
        let mut paths = prepared.camera_paths.clone();
        for path in prepared.legacy_paths.iter().cloned() {
            push_unique(&mut paths, path);
        }
        paths
    } else if status == "partial" {
        prepared.legacy_paths.clone()
    } else {
        Vec::new()
    };

    legacy_migration_report_term(
        env,
        LegacyMigrationReport {
            status,
            migrated_days: prepared.days.len() as u64,
            hours: prepared.total_hours,
            read_failures: prepared.read_failures,
            write_failures: prepared.write_failures.saturating_add(materialize_failures),
            cleanup_failures: 0,
            verify_failures,
            legacy_paths,
            read_failure_paths: prepared.read_failure_paths,
        },
    )
}

pub fn latest_preview<'a>(env: Env<'a>, camera: String, format: String) -> NifResult<Term<'a>> {
    let format = normalize_format(&format);
    let now = now_ms();
    // The resident scan only sees loaded days. A registered day at or after
    // the best resident hit may hold the true latest preview (the day was
    // evicted, or this node restarted): reload it and rescan. The disk IO
    // runs OUTSIDE the state mutex.
    let (mut result, specs) = {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        let result = latest_preview_from_actual(&state, &camera, &format);
        let resident_best_day = result
            .as_ref()
            .map(|preview| day_key_from_unix_ms(preview.unix_ms));
        let specs =
            missing_latest_day_candidates(&state, &camera, resident_best_day.as_deref());
        (result, specs)
    };

    if !specs.is_empty() {
        let loads = load_pidx_days_unlocked(&specs);
        let mut state = STATE.lock().unwrap();
        if install_pidx_day_loads(&mut state, &specs, loads, now) {
            let reloaded = latest_preview_from_actual(&state, &camera, &format);
            if reloaded
                .as_ref()
                .map(|preview| preview.unix_ms)
                .unwrap_or(i64::MIN)
                >= result
                    .as_ref()
                    .map(|preview| preview.unix_ms)
                    .unwrap_or(i64::MIN)
            {
                result = reloaded;
            }
        }
    }

    {
        let mut state = STATE.lock().unwrap();
        if result.is_some() {
            state.hits = state.hits.saturating_add(1);
        } else {
            state.misses = state.misses.saturating_add(1);
        }
    }

    preview_lookup_term(env, result)
}

pub(crate) fn latest_preview_path_for_camera(camera: &str, format: &str) -> Option<String> {
    let format = normalize_format(format);
    let state = STATE.lock().unwrap();
    latest_preview_from_actual(&state, camera, &format).map(|preview| preview.path)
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
    let now = now_ms();
    // Reload any registered day the search window overlaps before scanning:
    // a resident neighbor must not shadow a closer preview in an evicted
    // day. Disk IO runs OUTSIDE the state mutex.
    let specs = {
        let state = STATE.lock().unwrap();
        missing_nearest_day_candidates(&state, &camera, requested_unix_ms, window_ms)
    };
    let loads = if specs.is_empty() {
        Vec::new()
    } else {
        load_pidx_days_unlocked(&specs)
    };

    let result = {
        let mut state = STATE.lock().unwrap();
        state.reads = state.reads.saturating_add(1);
        if !loads.is_empty() {
            install_pidx_day_loads(&mut state, &specs, loads, now);
        }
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
    let Some(day_key) = day_key_from_hour_key(&hour_key) else {
        return Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("updatedPreviews", 0_u64)?
            .map_put("generation", 0_u64)?);
    };
    let day_key_struct = DayKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        day_key: day_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let relative = relative_to_camera_root(&volume_root, &camera, &preview_path);
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    ensure_day_loaded(
        &mut state,
        &day_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &day_key,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    ensure_day_mirror_before_mutation(&mut state, &day_key_struct, now, disk_mirror_ttl_ms);

    let generation = next_generation();
    let mut updated = 0_u64;
    if let Some(day) = state.days.get_mut(&day_key_struct) {
        for entry in day.entries.iter_mut() {
            if entry.path == relative && entry.status != status {
                entry.status = status.clone();
                updated = updated.saturating_add(1);
            }
        }
        if updated > 0 {
            mark_day_dirty(day, generation, now, actual_ttl_ms);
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
    let Some(day_key) = day_key_from_hour_key(&hour_key) else {
        return Ok(Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("deletedPreviews", 0_u64)?
            .map_put("generation", 0_u64)?);
    };
    let day_key_struct = DayKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        day_key: day_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let relative = relative_to_camera_root(&volume_root, &camera, &preview_path);
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();

    let mut state = STATE.lock().unwrap();
    ensure_day_loaded(
        &mut state,
        &day_key_struct,
        &volume_id,
        &volume_root,
        &writer_id,
        &camera,
        &day_key,
        now,
        actual_ttl_ms,
        disk_mirror_ttl_ms,
    );
    ensure_day_mirror_before_mutation(&mut state, &day_key_struct, now, disk_mirror_ttl_ms);

    let generation = next_generation();
    let mut removed = 0_u64;
    if let Some(day) = state.days.get_mut(&day_key_struct) {
        let before = day.entries.len();
        day.entries.retain(|entry| entry.path != relative);
        removed = before.saturating_sub(day.entries.len()) as u64;
        if removed > 0 {
            mark_day_dirty(day, generation, now, actual_ttl_ms);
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
    _env: Env<'_>,
    limit: u64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxMaterializeResult {
    let _materialize_guard = MATERIALIZE_LOCK.lock().unwrap();
    let started_ms = now_ms();
    let jobs = {
        let mut state = STATE.lock().unwrap();
        // Under MATERIALIZE_LOCK and before job collection no day write is in
        // flight, so this is the one safe point to evict: without it the days
        // map only ever grew (TTLs were stamped on every touch but nothing
        // read them) and converged toward the whole on-disk preview index
        // resident in memory.
        prune_pidx_days(&mut state, now_ms());
        state.materializer_reads = state.materializer_reads.saturating_add(1);
        collect_materialize_jobs(&state, limit)
    };

    let mut result = materialize_prepared_pidx_jobs(jobs, actual_ttl_ms, disk_mirror_ttl_ms);
    result.attempted = result
        .attempted
        .saturating_add(result.written.saturating_add(result.failed));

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
    let dirty_days = state.days.values().filter(|day| day.dirty).count() as u64;
    let dirty_cameras = state
        .days
        .iter()
        .filter(|(_key, day)| day.dirty)
        .map(|(key, _day)| (key.volume_id.as_str(), key.camera.as_str()))
        .collect::<HashSet<_>>()
        .len() as u64;
    let synced_days = state.days.values().filter(|day| day.disk_synced).count() as u64;
    let synced_cameras = state
        .days
        .iter()
        .filter(|(_key, day)| day.disk_synced)
        .map(|(key, _day)| (key.volume_id.as_str(), key.camera.as_str()))
        .collect::<HashSet<_>>()
        .len() as u64;
    let mut pending_days = 0_u64;
    let mut pending_cameras = HashSet::new();
    let mut materializer_lag = 0_i64;
    let mut state_synced_days = 0_u64;
    let mut state_missing_days = 0_u64;
    let mut state_new_days = 0_u64;
    let mut state_changed_days = 0_u64;
    let mut state_load_failed_days = 0_u64;
    let mut state_repair_required_days = 0_u64;
    for (key, day) in state.days.iter() {
        match pidx_day_actual_disk_state(&state, key, day) {
            PidxActualDiskState::Synced => state_synced_days = state_synced_days.saturating_add(1),
            PidxActualDiskState::Missing => {
                state_missing_days = state_missing_days.saturating_add(1)
            }
            PidxActualDiskState::New => state_new_days = state_new_days.saturating_add(1),
            PidxActualDiskState::Changed => {
                state_changed_days = state_changed_days.saturating_add(1)
            }
            PidxActualDiskState::LoadFailed => {
                state_load_failed_days = state_load_failed_days.saturating_add(1)
            }
            PidxActualDiskState::RepairRequired => {
                state_repair_required_days = state_repair_required_days.saturating_add(1)
            }
        }

        if pidx_day_has_materializable_diff(&state, key, day) {
            pending_days = pending_days.saturating_add(1);
            pending_cameras.insert((key.volume_id.as_str(), key.camera.as_str()));
            materializer_lag = materializer_lag.max(now.saturating_sub(day.updated_ms));
        }
    }
    let pending_cameras = pending_cameras.len() as u64;
    let blocked_dirty_days = dirty_days.saturating_sub(pending_days);
    let previews = state.days.values().fold(0_u64, |acc, day| {
        acc.saturating_add(day.entries.len() as u64)
    });
    let cameras = state
        .days
        .keys()
        .map(|key| (key.volume_id.as_str(), key.camera.as_str()))
        .collect::<HashSet<_>>()
        .len() as u64;
    let oldest_dirty = state
        .days
        .values()
        .filter(|day| day.dirty)
        .map(|day| now.saturating_sub(day.updated_ms))
        .max()
        .unwrap_or(0);

    let actual = Term::map_new(env)
        .map_put("running", true)?
        .map_put("days", state.days.len() as u64)?
        .map_put("hours", state.days.len() as u64)?
        .map_put("cameras", cameras)?
        .map_put("previews", previews)?
        .map_put("hourSummaries", 0_u64)?
        .map_put("dirtyDays", dirty_days)?
        .map_put("dirtyHours", dirty_days)?
        .map_put("dirtyCameras", dirty_cameras)?
        .map_put("blockedDirtyDays", blocked_dirty_days)?
        .map_put("syncedDays", synced_days)?
        .map_put("syncedHours", synced_days)?
        .map_put("syncedCameras", synced_cameras)?
        .map_put("stateSyncedDays", state_synced_days)?
        .map_put("stateMissingDays", state_missing_days)?
        .map_put("stateNewDays", state_new_days)?
        .map_put("stateChangedDays", state_changed_days)?
        .map_put("stateLoadFailedDays", state_load_failed_days)?
        .map_put("stateRepairRequiredDays", state_repair_required_days)?
        .map_put("oldestDirtyAgeMs", oldest_dirty)?
        .map_put("reads", state.reads)?
        .map_put("hits", state.hits)?
        .map_put("misses", state.misses)?
        .map_put("loadFailures", state.load_failures)?
        .map_put("upserts", state.upserts)?
        .map_put("deletedPreviews", state.deleted_previews)?
        .map_put("deletedHours", state.deleted_hours)?
        .map_put("migratedLegacyCameras", state.migrated_legacy_cameras)?
        .map_put("migratedLegacyDays", state.migrated_legacy_days)?
        .map_put("memoryBytes", actual_memory)?
        .map_put("maxEntries", pidx_max_entries())?
        .map_put("maxBytes", pidx_max_bytes())?
        .map_put("ttlMs", DEFAULT_PIDX_ACTUAL_TTL_MS)?;

    let mirror_bytes = state
        .day_disk_mirror
        .values()
        .fold(0_u64, |acc, mirror| acc.saturating_add(mirror.bytes));
    let mirror = Term::map_new(env)
        .map_put("running", true)?
        .map_put("days", state.day_disk_mirror.len() as u64)?
        .map_put("hours", state.day_disk_mirror.len() as u64)?
        .map_put("cameras", state.day_disk_mirror.len() as u64)?
        .map_put("bytes", mirror_bytes)?
        .map_put("memoryBytes", mirror_memory)?
        .map_put("maxEntries", pidx_max_entries())?
        .map_put("maxBytes", pidx_max_bytes())?
        .map_put("ttlMs", DEFAULT_PIDX_DISK_MIRROR_TTL_MS)?;

    let materializer = Term::map_new(env)
        .map_put("running", true)?
        .map_put("pendingJobs", pending_days)?
        .map_put("pendingDays", pending_days)?
        .map_put("pendingHours", pending_days)?
        .map_put("pendingCameras", pending_cameras)?
        .map_put("dirtyDays", dirty_days)?
        .map_put("blockedDirtyDays", blocked_dirty_days)?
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
        .map_put("lagMs", materializer_lag)?;

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("actual", actual)?
        .map_put("diskMirror", mirror)?
        .map_put("materializer", materializer)
}

pub fn reset_for_test() {
    let mut state = STATE.lock().unwrap();
    *state = PidxState::default();
    GENERATION.store(1, Ordering::Release);
}

struct PidxPreparedSnapshot {
    path: PathBuf,
    body: Option<Vec<u8>>,
    mirror: PidxDayDiskMirror,
}

struct PidxCameraCatalogSnapshot {
    path: PathBuf,
    body: Option<Vec<u8>>,
    volume_id: String,
}

struct PidxPreparedJob {
    volume_id: String,
    key: DayKey,
    snapshot: PidxPreparedSnapshot,
}

impl PidxVolumeLimitedJob for PidxPreparedJob {
    fn volume_id(&self) -> &str {
        &self.volume_id
    }
}

fn collect_materialize_jobs(state: &PidxState, limit: u64) -> Vec<PidxPreparedJob> {
    let limit = limit.max(1) as usize;
    let mut jobs = state
        .days
        .iter()
        .filter(|(key, day)| pidx_day_has_materializable_diff(state, key, day))
        .filter_map(|(key, day)| prepare_day_snapshot(key, day).ok())
        .collect::<Vec<_>>();

    jobs.sort_by(|left, right| {
        left.snapshot
            .mirror
            .loaded_at_ms
            .cmp(&right.snapshot.mirror.loaded_at_ms)
            .then_with(|| left.key.volume_id.cmp(&right.key.volume_id))
            .then_with(|| left.key.camera.cmp(&right.key.camera))
            .then_with(|| left.key.day_key.cmp(&right.key.day_key))
    });

    jobs.into_iter().take(limit).collect()
}

fn collect_materialize_jobs_for_keys(state: &PidxState, keys: &[DayKey]) -> Vec<PidxPreparedJob> {
    let mut jobs = keys
        .iter()
        .filter_map(|key| {
            let day = state.days.get(key)?;
            if pidx_day_has_materializable_diff(state, key, day) {
                prepare_day_snapshot(key, day).ok()
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    jobs.sort_by(|left, right| {
        left.key
            .volume_id
            .cmp(&right.key.volume_id)
            .then_with(|| left.key.camera.cmp(&right.key.camera))
            .then_with(|| left.key.day_key.cmp(&right.key.day_key))
    });
    jobs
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
    let failed_key = job.key.clone();
    let failed_generation = job.snapshot.mirror.generation;
    match write_prepared_snapshot(&job.snapshot, &job.volume_id) {
        Ok(()) => match ack_materialized(
            job.key,
            job.snapshot.mirror,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        ) {
            Ok(()) => {
                result.written = result.written.saturating_add(1);
            }
            Err(error) => {
                abandon_failed_materialization(&failed_key, failed_generation, &error);
                result.failed = result.failed.saturating_add(1);
                result.errors.push(error);
            }
        },
        Err(error) => {
            abandon_failed_materialization(&failed_key, failed_generation, &error);
            result.failed = result.failed.saturating_add(1);
            result.errors.push(error);
        }
    }
    result
}

fn abandon_failed_materialization(key: &DayKey, generation: u64, error: &str) {
    let camera_key = CameraKey {
        volume_id: key.volume_id.clone(),
        camera: key.camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();
    {
        let mut state = STATE.lock().unwrap();
        if let Some(day) = state.days.get(key) {
            if day.generation == generation {
                state.days.remove(key);
                state.day_disk_mirror.remove(key);
            }
        }
    }

    eprintln!(
        "PreviewActualIndex materialization abandoned volume_id={} camera={} day={} generation={} error={error}",
        key.volume_id, key.camera, key.day_key, generation
    );
}

fn ack_materialized(
    key: DayKey,
    mut written_mirror: PidxDayDiskMirror,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> Result<(), String> {
    let now = now_ms();
    let camera_key = CameraKey {
        volume_id: key.volume_id.clone(),
        camera: key.camera.clone(),
    };
    let pidx_lock = PIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _pidx_guard = pidx_lock.lock().unwrap();
    let catalog = {
        let mut state = STATE.lock().unwrap();
        let disk_present = !written_mirror.entries.is_empty();
        let day_meta = state
            .days
            .get(&key)
            .map(|day| (day.volume_root.clone(), day.writer_id.clone()));
        if disk_present {
            let (volume_root, writer_id) = day_meta.unwrap_or_default();
            catalog_registry_insert(
                &mut state,
                &key.volume_id,
                &key.camera,
                &volume_root,
                &writer_id,
                &key.day_key,
            );
        } else {
            catalog_registry_remove(&mut state, &key.volume_id, &key.camera, &key.day_key);
        }
        if let Some(day) = state.days.get_mut(&key) {
            day.disk_generation = written_mirror.generation;
            day.disk_baseline = if disk_present {
                PidxDiskBaselineState::Present
            } else {
                PidxDiskBaselineState::KnownMissing
            };
            day.expires_at_ms = expires_at(now, actual_ttl_ms);
            day.dirty = pidx_day_changed_from_mirror(day, Some(&written_mirror));
            day.disk_synced = !day.dirty;
            if day.disk_synced {
                state.day_disk_mirror.remove(&key);
            } else {
                written_mirror.expires_at_ms = expires_at(now, disk_mirror_ttl_ms);
                state.day_disk_mirror.insert(key.clone(), written_mirror);
            }
            state.materializer_acks = state.materializer_acks.saturating_add(1);
            state.materializer_writes = state.materializer_writes.saturating_add(1);
        }
        prepare_camera_catalog_snapshot(&state, &key)
    };

    if let Some(catalog) = catalog {
        write_camera_catalog_snapshot(&catalog)?;
    }

    Ok(())
}

fn prepare_camera_catalog_snapshot(
    state: &PidxState,
    key: &DayKey,
) -> Option<PidxCameraCatalogSnapshot> {
    prepare_camera_catalog_snapshot_for_camera(state, &key.volume_id, &key.camera)
}

fn catalog_registry_insert(
    state: &mut PidxState,
    volume_id: &str,
    camera: &str,
    volume_root: &str,
    writer_id: &str,
    day_key: &str,
) {
    let entry = state
        .catalog_day_keys
        .entry((volume_id.to_string(), camera.to_string()))
        .or_default();
    if !volume_root.is_empty() {
        entry.volume_root = volume_root.to_string();
    }
    match entry.day_keys.get_mut(day_key) {
        Some(existing_writer) => {
            // Keep a known writer over an empty one.
            if !writer_id.is_empty() {
                *existing_writer = writer_id.to_string();
            }
        }
        None => {
            entry
                .day_keys
                .insert(day_key.to_string(), writer_id.to_string());
        }
    }
}

fn catalog_registry_remove(state: &mut PidxState, volume_id: &str, camera: &str, day_key: &str) {
    if let Some(catalog) = state
        .catalog_day_keys
        .get_mut(&(volume_id.to_string(), camera.to_string()))
    {
        catalog.day_keys.remove(day_key);
        if catalog.day_keys.is_empty() {
            state
                .catalog_day_keys
                .remove(&(volume_id.to_string(), camera.to_string()));
        }
    }
}

// Writer id for a registered day, falling back to any writer known for the
// camera row (registry rows built before per-day writers, empty inserts).
fn registry_day_writer(catalog: &PidxCameraCatalogDays, day_key: &str) -> String {
    let writer = catalog
        .day_keys
        .get(day_key)
        .cloned()
        .unwrap_or_default();
    if !writer.is_empty() {
        return writer;
    }
    catalog
        .day_keys
        .values()
        .find(|writer| !writer.is_empty())
        .cloned()
        .unwrap_or_default()
}

#[derive(Default)]
struct PidxCameraCatalogDays {
    volume_root: String,
    // day_key -> writer_id: the day .pidx path embeds the writer, and
    // multi-writer cameras (historical writer-id changes, migrations) are
    // real — one row-level writer would probe wrong paths and misclassify
    // existing days as missing.
    day_keys: BTreeMap<String, String>,
}

struct PidxDayLoadSpec {
    key: DayKey,
    volume_root: String,
    writer_id: String,
}

// Registered-on-disk days a latest-preview lookup should load: per volume,
// the newest days that are not resident and not older than the best day the
// resident scan already found. Bounded so one lookup never replays a whole
// catalog.
const PIDX_LOOKUP_LOAD_LIMIT_PER_VOLUME: usize = 3;

fn missing_latest_day_candidates(
    state: &PidxState,
    camera: &str,
    resident_best_day: Option<&str>,
) -> Vec<PidxDayLoadSpec> {
    let mut specs = Vec::new();
    for ((volume_id, registry_camera), catalog) in state.catalog_day_keys.iter() {
        if registry_camera != camera || catalog.volume_root.is_empty() {
            continue;
        }
        specs.extend(
            catalog
                .day_keys
                .keys()
                .rev()
                // >=: an evicted day EQUAL to the best resident day on
                // another volume can hold a newer preview.
                .filter(|day_key| {
                    resident_best_day.map_or(true, |best| day_key.as_str() >= best)
                })
                // The newest K registered days bound the lookup outright:
                // taking K *non-resident* ones instead would walk the whole
                // history three days per request for a camera that never
                // yields a hit in the requested format.
                .take(PIDX_LOOKUP_LOAD_LIMIT_PER_VOLUME)
                .filter(|day_key| {
                    !state.days.contains_key(&DayKey {
                        volume_id: volume_id.clone(),
                        camera: camera.to_string(),
                        day_key: (*day_key).clone(),
                    })
                })
                .map(|day_key| PidxDayLoadSpec {
                    key: DayKey {
                        volume_id: volume_id.clone(),
                        camera: camera.to_string(),
                        day_key: day_key.clone(),
                    },
                    volume_root: catalog.volume_root.clone(),
                    writer_id: registry_day_writer(catalog, day_key),
                }),
        );
    }
    specs
}

// Registered days overlapping the nearest-preview search window that are not
// resident. The window is minutes-wide in practice, so this is 1-2 days.
fn missing_nearest_day_candidates(
    state: &PidxState,
    camera: &str,
    requested_unix_ms: i64,
    window_ms: i64,
) -> Vec<PidxDayLoadSpec> {
    let window_ms = window_ms.max(0);
    let from_day = day_key_from_unix_ms(requested_unix_ms.saturating_sub(window_ms));
    let to_day = day_key_from_unix_ms(requested_unix_ms.saturating_add(window_ms));
    if from_day > to_day {
        // Out-of-range timestamps (user-supplied URLs can carry year 9999)
        // collapse to the epoch fallback on one side; an inverted BTreeMap
        // range PANICS and would poison the state mutex.
        return Vec::new();
    }
    let mut specs = Vec::new();
    for ((volume_id, registry_camera), catalog) in state.catalog_day_keys.iter() {
        if registry_camera != camera || catalog.volume_root.is_empty() {
            continue;
        }
        specs.extend(
            catalog
                .day_keys
                .range(from_day.clone()..=to_day.clone())
                .filter(|(day_key, _writer)| {
                    !state.days.contains_key(&DayKey {
                        volume_id: volume_id.clone(),
                        camera: camera.to_string(),
                        day_key: (*day_key).clone(),
                    })
                })
                .map(|(day_key, _writer)| PidxDayLoadSpec {
                    key: DayKey {
                        volume_id: volume_id.clone(),
                        camera: camera.to_string(),
                        day_key: day_key.clone(),
                    },
                    volume_root: catalog.volume_root.clone(),
                    writer_id: registry_day_writer(catalog, day_key),
                }),
        );
    }
    specs
}

// Phase 1 of the lookup reload: pure disk IO, called WITHOUT the state
// mutex — the gateway permit wait (up to 15s) and the fs::read must not
// serialize every pidx operation node-wide behind one preview request.
fn load_pidx_days_unlocked(
    specs: &[PidxDayLoadSpec],
) -> Vec<(usize, Result<PidxLoadedDay, String>)> {
    specs
        .iter()
        .enumerate()
        .map(|(index, spec)| {
            let path = preview_day_pidx_path(
                &spec.volume_root,
                &spec.key.camera,
                &spec.key.day_key,
                &spec.writer_id,
            );
            (
                index,
                load_day_from_pidx(
                    &path,
                    &spec.key.volume_id,
                    &spec.volume_root,
                    &spec.writer_id,
                    &spec.key.camera,
                    &spec.key.day_key,
                ),
            )
        })
        .collect()
}

// Phase 2: install the results under the state mutex. A day that became
// resident while we read from disk is handled by the overlay merge. Errors
// are handled conservatively for a READ path: only a true not_found
// installs the negative cache and unregisters the day; transient failures
// (EIO, unmounted volume, decode errors) leave the registry and residency
// untouched so the next lookup retries.
fn install_pidx_day_loads(
    state: &mut PidxState,
    specs: &[PidxDayLoadSpec],
    loads: Vec<(usize, Result<PidxLoadedDay, String>)>,
    now: i64,
) -> bool {
    let mut installed_any = false;
    for (index, result) in loads {
        let spec = &specs[index];
        match result {
            Ok(loaded) => {
                install_pidx_day_from_load(
                    state,
                    &spec.key,
                    &spec.key.volume_id,
                    &spec.volume_root,
                    &spec.writer_id,
                    &spec.key.camera,
                    &spec.key.day_key,
                    loaded,
                    now,
                    DEFAULT_PIDX_ACTUAL_TTL_MS,
                    DEFAULT_PIDX_DISK_MIRROR_TTL_MS,
                );
                installed_any = true;
            }
            Err(reason) if reason == "not_found" => {
                install_pidx_day_known_missing(
                    state,
                    &spec.key,
                    &spec.key.volume_id,
                    &spec.volume_root,
                    &spec.writer_id,
                    &spec.key.camera,
                    &spec.key.day_key,
                    now,
                    DEFAULT_PIDX_ACTUAL_TTL_MS,
                );
            }
            Err(_reason) => {
                state.load_failures = state.load_failures.saturating_add(1);
            }
        }
    }
    installed_any
}

fn prepare_camera_catalog_snapshot_for_camera(
    state: &PidxState,
    volume_id: &str,
    camera: &str,
) -> Option<PidxCameraCatalogSnapshot> {
    let sample = state
        .days
        .values()
        .find(|day| day.volume_id == volume_id && day.camera == camera)?;

    let mut day_keys = state
        .days
        .values()
        .filter(|day| day.volume_id == volume_id && day.camera == camera)
        .filter(|day| !disk_entries(day).is_empty())
        .map(|day| day.day_key.clone())
        .collect::<Vec<_>>();
    if let Some(registered) = state
        .catalog_day_keys
        .get(&(volume_id.to_string(), camera.to_string()))
    {
        // Evicted days are still on disk: the catalog must keep them
        // discoverable.
        day_keys.extend(registered.day_keys.keys().cloned());
    }
    day_keys.sort();
    day_keys.dedup();

    let path = PathBuf::from(preview_camera_pidx_path(
        &sample.volume_root,
        &sample.camera,
        &sample.writer_id,
    ));

    let body = if day_keys.is_empty() {
        None
    } else {
        let generation = state
            .days
            .values()
            .filter(|day| day.volume_id == volume_id && day.camera == camera)
            .map(|day| day.disk_generation.max(day.generation))
            .max()
            .unwrap_or(0);
        Some(encode_camera_file(generation, &day_keys))
    };

    Some(PidxCameraCatalogSnapshot {
        path,
        body,
        volume_id: volume_id.to_string(),
    })
}

fn write_camera_catalog_snapshot(snapshot: &PidxCameraCatalogSnapshot) -> Result<(), String> {
    match &snapshot.body {
        Some(body) => {
            // Preview-index disk IO goes through the native gateway (background class)
            // so it cannot compete invisibly with segment writes on the same disks.
            let _io_permit = crate::native_io_gateway_bounded_acquire(
                crate::NativeIoGatewayClass::RepairBackground,
                &snapshot.volume_id,
                body.len(),
                std::ptr::null(),
            );
            if let Some(parent) = snapshot.path.parent() {
                fs::create_dir_all(parent)
                    .map_err(|error| format!("pidx_camera_mkdir:{}:{error}", parent.display()))?;
            }
            let tmp_path = tmp_path(&snapshot.path);
            fs::write(&tmp_path, body)
                .map_err(|error| format!("pidx_camera_write:{}:{error}", tmp_path.display()))?;
            fs::rename(&tmp_path, &snapshot.path).map_err(|error| {
                format!(
                    "pidx_camera_rename:{}->{}:{error}",
                    tmp_path.display(),
                    snapshot.path.display()
                )
            })
        }
        None => match fs::remove_file(&snapshot.path) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == ErrorKind::NotFound => Ok(()),
            Err(error) => Err(error.to_string()),
        },
    }
}

fn write_camera_catalog_backfill(snapshot: PidxCameraCatalogSnapshot) {
    if let Err(error) = write_camera_catalog_snapshot(&snapshot) {
        {
            let mut state = STATE.lock().unwrap();
            state.materializer_failures = state.materializer_failures.saturating_add(1);
        }
        eprintln!(
            "PreviewActualIndex camera catalog backfill failed path={} error={error}",
            snapshot.path.display()
        );
    }
}

fn pidx_day_has_materializable_diff(state: &PidxState, key: &DayKey, day: &PidxDayState) -> bool {
    day.dirty
        && pidx_day_baseline_materializable(day)
        && pidx_day_changed_from_mirror(day, state.day_disk_mirror.get(key))
}

fn pidx_day_actual_disk_state(
    state: &PidxState,
    key: &DayKey,
    day: &PidxDayState,
) -> PidxActualDiskState {
    match day.disk_baseline {
        PidxDiskBaselineState::LoadFailed => PidxActualDiskState::LoadFailed,
        PidxDiskBaselineState::Unknown => PidxActualDiskState::RepairRequired,
        PidxDiskBaselineState::KnownMissing => {
            if day.entries.iter().any(preview_entry_present) {
                PidxActualDiskState::New
            } else {
                PidxActualDiskState::Missing
            }
        }
        PidxDiskBaselineState::Present => {
            if day.disk_synced || !day.dirty {
                PidxActualDiskState::Synced
            } else if state.day_disk_mirror.contains_key(key) {
                PidxActualDiskState::Changed
            } else {
                PidxActualDiskState::RepairRequired
            }
        }
    }
}

fn pidx_day_changed_from_mirror(day: &PidxDayState, mirror: Option<&PidxDayDiskMirror>) -> bool {
    let Some(mirror) = mirror else {
        return false;
    };
    preview_entry_lists_differ(&disk_entries(day), &mirror.entries)
}

fn pidx_day_baseline_materializable(day: &PidxDayState) -> bool {
    matches!(
        day.disk_baseline,
        PidxDiskBaselineState::Present | PidxDiskBaselineState::KnownMissing
    )
}

#[allow(clippy::too_many_arguments)]
fn ensure_day_loaded(
    state: &mut PidxState,
    key: &DayKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> bool {
    state.reads = state.reads.saturating_add(1);
    if let Some(day) = state.days.get_mut(key) {
        if !matches!(
            day.disk_baseline,
            PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed
        ) {
            state.hits = state.hits.saturating_add(1);
            day.expires_at_ms = expires_at(now, actual_ttl_ms);
            return true;
        }
    }

    state.misses = state.misses.saturating_add(1);
    let path = preview_day_pidx_path(volume_root, camera, day_key, writer_id);
    match load_day_from_pidx(&path, volume_id, volume_root, writer_id, camera, day_key) {
        Ok(loaded) => {
            install_pidx_day_from_load(
                state,
                key,
                volume_id,
                volume_root,
                writer_id,
                camera,
                day_key,
                loaded,
                now,
                actual_ttl_ms,
                disk_mirror_ttl_ms,
            );
            return true;
        }
        Err(reason) => {
            if reason != "not_found" {
                state.load_failures = state.load_failures.saturating_add(1);
            }
        }
    }

    install_pidx_day_known_missing(
        state,
        key,
        volume_id,
        volume_root,
        writer_id,
        camera,
        day_key,
        now,
        actual_ttl_ms,
    );
    true
}

type PidxLoadedDay = (PidxDayState, u64, u64);

#[allow(clippy::too_many_arguments)]
fn install_pidx_day_from_load(
    state: &mut PidxState,
    key: &DayKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
    loaded: PidxLoadedDay,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) {
    let (mut day, header_generation, bytes) = loaded;
    let mirror = pidx_day_disk_mirror_from_entries(
        header_generation,
        &disk_entries(&day),
        bytes,
        now,
        disk_mirror_ttl_ms,
    );
    merge_existing_day_overlay(state.days.remove(key), &mut day);
    day.expires_at_ms = expires_at(now, actual_ttl_ms);
    day.disk_baseline = PidxDiskBaselineState::Present;
    catalog_registry_insert(state, volume_id, camera, volume_root, writer_id, day_key);
    day.disk_generation = header_generation;
    day.dirty = pidx_day_changed_from_mirror(&day, Some(&mirror));
    day.disk_synced = !day.dirty;
    if day.dirty {
        state.day_disk_mirror.insert(key.clone(), mirror);
    } else {
        state.day_disk_mirror.remove(key);
    }
    state.days.insert(key.clone(), day);
}

#[allow(clippy::too_many_arguments)]
fn install_pidx_day_known_missing(
    state: &mut PidxState,
    key: &DayKey,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
    now: i64,
    actual_ttl_ms: i64,
) {
    let mut day = empty_day_state(
        volume_id,
        volume_root,
        writer_id,
        camera,
        day_key,
        PidxDiskBaselineState::KnownMissing,
        now,
        actual_ttl_ms,
    );
    day.disk_synced = true;
    catalog_registry_remove(state, volume_id, camera, day_key);
    state.day_disk_mirror.remove(key);
    state.days.insert(key.clone(), day);
}

fn ensure_day_mirror_before_mutation(
    state: &mut PidxState,
    key: &DayKey,
    now: i64,
    disk_mirror_ttl_ms: i64,
) {
    if state.day_disk_mirror.contains_key(key) {
        return;
    }

    if let Some(day) = state.days.get(key) {
        if day.disk_synced {
            let mirror = match day.disk_baseline {
                PidxDiskBaselineState::Present => pidx_day_disk_mirror_from_day_state(
                    day,
                    day.disk_generation,
                    now,
                    disk_mirror_ttl_ms,
                ),
                PidxDiskBaselineState::KnownMissing => {
                    pidx_empty_day_disk_mirror(now, disk_mirror_ttl_ms)
                }
                PidxDiskBaselineState::Unknown | PidxDiskBaselineState::LoadFailed => return,
            };
            state.day_disk_mirror.insert(key.clone(), mirror);
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn empty_day_state(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
    disk_baseline: PidxDiskBaselineState,
    now: i64,
    actual_ttl_ms: i64,
) -> PidxDayState {
    PidxDayState {
        volume_id: volume_id.to_string(),
        volume_root: volume_root.to_string(),
        writer_id: writer_id.to_string(),
        camera: camera.to_string(),
        day_key: day_key.to_string(),
        day_pidx_path: preview_day_pidx_path(volume_root, camera, day_key, writer_id),
        entries: Vec::new(),
        generation: 0,
        disk_generation: 0,
        dirty: false,
        disk_synced: false,
        disk_baseline,
        updated_ms: now,
        expires_at_ms: expires_at(now, actual_ttl_ms),
    }
}

fn merge_existing_day_overlay(existing: Option<PidxDayState>, day: &mut PidxDayState) {
    let Some(existing) = existing else {
        return;
    };
    day.generation = day.generation.max(existing.generation);
    day.updated_ms = day.updated_ms.max(existing.updated_ms);
    day.expires_at_ms = day.expires_at_ms.max(existing.expires_at_ms);
    for entry in existing.entries {
        upsert_entry(&mut day.entries, entry);
    }
    day.dirty = existing.dirty;
}

fn upsert_entry(entries: &mut Vec<PreviewEntry>, entry: PreviewEntry) {
    let key = preview_entry_key(&entry);
    if let Some(existing) = entries
        .iter_mut()
        .find(|candidate| preview_entry_key(candidate) == key)
    {
        *existing = entry;
    } else {
        entries.push(entry);
    }
    sort_entries(entries);
}

fn mark_day_dirty(day: &mut PidxDayState, generation: u64, now: i64, actual_ttl_ms: i64) {
    day.generation = generation;
    day.dirty = true;
    day.disk_synced = false;
    day.updated_ms = now;
    day.expires_at_ms = expires_at(now, actual_ttl_ms);
    sort_entries(&mut day.entries);
}

fn import_prepared_legacy_day(
    state: &mut PidxState,
    prepared: PreparedLegacyMigrationDay,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) {
    let key = prepared.key;
    let existing = state.days.remove(&key);
    let mut day = prepared.day;
    merge_existing_day_overlay(existing, &mut day);
    if day.dirty {
        day.disk_synced = false;
    }
    state.days.insert(key.clone(), day);

    ensure_day_mirror_before_mutation(state, &key, now, disk_mirror_ttl_ms);

    if let Some(day) = state.days.get_mut(&key) {
        for entry in prepared.legacy_entries {
            upsert_entry(&mut day.entries, entry);
        }
        mark_day_dirty(day, next_generation(), now, actual_ttl_ms);
    }
}

fn pidx_day_disk_mirror_from_day_state(
    day: &PidxDayState,
    generation: u64,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxDayDiskMirror {
    pidx_day_disk_mirror_from_entries(
        generation,
        &disk_entries(day),
        day_file_estimated_bytes(day),
        now,
        disk_mirror_ttl_ms,
    )
}

fn pidx_day_disk_mirror_from_entries(
    generation: u64,
    entries: &[PreviewEntry],
    bytes: u64,
    now: i64,
    disk_mirror_ttl_ms: i64,
) -> PidxDayDiskMirror {
    PidxDayDiskMirror {
        generation,
        entries: sorted_entry_list(entries),
        bytes,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

fn pidx_empty_day_disk_mirror(now: i64, disk_mirror_ttl_ms: i64) -> PidxDayDiskMirror {
    PidxDayDiskMirror {
        generation: 0,
        entries: Vec::new(),
        bytes: 0,
        loaded_at_ms: now,
        expires_at_ms: expires_at(now, disk_mirror_ttl_ms),
    }
}

fn prepare_day_snapshot(key: &DayKey, day: &PidxDayState) -> Result<PidxPreparedJob, String> {
    let generation = day.generation;
    let disk_entries = disk_entries(day);
    let body = if disk_entries.is_empty() {
        None
    } else {
        Some(encode_day_file(generation, &disk_entries))
    };
    let bytes = body.as_ref().map(|body| body.len() as u64).unwrap_or(0);
    let mirror = pidx_day_disk_mirror_from_entries(
        generation,
        &disk_entries,
        bytes,
        now_ms(),
        DEFAULT_PIDX_DISK_MIRROR_TTL_MS,
    );

    Ok(PidxPreparedJob {
        volume_id: key.volume_id.clone(),
        key: key.clone(),
        snapshot: PidxPreparedSnapshot {
            path: PathBuf::from(&day.day_pidx_path),
            body,
            mirror,
        },
    })
}

fn write_prepared_snapshot(snapshot: &PidxPreparedSnapshot, volume_id: &str) -> Result<(), String> {
    match &snapshot.body {
        Some(body) => {
            let _io_permit = crate::native_io_gateway_bounded_acquire(
                crate::NativeIoGatewayClass::RepairBackground,
                volume_id,
                body.len(),
                std::ptr::null(),
            );
            if let Some(parent) = snapshot.path.parent() {
                fs::create_dir_all(parent)
                    .map_err(|error| format!("pidx_mkdir:{}:{error}", parent.display()))?;
            }
            let tmp_path = tmp_path(&snapshot.path);
            fs::write(&tmp_path, body)
                .map_err(|error| format!("pidx_write:{}:{error}", tmp_path.display()))?;
            fs::rename(&tmp_path, &snapshot.path).map_err(|error| {
                format!(
                    "pidx_rename:{}->{}:{error}",
                    tmp_path.display(),
                    snapshot.path.display()
                )
            })
        }
        None => match fs::remove_file(&snapshot.path) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == ErrorKind::NotFound => Ok(()),
            Err(error) => Err(error.to_string()),
        },
    }
}

#[allow(clippy::too_many_arguments)]
fn pidx_read_permit(volume_id: &str) -> Option<crate::NativeIoGatewayPermit<'static>> {
    // PIDX baseline reads are governed like the HIDX/CIDX cold-loads (IndexRead): preview
    // read/planner paths used to hit cold volumes invisibly. NIF-reachable, so
    // the wait is bounded (fail-open on timeout).
    crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexRead,
        volume_id,
        1,
        std::ptr::null(),
    )
}

fn load_day_from_pidx(
    path: &str,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
) -> Result<(PidxDayState, u64, u64), String> {
    let _io_permit = pidx_read_permit(volume_id);
    let body = fs::read(path).map_err(|error| {
        if error.kind() == ErrorKind::NotFound {
            "not_found".to_string()
        } else {
            error.to_string()
        }
    })?;
    let (generation, entries) = decode_day_file(&body)?;
    let now = now_ms();
    let mut day = empty_day_state(
        volume_id,
        volume_root,
        writer_id,
        camera,
        day_key,
        PidxDiskBaselineState::Present,
        now,
        DEFAULT_PIDX_ACTUAL_TTL_MS,
    );
    day.entries = entries;
    day.generation = generation;
    day.disk_generation = generation;
    day.disk_synced = true;
    day.disk_baseline = PidxDiskBaselineState::Present;
    Ok((day, generation, body.len() as u64))
}

fn encode_day_file(generation: u64, entries: &[PreviewEntry]) -> Vec<u8> {
    let mut payload = Vec::new();
    for entry in sorted_entry_list(entries) {
        push_i64_be(&mut payload, entry.unix_ms);
        payload.push(format_id(&entry.format));
        payload.push(PIDX_STATUS_READY);
        push_u64_be(&mut payload, entry.size.unwrap_or(u64::MAX));
        let path_bytes = entry.path.as_bytes();
        let settings = entry.settings_hash.as_deref().unwrap_or("").as_bytes();
        push_u32_be(&mut payload, path_bytes.len().min(u32::MAX as usize) as u32);
        push_u16_be(&mut payload, settings.len().min(u16::MAX as usize) as u16);
        payload.extend_from_slice(path_bytes);
        payload.extend_from_slice(settings);
    }

    let mut body = Vec::with_capacity(PIDX_DAY_HEADER_SIZE + payload.len());
    body.extend_from_slice(PIDX_DAY_MAGIC);
    push_u16_be(&mut body, PIDX_DAY_VERSION);
    push_u16_be(&mut body, 0);
    push_u32_be(&mut body, entries.len().min(u32::MAX as usize) as u32);
    push_u64_be(&mut body, generation);
    push_i64_be(&mut body, now_unix());
    push_u32_be(&mut body, crc32fast::hash(&payload));
    push_u32_be(&mut body, 0);
    debug_assert_eq!(body.len(), PIDX_DAY_HEADER_SIZE);
    body.extend_from_slice(&payload);
    body
}

fn decode_day_file(body: &[u8]) -> Result<(u64, Vec<PreviewEntry>), String> {
    if body.len() < PIDX_DAY_HEADER_SIZE || &body[0..16] != PIDX_DAY_MAGIC {
        return Err("bad_pidx_day_magic".to_string());
    }
    let version = read_u16_be(body, 16).ok_or("bad_pidx_day_version")?;
    if version != PIDX_DAY_VERSION {
        return Err("unsupported_pidx_day_version".to_string());
    }
    let count = read_u32_be(body, 20).ok_or("bad_pidx_day_count")? as usize;
    let generation = read_u64_be(body, 24).ok_or("bad_pidx_day_generation")?;
    let expected_crc = read_u32_be(body, 40).ok_or("bad_pidx_day_crc")?;
    let payload = &body[PIDX_DAY_HEADER_SIZE..];
    if crc32fast::hash(payload) != expected_crc {
        return Err("bad_pidx_day_payload_crc".to_string());
    }

    let mut entries = Vec::with_capacity(count);
    let mut offset = 0_usize;
    for _index in 0..count {
        if offset + PIDX_DAY_ENTRY_FIXED_SIZE > payload.len() {
            return Err("truncated_pidx_day_entry".to_string());
        }
        let unix_ms = read_i64_be(payload, offset).ok_or("bad_pidx_entry_unix")?;
        offset += 8;
        let format = format_from_id(payload[offset]);
        offset += 1;
        let _status = payload[offset];
        offset += 1;
        let size_value = read_u64_be(payload, offset).ok_or("bad_pidx_entry_size")?;
        offset += 8;
        let path_len = read_u32_be(payload, offset).ok_or("bad_pidx_entry_path_len")? as usize;
        offset += 4;
        let settings_len =
            read_u16_be(payload, offset).ok_or("bad_pidx_entry_settings_len")? as usize;
        offset += 2;
        if offset + path_len + settings_len > payload.len() {
            return Err("truncated_pidx_entry_strings".to_string());
        }
        let path = String::from_utf8_lossy(&payload[offset..offset + path_len]).to_string();
        offset += path_len;
        let settings_hash = if settings_len > 0 {
            Some(String::from_utf8_lossy(&payload[offset..offset + settings_len]).to_string())
        } else {
            None
        };
        offset += settings_len;
        if path.is_empty() || format.is_empty() {
            continue;
        }
        entries.push(PreviewEntry {
            unix_ms,
            format,
            path,
            status: "ready".to_string(),
            settings_hash,
            size: if size_value == u64::MAX {
                None
            } else {
                Some(size_value)
            },
        });
    }
    sort_entries(&mut entries);
    Ok((generation, entries))
}

fn load_camera_day_keys_from_pidx(
    volume_id: &str,
    path: &str,
) -> Result<(u64, Vec<String>, u64), String> {
    let _io_permit = pidx_read_permit(volume_id);
    let body = fs::read(path).map_err(|error| {
        if error.kind() == ErrorKind::NotFound {
            "not_found".to_string()
        } else {
            error.to_string()
        }
    })?;
    let (generation, day_keys) = decode_camera_file(&body)?;
    Ok((generation, day_keys, body.len() as u64))
}

fn encode_camera_file(generation: u64, day_keys: &[String]) -> Vec<u8> {
    let mut keys = day_keys
        .iter()
        .filter(|day_key| valid_day_key(day_key))
        .cloned()
        .collect::<Vec<_>>();
    keys.sort();
    keys.dedup();

    let mut payload = Vec::new();
    for day_key in keys.iter() {
        let bytes = day_key.as_bytes();
        push_u16_be(&mut payload, bytes.len().min(u16::MAX as usize) as u16);
        payload.extend_from_slice(bytes);
    }

    let mut body = Vec::with_capacity(PIDX_CAMERA_HEADER_SIZE + payload.len());
    body.extend_from_slice(PIDX_CAMERA_MAGIC);
    push_u16_be(&mut body, PIDX_CAMERA_VERSION);
    push_u16_be(&mut body, 0);
    push_u32_be(&mut body, keys.len().min(u32::MAX as usize) as u32);
    push_u64_be(&mut body, generation);
    push_i64_be(&mut body, now_unix());
    push_u32_be(&mut body, crc32fast::hash(&payload));
    push_u32_be(&mut body, 0);
    debug_assert_eq!(body.len(), PIDX_CAMERA_HEADER_SIZE);
    body.extend_from_slice(&payload);
    body
}

fn decode_camera_file(body: &[u8]) -> Result<(u64, Vec<String>), String> {
    if body.len() < PIDX_CAMERA_HEADER_SIZE || &body[0..16] != PIDX_CAMERA_MAGIC {
        return Err("bad_pidx_camera_magic".to_string());
    }
    let version = read_u16_be(body, 16).ok_or("bad_pidx_camera_version")?;
    if version != PIDX_CAMERA_VERSION {
        return Err("unsupported_pidx_camera_version".to_string());
    }
    let count = read_u32_be(body, 20).ok_or("bad_pidx_camera_count")? as usize;
    let generation = read_u64_be(body, 24).ok_or("bad_pidx_camera_generation")?;
    let expected_crc = read_u32_be(body, 40).ok_or("bad_pidx_camera_crc")?;
    let payload = &body[PIDX_CAMERA_HEADER_SIZE..];
    if crc32fast::hash(payload) != expected_crc {
        return Err("bad_pidx_camera_payload_crc".to_string());
    }

    let mut day_keys = Vec::with_capacity(count);
    let mut offset = 0_usize;
    for _index in 0..count {
        if offset + PIDX_CAMERA_ENTRY_FIXED_SIZE > payload.len() {
            return Err("truncated_pidx_camera_entry".to_string());
        }
        let len = read_u16_be(payload, offset).ok_or("bad_pidx_camera_day_len")? as usize;
        offset += 2;
        if offset + len > payload.len() {
            return Err("truncated_pidx_camera_day".to_string());
        }
        let day_key = String::from_utf8_lossy(&payload[offset..offset + len]).to_string();
        offset += len;
        if valid_day_key(&day_key) {
            push_unique(&mut day_keys, day_key);
        }
    }
    day_keys.sort();
    Ok((generation, day_keys))
}

#[allow(clippy::too_many_arguments)]
fn load_camera_catalog_days_for_camera(
    state: &mut PidxState,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    now: i64,
    actual_ttl_ms: i64,
    disk_mirror_ttl_ms: i64,
) -> Option<PidxCameraCatalogSnapshot> {
    let mut should_backfill_catalog = false;
    let mut day_keys = state
        .days
        .keys()
        .filter(|key| key.volume_id == volume_id && key.camera == camera)
        .map(|key| key.day_key.clone())
        .collect::<Vec<_>>();

    let path = preview_camera_pidx_path(volume_root, camera, writer_id);
    match load_camera_day_keys_from_pidx(volume_id, &path) {
        Ok((_generation, loaded_day_keys, _bytes)) => {
            for day_key in loaded_day_keys {
                catalog_registry_insert(state, volume_id, camera, volume_root, writer_id, &day_key);
                push_unique(&mut day_keys, day_key);
            }
        }
        Err(reason) if reason == "not_found" => {
            should_backfill_catalog = true;
            for hour_key in
                load_cidx_hour_summaries(volume_id, volume_root, camera, writer_id).into_keys()
            {
                if let Some(day_key) = day_key_from_hour_key(&hour_key) {
                    push_unique(&mut day_keys, day_key);
                }
            }
        }
        Err(_reason) => {
            state.load_failures = state.load_failures.saturating_add(1);
        }
    }

    day_keys.sort();
    for day_key in day_keys {
        if !valid_day_key(&day_key) {
            continue;
        }
        let key = DayKey {
            volume_id: volume_id.to_string(),
            camera: camera.to_string(),
            day_key: day_key.clone(),
        };
        ensure_day_loaded(
            state,
            &key,
            volume_id,
            volume_root,
            writer_id,
            camera,
            &day_key,
            now,
            actual_ttl_ms,
            disk_mirror_ttl_ms,
        );
    }

    if should_backfill_catalog {
        prepare_camera_catalog_snapshot_for_camera(state, volume_id, camera)
    } else {
        None
    }
}

#[allow(clippy::too_many_arguments)]
fn prepare_legacy_camera_migration(
    env: Env<'_>,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    now: i64,
    actual_ttl_ms: i64,
) -> PreparedLegacyMigration {
    let legacy_camera =
        load_legacy_camera_summaries_from_candidates(env, volume_root, camera, writer_id);
    let legacy_camera_paths = legacy_camera.paths.clone();
    let legacy_camera_file_present = legacy_camera.paths.is_empty()
        && legacy_camera_index_present(volume_root, camera, writer_id);
    let legacy_camera_path = legacy_camera.paths.first().cloned();
    let mut summaries = legacy_camera.summaries;

    for (hour_key, summary) in load_cidx_hour_summaries(volume_id, volume_root, camera, writer_id) {
        summaries.entry(hour_key).or_insert(summary);
    }

    if summaries.is_empty() && legacy_camera_file_present {
        let camera_paths = present_legacy_camera_paths(volume_root, camera, writer_id);
        return PreparedLegacyMigration {
            days: Vec::new(),
            camera_paths: camera_paths.clone(),
            legacy_paths: Vec::new(),
            read_failure_paths: camera_paths
                .iter()
                .cloned()
                .map(|path| LegacyReadFailure {
                    path,
                    reason: "bad_legacy_camera_index".to_string(),
                })
                .collect(),
            total_hours: 0,
            read_failures: 1,
            write_failures: 0,
        };
    }

    let total_hours = summaries.len() as u64;
    let legacy_camera_path_label = legacy_camera_path.as_deref().unwrap_or("-");
    let mut logged_migration_start = legacy_camera_path.is_some();
    if logged_migration_start {
        eprintln!(
            "PreviewActualIndex legacy migration camera={camera} writer_id={writer_id} path={legacy_camera_path_label} hours={total_hours} started"
        );
    }

    let mut grouped: HashMap<String, Vec<PreviewEntry>> = HashMap::new();
    let mut legacy_hours_by_day: HashMap<String, Vec<LegacyMigrationHour>> = HashMap::new();
    let mut legacy_paths = Vec::new();
    let mut read_failure_paths = Vec::new();
    let mut read_failures = 0_u64;
    let mut processed_hours = 0_usize;
    for summary in summaries.values() {
        let preview_dir_abs = absolute_from_root(volume_root, &summary.preview_dir);
        match load_legacy_hour_previews_from_candidates(
            env,
            legacy_preview_hour_pidx_paths_from_summary(&preview_dir_abs, summary, writer_id),
            volume_root,
            camera,
        ) {
            Ok(Some((legacy_hour_path, entries))) => {
                if !logged_migration_start {
                    logged_migration_start = true;
                    eprintln!(
                        "PreviewActualIndex legacy migration camera={camera} writer_id={writer_id} path={legacy_camera_path_label} hours={total_hours} started"
                    );
                }

                if !legacy_hour_entries_complete(summary, &entries) {
                    read_failures = read_failures.saturating_add(1);
                    read_failure_paths.push(LegacyReadFailure {
                        path: legacy_hour_path,
                        reason: "incomplete_legacy_hour_index".to_string(),
                    });
                    continue;
                }

                if let Some(day_key) = day_key_from_hour_key(&summary.hour_key) {
                    push_unique(&mut legacy_paths, legacy_hour_path.clone());
                    let grouped_entries = grouped.entry(day_key.clone()).or_default();
                    for entry in entries.iter().cloned() {
                        upsert_entry(grouped_entries, entry);
                    }
                    legacy_hours_by_day
                        .entry(day_key)
                        .or_default()
                        .push(LegacyMigrationHour { entries });
                } else {
                    read_failures = read_failures.saturating_add(1);
                    read_failure_paths.push(LegacyReadFailure {
                        path: legacy_hour_path,
                        reason: "invalid_hour_key".to_string(),
                    });
                }
            }
            Ok(None) => {}
            Err(_reason) => {
                read_failures = read_failures.saturating_add(1);
                read_failure_paths.push(LegacyReadFailure {
                    path: read_failure_path_from_reason(&_reason),
                    reason: _reason,
                });
            }
        }

        processed_hours = processed_hours.saturating_add(1);
        if logged_migration_start
            && (processed_hours % 64 == 0 || processed_hours == total_hours as usize)
        {
            eprintln!(
                "PreviewActualIndex legacy migration camera={camera} processed={processed_hours}/{total_hours} current_hour={}",
                summary.hour_key
            );
        }
    }

    let mut prepared_days = Vec::new();
    let write_failures = 0_u64;
    for (day_key, entries) in grouped {
        let path = preview_day_pidx_path(volume_root, camera, &day_key, writer_id);
        let legacy_hours = legacy_hours_by_day.remove(&day_key).unwrap_or_default();
        if legacy_hours.is_empty() {
            read_failures = read_failures.saturating_add(1);
            read_failure_paths.push(LegacyReadFailure {
                path: path.clone(),
                reason: "missing_prepared_legacy_hours".to_string(),
            });
            continue;
        }

        let key = DayKey {
            volume_id: volume_id.to_string(),
            camera: camera.to_string(),
            day_key: day_key.clone(),
        };

        let mut day =
            match load_day_from_pidx(&path, volume_id, volume_root, writer_id, camera, &day_key) {
                Ok((mut loaded, generation, _bytes)) => {
                    loaded.expires_at_ms = expires_at(now, actual_ttl_ms);
                    loaded.generation = generation;
                    loaded.disk_generation = generation;
                    loaded.disk_synced = true;
                    loaded.disk_baseline = PidxDiskBaselineState::Present;
                    loaded
                }
                Err(reason) if reason == "not_found" => {
                    let mut missing = empty_day_state(
                        volume_id,
                        volume_root,
                        writer_id,
                        camera,
                        &day_key,
                        PidxDiskBaselineState::KnownMissing,
                        now,
                        actual_ttl_ms,
                    );
                    missing.disk_synced = true;
                    missing
                }
                Err(_reason) => {
                    read_failures = read_failures.saturating_add(1);
                    read_failure_paths.push(LegacyReadFailure {
                        path: path.clone(),
                        reason: format!("day_pidx_load_failed:{_reason}"),
                    });
                    continue;
                }
            };
        day.dirty = false;
        day.disk_synced = true;
        prepared_days.push(PreparedLegacyMigrationDay {
            key,
            day,
            legacy_entries: sorted_entry_list(&entries),
            legacy_hours: legacy_hours.clone(),
        });
    }

    PreparedLegacyMigration {
        days: prepared_days,
        camera_paths: legacy_camera_paths,
        legacy_paths,
        read_failure_paths,
        total_hours,
        read_failures,
        write_failures,
    }
}

fn load_cidx_hour_summaries(
    volume_id: &str,
    volume_root: &str,
    camera: &str,
    writer_id: &str,
) -> HashMap<String, PreviewHourSummary> {
    let mut summaries = HashMap::new();

    for entry in crate::actual_index_state::cidx_actual_snapshot_entries(volume_id, camera) {
        insert_cidx_hour_summary(&mut summaries, volume_root, camera, writer_id, entry);
    }

    let cidx_path = camera_cidx_path(volume_root, camera, writer_id);
    let Ok(Some(snapshot)) = crate::cidx_load_snapshot(volume_id, &cidx_path) else {
        return summaries;
    };

    for entry in snapshot.entries {
        insert_cidx_hour_summary(&mut summaries, volume_root, camera, writer_id, entry);
    }

    summaries
}

fn insert_cidx_hour_summary(
    summaries: &mut HashMap<String, PreviewHourSummary>,
    volume_root: &str,
    camera: &str,
    writer_id: &str,
    entry: crate::CidxSnapshotEntry,
) {
    if entry.segment_count == 0 || entry.hour_key.is_empty() {
        return;
    }

    let preview_dir_abs = camera_root(volume_root, camera)
        .join(&entry.hour_key)
        .join(".previews");
    let preview_dir = relative_to_root(volume_root, &preview_dir_abs.to_string_lossy());
    summaries
        .entry(entry.hour_key.clone())
        .or_insert(PreviewHourSummary {
            hour_key: entry.hour_key,
            preview_dir,
            index_file: legacy_preview_hour_filename(writer_id),
            counts_mp4: 0,
            counts_jpg: 0,
            from_unix_ms: entry.from_unix_ms,
            to_unix_ms: entry.to_unix_ms,
            latest_mp4: None,
            latest_jpg: None,
            generation: entry.generation,
        });
}

struct LegacyCameraSummaries {
    paths: Vec<String>,
    summaries: HashMap<String, PreviewHourSummary>,
}

fn load_legacy_camera_summaries_from_candidates(
    env: Env<'_>,
    volume_root: &str,
    camera: &str,
    writer_id: &str,
) -> LegacyCameraSummaries {
    let mut paths = Vec::new();
    let mut merged = HashMap::new();

    for path in legacy_preview_camera_read_paths(volume_root, camera, writer_id) {
        if !is_legacy_camera_index_path(&path) {
            continue;
        }
        if let Ok(summaries) = load_legacy_camera_summaries(env, &path, writer_id) {
            push_unique(&mut paths, path);
            for (hour_key, summary) in summaries {
                merged.insert(hour_key, summary);
            }
        }
    }

    LegacyCameraSummaries {
        paths,
        summaries: merged,
    }
}

fn legacy_camera_index_present(volume_root: &str, camera: &str, writer_id: &str) -> bool {
    legacy_preview_camera_paths(volume_root, camera, writer_id)
        .iter()
        .any(|path| is_legacy_camera_index_path(path))
}

fn present_legacy_camera_paths(volume_root: &str, camera: &str, writer_id: &str) -> Vec<String> {
    legacy_preview_camera_paths(volume_root, camera, writer_id)
        .into_iter()
        .filter(|path| is_legacy_camera_index_path(path))
        .collect()
}

fn legacy_preview_camera_read_paths(
    volume_root: &str,
    camera: &str,
    writer_id: &str,
) -> Vec<String> {
    legacy_preview_camera_paths(volume_root, camera, writer_id)
        .into_iter()
        .filter_map(|path| {
            if path.ends_with(".pidx") {
                relocate_legacy_camera_pidx_for_migration(&path)
            } else if is_legacy_camera_index_path(&path) {
                Some(path)
            } else {
                None
            }
        })
        .collect()
}

fn relocate_legacy_camera_pidx_for_migration(path: &str) -> Option<String> {
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::RepairBackground,
        "",
        1,
        std::ptr::null(),
    );
    let body = fs::read(path).ok()?;
    decode_legacy_best_header(&body, LEGACY_PIDX_KIND_CAMERA)?;

    let path_buf = Path::new(path);
    let filename = path_buf.file_name()?.to_string_lossy();
    let parent = path_buf.parent().unwrap_or_else(|| Path::new(""));
    let stamp = now_ms();

    for attempt in 0..16 {
        let renamed = parent.join(format!("{filename}.legacy-v1-{stamp}-{attempt}"));
        match fs::rename(path_buf, &renamed) {
            Ok(()) => return Some(renamed.to_string_lossy().to_string()),
            Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
            Err(error) if error.kind() == ErrorKind::NotFound => return None,
            Err(error) => {
                eprintln!(
                    "PreviewActualIndex legacy migration failed to rename legacy camera PIDX path={path} error={error}"
                );
                return Some(path.to_string());
            }
        }
    }

    Some(path.to_string())
}

fn is_legacy_camera_index_path(path: &str) -> bool {
    if path.ends_with(".term") {
        return fs::metadata(path).is_ok();
    }

    let Ok(body) = fs::read(path) else {
        return false;
    };
    decode_legacy_best_header(&body, LEGACY_PIDX_KIND_CAMERA).is_some()
}

fn read_failure_path_from_reason(reason: &str) -> String {
    reason
        .split_once(':')
        .map(|(path, _reason)| path.to_string())
        .unwrap_or_else(|| "-".to_string())
}

fn load_legacy_camera_summaries(
    env: Env<'_>,
    path: &str,
    writer_id: &str,
) -> Result<HashMap<String, PreviewHourSummary>, String> {
    match load_legacy_pidx_record_terms(env, path, LEGACY_PIDX_KIND_CAMERA) {
        Ok((_header, terms, _bytes)) => {
            let mut hours = HashMap::new();
            for term in terms {
                apply_legacy_camera_record(&mut hours, term, writer_id);
            }
            Ok(hours)
        }
        Err(_reason) => load_legacy_camera_term_summaries(env, path, writer_id),
    }
}

fn load_legacy_camera_term_summaries(
    env: Env<'_>,
    path: &str,
    writer_id: &str,
) -> Result<HashMap<String, PreviewHourSummary>, String> {
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::RepairBackground,
        "",
        1,
        std::ptr::null(),
    );
    let body = fs::read(path).map_err(|error| {
        if error.kind() == ErrorKind::NotFound {
            "not_found".to_string()
        } else {
            error.to_string()
        }
    })?;
    let Some((term, _read)) = env.binary_to_term(&body) else {
        return Err("bad_legacy_camera_term".to_string());
    };

    let hours_term = term.map_get(atoms::hours()).unwrap_or(term);
    legacy_camera_hours_from_term(hours_term, writer_id)
        .ok_or_else(|| "bad_legacy_camera_hours".to_string())
}

fn load_legacy_hour_previews_from_candidates(
    env: Env<'_>,
    paths: Vec<String>,
    volume_root: &str,
    camera: &str,
) -> Result<Option<(String, Vec<PreviewEntry>)>, String> {
    let mut load_error = None;
    for path in paths {
        match load_legacy_hour_previews(env, &path, volume_root, camera) {
            Ok(entries) => return Ok(Some((path, entries))),
            Err(reason) if reason == "not_found" => {}
            Err(reason) => {
                if load_error.is_none() {
                    load_error = Some(format!("{path}:{reason}"));
                }
            }
        }
    }
    match load_error {
        Some(error) => Err(error),
        None => Ok(None),
    }
}

fn legacy_hour_entries_complete(summary: &PreviewHourSummary, entries: &[PreviewEntry]) -> bool {
    let mp4 = entries
        .iter()
        .filter(|entry| preview_entry_present(entry) && entry.format == "mp4")
        .count() as u64;
    let jpg = entries
        .iter()
        .filter(|entry| preview_entry_present(entry) && entry.format == "jpg")
        .count() as u64;

    if summary.counts_mp4 == 0 && summary.counts_jpg == 0 {
        return mp4.saturating_add(jpg) > 0;
    }

    mp4 >= summary.counts_mp4 && jpg >= summary.counts_jpg
}

fn day_file_contains_legacy_hours(
    path: &str,
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    day_key: &str,
    legacy_hours: &[LegacyMigrationHour],
) -> bool {
    let Ok((written, _generation, _bytes)) =
        load_day_from_pidx(path, volume_id, volume_root, writer_id, camera, day_key)
    else {
        return false;
    };

    let written_keys = written
        .entries
        .iter()
        .map(preview_entry_key)
        .collect::<HashSet<_>>();

    legacy_hours.iter().all(|hour| {
        !hour.entries.is_empty()
            && hour
                .entries
                .iter()
                .all(|entry| written_keys.contains(&preview_entry_key(entry)))
    })
}

fn load_legacy_hour_previews(
    env: Env<'_>,
    path: &str,
    volume_root: &str,
    camera: &str,
) -> Result<Vec<PreviewEntry>, String> {
    let (_header, terms, _bytes) =
        match load_legacy_pidx_record_terms(env, path, LEGACY_PIDX_KIND_HOUR) {
            Ok(loaded) => loaded,
            Err(_reason) => return load_legacy_hour_term_previews(env, path, volume_root, camera),
        };

    let mut previews = HashMap::<(i64, String, String), PreviewEntry>::new();
    for term in terms {
        apply_legacy_hour_record(&mut previews, term, volume_root, camera);
    }
    Ok(previews.into_values().collect())
}

fn load_legacy_hour_term_previews(
    env: Env<'_>,
    path: &str,
    volume_root: &str,
    camera: &str,
) -> Result<Vec<PreviewEntry>, String> {
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::RepairBackground,
        "",
        1,
        std::ptr::null(),
    );
    let body = fs::read(path).map_err(|error| {
        if error.kind() == ErrorKind::NotFound {
            "not_found".to_string()
        } else {
            error.to_string()
        }
    })?;
    let Some((term, _read)) = env.binary_to_term(&body) else {
        return Err("bad_legacy_hour_term".to_string());
    };

    let previews_term = term
        .map_get(atoms::previews())
        .or_else(|_| {
            term.map_get(atoms::index())
                .and_then(|index| index.map_get(atoms::previews()))
        })
        .unwrap_or(term);

    let list = previews_term
        .decode::<Vec<Term>>()
        .map_err(|_| "bad_legacy_hour_previews".to_string())?;

    let mut previews = HashMap::<(i64, String, String), PreviewEntry>::new();
    for term in list {
        if let Some(entry) = legacy_preview_entry_from_term(term, volume_root, camera) {
            previews.insert(preview_entry_key(&entry), entry);
        }
    }
    Ok(previews.into_values().collect())
}

fn apply_legacy_camera_record(
    hours: &mut HashMap<String, PreviewHourSummary>,
    record: Term<'_>,
    writer_id: &str,
) {
    let Some(kind) = record_atom(record, atoms::type_atom()) else {
        return;
    };
    if kind == atoms::snapshot() {
        if let Ok(index) = record.map_get(atoms::index()) {
            if let Ok(hours_term) = index.map_get(atoms::hours()) {
                if let Some(loaded) = legacy_camera_hours_from_term(hours_term, writer_id) {
                    *hours = loaded;
                }
            }
        }
    } else if kind == atoms::upsert_hour() || kind == atoms::upsert_preview() {
        let Some(hour_key) = record_string(record, atoms::hour_key()) else {
            return;
        };
        let summary_term = if kind == atoms::upsert_hour() {
            record.map_get(atoms::summary()).ok()
        } else {
            None
        };
        if let Some(summary) =
            summary_term.and_then(|term| legacy_hour_summary_from_term(term, writer_id))
        {
            hours.insert(hour_key, summary);
        }
    } else if kind == atoms::delete_hours() {
        if let Ok(hour_keys_term) = record.map_get(atoms::hour_keys()) {
            if let Ok(hour_keys) = hour_keys_term.decode::<Vec<String>>() {
                for hour_key in hour_keys {
                    hours.remove(&hour_key);
                }
            }
        }
    }
}

fn apply_legacy_hour_record(
    previews: &mut HashMap<(i64, String, String), PreviewEntry>,
    record: Term<'_>,
    volume_root: &str,
    camera: &str,
) {
    let Some(kind) = record_atom(record, atoms::type_atom()) else {
        return;
    };
    if kind == atoms::snapshot() {
        if let Ok(index) = record.map_get(atoms::index()) {
            if let Ok(previews_term) = index.map_get(atoms::previews()) {
                if let Ok(list) = previews_term.decode::<Vec<Term>>() {
                    previews.clear();
                    for term in list {
                        if let Some(entry) =
                            legacy_preview_entry_from_term(term, volume_root, camera)
                        {
                            previews.insert(preview_entry_key(&entry), entry);
                        }
                    }
                }
            }
        }
    } else if kind == atoms::upsert_preview() {
        if let Ok(entry_term) = record.map_get(atoms::entry()) {
            if let Some(entry) = legacy_preview_entry_from_term(entry_term, volume_root, camera) {
                previews.insert(preview_entry_key(&entry), entry);
            }
        }
    }
}

fn legacy_camera_hours_from_term(
    term: Term<'_>,
    writer_id: &str,
) -> Option<HashMap<String, PreviewHourSummary>> {
    let iterator = rustler::types::MapIterator::new(term)?;
    let mut hours = HashMap::new();

    for (key_term, value_term) in iterator {
        let hour_key = key_term.decode::<String>().ok()?;
        if let Ok(list) = value_term.decode::<Vec<Term>>() {
            if let Some(summary_term) = list.into_iter().next() {
                if let Some(summary) = legacy_hour_summary_from_term(summary_term, writer_id) {
                    hours.insert(hour_key, summary);
                }
            }
        } else if let Some(summary) = legacy_hour_summary_from_term(value_term, writer_id) {
            hours.insert(hour_key, summary);
        }
    }

    Some(hours)
}

fn legacy_preview_entry_from_term(
    term: Term<'_>,
    volume_root: &str,
    camera: &str,
) -> Option<PreviewEntry> {
    let unix_ms = record_i64(term, atoms::unix_ms())?;
    let format = record_format(term, atoms::format())?;
    let path = record_string(term, atoms::path())?;
    let status = preview_status_from_term(term);
    Some(PreviewEntry {
        unix_ms,
        format,
        path: legacy_relative_to_camera_root(volume_root, camera, &path),
        status,
        settings_hash: record_string(term, atoms::settings_hash()),
        size: record_u64(term, atoms::size()),
    })
}

fn legacy_hour_summary_from_term(term: Term<'_>, writer_id: &str) -> Option<PreviewHourSummary> {
    let hour_key = record_string(term, atoms::hour_key())?;
    let preview_dir = record_string(term, atoms::preview_dir()).unwrap_or_default();
    let index_file = record_string(term, atoms::index_file())
        .unwrap_or_else(|| legacy_preview_hour_filename(writer_id));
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
            .and_then(|term| legacy_preview_entry_from_term(term, "", "")),
        latest_jpg: latest
            .and_then(|latest| latest.map_get(atoms::jpg()).ok())
            .and_then(|term| legacy_preview_entry_from_term(term, "", "")),
        generation: record_u64(term, atoms::generation()).unwrap_or(0),
    })
}

struct LegacyPidxHeader {
    committed_offset: u64,
}

fn load_legacy_pidx_record_terms<'a>(
    env: Env<'a>,
    path: &str,
    kind_id: u8,
) -> Result<(LegacyPidxHeader, Vec<Term<'a>>, u64), String> {
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::RepairBackground,
        "",
        1,
        std::ptr::null(),
    );
    let body = fs::read(path).map_err(|error| {
        if error.kind() == ErrorKind::NotFound {
            "not_found".to_string()
        } else {
            error.to_string()
        }
    })?;
    let header = decode_legacy_best_header(&body, kind_id)
        .ok_or_else(|| "bad_legacy_pidx_header".to_string())?;
    let limit = header.committed_offset.min(body.len() as u64) as usize;
    let mut offset = LEGACY_PIDX_DATA_OFFSET;
    let mut records = Vec::new();

    while offset < limit {
        if offset + 28 > limit {
            break;
        }
        if &body[offset..offset + 8] != LEGACY_PIDX_RECORD_MAGIC {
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

        if version != LEGACY_PIDX_VERSION || record_kind != kind_id || next_offset > limit {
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

fn decode_legacy_best_header(body: &[u8], kind_id: u8) -> Option<LegacyPidxHeader> {
    let first = decode_legacy_header(body.get(0..LEGACY_PIDX_HEADER_SIZE)?, kind_id);
    let second = decode_legacy_header(
        body.get(LEGACY_PIDX_HEADER_SIZE..LEGACY_PIDX_DATA_OFFSET)?,
        kind_id,
    );

    match (first, second) {
        (Some(header), Some(_alternate)) => Some(header),
        (Some(header), None) | (None, Some(header)) => Some(header),
        (None, None) => None,
    }
}

fn decode_legacy_header(header: &[u8], kind_id: u8) -> Option<LegacyPidxHeader> {
    if header.len() < LEGACY_PIDX_HEADER_SIZE || &header[0..16] != LEGACY_PIDX_HEADER_MAGIC {
        return None;
    }
    let version = u16::from_be_bytes([header[16], header[17]]);
    let found_kind = header[18];
    let slot = header[19];
    let _generation = u64::from_be_bytes(header[20..28].try_into().ok()?);
    let committed_offset = u64::from_be_bytes(header[44..52].try_into().ok()?);
    let crc = u32::from_be_bytes(header[52..56].try_into().ok()?);

    if version != LEGACY_PIDX_VERSION
        || found_kind != kind_id
        || slot > 1
        || committed_offset < LEGACY_PIDX_DATA_OFFSET as u64
    {
        return None;
    }
    if crc32fast::hash(&header[0..52]) != crc {
        return None;
    }
    Some(LegacyPidxHeader { committed_offset })
}

fn hour_index_term<'a>(env: Env<'a>, day: &PidxDayState, hour_key: &str) -> NifResult<Term<'a>> {
    let entries = day
        .entries
        .iter()
        .filter(|entry| hour_key_from_entry(entry) == hour_key && preview_entry_present(entry))
        .cloned()
        .collect::<Vec<_>>();
    let previews = sorted_entry_list(&entries)
        .iter()
        .map(|entry| preview_entry_term(env, day, entry))
        .collect::<NifResult<Vec<_>>>()?;
    let summary = hour_summary(day, hour_key, &entries);
    Term::map_new(env)
        .map_put(atoms::version(), 2_u64)?
        .map_put(atoms::volume_id(), day.volume_id.clone())?
        .map_put(atoms::writer_id(), day.writer_id.clone())?
        .map_put(atoms::camera(), day.camera.clone())?
        .map_put(atoms::hour_key(), hour_key.to_string())?
        .map_put(atoms::updated_at_unix(), now_unix())?
        .map_put(atoms::preview_dir(), summary.preview_dir.clone())?
        .map_put(
            atoms::counts(),
            counts_term(env, summary.counts_mp4, summary.counts_jpg)?,
        )?
        .map_put_optional_i64(atoms::from_unix_ms(), summary.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), summary.to_unix_ms)?
        .map_put(
            atoms::latest_by_format(),
            latest_by_format_term(env, day, &summary)?,
        )?
        .map_put(atoms::previews(), previews)
}

fn camera_index_term<'a>(
    env: Env<'a>,
    volume_id: &str,
    writer_id: &str,
    camera: &str,
    days: &[PidxDayState],
) -> NifResult<Term<'a>> {
    let summaries = camera_hour_summaries(days);
    let mut hours_term = Term::map_new(env);
    for (hour_key, summary) in summaries.iter() {
        let summary_term = hour_summary_term(env, days, summary)?;
        hours_term = hours_term.map_put(hour_key.clone(), vec![summary_term])?;
    }
    let totals = camera_totals(&summaries);

    Term::map_new(env)
        .map_put(atoms::version(), 2_u64)?
        .map_put(atoms::volume_id(), volume_id.to_string())?
        .map_put(atoms::writer_id(), writer_id.to_string())?
        .map_put(atoms::camera(), camera.to_string())?
        .map_put(atoms::updated_at_unix(), now_unix())?
        .map_put(atoms::hour_count(), summaries.len() as u64)?
        .map_put(atoms::preview_count(), totals.preview_count)?
        .map_put_optional_i64(atoms::from_unix_ms(), totals.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), totals.to_unix_ms)?
        .map_put(
            atoms::latest_by_format(),
            latest_camera_by_format_term(env, days)?,
        )?
        .map_put(atoms::hours(), hours_term)
}

fn hour_summary_term<'a>(
    env: Env<'a>,
    days: &[PidxDayState],
    summary: &PreviewHourSummary,
) -> NifResult<Term<'a>> {
    let day = days
        .iter()
        .find(|day| day.day_key == day_key_from_hour_key(&summary.hour_key).unwrap_or_default());
    let mut term = Term::map_new(env)
        .map_put(atoms::hour_key(), summary.hour_key.clone())?
        .map_put(atoms::preview_dir(), summary.preview_dir.clone())?
        .map_put(atoms::index_file(), summary.index_file.clone())?
        .map_put_optional_i64(atoms::from_unix_ms(), summary.from_unix_ms)?
        .map_put_optional_i64(atoms::to_unix_ms(), summary.to_unix_ms)?
        .map_put(
            atoms::counts(),
            counts_term(env, summary.counts_mp4, summary.counts_jpg)?,
        )?
        .map_put(atoms::generation(), summary.generation)?;

    let latest = match day {
        Some(day) => latest_by_format_term(env, day, summary)?,
        None => Term::map_new(env),
    };
    term = term.map_put(atoms::latest_by_format(), latest)?;
    Ok(term)
}

fn preview_entry_term<'a>(
    env: Env<'a>,
    day: &PidxDayState,
    entry: &PreviewEntry,
) -> NifResult<Term<'a>> {
    let format = format_atom(&entry.format);
    let mut term = Term::map_new(env)
        .map_put(atoms::unix_ms(), entry.unix_ms)?
        .map_put(atoms::format(), format)?
        .map_put(
            atoms::path(),
            relative_to_root(
                &day.volume_root,
                &absolute_from_camera_root(&day.volume_root, &day.camera, &entry.path),
            ),
        )?
        .map_put(atoms::status(), entry.status.clone())?;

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

fn latest_by_format_term<'a>(
    env: Env<'a>,
    day: &PidxDayState,
    summary: &PreviewHourSummary,
) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env);
    if let Some(entry) = &summary.latest_mp4 {
        term = term.map_put(atoms::mp4(), preview_entry_term(env, day, entry)?)?;
    }
    if let Some(entry) = &summary.latest_jpg {
        term = term.map_put(atoms::jpg(), preview_entry_term(env, day, entry)?)?;
    }
    Ok(term)
}

fn latest_camera_by_format_term<'a>(env: Env<'a>, days: &[PidxDayState]) -> NifResult<Term<'a>> {
    let mut latest_mp4: Option<(&PidxDayState, &PreviewEntry)> = None;
    let mut latest_jpg: Option<(&PidxDayState, &PreviewEntry)> = None;
    for day in days {
        for entry in day
            .entries
            .iter()
            .filter(|entry| preview_entry_present(entry))
        {
            if entry.format == "mp4"
                && latest_mp4
                    .map(|(_day, current)| entry.unix_ms >= current.unix_ms)
                    .unwrap_or(true)
            {
                latest_mp4 = Some((day, entry));
            }
            if entry.format == "jpg"
                && latest_jpg
                    .map(|(_day, current)| entry.unix_ms >= current.unix_ms)
                    .unwrap_or(true)
            {
                latest_jpg = Some((day, entry));
            }
        }
    }

    let mut term = Term::map_new(env);
    if let Some((day, entry)) = latest_mp4 {
        term = term.map_put(atoms::mp4(), preview_entry_term(env, day, entry)?)?;
    }
    if let Some((day, entry)) = latest_jpg {
        term = term.map_put(atoms::jpg(), preview_entry_term(env, day, entry)?)?;
    }
    Ok(term)
}

fn preview_lookup_term<'a>(env: Env<'a>, result: Option<PidxPreviewLookup>) -> NifResult<Term<'a>> {
    match result {
        Some(result) => Term::map_new(env)
            .map_put("status", "ok")?
            .map_put("unixMs", result.unix_ms)?
            .map_put("path", result.path),
        None => Term::map_new(env)
            .map_put("status", "missing")?
            .map_put("path", ""),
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

fn pidx_upsert_result_term<'a>(env: Env<'a>, result: PidxUpsertResult) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("status", "ok")?
        .map_put("generation", result.generation)?
        .map_put("replacedPreviews", result.replaced_previews)
}

fn latest_preview_from_actual(
    state: &PidxState,
    camera: &str,
    format: &str,
) -> Option<PidxPreviewLookup> {
    let mut best: Option<PidxPreviewLookup> = None;
    for (key, day) in state.days.iter() {
        if key.camera != camera {
            continue;
        }
        for entry in day
            .entries
            .iter()
            .filter(|entry| entry.format == format && preview_entry_present(entry))
        {
            update_latest_preview_candidate(&mut best, day, entry);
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
    for (key, day) in state.days.iter() {
        if key.camera != camera {
            continue;
        }
        for entry in day
            .entries
            .iter()
            .filter(|entry| entry.format == format && preview_entry_present(entry))
        {
            update_nearest_preview_candidate(&mut best, day, entry, requested_unix_ms, window_ms);
        }
    }
    best.map(|(candidate, _distance)| candidate)
}

fn update_latest_preview_candidate(
    best: &mut Option<PidxPreviewLookup>,
    day: &PidxDayState,
    entry: &PreviewEntry,
) {
    let replace = best
        .as_ref()
        .map(|current| entry.unix_ms >= current.unix_ms)
        .unwrap_or(true);
    if replace {
        *best = Some(PidxPreviewLookup {
            unix_ms: entry.unix_ms,
            path: absolute_from_camera_root(&day.volume_root, &day.camera, &entry.path),
        });
    }
}

fn update_nearest_preview_candidate(
    best: &mut Option<(PidxPreviewLookup, i64)>,
    day: &PidxDayState,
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
                path: absolute_from_camera_root(&day.volume_root, &day.camera, &entry.path),
            },
            distance,
        ));
    }
}

fn preview_distance_ms(left: i64, right: i64) -> i64 {
    let distance = (left as i128 - right as i128).abs();
    distance.min(i64::MAX as i128) as i64
}

fn hour_summary(
    day: &PidxDayState,
    hour_key: &str,
    entries: &[PreviewEntry],
) -> PreviewHourSummary {
    let previews = entries
        .iter()
        .filter(|entry| preview_entry_present(entry))
        .cloned()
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
        hour_key: hour_key.to_string(),
        preview_dir: preview_dir_for_hour(day, hour_key),
        index_file: preview_day_filename(&day.writer_id),
        counts_mp4,
        counts_jpg,
        from_unix_ms,
        to_unix_ms,
        latest_mp4,
        latest_jpg,
        generation: day.generation,
    }
}

fn camera_hour_summaries(days: &[PidxDayState]) -> HashMap<String, PreviewHourSummary> {
    let mut grouped: HashMap<String, Vec<PreviewEntry>> = HashMap::new();
    let mut day_by_hour: HashMap<String, PidxDayState> = HashMap::new();
    for day in days {
        for entry in day
            .entries
            .iter()
            .filter(|entry| preview_entry_present(entry))
        {
            let hour_key = hour_key_from_entry(entry);
            grouped
                .entry(hour_key.clone())
                .or_default()
                .push(entry.clone());
            day_by_hour.entry(hour_key).or_insert_with(|| day.clone());
        }
    }
    grouped
        .into_iter()
        .filter_map(|(hour_key, entries)| {
            day_by_hour
                .get(&hour_key)
                .map(|day| (hour_key.clone(), hour_summary(day, &hour_key, &entries)))
        })
        .collect()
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

fn preview_entry_present(entry: &PreviewEntry) -> bool {
    matches!(entry.status.as_str(), "ready" | "present")
}

fn preview_entry_on_disk(entry: &PreviewEntry) -> bool {
    matches!(
        entry.status.as_str(),
        "ready" | "present" | "delete_pending"
    )
}

fn disk_entries(day: &PidxDayState) -> Vec<PreviewEntry> {
    day.entries
        .iter()
        .filter(|entry| preview_entry_on_disk(entry))
        .cloned()
        .map(|mut entry| {
            entry.status = "ready".to_string();
            entry
        })
        .collect::<Vec<_>>()
}

fn preview_entry_lists_differ(left: &[PreviewEntry], right: &[PreviewEntry]) -> bool {
    let left = sorted_entry_list(left);
    let right = sorted_entry_list(right);
    left.len() != right.len()
        || left
            .iter()
            .zip(right.iter())
            .any(|(left, right)| !preview_entries_equal(left, right))
}

fn preview_entries_equal(left: &PreviewEntry, right: &PreviewEntry) -> bool {
    left.unix_ms == right.unix_ms
        && left.format == right.format
        && left.path == right.path
        && left.settings_hash == right.settings_hash
        && left.size == right.size
}

fn preview_entry_key(entry: &PreviewEntry) -> (i64, String, String) {
    (entry.unix_ms, entry.format.clone(), entry.path.clone())
}

fn sorted_entry_list(entries: &[PreviewEntry]) -> Vec<PreviewEntry> {
    let mut entries = entries.to_vec();
    sort_entries(&mut entries);
    entries
}

fn sort_entries(entries: &mut [PreviewEntry]) {
    entries.sort_by(|left, right| {
        (left.unix_ms, left.format.as_str(), left.path.as_str()).cmp(&(
            right.unix_ms,
            right.format.as_str(),
            right.path.as_str(),
        ))
    });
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

fn record_atom(term: Term<'_>, key: Atom) -> Option<Atom> {
    term.map_get(key).ok()?.decode::<Atom>().ok()
}

fn record_string(term: Term<'_>, key: Atom) -> Option<String> {
    term.map_get(key)
        .ok()
        .and_then(|value| value.decode::<String>().ok())
        .filter(|value| !value.is_empty())
}

fn record_i64(term: Term<'_>, key: Atom) -> Option<i64> {
    let value = term.map_get(key).ok()?;
    if let Ok(value) = value.decode::<i64>() {
        Some(value)
    } else if let Ok(value) = value.decode::<u64>() {
        i64::try_from(value).ok()
    } else {
        None
    }
}

fn record_u64(term: Term<'_>, key: Atom) -> Option<u64> {
    let value = term.map_get(key).ok()?;
    if let Ok(value) = value.decode::<u64>() {
        Some(value)
    } else if let Ok(value) = value.decode::<i64>() {
        u64::try_from(value).ok()
    } else {
        None
    }
}

fn record_format(term: Term<'_>, key: Atom) -> Option<String> {
    let value = term.map_get(key).ok()?;
    if let Ok(value) = value.decode::<String>() {
        Some(normalize_format(&value))
    } else if let Ok(value) = value.decode::<Atom>() {
        if value == atoms::mp4() {
            Some("mp4".to_string())
        } else if value == atoms::jpg() {
            Some("jpg".to_string())
        } else {
            None
        }
    } else {
        None
    }
}

fn preview_status_from_term(term: Term<'_>) -> String {
    term.map_get(atoms::status())
        .ok()
        .and_then(|value| value.decode::<String>().ok())
        .map(|value| normalize_status(&value))
        .unwrap_or_else(|| "ready".to_string())
}

fn format_atom(format: &str) -> Atom {
    if format == "jpg" {
        atoms::jpg()
    } else {
        atoms::mp4()
    }
}

fn normalize_format(format: &str) -> String {
    match format.trim().to_ascii_lowercase().as_str() {
        "jpg" | "jpeg" => "jpg".to_string(),
        _other => "mp4".to_string(),
    }
}

fn format_id(format: &str) -> u8 {
    if format == "jpg" {
        PIDX_FORMAT_JPG
    } else {
        PIDX_FORMAT_MP4
    }
}

fn format_from_id(format: u8) -> String {
    match format {
        PIDX_FORMAT_JPG => "jpg".to_string(),
        PIDX_FORMAT_MP4 => "mp4".to_string(),
        _other => String::new(),
    }
}

fn normalize_status(status: &str) -> String {
    match status {
        "delete_pending" | "pending" | "queued" => "delete_pending".to_string(),
        "deleted" => "deleted".to_string(),
        "present" => "present".to_string(),
        _other => "ready".to_string(),
    }
}

fn non_empty_string(value: String) -> Option<String> {
    let value = value.trim().to_string();
    if value.is_empty() {
        None
    } else {
        Some(value)
    }
}

fn file_size(path: &str) -> Option<u64> {
    fs::metadata(path).ok().map(|metadata| metadata.len())
}

fn relative_to_camera_root(volume_root: &str, camera: &str, path: &str) -> String {
    let camera_root = camera_root(volume_root, camera);
    let path = Path::new(path);
    if let Ok(relative) = path.strip_prefix(&camera_root) {
        return relative.to_string_lossy().replace('\\', "/");
    }
    legacy_relative_to_camera_root(volume_root, camera, &path.to_string_lossy())
}

fn legacy_relative_to_camera_root(volume_root: &str, camera: &str, path: &str) -> String {
    let normalized = path.replace('\\', "/");
    let prefix = format!("segments/{camera}/");
    if let Some(rest) = normalized.strip_prefix(&prefix) {
        return rest.to_string();
    }
    let absolute = Path::new(volume_root).join(&normalized);
    let camera_root = camera_root(volume_root, camera);
    if let Ok(relative) = absolute.strip_prefix(camera_root) {
        return relative.to_string_lossy().replace('\\', "/");
    }
    normalized
}

fn relative_to_root(root: &str, path: &str) -> String {
    let root = Path::new(root);
    let path = Path::new(path);
    path.strip_prefix(root)
        .map(|path| path.to_string_lossy().replace('\\', "/"))
        .unwrap_or_else(|_| path.to_string_lossy().replace('\\', "/"))
}

fn absolute_from_root(root: &str, relative: &str) -> String {
    let path = Path::new(relative);
    if path.is_absolute() {
        path.to_string_lossy().to_string()
    } else {
        Path::new(root).join(path).to_string_lossy().to_string()
    }
}

fn absolute_from_camera_root(volume_root: &str, camera: &str, relative: &str) -> String {
    let path = Path::new(relative);
    if path.is_absolute() {
        path.to_string_lossy().to_string()
    } else {
        camera_root(volume_root, camera)
            .join(path)
            .to_string_lossy()
            .to_string()
    }
}

fn camera_root(volume_root: &str, camera: &str) -> PathBuf {
    Path::new(volume_root).join("segments").join(camera)
}

fn preview_dir_for_hour(day: &PidxDayState, hour_key: &str) -> String {
    relative_to_root(
        &day.volume_root,
        &camera_root(&day.volume_root, &day.camera)
            .join(hour_key)
            .join(".previews")
            .to_string_lossy(),
    )
}

fn preview_day_pidx_path(
    volume_root: &str,
    camera: &str,
    day_key: &str,
    writer_id: &str,
) -> String {
    camera_root(volume_root, camera)
        .join(day_key)
        .join(preview_day_filename(writer_id))
        .to_string_lossy()
        .to_string()
}

fn preview_day_filename(writer_id: &str) -> String {
    index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
}

fn preview_camera_pidx_path(volume_root: &str, camera: &str, writer_id: &str) -> String {
    camera_root(volume_root, camera)
        .join(preview_camera_filename(writer_id))
        .to_string_lossy()
        .to_string()
}

fn preview_camera_filename(writer_id: &str) -> String {
    index_filename(
        ".preview_camera_index.pidx",
        ".preview_camera_index.",
        ".pidx",
        writer_id,
    )
}

fn legacy_preview_hour_filename(writer_id: &str) -> String {
    index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
}

fn legacy_preview_hour_term_filename(writer_id: &str) -> String {
    index_filename(".preview_index.term", ".preview_index.", ".term", writer_id)
}

fn legacy_preview_camera_filename(writer_id: &str) -> String {
    preview_camera_filename(writer_id)
}

fn legacy_preview_camera_term_filename(writer_id: &str) -> String {
    index_filename(
        ".preview_camera_index.term",
        ".preview_camera_index.",
        ".term",
        writer_id,
    )
}

fn camera_cidx_filename(writer_id: &str) -> String {
    index_filename(".camera_index.cidx", ".camera_index.", ".cidx", writer_id)
}

fn index_filename(base: &str, prefix: &str, suffix: &str, writer_id: &str) -> String {
    let writer_id = writer_id.trim();
    if writer_id.is_empty() {
        base.to_string()
    } else {
        format!("{}{}{}", prefix, writer_id, suffix)
    }
}

fn legacy_preview_hour_pidx_paths_from_summary(
    preview_dir_abs: &str,
    summary: &PreviewHourSummary,
    writer_id: &str,
) -> Vec<String> {
    let mut filenames = Vec::new();
    push_unique(
        &mut filenames,
        if summary.index_file.is_empty() {
            legacy_preview_hour_filename(writer_id)
        } else {
            summary.index_file.clone()
        },
    );

    if summary.index_file.ends_with(".term") {
        push_unique(
            &mut filenames,
            format!("{}.pidx", summary.index_file.trim_end_matches(".term")),
        );
    }

    push_unique(&mut filenames, legacy_preview_hour_filename(writer_id));
    push_unique(&mut filenames, legacy_preview_hour_term_filename(writer_id));

    filenames
        .into_iter()
        .map(|filename| {
            Path::new(preview_dir_abs)
                .join(filename)
                .to_string_lossy()
                .to_string()
        })
        .collect()
}

fn legacy_preview_camera_paths(volume_root: &str, camera: &str, writer_id: &str) -> Vec<String> {
    let root = camera_root(volume_root, camera);
    let mut filenames = Vec::new();
    push_unique(&mut filenames, legacy_preview_camera_filename(writer_id));
    push_unique(
        &mut filenames,
        legacy_preview_camera_term_filename(writer_id),
    );

    filenames
        .into_iter()
        .map(|filename| root.join(filename).to_string_lossy().to_string())
        .collect()
}

fn camera_cidx_path(volume_root: &str, camera: &str, writer_id: &str) -> String {
    camera_root(volume_root, camera)
        .join(camera_cidx_filename(writer_id))
        .to_string_lossy()
        .to_string()
}

fn push_unique(values: &mut Vec<String>, value: String) {
    if !values.iter().any(|existing| existing == &value) {
        values.push(value);
    }
}

fn day_key_from_hour_key(hour_key: &str) -> Option<String> {
    let parts = hour_key.split('/').collect::<Vec<_>>();
    if parts.len() >= 3 && parts[0].len() == 4 && parts[1].len() == 2 && parts[2].len() == 2 {
        Some(format!("{}/{}/{}", parts[0], parts[1], parts[2]))
    } else {
        None
    }
}

fn valid_day_key(day_key: &str) -> bool {
    let parts = day_key.split('/').collect::<Vec<_>>();
    parts.len() == 3
        && is_path_component_digits(parts[0], 4)
        && is_path_component_digits(parts[1], 2)
        && is_path_component_digits(parts[2], 2)
}

fn day_key_from_unix_ms(unix_ms: i64) -> String {
    let seconds = unix_ms.div_euclid(1_000);
    match time::OffsetDateTime::from_unix_timestamp(seconds) {
        Ok(datetime) => format!(
            "{:04}/{:02}/{:02}",
            datetime.year(),
            datetime.month() as u8,
            datetime.day()
        ),
        Err(_error) => "1970/01/01".to_string(),
    }
}

fn hour_key_from_entry(entry: &PreviewEntry) -> String {
    hour_key_from_preview_path(&entry.path).unwrap_or_else(|| hour_key_from_unix_ms(entry.unix_ms))
}

fn hour_key_from_preview_path(path: &str) -> Option<String> {
    let parts = path
        .replace('\\', "/")
        .split('/')
        .filter(|part| !part.is_empty())
        .map(|part| part.to_string())
        .collect::<Vec<_>>();

    for window in parts.windows(4) {
        if is_path_component_digits(&window[0], 4)
            && is_path_component_digits(&window[1], 2)
            && is_path_component_digits(&window[2], 2)
            && is_path_component_digits(&window[3], 2)
        {
            return Some(format!(
                "{}/{}/{}/{}",
                window[0], window[1], window[2], window[3]
            ));
        }
    }

    None
}

fn is_path_component_digits(value: &str, len: usize) -> bool {
    value.len() == len && value.as_bytes().iter().all(|byte| byte.is_ascii_digit())
}

fn hour_key_from_unix_ms(unix_ms: i64) -> String {
    let seconds = unix_ms.div_euclid(1_000);
    match time::OffsetDateTime::from_unix_timestamp(seconds) {
        Ok(datetime) => format!(
            "{:04}/{:02}/{:02}/{:02}",
            datetime.year(),
            datetime.month() as u8,
            datetime.day(),
            datetime.hour()
        ),
        Err(_error) => "1970/01/01/00".to_string(),
    }
}

// Evicts synced, clean days: first everything past its TTL, then — while the
// preview-entry or byte budget is still exceeded — the stalest synced days.
// Dirty or unsynced days are never touched (they are the write-ahead state);
// evicted days reload from their .pidx on the next read.
fn prune_pidx_days(state: &mut PidxState, now: i64) {
    prune_pidx_days_with_limits(state, now, pidx_max_entries(), pidx_max_bytes());
}

fn prune_pidx_days_with_limits(state: &mut PidxState, now: i64, max_entries: u64, max_bytes: u64) {
    let expired = state
        .days
        .iter()
        .filter(|(_key, day)| pidx_day_evictable(day) && pidx_day_expired(day, now))
        .map(|(key, _day)| key.clone())
        .collect::<Vec<_>>();
    for key in &expired {
        state.days.remove(key);
        state.day_disk_mirror.remove(key);
    }

    // Mirrors are only meaningful next to their day.
    let orphan_mirrors = state
        .day_disk_mirror
        .keys()
        .filter(|key| !state.days.contains_key(*key))
        .cloned()
        .collect::<Vec<_>>();
    for key in &orphan_mirrors {
        state.day_disk_mirror.remove(key);
    }

    let mut entries = state.days.values().fold(0_u64, |acc, day| {
        acc.saturating_add(day.entries.len() as u64)
    });
    let mut bytes = pidx_actual_memory_bytes(state);
    if !pidx_budget_exceeded(entries, bytes, max_entries, max_bytes) {
        return;
    }

    // Oldest-touched synced days go first; recompute nothing, subtract what
    // each eviction frees.
    let mut candidates = state
        .days
        .iter()
        .filter(|(_key, day)| pidx_day_evictable(day))
        .map(|(key, day)| (day.updated_ms, key.clone()))
        .collect::<Vec<_>>();
    candidates.sort_unstable_by(|left, right| left.0.cmp(&right.0));

    for (_updated_ms, key) in candidates {
        if !pidx_budget_exceeded(entries, bytes, max_entries, max_bytes) {
            break;
        }
        if let Some(day) = state.days.remove(&key) {
            entries = entries.saturating_sub(day.entries.len() as u64);
            bytes = bytes.saturating_sub(day_state_memory_bytes(&day));
        }
        state.day_disk_mirror.remove(&key);
    }
}

fn pidx_budget_exceeded(entries: u64, bytes: u64, max_entries: u64, max_bytes: u64) -> bool {
    (max_entries > 0 && entries > max_entries) || (max_bytes > 0 && bytes > max_bytes)
}

fn pidx_max_entries() -> u64 {
    *PIDX_MAX_ENTRIES
}

fn pidx_max_bytes() -> u64 {
    *PIDX_MAX_BYTES
}

fn env_u64(name: &str, default: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<u64>().ok())
        .unwrap_or(default)
}

fn pidx_day_evictable(day: &PidxDayState) -> bool {
    !day.dirty && day.disk_synced
}

fn pidx_day_expired(day: &PidxDayState, now: i64) -> bool {
    day.expires_at_ms > 0 && day.expires_at_ms <= now
}

fn expires_at(now: i64, ttl_ms: i64) -> i64 {
    if ttl_ms <= 0 {
        now
    } else {
        now.saturating_add(ttl_ms)
    }
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(i64::MAX as u128) as i64)
        .unwrap_or(0)
}

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs().min(i64::MAX as u64) as i64)
        .unwrap_or(0)
}

fn next_generation() -> u64 {
    GENERATION.fetch_add(1, Ordering::Relaxed).saturating_add(1)
}

fn tmp_path(path: &Path) -> PathBuf {
    let name = path
        .file_name()
        .map(|name| name.to_string_lossy().to_string())
        .unwrap_or_else(|| "pidx".to_string());
    path.with_file_name(format!(
        ".{}.{}.tmp",
        name,
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_nanos())
            .unwrap_or(0)
    ))
}

fn day_file_estimated_bytes(day: &PidxDayState) -> u64 {
    PIDX_DAY_HEADER_SIZE as u64
        + disk_entries(day).iter().fold(0_u64, |acc, entry| {
            acc.saturating_add(PIDX_DAY_ENTRY_FIXED_SIZE as u64)
                .saturating_add(entry.path.len() as u64)
                .saturating_add(
                    entry
                        .settings_hash
                        .as_ref()
                        .map(|v| v.len() as u64)
                        .unwrap_or(0),
                )
        })
}

fn pidx_actual_memory_bytes(state: &PidxState) -> u64 {
    state.days.values().fold(0_u64, |acc, day| {
        acc.saturating_add(day_state_memory_bytes(day))
    })
}

fn pidx_mirror_memory_bytes(state: &PidxState) -> u64 {
    state.day_disk_mirror.values().fold(0_u64, |acc, mirror| {
        acc.saturating_add(mirror.bytes)
            .saturating_add(mirror.entries.len() as u64 * 64)
            .saturating_add(mirror.entries.iter().fold(0_u64, |entry_acc, entry| {
                entry_acc.saturating_add(preview_entry_memory_bytes(entry))
            }))
    })
}

fn day_state_memory_bytes(day: &PidxDayState) -> u64 {
    string_bytes(&day.volume_id)
        + string_bytes(&day.volume_root)
        + string_bytes(&day.writer_id)
        + string_bytes(&day.camera)
        + string_bytes(&day.day_key)
        + string_bytes(&day.day_pidx_path)
        + day.entries.iter().fold(0_u64, |acc, entry| {
            acc.saturating_add(64)
                .saturating_add(preview_entry_memory_bytes(entry))
        })
}

fn preview_entry_memory_bytes(entry: &PreviewEntry) -> u64 {
    string_bytes(&entry.format)
        + string_bytes(&entry.path)
        + string_bytes(&entry.status)
        + entry.settings_hash.as_ref().map(string_bytes).unwrap_or(0)
}

fn string_bytes(value: &String) -> u64 {
    value.len() as u64
}

fn read_u16_be(body: &[u8], offset: usize) -> Option<u16> {
    Some(u16::from_be_bytes(
        body.get(offset..offset + 2)?.try_into().ok()?,
    ))
}

fn read_u32_be(body: &[u8], offset: usize) -> Option<u32> {
    Some(u32::from_be_bytes(
        body.get(offset..offset + 4)?.try_into().ok()?,
    ))
}

fn read_u64_be(body: &[u8], offset: usize) -> Option<u64> {
    Some(u64::from_be_bytes(
        body.get(offset..offset + 8)?.try_into().ok()?,
    ))
}

fn read_i64_be(body: &[u8], offset: usize) -> Option<i64> {
    Some(i64::from_be_bytes(
        body.get(offset..offset + 8)?.try_into().ok()?,
    ))
}

fn push_u16_be(body: &mut Vec<u8>, value: u16) {
    body.extend_from_slice(&value.to_be_bytes());
}

fn push_u32_be(body: &mut Vec<u8>, value: u32) {
    body.extend_from_slice(&value.to_be_bytes());
}

fn push_u64_be(body: &mut Vec<u8>, value: u64) {
    body.extend_from_slice(&value.to_be_bytes());
}

fn push_i64_be(body: &mut Vec<u8>, value: i64) {
    body.extend_from_slice(&value.to_be_bytes());
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_day(day_key: &str, dirty: bool, expires_at_ms: i64, updated_ms: i64) -> PidxDayState {
        PidxDayState {
            volume_id: "test-volume".to_string(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: "w".to_string(),
            camera: "cam".to_string(),
            day_key: day_key.to_string(),
            day_pidx_path: format!("/tmp/test-volume/cam/{day_key}/.preview_index.pidx"),
            entries: vec![PreviewEntry {
                unix_ms: 1,
                format: "jpg".to_string(),
                path: format!("{day_key}/p.jpg"),
                status: "ready".to_string(),
                settings_hash: None,
                size: Some(1),
            }],
            generation: 1,
            disk_generation: 1,
            dirty,
            disk_synced: !dirty,
            disk_baseline: PidxDiskBaselineState::Present,
            updated_ms,
            expires_at_ms,
        }
    }

    fn day_key(day_key: &str) -> DayKey {
        DayKey {
            volume_id: "test-volume".to_string(),
            camera: "cam".to_string(),
            day_key: day_key.to_string(),
        }
    }

    fn test_registry(state: &mut PidxState, days: &[&str]) {
        for day in days {
            catalog_registry_insert(
                state,
                "test-volume",
                "cam",
                "/tmp/test-volume",
                "w",
                day,
            );
        }
    }

    #[test]
    fn missing_latest_day_candidates_bound_to_newest_registered_days() {
        let mut state = PidxState::default();
        test_registry(&mut state, &["2026/07/01", "2026/07/02", "2026/07/03", "2026/07/04"]);
        // 07/03 is resident: not a candidate, but it still counts toward the
        // newest-K bound (no digging past it into history).
        state
            .days
            .insert(day_key("2026/07/03"), test_day("2026/07/03", false, 0, 1));

        let specs = missing_latest_day_candidates(&state, "cam", None);
        let days: Vec<&str> = specs.iter().map(|spec| spec.key.day_key.as_str()).collect();
        assert_eq!(days, vec!["2026/07/04", "2026/07/02"]);

        // A resident best hit bounds the reload to same-or-newer days (an
        // equal evicted day on another volume can hold a newer preview).
        let specs = missing_latest_day_candidates(&state, "cam", Some("2026/07/03"));
        let days: Vec<&str> = specs.iter().map(|spec| spec.key.day_key.as_str()).collect();
        assert_eq!(days, vec!["2026/07/04"]);

        // The equal day on a second volume is a candidate under >=.
        catalog_registry_insert(
            &mut state,
            "test-volume-b",
            "cam",
            "/tmp/test-volume-b",
            "w-b",
            "2026/07/03",
        );
        let specs = missing_latest_day_candidates(&state, "cam", Some("2026/07/03"));
        assert!(specs
            .iter()
            .any(|spec| spec.key.volume_id == "test-volume-b"
                && spec.key.day_key == "2026/07/03"
                && spec.writer_id == "w-b"));

        // Registry entries without a root cannot be loaded and are skipped.
        state
            .catalog_day_keys
            .get_mut(&("test-volume".to_string(), "cam".to_string()))
            .unwrap()
            .volume_root
            .clear();
        let specs = missing_latest_day_candidates(&state, "cam", None);
        assert!(specs.iter().all(|spec| spec.key.volume_id == "test-volume-b"));
    }

    #[test]
    fn registry_keeps_per_day_writer_ids() {
        let mut state = PidxState::default();
        catalog_registry_insert(&mut state, "test-volume", "cam", "/tmp/tv", "w-a", "2026/07/01");
        catalog_registry_insert(&mut state, "test-volume", "cam", "/tmp/tv", "w-b", "2026/07/02");

        let specs = missing_latest_day_candidates(&state, "cam", None);
        let writers: Vec<(&str, &str)> = specs
            .iter()
            .map(|spec| (spec.key.day_key.as_str(), spec.writer_id.as_str()))
            .collect();
        assert_eq!(writers, vec![("2026/07/02", "w-b"), ("2026/07/01", "w-a")]);

        // An empty-writer insert must not clobber a known writer.
        catalog_registry_insert(&mut state, "test-volume", "cam", "/tmp/tv", "", "2026/07/01");
        let specs = missing_latest_day_candidates(&state, "cam", None);
        assert!(specs
            .iter()
            .any(|spec| spec.key.day_key == "2026/07/01" && spec.writer_id == "w-a"));
    }

    #[test]
    fn missing_nearest_day_candidates_covers_the_search_window() {
        let mut state = PidxState::default();
        test_registry(&mut state, &["2026/07/01", "2026/07/02", "2026/07/03"]);

        // Requested time inside 07/02 with a small window: only that day.
        let requested = 1_782_988_200_000; // 2026-07-02T??:??Z — mid-day
        let day_of_requested = day_key_from_unix_ms(requested);
        let specs = missing_nearest_day_candidates(&state, "cam", requested, 60_000);
        let days: Vec<&str> = specs.iter().map(|spec| spec.key.day_key.as_str()).collect();
        assert_eq!(days, vec![day_of_requested.as_str()]);

        // A window spanning midnight pulls the neighbor day too.
        let specs = missing_nearest_day_candidates(&state, "cam", requested, 24 * 3_600_000);
        assert!(specs.len() >= 2);

        // Out-of-range timestamps (year 9999 in a user URL) invert the day
        // range via the epoch fallback: must return empty, not panic (a
        // panic here would poison the state mutex).
        let overflow_ms = 253_402_300_799_000_i64;
        let specs = missing_nearest_day_candidates(&state, "cam", overflow_ms, 600_000);
        assert!(specs.is_empty());
    }

    #[test]
    fn prune_pidx_days_removes_expired_synced_days_and_orphan_mirrors() {
        let mut state = PidxState::default();
        let now = 1_000_000;

        state.days.insert(
            day_key("2026/07/01"),
            test_day("2026/07/01", false, now - 1, 1),
        );
        state.days.insert(
            day_key("2026/07/02"),
            test_day("2026/07/02", false, now + 60_000, 2),
        );
        // Dirty day past its TTL must survive: it is the write-ahead state.
        state.days.insert(
            day_key("2026/07/03"),
            test_day("2026/07/03", true, now - 1, 3),
        );
        // Pinned (expires 0) synced day survives the TTL arm.
        state
            .days
            .insert(day_key("2026/07/04"), test_day("2026/07/04", false, 0, 4));
        state.day_disk_mirror.insert(
            day_key("2026/07/01"),
            PidxDayDiskMirror {
                generation: 1,
                entries: Vec::new(),
                bytes: 0,
                loaded_at_ms: 0,
                expires_at_ms: 0,
            },
        );

        prune_pidx_days(&mut state, now);

        assert!(!state.days.contains_key(&day_key("2026/07/01")));
        assert!(state.days.contains_key(&day_key("2026/07/02")));
        assert!(state.days.contains_key(&day_key("2026/07/03")));
        assert!(state.days.contains_key(&day_key("2026/07/04")));
        assert!(state.day_disk_mirror.is_empty());
    }

    #[test]
    fn prune_pidx_days_enforces_entry_budget_evicting_stalest_synced_first() {
        let mut state = PidxState::default();
        let now = 1_000_000;
        let max_entries = 10;

        // Two synced days far over the entry budget; the stalest goes first.
        let mut big_old = test_day("2026/07/01", false, now + 60_000, 1);
        big_old.entries = (0..8)
            .map(|index| PreviewEntry {
                unix_ms: index as i64,
                format: "jpg".to_string(),
                path: format!("old/{index}.jpg"),
                status: "ready".to_string(),
                settings_hash: None,
                size: Some(1),
            })
            .collect();
        let mut big_new = test_day("2026/07/02", false, now + 60_000, 2);
        big_new.entries = big_old.entries.clone();
        let dirty = test_day("2026/07/03", true, now + 60_000, 0);

        state.days.insert(day_key("2026/07/01"), big_old);
        state.days.insert(day_key("2026/07/02"), big_new);
        state.days.insert(day_key("2026/07/03"), dirty);

        prune_pidx_days_with_limits(&mut state, now, max_entries, 0);

        assert!(!state.days.contains_key(&day_key("2026/07/01")));
        assert!(state.days.contains_key(&day_key("2026/07/02")));
        // Dirty day untouched even under pressure.
        assert!(state.days.contains_key(&day_key("2026/07/03")));
    }
}
