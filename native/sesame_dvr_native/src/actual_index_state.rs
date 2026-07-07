use once_cell::sync::Lazy;
use rustler::{Binary, Encoder, Env, LocalPid, NifResult, Term};
use sha2::{Digest, Sha256};
use std::collections::{BTreeSet, HashMap, HashSet, VecDeque};
use std::fs;
use std::hash::Hash;
use std::io::{ErrorKind, Write};
use std::os::unix::fs::FileExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Condvar, Mutex, RwLock, Weak};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::{
    cidx_empty_header, cidx_load_snapshot, cidx_patch_one_owned, CidxHeader, CidxNativeRequest,
    CidxNativeUpdate, CidxPatchResult, CidxSnapshot, CidxSnapshotEntry,
};

const HIDX_SUPERBLOCK_SIZE: usize = 4096;
const HIDX_RECORDS_OFFSET: usize = HIDX_SUPERBLOCK_SIZE * 2;
const HIDX_COVERAGE_SECONDS: usize = 3600;
const HIDX_COVERAGE_BITMAP_BYTES: usize = HIDX_COVERAGE_SECONDS / 8;
const HIDX_SUPERBLOCK_BODY_BYTES: usize = 16 + 2 + 2 + 8 * 11 + 4 + 2 + HIDX_COVERAGE_BITMAP_BYTES;
const HIDX_SUPERBLOCK_MAGIC: &[u8; 16] = b"SESAME_HIDX_SB1\0";
const HIDX_FRAME_MAGIC: &[u8; 4] = b"HIDX";
const HIDX_VERSION: u16 = 1;
const HIDX_METADATA_RECORD: u16 = 1;
const HIDX_SEGMENT_APPEND_RECORD: u16 = 2;
const HIDX_METADATA_VERSION_V1: u16 = 1;
const HIDX_METADATA_VERSION_V2: u16 = 2;
const HIDX_METADATA_VERSION_V3: u16 = 3;
const HIDX_METADATA_VERSION_V4: u16 = 4;
const HIDX_SEGMENT_VERSION: u16 = 1;
const HIDX_SEGMENT_FIXED_PAYLOAD_BYTES: usize = 74;
const HIDX_LAYOUT_UNKNOWN: u16 = 0;
const HIDX_LAYOUT_ARCHIVE_FMP4: u16 = 1;
const HIDX_LAYOUT_HLS_PASSTHROUGH: u16 = 2;
const HIDX_LAYOUT_MIXED: u16 = 65_535;
const HIDX_NIL_I64: i64 = -1;
const HIDX_HEADER_FLAG_HAS_DELETED_FILENAMES: u32 = 0x01;
const HIDX_FLAG_DURATION_EXACT: u32 = 0x01;
const HIDX_FLAG_HAS_DURATION: u32 = 0x02;
const HIDX_FLAG_HAS_INIT_BYTERANGE: u32 = 0x04;
const HIDX_FLAG_HAS_SEGMENT_BYTERANGE: u32 = 0x08;
const HIDX_FLAG_HAS_BASE_DECODE_TIME: u32 = 0x10;
const HIDX_FLAG_HAS_INIT_SIGNATURE: u32 = 0x20;
const HIDX_FLAG_HAS_FRAGMENT_COUNT: u32 = 0x40;
const HIDX_FLAG_DURATION_FROM_WALL_CLOCK: u32 = 0x80;
const TTL_INFINITY_MS: i64 = 0;
const TTL_PRESERVE_MS: i64 = -1;
const TTL_INFINITY_STATS_MS: i64 = -1;
const ACTUAL_INDEX_PRUNE_INTERVAL_MS: i64 = 30_000;
const CIDX_RECOVERY_HINT_DIR: &str = ".sesame-dvr/camera-index-dirty";
const CIDX_RECOVERY_HINT_VERSION: u8 = 3;
const ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS: usize = 8;
const ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME: usize = 1;
const HIDX_MATERIALIZER_RECOVERY_HINT_BATCH_LIMIT: usize = 128;
const LIVE_BUFFER_DISK_VOLUME_PREFIX: &str = "live-buffer-disk:";

mod atoms {
    rustler::atoms! {
        actual_index_repair_progress
    }
}

#[derive(Clone, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
struct HourKey {
    volume_id: String,
    camera: String,
    hour_key: String,
}

#[derive(Clone, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
struct CameraKey {
    volume_id: String,
    camera: String,
}

#[derive(Clone)]
struct SegmentRecord {
    segment_id: String,
    path: String,
    unix_ms: i64,
    has_duration: bool,
    duration_ms: i64,
    duration_exact: bool,
    duration_from_wall_clock: bool,
    bytes: u64,
    layout: u16,
    init_byterange: Option<HidxByteRange>,
    segment_byterange: Option<HidxByteRange>,
    base_decode_time: Option<u64>,
    fragment_count: Option<u32>,
    init_signature: Option<String>,
    durable_indexed: bool,
    payload_ref: Option<String>,
    payload_bytes: u64,
    hidx_seq: u64,
    status: SegmentStatus,
    delete_task_id: Option<String>,
    updated_ms: i64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct LiveBufferDeleteTask {
    pub volume_id: String,
    pub camera: String,
    pub hour_key: String,
    pub segment_id: String,
    pub path: String,
    pub delete_task_id: String,
}

#[derive(Clone)]
struct LiveBufferDeleteCandidate {
    key: HourKey,
    segment_id: String,
    path: String,
    unix_ms: i64,
}

#[derive(Clone)]
struct HidxByteRange {
    offset: u64,
    length: u32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum SegmentStatus {
    Present,
    DeleteQueued,
    DeleteActive,
    Deleted,
    DeleteFailed,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum DiskBaselineState {
    Unknown,
    Present,
    KnownMissing,
    LoadFailed,
}

#[derive(Clone)]
struct ActualHourState {
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    layout: u16,
    generation: u64,
    dirty_hidx: bool,
    disk_generation: u64,
    disk_header: Option<HidxHeader>,
    disk_synced: bool,
    hidx_syncing: bool,
    hidx_syncing_since_ms: i64,
    // Set when a rescued-away pass's disk write raced the current owner's:
    // on-disk ordering is unknown, so the next ack must poison the disk
    // baseline instead of trusting what it wrote.
    hidx_disk_contested: bool,
    hidx_updated_while_sync: bool,
    disk_baseline: DiskBaselineState,
    last_materialized_at_ms: i64,
    loaded_from: String,
    expires_at_ms: i64,
    is_head: bool,
    deleted: bool,
    updated_ms: i64,
    // Tombstone set (under the entry lock) when the entry is removed from the domain map;
    // creating writers re-check it after locking and retry (see CidxDomain::with_entry_mut).
    evicted: bool,
    // The last materialized on-disk state of this hour's .hidx — folded into the entry
    // (1:1 by key) so one entry lock covers both the actual state and its mirror.
    disk_mirror: Option<HidxDiskMirrorState>,
    // Behind an Arc so cloning an ActualHourState (e.g. the materializer's per-candidate
    // snapshot) is O(1) — a refcount bump — instead of deep-copying every SegmentRecord
    // under the entry lock. Mutations go through `Arc::make_mut`, which copies-on-write
    // only when a snapshot clone is still alive, so the common case stays allocation-free.
    segments: Arc<HashMap<String, SegmentRecord>>,
    // Cached present-segment aggregates for `hour_summary`. `None` means "dirty":
    // the next read recomputes it from `segments`. Maintained incrementally on the
    // monotonic commit fast-path and invalidated by every segment mutation so the
    // hottest path (segment_committed) avoids re-sorting the whole hour each commit.
    summary_cache: Option<HourPresentSummary>,
}

// Derived aggregates over the Present segments of an hour (plus the whole-hour
// `durable_any` count). Everything else in `HourSummary` is read live from the hour.
#[derive(Clone, PartialEq, Eq, Debug)]
struct HourPresentSummary {
    count: u64,
    bytes: u64,
    // Number of segments (any status) whose `durable_indexed` flag is set. Segment
    // durable flags/bytes/unix are immutable after insert, so this only changes on
    // insert/remove — both of which are covered by fast-append or cache invalidation.
    durable_any: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    ranges: Vec<RangeRecord>,
    // Largest (unix_ms, segment_id) among Present segments — used to detect whether a
    // freshly committed segment is a strictly-monotonic append (the O(1) fast-path).
    max_key: Option<(i64, String)>,
}

#[derive(Clone)]
struct HourSummary {
    hour_key: String,
    hour_path: String,
    layout: u16,
    durable_indexed: bool,
    generation: u64,
    hidx_source_generation: u64,
    hidx_materialized_generation: u64,
    hidx_status: HidxMaterializationStatus,
    updated_ms: i64,
    count: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    bytes: u64,
    ranges: Vec<RangeRecord>,
    expires_at_ms: i64,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum HidxMaterializationStatus {
    Pending,
    Materialized,
}

#[derive(Clone, PartialEq, Eq, Debug)]
struct RangeRecord {
    from: i64,
    duration: i64,
}

#[derive(Clone, rustler::NifMap)]
pub struct CidxRestoreEntryTerm {
    state: String,
    volume_id: String,
    volume_root: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    generation: u64,
    hidx_generation: u64,
    hidx_materialized_generation: u64,
    hidx_status: String,
    queued_ms: i64,
    count: u64,
    from_unix_ms: i64,
    to_unix_ms: i64,
    bytes: u64,
    ranges: Vec<(i64, i64)>,
}

#[derive(Clone)]
struct ActualCameraState {
    volume_id: String,
    camera: String,
    volume_root: String,
    writer_id: String,
    cidx_path: String,
    // Behind an Arc so cloning a camera snapshot is O(1) instead of deep-copying every
    // hour summary. Mutations go through `Arc::make_mut` (COW).
    hours: Arc<HashMap<String, HourSummary>>,
    // The last materialized on-disk state of this camera's .cidx — folded into the entry
    // (1:1 by key) so one entry lock covers both the actual state and its mirror.
    disk_mirror: Option<CidxDiskMirrorState>,
    retention_hour_keys: BTreeSet<String>,
    deleted_hours: HashSet<String>,
    generation: u64,
    dirty_cidx: bool,
    // True whenever the camera was mutated after the materializer last snapshotted it
    // (tmp_copy). Ack reads this flag INSTEAD of comparing states: still set => the write
    // raced a mutation => stay dirty; clear => actual == what was written => synced.
    updated_while_materializing: bool,
    // In-flight guard, the CIDX analogue of hidx_syncing: set when a materializer pass
    // snapshots this camera (tmp_copy taken), cleared by every ack/abort path. Ready-for-
    // materialization requires it clear, so two overlapping passes (scheduler thread +
    // drain NIF) can never snapshot the same camera concurrently — the second pass would
    // otherwise clear updated_while_materializing and let an OLDER disk write ack as synced.
    materializing: bool,
    materializing_since_ms: i64,
    // CIDX analog of hidx_disk_contested (see ActualHourState).
    cidx_disk_contested: bool,
    // Tombstone set (under the entry lock) when the entry is removed from the domain map.
    // Writers that must not lose updates re-check it after locking and retry the map lookup,
    // closing the lookup->lock window against a concurrent evict/remove.
    evicted: bool,
    disk_generation: u64,
    disk_header: Option<CidxHeader>,
    disk_synced: bool,
    disk_baseline: DiskBaselineState,
    last_materialized_at_ms: i64,
    updated_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone)]
#[allow(dead_code)]
struct HidxDiskMirrorState {
    volume_id: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    hidx_path: String,
    generation: u64,
    header: HidxHeader,
    // Arc so cloning a mirror (entry snapshots on read paths, the materializer's per-
    // candidate tmp_copy) is O(1) instead of deep-copying every mirror segment.
    segments: Arc<HashMap<String, HidxDiskMirrorSegment>>,
    bytes: u64,
    loaded_at_ms: i64,
    updated_ms: i64,
    expires_at_ms: i64,
    is_head: bool,
}

#[derive(Clone)]
#[allow(dead_code)]
struct HidxDiskMirrorSegment {
    segment_id: String,
    path: String,
    unix_ms: i64,
    duration_ms: i64,
    bytes: u64,
    hidx_seq: u64,
}

#[derive(Clone)]
#[allow(dead_code)]
struct CidxDiskMirrorState {
    volume_id: String,
    camera: String,
    generation: u64,
    header: CidxHeader,
    // Arc so the CIDX snapshot's per-candidate mirror clone is O(1), and so a mirror built
    // from a camera can share the camera's Arc (a read-only point-in-time snapshot; the
    // camera's later copy-on-write mutations correctly leave this mirror untouched).
    hours: Arc<HashMap<String, HourSummary>>,
    bytes: u64,
    materialized_at_ms: i64,
    expires_at_ms: i64,
}

#[derive(Clone, Copy)]
pub struct ActualIndexTtlConfig {
    hidx_actual_head_ttl_ms: i64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
    hidx_actual_max_entries: u64,
    hidx_actual_max_bytes: u64,
    hidx_disk_mirror_max_entries: u64,
    hidx_disk_mirror_max_bytes: u64,
    cidx_actual_max_entries: u64,
    cidx_actual_max_bytes: u64,
    cidx_disk_mirror_max_entries: u64,
    cidx_disk_mirror_max_bytes: u64,
}

impl ActualIndexTtlConfig {
    pub fn new(
        hidx_actual_head_ttl_ms: i64,
        hidx_actual_tail_ttl_ms: i64,
        hidx_disk_mirror_ttl_ms: i64,
        cidx_actual_ttl_ms: i64,
        cidx_disk_mirror_ttl_ms: i64,
        hidx_actual_max_entries: u64,
        hidx_actual_max_bytes: u64,
        hidx_disk_mirror_max_entries: u64,
        hidx_disk_mirror_max_bytes: u64,
        cidx_actual_max_entries: u64,
        cidx_actual_max_bytes: u64,
        cidx_disk_mirror_max_entries: u64,
        cidx_disk_mirror_max_bytes: u64,
    ) -> Self {
        Self {
            hidx_actual_head_ttl_ms: normalize_ttl_ms(hidx_actual_head_ttl_ms),
            hidx_actual_tail_ttl_ms: normalize_ttl_ms(hidx_actual_tail_ttl_ms),
            hidx_disk_mirror_ttl_ms: normalize_ttl_ms(hidx_disk_mirror_ttl_ms),
            cidx_actual_ttl_ms: normalize_ttl_ms(cidx_actual_ttl_ms),
            cidx_disk_mirror_ttl_ms: normalize_ttl_ms(cidx_disk_mirror_ttl_ms),
            hidx_actual_max_entries,
            hidx_actual_max_bytes,
            hidx_disk_mirror_max_entries,
            hidx_disk_mirror_max_bytes,
            cidx_actual_max_entries,
            cidx_actual_max_bytes,
            cidx_disk_mirror_max_entries,
            cidx_disk_mirror_max_bytes,
        }
    }
}

#[derive(Default)]
// Per-key HIDX domain, the exact mirror of CidxDomain: every hour's full state (actual +
// its disk mirror) lives in ONE entry behind its own mutex; the domain map's RwLock is held
// only for lookup/insert/remove. Work on {volume,camera,hour} waits only on that key's own
// entry. `hours_by_camera` is a secondary index under its own RwLock; it is acquired with
// NO entry lock held (key/index bookkeeping only, never state).
//
// Entry-lock discipline (both domains): AT MOST ONE entry lock — of either domain — is held
// at any moment. Cross-object flows (commit updating hour then camera, HIDX cold-load
// reconciling CIDX) communicate via O(1) Arc-clone snapshots taken under one entry lock and
// applied under the other, serialized per key by the KeyLockPool ownership locks.
struct HidxDomain {
    hours: RwLock<HashMap<HourKey, Arc<Mutex<ActualHourState>>>>,
    hours_by_camera: RwLock<HashMap<CameraKey, BTreeSet<String>>>,
}

impl HidxDomain {
    fn new() -> Self {
        Self {
            hours: RwLock::new(HashMap::new()),
            hours_by_camera: RwLock::new(HashMap::new()),
        }
    }

    fn entry(&self, key: &HourKey) -> Option<Arc<Mutex<ActualHourState>>> {
        self.hours.read().unwrap().get(key).cloned()
    }

    fn entry_or_insert_with(
        &self,
        key: &HourKey,
        init: impl Fn() -> ActualHourState,
    ) -> Arc<Mutex<ActualHourState>> {
        if let Some(entry) = self.entry(key) {
            return entry;
        }
        let mut hours = self.hours.write().unwrap();
        hours
            .entry(key.clone())
            .or_insert_with(|| Arc::new(Mutex::new(init())))
            .clone()
    }

    /// Lock `key`'s entry for writing, creating it when absent; retries past eviction
    /// tombstones so the write always lands in a map-owned entry (see CidxDomain).
    fn with_entry_mut<R>(
        &self,
        key: &HourKey,
        init: impl Fn() -> ActualHourState,
        f: impl FnOnce(&mut ActualHourState) -> R,
    ) -> R {
        loop {
            let entry = self.entry_or_insert_with(key, &init);
            let mut guard = entry.lock().unwrap();
            if guard.evicted {
                continue;
            }
            return f(&mut guard);
        }
    }

    /// Lock `key`'s entry for writing when it exists; retries past eviction tombstones.
    fn with_existing_entry_mut<R>(
        &self,
        key: &HourKey,
        f: impl FnOnce(&mut ActualHourState) -> R,
    ) -> Option<R> {
        loop {
            let entry = self.entry(key)?;
            let mut guard = entry.lock().unwrap();
            if guard.evicted {
                continue;
            }
            return Some(f(&mut guard));
        }
    }

    /// Remove `key`'s entry unconditionally (tombstone set under the entry lock BEFORE the
    /// map unlink; see CidxDomain::remove) and drop it from the secondary index.
    fn remove(&self, key: &HourKey) -> Option<Arc<Mutex<ActualHourState>>> {
        let removed = loop {
            let Some(entry) = self.entry(key) else {
                break None;
            };
            entry.lock().unwrap().evicted = true;
            let mut hours = self.hours.write().unwrap();
            match hours.get(key) {
                Some(current) if Arc::ptr_eq(current, &entry) => {
                    hours.remove(key);
                    break Some(entry);
                }
                Some(_) => continue,
                None => break None,
            }
        };
        self.unindex(key);
        removed
    }

    /// Remove `key`'s entry only if `predicate` holds, verified under the entry lock
    /// atomically with the tombstone (see CidxDomain::remove_if).
    fn remove_if(&self, key: &HourKey, predicate: impl Fn(&ActualHourState) -> bool) -> bool {
        let Some(entry) = self.entry(key) else {
            return false;
        };
        {
            let mut guard = entry.lock().unwrap();
            if guard.evicted || !predicate(&guard) {
                return false;
            }
            guard.evicted = true;
        }
        let mut hours = self.hours.write().unwrap();
        if hours
            .get(key)
            .is_some_and(|current| Arc::ptr_eq(current, &entry))
        {
            hours.remove(key);
        }
        self.unindex(key);
        true
    }

    fn snapshot(&self) -> Vec<(HourKey, Arc<Mutex<ActualHourState>>)> {
        self.hours
            .read()
            .unwrap()
            .iter()
            .map(|(key, entry)| (key.clone(), Arc::clone(entry)))
            .collect()
    }

    fn index(&self, key: &HourKey) {
        let camera_key = camera_key_for_hour(key);
        // Fast path: commits call this on EVERY segment; steady state the hour is already
        // indexed, so a shared read lock answers without serializing commits on the write
        // lock or allocating.
        if self
            .hours_by_camera
            .read()
            .unwrap()
            .get(&camera_key)
            .is_some_and(|hours| hours.contains(&key.hour_key))
        {
            return;
        }
        self.hours_by_camera
            .write()
            .unwrap()
            .entry(camera_key)
            .or_default()
            .insert(key.hour_key.clone());
    }

    fn unindex(&self, key: &HourKey) {
        let camera_key = camera_key_for_hour(key);
        let mut index = self.hours_by_camera.write().unwrap();
        if let Some(hours) = index.get_mut(&camera_key) {
            hours.remove(&key.hour_key);
            if hours.is_empty() {
                index.remove(&camera_key);
            }
        }
    }

    /// The camera's hour keys from the secondary index (cloned; no lock retained).
    fn camera_hour_keys(&self, camera_key: &CameraKey) -> Vec<String> {
        self.hours_by_camera
            .read()
            .unwrap()
            .get(camera_key)
            .map(|hours| hours.iter().cloned().collect())
            .unwrap_or_default()
    }
}

struct HidxCounters {
    materializer_stale_acks: AtomicU64,
    materializer_stale_jobs: AtomicU64,
    actual_hits: AtomicU64,
    actual_cold_loads: AtomicU64,
    actual_load_failures: AtomicU64,
    deleted_hits: AtomicU64,
    not_found: AtomicU64,
    materializer_reads: AtomicU64,
    materializer_acks: AtomicU64,
    materializer_writes: AtomicU64,
    materializer_failures: AtomicU64,
    materializer_skipped_non_prefix: AtomicU64,
    materializer_skipped_missing_seq: AtomicU64,
}

#[derive(Default)]
// Per-key CIDX domain: every camera's full state (actual + its disk mirror) lives in
// ONE entry behind its own mutex. The domain map's RwLock is held only for
// lookup/insert/remove (microseconds, read-mostly); NEVER while an entry mutex is held.
// Cross-cutting readers snapshot the Arc list under the read lock and then visit entries
// one at a time — there is no stop-the-world lock at all. Domain-wide counters are plain
// atomics. This is the "keys are independent" model: work on {volume,camera} waits only
// on that key's own entry (same-key writers are additionally serialized by the ownership
// pool, which spans longer read-check-write sections).
struct CidxDomain {
    cameras: RwLock<HashMap<CameraKey, Arc<Mutex<ActualCameraState>>>>,
}

impl CidxDomain {
    fn new() -> Self {
        Self {
            cameras: RwLock::new(HashMap::new()),
        }
    }

    /// The entry for `key`, if present. Clones the Arc under the read lock and releases
    /// the map before the caller locks the entry.
    fn entry(&self, key: &CameraKey) -> Option<Arc<Mutex<ActualCameraState>>> {
        self.cameras.read().unwrap().get(key).cloned()
    }

    /// The entry for `key`, creating it with `init` when absent.
    fn entry_or_insert_with(
        &self,
        key: &CameraKey,
        init: impl Fn() -> ActualCameraState,
    ) -> Arc<Mutex<ActualCameraState>> {
        if let Some(entry) = self.entry(key) {
            return entry;
        }
        let mut cameras = self.cameras.write().unwrap();
        cameras
            .entry(key.clone())
            .or_insert_with(|| Arc::new(Mutex::new(init())))
            .clone()
    }

    /// Lock `key`'s entry for writing, creating it when absent. Retries when the locked
    /// entry turns out to be an eviction tombstone (removed from the map between lookup and
    /// lock) so the write always lands in an entry the map owns.
    fn with_entry_mut<R>(
        &self,
        key: &CameraKey,
        init: impl Fn() -> ActualCameraState,
        f: impl FnOnce(&mut ActualCameraState) -> R,
    ) -> R {
        loop {
            let entry = self.entry_or_insert_with(key, &init);
            let mut guard = entry.lock().unwrap();
            if guard.evicted {
                continue;
            }
            return f(&mut guard);
        }
    }

    /// Lock `key`'s entry for writing when it exists; retries past eviction tombstones.
    /// Returns None once the key is genuinely absent (mutate-if-present semantics).
    fn with_existing_entry_mut<R>(
        &self,
        key: &CameraKey,
        f: impl FnOnce(&mut ActualCameraState) -> R,
    ) -> Option<R> {
        loop {
            let entry = self.entry(key)?;
            let mut guard = entry.lock().unwrap();
            if guard.evicted {
                continue;
            }
            return Some(f(&mut guard));
        }
    }

    /// Remove `key`'s entry unconditionally. The tombstone is set UNDER the entry lock
    /// BEFORE the map unlink, so any writer that already cloned the Arc either finished
    /// before us or will observe `evicted` and retry into a fresh map-owned entry.
    fn remove(&self, key: &CameraKey) -> Option<Arc<Mutex<ActualCameraState>>> {
        loop {
            let entry = self.entry(key)?;
            entry.lock().unwrap().evicted = true;
            let mut cameras = self.cameras.write().unwrap();
            match cameras.get(key) {
                Some(current) if Arc::ptr_eq(current, &entry) => {
                    cameras.remove(key);
                    return Some(entry);
                }
                // The map holds a different (re-created) entry: tombstone that one too.
                Some(_) => continue,
                None => return None,
            }
        }
    }

    /// Remove `key`'s entry only if `predicate` holds — verified UNDER the entry lock,
    /// atomically with the tombstone. This closes the scan->re-lock window where a racing
    /// writer makes the entry non-evictable after a candidate scan chose it.
    fn remove_if(&self, key: &CameraKey, predicate: impl Fn(&ActualCameraState) -> bool) -> bool {
        let Some(entry) = self.entry(key) else {
            return false;
        };
        {
            let mut guard = entry.lock().unwrap();
            if guard.evicted || !predicate(&guard) {
                return false;
            }
            guard.evicted = true;
        }
        let mut cameras = self.cameras.write().unwrap();
        if cameras
            .get(key)
            .is_some_and(|current| Arc::ptr_eq(current, &entry))
        {
            cameras.remove(key);
        }
        true
    }

    /// Arc snapshot of all entries for cross-cutting sweeps: taken under the read lock,
    /// iterated with the map lock RELEASED (entries are locked one at a time by the
    /// caller; concurrent insert/remove proceed — best-effort scan semantics).
    fn snapshot(&self) -> Vec<(CameraKey, Arc<Mutex<ActualCameraState>>)> {
        self.cameras
            .read()
            .unwrap()
            .iter()
            .map(|(key, entry)| (key.clone(), Arc::clone(entry)))
            .collect()
    }
}

/// Every CIDX-visible mutation of a camera goes through this marker: the camera becomes
/// dirty (needs materialization) and is flagged as changed-since-snapshot so an in-flight
/// materialization, if any, knows its tmp_copy is stale at ack time.
fn mark_camera_cidx_mutated(camera: &mut ActualCameraState, now: i64) {
    camera.dirty_cidx = true;
    camera.updated_while_materializing = true;
    camera.disk_synced = false;
    camera.updated_ms = now;
}

struct CidxCounters {
    materializer_stale_acks: AtomicU64,
    materializer_stale_jobs: AtomicU64,
    actual_reads: AtomicU64,
    actual_hits: AtomicU64,
    actual_misses: AtomicU64,
    materializer_reads: AtomicU64,
    materializer_acks: AtomicU64,
    materializer_writes: AtomicU64,
    materializer_failures: AtomicU64,
    materializer_missing_path: AtomicU64,
}

#[derive(Default)]
struct ActualIndexCounters {
    last_prune_ms: i64,
    committed_segments: u64,
    delete_queued_segments: u64,
    delete_active_segments: u64,
    delete_done_segments: u64,
    delete_failed_segments: u64,
    duplicate_delete_skips: u64,
    missing_delete_marks: u64,
    legacy_direct_reads: u64,
    legacy_direct_writes: u64,
    legacy_camera_reads: u64,
    legacy_camera_writes: u64,
}

struct HidxMaterializationEvent {
    key: HourKey,
    updated_ms: i64,
    entry: Weak<Mutex<ActualHourState>>,
}

struct CidxMaterializationEvent {
    key: CameraKey,
    updated_ms: i64,
    entry: Weak<Mutex<ActualCameraState>>,
}

struct HidxMaterializationQueue {
    sender: mpsc::Sender<HidxMaterializationEvent>,
    receiver: Mutex<mpsc::Receiver<HidxMaterializationEvent>>,
}

impl HidxMaterializationQueue {
    fn new() -> Self {
        let (sender, receiver) = mpsc::channel();
        Self {
            sender,
            receiver: Mutex::new(receiver),
        }
    }
}

struct CidxMaterializationQueue {
    sender: mpsc::Sender<CidxMaterializationEvent>,
    receiver: Mutex<mpsc::Receiver<CidxMaterializationEvent>>,
}

impl CidxMaterializationQueue {
    fn new() -> Self {
        let (sender, receiver) = mpsc::channel();
        Self {
            sender,
            receiver: Mutex::new(receiver),
        }
    }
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

#[derive(Clone, rustler::NifMap)]
pub struct RetentionPlanRequestTerm {
    volume_id: String,
    volume_root: String,
    camera: String,
    camera_path: String,
    cidx_path: String,
    hidx_filename: String,
    cutoff_ms: i64,
    limit: u64,
    event_archive_enabled: bool,
    event_archive_from_ms: i64,
    event_archive_max_duration_ms: i64,
    event_archive_max_bytes: i64,
    event_archive_padding_before_ms: i64,
    event_archive_padding_after_ms: i64,
    event_ranges: Vec<RetentionPlanEventRangeTerm>,
    active_paths: Vec<String>,
}

#[derive(Clone, rustler::NifMap)]
pub struct RetentionPlanEventRangeTerm {
    hour_key: String,
    from_ms: i64,
    to_ms: i64,
}

#[derive(Clone, rustler::NifMap)]
pub struct DeleteQueuedMarkTerm {
    kind: String,
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_id: String,
    delete_task_id: String,
}

#[derive(Clone, rustler::NifMap)]
pub struct RetentionDeleteTaskTerm {
    pub kind: String,
    pub path: String,
    pub recursive: bool,
    pub volume_id: String,
    pub volume_root: String,
    pub writer_id: String,
    pub camera: String,
    pub hour_key: String,
    pub segment_id: String,
    pub delete_task_id: String,
    pub preview_format: String,
}

#[derive(Default)]
struct DeleteQueuedBatchHour {
    hour_delete_task_id: Option<String>,
    segment_tasks: Vec<(String, String)>,
}

#[derive(Clone)]
struct RetentionPlanCandidateHour {
    hour_key: String,
    hour_path: String,
    bytes: u64,
    files: u64,
    fully_expired: bool,
    dir_delete_allowed: bool,
}

#[derive(Clone)]
struct EventRange {
    hour_key: String,
    from_ms: i64,
    to_ms: i64,
}

#[derive(Clone)]
pub(crate) struct RetentionPlanTask {
    task_type: &'static str,
    path: String,
    bytes: Option<u64>,
    metric: &'static str,
    volume_id: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    source: String,
    segment_id: Option<String>,
    actual_index_delete_task_id: String,
    files_estimate: Option<u64>,
    physical_bytes_estimate: bool,
}

#[derive(Clone)]
pub(crate) struct HidxHeader {
    slot: u16,
    generation: u64,
    committed_offset: u64,
    record_count: u64,
    live_count: u64,
    deleted_through_seq: u64,
    created_at_unix: i64,
    updated_at_unix: i64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_segment_unix_ms: Option<i64>,
    bytes_total: u64,
    flags: u32,
    layout: u16,
    coverage_bitmap: [u8; HIDX_COVERAGE_BITMAP_BYTES],
}

pub(crate) fn hidx_header_from_term(term: Term) -> Option<HidxHeader> {
    if let Ok(context) = term.decode::<String>() {
        return match context.as_str() {
            "none" => None,
            _other => None,
        };
    }

    let terms = rustler::types::tuple::get_tuple(term).ok()?;
    if terms.len() != 15 {
        return None;
    }

    let slot: u16 = terms[0].decode().ok()?;
    let generation: u64 = terms[1].decode().ok()?;
    let committed_offset: u64 = terms[2].decode().ok()?;
    let record_count: u64 = terms[3].decode().ok()?;
    let live_count: u64 = terms[4].decode().ok()?;
    let deleted_through_seq: u64 = terms[5].decode().ok()?;
    let created_at_unix: i64 = terms[6].decode().ok()?;
    let updated_at_unix: i64 = terms[7].decode().ok()?;
    let from_unix_ms: i64 = terms[8].decode().ok()?;
    let to_unix_ms: i64 = terms[9].decode().ok()?;
    let latest_segment_unix_ms: i64 = terms[10].decode().ok()?;
    let bytes_total: u64 = terms[11].decode().ok()?;
    let flags: u32 = terms[12].decode().ok()?;
    let layout: u16 = terms[13].decode().ok()?;
    let coverage: Binary = terms[14].decode().ok()?;

    if slot > 1 || coverage.as_slice().len() != HIDX_COVERAGE_BITMAP_BYTES {
        return None;
    }

    let mut coverage_bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
    coverage_bitmap.copy_from_slice(coverage.as_slice());

    Some(HidxHeader {
        slot,
        generation,
        committed_offset,
        record_count,
        live_count,
        deleted_through_seq,
        created_at_unix,
        updated_at_unix,
        from_unix_ms: nullable_i64(from_unix_ms),
        to_unix_ms: nullable_i64(to_unix_ms),
        latest_segment_unix_ms: nullable_i64(latest_segment_unix_ms),
        bytes_total,
        flags,
        layout,
        coverage_bitmap,
    })
}

#[allow(dead_code)]
struct LoadedHidxMetadata {
    camera: String,
    hour_key: String,
    created_at_unix: i64,
    layout: u16,
    deleted_filenames: HashSet<String>,
}

struct LoadedHidxSegment {
    seq: u64,
    filename: String,
    unix_ms: i64,
    has_duration: bool,
    duration_ms: i64,
    duration_exact: bool,
    duration_from_wall_clock: bool,
    bytes: u64,
    layout: u16,
    init_byterange: Option<HidxByteRange>,
    segment_byterange: Option<HidxByteRange>,
    base_decode_time: Option<u64>,
    fragment_count: Option<u32>,
    init_signature: Option<String>,
}

#[allow(dead_code)]
struct LoadedHidxHour {
    header: HidxHeader,
    metadata: LoadedHidxMetadata,
    segments: Vec<LoadedHidxSegment>,
}

#[derive(Clone)]
struct HidxMaterializeJob {
    key: HourKey,
    take_token_ms: i64,
    volume_id: String,
    volume_root: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    hidx_path: String,
    generation: u64,
    disk_header: HidxHeader,
    deleted_count: u64,
    live_count: u64,
    bytes_total: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_segment_unix_ms: Option<i64>,
    coverage_bitmap: [u8; HIDX_COVERAGE_BITMAP_BYTES],
    deleted_segment_ids: Vec<String>,
    disk_segments: Vec<HidxDiskMirrorSegment>,
    is_head: bool,
    expires_at_ms: i64,
}

#[derive(Clone)]
struct HidxFullSegment {
    segment_id: String,
    path: String,
    filename: String,
    unix_ms: i64,
    has_duration: bool,
    duration_ms: i64,
    duration_exact: bool,
    duration_from_wall_clock: bool,
    bytes: u64,
    layout: u16,
    init_byterange: Option<HidxByteRange>,
    segment_byterange: Option<HidxByteRange>,
    base_decode_time: Option<u64>,
    fragment_count: Option<u32>,
    init_signature: Option<String>,
    seq: u64,
}

#[derive(Clone)]
struct HidxFullMaterializeJob {
    key: HourKey,
    take_token_ms: i64,
    volume_id: String,
    volume_root: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    hidx_path: String,
    layout: u16,
    generation: u64,
    segments: Vec<HidxFullSegment>,
    bytes_total: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_segment_unix_ms: Option<i64>,
    coverage_bitmap: [u8; HIDX_COVERAGE_BITMAP_BYTES],
    is_head: bool,
    expires_at_ms: i64,
}

#[derive(Clone)]
struct HidxAppendMaterializeJob {
    key: HourKey,
    take_token_ms: i64,
    volume_id: String,
    volume_root: String,
    camera: String,
    hour_key: String,
    hour_path: String,
    hidx_path: String,
    layout: u16,
    generation: u64,
    disk_header: HidxHeader,
    segments: Vec<HidxFullSegment>,
    live_count: u64,
    bytes_total: u64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_segment_unix_ms: Option<i64>,
    coverage_bitmap: [u8; HIDX_COVERAGE_BITMAP_BYTES],
    disk_segments: Vec<HidxDiskMirrorSegment>,
    is_head: bool,
    expires_at_ms: i64,
}

enum HidxMaterializePlan {
    Append(HidxAppendMaterializeJob),
    PrefixTrim(HidxMaterializeJob),
    FullRewrite(HidxFullMaterializeJob),
}

impl HidxMaterializePlan {
    fn volume_id(&self) -> &str {
        match self {
            HidxMaterializePlan::Append(job) => &job.volume_id,
            HidxMaterializePlan::PrefixTrim(job) => &job.volume_id,
            HidxMaterializePlan::FullRewrite(job) => &job.volume_id,
        }
    }

    fn key(&self) -> &HourKey {
        match self {
            HidxMaterializePlan::Append(job) => &job.key,
            HidxMaterializePlan::PrefixTrim(job) => &job.key,
            HidxMaterializePlan::FullRewrite(job) => &job.key,
        }
    }

    fn take_token_ms(&self) -> i64 {
        match self {
            HidxMaterializePlan::Append(job) => job.take_token_ms,
            HidxMaterializePlan::PrefixTrim(job) => job.take_token_ms,
            HidxMaterializePlan::FullRewrite(job) => job.take_token_ms,
        }
    }

    fn set_take_token_ms(&mut self, token: i64) {
        match self {
            HidxMaterializePlan::Append(job) => job.take_token_ms = token,
            HidxMaterializePlan::PrefixTrim(job) => job.take_token_ms = token,
            HidxMaterializePlan::FullRewrite(job) => job.take_token_ms = token,
        }
    }
}

struct HidxMaterializedOutput {
    header: HidxHeader,
    written_mirror: HidxDiskMirrorState,
}

#[derive(Clone)]
struct HidxMaterializeResult {
    attempted: u64,
    written: u64,
    skipped: u64,
    failed: u64,
    job_types: HidxMaterializeJobTypes,
    timings: HidxMaterializeTimings,
    volume_stats: HashMap<String, HidxMaterializeVolumeStats>,
    errors: Vec<String>,
}

#[derive(Clone, Default)]
struct HidxMaterializeJobTypes {
    append_attempted: u64,
    append_written: u64,
    append_failed: u64,
    prefix_trim_attempted: u64,
    prefix_trim_written: u64,
    prefix_trim_failed: u64,
    full_rewrite_attempted: u64,
    full_rewrite_written: u64,
    full_rewrite_failed: u64,
}

#[derive(Clone, Default)]
struct HidxMaterializeTimings {
    snapshot_ms: u64,
    recovery_hint_ms: u64,
    hidx_write_ms: u64,
    ack_ms: u64,
    lock_wait_ms: u64,
}

#[derive(Clone, Default)]
struct HidxMaterializeVolumeStats {
    volume_id: String,
    attempted: u64,
    written: u64,
    skipped: u64,
    failed: u64,
    job_types: HidxMaterializeJobTypes,
    timings: HidxMaterializeTimings,
}

impl Default for HidxMaterializeResult {
    fn default() -> Self {
        Self {
            attempted: 0,
            written: 0,
            skipped: 0,
            failed: 0,
            job_types: HidxMaterializeJobTypes::default(),
            timings: HidxMaterializeTimings::default(),
            volume_stats: HashMap::new(),
            errors: Vec::new(),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct HidxMaterializerConfig {
    enabled: bool,
    interval_ms: u64,
    limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
}

impl Default for HidxMaterializerConfig {
    fn default() -> Self {
        Self {
            enabled: env_bool("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_ENABLED", true),
            interval_ms: env_u64(
                "SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_INTERVAL_MS",
                2_000,
                1,
            ),
            limit: env_u64("SESAME_DVR_ACTUAL_INDEX_HIDX_MATERIALIZER_LIMIT", 256, 0),
            hidx_actual_tail_ttl_ms: normalize_ttl_ms(env_i64(
                "SESAME_DVR_ACTUAL_INDEX_HIDX_ACTUAL_TAIL_TTL_MS",
                TTL_INFINITY_MS,
                0,
            )),
            hidx_disk_mirror_ttl_ms: normalize_ttl_ms(env_i64(
                "SESAME_DVR_ACTUAL_INDEX_HIDX_DISK_MIRROR_TTL_MS",
                2 * 60 * 60 * 1_000,
                0,
            )),
        }
    }
}

#[derive(Clone)]
struct HidxMaterializerRuntime {
    config: HidxMaterializerConfig,
    active: bool,
    runs: u64,
    last_started_ms: i64,
    last_finished_ms: i64,
    last_duration_ms: i64,
    last_result: HidxMaterializeResult,
}

impl Default for HidxMaterializerRuntime {
    fn default() -> Self {
        Self {
            config: HidxMaterializerConfig::default(),
            active: false,
            runs: 0,
            last_started_ms: 0,
            last_finished_ms: 0,
            last_duration_ms: 0,
            last_result: HidxMaterializeResult::default(),
        }
    }
}

struct HidxMaterializerScheduler {
    runtime: Mutex<HidxMaterializerRuntime>,
    condvar: Condvar,
    thread_started: AtomicBool,
}

impl HidxMaterializerScheduler {
    fn new() -> Self {
        Self {
            runtime: Mutex::new(HidxMaterializerRuntime::default()),
            condvar: Condvar::new(),
            thread_started: AtomicBool::new(false),
        }
    }

    fn ensure_started(&'static self) {
        // In unit tests the background thread would race every test that stages dirty
        // entries in the global domain (it legally consumes them); tests drive
        // hidx_materialize_pending directly instead.
        if cfg!(test) {
            return;
        }
        if self
            .thread_started
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_ok()
        {
            let builder = thread::Builder::new().name("hidx-materializer".to_string());
            if builder.spawn(hidx_materializer_thread_loop).is_err() {
                self.thread_started.store(false, Ordering::SeqCst);
            }
        }
    }

    fn notify(&'static self) {
        self.ensure_started();
        self.condvar.notify_all();
    }
}

#[derive(Clone)]
struct CidxMaterializeJob {
    take_token_ms: i64,
    volume_id: String,
    camera: String,
    writer_id: String,
    cidx_path: String,
    disk_header: Option<CidxHeader>,
    deleted_hour_keys: Vec<String>,
    updates: Vec<CidxNativeUpdate>,
}

#[derive(Clone, Default)]
struct CidxMaterializeResult {
    attempted: u64,
    written: u64,
    skipped: u64,
    failed: u64,
    written_bytes: u64,
    missing_path: u64,
    timings: CidxMaterializeTimings,
    volume_stats: HashMap<String, CidxMaterializeVolumeStats>,
    errors: Vec<String>,
}

#[derive(Clone, Default)]
struct CidxMaterializeTimings {
    snapshot_ms: u64,
    patch_ms: u64,
    ack_ms: u64,
    lock_wait_ms: u64,
}

#[derive(Clone, Default)]
struct CidxMaterializeVolumeStats {
    volume_id: String,
    attempted: u64,
    written: u64,
    skipped: u64,
    failed: u64,
    written_bytes: u64,
    missing_path: u64,
    timings: CidxMaterializeTimings,
}

impl CidxMaterializeJob {
    fn volume_id(&self) -> &str {
        &self.volume_id
    }
}

#[derive(Default)]
struct ActualIndexDrainResult {
    hidx_attempted: u64,
    hidx_written: u64,
    hidx_skipped: u64,
    hidx_failed: u64,
    cidx_attempted: u64,
    cidx_written: u64,
    cidx_skipped: u64,
    cidx_failed: u64,
    cidx_written_bytes: u64,
    cidx_missing_path: u64,
    pending_hidx_dirty_hours: u64,
    pending_cidx_cameras: u64,
    pending_cidx_hours: u64,
    runs: u64,
    elapsed_ms: i64,
    status: &'static str,
    errors: Vec<String>,
}

trait VolumeLimitedJob {
    fn volume_id(&self) -> &str;
}

impl VolumeLimitedJob for HidxMaterializePlan {
    fn volume_id(&self) -> &str {
        self.volume_id()
    }
}

impl VolumeLimitedJob for CidxMaterializeJob {
    fn volume_id(&self) -> &str {
        self.volume_id()
    }
}

struct VolumeLimitedWork<T> {
    jobs: VecDeque<T>,
    active_by_volume: HashMap<String, usize>,
    max_workers_per_volume: usize,
}

impl<T: VolumeLimitedJob> VolumeLimitedWork<T> {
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

    fn take_batch_same_volume(&mut self, max_jobs: usize) -> Option<Vec<T>> {
        let first_position = self.jobs.iter().position(|job| {
            self.active_by_volume
                .get(job.volume_id())
                .copied()
                .unwrap_or(0)
                < self.max_workers_per_volume
        })?;
        let first = self.jobs.remove(first_position)?;
        let volume_id = first.volume_id().to_string();
        let mut batch = vec![first];

        while batch.len() < max_jobs.max(1) {
            let Some(position) = self
                .jobs
                .iter()
                .position(|job| job.volume_id() == volume_id)
            else {
                break;
            };
            if let Some(job) = self.jobs.remove(position) {
                batch.push(job);
            } else {
                break;
            }
        }

        let active = self.active_by_volume.entry(volume_id).or_insert(0);
        *active = active.saturating_add(1);
        Some(batch)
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

#[derive(Clone, Copy, PartialEq, Eq)]
struct CidxMaterializerConfig {
    enabled: bool,
    interval_ms: u64,
    limit: u64,
}

impl Default for CidxMaterializerConfig {
    fn default() -> Self {
        Self {
            enabled: env_bool("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_ENABLED", true),
            interval_ms: env_u64(
                "SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_INTERVAL_MS",
                5_000,
                1,
            ),
            limit: env_u64("SESAME_DVR_ACTUAL_INDEX_CIDX_MATERIALIZER_LIMIT", 512, 0),
        }
    }
}

fn env_bool(name: &str, default: bool) -> bool {
    match std::env::var(name) {
        Ok(value) => match value.trim().to_ascii_lowercase().as_str() {
            "1" | "true" | "yes" | "on" | "enabled" => true,
            "0" | "false" | "no" | "off" | "disabled" => false,
            _ => default,
        },
        Err(_) => default,
    }
}

fn env_u64(name: &str, default: u64, min: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<u64>().ok())
        .unwrap_or(default)
        .max(min)
}

fn env_i64(name: &str, default: i64, min: i64) -> i64 {
    std::env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<i64>().ok())
        .unwrap_or(default)
        .max(min)
}

fn duration_ms_i64(value: u64) -> i64 {
    value.min(i64::MAX as u64) as i64
}

#[derive(Clone)]
struct CidxMaterializerRuntime {
    config: CidxMaterializerConfig,
    active: bool,
    notified: bool,
    next_run_after_ms: i64,
    runs: u64,
    last_started_ms: i64,
    last_finished_ms: i64,
    last_duration_ms: i64,
    last_result: CidxMaterializeResult,
}

impl Default for CidxMaterializerRuntime {
    fn default() -> Self {
        let config = CidxMaterializerConfig::default();
        let now = now_ms();
        Self {
            config,
            active: false,
            notified: false,
            next_run_after_ms: now.saturating_add(duration_ms_i64(config.interval_ms.max(1))),
            runs: 0,
            last_started_ms: 0,
            last_finished_ms: 0,
            last_duration_ms: 0,
            last_result: CidxMaterializeResult::default(),
        }
    }
}

struct CidxMaterializerScheduler {
    runtime: Mutex<CidxMaterializerRuntime>,
    condvar: Condvar,
    thread_started: AtomicBool,
}

impl CidxMaterializerScheduler {
    fn new() -> Self {
        Self {
            runtime: Mutex::new(CidxMaterializerRuntime::default()),
            condvar: Condvar::new(),
            thread_started: AtomicBool::new(false),
        }
    }

    fn ensure_started(&'static self) {
        if cfg!(test) {
            return;
        }
        if self
            .thread_started
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_ok()
        {
            let builder = thread::Builder::new().name("cidx-materializer".to_string());
            if builder.spawn(cidx_materializer_thread_loop).is_err() {
                self.thread_started.store(false, Ordering::SeqCst);
            }
        }
    }

    fn notify(&'static self) {
        self.ensure_started();
        let mut runtime = self.runtime.lock().unwrap();
        if !runtime.notified && !runtime.active {
            let now = now_ms();
            let next = now.saturating_add(duration_ms_i64(runtime.config.interval_ms.max(1)));
            runtime.next_run_after_ms = runtime.next_run_after_ms.max(next);
        }
        runtime.notified = true;
    }

    fn wake(&'static self) {
        self.ensure_started();
        self.condvar.notify_all();
    }
}

#[derive(Default)]
struct ActualIndexRepairReport {
    mode: String,
    volume_id: String,
    volume_root: String,
    cameras_total: u64,
    cameras_done: u64,
    skipped_cameras: u64,
    hours: u64,
    segments: u64,
    bytes: u64,
    hidx_files: u64,
    cidx_files: u64,
    file_segments: u64,
    errors: Vec<String>,
    camera_names: HashSet<String>,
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

static HIDX_STATE: Lazy<HidxDomain> = Lazy::new(HidxDomain::new);
static HIDX_COUNTERS: HidxCounters = HidxCounters {
    materializer_stale_acks: AtomicU64::new(0),
    materializer_stale_jobs: AtomicU64::new(0),
    actual_hits: AtomicU64::new(0),
    actual_cold_loads: AtomicU64::new(0),
    actual_load_failures: AtomicU64::new(0),
    deleted_hits: AtomicU64::new(0),
    not_found: AtomicU64::new(0),
    materializer_reads: AtomicU64::new(0),
    materializer_acks: AtomicU64::new(0),
    materializer_writes: AtomicU64::new(0),
    materializer_failures: AtomicU64::new(0),
    materializer_skipped_non_prefix: AtomicU64::new(0),
    materializer_skipped_missing_seq: AtomicU64::new(0),
};
static CIDX_STATE: Lazy<CidxDomain> = Lazy::new(CidxDomain::new);
static CIDX_COUNTERS: CidxCounters = CidxCounters {
    materializer_stale_acks: AtomicU64::new(0),
    materializer_stale_jobs: AtomicU64::new(0),
    actual_reads: AtomicU64::new(0),
    actual_hits: AtomicU64::new(0),
    actual_misses: AtomicU64::new(0),
    materializer_reads: AtomicU64::new(0),
    materializer_acks: AtomicU64::new(0),
    materializer_writes: AtomicU64::new(0),
    materializer_failures: AtomicU64::new(0),
    materializer_missing_path: AtomicU64::new(0),
};
static ACTUAL_COUNTERS: Lazy<Mutex<ActualIndexCounters>> =
    Lazy::new(|| Mutex::new(ActualIndexCounters::default()));
static HIDX_ACTUAL_LOCKS: Lazy<KeyLockPool<HourKey>> = Lazy::new(KeyLockPool::new);
static CIDX_ACTUAL_LOCKS: Lazy<KeyLockPool<CameraKey>> = Lazy::new(KeyLockPool::new);
static GENERATION: AtomicU64 = AtomicU64::new(1);
// A take-job marks the entry in-flight (hidx_syncing / materializing). If the pass dies
// between take and ack (worker panic, poisoned entry), the flag would block selection
// forever — after this window the entry is treated as NOT in flight again and the next
// event/sweep re-takes it. Any pass slower than this is already pathological.
const HIDX_DELETED_TOMBSTONE_DEFAULT_TTL_MS: i64 = 60 * 60_000;
const HIDX_TAIL_READ_CACHE_DEFAULT_TTL_MS: i64 = 30 * 60_000;

// Read-cache installs (retention plans, deferred baseline loads) must never
// stamp expires 0 (= pinned): with the tail TTL unset they would only ever
// leave memory through the expensive pressure-eviction path.
fn hidx_tail_read_cache_ttl_ms(tail_ttl_ms: i64) -> i64 {
    if tail_ttl_ms > 0 {
        tail_ttl_ms
    } else {
        HIDX_TAIL_READ_CACHE_DEFAULT_TTL_MS
    }
}
const ACTUAL_INDEX_INFLIGHT_RESCUE_MS: i64 = 10 * 60_000;
// Belt-and-braces for the queue-only candidate selection: a low-frequency full sweep
// re-publishes events for any ready entry the event stream missed (an uncovered
// updated_ms bump orphans the pending event and, with no fallback scan, the entry would
// stay dirty forever). With the sweep, any residual coverage gap degrades to "materialized
// within one sweep interval" instead of "never".
const ACTUAL_INDEX_SWEEP_INTERVAL_MS: i64 = 5 * 60_000;
static CIDX_RECOVERY_HINT_COUNTER: AtomicU64 = AtomicU64::new(1);
// Live CIDX Actual TTL, captured from the commit path (the authoritative caller) so the HIDX
// and CIDX materializers' deferred baseline cold-loads reconcile the CIDX summary with the
// correct TTL instead of borrowing an unrelated TTL. Seeded with the same 2h default the Elixir
// config uses; the first commit overwrites it, and a cold-load only ever matters once commits
// (hence dirty cameras/hours) exist, so the value is authoritative by the time it is read.
static MATERIALIZER_CIDX_ACTUAL_TTL_MS: AtomicI64 = AtomicI64::new(2 * 60 * 60 * 1_000);
static CIDX_RECOVERY_HINT_KEYS: Lazy<Mutex<HashSet<String>>> =
    Lazy::new(|| Mutex::new(HashSet::new()));
static CIDX_RECOVERY_HINT_ACTIVE_PATHS: Lazy<Mutex<HashMap<String, PathBuf>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static CIDX_RECOVERY_HINT_VOLUME_LOCKS: Lazy<KeyLockPool<String>> = Lazy::new(KeyLockPool::new);
static CIDX_RECOVERY_HINT_ENABLED: Lazy<AtomicBool> = Lazy::new(|| {
    AtomicBool::new(env_bool(
        "SESAME_DVR_ACTUAL_INDEX_CIDX_RECOVERY_HINT_ENABLED",
        true,
    ))
});
static HIDX_MATERIALIZER_SCHEDULER: Lazy<HidxMaterializerScheduler> =
    Lazy::new(HidxMaterializerScheduler::new);
static CIDX_MATERIALIZER_SCHEDULER: Lazy<CidxMaterializerScheduler> =
    Lazy::new(CidxMaterializerScheduler::new);
static HIDX_MATERIALIZATION_QUEUE: Lazy<HidxMaterializationQueue> =
    Lazy::new(HidxMaterializationQueue::new);
static CIDX_MATERIALIZATION_QUEUE: Lazy<CidxMaterializationQueue> =
    Lazy::new(CidxMaterializationQueue::new);

#[derive(Clone)]
struct CidxRecoveryHintFrame {
    volume_root: String,
    dedup_key: String,
    frame: Vec<u8>,
}

fn with_actual_ownership<R>(
    camera_keys: Vec<CameraKey>,
    hour_keys: Vec<HourKey>,
    f: impl FnOnce() -> R,
) -> R {
    with_actual_ownership_measured(camera_keys, hour_keys, f).0
}

fn with_actual_ownership_measured<R>(
    mut camera_keys: Vec<CameraKey>,
    mut hour_keys: Vec<HourKey>,
    f: impl FnOnce() -> R,
) -> (R, u64) {
    camera_keys.sort();
    camera_keys.dedup();
    hour_keys.sort();
    hour_keys.dedup();

    let cidx_locks = camera_keys
        .iter()
        .map(|key| CIDX_ACTUAL_LOCKS.lock_for(key))
        .collect::<Vec<_>>();
    let wait_started_ms = now_ms();
    let _cidx_guards = cidx_locks
        .iter()
        .map(|lock| lock.lock().unwrap())
        .collect::<Vec<_>>();
    let hidx_locks = hour_keys
        .iter()
        .map(|key| HIDX_ACTUAL_LOCKS.lock_for(key))
        .collect::<Vec<_>>();
    let _hidx_guards = hidx_locks
        .iter()
        .map(|lock| lock.lock().unwrap())
        .collect::<Vec<_>>();
    let lock_wait_ms = elapsed_ms_since(wait_started_ms);

    (f(), lock_wait_ms)
}

fn camera_key_for_hour(key: &HourKey) -> CameraKey {
    CameraKey {
        volume_id: key.volume_id.clone(),
        camera: key.camera.clone(),
    }
}

fn disk_live_buffer_volume_id(volume_id: &str) -> bool {
    volume_id.starts_with(LIVE_BUFFER_DISK_VOLUME_PREFIX)
}

fn remove_hidx_actual_and_mirror(key: &HourKey) {
    HIDX_STATE.remove(key);
}

pub fn write_cidx_recovery_hint(
    volume_root: &str,
    volume_id: &str,
    camera: &str,
    hour_key: &str,
    hour_path: &str,
    hidx_path: &str,
    generation: u64,
    deleted: bool,
) -> Result<(), String> {
    if !CIDX_RECOVERY_HINT_ENABLED.load(Ordering::Relaxed) {
        return Ok(());
    }

    let Some(frame) = build_cidx_recovery_hint_frame(
        volume_root,
        volume_id,
        camera,
        hour_key,
        hour_path,
        hidx_path,
        generation,
        deleted,
    )?
    else {
        return Ok(());
    };

    write_cidx_recovery_hint_batch(vec![frame]).map(|_written| ())
}

pub fn write_retention_hour_deleted_cidx_recovery_hint(
    task: &RetentionDeleteTaskTerm,
) -> Result<(), String> {
    if !CIDX_RECOVERY_HINT_ENABLED.load(Ordering::Relaxed) {
        return Ok(());
    }

    if task.kind != "hour" {
        return Ok(());
    }
    if task.volume_id.is_empty() || task.camera.is_empty() || task.hour_key.is_empty() {
        return Ok(());
    }

    let key = HourKey {
        volume_id: task.volume_id.clone(),
        camera: task.camera.clone(),
        hour_key: task.hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: task.volume_id.clone(),
        camera: task.camera.clone(),
    };

    let (volume_root, hour_path, hidx_path, generation) = {
        // One entry lock at a time: snapshot the hour's fields, release, then read the
        // camera's summary.
        let hour = HIDX_STATE.entry(&key).map(|entry| {
            let hour = entry.lock().unwrap();
            (
                hour.volume_root.clone(),
                hour.hour_path.clone(),
                hour.hidx_path.clone(),
                hour.generation,
            )
        });
        let camera = CIDX_STATE.entry(&camera_key).map(|entry| {
            let camera_state = entry.lock().unwrap();
            (
                camera_state.volume_root.clone(),
                camera_state
                    .hours
                    .get(&task.hour_key)
                    .map(|summary| (summary.hour_path.clone(), summary.generation)),
            )
        });

        let (camera_volume_root, camera_summary) = camera.unwrap_or((String::new(), None));
        (
            hour.as_ref()
                .map(|(volume_root, _, _, _)| volume_root.clone())
                .unwrap_or(camera_volume_root),
            hour.as_ref()
                .map(|(_, hour_path, _, _)| hour_path.clone())
                .or_else(|| {
                    camera_summary
                        .as_ref()
                        .map(|(hour_path, _)| hour_path.clone())
                })
                .unwrap_or_else(|| task.path.clone()),
            hour.as_ref()
                .map(|(_, _, hidx_path, _)| hidx_path.clone())
                .unwrap_or_default(),
            hour.as_ref()
                .map(|(_, _, _, generation)| *generation)
                .or_else(|| camera_summary.as_ref().map(|(_, generation)| *generation))
                .unwrap_or(0),
        )
    };

    write_cidx_recovery_hint(
        &volume_root,
        &task.volume_id,
        &task.camera,
        &task.hour_key,
        &hour_path,
        &hidx_path,
        generation,
        true,
    )
}

pub fn rotate_cidx_recovery_hint(volume_root: &str) -> Result<Vec<String>, String> {
    if volume_root.is_empty() {
        return Ok(Vec::new());
    }

    // Rotation touches the hint journal dir (mkdir + stat) on the volume; governed like
    // the hint appends themselves.
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexWrite,
        "",
        1,
        std::ptr::null(),
    );
    let dir = Path::new(volume_root).join(CIDX_RECOVERY_HINT_DIR);
    fs::create_dir_all(&dir).map_err(|error| format!("cidx_recovery_hint_mkdir_failed:{error}"))?;

    let volume_lock = CIDX_RECOVERY_HINT_VOLUME_LOCKS.lock_for(&volume_root.to_string());
    let _volume_guard = volume_lock.lock().unwrap();
    let next_path = new_cidx_recovery_hint_path(volume_root);
    let previous_path = {
        let mut active_paths = CIDX_RECOVERY_HINT_ACTIVE_PATHS.lock().unwrap();
        active_paths.insert(volume_root.to_string(), next_path)
    };

    let Some(path) = previous_path else {
        return Ok(Vec::new());
    };

    if hint_file_has_bytes(&path) {
        Ok(vec![path.to_string_lossy().to_string()])
    } else {
        Ok(Vec::new())
    }
}

fn build_cidx_recovery_hint_frame(
    volume_root: &str,
    volume_id: &str,
    camera: &str,
    hour_key: &str,
    hour_path: &str,
    hidx_path: &str,
    generation: u64,
    deleted: bool,
) -> Result<Option<CidxRecoveryHintFrame>, String> {
    if volume_root.is_empty() || volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() {
        return Ok(None);
    }

    let state_byte = if deleted { 2_u8 } else { 1_u8 };
    let dedup_key = format!("{volume_root}\0{volume_id}\0{camera}\0{hour_key}\0{state_byte}");
    let strings = [
        volume_id,
        volume_root,
        camera,
        hour_key,
        hour_path,
        hidx_path,
    ];
    let mut payload = Vec::new();
    payload.push(CIDX_RECOVERY_HINT_VERSION);
    payload.push(state_byte);
    payload.extend_from_slice(&generation.to_be_bytes());
    payload.extend_from_slice(&now_ms().to_be_bytes());

    for value in strings {
        let len = u16::try_from(value.as_bytes().len())
            .map_err(|_| "cidx_recovery_hint_string_too_large".to_string())?;
        payload.extend_from_slice(&len.to_be_bytes());
    }
    for value in strings {
        payload.extend_from_slice(value.as_bytes());
    }

    let payload_len = u32::try_from(payload.len())
        .map_err(|_| "cidx_recovery_hint_payload_too_large".to_string())?;
    let mut frame = Vec::with_capacity(payload.len().saturating_add(4));
    frame.extend_from_slice(&payload_len.to_be_bytes());
    frame.extend_from_slice(&payload);

    {
        let mut keys = CIDX_RECOVERY_HINT_KEYS.lock().unwrap();
        if !keys.insert(dedup_key.clone()) {
            return Ok(None);
        }
    }

    Ok(Some(CidxRecoveryHintFrame {
        volume_root: volume_root.to_string(),
        dedup_key,
        frame,
    }))
}

fn write_cidx_recovery_hint_batch(frames: Vec<CidxRecoveryHintFrame>) -> Result<u64, String> {
    if frames.is_empty() {
        return Ok(0);
    }

    let mut frames_by_volume_root: HashMap<String, Vec<CidxRecoveryHintFrame>> = HashMap::new();
    for frame in frames {
        frames_by_volume_root
            .entry(frame.volume_root.clone())
            .or_default()
            .push(frame);
    }
    let dedup_keys = frames_by_volume_root
        .values()
        .flat_map(|frames| frames.iter().map(|frame| frame.dedup_key.clone()))
        .collect::<Vec<_>>();

    let mut written = 0_u64;
    for (volume_root, frames) in frames_by_volume_root {
        if let Err(reason) = write_cidx_recovery_hint_frames(&volume_root, &frames) {
            remove_cidx_recovery_hint_dedup_keys(dedup_keys.iter());
            return Err(reason);
        }
        written = written.saturating_add(frames.len() as u64);
    }

    Ok(written)
}

fn remove_cidx_recovery_hint_dedup_keys<'a>(keys: impl Iterator<Item = &'a String>) {
    let mut dedup_keys = CIDX_RECOVERY_HINT_KEYS.lock().unwrap();
    for key in keys {
        dedup_keys.remove(key);
    }
}

fn write_cidx_recovery_hint_frames(
    volume_root: &str,
    frames: &[CidxRecoveryHintFrame],
) -> Result<(), String> {
    if frames.is_empty() {
        return Ok(());
    }

    let volume_lock = CIDX_RECOVERY_HINT_VOLUME_LOCKS.lock_for(&volume_root.to_string());
    let _volume_guard = volume_lock.lock().unwrap();
    let path = {
        let mut active_paths = CIDX_RECOVERY_HINT_ACTIVE_PATHS.lock().unwrap();
        active_paths
            .entry(volume_root.to_string())
            .or_insert_with(|| new_cidx_recovery_hint_path(volume_root))
            .clone()
    };

    let dir = Path::new(volume_root).join(CIDX_RECOVERY_HINT_DIR);
    let body_len = frames
        .iter()
        .fold(0_usize, |acc, frame| acc.saturating_add(frame.frame.len()));
    let mut body = Vec::with_capacity(body_len);
    for frame in frames {
        body.extend_from_slice(&frame.frame);
    }
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexWrite,
        volume_root,
        body_len,
        std::ptr::null(),
    );
    let mut file = open_cidx_recovery_hint_append_file(&path, &dir)?;
    file.write_all(&body)
        .map_err(|error| format!("cidx_recovery_hint_write_failed:{error}"))?;

    Ok(())
}

fn open_cidx_recovery_hint_append_file(path: &Path, dir: &Path) -> Result<fs::File, String> {
    match fs::OpenOptions::new().create(true).append(true).open(path) {
        Ok(file) => Ok(file),
        Err(error) if error.kind() == ErrorKind::NotFound => {
            fs::create_dir_all(dir)
                .map_err(|error| format!("cidx_recovery_hint_mkdir_failed:{error}"))?;
            fs::OpenOptions::new()
                .create(true)
                .append(true)
                .open(path)
                .map_err(|error| format!("cidx_recovery_hint_open_failed:{error}"))
        }
        Err(error) => Err(format!("cidx_recovery_hint_open_failed:{error}")),
    }
}

fn new_cidx_recovery_hint_path(volume_root: &str) -> PathBuf {
    let counter = CIDX_RECOVERY_HINT_COUNTER.fetch_add(1, Ordering::Relaxed);
    Path::new(volume_root)
        .join(CIDX_RECOVERY_HINT_DIR)
        .join(format!("cidx-hint-{}-{}.log", now_ms(), counter))
}

fn hint_file_has_bytes(path: &Path) -> bool {
    match fs::metadata(path) {
        Ok(metadata) => metadata.len() > 0,
        Err(_) => false,
    }
}

fn summary_retention_indexable(summary: &HourSummary) -> bool {
    summary.count > 0
}

fn update_camera_retention_index(camera_state: &mut ActualCameraState, hour_key: &str) {
    if camera_state.deleted_hours.contains(hour_key) {
        camera_state.retention_hour_keys.remove(hour_key);
        return;
    }

    if camera_state
        .hours
        .get(hour_key)
        .is_some_and(summary_retention_indexable)
    {
        camera_state
            .retention_hour_keys
            .insert(hour_key.to_string());
    } else {
        camera_state.retention_hour_keys.remove(hour_key);
    }
}

fn rebuild_camera_retention_index(camera_state: &mut ActualCameraState) {
    camera_state.retention_hour_keys = camera_state
        .hours
        .iter()
        .filter(|(hour_key, summary)| {
            summary_retention_indexable(summary) && !camera_state.deleted_hours.contains(*hour_key)
        })
        .map(|(hour_key, _summary)| hour_key.clone())
        .collect();
}

fn rebuild_hours_by_camera_index_for_camera(camera_key: &CameraKey) {
    let hour_keys = HIDX_STATE
        .hours
        .read()
        .unwrap()
        .keys()
        .filter(|key| key.volume_id == camera_key.volume_id && key.camera == camera_key.camera)
        .map(|key| key.hour_key.clone())
        .collect::<BTreeSet<_>>();

    let mut index = HIDX_STATE.hours_by_camera.write().unwrap();
    if hour_keys.is_empty() {
        index.remove(camera_key);
    } else {
        index.insert(camera_key.clone(), hour_keys);
    }
}

fn reconcile_retention_plan_candidate_indexes(camera_key: &CameraKey) {
    if let Some(entry) = CIDX_STATE.entry(camera_key) {
        rebuild_camera_retention_index(&mut entry.lock().unwrap());
    }
    rebuild_hours_by_camera_index_for_camera(camera_key);
}

fn remove_cidx_actual_and_mirror(key: &CameraKey) {
    CIDX_STATE.remove(key);
}

fn hidx_disk_mirror_from_hour(
    hour: &ActualHourState,
    now: i64,
    ttl_ms: i64,
) -> Option<HidxDiskMirrorState> {
    let header = hour.disk_header.clone()?;
    let segments = Arc::new(hidx_disk_mirror_segments_from_hour(hour));
    let bytes = hidx_disk_mirror_segments_bytes(&segments);

    Some(HidxDiskMirrorState {
        volume_id: hour.volume_id.clone(),
        camera: hour.camera.clone(),
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        hidx_path: hour.hidx_path.clone(),
        generation: hour.disk_generation,
        header,
        segments,
        bytes,
        loaded_at_ms: now,
        updated_ms: now,
        expires_at_ms: hidx_mirror_expires_at(now, ttl_ms, hour.is_head, hour.expires_at_ms),
        is_head: hour.is_head,
    })
}

fn hidx_disk_mirror_from_prefix_job(
    job: &HidxMaterializeJob,
    header: HidxHeader,
    now: i64,
    ttl_ms: i64,
) -> HidxDiskMirrorState {
    let segments = job
        .disk_segments
        .iter()
        .map(|segment| (segment.segment_id.clone(), segment.clone()))
        .collect::<HashMap<_, _>>();
    let segments = Arc::new(segments);
    let bytes = hidx_disk_mirror_segments_bytes(&segments);

    HidxDiskMirrorState {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
        hour_key: job.hour_key.clone(),
        hour_path: job.hour_path.clone(),
        hidx_path: job.hidx_path.clone(),
        generation: header.generation,
        header,
        segments,
        bytes,
        loaded_at_ms: now,
        updated_ms: now,
        expires_at_ms: hidx_mirror_expires_at(now, ttl_ms, job.is_head, job.expires_at_ms),
        is_head: job.is_head,
    }
}

fn hidx_disk_mirror_from_full_job(
    job: &HidxFullMaterializeJob,
    header: HidxHeader,
    now: i64,
    ttl_ms: i64,
) -> HidxDiskMirrorState {
    let segments = job
        .segments
        .iter()
        .map(|segment| {
            (
                segment.segment_id.clone(),
                HidxDiskMirrorSegment {
                    segment_id: segment.segment_id.clone(),
                    path: segment.path.clone(),
                    unix_ms: segment.unix_ms,
                    duration_ms: segment.duration_ms,
                    bytes: segment.bytes,
                    hidx_seq: segment.seq,
                },
            )
        })
        .collect::<HashMap<_, _>>();
    let segments = Arc::new(segments);
    let bytes = hidx_disk_mirror_segments_bytes(&segments);

    HidxDiskMirrorState {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
        hour_key: job.hour_key.clone(),
        hour_path: job.hour_path.clone(),
        hidx_path: job.hidx_path.clone(),
        generation: header.generation,
        header,
        segments,
        bytes,
        loaded_at_ms: now,
        updated_ms: now,
        expires_at_ms: hidx_mirror_expires_at(now, ttl_ms, job.is_head, job.expires_at_ms),
        is_head: job.is_head,
    }
}

fn hidx_disk_mirror_from_append_job(
    job: &HidxAppendMaterializeJob,
    header: HidxHeader,
    now: i64,
    ttl_ms: i64,
) -> HidxDiskMirrorState {
    let segments = job
        .disk_segments
        .iter()
        .map(|segment| (segment.segment_id.clone(), segment.clone()))
        .collect::<HashMap<_, _>>();
    let segments = Arc::new(segments);
    let bytes = hidx_disk_mirror_segments_bytes(&segments);

    HidxDiskMirrorState {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
        hour_key: job.hour_key.clone(),
        hour_path: job.hour_path.clone(),
        hidx_path: job.hidx_path.clone(),
        generation: header.generation,
        header,
        segments,
        bytes,
        loaded_at_ms: now,
        updated_ms: now,
        expires_at_ms: hidx_mirror_expires_at(now, ttl_ms, job.is_head, job.expires_at_ms),
        is_head: job.is_head,
    }
}

fn ensure_hidx_disk_mirror_baseline(hour: &mut ActualHourState, now: i64) {
    if hour.disk_mirror.is_some() {
        return;
    }

    if hour.disk_synced && hour.disk_generation > 0 {
        hour.disk_mirror = hidx_disk_mirror_from_hour(hour, now, TTL_INFINITY_MS);
    }
}

fn cidx_disk_mirror_from_camera(
    camera: &ActualCameraState,
    now: i64,
    ttl_ms: i64,
) -> Option<CidxDiskMirrorState> {
    let header = camera.disk_header.clone()?;
    let hours = camera.hours.clone();
    let bytes = hours
        .values()
        .fold(0_u64, |acc, summary| acc.saturating_add(summary.bytes));

    Some(CidxDiskMirrorState {
        volume_id: camera.volume_id.clone(),
        camera: camera.camera.clone(),
        generation: camera.disk_generation,
        header,
        hours,
        bytes,
        materialized_at_ms: camera.last_materialized_at_ms.max(now),
        expires_at_ms: expires_at(now, ttl_ms),
    })
}

fn cidx_empty_disk_mirror_from_camera(
    camera: &ActualCameraState,
    now: i64,
    ttl_ms: i64,
) -> CidxDiskMirrorState {
    CidxDiskMirrorState {
        volume_id: camera.volume_id.clone(),
        camera: camera.camera.clone(),
        generation: 0,
        header: cidx_empty_header(),
        hours: Arc::new(HashMap::new()),
        bytes: 0,
        materialized_at_ms: now,
        expires_at_ms: expires_at(now, ttl_ms),
    }
}

fn cidx_disk_mirror_from_materialized_job(
    job: &CidxMaterializeJob,
    header: CidxHeader,
    previous_mirror: Option<CidxDiskMirrorState>,
    now: i64,
    ttl_ms: i64,
) -> CidxDiskMirrorState {
    // Reuse the previous mirror's Arc instead of deep-copying every hour. In the steady state
    // the previous mirror was produced by an earlier ack and we hold the only reference
    // (refcount 1), so `make_mut` mutates in place and applying the delta is O(changed hours),
    // not O(all hours in the camera's retention). It copies-on-write only when the Arc is still
    // shared (e.g. a fresh commit-built mirror that shares the camera's map), which preserves
    // the invariant that this new snapshot must not mutate the previous/camera map.
    let mut hours: Arc<HashMap<String, HourSummary>> = previous_mirror
        .map(|mirror| mirror.hours)
        .unwrap_or_default();
    {
        let hours_mut = Arc::make_mut(&mut hours);
        for hour_key in &job.deleted_hour_keys {
            hours_mut.remove(hour_key);
        }
        for update in &job.updates {
            hours_mut.insert(
                update.0.clone(),
                cidx_mirror_summary_from_update(update, now),
            );
        }
    }

    let bytes = hours
        .values()
        .fold(0_u64, |acc, summary| acc.saturating_add(summary.bytes));

    CidxDiskMirrorState {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
        generation: header.generation,
        header,
        hours,
        bytes,
        materialized_at_ms: now,
        expires_at_ms: expires_at(now, ttl_ms),
    }
}

fn cidx_mirror_summary_from_update(update: &CidxNativeUpdate, now: i64) -> HourSummary {
    let (
        generation,
        from_unix_ms,
        to_unix_ms,
        _latest_segment_unix_ms,
        segment_count,
        bytes,
        _retention_pending,
        ranges,
    ) = &update.1;

    HourSummary {
        hour_key: update.0.clone(),
        hour_path: String::new(),
        layout: HIDX_LAYOUT_ARCHIVE_FMP4,
        durable_indexed: true,
        generation: *generation,
        hidx_source_generation: *generation,
        hidx_materialized_generation: *generation,
        hidx_status: HidxMaterializationStatus::Materialized,
        updated_ms: now,
        count: *segment_count as u64,
        from_unix_ms: nullable_i64(*from_unix_ms),
        to_unix_ms: nullable_i64(*to_unix_ms),
        bytes: *bytes,
        ranges: ranges
            .iter()
            .map(|(from, duration)| RangeRecord {
                from: *from as i64,
                duration: *duration as i64,
            })
            .collect(),
        expires_at_ms: expires_at(now, TTL_INFINITY_MS),
    }
}

fn ensure_cidx_disk_mirror_baseline(camera: &mut ActualCameraState, now: i64) {
    if camera.disk_mirror.is_some() {
        return;
    }

    let mirror = if camera.disk_synced && camera.disk_generation > 0 {
        cidx_disk_mirror_from_camera(camera, now, TTL_INFINITY_MS)
    } else if camera.disk_synced && matches!(camera.disk_baseline, DiskBaselineState::KnownMissing)
    {
        Some(cidx_empty_disk_mirror_from_camera(
            camera,
            now,
            TTL_INFINITY_MS,
        ))
    } else {
        None
    };

    if let Some(mirror) = mirror {
        camera.disk_mirror = Some(mirror);
    }
}

fn needs_cidx_disk_baseline(camera_state: &ActualCameraState) -> bool {
    matches!(
        camera_state.disk_baseline,
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
    ) || (camera_state.dirty_cidx
        && !camera_state.disk_synced
        && camera_state.disk_mirror.is_none())
}

fn cidx_needs_disk_read(camera_state: Option<&ActualCameraState>) -> bool {
    match camera_state {
        Some(camera_state) => matches!(
            camera_state.disk_baseline,
            DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
        ),
        None => true,
    }
}

fn hidx_needs_disk_read(hour: Option<&ActualHourState>) -> bool {
    match hour {
        Some(hour) => matches!(
            hour.disk_baseline,
            DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
        ),
        None => true,
    }
}

fn hidx_can_assign_seq(hour: &ActualHourState) -> bool {
    match hour.disk_baseline {
        DiskBaselineState::KnownMissing => true,
        DiskBaselineState::Present => hour.disk_header.is_some(),
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed => false,
    }
}

fn hidx_next_seq_for_hour(hour: &ActualHourState) -> u64 {
    let disk_next = match hour.disk_baseline {
        DiskBaselineState::KnownMissing => 2,
        DiskBaselineState::Present => hour
            .disk_header
            .as_ref()
            .map(|header| header.record_count.saturating_add(1))
            .unwrap_or(0),
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed => 0,
    };
    let actual_next = hour
        .segments
        .values()
        .map(|segment| segment.hidx_seq)
        .max()
        .unwrap_or(1)
        .saturating_add(1);

    disk_next.max(actual_next).max(2)
}

fn hidx_seq_for_committed_segment(
    hour: &ActualHourState,
    segment_id: &str,
    durable_indexed: bool,
) -> u64 {
    if !durable_indexed {
        return 0;
    }
    if let Some(seq) = hour
        .segments
        .get(segment_id)
        .map(|segment| segment.hidx_seq)
        .filter(|seq| *seq > 0)
    {
        return seq;
    }
    if !hidx_can_assign_seq(hour) {
        return 0;
    }

    hidx_next_seq_for_hour(hour)
}

fn assign_missing_hidx_seq(hour: &mut ActualHourState, now: i64) -> bool {
    if !hidx_can_assign_seq(hour) {
        return false;
    }

    let mut missing = hour
        .segments
        .iter()
        .filter_map(|(segment_id, segment)| {
            if segment.durable_indexed
                && segment.status == SegmentStatus::Present
                && segment.hidx_seq == 0
            {
                Some((segment.unix_ms, segment_id.clone()))
            } else {
                None
            }
        })
        .collect::<Vec<_>>();
    if missing.is_empty() {
        return false;
    }

    missing.sort();
    let mut next_seq = hidx_next_seq_for_hour(hour);
    for (_unix_ms, segment_id) in missing {
        if let Some(segment) = Arc::make_mut(&mut hour.segments).get_mut(&segment_id) {
            if segment.hidx_seq == 0 {
                segment.hidx_seq = next_seq;
                segment.updated_ms = now;
                next_seq = next_seq.saturating_add(1);
            }
        }
    }
    if hour.dirty_hidx {
        hour.disk_synced = false;
    }
    hour.updated_ms = now;
    true
}

fn mark_hour_hidx_dirty(hour: &mut ActualHourState) {
    hour.dirty_hidx = true;
    hour.disk_synced = false;
    if hour.hidx_syncing {
        hour.hidx_updated_while_sync = true;
    }
}

fn writer_id_from_cidx_path(cidx_path: &str) -> String {
    let Some(filename) = Path::new(cidx_path)
        .file_name()
        .and_then(|name| name.to_str())
    else {
        return String::new();
    };
    if filename == ".camera_index.cidx" {
        return String::new();
    }
    filename
        .strip_prefix(".camera_index.")
        .and_then(|tail| tail.strip_suffix(".cidx"))
        .unwrap_or("")
        .to_string()
}

fn remember_camera_cidx_identity(
    camera_state: &mut ActualCameraState,
    cidx_path: &str,
    writer_id: &str,
) {
    if !cidx_path.is_empty() {
        camera_state.cidx_path = cidx_path.to_string();
    }
    if !writer_id.is_empty() {
        camera_state.writer_id = writer_id.to_string();
    } else if camera_state.writer_id.is_empty() && !camera_state.cidx_path.is_empty() {
        camera_state.writer_id = writer_id_from_cidx_path(&camera_state.cidx_path);
    }
}

fn remember_camera_cidx_identity_for_key(
    key: &CameraKey,
    volume_id: &str,
    camera: &str,
    volume_root: &str,
    cidx_path: &str,
    writer_id: &str,
    now_ms: i64,
    cidx_actual_ttl_ms: i64,
) {
    if cidx_path.is_empty() && writer_id.is_empty() {
        return;
    }

    CIDX_STATE.with_entry_mut(
        key,
        || {
            new_actual_camera_state(
                volume_id.to_string(),
                camera.to_string(),
                volume_root.to_string(),
                now_ms,
                cidx_actual_ttl_ms,
            )
        },
        |camera_state| {
            remember_camera_cidx_identity(camera_state, cidx_path, writer_id);
        },
    );
}

fn new_actual_hour_state(
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    layout: u16,
    generation: u64,
    loaded_from: String,
    is_head: bool,
    updated_ms: i64,
) -> ActualHourState {
    ActualHourState {
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        layout,
        segments: Arc::new(HashMap::new()),
        generation,
        dirty_hidx: false,
        disk_generation: 0,
        disk_header: None,
        disk_synced: false,
        hidx_syncing: false,
        hidx_syncing_since_ms: 0,
        hidx_disk_contested: false,
        hidx_updated_while_sync: false,
        disk_baseline: DiskBaselineState::Unknown,
        last_materialized_at_ms: 0,
        loaded_from,
        expires_at_ms: 0,
        is_head,
        deleted: false,
        updated_ms,
        evicted: false,
        disk_mirror: None,
        summary_cache: None,
    }
}

fn new_actual_camera_state(
    volume_id: String,
    camera: String,
    volume_root: String,
    updated_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> ActualCameraState {
    ActualCameraState {
        volume_id,
        camera,
        volume_root: volume_root.clone(),
        writer_id: String::new(),
        cidx_path: String::new(),
        generation: 0,
        dirty_cidx: false,
        updated_while_materializing: false,
        materializing: false,
        materializing_since_ms: 0,
        cidx_disk_contested: false,
        evicted: false,
        disk_generation: 0,
        disk_header: None,
        disk_synced: false,
        disk_baseline: DiskBaselineState::Unknown,
        last_materialized_at_ms: 0,
        updated_ms,
        expires_at_ms: expires_at(updated_ms, cidx_actual_ttl_ms),
        hours: Arc::new(HashMap::new()),
        retention_hour_keys: BTreeSet::new(),
        deleted_hours: HashSet::new(),
        disk_mirror: None,
    }
}

fn put_camera_summary_into(
    camera_state: &mut ActualCameraState,
    volume_root: String,
    mut summary: HourSummary,
    now_ms: i64,
    cidx_actual_ttl_ms: i64,
) {
    // Staleness guard: compute-then-put flows (mark_delete_done, the HIDX cold-load
    // reconcile) build the summary under the hour's entry lock but apply it here later,
    // unordered against a concurrent commit of the same hour. hidx_source_generation is the
    // hour's monotonic generation at compute time — never let an older projection of the
    // hour overwrite a newer one (the global mutex used to force this ordering).
    if summary.hidx_source_generation > 0 {
        if let Some(existing) = camera_state.hours.get(&summary.hour_key) {
            if existing.hidx_source_generation > summary.hidx_source_generation {
                return;
            }
        }
    }
    let camera_generation = next_generation();
    let summary_hour_key = summary.hour_key.clone();
    let durable_indexed = summary.durable_indexed;
    if durable_indexed {
        // Capture the disk mirror from the pre-mutation state (first divergence after a
        // clean sync): what is in memory right now is exactly what the last materialization
        // left on disk, and sharing the Arcs makes this capture O(1).
        ensure_cidx_disk_mirror_baseline(camera_state, now_ms);
    }
    if summary.count > 0 && cidx_actual_ttl_ms != TTL_PRESERVE_MS {
        summary.expires_at_ms = expires_at(now_ms, cidx_actual_ttl_ms);
    }

    summary.generation = camera_generation;
    summary.updated_ms = now_ms;
    camera_state.volume_root = volume_root;
    camera_state.generation = camera_generation;
    if durable_indexed {
        mark_camera_cidx_mutated(camera_state, now_ms);
    } else if !camera_state.dirty_cidx {
        camera_state.disk_synced = true;
    }
    camera_state.updated_ms = now_ms;
    if cidx_actual_ttl_ms != TTL_PRESERVE_MS {
        camera_state.expires_at_ms = expires_at(now_ms, cidx_actual_ttl_ms);
    }

    if summary.count == 0 {
        camera_state.deleted_hours.insert(summary_hour_key.clone());
    } else {
        camera_state.deleted_hours.remove(&summary_hour_key);
    }

    Arc::make_mut(&mut camera_state.hours).insert(summary_hour_key.clone(), summary);
    update_camera_retention_index(camera_state, &summary_hour_key);
}

pub fn segment_committed(
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    writer_id: String,
    cidx_path: String,
    hour_path: String,
    hidx_path: String,
    segment_id: String,
    path: String,
    unix_ms: i64,
    duration_ms: i64,
    bytes: u64,
    duration_exact: bool,
    duration_from_wall_clock: bool,
    layout: String,
    init_byterange_offset: i64,
    init_byterange_length: i64,
    segment_byterange_offset: i64,
    segment_byterange_length: i64,
    base_decode_time: i64,
    fragment_count: u64,
    init_signature: String,
    loaded_from: String,
    _materialized_hidx_generation: u64,
    _materialized_hidx_header: Option<HidxHeader>,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    _materialized_summary_count: u64,
    _materialized_summary_from_unix_ms: i64,
    _materialized_summary_to_unix_ms: i64,
    _materialized_summary_bytes: u64,
    _materialized_summary_ranges: Vec<(i64, i64)>,
    durable_indexed: bool,
    payload_ref: String,
    payload_bytes: u64,
) {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() || segment_id.is_empty() {
        return;
    }

    // Publish the live CIDX Actual TTL so the HIDX materializer's deferred baseline cold-load
    // reconciles the CIDX summary with the correct TTL (see MATERIALIZER_CIDX_ACTUAL_TTL_MS).
    MATERIALIZER_CIDX_ACTUAL_TTL_MS.store(cidx_actual_ttl_ms, Ordering::Relaxed);

    let now_ms = now_ms();
    let is_head = is_head_loaded_from(&loaded_from);
    let layout = hidx_layout_code_from_str(&layout);
    let init_byterange = hidx_byterange_from_parts(init_byterange_offset, init_byterange_length);
    let segment_byterange =
        hidx_byterange_from_parts(segment_byterange_offset, segment_byterange_length);
    let base_decode_time = hidx_optional_u64(base_decode_time);
    let fragment_count = hidx_optional_u32(fragment_count);
    let init_signature = if init_signature.is_empty() {
        None
    } else {
        Some(init_signature)
    };
    let hidx_expires_at_ms = hidx_actual_expires_at(&hour_key, now_ms, hidx_actual_ttl_ms, is_head);
    let payload_ref = if payload_ref.is_empty() {
        None
    } else {
        Some(payload_ref)
    };
    let generation = next_generation();
    let hour_key_struct = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _cidx_guard = cidx_lock.lock().unwrap();
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&hour_key_struct);
    let _hidx_guard = hidx_lock.lock().unwrap();

    // NOTE: neither the HIDX nor the CIDX on-disk baseline is read here. Reading either inline
    // could block a scheduler on fs::read on the hot commit path. Instead the segment is
    // recorded into Actual with an Unknown baseline (HIDX seq stays 0 = "pending"), and the
    // respective materializer cold-loads + reconciles the baseline off the BEAM schedulers
    // before it diffs the hour/camera (see hidx_materialize_pending / cidx_materialize_pending
    // and hidx_hour_ready_for_materialization / cidx_camera_ready_for_materialization).

    // The hour is updated IN PLACE under its own entry lock: no detach, no window where
    // map scans see the hour missing, and no other hour's commit waits on it. The summary
    // for the CIDX rollup is computed inside and handed over AFTER the hour lock is
    // released (one-entry-lock discipline).
    let summary = HIDX_STATE.with_entry_mut(
        &hour_key_struct,
        || {
            new_actual_hour_state(
                volume_id.clone(),
                camera.clone(),
                hour_key.clone(),
                volume_root.clone(),
                hour_path.clone(),
                hidx_path.clone(),
                layout,
                generation,
                loaded_from.clone(),
                is_head,
                now_ms,
            )
        },
        |hour| {
            if durable_indexed {
                // Pre-mutation capture: what is in memory right now is what the last
                // materialization left on disk (first divergence after a clean sync).
                ensure_hidx_disk_mirror_baseline(hour, now_ms);
            }
            hour.volume_root = volume_root.clone();
            hour.hour_path = hour_path.clone();
            hour.hidx_path = hidx_path.clone();
            hour.layout = hidx_merge_layout(hour.layout, layout);
            hour.loaded_from = loaded_from.clone();
            hour.is_head = hour.is_head || is_head;
            hour.deleted = false;
            hour.generation = generation;
            hour.updated_ms = now_ms;
            hour.expires_at_ms = if hour.is_head {
                hidx_actual_expires_at(&hour.hour_key, now_ms, hidx_actual_ttl_ms, true)
            } else {
                hidx_expires_at_ms
            };
            assign_missing_hidx_seq(hour, now_ms);
            let hidx_seq = hidx_seq_for_committed_segment(hour, &segment_id, durable_indexed);
            let commit_segment_id = segment_id.clone();
            let replaced_existing = Arc::make_mut(&mut hour.segments)
                .insert(
                    segment_id.clone(),
                    SegmentRecord {
                        segment_id: segment_id.clone(),
                        path: path.clone(),
                        unix_ms,
                        has_duration: duration_ms > 0,
                        duration_ms,
                        duration_exact,
                        duration_from_wall_clock,
                        bytes,
                        layout,
                        init_byterange: init_byterange.clone(),
                        segment_byterange: segment_byterange.clone(),
                        base_decode_time,
                        fragment_count,
                        init_signature: init_signature.clone(),
                        durable_indexed,
                        payload_ref: payload_ref.clone(),
                        payload_bytes,
                        hidx_seq,
                        status: SegmentStatus::Present,
                        delete_task_id: None,
                        updated_ms: now_ms,
                    },
                )
                .is_some();
            apply_commit_to_summary_cache(
                hour,
                &commit_segment_id,
                unix_ms,
                bytes,
                duration_ms,
                durable_indexed,
                replaced_existing,
            );
            if durable_indexed {
                mark_hour_hidx_dirty(hour);
            } else {
                hour.disk_synced = !hour.dirty_hidx;
            }

            hour_summary_cached(hour)
        },
    );
    HIDX_STATE.index(&hour_key_struct);
    // The camera is updated IN PLACE under its own entry lock (with_entry_mut: retries past
    // eviction tombstones so the rollup always lands in a map-owned entry): no detach, no
    // window where map scans see the camera missing, and no other camera's commit waits on it.
    CIDX_STATE.with_entry_mut(
        &camera_key,
        || {
            new_actual_camera_state(
                volume_id.clone(),
                camera.clone(),
                volume_root.clone(),
                now_ms,
                cidx_actual_ttl_ms,
            )
        },
        |camera_state| {
            camera_state.volume_root = volume_root.clone();
            remember_camera_cidx_identity(camera_state, &cidx_path, &writer_id);
            put_camera_summary_into(
                camera_state,
                volume_root.clone(),
                summary,
                now_ms,
                cidx_actual_ttl_ms,
            );
        },
    );

    {
        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.committed_segments = counters.committed_segments.saturating_add(1);
    }
    // Unconditional: the enqueue helpers are ready-gated no-ops for clean entries, and a
    // NON-durable commit still bumps updated_ms — which orphans the pending queue event of
    // an already-dirty entry unless a fresh event replaces it (queue-only selection has no
    // fallback scan).
    enqueue_hidx_materialization_for_key(&hour_key_struct);
    enqueue_cidx_materialization_for_key(&camera_key);
}

pub fn queue_stale_live_buffer_disk_deletes(
    volume_id: String,
    camera: String,
    limit: usize,
) -> Vec<LiveBufferDeleteTask> {
    if limit == 0
        || volume_id.is_empty()
        || camera.is_empty()
        || !disk_live_buffer_volume_id(&volume_id)
    {
        return Vec::new();
    }

    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };

    let scan_camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let mut candidates = {
        // Walk only this camera's hours via hours_by_camera (O(camera's hours), not
        // O(domain)), locking each hour entry one at a time; the candidate list is fully
        // sorted below, so order is unaffected.
        let hour_keys = HIDX_STATE.camera_hour_keys(&scan_camera_key);
        let mut candidates = hour_keys
            .into_iter()
            .filter_map(|hour_key| {
                let key = HourKey {
                    volume_id: volume_id.clone(),
                    camera: camera.clone(),
                    hour_key,
                };
                HIDX_STATE.entry(&key).map(|entry| (key, entry))
            })
            .flat_map(|(key, entry)| {
                let hour = entry.lock().unwrap();
                hour.segments
                    .values()
                    .filter_map(|segment| {
                        if segment.status == SegmentStatus::Present
                            && !segment.durable_indexed
                            && !segment.path.is_empty()
                        {
                            Some(LiveBufferDeleteCandidate {
                                key: key.clone(),
                                segment_id: segment.segment_id.clone(),
                                path: segment.path.clone(),
                                unix_ms: segment.unix_ms,
                            })
                        } else {
                            None
                        }
                    })
                    .collect::<Vec<_>>()
            })
            .collect::<Vec<_>>();
        candidates.sort_by(|left, right| {
            (left.unix_ms, &left.key.hour_key, &left.segment_id).cmp(&(
                right.unix_ms,
                &right.key.hour_key,
                &right.segment_id,
            ))
        });
        candidates
    };

    if candidates.len() <= limit {
        return Vec::new();
    }

    let stale_count = candidates.len().saturating_sub(limit);
    candidates.truncate(stale_count);
    let hour_keys = candidates
        .iter()
        .map(|candidate| candidate.key.clone())
        .collect::<Vec<_>>();

    with_actual_ownership(vec![camera_key], hour_keys, || {
        let now = now_ms();
        let mut changed = Vec::new();
        let mut tasks = Vec::new();
        let mut duplicate = 0_u64;
        let mut missing = 0_u64;
        for candidate in candidates {
            let summary = HIDX_STATE.with_existing_entry_mut(&candidate.key, |hour| {
                match Arc::make_mut(&mut hour.segments).get_mut(&candidate.segment_id) {
                    Some(segment)
                        if segment.status == SegmentStatus::Present
                            && !segment.durable_indexed
                            && segment.path == candidate.path =>
                    {
                        let delete_task_id = candidate.path.clone();
                        segment.status = SegmentStatus::DeleteQueued;
                        segment.delete_task_id = Some(delete_task_id.clone());
                        segment.updated_ms = now;
                        hour.generation = next_generation();
                        hour.updated_ms = now;
                        hour.summary_cache = None;

                        tasks.push(LiveBufferDeleteTask {
                            volume_id: candidate.key.volume_id.clone(),
                            camera: candidate.key.camera.clone(),
                            hour_key: candidate.key.hour_key.clone(),
                            segment_id: candidate.segment_id,
                            path: candidate.path,
                            delete_task_id,
                        });

                        Some((
                            candidate.key.volume_id.clone(),
                            candidate.key.camera.clone(),
                            hour.volume_root.clone(),
                            hour_summary(hour),
                        ))
                    }
                    Some(_segment) => {
                        duplicate = duplicate.saturating_add(1);
                        None
                    }
                    None => {
                        missing = missing.saturating_add(1);
                        None
                    }
                }
            });
            let summary = match summary {
                Some(summary) => summary,
                None => {
                    missing = missing.saturating_add(1);
                    None
                }
            };

            if let Some(summary) = summary {
                changed.push(summary);
            }
        }

        for (volume_id, camera, volume_root, summary) in changed {
            put_camera_summary(
                volume_id,
                camera,
                volume_root,
                summary,
                now,
                TTL_PRESERVE_MS,
            );
        }

        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.delete_queued_segments = counters
            .delete_queued_segments
            .saturating_add(tasks.len() as u64);
        counters.duplicate_delete_skips = counters.duplicate_delete_skips.saturating_add(duplicate);
        counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(missing);
        tasks
    })
}

pub fn hidx_hour_snapshot_term<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    writer_id: String,
    cidx_path: String,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    hidx_absent_as_deleted: bool,
) -> NifResult<Term<'a>> {
    let snapshot = hidx_hour_snapshot(
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        writer_id,
        cidx_path,
        hidx_actual_ttl_ms,
        hidx_disk_mirror_ttl_ms,
        cidx_actual_ttl_ms,
        hidx_absent_as_deleted,
    );
    snapshot_term(env, snapshot)
}

pub fn retention_candidates(
    volume_id: String,
    camera: String,
    cutoff_ms: i64,
    limit: u64,
) -> Vec<RetentionCandidate> {
    let scan_camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    HIDX_COUNTERS
        .materializer_reads
        .fetch_add(1, Ordering::Relaxed);
    let mut candidates = Vec::new();
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    // Walk only this camera's hours via the maintained hours_by_camera index —
    // O(camera's hours), one entry lock at a time. BTreeSet order also makes the limit
    // cut deterministic (oldest hour first) instead of HashMap-random.
    let hour_keys = HIDX_STATE.camera_hour_keys(&scan_camera_key);
    for hour_key in hour_keys {
        let key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key,
        };
        if let Some(entry) = HIDX_STATE.entry(&key) {
            let hour = entry.lock().unwrap();
            append_retention_candidates(&key, &hour, cutoff_ms, max, &mut candidates);
            if candidates.len() >= max {
                return candidates;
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
    let key = HourKey {
        volume_id,
        camera,
        hour_key,
    };
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();
    HIDX_COUNTERS
        .materializer_reads
        .fetch_add(1, Ordering::Relaxed);
    let Some(entry) = HIDX_STATE.entry(&key) else {
        return Vec::new();
    };
    let hour = entry.lock().unwrap();
    let max = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };
    let mut candidates = Vec::new();
    append_retention_candidates(&key, &hour, cutoff_ms, max, &mut candidates);
    candidates
}

pub fn retention_plan(
    requests: Vec<RetentionPlanRequestTerm>,
    ttl_config: ActualIndexTtlConfig,
) -> Vec<RetentionPlanTask> {
    let now = now_ms();
    let mut planned = Vec::new();

    for request in requests {
        if request.volume_id.is_empty() || request.camera.is_empty() {
            continue;
        }

        let camera_key = CameraKey {
            volume_id: request.volume_id.clone(),
            camera: request.camera.clone(),
        };
        let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&camera_key);
        let _cidx_guard = cidx_lock.lock().unwrap();
        ensure_cidx_camera_loaded_for_plan(&request, ttl_config, now);
        let max = if request.limit == 0 {
            usize::MAX
        } else {
            request.limit as usize
        };
        let candidate_limit = retention_plan_candidate_scan_limit(&request, max);
        let candidate_hours = retention_plan_candidate_hours(&request, now, candidate_limit);
        let protected_ranges =
            retention_plan_event_ranges(&request, &candidate_hours, ttl_config, now);
        let mut used = 0_usize;

        for candidate_hour in candidate_hours {
            if used >= max {
                break;
            }

            let ranges = protected_ranges
                .get(&candidate_hour.hour_key)
                .cloned()
                .unwrap_or_default();

            if candidate_hour.fully_expired
                && ranges.is_empty()
                && !active_path_under_any(&request.active_paths, &candidate_hour.hour_path)
                && candidate_hour.dir_delete_allowed
            {
                planned.push(retention_plan_dir_task(&request, &candidate_hour));
                used = used.saturating_add(1);
                continue;
            }

            let Some(hour) = ensure_hidx_hour_loaded_for_plan(
                &request,
                &candidate_hour.hour_key,
                &candidate_hour.hour_path,
                ttl_config,
                now,
            ) else {
                continue;
            };

            let tasks =
                retention_plan_segment_tasks(&request, &hour, &ranges, max.saturating_sub(used));
            if tasks.is_empty() {
                continue;
            }

            used = used.saturating_add(tasks.len());
            planned.extend(tasks);
        }
    }

    planned
}

fn ensure_cidx_camera_loaded_for_plan(
    request: &RetentionPlanRequestTerm,
    ttl_config: ActualIndexTtlConfig,
    now: i64,
) {
    let key = CameraKey {
        volume_id: request.volume_id.clone(),
        camera: request.camera.clone(),
    };

    {
        maybe_prune_state(now);
        CIDX_COUNTERS.actual_reads.fetch_add(1, Ordering::Relaxed);
        let needs_read = match CIDX_STATE.entry(&key) {
            Some(entry) => cidx_needs_disk_read(Some(&entry.lock().unwrap())),
            None => true,
        };
        if !needs_read {
            remember_camera_cidx_identity_for_key(
                &key,
                &request.volume_id,
                &request.camera,
                &request.volume_root,
                &request.cidx_path,
                "",
                now,
                ttl_config.cidx_actual_ttl_ms,
            );
            CIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
            return;
        }
        CIDX_COUNTERS.actual_misses.fetch_add(1, Ordering::Relaxed);
    }

    ensure_cidx_disk_baseline_known(
        key,
        request.volume_id.clone(),
        request.camera.clone(),
        request.volume_root.clone(),
        request.camera_path.clone(),
        request.cidx_path.clone(),
        now,
        ttl_config.cidx_actual_ttl_ms,
        ttl_config.cidx_disk_mirror_ttl_ms,
    );
}

fn retention_plan_candidate_scan_limit(
    request: &RetentionPlanRequestTerm,
    task_limit: usize,
) -> usize {
    if task_limit == usize::MAX {
        return usize::MAX;
    }

    if request.event_archive_enabled && !request.event_ranges.is_empty() {
        return usize::MAX;
    }

    task_limit.saturating_mul(2).max(1)
}

fn install_cidx_snapshot(
    key: CameraKey,
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    snapshot: CidxSnapshot,
    now: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) {
    let snapshot_hours = snapshot
        .entries
        .iter()
        .map(|entry| {
            (
                entry.hour_key.clone(),
                cidx_disk_hour_summary(
                    entry,
                    &camera_path,
                    snapshot.generation,
                    now,
                    cidx_actual_ttl_ms,
                ),
            )
        })
        .collect::<HashMap<_, _>>();
    let snapshot_bytes = snapshot_hours
        .values()
        .fold(0_u64, |acc, summary| acc.saturating_add(summary.bytes));
    let snapshot_mirror = CidxDiskMirrorState {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        generation: snapshot.generation,
        header: snapshot.header.clone(),
        hours: Arc::new(snapshot_hours.clone()),
        bytes: snapshot_bytes,
        materialized_at_ms: now,
        expires_at_ms: expires_at(now, cidx_disk_mirror_ttl_ms),
    };

    let mut snapshot_mirror = Some(snapshot_mirror);
    CIDX_STATE.with_entry_mut(
        &key,
        || ActualCameraState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            volume_root: volume_root.clone(),
            writer_id: writer_id_from_cidx_path(&cidx_path),
            cidx_path: cidx_path.clone(),
            hours: Arc::new(HashMap::new()),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: snapshot.generation,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: snapshot.generation,
            disk_header: Some(snapshot.header.clone()),
            disk_synced: true,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: now,
            updated_ms: now,
            expires_at_ms: expires_at(now, cidx_actual_ttl_ms),
            disk_mirror: None,
        },
        |camera_state| {
            camera_state.volume_root = volume_root.clone();
            remember_camera_cidx_identity(camera_state, &cidx_path, "");
            camera_state.disk_generation = camera_state.disk_generation.max(snapshot.generation);
            camera_state.disk_header = Some(snapshot.header.clone());
            camera_state.disk_baseline = DiskBaselineState::Present;
            camera_state.last_materialized_at_ms = now;
            camera_state.expires_at_ms = expires_at(now, cidx_actual_ttl_ms);
            if camera_state.generation == 0 {
                camera_state.generation = snapshot.generation;
            }

            // or_insert (not overwrite) is intentional: an existing Actual hour summary may be a
            // live, more-recent (possibly partial) view published by a concurrent commit, and the
            // stale disk snapshot must not clobber it. The authoritative full-hour reconciliation
            // for such hours happens in the HIDX baseline cold-load (see the INVARIANT note at
            // ensure_cidx_summary_matches_hidx_summary in install_loaded_hidx_hour); CIDX summaries
            // are a derived rollup of HIDX hours, so CIDX must not try to merge them at this level.
            // Until that HIDX reconciliation runs, CIDX disk materialization may briefly persist a
            // partial hour summary. That crash window is an accepted performance tradeoff: Actual
            // remains the read-path authority, and a later HIDX cold-load/full summary will correct
            // CIDX Actual and let the CIDX materializer rewrite the disk index.
            for (hour_key, summary) in &snapshot_hours {
                Arc::make_mut(&mut camera_state.hours)
                    .entry(hour_key.clone())
                    .or_insert_with(|| summary.clone());
            }
            rebuild_camera_retention_index(camera_state);

            // No state comparison here: before the baseline is known no ack can have cleared
            // dirty_cidx, so the flag already means exactly "durable commits arrived and are not on
            // disk yet". A dirty camera keeps the loaded mirror as its diff base; a clean one IS the
            // disk state, so no mirror is needed (the first divergent commit recaptures it).
            camera_state.disk_synced = !camera_state.dirty_cidx;
            camera_state.disk_mirror = if camera_state.dirty_cidx {
                snapshot_mirror.take()
            } else {
                None
            };
        },
    );
    // Baseline install makes a dirty camera SELECTABLE (mirror present); publish the event
    // (ready-gated no-op for clean cameras).
    enqueue_cidx_materialization_for_key(&key);
}

fn install_cidx_known_missing(
    key: CameraKey,
    volume_id: String,
    camera: String,
    volume_root: String,
    cidx_path: String,
    now: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) {
    CIDX_STATE.with_entry_mut(
        &key,
        || ActualCameraState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            volume_root: volume_root.clone(),
            writer_id: writer_id_from_cidx_path(&cidx_path),
            cidx_path: cidx_path.clone(),
            hours: Arc::new(HashMap::new()),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 0,
            disk_header: None,
            disk_synced: true,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: now,
            updated_ms: now,
            expires_at_ms: expires_at(now, cidx_actual_ttl_ms),
            disk_mirror: None,
        },
        |camera_state| {
            camera_state.volume_root = volume_root.clone();
            remember_camera_cidx_identity(camera_state, &cidx_path, "");
            camera_state.disk_generation = 0;
            camera_state.disk_header = None;
            camera_state.disk_baseline = DiskBaselineState::KnownMissing;
            camera_state.last_materialized_at_ms = now;
            camera_state.expires_at_ms = expires_at(now, cidx_actual_ttl_ms);
            // Same flag-preserving logic as install_cidx_snapshot: dirty == "durable commits
            // are in memory and the (missing) on-disk index does not have them". The diff
            // base for a dirty camera is an empty mirror.
            camera_state.disk_synced = !camera_state.dirty_cidx;
            camera_state.disk_mirror = if camera_state.dirty_cidx {
                Some(cidx_empty_disk_mirror_from_camera(
                    camera_state,
                    now,
                    cidx_disk_mirror_ttl_ms,
                ))
            } else {
                None
            };
        },
    );
    enqueue_cidx_materialization_for_key(&key);
}

fn mark_cidx_load_failed(
    key: CameraKey,
    volume_id: String,
    camera: String,
    volume_root: String,
    cidx_path: String,
    now: i64,
    cidx_actual_ttl_ms: i64,
) {
    CIDX_STATE.with_entry_mut(
        &key,
        || ActualCameraState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            volume_root: volume_root.clone(),
            writer_id: writer_id_from_cidx_path(&cidx_path),
            cidx_path: cidx_path.clone(),
            hours: Arc::new(HashMap::new()),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 0,
            disk_header: None,
            disk_synced: false,
            disk_baseline: DiskBaselineState::LoadFailed,
            last_materialized_at_ms: 0,
            updated_ms: now,
            expires_at_ms: expires_at(now, cidx_actual_ttl_ms),
            disk_mirror: None,
        },
        |camera_state| {
            camera_state.volume_root = volume_root.clone();
            remember_camera_cidx_identity(camera_state, &cidx_path, "");
            camera_state.disk_baseline = DiskBaselineState::LoadFailed;
            camera_state.disk_synced = false;
            camera_state.updated_ms = now;
            camera_state.expires_at_ms = expires_at(now, cidx_actual_ttl_ms);
            camera_state.disk_mirror = None;
        },
    );
    // The updated_ms bump above orphans a dirty camera's pending queue event; LoadFailed
    // cameras stay selectable (ready check admits LoadFailed baselines) so a fresh event
    // lets the materializer retry the cold load instead of leaving the camera dirty forever.
    enqueue_cidx_materialization_for_key(&key);
}

#[allow(clippy::too_many_arguments)]
fn ensure_cidx_disk_baseline_known(
    key: CameraKey,
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    now: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    let camera_needs_disk_read = |key: &CameraKey| match CIDX_STATE.entry(key) {
        Some(entry) => cidx_needs_disk_read(Some(&entry.lock().unwrap())),
        None => true,
    };

    if !camera_needs_disk_read(&key) {
        return true;
    }

    let loaded = if cidx_path.is_empty() {
        Err("missing_cidx_path".to_string())
    } else {
        cidx_load_snapshot(&key.volume_id, &cidx_path)
    };

    if !camera_needs_disk_read(&key) {
        return true;
    }

    match loaded {
        Ok(Some(snapshot)) => {
            install_cidx_snapshot(
                key,
                volume_id,
                camera,
                volume_root,
                camera_path,
                cidx_path,
                snapshot,
                now,
                cidx_actual_ttl_ms,
                cidx_disk_mirror_ttl_ms,
            );
            true
        }
        Ok(None) => {
            install_cidx_known_missing(
                key,
                volume_id,
                camera,
                volume_root,
                cidx_path,
                now,
                cidx_actual_ttl_ms,
                cidx_disk_mirror_ttl_ms,
            );
            true
        }
        Err(_reason) => {
            mark_cidx_load_failed(
                key,
                volume_id,
                camera,
                volume_root,
                cidx_path,
                now,
                cidx_actual_ttl_ms,
            );
            false
        }
    }
}

fn retention_plan_candidate_hours(
    request: &RetentionPlanRequestTerm,
    now: i64,
    max_candidates: usize,
) -> Vec<RetentionPlanCandidateHour> {
    let camera_key = CameraKey {
        volume_id: request.volume_id.clone(),
        camera: request.camera.clone(),
    };
    let cutoff_hour_key = hidx_hour_key_at_ms(request.cutoff_ms);
    let full_cutoff_hour_key = retention_full_cutoff_hour_key(request.cutoff_ms);
    let mut hours = Vec::<RetentionPlanCandidateHour>::new();
    let mut seen = HashSet::<String>::new();

    {
        maybe_prune_state(now);
        reconcile_retention_plan_candidate_indexes(&camera_key);
        HIDX_COUNTERS
            .materializer_reads
            .fetch_add(1, Ordering::Relaxed);

        // Snapshot the camera (O(1) Arc clones) and release its lock BEFORE walking hour
        // entries: at most one entry lock is ever held, in either domain.
        let camera_state = CIDX_STATE
            .entry(&camera_key)
            .map(|entry| entry.lock().unwrap().clone());

        if let Some(camera_state) = camera_state.as_ref() {
            collect_cidx_retention_candidate_hours(
                request,
                camera_state,
                cutoff_hour_key.as_ref(),
                full_cutoff_hour_key.as_ref(),
                max_candidates,
                &mut seen,
                &mut hours,
            );
        }

        collect_hidx_retention_candidate_hours(
            request,
            camera_state.as_ref(),
            &camera_key,
            cutoff_hour_key.as_ref(),
            full_cutoff_hour_key.as_ref(),
            max_candidates,
            &mut seen,
            &mut hours,
        );
    }

    hours.sort_by(|left, right| left.hour_key.cmp(&right.hour_key));
    if hours.len() > max_candidates {
        hours.truncate(max_candidates);
    }
    hours
}

fn collect_cidx_retention_candidate_hours(
    request: &RetentionPlanRequestTerm,
    camera_state: &ActualCameraState,
    cutoff_hour_key: Option<&String>,
    full_cutoff_hour_key: Option<&String>,
    max_candidates: usize,
    seen: &mut HashSet<String>,
    hours: &mut Vec<RetentionPlanCandidateHour>,
) {
    let mut collected = 0_usize;
    let iter = camera_state.retention_hour_keys.iter();

    for hour_key in iter {
        if collected >= max_candidates {
            break;
        }
        if !hour_key_may_need_retention(hour_key, cutoff_hour_key, request.cutoff_ms) {
            break;
        }
        let Some(summary) = camera_state.hours.get(hour_key) else {
            continue;
        };
        if !summary_needs_retention_fast(summary, cutoff_hour_key, request.cutoff_ms) {
            continue;
        }
        if !seen.insert(hour_key.clone()) {
            continue;
        }

        let key = HourKey {
            volume_id: request.volume_id.clone(),
            camera: request.camera.clone(),
            hour_key: hour_key.clone(),
        };
        let hour_path = retention_plan_hour_path(request, hour_key, &summary.hour_path);
        let fully_expired =
            hour_fully_before_cutoff_fast(hour_key, full_cutoff_hour_key, request.cutoff_ms);
        let dir_delete_allowed = hour_fast_dir_delete_allowed(Some(camera_state), &key, hour_key);

        hours.push(retention_plan_candidate_from_summary(
            summary,
            hour_path.clone(),
            fully_expired,
            dir_delete_allowed,
        ));
        collected = collected.saturating_add(1);
    }
}

fn collect_hidx_retention_candidate_hours(
    request: &RetentionPlanRequestTerm,
    camera_state: Option<&ActualCameraState>,
    camera_key: &CameraKey,
    cutoff_hour_key: Option<&String>,
    full_cutoff_hour_key: Option<&String>,
    max_candidates: usize,
    seen: &mut HashSet<String>,
    hours: &mut Vec<RetentionPlanCandidateHour>,
) {
    let hour_keys = HIDX_STATE.camera_hour_keys(camera_key);

    let mut collected = 0_usize;
    for hour_key in &hour_keys {
        if collected >= max_candidates {
            break;
        }
        if !hour_key_may_need_retention(hour_key, cutoff_hour_key, request.cutoff_ms) {
            break;
        }
        let key = HourKey {
            volume_id: request.volume_id.clone(),
            camera: request.camera.clone(),
            hour_key: hour_key.clone(),
        };
        let Some(entry) = HIDX_STATE.entry(&key) else {
            continue;
        };
        let hour = entry.lock().unwrap().clone();
        if !hour_has_retention_candidates(&hour, request.cutoff_ms) {
            continue;
        }
        if !seen.insert(hour_key.clone()) {
            continue;
        }

        let hour_path = retention_plan_hour_path(request, hour_key, &hour.hour_path);
        let fully_expired =
            hour_fully_before_cutoff_fast(hour_key, full_cutoff_hour_key, request.cutoff_ms);
        let dir_delete_allowed = hour_fast_dir_delete_allowed(camera_state, &key, hour_key);

        hours.push(retention_plan_candidate_from_hour_fast(
            &hour,
            hour_path.clone(),
            fully_expired,
            dir_delete_allowed,
        ));
        collected = collected.saturating_add(1);
    }
}

fn retention_plan_candidate_from_summary(
    summary: &HourSummary,
    hour_path: String,
    fully_expired: bool,
    dir_delete_allowed: bool,
) -> RetentionPlanCandidateHour {
    RetentionPlanCandidateHour {
        hour_key: summary.hour_key.clone(),
        hour_path,
        bytes: summary.bytes,
        files: summary.count,
        fully_expired,
        dir_delete_allowed,
    }
}

fn retention_plan_candidate_from_hour_fast(
    hour: &ActualHourState,
    hour_path: String,
    fully_expired: bool,
    dir_delete_allowed: bool,
) -> RetentionPlanCandidateHour {
    let mut files = 0_u64;
    let mut bytes = 0_u64;
    for segment in hour.segments.values() {
        if segment.status == SegmentStatus::Present {
            files = files.saturating_add(1);
            bytes = bytes.saturating_add(segment.bytes);
        }
    }

    RetentionPlanCandidateHour {
        hour_key: hour.hour_key.clone(),
        hour_path,
        bytes,
        files,
        fully_expired,
        dir_delete_allowed,
    }
}

fn retention_plan_event_ranges(
    request: &RetentionPlanRequestTerm,
    candidate_hours: &[RetentionPlanCandidateHour],
    ttl_config: ActualIndexTtlConfig,
    now: i64,
) -> HashMap<String, Vec<EventRange>> {
    if !request.event_archive_enabled || request.event_ranges.is_empty() {
        return HashMap::new();
    }

    let hour_paths = candidate_hours
        .iter()
        .map(|hour| (hour.hour_key.clone(), hour.hour_path.clone()))
        .collect::<HashMap<_, _>>();
    let candidate_keys = hour_paths.keys().cloned().collect::<HashSet<_>>();
    let padding_before_ms = request.event_archive_padding_before_ms.max(0);
    let padding_after_ms = request.event_archive_padding_after_ms.max(0);
    let from_ms = request.event_archive_from_ms.max(0);
    let cutoff_ms = request.cutoff_ms;

    let mut ranges = request
        .event_ranges
        .iter()
        .filter(|range| candidate_keys.contains(&range.hour_key))
        .filter_map(|range| {
            let from_ms = range.from_ms.saturating_sub(padding_before_ms).max(from_ms);
            let to_ms = range.to_ms.saturating_add(padding_after_ms).min(cutoff_ms);
            if to_ms > from_ms {
                Some(EventRange {
                    hour_key: range.hour_key.clone(),
                    from_ms,
                    to_ms,
                })
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    ranges.sort_by(|left, right| {
        right
            .to_ms
            .cmp(&left.to_ms)
            .then_with(|| right.from_ms.cmp(&left.from_ms))
            .then_with(|| left.hour_key.cmp(&right.hour_key))
    });

    let max_duration_ms = request.event_archive_max_duration_ms;
    let max_bytes = request.event_archive_max_bytes;
    let mut used_duration_ms = 0_i64;
    let mut used_bytes = 0_i64;
    let mut protected = HashMap::<String, Vec<EventRange>>::new();

    for range in ranges {
        let duration_ms = range.to_ms.saturating_sub(range.from_ms).max(0);
        if duration_ms <= 0 {
            continue;
        }

        if max_duration_ms >= 0 {
            if used_duration_ms >= max_duration_ms
                || used_duration_ms.saturating_add(duration_ms) > max_duration_ms
            {
                break;
            }
        }

        let range_bytes = if max_bytes >= 0 {
            let Some(hour_path) = hour_paths.get(&range.hour_key) else {
                break;
            };
            let Some(hour) = ensure_hidx_hour_loaded_for_plan(
                request,
                &range.hour_key,
                hour_path,
                ttl_config,
                now,
            ) else {
                break;
            };
            event_range_protected_bytes(&hour, &range) as i64
        } else {
            0
        };

        if max_bytes >= 0 {
            if used_bytes >= max_bytes || used_bytes.saturating_add(range_bytes) > max_bytes {
                break;
            }
            used_bytes = used_bytes.saturating_add(range_bytes);
        }

        if max_duration_ms >= 0 {
            used_duration_ms = used_duration_ms.saturating_add(duration_ms);
        }

        protected
            .entry(range.hour_key.clone())
            .or_default()
            .push(range);
    }

    protected
}

fn event_range_protected_bytes(hour: &ActualHourState, range: &EventRange) -> u64 {
    hour.segments
        .values()
        .filter(|segment| {
            segment.status == SegmentStatus::Present
                && retention_plan_intersects(
                    range.from_ms,
                    range.to_ms,
                    segment.unix_ms,
                    segment.unix_ms.saturating_add(segment.duration_ms.max(1)),
                )
        })
        .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes))
}

fn hour_fast_dir_delete_allowed(
    camera_state: Option<&ActualCameraState>,
    key: &HourKey,
    hour_key: &str,
) -> bool {
    if camera_state.is_some_and(|camera| camera.deleted_hours.contains(hour_key)) {
        return false;
    }

    match HIDX_STATE.entry(key) {
        Some(entry) => {
            let hour = entry.lock().unwrap();
            if hour.deleted {
                false
            } else {
                hour.segments.values().all(|segment| {
                    segment.status != SegmentStatus::DeleteQueued
                        && segment.status != SegmentStatus::DeleteActive
                })
            }
        }
        None => true,
    }
}

fn retention_plan_segment_tasks(
    request: &RetentionPlanRequestTerm,
    hour: &ActualHourState,
    protected_ranges: &[EventRange],
    limit: usize,
) -> Vec<RetentionPlanTask> {
    let mut segments = hour
        .segments
        .values()
        .filter(|segment| segment.status == SegmentStatus::Present)
        .filter(|segment| segment.unix_ms < request.cutoff_ms)
        .filter(|segment| !active_path_match(&request.active_paths, &segment.path))
        .filter(|segment| {
            !protected_ranges.iter().any(|range| {
                retention_plan_intersects(
                    range.from_ms,
                    range.to_ms,
                    segment.unix_ms,
                    segment.unix_ms.saturating_add(segment.duration_ms.max(1)),
                )
            })
        })
        .cloned()
        .collect::<Vec<_>>();

    segments.sort_by(|left, right| {
        left.unix_ms
            .cmp(&right.unix_ms)
            .then_with(|| left.segment_id.cmp(&right.segment_id))
    });

    segments
        .into_iter()
        .take(limit)
        .map(|segment| retention_plan_file_task(request, hour, segment))
        .collect()
}

fn retention_plan_dir_task(
    request: &RetentionPlanRequestTerm,
    hour: &RetentionPlanCandidateHour,
) -> RetentionPlanTask {
    RetentionPlanTask {
        task_type: "dir",
        path: hour.hour_path.clone(),
        bytes: if hour.bytes > 0 {
            Some(hour.bytes)
        } else {
            None
        },
        metric: "hour_dir",
        volume_id: request.volume_id.clone(),
        camera: request.camera.clone(),
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        source: "actual_retention_plan".to_string(),
        segment_id: None,
        actual_index_delete_task_id: hour.hour_path.clone(),
        files_estimate: if hour.files > 0 {
            Some(hour.files)
        } else {
            None
        },
        physical_bytes_estimate: true,
    }
}

fn retention_plan_file_task(
    request: &RetentionPlanRequestTerm,
    hour: &ActualHourState,
    segment: SegmentRecord,
) -> RetentionPlanTask {
    RetentionPlanTask {
        task_type: "file",
        path: segment.path.clone(),
        bytes: if segment.bytes > 0 {
            Some(segment.bytes)
        } else {
            None
        },
        metric: "file",
        volume_id: request.volume_id.clone(),
        camera: request.camera.clone(),
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        source: "actual_retention_plan".to_string(),
        segment_id: Some(segment.segment_id),
        actual_index_delete_task_id: segment.path,
        files_estimate: None,
        physical_bytes_estimate: false,
    }
}

fn active_path_under_any(active_paths: &[String], path: &str) -> bool {
    active_paths.iter().any(|active_path| {
        active_path == path || active_path.starts_with(&(path.to_string() + "/"))
    })
}

fn active_path_match(active_paths: &[String], path: &str) -> bool {
    active_paths.iter().any(|active_path| active_path == path)
}

fn retention_plan_intersects(left_from: i64, left_to: i64, right_from: i64, right_to: i64) -> bool {
    left_from < right_to && left_to > right_from
}

fn ensure_hidx_hour_loaded_for_plan(
    request: &RetentionPlanRequestTerm,
    hour_key: &str,
    hour_path: &str,
    ttl_config: ActualIndexTtlConfig,
    now: i64,
) -> Option<ActualHourState> {
    let key = HourKey {
        volume_id: request.volume_id.clone(),
        camera: request.camera.clone(),
        hour_key: hour_key.to_string(),
    };
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();

    {
        let hour = HIDX_STATE
            .entry(&key)
            .map(|entry| entry.lock().unwrap().clone());
        if let Some(hour) = hour {
            if hidx_needs_disk_read(Some(&hour)) {
                // Fall through to disk load: an Actual hit with unknown baseline is not authoritative.
            } else if hour.deleted {
                HIDX_COUNTERS.deleted_hits.fetch_add(1, Ordering::Relaxed);
                return None;
            } else {
                HIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
                return Some(hour);
            }
        }
    }

    let hour_path = retention_plan_hour_path(request, hour_key, hour_path);
    let hidx_path = retention_plan_hidx_path(&hour_path, &request.hidx_filename);
    if hidx_path.is_empty() {
        HIDX_COUNTERS.not_found.fetch_add(1, Ordering::Relaxed);
        return None;
    }

    let current_hour = |key: &HourKey| {
        HIDX_STATE
            .entry(key)
            .map(|entry| entry.lock().unwrap().clone())
    };

    match load_hidx_hour_from_file(&request.volume_id, &hidx_path) {
        Ok(Some(loaded)) => {
            if let Some(hour) = current_hour(&key) {
                if !hidx_needs_disk_read(Some(&hour)) {
                    return if hour.deleted { None } else { Some(hour) };
                }
            }
            let hour = install_loaded_hidx_hour(
                key,
                request.volume_id.clone(),
                request.camera.clone(),
                hour_key.to_string(),
                request.volume_root.clone(),
                hour_path,
                hidx_path,
                loaded,
                ttl_config.hidx_actual_tail_ttl_ms,
                ttl_config.hidx_disk_mirror_ttl_ms,
                ttl_config.cidx_actual_ttl_ms,
                now,
            );
            HIDX_COUNTERS
                .actual_cold_loads
                .fetch_add(1, Ordering::Relaxed);
            Some(hour)
        }
        Ok(None) => {
            if let Some(hour) = current_hour(&key) {
                if !hidx_needs_disk_read(Some(&hour)) {
                    return if hour.deleted { None } else { Some(hour) };
                }
            }
            install_known_absent_hidx_hour(
                key.clone(),
                request.volume_id.clone(),
                request.camera.clone(),
                hour_key.to_string(),
                request.volume_root.clone(),
                hour_path,
                hidx_path,
                ttl_config.hidx_actual_tail_ttl_ms,
                now,
                "hidx_file_not_found",
            );
            if let Some(hour) = current_hour(&key) {
                put_camera_summary(
                    request.volume_id.clone(),
                    request.camera.clone(),
                    request.volume_root.clone(),
                    hour_summary(&hour),
                    now,
                    ttl_config.cidx_actual_ttl_ms,
                );
            }
            HIDX_COUNTERS.not_found.fetch_add(1, Ordering::Relaxed);
            None
        }
        Err(_reason) => {
            if let Some(entry) = HIDX_STATE.entry(&key) {
                let mut hour = entry.lock().unwrap();
                hour.disk_baseline = DiskBaselineState::LoadFailed;
                hour.disk_synced = false;
            }
            HIDX_COUNTERS
                .actual_load_failures
                .fetch_add(1, Ordering::Relaxed);
            None
        }
    }
}

fn summary_needs_retention(summary: &HourSummary, cutoff_ms: i64) -> bool {
    if summary.count == 0 {
        return false;
    }

    if hour_fully_before_cutoff(&summary.hour_key, cutoff_ms) {
        return true;
    }

    if summary
        .from_unix_ms
        .is_some_and(|from_ms| from_ms < cutoff_ms)
    {
        return true;
    }

    summary.ranges.iter().any(|range| {
        range
            .from
            .checked_mul(1_000)
            .is_some_and(|from_ms| from_ms < cutoff_ms)
    })
}

fn summary_needs_retention_fast(
    summary: &HourSummary,
    cutoff_hour_key: Option<&String>,
    cutoff_ms: i64,
) -> bool {
    if summary.count == 0 {
        return false;
    }

    if cutoff_hour_key
        .is_some_and(|cutoff_hour_key| summary.hour_key.as_str() < cutoff_hour_key.as_str())
    {
        return true;
    }

    summary_needs_retention(summary, cutoff_ms)
}

fn hour_has_retention_candidates(hour: &ActualHourState, cutoff_ms: i64) -> bool {
    if hour.deleted {
        return false;
    }

    hour.segments
        .values()
        .any(|segment| segment.status == SegmentStatus::Present && segment.unix_ms < cutoff_ms)
}

fn hour_fully_before_cutoff(hour_key: &str, cutoff_ms: i64) -> bool {
    hidx_hour_start_unix(hour_key)
        .ok()
        .and_then(|start_unix| start_unix.checked_mul(1_000))
        .map(|start_ms| start_ms.saturating_add((HIDX_COVERAGE_SECONDS as i64) * 1_000))
        .is_some_and(|end_ms| end_ms < cutoff_ms)
}

fn hour_fully_before_cutoff_fast(
    hour_key: &str,
    full_cutoff_hour_key: Option<&String>,
    cutoff_ms: i64,
) -> bool {
    if valid_hour_key_format(hour_key)
        && full_cutoff_hour_key
            .is_some_and(|full_cutoff_hour_key| hour_key <= full_cutoff_hour_key.as_str())
    {
        return true;
    }

    hour_fully_before_cutoff(hour_key, cutoff_ms)
}

fn hour_key_may_need_retention(
    hour_key: &str,
    cutoff_hour_key: Option<&String>,
    cutoff_ms: i64,
) -> bool {
    if valid_hour_key_format(hour_key) {
        return cutoff_hour_key.is_none_or(|cutoff_hour_key| hour_key <= cutoff_hour_key.as_str());
    }

    hidx_hour_start_unix(hour_key)
        .ok()
        .and_then(|start_unix| start_unix.checked_mul(1_000))
        .is_none_or(|start_ms| start_ms < cutoff_ms)
}

fn retention_full_cutoff_hour_key(cutoff_ms: i64) -> Option<String> {
    let full_cutoff_ms = cutoff_ms
        .saturating_sub((HIDX_COVERAGE_SECONDS as i64) * 1_000)
        .saturating_sub(1);
    hidx_hour_key_at_ms(full_cutoff_ms)
}

fn hidx_hour_key_at_ms(unix_ms: i64) -> Option<String> {
    let unix = unix_ms.div_euclid(1_000);
    let datetime = time::OffsetDateTime::from_unix_timestamp(unix).ok()?;
    Some(format!(
        "{:04}/{:02}/{:02}/{:02}",
        datetime.year(),
        datetime.month() as u8,
        datetime.day(),
        datetime.hour()
    ))
}

fn valid_hour_key_format(hour_key: &str) -> bool {
    let bytes = hour_key.as_bytes();
    bytes.len() == 13
        && bytes[4] == b'/'
        && bytes[7] == b'/'
        && bytes[10] == b'/'
        && bytes
            .iter()
            .enumerate()
            .all(|(index, byte)| matches!(index, 4 | 7 | 10) || byte.is_ascii_digit())
}

fn retention_plan_hour_path(
    request: &RetentionPlanRequestTerm,
    hour_key: &str,
    hour_path: &str,
) -> String {
    if !hour_path.is_empty() {
        return hour_path.to_string();
    }
    join_path(&request.camera_path, hour_key)
}

fn retention_plan_hidx_path(hour_path: &str, hidx_filename: &str) -> String {
    if hour_path.is_empty() || hidx_filename.is_empty() {
        String::new()
    } else {
        join_path(hour_path, hidx_filename)
    }
}

pub fn hour_known(volume_id: String, camera: String, hour_key: String) -> bool {
    let key = HourKey {
        volume_id,
        camera,
        hour_key,
    };
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();
    HIDX_STATE.entry(&key).is_some()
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

pub fn mark_hour_delete_queued(
    volume_id: String,
    camera: String,
    hour_key: String,
    delete_task_id: String,
    _cidx_actual_ttl_ms: i64,
) -> u64 {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() || delete_task_id.is_empty()
    {
        return 0;
    }

    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key,
    };
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();

    let now = now_ms();
    let generation = next_generation();
    let mut marked = 0_u64;
    let mut duplicate = 0_u64;

    HIDX_STATE.with_existing_entry_mut(&key, |hour| {
        for segment in Arc::make_mut(&mut hour.segments).values_mut() {
            if segment.status == SegmentStatus::Present {
                segment.status = SegmentStatus::DeleteQueued;
                segment.delete_task_id = Some(delete_task_id.clone());
                segment.updated_ms = now;
                marked = marked.saturating_add(1);
            } else {
                duplicate = duplicate.saturating_add(1);
            }
        }

        if marked > 0 {
            hour.generation = generation;
            hour.disk_synced = !hour.dirty_hidx;
            hour.updated_ms = now;
            hour.summary_cache = None;
        }
    });
    // The updated_ms bump orphans a dirty hour's pending queue event; re-publish
    // (ready-gated no-op otherwise).
    enqueue_hidx_materialization_for_key(&key);

    let mut counters = ACTUAL_COUNTERS.lock().unwrap();
    if marked == 0 && duplicate == 0 {
        counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(1);
    }
    counters.delete_queued_segments = counters.delete_queued_segments.saturating_add(marked);
    counters.duplicate_delete_skips = counters.duplicate_delete_skips.saturating_add(duplicate);
    marked
}

pub fn mark_delete_queued_batch(
    entries: Vec<DeleteQueuedMarkTerm>,
    _cidx_actual_ttl_ms: i64,
) -> u64 {
    let mut grouped: HashMap<HourKey, DeleteQueuedBatchHour> = HashMap::new();

    for entry in entries {
        if entry.volume_id.is_empty()
            || entry.camera.is_empty()
            || entry.hour_key.is_empty()
            || entry.delete_task_id.is_empty()
        {
            continue;
        }

        let key = HourKey {
            volume_id: entry.volume_id,
            camera: entry.camera,
            hour_key: entry.hour_key,
        };

        let group = grouped.entry(key).or_default();
        match entry.kind.as_str() {
            "hour" => {
                if group.hour_delete_task_id.is_none() {
                    group.hour_delete_task_id = Some(entry.delete_task_id);
                }
            }
            "segment" if !entry.segment_id.is_empty() => {
                group
                    .segment_tasks
                    .push((entry.segment_id, entry.delete_task_id));
            }
            _ => {}
        }
    }

    if grouped.is_empty() {
        return 0;
    }

    let hour_keys = grouped.keys().cloned().collect::<Vec<_>>();
    with_actual_ownership(Vec::new(), hour_keys, || {
        let now = now_ms();
        let mut total_marked = 0_u64;
        let mut total_missing = 0_u64;
        let mut total_duplicate = 0_u64;

        for (key, group) in grouped {
            let mut marked = 0_u64;
            let mut missing = 0_u64;
            let mut duplicate = 0_u64;

            let missing_if_absent = if group.hour_delete_task_id.is_some() {
                1
            } else {
                group.segment_tasks.len() as u64
            };
            let mutated = HIDX_STATE.with_existing_entry_mut(&key, |hour| {
                let generation = next_generation();

                if let Some(delete_task_id) = group.hour_delete_task_id {
                    for segment in Arc::make_mut(&mut hour.segments).values_mut() {
                        if segment.status == SegmentStatus::Present {
                            segment.status = SegmentStatus::DeleteQueued;
                            segment.delete_task_id = Some(delete_task_id.clone());
                            segment.updated_ms = now;
                            marked = marked.saturating_add(1);
                        } else {
                            duplicate = duplicate.saturating_add(1);
                        }
                    }
                } else {
                    for (segment_id, delete_task_id) in group.segment_tasks {
                        match Arc::make_mut(&mut hour.segments).get_mut(&segment_id) {
                            Some(segment) if segment.status == SegmentStatus::Present => {
                                segment.status = SegmentStatus::DeleteQueued;
                                segment.delete_task_id = Some(delete_task_id);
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
                }

                if marked > 0 {
                    hour.generation = generation;
                    hour.disk_synced = !hour.dirty_hidx;
                    hour.updated_ms = now;
                    hour.summary_cache = None;
                }
            });
            if mutated.is_none() {
                missing = missing_if_absent;
            } else {
                // updated_ms bumped above: keep the dirty hour's queue event alive.
                enqueue_hidx_materialization_for_key(&key);
            }

            total_marked = total_marked.saturating_add(marked);
            total_missing = total_missing.saturating_add(missing);
            total_duplicate = total_duplicate.saturating_add(duplicate);
        }

        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.delete_queued_segments =
            counters.delete_queued_segments.saturating_add(total_marked);
        counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(total_missing);
        counters.duplicate_delete_skips = counters
            .duplicate_delete_skips
            .saturating_add(total_duplicate);

        total_marked
    })
}

pub fn mark_delete_active(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::DeleteActive)
}

pub fn mark_delete_done(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::Deleted)
}

pub fn mark_live_buffer_segment_deleted(
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_id: String,
) -> u64 {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() || segment_id.is_empty() {
        return 0;
    }

    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key,
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };

    with_actual_ownership(vec![camera_key], vec![key.clone()], || {
        let now = now_ms();
        let generation = next_generation();
        let mut marked = 0_u64;

        let summary = HIDX_STATE.with_existing_entry_mut(&key, |hour| {
            if let Some(segment) = Arc::make_mut(&mut hour.segments).get_mut(&segment_id) {
                if segment.status != SegmentStatus::Deleted {
                    segment.status = SegmentStatus::Deleted;
                    segment.delete_task_id = None;
                    segment.updated_ms = now;
                    marked = 1;
                }
            }

            if marked > 0 {
                hour.generation = generation;
                hour.updated_ms = now;
                hour.summary_cache = None;
            }

            (hour.volume_root.clone(), hour_summary(hour))
        });

        // The hour entry lock is released here; the CIDX rollup takes its own entry lock.
        if marked > 0 {
            if let Some((volume_root, summary)) = summary {
                put_camera_summary(
                    volume_id,
                    camera,
                    volume_root,
                    summary,
                    now,
                    TTL_PRESERVE_MS,
                );
            }
        }

        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        if marked > 0 {
            counters.delete_done_segments = counters.delete_done_segments.saturating_add(marked);
        } else {
            counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(1);
        }
        marked
    })
}

pub fn compact_live_buffer_disk_segment_delete_done(task: LiveBufferDeleteTask) -> u64 {
    if task.volume_id.is_empty()
        || task.camera.is_empty()
        || task.hour_key.is_empty()
        || task.segment_id.is_empty()
        || task.delete_task_id.is_empty()
        || !disk_live_buffer_volume_id(&task.volume_id)
    {
        return 0;
    }

    let key = HourKey {
        volume_id: task.volume_id.clone(),
        camera: task.camera.clone(),
        hour_key: task.hour_key.clone(),
    };
    let camera_key = camera_key_for_hour(&key);

    with_actual_ownership(vec![camera_key.clone()], vec![key.clone()], || {
        let now = now_ms();
        let mut removed = 0_u64;
        let mut missing = 0_u64;
        let mut duplicate = 0_u64;
        let mut remove_hour = false;

        let summary = HIDX_STATE.with_existing_entry_mut(&key, |hour| {
            match hour.segments.get(&task.segment_id) {
                Some(segment)
                    if !segment.durable_indexed
                        && segment.delete_task_id.as_deref()
                            == Some(task.delete_task_id.as_str())
                        && matches!(
                            segment.status,
                            SegmentStatus::DeleteQueued
                                | SegmentStatus::DeleteActive
                                | SegmentStatus::Deleted
                        ) =>
                {
                    Arc::make_mut(&mut hour.segments).remove(&task.segment_id);
                    removed = 1;
                    hour.generation = next_generation();
                    hour.updated_ms = now;
                    hour.summary_cache = None;
                    remove_hour = hour.segments.is_empty();

                    if remove_hour {
                        None
                    } else {
                        Some((
                            key.volume_id.clone(),
                            key.camera.clone(),
                            hour.volume_root.clone(),
                            hour_summary(hour),
                        ))
                    }
                }
                Some(_segment) => {
                    duplicate = duplicate.saturating_add(1);
                    None
                }
                None => {
                    missing = missing.saturating_add(1);
                    None
                }
            }
        });
        let summary = match summary {
            Some(summary) => summary,
            None => {
                missing = missing.saturating_add(1);
                None
            }
        };

        if removed > 0 {
            if remove_hour {
                remove_hidx_actual_and_mirror(&key);
                CIDX_STATE.with_existing_entry_mut(&camera_key, |camera_state| {
                    Arc::make_mut(&mut camera_state.hours).remove(&key.hour_key);
                    camera_state.retention_hour_keys.remove(&key.hour_key);
                    camera_state.deleted_hours.remove(&key.hour_key);
                    camera_state.generation = next_generation();
                    camera_state.updated_ms = now;
                    // A mutation nonetheless: an in-flight materialization must not ack
                    // this camera as synced past this point.
                    camera_state.updated_while_materializing = true;
                    if !camera_state.dirty_cidx {
                        camera_state.disk_synced = true;
                    }
                });
                prune_empty_clean_camera(&camera_key);
            } else if let Some((volume_id, camera, volume_root, summary)) = summary {
                put_camera_summary(
                    volume_id,
                    camera,
                    volume_root,
                    summary,
                    now,
                    TTL_PRESERVE_MS,
                );
            }
        }

        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.delete_done_segments = counters.delete_done_segments.saturating_add(removed);
        counters.duplicate_delete_skips = counters.duplicate_delete_skips.saturating_add(duplicate);
        counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(missing);
        removed
    })
}

pub fn mark_retention_delete_done_batch(
    entries: Vec<RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> u64 {
    let mut segment_entries: HashMap<HourKey, Vec<(String, String)>> = HashMap::new();
    let mut hour_entries = Vec::new();

    for entry in entries {
        if entry.volume_id.is_empty()
            || entry.camera.is_empty()
            || entry.hour_key.is_empty()
            || entry.delete_task_id.is_empty()
        {
            continue;
        }

        match entry.kind.as_str() {
            "segment" if !entry.segment_id.is_empty() => {
                let key = HourKey {
                    volume_id: entry.volume_id,
                    camera: entry.camera,
                    hour_key: entry.hour_key,
                };
                segment_entries
                    .entry(key)
                    .or_default()
                    .push((entry.segment_id, entry.delete_task_id));
            }
            "hour" => {
                hour_entries.push((entry.volume_id, entry.camera, entry.hour_key));
            }
            _ => {}
        }
    }

    let mut marked = 0_u64;
    let now = now_ms();
    let mut changed = Vec::new();
    let mut hidx_changed = Vec::new();

    if !segment_entries.is_empty() {
        let hour_keys = segment_entries.keys().cloned().collect::<Vec<_>>();
        let camera_keys = hour_keys
            .iter()
            .map(camera_key_for_hour)
            .collect::<Vec<_>>();

        with_actual_ownership(camera_keys, hour_keys, || {
            let mut missing = 0_u64;
            let mut duplicate = 0_u64;

            for (key, entries) in segment_entries {
                let entries_len = entries.len() as u64;
                let summary = HIDX_STATE.with_existing_entry_mut(&key, |hour| {
                    // Pre-mutation capture, same as the commit path: the mirror is the
                    // diff base for the delete-batch materialization.
                    ensure_hidx_disk_mirror_baseline(hour, now);
                    let mut hour_marked = 0_u64;
                    let mut durable_marked = 0_u64;

                    for (segment_id, delete_task_id) in entries {
                        match Arc::make_mut(&mut hour.segments).get_mut(&segment_id) {
                            Some(segment)
                                if segment.delete_task_id.as_deref()
                                    == Some(delete_task_id.as_str()) =>
                            {
                                if segment.status != SegmentStatus::Deleted {
                                    segment.status = SegmentStatus::Deleted;
                                    segment.updated_ms = now;
                                    hour_marked = hour_marked.saturating_add(1);
                                    if segment.durable_indexed {
                                        durable_marked = durable_marked.saturating_add(1);
                                    }
                                } else {
                                    duplicate = duplicate.saturating_add(1);
                                }
                            }
                            Some(_segment) => {
                                duplicate = duplicate.saturating_add(1);
                            }
                            None => {
                                missing = missing.saturating_add(1);
                            }
                        }
                    }

                    if hour_marked > 0 {
                        hour.generation = next_generation();
                        hour.summary_cache = None;
                        if durable_marked > 0 {
                            mark_hour_hidx_dirty(hour);
                        }
                        hour.updated_ms = now;
                        marked = marked.saturating_add(hour_marked);

                        Some((
                            key.volume_id.clone(),
                            key.camera.clone(),
                            hour.volume_root.clone(),
                            hour_summary(hour),
                            durable_marked > 0,
                        ))
                    } else {
                        None
                    }
                });
                let summary = match summary {
                    Some(summary) => summary,
                    None => {
                        missing = missing.saturating_add(entries_len);
                        None
                    }
                };

                if let Some((volume_id, camera, volume_root, summary, hidx_dirty)) = summary {
                    if hidx_dirty {
                        hidx_changed.push(key.clone());
                    }
                    changed.push((volume_id, camera, volume_root, summary));
                }
            }

            for (volume_id, camera, volume_root, summary) in changed.drain(..) {
                put_camera_summary(
                    volume_id,
                    camera,
                    volume_root,
                    summary,
                    now,
                    TTL_PRESERVE_MS,
                );
            }

            let mut counters = ACTUAL_COUNTERS.lock().unwrap();
            counters.delete_done_segments = counters.delete_done_segments.saturating_add(marked);
            counters.duplicate_delete_skips =
                counters.duplicate_delete_skips.saturating_add(duplicate);
            counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(missing);
        });
        for key in hidx_changed.drain(..) {
            enqueue_hidx_materialization_for_key(&key);
        }
    }

    for (volume_id, camera, hour_key) in hour_entries {
        if mark_hour_deleted(
            volume_id,
            camera,
            hour_key,
            hidx_actual_tail_ttl_ms,
            cidx_actual_ttl_ms,
        ) {
            marked = marked.saturating_add(1);
        }
    }

    marked
}

pub fn mark_delete_failed(delete_task_id: String) -> u64 {
    mark_segments_by_task(delete_task_id, SegmentStatus::DeleteFailed)
}

pub fn mark_hour_deleted(
    volume_id: String,
    camera: String,
    hour_key: String,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> bool {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() {
        return false;
    }

    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };

    with_actual_ownership(vec![camera_key.clone()], vec![key.clone()], || {
        let now = now_ms();
        let generation = next_generation();
        let existing_hour = HIDX_STATE
            .entry(&key)
            .map(|entry| entry.lock().unwrap().clone());

        let camera_entry = CIDX_STATE.entry(&camera_key);
        let (existing_summary, camera_volume_root) = camera_entry
            .as_ref()
            .map(|entry| {
                let camera_state = entry.lock().unwrap();
                (
                    camera_state.hours.get(&hour_key).cloned(),
                    Some(camera_state.volume_root.clone()),
                )
            })
            .unwrap_or((None, None));
        let durable_indexed = existing_hour.as_ref().is_some_and(|hour| {
            hour.segments
                .values()
                .any(|segment| segment.durable_indexed)
        }) || existing_summary
            .as_ref()
            .is_some_and(|summary| summary.durable_indexed);
        let volume_root = existing_hour
            .as_ref()
            .map(|hour| hour.volume_root.clone())
            .or_else(|| camera_volume_root.clone())
            .unwrap_or_default();
        let hour_path = existing_hour
            .as_ref()
            .map(|hour| hour.hour_path.clone())
            .or_else(|| {
                existing_summary
                    .as_ref()
                    .map(|summary| summary.hour_path.clone())
            })
            .unwrap_or_default();
        let hidx_path = existing_hour
            .as_ref()
            .map(|hour| hour.hidx_path.clone())
            .unwrap_or_default();
        let layout = existing_hour
            .as_ref()
            .map(|hour| hour.layout)
            .or_else(|| existing_summary.as_ref().map(|summary| summary.layout))
            .unwrap_or(HIDX_LAYOUT_UNKNOWN);
        let deleted_hour_template = ActualHourState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
            volume_root: volume_root.clone(),
            hour_path: hour_path.clone(),
            hidx_path,
            layout,
            segments: Arc::new(HashMap::new()),
            generation,
            dirty_hidx: false,
            disk_generation: generation,
            disk_header: None,
            disk_synced: true,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: now,
            loaded_from: "delete_done".to_string(),
            expires_at_ms: expires_at(now, hidx_actual_tail_ttl_ms),
            is_head: false,
            deleted: true,
            updated_ms: now,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };
        HIDX_STATE.with_entry_mut(
            &key,
            || deleted_hour_template.clone(),
            |hour| {
                // The whole hour is deleted on disk: reset the entry to the tombstone state
                // regardless of what it held (fresh init entries are already identical).
                hour.volume_root = volume_root.clone();
                hour.hour_path = hour_path.clone();
                hour.layout = layout;
                hour.segments = Arc::new(HashMap::new());
                hour.generation = generation;
                hour.dirty_hidx = false;
                hour.disk_generation = generation;
                hour.disk_header = None;
                hour.disk_synced = true;
                hour.last_materialized_at_ms = now;
                hour.loaded_from = "delete_done".to_string();
                // A tombstone only needs to outlive in-flight delete acks and
                // short-term negative-cache reads; with the tail TTL unset
                // (0 = infinity) it must still expire or every retention-
                // deleted hour leaves a permanent entry.
                hour.expires_at_ms = expires_at(
                    now,
                    if hidx_actual_tail_ttl_ms > 0 {
                        hidx_actual_tail_ttl_ms
                    } else {
                        HIDX_DELETED_TOMBSTONE_DEFAULT_TTL_MS
                    },
                );
                hour.is_head = false;
                hour.deleted = true;
                hour.updated_ms = now;
                hour.summary_cache = None;
                hour.disk_mirror = None;
            },
        );
        HIDX_STATE.index(&key);

        if !volume_root.is_empty() || !hour_path.is_empty() {
            let summary = deleted_hour_summary(
                hour_key,
                hour_path.clone(),
                generation,
                generation,
                HidxMaterializationStatus::Materialized,
                durable_indexed,
                now,
                hidx_actual_tail_ttl_ms,
            );
            put_camera_summary(
                volume_id,
                camera,
                volume_root,
                summary,
                now,
                cidx_actual_ttl_ms,
            );
        }
        true
    })
}

pub fn cidx_restore_entries(entries: Vec<CidxRestoreEntryTerm>) -> u64 {
    let mut restored = 0_u64;
    let now = now_ms();

    for entry in entries {
        if !valid_cidx_restore_entry(&entry) {
            continue;
        }

        let camera_key = CameraKey {
            volume_id: entry.volume_id.clone(),
            camera: entry.camera.clone(),
        };

        let restore_volume_root = entry.volume_root.clone();
        CIDX_STATE.with_entry_mut(
            &camera_key,
            || ActualCameraState {
                volume_id: entry.volume_id.clone(),
                camera: entry.camera.clone(),
                volume_root: entry.volume_root.clone(),
                writer_id: String::new(),
                cidx_path: String::new(),
                hours: Arc::new(HashMap::new()),
                retention_hour_keys: BTreeSet::new(),
                deleted_hours: HashSet::new(),
                generation: 0,
                dirty_cidx: false,
                updated_while_materializing: false,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 0,
                disk_header: None,
                disk_synced: false,
                disk_baseline: DiskBaselineState::Unknown,
                last_materialized_at_ms: 0,
                updated_ms: now,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: None,
            },
            |camera_state| {
                ensure_cidx_disk_mirror_baseline(camera_state, now);

                let summary = HourSummary {
                    hour_key: entry.hour_key.clone(),
                    hour_path: entry.hour_path.clone(),
                    layout: HIDX_LAYOUT_UNKNOWN,
                    durable_indexed: true,
                    generation: entry.generation,
                    hidx_source_generation: entry.hidx_generation,
                    hidx_materialized_generation: entry.hidx_materialized_generation,
                    hidx_status: restore_hidx_status(&entry),
                    updated_ms: if entry.queued_ms > 0 {
                        entry.queued_ms
                    } else {
                        now
                    },
                    count: if entry.state == "deleted" {
                        0
                    } else {
                        entry.count
                    },
                    from_unix_ms: restore_optional_ms(entry.from_unix_ms),
                    to_unix_ms: restore_optional_ms(entry.to_unix_ms),
                    bytes: if entry.state == "deleted" {
                        0
                    } else {
                        entry.bytes
                    },
                    ranges: restore_ranges(&entry.ranges),
                    expires_at_ms: TTL_INFINITY_MS,
                };

                camera_state.volume_root = restore_volume_root.clone();
                camera_state.generation = camera_state.generation.max(entry.generation);

                if entry.state == "deleted" || summary.count == 0 {
                    camera_state.deleted_hours.insert(summary.hour_key.clone());
                } else {
                    camera_state.deleted_hours.remove(&summary.hour_key);
                }

                let summary_hour_key = summary.hour_key.clone();
                Arc::make_mut(&mut camera_state.hours).insert(summary_hour_key.clone(), summary);
                update_camera_retention_index(camera_state, &summary_hour_key);
                // Restored entries are pending-by-definition (they were queued and not yet
                // materialized); the materializer converges over-marked cameras by clearing
                // dirty when the delta against the mirror turns out empty.
                mark_camera_cidx_mutated(camera_state, now);
            },
        );
        enqueue_cidx_materialization_for_key(&camera_key);
        restored = restored.saturating_add(1);
    }

    restored
}

pub fn cidx_camera_snapshot_term<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    if volume_id.is_empty() || camera.is_empty() {
        return Term::map_new(env)
            .map_put("status", "not_found")?
            .map_put("source", "invalid");
    }

    let now = now_ms();
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&key);
    let _cidx_guard = cidx_lock.lock().unwrap();

    {
        CIDX_COUNTERS.actual_reads.fetch_add(1, Ordering::Relaxed);
        let needs_read = match CIDX_STATE.entry(&key) {
            Some(entry) => cidx_needs_disk_read(Some(&entry.lock().unwrap())),
            None => true,
        };
        if !needs_read {
            remember_camera_cidx_identity_for_key(
                &key,
                &volume_id,
                &camera,
                &volume_root,
                &cidx_path,
                "",
                now,
                cidx_actual_ttl_ms,
            );
            CIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
            if let Some(entry) = CIDX_STATE.entry(&key) {
                let camera_state = entry.lock().unwrap();
                return cidx_camera_snapshot_from_state_term(env, &camera_state);
            }
        }
        CIDX_COUNTERS.actual_misses.fetch_add(1, Ordering::Relaxed);
    }

    ensure_cidx_disk_baseline_known(
        key.clone(),
        volume_id.clone(),
        camera.clone(),
        volume_root,
        camera_path,
        cidx_path,
        now,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    );

    let Some(entry) = CIDX_STATE.entry(&CameraKey { volume_id, camera }) else {
        return Term::map_new(env)
            .map_put("status", "not_found")?
            .map_put("source", "cidx_actual");
    };
    let camera_state = entry.lock().unwrap();

    cidx_camera_snapshot_from_state_term(env, &camera_state)
}

pub fn cidx_latest_segment_unix_ms_by_camera_term<'a>(
    env: Env<'a>,
    camera_names: Vec<String>,
) -> NifResult<Term<'a>> {
    let requested = camera_names
        .into_iter()
        .filter(|camera| !camera.is_empty())
        .collect::<HashSet<_>>();

    if requested.is_empty() {
        return Ok(Term::map_new(env));
    }

    let mut latest_by_camera: HashMap<String, i64> = HashMap::new();
    {
        CIDX_COUNTERS
            .actual_reads
            .fetch_add(requested.len() as u64, Ordering::Relaxed);

        // Entries are visited one at a time off an Arc snapshot; cameras keep committing
        // concurrently instead of queueing behind this scan.
        for (key, entry) in CIDX_STATE.snapshot() {
            if !requested.contains(&key.camera) {
                continue;
            }

            let camera_state = entry.lock().unwrap();
            let Some(latest_ms) = cidx_camera_latest_segment_unix_ms(&camera_state) else {
                continue;
            };

            latest_by_camera
                .entry(camera_state.camera.clone())
                .and_modify(|existing| *existing = (*existing).max(latest_ms))
                .or_insert(latest_ms);
        }

        CIDX_COUNTERS
            .actual_hits
            .fetch_add(latest_by_camera.len() as u64, Ordering::Relaxed);
        CIDX_COUNTERS.actual_misses.fetch_add(
            requested.len().saturating_sub(latest_by_camera.len()) as u64,
            Ordering::Relaxed,
        );
    }

    let mut result = Term::map_new(env);
    for (camera, latest_ms) in latest_by_camera {
        result = result.map_put(camera, latest_ms)?;
    }
    Ok(result)
}

pub(crate) fn cidx_actual_snapshot_entries(
    volume_id: &str,
    camera: &str,
) -> Vec<CidxSnapshotEntry> {
    if volume_id.is_empty() || camera.is_empty() {
        return Vec::new();
    }

    let key = CameraKey {
        volume_id: volume_id.to_string(),
        camera: camera.to_string(),
    };
    let Some(entry) = CIDX_STATE.entry(&key) else {
        return Vec::new();
    };
    let camera_state = entry.lock().unwrap();

    let mut entries = camera_state
        .hours
        .values()
        .filter(|summary| {
            summary.durable_indexed
                && summary.count > 0
                && !camera_state.deleted_hours.contains(&summary.hour_key)
        })
        .map(|summary| CidxSnapshotEntry {
            hour_key: summary.hour_key.clone(),
            generation: summary.generation,
            from_unix_ms: summary.from_unix_ms,
            to_unix_ms: summary.to_unix_ms,
            segment_count: summary.count,
            bytes: summary.bytes,
        })
        .collect::<Vec<_>>();
    entries.sort_by(|left, right| left.hour_key.cmp(&right.hour_key));
    entries
}

fn cidx_camera_latest_segment_unix_ms(camera_state: &ActualCameraState) -> Option<i64> {
    camera_state
        .hours
        .values()
        .filter(|summary| {
            summary.durable_indexed
                && summary.count > 0
                && !camera_state.deleted_hours.contains(&summary.hour_key)
        })
        .filter_map(|summary| summary.to_unix_ms)
        .max()
}

pub fn cidx_ensure_camera_loaded(
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    if volume_id.is_empty() || camera.is_empty() {
        return false;
    }

    let now = now_ms();
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&key);
    let _cidx_guard = cidx_lock.lock().unwrap();

    {
        CIDX_COUNTERS.actual_reads.fetch_add(1, Ordering::Relaxed);
        let needs_read = match CIDX_STATE.entry(&key) {
            Some(entry) => cidx_needs_disk_read(Some(&entry.lock().unwrap())),
            None => true,
        };
        if !needs_read {
            remember_camera_cidx_identity_for_key(
                &key,
                &volume_id,
                &camera,
                &volume_root,
                &cidx_path,
                "",
                now,
                cidx_actual_ttl_ms,
            );
            CIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
            return true;
        }
        CIDX_COUNTERS.actual_misses.fetch_add(1, Ordering::Relaxed);
    }

    ensure_cidx_disk_baseline_known(
        key,
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        now,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    )
}

pub fn cidx_ensure_disk_baseline(
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    if volume_id.is_empty() || camera.is_empty() {
        return false;
    }

    let now = now_ms();
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&key);
    let _cidx_guard = cidx_lock.lock().unwrap();

    {
        CIDX_COUNTERS.actual_reads.fetch_add(1, Ordering::Relaxed);
        let needs_read = match CIDX_STATE.entry(&key) {
            Some(entry) => cidx_needs_disk_read(Some(&entry.lock().unwrap())),
            None => true,
        };
        if !needs_read {
            remember_camera_cidx_identity_for_key(
                &key,
                &volume_id,
                &camera,
                &volume_root,
                &cidx_path,
                "",
                now,
                cidx_actual_ttl_ms,
            );
        }
        let hit = CIDX_STATE.entry(&key).is_some_and(|entry| {
            let camera_state = entry.lock().unwrap();
            camera_state.disk_mirror.is_some() || !needs_cidx_disk_baseline(&camera_state)
        });
        if hit {
            CIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
            return true;
        }
        CIDX_COUNTERS.actual_misses.fetch_add(1, Ordering::Relaxed);
    }

    ensure_cidx_disk_baseline_known(
        key,
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        now,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    )
}

#[cfg(test)]
fn cidx_ack_materialized(
    volume_id: String,
    camera: String,
    generation: u64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    cidx_ack_materialized_with_header(volume_id, camera, generation, None, cidx_disk_mirror_ttl_ms)
}

#[cfg(test)]
fn cidx_ack_materialized_with_header(
    volume_id: String,
    camera: String,
    generation: u64,
    disk_header: Option<CidxHeader>,
    _cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let now = now_ms();
    let Some(entry) = CIDX_STATE.entry(&key) else {
        return false;
    };
    let mut camera_state = entry.lock().unwrap();
    let previous_actual_header = camera_state.disk_header.clone();
    let new_disk_header = if camera_state.disk_generation == 0 {
        let mut header = crate::cidx_empty_header();
        header.generation = generation;
        Some(header)
    } else {
        None
    };
    let header = disk_header
        .or_else(|| {
            camera_state
                .disk_mirror
                .as_ref()
                .map(|mirror| mirror.header.clone())
        })
        .or(previous_actual_header)
        .or(new_disk_header);
    let Some(header) = header else {
        return false;
    };

    // Simulates snapshot (tmp_copy taken; flag cleared) + a full write of the camera +
    // ack with no concurrent mutation — the flag-model equivalent of the old
    // compare-against-candidate-mirror helper.
    camera_state.materializing = false;
    camera_state.updated_while_materializing = false;
    camera_state.disk_generation = camera_state.disk_generation.max(generation);
    camera_state.disk_header = Some(header.clone());
    camera_state.last_materialized_at_ms = now;
    let candidate_mirror = cidx_synced_disk_mirror_from_camera(&camera_state, header, now);
    let _removed_tombstones =
        compact_camera_materialized_deleted_hours(&mut camera_state, Some(&candidate_mirror));
    camera_state.dirty_cidx = false;
    camera_state.disk_synced = true;
    camera_state.disk_mirror = None;
    CIDX_COUNTERS
        .materializer_acks
        .fetch_add(1, Ordering::Relaxed);
    true
}

#[cfg(test)]
fn cidx_synced_disk_mirror_from_camera(
    camera: &ActualCameraState,
    header: CidxHeader,
    now: i64,
) -> CidxDiskMirrorState {
    let hours = camera
        .hours
        .iter()
        .filter_map(|(hour_key, disk_summary)| {
            if disk_summary.count == 0 || camera.deleted_hours.contains(hour_key) {
                None
            } else {
                Some((hour_key.clone(), disk_summary.clone()))
            }
        })
        .collect::<HashMap<_, _>>();
    let bytes = hours
        .values()
        .fold(0_u64, |acc, summary| acc.saturating_add(summary.bytes));

    CidxDiskMirrorState {
        volume_id: camera.volume_id.clone(),
        camera: camera.camera.clone(),
        generation: header.generation,
        header,
        hours: Arc::new(hours),
        bytes,
        materialized_at_ms: now,
        expires_at_ms: expires_at(now, TTL_INFINITY_MS),
    }
}

pub fn hidx_ack_materialized(
    volume_id: String,
    camera: String,
    hour_key: String,
    generation: u64,
    disk_header: Option<HidxHeader>,
    _hidx_disk_mirror_ttl_ms: i64,
) -> bool {
    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();
    let now = now_ms();
    let Some(entry) = HIDX_STATE.entry(&key) else {
        return false;
    };
    let mut hour = entry.lock().unwrap();
    let previous_header = hour
        .disk_mirror
        .as_ref()
        .map(|mirror| mirror.header.clone())
        .or_else(|| hour.disk_header.clone());
    let disk_header = disk_header.or(previous_header);

    hour.disk_generation = hour.disk_generation.max(generation);
    if let Some(header) = disk_header {
        hour.disk_header = Some(header);
    }
    hour.last_materialized_at_ms = now;
    hour.dirty_hidx = hidx_hour_has_materializable_diff(&hour);
    hour.disk_synced = !hour.dirty_hidx;
    hour.disk_mirror = if hour.disk_synced {
        None
    } else {
        hidx_disk_mirror_from_hour(&hour, now, TTL_INFINITY_MS)
    };
    let still_dirty = hour.dirty_hidx;
    HIDX_COUNTERS
        .materializer_acks
        .fetch_add(1, Ordering::Relaxed);
    drop(hour);
    if still_dirty {
        // This external ack path bypasses the take/ack requeue protocol; keep the dirty
        // hour selectable.
        enqueue_hidx_materialization_for_key(&key);
    }
    true
}

fn hidx_materialize_pending(
    limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
) -> HidxMaterializeResult {
    let limit = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    let mut result = HidxMaterializeResult::default();
    let snapshot_started_ms = now_ms();
    let candidate_keys = {
        HIDX_COUNTERS
            .materializer_reads
            .fetch_add(1, Ordering::Relaxed);
        hidx_dirty_hour_keys_by_oldest_dirty(limit)
    };
    let candidate_snapshot_ms = elapsed_ms_since(snapshot_started_ms);
    result.timings.snapshot_ms = result
        .timings
        .snapshot_ms
        .saturating_add(candidate_snapshot_ms);

    let mut jobs = Vec::new();
    let mut skipped_non_prefix = 0_u64;
    let mut skipped_missing_seq = 0_u64;
    let mut failures = 0_u64;

    for key in candidate_keys {
        // Cold-load the on-disk baseline for hours the commit path deferred (Unknown /
        // LoadFailed). This is the fs::read that used to run inline on the commit NIF; it now
        // runs on the materializer thread, off the BEAM schedulers.
        //
        // We deliberately do NOT hold a per-hour/per-camera ownership lock across the read.
        // `ensure_hidx_disk_baseline_known` snapshots state under HIDX_STATE, drops it for the
        // fs::read, then re-locks and re-checks `hidx_needs_disk_read` before installing, and
        // `install_*` re-reads the live hour under the lock and merges the current committed
        // segments. Holding the ownership lock would make a concurrent commit for the same
        // {camera,hour} block on the disk read; without it, the worst case is a redundant load
        // cycle that self-heals on the next pass — never lost data. The single materializer
        // thread is the only caller, so no two cold-loads race for the same key.
        {
            let params = HIDX_STATE.entry(&key).and_then(|entry| {
                let hour = entry.lock().unwrap();
                hidx_needs_disk_read(Some(&hour)).then(|| {
                    (
                        hour.volume_id.clone(),
                        hour.camera.clone(),
                        hour.hour_key.clone(),
                        hour.volume_root.clone(),
                        hour.hour_path.clone(),
                        hour.hidx_path.clone(),
                    )
                })
            });
            if let Some((volume_id, camera, hour_key, volume_root, hour_path, hidx_path)) = params {
                ensure_hidx_disk_baseline_known(
                    key.clone(),
                    volume_id,
                    camera,
                    hour_key,
                    volume_root,
                    hour_path,
                    hidx_path,
                    hidx_actual_tail_ttl_ms,
                    hidx_disk_mirror_ttl_ms,
                    MATERIALIZER_CIDX_ACTUAL_TTL_MS.load(Ordering::Relaxed),
                    now_ms(),
                );
            }
        }

        let key_snapshot_started_ms = now_ms();
        let (snapshot, lock_wait_ms) =
            with_actual_ownership_measured(Vec::new(), vec![key.clone()], || {
                HIDX_STATE.entry(&key).and_then(|entry| {
                    let mut hour = entry.lock().unwrap();
                    // Another pass (scheduler thread vs drain NIF, racing on duplicate
                    // queue events) already snapshotted this hour: re-snapshotting would
                    // clear its updated_while_sync flag and let an OLDER write ack as
                    // synced. Skip; the in-flight pass acks/aborts with a requeue.
                    if hidx_syncing_in_flight(&hour) {
                        return None;
                    }
                    assign_missing_hidx_seq(&mut hour, now_ms());
                    if hour.dirty_hidx {
                        // tmp_copy moment: the snapshot below is an O(1) Arc clone; from
                        // here on any mutation flips hidx_updated_while_sync and the ack
                        // reads that flag.
                        hour.hidx_syncing = true;
                        hour.hidx_syncing_since_ms = now_ms();
                        hour.hidx_updated_while_sync = false;
                    }
                    let mirror = hour.disk_mirror.clone();
                    Some((hour.clone(), mirror))
                })
            });
        let key_snapshot_ms = elapsed_ms_since(key_snapshot_started_ms);
        result.timings.snapshot_ms = result.timings.snapshot_ms.saturating_add(key_snapshot_ms);
        result.timings.lock_wait_ms = result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
        let volume_stats = hidx_volume_stats_mut(&mut result, &key.volume_id);
        volume_stats.timings.snapshot_ms = volume_stats
            .timings
            .snapshot_ms
            .saturating_add(key_snapshot_ms);
        volume_stats.timings.lock_wait_ms = volume_stats
            .timings
            .lock_wait_ms
            .saturating_add(lock_wait_ms);

        let Some((hour, mirror)) = snapshot else {
            continue;
        };
        if !hour.dirty_hidx {
            continue;
        }

        match hidx_materialize_job(&key, &hour, mirror.as_ref()) {
            Ok(Some(job)) => jobs.push(job),
            Ok(None) => {
                let ack_started_ms = now_ms();
                let lock_wait_ms = mark_hidx_materialized_noop(&key, hour.hidx_syncing_since_ms);
                let ack_ms = elapsed_ms_since(ack_started_ms);
                result.skipped = result.skipped.saturating_add(1);
                result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                let volume_stats = hidx_volume_stats_mut(&mut result, &key.volume_id);
                volume_stats.skipped = volume_stats.skipped.saturating_add(1);
                volume_stats.timings.ack_ms = volume_stats.timings.ack_ms.saturating_add(ack_ms);
                volume_stats.timings.lock_wait_ms = volume_stats
                    .timings
                    .lock_wait_ms
                    .saturating_add(lock_wait_ms);
                skipped_non_prefix = skipped_non_prefix.saturating_add(1);
            }
            Err(reason) if reason == "hidx_materialize_missing_seq" => {
                let lock_wait_ms =
                    mark_hidx_materialization_aborted(&key, hour.hidx_syncing_since_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                skipped_missing_seq = skipped_missing_seq.saturating_add(1)
            }
            Err(_reason) => {
                let lock_wait_ms =
                    mark_hidx_materialization_aborted(&key, hour.hidx_syncing_since_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                failures = failures.saturating_add(1);
            }
        }
    }

    if skipped_non_prefix > 0 {
        HIDX_COUNTERS
            .materializer_skipped_non_prefix
            .fetch_add(skipped_non_prefix, Ordering::Relaxed);
    }
    if skipped_missing_seq > 0 {
        HIDX_COUNTERS
            .materializer_skipped_missing_seq
            .fetch_add(skipped_missing_seq, Ordering::Relaxed);
    }
    if failures > 0 {
        HIDX_COUNTERS
            .materializer_failures
            .fetch_add(failures, Ordering::Relaxed);
    }

    let jobs_result = materialize_hidx_jobs(jobs, hidx_disk_mirror_ttl_ms);
    merge_hidx_materialize_result(&mut result, jobs_result);
    if result.failed > 0 {
        HIDX_COUNTERS
            .materializer_failures
            .fetch_add(result.failed, Ordering::Relaxed);
    }
    result
}

fn materialize_hidx_jobs(
    jobs: Vec<HidxMaterializePlan>,
    hidx_disk_mirror_ttl_ms: i64,
) -> HidxMaterializeResult {
    let attempted = jobs.len() as u64;
    if jobs.is_empty() {
        return HidxMaterializeResult {
            attempted,
            ..HidxMaterializeResult::default()
        };
    }

    let worker_count = ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS.min(jobs.len()).max(1);
    if worker_count == 1 {
        let mut result = HidxMaterializeResult {
            attempted,
            ..HidxMaterializeResult::default()
        };
        for job in jobs {
            merge_hidx_materialize_result(
                &mut result,
                materialize_hidx_plan_batch(vec![job], hidx_disk_mirror_ttl_ms),
            );
        }
        return result;
    }

    let work = Arc::new(Mutex::new(VolumeLimitedWork::new(
        jobs,
        ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME,
    )));
    let (sender, receiver) = mpsc::channel();

    thread::scope(|scope| {
        for _worker in 0..worker_count {
            let work = Arc::clone(&work);
            let sender = sender.clone();
            scope.spawn(move || loop {
                let batch = {
                    let mut work = work.lock().unwrap();
                    work.take_batch_same_volume(HIDX_MATERIALIZER_RECOVERY_HINT_BATCH_LIMIT)
                };
                let Some(batch) = batch else {
                    break;
                };
                let volume_id = batch
                    .first()
                    .map(|job| job.volume_id().to_string())
                    .unwrap_or_default();
                let result = materialize_hidx_plan_batch(batch, hidx_disk_mirror_ttl_ms);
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

        let mut result = HidxMaterializeResult {
            attempted,
            ..HidxMaterializeResult::default()
        };
        for worker_result in receiver {
            merge_hidx_materialize_result(&mut result, worker_result);
        }
        result
    })
}

fn merge_hidx_materialize_result(result: &mut HidxMaterializeResult, next: HidxMaterializeResult) {
    result.written = result.written.saturating_add(next.written);
    result.skipped = result.skipped.saturating_add(next.skipped);
    result.failed = result.failed.saturating_add(next.failed);
    merge_hidx_job_types(&mut result.job_types, next.job_types);
    merge_hidx_timings(&mut result.timings, next.timings);
    for (volume_id, stats) in next.volume_stats {
        let target = hidx_volume_stats_mut(result, &volume_id);
        target.attempted = target.attempted.saturating_add(stats.attempted);
        target.written = target.written.saturating_add(stats.written);
        target.skipped = target.skipped.saturating_add(stats.skipped);
        target.failed = target.failed.saturating_add(stats.failed);
        merge_hidx_job_types(&mut target.job_types, stats.job_types);
        merge_hidx_timings(&mut target.timings, stats.timings);
    }
    for error in next.errors {
        if result.errors.len() < 16 {
            result.errors.push(error);
        }
    }
}

fn merge_hidx_job_types(target: &mut HidxMaterializeJobTypes, source: HidxMaterializeJobTypes) {
    target.append_attempted = target
        .append_attempted
        .saturating_add(source.append_attempted);
    target.append_written = target.append_written.saturating_add(source.append_written);
    target.append_failed = target.append_failed.saturating_add(source.append_failed);
    target.prefix_trim_attempted = target
        .prefix_trim_attempted
        .saturating_add(source.prefix_trim_attempted);
    target.prefix_trim_written = target
        .prefix_trim_written
        .saturating_add(source.prefix_trim_written);
    target.prefix_trim_failed = target
        .prefix_trim_failed
        .saturating_add(source.prefix_trim_failed);
    target.full_rewrite_attempted = target
        .full_rewrite_attempted
        .saturating_add(source.full_rewrite_attempted);
    target.full_rewrite_written = target
        .full_rewrite_written
        .saturating_add(source.full_rewrite_written);
    target.full_rewrite_failed = target
        .full_rewrite_failed
        .saturating_add(source.full_rewrite_failed);
}

fn hidx_record_append_attempt(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.append_attempted = result.job_types.append_attempted.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.append_attempted = stats.job_types.append_attempted.saturating_add(1);
}

fn hidx_record_append_written(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.append_written = result.job_types.append_written.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.append_written = stats.job_types.append_written.saturating_add(1);
}

fn hidx_record_append_failed(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.append_failed = result.job_types.append_failed.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.append_failed = stats.job_types.append_failed.saturating_add(1);
}

fn hidx_record_prefix_trim_attempt(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.prefix_trim_attempted =
        result.job_types.prefix_trim_attempted.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.prefix_trim_attempted = stats.job_types.prefix_trim_attempted.saturating_add(1);
}

fn hidx_record_prefix_trim_written(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.prefix_trim_written = result.job_types.prefix_trim_written.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.prefix_trim_written = stats.job_types.prefix_trim_written.saturating_add(1);
}

fn hidx_record_prefix_trim_failed(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.prefix_trim_failed = result.job_types.prefix_trim_failed.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.prefix_trim_failed = stats.job_types.prefix_trim_failed.saturating_add(1);
}

fn hidx_record_full_rewrite_attempt(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.full_rewrite_attempted =
        result.job_types.full_rewrite_attempted.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.full_rewrite_attempted =
        stats.job_types.full_rewrite_attempted.saturating_add(1);
}

fn hidx_record_full_rewrite_written(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.full_rewrite_written = result.job_types.full_rewrite_written.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.full_rewrite_written = stats.job_types.full_rewrite_written.saturating_add(1);
}

fn hidx_record_full_rewrite_failed(result: &mut HidxMaterializeResult, volume_id: &str) {
    result.job_types.full_rewrite_failed = result.job_types.full_rewrite_failed.saturating_add(1);
    let stats = hidx_volume_stats_mut(result, volume_id);
    stats.job_types.full_rewrite_failed = stats.job_types.full_rewrite_failed.saturating_add(1);
}

fn merge_hidx_timings(target: &mut HidxMaterializeTimings, source: HidxMaterializeTimings) {
    target.snapshot_ms = target.snapshot_ms.saturating_add(source.snapshot_ms);
    target.recovery_hint_ms = target
        .recovery_hint_ms
        .saturating_add(source.recovery_hint_ms);
    target.hidx_write_ms = target.hidx_write_ms.saturating_add(source.hidx_write_ms);
    target.ack_ms = target.ack_ms.saturating_add(source.ack_ms);
    target.lock_wait_ms = target.lock_wait_ms.saturating_add(source.lock_wait_ms);
}

fn hidx_volume_stats_mut<'a>(
    result: &'a mut HidxMaterializeResult,
    volume_id: &str,
) -> &'a mut HidxMaterializeVolumeStats {
    result
        .volume_stats
        .entry(volume_id.to_string())
        .or_insert_with(|| HidxMaterializeVolumeStats {
            volume_id: volume_id.to_string(),
            ..HidxMaterializeVolumeStats::default()
        })
}

fn hidx_plan_error(plan: &HidxMaterializePlan, reason: &str) -> String {
    match plan {
        HidxMaterializePlan::Append(job) => format!("{}:{}:{reason}", job.camera, job.hour_key),
        HidxMaterializePlan::PrefixTrim(job) => {
            format!("{}:{}:{reason}", job.camera, job.hour_key)
        }
        HidxMaterializePlan::FullRewrite(job) => {
            format!("{}:{}:{reason}", job.camera, job.hour_key)
        }
    }
}

fn materialize_hidx_plan_batch(
    plans: Vec<HidxMaterializePlan>,
    hidx_disk_mirror_ttl_ms: i64,
) -> HidxMaterializeResult {
    let mut result = HidxMaterializeResult::default();
    if plans.is_empty() {
        return result;
    }

    let mut ready_plans = Vec::new();

    if CIDX_RECOVERY_HINT_ENABLED.load(Ordering::Relaxed) {
        let recovery_hint_started_ms = now_ms();
        let mut frames = Vec::new();
        for plan in plans {
            let volume_id = plan.volume_id().to_string();
            hidx_volume_stats_mut(&mut result, &volume_id).attempted =
                hidx_volume_stats_mut(&mut result, &volume_id)
                    .attempted
                    .saturating_add(1);

            match build_hidx_recovery_hint_for_plan(&plan) {
                Ok(frame) => {
                    if let Some(frame) = frame {
                        frames.push(frame);
                    }
                    ready_plans.push(plan);
                }
                Err(reason) => {
                    let lock_wait_ms =
                        mark_hidx_materialization_aborted(plan.key(), plan.take_token_ms());
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    result.failed = result.failed.saturating_add(1);
                    hidx_volume_stats_mut(&mut result, &volume_id).failed =
                        hidx_volume_stats_mut(&mut result, &volume_id)
                            .failed
                            .saturating_add(1);
                    if result.errors.len() < 16 {
                        result.errors.push(hidx_plan_error(&plan, &reason));
                    }
                }
            }
        }

        let hint_build_ms = elapsed_ms_since(recovery_hint_started_ms);
        result.timings.recovery_hint_ms = result
            .timings
            .recovery_hint_ms
            .saturating_add(hint_build_ms);
        if let Some(plan) = ready_plans.first() {
            hidx_volume_stats_mut(&mut result, plan.volume_id())
                .timings
                .recovery_hint_ms = hidx_volume_stats_mut(&mut result, plan.volume_id())
                .timings
                .recovery_hint_ms
                .saturating_add(hint_build_ms);
        }

        let hint_write_started_ms = now_ms();
        if let Err(reason) = write_cidx_recovery_hint_batch(frames) {
            let hint_write_ms = elapsed_ms_since(hint_write_started_ms);
            result.timings.recovery_hint_ms = result
                .timings
                .recovery_hint_ms
                .saturating_add(hint_write_ms);
            for plan in ready_plans {
                let volume_id = plan.volume_id().to_string();
                let lock_wait_ms =
                    mark_hidx_materialization_aborted(plan.key(), plan.take_token_ms());
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                hidx_volume_stats_mut(&mut result, &volume_id)
                    .timings
                    .recovery_hint_ms = hidx_volume_stats_mut(&mut result, &volume_id)
                    .timings
                    .recovery_hint_ms
                    .saturating_add(hint_write_ms);
                result.failed = result.failed.saturating_add(1);
                hidx_volume_stats_mut(&mut result, &volume_id).failed =
                    hidx_volume_stats_mut(&mut result, &volume_id)
                        .failed
                        .saturating_add(1);
                if result.errors.len() < 16 {
                    result.errors.push(hidx_plan_error(&plan, &reason));
                }
            }
            return result;
        }
        let hint_write_ms = elapsed_ms_since(hint_write_started_ms);
        result.timings.recovery_hint_ms = result
            .timings
            .recovery_hint_ms
            .saturating_add(hint_write_ms);
        if let Some(plan) = ready_plans.first() {
            hidx_volume_stats_mut(&mut result, plan.volume_id())
                .timings
                .recovery_hint_ms = hidx_volume_stats_mut(&mut result, plan.volume_id())
                .timings
                .recovery_hint_ms
                .saturating_add(hint_write_ms);
        }
    } else {
        for plan in plans {
            let volume_id = plan.volume_id().to_string();
            hidx_volume_stats_mut(&mut result, &volume_id).attempted =
                hidx_volume_stats_mut(&mut result, &volume_id)
                    .attempted
                    .saturating_add(1);
            ready_plans.push(plan);
        }
    }

    for plan in ready_plans {
        merge_hidx_materialize_result(
            &mut result,
            materialize_hidx_plan_after_recovery_hint(plan, hidx_disk_mirror_ttl_ms),
        );
    }

    result
}

fn build_hidx_recovery_hint_for_plan(
    plan: &HidxMaterializePlan,
) -> Result<Option<CidxRecoveryHintFrame>, String> {
    match plan {
        HidxMaterializePlan::Append(job) => build_cidx_recovery_hint_frame(
            &job.volume_root,
            &job.volume_id,
            &job.camera,
            &job.hour_key,
            &job.hour_path,
            &job.hidx_path,
            job.generation,
            false,
        ),
        HidxMaterializePlan::PrefixTrim(job) => build_cidx_recovery_hint_frame(
            &job.volume_root,
            &job.volume_id,
            &job.camera,
            &job.hour_key,
            &job.hour_path,
            &job.hidx_path,
            job.generation,
            job.live_count == 0,
        ),
        HidxMaterializePlan::FullRewrite(job) => build_cidx_recovery_hint_frame(
            &job.volume_root,
            &job.volume_id,
            &job.camera,
            &job.hour_key,
            &job.hour_path,
            &job.hidx_path,
            job.generation,
            false,
        ),
    }
}

fn materialize_hidx_plan_after_recovery_hint(
    mut plan: HidxMaterializePlan,
    hidx_disk_mirror_ttl_ms: i64,
) -> HidxMaterializeResult {
    let mut result = HidxMaterializeResult::default();

    // Re-assert ownership right before the disk write and refresh the take
    // stamp: jobs queue behind serial per-volume execution, so a healthy
    // pass's tail jobs can outlive the rescue window measured from take
    // time. A job whose stamp no longer matches was rescued and re-taken —
    // drop it without acking; the rescuer owns the hour now.
    match hidx_reclaim_job_ownership(plan.key(), plan.take_token_ms()) {
        Some(token) => plan.set_take_token_ms(token),
        None => {
            HIDX_COUNTERS
                .materializer_stale_jobs
                .fetch_add(1, Ordering::Relaxed);
            result.skipped = result.skipped.saturating_add(1);
            let stats = hidx_volume_stats_mut(&mut result, plan.volume_id());
            stats.skipped = stats.skipped.saturating_add(1);
            return result;
        }
    }

    match plan {
        HidxMaterializePlan::Append(job) => {
            let volume_id = job.volume_id.clone();
            hidx_record_append_attempt(&mut result, &volume_id);
            let write_started_ms = now_ms();
            let materialized = materialize_hidx_append(&job, hidx_disk_mirror_ttl_ms);
            let write_ms = elapsed_ms_since(write_started_ms);
            result.timings.hidx_write_ms = result.timings.hidx_write_ms.saturating_add(write_ms);
            hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms = hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms
                .saturating_add(write_ms);

            match materialized {
                Ok(output) => {
                    let ack_started_ms = now_ms();
                    let lock_wait_ms = mark_hidx_append_materialized_job(job, output);
                    let ack_ms = elapsed_ms_since(ack_started_ms);
                    result.written = result.written.saturating_add(1);
                    hidx_record_append_written(&mut result, &volume_id);
                    result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    let stats = hidx_volume_stats_mut(&mut result, &volume_id);
                    stats.written = stats.written.saturating_add(1);
                    stats.timings.ack_ms = stats.timings.ack_ms.saturating_add(ack_ms);
                    stats.timings.lock_wait_ms =
                        stats.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                }
                Err(reason) => {
                    let lock_wait_ms =
                        mark_hidx_materialization_aborted(&job.key, job.take_token_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    result.failed = result.failed.saturating_add(1);
                    hidx_record_append_failed(&mut result, &volume_id);
                    hidx_volume_stats_mut(&mut result, &volume_id).failed =
                        hidx_volume_stats_mut(&mut result, &volume_id)
                            .failed
                            .saturating_add(1);
                    result
                        .errors
                        .push(format!("{}:{}:{}", job.camera, job.hour_key, reason));
                }
            }
        }
        HidxMaterializePlan::PrefixTrim(job) => {
            let volume_id = job.volume_id.clone();
            hidx_record_prefix_trim_attempt(&mut result, &volume_id);
            let write_started_ms = now_ms();
            let materialized = materialize_hidx_prefix_trim(&job, hidx_disk_mirror_ttl_ms);
            let write_ms = elapsed_ms_since(write_started_ms);
            result.timings.hidx_write_ms = result.timings.hidx_write_ms.saturating_add(write_ms);
            hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms = hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms
                .saturating_add(write_ms);

            match materialized {
                Ok(output) => {
                    let ack_started_ms = now_ms();
                    let lock_wait_ms = mark_hidx_materialized_job(job, output);
                    let ack_ms = elapsed_ms_since(ack_started_ms);
                    result.written = result.written.saturating_add(1);
                    hidx_record_prefix_trim_written(&mut result, &volume_id);
                    result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    let stats = hidx_volume_stats_mut(&mut result, &volume_id);
                    stats.written = stats.written.saturating_add(1);
                    stats.timings.ack_ms = stats.timings.ack_ms.saturating_add(ack_ms);
                    stats.timings.lock_wait_ms =
                        stats.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                }
                Err(reason) => {
                    let lock_wait_ms =
                        mark_hidx_materialization_aborted(&job.key, job.take_token_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    result.failed = result.failed.saturating_add(1);
                    hidx_record_prefix_trim_failed(&mut result, &volume_id);
                    hidx_volume_stats_mut(&mut result, &volume_id).failed =
                        hidx_volume_stats_mut(&mut result, &volume_id)
                            .failed
                            .saturating_add(1);
                    result
                        .errors
                        .push(format!("{}:{}:{}", job.camera, job.hour_key, reason));
                }
            }
        }
        HidxMaterializePlan::FullRewrite(job) => {
            let volume_id = job.volume_id.clone();
            hidx_record_full_rewrite_attempt(&mut result, &volume_id);
            let write_started_ms = now_ms();
            let materialized = materialize_hidx_full_rewrite(&job, hidx_disk_mirror_ttl_ms);
            let write_ms = elapsed_ms_since(write_started_ms);
            result.timings.hidx_write_ms = result.timings.hidx_write_ms.saturating_add(write_ms);
            hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms = hidx_volume_stats_mut(&mut result, &volume_id)
                .timings
                .hidx_write_ms
                .saturating_add(write_ms);

            match materialized {
                Ok(output) => {
                    let ack_started_ms = now_ms();
                    let lock_wait_ms = mark_hidx_full_materialized_job(job, output);
                    let ack_ms = elapsed_ms_since(ack_started_ms);
                    result.written = result.written.saturating_add(1);
                    hidx_record_full_rewrite_written(&mut result, &volume_id);
                    result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    let stats = hidx_volume_stats_mut(&mut result, &volume_id);
                    stats.written = stats.written.saturating_add(1);
                    stats.timings.ack_ms = stats.timings.ack_ms.saturating_add(ack_ms);
                    stats.timings.lock_wait_ms =
                        stats.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                }
                Err(reason) => {
                    let lock_wait_ms =
                        mark_hidx_materialization_aborted(&job.key, job.take_token_ms);
                    result.timings.lock_wait_ms =
                        result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                    result.failed = result.failed.saturating_add(1);
                    hidx_record_full_rewrite_failed(&mut result, &volume_id);
                    hidx_volume_stats_mut(&mut result, &volume_id).failed =
                        hidx_volume_stats_mut(&mut result, &volume_id)
                            .failed
                            .saturating_add(1);
                    result
                        .errors
                        .push(format!("{}:{}:{}", job.camera, job.hour_key, reason));
                }
            }
        }
    }

    result
}

/// Re-publish queue events for every ready-but-unqueued entry (see
/// ACTUAL_INDEX_SWEEP_INTERVAL_MS). Returns how many entries were (re)enqueued; a
/// consistently non-zero count under steady state indicates an enqueue-coverage bug.
fn sweep_hidx_materialization_candidates() -> u64 {
    let mut swept = 0_u64;
    for (key, entry) in HIDX_STATE.snapshot() {
        let ready = {
            let hour = entry.lock().unwrap();
            !hour.evicted && hidx_hour_ready_for_materialization(&hour)
        };
        if ready {
            enqueue_hidx_materialization_for_key(&key);
            swept = swept.saturating_add(1);
        }
    }
    swept
}

fn sweep_cidx_materialization_candidates() -> u64 {
    let mut swept = 0_u64;
    for (key, entry) in CIDX_STATE.snapshot() {
        let ready = {
            let camera = entry.lock().unwrap();
            !camera.evicted && cidx_camera_ready_for_materialization(&camera)
        };
        if ready {
            enqueue_cidx_materialization_for_key(&key);
            swept = swept.saturating_add(1);
        }
    }
    swept
}

fn hidx_dirty_hour_keys_by_oldest_dirty(limit: usize) -> Vec<HourKey> {
    hidx_dirty_hour_keys_from_queue(limit)
}

fn hidx_dirty_hour_keys_from_queue(limit: usize) -> Vec<HourKey> {
    if limit == 0 {
        return Vec::new();
    }

    let mut selected = Vec::new();
    let mut seen = HashSet::new();
    let receiver = HIDX_MATERIALIZATION_QUEUE.receiver.lock().unwrap();
    while selected.len() < limit {
        let event = match receiver.try_recv() {
            Ok(event) => event,
            Err(mpsc::TryRecvError::Empty | mpsc::TryRecvError::Disconnected) => break,
        };
        if seen.contains(&event.key) {
            continue;
        }
        let Some(entry) = event.entry.upgrade() else {
            continue;
        };
        let hour = entry.lock().unwrap();
        if hour.evicted
            || hour.updated_ms != event.updated_ms
            || !hidx_hour_ready_for_materialization(&hour)
        {
            continue;
        }
        seen.insert(event.key.clone());
        selected.push(event.key);
    }
    selected
}

/// In-flight only while the guard is YOUNG: a pass that died between take and ack stops
/// blocking selection after the rescue window.
fn hidx_syncing_in_flight(hour: &ActualHourState) -> bool {
    hour.hidx_syncing
        && now_ms().saturating_sub(hour.hidx_syncing_since_ms) < ACTUAL_INDEX_INFLIGHT_RESCUE_MS
}

fn cidx_materializing_in_flight(camera: &ActualCameraState) -> bool {
    camera.materializing
        && now_ms().saturating_sub(camera.materializing_since_ms) < ACTUAL_INDEX_INFLIGHT_RESCUE_MS
}

fn hidx_hour_ready_for_materialization(hour: &ActualHourState) -> bool {
    hour.dirty_hidx
        && !hidx_syncing_in_flight(hour)
        && (hour.disk_mirror.is_some()
            || matches!(
                hour.disk_baseline,
                // Unknown/LoadFailed hours are selected so the materializer can cold-load
                // their on-disk baseline off the BEAM schedulers (see hidx_materialize_pending).
                // Previously the commit path did this read inline; deferring it here means
                // these hours must now be materialization candidates or they would never sync.
                DiskBaselineState::KnownMissing
                    | DiskBaselineState::Unknown
                    | DiskBaselineState::LoadFailed
            ))
}

fn hidx_materializer_thread_loop() {
    HIDX_MATERIALIZER_SCHEDULER.ensure_started();

    let mut last_sweep_ms = now_ms();
    loop {
        let config = {
            let mut runtime = HIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();

            while !runtime.config.enabled {
                runtime = HIDX_MATERIALIZER_SCHEDULER.condvar.wait(runtime).unwrap();
            }

            let interval = Duration::from_millis(runtime.config.interval_ms.max(1));
            let (guard, _timeout) = HIDX_MATERIALIZER_SCHEDULER
                .condvar
                .wait_timeout(runtime, interval)
                .unwrap();
            runtime = guard;

            if !runtime.config.enabled {
                continue;
            }

            runtime.active = true;
            runtime.last_started_ms = now_ms();
            runtime.config
        };

        let started_ms = now_ms();
        if started_ms.saturating_sub(last_sweep_ms) >= ACTUAL_INDEX_SWEEP_INTERVAL_MS {
            last_sweep_ms = started_ms;
            let swept =
                std::panic::catch_unwind(sweep_hidx_materialization_candidates).unwrap_or(0);
            if swept > 0 {
                eprintln!("native hidx materializer sweep requeued {swept} orphaned dirty hours");
            }
        }
        // A panic inside one cycle (poisoned entry, arithmetic bug) must not silently kill
        // the only thread that writes indexes to disk; skip the cycle and keep running.
        let result = std::panic::catch_unwind(|| {
            hidx_materialize_pending(
                config.limit,
                config.hidx_actual_tail_ttl_ms,
                config.hidx_disk_mirror_ttl_ms,
            )
        })
        .unwrap_or_else(|_panic| {
            let mut result = HidxMaterializeResult::default();
            result.failed = result.failed.saturating_add(1);
            result
                .errors
                .push("hidx_materializer_cycle_panicked".to_string());
            result
        });
        let finished_ms = now_ms();

        let mut runtime = HIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();
        runtime.active = false;
        runtime.runs = runtime.runs.saturating_add(1);
        runtime.last_started_ms = started_ms;
        runtime.last_finished_ms = finished_ms;
        runtime.last_duration_ms = finished_ms.saturating_sub(started_ms);
        runtime.last_result = result;
    }
}

fn notify_hidx_materializer() {
    HIDX_MATERIALIZER_SCHEDULER.notify();
}

fn notify_cidx_materializer() {
    CIDX_MATERIALIZER_SCHEDULER.notify();
}

fn enqueue_hidx_materialization_entry(
    key: &HourKey,
    entry: &Arc<Mutex<ActualHourState>>,
    updated_ms: i64,
) {
    let _ = HIDX_MATERIALIZATION_QUEUE
        .sender
        .send(HidxMaterializationEvent {
            key: key.clone(),
            updated_ms,
            entry: Arc::downgrade(entry),
        });
    notify_hidx_materializer();
}

fn enqueue_hidx_materialization_for_key(key: &HourKey) {
    let Some(entry) = HIDX_STATE.entry(key) else {
        return;
    };
    let updated_ms = {
        let hour = entry.lock().unwrap();
        if hour.evicted || !hidx_hour_ready_for_materialization(&hour) {
            return;
        }
        hour.updated_ms
    };
    enqueue_hidx_materialization_entry(key, &entry, updated_ms);
}

fn enqueue_cidx_materialization_entry(
    key: &CameraKey,
    entry: &Arc<Mutex<ActualCameraState>>,
    updated_ms: i64,
) {
    let _ = CIDX_MATERIALIZATION_QUEUE
        .sender
        .send(CidxMaterializationEvent {
            key: key.clone(),
            updated_ms,
            entry: Arc::downgrade(entry),
        });
    notify_cidx_materializer();
}

fn enqueue_cidx_materialization_for_key(key: &CameraKey) {
    let Some(entry) = CIDX_STATE.entry(key) else {
        return;
    };
    let updated_ms = {
        let camera = entry.lock().unwrap();
        if camera.evicted || !cidx_camera_ready_for_materialization(&camera) {
            return;
        }
        camera.updated_ms
    };
    enqueue_cidx_materialization_entry(key, &entry, updated_ms);
}

pub fn configure_hidx_materializer(
    enabled: bool,
    interval_ms: u64,
    limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_recovery_hint_enabled: bool,
) {
    CIDX_RECOVERY_HINT_ENABLED.store(cidx_recovery_hint_enabled, Ordering::Relaxed);

    let next = HidxMaterializerConfig {
        enabled,
        interval_ms: interval_ms.max(1),
        limit,
        hidx_actual_tail_ttl_ms: normalize_ttl_ms(hidx_actual_tail_ttl_ms),
        hidx_disk_mirror_ttl_ms: normalize_ttl_ms(hidx_disk_mirror_ttl_ms),
    };

    let changed = {
        let mut runtime = HIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();
        if runtime.config == next {
            false
        } else {
            runtime.config = next;
            true
        }
    };

    if changed {
        HIDX_MATERIALIZER_SCHEDULER.notify();
    }
}

pub fn configure_cidx_materializer(enabled: bool, interval_ms: u64, limit: u64) {
    let next = CidxMaterializerConfig {
        enabled,
        interval_ms: interval_ms.max(1),
        limit,
    };

    let changed = {
        let mut runtime = CIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();
        if runtime.config == next {
            false
        } else {
            let now = now_ms();
            runtime.config = next;
            runtime.next_run_after_ms =
                now.saturating_add(duration_ms_i64(next.interval_ms.max(1)));
            true
        }
    };

    if changed {
        CIDX_MATERIALIZER_SCHEDULER.wake();
    }
}

fn cidx_materializer_thread_loop() {
    CIDX_MATERIALIZER_SCHEDULER.ensure_started();

    let mut last_sweep_ms = now_ms();
    loop {
        let config = {
            let mut runtime = CIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();

            loop {
                while !runtime.config.enabled {
                    runtime = CIDX_MATERIALIZER_SCHEDULER.condvar.wait(runtime).unwrap();
                }

                let now = now_ms();
                let next_run_after_ms = if runtime.next_run_after_ms <= 0 {
                    let next =
                        now.saturating_add(duration_ms_i64(runtime.config.interval_ms.max(1)));
                    runtime.next_run_after_ms = next;
                    next
                } else {
                    runtime.next_run_after_ms
                };

                if now < next_run_after_ms {
                    let wait_ms = next_run_after_ms.saturating_sub(now) as u64;
                    let (guard, _timeout) = CIDX_MATERIALIZER_SCHEDULER
                        .condvar
                        .wait_timeout(runtime, Duration::from_millis(wait_ms.max(1)))
                        .unwrap();
                    runtime = guard;
                    continue;
                }

                runtime.notified = false;
                runtime.active = true;
                runtime.last_started_ms = now;
                break runtime.config;
            }
        };

        let started_ms = now_ms();
        if started_ms.saturating_sub(last_sweep_ms) >= ACTUAL_INDEX_SWEEP_INTERVAL_MS {
            last_sweep_ms = started_ms;
            let swept =
                std::panic::catch_unwind(sweep_cidx_materialization_candidates).unwrap_or(0);
            if swept > 0 {
                eprintln!("native cidx materializer sweep requeued {swept} orphaned dirty cameras");
            }
        }
        let result = std::panic::catch_unwind(|| cidx_materialize_pending(config.limit))
            .unwrap_or_else(|_panic| {
                let mut result = CidxMaterializeResult::default();
                result.failed = result.failed.saturating_add(1);
                result
                    .errors
                    .push("cidx_materializer_cycle_panicked".to_string());
                result
            });
        let finished_ms = now_ms();

        let mut runtime = CIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap();
        runtime.active = false;
        runtime.runs = runtime.runs.saturating_add(1);
        runtime.last_started_ms = started_ms;
        runtime.last_finished_ms = finished_ms;
        runtime.last_duration_ms = finished_ms.saturating_sub(started_ms);
        runtime.next_run_after_ms =
            finished_ms.saturating_add(duration_ms_i64(runtime.config.interval_ms.max(1)));
        runtime.last_result = result;
    }
}

fn cidx_materialize_pending(limit: u64) -> CidxMaterializeResult {
    let limit = if limit == 0 {
        usize::MAX
    } else {
        limit as usize
    };

    let mut result = CidxMaterializeResult::default();
    let snapshot_started_ms = now_ms();
    let candidate_keys = {
        CIDX_COUNTERS
            .materializer_reads
            .fetch_add(1, Ordering::Relaxed);
        cidx_materializable_camera_keys_by_oldest_dirty(limit)
    };
    result.timings.snapshot_ms = result
        .timings
        .snapshot_ms
        .saturating_add(elapsed_ms_since(snapshot_started_ms));

    let mut jobs = Vec::new();
    let mut missing_path = 0_u64;
    let mut failures = 0_u64;
    let mut errors = Vec::new();

    for key in candidate_keys {
        // Cold-load the on-disk CIDX baseline for cameras the commit path deferred (Unknown /
        // LoadFailed). This is the fs::read the commit used to do inline; it now runs on the
        // materializer thread, off the BEAM schedulers. As with HIDX we do NOT hold an
        // ownership lock across the read: `ensure_cidx_disk_baseline_known` snapshots under
        // CIDX_STATE, drops it for the read, then re-locks and re-checks before installing,
        // and `install_cidx_*` merge into the existing camera (entry/or_insert) so committed
        // hour summaries are preserved. Worst case is a redundant load cycle that self-heals.
        {
            let params = CIDX_STATE.entry(&key).and_then(|entry| {
                let camera = entry.lock().unwrap();
                cidx_needs_disk_read(Some(&camera)).then(|| {
                    (
                        camera.volume_id.clone(),
                        camera.camera.clone(),
                        camera.volume_root.clone(),
                        camera.cidx_path.clone(),
                    )
                })
            });
            if let Some((volume_id, camera, volume_root, cidx_path)) = params {
                let camera_path = camera_path_from_volume_root(&volume_root, &camera);
                ensure_cidx_disk_baseline_known(
                    key.clone(),
                    volume_id,
                    camera,
                    volume_root,
                    camera_path,
                    cidx_path,
                    now_ms(),
                    MATERIALIZER_CIDX_ACTUAL_TTL_MS.load(Ordering::Relaxed),
                    TTL_INFINITY_MS,
                );
            }
        }

        let key_snapshot_started_ms = now_ms();
        let (snapshot, lock_wait_ms) =
            with_actual_ownership_measured(vec![key.clone()], Vec::new(), || {
                CIDX_STATE.entry(&key).and_then(|entry| {
                    let mut camera_state = entry.lock().unwrap();
                    // A concurrent pass already snapshotted this camera; re-snapshotting
                    // would clear its updated_while_materializing flag and let an OLDER
                    // write ack as synced.
                    if cidx_materializing_in_flight(&camera_state) {
                        return None;
                    }
                    // tmp_copy moment: an O(1) Arc-clone snapshot of the camera. From here
                    // on any mutation flips updated_while_materializing, and the ack reads
                    // that flag instead of comparing states. `materializing` keeps a second
                    // concurrent pass (drain NIF) from re-snapshotting mid-flight.
                    if camera_state.dirty_cidx {
                        camera_state.materializing = true;
                        camera_state.materializing_since_ms = now_ms();
                        camera_state.updated_while_materializing = false;
                    }
                    let mirror = camera_state.disk_mirror.clone();
                    Some((camera_state.clone(), mirror))
                })
            });
        let key_snapshot_ms = elapsed_ms_since(key_snapshot_started_ms);
        result.timings.snapshot_ms = result.timings.snapshot_ms.saturating_add(key_snapshot_ms);
        result.timings.lock_wait_ms = result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
        let volume_stats = cidx_volume_stats_mut(&mut result, &key.volume_id);
        volume_stats.timings.snapshot_ms = volume_stats
            .timings
            .snapshot_ms
            .saturating_add(key_snapshot_ms);
        volume_stats.timings.lock_wait_ms = volume_stats
            .timings
            .lock_wait_ms
            .saturating_add(lock_wait_ms);

        let Some((camera, mirror)) = snapshot else {
            continue;
        };
        if !camera.dirty_cidx {
            // The take did not stamp (already clean): running the job would
            // ack with a leftover token and count a phantom stale ack.
            continue;
        }

        match cidx_materialize_job(&key, &camera, mirror.as_ref()) {
            Ok(Some(job)) => jobs.push(job),
            Ok(None) => {
                let ack_started_ms = now_ms();
                let (acked, lock_wait_ms) =
                    mark_cidx_materialized_noop(&key, camera.materializing_since_ms);
                let ack_ms = elapsed_ms_since(ack_started_ms);
                result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                let volume_stats = cidx_volume_stats_mut(&mut result, &key.volume_id);
                volume_stats.timings.ack_ms = volume_stats.timings.ack_ms.saturating_add(ack_ms);
                volume_stats.timings.lock_wait_ms = volume_stats
                    .timings
                    .lock_wait_ms
                    .saturating_add(lock_wait_ms);
                if acked {
                    // A dirty marker with no file diff can happen after coalescing.
                    result.skipped = result.skipped.saturating_add(1);
                    cidx_volume_stats_mut(&mut result, &key.volume_id).skipped =
                        cidx_volume_stats_mut(&mut result, &key.volume_id)
                            .skipped
                            .saturating_add(1);
                }
            }
            Err(reason) if reason == "missing_cidx_path" => {
                let lock_wait_ms =
                    mark_cidx_materialization_aborted(&key, camera.materializing_since_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                missing_path = missing_path.saturating_add(1);
                cidx_volume_stats_mut(&mut result, &key.volume_id).missing_path =
                    cidx_volume_stats_mut(&mut result, &key.volume_id)
                        .missing_path
                        .saturating_add(1);
            }
            Err(reason) => {
                let lock_wait_ms =
                    mark_cidx_materialization_aborted(&key, camera.materializing_since_ms);
                result.timings.lock_wait_ms =
                    result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
                failures = failures.saturating_add(1);
                cidx_volume_stats_mut(&mut result, &key.volume_id).failed =
                    cidx_volume_stats_mut(&mut result, &key.volume_id)
                        .failed
                        .saturating_add(1);
                if errors.len() < 16 {
                    errors.push(format!("{}:{}:{reason}", key.volume_id, key.camera));
                }
            }
        }
    }

    if missing_path > 0 {
        CIDX_COUNTERS
            .materializer_missing_path
            .fetch_add(missing_path, Ordering::Relaxed);
    }
    if failures > 0 {
        CIDX_COUNTERS
            .materializer_failures
            .fetch_add(failures, Ordering::Relaxed);
    }

    result.attempted = jobs.len() as u64;
    result.failed = result.failed.saturating_add(failures);
    result.missing_path = result.missing_path.saturating_add(missing_path);
    result.errors = errors;
    if jobs.is_empty() {
        return result;
    }

    let written = materialize_cidx_jobs(jobs);
    let disk_failed = written.failed;
    merge_cidx_materialize_result(&mut result, written);
    if result.written > 0 {
        CIDX_COUNTERS
            .materializer_writes
            .fetch_add(result.written, Ordering::Relaxed);
    }
    if disk_failed > 0 {
        CIDX_COUNTERS
            .materializer_failures
            .fetch_add(disk_failed, Ordering::Relaxed);
    }

    result
}

/// Clears the in-flight guard after a job that never reached an ack (build error or disk
/// write failure); the camera stays dirty and is re-selected on the next pass.
// Ownership tokens for the take -> write -> ack protocol. The take stamps
// hidx_syncing_since_ms/materializing_since_ms; the stamp doubles as the
// pass's ownership token. A pass re-asserts it right before its disk write
// (jobs queue behind serial per-volume execution, so a stamp can age past
// the rescue window while the pass is perfectly healthy) and validates it
// at ack. A mismatch means the entry was rescued and re-taken by a newer
// pass: the stale pass must not touch the flags, and any disk write it
// completed raced the owner's with unknown on-disk ordering — the baseline
// gets poisoned so the next materialization re-reads the file instead of
// trusting a mirror that may not match it.

fn hidx_reclaim_job_ownership(key: &HourKey, take_token_ms: i64) -> Option<i64> {
    let (token, _lock_wait_ms) =
        with_actual_ownership_measured(Vec::new(), vec![key.clone()], || {
            HIDX_STATE.entry(key).and_then(|entry| {
                let mut hour = entry.lock().unwrap();
                if !hour.hidx_syncing || hour.hidx_syncing_since_ms != take_token_ms {
                    return None;
                }
                let now = now_ms();
                hour.hidx_syncing_since_ms = now;
                Some(now)
            })
        });
    token
}

fn cidx_reclaim_job_ownership(key: &CameraKey, take_token_ms: i64) -> Option<i64> {
    let (token, _lock_wait_ms) =
        with_actual_ownership_measured(vec![key.clone()], Vec::new(), || {
            CIDX_STATE.entry(key).and_then(|entry| {
                let mut camera = entry.lock().unwrap();
                if !camera.materializing || camera.materializing_since_ms != take_token_ms {
                    return None;
                }
                let now = now_ms();
                camera.materializing_since_ms = now;
                Some(now)
            })
        });
    token
}

fn hidx_hour_owned_by(hour: &ActualHourState, take_token_ms: i64) -> bool {
    hour.hidx_syncing && hour.hidx_syncing_since_ms == take_token_ms
}

fn cidx_camera_owned_by(camera: &ActualCameraState, take_token_ms: i64) -> bool {
    camera.materializing && camera.materializing_since_ms == take_token_ms
}

// A stale (rescued-away) pass finished a disk mutation. Returns should_requeue.
fn note_stale_hidx_disk_write(hour: &mut ActualHourState) -> bool {
    HIDX_COUNTERS
        .materializer_stale_acks
        .fetch_add(1, Ordering::Relaxed);
    if hour.hidx_syncing {
        // The rescuing pass is still in flight: force its ack to stay dirty
        // and leave the poison for it to consume.
        hour.hidx_updated_while_sync = true;
        hour.hidx_disk_contested = true;
        false
    } else {
        poison_hidx_disk_baseline(hour);
        true
    }
}

fn note_stale_cidx_disk_write(camera: &mut ActualCameraState) -> bool {
    CIDX_COUNTERS
        .materializer_stale_acks
        .fetch_add(1, Ordering::Relaxed);
    if camera.materializing {
        camera.updated_while_materializing = true;
        camera.cidx_disk_contested = true;
        false
    } else {
        poison_cidx_disk_baseline(camera);
        true
    }
}

fn poison_hidx_disk_baseline(hour: &mut ActualHourState) {
    hour.disk_baseline = DiskBaselineState::Unknown;
    hour.disk_header = None;
    hour.disk_mirror = None;
    hour.dirty_hidx = true;
    hour.disk_synced = false;
    hour.hidx_disk_contested = false;
}

fn poison_cidx_disk_baseline(camera: &mut ActualCameraState) {
    camera.disk_baseline = DiskBaselineState::Unknown;
    camera.disk_header = None;
    camera.disk_mirror = None;
    camera.dirty_cidx = true;
    camera.disk_synced = false;
    camera.cidx_disk_contested = false;
}

fn mark_cidx_materialization_aborted(key: &CameraKey, take_token_ms: i64) -> u64 {
    let (should_requeue, lock_wait_ms) =
        with_actual_ownership_measured(vec![key.clone()], Vec::new(), || {
            if let Some(entry) = CIDX_STATE.entry(key) {
                let mut camera = entry.lock().unwrap();
                if !cidx_camera_owned_by(&camera, take_token_ms) {
                    // An aborted patch may still have mutated blocks in place.
                    return note_stale_cidx_disk_write(&mut camera);
                }
                if camera.cidx_disk_contested {
                    poison_cidx_disk_baseline(&mut camera);
                }
                camera.materializing = false;
                return camera.dirty_cidx;
            }
            false
        });
    if should_requeue {
        enqueue_cidx_materialization_for_key(key);
    }
    lock_wait_ms
}

fn mark_cidx_materialized_noop(key: &CameraKey, take_token_ms: i64) -> (bool, u64) {
    let (result, lock_wait_ms) =
        with_actual_ownership_measured(vec![key.clone()], Vec::new(), || {
            let Some(entry) = CIDX_STATE.entry(key) else {
                return (false, false);
            };
            let mut camera = entry.lock().unwrap();
            if !cidx_camera_owned_by(&camera, take_token_ms) {
                // Nothing was written: a stale noop simply vanishes.
                CIDX_COUNTERS
                    .materializer_stale_acks
                    .fetch_add(1, Ordering::Relaxed);
                return (false, false);
            }
            if camera.cidx_disk_contested {
                // A stale pass patched the file while we concluded "no delta".
                poison_cidx_disk_baseline(&mut camera);
                camera.materializing = false;
                camera.updated_while_materializing = false;
                camera.last_materialized_at_ms = now_ms();
                return (false, true);
            }
            camera.materializing = false;
            // The snapshot produced no delta against the mirror. If nothing was mutated since
            // the snapshot either, actual == disk: converge and drop the mirror (the next
            // divergent commit recaptures it as an Arc-cheap copy of the pre-mutation state).
            if camera.updated_while_materializing {
                return (false, camera.dirty_cidx);
            }
            camera.dirty_cidx = false;
            camera.disk_synced = true;
            camera.last_materialized_at_ms = now_ms();
            camera.disk_mirror = None;
            CIDX_COUNTERS
                .materializer_acks
                .fetch_add(1, Ordering::Relaxed);
            (true, false)
        });
    let (acked, should_requeue) = result;
    if should_requeue {
        enqueue_cidx_materialization_for_key(key);
    }
    (acked, lock_wait_ms)
}

fn materialize_cidx_jobs(jobs: Vec<CidxMaterializeJob>) -> CidxMaterializeResult {
    let attempted = jobs.len() as u64;
    if jobs.is_empty() {
        return CidxMaterializeResult {
            attempted,
            ..CidxMaterializeResult::default()
        };
    }

    let worker_count = ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS.min(jobs.len()).max(1);
    if worker_count == 1 {
        let mut result = CidxMaterializeResult {
            attempted,
            ..CidxMaterializeResult::default()
        };
        for job in jobs {
            merge_cidx_materialize_result(&mut result, materialize_cidx_job_owned(job));
        }
        return result;
    }

    let work = Arc::new(Mutex::new(VolumeLimitedWork::new(
        jobs,
        ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME,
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
                let result = materialize_cidx_job_owned(job);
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

        let mut result = CidxMaterializeResult {
            attempted,
            ..CidxMaterializeResult::default()
        };
        for worker_result in receiver {
            merge_cidx_materialize_result(&mut result, worker_result);
        }
        result
    })
}

fn merge_cidx_materialize_result(result: &mut CidxMaterializeResult, next: CidxMaterializeResult) {
    result.written = result.written.saturating_add(next.written);
    result.skipped = result.skipped.saturating_add(next.skipped);
    result.failed = result.failed.saturating_add(next.failed);
    result.written_bytes = result.written_bytes.saturating_add(next.written_bytes);
    result.missing_path = result.missing_path.saturating_add(next.missing_path);
    merge_cidx_timings(&mut result.timings, next.timings);
    for (volume_id, stats) in next.volume_stats {
        let target = cidx_volume_stats_mut(result, &volume_id);
        target.attempted = target.attempted.saturating_add(stats.attempted);
        target.written = target.written.saturating_add(stats.written);
        target.skipped = target.skipped.saturating_add(stats.skipped);
        target.failed = target.failed.saturating_add(stats.failed);
        target.written_bytes = target.written_bytes.saturating_add(stats.written_bytes);
        target.missing_path = target.missing_path.saturating_add(stats.missing_path);
        merge_cidx_timings(&mut target.timings, stats.timings);
    }
    for error in next.errors {
        if result.errors.len() < 16 {
            result.errors.push(error);
        }
    }
}

fn merge_cidx_timings(target: &mut CidxMaterializeTimings, source: CidxMaterializeTimings) {
    target.snapshot_ms = target.snapshot_ms.saturating_add(source.snapshot_ms);
    target.patch_ms = target.patch_ms.saturating_add(source.patch_ms);
    target.ack_ms = target.ack_ms.saturating_add(source.ack_ms);
    target.lock_wait_ms = target.lock_wait_ms.saturating_add(source.lock_wait_ms);
}

fn cidx_volume_stats_mut<'a>(
    result: &'a mut CidxMaterializeResult,
    volume_id: &str,
) -> &'a mut CidxMaterializeVolumeStats {
    result
        .volume_stats
        .entry(volume_id.to_string())
        .or_insert_with(|| CidxMaterializeVolumeStats {
            volume_id: volume_id.to_string(),
            ..CidxMaterializeVolumeStats::default()
        })
}

fn materialize_cidx_job_owned(mut job: CidxMaterializeJob) -> CidxMaterializeResult {
    let mut result = CidxMaterializeResult {
        attempted: 1,
        ..CidxMaterializeResult::default()
    };
    cidx_volume_stats_mut(&mut result, &job.volume_id).attempted =
        cidx_volume_stats_mut(&mut result, &job.volume_id)
            .attempted
            .saturating_add(1);

    // See materialize_hidx_plan_after_recovery_hint: re-assert ownership and
    // refresh the take stamp before patching the file.
    let reclaim_key = CameraKey {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
    };
    match cidx_reclaim_job_ownership(&reclaim_key, job.take_token_ms) {
        Some(token) => job.take_token_ms = token,
        None => {
            CIDX_COUNTERS
                .materializer_stale_jobs
                .fetch_add(1, Ordering::Relaxed);
            result.skipped = result.skipped.saturating_add(1);
            cidx_volume_stats_mut(&mut result, &job.volume_id).skipped =
                cidx_volume_stats_mut(&mut result, &job.volume_id)
                    .skipped
                    .saturating_add(1);
            return result;
        }
    }
    let request = CidxNativeRequest {
        path: job.cidx_path.clone(),
        _volume_id: job.volume_id.clone(),
        _camera: job.camera.clone(),
        _writer_id: job.writer_id.clone(),
        deleted_hour_keys: job.deleted_hour_keys.clone(),
        updates: job.updates.clone(),
        disk_header: job.disk_header.clone(),
    };

    let patch_started_ms = now_ms();
    let patched = cidx_patch_one_owned(request);
    let patch_ms = elapsed_ms_since(patch_started_ms);
    result.timings.patch_ms = result.timings.patch_ms.saturating_add(patch_ms);
    cidx_volume_stats_mut(&mut result, &job.volume_id)
        .timings
        .patch_ms = cidx_volume_stats_mut(&mut result, &job.volume_id)
        .timings
        .patch_ms
        .saturating_add(patch_ms);

    match patched {
        Ok(patch) => {
            let written_bytes = patch.written_bytes;
            let ack_started_ms = now_ms();
            let (acked, lock_wait_ms) = mark_cidx_materialized_job(&job, patch);
            let ack_ms = elapsed_ms_since(ack_started_ms);
            result.timings.ack_ms = result.timings.ack_ms.saturating_add(ack_ms);
            result.timings.lock_wait_ms = result.timings.lock_wait_ms.saturating_add(lock_wait_ms);
            let stats = cidx_volume_stats_mut(&mut result, &job.volume_id);
            stats.timings.ack_ms = stats.timings.ack_ms.saturating_add(ack_ms);
            stats.timings.lock_wait_ms = stats.timings.lock_wait_ms.saturating_add(lock_wait_ms);
            if acked {
                result.written = result.written.saturating_add(1);
                result.written_bytes = result.written_bytes.saturating_add(written_bytes);
                let stats = cidx_volume_stats_mut(&mut result, &job.volume_id);
                stats.written = stats.written.saturating_add(1);
                stats.written_bytes = stats.written_bytes.saturating_add(written_bytes);
            } else {
                result.failed = result.failed.saturating_add(1);
                cidx_volume_stats_mut(&mut result, &job.volume_id).failed =
                    cidx_volume_stats_mut(&mut result, &job.volume_id)
                        .failed
                        .saturating_add(1);
                result
                    .errors
                    .push(format!("{}:{}:ack_failed", job.volume_id, job.camera));
            }
        }
        Err(reason) => {
            let key = CameraKey {
                volume_id: job.volume_id.clone(),
                camera: job.camera.clone(),
            };
            mark_cidx_materialization_aborted(&key, job.take_token_ms);
            result.failed = result.failed.saturating_add(1);
            cidx_volume_stats_mut(&mut result, &job.volume_id).failed =
                cidx_volume_stats_mut(&mut result, &job.volume_id)
                    .failed
                    .saturating_add(1);
            result
                .errors
                .push(format!("{}:{}:{reason:?}", job.volume_id, job.camera));
        }
    }

    result
}

pub fn drain_materializers_term<'a>(
    env: Env<'a>,
    timeout_ms: u64,
    hidx_limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_limit: u64,
) -> NifResult<Term<'a>> {
    let result = drain_materializers(
        timeout_ms,
        hidx_limit,
        hidx_actual_tail_ttl_ms,
        hidx_disk_mirror_ttl_ms,
        cidx_limit,
    );
    drain_result_term(env, &result)
}

fn drain_materializers(
    timeout_ms: u64,
    hidx_limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_limit: u64,
) -> ActualIndexDrainResult {
    let started_ms = now_ms();
    let timeout_ms = timeout_ms.min(i64::MAX as u64) as i64;
    let deadline_ms = started_ms.saturating_add(timeout_ms.max(0));
    let mut result = ActualIndexDrainResult::default();

    loop {
        let (pending_hidx, pending_cidx_cameras, pending_cidx_hours) =
            materializer_pending_counts();

        result.pending_hidx_dirty_hours = pending_hidx;
        result.pending_cidx_cameras = pending_cidx_cameras;
        result.pending_cidx_hours = pending_cidx_hours;

        if pending_hidx == 0 && pending_cidx_cameras == 0 && pending_cidx_hours == 0 {
            result.status = "ok";
            break;
        }

        result.runs = result.runs.saturating_add(1);
        let progress_before = drain_progress_count(&result);

        let hidx =
            hidx_materialize_pending(hidx_limit, hidx_actual_tail_ttl_ms, hidx_disk_mirror_ttl_ms);
        merge_hidx_drain_result(&mut result, hidx);

        let cidx = cidx_materialize_pending(cidx_limit);
        merge_cidx_drain_result(&mut result, cidx);

        let (pending_hidx, pending_cidx_cameras, pending_cidx_hours) =
            materializer_pending_counts();

        result.pending_hidx_dirty_hours = pending_hidx;
        result.pending_cidx_cameras = pending_cidx_cameras;
        result.pending_cidx_hours = pending_cidx_hours;

        if pending_hidx == 0 && pending_cidx_cameras == 0 && pending_cidx_hours == 0 {
            result.status = "ok";
            break;
        }

        if now_ms() >= deadline_ms {
            result.status = "timeout";
            break;
        }

        if drain_progress_count(&result) == progress_before {
            thread::sleep(Duration::from_millis(25));
        }
    }

    result.elapsed_ms = now_ms().saturating_sub(started_ms);
    result
}

fn materializer_pending_counts() -> (u64, u64, u64) {
    let pending_hidx = HIDX_STATE
        .snapshot()
        .into_iter()
        .filter(|(_key, entry)| hidx_hour_ready_for_materialization(&entry.lock().unwrap()))
        .count() as u64;

    let mut pending_cidx_cameras = 0_u64;
    let mut pending_cidx_hours = 0_u64;
    for (_key, entry) in CIDX_STATE.snapshot() {
        let camera = entry.lock().unwrap();
        if !cidx_camera_ready_for_materialization(&camera) {
            continue;
        }
        pending_cidx_cameras = pending_cidx_cameras.saturating_add(1);
        pending_cidx_hours = pending_cidx_hours.saturating_add(
            camera
                .hours
                .values()
                .filter(|summary| {
                    summary_is_materializable_against_mirror(
                        summary,
                        &camera,
                        camera.disk_mirror.as_ref(),
                    )
                })
                .count() as u64,
        );
    }

    (pending_hidx, pending_cidx_cameras, pending_cidx_hours)
}

fn merge_hidx_drain_result(result: &mut ActualIndexDrainResult, hidx: HidxMaterializeResult) {
    result.hidx_attempted = result.hidx_attempted.saturating_add(hidx.attempted);
    result.hidx_written = result.hidx_written.saturating_add(hidx.written);
    result.hidx_skipped = result.hidx_skipped.saturating_add(hidx.skipped);
    result.hidx_failed = result.hidx_failed.saturating_add(hidx.failed);
    append_drain_errors(&mut result.errors, hidx.errors);
}

fn merge_cidx_drain_result(result: &mut ActualIndexDrainResult, cidx: CidxMaterializeResult) {
    result.cidx_attempted = result.cidx_attempted.saturating_add(cidx.attempted);
    result.cidx_written = result.cidx_written.saturating_add(cidx.written);
    result.cidx_skipped = result.cidx_skipped.saturating_add(cidx.skipped);
    result.cidx_failed = result.cidx_failed.saturating_add(cidx.failed);
    result.cidx_written_bytes = result.cidx_written_bytes.saturating_add(cidx.written_bytes);
    result.cidx_missing_path = result.cidx_missing_path.saturating_add(cidx.missing_path);
    append_drain_errors(&mut result.errors, cidx.errors);
}

fn append_drain_errors(errors: &mut Vec<String>, next: Vec<String>) {
    for error in next {
        if errors.len() >= 16 {
            break;
        }
        errors.push(error);
    }
}

fn drain_progress_count(result: &ActualIndexDrainResult) -> u64 {
    result
        .hidx_written
        .saturating_add(result.hidx_skipped)
        .saturating_add(result.cidx_written)
        .saturating_add(result.cidx_skipped)
}

fn drain_result_term<'a>(env: Env<'a>, result: &ActualIndexDrainResult) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("status", result.status)?
        .map_put("runs", result.runs)?
        .map_put("elapsedMs", result.elapsed_ms)?
        .map_put("hidxAttempted", result.hidx_attempted)?
        .map_put("hidxWritten", result.hidx_written)?
        .map_put("hidxSkipped", result.hidx_skipped)?
        .map_put("hidxFailed", result.hidx_failed)?
        .map_put("cidxAttempted", result.cidx_attempted)?
        .map_put("cidxWritten", result.cidx_written)?
        .map_put("cidxSkipped", result.cidx_skipped)?
        .map_put("cidxFailed", result.cidx_failed)?
        .map_put("cidxWrittenBytes", result.cidx_written_bytes)?
        .map_put("cidxMissingPath", result.cidx_missing_path)?
        .map_put("pendingHidxDirtyHours", result.pending_hidx_dirty_hours)?
        .map_put("pendingCidxCameras", result.pending_cidx_cameras)?
        .map_put("pendingCidxHours", result.pending_cidx_hours)?
        .map_put("errors", result.errors.clone())
}

fn cidx_materializable_camera_keys_by_oldest_dirty(limit: usize) -> Vec<CameraKey> {
    cidx_materializable_camera_keys_from_queue(limit)
}

fn cidx_materializable_camera_keys_from_queue(limit: usize) -> Vec<CameraKey> {
    if limit == 0 {
        return Vec::new();
    }

    let mut selected = Vec::new();
    let mut seen = HashSet::new();
    let receiver = CIDX_MATERIALIZATION_QUEUE.receiver.lock().unwrap();
    while selected.len() < limit {
        let event = match receiver.try_recv() {
            Ok(event) => event,
            Err(mpsc::TryRecvError::Empty | mpsc::TryRecvError::Disconnected) => break,
        };
        if seen.contains(&event.key) {
            continue;
        }
        let Some(entry) = event.entry.upgrade() else {
            continue;
        };
        let camera = entry.lock().unwrap();
        if camera.evicted
            || camera.updated_ms != event.updated_ms
            || !cidx_camera_ready_for_materialization(&camera)
        {
            continue;
        }
        seen.insert(event.key.clone());
        selected.push(event.key);
    }
    selected
}

fn cidx_camera_ready_for_materialization(camera: &ActualCameraState) -> bool {
    camera.dirty_cidx
        && !cidx_materializing_in_flight(camera)
        && (camera.disk_mirror.is_some()
            || matches!(
                camera.disk_baseline,
                // Deferred-baseline cameras (Unknown/LoadFailed) and mirror-less KnownMissing
                // cameras must be selected so the materializer can cold-load their on-disk
                // baseline off the BEAM schedulers (see cidx_materialize_pending). The commit
                // path no longer loads it inline, so without this they would never sync.
                DiskBaselineState::KnownMissing
                    | DiskBaselineState::Unknown
                    | DiskBaselineState::LoadFailed
            ))
}

fn cidx_materialize_job(
    _key: &CameraKey,
    camera: &ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> Result<Option<CidxMaterializeJob>, &'static str> {
    if matches!(
        camera.disk_baseline,
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
    ) {
        return Err("unknown_cidx_disk_baseline");
    }

    if camera.cidx_path.is_empty() {
        return Err("missing_cidx_path");
    }

    let disk_header = mirror
        .map(|mirror| mirror.header.clone())
        .or_else(|| camera.disk_header.clone());

    if camera.disk_generation > 0 && disk_header.is_none() {
        return Err("missing_cidx_disk_header");
    }

    let mut deleted_hour_keys = Vec::new();
    let mut updates = Vec::new();

    for summary in camera.hours.values() {
        if !summary_is_materializable_against_mirror(summary, camera, mirror) {
            continue;
        }
        if summary.count == 0 || camera.deleted_hours.contains(&summary.hour_key) {
            deleted_hour_keys.push(summary.hour_key.clone());
        } else {
            updates.push(cidx_update_from_summary(summary));
        }
    }

    if deleted_hour_keys.is_empty() && updates.is_empty() {
        return Ok(None);
    }

    deleted_hour_keys.sort();
    updates.sort_by(|left, right| left.0.cmp(&right.0));

    Ok(Some(CidxMaterializeJob {
        take_token_ms: camera.materializing_since_ms,
        volume_id: camera.volume_id.clone(),
        camera: camera.camera.clone(),
        writer_id: camera.writer_id.clone(),
        cidx_path: camera.cidx_path.clone(),
        disk_header,
        deleted_hour_keys,
        updates,
    }))
}

fn cidx_update_from_summary(summary: &HourSummary) -> CidxNativeUpdate {
    let ranges = summary
        .ranges
        .iter()
        .filter(|range| range.duration > 0)
        .map(|range| (range.from as f64, range.duration as f64))
        .collect::<Vec<_>>();
    let count = u32::try_from(summary.count).unwrap_or(u32::MAX);
    let from_unix_ms = summary.from_unix_ms.unwrap_or(HIDX_NIL_I64);
    let to_unix_ms = summary.to_unix_ms.unwrap_or(HIDX_NIL_I64);

    (
        summary.hour_key.clone(),
        (
            summary.generation,
            from_unix_ms,
            to_unix_ms,
            to_unix_ms,
            count,
            summary.bytes,
            false,
            ranges,
        ),
    )
}

fn mark_cidx_materialized_job(job: &CidxMaterializeJob, result: CidxPatchResult) -> (bool, u64) {
    let key = CameraKey {
        volume_id: job.volume_id.clone(),
        camera: job.camera.clone(),
    };
    let now = now_ms();
    let disk_header = result.disk_header.clone();

    let ((acked, requeue_now), lock_wait_ms) =
        with_actual_ownership_measured(vec![key.clone()], Vec::new(), || {
            let Some(entry) = CIDX_STATE.entry(&key) else {
                // See the HIDX detached ack: evicted mid-flight, count only.
                CIDX_COUNTERS
                    .materializer_stale_acks
                    .fetch_add(1, Ordering::Relaxed);
                return (false, false);
            };
            let mut camera_state = entry.lock().unwrap();

            if !cidx_camera_owned_by(&camera_state, job.take_token_ms) {
                // Rescued away mid-patch: our in-place block writes raced the
                // rescuing pass's with unknown ordering. The write itself
                // landed and the episode is fully handled — acked=true keeps
                // the caller from reporting a phantom ack_failed failure
                // (acked=false means the entry vanished, as before the token
                // protocol).
                return (true, note_stale_cidx_disk_write(&mut camera_state));
            }
            if camera_state.cidx_disk_contested {
                poison_cidx_disk_baseline(&mut camera_state);
                camera_state.materializing = false;
                camera_state.updated_while_materializing = false;
                camera_state.last_materialized_at_ms = now;
                CIDX_COUNTERS
                    .materializer_acks
                    .fetch_add(1, Ordering::Relaxed);
                return (true, true);
            }

            // tmp_copy -> disk: what the write left on disk is exactly the previous mirror
            // with the job's delta applied (O(changed hours) in-place Arc delta).
            let written_mirror = cidx_disk_mirror_from_materialized_job(
                job,
                disk_header.clone(),
                camera_state.disk_mirror.take(),
                now,
                TTL_INFINITY_MS,
            );

            camera_state.materializing = false;
            camera_state.disk_generation = disk_header.generation;
            camera_state.disk_header = Some(disk_header);
            camera_state.last_materialized_at_ms = now;
            let _removed_tombstones =
                compact_camera_materialized_deleted_hours(&mut camera_state, Some(&written_mirror));

            // The ack is a FLAG read, not a state comparison: updated_while_materializing was
            // cleared when the job snapshot (tmp_copy) was taken and is set by every mutation.
            // Clear => actual == tmp_copy == disk: synced, and the mirror is dropped (the next
            // divergent commit recaptures it Arc-cheaply). Set => the write raced a mutation:
            // stay dirty and keep the just-written state as the disk mirror for the next diff.
            if camera_state.updated_while_materializing {
                camera_state.dirty_cidx = true;
                camera_state.disk_synced = false;
                camera_state.disk_mirror = Some(written_mirror);
            } else {
                camera_state.dirty_cidx = false;
                camera_state.disk_synced = true;
                camera_state.disk_mirror = None;
            }
            CIDX_COUNTERS
                .materializer_acks
                .fetch_add(1, Ordering::Relaxed);
            (true, false)
        });
    if requeue_now {
        enqueue_cidx_materialization_for_key(&key);
    }
    if acked {
        let should_requeue = CIDX_STATE.entry(&key).is_some_and(|entry| {
            let camera = entry.lock().unwrap();
            camera.dirty_cidx && !camera.materializing
        });
        if should_requeue {
            enqueue_cidx_materialization_for_key(&key);
        }
    }
    (acked, lock_wait_ms)
}

fn cidx_materializer_runtime_to_term<'a>(
    env: Env<'a>,
    runtime: &CidxMaterializerRuntime,
) -> NifResult<Term<'a>> {
    let last_timings = cidx_materializer_timings_term(env, &runtime.last_result.timings)?;
    let last_volume_stats =
        cidx_materializer_volume_stats_term(env, &runtime.last_result.volume_stats)?;

    Term::map_new(env)
        .map_put("enabled", runtime.config.enabled)?
        .map_put("active", runtime.active)?
        .map_put(
            "threadStarted",
            CIDX_MATERIALIZER_SCHEDULER
                .thread_started
                .load(Ordering::SeqCst),
        )?
        .map_put("intervalMs", runtime.config.interval_ms)?
        .map_put("limit", runtime.config.limit)?
        .map_put("notified", runtime.notified)?
        .map_put("nextRunAfterMs", runtime.next_run_after_ms)?
        .map_put(
            "nextRunInMs",
            runtime.next_run_after_ms.saturating_sub(now_ms()),
        )?
        .map_put("maxWorkers", ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS as u64)?
        .map_put(
            "maxWorkersPerVolume",
            ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME as u64,
        )?
        .map_put("runs", runtime.runs)?
        .map_put("lastStartedMs", runtime.last_started_ms)?
        .map_put("lastFinishedMs", runtime.last_finished_ms)?
        .map_put("lastDurationMs", runtime.last_duration_ms)?
        .map_put("lastAttempted", runtime.last_result.attempted)?
        .map_put("lastWritten", runtime.last_result.written)?
        .map_put("lastSkipped", runtime.last_result.skipped)?
        .map_put("lastFailed", runtime.last_result.failed)?
        .map_put("lastWrittenBytes", runtime.last_result.written_bytes)?
        .map_put("lastMissingPath", runtime.last_result.missing_path)?
        .map_put("lastSnapshotMs", runtime.last_result.timings.snapshot_ms)?
        .map_put("lastPatchMs", runtime.last_result.timings.patch_ms)?
        .map_put("lastAckMs", runtime.last_result.timings.ack_ms)?
        .map_put("lastLockWaitMs", runtime.last_result.timings.lock_wait_ms)?
        .map_put("lastTimings", last_timings)?
        .map_put("lastVolumeStats", last_volume_stats)?
        .map_put("lastErrors", runtime.last_result.errors.clone())
}

fn cidx_materializer_timings_term<'a>(
    env: Env<'a>,
    timings: &CidxMaterializeTimings,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("snapshotMs", timings.snapshot_ms)?
        .map_put("patchMs", timings.patch_ms)?
        .map_put("ackMs", timings.ack_ms)?
        .map_put("lockWaitMs", timings.lock_wait_ms)
}

fn cidx_materializer_volume_stats_term<'a>(
    env: Env<'a>,
    volume_stats: &HashMap<String, CidxMaterializeVolumeStats>,
) -> NifResult<Term<'a>> {
    let mut stats = volume_stats.values().collect::<Vec<_>>();
    stats.sort_by(|left, right| left.volume_id.cmp(&right.volume_id));
    let terms = stats
        .into_iter()
        .map(|stats| {
            Term::map_new(env)
                .map_put("volumeId", stats.volume_id.clone())?
                .map_put("attempted", stats.attempted)?
                .map_put("written", stats.written)?
                .map_put("skipped", stats.skipped)?
                .map_put("failed", stats.failed)?
                .map_put("writtenBytes", stats.written_bytes)?
                .map_put("missingPath", stats.missing_path)?
                .map_put(
                    "timings",
                    cidx_materializer_timings_term(env, &stats.timings)?,
                )
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

pub fn note_legacy_direct_usage(kind: String) {
    let mut state = ACTUAL_COUNTERS.lock().unwrap();
    match kind.as_str() {
        "camera_read" => state.legacy_camera_reads = state.legacy_camera_reads.saturating_add(1),
        "camera_write" => state.legacy_camera_writes = state.legacy_camera_writes.saturating_add(1),
        "write" => state.legacy_direct_writes = state.legacy_direct_writes.saturating_add(1),
        _ => state.legacy_direct_reads = state.legacy_direct_reads.saturating_add(1),
    }
}

fn hidx_materialize_job(
    key: &HourKey,
    hour: &ActualHourState,
    mirror: Option<&HidxDiskMirrorState>,
) -> Result<Option<HidxMaterializePlan>, String> {
    if matches!(
        hour.disk_baseline,
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
    ) {
        return Err("hidx_materialize_unknown_disk_baseline".to_string());
    }

    if hour.hidx_path.is_empty() {
        return Err("hidx_materialize_missing_path".to_string());
    }

    let mut segments = hour
        .segments
        .values()
        .filter(|segment| segment.durable_indexed)
        .collect::<Vec<_>>();
    if segments.is_empty() {
        return Ok(None);
    }
    segments.sort_by(|left, right| {
        (left.hidx_seq, left.unix_ms, &left.segment_id).cmp(&(
            right.hidx_seq,
            right.unix_ms,
            &right.segment_id,
        ))
    });

    let has_disk_header = mirror.is_some() || hour.disk_header.is_some();
    if !has_disk_header && matches!(hour.disk_baseline, DiskBaselineState::Present) {
        return Err("hidx_materialize_missing_mirror".to_string());
    }

    if segments.iter().any(|segment| segment.hidx_seq == 0) {
        if !has_disk_header {
            return hidx_full_materialize_job(key, hour);
        }
        return Err("hidx_materialize_missing_seq".to_string());
    }

    if !has_disk_header {
        return hidx_full_materialize_job(key, hour);
    }

    let disk_header = hidx_materialize_disk_header(hour, mirror)?;
    let append_segments = segments
        .iter()
        .copied()
        .filter(|segment| {
            segment.status == SegmentStatus::Present && segment.hidx_seq > disk_header.record_count
        })
        .collect::<Vec<_>>();
    let has_deleted = segments
        .iter()
        .any(|segment| segment.status == SegmentStatus::Deleted);

    if !append_segments.is_empty() {
        if has_deleted || !hidx_append_segments_are_contiguous(&disk_header, &append_segments) {
            return hidx_full_materialize_job(key, hour);
        }
        return hidx_append_materialize_job(key, hour, disk_header, append_segments);
    }

    let deleted_count = segments
        .iter()
        .take_while(|segment| segment.status == SegmentStatus::Deleted)
        .count();

    if deleted_count == 0 {
        if has_deleted {
            return hidx_full_materialize_job(key, hour);
        }
        return Ok(None);
    }

    let deleted_segment_ids = segments[..deleted_count]
        .iter()
        .map(|segment| segment.segment_id.clone())
        .collect::<Vec<_>>();
    let materialized_segments = segments[deleted_count..].to_vec();
    let deleted_count = deleted_count as u64;
    let live_count = materialized_segments.len() as u64;
    if hidx_prefix_trim_validation_error(&disk_header, deleted_count, live_count).is_some() {
        return hidx_full_materialize_job(key, hour);
    }

    let coverage_bitmap =
        hidx_coverage_bitmap_for_segments(&hour.hour_key, &materialized_segments)?;
    let disk_segments = materialized_segments
        .iter()
        .map(|segment| HidxDiskMirrorSegment {
            segment_id: segment.segment_id.clone(),
            path: segment.path.clone(),
            unix_ms: segment.unix_ms,
            duration_ms: segment.duration_ms,
            bytes: segment.bytes,
            hidx_seq: segment.hidx_seq,
        })
        .collect::<Vec<_>>();

    Ok(Some(HidxMaterializePlan::PrefixTrim(HidxMaterializeJob {
        key: key.clone(),
        take_token_ms: hour.hidx_syncing_since_ms,
        volume_id: hour.volume_id.clone(),
        volume_root: hour.volume_root.clone(),
        camera: hour.camera.clone(),
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        hidx_path: hour.hidx_path.clone(),
        generation: hour.generation,
        disk_header,
        deleted_count,
        live_count,
        bytes_total: materialized_segments
            .iter()
            .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes)),
        from_unix_ms: materialized_segments.first().map(|segment| segment.unix_ms),
        to_unix_ms: materialized_segments.last().map(|segment| segment.unix_ms),
        latest_segment_unix_ms: materialized_segments.last().map(|segment| segment.unix_ms),
        coverage_bitmap,
        deleted_segment_ids,
        disk_segments,
        is_head: hour.is_head,
        expires_at_ms: hour.expires_at_ms,
    })))
}

fn hidx_prefix_trim_validation_error(
    previous: &HidxHeader,
    deleted_count: u64,
    live_count: u64,
) -> Option<&'static str> {
    if (previous.flags & HIDX_HEADER_FLAG_HAS_DELETED_FILENAMES) != 0 {
        return Some("hidx_materialize_deleted_filenames_present");
    }
    if deleted_count == 0 {
        return Some("hidx_materialize_no_prefix");
    }
    if deleted_count > previous.live_count {
        return Some("hidx_materialize_deleted_count_overflow");
    }

    let expected_live = previous.live_count.saturating_sub(deleted_count);
    if live_count != expected_live {
        return Some("hidx_materialize_live_count_mismatch");
    }

    None
}

fn hidx_append_segments_are_contiguous(
    disk_header: &HidxHeader,
    append_segments: &[&SegmentRecord],
) -> bool {
    let mut expected = disk_header.record_count.saturating_add(1);
    for segment in append_segments {
        if segment.hidx_seq != expected {
            return false;
        }
        expected = expected.saturating_add(1);
    }
    true
}

fn hidx_append_materialize_job(
    key: &HourKey,
    hour: &ActualHourState,
    disk_header: HidxHeader,
    append_segments: Vec<&SegmentRecord>,
) -> Result<Option<HidxMaterializePlan>, String> {
    let mut materialized_segments = hour
        .segments
        .values()
        .filter(|segment| segment.durable_indexed && segment.status == SegmentStatus::Present)
        .collect::<Vec<_>>();
    materialized_segments.sort_by(|left, right| {
        (left.hidx_seq, left.unix_ms, &left.segment_id).cmp(&(
            right.hidx_seq,
            right.unix_ms,
            &right.segment_id,
        ))
    });

    let coverage_bitmap =
        hidx_coverage_bitmap_for_segments(&hour.hour_key, &materialized_segments)?;
    let bytes_total = materialized_segments
        .iter()
        .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes));
    let disk_segments = materialized_segments
        .iter()
        .map(|segment| HidxDiskMirrorSegment {
            segment_id: segment.segment_id.clone(),
            path: segment.path.clone(),
            unix_ms: segment.unix_ms,
            duration_ms: segment.duration_ms,
            bytes: segment.bytes,
            hidx_seq: segment.hidx_seq,
        })
        .collect::<Vec<_>>();
    let append_full_segments = append_segments
        .iter()
        .map(|segment| hidx_full_segment_from_record(segment))
        .collect::<Vec<_>>();

    Ok(Some(HidxMaterializePlan::Append(
        HidxAppendMaterializeJob {
            key: key.clone(),
            take_token_ms: hour.hidx_syncing_since_ms,
            volume_id: hour.volume_id.clone(),
            volume_root: hour.volume_root.clone(),
            camera: hour.camera.clone(),
            hour_key: hour.hour_key.clone(),
            hour_path: hour.hour_path.clone(),
            hidx_path: hour.hidx_path.clone(),
            layout: hour.layout,
            generation: hour.generation,
            disk_header,
            segments: append_full_segments,
            live_count: materialized_segments.len() as u64,
            bytes_total,
            from_unix_ms: materialized_segments.first().map(|segment| segment.unix_ms),
            to_unix_ms: materialized_segments.last().map(|segment| segment.unix_ms),
            latest_segment_unix_ms: materialized_segments.last().map(|segment| segment.unix_ms),
            coverage_bitmap,
            disk_segments,
            is_head: hour.is_head,
            expires_at_ms: hour.expires_at_ms,
        },
    )))
}

fn hidx_full_segment_from_record(segment: &SegmentRecord) -> HidxFullSegment {
    HidxFullSegment {
        segment_id: segment.segment_id.clone(),
        path: segment.path.clone(),
        filename: hidx_segment_filename(&segment.path, &segment.segment_id),
        unix_ms: segment.unix_ms,
        has_duration: segment.has_duration,
        duration_ms: segment.duration_ms,
        duration_exact: segment.duration_exact,
        duration_from_wall_clock: segment.duration_from_wall_clock,
        bytes: segment.bytes,
        layout: segment.layout,
        init_byterange: segment.init_byterange.clone(),
        segment_byterange: segment.segment_byterange.clone(),
        base_decode_time: segment.base_decode_time,
        fragment_count: segment.fragment_count,
        init_signature: segment.init_signature.clone(),
        seq: segment.hidx_seq,
    }
}

fn hidx_materialize_disk_header(
    hour: &ActualHourState,
    mirror: Option<&HidxDiskMirrorState>,
) -> Result<HidxHeader, String> {
    let header = mirror
        .map(|mirror| mirror.header.clone())
        .or_else(|| hour.disk_header.clone())
        .ok_or_else(|| "hidx_materialize_missing_mirror".to_string())?;

    Ok(header)
}

fn hidx_full_materialize_job(
    key: &HourKey,
    hour: &ActualHourState,
) -> Result<Option<HidxMaterializePlan>, String> {
    let mut present = hour
        .segments
        .values()
        .filter(|segment| segment.durable_indexed && segment.status == SegmentStatus::Present)
        .collect::<Vec<_>>();
    if present.is_empty() {
        return Ok(None);
    }

    present.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });

    let coverage_bitmap = hidx_coverage_bitmap_for_segments(&hour.hour_key, &present)?;
    let bytes_total = present
        .iter()
        .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes));
    let from_unix_ms = present.first().map(|segment| segment.unix_ms);
    let to_unix_ms = present.last().map(|segment| segment.unix_ms);
    let latest_segment_unix_ms = to_unix_ms;
    let segments = present
        .iter()
        .enumerate()
        .map(|(index, segment)| HidxFullSegment {
            segment_id: segment.segment_id.clone(),
            path: segment.path.clone(),
            filename: hidx_segment_filename(&segment.path, &segment.segment_id),
            unix_ms: segment.unix_ms,
            has_duration: segment.has_duration,
            duration_ms: segment.duration_ms,
            duration_exact: segment.duration_exact,
            duration_from_wall_clock: segment.duration_from_wall_clock,
            bytes: segment.bytes,
            layout: segment.layout,
            init_byterange: segment.init_byterange.clone(),
            segment_byterange: segment.segment_byterange.clone(),
            base_decode_time: segment.base_decode_time,
            fragment_count: segment.fragment_count,
            init_signature: segment.init_signature.clone(),
            seq: (index as u64).saturating_add(2),
        })
        .collect::<Vec<_>>();

    Ok(Some(HidxMaterializePlan::FullRewrite(
        HidxFullMaterializeJob {
            key: key.clone(),
            take_token_ms: hour.hidx_syncing_since_ms,
            volume_id: hour.volume_id.clone(),
            volume_root: hour.volume_root.clone(),
            camera: hour.camera.clone(),
            hour_key: hour.hour_key.clone(),
            hour_path: hour.hour_path.clone(),
            hidx_path: hour.hidx_path.clone(),
            layout: hour.layout,
            generation: hour.generation,
            segments,
            bytes_total,
            from_unix_ms,
            to_unix_ms,
            latest_segment_unix_ms,
            coverage_bitmap,
            is_head: hour.is_head,
            expires_at_ms: hour.expires_at_ms,
        },
    )))
}

fn materialize_hidx_prefix_trim(
    job: &HidxMaterializeJob,
    hidx_disk_mirror_ttl_ms: i64,
) -> Result<HidxMaterializedOutput, String> {
    let previous = &job.disk_header;

    if let Some(reason) =
        hidx_prefix_trim_validation_error(previous, job.deleted_count, job.live_count)
    {
        return Err(reason.to_string());
    }

    let deleted_through_seq = hidx_prefix_trim_deleted_through_seq(previous, job.deleted_count)?;
    let now_unix = now_ms() / 1_000;
    let header = HidxHeader {
        slot: hidx_next_slot(previous.slot),
        generation: job
            .generation
            .max(previous.generation.saturating_add(1))
            .max(next_generation()),
        committed_offset: previous.committed_offset,
        record_count: previous.record_count,
        live_count: job.live_count,
        deleted_through_seq,
        created_at_unix: previous.created_at_unix,
        updated_at_unix: now_unix,
        from_unix_ms: job.from_unix_ms,
        to_unix_ms: job.to_unix_ms,
        latest_segment_unix_ms: job.latest_segment_unix_ms,
        bytes_total: job.bytes_total,
        flags: previous.flags,
        layout: previous.layout,
        coverage_bitmap: job.coverage_bitmap,
    };
    let superblock = encode_hidx_superblock(&header)?;
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexWrite,
        &job.volume_id,
        superblock.len(),
        std::ptr::null(),
    );
    let file = fs::OpenOptions::new()
        .write(true)
        .open(&job.hidx_path)
        .map_err(|error| format!("hidx_materialize_open_failed:{error}"))?;
    write_all_at(&file, &superblock, hidx_superblock_offset(header.slot))
        .map_err(|error| format!("hidx_materialize_patch_failed:{error}"))?;
    let written_mirror =
        hidx_disk_mirror_from_prefix_job(job, header.clone(), now_ms(), hidx_disk_mirror_ttl_ms);
    Ok(HidxMaterializedOutput {
        header,
        written_mirror,
    })
}

fn materialize_hidx_append(
    job: &HidxAppendMaterializeJob,
    hidx_disk_mirror_ttl_ms: i64,
) -> Result<HidxMaterializedOutput, String> {
    if job.segments.is_empty() {
        return Err("hidx_append_empty".to_string());
    }

    let previous = &job.disk_header;
    let mut frames = Vec::new();
    for segment in &job.segments {
        frames.extend_from_slice(&encode_hidx_segment_frame(segment)?);
    }

    let next_offset = previous
        .committed_offset
        .saturating_add(frames.len() as u64);
    let now_unix = now_ms() / 1_000;
    let header = HidxHeader {
        slot: hidx_next_slot(previous.slot),
        generation: job
            .generation
            .max(previous.generation.saturating_add(1))
            .max(next_generation()),
        committed_offset: next_offset,
        record_count: previous
            .record_count
            .saturating_add(job.segments.len() as u64),
        live_count: job.live_count,
        deleted_through_seq: previous.deleted_through_seq,
        created_at_unix: previous.created_at_unix,
        updated_at_unix: now_unix,
        from_unix_ms: hidx_min_optional_i64(previous.from_unix_ms, job.from_unix_ms),
        to_unix_ms: hidx_max_optional_i64(previous.to_unix_ms, job.to_unix_ms),
        latest_segment_unix_ms: hidx_max_optional_i64(
            previous.latest_segment_unix_ms,
            job.latest_segment_unix_ms,
        ),
        bytes_total: job.bytes_total,
        flags: previous.flags,
        layout: hidx_merge_layout(previous.layout, job.layout),
        coverage_bitmap: job.coverage_bitmap,
    };

    let superblock = encode_hidx_superblock(&header)?;
    // Materializer disk IO goes through the native gateway (IndexWrite, weight below
    // ArchiveWrite/ArchiveCommit) so index patch bursts appear in the same ledger that
    // arbitrates segment writes instead of saturating the disks invisibly.
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexWrite,
        &job.volume_id,
        frames.len().saturating_add(superblock.len()),
        std::ptr::null(),
    );
    let file = fs::OpenOptions::new()
        .write(true)
        .open(&job.hidx_path)
        .map_err(|error| format!("hidx_append_open_failed:{error}"))?;
    write_all_at(&file, &frames, previous.committed_offset)
        .map_err(|error| format!("hidx_append_write_failed:{error}"))?;
    write_all_at(&file, &superblock, hidx_superblock_offset(header.slot))
        .map_err(|error| format!("hidx_append_superblock_failed:{error}"))?;
    let written_mirror =
        hidx_disk_mirror_from_append_job(job, header.clone(), now_ms(), hidx_disk_mirror_ttl_ms);
    Ok(HidxMaterializedOutput {
        header,
        written_mirror,
    })
}

fn materialize_hidx_full_rewrite(
    job: &HidxFullMaterializeJob,
    hidx_disk_mirror_ttl_ms: i64,
) -> Result<HidxMaterializedOutput, String> {
    if job.segments.is_empty() {
        return Err("hidx_full_rewrite_empty".to_string());
    }

    if let Some(parent) = Path::new(&job.hidx_path).parent() {
        fs::create_dir_all(parent).map_err(|error| format!("hidx_full_mkdir_failed:{error}"))?;
    }

    let created_at_unix = job
        .from_unix_ms
        .map(|unix_ms| unix_ms / 1_000)
        .unwrap_or_else(|| now_ms() / 1_000);
    let updated_at_unix = now_ms() / 1_000;
    let metadata_frame =
        encode_hidx_metadata_frame(1, &job.camera, &job.hour_key, job.layout, created_at_unix)?;
    let mut segment_frames = Vec::new();
    for segment in &job.segments {
        segment_frames.push(encode_hidx_segment_frame(segment)?);
    }
    let records_len = metadata_frame
        .len()
        .saturating_add(segment_frames.iter().map(Vec::len).sum::<usize>());
    let committed_offset = HIDX_RECORDS_OFFSET.saturating_add(records_len);
    let generation = job.generation.max(next_generation());
    let header = HidxHeader {
        slot: 0,
        generation,
        committed_offset: committed_offset as u64,
        record_count: (job.segments.len() as u64).saturating_add(1),
        live_count: job.segments.len() as u64,
        deleted_through_seq: 0,
        created_at_unix,
        updated_at_unix,
        from_unix_ms: job.from_unix_ms,
        to_unix_ms: job.to_unix_ms,
        latest_segment_unix_ms: job.latest_segment_unix_ms,
        bytes_total: job.bytes_total,
        flags: 0,
        layout: job.layout,
        coverage_bitmap: job.coverage_bitmap,
    };

    let superblock = encode_hidx_superblock(&header)?;
    let mut body = Vec::with_capacity(committed_offset);
    body.extend_from_slice(&superblock);
    body.resize(HIDX_RECORDS_OFFSET, 0);
    body.extend_from_slice(&metadata_frame);
    for frame in segment_frames {
        body.extend_from_slice(&frame);
    }

    let tmp_path = format!("{}.tmp.{}", job.hidx_path, generation);
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexWrite,
        &job.volume_id,
        body.len(),
        std::ptr::null(),
    );
    fs::write(&tmp_path, body).map_err(|error| format!("hidx_full_write_failed:{error}"))?;
    if let Err(error) = fs::rename(&tmp_path, &job.hidx_path) {
        let _ = fs::remove_file(&tmp_path);
        return Err(format!("hidx_full_rename_failed:{error}"));
    }

    let written_mirror =
        hidx_disk_mirror_from_full_job(job, header.clone(), now_ms(), hidx_disk_mirror_ttl_ms);
    Ok(HidxMaterializedOutput {
        header,
        written_mirror,
    })
}

fn mark_hidx_materialized_detached<F>(
    key: HourKey,
    take_token_ms: i64,
    output: HidxMaterializedOutput,
    update_hour: F,
) -> u64
where
    F: FnOnce(&mut ActualHourState, bool),
{
    let now = now_ms();

    let (should_requeue, lock_wait_ms) =
        with_actual_ownership_measured(Vec::new(), vec![key.clone()], || {
            let Some(entry) = HIDX_STATE.entry(&key) else {
                // The entry was evicted while our write was in flight: the
                // contest cannot be recorded against state anymore, only
                // counted. The rescue-window eviction hold makes this need a
                // pass stalled past the window twice over.
                HIDX_COUNTERS
                    .materializer_stale_acks
                    .fetch_add(1, Ordering::Relaxed);
                return false;
            };
            let mut hour_guard = entry.lock().unwrap();
            let hour = &mut *hour_guard;

            if !hidx_hour_owned_by(hour, take_token_ms) {
                // Rescued away mid-write: a newer pass owns the hour (or already
                // finished). Our bytes may sit over its newer write on disk.
                return note_stale_hidx_disk_write(hour);
            }
            if hour.hidx_disk_contested {
                // A stale pass's write raced ours on disk with unknown ordering:
                // do not install what we think we wrote as the baseline.
                poison_hidx_disk_baseline(hour);
                hour.hidx_syncing = false;
                hour.hidx_updated_while_sync = false;
                hour.last_materialized_at_ms = now;
                HIDX_COUNTERS
                    .materializer_writes
                    .fetch_add(1, Ordering::Relaxed);
                HIDX_COUNTERS
                    .materializer_acks
                    .fetch_add(1, Ordering::Relaxed);
                return true;
            }

            // The 3-copy ack: the flag says whether the actual changed since the tmp_copy
            // snapshot. Clear => synced, mirror dropped; set => stay dirty and the just-
            // written state becomes the new disk mirror.
            let updated_while_sync = hour.hidx_updated_while_sync;
            update_hour(hour, updated_while_sync);
            hour.disk_generation = output.header.generation;
            hour.disk_header = Some(output.header);
            hour.last_materialized_at_ms = now;
            if updated_while_sync {
                hour.dirty_hidx = true;
                hour.disk_synced = false;
                hour.disk_mirror = Some(output.written_mirror);
            } else {
                hour.dirty_hidx = false;
                hour.disk_synced = true;
                hour.disk_mirror = None;
            }
            hour.hidx_syncing = false;
            hour.hidx_updated_while_sync = false;

            HIDX_COUNTERS
                .materializer_writes
                .fetch_add(1, Ordering::Relaxed);
            HIDX_COUNTERS
                .materializer_acks
                .fetch_add(1, Ordering::Relaxed);
            updated_while_sync && hour.dirty_hidx && !hour.hidx_syncing
        });
    if should_requeue {
        enqueue_hidx_materialization_for_key(&key);
    }
    lock_wait_ms
}

fn mark_hidx_materialized_noop(key: &HourKey, take_token_ms: i64) -> u64 {
    let now = now_ms();

    let (should_requeue, lock_wait_ms) =
        with_actual_ownership_measured(Vec::new(), vec![key.clone()], || {
            let Some(entry) = HIDX_STATE.entry(key) else {
                return false;
            };
            let mut hour = entry.lock().unwrap();
            if !hidx_hour_owned_by(&hour, take_token_ms) {
                // Nothing was written: a stale noop simply vanishes.
                HIDX_COUNTERS
                    .materializer_stale_acks
                    .fetch_add(1, Ordering::Relaxed);
                return false;
            }
            if hour.hidx_disk_contested {
                // A stale pass wrote to disk while we concluded "no delta":
                // the mirror can no longer be trusted.
                poison_hidx_disk_baseline(&mut hour);
                hour.hidx_syncing = false;
                hour.hidx_updated_while_sync = false;
                hour.last_materialized_at_ms = now;
                return true;
            }
            if hour.hidx_updated_while_sync {
                hour.dirty_hidx = true;
                hour.disk_synced = false;
            } else {
                hour.dirty_hidx = false;
                hour.disk_synced = true;
                hour.disk_mirror = None;
            }
            hour.hidx_syncing = false;
            hour.hidx_updated_while_sync = false;
            hour.last_materialized_at_ms = now;
            HIDX_COUNTERS
                .materializer_acks
                .fetch_add(1, Ordering::Relaxed);
            hour.dirty_hidx && !hour.hidx_syncing
        });
    if should_requeue {
        enqueue_hidx_materialization_for_key(key);
    }
    lock_wait_ms
}

fn mark_hidx_materialization_aborted(key: &HourKey, take_token_ms: i64) -> u64 {
    let (should_requeue, lock_wait_ms) =
        with_actual_ownership_measured(Vec::new(), vec![key.clone()], || {
            let Some(entry) = HIDX_STATE.entry(key) else {
                return false;
            };
            let mut hour = entry.lock().unwrap();
            if !hidx_hour_owned_by(&hour, take_token_ms) {
                // An aborted write may still have mutated the file (partial
                // append), so treat it like a stale disk write.
                return note_stale_hidx_disk_write(&mut hour);
            }
            if hour.hidx_updated_while_sync {
                hour.dirty_hidx = true;
                hour.disk_synced = false;
            }
            if hour.hidx_disk_contested {
                poison_hidx_disk_baseline(&mut hour);
            }
            hour.hidx_syncing = false;
            hour.hidx_updated_while_sync = false;
            hour.dirty_hidx
        });
    if should_requeue {
        enqueue_hidx_materialization_for_key(key);
    }
    lock_wait_ms
}

fn mark_hidx_materialized_job(job: HidxMaterializeJob, output: HidxMaterializedOutput) -> u64 {
    let key = job.key.clone();
    let take_token_ms = job.take_token_ms;
    let deleted_segment_ids = job.deleted_segment_ids.clone();
    mark_hidx_materialized_detached(key, take_token_ms, output, move |hour, _updated_while_sync| {
        for segment_id in &deleted_segment_ids {
            if matches!(
                hour.segments.get(segment_id).map(|segment| segment.status),
                Some(SegmentStatus::Deleted)
            ) {
                Arc::make_mut(&mut hour.segments).remove(segment_id);
                hour.summary_cache = None;
            }
        }
    })
}

fn mark_hidx_append_materialized_job(
    job: HidxAppendMaterializeJob,
    output: HidxMaterializedOutput,
) -> u64 {
    mark_hidx_materialized_detached(job.key, job.take_token_ms, output, |_hour, _updated_while_sync| {})
}

fn mark_hidx_full_materialized_job(
    job: HidxFullMaterializeJob,
    output: HidxMaterializedOutput,
) -> u64 {
    let rewritten_segments = job
        .segments
        .iter()
        .map(|segment| (segment.segment_id.clone(), segment.seq))
        .collect::<HashMap<_, _>>();
    mark_hidx_materialized_detached(job.key, job.take_token_ms, output, move |hour, updated_while_sync| {
        if !updated_while_sync {
            Arc::make_mut(&mut hour.segments).retain(|segment_id, segment| {
                segment.status == SegmentStatus::Present
                    && rewritten_segments.contains_key(segment_id)
            });
            hour.summary_cache = None;
        }
        for (segment_id, hidx_seq) in &rewritten_segments {
            if let Some(segment) = Arc::make_mut(&mut hour.segments).get_mut(segment_id) {
                segment.hidx_seq = *hidx_seq;
            }
        }
    })
}

pub fn stats_term_with_ttl<'a>(
    env: Env<'a>,
    ttl_config: ActualIndexTtlConfig,
) -> NifResult<Term<'a>> {
    let now = now_ms();
    prune_state(now);
    compact_materialized_deleted_hours();
    enforce_actual_index_limits(now, ttl_config);

    // Every section is built off a one-pass aggregates walk over an Arc snapshot of its
    // domain: no domain is ever frozen, entries are locked one at a time, so a stats poll
    // never queues commits or materializer acks behind it.
    let (hidx_actual, hidx_disk, hidx_materializer) = {
        let aggregates = collect_hidx_domain_aggregates(now);
        (
            hidx_actual_stats(env, &aggregates, ttl_config)?,
            hidx_disk_mirror_stats(env, &aggregates, ttl_config)?,
            hidx_materializer_stats(env, &aggregates)?,
        )
    };
    let (cidx_actual, cidx_disk, cidx_materializer) = {
        // One shared aggregates walk feeds all three CIDX sections; the domain is never
        // frozen — entries are locked one at a time off an Arc snapshot.
        let aggregates = collect_cidx_domain_aggregates(now);
        (
            cidx_actual_stats(env, &aggregates, ttl_config)?,
            cidx_disk_mirror_stats(env, &aggregates, ttl_config)?,
            cidx_materializer_stats(env, &aggregates)?,
        )
    };
    let legacy = {
        let counters = ACTUAL_COUNTERS.lock().unwrap();
        legacy_stats(env, &counters)?
    };
    let flat = {
        let counters = ACTUAL_COUNTERS.lock().unwrap();
        flat_stats(env, &counters, now)?
    };
    flat.map_put("running", true)?
        .map_put("hidxActual", hidx_actual)?
        .map_put("hidxDiskMirror", hidx_disk)?
        .map_put("hidxMaterializer", hidx_materializer)?
        .map_put("cidxActual", cidx_actual)?
        .map_put("cidxDiskMirror", cidx_disk)?
        .map_put("cidxMaterializer", cidx_materializer)?
        .map_put("legacy", legacy)
}

pub fn repair_volume_term<'a>(
    env: Env<'a>,
    mode: String,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera_names: Vec<String>,
    progress_pid: LocalPid,
    progress_ref: String,
    segment_duration_ms: i64,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let report = repair_volume(
        env,
        mode,
        volume_id,
        volume_root,
        writer_id,
        camera_names,
        progress_pid,
        progress_ref,
        segment_duration_ms,
        hidx_actual_ttl_ms,
        hidx_disk_mirror_ttl_ms,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    );
    repair_report_term(env, &report)
}

#[allow(clippy::too_many_arguments)]
fn repair_volume(
    env: Env<'_>,
    mode: String,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera_names: Vec<String>,
    progress_pid: LocalPid,
    progress_ref: String,
    segment_duration_ms: i64,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> ActualIndexRepairReport {
    let mode = normalize_repair_mode(&mode);
    let mut report = ActualIndexRepairReport {
        mode: mode.clone(),
        volume_id: volume_id.clone(),
        volume_root: volume_root.clone(),
        ..ActualIndexRepairReport::default()
    };

    send_repair_progress(
        env,
        &progress_pid,
        &progress_ref,
        "scan_started",
        None,
        &report,
    );

    let segments_root = Path::new(&volume_root).join("segments");
    let camera_filter = camera_filter(camera_names);
    let mut cameras = match list_child_dirs(&segments_root) {
        Ok(cameras) => cameras,
        Err(reason) => {
            report.errors.push(reason);
            send_repair_progress(env, &progress_pid, &progress_ref, "error", None, &report);
            return report;
        }
    };
    if let Some(filter) = &camera_filter {
        cameras.retain(|(camera, _path)| filter.contains(camera));
    }
    report.cameras_total = cameras.len() as u64;
    send_repair_progress(
        env,
        &progress_pid,
        &progress_ref,
        "scan_done",
        None,
        &report,
    );

    for (camera, camera_path) in cameras {
        send_repair_progress(
            env,
            &progress_pid,
            &progress_ref,
            "camera_started",
            Some(&camera),
            &report,
        );

        let result = match mode.as_str() {
            "files" => repair_camera_from_files(
                &volume_id,
                &volume_root,
                &writer_id,
                &camera,
                &camera_path,
                segment_duration_ms,
                hidx_actual_ttl_ms,
                cidx_actual_ttl_ms,
                &mut report,
            ),
            "cidx-summary" => repair_camera_from_cidx(
                &volume_id,
                &volume_root,
                &camera,
                &camera_path,
                cidx_actual_ttl_ms,
                cidx_disk_mirror_ttl_ms,
                &mut report,
            ),
            _ => repair_camera_from_hidx(
                &volume_id,
                &volume_root,
                &writer_id,
                &camera,
                &camera_path,
                hidx_actual_ttl_ms,
                hidx_disk_mirror_ttl_ms,
                cidx_actual_ttl_ms,
                &mut report,
            ),
        };

        if let Err(reason) = result {
            push_repair_error(&mut report, format!("{camera}:{reason}"));
        }

        report.cameras_done = report.cameras_done.saturating_add(1);
        send_repair_progress(
            env,
            &progress_pid,
            &progress_ref,
            "camera_done",
            Some(&camera),
            &report,
        );
    }

    send_repair_progress(env, &progress_pid, &progress_ref, "ok", None, &report);
    report
}

fn normalize_repair_mode(mode: &str) -> String {
    match mode.trim() {
        "files" => "files".to_string(),
        "cidx-summary" | "cidx" | "from-cidx" | "indexes" => "cidx-summary".to_string(),
        _ => "hour-indexes".to_string(),
    }
}

fn camera_filter(camera_names: Vec<String>) -> Option<HashSet<String>> {
    let filter = camera_names
        .into_iter()
        .map(|name| name.trim().to_string())
        .filter(|name| !name.is_empty())
        .collect::<HashSet<_>>();
    if filter.is_empty() {
        None
    } else {
        Some(filter)
    }
}

fn repair_camera_from_hidx(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_path: &Path,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    report: &mut ActualIndexRepairReport,
) -> Result<(), String> {
    let hour_dirs = list_hour_dirs(camera_path)?;
    if hour_dirs.is_empty() {
        report.skipped_cameras = report.skipped_cameras.saturating_add(1);
        return Ok(());
    }

    for (hour_key, hour_path) in hour_dirs {
        let hidx_paths = list_matching_files(&hour_path, is_hidx_filename)?;
        for hidx_path in hidx_paths {
            match load_hidx_hour_from_file(volume_id, &path_string(&hidx_path)) {
                Ok(Some(loaded)) => {
                    let loaded_camera = if loaded.metadata.camera.is_empty() {
                        camera.to_string()
                    } else {
                        loaded.metadata.camera.clone()
                    };
                    let loaded_hour_key = if loaded.metadata.hour_key.is_empty() {
                        hour_key.clone()
                    } else {
                        loaded.metadata.hour_key.clone()
                    };
                    let segment_count = loaded.segments.len() as u64;
                    let bytes = loaded
                        .segments
                        .iter()
                        .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes));
                    let key = HourKey {
                        volume_id: volume_id.to_string(),
                        camera: loaded_camera.clone(),
                        hour_key: loaded_hour_key.clone(),
                    };
                    let now = now_ms();
                    let cidx_path = repair_cidx_path(camera_path, writer_id);
                    let camera_key = CameraKey {
                        volume_id: volume_id.to_string(),
                        camera: loaded_camera.clone(),
                    };
                    remember_camera_cidx_identity_for_key(
                        &camera_key,
                        volume_id,
                        &loaded_camera,
                        volume_root,
                        &cidx_path,
                        writer_id,
                        now,
                        cidx_actual_ttl_ms,
                    );
                    install_loaded_hidx_hour(
                        key,
                        volume_id.to_string(),
                        loaded_camera.clone(),
                        loaded_hour_key,
                        volume_root.to_string(),
                        path_string(&hour_path),
                        path_string(&hidx_path),
                        loaded,
                        hidx_actual_ttl_ms,
                        hidx_disk_mirror_ttl_ms,
                        cidx_actual_ttl_ms,
                        now,
                    );
                    HIDX_COUNTERS
                        .actual_cold_loads
                        .fetch_add(1, Ordering::Relaxed);
                    report.hidx_files = report.hidx_files.saturating_add(1);
                    report.hours = report.hours.saturating_add(1);
                    report.segments = report.segments.saturating_add(segment_count);
                    report.bytes = report.bytes.saturating_add(bytes);
                    report.camera_names.insert(loaded_camera);
                }
                Ok(None) => {}
                Err(reason) => {
                    push_repair_error(report, format!("{}:{reason}", path_string(&hidx_path)))
                }
            }
        }
    }

    Ok(())
}

fn repair_camera_from_files(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_path: &Path,
    segment_duration_ms: i64,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    report: &mut ActualIndexRepairReport,
) -> Result<(), String> {
    let hour_dirs = list_hour_dirs(camera_path)?;
    if hour_dirs.is_empty() {
        report.skipped_cameras = report.skipped_cameras.saturating_add(1);
        return Ok(());
    }

    for (hour_key, hour_path) in hour_dirs {
        let mut segments = list_segment_files(&hour_path)?;
        if segments.is_empty() {
            continue;
        }
        infer_segment_durations(&mut segments, segment_duration_ms);
        for segment in &segments {
            if let Some(error) = &segment.metadata_error {
                push_repair_error(report, format!("{}:{error}", segment.path));
            }
        }
        let segment_count = segments.len() as u64;
        let bytes = segments
            .iter()
            .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes));
        install_repair_file_hour(
            volume_id,
            volume_root,
            writer_id,
            camera,
            camera_path,
            &hour_key,
            &hour_path,
            segments,
            hidx_actual_ttl_ms,
            cidx_actual_ttl_ms,
        );
        report.hours = report.hours.saturating_add(1);
        report.segments = report.segments.saturating_add(segment_count);
        report.file_segments = report.file_segments.saturating_add(segment_count);
        report.bytes = report.bytes.saturating_add(bytes);
        report.camera_names.insert(camera.to_string());
    }

    Ok(())
}

fn repair_camera_from_cidx(
    volume_id: &str,
    volume_root: &str,
    camera: &str,
    camera_path: &Path,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
    report: &mut ActualIndexRepairReport,
) -> Result<(), String> {
    let cidx_paths = list_matching_files(camera_path, is_cidx_filename)?;
    if cidx_paths.is_empty() {
        report.skipped_cameras = report.skipped_cameras.saturating_add(1);
        return Ok(());
    }

    for cidx_path in cidx_paths {
        match cidx_load_snapshot(volume_id, &path_string(&cidx_path)) {
            Ok(Some(snapshot)) => {
                let hours = snapshot.entries.len() as u64;
                let segments = snapshot
                    .entries
                    .iter()
                    .fold(0_u64, |acc, entry| acc.saturating_add(entry.segment_count));
                let bytes = snapshot
                    .entries
                    .iter()
                    .fold(0_u64, |acc, entry| acc.saturating_add(entry.bytes));
                let key = CameraKey {
                    volume_id: volume_id.to_string(),
                    camera: camera.to_string(),
                };
                let now = now_ms();
                install_cidx_snapshot(
                    key,
                    volume_id.to_string(),
                    camera.to_string(),
                    volume_root.to_string(),
                    path_string(camera_path),
                    path_string(&cidx_path),
                    snapshot,
                    now,
                    cidx_actual_ttl_ms,
                    cidx_disk_mirror_ttl_ms,
                );
                report.cidx_files = report.cidx_files.saturating_add(1);
                report.hours = report.hours.saturating_add(hours);
                report.segments = report.segments.saturating_add(segments);
                report.bytes = report.bytes.saturating_add(bytes);
                report.camera_names.insert(camera.to_string());
            }
            Ok(None) => {}
            Err(reason) => {
                push_repair_error(report, format!("{}:{reason}", path_string(&cidx_path)))
            }
        }
    }

    Ok(())
}

#[derive(Clone)]
struct RepairFileSegment {
    segment_id: String,
    path: String,
    unix_ms: i64,
    duration_ms: i64,
    bytes: u64,
    layout: u16,
    init_byterange: Option<HidxByteRange>,
    segment_byterange: Option<HidxByteRange>,
    base_decode_time: Option<u64>,
    fragment_count: Option<u32>,
    init_signature: Option<String>,
    metadata_error: Option<String>,
}

struct RepairFileMp4Metadata {
    init_byterange: HidxByteRange,
    segment_byterange: HidxByteRange,
    base_decode_time: Option<u64>,
    fragment_count: Option<u32>,
    init_signature: Option<String>,
}

struct RepairMp4BoxHeader {
    kind: [u8; 4],
    header_size: u64,
    end: u64,
}

fn install_repair_file_hour(
    volume_id: &str,
    volume_root: &str,
    writer_id: &str,
    camera: &str,
    camera_path: &Path,
    hour_key: &str,
    hour_path: &Path,
    segments: Vec<RepairFileSegment>,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) {
    let now = now_ms();
    let generation = next_generation();
    let hidx_path = repair_hidx_path(hour_path, writer_id);
    let cidx_path = repair_cidx_path(camera_path, writer_id);
    let mut layout = HIDX_LAYOUT_UNKNOWN;
    let hour_key_struct = HourKey {
        volume_id: volume_id.to_string(),
        camera: camera.to_string(),
        hour_key: hour_key.to_string(),
    };
    let mut segment_map = HashMap::new();
    for segment in segments {
        segment_map.insert(
            segment.segment_id.clone(),
            SegmentRecord {
                segment_id: segment.segment_id,
                path: segment.path,
                unix_ms: segment.unix_ms,
                has_duration: segment.duration_ms > 0,
                duration_ms: segment.duration_ms,
                duration_exact: true,
                duration_from_wall_clock: false,
                bytes: segment.bytes,
                layout: segment.layout,
                init_byterange: segment.init_byterange,
                segment_byterange: segment.segment_byterange,
                base_decode_time: segment.base_decode_time,
                fragment_count: segment.fragment_count,
                init_signature: segment.init_signature,
                durable_indexed: true,
                payload_ref: None,
                payload_bytes: 0,
                hidx_seq: 0,
                status: SegmentStatus::Present,
                delete_task_id: None,
                updated_ms: now,
            },
        );
        layout = hidx_merge_layout(layout, segment.layout);
    }

    let hour = ActualHourState {
        volume_id: volume_id.to_string(),
        camera: camera.to_string(),
        hour_key: hour_key.to_string(),
        volume_root: volume_root.to_string(),
        hour_path: path_string(hour_path),
        hidx_path,
        layout,
        segments: Arc::new(segment_map),
        generation,
        dirty_hidx: true,
        disk_generation: 0,
        disk_header: None,
        disk_synced: false,
        hidx_syncing: false,
        hidx_syncing_since_ms: 0,
        hidx_disk_contested: false,
        hidx_updated_while_sync: false,
        disk_baseline: DiskBaselineState::Unknown,
        last_materialized_at_ms: 0,
        loaded_from: "repair_files".to_string(),
        expires_at_ms: expires_at(now, hidx_actual_ttl_ms),
        is_head: false,
        deleted: false,
        updated_ms: now,
        evicted: false,
        disk_mirror: None,
        summary_cache: None,
    };
    let summary = hour_summary(&hour);
    let camera_key = CameraKey {
        volume_id: volume_id.to_string(),
        camera: camera.to_string(),
    };
    remember_camera_cidx_identity_for_key(
        &camera_key,
        volume_id,
        camera,
        volume_root,
        &cidx_path,
        writer_id,
        now,
        cidx_actual_ttl_ms,
    );
    HIDX_STATE.with_entry_mut(
        &hour_key_struct,
        || hour.clone(),
        |existing| {
            // Preserve the in-flight materialization markers: overwriting them would let a
            // concurrent ack mark the freshly repaired (dirty) hour as synced. The take
            // timestamp is part of the marker — dropping it to 0 makes
            // hidx_syncing_in_flight() report the pass as rescuable immediately and a
            // second pass would re-take the hour out from under the live one.
            let hidx_syncing = existing.hidx_syncing;
            let hidx_syncing_since_ms = existing.hidx_syncing_since_ms;
            let updated_while_sync = existing.hidx_updated_while_sync;
            let disk_contested = existing.hidx_disk_contested;
            *existing = hour.clone();
            existing.hidx_syncing = hidx_syncing;
            existing.hidx_syncing_since_ms = hidx_syncing_since_ms;
            existing.hidx_updated_while_sync = updated_while_sync;
            existing.hidx_disk_contested = disk_contested;
            if existing.dirty_hidx && existing.hidx_syncing {
                existing.hidx_updated_while_sync = true;
            }
        },
    );
    HIDX_STATE.index(&hour_key_struct);
    enqueue_hidx_materialization_for_key(&hour_key_struct);
    put_camera_summary(
        volume_id.to_string(),
        camera.to_string(),
        volume_root.to_string(),
        summary,
        now,
        cidx_actual_ttl_ms,
    );
}

fn repair_hidx_path(hour_path: &Path, writer_id: &str) -> String {
    let filename = if writer_id.trim().is_empty() {
        ".hour_index.hidx".to_string()
    } else {
        format!(".hour_index.{}.hidx", writer_id.trim())
    };
    path_string(&hour_path.join(filename))
}

fn repair_cidx_path(camera_path: &Path, writer_id: &str) -> String {
    let filename = if writer_id.trim().is_empty() {
        ".camera_index.cidx".to_string()
    } else {
        format!(".camera_index.{}.cidx", writer_id.trim())
    };
    path_string(&camera_path.join(filename))
}

fn repair_scan_permit() -> Option<crate::NativeIoGatewayPermit<'static>> {
    // Repair walks whole volume trees; every directory/file scan batch takes a
    // RepairBackground permit so the walk yields to live archive/index IO.
    // Runs on DirtyIo NIF threads, so the wait is bounded (fail-open).
    crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::RepairBackground,
        "",
        1,
        std::ptr::null(),
    )
}

fn list_child_dirs(path: &Path) -> Result<Vec<(String, PathBuf)>, String> {
    let _io_permit = repair_scan_permit();
    let entries = fs::read_dir(path)
        .map_err(|error| format!("read_dir_failed:{}:{error}", path_string(path)))?;
    let mut result = Vec::new();
    for entry in entries {
        let entry = entry.map_err(|error| format!("read_dir_entry_failed:{error}"))?;
        let file_type = entry
            .file_type()
            .map_err(|error| format!("file_type_failed:{}:{error}", path_string(&entry.path())))?;
        if !file_type.is_dir() {
            continue;
        }
        let Some(name) = entry.file_name().to_str().map(|value| value.to_string()) else {
            continue;
        };
        result.push((name, entry.path()));
    }
    result.sort_by(|left, right| left.0.cmp(&right.0));
    Ok(result)
}

fn list_hour_dirs(camera_path: &Path) -> Result<Vec<(String, PathBuf)>, String> {
    let mut result = Vec::new();
    for (year, year_path) in list_child_dirs(camera_path)? {
        if !valid_year_dir(&year) {
            continue;
        }
        for (month, month_path) in list_child_dirs(&year_path)? {
            if !valid_month_day_hour_dir(&month) {
                continue;
            }
            for (day, day_path) in list_child_dirs(&month_path)? {
                if !valid_month_day_hour_dir(&day) {
                    continue;
                }
                for (hour, hour_path) in list_child_dirs(&day_path)? {
                    if !valid_month_day_hour_dir(&hour) {
                        continue;
                    }
                    result.push((format!("{year}/{month}/{day}/{hour}"), hour_path));
                }
            }
        }
    }
    Ok(result)
}

fn list_matching_files(path: &Path, predicate: fn(&str) -> bool) -> Result<Vec<PathBuf>, String> {
    let _io_permit = repair_scan_permit();
    let entries = fs::read_dir(path)
        .map_err(|error| format!("read_dir_failed:{}:{error}", path_string(path)))?;
    let mut result = Vec::new();
    for entry in entries {
        let entry = entry.map_err(|error| format!("read_dir_entry_failed:{error}"))?;
        let file_type = entry
            .file_type()
            .map_err(|error| format!("file_type_failed:{}:{error}", path_string(&entry.path())))?;
        if !file_type.is_file() {
            continue;
        }
        let Some(name) = entry.file_name().to_str().map(|value| value.to_string()) else {
            continue;
        };
        if predicate(&name) {
            result.push(entry.path());
        }
    }
    result.sort();
    Ok(result)
}

fn list_segment_files(hour_path: &Path) -> Result<Vec<RepairFileSegment>, String> {
    let mut result = Vec::new();
    let _io_permit = repair_scan_permit();
    for path in list_matching_files(hour_path, is_segment_filename)? {
        let Some(name) = path.file_name().and_then(|value| value.to_str()) else {
            continue;
        };
        let Some(unix_ms) = segment_unix_ms(name) else {
            continue;
        };
        let bytes = fs::metadata(&path)
            .map(|metadata| metadata.len())
            .unwrap_or(0);
        let layout = hidx_layout_from_filename(name);
        let (mp4_metadata, metadata_error) = if layout == HIDX_LAYOUT_ARCHIVE_FMP4 {
            match read_repair_fmp4_metadata(&path, bytes) {
                Ok(metadata) => (Some(metadata), None),
                Err(error) => (None, Some(error)),
            }
        } else {
            (None, None)
        };

        result.push(RepairFileSegment {
            segment_id: name.to_string(),
            path: path_string(&path),
            unix_ms,
            duration_ms: 0,
            bytes,
            layout,
            init_byterange: mp4_metadata
                .as_ref()
                .map(|metadata| metadata.init_byterange.clone()),
            segment_byterange: mp4_metadata
                .as_ref()
                .map(|metadata| metadata.segment_byterange.clone()),
            base_decode_time: mp4_metadata
                .as_ref()
                .and_then(|metadata| metadata.base_decode_time),
            fragment_count: mp4_metadata
                .as_ref()
                .and_then(|metadata| metadata.fragment_count),
            init_signature: mp4_metadata.and_then(|metadata| metadata.init_signature),
            metadata_error,
        });
    }
    result.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });
    Ok(result)
}

fn read_repair_fmp4_metadata(path: &Path, file_len: u64) -> Result<RepairFileMp4Metadata, String> {
    let _io_permit = repair_scan_permit();
    if file_len == 0 {
        return Err("repair_fmp4_empty_file".to_string());
    }

    let file = fs::OpenOptions::new()
        .read(true)
        .open(path)
        .map_err(|error| format!("repair_fmp4_open_failed:{error}"))?;

    let mut offset = 0_u64;
    let mut moov_end = None;
    let mut base_decode_time = None;
    let mut fragment_count = 0_u32;

    while offset.saturating_add(8) <= file_len {
        let Some(header) = read_repair_mp4_box_header(&file, offset, file_len)? else {
            break;
        };

        if &header.kind == b"moov" {
            moov_end = Some(header.end);
        } else if &header.kind == b"moof" {
            fragment_count = fragment_count.saturating_add(1);
            if base_decode_time.is_none() {
                base_decode_time = read_repair_moof_base_decode_time(
                    &file,
                    offset.saturating_add(header.header_size),
                    header.end,
                )?;
            }
        }

        if header.end <= offset {
            return Err("repair_fmp4_invalid_box_progress".to_string());
        }
        offset = header.end;
    }

    let moov_end = moov_end
        .filter(|moov_end| *moov_end < file_len)
        .ok_or_else(|| "repair_fmp4_missing_self_init_ranges".to_string())?;
    let init_length =
        u32::try_from(moov_end).map_err(|_| "repair_fmp4_init_range_too_large".to_string())?;
    let media_length = u32::try_from(file_len.saturating_sub(moov_end))
        .map_err(|_| "repair_fmp4_media_range_too_large".to_string())?;
    let init_signature = repair_sha256_hex_range(&file, 0, moov_end).ok();

    Ok(RepairFileMp4Metadata {
        init_byterange: HidxByteRange {
            offset: 0,
            length: init_length,
        },
        segment_byterange: HidxByteRange {
            offset: moov_end,
            length: media_length,
        },
        base_decode_time,
        fragment_count: if fragment_count > 0 {
            Some(fragment_count)
        } else {
            None
        },
        init_signature,
    })
}

fn read_repair_moof_base_decode_time(
    file: &fs::File,
    start: u64,
    end: u64,
) -> Result<Option<u64>, String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_repair_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"traf" {
            let value = read_repair_traf_base_decode_time(
                file,
                offset.saturating_add(header.header_size),
                header.end,
            )?;
            if value.is_some() {
                return Ok(value);
            }
        }

        if header.end <= offset {
            return Err("repair_fmp4_invalid_moof_progress".to_string());
        }
        offset = header.end;
    }

    Ok(None)
}

fn read_repair_traf_base_decode_time(
    file: &fs::File,
    start: u64,
    end: u64,
) -> Result<Option<u64>, String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_repair_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"tfdt" {
            let content_offset = offset.saturating_add(header.header_size);
            if content_offset.saturating_add(4) > header.end {
                return Err("repair_fmp4_invalid_tfdt_size".to_string());
            }

            let mut version = [0_u8; 1];
            read_exact_at_file(file, content_offset, &mut version)
                .map_err(|error| format!("repair_fmp4_read_tfdt_failed:{error}"))?;
            let value_offset = content_offset.saturating_add(4);
            let value_size = if version[0] == 1 { 8 } else { 4 };
            if value_offset.saturating_add(value_size) > header.end {
                return Err("repair_fmp4_invalid_tfdt_value_size".to_string());
            }

            return read_repair_tfdt_value(file, value_offset, version[0]).map(Some);
        }

        if header.end <= offset {
            return Err("repair_fmp4_invalid_traf_progress".to_string());
        }
        offset = header.end;
    }

    Ok(None)
}

fn read_repair_tfdt_value(file: &fs::File, offset: u64, version: u8) -> Result<u64, String> {
    if version == 1 {
        let mut value = [0_u8; 8];
        read_exact_at_file(file, offset, &mut value)
            .map_err(|error| format!("repair_fmp4_read_tfdt_value_failed:{error}"))?;
        Ok(u64::from_be_bytes(value))
    } else {
        let mut value = [0_u8; 4];
        read_exact_at_file(file, offset, &mut value)
            .map_err(|error| format!("repair_fmp4_read_tfdt_value_failed:{error}"))?;
        Ok(u64::from(u32::from_be_bytes(value)))
    }
}

fn read_repair_mp4_box_header(
    file: &fs::File,
    offset: u64,
    limit: u64,
) -> Result<Option<RepairMp4BoxHeader>, String> {
    if offset.saturating_add(8) > limit {
        return Ok(None);
    }

    let mut header = [0_u8; 8];
    read_exact_at_file(file, offset, &mut header)
        .map_err(|error| format!("repair_fmp4_read_box_header_failed:{error}"))?;
    let size32 = u32::from_be_bytes([header[0], header[1], header[2], header[3]]);
    let kind = [header[4], header[5], header[6], header[7]];
    let (size, header_size) = if size32 == 1 {
        let mut largesize = [0_u8; 8];
        read_exact_at_file(file, offset.saturating_add(8), &mut largesize)
            .map_err(|error| format!("repair_fmp4_read_large_box_header_failed:{error}"))?;
        (u64::from_be_bytes(largesize), 16)
    } else if size32 == 0 {
        (limit.saturating_sub(offset), 8)
    } else {
        (u64::from(size32), 8)
    };

    if size < header_size {
        return Err("repair_fmp4_invalid_box_size".to_string());
    }

    let end = offset.saturating_add(size);
    if end > limit || end <= offset {
        return Err("repair_fmp4_box_out_of_bounds".to_string());
    }

    Ok(Some(RepairMp4BoxHeader {
        kind,
        header_size,
        end,
    }))
}

fn infer_segment_durations(segments: &mut [RepairFileSegment], default_duration_ms: i64) {
    let default_duration_ms = default_duration_ms.clamp(1, 60_000);
    let mut previous_gap = 0_i64;
    for index in 0..segments.len() {
        let duration = if let Some(next) = segments.get(index + 1) {
            let gap = next.unix_ms.saturating_sub(segments[index].unix_ms);
            if gap > 0 {
                previous_gap = gap;
                gap
            } else {
                previous_gap
            }
        } else {
            previous_gap
        };
        segments[index].duration_ms = if duration > 0 {
            duration.clamp(1, 60_000)
        } else {
            default_duration_ms
        };
    }
}

fn valid_year_dir(value: &str) -> bool {
    value.len() == 4 && value.as_bytes().iter().all(u8::is_ascii_digit)
}

fn valid_month_day_hour_dir(value: &str) -> bool {
    value.len() == 2 && value.as_bytes().iter().all(u8::is_ascii_digit)
}

fn is_hidx_filename(name: &str) -> bool {
    name == ".hour_index.hidx" || (name.starts_with(".hour_index.") && name.ends_with(".hidx"))
}

fn is_cidx_filename(name: &str) -> bool {
    name == ".camera_index.cidx" || (name.starts_with(".camera_index.") && name.ends_with(".cidx"))
}

fn is_segment_filename(name: &str) -> bool {
    name.ends_with(".fmp4") || name.ends_with(".ts")
}

fn segment_unix_ms(name: &str) -> Option<i64> {
    let stem = name
        .strip_suffix(".fmp4")
        .or_else(|| name.strip_suffix(".ts"))?;
    stem.parse::<i64>().ok().filter(|value| *value >= 0)
}

fn path_string(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

fn hidx_segment_filename(path: &str, fallback: &str) -> String {
    Path::new(path)
        .file_name()
        .and_then(|value| value.to_str())
        .filter(|value| !value.is_empty())
        .unwrap_or(fallback)
        .to_string()
}

fn push_repair_error(report: &mut ActualIndexRepairReport, reason: String) {
    if report.errors.len() < 32 {
        report.errors.push(reason);
    }
}

fn send_repair_progress(
    env: Env<'_>,
    pid: &LocalPid,
    progress_ref: &str,
    phase: &str,
    current_camera: Option<&str>,
    report: &ActualIndexRepairReport,
) {
    let progress_ref = progress_ref.to_string();
    let progress = repair_progress_snapshot(phase, current_camera, report);
    let term = repair_progress_term(env, &progress).unwrap_or_else(|_| Term::map_new(env));
    let _ = env.send(
        pid,
        (atoms::actual_index_repair_progress(), progress_ref, term),
    );
}

#[derive(Clone)]
struct RepairProgressSnapshot {
    phase: String,
    mode: String,
    volume_id: String,
    current_camera: String,
    cameras_done: u64,
    cameras_total: u64,
    active: u64,
    hours: u64,
    segments: u64,
    bytes: u64,
    hidx_files: u64,
    cidx_files: u64,
    file_segments: u64,
    errors: u64,
    percent: u64,
}

fn repair_progress_snapshot(
    phase: &str,
    current_camera: Option<&str>,
    report: &ActualIndexRepairReport,
) -> RepairProgressSnapshot {
    RepairProgressSnapshot {
        phase: phase.to_string(),
        mode: report.mode.clone(),
        volume_id: report.volume_id.clone(),
        current_camera: current_camera.unwrap_or("").to_string(),
        cameras_done: report.cameras_done,
        cameras_total: report.cameras_total,
        active: if phase == "ok" || phase == "error" {
            0
        } else {
            1
        },
        hours: report.hours,
        segments: report.segments,
        bytes: report.bytes,
        hidx_files: report.hidx_files,
        cidx_files: report.cidx_files,
        file_segments: report.file_segments,
        errors: report.errors.len() as u64,
        percent: repair_percent(phase, report.cameras_done, report.cameras_total),
    }
}

fn repair_percent(phase: &str, done: u64, total: u64) -> u64 {
    if phase == "ok" {
        100
    } else if total == 0 {
        0
    } else {
        done.saturating_mul(100).saturating_div(total).min(100)
    }
}

fn repair_progress_term<'a>(
    env: Env<'a>,
    progress: &RepairProgressSnapshot,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("phase", progress.phase.clone())?
        .map_put("catalogRebuildMode", progress.mode.clone())?
        .map_put("volumeId", progress.volume_id.clone())?
        .map_put("currentCamera", progress.current_camera.clone())?
        .map_put("camerasDone", progress.cameras_done)?
        .map_put("camerasTotal", progress.cameras_total)?
        .map_put("catalogConcurrency", 1_u64)?
        .map_put("catalogConcurrencyTarget", 1_u64)?
        .map_put("catalogConcurrencyActive", progress.active)?
        .map_put("hours", progress.hours)?
        .map_put("segments", progress.segments)?
        .map_put("bytes", progress.bytes)?
        .map_put("hidxFiles", progress.hidx_files)?
        .map_put("cidxFiles", progress.cidx_files)?
        .map_put("fileSegments", progress.file_segments)?
        .map_put("errors", progress.errors)?
        .map_put("percent", progress.percent)
}

fn repair_report_term<'a>(env: Env<'a>, report: &ActualIndexRepairReport) -> NifResult<Term<'a>> {
    let mut camera_names = report.camera_names.iter().cloned().collect::<Vec<_>>();
    camera_names.sort();
    Term::map_new(env)
        .map_put(
            "status",
            if report.errors.is_empty() {
                "ok"
            } else {
                "warning"
            },
        )?
        .map_put("source", "native_actual_index_repair")?
        .map_put("catalogRebuildMode", report.mode.clone())?
        .map_put("volumeId", report.volume_id.clone())?
        .map_put("root", report.volume_root.clone())?
        .map_put("cameras", camera_names.len() as u64)?
        .map_put("camerasTotal", report.cameras_total)?
        .map_put("camerasDone", report.cameras_done)?
        .map_put("skippedCameras", report.skipped_cameras)?
        .map_put("hours", report.hours)?
        .map_put("segments", report.segments)?
        .map_put("bytes", report.bytes)?
        .map_put("hidxFiles", report.hidx_files)?
        .map_put("cidxFiles", report.cidx_files)?
        .map_put("fileSegments", report.file_segments)?
        .map_put("errors", report.errors.clone())?
        .map_put("cameraNames", camera_names)
}

pub fn candidates_term<'a>(
    env: Env<'a>,
    candidates: Vec<RetentionCandidate>,
) -> NifResult<Term<'a>> {
    let terms = candidates
        .into_iter()
        .map(|candidate| candidate_term(env, &candidate))
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

pub fn retention_plan_term<'a>(env: Env<'a>, tasks: Vec<RetentionPlanTask>) -> NifResult<Term<'a>> {
    let terms = tasks
        .into_iter()
        .map(|task| {
            let mut term = Term::map_new(env)
                .map_put("type", task.task_type)?
                .map_put("path", task.path)?
                .map_put("metric", task.metric)?
                .map_put("volumeId", task.volume_id)?
                .map_put("camera", task.camera)?
                .map_put("hourKey", task.hour_key)?
                .map_put("hourPath", task.hour_path)?
                .map_put("source", task.source)?
                .map_put("actualIndexDeleteTaskId", task.actual_index_delete_task_id)?
                .map_put("physicalBytesEstimate", task.physical_bytes_estimate)?;

            term = match task.bytes {
                Some(bytes) => term.map_put("bytes", bytes)?,
                None => term.map_put("bytes", "unknown")?,
            };

            if let Some(segment_id) = task.segment_id {
                term = term.map_put("segmentId", segment_id)?;
            }
            if let Some(files_estimate) = task.files_estimate {
                term = term.map_put("filesEstimate", files_estimate)?;
            }

            Ok(term)
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

fn candidate_term<'a>(env: Env<'a>, candidate: &RetentionCandidate) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("volumeId", candidate.volume_id.clone())?
        .map_put("camera", candidate.camera.clone())?
        .map_put("hourKey", candidate.hour_key.clone())?
        .map_put("hourPath", candidate.hour_path.clone())?
        .map_put("segmentId", candidate.segment_id.clone())?
        .map_put("path", candidate.path.clone())?
        .map_put("unixMs", candidate.unix_ms)?
        .map_put("durationMs", candidate.duration_ms)?
        .map_put("bytes", candidate.bytes)
}

fn hidx_hour_snapshot(
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    writer_id: String,
    cidx_path: String,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    hidx_absent_as_deleted: bool,
) -> Snapshot {
    let key = HourKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
    };
    let camera_key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let now = now_ms();
    let cidx_lock = CIDX_ACTUAL_LOCKS.lock_for(&camera_key);
    let _cidx_guard = cidx_lock.lock().unwrap();
    let hidx_lock = HIDX_ACTUAL_LOCKS.lock_for(&key);
    let _hidx_guard = hidx_lock.lock().unwrap();

    {
        // Throttled: an unthrottled prune here cost four full-domain walks per hour-read.
        maybe_prune_state(now);
        remember_camera_cidx_identity_for_key(
            &camera_key,
            &volume_id,
            &camera,
            &volume_root,
            &cidx_path,
            &writer_id,
            now,
            cidx_actual_ttl_ms,
        );

        let hour = HIDX_STATE
            .entry(&key)
            .map(|entry| entry.lock().unwrap().clone());
        if let Some(hour) = hour {
            if hidx_needs_disk_read(Some(&hour)) {
                // Fall through to disk load: a partial Actual hour is not an authoritative read.
            } else {
                if hour.deleted {
                    HIDX_COUNTERS.deleted_hits.fetch_add(1, Ordering::Relaxed);
                    return Snapshot::Deleted {
                        volume_id,
                        camera,
                        hour_key,
                        source: "hidx_actual_absent".to_string(),
                    };
                }
                HIDX_COUNTERS.actual_hits.fetch_add(1, Ordering::Relaxed);
                ensure_cidx_summary_matches_hidx_hour(&hour, now, cidx_actual_ttl_ms);
                return Snapshot::Present {
                    source: "hidx_actual".to_string(),
                    hour,
                };
            }
        }
    }

    if hidx_path.is_empty() {
        HIDX_COUNTERS.not_found.fetch_add(1, Ordering::Relaxed);
        return Snapshot::NotFound {
            volume_id,
            camera,
            hour_key,
            source: "not_found".to_string(),
        };
    }

    match load_hidx_hour_from_file(&volume_id, &hidx_path) {
        Ok(Some(loaded)) => {
            let current = HIDX_STATE
                .entry(&key)
                .map(|entry| entry.lock().unwrap().clone());
            if let Some(hour) = current {
                if !hidx_needs_disk_read(Some(&hour)) {
                    return if hour.deleted {
                        Snapshot::Deleted {
                            volume_id,
                            camera,
                            hour_key,
                            source: "hidx_actual_absent".to_string(),
                        }
                    } else {
                        ensure_cidx_summary_matches_hidx_hour(&hour, now, cidx_actual_ttl_ms);
                        Snapshot::Present {
                            source: "hidx_actual".to_string(),
                            hour,
                        }
                    };
                }
            }
            let hour = install_loaded_hidx_hour(
                key,
                volume_id,
                camera,
                hour_key,
                volume_root,
                hour_path,
                hidx_path,
                loaded,
                hidx_actual_ttl_ms,
                hidx_disk_mirror_ttl_ms,
                cidx_actual_ttl_ms,
                now,
            );
            HIDX_COUNTERS
                .actual_cold_loads
                .fetch_add(1, Ordering::Relaxed);
            Snapshot::Present {
                source: "hidx_file".to_string(),
                hour,
            }
        }
        Ok(None) => {
            install_known_absent_hidx_hour(
                key.clone(),
                volume_id.clone(),
                camera.clone(),
                hour_key.clone(),
                volume_root.clone(),
                hour_path.clone(),
                hidx_path.clone(),
                hidx_actual_ttl_ms,
                now,
                "hidx_file_not_found",
            );
            if hidx_absent_as_deleted {
                let generation = HIDX_STATE
                    .entry(&key)
                    .map(|entry| entry.lock().unwrap().generation)
                    .unwrap_or_else(next_generation);
                let summary = deleted_hour_summary(
                    hour_key.clone(),
                    hour_path.clone(),
                    generation,
                    generation,
                    HidxMaterializationStatus::Materialized,
                    true,
                    now,
                    hidx_actual_ttl_ms,
                );
                put_camera_summary(
                    volume_id.clone(),
                    camera.clone(),
                    volume_root.clone(),
                    summary,
                    now,
                    cidx_actual_ttl_ms,
                );
            }
            HIDX_COUNTERS.not_found.fetch_add(1, Ordering::Relaxed);
            if hidx_absent_as_deleted {
                Snapshot::Deleted {
                    volume_id,
                    camera,
                    hour_key,
                    source: "hidx_file_not_found".to_string(),
                }
            } else {
                Snapshot::NotFound {
                    volume_id,
                    camera,
                    hour_key,
                    source: "hidx_file_not_found".to_string(),
                }
            }
        }
        Err(reason) => {
            if let Some(entry) = HIDX_STATE.entry(&key) {
                let mut hour = entry.lock().unwrap();
                hour.disk_baseline = DiskBaselineState::LoadFailed;
                hour.disk_synced = false;
            }
            HIDX_COUNTERS
                .actual_load_failures
                .fetch_add(1, Ordering::Relaxed);
            Snapshot::NotFound {
                volume_id,
                camera,
                hour_key,
                source: format!("hidx_file_error:{reason}"),
            }
        }
    }
}

enum Snapshot {
    Present {
        source: String,
        hour: ActualHourState,
    },
    Deleted {
        volume_id: String,
        camera: String,
        hour_key: String,
        source: String,
    },
    NotFound {
        volume_id: String,
        camera: String,
        hour_key: String,
        source: String,
    },
}

fn snapshot_term<'a>(env: Env<'a>, snapshot: Snapshot) -> NifResult<Term<'a>> {
    match snapshot {
        Snapshot::Present { source, hour } => Term::map_new(env)
            .map_put("status", "present")?
            .map_put("source", source)?
            .map_put("volumeId", hour.volume_id.clone())?
            .map_put("camera", hour.camera.clone())?
            .map_put("hourKey", hour.hour_key.clone())?
            .map_put("hourPath", hour.hour_path.clone())?
            .map_put("hidxPath", hour.hidx_path.clone())?
            .map_put("generation", hour.generation)?
            .map_put("diskGeneration", hour.disk_generation)?
            .map_put("dirtyHidx", hour.dirty_hidx)?
            .map_put("hourIndex", hour_index_term(env, &hour)?),
        Snapshot::Deleted {
            volume_id,
            camera,
            hour_key,
            source,
        } => Term::map_new(env)
            .map_put("status", "deleted")?
            .map_put("source", source)?
            .map_put("volumeId", volume_id)?
            .map_put("camera", camera)?
            .map_put("hourKey", hour_key),
        Snapshot::NotFound {
            volume_id,
            camera,
            hour_key,
            source,
        } => Term::map_new(env)
            .map_put("status", "not_found")?
            .map_put("source", source)?
            .map_put("volumeId", volume_id)?
            .map_put("camera", camera)?
            .map_put("hourKey", hour_key),
    }
}

fn install_loaded_hidx_hour(
    key: HourKey,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    loaded: LoadedHidxHour,
    hidx_actual_ttl_ms: i64,
    _hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    now: i64,
) -> ActualHourState {
    // Cold-loaded entries are read cache and must never be pinned (a TTL of
    // 0 used to make them immortal — production accumulated 413k entries
    // against a 100k limit).
    let hidx_actual_ttl_ms = hidx_tail_read_cache_ttl_ms(hidx_actual_ttl_ms);
    let mut segments = HashMap::new();
    let mut layout = hidx_merge_layout(loaded.header.layout, loaded.metadata.layout);
    for segment in &loaded.segments {
        let segment_id = segment.filename.clone();
        layout = hidx_merge_layout(layout, segment.layout);
        segments.insert(
            segment_id.clone(),
            SegmentRecord {
                segment_id: segment_id.clone(),
                path: join_path(&hour_path, &segment.filename),
                unix_ms: segment.unix_ms,
                has_duration: segment.has_duration,
                duration_ms: segment.duration_ms,
                duration_exact: segment.duration_exact,
                duration_from_wall_clock: segment.duration_from_wall_clock,
                bytes: segment.bytes,
                layout: segment.layout,
                init_byterange: segment.init_byterange.clone(),
                segment_byterange: segment.segment_byterange.clone(),
                base_decode_time: segment.base_decode_time,
                fragment_count: segment.fragment_count,
                init_signature: segment.init_signature.clone(),
                durable_indexed: true,
                payload_ref: None,
                payload_bytes: 0,
                hidx_seq: segment.seq,
                status: SegmentStatus::Present,
                delete_task_id: None,
                updated_ms: now,
            },
        );
    }

    let loaded_hour = ActualHourState {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
        hour_key: hour_key.clone(),
        volume_root: volume_root.clone(),
        hour_path: hour_path.clone(),
        hidx_path: hidx_path.clone(),
        layout,
        segments: Arc::new(segments),
        generation: loaded.header.generation,
        dirty_hidx: false,
        disk_generation: loaded.header.generation,
        disk_header: Some(loaded.header.clone()),
        disk_synced: true,
        hidx_syncing: false,
        hidx_syncing_since_ms: 0,
        hidx_disk_contested: false,
        hidx_updated_while_sync: false,
        disk_baseline: DiskBaselineState::Present,
        last_materialized_at_ms: now,
        loaded_from: "hidx_file".to_string(),
        expires_at_ms: expires_at(now, hidx_actual_ttl_ms),
        is_head: false,
        deleted: false,
        updated_ms: now,
        evicted: false,
        disk_mirror: None,
        summary_cache: None,
    };
    // The mirror reflects the PURE disk state (pre-merge): what the file actually holds.
    let disk_mirror = hidx_disk_mirror_from_hour(&loaded_hour, now, TTL_INFINITY_MS);

    let (hour, summary) = HIDX_STATE.with_entry_mut(
        &key,
        || loaded_hour.clone(),
        |existing| {
            let mut hour = loaded_hour.clone();
            // Merge live (possibly newer) Actual state over the disk baseline. When the
            // entry was just created by init, this merges the loaded hour with itself and
            // is a no-op.
            hour.generation = hour.generation.max(existing.generation);
            hour.expires_at_ms = hour.expires_at_ms.max(existing.expires_at_ms);
            hour.is_head = existing.is_head;
            hour.updated_ms = hour.updated_ms.max(existing.updated_ms);
            hour.hidx_syncing = existing.hidx_syncing;
            // Carry the take timestamp with the flag: a merged entry with
            // hidx_syncing=true but since_ms=0 reads as instantly rescuable
            // and a second materializer pass would re-take the live hour.
            hour.hidx_syncing_since_ms = existing.hidx_syncing_since_ms;
            hour.hidx_updated_while_sync = existing.hidx_updated_while_sync;
            hour.hidx_disk_contested = existing.hidx_disk_contested;
            for (segment_id, segment) in existing.segments.iter() {
                if segment.hidx_seq == 0 || segment.status != SegmentStatus::Present {
                    Arc::make_mut(&mut hour.segments).insert(segment_id.clone(), segment.clone());
                } else if !hour.segments.contains_key(segment_id) {
                    // A seq'd Present segment the file on disk does NOT hold:
                    // possible after a contested stale write replaced a newer
                    // file (baseline was poisoned to Unknown). The seq encodes
                    // a record position that no longer exists — reset it so
                    // the next materialization re-appends the segment against
                    // the reloaded baseline instead of silently dropping it.
                    let mut recovered = segment.clone();
                    recovered.hidx_seq = 0;
                    Arc::make_mut(&mut hour.segments).insert(segment_id.clone(), recovered);
                }
            }
            assign_missing_hidx_seq(&mut hour, now);
            hour.dirty_hidx = existing.dirty_hidx || hidx_hour_has_materializable_diff(&hour);
            hour.disk_synced = !hour.dirty_hidx;
            if hour.dirty_hidx && hour.hidx_syncing {
                hour.hidx_updated_while_sync = true;
            }
            hour.disk_mirror = if hour.dirty_hidx {
                disk_mirror.clone()
            } else {
                None
            };

            let summary = hour_summary(&hour);
            *existing = hour.clone();
            (hour, summary)
        },
    );
    HIDX_STATE.index(&key);

    // INVARIANT (intentional HIDX -> CIDX reconciliation, not a boundary leak):
    // CIDX Actual per-hour summaries are a *derived* camera-level rollup of HIDX Actual hours.
    // Only HIDX holds the full per-hour segment set (disk baseline ∪ committed Actual segments),
    // so only here can the correct, complete summary be computed. This matters because a commit
    // that lands while the HIDX baseline is still deferred publishes a PARTIAL CIDX summary
    // (Actual segments only); the disk-side `install_cidx_snapshot` cannot repair it (it
    // or_inserts summaries, it cannot merge segment sets it doesn't have). This baseline
    // cold-load is the authoritative point that overwrites that partial summary with the full
    // one. Removing this call would leave CIDX materializing partial hour summaries after a
    // restart-with-disk-data — do not decouple without moving full-summary computation here.
    // The hour entry lock is already RELEASED here (one-entry-lock discipline).
    ensure_cidx_summary_matches_hidx_summary(
        volume_id,
        camera,
        volume_root,
        summary,
        now,
        cidx_actual_ttl_ms,
    );
    // The merge above bumps updated_ms (orphaning any pending queue event) and can keep the
    // hour dirty (deferred-baseline commits merged over a fresh disk load). Publish a fresh
    // event carrying the FINAL updated_ms; the helper is a ready-gated no-op otherwise.
    // Without this, a read-path cold load racing a commit left the hour dirty forever
    // (queue-only selection, no fallback scan).
    enqueue_hidx_materialization_for_key(&key);
    hour
}

fn ensure_cidx_summary_matches_hidx_hour(
    hour: &ActualHourState,
    now: i64,
    cidx_actual_ttl_ms: i64,
) {
    if hour.deleted {
        return;
    }

    let summary = hour_summary(hour);
    ensure_cidx_summary_matches_hidx_summary(
        hour.volume_id.clone(),
        hour.camera.clone(),
        hour.volume_root.clone(),
        summary,
        now,
        cidx_actual_ttl_ms,
    );
}

fn ensure_cidx_summary_matches_hidx_summary(
    volume_id: String,
    camera: String,
    volume_root: String,
    summary: HourSummary,
    now: i64,
    cidx_actual_ttl_ms: i64,
) {
    if !summary.durable_indexed {
        return;
    }

    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let current_matches = CIDX_STATE.entry(&key).is_some_and(|entry| {
        entry
            .lock()
            .unwrap()
            .hours
            .get(&summary.hour_key)
            .is_some_and(|current| cidx_summary_matches_hidx_summary(current, &summary))
    });

    if !current_matches {
        put_camera_summary(
            volume_id,
            camera,
            volume_root,
            summary,
            now,
            cidx_actual_ttl_ms,
        );
    }
}

fn cidx_summary_matches_hidx_summary(current: &HourSummary, hidx_summary: &HourSummary) -> bool {
    current.durable_indexed == hidx_summary.durable_indexed
        && current.hour_path == hidx_summary.hour_path
        && current.layout == hidx_summary.layout
        && hour_summaries_cidx_equal(current, hidx_summary)
}

fn install_known_absent_hidx_hour(
    key: HourKey,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    hidx_actual_ttl_ms: i64,
    now: i64,
    loaded_from: &str,
) {
    // Negative-cache entries expire like any other read cache (see
    // install_loaded_hidx_hour).
    let hidx_actual_ttl_ms = hidx_tail_read_cache_ttl_ms(hidx_actual_ttl_ms);
    if HIDX_STATE
        .entry(&key)
        .is_some_and(|entry| !entry.lock().unwrap().deleted)
    {
        return;
    }

    let generation = next_generation();
    let hour = ActualHourState {
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        layout: HIDX_LAYOUT_UNKNOWN,
        segments: Arc::new(HashMap::new()),
        generation,
        dirty_hidx: false,
        disk_generation: generation,
        disk_header: None,
        disk_synced: true,
        hidx_syncing: false,
        hidx_syncing_since_ms: 0,
        hidx_disk_contested: false,
        hidx_updated_while_sync: false,
        disk_baseline: DiskBaselineState::KnownMissing,
        last_materialized_at_ms: now,
        loaded_from: loaded_from.to_string(),
        expires_at_ms: expires_at(now, hidx_actual_ttl_ms),
        is_head: false,
        deleted: true,
        updated_ms: now,
        evicted: false,
        disk_mirror: None,
        summary_cache: None,
    };

    HIDX_STATE.with_entry_mut(
        &key,
        || hour.clone(),
        |existing| {
            // Re-check under the lock: a live hour may have appeared since the fast check
            // above (the fresh init clone has deleted=true, so it always proceeds).
            if !existing.deleted {
                return;
            }
            *existing = hour.clone();
        },
    );
    HIDX_STATE.index(&key);
}

#[allow(clippy::too_many_arguments)]
fn install_empty_hidx_baseline_hour(
    key: HourKey,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    disk_baseline: DiskBaselineState,
    hidx_actual_ttl_ms: i64,
    now: i64,
    loaded_from: &str,
) {
    let empty_hour = ActualHourState {
        volume_id,
        camera,
        hour_key,
        volume_root,
        hour_path,
        hidx_path,
        layout: HIDX_LAYOUT_UNKNOWN,
        segments: Arc::new(HashMap::new()),
        generation: 0,
        dirty_hidx: false,
        disk_generation: 0,
        disk_header: None,
        disk_synced: disk_baseline == DiskBaselineState::KnownMissing,
        hidx_syncing: false,
        hidx_syncing_since_ms: 0,
        hidx_disk_contested: false,
        hidx_updated_while_sync: false,
        disk_baseline,
        last_materialized_at_ms: 0,
        loaded_from: loaded_from.to_string(),
        expires_at_ms: expires_at(now, hidx_actual_ttl_ms),
        is_head: false,
        deleted: false,
        updated_ms: now,
        evicted: false,
        disk_mirror: None,
        summary_cache: None,
    };

    HIDX_STATE.with_entry_mut(
        &key,
        || empty_hour.clone(),
        |hour| {
            // When the hour already carries committed (Actual) segments that are not yet on
            // disk — the deferred-baseline commit path inserts them before the materializer
            // loads the baseline — every committed segment must be kept; only the baseline
            // bookkeeping is recorded (rebuilding a fresh empty hour would drop them). The
            // fresh init clone runs through the same merge and ends identical to empty_hour.
            if !hidx_needs_disk_read(Some(hour)) {
                return;
            }
            hour.disk_baseline = disk_baseline;
            hour.disk_header = None;
            hour.disk_generation = 0;
            // KnownMissing lets seq be assigned now; LoadFailed leaves seq==0 for a later retry.
            assign_missing_hidx_seq(hour, now);
            hour.dirty_hidx = hour.dirty_hidx || hidx_hour_has_materializable_diff(hour);
            hour.disk_synced = !hour.dirty_hidx;
            if hour.dirty_hidx && hour.hidx_syncing {
                hour.hidx_updated_while_sync = true;
            }
            // Parity with the historical fresh-hour branch: an empty hour whose baseline
            // read FAILED is not synced (KnownMissing is — empty actual == missing file).
            if hour.segments.is_empty() && hour.generation == 0 {
                hour.disk_synced = disk_baseline == DiskBaselineState::KnownMissing;
            }
            hour.disk_mirror = None;
        },
    );
    HIDX_STATE.index(&key);
    // The merge may leave the hour dirty (deferred commits over a missing/failed baseline);
    // ready-gated no-op otherwise.
    enqueue_hidx_materialization_for_key(&key);
}

#[allow(clippy::too_many_arguments)]
fn ensure_hidx_disk_baseline_known(
    key: HourKey,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    hour_path: String,
    hidx_path: String,
    hidx_actual_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    now: i64,
) -> bool {
    let hour_needs_disk_read = |key: &HourKey| match HIDX_STATE.entry(key) {
        Some(entry) => hidx_needs_disk_read(Some(&entry.lock().unwrap())),
        None => true,
    };

    if !hour_needs_disk_read(&key) {
        return true;
    }

    let loaded = if hidx_path.is_empty() {
        Err("missing_hidx_path".to_string())
    } else {
        load_hidx_hour_from_file(&volume_id, &hidx_path)
    };

    if !hour_needs_disk_read(&key) {
        return true;
    }

    match loaded {
        Ok(Some(loaded)) => {
            install_loaded_hidx_hour(
                key,
                volume_id,
                camera,
                hour_key,
                volume_root,
                hour_path,
                hidx_path,
                loaded,
                hidx_actual_ttl_ms,
                hidx_disk_mirror_ttl_ms,
                cidx_actual_ttl_ms,
                now,
            );
            HIDX_COUNTERS
                .actual_cold_loads
                .fetch_add(1, Ordering::Relaxed);
            true
        }
        Ok(None) => {
            install_empty_hidx_baseline_hour(
                key,
                volume_id,
                camera,
                hour_key,
                volume_root,
                hour_path,
                hidx_path,
                DiskBaselineState::KnownMissing,
                hidx_actual_ttl_ms,
                now,
                "hidx_file_not_found",
            );
            HIDX_COUNTERS.not_found.fetch_add(1, Ordering::Relaxed);
            true
        }
        Err(_reason) => {
            install_empty_hidx_baseline_hour(
                key,
                volume_id,
                camera,
                hour_key,
                volume_root,
                hour_path,
                hidx_path,
                DiskBaselineState::LoadFailed,
                hidx_actual_ttl_ms,
                now,
                "hidx_file_error",
            );
            HIDX_COUNTERS
                .actual_load_failures
                .fetch_add(1, Ordering::Relaxed);
            false
        }
    }
}

fn hidx_disk_mirror_segments_from_hour(
    hour: &ActualHourState,
) -> HashMap<String, HidxDiskMirrorSegment> {
    hour.segments
        .iter()
        .filter(|(_segment_id, segment)| segment.hidx_seq > 0)
        .map(|(segment_id, segment)| {
            (
                segment_id.clone(),
                HidxDiskMirrorSegment {
                    segment_id: segment.segment_id.clone(),
                    path: segment.path.clone(),
                    unix_ms: segment.unix_ms,
                    duration_ms: segment.duration_ms,
                    bytes: segment.bytes,
                    hidx_seq: segment.hidx_seq,
                },
            )
        })
        .collect::<HashMap<_, _>>()
}

fn hidx_disk_mirror_segments_bytes(segments: &HashMap<String, HidxDiskMirrorSegment>) -> u64 {
    segments
        .values()
        .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes))
}

fn append_retention_candidates(
    key: &HourKey,
    hour: &ActualHourState,
    cutoff_ms: i64,
    max: usize,
    candidates: &mut Vec<RetentionCandidate>,
) {
    if hour.deleted {
        return;
    }

    let mut segments = hour.segments.values().collect::<Vec<_>>();
    segments.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });

    for segment in segments {
        if candidates.len() >= max {
            return;
        }

        if segment.durable_indexed
            && segment.status == SegmentStatus::Present
            && segment.unix_ms < cutoff_ms
        {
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
    let mut durable_marked = 0_u64;
    let mut missing = 0_u64;
    let mut duplicate = 0_u64;

    let durable_projection_changed = status == SegmentStatus::Deleted;
    let segment_ids_len = segment_ids.len() as u64;
    let summary = HIDX_STATE.with_existing_entry_mut(&key, |hour| {
        let needs_hidx_baseline = durable_projection_changed
            && segment_ids.iter().any(|segment_id| {
                hour.segments
                    .get(segment_id)
                    .is_some_and(|segment| segment.durable_indexed)
            });
        if needs_hidx_baseline {
            ensure_hidx_disk_mirror_baseline(hour, now);
        }
        for segment_id in segment_ids {
            match Arc::make_mut(&mut hour.segments).get_mut(&segment_id) {
                Some(segment) if segment.status == SegmentStatus::Present => {
                    segment.status = status;
                    segment.delete_task_id = delete_task_id.clone();
                    segment.updated_ms = now;
                    marked = marked.saturating_add(1);
                    if segment.durable_indexed {
                        durable_marked = durable_marked.saturating_add(1);
                    }
                }
                Some(_segment) => {
                    duplicate = duplicate.saturating_add(1);
                }
                None => {
                    missing = missing.saturating_add(1);
                }
            }
        }

        if marked > 0 {
            hour.generation = generation;
            hour.summary_cache = None;
            if durable_marked > 0 {
                if status == SegmentStatus::Deleted {
                    mark_hour_hidx_dirty(hour);
                } else {
                    hour.disk_synced = !hour.dirty_hidx;
                }
            }
            hour.updated_ms = now;
        }
        (hour.volume_root.clone(), hour_summary(hour))
    });
    if summary.is_none() {
        missing = missing.saturating_add(segment_ids_len);
    } else {
        // Every status mark bumps hour.updated_ms, which orphans a dirty hour's pending
        // queue event (DeleteQueued/DeleteActive/DeleteFailed included, not just Deleted);
        // re-publish unconditionally — ready-gated no-op otherwise.
        enqueue_hidx_materialization_for_key(&key);
    }

    if durable_projection_changed {
        if let Some((volume_root, summary)) = summary {
            put_camera_summary(
                volume_id,
                camera,
                volume_root,
                summary,
                now,
                TTL_PRESERVE_MS,
            );
        }
    }

    let mut counters = ACTUAL_COUNTERS.lock().unwrap();
    match status {
        SegmentStatus::DeleteQueued => {
            counters.delete_queued_segments = counters.delete_queued_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteActive => {
            counters.delete_active_segments = counters.delete_active_segments.saturating_add(marked)
        }
        SegmentStatus::Deleted => {
            counters.delete_done_segments = counters.delete_done_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteFailed => {
            counters.delete_failed_segments = counters.delete_failed_segments.saturating_add(marked)
        }
        SegmentStatus::Present => {}
    }
    counters.duplicate_delete_skips = counters.duplicate_delete_skips.saturating_add(duplicate);
    counters.missing_delete_marks = counters.missing_delete_marks.saturating_add(missing);
    marked
}

fn mark_segments_by_task(delete_task_id: String, status: SegmentStatus) -> u64 {
    if delete_task_id.is_empty() {
        return 0;
    }

    let now = now_ms();
    let mut marked = 0_u64;
    let mut changed = Vec::new();
    let mut hidx_changed = Vec::new();

    let durable_projection_changed = status == SegmentStatus::Deleted;
    for (key, entry) in HIDX_STATE.snapshot() {
        let mut hour_guard = entry.lock().unwrap();
        let hour = &mut *hour_guard;
        if !hour
            .segments
            .values()
            .any(|segment| segment.delete_task_id.as_deref() == Some(delete_task_id.as_str()))
        {
            continue;
        }
        if durable_projection_changed {
            // Pre-mutation capture: the mirror is the diff base for the delete
            // materialization of this hour.
            ensure_hidx_disk_mirror_baseline(hour, now);
        }
        let mut hour_changed = false;
        let mut durable_changed = false;

        for segment in Arc::make_mut(&mut hour.segments).values_mut() {
            if segment.delete_task_id.as_deref() == Some(delete_task_id.as_str()) {
                segment.status = status;
                segment.updated_ms = now;
                marked = marked.saturating_add(1);
                hour_changed = true;
                if segment.durable_indexed {
                    durable_changed = true;
                }
            }
        }

        if hour_changed {
            hour.generation = next_generation();
            hour.summary_cache = None;
            if durable_changed {
                if status == SegmentStatus::Deleted {
                    mark_hour_hidx_dirty(hour);
                } else {
                    hour.disk_synced = !hour.dirty_hidx;
                }
            }
            hour.updated_ms = now;
            // Every mutated hour needs its queue event refreshed (the updated_ms bump
            // orphans the pending one), not only the Deleted transitions.
            hidx_changed.push(key.clone());
            if durable_projection_changed {
                changed.push((
                    key.volume_id.clone(),
                    key.camera.clone(),
                    hour.volume_root.clone(),
                    hour_summary(hour),
                ));
            }
        }
    }

    for (volume_id, camera, volume_root, summary) in changed {
        put_camera_summary(
            volume_id,
            camera,
            volume_root,
            summary,
            now,
            TTL_PRESERVE_MS,
        );
    }
    for key in hidx_changed {
        enqueue_hidx_materialization_for_key(&key);
    }

    let mut counters = ACTUAL_COUNTERS.lock().unwrap();
    match status {
        SegmentStatus::DeleteActive => {
            counters.delete_active_segments = counters.delete_active_segments.saturating_add(marked)
        }
        SegmentStatus::Deleted => {
            counters.delete_done_segments = counters.delete_done_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteFailed => {
            counters.delete_failed_segments = counters.delete_failed_segments.saturating_add(marked)
        }
        SegmentStatus::DeleteQueued | SegmentStatus::Present => {}
    }
    marked
}

fn put_camera_summary(
    volume_id: String,
    camera: String,
    volume_root: String,
    summary: HourSummary,
    now_ms: i64,
    cidx_actual_ttl_ms: i64,
) {
    let key = CameraKey {
        volume_id: volume_id.clone(),
        camera: camera.clone(),
    };
    let durable_indexed = summary.durable_indexed;
    CIDX_STATE.with_entry_mut(
        &key,
        || {
            new_actual_camera_state(
                volume_id.clone(),
                camera.clone(),
                volume_root.clone(),
                now_ms,
                cidx_actual_ttl_ms,
            )
        },
        |camera_state| {
            put_camera_summary_into(
                camera_state,
                volume_root.clone(),
                summary,
                now_ms,
                cidx_actual_ttl_ms,
            );
        },
    );

    // Unconditional (ready-gated helper): a non-durable put still bumps updated_ms, which
    // would orphan a dirty camera's pending queue event.
    let _ = durable_indexed;
    enqueue_cidx_materialization_for_key(&key);
}

/// Full recompute of the present-segment aggregates (the historical `hour_summary`
/// body). O(n log n); used to (re)populate `summary_cache` when it is dirty.
fn compute_hour_present_summary(hour: &ActualHourState) -> HourPresentSummary {
    let mut present = hour
        .segments
        .values()
        .filter(|segment| segment.status == SegmentStatus::Present)
        .collect::<Vec<_>>();
    present.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });

    let durable_any = hour
        .segments
        .values()
        .filter(|segment| segment.durable_indexed)
        .count() as u64;

    HourPresentSummary {
        count: present.len() as u64,
        bytes: present
            .iter()
            .fold(0_u64, |acc, segment| acc.saturating_add(segment.bytes)),
        durable_any,
        from_unix_ms: present.first().map(|segment| segment.unix_ms),
        to_unix_ms: present.last().map(|segment| segment.unix_ms),
        ranges: ranges_for_segments(&present),
        max_key: present
            .last()
            .map(|segment| (segment.unix_ms, segment.segment_id.clone())),
    }
}

/// Assemble the public `HourSummary` from cached present aggregates plus the hour's
/// live metadata (generation / hidx sync flags, which are cheap and always current).
fn assemble_hour_summary(hour: &ActualHourState, present: &HourPresentSummary) -> HourSummary {
    HourSummary {
        hour_key: hour.hour_key.clone(),
        hour_path: hour.hour_path.clone(),
        layout: hour.layout,
        durable_indexed: present.durable_any > 0,
        generation: hour.generation,
        hidx_source_generation: hour.generation,
        hidx_materialized_generation: hour.disk_generation,
        hidx_status: if !hour.dirty_hidx && hour.disk_synced {
            HidxMaterializationStatus::Materialized
        } else {
            HidxMaterializationStatus::Pending
        },
        updated_ms: hour.updated_ms,
        count: present.count,
        from_unix_ms: present.from_unix_ms,
        to_unix_ms: present.to_unix_ms,
        bytes: present.bytes,
        ranges: present.ranges.clone(),
        expires_at_ms: if present.count == 0 {
            TTL_INFINITY_MS
        } else {
            hour.expires_at_ms
        },
    }
}

/// Read-only summary. Uses the cache when warm, otherwise recomputes without storing
/// (callers here only hold `&hour`). Behaviour is identical to the previous version.
fn hour_summary(hour: &ActualHourState) -> HourSummary {
    match &hour.summary_cache {
        Some(present) => assemble_hour_summary(hour, present),
        None => assemble_hour_summary(hour, &compute_hour_present_summary(hour)),
    }
}

/// Summary on the commit fast-path: populates the cache on first use so subsequent
/// monotonic commits are O(1) via `apply_commit_to_summary_cache`.
fn hour_summary_cached(hour: &mut ActualHourState) -> HourSummary {
    if hour.summary_cache.is_none() {
        hour.summary_cache = Some(compute_hour_present_summary(hour));
    }
    let present = hour.summary_cache.as_ref().unwrap();
    assemble_hour_summary(hour, present)
}

/// Fold one just-committed Present segment into the cached aggregates.
///
/// Only strictly-monotonic, brand-new appends are updated in place (the overwhelmingly
/// common realtime-ingest case); anything else drops the cache to `None` so the next
/// read recomputes it exactly. This keeps the incremental result bit-identical to a
/// full `compute_hour_present_summary`.
fn apply_commit_to_summary_cache(
    hour: &mut ActualHourState,
    segment_id: &str,
    unix_ms: i64,
    bytes: u64,
    duration_ms: i64,
    durable_indexed: bool,
    replaced_existing: bool,
) {
    if replaced_existing {
        // Re-commit of an existing id: byte/duration/status delta is unknown here.
        hour.summary_cache = None;
        return;
    }
    let Some(present) = hour.summary_cache.as_mut() else {
        // Cache already dirty; leave it for a lazy recompute on the next read.
        return;
    };
    let key = (unix_ms, segment_id.to_string());
    let monotonic = match &present.max_key {
        Some(max) => key > *max,
        None => true,
    };
    if !monotonic {
        hour.summary_cache = None;
        return;
    }
    present.count = present.count.saturating_add(1);
    present.bytes = present.bytes.saturating_add(bytes);
    if durable_indexed {
        present.durable_any = present.durable_any.saturating_add(1);
    }
    if present.from_unix_ms.is_none() {
        present.from_unix_ms = Some(unix_ms);
    }
    present.to_unix_ms = Some(unix_ms);
    append_range(&mut present.ranges, unix_ms, duration_ms);
    present.max_key = Some(key);
}

fn hidx_hour_has_materializable_diff(hour: &ActualHourState) -> bool {
    hour.segments.values().any(|segment| {
        segment.durable_indexed
            && ((segment.status == SegmentStatus::Present
                && hidx_present_segment_pending_materialization(hour, segment))
                || (segment.status == SegmentStatus::Deleted && segment.hidx_seq > 0))
    })
}

fn hidx_present_segment_pending_materialization(
    hour: &ActualHourState,
    segment: &SegmentRecord,
) -> bool {
    if segment.hidx_seq == 0 {
        return true;
    }

    match hour.disk_header.as_ref() {
        Some(header) => segment.hidx_seq > header.record_count,
        None => true,
    }
}

fn deleted_hour_summary(
    hour_key: String,
    hour_path: String,
    generation: u64,
    hidx_materialized_generation: u64,
    hidx_status: HidxMaterializationStatus,
    durable_indexed: bool,
    now_ms: i64,
    ttl_ms: i64,
) -> HourSummary {
    HourSummary {
        hour_key,
        hour_path,
        layout: HIDX_LAYOUT_UNKNOWN,
        durable_indexed,
        generation,
        hidx_source_generation: generation,
        hidx_materialized_generation,
        hidx_status,
        updated_ms: now_ms,
        count: 0,
        from_unix_ms: None,
        to_unix_ms: None,
        bytes: 0,
        ranges: Vec::new(),
        expires_at_ms: expires_at(now_ms, ttl_ms),
    }
}

fn cidx_disk_hour_summary(
    entry: &CidxSnapshotEntry,
    camera_path: &str,
    cidx_generation: u64,
    now_ms: i64,
    ttl_ms: i64,
) -> HourSummary {
    HourSummary {
        hour_key: entry.hour_key.clone(),
        hour_path: join_path(camera_path, &entry.hour_key),
        layout: HIDX_LAYOUT_UNKNOWN,
        durable_indexed: true,
        generation: cidx_generation,
        hidx_source_generation: entry.generation,
        hidx_materialized_generation: entry.generation,
        hidx_status: HidxMaterializationStatus::Materialized,
        updated_ms: now_ms,
        count: entry.segment_count,
        from_unix_ms: entry.from_unix_ms,
        to_unix_ms: entry.to_unix_ms,
        bytes: entry.bytes,
        ranges: cidx_snapshot_ranges(entry),
        expires_at_ms: expires_at(now_ms, ttl_ms),
    }
}

fn cidx_snapshot_ranges(entry: &CidxSnapshotEntry) -> Vec<RangeRecord> {
    let Some(from_ms) = entry.from_unix_ms else {
        return Vec::new();
    };
    let Some(to_ms) = entry.to_unix_ms else {
        return Vec::new();
    };
    if to_ms < from_ms {
        return Vec::new();
    }

    let from = from_ms.div_euclid(1_000);
    let duration = ((to_ms.saturating_sub(from_ms).max(1) + 999) / 1_000).max(1);
    vec![RangeRecord { from, duration }]
}

fn ranges_for_segments(segments: &[&SegmentRecord]) -> Vec<RangeRecord> {
    let mut ranges: Vec<RangeRecord> = Vec::new();
    for segment in segments {
        append_range(&mut ranges, segment.unix_ms, segment.duration_ms);
    }
    ranges
}

/// Merge a single segment (given in wall-clock ms) into an ordered range list, either
/// extending the last range or starting a new one. Shared by the full recompute and the
/// commit fast-path so both produce identical ranges.
fn append_range(ranges: &mut Vec<RangeRecord>, unix_ms: i64, duration_ms: i64) {
    let from = unix_ms.div_euclid(1_000);
    let duration = ((duration_ms.max(1) + 999) / 1_000).max(1);
    let to = from.saturating_add(duration);

    match ranges.last_mut() {
        Some(last) if last.from.saturating_add(last.duration).saturating_add(1) >= from => {
            let last_to = last.from.saturating_add(last.duration);
            last.duration = last_to.max(to).saturating_sub(last.from);
        }
        _ => ranges.push(RangeRecord { from, duration }),
    }
}

fn cidx_camera_snapshot_from_state_term<'a>(
    env: Env<'a>,
    camera_state: &ActualCameraState,
) -> NifResult<Term<'a>> {
    let mut hours = Term::map_new(env);
    let mut summaries = camera_state.hours.values().collect::<Vec<_>>();
    summaries.sort_by(|left, right| left.hour_key.cmp(&right.hour_key));

    for summary in summaries {
        if summary.count == 0 || camera_state.deleted_hours.contains(&summary.hour_key) {
            continue;
        }
        hours = hours.map_put(
            summary.hour_key.clone(),
            cidx_camera_snapshot_hour_term(env, camera_state, summary)?,
        )?;
    }

    Term::map_new(env)
        .map_put("status", "present")?
        .map_put("source", "cidx_actual")?
        .map_put("volumeId", camera_state.volume_id.clone())?
        .map_put("volumeRoot", camera_state.volume_root.clone())?
        .map_put("camera", camera_state.camera.clone())?
        .map_put("generation", camera_state.generation)?
        .map_put("diskGeneration", camera_state.disk_generation)?
        .map_put("dirtyCidx", camera_state.dirty_cidx)?
        .map_put("hours", hours)
}

fn cidx_camera_snapshot_hour_term<'a>(
    env: Env<'a>,
    camera_state: &ActualCameraState,
    summary: &HourSummary,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("hourKey", summary.hour_key.clone())?
        .map_put("hourPath", summary.hour_path.clone())?
        .map_put("generation", summary.generation)?
        .map_put("hidxGeneration", summary.hidx_source_generation)?
        .map_put(
            "hidxMaterializedGeneration",
            summary.hidx_materialized_generation,
        )?
        .map_put(
            "hidxStatus",
            hidx_materialization_status_str(summary.hidx_status),
        )?
        .map_put(
            "hourIndex",
            hour_summary_index_term(env, &camera_state.camera, summary)?,
        )
}

fn hour_index_term<'a>(env: Env<'a>, hour: &ActualHourState) -> NifResult<Term<'a>> {
    let summary = hour_summary(hour);
    let mut segments = hour
        .segments
        .values()
        .filter(|segment| segment.status == SegmentStatus::Present)
        .collect::<Vec<_>>();
    segments.sort_by(|left, right| {
        (left.unix_ms, &left.segment_id).cmp(&(right.unix_ms, &right.segment_id))
    });
    let segment_terms = segments
        .iter()
        .map(|segment| segment_term(env, segment))
        .collect::<NifResult<Vec<_>>>()?;

    hour_summary_index_term(env, &hour.camera, &summary)?
        .map_put("segments", segment_terms)?
        .map_put("hidx_path", hour.hidx_path.clone())?
        .map_put("loaded_from", hour.loaded_from.clone())
}

fn hour_summary_index_term<'a>(
    env: Env<'a>,
    camera: &str,
    summary: &HourSummary,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("version", 1)?
        .map_put("camera", camera.to_string())?
        .map_put("hour_key", summary.hour_key.clone())?
        .map_put("hour_path", summary.hour_path.clone())?
        .map_put("layout", hidx_layout_str(summary.layout))?
        .map_put("generation", summary.hidx_source_generation)?
        .map_put("summary", summary_term(env, summary)?)
}

fn summary_term<'a>(env: Env<'a>, summary: &HourSummary) -> NifResult<Term<'a>> {
    let ranges = summary
        .ranges
        .iter()
        .map(|range| {
            Term::map_new(env)
                .map_put("from", range.from)?
                .map_put("duration", range.duration)
        })
        .collect::<NifResult<Vec<_>>>()?;

    Term::map_new(env)
        .map_put("count", summary.count)?
        .map_put("from_unix_ms", summary.from_unix_ms.unwrap_or(0))?
        .map_put("to_unix_ms", summary.to_unix_ms.unwrap_or(0))?
        .map_put("ranges", ranges)?
        .map_put("bytes", summary.bytes)?
        .map_put("durable_indexed", summary.durable_indexed)
}

fn segment_term<'a>(env: Env<'a>, segment: &SegmentRecord) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env)
        .map_put("filename", segment.segment_id.clone())?
        .map_put("unix", segment.unix_ms.div_euclid(1_000))?
        .map_put("unix_ms", segment.unix_ms)?
        .map_put("size", segment.bytes)?
        .map_put("layout", hidx_layout_str(segment.layout))?
        .map_put("status", segment_status_str(segment.status))?
        .map_put("hidxSeq", segment.hidx_seq)?
        .map_put("durable_indexed", segment.durable_indexed)?;

    if segment.has_duration {
        term = term
            .map_put("duration", segment.duration_ms as f64 / 1_000.0)?
            .map_put("duration_exact", segment.duration_exact)?;
        if segment.duration_from_wall_clock {
            term = term.map_put("duration_from_wall_clock", true)?;
        }
    }
    if let Some(range) = &segment.init_byterange {
        term = term.map_put("init_byterange", hidx_byterange_term(env, range)?)?;
    }
    if let Some(range) = &segment.segment_byterange {
        term = term.map_put("segment_byterange", hidx_byterange_term(env, range)?)?;
    }
    if let Some(value) = segment.base_decode_time {
        term = term.map_put("base_decode_time", value)?;
    }
    if let Some(value) = segment.fragment_count {
        term = term.map_put("fragment_count", value)?;
    }
    if let Some(value) = &segment.init_signature {
        term = term.map_put("init_signature", value.clone())?;
    }
    if let Some(value) = &segment.payload_ref {
        term = term.map_put("payload_ref", value.clone())?;
    }
    if segment.payload_bytes > 0 {
        term = term.map_put("payload_bytes", segment.payload_bytes)?;
    }

    Ok(term)
}

fn hidx_byterange_term<'a>(env: Env<'a>, range: &HidxByteRange) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("offset", range.offset)?
        .map_put("length", range.length)
}

fn load_hidx_hour_from_file(volume_id: &str, path: &str) -> Result<Option<LoadedHidxHour>, String> {
    // Baseline cold-load reads go through the gateway (IndexRead) like every other disk
    // touch: after a restart hundreds of these can queue at once on cold caches.
    let _io_permit = crate::native_io_gateway_bounded_acquire(
        crate::NativeIoGatewayClass::IndexRead,
        volume_id,
        1,
        std::ptr::null(),
    );
    let body = match fs::read(path) {
        Ok(body) => body,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("hidx_read_failed:{error}")),
    };
    if body.len() < HIDX_RECORDS_OFFSET {
        return Err("hidx_short_file".to_string());
    }
    let header =
        decode_hidx_header_pair(&body[..HIDX_RECORDS_OFFSET]).ok_or("hidx_invalid_header")?;
    let committed = header.committed_offset as usize;
    if committed < HIDX_RECORDS_OFFSET || committed > body.len() {
        return Err("hidx_invalid_committed_offset".to_string());
    }
    let records = decode_hidx_records(&body[HIDX_RECORDS_OFFSET..committed])?;
    records_to_loaded_hour(header, records).map(Some)
}

enum DecodedRecord {
    Metadata(LoadedHidxMetadata),
    Segment(LoadedHidxSegment),
    Skip,
}

struct RawHidxRecord<'a> {
    record_type: u16,
    version: u16,
    seq: u64,
    payload: &'a [u8],
}

fn decode_hidx_records(body: &[u8]) -> Result<Vec<RawHidxRecord<'_>>, String> {
    let mut offset = 0_usize;
    let mut records = Vec::new();
    while offset < body.len() {
        if body.len().saturating_sub(offset) < 24 {
            return Err("hidx_short_frame".to_string());
        }
        if &body[offset..offset + 4] != HIDX_FRAME_MAGIC {
            return Err("hidx_bad_frame_magic".to_string());
        }
        let record_type = read_u16_be(body, offset + 4).ok_or("hidx_bad_record_type")?;
        let version = read_u16_be(body, offset + 6).ok_or("hidx_bad_record_version")?;
        let seq = read_u64_be(body, offset + 8).ok_or("hidx_bad_seq")?;
        let payload_len = read_u32_be(body, offset + 16).ok_or("hidx_bad_payload_len")? as usize;
        let crc = read_u32_be(body, offset + 20).ok_or("hidx_bad_crc")?;
        let payload_start = offset + 24;
        let payload_end = payload_start.saturating_add(payload_len);
        if payload_end > body.len() {
            return Err("hidx_short_payload".to_string());
        }
        let payload = &body[payload_start..payload_end];
        if crc32fast::hash(payload) != crc {
            return Err("hidx_crc_mismatch".to_string());
        }
        records.push(RawHidxRecord {
            record_type,
            version,
            seq,
            payload,
        });
        offset = payload_end;
    }
    Ok(records)
}

fn records_to_loaded_hour(
    header: HidxHeader,
    records: Vec<RawHidxRecord<'_>>,
) -> Result<LoadedHidxHour, String> {
    let mut metadata = None;
    let mut segments = Vec::new();

    for record in records {
        match decode_record(&record)? {
            DecodedRecord::Metadata(value) => metadata = Some(value),
            DecodedRecord::Segment(segment) => segments.push(segment),
            DecodedRecord::Skip => {}
        }
    }

    let metadata = metadata.ok_or_else(|| "hidx_missing_metadata".to_string())?;
    let deleted = &metadata.deleted_filenames;
    let segments = segments
        .into_iter()
        .filter(|segment| segment.seq > header.deleted_through_seq)
        .filter(|segment| !deleted.contains(&segment.filename))
        .collect::<Vec<_>>();

    Ok(LoadedHidxHour {
        header,
        metadata,
        segments,
    })
}

fn decode_record(record: &RawHidxRecord<'_>) -> Result<DecodedRecord, String> {
    match (record.record_type, record.version) {
        (HIDX_METADATA_RECORD, HIDX_METADATA_VERSION_V1)
        | (HIDX_METADATA_RECORD, HIDX_METADATA_VERSION_V2)
        | (HIDX_METADATA_RECORD, HIDX_METADATA_VERSION_V3)
        | (HIDX_METADATA_RECORD, HIDX_METADATA_VERSION_V4) => {
            decode_metadata(record.version, record.payload).map(DecodedRecord::Metadata)
        }
        (HIDX_SEGMENT_APPEND_RECORD, HIDX_SEGMENT_VERSION) => {
            decode_segment(record.seq, record.payload).map(DecodedRecord::Segment)
        }
        _ => Ok(DecodedRecord::Skip),
    }
}

fn decode_metadata(version: u16, payload: &[u8]) -> Result<LoadedHidxMetadata, String> {
    if payload.len() < 10 {
        return Err("hidx_metadata_short".to_string());
    }
    let created_at_unix = read_i64_be(payload, 0).ok_or("hidx_metadata_created")?;
    let layout = read_u16_be(payload, 8).ok_or("hidx_metadata_layout")?;
    let mut rest = &payload[10..];
    let (camera, tail) = take_sized_string(rest)?;
    rest = tail;
    let (hour_key, tail) = take_sized_string(rest)?;
    rest = tail;
    let tail = skip_fingerprint(rest)?;

    let (deleted_filenames, tail) = if version == HIDX_METADATA_VERSION_V1 {
        (HashSet::new(), tail)
    } else {
        decode_deleted_filenames(tail)?
    };

    let tail = if version == HIDX_METADATA_VERSION_V3 {
        skip_event_ranges(tail)?
    } else {
        tail
    };

    if !tail.is_empty() {
        return Err("hidx_metadata_tail".to_string());
    }

    Ok(LoadedHidxMetadata {
        camera,
        hour_key,
        created_at_unix,
        layout,
        deleted_filenames,
    })
}

fn decode_segment(seq: u64, payload: &[u8]) -> Result<LoadedHidxSegment, String> {
    if payload.len() < HIDX_SEGMENT_FIXED_PAYLOAD_BYTES {
        return Err("hidx_segment_short".to_string());
    }
    let unix_ms = read_i64_be(payload, 0).ok_or("hidx_segment_unix_ms")?;
    let duration_us = read_i64_be(payload, 16).ok_or("hidx_segment_duration")?;
    let bytes = read_u64_be(payload, 24).ok_or("hidx_segment_size")?;
    let layout = read_u16_be(payload, 32).ok_or("hidx_segment_layout")?;
    let flags = read_u32_be(payload, 34).ok_or("hidx_segment_flags")?;
    let init_byterange = if (flags & HIDX_FLAG_HAS_INIT_BYTERANGE) != 0 {
        Some(HidxByteRange {
            offset: read_u64_be(payload, 38).ok_or("hidx_segment_init_offset")?,
            length: read_u32_be(payload, 46).ok_or("hidx_segment_init_length")?,
        })
    } else {
        None
    };
    let segment_byterange = if (flags & HIDX_FLAG_HAS_SEGMENT_BYTERANGE) != 0 {
        Some(HidxByteRange {
            offset: read_u64_be(payload, 50).ok_or("hidx_segment_segment_offset")?,
            length: read_u32_be(payload, 58).ok_or("hidx_segment_segment_length")?,
        })
    } else {
        None
    };
    let base_decode_time = if (flags & HIDX_FLAG_HAS_BASE_DECODE_TIME) != 0 {
        Some(read_u64_be(payload, 62).ok_or("hidx_segment_base_decode_time")?)
    } else {
        None
    };
    let fragment_count = if (flags & HIDX_FLAG_HAS_FRAGMENT_COUNT) != 0 {
        Some(read_u32_be(payload, 70).ok_or("hidx_segment_fragment_count")?)
    } else {
        None
    };
    let rest = &payload[HIDX_SEGMENT_FIXED_PAYLOAD_BYTES..];
    let (filename, tail) = take_sized_string(rest)?;
    let (init_signature, tail) = take_sized_string(tail)?;
    if !tail.is_empty() {
        return Err("hidx_segment_tail".to_string());
    }
    let has_duration = (flags & HIDX_FLAG_HAS_DURATION) != 0 && duration_us > 0;
    let duration_ms = if (flags & HIDX_FLAG_HAS_DURATION) != 0 && duration_us > 0 {
        (duration_us / 1_000).max(1)
    } else {
        0
    };
    Ok(LoadedHidxSegment {
        seq,
        filename,
        unix_ms,
        has_duration,
        duration_ms,
        duration_exact: (flags & HIDX_FLAG_DURATION_EXACT) != 0,
        duration_from_wall_clock: (flags & HIDX_FLAG_DURATION_FROM_WALL_CLOCK) != 0,
        bytes,
        layout,
        init_byterange,
        segment_byterange,
        base_decode_time,
        fragment_count,
        init_signature: if (flags & HIDX_FLAG_HAS_INIT_SIGNATURE) != 0 && !init_signature.is_empty()
        {
            Some(init_signature)
        } else {
            None
        },
    })
}

fn decode_hidx_header_pair(body: &[u8]) -> Option<HidxHeader> {
    if body.len() < HIDX_RECORDS_OFFSET {
        return None;
    }

    let first = decode_hidx_superblock(&body[0..HIDX_SUPERBLOCK_SIZE]);
    let second = decode_hidx_superblock(&body[HIDX_SUPERBLOCK_SIZE..HIDX_SUPERBLOCK_SIZE * 2]);

    [first, second]
        .into_iter()
        .flatten()
        .max_by_key(|header| header.generation)
}

fn decode_hidx_superblock(block: &[u8]) -> Option<HidxHeader> {
    if block.len() < HIDX_SUPERBLOCK_SIZE || &block[0..16] != HIDX_SUPERBLOCK_MAGIC {
        return None;
    }

    let body = &block[..HIDX_SUPERBLOCK_BODY_BYTES];
    let crc = read_u32_be(block, HIDX_SUPERBLOCK_BODY_BYTES)?;
    if crc32fast::hash(body) != crc {
        return None;
    }

    let mut offset = 16;
    let version = read_u16_be(block, offset)?;
    offset += 2;
    if version != HIDX_VERSION {
        return None;
    }
    let slot = read_u16_be(block, offset)?;
    offset += 2;
    if slot > 1 {
        return None;
    }
    let generation = read_u64_be(block, offset)?;
    offset += 8;
    let committed_offset = read_u64_be(block, offset)?;
    offset += 8;
    let record_count = read_u64_be(block, offset)?;
    offset += 8;
    let live_count = read_u64_be(block, offset)?;
    offset += 8;
    let deleted_through_seq = read_u64_be(block, offset)?;
    offset += 8;
    let created_at_unix = read_i64_be(block, offset)?;
    offset += 8;
    let updated_at_unix = read_i64_be(block, offset)?;
    offset += 8;
    let from_unix_ms = nullable_i64(read_i64_be(block, offset)?);
    offset += 8;
    let to_unix_ms = nullable_i64(read_i64_be(block, offset)?);
    offset += 8;
    let latest_segment_unix_ms = nullable_i64(read_i64_be(block, offset)?);
    offset += 8;
    let bytes_total = read_u64_be(block, offset)?;
    offset += 8;
    let flags = read_u32_be(block, offset)?;
    offset += 4;
    let layout = read_u16_be(block, offset)?;
    offset += 2;
    let mut coverage_bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
    coverage_bitmap.copy_from_slice(block.get(offset..offset + HIDX_COVERAGE_BITMAP_BYTES)?);

    Some(HidxHeader {
        slot,
        generation,
        committed_offset,
        record_count,
        live_count,
        deleted_through_seq,
        created_at_unix,
        updated_at_unix,
        from_unix_ms,
        to_unix_ms,
        latest_segment_unix_ms,
        bytes_total,
        flags,
        layout,
        coverage_bitmap,
    })
}

fn skip_fingerprint(payload: &[u8]) -> Result<&[u8], String> {
    match payload.first().copied() {
        Some(0) => Ok(&payload[1..]),
        Some(1) if payload.len() >= 24 => Ok(&payload[24..]),
        _ => Err("hidx_bad_fingerprint".to_string()),
    }
}

fn decode_deleted_filenames(payload: &[u8]) -> Result<(HashSet<String>, &[u8]), String> {
    let count = read_u32_be(payload, 0).ok_or("hidx_deleted_count")? as usize;
    let mut rest = &payload[4..];
    let mut filenames = HashSet::new();
    for _ in 0..count {
        let (filename, tail) = take_sized_string(rest)?;
        filenames.insert(filename);
        rest = tail;
    }
    Ok((filenames, rest))
}

fn skip_event_ranges(payload: &[u8]) -> Result<&[u8], String> {
    let size = read_u32_be(payload, 0).ok_or("hidx_event_range_size")? as usize;
    if payload.len() < 4 + size {
        return Err("hidx_event_ranges_short".to_string());
    }
    Ok(&payload[4 + size..])
}

fn take_sized_string(payload: &[u8]) -> Result<(String, &[u8]), String> {
    let size = read_u16_be(payload, 0).ok_or("hidx_sized_string_len")? as usize;
    if payload.len() < 2 + size {
        return Err("hidx_sized_string_short".to_string());
    }
    let value = String::from_utf8_lossy(&payload[2..2 + size]).to_string();
    Ok((value, &payload[2 + size..]))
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

fn nullable_i64(value: i64) -> Option<i64> {
    if value == HIDX_NIL_I64 {
        None
    } else {
        Some(value)
    }
}

fn hidx_optional_i64(value: Option<i64>) -> i64 {
    value.unwrap_or(HIDX_NIL_I64)
}

fn hidx_min_optional_i64(left: Option<i64>, right: Option<i64>) -> Option<i64> {
    match (left, right) {
        (Some(left), Some(right)) => Some(left.min(right)),
        (Some(value), None) | (None, Some(value)) => Some(value),
        (None, None) => None,
    }
}

fn hidx_max_optional_i64(left: Option<i64>, right: Option<i64>) -> Option<i64> {
    match (left, right) {
        (Some(left), Some(right)) => Some(left.max(right)),
        (Some(value), None) | (None, Some(value)) => Some(value),
        (None, None) => None,
    }
}

fn hidx_optional_u64(value: i64) -> Option<u64> {
    if value >= 0 {
        Some(value as u64)
    } else {
        None
    }
}

fn hidx_optional_u32(value: u64) -> Option<u32> {
    if value > 0 && value <= u32::MAX as u64 {
        Some(value as u32)
    } else {
        None
    }
}

fn hidx_byterange_from_parts(offset: i64, length: i64) -> Option<HidxByteRange> {
    if offset >= 0 && length >= 0 && length <= u32::MAX as i64 {
        Some(HidxByteRange {
            offset: offset as u64,
            length: length as u32,
        })
    } else {
        None
    }
}

fn hidx_layout_code_from_str(value: &str) -> u16 {
    match value {
        "archive_fmp4" => HIDX_LAYOUT_ARCHIVE_FMP4,
        "hls_passthrough" => HIDX_LAYOUT_HLS_PASSTHROUGH,
        "mixed" => HIDX_LAYOUT_MIXED,
        _ => HIDX_LAYOUT_UNKNOWN,
    }
}

fn hidx_layout_str(value: u16) -> &'static str {
    match value {
        HIDX_LAYOUT_ARCHIVE_FMP4 => "archive_fmp4",
        HIDX_LAYOUT_HLS_PASSTHROUGH => "hls_passthrough",
        HIDX_LAYOUT_MIXED => "mixed",
        _ => "unknown",
    }
}

fn hidx_layout_from_filename(filename: &str) -> u16 {
    if filename.ends_with(".ts") {
        HIDX_LAYOUT_HLS_PASSTHROUGH
    } else if filename.ends_with(".fmp4")
        || filename.ends_with(".mp4")
        || filename.ends_with(".m4s")
    {
        HIDX_LAYOUT_ARCHIVE_FMP4
    } else {
        HIDX_LAYOUT_UNKNOWN
    }
}

fn hidx_merge_layout(left: u16, right: u16) -> u16 {
    match (left, right) {
        (HIDX_LAYOUT_UNKNOWN, value) => value,
        (value, HIDX_LAYOUT_UNKNOWN) => value,
        (HIDX_LAYOUT_MIXED, _) | (_, HIDX_LAYOUT_MIXED) => HIDX_LAYOUT_MIXED,
        (left, right) if left == right => left,
        _ => HIDX_LAYOUT_MIXED,
    }
}

fn hidx_next_slot(slot: u16) -> u16 {
    if slot == 0 {
        1
    } else {
        0
    }
}

fn hidx_superblock_offset(slot: u16) -> u64 {
    (slot as u64).saturating_mul(HIDX_SUPERBLOCK_SIZE as u64)
}

fn hidx_prefix_trim_deleted_through_seq(
    previous: &HidxHeader,
    deleted_count: u64,
) -> Result<u64, String> {
    let first_live_seq = hidx_first_live_seq(previous)
        .ok_or_else(|| "hidx_prefix_trim_no_live_segments".to_string())?;

    if deleted_count > previous.live_count {
        return Err("hidx_prefix_trim_deleted_count_overflow".to_string());
    }

    Ok(first_live_seq
        .saturating_add(deleted_count)
        .saturating_sub(1))
}

fn hidx_first_live_seq(header: &HidxHeader) -> Option<u64> {
    if header.live_count == 0 {
        None
    } else if header.deleted_through_seq > 0 {
        Some(header.deleted_through_seq.saturating_add(1))
    } else {
        Some(2)
    }
}

fn encode_hidx_superblock(header: &HidxHeader) -> Result<Vec<u8>, String> {
    let mut body = Vec::with_capacity(HIDX_SUPERBLOCK_BODY_BYTES);
    body.extend_from_slice(HIDX_SUPERBLOCK_MAGIC);
    push_u16_be(&mut body, HIDX_VERSION);
    push_u16_be(&mut body, header.slot);
    push_u64_be(&mut body, header.generation);
    push_u64_be(&mut body, header.committed_offset);
    push_u64_be(&mut body, header.record_count);
    push_u64_be(&mut body, header.live_count);
    push_u64_be(&mut body, header.deleted_through_seq);
    push_i64_be(&mut body, header.created_at_unix);
    push_i64_be(&mut body, header.updated_at_unix);
    push_i64_be(&mut body, hidx_optional_i64(header.from_unix_ms));
    push_i64_be(&mut body, hidx_optional_i64(header.to_unix_ms));
    push_i64_be(&mut body, hidx_optional_i64(header.latest_segment_unix_ms));
    push_u64_be(&mut body, header.bytes_total);
    push_u32_be(&mut body, header.flags);
    push_u16_be(&mut body, header.layout);
    body.extend_from_slice(&header.coverage_bitmap);

    if body.len() != HIDX_SUPERBLOCK_BODY_BYTES {
        return Err("hidx_superblock_body_size_mismatch".to_string());
    }

    let crc = crc32fast::hash(&body);
    push_u32_be(&mut body, crc);
    body.resize(HIDX_SUPERBLOCK_SIZE, 0);
    Ok(body)
}

fn encode_hidx_metadata_frame(
    seq: u64,
    camera: &str,
    hour_key: &str,
    layout: u16,
    created_at_unix: i64,
) -> Result<Vec<u8>, String> {
    let mut payload = Vec::new();
    push_i64_be(&mut payload, created_at_unix);
    push_u16_be(&mut payload, layout);
    push_sized_binary(&mut payload, camera.as_bytes())?;
    push_sized_binary(&mut payload, hour_key.as_bytes())?;
    payload.push(0);
    push_u32_be(&mut payload, 0);
    encode_hidx_frame(
        HIDX_METADATA_RECORD,
        HIDX_METADATA_VERSION_V4,
        seq,
        &payload,
    )
}

fn encode_hidx_segment_frame(segment: &HidxFullSegment) -> Result<Vec<u8>, String> {
    let mut flags = 0_u32;
    if segment.has_duration {
        flags |= HIDX_FLAG_HAS_DURATION;
    }
    if segment.duration_exact {
        flags |= HIDX_FLAG_DURATION_EXACT;
    }
    if segment.duration_from_wall_clock {
        flags |= HIDX_FLAG_DURATION_FROM_WALL_CLOCK;
    }
    if segment.init_byterange.is_some() {
        flags |= HIDX_FLAG_HAS_INIT_BYTERANGE;
    }
    if segment.segment_byterange.is_some() {
        flags |= HIDX_FLAG_HAS_SEGMENT_BYTERANGE;
    }
    if segment.base_decode_time.is_some() {
        flags |= HIDX_FLAG_HAS_BASE_DECODE_TIME;
    }
    if segment.fragment_count.is_some() {
        flags |= HIDX_FLAG_HAS_FRAGMENT_COUNT;
    }
    if segment
        .init_signature
        .as_ref()
        .is_some_and(|value| !value.is_empty())
    {
        flags |= HIDX_FLAG_HAS_INIT_SIGNATURE;
    }

    let mut payload = Vec::new();
    push_i64_be(&mut payload, segment.unix_ms);
    push_i64_be(&mut payload, segment.unix_ms / 1_000);
    push_i64_be(
        &mut payload,
        if segment.has_duration {
            segment.duration_ms.max(1).saturating_mul(1_000)
        } else {
            0
        },
    );
    push_u64_be(&mut payload, segment.bytes);
    push_u16_be(&mut payload, segment.layout);
    push_u32_be(&mut payload, flags);
    push_u64_be(
        &mut payload,
        segment
            .init_byterange
            .as_ref()
            .map(|range| range.offset)
            .unwrap_or(0),
    );
    push_u32_be(
        &mut payload,
        segment
            .init_byterange
            .as_ref()
            .map(|range| range.length)
            .unwrap_or(0),
    );
    push_u64_be(
        &mut payload,
        segment
            .segment_byterange
            .as_ref()
            .map(|range| range.offset)
            .unwrap_or(0),
    );
    push_u32_be(
        &mut payload,
        segment
            .segment_byterange
            .as_ref()
            .map(|range| range.length)
            .unwrap_or(0),
    );
    push_u64_be(&mut payload, segment.base_decode_time.unwrap_or(0));
    push_u32_be(&mut payload, segment.fragment_count.unwrap_or(0));
    if payload.len() != HIDX_SEGMENT_FIXED_PAYLOAD_BYTES {
        return Err("hidx_segment_payload_size_mismatch".to_string());
    }
    push_sized_binary(&mut payload, segment.filename.as_bytes())?;
    push_sized_binary(
        &mut payload,
        segment.init_signature.as_deref().unwrap_or("").as_bytes(),
    )?;
    encode_hidx_frame(
        HIDX_SEGMENT_APPEND_RECORD,
        HIDX_SEGMENT_VERSION,
        segment.seq,
        &payload,
    )
}

fn encode_hidx_frame(
    record_type: u16,
    record_version: u16,
    seq: u64,
    payload: &[u8],
) -> Result<Vec<u8>, String> {
    if payload.len() > u32::MAX as usize {
        return Err("hidx_payload_too_large".to_string());
    }
    let mut frame = Vec::new();
    frame.extend_from_slice(HIDX_FRAME_MAGIC);
    push_u16_be(&mut frame, record_type);
    push_u16_be(&mut frame, record_version);
    push_u64_be(&mut frame, seq);
    push_u32_be(&mut frame, payload.len() as u32);
    push_u32_be(&mut frame, crc32fast::hash(payload));
    frame.extend_from_slice(payload);
    Ok(frame)
}

fn push_sized_binary(payload: &mut Vec<u8>, value: &[u8]) -> Result<(), String> {
    if value.len() > u16::MAX as usize {
        return Err("hidx_binary_too_large".to_string());
    }
    push_u16_be(payload, value.len() as u16);
    payload.extend_from_slice(value);
    Ok(())
}

fn hidx_coverage_bitmap_for_segments(
    hour_key: &str,
    segments: &[&SegmentRecord],
) -> Result<[u8; HIDX_COVERAGE_BITMAP_BYTES], String> {
    let hour_start_unix = hidx_hour_start_unix(hour_key)?;
    let mut bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];

    for segment in segments {
        let duration_seconds = (segment.duration_ms.max(1) as f64) / 1_000.0;
        let start_second = ((segment.unix_ms as f64 / 1_000.0) - hour_start_unix as f64).floor();
        let end_second =
            ((segment.unix_ms as f64 / 1_000.0) + duration_seconds - hour_start_unix as f64).ceil();
        let start_second = (start_second as i64).clamp(0, HIDX_COVERAGE_SECONDS as i64) as usize;
        let end_second = (end_second as i64).clamp(0, HIDX_COVERAGE_SECONDS as i64) as usize;

        if end_second > start_second {
            for second in start_second..end_second {
                hidx_set_coverage_bit(&mut bitmap, second);
            }
        }
    }

    Ok(bitmap)
}

fn hidx_hour_start_unix(hour_key: &str) -> Result<i64, String> {
    let parts = hour_key.split('/').collect::<Vec<_>>();
    if parts.len() != 4 {
        return Err("hidx_bad_hour_key".to_string());
    }

    let year = parts[0]
        .parse::<i32>()
        .map_err(|_| "hidx_bad_year".to_string())?;
    let month = parts[1]
        .parse::<u8>()
        .map_err(|_| "hidx_bad_month".to_string())?;
    let day = parts[2]
        .parse::<u8>()
        .map_err(|_| "hidx_bad_day".to_string())?;
    let hour = parts[3]
        .parse::<u8>()
        .map_err(|_| "hidx_bad_hour".to_string())?;
    let month = time::Month::try_from(month).map_err(|_| "hidx_bad_month".to_string())?;
    let date = time::Date::from_calendar_date(year, month, day)
        .map_err(|_| "hidx_bad_date".to_string())?;
    let hour_time = time::Time::from_hms(hour, 0, 0).map_err(|_| "hidx_bad_time".to_string())?;
    Ok(time::PrimitiveDateTime::new(date, hour_time)
        .assume_utc()
        .unix_timestamp())
}

fn hidx_set_coverage_bit(bitmap: &mut [u8; HIDX_COVERAGE_BITMAP_BYTES], second: usize) {
    if second >= HIDX_COVERAGE_SECONDS {
        return;
    }
    let byte_index = second / 8;
    let bit = 7 - (second % 8);
    bitmap[byte_index] |= 1_u8 << bit;
}

fn write_all_at(file: &fs::File, mut buf: &[u8], mut offset: u64) -> std::io::Result<()> {
    while !buf.is_empty() {
        match file.write_at(buf, offset)? {
            0 => {
                return Err(std::io::Error::new(
                    std::io::ErrorKind::WriteZero,
                    "short write",
                ))
            }
            n => {
                offset = offset.saturating_add(n as u64);
                buf = &buf[n..];
            }
        }
    }
    Ok(())
}

fn read_exact_at_file(file: &fs::File, offset: u64, buf: &mut [u8]) -> std::io::Result<()> {
    let mut read = 0_usize;
    while read < buf.len() {
        match file.read_at(&mut buf[read..], offset.saturating_add(read as u64))? {
            0 => return Err(std::io::Error::new(ErrorKind::UnexpectedEof, "short read")),
            n => read = read.saturating_add(n),
        }
    }
    Ok(())
}

fn repair_sha256_hex_range(file: &fs::File, offset: u64, length: u64) -> std::io::Result<String> {
    let mut digest = Sha256::new();
    let mut remaining = length;
    let mut cursor = offset;
    let mut buf = [0_u8; 64 * 1024];

    while remaining > 0 {
        let read_len = remaining.min(buf.len() as u64) as usize;
        read_exact_at_file(file, cursor, &mut buf[..read_len])?;
        digest.update(&buf[..read_len]);
        cursor = cursor.saturating_add(read_len as u64);
        remaining = remaining.saturating_sub(read_len as u64);
    }

    Ok(digest
        .finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>())
}

fn push_u16_be(out: &mut Vec<u8>, value: u16) {
    out.extend_from_slice(&value.to_be_bytes());
}

fn push_u32_be(out: &mut Vec<u8>, value: u32) {
    out.extend_from_slice(&value.to_be_bytes());
}

fn push_u64_be(out: &mut Vec<u8>, value: u64) {
    out.extend_from_slice(&value.to_be_bytes());
}

fn push_i64_be(out: &mut Vec<u8>, value: i64) {
    out.extend_from_slice(&value.to_be_bytes());
}

fn hidx_actual_stats<'a>(
    env: Env<'a>,
    aggregates: &HidxDomainAggregates,
    ttl_config: ActualIndexTtlConfig,
) -> NifResult<Term<'a>> {
    let shared_entries = hidx_cache_entry_count(aggregates);
    let shared_memory_bytes = hidx_cache_memory_bytes(aggregates);
    let shared_max_entries = hidx_cache_max_entries(ttl_config);
    let shared_max_bytes = hidx_cache_max_bytes(ttl_config);
    let shared_over_limit = limit_exceeded(
        shared_entries,
        shared_memory_bytes,
        shared_max_entries,
        shared_max_bytes,
    );
    let cold_loads = HIDX_COUNTERS.actual_cold_loads.load(Ordering::Relaxed);
    let not_found = HIDX_COUNTERS.not_found.load(Ordering::Relaxed);
    let load_failures = HIDX_COUNTERS.actual_load_failures.load(Ordering::Relaxed);
    let misses = cold_loads
        .saturating_add(not_found)
        .saturating_add(load_failures);

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("hours", aggregates.hours)?
        .map_put("knownAbsentHours", aggregates.known_absent_hours)?
        .map_put("segments", aggregates.segments)?
        .map_put("presentSegments", aggregates.present_segments)?
        .map_put("deleteQueuedSegments", aggregates.delete_queued_segments)?
        .map_put("deleteActiveSegments", aggregates.delete_active_segments)?
        .map_put("deletedSegments", aggregates.deleted_segments)?
        .map_put("deleteFailedSegments", aggregates.delete_failed_segments)?
        .map_put("dirtyHours", aggregates.dirty_hours)?
        .map_put("syncedHours", aggregates.synced_hours)?
        .map_put("headHours", aggregates.head_hours)?
        .map_put("oldestDirtyAgeMs", aggregates.oldest_dirty_age_ms)?
        .map_put("hits", HIDX_COUNTERS.actual_hits.load(Ordering::Relaxed))?
        .map_put("misses", misses)?
        .map_put("coldLoads", cold_loads)?
        .map_put(
            "deletedHits",
            HIDX_COUNTERS.deleted_hits.load(Ordering::Relaxed),
        )?
        .map_put("notFound", not_found)?
        .map_put("loadFailures", load_failures)?
        .map_put("memoryBytes", aggregates.actual_memory_bytes)?
        .map_put("maxEntries", ttl_config.hidx_actual_max_entries)?
        .map_put("maxBytes", ttl_config.hidx_actual_max_bytes)?
        .map_put("sharedEntries", shared_entries)?
        .map_put("sharedMemoryBytes", shared_memory_bytes)?
        .map_put("sharedMaxEntries", shared_max_entries)?
        .map_put("sharedMaxBytes", shared_max_bytes)?
        .map_put("sharedOverLimit", shared_over_limit)?
        .map_put("overLimit", shared_over_limit)?
        .map_put(
            "headTtlMs",
            stats_ttl_ms(ttl_config.hidx_actual_head_ttl_ms),
        )?
        .map_put(
            "headEffectiveTtlMs",
            aggregates
                .head_min_ttl_remaining_ms
                .unwrap_or_else(|| stats_ttl_ms(ttl_config.hidx_actual_head_ttl_ms)),
        )?
        .map_put(
            "tailTtlMs",
            stats_ttl_ms(ttl_config.hidx_actual_tail_ttl_ms),
        )
}

fn hidx_disk_mirror_stats<'a>(
    env: Env<'a>,
    aggregates: &HidxDomainAggregates,
    ttl_config: ActualIndexTtlConfig,
) -> NifResult<Term<'a>> {
    let shared_entries = hidx_cache_entry_count(aggregates);
    let shared_memory_bytes = hidx_cache_memory_bytes(aggregates);
    let shared_max_entries = hidx_cache_max_entries(ttl_config);
    let shared_max_bytes = hidx_cache_max_bytes(ttl_config);
    let shared_over_limit = limit_exceeded(
        shared_entries,
        shared_memory_bytes,
        shared_max_entries,
        shared_max_bytes,
    );

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("loadedHours", aggregates.mirror_hours)?
        .map_put("headLoadedHours", aggregates.mirror_head_hours)?
        .map_put("dirtyBaselineEntries", aggregates.mirror_dirty_baselines)?
        .map_put("loadedSegments", aggregates.mirror_segments)?
        .map_put("bytes", aggregates.mirror_bytes)?
        .map_put("oldestLoadedAgeMs", aggregates.mirror_oldest_loaded_age_ms)?
        .map_put("memoryBytes", aggregates.mirror_memory_bytes)?
        .map_put("maxEntries", ttl_config.hidx_disk_mirror_max_entries)?
        .map_put("maxBytes", ttl_config.hidx_disk_mirror_max_bytes)?
        .map_put("sharedEntries", shared_entries)?
        .map_put("sharedMemoryBytes", shared_memory_bytes)?
        .map_put("sharedMaxEntries", shared_max_entries)?
        .map_put("sharedMaxBytes", shared_max_bytes)?
        .map_put("sharedOverLimit", shared_over_limit)?
        .map_put("overLimit", shared_over_limit)?
        .map_put(
            "effectiveTtlMs",
            aggregates
                .mirror_head_min_ttl_remaining_ms
                .unwrap_or_else(|| stats_ttl_ms(ttl_config.hidx_disk_mirror_ttl_ms)),
        )?
        .map_put("ttlMs", stats_ttl_ms(ttl_config.hidx_disk_mirror_ttl_ms))
}

fn hidx_materializer_stats<'a>(
    env: Env<'a>,
    aggregates: &HidxDomainAggregates,
) -> NifResult<Term<'a>> {
    let dirty_hours = aggregates.dirty_hours;
    let pending_dirty = aggregates.pending_dirty_hours;
    let lag = aggregates.materializer_lag_ms;
    let runtime = HIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap().clone();
    let last_timings = hidx_materializer_timings_term(env, &runtime.last_result.timings)?;
    let last_job_types = hidx_materializer_job_types_term(env, &runtime.last_result.job_types)?;
    let last_volume_stats =
        hidx_materializer_volume_stats_term(env, &runtime.last_result.volume_stats)?;

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("enabled", runtime.config.enabled)?
        .map_put("active", runtime.active)?
        .map_put(
            "threadStarted",
            HIDX_MATERIALIZER_SCHEDULER
                .thread_started
                .load(Ordering::SeqCst),
        )?
        .map_put("intervalMs", runtime.config.interval_ms)?
        .map_put("limit", runtime.config.limit)?
        .map_put(
            "recoveryHintEnabled",
            CIDX_RECOVERY_HINT_ENABLED.load(Ordering::Relaxed),
        )?
        .map_put("maxWorkers", ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS as u64)?
        .map_put(
            "maxWorkersPerVolume",
            ACTUAL_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME as u64,
        )?
        .map_put("runs", runtime.runs)?
        .map_put("lastDurationMs", runtime.last_duration_ms)?
        .map_put("lastAttempted", runtime.last_result.attempted)?
        .map_put("lastWritten", runtime.last_result.written)?
        .map_put("lastSkipped", runtime.last_result.skipped)?
        .map_put("lastFailed", runtime.last_result.failed)?
        .map_put("lastSnapshotMs", runtime.last_result.timings.snapshot_ms)?
        .map_put(
            "lastRecoveryHintMs",
            runtime.last_result.timings.recovery_hint_ms,
        )?
        .map_put("lastHidxWriteMs", runtime.last_result.timings.hidx_write_ms)?
        .map_put("lastAckMs", runtime.last_result.timings.ack_ms)?
        .map_put("lastLockWaitMs", runtime.last_result.timings.lock_wait_ms)?
        .map_put("lastTimings", last_timings)?
        .map_put("lastJobTypes", last_job_types)?
        .map_put("lastVolumeStats", last_volume_stats)?
        .map_put("pendingDirtyHours", pending_dirty)?
        .map_put("dirtyHours", dirty_hours)?
        .map_put(
            "reads",
            HIDX_COUNTERS.materializer_reads.load(Ordering::Relaxed),
        )?
        .map_put(
            "acks",
            HIDX_COUNTERS.materializer_acks.load(Ordering::Relaxed),
        )?
        .map_put(
            "writes",
            HIDX_COUNTERS.materializer_writes.load(Ordering::Relaxed),
        )?
        .map_put(
            "staleAcks",
            HIDX_COUNTERS
                .materializer_stale_acks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "staleJobs",
            HIDX_COUNTERS
                .materializer_stale_jobs
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "skippedNonPrefix",
            HIDX_COUNTERS
                .materializer_skipped_non_prefix
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "skippedMissingSeq",
            HIDX_COUNTERS
                .materializer_skipped_missing_seq
                .load(Ordering::Relaxed),
        )?
        .map_put("lagMs", lag)?
        .map_put(
            "failures",
            HIDX_COUNTERS.materializer_failures.load(Ordering::Relaxed),
        )
}

fn hidx_materializer_job_types_term<'a>(
    env: Env<'a>,
    job_types: &HidxMaterializeJobTypes,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("appendAttempted", job_types.append_attempted)?
        .map_put("appendWritten", job_types.append_written)?
        .map_put("appendFailed", job_types.append_failed)?
        .map_put("prefixTrimAttempted", job_types.prefix_trim_attempted)?
        .map_put("prefixTrimWritten", job_types.prefix_trim_written)?
        .map_put("prefixTrimFailed", job_types.prefix_trim_failed)?
        .map_put("fullRewriteAttempted", job_types.full_rewrite_attempted)?
        .map_put("fullRewriteWritten", job_types.full_rewrite_written)?
        .map_put("fullRewriteFailed", job_types.full_rewrite_failed)
}

fn hidx_materializer_timings_term<'a>(
    env: Env<'a>,
    timings: &HidxMaterializeTimings,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("snapshotMs", timings.snapshot_ms)?
        .map_put("recoveryHintMs", timings.recovery_hint_ms)?
        .map_put("hidxWriteMs", timings.hidx_write_ms)?
        .map_put("ackMs", timings.ack_ms)?
        .map_put("lockWaitMs", timings.lock_wait_ms)
}

fn hidx_materializer_volume_stats_term<'a>(
    env: Env<'a>,
    volume_stats: &HashMap<String, HidxMaterializeVolumeStats>,
) -> NifResult<Term<'a>> {
    let mut stats = volume_stats.values().collect::<Vec<_>>();
    stats.sort_by(|left, right| left.volume_id.cmp(&right.volume_id));
    let terms = stats
        .into_iter()
        .map(|stats| {
            Term::map_new(env)
                .map_put("volumeId", stats.volume_id.clone())?
                .map_put("attempted", stats.attempted)?
                .map_put("written", stats.written)?
                .map_put("skipped", stats.skipped)?
                .map_put("failed", stats.failed)?
                .map_put(
                    "jobTypes",
                    hidx_materializer_job_types_term(env, &stats.job_types)?,
                )?
                .map_put(
                    "timings",
                    hidx_materializer_timings_term(env, &stats.timings)?,
                )
        })
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

fn cidx_actual_stats<'a>(
    env: Env<'a>,
    aggregates: &CidxDomainAggregates,
    ttl_config: ActualIndexTtlConfig,
) -> NifResult<Term<'a>> {
    let shared_entries = cidx_cache_entry_count(aggregates);
    let shared_memory_bytes = cidx_cache_memory_bytes(aggregates);
    let shared_max_entries = cidx_cache_max_entries(ttl_config);
    let shared_max_bytes = cidx_cache_max_bytes(ttl_config);
    let shared_over_limit = limit_exceeded(
        shared_entries,
        shared_memory_bytes,
        shared_max_entries,
        shared_max_bytes,
    );

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("cameras", aggregates.cameras)?
        .map_put("hourSummaries", aggregates.hour_summaries)?
        .map_put("dirtyHours", aggregates.dirty_hours)?
        .map_put("deletedHours", aggregates.deleted_hours)?
        .map_put("hidxPendingHours", aggregates.hidx_pending_hours)?
        .map_put("hidxMaterializedHours", aggregates.hidx_materialized_hours)?
        .map_put("materializableHours", aggregates.materializable_hours)?
        .map_put("dirtyCameras", aggregates.dirty_cameras)?
        .map_put("syncedCameras", aggregates.synced_cameras)?
        .map_put("oldestDirtyAgeMs", aggregates.oldest_dirty_age_ms)?
        .map_put("reads", CIDX_COUNTERS.actual_reads.load(Ordering::Relaxed))?
        .map_put("hits", CIDX_COUNTERS.actual_hits.load(Ordering::Relaxed))?
        .map_put(
            "misses",
            CIDX_COUNTERS.actual_misses.load(Ordering::Relaxed),
        )?
        .map_put("memoryBytes", aggregates.actual_memory_bytes)?
        .map_put("maxEntries", ttl_config.cidx_actual_max_entries)?
        .map_put("maxBytes", ttl_config.cidx_actual_max_bytes)?
        .map_put("sharedEntries", shared_entries)?
        .map_put("sharedMemoryBytes", shared_memory_bytes)?
        .map_put("sharedMaxEntries", shared_max_entries)?
        .map_put("sharedMaxBytes", shared_max_bytes)?
        .map_put("sharedOverLimit", shared_over_limit)?
        .map_put("overLimit", shared_over_limit)?
        .map_put("ttlMs", stats_ttl_ms(ttl_config.cidx_actual_ttl_ms))
}

fn cidx_disk_mirror_stats<'a>(
    env: Env<'a>,
    aggregates: &CidxDomainAggregates,
    ttl_config: ActualIndexTtlConfig,
) -> NifResult<Term<'a>> {
    let shared_entries = cidx_cache_entry_count(aggregates);
    let shared_memory_bytes = cidx_cache_memory_bytes(aggregates);
    let shared_max_entries = cidx_cache_max_entries(ttl_config);
    let shared_max_bytes = cidx_cache_max_bytes(ttl_config);
    let shared_over_limit = limit_exceeded(
        shared_entries,
        shared_memory_bytes,
        shared_max_entries,
        shared_max_bytes,
    );

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("loadedCameras", aggregates.mirror_cameras)?
        .map_put("loadedHours", aggregates.mirror_hours)?
        .map_put("bytes", aggregates.mirror_bytes)?
        .map_put("oldestMaterializedAgeMs", aggregates.mirror_lag_ms)?
        .map_put("memoryBytes", aggregates.mirror_memory_bytes)?
        .map_put("maxEntries", ttl_config.cidx_disk_mirror_max_entries)?
        .map_put("maxBytes", ttl_config.cidx_disk_mirror_max_bytes)?
        .map_put("sharedEntries", shared_entries)?
        .map_put("sharedMemoryBytes", shared_memory_bytes)?
        .map_put("sharedMaxEntries", shared_max_entries)?
        .map_put("sharedMaxBytes", shared_max_bytes)?
        .map_put("sharedOverLimit", shared_over_limit)?
        .map_put("overLimit", shared_over_limit)?
        .map_put("ttlMs", stats_ttl_ms(ttl_config.cidx_disk_mirror_ttl_ms))
}

fn cidx_materializer_stats<'a>(
    env: Env<'a>,
    aggregates: &CidxDomainAggregates,
) -> NifResult<Term<'a>> {
    let runtime = CIDX_MATERIALIZER_SCHEDULER.runtime.lock().unwrap().clone();
    let runtime_term = cidx_materializer_runtime_to_term(env, &runtime)?;

    Term::map_new(env)
        .map_put("running", true)?
        .map_put("owner", "native_actual")?
        .map_put("pendingCameras", aggregates.pending_cameras)?
        .map_put("pendingHours", aggregates.pending_hours)?
        .map_put(
            "reads",
            CIDX_COUNTERS.materializer_reads.load(Ordering::Relaxed),
        )?
        .map_put(
            "acks",
            CIDX_COUNTERS.materializer_acks.load(Ordering::Relaxed),
        )?
        .map_put(
            "writes",
            CIDX_COUNTERS.materializer_writes.load(Ordering::Relaxed),
        )?
        .map_put("lagMs", aggregates.materializer_lag_ms)?
        .map_put(
            "failures",
            CIDX_COUNTERS.materializer_failures.load(Ordering::Relaxed),
        )?
        .map_put(
            "staleAcks",
            CIDX_COUNTERS
                .materializer_stale_acks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "staleJobs",
            CIDX_COUNTERS
                .materializer_stale_jobs
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "missingPath",
            CIDX_COUNTERS
                .materializer_missing_path
                .load(Ordering::Relaxed),
        )?
        .map_put("runtime", runtime_term)
}

fn legacy_stats<'a>(env: Env<'a>, state: &ActualIndexCounters) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("directHourIndexReads", state.legacy_direct_reads)?
        .map_put("directHourIndexWrites", state.legacy_direct_writes)?
        .map_put("directCameraIndexReads", state.legacy_camera_reads)?
        .map_put("directCameraIndexWrites", state.legacy_camera_writes)?
        .map_put("filesystemFallbacks", 0)
}

fn flat_stats<'a>(env: Env<'a>, counters: &ActualIndexCounters, now: i64) -> NifResult<Term<'a>> {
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
    let mut hidx_pending_cidx_hours = 0_u64;
    let mut hidx_materialized_cidx_hours = 0_u64;
    let mut materializable_cidx_hours = 0_u64;
    let mut materialized_hidx_hours = 0_u64;
    let mut actual_camera_hour_entries = 0_u64;
    let mut actual_camera_segment_entries = 0_u64;
    let mut actual_camera_bytes = 0_u64;
    let mut materialized_cidx_cameras = 0_u64;
    let mut oldest_actual_change_age_ms: Option<i64> = None;
    let mut oldest_hidx_materialized_age_ms: Option<i64> = None;
    let mut oldest_cidx_materialized_age_ms: Option<i64> = None;

    for (_key, entry) in HIDX_STATE.snapshot() {
        let hour = entry.lock().unwrap();
        actual_hour_entries = actual_hour_entries.saturating_add(1);
        segment_entries = segment_entries.saturating_add(hour.segments.len() as u64);
        if hour.dirty_hidx {
            dirty_hidx_hours = dirty_hidx_hours.saturating_add(1);
        }
        if !hour.dirty_hidx && hour.disk_synced {
            materialized_hidx_hours = materialized_hidx_hours.saturating_add(1);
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

    for (_camera_key, entry) in CIDX_STATE.snapshot() {
        let camera = entry.lock().unwrap();
        let camera = &*camera;
        let mirror = camera.disk_mirror.as_ref();
        actual_camera_entries = actual_camera_entries.saturating_add(1);
        if camera.dirty_cidx {
            dirty_cidx_cameras = dirty_cidx_cameras.saturating_add(1);
        }
        if camera.disk_synced {
            materialized_cidx_cameras = materialized_cidx_cameras.saturating_add(1);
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
            if summary_changed_from_cidx_mirror(summary, camera, mirror) {
                dirty_cidx_hours = dirty_cidx_hours.saturating_add(1);
            }
            match summary.hidx_status {
                HidxMaterializationStatus::Pending => {
                    hidx_pending_cidx_hours = hidx_pending_cidx_hours.saturating_add(1)
                }
                HidxMaterializationStatus::Materialized => {
                    hidx_materialized_cidx_hours = hidx_materialized_cidx_hours.saturating_add(1)
                }
            }
            if summary_is_materializable_against_mirror(summary, camera, mirror) {
                materializable_cidx_hours = materializable_cidx_hours.saturating_add(1);
            }
        }
    }

    Term::map_new(env)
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
        .map_put("hidxPendingCidxHours", hidx_pending_cidx_hours)?
        .map_put("hidxMaterializedCidxHours", hidx_materialized_cidx_hours)?
        .map_put("materializableCidxHours", materializable_cidx_hours)?
        .map_put("materializedHidxHours", materialized_hidx_hours)?
        .map_put("hidxDiskGenerationLag", 0_u64)?
        .map_put("actualCameraHourEntries", actual_camera_hour_entries)?
        .map_put("actualCameraSegmentEntries", actual_camera_segment_entries)?
        .map_put("actualCameraBytes", actual_camera_bytes)?
        .map_put("materializedCidxCameras", materialized_cidx_cameras)?
        .map_put("cidxDiskGenerationLag", 0_u64)?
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
        .map_put("committedSegments", counters.committed_segments)?
        .map_put("deleteQueuedTransitions", counters.delete_queued_segments)?
        .map_put("deleteActiveTransitions", counters.delete_active_segments)?
        .map_put("deleteDoneTransitions", counters.delete_done_segments)?
        .map_put("deleteFailedTransitions", counters.delete_failed_segments)?
        .map_put("duplicatePlannerSkips", counters.duplicate_delete_skips)?
        .map_put("missingDeleteMarks", counters.missing_delete_marks)
}

#[cfg(test)]
fn camera_has_materializable_cidx_delta(camera: &ActualCameraState) -> bool {
    camera_has_materializable_cidx_delta_from_mirror(camera, camera.disk_mirror.as_ref())
}

#[cfg(test)]
fn camera_has_materializable_cidx_delta_from_mirror(
    camera: &ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> bool {
    if matches!(
        camera.disk_baseline,
        DiskBaselineState::Unknown | DiskBaselineState::LoadFailed
    ) {
        return false;
    }

    camera.dirty_cidx
        && camera
            .hours
            .values()
            .any(|summary| summary_is_materializable_against_mirror(summary, camera, mirror))
}

fn summary_is_materializable_against_mirror(
    summary: &HourSummary,
    camera: &ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> bool {
    summary.durable_indexed && summary_changed_from_cidx_mirror(summary, camera, mirror)
}

fn summary_changed_from_cidx_mirror(
    summary: &HourSummary,
    camera: &ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> bool {
    let actual_deleted = summary.count == 0 || camera.deleted_hours.contains(&summary.hour_key);

    let Some(mirror) = mirror else {
        return false;
    };

    match (actual_deleted, mirror.hours.get(&summary.hour_key)) {
        (true, Some(_disk_summary)) => true,
        (true, None) => false,
        (false, None) => true,
        (false, Some(disk_summary)) => !hour_summaries_cidx_equal(summary, disk_summary),
    }
}

fn hour_summaries_cidx_equal(left: &HourSummary, right: &HourSummary) -> bool {
    left.count == right.count
        && left.from_unix_ms == right.from_unix_ms
        && left.to_unix_ms == right.to_unix_ms
        && left.bytes == right.bytes
        && left.ranges.len() == right.ranges.len()
        && left
            .ranges
            .iter()
            .zip(right.ranges.iter())
            .all(|(left, right)| left.from == right.from && left.duration == right.duration)
}

fn valid_cidx_restore_entry(entry: &CidxRestoreEntryTerm) -> bool {
    !entry.volume_id.is_empty()
        && !entry.camera.is_empty()
        && !entry.hour_key.is_empty()
        && (entry.state == "present" || entry.state == "deleted")
}

fn restore_hidx_status(entry: &CidxRestoreEntryTerm) -> HidxMaterializationStatus {
    if entry.hidx_status == "hidx_pending" {
        HidxMaterializationStatus::Pending
    } else {
        HidxMaterializationStatus::Materialized
    }
}

fn restore_optional_ms(value: i64) -> Option<i64> {
    if value >= 0 {
        Some(value)
    } else {
        None
    }
}

fn restore_ranges(ranges: &[(i64, i64)]) -> Vec<RangeRecord> {
    ranges
        .iter()
        .filter_map(|(from, duration)| {
            if *duration > 0 {
                Some(RangeRecord {
                    from: *from,
                    duration: *duration,
                })
            } else {
                None
            }
        })
        .collect()
}

fn hidx_materialization_status_str(status: HidxMaterializationStatus) -> &'static str {
    match status {
        HidxMaterializationStatus::Pending => "hidx_pending",
        HidxMaterializationStatus::Materialized => "hidx_materialized",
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

/// One-pass aggregates over the HIDX domain (the exact analogue of
/// CidxDomainAggregates): every consumer shares this walk; entries are locked one at a
/// time off an Arc snapshot, so a stats poll never freezes commits.
#[derive(Default)]
struct HidxDomainAggregates {
    hours: u64,
    known_absent_hours: u64,
    head_hours: u64,
    segments: u64,
    present_segments: u64,
    delete_queued_segments: u64,
    delete_active_segments: u64,
    deleted_segments: u64,
    delete_failed_segments: u64,
    dirty_hours: u64,
    synced_hours: u64,
    oldest_dirty_age_ms: i64,
    actual_memory_bytes: u64,
    head_min_ttl_remaining_ms: Option<i64>,
    pending_dirty_hours: u64,
    materializer_lag_ms: i64,
    mirror_hours: u64,
    mirror_head_hours: u64,
    mirror_dirty_baselines: u64,
    mirror_segments: u64,
    mirror_bytes: u64,
    mirror_oldest_loaded_age_ms: i64,
    mirror_memory_bytes: u64,
    mirror_head_min_ttl_remaining_ms: Option<i64>,
}

fn collect_hidx_domain_aggregates(now: i64) -> HidxDomainAggregates {
    let mut aggregates = HidxDomainAggregates::default();
    let (entries, map_overhead_bytes) = {
        let hours = HIDX_STATE.hours.read().unwrap();
        (
            hours
                .iter()
                .map(|(key, entry)| (key.clone(), Arc::clone(entry)))
                .collect::<Vec<_>>(),
            hash_map_bytes(&hours),
        )
    };
    let index_bytes = {
        let index = HIDX_STATE.hours_by_camera.read().unwrap();
        hash_map_bytes(&index)
            + index.iter().fold(0_u64, |acc, (camera_key, hour_keys)| {
                acc + camera_key_heap_bytes(camera_key)
                    + btree_set_bytes(hour_keys)
                    + hour_keys
                        .iter()
                        .fold(0_u64, |acc, hour_key| acc + string_heap_bytes(hour_key))
            })
    };
    aggregates.actual_memory_bytes = map_overhead_bytes.saturating_add(index_bytes);

    for (key, entry) in entries {
        let hour = entry.lock().unwrap();
        aggregates.hours = aggregates.hours.saturating_add(1);
        aggregates.actual_memory_bytes = aggregates
            .actual_memory_bytes
            .saturating_add(hour_key_heap_bytes(&key))
            .saturating_add(hour_state_heap_bytes(&hour));

        if hour.deleted {
            aggregates.known_absent_hours = aggregates.known_absent_hours.saturating_add(1);
        }
        if hour.is_head {
            aggregates.head_hours = aggregates.head_hours.saturating_add(1);
            if let Some(remaining) = ttl_remaining_ms(hour.expires_at_ms, now) {
                aggregates.head_min_ttl_remaining_ms = Some(
                    aggregates
                        .head_min_ttl_remaining_ms
                        .map_or(remaining, |current| current.min(remaining)),
                );
            }
        }
        if hour.dirty_hidx {
            aggregates.dirty_hours = aggregates.dirty_hours.saturating_add(1);
            aggregates.oldest_dirty_age_ms = aggregates
                .oldest_dirty_age_ms
                .max(now.saturating_sub(hour.updated_ms));
        }
        if hour.disk_synced {
            aggregates.synced_hours = aggregates.synced_hours.saturating_add(1);
        }
        if hidx_hour_ready_for_materialization(&hour) {
            aggregates.pending_dirty_hours = aggregates.pending_dirty_hours.saturating_add(1);
            aggregates.materializer_lag_ms = aggregates
                .materializer_lag_ms
                .max(now.saturating_sub(hour.updated_ms));
        }

        for segment in hour.segments.values() {
            aggregates.segments = aggregates.segments.saturating_add(1);
            match segment.status {
                SegmentStatus::Present => {
                    aggregates.present_segments = aggregates.present_segments.saturating_add(1)
                }
                SegmentStatus::DeleteQueued => {
                    aggregates.delete_queued_segments =
                        aggregates.delete_queued_segments.saturating_add(1)
                }
                SegmentStatus::DeleteActive => {
                    aggregates.delete_active_segments =
                        aggregates.delete_active_segments.saturating_add(1)
                }
                SegmentStatus::Deleted => {
                    aggregates.deleted_segments = aggregates.deleted_segments.saturating_add(1)
                }
                SegmentStatus::DeleteFailed => {
                    aggregates.delete_failed_segments =
                        aggregates.delete_failed_segments.saturating_add(1)
                }
            }
        }

        if let Some(mirror) = hour.disk_mirror.as_ref() {
            aggregates.mirror_hours = aggregates.mirror_hours.saturating_add(1);
            aggregates.mirror_segments = aggregates
                .mirror_segments
                .saturating_add(mirror.segments.len() as u64);
            aggregates.mirror_bytes = aggregates.mirror_bytes.saturating_add(mirror.bytes);
            if mirror.loaded_at_ms > 0 {
                aggregates.mirror_oldest_loaded_age_ms = aggregates
                    .mirror_oldest_loaded_age_ms
                    .max(now.saturating_sub(mirror.loaded_at_ms));
            }
            if mirror.is_head {
                aggregates.mirror_head_hours = aggregates.mirror_head_hours.saturating_add(1);
                if let Some(remaining) = ttl_remaining_ms(mirror.expires_at_ms, now) {
                    aggregates.mirror_head_min_ttl_remaining_ms = Some(
                        aggregates
                            .mirror_head_min_ttl_remaining_ms
                            .map_or(remaining, |current| current.min(remaining)),
                    );
                }
            }
            if hour.dirty_hidx {
                aggregates.mirror_dirty_baselines =
                    aggregates.mirror_dirty_baselines.saturating_add(1);
            }
            aggregates.mirror_memory_bytes = aggregates
                .mirror_memory_bytes
                .saturating_add(hidx_disk_mirror_heap_bytes(mirror));
        }
    }

    aggregates
}

/// One-pass aggregates over the CIDX domain/// One-pass aggregates over the CIDX domain: every consumer (stats builders, cache limit
/// enforcement) shares this walk instead of freezing the domain for its own scan. Entries
/// are locked one at a time off an Arc snapshot; commits proceed concurrently.
#[derive(Default)]
struct CidxDomainAggregates {
    cameras: u64,
    hour_summaries: u64,
    deleted_hours: u64,
    dirty_hours: u64,
    hidx_pending_hours: u64,
    hidx_materialized_hours: u64,
    materializable_hours: u64,
    dirty_cameras: u64,
    synced_cameras: u64,
    oldest_dirty_age_ms: i64,
    actual_memory_bytes: u64,
    pending_cameras: u64,
    pending_hours: u64,
    materializer_lag_ms: i64,
    mirror_cameras: u64,
    mirror_hours: u64,
    mirror_bytes: u64,
    mirror_lag_ms: i64,
    mirror_memory_bytes: u64,
}

fn collect_cidx_domain_aggregates(now: i64) -> CidxDomainAggregates {
    let mut aggregates = CidxDomainAggregates::default();
    let (entries, map_overhead_bytes) = {
        let cameras = CIDX_STATE.cameras.read().unwrap();
        (
            cameras
                .iter()
                .map(|(key, entry)| (key.clone(), Arc::clone(entry)))
                .collect::<Vec<_>>(),
            hash_map_bytes(&cameras),
        )
    };
    aggregates.actual_memory_bytes = map_overhead_bytes;

    for (key, entry) in entries {
        let camera = entry.lock().unwrap();
        let mirror = camera.disk_mirror.as_ref();
        aggregates.cameras = aggregates.cameras.saturating_add(1);
        aggregates.hour_summaries = aggregates
            .hour_summaries
            .saturating_add(camera.hours.len() as u64);
        aggregates.deleted_hours = aggregates
            .deleted_hours
            .saturating_add(camera.deleted_hours.len() as u64);
        aggregates.actual_memory_bytes = aggregates
            .actual_memory_bytes
            .saturating_add(camera_key_heap_bytes(&key))
            .saturating_add(camera_state_heap_bytes(&camera));

        if camera.dirty_cidx {
            aggregates.dirty_cameras = aggregates.dirty_cameras.saturating_add(1);
            aggregates.oldest_dirty_age_ms = aggregates
                .oldest_dirty_age_ms
                .max(now.saturating_sub(camera.updated_ms));
        }
        if camera.disk_synced {
            aggregates.synced_cameras = aggregates.synced_cameras.saturating_add(1);
        }

        let ready = cidx_camera_ready_for_materialization(&camera);
        if ready {
            aggregates.pending_cameras = aggregates.pending_cameras.saturating_add(1);
            aggregates.materializer_lag_ms = aggregates
                .materializer_lag_ms
                .max(now.saturating_sub(camera.updated_ms));
        }

        for summary in camera.hours.values() {
            if summary_changed_from_cidx_mirror(summary, &camera, mirror) {
                aggregates.dirty_hours = aggregates.dirty_hours.saturating_add(1);
            }
            match summary.hidx_status {
                HidxMaterializationStatus::Pending => {
                    aggregates.hidx_pending_hours = aggregates.hidx_pending_hours.saturating_add(1);
                }
                HidxMaterializationStatus::Materialized => {
                    aggregates.hidx_materialized_hours =
                        aggregates.hidx_materialized_hours.saturating_add(1);
                }
            }
            if summary_is_materializable_against_mirror(summary, &camera, mirror) {
                aggregates.materializable_hours = aggregates.materializable_hours.saturating_add(1);
                if ready {
                    aggregates.pending_hours = aggregates.pending_hours.saturating_add(1);
                }
            }
        }

        if let Some(mirror) = mirror {
            aggregates.mirror_cameras = aggregates.mirror_cameras.saturating_add(1);
            aggregates.mirror_hours = aggregates
                .mirror_hours
                .saturating_add(mirror.hours.len() as u64);
            aggregates.mirror_bytes = aggregates.mirror_bytes.saturating_add(mirror.bytes);
            aggregates.mirror_lag_ms = aggregates
                .mirror_lag_ms
                .max(now.saturating_sub(mirror.materialized_at_ms));
            aggregates.mirror_memory_bytes = aggregates
                .mirror_memory_bytes
                .saturating_add(cidx_disk_mirror_heap_bytes(mirror));
        }
    }

    aggregates
}

fn hour_state_heap_bytes(hour: &ActualHourState) -> u64 {
    string_heap_bytes(&hour.volume_id)
        + string_heap_bytes(&hour.camera)
        + string_heap_bytes(&hour.hour_key)
        + string_heap_bytes(&hour.volume_root)
        + string_heap_bytes(&hour.hour_path)
        + string_heap_bytes(&hour.hidx_path)
        + string_heap_bytes(&hour.loaded_from)
        + hour
            .disk_header
            .as_ref()
            .map(hidx_header_heap_bytes)
            .unwrap_or(0)
        + hash_map_bytes(&hour.segments)
        + hour
            .segments
            .iter()
            .fold(0_u64, |acc, (segment_id, segment)| {
                acc + string_heap_bytes(segment_id) + segment_record_heap_bytes(segment)
            })
        + scalar_bytes(&hour.expires_at_ms)
}

fn segment_record_heap_bytes(segment: &SegmentRecord) -> u64 {
    string_heap_bytes(&segment.segment_id)
        + string_heap_bytes(&segment.path)
        + segment
            .delete_task_id
            .as_ref()
            .map(string_heap_bytes)
            .unwrap_or(0)
        + segment
            .payload_ref
            .as_ref()
            .map(string_heap_bytes)
            .unwrap_or(0)
}

fn camera_state_heap_bytes(camera: &ActualCameraState) -> u64 {
    string_heap_bytes(&camera.volume_id)
        + string_heap_bytes(&camera.camera)
        + string_heap_bytes(&camera.volume_root)
        + camera
            .disk_header
            .as_ref()
            .map(cidx_header_heap_bytes)
            .unwrap_or(0)
        + hash_map_bytes(&camera.hours)
        + camera.hours.iter().fold(0_u64, |acc, (hour_key, summary)| {
            acc + string_heap_bytes(hour_key) + hour_summary_heap_bytes(summary)
        })
        + hash_set_bytes(&camera.deleted_hours)
        + camera
            .deleted_hours
            .iter()
            .fold(0_u64, |acc, hour_key| acc + string_heap_bytes(hour_key))
        + btree_set_bytes(&camera.retention_hour_keys)
        + camera
            .retention_hour_keys
            .iter()
            .fold(0_u64, |acc, hour_key| acc + string_heap_bytes(hour_key))
        + scalar_bytes(&camera.expires_at_ms)
}

fn hour_summary_heap_bytes(summary: &HourSummary) -> u64 {
    string_heap_bytes(&summary.hour_key)
        + string_heap_bytes(&summary.hour_path)
        + vec_bytes(&summary.ranges)
        + scalar_bytes(&summary.expires_at_ms)
}

fn hidx_disk_mirror_heap_bytes(mirror: &HidxDiskMirrorState) -> u64 {
    string_heap_bytes(&mirror.volume_id)
        + string_heap_bytes(&mirror.camera)
        + string_heap_bytes(&mirror.hour_key)
        + string_heap_bytes(&mirror.hour_path)
        + string_heap_bytes(&mirror.hidx_path)
        + hidx_header_heap_bytes(&mirror.header)
        + hash_map_bytes(&mirror.segments)
        + mirror
            .segments
            .iter()
            .fold(0_u64, |acc, (segment_id, segment)| {
                acc + string_heap_bytes(segment_id) + hidx_disk_mirror_segment_heap_bytes(segment)
            })
        + scalar_bytes(&mirror.expires_at_ms)
}

fn hidx_header_heap_bytes(_header: &HidxHeader) -> u64 {
    HIDX_COVERAGE_BITMAP_BYTES as u64
}

fn hidx_disk_mirror_segment_heap_bytes(segment: &HidxDiskMirrorSegment) -> u64 {
    string_heap_bytes(&segment.segment_id) + string_heap_bytes(&segment.path)
}

fn cidx_disk_mirror_heap_bytes(mirror: &CidxDiskMirrorState) -> u64 {
    string_heap_bytes(&mirror.volume_id)
        + string_heap_bytes(&mirror.camera)
        + cidx_header_heap_bytes(&mirror.header)
        + hash_map_bytes(&mirror.hours)
        + mirror.hours.iter().fold(0_u64, |acc, (hour_key, summary)| {
            acc + string_heap_bytes(hour_key) + hour_summary_heap_bytes(summary)
        })
        + scalar_bytes(&mirror.expires_at_ms)
}

fn cidx_header_heap_bytes(header: &CidxHeader) -> u64 {
    (std::mem::size_of::<crate::CidxHeader>() as u64).saturating_add(
        header
            .table
            .heap_bytes()
            .saturating_sub(std::mem::size_of::<crate::CidxTable>() as u64),
    )
}

fn hour_key_heap_bytes(key: &HourKey) -> u64 {
    string_heap_bytes(&key.volume_id)
        + string_heap_bytes(&key.camera)
        + string_heap_bytes(&key.hour_key)
}

fn camera_key_heap_bytes(key: &CameraKey) -> u64 {
    string_heap_bytes(&key.volume_id) + string_heap_bytes(&key.camera)
}

fn string_heap_bytes(value: &String) -> u64 {
    value.capacity() as u64
}

fn hash_map_bytes<K, V>(map: &HashMap<K, V>) -> u64 {
    (std::mem::size_of::<HashMap<K, V>>()
        + map
            .capacity()
            .saturating_mul(std::mem::size_of::<K>() + std::mem::size_of::<V>())) as u64
}

fn hash_set_bytes<T>(set: &HashSet<T>) -> u64 {
    (std::mem::size_of::<HashSet<T>>() + set.capacity().saturating_mul(std::mem::size_of::<T>()))
        as u64
}

fn btree_set_bytes<T>(set: &BTreeSet<T>) -> u64 {
    (std::mem::size_of::<BTreeSet<T>>() + set.len().saturating_mul(std::mem::size_of::<T>())) as u64
}

fn vec_bytes<T>(value: &Vec<T>) -> u64 {
    (std::mem::size_of::<Vec<T>>() + value.capacity().saturating_mul(std::mem::size_of::<T>()))
        as u64
}

fn scalar_bytes<T>(_value: &T) -> u64 {
    0
}

fn enforce_actual_index_limits(now: i64, config: ActualIndexTtlConfig) {
    enforce_hidx_cache_limits(now, config);
    enforce_cidx_cache_limits(config);
}

fn enforce_hidx_cache_limits(now: i64, config: ActualIndexTtlConfig) {
    let max_entries = hidx_cache_max_entries(config);
    let max_bytes = hidx_cache_max_bytes(config);
    if max_entries == 0 && max_bytes == 0 {
        return;
    }
    // ONE aggregates pass; every eviction subtracts what it freed instead of re-walking the
    // whole domain per evicted entry.
    let aggregates = collect_hidx_domain_aggregates(now);
    let mut entries = hidx_cache_entry_count(&aggregates);
    let mut bytes = hidx_cache_memory_bytes(&aggregates);
    if !limit_exceeded(entries, bytes, max_entries, max_bytes) {
        return;
    }
    // ONE ranked candidate walk per enforcement pass, bounded evictions: the
    // caller is the (plain-scheduler) stats NIF, and a per-eviction full-map
    // rescan against a six-digit backlog would pin a BEAM scheduler for
    // hours. The remainder drains on subsequent polls.
    let mut candidates = hidx_cache_evict_candidates(now, HIDX_CACHE_EVICT_BATCH_LIMIT);
    let mut evicted_this_pass = 0_usize;
    while limit_exceeded(entries, bytes, max_entries, max_bytes) {
        if evicted_this_pass >= HIDX_CACHE_EVICT_BATCH_LIMIT {
            break;
        }
        let Some(key) = candidates.pop() else {
            break;
        };
        evicted_this_pass += 1;
        // Drop the mirror first if there is one; only a mirror-less entry is evicted whole
        // (same two-step relief as the historical map pair). BOTH steps re-verify
        // evictability under the entry lock: a commit that dirtied the hour after the
        // candidate scan must not lose its mirror (diff base) or the whole entry.
        let mut freed_entries = 0_u64;
        let mut freed_bytes = 0_u64;
        let dropped_mirror = HIDX_STATE.entry(&key).is_some_and(|entry| {
            let mut hour = entry.lock().unwrap();
            let evictable_mirror = hour
                .disk_mirror
                .as_ref()
                .is_some_and(|mirror| hidx_disk_mirror_pair_evictable(&hour, mirror, now));
            if evictable_mirror {
                if let Some(mirror) = hour.disk_mirror.take() {
                    freed_entries = 1;
                    freed_bytes = hidx_disk_mirror_heap_bytes(&mirror);
                }
            }
            evictable_mirror
        });
        if !dropped_mirror {
            let estimate = HIDX_STATE.entry(&key).map(|entry| {
                let hour = entry.lock().unwrap();
                hour_key_heap_bytes(&key).saturating_add(hour_state_heap_bytes(&hour))
            });
            let removed = HIDX_STATE.remove_if(&key, |hour| {
                hour.disk_mirror.is_none()
                    && (hidx_actual_head_expired(hour, now)
                        || hidx_actual_tail_cache_evictable(hour, now))
            });
            if !removed {
                // The candidate stopped being evictable mid-flight (a commit
                // dirtied it after the ranked walk): skip to the next one.
                continue;
            }
            freed_entries = 1;
            freed_bytes = estimate.unwrap_or(0);
        }
        if freed_entries == 0 && freed_bytes == 0 {
            continue;
        }
        entries = entries.saturating_sub(freed_entries);
        bytes = bytes.saturating_sub(freed_bytes);
    }
}

const HIDX_CACHE_EVICT_BATCH_LIMIT: usize = 512;

// One full walk collecting up to `limit` ranked eviction candidates,
// best-first on pop().
fn hidx_cache_evict_candidates(now: i64, limit: usize) -> Vec<HourKey> {
    let mut ranked: Vec<(i64, i64, HourKey)> = Vec::new();
    for (key, entry) in HIDX_STATE.snapshot() {
        let hour = entry.lock().unwrap();
        let rank = if let Some(mirror) = hour
            .disk_mirror
            .as_ref()
            .filter(|mirror| hidx_disk_mirror_pair_evictable(&hour, mirror, now))
        {
            Some((mirror.loaded_at_ms, mirror.updated_ms))
        } else if hidx_actual_head_expired(&hour, now)
            || hidx_actual_tail_cache_evictable(&hour, now)
        {
            Some((hour.expires_at_ms, hour.updated_ms))
        } else {
            None
        };
        if let Some(rank) = rank {
            ranked.push((rank.0, rank.1, key));
        }
    }
    ranked.sort_unstable_by(|left, right| (left.0, left.1).cmp(&(right.0, right.1)));
    ranked.truncate(limit);
    // pop() must yield the best (lowest) rank first.
    ranked.reverse();
    ranked
        .into_iter()
        .map(|(_first, _second, key)| key)
        .collect()
}


fn enforce_cidx_cache_limits(config: ActualIndexTtlConfig) {
    let max_entries = cidx_cache_max_entries(config);
    let max_bytes = cidx_cache_max_bytes(config);
    if max_entries == 0 && max_bytes == 0 {
        return;
    }
    let aggregates = collect_cidx_domain_aggregates(0);
    let mut entries = cidx_cache_entry_count(&aggregates);
    let mut bytes = cidx_cache_memory_bytes(&aggregates);
    while limit_exceeded(entries, bytes, max_entries, max_bytes) {
        let Some((freed_entries, freed_bytes)) = evict_one_cidx_camera_pair() else {
            break;
        };
        if freed_entries == 0 && freed_bytes == 0 {
            break;
        }
        entries = entries.saturating_sub(freed_entries);
        bytes = bytes.saturating_sub(freed_bytes);
    }
}

fn hidx_cache_entry_count(aggregates: &HidxDomainAggregates) -> u64 {
    aggregates.hours.saturating_add(aggregates.mirror_hours)
}

fn hidx_cache_memory_bytes(aggregates: &HidxDomainAggregates) -> u64 {
    aggregates
        .actual_memory_bytes
        .saturating_add(aggregates.mirror_memory_bytes)
}

fn hidx_cache_max_entries(config: ActualIndexTtlConfig) -> u64 {
    combined_cache_limit(
        config.hidx_actual_max_entries,
        config.hidx_disk_mirror_max_entries,
    )
}

fn hidx_cache_max_bytes(config: ActualIndexTtlConfig) -> u64 {
    combined_cache_limit(
        config.hidx_actual_max_bytes,
        config.hidx_disk_mirror_max_bytes,
    )
}

fn cidx_cache_entry_count(aggregates: &CidxDomainAggregates) -> u64 {
    aggregates
        .hour_summaries
        .saturating_add(aggregates.mirror_hours)
}

fn cidx_cache_memory_bytes(aggregates: &CidxDomainAggregates) -> u64 {
    aggregates
        .actual_memory_bytes
        .saturating_add(aggregates.mirror_memory_bytes)
}

fn cidx_cache_max_entries(config: ActualIndexTtlConfig) -> u64 {
    combined_cache_limit(
        config.cidx_actual_max_entries,
        config.cidx_disk_mirror_max_entries,
    )
}

fn cidx_cache_max_bytes(config: ActualIndexTtlConfig) -> u64 {
    combined_cache_limit(
        config.cidx_actual_max_bytes,
        config.cidx_disk_mirror_max_bytes,
    )
}

fn combined_cache_limit(primary: u64, secondary: u64) -> u64 {
    match (primary, secondary) {
        (0, 0) => 0,
        (0, value) | (value, 0) => value,
        (left, right) => left.saturating_add(right),
    }
}

fn evict_one_cidx_camera_pair() -> Option<(u64, u64)> {
    let now = now_ms();
    let mut best: Option<(i64, i64, CameraKey)> = None;
    for (camera_key, entry) in CIDX_STATE.snapshot() {
        let camera = entry.lock().unwrap();
        if !cidx_camera_pair_evictable(&camera, now) {
            continue;
        }
        let rank = (camera.expires_at_ms, camera.updated_ms);
        if best
            .as_ref()
            .map_or(true, |(first, second, _key)| rank < (*first, *second))
        {
            best = Some((rank.0, rank.1, camera_key));
        }
    }

    let (_first, _second, camera_key) = best?;

    let estimate = CIDX_STATE.entry(&camera_key).map(|entry| {
        let camera = entry.lock().unwrap();
        let mirror_hours = camera
            .disk_mirror
            .as_ref()
            .map(|mirror| mirror.hours.len() as u64)
            .unwrap_or(0);
        let mirror_bytes = camera
            .disk_mirror
            .as_ref()
            .map(cidx_disk_mirror_heap_bytes)
            .unwrap_or(0);
        (
            (camera.hours.len() as u64).saturating_add(mirror_hours),
            camera_key_heap_bytes(&camera_key)
                .saturating_add(camera_state_heap_bytes(&camera))
                .saturating_add(mirror_bytes),
        )
    });

    // Atomic re-check + removal: the evictability predicate is verified under the entry
    // lock together with the tombstone, so a commit dirtying the camera after the scan
    // makes the removal a no-op instead of discarding its update.
    if CIDX_STATE.remove_if(&camera_key, |camera| cidx_camera_pair_evictable(camera, now)) {
        Some(estimate.unwrap_or((0, 0)))
    } else {
        // Stopped being evictable mid-flight: report zero progress so the caller stops
        // instead of spinning on the same candidate.
        Some((0, 0))
    }
}

fn compact_materialized_deleted_hours() {
    for (camera_key, entry) in CIDX_STATE.snapshot() {
        {
            let mut camera = entry.lock().unwrap();
            let mirror = camera.disk_mirror.take();
            let _removed = compact_camera_materialized_deleted_hours(&mut camera, mirror.as_ref());
            camera.disk_mirror = mirror;
        }
        prune_empty_clean_camera(&camera_key);
    }
}

fn compact_camera_materialized_deleted_hours(
    camera: &mut ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> Vec<String> {
    let removed = camera
        .hours
        .iter()
        .filter(|(hour_key, summary)| {
            (summary.count == 0 || camera.deleted_hours.contains(*hour_key))
                && cidx_summary_evictable(summary, camera, mirror)
        })
        .map(|(hour_key, _summary)| hour_key.clone())
        .collect::<Vec<_>>();

    for hour_key in &removed {
        Arc::make_mut(&mut camera.hours).remove(hour_key);
        camera.retention_hour_keys.remove(hour_key);
        camera.deleted_hours.remove(hour_key);
    }
    removed
}

fn prune_empty_clean_camera(camera_key: &CameraKey) {
    CIDX_STATE.remove_if(camera_key, |camera| {
        camera.hours.is_empty() && camera.deleted_hours.is_empty() && !camera.dirty_cidx
    });
}

fn hidx_actual_clean_evictable(hour: &ActualHourState, now: i64) -> bool {
    // Keep entries whose last take is inside the rescue window: a rescued-away
    // pass may still complete a disk write, and only a live entry can record
    // the contest (an ack against a pruned entry is silently unverifiable).
    !hour.dirty_hidx
        && now.saturating_sub(hour.hidx_syncing_since_ms) >= ACTUAL_INDEX_INFLIGHT_RESCUE_MS
        && hour
            .segments
            .values()
            .all(|segment| segment.status == SegmentStatus::Present)
}

// Clean, synced, mirror-less, non-head entries are pure read cache: the
// authoritative state is the .hidx file and dropping them costs one cold
// load on the next access. Without this class in the prune/eviction paths
// every cold-loaded hour (retention plans, catalog readers, repair) and
// every once-dirty tail hour whose clean ack dropped the mirror stayed
// resident FOREVER — production showed 413k entries against a 100k limit
// growing ~150k/day with the enforcement loop unable to find a candidate.
fn hidx_actual_tail_cache_evictable(hour: &ActualHourState, now: i64) -> bool {
    !hour.is_head
        && hour.disk_mirror.is_none()
        && hour.disk_synced
        && hidx_actual_clean_evictable(hour, now)
        // Live-buffer hours never materialize a .hidx (non-durable segments
        // are filtered from every write) yet still read as clean+synced: the
        // entry is their ONLY index, not a cache — dropping it would orphan
        // the buffered files and truncate live playback. Only hours whose
        // every segment is durably on disk are reloadable.
        && hour
            .segments
            .values()
            .all(|segment| segment.durable_indexed)
}

// TTL arm for prune_state: same class, but only once its expires_at lapses
// (expires_at == 0 means pinned-forever and is honored).
fn hidx_actual_tail_expired(hour: &ActualHourState, now: i64) -> bool {
    hidx_actual_tail_cache_evictable(hour, now) && is_expired(hour.expires_at_ms, now)
}

fn hidx_disk_mirror_pair_evictable(
    hour: &ActualHourState,
    mirror: &HidxDiskMirrorState,
    now: i64,
) -> bool {
    (!mirror.is_head || is_expired(mirror.expires_at_ms, now))
        && hidx_actual_clean_evictable(hour, now)
}

fn cidx_camera_pair_evictable(camera: &ActualCameraState, now: i64) -> bool {
    // Same rescue-window hold as hidx_actual_clean_evictable.
    !camera.dirty_cidx
        && now.saturating_sub(camera.materializing_since_ms) >= ACTUAL_INDEX_INFLIGHT_RESCUE_MS
}

fn cidx_summary_evictable(
    summary: &HourSummary,
    camera: &ActualCameraState,
    mirror: Option<&CidxDiskMirrorState>,
) -> bool {
    if !summary.durable_indexed {
        return true;
    }

    if camera.disk_synced {
        return true;
    }

    mirror.is_some() && !summary_changed_from_cidx_mirror(summary, camera, mirror)
}

fn limit_exceeded(entries: u64, bytes: u64, max_entries: u64, max_bytes: u64) -> bool {
    (max_entries > 0 && entries > max_entries) || (max_bytes > 0 && bytes > max_bytes)
}

fn prune_state(now: i64) {
    // One fused walk instead of three: each entry is inspected once and removed when ANY
    // prune condition holds (all three verified atomically under the entry lock).
    for (key, _entry) in HIDX_STATE.snapshot() {
        HIDX_STATE.remove_if(&key, |hour| {
            hidx_actual_head_expired(hour, now)
                || hidx_actual_tail_expired(hour, now)
                || (hour.deleted
                    && !hour.dirty_hidx
                    && hour.disk_synced
                    && is_expired(hour.expires_at_ms, now))
                || hour.disk_mirror.as_ref().is_some_and(|mirror| {
                    is_expired(mirror.expires_at_ms, now)
                        && hidx_disk_mirror_pair_evictable(hour, mirror, now)
                })
        });
    }
    prune_cidx_disk_mirror(now);
}

fn maybe_prune_state(now: i64) {
    let should_prune = {
        let counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.last_prune_ms <= 0
            || now.saturating_sub(counters.last_prune_ms) >= ACTUAL_INDEX_PRUNE_INTERVAL_MS
    };
    if should_prune {
        prune_state(now);
        let mut counters = ACTUAL_COUNTERS.lock().unwrap();
        counters.last_prune_ms = now;
    }
}

fn hidx_actual_head_expired(hour: &ActualHourState, now: i64) -> bool {
    hour.is_head && is_expired(hour.expires_at_ms, now) && hidx_actual_clean_evictable(hour, now)
}

fn prune_cidx_disk_mirror(now: i64) {
    for (key, _entry) in CIDX_STATE.snapshot() {
        CIDX_STATE.remove_if(&key, |camera| {
            cidx_camera_pair_evictable(camera, now)
                && camera
                    .disk_mirror
                    .as_ref()
                    .is_some_and(|mirror| is_expired(mirror.expires_at_ms, now))
        });
    }
}

fn expires_at(now_ms: i64, ttl_ms: i64) -> i64 {
    if ttl_ms > 0 {
        now_ms.saturating_add(ttl_ms)
    } else {
        0
    }
}

fn hidx_actual_expires_at(hour_key: &str, now_ms: i64, ttl_ms: i64, is_head: bool) -> i64 {
    if is_head {
        hidx_hour_end_expires_at(hour_key, now_ms).unwrap_or_else(|| expires_at(now_ms, ttl_ms))
    } else {
        expires_at(now_ms, ttl_ms)
    }
}

fn hidx_mirror_expires_at(
    now_ms: i64,
    ttl_ms: i64,
    is_head: bool,
    actual_expires_at_ms: i64,
) -> i64 {
    if is_head && actual_expires_at_ms > 0 {
        actual_expires_at_ms
    } else {
        expires_at(now_ms, ttl_ms)
    }
}

fn hidx_hour_end_expires_at(hour_key: &str, now_ms: i64) -> Option<i64> {
    let start_ms = hidx_hour_start_unix(hour_key).ok()?.saturating_mul(1_000);
    Some(start_ms.saturating_add(3_600_000).max(now_ms))
}

fn is_head_loaded_from(loaded_from: &str) -> bool {
    loaded_from == "ingest"
}

fn is_expired(expires_at_ms: i64, now: i64) -> bool {
    expires_at_ms > 0 && expires_at_ms <= now
}

fn ttl_remaining_ms(expires_at_ms: i64, now: i64) -> Option<i64> {
    if expires_at_ms > 0 {
        Some(expires_at_ms.saturating_sub(now))
    } else {
        None
    }
}

fn normalize_ttl_ms(ttl_ms: i64) -> i64 {
    ttl_ms.max(TTL_INFINITY_MS)
}

fn stats_ttl_ms(ttl_ms: i64) -> i64 {
    if ttl_ms > 0 {
        ttl_ms
    } else {
        TTL_INFINITY_STATS_MS
    }
}

fn next_generation() -> u64 {
    (now_ms().max(0) as u64)
        .saturating_mul(1_000_000)
        .saturating_add(GENERATION.fetch_add(1, Ordering::Relaxed))
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(i64::MAX as u128) as i64)
        .unwrap_or(0)
}

fn elapsed_ms_since(started_ms: i64) -> u64 {
    now_ms().saturating_sub(started_ms).max(0) as u64
}

fn join_path(left: &str, right: &str) -> String {
    if left.is_empty() {
        right.to_string()
    } else if left.ends_with('/') {
        format!("{left}{right}")
    } else {
        format!("{left}/{right}")
    }
}

fn camera_path_from_volume_root(volume_root: &str, camera: &str) -> String {
    join_path(&join_path(volume_root, "segments"), camera)
}

fn segment_status_str(status: SegmentStatus) -> &'static str {
    match status {
        SegmentStatus::Present => "present",
        SegmentStatus::DeleteQueued => "delete_queued",
        SegmentStatus::DeleteActive => "delete_active",
        SegmentStatus::Deleted => "deleted",
        SegmentStatus::DeleteFailed => "delete_failed",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::{BTreeSet, HashMap, HashSet};

    static ACTUAL_INDEX_STATE_TEST_LOCK: Lazy<Mutex<()>> = Lazy::new(|| Mutex::new(()));

    struct RecoveryHintEnabledGuard(bool);

    impl RecoveryHintEnabledGuard {
        fn set(enabled: bool) -> Self {
            Self(CIDX_RECOVERY_HINT_ENABLED.swap(enabled, Ordering::SeqCst))
        }
    }

    impl Drop for RecoveryHintEnabledGuard {
        fn drop(&mut self) {
            CIDX_RECOVERY_HINT_ENABLED.store(self.0, Ordering::SeqCst);
        }
    }

    fn test_dirty_hidx_hour(
        volume_id: &str,
        camera: &str,
        hour_key: &str,
        updated_ms: i64,
    ) -> ActualHourState {
        ActualHourState {
            volume_id: volume_id.to_string(),
            camera: camera.to_string(),
            hour_key: hour_key.to_string(),
            volume_root: "/tmp/test-volume".to_string(),
            hour_path: format!("/tmp/test-volume/{camera}/{hour_key}"),
            hidx_path: format!("/tmp/test-volume/{camera}/{hour_key}/.hour_index.hidx"),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::new()),
            generation: 1,
            dirty_hidx: true,
            disk_generation: 0,
            disk_header: None,
            disk_synced: false,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        }
    }

    fn test_present_segment(
        segment_id: &str,
        unix_ms: i64,
        duration_ms: i64,
        bytes: u64,
        durable: bool,
    ) -> SegmentRecord {
        SegmentRecord {
            segment_id: segment_id.to_string(),
            path: format!("/tmp/test-volume/{segment_id}.fmp4"),
            unix_ms,
            has_duration: duration_ms > 0,
            duration_ms,
            duration_exact: true,
            duration_from_wall_clock: false,
            bytes,
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            init_byterange: None,
            segment_byterange: None,
            base_decode_time: None,
            fragment_count: None,
            init_signature: None,
            durable_indexed: durable,
            payload_ref: None,
            payload_bytes: 0,
            hidx_seq: 0,
            status: SegmentStatus::Present,
            delete_task_id: None,
            updated_ms: unix_ms,
        }
    }

    // Mirror one commit: insert the Present record, fold it into the cache incrementally,
    // then take the summary exactly as `segment_committed` does.
    fn test_commit_into_hour(hour: &mut ActualHourState, segment: SegmentRecord) {
        let (id, unix_ms, duration_ms, bytes, durable) = (
            segment.segment_id.clone(),
            segment.unix_ms,
            segment.duration_ms,
            segment.bytes,
            segment.durable_indexed,
        );
        let replaced = Arc::make_mut(&mut hour.segments)
            .insert(id.clone(), segment)
            .is_some();
        apply_commit_to_summary_cache(hour, &id, unix_ms, bytes, duration_ms, durable, replaced);
        let _ = hour_summary_cached(hour);
    }

    #[test]
    fn incremental_summary_cache_matches_full_recompute() {
        let mut hour = test_dirty_hidx_hour("v", "cam", "2026/06/26/18", 0);
        let base = 1_782_496_800_000_i64;

        // Strictly-monotonic realtime appends: every commit must hit the O(1) fast-path
        // and leave the cache bit-identical to a from-scratch recompute.
        for i in 0..8_i64 {
            let seg = test_present_segment(
                &format!("s{i}"),
                base + i * 4_000,
                4_000,
                100 + i as u64,
                i % 2 == 0,
            );
            test_commit_into_hour(&mut hour, seg);
            assert_eq!(
                hour.summary_cache.as_ref().unwrap(),
                &compute_hour_present_summary(&hour),
                "cache diverged from recompute after appending s{i}"
            );
        }
        let present = hour.summary_cache.clone().unwrap();
        assert_eq!(present.count, 8);
        assert_eq!(present.bytes, (0..8_u64).map(|i| 100 + i).sum::<u64>());
        assert_eq!(present.durable_any, 4);
        assert_eq!(present.from_unix_ms, Some(base));
        assert_eq!(present.to_unix_ms, Some(base + 7 * 4_000));

        // Out-of-order commit must drop the cache (not corrupt it), then recompute exactly.
        let ooo = test_present_segment("ooo", base - 4_000, 4_000, 50, true);
        let replaced = Arc::make_mut(&mut hour.segments)
            .insert("ooo".to_string(), ooo)
            .is_some();
        apply_commit_to_summary_cache(&mut hour, "ooo", base - 4_000, 50, 4_000, true, replaced);
        assert!(
            hour.summary_cache.is_none(),
            "out-of-order commit should invalidate the cache"
        );
        let recomputed = hour_summary_cached(&mut hour);
        assert_eq!(recomputed.count, 9);
        assert_eq!(recomputed.from_unix_ms, Some(base - 4_000));
        assert_eq!(
            hour.summary_cache.as_ref().unwrap(),
            &compute_hour_present_summary(&hour)
        );

        // Re-commit of an existing id must invalidate too (byte/status delta unknown to fast-path).
        let dup = test_present_segment("s0", base, 4_000, 999, true);
        let replaced = Arc::make_mut(&mut hour.segments)
            .insert("s0".to_string(), dup)
            .is_some();
        assert!(replaced);
        apply_commit_to_summary_cache(&mut hour, "s0", base, 999, 4_000, true, replaced);
        assert!(
            hour.summary_cache.is_none(),
            "re-commit of existing id should invalidate the cache"
        );
        assert_eq!(
            hour_summary_cached(&mut hour).bytes,
            compute_hour_present_summary(&hour).bytes
        );
    }

    #[test]
    fn cidx_recovery_hint_journal_can_be_disabled() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let _flag_guard = RecoveryHintEnabledGuard::set(false);
        let suffix = next_generation();
        let volume_root_path =
            std::env::temp_dir().join(format!("actual-index-cidx-recovery-disabled-{suffix}"));
        std::fs::create_dir_all(&volume_root_path).unwrap();
        let volume_root = volume_root_path.to_string_lossy().to_string();

        write_cidx_recovery_hint(
            &volume_root,
            "test-volume",
            "test-camera",
            "2026/06/26/17",
            "/tmp/test-volume/test-camera/2026/06/26/17",
            "/tmp/test-volume/test-camera/2026/06/26/17/.hour_index.test.hidx",
            42,
            false,
        )
        .expect("disabled recovery hint should be a no-op");

        assert!(!volume_root_path.join(CIDX_RECOVERY_HINT_DIR).exists());

        let _ = std::fs::remove_dir_all(volume_root_path);
    }

    #[test]
    fn live_buffer_segment_deleted_updates_actual_and_camera_summary() {
        let volume_id = "live-buffer-memory".to_string();
        let camera = format!("test-live-buffer-delete-{}", now_ms());
        let hour_key = "2026/06/29/14".to_string();

        test_commit_live_buffer_segment(&volume_id, &camera, &hour_key, "1.m4s", 1_000);
        test_commit_live_buffer_segment(&volume_id, &camera, &hour_key, "2.m4s", 5_000);

        assert_eq!(
            mark_live_buffer_segment_deleted(
                volume_id.clone(),
                camera.clone(),
                hour_key.clone(),
                "1.m4s".to_string()
            ),
            1
        );

        let key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };
        let camera_key = CameraKey { volume_id, camera };
        let hour = test_hidx_hour(&key).expect("actual hour");
        assert_eq!(
            hour.segments.get("1.m4s").map(|segment| segment.status),
            Some(SegmentStatus::Deleted)
        );
        assert_eq!(
            hour.segments.get("2.m4s").map(|segment| segment.status),
            Some(SegmentStatus::Present)
        );

        let camera_state = test_cidx_camera(&camera_key).expect("camera state");
        let summary = camera_state.hours.get(&hour_key).expect("camera summary");
        assert_eq!(summary.count, 1);
        assert_eq!(summary.bytes, 123);
    }

    #[test]
    fn disk_live_buffer_delete_done_compacts_actual_segment() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let volume_id = "live-buffer-disk:test".to_string();
        let camera = format!("test-disk-live-buffer-{}", now_ms());
        let old_hour_key = "2026/06/29/14".to_string();
        let current_hour_key = "2026/06/29/15".to_string();

        test_commit_live_buffer_segment_with_payload_ref(
            &volume_id,
            &camera,
            &old_hour_key,
            "1.fmp4",
            1_000,
            "",
        );
        test_commit_live_buffer_segment_with_payload_ref(
            &volume_id,
            &camera,
            &current_hour_key,
            "2.fmp4",
            5_000,
            "",
        );
        test_commit_live_buffer_segment_with_payload_ref(
            &volume_id,
            &camera,
            &current_hour_key,
            "3.fmp4",
            9_000,
            "",
        );

        let tasks = queue_stale_live_buffer_disk_deletes(volume_id.clone(), camera.clone(), 2);
        assert_eq!(tasks.len(), 1);
        assert_eq!(tasks[0].segment_id, "1.fmp4");
        assert_eq!(tasks[0].hour_key, old_hour_key);

        let old_key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: old_hour_key.clone(),
        };
        let current_key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: current_hour_key.clone(),
        };
        let camera_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
        };

        {
            let old_hour = test_hidx_hour(&old_key).expect("old actual hour");
            assert_eq!(
                old_hour
                    .segments
                    .get("1.fmp4")
                    .map(|segment| segment.status),
                Some(SegmentStatus::DeleteQueued)
            );
            let camera_state = test_cidx_camera(&camera_key).expect("camera state");
            let current_summary = camera_state
                .hours
                .get(&current_hour_key)
                .expect("current camera summary");
            assert_eq!(current_summary.count, 2);
        }

        assert_eq!(mark_delete_active(tasks[0].delete_task_id.clone()), 1);
        assert_eq!(
            compact_live_buffer_disk_segment_delete_done(tasks[0].clone()),
            1
        );

        assert!(test_hidx_hour(&old_key).is_none());
        let current_hour = test_hidx_hour(&current_key).expect("current actual hour");
        assert_eq!(current_hour.segments.len(), 2);
        let camera_state = test_cidx_camera(&camera_key).expect("camera state");
        assert!(camera_state.hours.get(&old_hour_key).is_none());
        assert!(camera_state.deleted_hours.get(&old_hour_key).is_none());
        assert_eq!(
            camera_state
                .hours
                .get(&current_hour_key)
                .map(|summary| summary.count),
            Some(2)
        );
    }

    fn test_commit_live_buffer_segment(
        volume_id: &str,
        camera: &str,
        hour_key: &str,
        segment_id: &str,
        unix_ms: i64,
    ) {
        test_commit_live_buffer_segment_with_payload_ref(
            volume_id,
            camera,
            hour_key,
            segment_id,
            unix_ms,
            &format!("payload-{segment_id}"),
        );
    }

    fn test_commit_live_buffer_segment_with_payload_ref(
        volume_id: &str,
        camera: &str,
        hour_key: &str,
        segment_id: &str,
        unix_ms: i64,
        payload_ref: &str,
    ) {
        segment_committed(
            volume_id.to_string(),
            camera.to_string(),
            hour_key.to_string(),
            "/tmp/test-live-buffer".to_string(),
            String::new(),
            String::new(),
            format!("/tmp/test-live-buffer/{camera}/{hour_key}"),
            String::new(),
            segment_id.to_string(),
            format!("/tmp/test-live-buffer/{camera}/{hour_key}/{segment_id}"),
            unix_ms,
            4_000,
            123,
            true,
            false,
            "archive_fmp4".to_string(),
            -1,
            -1,
            -1,
            -1,
            -1,
            1,
            String::new(),
            "live_buffer".to_string(),
            0,
            None,
            TTL_INFINITY_MS,
            TTL_INFINITY_MS,
            0,
            -1,
            -1,
            0,
            Vec::new(),
            false,
            payload_ref.to_string(),
            123,
        );
    }

    #[test]
    fn hidx_materializer_selects_oldest_dirty_hours_first() {
        // Serialized: these ancient-updated_ms dirty hours would otherwise be picked up by a
        // concurrently running hidx_materialize_pending from another test.
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let newest = HourKey {
            volume_id: volume_id.clone(),
            camera: "cam-b".to_string(),
            hour_key: "2026/06/29/12".to_string(),
        };
        let oldest = HourKey {
            volume_id: volume_id.clone(),
            camera: "cam-a".to_string(),
            hour_key: "2026/06/29/10".to_string(),
        };
        let middle = HourKey {
            volume_id: volume_id.clone(),
            camera: "cam-a".to_string(),
            hour_key: "2026/06/29/11".to_string(),
        };

        test_insert_hidx_hour(
            &newest,
            test_dirty_hidx_hour(&newest.volume_id, &newest.camera, &newest.hour_key, 3_000),
        );
        test_insert_hidx_hour(
            &oldest,
            test_dirty_hidx_hour(&oldest.volume_id, &oldest.camera, &oldest.hour_key, 1_000),
        );
        test_insert_hidx_hour(
            &middle,
            test_dirty_hidx_hour(&middle.volume_id, &middle.camera, &middle.hour_key, 2_000),
        );
        enqueue_hidx_materialization_for_key(&oldest);
        enqueue_hidx_materialization_for_key(&middle);
        enqueue_hidx_materialization_for_key(&newest);

        // The queue is global and concurrent tests enqueue without the test lock: keep
        // only THIS test's keys before asserting the order.
        let ours: Vec<_> = hidx_dirty_hour_keys_by_oldest_dirty(usize::MAX)
            .into_iter()
            .filter(|key| *key == oldest || *key == middle || *key == newest)
            .collect();
        assert_eq!(ours, vec![oldest.clone(), middle.clone(), newest.clone()]);
        remove_hidx_actual_and_mirror(&oldest);
        remove_hidx_actual_and_mirror(&middle);
        remove_hidx_actual_and_mirror(&newest);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn hidx_materialization_queue_skips_stale_event_for_same_key() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();

        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/29/10".to_string(),
        };
        test_insert_hidx_hour(
            &key,
            test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000),
        );
        let entry = HIDX_STATE.entry(&key).expect("hidx entry");
        enqueue_hidx_materialization_entry(&key, &entry, 999);
        enqueue_hidx_materialization_entry(&key, &entry, 1_000);

        let ours: Vec<_> = hidx_dirty_hour_keys_from_queue(usize::MAX)
            .into_iter()
            .filter(|candidate| *candidate == key)
            .collect();
        assert_eq!(ours, vec![key.clone()]);

        remove_hidx_actual_and_mirror(&key);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn dirty_unknown_baseline_hour_is_materialization_candidate() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();
        // With deferred baseline loading, the commit leaves durable hours with an Unknown
        // baseline and no disk mirror. The materializer must still select them (so it can
        // cold-load the baseline and sync), otherwise a committed segment would never reach
        // disk. Before the change this hour would have been filtered out.
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: "cam".to_string(),
            hour_key: "2026/06/29/10".to_string(),
        };
        let mut hour = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        hour.disk_baseline = DiskBaselineState::Unknown;
        assert!(hour.disk_mirror.is_none());
        test_insert_hidx_hour(&key, hour);
        enqueue_hidx_materialization_for_key(&key);

        let ours: Vec<_> = hidx_dirty_hour_keys_by_oldest_dirty(usize::MAX)
            .into_iter()
            .filter(|candidate| *candidate == key)
            .collect();
        assert_eq!(
            ours,
            vec![key.clone()],
            "unknown-baseline dirty hour must be a materialization candidate once enqueued"
        );
        remove_hidx_actual_and_mirror(&key);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn dirty_unknown_baseline_camera_is_materialization_candidate() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();

        // CIDX mirror of the HIDX case: with deferred baseline loading the commit leaves dirty
        // cameras Unknown with no disk mirror. The materializer must still select them so it can
        // cold-load the baseline and sync; otherwise committed summaries would never reach disk.
        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("unknown-baseline-camera-{suffix}"),
        };
        let hour_key = "2026/06/29/10".to_string();
        test_insert_cidx_camera(
            &key,
            ActualCameraState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                volume_root: "/tmp/test-volume".to_string(),
                writer_id: "test".to_string(),
                cidx_path: "/tmp/test-volume/cam/.camera_index.test.cidx".to_string(),
                hours: Arc::new(HashMap::from([(
                    hour_key.clone(),
                    test_cidx_summary(&hour_key, 1, 1, 100),
                )])),
                retention_hour_keys: BTreeSet::new(),
                deleted_hours: HashSet::new(),
                generation: 1,
                dirty_cidx: true,
                updated_while_materializing: true,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 0,
                disk_header: None,
                disk_synced: false,
                disk_baseline: DiskBaselineState::Unknown,
                last_materialized_at_ms: 0,
                updated_ms: 1_000,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: None,
            },
        );
        assert!(test_cidx_camera(&key).unwrap().disk_mirror.is_none());
        enqueue_cidx_materialization_for_key(&key);

        let selected = cidx_materializable_camera_keys_by_oldest_dirty(usize::MAX);
        assert_eq!(
            selected,
            vec![key.clone()],
            "unknown-baseline dirty camera must be a materialization candidate once enqueued"
        );
        remove_cidx_actual_and_mirror(&key);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn repair_file_fmp4_metadata_reads_byte_ranges() {
        let suffix = next_generation();
        let path = std::env::temp_dir().join(format!("actual-index-repair-fmp4-{suffix}.fmp4"));
        let base_decode_time = 123_456_789_u64;
        let mut body = Vec::new();
        body.extend(test_mp4_box(b"ftyp", &[0, 0, 0, 0]));
        body.extend(test_mp4_box(b"moov", &[1, 2, 3, 4, 5, 6, 7, 8]));
        let moov_end = body.len() as u64;

        let mut tfdt = vec![1, 0, 0, 0];
        tfdt.extend_from_slice(&base_decode_time.to_be_bytes());
        let traf = test_mp4_box(b"traf", &test_mp4_box(b"tfdt", &tfdt));
        body.extend(test_mp4_box(b"moof", &traf));
        body.extend(test_mp4_box(b"mdat", &[9, 10, 11, 12]));
        std::fs::write(&path, &body).unwrap();

        let metadata = read_repair_fmp4_metadata(&path, body.len() as u64).unwrap();
        let _ = std::fs::remove_file(path);

        assert_eq!(metadata.init_byterange.offset, 0);
        assert_eq!(metadata.init_byterange.length, moov_end as u32);
        assert_eq!(metadata.segment_byterange.offset, moov_end);
        assert_eq!(
            metadata.segment_byterange.length,
            (body.len() as u64 - moov_end) as u32
        );
        assert_eq!(metadata.base_decode_time, Some(base_decode_time));
        assert_eq!(metadata.fragment_count, Some(1));
        assert_eq!(metadata.init_signature.as_deref().map(str::len), Some(64));
    }

    #[test]
    fn hidx_file_loader_reads_native_writer_segment_payload_layout() {
        let suffix = next_generation();
        let path = std::env::temp_dir().join(format!("actual-index-hidx-loader-{suffix}.hidx"));
        let camera = "cam1";
        let hour_key = "2026/06/25/12";
        let filename = "1782390000000.fmp4";
        let unix_ms = 1_782_390_000_000_i64;
        let duration_us = 4_000_000_i64;
        let bytes = 1_234_567_u64;
        let init_signature = "init-signature";

        let metadata_frame = test_hidx_metadata_frame(1, camera, hour_key, unix_ms / 1_000);
        let segment_frame = test_hidx_segment_frame(
            2,
            filename,
            unix_ms,
            duration_us,
            bytes,
            init_signature,
            HIDX_FLAG_DURATION_FROM_WALL_CLOCK,
        );
        let committed_offset = HIDX_RECORDS_OFFSET + metadata_frame.len() + segment_frame.len();
        let mut coverage_bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
        hidx_set_coverage_bit(&mut coverage_bitmap, 60);

        let header = HidxHeader {
            slot: 0,
            generation: 42,
            committed_offset: committed_offset as u64,
            record_count: 2,
            live_count: 1,
            deleted_through_seq: 0,
            created_at_unix: unix_ms / 1_000,
            updated_at_unix: unix_ms / 1_000,
            from_unix_ms: Some(unix_ms),
            to_unix_ms: Some(unix_ms),
            latest_segment_unix_ms: Some(unix_ms),
            bytes_total: bytes,
            flags: 0,
            layout: 1,
            coverage_bitmap,
        };

        let mut body = encode_hidx_superblock(&header).unwrap();
        body.resize(HIDX_RECORDS_OFFSET, 0);
        body.extend_from_slice(&metadata_frame);
        body.extend_from_slice(&segment_frame);
        std::fs::write(&path, body).unwrap();

        let loaded = load_hidx_hour_from_file("test-volume", path.to_str().unwrap())
            .unwrap()
            .unwrap();

        assert_eq!(loaded.metadata.camera, camera);
        assert_eq!(loaded.metadata.hour_key, hour_key);
        assert_eq!(loaded.segments.len(), 1);
        assert_eq!(loaded.segments[0].seq, 2);
        assert_eq!(loaded.segments[0].filename, filename);
        assert_eq!(loaded.segments[0].unix_ms, unix_ms);
        assert!(loaded.segments[0].has_duration);
        assert_eq!(loaded.segments[0].duration_ms, 4_000);
        assert!(loaded.segments[0].duration_exact);
        assert!(loaded.segments[0].duration_from_wall_clock);
        assert_eq!(loaded.segments[0].bytes, bytes);
        assert_eq!(loaded.segments[0].layout, HIDX_LAYOUT_ARCHIVE_FMP4);
        assert_eq!(
            loaded.segments[0]
                .init_byterange
                .as_ref()
                .map(|range| (range.offset, range.length)),
            Some((0, 128))
        );
        assert_eq!(
            loaded.segments[0]
                .segment_byterange
                .as_ref()
                .map(|range| (range.offset, range.length)),
            Some((128, 4_096))
        );
        assert_eq!(loaded.segments[0].base_decode_time, Some(90_000));
        assert_eq!(loaded.segments[0].fragment_count, Some(3));
        assert_eq!(
            loaded.segments[0].init_signature.as_deref(),
            Some(init_signature)
        );

        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn hidx_prefix_trim_uses_mirror_header_without_reading_disk_header() {
        let suffix = next_generation();
        let path =
            std::env::temp_dir().join(format!("actual-index-hidx-prefix-trim-{suffix}.hidx"));
        std::fs::write(&path, Vec::<u8>::new()).unwrap();

        let hour_key = "2026/06/25/12";
        let mut coverage_bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
        hidx_set_coverage_bit(&mut coverage_bitmap, 60);
        let previous = HidxHeader {
            slot: 0,
            generation: 42,
            committed_offset: HIDX_RECORDS_OFFSET as u64 + 256,
            record_count: 4,
            live_count: 3,
            deleted_through_seq: 0,
            created_at_unix: 1_782_390_000,
            updated_at_unix: 1_782_390_000,
            from_unix_ms: Some(1_782_390_000_000),
            to_unix_ms: Some(1_782_390_008_000),
            latest_segment_unix_ms: Some(1_782_390_008_000),
            bytes_total: 3_000,
            flags: 0,
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            coverage_bitmap,
        };
        let job = HidxMaterializeJob {
            key: HourKey {
                volume_id: "test-volume".to_string(),
                camera: "cam1".to_string(),
                hour_key: hour_key.to_string(),
            },
            take_token_ms: 0,
            volume_id: "test-volume".to_string(),
            volume_root: std::env::temp_dir().to_string_lossy().to_string(),
            camera: "cam1".to_string(),
            hour_key: hour_key.to_string(),
            hour_path: path
                .parent()
                .map(|parent| parent.to_string_lossy().to_string())
                .unwrap_or_default(),
            hidx_path: path.to_string_lossy().to_string(),
            generation: 43,
            disk_header: previous,
            deleted_count: 1,
            live_count: 2,
            bytes_total: 2_000,
            from_unix_ms: Some(1_782_390_004_000),
            to_unix_ms: Some(1_782_390_008_000),
            latest_segment_unix_ms: Some(1_782_390_008_000),
            coverage_bitmap,
            deleted_segment_ids: vec!["seg-1".to_string()],
            disk_segments: vec![
                HidxDiskMirrorSegment {
                    segment_id: "seg-2".to_string(),
                    path: "seg-2.m4s".to_string(),
                    unix_ms: 1_782_390_004_000,
                    duration_ms: 4_000,
                    bytes: 1_000,
                    hidx_seq: 3,
                },
                HidxDiskMirrorSegment {
                    segment_id: "seg-3".to_string(),
                    path: "seg-3.m4s".to_string(),
                    unix_ms: 1_782_390_008_000,
                    duration_ms: 4_000,
                    bytes: 1_000,
                    hidx_seq: 4,
                },
            ],
            is_head: false,
            expires_at_ms: TTL_INFINITY_MS,
        };

        let updated = materialize_hidx_prefix_trim(&job, TTL_INFINITY_MS).unwrap();
        assert_eq!(updated.header.deleted_through_seq, 2);
        assert_eq!(updated.header.live_count, 2);
        assert_eq!(updated.header.slot, 1);
        assert_eq!(updated.written_mirror.header.deleted_through_seq, 2);

        let body = std::fs::read(&path).unwrap();
        let decoded =
            decode_hidx_superblock(&body[HIDX_SUPERBLOCK_SIZE..HIDX_SUPERBLOCK_SIZE * 2]).unwrap();
        assert_eq!(decoded.generation, updated.header.generation);
        assert_eq!(decoded.deleted_through_seq, 2);

        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn hidx_materialize_existing_dirty_hour_requires_disk_header() {
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/12".to_string(),
        };
        let mut segments = HashMap::new();
        segments.insert(
            "first.fmp4".to_string(),
            SegmentRecord {
                segment_id: "first.fmp4".to_string(),
                path: "/tmp/test/first.fmp4".to_string(),
                unix_ms: 1_782_475_200_000,
                has_duration: true,
                duration_ms: 4_000,
                duration_exact: true,
                duration_from_wall_clock: false,
                bytes: 100,
                layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                init_byterange: None,
                segment_byterange: None,
                base_decode_time: None,
                fragment_count: None,
                init_signature: None,
                durable_indexed: true,
                payload_ref: None,
                payload_bytes: 0,
                hidx_seq: 2,
                status: SegmentStatus::Deleted,
                delete_task_id: None,
                updated_ms: 0,
            },
        );
        segments.insert(
            "second.fmp4".to_string(),
            SegmentRecord {
                segment_id: "second.fmp4".to_string(),
                path: "/tmp/test/second.fmp4".to_string(),
                unix_ms: 1_782_475_204_000,
                has_duration: true,
                duration_ms: 4_000,
                duration_exact: true,
                duration_from_wall_clock: false,
                bytes: 100,
                layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                init_byterange: None,
                segment_byterange: None,
                base_decode_time: None,
                fragment_count: None,
                init_signature: None,
                durable_indexed: true,
                payload_ref: None,
                payload_bytes: 0,
                hidx_seq: 3,
                status: SegmentStatus::Present,
                delete_task_id: None,
                updated_ms: 0,
            },
        );
        let hour = ActualHourState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: key.hour_key.clone(),
            volume_root: "/tmp/test".to_string(),
            hour_path: "/tmp/test/cam/2026/06/26/12".to_string(),
            hidx_path: "/tmp/test/cam/2026/06/26/12/.hour_index.hidx".to_string(),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(segments),
            generation: 43,
            dirty_hidx: true,
            disk_generation: 42,
            disk_header: None,
            disk_synced: false,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        match hidx_materialize_job(&key, &hour, None) {
            Err(reason) => assert_eq!(reason, "hidx_materialize_missing_mirror"),
            Ok(_) => panic!("expected missing mirror error"),
        }
    }

    #[test]
    fn hidx_materialize_job_falls_back_to_full_rewrite_when_prefix_trim_mismatches_header() {
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/12".to_string(),
        };

        let mut deleted = test_present_segment("first.fmp4", 1_782_475_200_000, 4_000, 100, true);
        deleted.status = SegmentStatus::Deleted;
        deleted.hidx_seq = 2;
        let mut present = test_present_segment("second.fmp4", 1_782_475_204_000, 4_000, 100, true);
        present.hidx_seq = 3;

        let mut header = test_hidx_header(42);
        header.record_count = 3;
        header.live_count = 3;
        header.committed_offset = HIDX_RECORDS_OFFSET as u64 + 256;

        let hour = ActualHourState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: key.hour_key.clone(),
            volume_root: "/tmp/test".to_string(),
            hour_path: "/tmp/test/cam/2026/06/26/12".to_string(),
            hidx_path: "/tmp/test/cam/2026/06/26/12/.hour_index.hidx".to_string(),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::from([
                (deleted.segment_id.clone(), deleted),
                (present.segment_id.clone(), present),
            ])),
            generation: 43,
            dirty_hidx: true,
            disk_generation: 42,
            disk_header: Some(header),
            disk_synced: false,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        match hidx_materialize_job(&key, &hour, None).unwrap().unwrap() {
            HidxMaterializePlan::FullRewrite(job) => {
                assert_eq!(job.segments.len(), 1);
                assert_eq!(job.segments[0].segment_id, "second.fmp4");
                assert_eq!(job.segments[0].seq, 2);
                assert_eq!(job.bytes_total, 100);
            }
            _other => panic!("expected full rewrite materialization plan"),
        }
    }

    #[test]
    fn hidx_materializer_processes_dirty_hour_with_same_generation_as_disk() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let test_updated_ms = i64::MIN / 2;
        let volume_root_path =
            std::env::temp_dir().join(format!("actual-index-hidx-dirty-same-gen-{suffix}"));
        let camera = format!("test-camera-{suffix}");
        let hour_key = "2026/06/26/13".to_string();
        let hour_path = volume_root_path
            .join("segments")
            .join(&camera)
            .join(&hour_key);
        std::fs::create_dir_all(&hour_path).unwrap();
        let hidx_path = hour_path.join(".hour_index.test.hidx");
        std::fs::write(&hidx_path, Vec::<u8>::new()).unwrap();

        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };
        let camera_key = camera_key_for_hour(&key);
        let cidx_updated_ms = 7_777;
        let mut cidx_header = crate::cidx_empty_header();
        cidx_header.generation = 7;
        let mut cidx_summary = test_cidx_summary(&hour_key, 7, 9, 900);
        cidx_summary.hidx_status = HidxMaterializationStatus::Pending;
        let mut header = test_hidx_header(42);
        header.committed_offset = HIDX_RECORDS_OFFSET as u64 + 256;
        header.record_count = 3;
        header.live_count = 2;
        header.from_unix_ms = Some(1_782_478_800_000);
        header.to_unix_ms = Some(1_782_478_804_000);
        header.latest_segment_unix_ms = Some(1_782_478_804_000);
        header.bytes_total = 200;

        let first_segment_id = "first.fmp4".to_string();
        let second_segment_id = "second.fmp4".to_string();
        let segments = HashMap::from([
            (
                first_segment_id.clone(),
                SegmentRecord {
                    segment_id: first_segment_id.clone(),
                    path: hour_path
                        .join(&first_segment_id)
                        .to_string_lossy()
                        .to_string(),
                    unix_ms: 1_782_478_800_000,
                    has_duration: true,
                    duration_ms: 4_000,
                    duration_exact: true,
                    duration_from_wall_clock: false,
                    bytes: 100,
                    layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                    init_byterange: None,
                    segment_byterange: None,
                    base_decode_time: None,
                    fragment_count: None,
                    init_signature: None,
                    durable_indexed: true,
                    payload_ref: None,
                    payload_bytes: 0,
                    hidx_seq: 2,
                    status: SegmentStatus::Deleted,
                    delete_task_id: None,
                    updated_ms: 0,
                },
            ),
            (
                second_segment_id.clone(),
                SegmentRecord {
                    segment_id: second_segment_id.clone(),
                    path: hour_path
                        .join(&second_segment_id)
                        .to_string_lossy()
                        .to_string(),
                    unix_ms: 1_782_478_804_000,
                    has_duration: true,
                    duration_ms: 4_000,
                    duration_exact: true,
                    duration_from_wall_clock: false,
                    bytes: 100,
                    layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                    init_byterange: None,
                    segment_byterange: None,
                    base_decode_time: None,
                    fragment_count: None,
                    init_signature: None,
                    durable_indexed: true,
                    payload_ref: None,
                    payload_bytes: 0,
                    hidx_seq: 3,
                    status: SegmentStatus::Present,
                    delete_task_id: None,
                    updated_ms: 0,
                },
            ),
        ]);

        {
            let mut hour = ActualHourState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                hour_key: key.hour_key.clone(),
                volume_root: volume_root_path.to_string_lossy().to_string(),
                hour_path: hour_path.to_string_lossy().to_string(),
                hidx_path: hidx_path.to_string_lossy().to_string(),
                layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                segments: Arc::new(segments),
                generation: 42,
                dirty_hidx: true,
                disk_generation: 42,
                disk_header: Some(header),
                disk_synced: false,
                hidx_syncing: false,
                hidx_syncing_since_ms: 0,
                hidx_disk_contested: false,
                hidx_updated_while_sync: false,
                disk_baseline: DiskBaselineState::Present,
                last_materialized_at_ms: 0,
                loaded_from: "test".to_string(),
                expires_at_ms: TTL_INFINITY_MS,
                is_head: false,
                deleted: false,
                updated_ms: test_updated_ms,
                evicted: false,
                disk_mirror: None,
                summary_cache: None,
            };
            let mirror = hidx_disk_mirror_from_hour(&hour, test_updated_ms, TTL_INFINITY_MS)
                .expect("hidx disk mirror baseline");
            hour.disk_mirror = Some(mirror);
            test_insert_hidx_hour(&key, hour);
            // Queue-based candidate selection (179bd5a1) sees only enqueued events; a
            // direct map insert alone is invisible to the materializer.
            enqueue_hidx_materialization_for_key(&key);
            enqueue_hidx_materialization_for_key(&key);
            test_insert_cidx_camera(
                &camera_key,
                ActualCameraState {
                    volume_id: camera_key.volume_id.clone(),
                    camera: camera_key.camera.clone(),
                    volume_root: volume_root_path.to_string_lossy().to_string(),
                    writer_id: "test".to_string(),
                    cidx_path: volume_root_path
                        .join("segments")
                        .join(&camera)
                        .join(".camera_index.test.cidx")
                        .to_string_lossy()
                        .to_string(),
                    hours: Arc::new(HashMap::from([(hour_key.clone(), cidx_summary.clone())])),
                    retention_hour_keys: BTreeSet::from([hour_key.clone()]),
                    deleted_hours: HashSet::new(),
                    generation: 7,
                    dirty_cidx: true,
                    updated_while_materializing: true,
                    materializing: false,
                    materializing_since_ms: 0,
                    cidx_disk_contested: false,
                    evicted: false,
                    disk_generation: 7,
                    disk_header: Some(cidx_header.clone()),
                    disk_synced: false,
                    disk_baseline: DiskBaselineState::Present,
                    last_materialized_at_ms: 0,
                    updated_ms: cidx_updated_ms,
                    expires_at_ms: TTL_INFINITY_MS,
                    disk_mirror: Some(CidxDiskMirrorState {
                        volume_id: camera_key.volume_id.clone(),
                        camera: camera_key.camera.clone(),
                        generation: 7,
                        header: cidx_header,
                        hours: Arc::new(HashMap::from([(hour_key.clone(), cidx_summary)])),
                        bytes: 900,
                        materialized_at_ms: 0,
                        expires_at_ms: TTL_INFINITY_MS,
                    }),
                },
            );
        }

        let result = hidx_materialize_pending(1, TTL_INFINITY_MS, TTL_INFINITY_MS);
        assert_eq!(result.written, 1);
        assert_eq!(result.failed, 0);
        assert_eq!(result.job_types.append_attempted, 0);
        assert_eq!(result.job_types.prefix_trim_attempted, 1);
        assert_eq!(result.job_types.prefix_trim_written, 1);
        assert_eq!(result.job_types.full_rewrite_attempted, 0);

        let hour = test_hidx_hour(&key).unwrap();
        assert!(!hour.dirty_hidx);
        assert!(hour.disk_synced);
        assert!(!hour.segments.contains_key(&first_segment_id));
        assert!(hour.disk_mirror.is_none());
        let camera_state = test_cidx_camera(&camera_key).expect("cidx actual");
        assert_eq!(camera_state.generation, 7);
        assert_eq!(camera_state.updated_ms, cidx_updated_ms);
        let summary = camera_state.hours.get(&hour_key).expect("cidx summary");
        assert_eq!(summary.count, 9);
        assert_eq!(summary.bytes, 900);
        assert!(matches!(
            summary.hidx_status,
            HidxMaterializationStatus::Pending
        ));
        let mirror = camera_state.disk_mirror.as_ref().expect("cidx disk mirror");
        assert_eq!(mirror.generation, 7);
        assert_eq!(mirror.bytes, 900);
        remove_hidx_actual_and_mirror(&key);
        remove_cidx_actual_and_mirror(&camera_key);

        let _ = std::fs::remove_dir_all(volume_root_path);
    }

    #[test]
    fn prune_state_removes_expired_tail_hours_and_honors_pins() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let volume = format!("test-volume-{suffix}");
        let camera = format!("tail-prune-camera-{suffix}");
        let now = now_ms();

        let make_key = |hour: &str| HourKey {
            volume_id: volume.clone(),
            camera: camera.clone(),
            hour_key: hour.to_string(),
        };
        let make_hour = |hour: &str, expires: i64| {
            let mut state = test_dirty_hidx_hour(&volume, &camera, hour, 1_000);
            state.dirty_hidx = false;
            state.disk_synced = true;
            state.disk_baseline = DiskBaselineState::Present;
            state.is_head = false;
            state.disk_mirror = None;
            state.expires_at_ms = expires;
            state
        };

        // Expired synced tail hour: the formerly-immortal class.
        test_insert_hidx_hour(&make_key("2026/07/01/10"), make_hour("2026/07/01/10", now - 1));
        // Unexpired tail hour survives.
        test_insert_hidx_hour(
            &make_key("2026/07/01/11"),
            make_hour("2026/07/01/11", now + 3_600_000),
        );
        // Pinned (expires 0) tail hour survives the TTL arm.
        test_insert_hidx_hour(&make_key("2026/07/01/12"), make_hour("2026/07/01/12", 0));
        // Expired but recently taken: the rescue hold keeps it.
        let mut recently_taken = make_hour("2026/07/01/13", now - 1);
        recently_taken.hidx_syncing_since_ms = now;
        test_insert_hidx_hour(&make_key("2026/07/01/13"), recently_taken);

        prune_state(now);

        assert!(test_hidx_hour(&make_key("2026/07/01/10")).is_none());
        assert!(test_hidx_hour(&make_key("2026/07/01/11")).is_some());
        assert!(test_hidx_hour(&make_key("2026/07/01/12")).is_some());
        assert!(test_hidx_hour(&make_key("2026/07/01/13")).is_some());

        for hour in ["2026/07/01/11", "2026/07/01/12", "2026/07/01/13"] {
            remove_hidx_actual_and_mirror(&make_key(hour));
        }
    }

    #[test]
    fn hidx_cache_evict_candidate_ranks_pinned_tail_hours_under_pressure() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let volume = format!("test-volume-{suffix}");
        let camera = format!("tail-evict-camera-{suffix}");
        let now = now_ms();

        let key = HourKey {
            volume_id: volume.clone(),
            camera: camera.clone(),
            hour_key: "2026/07/02/09".to_string(),
        };
        let mut hour = test_dirty_hidx_hour(&volume, &camera, &key.hour_key, 1_000);
        hour.dirty_hidx = false;
        hour.disk_synced = true;
        hour.disk_baseline = DiskBaselineState::Present;
        hour.is_head = false;
        hour.disk_mirror = None;
        hour.expires_at_ms = 0;
        // Global-minimum rank so leftovers from other tests cannot outrank
        // this entry in the shared map.
        hour.updated_ms = i64::MIN + 1;
        test_insert_hidx_hour(&key, hour.clone());

        // Under limit pressure the pinned tail hour must be a candidate (it
        // used to be invisible to the ranking, wedging enforcement forever).
        let mut candidates = hidx_cache_evict_candidates(now, HIDX_CACHE_EVICT_BATCH_LIMIT);
        assert_eq!(candidates.pop().as_ref(), Some(&key));

        // A live-buffer hour (Present but non-durable segments, no .hidx on
        // disk ever) is the sole index of its footage: never a candidate.
        let mut live_hour = hour;
        Arc::make_mut(&mut live_hour.segments).insert(
            "live-seg".to_string(),
            test_present_segment("live-seg", 1_000, 1_000, 10, false),
        );
        test_insert_hidx_hour(&key, live_hour);
        assert!(!hidx_cache_evict_candidates(now, HIDX_CACHE_EVICT_BATCH_LIMIT)
            .contains(&key));

        remove_hidx_actual_and_mirror(&key);
    }

    #[test]
    fn hidx_ack_token_mismatch_is_stale_and_contests_disk() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/14".to_string(),
        };
        let written_header = test_hidx_header(100);
        let written_mirror = HidxDiskMirrorState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: key.hour_key.clone(),
            hour_path: "/tmp/test/cam/2026/06/26/14".to_string(),
            hidx_path: "/tmp/test/cam/2026/06/26/14/.hour_index.hidx".to_string(),
            generation: written_header.generation,
            header: written_header.clone(),
            segments: Arc::new(HashMap::new()),
            bytes: 0,
            loaded_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
        };

        // The hour is owned by a NEWER pass (take stamp 5_000); a stale pass
        // acks with its old token 4_000: flags must stay, the disk becomes
        // contested and the header must NOT be installed.
        let mut hour = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        hour.disk_baseline = DiskBaselineState::Present;
        hour.disk_header = Some(test_hidx_header(99));
        hour.disk_generation = 99;
        hour.hidx_syncing = true;
        hour.hidx_syncing_since_ms = 5_000;
        hour.hidx_updated_while_sync = false;
        test_insert_hidx_hour(&key, hour.clone());

        mark_hidx_materialized_detached(
            key.clone(),
            4_000,
            HidxMaterializedOutput {
                header: written_header.clone(),
                written_mirror: written_mirror.clone(),
            },
            |_hour, _updated_while_sync| {},
        );

        {
            let hour = test_hidx_hour(&key).unwrap();
            assert!(hour.hidx_syncing);
            assert_eq!(hour.hidx_syncing_since_ms, 5_000);
            assert!(hour.hidx_updated_while_sync);
            assert!(hour.hidx_disk_contested);
            assert_eq!(hour.disk_generation, 99);
            assert!(hour.dirty_hidx);
        }

        // The owner's ack then consumes the contest: it must not trust its
        // own write either — baseline poisoned, hour stays dirty.
        mark_hidx_materialized_detached(
            key.clone(),
            5_000,
            HidxMaterializedOutput {
                header: written_header.clone(),
                written_mirror: written_mirror.clone(),
            },
            |_hour, _updated_while_sync| {},
        );

        {
            let hour = test_hidx_hour(&key).unwrap();
            assert!(!hour.hidx_syncing);
            assert!(!hour.hidx_disk_contested);
            assert!(matches!(hour.disk_baseline, DiskBaselineState::Unknown));
            assert!(hour.disk_header.is_none());
            assert!(hour.disk_mirror.is_none());
            assert!(hour.dirty_hidx);
            assert!(!hour.disk_synced);
        }

        // A stale ack landing AFTER the rescuer already finished must poison
        // the baseline immediately (no one left to consume a contest flag).
        let mut finished = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 2_000);
        finished.dirty_hidx = false;
        finished.disk_synced = true;
        finished.disk_baseline = DiskBaselineState::Present;
        finished.disk_header = Some(test_hidx_header(101));
        finished.hidx_syncing = false;
        test_insert_hidx_hour(&key, finished);

        mark_hidx_materialized_detached(
            key.clone(),
            4_000,
            HidxMaterializedOutput {
                header: written_header,
                written_mirror,
            },
            |_hour, _updated_while_sync| {},
        );

        let hour = test_hidx_hour(&key).unwrap();
        assert!(matches!(hour.disk_baseline, DiskBaselineState::Unknown));
        assert!(hour.disk_header.is_none());
        assert!(hour.dirty_hidx);
        assert!(!hour.disk_synced);

        remove_hidx_actual_and_mirror(&key);
    }

    #[test]
    fn hidx_reclaim_job_ownership_refreshes_stamp_and_rejects_stale() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/15".to_string(),
        };
        let mut hour = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        hour.hidx_syncing = true;
        hour.hidx_syncing_since_ms = 5_000;
        test_insert_hidx_hour(&key, hour);

        assert!(hidx_reclaim_job_ownership(&key, 4_000).is_none());
        let refreshed = hidx_reclaim_job_ownership(&key, 5_000).expect("owner reclaims");
        assert!(refreshed >= 5_000);
        let hour = test_hidx_hour(&key).unwrap();
        assert_eq!(hour.hidx_syncing_since_ms, refreshed);

        // Once the pass is done (flag dropped), nothing can be reclaimed.
        HIDX_STATE.with_existing_entry_mut(&key, |hour| {
            hour.hidx_syncing = false;
        });
        assert!(hidx_reclaim_job_ownership(&key, refreshed).is_none());

        remove_hidx_actual_and_mirror(&key);
    }

    #[test]
    fn hidx_materialized_ack_uses_sync_flag_for_mirror_decision() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/14".to_string(),
        };
        let mut written_header = test_hidx_header(100);
        written_header.record_count = 2;
        written_header.live_count = 1;
        written_header.committed_offset = HIDX_RECORDS_OFFSET as u64 + 256;
        let written_mirror = HidxDiskMirrorState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: key.hour_key.clone(),
            hour_path: "/tmp/test/cam/2026/06/26/14".to_string(),
            hidx_path: "/tmp/test/cam/2026/06/26/14/.hour_index.hidx".to_string(),
            generation: written_header.generation,
            header: written_header.clone(),
            segments: Arc::new(HashMap::new()),
            bytes: 0,
            loaded_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
        };

        let mut hour = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        hour.disk_baseline = DiskBaselineState::Present;
        hour.disk_header = Some(test_hidx_header(99));
        hour.disk_generation = 99;
        hour.hidx_syncing = true;
        hour.hidx_updated_while_sync = false;

        {
            let mut inserted = hour.clone();
            inserted.disk_mirror = Some(written_mirror.clone());
            test_insert_hidx_hour(&key, inserted);
        }

        mark_hidx_materialized_detached(
            key.clone(),
            0,
            HidxMaterializedOutput {
                header: written_header.clone(),
                written_mirror: written_mirror.clone(),
            },
            |_hour, _updated_while_sync| {},
        );

        {
            let hour = test_hidx_hour(&key).unwrap();
            assert!(hour.disk_synced);
            assert!(!hour.dirty_hidx);
            assert!(!hour.hidx_syncing);
            assert!(!hour.hidx_updated_while_sync);
            assert_eq!(hour.updated_ms, 1_000);
            assert!(hour.disk_mirror.is_none());
        }

        let mut updated_while_sync_hour = hour.clone();
        updated_while_sync_hour.updated_ms = 2_000;
        updated_while_sync_hour.hidx_syncing = true;
        updated_while_sync_hour.hidx_updated_while_sync = true;
        updated_while_sync_hour.dirty_hidx = true;
        updated_while_sync_hour.disk_synced = false;
        test_insert_hidx_hour(&key, updated_while_sync_hour);

        mark_hidx_materialized_detached(
            key.clone(),
            0,
            HidxMaterializedOutput {
                header: written_header,
                written_mirror: written_mirror.clone(),
            },
            |_hour, _updated_while_sync| {},
        );

        let hour = test_hidx_hour(&key).unwrap();
        assert!(!hour.disk_synced);
        assert!(hour.dirty_hidx);
        assert!(!hour.hidx_syncing);
        assert!(!hour.hidx_updated_while_sync);
        assert_eq!(hour.updated_ms, 2_000);
        assert_eq!(
            hour.disk_mirror.as_ref().unwrap().generation,
            written_mirror.generation
        );
        remove_hidx_actual_and_mirror(&key);
    }

    #[test]
    fn cidx_materializable_delta_requires_disk_mirror_diff_not_hidx_status() {
        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
        };
        let hour_key = "2026/06/26/17".to_string();
        let disk_summary = test_cidx_summary(&hour_key, 42, 3, 6_000);
        let mut partial_summary = test_cidx_summary(&hour_key, 42, 1, 1_000);
        partial_summary.hidx_status = HidxMaterializationStatus::Pending;

        let mut camera_state = ActualCameraState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: "test".to_string(),
            cidx_path: "/tmp/test-volume/cam1/.camera_index.test.cidx".to_string(),
            hours: Arc::new(HashMap::from([(hour_key.clone(), partial_summary.clone())])),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 42,
            dirty_cidx: true,
            updated_while_materializing: true,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 42,
            disk_header: Some(crate::cidx_empty_header()),
            disk_synced: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            disk_mirror: None,
        };

        assert!(!camera_has_materializable_cidx_delta(&camera_state));

        camera_state.disk_generation = 41;
        assert!(!camera_has_materializable_cidx_delta(&camera_state));

        camera_state.disk_generation = 42;
        camera_state.disk_mirror = Some(CidxDiskMirrorState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            generation: 42,
            header: crate::cidx_empty_header(),
            hours: Arc::new(HashMap::from([(hour_key, disk_summary)])),
            bytes: 6_000,
            materialized_at_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
        });

        assert!(camera_has_materializable_cidx_delta(&camera_state));
    }

    #[test]
    fn cidx_materializer_selects_oldest_materializable_cameras_first() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();

        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let oldest_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: format!("oldest-camera-{suffix}"),
        };
        let middle_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: format!("middle-camera-{suffix}"),
        };
        let newest_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: format!("newest-camera-{suffix}"),
        };

        fn insert_dirty_camera(key: &CameraKey, updated_ms: i64) {
            let hour_key = "2026/06/26/17".to_string();
            let mut summary = test_cidx_summary(&hour_key, 43, 3, 6_000);
            summary.updated_ms = updated_ms;

            test_insert_cidx_camera(
                key,
                ActualCameraState {
                    volume_id: key.volume_id.clone(),
                    camera: key.camera.clone(),
                    volume_root: "/tmp/test-volume".to_string(),
                    writer_id: "test".to_string(),
                    cidx_path: format!("/tmp/test-volume/{}/.camera_index.test.cidx", key.camera),
                    hours: Arc::new(HashMap::from([(hour_key.clone(), summary)])),
                    retention_hour_keys: BTreeSet::new(),
                    deleted_hours: HashSet::new(),
                    generation: 43,
                    dirty_cidx: true,
                    updated_while_materializing: true,
                    materializing: false,
                    materializing_since_ms: 0,
                    cidx_disk_contested: false,
                    evicted: false,
                    disk_generation: 42,
                    disk_header: Some(crate::cidx_empty_header()),
                    disk_synced: false,
                    disk_baseline: DiskBaselineState::Present,
                    last_materialized_at_ms: 0,
                    updated_ms,
                    expires_at_ms: TTL_INFINITY_MS,
                    disk_mirror: Some(CidxDiskMirrorState {
                        volume_id: key.volume_id.clone(),
                        camera: key.camera.clone(),
                        generation: 42,
                        header: crate::cidx_empty_header(),
                        hours: Arc::new(HashMap::from([(
                            hour_key.clone(),
                            test_cidx_summary(&hour_key, 42, 1, 1_000),
                        )])),
                        bytes: 1_000,
                        materialized_at_ms: 0,
                        expires_at_ms: TTL_INFINITY_MS,
                    }),
                },
            );
        }

        insert_dirty_camera(&newest_key, 3_000);
        insert_dirty_camera(&oldest_key, 1_000);
        insert_dirty_camera(&middle_key, 2_000);
        enqueue_cidx_materialization_for_key(&oldest_key);
        enqueue_cidx_materialization_for_key(&middle_key);
        enqueue_cidx_materialization_for_key(&newest_key);

        // The queue is global and concurrent tests enqueue without the test lock: keep
        // only THIS test's keys before asserting the order.
        let ours: Vec<_> = cidx_materializable_camera_keys_by_oldest_dirty(usize::MAX)
            .into_iter()
            .filter(|key| *key == oldest_key || *key == middle_key || *key == newest_key)
            .collect();
        assert_eq!(
            ours,
            vec![oldest_key.clone(), middle_key.clone(), newest_key.clone()]
        );
        remove_cidx_actual_and_mirror(&oldest_key);
        remove_cidx_actual_and_mirror(&middle_key);
        remove_cidx_actual_and_mirror(&newest_key);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn cidx_materialization_queue_skips_stale_event_for_same_key() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();

        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
        };
        let hour_key = "2026/06/29/10".to_string();
        let actual_summary = test_cidx_summary(&hour_key, 2, 2, 2_000);
        let disk_summary = test_cidx_summary(&hour_key, 1, 1, 1_000);
        test_insert_cidx_camera(
            &key,
            ActualCameraState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                volume_root: "/tmp/test-volume".to_string(),
                writer_id: "test".to_string(),
                cidx_path: format!("/tmp/test-volume/{}/.camera_index.test.cidx", key.camera),
                hours: Arc::new(HashMap::from([(hour_key.clone(), actual_summary)])),
                retention_hour_keys: BTreeSet::from([hour_key.clone()]),
                deleted_hours: HashSet::new(),
                generation: 2,
                dirty_cidx: true,
                updated_while_materializing: true,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 1,
                disk_header: Some(crate::cidx_empty_header()),
                disk_synced: false,
                disk_baseline: DiskBaselineState::Present,
                last_materialized_at_ms: 0,
                updated_ms: 1_000,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: Some(CidxDiskMirrorState {
                    volume_id: key.volume_id.clone(),
                    camera: key.camera.clone(),
                    generation: 1,
                    header: crate::cidx_empty_header(),
                    hours: Arc::new(HashMap::from([(hour_key, disk_summary)])),
                    bytes: 1_000,
                    materialized_at_ms: 0,
                    expires_at_ms: TTL_INFINITY_MS,
                }),
            },
        );
        let entry = CIDX_STATE.entry(&key).expect("cidx entry");
        enqueue_cidx_materialization_entry(&key, &entry, 999);
        enqueue_cidx_materialization_entry(&key, &entry, 1_000);

        let ours: Vec<_> = cidx_materializable_camera_keys_from_queue(usize::MAX)
            .into_iter()
            .filter(|candidate| *candidate == key)
            .collect();
        assert_eq!(ours, vec![key.clone()]);

        remove_cidx_actual_and_mirror(&key);
        drain_materialization_queues_for_tests();
    }

    #[test]
    fn segment_commit_defers_hidx_seq_until_baseline_loaded() {
        // Serialized: a concurrently running hidx_materialize_pending (from another test)
        // may select this dirty Unknown-baseline hour, cold-load its (missing) baseline and
        // assign the seq this test asserts is still deferred.
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let camera = format!("test-camera-{suffix}");
        let hour_key = "2026/06/26/18".to_string();
        let hour_path = format!("/tmp/test-volume-{suffix}/{camera}/{hour_key}");
        let hidx_path = format!("{hour_path}/.hour_index.test.hidx");
        let segment_id = "1782496800000.fmp4".to_string();
        let segment_path = format!("{hour_path}/{segment_id}");
        let key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };
        let camera_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
        };

        segment_committed(
            volume_id.clone(),
            camera.clone(),
            hour_key.clone(),
            format!("/tmp/test-volume-{suffix}"),
            "test-writer".to_string(),
            format!("/tmp/test-volume-{suffix}/{camera}/.camera_index.test.cidx"),
            hour_path,
            hidx_path,
            segment_id.clone(),
            segment_path,
            1_782_496_800_000,
            4_000,
            123,
            true,
            false,
            "archive_fmp4".to_string(),
            -1,
            -1,
            -1,
            -1,
            -1,
            0,
            String::new(),
            "ingest".to_string(),
            9_999_999,
            Some(test_hidx_header(9_999_999)),
            TTL_INFINITY_MS,
            TTL_INFINITY_MS,
            1,
            1_782_496_800_000,
            1_782_496_804_000,
            123,
            vec![(1_782_496_800, 4)],
            true,
            String::new(),
            0,
        );

        // Deferred baseline: the commit records the segment into Actual WITHOUT reading the
        // on-disk index, so seq is still unassigned (0 = pending) and the baseline is Unknown.
        {
            let hour = test_hidx_hour(&key).unwrap();
            let segment = hour.segments.get(&segment_id).unwrap();
            assert_eq!(segment.hidx_seq, 0);
            assert!(hour.dirty_hidx);
            assert!(!hour.disk_synced);
            assert!(matches!(hour.disk_baseline, DiskBaselineState::Unknown));
        }

        // The materializer cold-loads the baseline off the hot path (this is the fs read the
        // commit used to do inline). The .hidx file does not exist here, so the hour resolves
        // to KnownMissing, the committed segment is preserved, and its seq is finally assigned
        // (starting at 2, i.e. after an empty disk baseline).
        ensure_hidx_disk_baseline_known(
            key.clone(),
            volume_id.clone(),
            camera.clone(),
            hour_key.clone(),
            format!("/tmp/test-volume-{suffix}"),
            format!("/tmp/test-volume-{suffix}/{camera}/{hour_key}"),
            format!("/tmp/test-volume-{suffix}/{camera}/{hour_key}/.hour_index.test.hidx"),
            TTL_INFINITY_MS,
            TTL_INFINITY_MS,
            TTL_INFINITY_MS,
            now_ms(),
        );

        let hour = test_hidx_hour(&key).unwrap();
        let segment = hour.segments.get(&segment_id).unwrap();
        assert_eq!(segment.hidx_seq, 2);
        assert!(hour.dirty_hidx);
        assert!(!hour.disk_synced);
        assert_eq!(hour.disk_generation, 0);
        assert!(matches!(
            hour.disk_baseline,
            DiskBaselineState::KnownMissing
        ));
        remove_hidx_actual_and_mirror(&key);
        remove_cidx_actual_and_mirror(&camera_key);
    }

    #[test]
    fn hidx_dirty_append_builds_append_plan() {
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
            hour_key: "2026/06/26/18".to_string(),
        };
        let mut header = test_hidx_header(42);
        header.record_count = 2;
        header.live_count = 1;
        header.deleted_through_seq = 0;
        header.committed_offset = HIDX_RECORDS_OFFSET as u64 + 128;

        let segment_a = SegmentRecord {
            segment_id: "1782496800000.fmp4".to_string(),
            path: "/tmp/test/1782496800000.fmp4".to_string(),
            unix_ms: 1_782_496_800_000,
            has_duration: true,
            duration_ms: 4_000,
            duration_exact: true,
            duration_from_wall_clock: false,
            bytes: 123,
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            init_byterange: None,
            segment_byterange: None,
            base_decode_time: None,
            fragment_count: None,
            init_signature: None,
            durable_indexed: true,
            payload_ref: None,
            payload_bytes: 0,
            hidx_seq: 2,
            status: SegmentStatus::Present,
            delete_task_id: None,
            updated_ms: 0,
        };
        let segment_b = SegmentRecord {
            segment_id: "1782496804000.fmp4".to_string(),
            path: "/tmp/test/1782496804000.fmp4".to_string(),
            unix_ms: 1_782_496_804_000,
            has_duration: true,
            duration_ms: 4_000,
            duration_exact: true,
            duration_from_wall_clock: false,
            bytes: 456,
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            init_byterange: None,
            segment_byterange: None,
            base_decode_time: None,
            fragment_count: None,
            init_signature: None,
            durable_indexed: true,
            payload_ref: None,
            payload_bytes: 0,
            hidx_seq: 3,
            status: SegmentStatus::Present,
            delete_task_id: None,
            updated_ms: 0,
        };
        let hour = ActualHourState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: key.hour_key.clone(),
            volume_root: "/tmp/test".to_string(),
            hour_path: "/tmp/test/cam/2026/06/26/18".to_string(),
            hidx_path: "/tmp/test/cam/2026/06/26/18/.hour_index.hidx".to_string(),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::from([
                (segment_a.segment_id.clone(), segment_a),
                (segment_b.segment_id.clone(), segment_b),
            ])),
            generation: 43,
            dirty_hidx: true,
            disk_generation: 42,
            disk_header: Some(header.clone()),
            disk_synced: false,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: true,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        match hidx_materialize_job(&key, &hour, None).unwrap().unwrap() {
            HidxMaterializePlan::Append(job) => {
                assert_eq!(job.disk_header.record_count, 2);
                assert_eq!(job.segments.len(), 1);
                assert_eq!(job.segments[0].seq, 3);
                assert_eq!(job.live_count, 2);
                assert_eq!(job.bytes_total, 579);
            }
            _other => panic!("expected append materialization plan"),
        }
    }

    #[test]
    fn synced_hidx_actual_creates_disk_mirror_only_on_delete_done() {
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let camera = format!("test-camera-{suffix}");
        let hour_key = "2026/06/26/18".to_string();
        let segment_id = "1782496800000.fmp4".to_string();
        let task_id = format!("task-{suffix}");
        let key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };
        let header = test_hidx_header(42);
        let hour = ActualHourState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            hour_path: "/tmp/test-volume/test-camera/2026/06/26/18".to_string(),
            hidx_path: "/tmp/test-volume/test-camera/2026/06/26/18/.hour_index.hidx".to_string(),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::from([(
                segment_id.clone(),
                SegmentRecord {
                    segment_id: segment_id.clone(),
                    path: "/tmp/test-volume/test-camera/2026/06/26/18/1782496800000.fmp4"
                        .to_string(),
                    unix_ms: 1_782_496_800_000,
                    has_duration: true,
                    duration_ms: 4_000,
                    duration_exact: true,
                    duration_from_wall_clock: false,
                    bytes: 123,
                    layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                    init_byterange: None,
                    segment_byterange: None,
                    base_decode_time: None,
                    fragment_count: None,
                    init_signature: None,
                    durable_indexed: true,
                    payload_ref: None,
                    payload_bytes: 0,
                    hidx_seq: 1,
                    status: SegmentStatus::Present,
                    delete_task_id: None,
                    updated_ms: 0,
                },
            )])),
            generation: 42,
            dirty_hidx: false,
            disk_generation: 42,
            disk_header: Some(header),
            disk_synced: true,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        test_insert_hidx_hour(&key, hour);

        assert_eq!(
            mark_delete_queued(
                volume_id.clone(),
                camera.clone(),
                hour_key.clone(),
                vec![segment_id.clone()],
                task_id.clone()
            ),
            1
        );

        {
            let hour = test_hidx_hour(&key).unwrap();
            assert!(hour.disk_synced);
            assert!(!hour.dirty_hidx);
            assert!(hour.disk_mirror.is_none());
        }

        assert_eq!(mark_delete_done(task_id), 1);

        {
            let hour = test_hidx_hour(&key).unwrap();
            assert!(!hour.disk_synced);
            assert!(hour.dirty_hidx);
            let mirror = hour.disk_mirror.as_ref().unwrap();
            assert_eq!(mirror.generation, 42);
            assert!(mirror.segments.contains_key(&segment_id));
        }

        remove_hidx_actual_and_mirror(&key);
    }

    #[test]
    fn synced_cidx_actual_creates_disk_mirror_only_on_mutation() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
        };
        let hour_key = "2026/06/26/19".to_string();
        let unchanged_hour_key = "2026/06/26/20".to_string();
        let mut header = crate::cidx_empty_header();
        header.generation = 42;
        let summary = test_cidx_summary(&hour_key, 42, 2, 2_000);
        let unchanged_summary = test_cidx_summary(&unchanged_hour_key, 42, 3, 3_000);
        test_insert_cidx_camera(
            &key,
            ActualCameraState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                volume_root: "/tmp/test-volume".to_string(),
                writer_id: "test".to_string(),
                cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
                hours: Arc::new(HashMap::from([
                    (hour_key.clone(), summary),
                    (unchanged_hour_key.clone(), unchanged_summary),
                ])),
                retention_hour_keys: BTreeSet::from([hour_key.clone(), unchanged_hour_key.clone()]),
                deleted_hours: HashSet::new(),
                generation: 42,
                dirty_cidx: false,
                updated_while_materializing: false,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 42,
                disk_header: Some(header),
                disk_synced: true,
                disk_baseline: DiskBaselineState::Present,
                last_materialized_at_ms: 0,
                updated_ms: 0,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: None,
            },
        );

        {
            let camera_state = test_cidx_camera(&key).unwrap();
            assert!(camera_state.disk_mirror.is_none());
            assert!(camera_state.disk_synced);
        }

        put_camera_summary(
            key.volume_id.clone(),
            key.camera.clone(),
            "/tmp/test-volume".to_string(),
            test_cidx_summary(&hour_key, 43, 1, 1_000),
            0,
            TTL_INFINITY_MS,
        );

        let camera_state = test_cidx_camera(&key).unwrap();
        assert!(camera_state.dirty_cidx);
        assert!(camera_state.updated_while_materializing);
        assert!(!camera_state.disk_synced);
        let mirror = camera_state.disk_mirror.as_ref().unwrap();
        assert_eq!(mirror.generation, 42);
        assert!(mirror.hours.contains_key(&hour_key));
        assert!(mirror.hours.contains_key(&unchanged_hour_key));
        assert_eq!(mirror.hours.len(), 2);
        remove_cidx_actual_and_mirror(&key);
    }

    #[test]
    fn camera_retention_index_tracks_present_sorted_hours() {
        let mut camera_state = ActualCameraState {
            volume_id: "test-volume".to_string(),
            camera: "test-camera".to_string(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: "test".to_string(),
            cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
            hours: Arc::new(HashMap::new()),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 0,
            disk_header: None,
            disk_synced: false,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            disk_mirror: None,
        };

        Arc::make_mut(&mut camera_state.hours).insert(
            "2026/06/26/03".to_string(),
            test_cidx_summary("2026/06/26/03", 1, 2, 2_000),
        );
        Arc::make_mut(&mut camera_state.hours).insert(
            "2026/06/26/01".to_string(),
            test_cidx_summary("2026/06/26/01", 1, 2, 2_000),
        );
        Arc::make_mut(&mut camera_state.hours).insert(
            "2026/06/26/02".to_string(),
            test_cidx_summary("2026/06/26/02", 1, 0, 0),
        );
        camera_state
            .deleted_hours
            .insert("2026/06/26/03".to_string());

        rebuild_camera_retention_index(&mut camera_state);
        assert_eq!(
            camera_state
                .retention_hour_keys
                .iter()
                .cloned()
                .collect::<Vec<_>>(),
            vec!["2026/06/26/01".to_string()]
        );

        camera_state.deleted_hours.remove("2026/06/26/03");
        update_camera_retention_index(&mut camera_state, "2026/06/26/03");

        assert_eq!(
            camera_state
                .retention_hour_keys
                .iter()
                .cloned()
                .collect::<Vec<_>>(),
            vec!["2026/06/26/01".to_string(), "2026/06/26/03".to_string()]
        );
    }

    #[test]
    fn retention_plan_candidate_hours_respects_scan_limit() {
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let camera = format!("test-camera-{suffix}");
        let camera_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
        };
        let mut camera_state = ActualCameraState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: "test".to_string(),
            cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
            hours: Arc::new(HashMap::new()),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 0,
            disk_header: None,
            disk_synced: false,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            disk_mirror: None,
        };

        for hour in 0..10 {
            let hour_key = format!("2026/06/26/{hour:02}");
            Arc::make_mut(&mut camera_state.hours)
                .insert(hour_key.clone(), test_cidx_summary(&hour_key, 1, 1, 1_000));
        }
        rebuild_camera_retention_index(&mut camera_state);

        test_insert_cidx_camera(&camera_key, camera_state);

        let cutoff_ms = hidx_hour_start_unix("2026/06/26/10")
            .unwrap()
            .saturating_mul(1_000)
            .saturating_add(30 * 60 * 1_000);
        let request = RetentionPlanRequestTerm {
            volume_id: volume_id.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            camera: camera.clone(),
            camera_path: "/tmp/test-volume/test-camera".to_string(),
            cidx_path: String::new(),
            hidx_filename: ".hour_index.hidx".to_string(),
            cutoff_ms,
            limit: 3,
            event_archive_enabled: false,
            event_archive_from_ms: 0,
            event_archive_max_duration_ms: -1,
            event_archive_max_bytes: -1,
            event_archive_padding_before_ms: 0,
            event_archive_padding_after_ms: 0,
            event_ranges: Vec::new(),
            active_paths: Vec::new(),
        };

        let candidates = retention_plan_candidate_hours(&request, 0, 3);
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.hour_key.clone())
                .collect::<Vec<_>>(),
            vec![
                "2026/06/26/00".to_string(),
                "2026/06/26/01".to_string(),
                "2026/06/26/02".to_string()
            ]
        );
        assert!(candidates
            .iter()
            .all(|candidate| candidate.fully_expired && candidate.dir_delete_allowed));

        remove_cidx_actual_and_mirror(&camera_key);
    }

    #[test]
    fn retention_plan_candidate_hours_repairs_stale_secondary_indexes() {
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let camera = format!("test-camera-{suffix}");
        let hour_key = "2026/06/26/04".to_string();
        let segment_id = "1782446410000.fmp4".to_string();
        let segment_unix_ms = hidx_hour_start_unix(&hour_key)
            .unwrap()
            .saturating_mul(1_000)
            .saturating_add(10_000);
        let camera_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
        };
        let hour_struct_key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };

        let camera_state = ActualCameraState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            writer_id: "test".to_string(),
            cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
            hours: Arc::new(HashMap::from([(
                hour_key.clone(),
                test_cidx_summary(&hour_key, 1, 1, 1_000),
            )])),
            retention_hour_keys: BTreeSet::new(),
            deleted_hours: HashSet::new(),
            generation: 0,
            dirty_cidx: false,
            updated_while_materializing: false,
            materializing: false,
            materializing_since_ms: 0,
            cidx_disk_contested: false,
            evicted: false,
            disk_generation: 0,
            disk_header: None,
            disk_synced: false,
            disk_baseline: DiskBaselineState::KnownMissing,
            last_materialized_at_ms: 0,
            updated_ms: 0,
            expires_at_ms: TTL_INFINITY_MS,
            disk_mirror: None,
        };
        let hour = ActualHourState {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            hour_path: format!("/tmp/test-volume/test-camera/{hour_key}"),
            hidx_path: format!("/tmp/test-volume/test-camera/{hour_key}/.hour_index.hidx"),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::from([(
                segment_id.clone(),
                SegmentRecord {
                    segment_id: segment_id.clone(),
                    path: format!("/tmp/test-volume/test-camera/{hour_key}/{segment_id}"),
                    unix_ms: segment_unix_ms,
                    has_duration: true,
                    duration_ms: 4_000,
                    duration_exact: true,
                    duration_from_wall_clock: false,
                    bytes: 1_000,
                    layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                    init_byterange: None,
                    segment_byterange: None,
                    base_decode_time: None,
                    fragment_count: None,
                    init_signature: None,
                    durable_indexed: true,
                    payload_ref: None,
                    payload_bytes: 0,
                    hidx_seq: 1,
                    status: SegmentStatus::Present,
                    delete_task_id: None,
                    updated_ms: 0,
                },
            )])),
            generation: 1,
            dirty_hidx: false,
            disk_generation: 1,
            disk_header: Some(test_hidx_header(1)),
            disk_synced: true,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        test_insert_cidx_camera(&camera_key, camera_state);
        {
            HIDX_STATE
                .hours
                .write()
                .unwrap()
                .insert(hour_struct_key.clone(), Arc::new(Mutex::new(hour)));
            // Deliberately leave the secondary index stale: the plan walk must repair it.
            HIDX_STATE
                .hours_by_camera
                .write()
                .unwrap()
                .remove(&camera_key);
        }

        let cutoff_ms = hidx_hour_start_unix("2026/06/26/05")
            .unwrap()
            .saturating_mul(1_000)
            .saturating_add(1_000);
        let request = RetentionPlanRequestTerm {
            volume_id: volume_id.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            camera: camera.clone(),
            camera_path: "/tmp/test-volume/test-camera".to_string(),
            cidx_path: String::new(),
            hidx_filename: ".hour_index.hidx".to_string(),
            cutoff_ms,
            limit: 10,
            event_archive_enabled: false,
            event_archive_from_ms: 0,
            event_archive_max_duration_ms: -1,
            event_archive_max_bytes: -1,
            event_archive_padding_before_ms: 0,
            event_archive_padding_after_ms: 0,
            event_ranges: Vec::new(),
            active_paths: Vec::new(),
        };

        let candidates = retention_plan_candidate_hours(&request, 0, 10);
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.hour_key.clone())
                .collect::<Vec<_>>(),
            vec![hour_key.clone()]
        );
        assert!(candidates[0].fully_expired);
        assert!(candidates[0].dir_delete_allowed);

        assert_eq!(
            test_cidx_camera(&camera_key)
                .unwrap()
                .retention_hour_keys
                .iter()
                .cloned()
                .collect::<Vec<_>>(),
            vec![hour_key.clone()]
        );
        assert_eq!(HIDX_STATE.camera_hour_keys(&camera_key), vec![hour_key]);
        remove_hidx_actual_and_mirror(&hour_struct_key);
        remove_cidx_actual_and_mirror(&camera_key);
    }

    #[test]
    fn whole_hour_delete_marks_hidx_absent_and_cidx_materializable() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let suffix = next_generation();
        let volume_id = format!("test-volume-{suffix}");
        let camera = format!("test-camera-{suffix}");
        let hour_key = "2026/06/26/12".to_string();
        let volume_root = format!("/tmp/{volume_id}");
        let hour_path = format!("{volume_root}/segments/{camera}/{hour_key}");
        let hidx_path = format!("{hour_path}/.hour_index.test.hidx");
        let segment_id = "1782475200000.fmp4".to_string();
        let segment_path = format!("{hour_path}/{segment_id}");
        let materialized_hidx_generation = next_generation();

        segment_committed(
            volume_id.clone(),
            camera.clone(),
            hour_key.clone(),
            volume_root,
            "test".to_string(),
            "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
            hour_path.clone(),
            hidx_path,
            segment_id,
            segment_path,
            1_782_475_200_000,
            60_000,
            1024,
            true,
            false,
            "archive_fmp4".to_string(),
            -1,
            -1,
            -1,
            -1,
            -1,
            0,
            String::new(),
            "test".to_string(),
            materialized_hidx_generation,
            None,
            60_000,
            60_000,
            0,
            0,
            0,
            0,
            Vec::new(),
            true,
            String::new(),
            0,
        );

        let camera_key = CameraKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
        };
        let hour_struct_key = HourKey {
            volume_id: volume_id.clone(),
            camera: camera.clone(),
            hour_key: hour_key.clone(),
        };

        {
            let entry = CIDX_STATE.entry(&camera_key).unwrap();
            let mut camera_state = entry.lock().unwrap();
            let mut header = crate::cidx_empty_header();
            header.generation = camera_state.generation;
            camera_state.disk_generation = camera_state.generation;
            camera_state.disk_header = Some(header);
            camera_state.disk_synced = true;
            camera_state.dirty_cidx = false;
            camera_state.disk_baseline = DiskBaselineState::Present;
            camera_state.disk_mirror = None;
        }

        assert!(mark_hour_deleted(
            volume_id.clone(),
            camera.clone(),
            hour_key.clone(),
            0,
            60_000
        ));

        let cidx_generation = {
            let hour = test_hidx_hour(&hour_struct_key).unwrap();

            assert!(hour.deleted);
            assert!(!hour.dirty_hidx);
            assert!(hour.disk_synced);
            assert!(hour.disk_mirror.is_none());

            let camera_state = test_cidx_camera(&camera_key).unwrap();
            let summary = camera_state.hours.get(&hour_key).unwrap();

            assert!(camera_state.deleted_hours.contains(&hour_key));
            assert!(summary.hidx_status == HidxMaterializationStatus::Materialized);
            assert!(summary_is_materializable_against_mirror(
                summary,
                &camera_state,
                camera_state.disk_mirror.as_ref()
            ));
            summary.generation
        };

        assert!(cidx_ack_materialized(
            volume_id.clone(),
            camera.clone(),
            cidx_generation,
            60_000,
        ));

        assert!(test_cidx_camera(&camera_key).map_or(true, |camera_state| {
            !camera_state.hours.contains_key(&hour_key)
                && !camera_state.deleted_hours.contains(&hour_key)
        }));

        remove_cidx_actual_and_mirror(&camera_key);
        remove_hidx_actual_and_mirror(&hour_struct_key);
    }

    #[test]
    fn loaded_cidx_snapshot_becomes_mirror_for_dirty_partial_actual() {
        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
        };
        let hour_key = "2026/06/26/20".to_string();
        let unchanged_hour_key = "2026/06/26/21".to_string();
        let mut header = crate::cidx_empty_header();
        header.generation = 42;
        let partial_summary = test_cidx_summary(&hour_key, 42, 1, 1_000);
        let unchanged_summary = test_cidx_summary(&unchanged_hour_key, 42, 4, 8_000);

        test_insert_cidx_camera(
            &key,
            ActualCameraState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                volume_root: "/tmp/test-volume".to_string(),
                writer_id: "test".to_string(),
                cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
                hours: Arc::new(HashMap::from([
                    (hour_key.clone(), partial_summary),
                    (unchanged_hour_key.clone(), unchanged_summary),
                ])),
                retention_hour_keys: BTreeSet::new(),
                deleted_hours: HashSet::new(),
                generation: 42,
                dirty_cidx: true,
                updated_while_materializing: true,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 0,
                disk_header: None,
                disk_synced: false,
                disk_baseline: DiskBaselineState::Present,
                last_materialized_at_ms: 0,
                updated_ms: 0,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: None,
            },
        );

        install_cidx_snapshot(
            key.clone(),
            key.volume_id.clone(),
            key.camera.clone(),
            "/tmp/test-volume".to_string(),
            "/tmp/test-volume/test-camera".to_string(),
            "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
            CidxSnapshot {
                generation: 42,
                header,
                entries: vec![
                    CidxSnapshotEntry {
                        hour_key: hour_key.clone(),
                        generation: 42,
                        from_unix_ms: Some(1_782_496_800_000),
                        to_unix_ms: Some(1_782_496_812_000),
                        segment_count: 3,
                        bytes: 6_000,
                    },
                    CidxSnapshotEntry {
                        hour_key: unchanged_hour_key.clone(),
                        generation: 42,
                        from_unix_ms: Some(1_782_496_800_000),
                        to_unix_ms: Some(1_782_496_816_000),
                        segment_count: 4,
                        bytes: 8_000,
                    },
                ],
            },
            0,
            TTL_INFINITY_MS,
            TTL_INFINITY_MS,
        );

        let camera_state = test_cidx_camera(&key).unwrap();
        assert!(camera_state.dirty_cidx);
        assert!(!camera_state.disk_synced);
        assert_eq!(camera_state.disk_generation, 42);
        assert!(camera_has_materializable_cidx_delta(&camera_state));
        let mirror = camera_state.disk_mirror.as_ref().unwrap();
        let disk_summary = mirror.hours.get(&hour_key).unwrap();
        assert_eq!(disk_summary.count, 3);
        assert!(mirror.hours.contains_key(&unchanged_hour_key));
        assert_eq!(mirror.hours.len(), 2);
        assert_eq!(camera_state.hours.get(&hour_key).unwrap().count, 1);
        remove_cidx_actual_and_mirror(&key);
    }

    #[test]
    fn hidx_actual_snapshot_repairs_missing_cidx_actual_hour() {
        let suffix = next_generation();
        let key = CameraKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("test-camera-{suffix}"),
        };
        let hour_key = "2026/06/26/22".to_string();
        let segment_id = "1782504000000.fmp4".to_string();
        let header = test_hidx_header(42);
        let hour = ActualHourState {
            volume_id: key.volume_id.clone(),
            camera: key.camera.clone(),
            hour_key: hour_key.clone(),
            volume_root: "/tmp/test-volume".to_string(),
            hour_path: format!("/tmp/test-volume/{}/{}", key.camera, hour_key),
            hidx_path: format!(
                "/tmp/test-volume/{}/{}/.hour_index.hidx",
                key.camera, hour_key
            ),
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            segments: Arc::new(HashMap::from([(
                segment_id.clone(),
                SegmentRecord {
                    segment_id: segment_id.clone(),
                    path: format!("/tmp/test-volume/{}/{hour_key}/{segment_id}", key.camera),
                    unix_ms: 1_782_504_000_000,
                    has_duration: true,
                    duration_ms: 4_000,
                    duration_exact: true,
                    duration_from_wall_clock: false,
                    bytes: 123,
                    layout: HIDX_LAYOUT_ARCHIVE_FMP4,
                    init_byterange: None,
                    segment_byterange: None,
                    base_decode_time: None,
                    fragment_count: None,
                    init_signature: None,
                    durable_indexed: true,
                    payload_ref: None,
                    payload_bytes: 0,
                    hidx_seq: 1,
                    status: SegmentStatus::Present,
                    delete_task_id: None,
                    updated_ms: 0,
                },
            )])),
            generation: 42,
            dirty_hidx: false,
            disk_generation: 42,
            disk_header: Some(header),
            disk_synced: true,
            hidx_syncing: false,
            hidx_syncing_since_ms: 0,
            hidx_disk_contested: false,
            hidx_updated_while_sync: false,
            disk_baseline: DiskBaselineState::Present,
            last_materialized_at_ms: 0,
            loaded_from: "test".to_string(),
            expires_at_ms: TTL_INFINITY_MS,
            is_head: false,
            deleted: false,
            updated_ms: 0,
            evicted: false,
            disk_mirror: None,
            summary_cache: None,
        };

        test_insert_cidx_camera(
            &key,
            ActualCameraState {
                volume_id: key.volume_id.clone(),
                camera: key.camera.clone(),
                volume_root: "/tmp/test-volume".to_string(),
                writer_id: "test".to_string(),
                cidx_path: "/tmp/test-volume/test-camera/.camera_index.test.cidx".to_string(),
                hours: Arc::new(HashMap::new()),
                retention_hour_keys: BTreeSet::new(),
                deleted_hours: HashSet::new(),
                generation: 42,
                dirty_cidx: false,
                updated_while_materializing: false,
                materializing: false,
                materializing_since_ms: 0,
                cidx_disk_contested: false,
                evicted: false,
                disk_generation: 42,
                disk_header: Some(crate::cidx_empty_header()),
                disk_synced: true,
                disk_baseline: DiskBaselineState::Present,
                last_materialized_at_ms: 0,
                updated_ms: 0,
                expires_at_ms: TTL_INFINITY_MS,
                disk_mirror: None,
            },
        );

        ensure_cidx_summary_matches_hidx_hour(&hour, 0, TTL_INFINITY_MS);

        let camera_state = test_cidx_camera(&key).unwrap();
        assert!(camera_state.hours.contains_key(&hour_key));
        assert!(camera_state.dirty_cidx);
        assert!(!camera_state.disk_synced);
        assert!(camera_has_materializable_cidx_delta(&camera_state));
        remove_cidx_actual_and_mirror(&key);
    }

    fn test_insert_hidx_hour(key: &HourKey, hour: ActualHourState) {
        HIDX_STATE
            .hours
            .write()
            .unwrap()
            .insert(key.clone(), Arc::new(Mutex::new(hour)));
        HIDX_STATE.index(key);
    }

    fn test_hidx_hour(key: &HourKey) -> Option<ActualHourState> {
        HIDX_STATE
            .entry(key)
            .map(|entry| entry.lock().unwrap().clone())
    }

    #[test]
    fn sweep_requeues_orphaned_dirty_entries() {
        let _guard = ACTUAL_INDEX_STATE_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        drain_materialization_queues_for_tests();

        // A dirty, ready hour whose queue event was lost (inserted with NO enqueue —
        // the exact "orphaned by an uncovered updated_ms bump" state).
        let suffix = next_generation();
        let key = HourKey {
            volume_id: format!("test-volume-{suffix}"),
            camera: format!("sweep-camera-{suffix}"),
            hour_key: "2026/07/03/10".to_string(),
        };
        let mut hour = test_dirty_hidx_hour(&key.volume_id, &key.camera, &key.hour_key, 1_000);
        hour.disk_baseline = DiskBaselineState::KnownMissing;
        test_insert_hidx_hour(&key, hour);

        assert!(sweep_hidx_materialization_candidates() >= 1);
        let ours: Vec<_> = hidx_dirty_hour_keys_by_oldest_dirty(usize::MAX)
            .into_iter()
            .filter(|candidate| *candidate == key)
            .collect();
        assert_eq!(
            ours,
            vec![key.clone()],
            "sweep must re-publish the orphaned hour"
        );

        remove_hidx_actual_and_mirror(&key);
        drain_materialization_queues_for_tests();
    }

    fn test_insert_cidx_camera(key: &CameraKey, camera: ActualCameraState) {
        CIDX_STATE
            .cameras
            .write()
            .unwrap()
            .insert(key.clone(), Arc::new(Mutex::new(camera)));
    }

    fn test_cidx_camera(key: &CameraKey) -> Option<ActualCameraState> {
        CIDX_STATE
            .entry(key)
            .map(|entry| entry.lock().unwrap().clone())
    }

    fn drain_materialization_queues_for_tests() {
        {
            let receiver = HIDX_MATERIALIZATION_QUEUE.receiver.lock().unwrap();
            loop {
                match receiver.try_recv() {
                    Ok(_event) => {}
                    Err(mpsc::TryRecvError::Empty | mpsc::TryRecvError::Disconnected) => break,
                }
            }
        }
        {
            let receiver = CIDX_MATERIALIZATION_QUEUE.receiver.lock().unwrap();
            loop {
                match receiver.try_recv() {
                    Ok(_event) => {}
                    Err(mpsc::TryRecvError::Empty | mpsc::TryRecvError::Disconnected) => break,
                }
            }
        }
    }

    fn test_cidx_summary(hour_key: &str, generation: u64, count: u64, bytes: u64) -> HourSummary {
        HourSummary {
            hour_key: hour_key.to_string(),
            hour_path: format!("/tmp/test/{hour_key}"),
            layout: HIDX_LAYOUT_UNKNOWN,
            durable_indexed: true,
            generation,
            hidx_source_generation: generation,
            hidx_materialized_generation: generation,
            hidx_status: HidxMaterializationStatus::Materialized,
            updated_ms: 0,
            count,
            from_unix_ms: Some(1_782_496_800_000),
            to_unix_ms: Some(1_782_496_800_000 + (count as i64).saturating_mul(4_000)),
            bytes,
            ranges: vec![RangeRecord {
                from: 1_782_496_800,
                duration: count as i64 * 4,
            }],
            expires_at_ms: TTL_INFINITY_MS,
        }
    }

    fn test_hidx_header(generation: u64) -> HidxHeader {
        let mut coverage_bitmap = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
        hidx_set_coverage_bit(&mut coverage_bitmap, 60);

        HidxHeader {
            slot: 0,
            generation,
            committed_offset: HIDX_RECORDS_OFFSET as u64 + 128,
            record_count: 1,
            live_count: 1,
            deleted_through_seq: 0,
            created_at_unix: 1_782_496_800,
            updated_at_unix: 1_782_496_800,
            from_unix_ms: Some(1_782_496_800_000),
            to_unix_ms: Some(1_782_496_804_000),
            latest_segment_unix_ms: Some(1_782_496_800_000),
            bytes_total: 123,
            flags: 0,
            layout: HIDX_LAYOUT_ARCHIVE_FMP4,
            coverage_bitmap,
        }
    }

    fn test_hidx_metadata_frame(
        seq: u64,
        camera: &str,
        hour_key: &str,
        created_at_unix: i64,
    ) -> Vec<u8> {
        let mut payload = Vec::new();
        push_i64_be(&mut payload, created_at_unix);
        push_u16_be(&mut payload, 1);
        test_push_sized_binary(&mut payload, camera.as_bytes());
        test_push_sized_binary(&mut payload, hour_key.as_bytes());
        payload.push(0);
        push_u32_be(&mut payload, 0);
        test_hidx_frame(
            HIDX_METADATA_RECORD,
            HIDX_METADATA_VERSION_V4,
            seq,
            &payload,
        )
    }

    fn test_hidx_segment_frame(
        seq: u64,
        filename: &str,
        unix_ms: i64,
        duration_us: i64,
        bytes: u64,
        init_signature: &str,
        extra_flags: u32,
    ) -> Vec<u8> {
        let mut payload = Vec::new();
        push_i64_be(&mut payload, unix_ms);
        push_i64_be(&mut payload, unix_ms / 1_000);
        push_i64_be(&mut payload, duration_us);
        push_u64_be(&mut payload, bytes);
        push_u16_be(&mut payload, 1);
        push_u32_be(
            &mut payload,
            HIDX_FLAG_DURATION_EXACT
                | HIDX_FLAG_HAS_DURATION
                | HIDX_FLAG_HAS_INIT_BYTERANGE
                | HIDX_FLAG_HAS_SEGMENT_BYTERANGE
                | HIDX_FLAG_HAS_BASE_DECODE_TIME
                | HIDX_FLAG_HAS_INIT_SIGNATURE
                | HIDX_FLAG_HAS_FRAGMENT_COUNT
                | extra_flags,
        );
        push_u64_be(&mut payload, 0);
        push_u32_be(&mut payload, 128);
        push_u64_be(&mut payload, 128);
        push_u32_be(&mut payload, 4_096);
        push_u64_be(&mut payload, 90_000);
        push_u32_be(&mut payload, 3);
        assert_eq!(payload.len(), HIDX_SEGMENT_FIXED_PAYLOAD_BYTES);
        test_push_sized_binary(&mut payload, filename.as_bytes());
        test_push_sized_binary(&mut payload, init_signature.as_bytes());
        test_hidx_frame(
            HIDX_SEGMENT_APPEND_RECORD,
            HIDX_SEGMENT_VERSION,
            seq,
            &payload,
        )
    }

    fn test_hidx_frame(record_type: u16, record_version: u16, seq: u64, payload: &[u8]) -> Vec<u8> {
        let mut frame = Vec::new();
        frame.extend_from_slice(HIDX_FRAME_MAGIC);
        push_u16_be(&mut frame, record_type);
        push_u16_be(&mut frame, record_version);
        push_u64_be(&mut frame, seq);
        push_u32_be(&mut frame, payload.len() as u32);
        push_u32_be(&mut frame, crc32fast::hash(payload));
        frame.extend_from_slice(payload);
        frame
    }

    fn test_push_sized_binary(payload: &mut Vec<u8>, value: &[u8]) {
        push_u16_be(payload, value.len() as u16);
        payload.extend_from_slice(value);
    }

    fn test_mp4_box(kind: &[u8; 4], payload: &[u8]) -> Vec<u8> {
        let size = 8_u32 + payload.len() as u32;
        let mut out = Vec::new();
        out.extend_from_slice(&size.to_be_bytes());
        out.extend_from_slice(kind);
        out.extend_from_slice(payload);
        out
    }
}
