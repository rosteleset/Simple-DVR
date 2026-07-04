#![allow(non_local_definitions)]

use ffmpeg::{
    codec, codec::packet::Mut as PacketMut, color, encoder, ffi, filter, format, frame, log, media,
    software, Dictionary, Packet, Rational, Rescale,
};
use ffmpeg_next as ffmpeg;
use once_cell::sync::Lazy;
use rustler::types::binary::{Binary, OwnedBinary};
use rustler::types::tuple;
use rustler::{Atom, Encoder, Env, Error, LocalPid, NifResult, OwnedEnv, ResourceArc, Term};
use sha2::{Digest, Sha256};
use std::backtrace::Backtrace;
use std::cell::{Cell, RefCell};
use std::cmp::{Ordering as CmpOrdering, Reverse};
use std::collections::{BinaryHeap, HashMap, VecDeque};
use std::ffi::{CStr, CString};
use std::fs;
use std::io::{Read, Seek, SeekFrom, Write};
use std::mem::ManuallyDrop;
#[cfg(any(target_os = "linux", target_os = "android"))]
use std::os::fd::AsRawFd;
#[cfg(unix)]
use std::os::unix::fs::FileExt;
use std::panic;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, AtomicUsize, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Condvar, Mutex, Weak};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

mod actual_index_state;
mod hls_playlist;
mod license_guard;
mod pidx_actual;
mod segment_index;
mod srt_router;
mod webrtc_live;

const HLS_LIST_SIZE: &str = "120";
const NIF_THREAD_STACK_SIZE: usize = 1024 * 1024;
const RTSP_IO_TIMEOUT_US: &str = "15000000";
const HTTP_IO_TIMEOUT_US: &str = "15000000";
const HTTP_RECONNECT_DELAY_MAX_SECONDS: &str = "5";
const HTTP_RECONNECT_DELAY_TOTAL_MAX_SECONDS: &str = "30";
const INGEST_RECONNECT_BASE_DELAY_MS: u64 = 5_000;
const INGEST_RECONNECT_BACKOFF_MAX_MS: u64 = 5 * 60_000;
const INGEST_RECONNECT_JITTER_MAX_MS: u64 = 30_000;
const HLS_LIVE_START_INDEX: &str = "-1";
const HLS_MAX_RELOAD: &str = "1000";
const HLS_M3U8_HOLD_COUNTERS: &str = "1000";
const HLS_SEG_MAX_RETRY: &str = "3";
const RTP_TIMESTAMP_WRAP: i64 = 1_i64 << 32;
const RTP_TIMESTAMP_WRAP_THRESHOLD: i64 = 1_i64 << 31;
const TIMESTAMP_GAP_CLAMP_MULTIPLIER: i64 = 5;
const SANE_DURATION_MAX_MULTIPLIER: i64 = 10_000;
// Direct archive is read immediately as HLS. A camera-provided video duration
// that spans many seconds freezes live playback, while audio copy packets
// legitimately use larger codec-frame durations such as AAC 1024 samples. Keep
// video tight enough to reject "first frame covers dozens of frames" RTSP
// timestamp glitches even when the absolute muxer timebase cap is imprecise.
const DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER: i64 = 20;
const DIRECT_ARCHIVE_VIDEO_MAX_SAMPLE_SECONDS: i64 = 1;
const DIRECT_ARCHIVE_WALL_DURATION_MIN_RATIO: f64 = 0.8;
const DIRECT_ARCHIVE_WALL_DURATION_MAX_RATIO: f64 = 1.2;
const DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS: i64 = i32::MAX as i64;
const DIRECT_ARCHIVE_REORDER_MAX_PACKETS: usize = 512;
const DIRECT_ARCHIVE_REORDER_FALLBACK_GAP_US: i64 = 500_000;
const DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS: &str =
    "+frag_keyframe+empty_moov+default_base_moof+skip_trailer";
const DIRECT_ARCHIVE_MP4_SEGMENT_MOVFLAGS: &str =
    "+frag_custom+empty_moov+default_base_moof+skip_trailer";
const DIRECT_ARCHIVE_MP4_FRAGMENT_MODE_ENV: &str = "SESAME_DVR_DIRECT_ARCHIVE_FRAGMENT_MODE";
const NATIVE_ACTUAL_HEAD_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const NATIVE_ACTUAL_CIDX_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const NATIVE_PIDX_ACTUAL_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const NATIVE_PIDX_DISK_MIRROR_TTL_MS: i64 = 2 * 60 * 60 * 1000;
const NATIVE_PIDX_MATERIALIZER_TRIGGER_MIN_INTERVAL_MS: i64 = 5_000;
const NATIVE_PIDX_MATERIALIZER_LIMIT: u64 = 128;
const NATIVE_PREVIEW_INTENT_WORKERS_ENV: &str = "SESAME_DVR_NATIVE_PREVIEW_INTENT_WORKERS";
const NATIVE_PREVIEW_INTENT_WORKERS_DEFAULT: usize = 2;
const NATIVE_PREVIEW_INTENT_WORKERS_MAX: usize = 32;
const NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME_ENV: &str =
    "SESAME_DVR_NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME";
const NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME_DEFAULT: usize = 1;
const NATIVE_PREVIEW_INTENT_MAX_RETRIES_ENV: &str = "SESAME_DVR_NATIVE_PREVIEW_INTENT_MAX_RETRIES";
const NATIVE_PREVIEW_INTENT_MAX_RETRIES_DEFAULT: usize = 1;
const NATIVE_PREVIEW_INTENT_MAX_RETRIES_MAX: usize = 10;
const NATIVE_PREVIEW_DUE_PHASE_WINDOW_DIVISOR: i64 = 10;
const NATIVE_PREVIEW_DUE_PHASE_WINDOW_MIN_MS: i64 = 15_000;
const NATIVE_PREVIEW_DUE_PHASE_WINDOW_MAX_MS: i64 = 60_000;
const DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE_ENV: &str =
    "SESAME_DVR_DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE";
const DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_ENV: &str =
    "SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS";
const DIRECT_ARCHIVE_WRITEBACK_PIPELINE_ENV: &str = "SESAME_DVR_DIRECT_ARCHIVE_WRITEBACK_PIPELINE";
const DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES_ENV: &str =
    "SESAME_DVR_DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES";
const DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES_DEFAULT: u64 = 16 * 1024 * 1024;
const DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_DEFAULT: u64 = 0;
const DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_MAX: u64 = 60_000;
const NATIVE_FFMPEG_LOG_LEVEL_ENV: &str = "SESAME_DVR_NATIVE_FFMPEG_LOG_LEVEL";
const NATIVE_FFMPEG_LOG_WINDOW_MS_ENV: &str = "SESAME_DVR_NATIVE_FFMPEG_LOG_WINDOW_MS";
const NATIVE_FFMPEG_LOG_BURST_ENV: &str = "SESAME_DVR_NATIVE_FFMPEG_LOG_BURST";
const NATIVE_FFMPEG_LOG_GLOBAL_PER_SECOND_ENV: &str =
    "SESAME_DVR_NATIVE_FFMPEG_LOG_GLOBAL_PER_SECOND";
const NATIVE_FFMPEG_LOG_SIGNATURE_MAX_ENTRIES_ENV: &str =
    "SESAME_DVR_NATIVE_FFMPEG_LOG_SIGNATURE_MAX_ENTRIES";
const NATIVE_FFMPEG_LOG_WINDOW_MS_DEFAULT: u64 = 60_000;
const NATIVE_FFMPEG_LOG_BURST_DEFAULT: usize = 5;
const NATIVE_FFMPEG_LOG_GLOBAL_PER_SECOND_DEFAULT: usize = 200;
const NATIVE_FFMPEG_LOG_SIGNATURE_MAX_ENTRIES_DEFAULT: usize = 8192;
const DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_ENV: &str = "SESAME_DVR_DIRECT_ARCHIVE_AVIO_BUFFER_SIZE";
const DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_DEFAULT: usize = 32 * 1024;
const DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_MIN: usize = 4 * 1024;
const DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_MAX: usize = 8 * 1024 * 1024;
const NATIVE_LIVE_BUFFER_MAX_BYTES_ENV: &str = "SESAME_DVR_NATIVE_LIVE_BUFFER_MAX_BYTES";
const NATIVE_LIVE_BUFFER_MAX_ENTRIES_ENV: &str = "SESAME_DVR_NATIVE_LIVE_BUFFER_MAX_ENTRIES";
const NATIVE_LIVE_BUFFER_MAX_BYTES_DEFAULT: usize = 2 * 1024 * 1024 * 1024;
const NATIVE_LIVE_BUFFER_MAX_ENTRIES_DEFAULT: usize = 0;
const NATIVE_LIVE_BUFFER_PRESSURE_WARN_INTERVAL_SECS: u64 = 60;
const NATIVE_LIVE_BUFFER_PRESSURE_WARN_PERCENT: usize = 95;
const DIRECT_ARCHIVE_MP4_METADATA_CAPTURE_MAX_BYTES: usize = 256 * 1024;
const DIRECT_OUTPUT_WRITE_SLOW_CALL_NS: u64 = 10_000_000;
const DIRECT_OUTPUT_WRITE_DURATION_BUCKET_LIMITS_NS: [u64; 12] = [
    100_000,
    250_000,
    500_000,
    1_000_000,
    2_000_000,
    5_000_000,
    10_000_000,
    20_000_000,
    50_000_000,
    100_000_000,
    250_000_000,
    1_000_000_000,
];
const DIRECT_OUTPUT_WRITE_DURATION_BUCKET_COUNT: usize =
    DIRECT_OUTPUT_WRITE_DURATION_BUCKET_LIMITS_NS.len();
const HIDX_SUPERBLOCK_SIZE: usize = 4096;
const HIDX_RECORDS_OFFSET: u64 = (HIDX_SUPERBLOCK_SIZE * 2) as u64;
const HIDX_COVERAGE_SECONDS: usize = 3600;
const HIDX_COVERAGE_BITMAP_BYTES: usize = HIDX_COVERAGE_SECONDS / 8;
const HIDX_SUPERBLOCK_MAGIC: &[u8; 16] = b"SESAME_HIDX_SB1\0";
const HIDX_SUPERBLOCK_BODY_BYTES: usize =
    16 + 2 + 2 + (8 * 11) + 4 + 2 + HIDX_COVERAGE_BITMAP_BYTES;
const HIDX_VERSION: u16 = 1;
const HIDX_NIL_I64: i64 = -1;
const NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_WRITES";
const NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_WRITES";
const NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED";
const NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED";
const NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES";
const NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES";
const NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES";
const NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES";
const NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS";
const NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT";
const NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT";
const NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT";
const NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT";
const NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT";
const NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT";
const NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT";
const NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT";
const NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS_ENV: &str =
    "SESAME_DVR_NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS";
const NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_DEFAULT: usize = 256;
const NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_DEFAULT: usize = 32;
const NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_DEFAULT: usize = 0;
const NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_DEFAULT: usize = 0;
const NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES_DEFAULT: usize = 0;
const NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES_DEFAULT: usize = 0;
const NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_DEFAULT: usize = 64 * 1024 * 1024;
const NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_DEFAULT: usize = 8 * 1024 * 1024;
const NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS_DEFAULT: u64 = 0;
const NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS_DEFAULT: u64 = 15_000;
const NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT_DEFAULT: usize = 16;
const NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT_DEFAULT: usize = 4;
const NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT_DEFAULT: usize = 3;
const NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT_DEFAULT: usize = 2;
const NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT_DEFAULT: usize = 2;
const NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT_DEFAULT: usize = 1;
const NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT_DEFAULT: usize = 1;
const NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT_DEFAULT: usize = 1;
const RAW_FILE_IO_WORKERS_ENV: &str = "SESAME_DVR_RAW_FILE_IO_WORKERS";
const RAW_FILE_IO_BULK_WORKERS_ENV: &str = "SESAME_DVR_RAW_FILE_IO_BULK_WORKERS";
const RAW_FILE_IO_WORKERS_DEFAULT: usize = 16;
const RAW_FILE_IO_WORKERS_MAX: usize = 128;
const NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT: usize = 64;
const NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_DEFAULT: u64 = 4_000;
const NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MIN: u64 = 1_000;
const NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MAX: u64 = 60_000;
// Archive commit covers bounded metadata work: MP4 header/timeline patching and
// atomic rename. Accounting it as the full segment size makes a few pending
// commits consume the whole data-write byte budget and stalls ingest under load.
const NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_BYTES: usize = 64 * 1024;
const NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MIN: usize = 64 * 1024;
const NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MAX: usize = 4 * 1024 * 1024;
const DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENV: &str =
    "SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED";
const DIRECT_ARCHIVE_MUX_GUARD_ENABLED_ENV: &str =
    "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_MUX_GUARD_ENABLED";
const RTSP_INPUT_OPTION_ENV_MAP: &[(&str, &str)] = &[
    ("SESAME_DVR_FFMPEG_NIF_RTSP_BUFFER_SIZE", "buffer_size"),
    (
        "SESAME_DVR_FFMPEG_NIF_RTSP_RECV_BUFFER_SIZE",
        "recv_buffer_size",
    ),
    ("SESAME_DVR_FFMPEG_NIF_RTSP_TCP_NODELAY", "tcp_nodelay"),
    ("SESAME_DVR_FFMPEG_NIF_RTSP_MAX_DELAY_US", "max_delay"),
    (
        "SESAME_DVR_FFMPEG_NIF_RTSP_REORDER_QUEUE_SIZE",
        "reorder_queue_size",
    ),
    ("SESAME_DVR_FFMPEG_NIF_RTSP_PROBESIZE", "probesize"),
    (
        "SESAME_DVR_FFMPEG_NIF_RTSP_ANALYZEDURATION",
        "analyzeduration",
    ),
    ("SESAME_DVR_FFMPEG_NIF_RTSP_FFLAGS", "fflags"),
];
const PACKET_SIZE_BUCKETS: &[(&str, usize)] = &[
    ("le512", 512),
    ("le1k", 1024),
    ("le4k", 4 * 1024),
    ("le16k", 16 * 1024),
    ("le64k", 64 * 1024),
    ("gt64k", usize::MAX),
];
const PACKET_SIZE_BUCKET_COUNT: usize = PACKET_SIZE_BUCKETS.len();
const HLS_AAC_TRANSCODE_SAMPLE_RATE: u32 = 48_000;
const STATIC_IMAGE_TIME_BASE: Rational = Rational(1, 1000);
const STATIC_IMAGE_FRAME_RATE: Rational = Rational(1, 1);
const STATIC_IMAGE_FRAME_INTERVAL_MS: i64 = 1_000;
const STATIC_IMAGE_BIT_RATE: usize = 400_000;
const TIMELAPSE_TRANSCODE_TIME_BASE: Rational = Rational(1, 1000);
const VIDEO_HEADER_PROBE_MAX_PACKETS: usize = 8192;
const VIDEO_HEADER_PROBE_MAX_WAIT: Duration = Duration::from_secs(35);
const INGEST_NO_PACKET_OPEN_TIMEOUT_MS: u64 = 15_000;
const PUSH_LISTENER_NO_PACKET_OPEN_TIMEOUT_MS: u64 = 120_000;
const INGEST_NO_PACKET_STALL_TIMEOUT_MS: u64 = 30_000;
const HLS_INGEST_NO_PACKET_STALL_TIMEOUT_MS: u64 = 10_000;
const HLS_LIVE_EOF_RETRY_DELAY_MS: u64 = 250;
const LOSSY_INPUT_READ_RETRY_DELAY_MS: u64 = 25;
const H264_NAL_SPS: u8 = 7;
const H264_NAL_PPS: u8 = 8;
const HEVC_NAL_VPS: u8 = 32;
const HEVC_NAL_SPS: u8 = 33;
const HEVC_NAL_PPS: u8 = 34;

static ACTIVE_INGEST_SESSIONS: AtomicUsize = AtomicUsize::new(0);
static INGEST_THREAD_REGISTRY: Lazy<Mutex<HashMap<i64, Weak<SharedState>>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static ARCHIVE_TARGET_REQUEST_ID: AtomicU64 = AtomicU64::new(1);
static STATIC_IMAGE_TEMP_SEQ: AtomicU64 = AtomicU64::new(1);
static HIDX_GENERATION_COUNTER: AtomicU64 = AtomicU64::new(1);
static NATIVE_HIDX_COMMIT_COUNT: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_COMMIT_BYTES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_COMMIT_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_COMMIT_MAX_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_CREATE_COUNT: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_CREATE_BYTES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_CREATE_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_CREATE_MAX_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_APPEND_RECORD_COUNT: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_APPEND_RECORD_BYTES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_APPEND_RECORD_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_APPEND_RECORD_MAX_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_HEADER_PATCH_COUNT: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_HEADER_PATCH_BYTES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_HEADER_PATCH_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_HEADER_PATCH_MAX_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_PREFIX_TRIM_COUNT: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_PREFIX_TRIM_BYTES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_PREFIX_TRIM_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_PREFIX_TRIM_MAX_NS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_FAILURES: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_FALLBACKS: AtomicU64 = AtomicU64::new(0);
static NATIVE_HIDX_INTENT_FLUSHER_RUNNING: AtomicBool = AtomicBool::new(false);
static NATIVE_PREVIEW_INTENT_FLUSHER_RUNNING: AtomicBool = AtomicBool::new(false);
static NATIVE_PREVIEW_INTENT_WORKERS: AtomicUsize =
    AtomicUsize::new(NATIVE_PREVIEW_INTENT_WORKERS_DEFAULT);
static NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME: AtomicUsize =
    AtomicUsize::new(NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME_DEFAULT);
static NATIVE_PREVIEW_INTENT_MAX_RETRIES: AtomicUsize =
    AtomicUsize::new(NATIVE_PREVIEW_INTENT_MAX_RETRIES_DEFAULT);
static NATIVE_PREVIEW_INTENT_DROPPED_LOG_COUNT: AtomicU64 = AtomicU64::new(0);
static DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE: AtomicUsize =
    AtomicUsize::new(DirectArchiveVideoTimelineRepairMode::Auto as usize);
static DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED: AtomicBool = AtomicBool::new(false);
static DIRECT_OUTPUT_WRITE_CPU_PROFILE_RUNTIME_OVERRIDE: AtomicBool = AtomicBool::new(false);
static DIRECT_ARCHIVE_MUX_GUARD_ENABLED: AtomicBool = AtomicBool::new(true);
static DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS: AtomicU64 =
    AtomicU64::new(DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_DEFAULT);
// Writeback pipeline (default ON; set the env/runtime flag false to disable). Finished
// segments are staged through sync_file_range so the kernel writes them back as a smooth
// stream instead of deadline-driven bursts, and the page cache is actually released:
//   close(N):   async SYNC_FILE_RANGE_WRITE kick for N (after the last data touch), then
//               WAIT_BEFORE|WRITE|WAIT_AFTER + POSIX_FADV_DONTNEED for N-1 (whose writeback
//               had a whole segment interval to complete in background, so the wait is ~0
//               on a healthy volume and becomes honest, bounded back-pressure on a slow one).
//   in-file:    every WRITEBACK_CHUNK_BYTES written, an async kick for the accumulated
//               range (matters only for segments larger than the chunk size).
static DIRECT_ARCHIVE_WRITEBACK_PIPELINE_ENABLED: AtomicBool = AtomicBool::new(true);
static DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES: AtomicU64 =
    AtomicU64::new(DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES_DEFAULT);
static NATIVE_IO_GATEWAY: Lazy<NativeIoGateway> = Lazy::new(NativeIoGateway::new);
// Wait bound for gateway acquires on paths reachable from NIF context. An
// unbounded Condvar park there wedges BEAM (dirty) scheduler threads for as
// long as one saturated disk holds the class full — enough parked NIFs and
// the whole scheduler pool is gone, stalling IO for every healthy volume
// too. Bounded waiters that time out proceed WITHOUT a permit (fail-open,
// counted below): after this long a wait the system is already in incident
// mode and finishing the operation beats amplifying the stall. 0 disables
// the bound (legacy unbounded behavior).
static NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS: Lazy<u64> = Lazy::new(|| {
    env_u64(
        NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS_ENV,
        NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS_DEFAULT,
    )
});
static NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUTS: AtomicU64 = AtomicU64::new(0);
// Volume-id -> physical-device mapping for the gateway ledger. Per-volume caps
// model what one physical disk can absorb, so two configured volumes that end
// up on the same device (lost mount falling back to the root disk, nested
// mount points, duplicate roots) must share one ledger bucket instead of each
// getting a full cap. Registration is fail-open: unresolved ids keep using
// the raw volume-id string as their bucket, exactly like before.
static NATIVE_IO_GATEWAY_VOLUME_DEVICES: Lazy<
    std::sync::RwLock<HashMap<String, NativeIoGatewayVolumeDevice>>,
> = Lazy::new(|| std::sync::RwLock::new(HashMap::new()));
static RAW_FILE_IO_REQUEST_ID: AtomicU64 = AtomicU64::new(1);
static RAW_FILE_IO_WORKER_POOL: Lazy<RawFileIoWorkerPool> = Lazy::new(RawFileIoWorkerPool::new);
static NATIVE_IO_GATEWAY_CONFIG_CALLS: AtomicU64 = AtomicU64::new(0);
static NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_DEFAULT);
static NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_DEFAULT);
static NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_DEFAULT);
static NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_DEFAULT);
static NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES_DEFAULT);
static NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES_DEFAULT);
static NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_DEFAULT);
static NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_DEFAULT);
static NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS: AtomicU64 =
    AtomicU64::new(NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS_DEFAULT);
static NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT: AtomicUsize =
    AtomicUsize::new(NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT_DEFAULT);
static NATIVE_IO_GATEWAY_PHASE_WINDOW_MS: AtomicU64 =
    AtomicU64::new(NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_DEFAULT);
static NATIVE_IO_GATEWAY_ARCHIVE_WRITE_PHASE_BUCKETS: Lazy<
    [NativeIoGatewayPhaseBucket; NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT],
> = Lazy::new(|| std::array::from_fn(|_| NativeIoGatewayPhaseBucket::new()));
static NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_PHASE_BUCKETS: Lazy<
    [NativeIoGatewayPhaseBucket; NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT],
> = Lazy::new(|| std::array::from_fn(|_| NativeIoGatewayPhaseBucket::new()));
static ARCHIVE_TARGET_REQUESTS: Lazy<
    Mutex<HashMap<u64, SyncSender<Result<ArchiveTarget, String>>>>,
> = Lazy::new(|| Mutex::new(HashMap::new()));

#[derive(Clone, Copy)]
struct NativeIoGatewayConfig {
    global_max_active: usize,
    volume_max_active: usize,
    global_max_queued: usize,
    volume_max_queued: usize,
    global_max_queued_bytes: usize,
    volume_max_queued_bytes: usize,
    global_max_inflight_bytes: usize,
    volume_max_inflight_bytes: usize,
    archive_write_acquire_timeout_ms: u64,
}

#[derive(Clone, Copy, Eq, Hash, PartialEq)]
enum NativeIoGatewayClass {
    ArchiveWrite,
    ArchiveCommit,
    IndexWrite,
    // Index/baseline READS (HIDX/CIDX cold-loads): governed like every other disk touch so
    // a burst of deferred baseline loads after a restart queues in the same ledger as
    // segment writes instead of saturating cold spindles invisibly.
    IndexRead,
    DeleteFile,
    DeleteDir,
    RepairBackground,
    PreviewJpeg,
}

impl NativeIoGatewayClass {
    fn all() -> [Self; 8] {
        [
            Self::ArchiveWrite,
            Self::ArchiveCommit,
            Self::IndexWrite,
            Self::IndexRead,
            Self::DeleteFile,
            Self::DeleteDir,
            Self::RepairBackground,
            Self::PreviewJpeg,
        ]
    }

    fn from_name(name: &str) -> Option<Self> {
        match name {
            "archive_write" => Some(Self::ArchiveWrite),
            "archive_commit" | "archive_commit_rename" => Some(Self::ArchiveCommit),
            "index_write" => Some(Self::IndexWrite),
            "index_read" => Some(Self::IndexRead),
            "delete_file" => Some(Self::DeleteFile),
            "delete_dir" => Some(Self::DeleteDir),
            "repair_background" => Some(Self::RepairBackground),
            "preview_jpeg" => Some(Self::PreviewJpeg),
            _ => None,
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::ArchiveWrite => "archive_write",
            Self::ArchiveCommit => "archive_commit",
            Self::IndexWrite => "index_write",
            Self::IndexRead => "index_read",
            Self::DeleteFile => "delete_file",
            Self::DeleteDir => "delete_dir",
            Self::RepairBackground => "repair_background",
            Self::PreviewJpeg => "preview_jpeg",
        }
    }
}

#[derive(Default)]
struct NativeIoGatewayState {
    global_active: usize,
    global_queued: usize,
    global_inflight_bytes: usize,
    global_queued_bytes: usize,
    global_archive_write_waiters: usize,
    class_stats: HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    volumes: HashMap<String, NativeIoGatewayVolumeState>,
}

#[derive(Default)]
struct NativeIoGatewayVolumeState {
    active: usize,
    queued: usize,
    inflight_bytes: usize,
    queued_bytes: usize,
    archive_write_waiters: usize,
    class_stats: HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
}

#[derive(Clone, Default)]
struct NativeIoGatewayClassState {
    active: usize,
    queued: usize,
    inflight_bytes: usize,
    queued_bytes: usize,
    permits: u64,
    releases: u64,
    waits: u64,
    wait_ns: u64,
    held_ns: u64,
    max_wait_ns: u64,
    max_held_ns: u64,
    blocked_by_global_active: u64,
    blocked_by_volume_active: u64,
    blocked_by_global_bytes: u64,
    blocked_by_volume_bytes: u64,
    blocked_by_weighted_priority: u64,
    blocked_by_archive_write_priority: u64,
}

struct NativeIoGatewayPhaseBucket {
    permits: AtomicU64,
    waits: AtomicU64,
    bytes: AtomicU64,
    wait_ns: AtomicU64,
    held_ns: AtomicU64,
}

impl NativeIoGatewayPhaseBucket {
    fn new() -> Self {
        Self {
            permits: AtomicU64::new(0),
            waits: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
            wait_ns: AtomicU64::new(0),
            held_ns: AtomicU64::new(0),
        }
    }
}

#[derive(Clone, Copy, Default)]
struct NativeIoGatewayBlockReasons {
    global_active: bool,
    volume_active: bool,
    global_bytes: bool,
    volume_bytes: bool,
    weighted_priority: bool,
    archive_write_priority: bool,
}

struct NativeIoGatewayVolumeDevice {
    bucket_key: String,
    volume_root: String,
}

fn native_io_gateway_device_bucket_for_root(volume_root: &str) -> Option<String> {
    use std::os::unix::fs::MetadataExt;

    let volume_root = volume_root.trim();
    if volume_root.is_empty() {
        return None;
    }

    fs::metadata(volume_root)
        .ok()
        .map(|meta| format!("dev:{}", meta.dev()))
}

fn native_io_gateway_register_volume_device(volume_id: &str, volume_root: &str) -> bool {
    let volume_id = volume_id.trim();
    if volume_id.is_empty() {
        return false;
    }

    // Stat outside the registry lock: a stalled disk must not block acquire
    // resolution for every other volume.
    let bucket_key = native_io_gateway_device_bucket_for_root(volume_root);
    let mut devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    match bucket_key {
        Some(bucket_key) => {
            devices.insert(
                volume_id.to_string(),
                NativeIoGatewayVolumeDevice {
                    bucket_key,
                    volume_root: volume_root.trim().to_string(),
                },
            );
            true
        }
        None => {
            // An unresolvable root must not pin the device it used to be on:
            // fall back to string bucketing until the root stats again.
            devices.remove(volume_id);
            false
        }
    }
}

#[cfg(test)]
fn native_io_gateway_register_volume_device_key_for_test(volume_id: &str, bucket_key: &str) {
    let mut devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    devices.insert(
        volume_id.to_string(),
        NativeIoGatewayVolumeDevice {
            bucket_key: bucket_key.to_string(),
            volume_root: String::new(),
        },
    );
}

fn native_io_gateway_bucket_for_volume_id(volume_id: &str) -> String {
    if volume_id.is_empty() {
        return "_unknown".to_string();
    }

    let devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    devices
        .get(volume_id)
        .map(|device| device.bucket_key.clone())
        .unwrap_or_else(|| volume_id.to_string())
}

// Drops fully idle ledger buckets that can never be produced by resolution
// again: string buckets shadowed by a later device registration (the volume
// id is now a registry key) and dev:* buckets no device currently maps to
// (st_dev churn across remounts on NFS/FUSE-style filesystems). Without this
// the ledger grows without bound across remounts and a frozen shadow bucket
// keeps duplicating a live volume in stats forever. Buckets with any active,
// queued or inflight accounting are kept: their permits and waiters must
// keep balancing against the entry they incremented.
//
// Lock nesting here and in the stats NIF is gateway state Mutex -> registry
// RwLock(read); registry writers never take the state Mutex, so the order
// cannot invert.
fn native_io_gateway_prune_stale_idle_buckets(gateway: &NativeIoGateway) {
    let mut state = match gateway.state.lock() {
        Ok(state) => state,
        Err(poisoned) => poisoned.into_inner(),
    };
    let devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    state.volumes.retain(|bucket_key, volume| {
        let idle = volume.active == 0
            && volume.queued == 0
            && volume.inflight_bytes == 0
            && volume.queued_bytes == 0
            && volume.archive_write_waiters == 0;
        if !idle {
            return true;
        }

        let shadowed_string_bucket = devices.contains_key(bucket_key);
        let orphaned_device_bucket = bucket_key.starts_with("dev:")
            && !devices
                .values()
                .any(|device| device.bucket_key == *bucket_key);

        !(shadowed_string_bucket || orphaned_device_bucket)
    });
}

// Reverse map for reporting: device bucket -> "id1+id2" (sorted). Buckets
// without registered ids (legacy string buckets, "_unknown") keep their key.
fn native_io_gateway_volume_display_names() -> HashMap<String, String> {
    let devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner());

    let mut ids_by_bucket: HashMap<String, Vec<&str>> = HashMap::new();
    for (volume_id, device) in devices.iter() {
        ids_by_bucket
            .entry(device.bucket_key.clone())
            .or_default()
            .push(volume_id.as_str());
    }

    ids_by_bucket
        .into_iter()
        .map(|(bucket_key, mut ids)| {
            ids.sort_unstable();
            (bucket_key, ids.join("+"))
        })
        .collect()
}

// Bounded gateway acquire for NIF-reachable paths (see the timeout static).
// Returns None on timeout: the caller proceeds ungated. Native-thread-only
// paths (ingest writers, close/flush, archive mkdir) keep the unbounded
// acquire on purpose — blocking THERE is the ingest backpressure itself.
fn native_io_gateway_bounded_acquire(
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
    stats: *const IngestStats,
) -> Option<NativeIoGatewayPermit<'static>> {
    native_io_gateway_bounded_acquire_with(
        &NATIVE_IO_GATEWAY,
        class,
        volume_id,
        bytes,
        stats,
        *NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS,
    )
}

fn native_io_gateway_bounded_acquire_with<'a>(
    gateway: &'a NativeIoGateway,
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
    stats: *const IngestStats,
    timeout_ms: u64,
) -> Option<NativeIoGatewayPermit<'a>> {
    if timeout_ms == 0 {
        return Some(gateway.acquire(class, volume_id, bytes, stats));
    }

    match gateway.acquire_with_timeout(
        class,
        volume_id,
        bytes,
        stats,
        Duration::from_millis(timeout_ms),
    ) {
        Some(permit) => Some(permit),
        None => {
            NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUTS.fetch_add(1, Ordering::Relaxed);
            None
        }
    }
}

struct NativeIoGateway {
    state: Mutex<NativeIoGatewayState>,
    condvar: Condvar,
}

impl NativeIoGateway {
    fn new() -> Self {
        Self {
            state: Mutex::new(NativeIoGatewayState::default()),
            condvar: Condvar::new(),
        }
    }

    fn grant_locked<'a>(
        &'a self,
        state: &mut NativeIoGatewayState,
        class: NativeIoGatewayClass,
        volume_id: String,
        bytes: usize,
        stats: *const IngestStats,
        wait_ns: Option<u64>,
    ) -> NativeIoGatewayPermit<'a> {
        state.global_active = state.global_active.saturating_add(1);
        state.global_inflight_bytes = state.global_inflight_bytes.saturating_add(bytes);
        {
            let class_stats = native_io_gateway_class_stats_mut(&mut state.class_stats, class);
            class_stats.active = class_stats.active.saturating_add(1);
            class_stats.inflight_bytes = class_stats.inflight_bytes.saturating_add(bytes);
            class_stats.permits = class_stats.permits.saturating_add(1);
        }
        let (global_queued, global_inflight) =
            (state.global_queued_bytes, state.global_inflight_bytes);
        let (volume_queued, volume_inflight) = {
            let volume = state.volumes.entry(volume_id.clone()).or_default();
            volume.active = volume.active.saturating_add(1);
            volume.inflight_bytes = volume.inflight_bytes.saturating_add(bytes);
            let class_stats = native_io_gateway_class_stats_mut(&mut volume.class_stats, class);
            class_stats.active = class_stats.active.saturating_add(1);
            class_stats.inflight_bytes = class_stats.inflight_bytes.saturating_add(bytes);
            class_stats.permits = class_stats.permits.saturating_add(1);
            (volume.queued_bytes, volume.inflight_bytes)
        };

        if let Some(wait_ns) = wait_ns {
            native_io_gateway_record_wait(state, class, &volume_id, wait_ns);
        }

        if !stats.is_null() {
            unsafe {
                let stats = &*stats;
                stats
                    .direct_io_gateway_permits
                    .fetch_add(1, Ordering::Relaxed);
                native_io_gateway_add_class_permit(stats, class);
                update_atomic_max(
                    &stats.direct_io_gateway_global_inflight_bytes_max,
                    global_inflight as u64,
                );
                update_atomic_max(
                    &stats.direct_io_gateway_volume_inflight_bytes_max,
                    volume_inflight as u64,
                );
                update_atomic_max(
                    &stats.direct_io_gateway_global_queued_bytes_max,
                    global_queued as u64,
                );
                update_atomic_max(
                    &stats.direct_io_gateway_volume_queued_bytes_max,
                    volume_queued as u64,
                );

                if let Some(wait_ns) = wait_ns {
                    stats
                        .direct_io_gateway_waits
                        .fetch_add(1, Ordering::Relaxed);
                    stats
                        .direct_io_gateway_wait_ns
                        .fetch_add(wait_ns, Ordering::Relaxed);
                    native_io_gateway_add_class_wait(stats, class, wait_ns);
                }
            }
        }

        NativeIoGatewayPermit {
            gateway: Some(self),
            class: Some(class),
            volume_id,
            bytes,
            wait_ns: wait_ns.unwrap_or(0),
            acquired_at: Some(Instant::now()),
            acquired_unix_ms: unix_epoch_ms(),
        }
    }

    fn acquire(
        &self,
        class: NativeIoGatewayClass,
        volume_id: &str,
        bytes: usize,
        stats: *const IngestStats,
    ) -> NativeIoGatewayPermit<'_> {
        self.acquire_inner(class, volume_id, bytes, stats, None)
            .expect("unbounded native io gateway acquire unexpectedly timed out")
    }

    fn acquire_with_timeout(
        &self,
        class: NativeIoGatewayClass,
        volume_id: &str,
        bytes: usize,
        stats: *const IngestStats,
        timeout: Duration,
    ) -> Option<NativeIoGatewayPermit<'_>> {
        self.acquire_inner(class, volume_id, bytes, stats, Some(timeout))
    }

    fn acquire_inner(
        &self,
        class: NativeIoGatewayClass,
        volume_id: &str,
        bytes: usize,
        stats: *const IngestStats,
        timeout: Option<Duration>,
    ) -> Option<NativeIoGatewayPermit<'_>> {
        let mut config = native_io_gateway_config();

        // Resolved once per acquire: waiter bookkeeping, the grant and the
        // permit release all use this bucket even if the device registry is
        // updated while we wait or hold the permit.
        let volume_id = native_io_gateway_bucket_for_volume_id(volume_id);
        let bytes = bytes.max(1);
        let wait_start = Instant::now();
        let mut waited = false;
        let mut state = match self.state.lock() {
            Ok(state) => state,
            Err(poisoned) => poisoned.into_inner(),
        };

        loop {
            if waited || timeout.is_some() {
                // Runtime tuning updates gateway atomics while native ingest
                // threads can already be blocked in this loop. Re-read the
                // config after every wake-up so changed limits take effect
                // without waiting for all old waiters to drain under the stale
                // limits they observed initially. Timed waiters reload even when
                // they never fit the queue: their timed-out re-check reads fresh
                // config, and the loop-top can_start must agree with it or a
                // permit that just became available is turned into a segment drop.
                config = native_io_gateway_config();
            }

            if native_io_gateway_can_start(&state, class, &volume_id, bytes, config) {
                if waited {
                    native_io_gateway_dequeue_waiter(&mut state, class, &volume_id, bytes);
                }

                let wait_ns = if waited {
                    Some(duration_to_ns(wait_start.elapsed()))
                } else {
                    None
                };

                return Some(
                    self.grant_locked(&mut state, class, volume_id, bytes, stats, wait_ns),
                );
            }

            if !waited {
                let block_reasons =
                    native_io_gateway_block_reasons(&state, class, &volume_id, bytes, config);

                if native_io_gateway_queue_fits(&state, &volume_id, bytes, config) {
                    native_io_gateway_enqueue_waiter(
                        &mut state,
                        class,
                        &volume_id,
                        bytes,
                        block_reasons,
                    );
                    waited = true;
                }
            }

            state = if let Some(timeout) = timeout {
                let Some(remaining) = timeout.checked_sub(wait_start.elapsed()) else {
                    if waited {
                        native_io_gateway_dequeue_waiter(&mut state, class, &volume_id, bytes);
                        self.condvar.notify_all();
                    }
                    return None;
                };

                match self.condvar.wait_timeout(state, remaining) {
                    Ok((next_state, result)) => {
                        if result.timed_out()
                            && !native_io_gateway_can_start(
                                &next_state,
                                class,
                                &volume_id,
                                bytes,
                                native_io_gateway_config(),
                            )
                        {
                            let mut next_state = next_state;
                            if waited {
                                native_io_gateway_dequeue_waiter(
                                    &mut next_state,
                                    class,
                                    &volume_id,
                                    bytes,
                                );
                                self.condvar.notify_all();
                            }
                            return None;
                        }
                        next_state
                    }
                    Err(poisoned) => {
                        let (next_state, result) = poisoned.into_inner();
                        if result.timed_out()
                            && !native_io_gateway_can_start(
                                &next_state,
                                class,
                                &volume_id,
                                bytes,
                                native_io_gateway_config(),
                            )
                        {
                            let mut next_state = next_state;
                            if waited {
                                native_io_gateway_dequeue_waiter(
                                    &mut next_state,
                                    class,
                                    &volume_id,
                                    bytes,
                                );
                                self.condvar.notify_all();
                            }
                            return None;
                        }
                        next_state
                    }
                }
            } else {
                match self.condvar.wait(state) {
                    Ok(state) => state,
                    Err(poisoned) => poisoned.into_inner(),
                }
            };
        }
    }

    fn try_acquire(
        &self,
        class: NativeIoGatewayClass,
        volume_id: &str,
        bytes: usize,
        stats: *const IngestStats,
    ) -> Option<NativeIoGatewayPermit<'_>> {
        let config = native_io_gateway_config();
        let volume_id = native_io_gateway_bucket_for_volume_id(volume_id);
        let bytes = bytes.max(1);
        let mut state = match self.state.lock() {
            Ok(state) => state,
            Err(poisoned) => poisoned.into_inner(),
        };

        if native_io_gateway_can_start(&state, class, &volume_id, bytes, config) {
            Some(self.grant_locked(&mut state, class, volume_id, bytes, stats, None))
        } else {
            None
        }
    }

    fn release(&self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, held_ns: u64) {
        let mut state = match self.state.lock() {
            Ok(state) => state,
            Err(poisoned) => poisoned.into_inner(),
        };

        state.global_active = state.global_active.saturating_sub(1);
        state.global_inflight_bytes = state.global_inflight_bytes.saturating_sub(bytes);
        {
            let class_stats = native_io_gateway_class_stats_mut(&mut state.class_stats, class);
            class_stats.active = class_stats.active.saturating_sub(1);
            class_stats.inflight_bytes = class_stats.inflight_bytes.saturating_sub(bytes);
            class_stats.releases = class_stats.releases.saturating_add(1);
            class_stats.held_ns = class_stats.held_ns.saturating_add(held_ns);
            class_stats.max_held_ns = class_stats.max_held_ns.max(held_ns);
        }

        if let Some(volume) = state.volumes.get_mut(volume_id) {
            volume.active = volume.active.saturating_sub(1);
            volume.inflight_bytes = volume.inflight_bytes.saturating_sub(bytes);
            let class_stats = native_io_gateway_class_stats_mut(&mut volume.class_stats, class);
            class_stats.active = class_stats.active.saturating_sub(1);
            class_stats.inflight_bytes = class_stats.inflight_bytes.saturating_sub(bytes);
            class_stats.releases = class_stats.releases.saturating_add(1);
            class_stats.held_ns = class_stats.held_ns.saturating_add(held_ns);
            class_stats.max_held_ns = class_stats.max_held_ns.max(held_ns);
        }

        self.condvar.notify_all();
    }

    fn notify_config_changed(&self) {
        self.condvar.notify_all();
    }
}

fn native_io_gateway_add_class_permit(stats: &IngestStats, class: NativeIoGatewayClass) {
    match class {
        NativeIoGatewayClass::ArchiveWrite => {
            stats
                .direct_io_gateway_write_permits
                .fetch_add(1, Ordering::Relaxed);
        }
        NativeIoGatewayClass::ArchiveCommit => {
            stats
                .direct_io_gateway_commit_permits
                .fetch_add(1, Ordering::Relaxed);
        }
        NativeIoGatewayClass::IndexWrite
        | NativeIoGatewayClass::IndexRead
        | NativeIoGatewayClass::DeleteFile
        | NativeIoGatewayClass::DeleteDir
        | NativeIoGatewayClass::RepairBackground
        | NativeIoGatewayClass::PreviewJpeg => {}
    }
}

fn native_io_gateway_add_class_wait(
    stats: &IngestStats,
    class: NativeIoGatewayClass,
    wait_ns: u64,
) {
    match class {
        NativeIoGatewayClass::ArchiveWrite => {
            stats
                .direct_io_gateway_write_waits
                .fetch_add(1, Ordering::Relaxed);
            stats
                .direct_io_gateway_write_wait_ns
                .fetch_add(wait_ns, Ordering::Relaxed);
        }
        NativeIoGatewayClass::ArchiveCommit => {
            stats
                .direct_io_gateway_commit_waits
                .fetch_add(1, Ordering::Relaxed);
            stats
                .direct_io_gateway_commit_wait_ns
                .fetch_add(wait_ns, Ordering::Relaxed);
        }
        NativeIoGatewayClass::IndexWrite
        | NativeIoGatewayClass::IndexRead
        | NativeIoGatewayClass::DeleteFile
        | NativeIoGatewayClass::DeleteDir
        | NativeIoGatewayClass::RepairBackground
        | NativeIoGatewayClass::PreviewJpeg => {}
    }
}

struct NativeIoGatewayPermit<'a> {
    gateway: Option<&'a NativeIoGateway>,
    class: Option<NativeIoGatewayClass>,
    volume_id: String,
    bytes: usize,
    wait_ns: u64,
    acquired_at: Option<Instant>,
    acquired_unix_ms: u64,
}

struct NativeIoGatewayPermitResource {
    permit: Mutex<Option<NativeIoGatewayPermit<'static>>>,
}

#[derive(Debug, Clone)]
struct LiveBufferPayloadHandle {
    id: String,
    bytes: usize,
}

#[derive(Debug, Clone)]
struct SegmentCommitActualResult {
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_id: String,
    payload_ref: String,
    live_buffer_delete_tasks: Vec<actual_index_state::LiveBufferDeleteTask>,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct NativeLiveBufferRingKey {
    volume_id: String,
    camera: String,
}

#[derive(Debug, Clone)]
struct NativeLiveBufferSegmentSlot {
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_id: String,
    payload_ref: String,
}

#[derive(Debug)]
struct LiveBufferPayloadEntry {
    data: Vec<u8>,
    bytes: usize,
}

#[derive(Debug, Default, Clone)]
struct LiveBufferPayloadStats {
    entries: usize,
    bytes: usize,
    puts: u64,
    gets: u64,
    misses: u64,
    releases: u64,
    evictions: u64,
    rejected_puts: u64,
    rejected_bytes: u64,
    max_bytes: usize,
    max_entries: usize,
}

#[derive(Debug)]
struct LiveBufferPayloadStore {
    next_id: u64,
    entries: HashMap<String, LiveBufferPayloadEntry>,
    order: VecDeque<String>,
    bytes: usize,
    puts: u64,
    gets: u64,
    misses: u64,
    releases: u64,
    evictions: u64,
    rejected_puts: u64,
    rejected_bytes: u64,
    max_bytes: usize,
    max_entries: usize,
    last_pressure_warning_at: Option<Instant>,
    last_pressure_warning_evictions: u64,
    last_pressure_warning_rejected_puts: u64,
}

impl LiveBufferPayloadStore {
    fn new() -> Self {
        Self::with_limits(
            env_usize(
                NATIVE_LIVE_BUFFER_MAX_BYTES_ENV,
                NATIVE_LIVE_BUFFER_MAX_BYTES_DEFAULT,
            ),
            env_usize(
                NATIVE_LIVE_BUFFER_MAX_ENTRIES_ENV,
                NATIVE_LIVE_BUFFER_MAX_ENTRIES_DEFAULT,
            ),
        )
    }

    fn with_limits(max_bytes: usize, max_entries: usize) -> Self {
        Self {
            next_id: 1,
            entries: HashMap::new(),
            order: VecDeque::new(),
            bytes: 0,
            puts: 0,
            gets: 0,
            misses: 0,
            releases: 0,
            evictions: 0,
            rejected_puts: 0,
            rejected_bytes: 0,
            max_bytes,
            max_entries,
            last_pressure_warning_at: None,
            last_pressure_warning_evictions: 0,
            last_pressure_warning_rejected_puts: 0,
        }
    }

    fn put(&mut self, data: Vec<u8>) -> Option<LiveBufferPayloadHandle> {
        let bytes = data.len();

        if !self.payload_can_fit(bytes) {
            self.reject_put(bytes);
            self.maybe_log_pressure_warning();
            return None;
        }

        self.prune_for_insert(bytes);

        if !self.payload_insert_fits(bytes) {
            self.reject_put(bytes);
            self.maybe_log_pressure_warning();
            return None;
        }

        let id = format!("lbp:{}", self.next_id);
        self.next_id = self.next_id.saturating_add(1);
        self.puts = self.puts.saturating_add(1);
        self.bytes = self.bytes.saturating_add(bytes);
        if self.limits_enabled() {
            self.order.push_back(id.clone());
        }
        self.entries
            .insert(id.clone(), LiveBufferPayloadEntry { data, bytes });
        self.maybe_log_pressure_warning();
        Some(LiveBufferPayloadHandle { id, bytes })
    }

    fn get(&mut self, id: &str) -> Option<Vec<u8>> {
        self.gets = self.gets.saturating_add(1);
        match self.entries.get(id) {
            Some(entry) => Some(entry.data.clone()),
            None => {
                self.misses = self.misses.saturating_add(1);
                None
            }
        }
    }

    fn release(&mut self, id: &str) -> bool {
        match self.entries.remove(id) {
            Some(entry) => {
                self.releases = self.releases.saturating_add(1);
                self.bytes = self.bytes.saturating_sub(entry.bytes);
                true
            }
            None => false,
        }
    }

    fn stats(&self) -> LiveBufferPayloadStats {
        LiveBufferPayloadStats {
            entries: self.entries.len(),
            bytes: self.bytes,
            puts: self.puts,
            gets: self.gets,
            misses: self.misses,
            releases: self.releases,
            evictions: self.evictions,
            rejected_puts: self.rejected_puts,
            rejected_bytes: self.rejected_bytes,
            max_bytes: self.max_bytes,
            max_entries: self.max_entries,
        }
    }

    fn limits_enabled(&self) -> bool {
        self.max_bytes > 0 || self.max_entries > 0
    }

    fn payload_can_fit(&self, bytes: usize) -> bool {
        self.max_bytes == 0 || bytes <= self.max_bytes
    }

    fn payload_insert_fits(&self, bytes: usize) -> bool {
        let bytes_fit = self.max_bytes == 0 || self.bytes.saturating_add(bytes) <= self.max_bytes;
        let entries_fit =
            self.max_entries == 0 || self.entries.len().saturating_add(1) <= self.max_entries;

        bytes_fit && entries_fit
    }

    fn reject_put(&mut self, bytes: usize) {
        self.rejected_puts = self.rejected_puts.saturating_add(1);
        self.rejected_bytes = self.rejected_bytes.saturating_add(bytes as u64);
    }

    fn prune_for_insert(&mut self, incoming_bytes: usize) {
        if !self.limits_enabled() {
            return;
        }

        loop {
            let over_bytes =
                self.max_bytes > 0 && self.bytes.saturating_add(incoming_bytes) > self.max_bytes;
            let over_entries =
                self.max_entries > 0 && self.entries.len().saturating_add(1) > self.max_entries;

            if !over_bytes && !over_entries {
                break;
            }

            if !self.evict_oldest() {
                break;
            };
        }
    }

    fn evict_oldest(&mut self) -> bool {
        while let Some(id) = self.order.pop_front() {
            if let Some(entry) = self.entries.remove(&id) {
                self.evictions = self.evictions.saturating_add(1);
                self.bytes = self.bytes.saturating_sub(entry.bytes);
                return true;
            }
        }

        false
    }

    fn maybe_log_pressure_warning(&mut self) {
        if !self.pressure_warning_needed() {
            return;
        }

        let now = Instant::now();
        if let Some(previous) = self.last_pressure_warning_at {
            if now.duration_since(previous)
                < Duration::from_secs(NATIVE_LIVE_BUFFER_PRESSURE_WARN_INTERVAL_SECS)
            {
                return;
            }
        }

        eprintln!(
            "sesame_dvr_native live-buffer payload store pressure bytes={} maxBytes={} entries={} maxEntries={} puts={} releases={} evictions={} rejectedPuts={} rejectedBytes={}",
            self.bytes,
            self.max_bytes,
            self.entries.len(),
            self.max_entries,
            self.puts,
            self.releases,
            self.evictions,
            self.rejected_puts,
            self.rejected_bytes
        );

        self.last_pressure_warning_at = Some(now);
        self.last_pressure_warning_evictions = self.evictions;
        self.last_pressure_warning_rejected_puts = self.rejected_puts;
    }

    fn pressure_warning_needed(&self) -> bool {
        self.bytes_near_limit()
            || self.entries_near_limit()
            || self.evictions > self.last_pressure_warning_evictions
            || self.rejected_puts > self.last_pressure_warning_rejected_puts
    }

    fn bytes_near_limit(&self) -> bool {
        self.max_bytes > 0
            && self.bytes
                >= self
                    .max_bytes
                    .saturating_mul(NATIVE_LIVE_BUFFER_PRESSURE_WARN_PERCENT)
                    .saturating_div(100)
                    .max(1)
    }

    fn entries_near_limit(&self) -> bool {
        self.max_entries > 0
            && self.entries.len()
                >= self
                    .max_entries
                    .saturating_mul(NATIVE_LIVE_BUFFER_PRESSURE_WARN_PERCENT)
                    .saturating_div(100)
                    .max(1)
    }
}

static LIVE_BUFFER_PAYLOAD_STORE: Lazy<Mutex<LiveBufferPayloadStore>> =
    Lazy::new(|| Mutex::new(LiveBufferPayloadStore::new()));
static NATIVE_LIVE_BUFFER_SEGMENT_RINGS: Lazy<
    Mutex<HashMap<NativeLiveBufferRingKey, VecDeque<NativeLiveBufferSegmentSlot>>>,
> = Lazy::new(|| Mutex::new(HashMap::new()));

#[derive(Default)]
struct NativeDiskFlowCounters {
    written_bytes_total: AtomicU64,
    archive_written_bytes_total: AtomicU64,
    archive_segments_total: AtomicU64,
    preview_written_bytes_total: AtomicU64,
    preview_files_total: AtomicU64,
}

#[derive(Clone)]
struct NativeArchiveStreamCounter {
    bytes: u64,
    segments: u64,
    last_segment_unix_ms: i64,
    archive_commit_unix_ms: i64,
    volume_id: String,
    path: String,
}

impl Default for NativeArchiveStreamCounter {
    fn default() -> Self {
        Self {
            bytes: 0,
            segments: 0,
            last_segment_unix_ms: -1,
            archive_commit_unix_ms: -1,
            volume_id: String::new(),
            path: String::new(),
        }
    }
}

static NATIVE_DISK_FLOW_COUNTERS: Lazy<NativeDiskFlowCounters> =
    Lazy::new(NativeDiskFlowCounters::default);
static NATIVE_ARCHIVE_STREAM_COUNTERS: Lazy<Mutex<HashMap<String, NativeArchiveStreamCounter>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));

const LIVE_BUFFER_MEMORY_VOLUME_ID: &str = "live-buffer-memory";
const LIVE_BUFFER_DISK_VOLUME_PREFIX: &str = "live-buffer-disk:";

fn live_buffer_volume_id(volume_id: &str) -> bool {
    volume_id == LIVE_BUFFER_MEMORY_VOLUME_ID
        || volume_id.starts_with(LIVE_BUFFER_DISK_VOLUME_PREFIX)
}

fn live_buffer_disk_volume_id(volume_id: &str) -> bool {
    volume_id.starts_with(LIVE_BUFFER_DISK_VOLUME_PREFIX)
}

fn native_disk_flow_record_archive_segment(
    camera: &str,
    volume_id: &str,
    path: &str,
    bytes: u64,
    segment_unix_ms: i64,
) {
    let now_ms = unix_epoch_ms() as i64;

    {
        let mut counters = match NATIVE_ARCHIVE_STREAM_COUNTERS.lock() {
            Ok(counters) => counters,
            Err(poisoned) => poisoned.into_inner(),
        };
        let counter = counters.entry(camera.to_string()).or_default();
        counter.archive_commit_unix_ms = counter.archive_commit_unix_ms.max(now_ms);
        counter.volume_id = volume_id.to_string();
        counter.path = path.to_string();

        if bytes > 0 {
            counter.bytes = counter.bytes.saturating_add(bytes);
            counter.segments = counter.segments.saturating_add(1);
            if segment_unix_ms >= 0 {
                counter.last_segment_unix_ms = counter.last_segment_unix_ms.max(segment_unix_ms);
            }
        }
    }

    if bytes == 0 {
        return;
    }

    NATIVE_DISK_FLOW_COUNTERS
        .written_bytes_total
        .fetch_add(bytes, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .archive_written_bytes_total
        .fetch_add(bytes, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .archive_segments_total
        .fetch_add(1, Ordering::Relaxed);
}

fn native_disk_flow_record_preview_file(bytes: u64) {
    if bytes == 0 {
        return;
    }

    NATIVE_DISK_FLOW_COUNTERS
        .written_bytes_total
        .fetch_add(bytes, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .preview_written_bytes_total
        .fetch_add(bytes, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .preview_files_total
        .fetch_add(1, Ordering::Relaxed);
}

fn native_disk_flow_archive_stream_counter(camera: &str) -> Option<NativeArchiveStreamCounter> {
    let counters = match NATIVE_ARCHIVE_STREAM_COUNTERS.lock() {
        Ok(counters) => counters,
        Err(poisoned) => poisoned.into_inner(),
    };

    counters.get(camera).cloned()
}

fn native_disk_flow_archive_stream_counters() -> Vec<(String, NativeArchiveStreamCounter)> {
    let counters = match NATIVE_ARCHIVE_STREAM_COUNTERS.lock() {
        Ok(counters) => counters,
        Err(poisoned) => poisoned.into_inner(),
    };

    counters
        .iter()
        .map(|(name, counter)| (name.clone(), counter.clone()))
        .collect()
}

fn native_disk_flow_reset() {
    NATIVE_DISK_FLOW_COUNTERS
        .written_bytes_total
        .store(0, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .archive_written_bytes_total
        .store(0, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .archive_segments_total
        .store(0, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .preview_written_bytes_total
        .store(0, Ordering::Relaxed);
    NATIVE_DISK_FLOW_COUNTERS
        .preview_files_total
        .store(0, Ordering::Relaxed);

    match NATIVE_ARCHIVE_STREAM_COUNTERS.lock() {
        Ok(mut counters) => counters.clear(),
        Err(poisoned) => poisoned.into_inner().clear(),
    }
}

fn live_buffer_payload_store_put(data: Vec<u8>) -> Option<LiveBufferPayloadHandle> {
    match LIVE_BUFFER_PAYLOAD_STORE.lock() {
        Ok(mut store) => store.put(data),
        Err(poisoned) => poisoned.into_inner().put(data),
    }
}

fn live_buffer_payload_store_get(id: &str) -> Option<Vec<u8>> {
    match LIVE_BUFFER_PAYLOAD_STORE.lock() {
        Ok(mut store) => store.get(id),
        Err(poisoned) => poisoned.into_inner().get(id),
    }
}

fn live_buffer_payload_store_release(id: &str) -> bool {
    match LIVE_BUFFER_PAYLOAD_STORE.lock() {
        Ok(mut store) => store.release(id),
        Err(poisoned) => poisoned.into_inner().release(id),
    }
}

fn live_buffer_payload_store_stats() -> LiveBufferPayloadStats {
    match LIVE_BUFFER_PAYLOAD_STORE.lock() {
        Ok(store) => store.stats(),
        Err(poisoned) => poisoned.into_inner().stats(),
    }
}

impl NativeIoGatewayPermit<'_> {
    fn wait_ns(&self) -> u64 {
        self.wait_ns
    }
}

impl Drop for NativeIoGatewayPermit<'_> {
    fn drop(&mut self) {
        if let (Some(gateway), Some(class)) = (self.gateway, self.class) {
            let held_ns = self
                .acquired_at
                .map(|started| duration_to_ns(started.elapsed()))
                .unwrap_or(0);
            native_io_gateway_record_phase(
                class,
                self.bytes,
                self.wait_ns,
                held_ns,
                self.acquired_unix_ms,
            );
            gateway.release(class, &self.volume_id, self.bytes, held_ns);
        }
    }
}

fn native_io_gateway_can_start(
    state: &NativeIoGatewayState,
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
    config: NativeIoGatewayConfig,
) -> bool {
    let reasons = native_io_gateway_block_reasons(state, class, volume_id, bytes, config);
    !(reasons.global_active
        || reasons.volume_active
        || reasons.global_bytes
        || reasons.volume_bytes
        || reasons.weighted_priority
        || reasons.archive_write_priority)
}

fn native_io_gateway_block_reasons(
    state: &NativeIoGatewayState,
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
    config: NativeIoGatewayConfig,
) -> NativeIoGatewayBlockReasons {
    let volume = state.volumes.get(volume_id);

    // Weighted priority is intentionally a soft quota, not strict priority:
    // archive packet writes get the largest share, but commit/index/delete
    // classes still receive permits while ingest is continuously queued.
    NativeIoGatewayBlockReasons {
        weighted_priority: native_io_gateway_weighted_priority_blocked(
            state, volume, class, config,
        ),
        archive_write_priority: native_io_gateway_archive_write_priority_blocked(
            state, volume, class, config,
        ),
        global_active: !native_io_gateway_active_fits(
            state.global_active,
            config.global_max_active,
        ),
        volume_active: !native_io_gateway_active_fits(
            volume.map(|volume| volume.active).unwrap_or(0),
            config.volume_max_active,
        ),
        global_bytes: !native_io_gateway_bytes_fit(
            state.global_inflight_bytes,
            bytes,
            config.global_max_inflight_bytes,
        ),
        volume_bytes: !native_io_gateway_bytes_fit(
            volume.map(|volume| volume.inflight_bytes).unwrap_or(0),
            bytes,
            config.volume_max_inflight_bytes,
        ),
    }
}

fn native_io_gateway_active_fits(active: usize, limit: usize) -> bool {
    limit == 0 || active < limit
}

fn native_io_gateway_bytes_fit(current: usize, bytes: usize, limit: usize) -> bool {
    limit == 0 || current == 0 || current.saturating_add(bytes) <= limit
}

fn native_io_gateway_queue_fits(
    state: &NativeIoGatewayState,
    volume_id: &str,
    bytes: usize,
    config: NativeIoGatewayConfig,
) -> bool {
    native_io_gateway_queued_fits(state.global_queued, config.global_max_queued)
        && native_io_gateway_queued_bytes_fit(
            state.global_queued_bytes,
            bytes,
            config.global_max_queued_bytes,
        )
        && native_io_gateway_queued_fits(
            state
                .volumes
                .get(volume_id)
                .map(|volume| volume.queued)
                .unwrap_or(0),
            config.volume_max_queued,
        )
        && native_io_gateway_queued_bytes_fit(
            state
                .volumes
                .get(volume_id)
                .map(|volume| volume.queued_bytes)
                .unwrap_or(0),
            bytes,
            config.volume_max_queued_bytes,
        )
}

fn native_io_gateway_queued_fits(queued: usize, limit: usize) -> bool {
    limit == 0 || queued < limit
}

fn native_io_gateway_queued_bytes_fit(queued_bytes: usize, bytes: usize, limit: usize) -> bool {
    limit == 0 || queued_bytes.saturating_add(bytes) <= limit
}

fn native_io_gateway_weighted_priority_blocked(
    state: &NativeIoGatewayState,
    volume: Option<&NativeIoGatewayVolumeState>,
    class: NativeIoGatewayClass,
    config: NativeIoGatewayConfig,
) -> bool {
    native_io_gateway_weighted_priority_blocked_for(
        &state.class_stats,
        class,
        state.global_active,
        config.global_max_active,
    ) || volume
        .map(|volume| {
            native_io_gateway_weighted_priority_blocked_for(
                &volume.class_stats,
                class,
                volume.active,
                config.volume_max_active,
            )
        })
        .unwrap_or(false)
}

fn native_io_gateway_archive_write_priority_blocked(
    state: &NativeIoGatewayState,
    volume: Option<&NativeIoGatewayVolumeState>,
    class: NativeIoGatewayClass,
    config: NativeIoGatewayConfig,
) -> bool {
    // Commit is not strictly capped: it only yields after its weighted share
    // when archive packet writes are already waiting for the same gate.
    if !matches!(class, NativeIoGatewayClass::ArchiveCommit) {
        return false;
    }

    native_io_gateway_archive_write_priority_blocked_for(
        &state.class_stats,
        state.global_archive_write_waiters,
        state.global_active,
        config.global_max_active,
    ) || volume
        .map(|volume| {
            native_io_gateway_archive_write_priority_blocked_for(
                &volume.class_stats,
                volume.archive_write_waiters,
                volume.active,
                config.volume_max_active,
            )
        })
        .unwrap_or(false)
}

fn native_io_gateway_archive_write_priority_blocked_for(
    stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    archive_write_waiters: usize,
    total_active: usize,
    configured_limit: usize,
) -> bool {
    if archive_write_waiters == 0 {
        return false;
    }

    let active_limit = native_io_gateway_effective_weight_capacity(total_active, configured_limit);
    if active_limit <= 1 {
        return false;
    }

    let total_weight = native_io_gateway_class_weight(NativeIoGatewayClass::ArchiveWrite)
        .saturating_add(native_io_gateway_class_weight(
            NativeIoGatewayClass::ArchiveCommit,
        ));
    if total_weight == 0 {
        return false;
    }

    let current_active =
        native_io_gateway_class_stats_snapshot(stats, NativeIoGatewayClass::ArchiveCommit).active;
    let soft_cap = native_io_gateway_weighted_share(
        active_limit,
        NativeIoGatewayClass::ArchiveCommit,
        total_weight,
    );

    current_active >= soft_cap
}

fn native_io_gateway_weighted_priority_blocked_for(
    stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    class: NativeIoGatewayClass,
    total_active: usize,
    configured_limit: usize,
) -> bool {
    if stats.values().all(|stats| stats.queued == 0) {
        return false;
    }

    let active_limit = native_io_gateway_effective_weight_capacity(total_active, configured_limit);
    if active_limit <= 1 {
        return false;
    }

    let contenders = native_io_gateway_weighted_contenders(stats, class);
    if contenders.len() <= 1 {
        return false;
    }

    let total_weight = contenders
        .iter()
        .map(|class| native_io_gateway_class_weight(*class))
        .sum::<usize>();
    if total_weight == 0 {
        return false;
    }

    let current_active = native_io_gateway_class_stats_snapshot(stats, class).active;
    let current_share = native_io_gateway_weighted_share(active_limit, class, total_weight);

    if current_active < current_share {
        return false;
    }

    contenders.into_iter().any(|other_class| {
        if other_class == class {
            return false;
        }

        // Segment closes (ArchiveCommit) must never be starved by queued index/delete
        // writers: a delayed close stalls the ingest thread and freezes the stream's
        // commit visibility. Commits may only yield to segment payload writes — the
        // dedicated ArchiveWrite-priority rule — not to the weighted fair-share of
        // lower classes (which, once materializer IO is gated, would otherwise queue
        // against commits constantly).
        if class == NativeIoGatewayClass::ArchiveCommit
            && other_class != NativeIoGatewayClass::ArchiveWrite
        {
            return false;
        }

        let other_stats = native_io_gateway_class_stats_snapshot(stats, other_class);
        if other_stats.queued == 0 {
            return false;
        }

        let other_share = native_io_gateway_weighted_share(active_limit, other_class, total_weight);
        other_stats.active < other_share
    })
}

fn native_io_gateway_effective_weight_capacity(
    total_active: usize,
    configured_limit: usize,
) -> usize {
    if configured_limit == 0 {
        total_active.saturating_add(1)
    } else {
        configured_limit
    }
}

fn native_io_gateway_weighted_contenders(
    stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    class: NativeIoGatewayClass,
) -> Vec<NativeIoGatewayClass> {
    let mut contenders = Vec::new();

    for candidate in NativeIoGatewayClass::all() {
        let candidate_stats = native_io_gateway_class_stats_snapshot(stats, candidate);
        if candidate == class || candidate_stats.active > 0 || candidate_stats.queued > 0 {
            contenders.push(candidate);
        }
    }

    contenders
}

fn native_io_gateway_weighted_share(
    active_limit: usize,
    class: NativeIoGatewayClass,
    total_weight: usize,
) -> usize {
    let weight = native_io_gateway_class_weight(class);
    active_limit
        .saturating_mul(weight)
        .saturating_div(total_weight)
        .max(1)
}

fn native_io_gateway_class_weight(class: NativeIoGatewayClass) -> usize {
    match class {
        NativeIoGatewayClass::ArchiveWrite => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT)
        }
        NativeIoGatewayClass::ArchiveCommit => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT)
        }
        NativeIoGatewayClass::IndexWrite => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT)
        }
        NativeIoGatewayClass::IndexRead => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT)
        }
        NativeIoGatewayClass::DeleteFile => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT)
        }
        NativeIoGatewayClass::DeleteDir => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT)
        }
        NativeIoGatewayClass::RepairBackground => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT)
        }
        NativeIoGatewayClass::PreviewJpeg => {
            native_io_gateway_weight_value(&NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT)
        }
    }
}

fn native_io_gateway_weight_value(weight: &AtomicUsize) -> usize {
    weight.load(Ordering::Relaxed).max(1)
}

fn native_io_gateway_enqueue_waiter(
    state: &mut NativeIoGatewayState,
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
    block_reasons: NativeIoGatewayBlockReasons,
) {
    state.global_queued = state.global_queued.saturating_add(1);
    state.global_queued_bytes = state.global_queued_bytes.saturating_add(bytes);
    native_io_gateway_record_enqueue(
        native_io_gateway_class_stats_mut(&mut state.class_stats, class),
        bytes,
        block_reasons,
    );
    let volume = state.volumes.entry(volume_id.to_string()).or_default();
    volume.queued = volume.queued.saturating_add(1);
    volume.queued_bytes = volume.queued_bytes.saturating_add(bytes);
    native_io_gateway_record_enqueue(
        native_io_gateway_class_stats_mut(&mut volume.class_stats, class),
        bytes,
        block_reasons,
    );

    if matches!(class, NativeIoGatewayClass::ArchiveWrite) {
        state.global_archive_write_waiters = state.global_archive_write_waiters.saturating_add(1);
        volume.archive_write_waiters = volume.archive_write_waiters.saturating_add(1);
    }
}

fn native_io_gateway_dequeue_waiter(
    state: &mut NativeIoGatewayState,
    class: NativeIoGatewayClass,
    volume_id: &str,
    bytes: usize,
) {
    state.global_queued = state.global_queued.saturating_sub(1);
    state.global_queued_bytes = state.global_queued_bytes.saturating_sub(bytes);
    {
        let class_stats = native_io_gateway_class_stats_mut(&mut state.class_stats, class);
        class_stats.queued = class_stats.queued.saturating_sub(1);
        class_stats.queued_bytes = class_stats.queued_bytes.saturating_sub(bytes);
    }

    if let Some(volume) = state.volumes.get_mut(volume_id) {
        volume.queued = volume.queued.saturating_sub(1);
        volume.queued_bytes = volume.queued_bytes.saturating_sub(bytes);
        let class_stats = native_io_gateway_class_stats_mut(&mut volume.class_stats, class);
        class_stats.queued = class_stats.queued.saturating_sub(1);
        class_stats.queued_bytes = class_stats.queued_bytes.saturating_sub(bytes);

        if matches!(class, NativeIoGatewayClass::ArchiveWrite) {
            volume.archive_write_waiters = volume.archive_write_waiters.saturating_sub(1);
        }
    }

    if matches!(class, NativeIoGatewayClass::ArchiveWrite) {
        state.global_archive_write_waiters = state.global_archive_write_waiters.saturating_sub(1);
    }
}

fn native_io_gateway_record_enqueue(
    stats: &mut NativeIoGatewayClassState,
    bytes: usize,
    block_reasons: NativeIoGatewayBlockReasons,
) {
    stats.queued = stats.queued.saturating_add(1);
    stats.queued_bytes = stats.queued_bytes.saturating_add(bytes);
    if block_reasons.global_active {
        stats.blocked_by_global_active = stats.blocked_by_global_active.saturating_add(1);
    }
    if block_reasons.volume_active {
        stats.blocked_by_volume_active = stats.blocked_by_volume_active.saturating_add(1);
    }
    if block_reasons.global_bytes {
        stats.blocked_by_global_bytes = stats.blocked_by_global_bytes.saturating_add(1);
    }
    if block_reasons.volume_bytes {
        stats.blocked_by_volume_bytes = stats.blocked_by_volume_bytes.saturating_add(1);
    }
    if block_reasons.weighted_priority {
        stats.blocked_by_weighted_priority = stats.blocked_by_weighted_priority.saturating_add(1);
    }
    if block_reasons.archive_write_priority {
        stats.blocked_by_archive_write_priority =
            stats.blocked_by_archive_write_priority.saturating_add(1);
    }
}

fn native_io_gateway_record_wait(
    state: &mut NativeIoGatewayState,
    class: NativeIoGatewayClass,
    volume_id: &str,
    wait_ns: u64,
) {
    {
        let class_stats = native_io_gateway_class_stats_mut(&mut state.class_stats, class);
        class_stats.waits = class_stats.waits.saturating_add(1);
        class_stats.wait_ns = class_stats.wait_ns.saturating_add(wait_ns);
        class_stats.max_wait_ns = class_stats.max_wait_ns.max(wait_ns);
    }

    if let Some(volume) = state.volumes.get_mut(volume_id) {
        let class_stats = native_io_gateway_class_stats_mut(&mut volume.class_stats, class);
        class_stats.waits = class_stats.waits.saturating_add(1);
        class_stats.wait_ns = class_stats.wait_ns.saturating_add(wait_ns);
        class_stats.max_wait_ns = class_stats.max_wait_ns.max(wait_ns);
    }
}

fn native_io_gateway_class_stats_mut(
    stats: &mut HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    class: NativeIoGatewayClass,
) -> &mut NativeIoGatewayClassState {
    stats.entry(class).or_default()
}

fn native_io_gateway_class_stats_snapshot(
    stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>,
    class: NativeIoGatewayClass,
) -> NativeIoGatewayClassState {
    stats.get(&class).cloned().unwrap_or_default()
}

fn native_io_gateway_observe_segment_duration_ms(duration_seconds: f64) {
    if !duration_seconds.is_finite() || duration_seconds <= 0.0 {
        return;
    }

    let duration_ms = (duration_seconds * 1_000.0).round() as u64;
    let duration_ms = duration_ms.clamp(
        NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MIN,
        NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MAX,
    );
    NATIVE_IO_GATEWAY_PHASE_WINDOW_MS.store(duration_ms, Ordering::Relaxed);
}

fn native_io_gateway_phase_window_ms() -> u64 {
    NATIVE_IO_GATEWAY_PHASE_WINDOW_MS
        .load(Ordering::Relaxed)
        .clamp(
            NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MIN,
            NATIVE_IO_GATEWAY_PHASE_WINDOW_MS_MAX,
        )
}

fn native_io_gateway_record_phase(
    class: NativeIoGatewayClass,
    bytes: usize,
    wait_ns: u64,
    held_ns: u64,
    acquired_unix_ms: u64,
) {
    let Some(buckets) = native_io_gateway_phase_buckets(class) else {
        return;
    };

    let window_ms = native_io_gateway_phase_window_ms();
    let phase_ms = acquired_unix_ms % window_ms;
    let bucket_index = ((phase_ms as usize).saturating_mul(NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT)
        / window_ms as usize)
        .min(NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT - 1);
    let bucket = &buckets[bucket_index];
    bucket.permits.fetch_add(1, Ordering::Relaxed);
    if wait_ns > 0 {
        bucket.waits.fetch_add(1, Ordering::Relaxed);
    }
    bucket.bytes.fetch_add(bytes as u64, Ordering::Relaxed);
    bucket.wait_ns.fetch_add(wait_ns, Ordering::Relaxed);
    bucket.held_ns.fetch_add(held_ns, Ordering::Relaxed);
}

fn native_io_gateway_phase_buckets(
    class: NativeIoGatewayClass,
) -> Option<&'static [NativeIoGatewayPhaseBucket; NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT]> {
    match class {
        NativeIoGatewayClass::ArchiveWrite => Some(&*NATIVE_IO_GATEWAY_ARCHIVE_WRITE_PHASE_BUCKETS),
        NativeIoGatewayClass::ArchiveCommit => {
            Some(&*NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_PHASE_BUCKETS)
        }
        NativeIoGatewayClass::IndexWrite
        | NativeIoGatewayClass::IndexRead
        | NativeIoGatewayClass::DeleteFile
        | NativeIoGatewayClass::DeleteDir
        | NativeIoGatewayClass::RepairBackground
        | NativeIoGatewayClass::PreviewJpeg => None,
    }
}

enum RawFileIoJob {
    Pwrite {
        request_id: u64,
        pid: LocalPid,
        path: String,
        writes: Vec<(u64, Vec<u8>)>,
    },
    PwriteBatch {
        request_id: u64,
        pid: LocalPid,
        batch: Vec<(String, Vec<(u64, Vec<u8>)>)>,
    },
    RmBatch {
        request_id: u64,
        pid: LocalPid,
        paths: Vec<String>,
        recursive: bool,
    },
    RetentionDeleteBatch {
        request_id: u64,
        pid: LocalPid,
        tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
        hidx_actual_tail_ttl_ms: i64,
        cidx_actual_ttl_ms: i64,
    },
}

// Two service tiers in one pool. Latency jobs (writeback pwrites on the
// segment-close path) must never queue behind bulk work (retention delete
// batches, rm batches: hundreds of unlinks against possibly saturated
// disks). Workers always drain the latency queue first and take bulk jobs
// only while fewer than the bulk cap are already running.
struct RawFileIoTwoTierQueues<T> {
    latency: VecDeque<T>,
    bulk: VecDeque<T>,
    bulk_in_flight: usize,
}

impl<T> RawFileIoTwoTierQueues<T> {
    fn new() -> Self {
        Self {
            latency: VecDeque::new(),
            bulk: VecDeque::new(),
            bulk_in_flight: 0,
        }
    }

    // The pop decision: latency first; bulk only under the cap. The cap is
    // a closure so the (registry-reading) computation only runs when a bulk
    // pop is actually considered. The bool in the result marks a bulk job so
    // the worker can release its slot.
    fn pop_next(&mut self, bulk_cap: impl FnOnce() -> usize) -> Option<(T, bool)> {
        if let Some(job) = self.latency.pop_front() {
            return Some((job, false));
        }
        if self.bulk.is_empty() {
            return None;
        }
        if self.bulk_in_flight < bulk_cap().max(1) {
            if let Some(job) = self.bulk.pop_front() {
                self.bulk_in_flight = self.bulk_in_flight.saturating_add(1);
                return Some((job, true));
            }
        }
        None
    }

    fn release_bulk(&mut self) {
        self.bulk_in_flight = self.bulk_in_flight.saturating_sub(1);
    }
}

struct RawFileIoWorkerPool {
    queues: Arc<(Mutex<RawFileIoTwoTierQueues<RawFileIoJob>>, Condvar)>,
    worker_count: usize,
    live_workers: Arc<AtomicUsize>,
}

impl RawFileIoWorkerPool {
    fn new() -> Self {
        let queues = Arc::new((
            Mutex::new(RawFileIoTwoTierQueues::new()),
            Condvar::new(),
        ));
        let worker_count = raw_file_io_worker_count();
        let live_workers = Arc::new(AtomicUsize::new(0));

        for index in 0..worker_count {
            let queues = Arc::clone(&queues);
            let worker_live = Arc::clone(&live_workers);
            let spawned = thread::Builder::new()
                .name(format!("sesame-raw-file-io-{index}"))
                .stack_size(NIF_THREAD_STACK_SIZE)
                .spawn(move || {
                    raw_file_io_worker_loop(queues, worker_count);
                    // Only reached if the loop somehow exits (it should not):
                    // keep the liveness count honest so enqueue can fail fast
                    // instead of blackholing jobs into a dead pool.
                    worker_live.fetch_sub(1, Ordering::Relaxed);
                });
            if spawned.is_ok() {
                live_workers.fetch_add(1, Ordering::Relaxed);
            }
        }

        Self {
            queues,
            worker_count,
            live_workers,
        }
    }

    fn enqueue(&self, job: RawFileIoJob) -> Result<(), ()> {
        if self.live_workers.load(Ordering::Relaxed) == 0 {
            // No worker will ever pop this: fail fast like the old mpsc
            // SendError did, so callers get eio instead of a 120s timeout.
            return Err(());
        }
        let bulk = raw_file_io_job_is_bulk(&job);
        let (queues, condvar) = &*self.queues;
        let mut queues = match queues.lock() {
            Ok(queues) => queues,
            Err(poisoned) => poisoned.into_inner(),
        };
        if bulk {
            queues.bulk.push_back(job);
        } else {
            queues.latency.push_back(job);
        }
        drop(queues);
        if bulk {
            // Bulk admission depends on the cap: a single woken worker might
            // be unable to take the job, so wake everyone to recheck.
            condvar.notify_all();
        } else {
            // Latency jobs are never gated: any single waiter can take one.
            // notify_one keeps the segment-close hot path from thundering
            // the whole pool awake per pwrite.
            condvar.notify_one();
        }
        Ok(())
    }

    // Wakes sleeping workers to re-read the bulk cap. Called after volume
    // registration changes the device registry: a raised cap can make queued
    // bulk jobs poppable without any new enqueue arriving.
    fn kick(&self) {
        self.queues.1.notify_all();
    }
}

fn raw_file_io_job_is_bulk(job: &RawFileIoJob) -> bool {
    matches!(
        job,
        RawFileIoJob::RmBatch { .. } | RawFileIoJob::RetentionDeleteBatch { .. }
    )
}

// How many pool workers may run bulk jobs at once. One delete stream per
// physical disk is the useful parallelism ceiling on HDDs (more just seek-
// thrashes), so the cap follows the st_dev registry and adapts to remounts;
// half the pool is always reserved for latency work. Before the first volume
// registration the registry is empty — fall back to a quarter of the pool.
fn raw_file_io_bulk_worker_cap(worker_count: usize) -> usize {
    let ceiling = (worker_count / 2).max(1);
    if let Some(configured) = *RAW_FILE_IO_BULK_WORKERS_OVERRIDE {
        // Explicit override wins over the device formula but must leave at
        // least one worker for latency jobs.
        return configured.clamp(1, worker_count.saturating_sub(1).max(1));
    }

    let devices = native_io_gateway_registered_device_count();
    if devices == 0 {
        (worker_count / 4).max(1)
    } else {
        devices.min(ceiling)
    }
}

static RAW_FILE_IO_BULK_WORKERS_OVERRIDE: Lazy<Option<usize>> = Lazy::new(|| {
    std::env::var(RAW_FILE_IO_BULK_WORKERS_ENV)
        .ok()
        .and_then(|value| value.trim().parse::<usize>().ok())
        .filter(|value| *value > 0)
});

fn native_io_gateway_registered_device_count() -> usize {
    let devices = NATIVE_IO_GATEWAY_VOLUME_DEVICES
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    devices
        .values()
        .map(|device| device.bucket_key.as_str())
        .collect::<std::collections::HashSet<_>>()
        .len()
}

fn raw_file_io_worker_count() -> usize {
    std::env::var(RAW_FILE_IO_WORKERS_ENV)
        .ok()
        .and_then(|value| value.trim().parse::<usize>().ok())
        .filter(|value| *value > 0)
        .unwrap_or(RAW_FILE_IO_WORKERS_DEFAULT)
        .min(RAW_FILE_IO_WORKERS_MAX)
}

// Releases a bulk admission slot even when the job panics: a leaked slot
// would permanently shrink (at cap=1: wedge) the bulk tier.
struct RawFileIoBulkSlotGuard<'a> {
    queues: &'a Mutex<RawFileIoTwoTierQueues<RawFileIoJob>>,
    condvar: &'a Condvar,
}

impl Drop for RawFileIoBulkSlotGuard<'_> {
    fn drop(&mut self) {
        let mut guard = match self.queues.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        guard.release_bulk();
        drop(guard);
        self.condvar.notify_all();
    }
}

fn raw_file_io_worker_loop(
    queues: Arc<(Mutex<RawFileIoTwoTierQueues<RawFileIoJob>>, Condvar)>,
    worker_count: usize,
) {
    let (queues, condvar) = &*queues;
    loop {
        let (job, bulk) = {
            let mut guard = match queues.lock() {
                Ok(guard) => guard,
                Err(poisoned) => poisoned.into_inner(),
            };
            loop {
                // The cap closure is re-evaluated on every bulk-pop attempt:
                // the device registry changes with remounts and the first
                // registration. Latency pops never pay for it.
                if let Some(next) =
                    guard.pop_next(|| raw_file_io_bulk_worker_cap(worker_count))
                {
                    break next;
                }
                guard = match condvar.wait(guard) {
                    Ok(guard) => guard,
                    Err(poisoned) => poisoned.into_inner(),
                };
            }
        };

        let _slot_guard = bulk.then(|| RawFileIoBulkSlotGuard { queues, condvar });

        // A panicking job must cost neither the worker thread nor (via the
        // guard above) the bulk admission slot.
        let job_result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            raw_file_io_run_job(job);
        }));
        if job_result.is_err() {
            RAW_FILE_IO_JOB_PANICS.fetch_add(1, Ordering::Relaxed);
        }
    }
}

static RAW_FILE_IO_JOB_PANICS: AtomicU64 = AtomicU64::new(0);

fn raw_file_io_run_job(job: RawFileIoJob) {
    match job {
        RawFileIoJob::Pwrite {
            request_id,
            pid,
            path,
            writes,
        } => {
            let result = raw_file_pwrite_owned(&path, writes);
            raw_file_io_send_result(pid, request_id, result);
        }
        RawFileIoJob::PwriteBatch {
            request_id,
            pid,
            batch,
        } => {
            let result = raw_file_pwrite_batch_owned(batch);
            raw_file_io_send_result(pid, request_id, result);
        }
        RawFileIoJob::RmBatch {
            request_id,
            pid,
            paths,
            recursive,
        } => {
            let result = raw_file_rm_batch_owned(paths, recursive);
            raw_file_io_send_rm_batch_result(pid, request_id, result);
        }
        RawFileIoJob::RetentionDeleteBatch {
            request_id,
            pid,
            tasks,
            hidx_actual_tail_ttl_ms,
            cidx_actual_ttl_ms,
        } => {
            raw_file_io_send_retention_delete_batch_result(
                pid,
                request_id,
                tasks,
                hidx_actual_tail_ttl_ms,
                cidx_actual_ttl_ms,
            );
        }
    }
}

fn raw_file_io_send_result(pid: LocalPid, request_id: u64, result: std::io::Result<()>) {
    let mut env = OwnedEnv::new();
    let _ = env.send_and_clear(&pid, |env| {
        (
            atoms::sesame_dvr_raw_file_io_result(),
            request_id,
            raw_file_io_result_term(env, result),
        )
            .encode(env)
    });
}

fn raw_file_io_send_rm_batch_result(
    pid: LocalPid,
    request_id: u64,
    result: Result<(), (String, std::io::Error)>,
) {
    let mut env = OwnedEnv::new();
    let _ = env.send_and_clear(&pid, |env| {
        let result_term = raw_file_rm_batch_result_term(env, result);

        (
            atoms::sesame_dvr_raw_file_io_result(),
            request_id,
            result_term,
        )
            .encode(env)
    });
}

fn raw_file_io_send_retention_delete_batch_result(
    pid: LocalPid,
    request_id: u64,
    tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) {
    let mut env = OwnedEnv::new();
    let _ = env.send_and_clear(&pid, |env| {
        let result_term = actual_index_retention_delete_batch_result_term(
            env,
            tasks,
            hidx_actual_tail_ttl_ms,
            cidx_actual_ttl_ms,
        );

        (
            atoms::sesame_dvr_raw_file_io_result(),
            request_id,
            result_term,
        )
            .encode(env)
    });
}

fn actual_index_retention_delete_batch_result_term<'a>(
    env: Env<'a>,
    tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> Term<'a> {
    let (marked, failures) = actual_index_retention_delete_batch_run(
        env,
        tasks,
        hidx_actual_tail_ttl_ms,
        cidx_actual_ttl_ms,
    );

    (atoms::ok(), marked, failures).encode(env)
}

fn raw_file_pwrite_owned(path: &str, writes: Vec<(u64, Vec<u8>)>) -> std::io::Result<()> {
    fs::OpenOptions::new()
        .write(true)
        .open(path)
        .and_then(|mut file| {
            for (offset, payload) in writes {
                raw_file_write_all_at(&mut file, offset, &payload)?;
            }

            Ok(())
        })
}

fn raw_file_pwrite_batch_owned(batch: Vec<(String, Vec<(u64, Vec<u8>)>)>) -> std::io::Result<()> {
    for (path, writes) in batch {
        raw_file_pwrite_owned(&path, writes)?;
    }

    Ok(())
}

fn raw_file_rm_batch_owned(
    paths: Vec<String>,
    recursive: bool,
) -> Result<(), (String, std::io::Error)> {
    for path in paths {
        let result = raw_file_rm_path(&path, recursive);

        if let Err(error) = result {
            return Err((path, error));
        }
    }

    Ok(())
}

fn raw_file_rm_path(path: &str, recursive: bool) -> std::io::Result<()> {
    if recursive {
        raw_file_remove_tree(path).map(|_status| ())
    } else {
        match fs::remove_file(path) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(error) => Err(error),
        }
    }
}

const CIDX_VERSION: u16 = 1;
const CIDX_HEADER_SIZE: usize = 65_536;
const CIDX_HEADER_A_OFFSET: usize = 0;
const CIDX_HEADER_B_OFFSET: usize = CIDX_HEADER_SIZE;
const CIDX_BLOCKS_OFFSET: usize = CIDX_HEADER_SIZE * 2;
const CIDX_BLOCK_SIZE: usize = 1_024;
const CIDX_TABLE_ENTRY_SIZE: usize = 64;
const CIDX_COVERAGE_SECONDS: usize = 3_600;
const CIDX_COVERAGE_BITMAP_BYTES: usize = CIDX_COVERAGE_SECONDS / 8;
const CIDX_NIL_I64: i64 = -1;
const CIDX_STATE_EMPTY: u8 = 0;
const CIDX_STATE_PRESENT: u8 = 1;
const CIDX_STATE_DELETED: u8 = 2;
const CIDX_DEFAULT_RETENTION_HOURS: u32 = 72;
const CIDX_MAX_CAPACITY: u32 =
    ((CIDX_HEADER_SIZE - CIDX_HEADER_PREFIX_BYTES - 4) / CIDX_TABLE_ENTRY_SIZE) as u32;
const CIDX_HEADER_MAGIC: &[u8] = b"SESAME_CIDX_HDR1";
const CIDX_BLOCK_MAGIC: &[u8] = b"SESAME_CIDX_BLK1";
const CIDX_HEADER_PREFIX_BYTES: usize =
    16 + 2 + 2 + 8 + 4 + 4 + 4 + 8 + 8 + 8 + 8 + 8 + 4 + 8 + 8 + 4 + 4 + 4 + 4;
const CIDX_BLOCK_BODY_BYTES: usize =
    16 + 2 + 1 + 1 + 8 + 8 + 8 + 8 + 8 + 4 + 8 + 1 + 4 + CIDX_COVERAGE_BITMAP_BYTES;

pub(crate) type CidxNativeRange = (f64, f64);
pub(crate) type CidxNativeUpdatePayload =
    (u64, i64, i64, i64, u32, u64, bool, Vec<CidxNativeRange>);
pub(crate) type CidxNativeUpdate = (String, CidxNativeUpdatePayload);
type CidxNativeTableEntryTerm = ((u8, u32, i64, u64), (u32, i64, i64, i64), (u32, bool, u64));
type CidxNativeHeaderTerm = (
    (u16, u64, u32, u32),
    (i64, i64, u32),
    Vec<CidxNativeTableEntryTerm>,
);

#[derive(Clone)]
pub(crate) struct CidxNativeRequest {
    pub(crate) path: String,
    pub(crate) _volume_id: String,
    pub(crate) _camera: String,
    pub(crate) _writer_id: String,
    pub(crate) deleted_hour_keys: Vec<String>,
    pub(crate) updates: Vec<CidxNativeUpdate>,
    pub(crate) disk_header: Option<CidxHeader>,
}

type CidxNativeIntent = (
    (String, String, String, String, String),
    (bool, i64),
    Vec<String>,
    Vec<CidxNativeUpdate>,
);

type CidxIntentMetaTerm = (
    (String, String, String, String, String),
    (bool, i64),
    (u32, u32),
);

#[derive(Clone)]
struct CidxIntentMeta {
    path: String,
    volume_id: String,
    volume_root: String,
    camera: String,
    writer_id: String,
    skip_volume_index: bool,
    queued_ms: i64,
}

#[derive(Clone)]
struct CidxIntentGroup {
    meta: CidxIntentMeta,
    deleted: HashMap<String, i64>,
    updates: HashMap<String, (CidxNativeUpdate, i64)>,
}

struct CidxIntentFlushWork {
    by_volume: HashMap<String, VecDeque<CidxIntentGroup>>,
    volume_order: Vec<String>,
    active_by_volume: HashMap<String, usize>,
    remaining: usize,
    max_workers_per_volume: usize,
    cursor: usize,
}

#[derive(Default)]
struct CidxIntentQueue {
    groups: HashMap<String, CidxIntentGroup>,
    enqueue_calls: u64,
    enqueued_groups: u64,
    enqueued_upserts: u64,
    enqueued_deletes: u64,
    coalesced_groups: u64,
    replaced_upserts: u64,
    flush_calls: u64,
    flushed_groups: u64,
    flushed_upserts: u64,
    flushed_deletes: u64,
    failed_groups: u64,
}

#[derive(Clone, Copy, Default)]
struct CidxIntentStats {
    pending_groups: usize,
    pending_hours: usize,
    pending_upserts: usize,
    pending_deletes: usize,
    oldest_queued_ms: i64,
    enqueue_calls: u64,
    enqueued_groups: u64,
    enqueued_upserts: u64,
    enqueued_deletes: u64,
    coalesced_groups: u64,
    replaced_upserts: u64,
    flush_calls: u64,
    flushed_groups: u64,
    flushed_upserts: u64,
    flushed_deletes: u64,
    failed_groups: u64,
}

static CIDX_INTENT_QUEUE: Lazy<Mutex<CidxIntentQueue>> =
    Lazy::new(|| Mutex::new(CidxIntentQueue::default()));
static PREVIEW_INTENT_QUEUE: Lazy<Mutex<PreviewIntentQueue>> =
    Lazy::new(|| Mutex::new(PreviewIntentQueue::default()));
static PREVIEW_COMMIT_ATTEMPTS: Lazy<Mutex<HashMap<String, PreviewCommitAttempt>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static NATIVE_PIDX_MATERIALIZER_RUNNING: AtomicBool = AtomicBool::new(false);
static NATIVE_PIDX_MATERIALIZER_LAST_TRIGGER_MS: AtomicI64 = AtomicI64::new(0);
static HIDX_ACTUAL_HEADERS: Lazy<Mutex<HashMap<String, HidxHeader>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static HIDX_INTENT_QUEUE: Lazy<Mutex<HidxIntentQueue>> =
    Lazy::new(|| Mutex::new(HidxIntentQueue::default()));

type PreviewIntentTerm = (
    (String, String, String, String, String),
    (String, String, String, String),
    (String, String, String, String),
    (i64, f64, u32, bool, i64),
);

type PreviewIntentMetaTerm = ((String, String, String, i64), (String, String, String));

#[derive(Clone)]
struct PreviewNativeIntent {
    camera: String,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    segment_path: String,
    hour_key: String,
    preview_dir: String,
    hour_pidx_path: String,
    camera_pidx_path: String,
    jpg_path: String,
    mp4_path: String,
    jpg_settings_hash: String,
    mp4_settings_hash: String,
    unix_ms: i64,
    preview_duration: f64,
    jpeg_width: u32,
    overwrite: bool,
    queued_ms: i64,
    attempts: u32,
}

struct PreviewIntentFlushWork {
    by_volume: HashMap<String, VecDeque<PreviewNativeIntent>>,
    volume_order: Vec<String>,
    active_by_volume: HashMap<String, usize>,
    remaining: usize,
    max_workers_per_volume: usize,
    cursor: usize,
}

#[derive(Default)]
struct PreviewIntentQueue {
    intents: HashMap<String, PreviewNativeIntent>,
    enqueue_calls: u64,
    enqueued_jobs: u64,
    coalesced_jobs: u64,
    flush_calls: u64,
    flushed_jobs: u64,
    generated_jpg: u64,
    generated_mp4: u64,
    indexed_hour: u64,
    indexed_camera: u64,
    failed_jobs: u64,
    failed_jpg: u64,
    failed_mp4: u64,
    failed_index: u64,
    retried_jobs: u64,
    dropped_jobs: u64,
    dropped_jpg: u64,
    dropped_mp4: u64,
    dropped_index: u64,
}

#[derive(Clone, Copy)]
struct PreviewCommitAttempt {
    latest_key: i64,
    phase_bucket: i64,
}

#[derive(Clone, Copy, Default)]
struct PreviewIntentStats {
    pending_jobs: usize,
    oldest_queued_ms: i64,
    enqueue_calls: u64,
    enqueued_jobs: u64,
    coalesced_jobs: u64,
    flush_calls: u64,
    flushed_jobs: u64,
    generated_jpg: u64,
    generated_mp4: u64,
    indexed_hour: u64,
    indexed_camera: u64,
    failed_jobs: u64,
    failed_jpg: u64,
    failed_mp4: u64,
    failed_index: u64,
    retried_jobs: u64,
    dropped_jobs: u64,
    dropped_jpg: u64,
    dropped_mp4: u64,
    dropped_index: u64,
    max_workers: usize,
    max_workers_per_volume: usize,
    max_retries: usize,
}

#[derive(Default)]
struct PreviewProcessStats {
    generated_jpg: u64,
    generated_mp4: u64,
    indexed_hour: u64,
    indexed_camera: u64,
    failed_jpg: u64,
    failed_mp4: u64,
    failed_index: u64,
    generated_files: Vec<PreviewGeneratedFact>,
}

struct PreviewProcessError {
    stats: PreviewProcessStats,
    reason: String,
}

#[derive(Clone)]
struct PreviewGeneratedFile {
    format: &'static str,
    path: String,
    settings_hash: String,
    size: u64,
    mtime: i64,
}

#[derive(Clone)]
struct PreviewGeneratedFact {
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    unix_ms: i64,
    format: String,
    source_segment_path: String,
    settings_hash: String,
    size: u64,
    mtime: i64,
}

#[derive(Clone)]
pub(crate) struct CidxHeader {
    pub(crate) slot: u16,
    pub(crate) generation: u64,
    pub(crate) capacity: u32,
    pub(crate) retention_hours: u32,
    pub(crate) created_at_unix: i64,
    pub(crate) updated_at_unix: i64,
    pub(crate) flags: u32,
    pub(crate) table: CidxTable,
}

#[derive(Clone)]
pub(crate) struct CidxTableEntry {
    pub(crate) state: u8,
    pub(crate) block_index: u32,
    pub(crate) epoch_hour: i64,
    pub(crate) hour_generation: u64,
    pub(crate) block_crc: u32,
    pub(crate) from_unix_ms: i64,
    pub(crate) to_unix_ms: i64,
    pub(crate) latest_segment_unix_ms: i64,
    pub(crate) segment_count: u32,
    pub(crate) retention_pending: bool,
    pub(crate) bytes: u64,
}

#[derive(Clone, Default)]
pub(crate) struct CidxTable {
    entries: Vec<CidxTableSlot>,
}

#[derive(Clone)]
pub(crate) struct CidxTableSlot {
    slot: u32,
    entry: CidxTableEntry,
}

impl CidxTable {
    fn empty() -> Self {
        Self {
            entries: Vec::new(),
        }
    }

    fn from_dense(entries: Vec<CidxTableEntry>) -> Self {
        let mut table = Self::empty();
        for (slot, entry) in entries.into_iter().enumerate() {
            let Ok(slot) = u32::try_from(slot) else {
                continue;
            };
            if !cidx_is_canonical_empty_table_entry(slot, &entry) {
                table.entries.push(CidxTableSlot { slot, entry });
            }
        }
        table.entries.sort_by_key(|entry| entry.slot);
        table.entries.dedup_by_key(|entry| entry.slot);
        table
    }

    pub(crate) fn heap_bytes(&self) -> u64 {
        (std::mem::size_of::<Self>()
            + self
                .entries
                .capacity()
                .saturating_mul(std::mem::size_of::<CidxTableSlot>())) as u64
    }

    fn iter_slots(&self) -> impl Iterator<Item = (u32, &CidxTableEntry)> {
        self.entries.iter().map(|entry| (entry.slot, &entry.entry))
    }

    fn iter_entries(&self) -> impl Iterator<Item = &CidxTableEntry> {
        self.entries.iter().map(|entry| &entry.entry)
    }

    fn dense_entries(&self, capacity: u32) -> Vec<CidxTableEntry> {
        let mut dense = Vec::with_capacity(capacity as usize);
        let mut entries = self.entries.iter().peekable();
        for slot in 0..capacity {
            let entry = match entries.peek() {
                Some(table_slot) if table_slot.slot == slot => {
                    let entry = table_slot.entry.clone();
                    entries.next();
                    entry
                }
                _ => cidx_empty_table_entry(slot),
            };
            dense.push(entry);
        }
        dense
    }

    fn get(&self, slot: usize) -> Option<&CidxTableEntry> {
        let slot = u32::try_from(slot).ok()?;
        self.entries
            .binary_search_by_key(&slot, |entry| entry.slot)
            .ok()
            .and_then(|index| self.entries.get(index).map(|entry| &entry.entry))
    }

    fn set(&mut self, slot: u32, entry: CidxTableEntry) {
        match self.entries.binary_search_by_key(&slot, |entry| entry.slot) {
            Ok(index) => {
                if cidx_is_canonical_empty_table_entry(slot, &entry) {
                    self.entries.remove(index);
                } else if let Some(existing) = self.entries.get_mut(index) {
                    existing.entry = entry;
                }
            }
            Err(index) => {
                if !cidx_is_canonical_empty_table_entry(slot, &entry) {
                    self.entries.insert(index, CidxTableSlot { slot, entry });
                }
            }
        }
    }
}

pub(crate) struct CidxSnapshot {
    pub generation: u64,
    pub header: CidxHeader,
    pub entries: Vec<CidxSnapshotEntry>,
}

#[derive(Clone)]
pub(crate) struct CidxSnapshotEntry {
    pub hour_key: String,
    pub generation: u64,
    pub from_unix_ms: Option<i64>,
    pub to_unix_ms: Option<i64>,
    pub segment_count: u64,
    pub bytes: u64,
}

struct CidxBlock {
    epoch_hour: i64,
    generation: u64,
    from_unix_ms: i64,
    to_unix_ms: i64,
    latest_segment_unix_ms: i64,
    segment_count: u32,
    bytes: u64,
    retention_pending: bool,
    coverage_bitmap: [u8; CIDX_COVERAGE_BITMAP_BYTES],
}

#[derive(Default)]
struct CidxPatchStats {
    added_hours: u32,
    updated_hours: u32,
    deleted_hours: u32,
    upserted_hours: u32,
    patched_blocks: u32,
    written_bytes: u64,
}

fn cidx_patch_batch_owned(requests: Vec<CidxNativeRequest>) -> Vec<Result<CidxPatchResult, Atom>> {
    requests.into_iter().map(cidx_patch_one_owned).collect()
}

fn cidx_intent_key(path: &str, volume_id: &str, camera: &str, writer_id: &str) -> String {
    format!("{path}\0{volume_id}\0{camera}\0{writer_id}")
}

fn cidx_intent_enqueue_owned(intent: CidxNativeIntent) {
    let (
        (path, volume_id, volume_root, camera, writer_id),
        (skip_volume_index, queued_ms),
        deleted_hour_keys,
        updates,
    ) = intent;

    let key = cidx_intent_key(&path, &volume_id, &camera, &writer_id);
    let incoming_deletes = deleted_hour_keys.len() as u64;
    let incoming_upserts = updates.len() as u64;
    let mut queue = CIDX_INTENT_QUEUE.lock().unwrap();
    let new_group = !queue.groups.contains_key(&key);
    queue.enqueue_calls = queue.enqueue_calls.saturating_add(1);
    queue.enqueued_upserts = queue.enqueued_upserts.saturating_add(incoming_upserts);
    queue.enqueued_deletes = queue.enqueued_deletes.saturating_add(incoming_deletes);
    if new_group {
        queue.enqueued_groups = queue.enqueued_groups.saturating_add(1);
    } else {
        queue.coalesced_groups = queue.coalesced_groups.saturating_add(1);
    }

    let mut replaced_upserts = 0_u64;

    {
        let group = queue.groups.entry(key).or_insert_with(|| CidxIntentGroup {
            meta: CidxIntentMeta {
                path: path.clone(),
                volume_id: volume_id.clone(),
                volume_root: volume_root.clone(),
                camera: camera.clone(),
                writer_id: writer_id.clone(),
                skip_volume_index,
                queued_ms,
            },
            deleted: HashMap::new(),
            updates: HashMap::new(),
        });

        group.meta.skip_volume_index = group.meta.skip_volume_index && skip_volume_index;
        group.meta.queued_ms = cidx_min_positive_ms(group.meta.queued_ms, queued_ms);
        if !group.meta.volume_root.is_empty() && volume_root.is_empty() {
            // Keep the existing root.
        } else {
            group.meta.volume_root = volume_root;
        }

        for hour_key in deleted_hour_keys {
            group.updates.remove(&hour_key);
            group
                .deleted
                .entry(hour_key)
                .and_modify(|existing| *existing = cidx_min_positive_ms(*existing, queued_ms))
                .or_insert(queued_ms);
        }

        for update in updates {
            let hour_key = update.0.clone();
            group.deleted.remove(&hour_key);

            match group.updates.get(&hour_key) {
                Some((existing, existing_queued_ms))
                    if cidx_update_generation(existing) > cidx_update_generation(&update) =>
                {
                    let queued = cidx_min_positive_ms(*existing_queued_ms, queued_ms);
                    if let Some((_existing, existing_queued_ms)) = group.updates.get_mut(&hour_key)
                    {
                        *existing_queued_ms = queued;
                    }
                }
                Some((_existing, existing_queued_ms)) => {
                    let queued = cidx_min_positive_ms(*existing_queued_ms, queued_ms);
                    group.updates.insert(hour_key, (update, queued));
                    replaced_upserts = replaced_upserts.saturating_add(1);
                }
                None => {
                    group.updates.insert(hour_key, (update, queued_ms));
                }
            }
        }
    }

    queue.replaced_upserts = queue.replaced_upserts.saturating_add(replaced_upserts);
}

fn cidx_intent_flush_owned(
    max_groups: usize,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> (
    Vec<(CidxIntentMetaTerm, Result<CidxPatchResult, Atom>)>,
    CidxIntentStats,
) {
    let groups = {
        let mut queue = CIDX_INTENT_QUEUE.lock().unwrap();
        queue.flush_calls = queue.flush_calls.saturating_add(1);
        queue.pop_oldest(max_groups)
    };

    if groups.is_empty() {
        return (Vec::new(), cidx_intent_stats_owned());
    }

    let max_workers = max_workers.max(1).min(groups.len());
    let max_workers_per_volume = max_workers_per_volume.max(1);
    let mut results = Vec::with_capacity(groups.len());
    let mut failed = Vec::new();
    let mut flushed_groups = 0_u64;
    let mut flushed_upserts = 0_u64;
    let mut flushed_deletes = 0_u64;
    let mut failed_groups = 0_u64;

    for (group, meta, result, group_upserts, group_deletes) in
        cidx_intent_flush_groups_owned(groups, max_workers, max_workers_per_volume)
    {
        if result.is_err() {
            failed_groups = failed_groups.saturating_add(1);
            failed.push(group);
        } else {
            flushed_groups = flushed_groups.saturating_add(1);
            flushed_upserts = flushed_upserts.saturating_add(group_upserts);
            flushed_deletes = flushed_deletes.saturating_add(group_deletes);
        }

        results.push((meta, result));
    }

    if !failed.is_empty() || flushed_groups > 0 {
        let mut queue = CIDX_INTENT_QUEUE.lock().unwrap();
        queue.flushed_groups = queue.flushed_groups.saturating_add(flushed_groups);
        queue.flushed_upserts = queue.flushed_upserts.saturating_add(flushed_upserts);
        queue.flushed_deletes = queue.flushed_deletes.saturating_add(flushed_deletes);
        queue.failed_groups = queue.failed_groups.saturating_add(failed_groups);

        for group in failed {
            queue.merge_group(group);
        }
    }

    let stats = cidx_intent_stats_owned();
    (results, stats)
}

fn cidx_intent_flush_groups_owned(
    groups: Vec<CidxIntentGroup>,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> Vec<(
    CidxIntentGroup,
    CidxIntentMetaTerm,
    Result<CidxPatchResult, Atom>,
    u64,
    u64,
)> {
    if groups.is_empty() {
        return Vec::new();
    }

    if max_workers <= 1 {
        return groups
            .into_iter()
            .map(|group| cidx_intent_flush_group_owned(group))
            .collect();
    }

    let expected = groups.len();
    let work = Arc::new(Mutex::new(CidxIntentFlushWork::new(
        groups,
        max_workers_per_volume,
    )));
    let (sender, receiver) = mpsc::channel();

    thread::scope(|scope| {
        for _worker_index in 0..max_workers {
            let work = Arc::clone(&work);
            let sender = sender.clone();

            scope.spawn(move || {
                while let Some(group) = cidx_intent_flush_take_group(&work) {
                    let volume_id = group.meta.volume_id.clone();
                    let result = cidx_intent_flush_group_owned(group);
                    cidx_intent_flush_finish_group(&work, &volume_id);

                    if sender.send(result).is_err() {
                        break;
                    }
                }
            });
        }

        drop(sender);

        let mut results = Vec::with_capacity(expected);
        for result in receiver {
            results.push(result);
        }
        results
    })
}

fn cidx_intent_flush_group_owned(
    group: CidxIntentGroup,
) -> (
    CidxIntentGroup,
    CidxIntentMetaTerm,
    Result<CidxPatchResult, Atom>,
    u64,
    u64,
) {
    let group_upserts = group.updates.len() as u64;
    let group_deletes = group.deleted.len() as u64;
    let meta = cidx_intent_meta_term(&group);
    let request = cidx_intent_request(&group);
    let result = cidx_patch_one_owned(request);
    (group, meta, result, group_upserts, group_deletes)
}

fn cidx_intent_flush_take_group(work: &Arc<Mutex<CidxIntentFlushWork>>) -> Option<CidxIntentGroup> {
    work.lock().unwrap().take_group()
}

fn cidx_intent_flush_finish_group(work: &Arc<Mutex<CidxIntentFlushWork>>, volume_id: &str) {
    work.lock().unwrap().finish_group(volume_id);
}

fn cidx_intent_stats_owned() -> CidxIntentStats {
    let queue = CIDX_INTENT_QUEUE.lock().unwrap();
    queue.stats()
}

impl CidxIntentQueue {
    fn pop_oldest(&mut self, max_groups: usize) -> Vec<CidxIntentGroup> {
        if max_groups == 0 || self.groups.is_empty() {
            return Vec::new();
        }

        let mut keys = self
            .groups
            .iter()
            .map(|(key, group)| (group.meta.queued_ms, key.clone()))
            .collect::<Vec<_>>();
        keys.sort_by(|left, right| left.0.cmp(&right.0).then_with(|| left.1.cmp(&right.1)));

        keys.into_iter()
            .take(max_groups)
            .filter_map(|(_queued_ms, key)| self.groups.remove(&key))
            .collect()
    }

    fn merge_group(&mut self, group: CidxIntentGroup) {
        let key = cidx_intent_key(
            &group.meta.path,
            &group.meta.volume_id,
            &group.meta.camera,
            &group.meta.writer_id,
        );

        match self.groups.get_mut(&key) {
            Some(existing) => {
                existing.meta.skip_volume_index =
                    existing.meta.skip_volume_index && group.meta.skip_volume_index;
                existing.meta.queued_ms =
                    cidx_min_positive_ms(existing.meta.queued_ms, group.meta.queued_ms);

                for (hour_key, queued_ms) in group.deleted {
                    if !existing.updates.contains_key(&hour_key) {
                        existing
                            .deleted
                            .entry(hour_key)
                            .and_modify(|current| {
                                *current = cidx_min_positive_ms(*current, queued_ms)
                            })
                            .or_insert(queued_ms);
                    }
                }

                for (hour_key, update) in group.updates {
                    match existing.updates.get(&hour_key) {
                        Some((current, _queued_ms))
                            if cidx_update_generation(current)
                                >= cidx_update_generation(&update.0) => {}
                        _other => {
                            existing.deleted.remove(&hour_key);
                            existing.updates.insert(hour_key, update);
                        }
                    }
                }
            }
            None => {
                self.groups.insert(key, group);
            }
        }
    }

    fn stats(&self) -> CidxIntentStats {
        let mut stats = CidxIntentStats {
            pending_groups: self.groups.len(),
            enqueue_calls: self.enqueue_calls,
            enqueued_groups: self.enqueued_groups,
            enqueued_upserts: self.enqueued_upserts,
            enqueued_deletes: self.enqueued_deletes,
            coalesced_groups: self.coalesced_groups,
            replaced_upserts: self.replaced_upserts,
            flush_calls: self.flush_calls,
            flushed_groups: self.flushed_groups,
            flushed_upserts: self.flushed_upserts,
            flushed_deletes: self.flushed_deletes,
            failed_groups: self.failed_groups,
            ..Default::default()
        };

        for group in self.groups.values() {
            stats.pending_upserts += group.updates.len();
            stats.pending_deletes += group.deleted.len();
            stats.pending_hours += group.updates.len() + group.deleted.len();
            stats.oldest_queued_ms =
                cidx_min_positive_ms(stats.oldest_queued_ms, group.meta.queued_ms);
        }

        stats
    }
}

impl CidxIntentFlushWork {
    fn new(groups: Vec<CidxIntentGroup>, max_workers_per_volume: usize) -> Self {
        let mut by_volume: HashMap<String, VecDeque<CidxIntentGroup>> = HashMap::new();
        let mut volume_order = Vec::new();

        for group in groups {
            let volume_id = group.meta.volume_id.clone();
            if !by_volume.contains_key(&volume_id) {
                volume_order.push(volume_id.clone());
            }
            by_volume.entry(volume_id).or_default().push_back(group);
        }

        let remaining = by_volume.values().map(VecDeque::len).sum();

        Self {
            by_volume,
            volume_order,
            active_by_volume: HashMap::new(),
            remaining,
            max_workers_per_volume: max_workers_per_volume.max(1),
            cursor: 0,
        }
    }

    fn take_group(&mut self) -> Option<CidxIntentGroup> {
        if self.remaining == 0 || self.volume_order.is_empty() {
            return None;
        }

        let volume_count = self.volume_order.len();

        for offset in 0..volume_count {
            let index = (self.cursor + offset) % volume_count;
            let volume_id = self.volume_order[index].clone();
            let active = *self.active_by_volume.get(&volume_id).unwrap_or(&0);

            if active >= self.max_workers_per_volume {
                continue;
            }

            let Some(queue) = self.by_volume.get_mut(&volume_id) else {
                continue;
            };

            let Some(group) = queue.pop_front() else {
                continue;
            };

            self.remaining = self.remaining.saturating_sub(1);
            *self.active_by_volume.entry(volume_id).or_insert(0) += 1;
            self.cursor = (index + 1) % volume_count;
            return Some(group);
        }

        None
    }

    fn finish_group(&mut self, volume_id: &str) {
        if let Some(active) = self.active_by_volume.get_mut(volume_id) {
            *active = active.saturating_sub(1);
        }
    }
}

fn cidx_intent_request(group: &CidxIntentGroup) -> CidxNativeRequest {
    let deleted_hour_keys = group.deleted.keys().cloned().collect::<Vec<_>>();
    let updates = group
        .updates
        .values()
        .map(|(update, _queued_ms)| update.clone())
        .collect::<Vec<_>>();

    CidxNativeRequest {
        path: group.meta.path.clone(),
        _volume_id: group.meta.volume_id.clone(),
        _camera: group.meta.camera.clone(),
        _writer_id: group.meta.writer_id.clone(),
        deleted_hour_keys,
        updates,
        disk_header: None,
    }
}

fn cidx_intent_meta_term(group: &CidxIntentGroup) -> CidxIntentMetaTerm {
    (
        (
            group.meta.path.clone(),
            group.meta.volume_id.clone(),
            group.meta.volume_root.clone(),
            group.meta.camera.clone(),
            group.meta.writer_id.clone(),
        ),
        (group.meta.skip_volume_index, group.meta.queued_ms),
        (group.updates.len() as u32, group.deleted.len() as u32),
    )
}

fn cidx_update_generation(update: &CidxNativeUpdate) -> u64 {
    (update.1).0
}

fn cidx_min_positive_ms(left: i64, right: i64) -> i64 {
    match (left > 0, right > 0) {
        (true, true) => left.min(right),
        (true, false) => left,
        (false, true) => right,
        (false, false) => 0,
    }
}

fn queued_age_ms(now_ms: i64, queued_ms: i64) -> i64 {
    if queued_ms > 0 && now_ms >= queued_ms {
        now_ms - queued_ms
    } else {
        0
    }
}

fn preview_intent_key(intent: &PreviewNativeIntent) -> String {
    format!(
        "{}\0{}\0{}\0{}",
        intent.volume_id, intent.camera, intent.hour_key, intent.unix_ms
    )
}

fn preview_intent_enqueue_owned(intent: PreviewNativeIntent) {
    let key = preview_intent_key(&intent);
    let mut queue = PREVIEW_INTENT_QUEUE.lock().unwrap();
    let exists = queue.intents.contains_key(&key);
    queue.enqueue_calls = queue.enqueue_calls.saturating_add(1);

    if exists {
        queue.coalesced_jobs = queue.coalesced_jobs.saturating_add(1);
        if let Some(existing) = queue.intents.get_mut(&key) {
            existing.queued_ms = cidx_min_positive_ms(existing.queued_ms, intent.queued_ms);
            existing.jpg_path = prefer_non_empty(existing.jpg_path.clone(), intent.jpg_path);
            existing.mp4_path = prefer_non_empty(existing.mp4_path.clone(), intent.mp4_path);
            existing.jpg_settings_hash =
                prefer_non_empty(existing.jpg_settings_hash.clone(), intent.jpg_settings_hash);
            existing.mp4_settings_hash =
                prefer_non_empty(existing.mp4_settings_hash.clone(), intent.mp4_settings_hash);
            existing.preview_duration = if intent.preview_duration > 0.0 {
                intent.preview_duration
            } else {
                existing.preview_duration
            };
            existing.jpeg_width = if intent.jpeg_width > 0 {
                intent.jpeg_width
            } else {
                existing.jpeg_width
            };
            existing.overwrite = existing.overwrite || intent.overwrite;
        }
    } else {
        queue.enqueued_jobs = queue.enqueued_jobs.saturating_add(1);
        queue.intents.insert(key, intent);
    }

    drop(queue);
    preview_intent_maybe_spawn_flusher();
}

fn prefer_non_empty(current: String, incoming: String) -> String {
    if incoming.is_empty() {
        current
    } else {
        incoming
    }
}

fn preview_intent_maybe_spawn_flusher() {
    if NATIVE_PREVIEW_INTENT_FLUSHER_RUNNING
        .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
        .is_err()
    {
        return;
    }

    if thread::Builder::new()
        .name("sesame-preview-intent-flusher".to_string())
        .spawn(preview_intent_flusher_loop)
        .is_err()
    {
        NATIVE_PREVIEW_INTENT_FLUSHER_RUNNING.store(false, Ordering::Release);
    }
}

fn preview_intent_flusher_loop() {
    const MAX_JOBS_PER_DRAIN: usize = 128;

    loop {
        let max_workers = preview_intent_max_workers();
        let max_workers_per_volume = preview_intent_max_workers_per_volume();
        let (results, _stats) =
            preview_intent_flush_owned(MAX_JOBS_PER_DRAIN, max_workers, max_workers_per_volume);

        if results.is_empty() {
            NATIVE_PREVIEW_INTENT_FLUSHER_RUNNING.store(false, Ordering::Release);
            let has_more = !PREVIEW_INTENT_QUEUE.lock().unwrap().intents.is_empty();
            if has_more
                && NATIVE_PREVIEW_INTENT_FLUSHER_RUNNING
                    .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
                    .is_ok()
            {
                continue;
            }
            break;
        }

        maybe_trigger_native_pidx_materializer();
    }
}

fn preview_intent_flush_owned(
    max_jobs: usize,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> (
    Vec<(
        PreviewIntentMetaTerm,
        Result<PreviewProcessStats, PreviewProcessError>,
    )>,
    PreviewIntentStats,
) {
    let intents = {
        let mut queue = PREVIEW_INTENT_QUEUE.lock().unwrap();
        queue.flush_calls = queue.flush_calls.saturating_add(1);
        queue.pop_oldest(max_jobs)
    };

    if intents.is_empty() {
        return (Vec::new(), preview_intent_stats_owned());
    }

    let max_workers = max_workers.max(1).min(intents.len());
    let max_workers_per_volume = max_workers_per_volume.max(1);
    let mut results = Vec::with_capacity(intents.len());
    let mut retry = Vec::new();
    let mut flushed_jobs = 0_u64;
    let mut generated_jpg = 0_u64;
    let mut generated_mp4 = 0_u64;
    let mut indexed_hour = 0_u64;
    let mut indexed_camera = 0_u64;
    let mut failed_jobs = 0_u64;
    let mut failed_jpg = 0_u64;
    let mut failed_mp4 = 0_u64;
    let mut failed_index = 0_u64;
    let mut retried_jobs = 0_u64;
    let mut dropped_jobs = 0_u64;
    let mut dropped_jpg = 0_u64;
    let mut dropped_mp4 = 0_u64;
    let mut dropped_index = 0_u64;
    let now_ms = unix_now_milliseconds();

    for (intent, meta, result) in
        preview_intent_flush_intents_owned(intents, max_workers, max_workers_per_volume)
    {
        match &result {
            Ok(stats) => {
                flushed_jobs = flushed_jobs.saturating_add(1);
                generated_jpg = generated_jpg.saturating_add(stats.generated_jpg);
                generated_mp4 = generated_mp4.saturating_add(stats.generated_mp4);
                indexed_hour = indexed_hour.saturating_add(stats.indexed_hour);
                indexed_camera = indexed_camera.saturating_add(stats.indexed_camera);
                failed_jpg = failed_jpg.saturating_add(stats.failed_jpg);
                failed_mp4 = failed_mp4.saturating_add(stats.failed_mp4);
                failed_index = failed_index.saturating_add(stats.failed_index);
            }
            Err(error) => {
                failed_jobs = failed_jobs.saturating_add(1);
                failed_jpg = failed_jpg.saturating_add(error.stats.failed_jpg);
                failed_mp4 = failed_mp4.saturating_add(error.stats.failed_mp4);
                failed_index = failed_index.saturating_add(error.stats.failed_index);
                if let Some(retry_intent) = preview_intent_retry_after_failure(intent, now_ms) {
                    retried_jobs = retried_jobs.saturating_add(1);
                    retry.push(retry_intent);
                } else {
                    dropped_jobs = dropped_jobs.saturating_add(1);
                    dropped_jpg = dropped_jpg.saturating_add(error.stats.failed_jpg);
                    dropped_mp4 = dropped_mp4.saturating_add(error.stats.failed_mp4);
                    dropped_index = dropped_index.saturating_add(error.stats.failed_index);
                    preview_intent_log_dropped(&meta, &error.reason);
                }
            }
        }

        results.push((meta, result));
    }

    {
        let mut queue = PREVIEW_INTENT_QUEUE.lock().unwrap();
        queue.flushed_jobs = queue.flushed_jobs.saturating_add(flushed_jobs);
        queue.generated_jpg = queue.generated_jpg.saturating_add(generated_jpg);
        queue.generated_mp4 = queue.generated_mp4.saturating_add(generated_mp4);
        queue.indexed_hour = queue.indexed_hour.saturating_add(indexed_hour);
        queue.indexed_camera = queue.indexed_camera.saturating_add(indexed_camera);
        queue.failed_jobs = queue.failed_jobs.saturating_add(failed_jobs);
        queue.failed_jpg = queue.failed_jpg.saturating_add(failed_jpg);
        queue.failed_mp4 = queue.failed_mp4.saturating_add(failed_mp4);
        queue.failed_index = queue.failed_index.saturating_add(failed_index);
        queue.retried_jobs = queue.retried_jobs.saturating_add(retried_jobs);
        queue.dropped_jobs = queue.dropped_jobs.saturating_add(dropped_jobs);
        queue.dropped_jpg = queue.dropped_jpg.saturating_add(dropped_jpg);
        queue.dropped_mp4 = queue.dropped_mp4.saturating_add(dropped_mp4);
        queue.dropped_index = queue.dropped_index.saturating_add(dropped_index);

        for intent in retry {
            queue.merge_intent(intent);
        }
    }

    let stats = preview_intent_stats_owned();
    (results, stats)
}

fn preview_intent_flush_intents_owned(
    intents: Vec<PreviewNativeIntent>,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> Vec<(
    PreviewNativeIntent,
    PreviewIntentMetaTerm,
    Result<PreviewProcessStats, PreviewProcessError>,
)> {
    if intents.is_empty() {
        return Vec::new();
    }

    if max_workers <= 1 {
        return intents
            .into_iter()
            .map(preview_intent_flush_one_owned)
            .collect();
    }

    let expected = intents.len();
    let work = Arc::new(Mutex::new(PreviewIntentFlushWork::new(
        intents,
        max_workers_per_volume,
    )));
    let (sender, receiver) = mpsc::channel();

    thread::scope(|scope| {
        for _worker_index in 0..max_workers {
            let work = Arc::clone(&work);
            let sender = sender.clone();

            scope.spawn(move || {
                while let Some(intent) = preview_intent_flush_take(&work) {
                    let volume_id = intent.volume_id.clone();
                    let result = preview_intent_flush_one_owned(intent);
                    preview_intent_flush_finish(&work, &volume_id);

                    if sender.send(result).is_err() {
                        break;
                    }
                }
            });
        }

        drop(sender);

        let mut results = Vec::with_capacity(expected);
        for result in receiver {
            results.push(result);
        }
        results
    })
}

fn preview_intent_flush_one_owned(
    intent: PreviewNativeIntent,
) -> (
    PreviewNativeIntent,
    PreviewIntentMetaTerm,
    Result<PreviewProcessStats, PreviewProcessError>,
) {
    let meta = preview_intent_meta_term(&intent);
    let result = preview_process_intent(&intent);
    (intent, meta, result)
}

fn preview_intent_flush_take(
    work: &Arc<Mutex<PreviewIntentFlushWork>>,
) -> Option<PreviewNativeIntent> {
    work.lock().unwrap().take_intent()
}

fn preview_intent_flush_finish(work: &Arc<Mutex<PreviewIntentFlushWork>>, volume_id: &str) {
    work.lock().unwrap().finish_intent(volume_id);
}

fn preview_intent_stats_owned() -> PreviewIntentStats {
    let queue = PREVIEW_INTENT_QUEUE.lock().unwrap();
    queue.stats()
}

fn preview_intent_retry_after_failure(
    mut intent: PreviewNativeIntent,
    now_ms: i64,
) -> Option<PreviewNativeIntent> {
    let max_retries = preview_intent_max_retries() as u32;
    if intent.attempts >= max_retries {
        return None;
    }

    intent.attempts = intent.attempts.saturating_add(1);
    intent.queued_ms = now_ms;
    Some(intent)
}

fn preview_intent_log_dropped(meta: &PreviewIntentMetaTerm, reason: &str) {
    let count = NATIVE_PREVIEW_INTENT_DROPPED_LOG_COUNT
        .fetch_add(1, Ordering::Relaxed)
        .saturating_add(1);
    if count > 100 && count % 1000 != 0 {
        return;
    }

    let ((camera, volume_id, hour_key, unix_ms), (jpg_path, mp4_path, _segment_path)) = meta;
    eprintln!(
        "native preview intent dropped count={} camera={} volume={} hour={} unix_ms={} jpg={} mp4={} reason={}",
        count, camera, volume_id, hour_key, unix_ms, jpg_path, mp4_path, reason
    );
}

fn preview_intent_store_config(
    max_workers: usize,
    max_workers_per_volume: usize,
    max_retries: usize,
) {
    NATIVE_PREVIEW_INTENT_WORKERS.store(
        max_workers.max(1).min(NATIVE_PREVIEW_INTENT_WORKERS_MAX),
        Ordering::Relaxed,
    );
    NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME
        .store(max_workers_per_volume.max(1), Ordering::Relaxed);
    NATIVE_PREVIEW_INTENT_MAX_RETRIES.store(
        max_retries.min(NATIVE_PREVIEW_INTENT_MAX_RETRIES_MAX),
        Ordering::Relaxed,
    );
}

fn preview_intent_store_config_from_env() {
    preview_intent_store_config(
        env_usize(
            NATIVE_PREVIEW_INTENT_WORKERS_ENV,
            NATIVE_PREVIEW_INTENT_WORKERS_DEFAULT,
        ),
        env_usize(
            NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME_ENV,
            NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME_DEFAULT,
        ),
        env_usize(
            NATIVE_PREVIEW_INTENT_MAX_RETRIES_ENV,
            NATIVE_PREVIEW_INTENT_MAX_RETRIES_DEFAULT,
        ),
    );
}

fn preview_intent_max_workers() -> usize {
    NATIVE_PREVIEW_INTENT_WORKERS
        .load(Ordering::Relaxed)
        .max(1)
        .min(NATIVE_PREVIEW_INTENT_WORKERS_MAX)
}

fn preview_intent_max_workers_per_volume() -> usize {
    NATIVE_PREVIEW_INTENT_WORKERS_PER_VOLUME
        .load(Ordering::Relaxed)
        .max(1)
}

fn preview_intent_max_retries() -> usize {
    NATIVE_PREVIEW_INTENT_MAX_RETRIES
        .load(Ordering::Relaxed)
        .min(NATIVE_PREVIEW_INTENT_MAX_RETRIES_MAX)
}

impl PreviewIntentQueue {
    fn pop_oldest(&mut self, max_jobs: usize) -> Vec<PreviewNativeIntent> {
        if max_jobs == 0 || self.intents.is_empty() {
            return Vec::new();
        }

        let mut keys = self
            .intents
            .iter()
            .map(|(key, intent)| (intent.queued_ms, key.clone()))
            .collect::<Vec<_>>();
        keys.sort_by(|left, right| left.0.cmp(&right.0).then_with(|| left.1.cmp(&right.1)));

        keys.into_iter()
            .take(max_jobs)
            .filter_map(|(_queued_ms, key)| self.intents.remove(&key))
            .collect()
    }

    fn merge_intent(&mut self, intent: PreviewNativeIntent) {
        let key = preview_intent_key(&intent);
        if let Some(existing) = self.intents.get_mut(&key) {
            existing.queued_ms = cidx_min_positive_ms(existing.queued_ms, intent.queued_ms);
            existing.attempts = existing.attempts.max(intent.attempts);
        } else {
            self.intents.insert(key, intent);
        }
    }

    fn stats(&self) -> PreviewIntentStats {
        let mut stats = PreviewIntentStats {
            pending_jobs: self.intents.len(),
            enqueue_calls: self.enqueue_calls,
            enqueued_jobs: self.enqueued_jobs,
            coalesced_jobs: self.coalesced_jobs,
            flush_calls: self.flush_calls,
            flushed_jobs: self.flushed_jobs,
            generated_jpg: self.generated_jpg,
            generated_mp4: self.generated_mp4,
            indexed_hour: self.indexed_hour,
            indexed_camera: self.indexed_camera,
            failed_jobs: self.failed_jobs,
            failed_jpg: self.failed_jpg,
            failed_mp4: self.failed_mp4,
            failed_index: self.failed_index,
            retried_jobs: self.retried_jobs,
            dropped_jobs: self.dropped_jobs,
            dropped_jpg: self.dropped_jpg,
            dropped_mp4: self.dropped_mp4,
            dropped_index: self.dropped_index,
            max_workers: preview_intent_max_workers(),
            max_workers_per_volume: preview_intent_max_workers_per_volume(),
            max_retries: preview_intent_max_retries(),
            ..Default::default()
        };

        for intent in self.intents.values() {
            stats.oldest_queued_ms = cidx_min_positive_ms(stats.oldest_queued_ms, intent.queued_ms);
        }

        stats
    }
}

impl PreviewIntentFlushWork {
    fn new(intents: Vec<PreviewNativeIntent>, max_workers_per_volume: usize) -> Self {
        let mut by_volume: HashMap<String, VecDeque<PreviewNativeIntent>> = HashMap::new();
        let mut volume_order = Vec::new();

        for intent in intents {
            let volume_id = intent.volume_id.clone();
            if !by_volume.contains_key(&volume_id) {
                volume_order.push(volume_id.clone());
            }
            by_volume.entry(volume_id).or_default().push_back(intent);
        }

        let remaining = by_volume.values().map(VecDeque::len).sum();

        Self {
            by_volume,
            volume_order,
            active_by_volume: HashMap::new(),
            remaining,
            max_workers_per_volume: max_workers_per_volume.max(1),
            cursor: 0,
        }
    }

    fn take_intent(&mut self) -> Option<PreviewNativeIntent> {
        if self.remaining == 0 || self.volume_order.is_empty() {
            return None;
        }

        let volume_count = self.volume_order.len();

        for offset in 0..volume_count {
            let index = (self.cursor + offset) % volume_count;
            let volume_id = self.volume_order[index].clone();
            let active = *self.active_by_volume.get(&volume_id).unwrap_or(&0);

            if active >= self.max_workers_per_volume {
                continue;
            }

            let Some(queue) = self.by_volume.get_mut(&volume_id) else {
                continue;
            };

            let Some(intent) = queue.pop_front() else {
                continue;
            };

            self.remaining = self.remaining.saturating_sub(1);
            *self.active_by_volume.entry(volume_id).or_insert(0) += 1;
            self.cursor = (index + 1) % volume_count;
            return Some(intent);
        }

        None
    }

    fn finish_intent(&mut self, volume_id: &str) {
        if let Some(active) = self.active_by_volume.get_mut(volume_id) {
            *active = active.saturating_sub(1);
        }
    }
}

fn preview_intent_meta_term(intent: &PreviewNativeIntent) -> PreviewIntentMetaTerm {
    (
        (
            intent.camera.clone(),
            intent.volume_id.clone(),
            intent.hour_key.clone(),
            intent.unix_ms,
        ),
        (
            intent.hour_pidx_path.clone(),
            intent.camera_pidx_path.clone(),
            intent.preview_dir.clone(),
        ),
    )
}

fn preview_process_intent(
    intent: &PreviewNativeIntent,
) -> Result<PreviewProcessStats, PreviewProcessError> {
    let mut stats = PreviewProcessStats::default();

    if intent.camera.is_empty()
        || intent.volume_id.is_empty()
        || intent.volume_root.is_empty()
        || intent.segment_path.is_empty()
        || intent.hour_key.is_empty()
        || intent.preview_dir.is_empty()
    {
        return Err(PreviewProcessError {
            stats,
            reason: "invalid_preview_intent".to_string(),
        });
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Err(PreviewProcessError {
            stats,
            reason: e.clone(),
        });
    }

    fs::create_dir_all(&intent.preview_dir).map_err(|e| PreviewProcessError {
        stats: PreviewProcessStats::default(),
        reason: format!("preview_mkdir_failed:{e}"),
    })?;

    let mut generated = Vec::new();

    if !intent.jpg_path.is_empty() {
        match preview_generate_file(intent, "jpg", &intent.jpg_path, &intent.jpg_settings_hash) {
            Ok(file) => {
                stats.generated_jpg = stats.generated_jpg.saturating_add(1);
                generated.push(file);
            }
            Err(reason) => {
                stats.failed_jpg = stats.failed_jpg.saturating_add(1);
                return Err(PreviewProcessError { stats, reason });
            }
        }
    }

    if !intent.mp4_path.is_empty() {
        match preview_generate_file(intent, "mp4", &intent.mp4_path, &intent.mp4_settings_hash) {
            Ok(file) => {
                stats.generated_mp4 = stats.generated_mp4.saturating_add(1);
                generated.push(file);
            }
            Err(reason) => {
                stats.failed_mp4 = stats.failed_mp4.saturating_add(1);
                return Err(PreviewProcessError { stats, reason });
            }
        }
    }

    let generated_files = generated
        .iter()
        .map(|file| preview_generated_fact(intent, file))
        .collect::<Vec<_>>();

    let mode = if intent.overwrite {
        pidx_actual::PreviewUpsertMode::ReplaceLatest
    } else {
        pidx_actual::PreviewUpsertMode::Append
    };

    for fact in &generated_files {
        if commit_preview_fact_to_pidx(fact, mode) {
            stats.indexed_hour = stats.indexed_hour.saturating_add(1);
            stats.indexed_camera = stats.indexed_camera.saturating_add(1);
        } else {
            stats.failed_index = stats.failed_index.saturating_add(1);
            return Err(PreviewProcessError {
                stats,
                reason: "preview_pidx_upsert_failed".to_string(),
            });
        }
    }

    stats.generated_files = generated_files;

    Ok(stats)
}

fn preview_generated_fact(
    intent: &PreviewNativeIntent,
    file: &PreviewGeneratedFile,
) -> PreviewGeneratedFact {
    PreviewGeneratedFact {
        volume_id: intent.volume_id.clone(),
        volume_root: intent.volume_root.clone(),
        writer_id: intent.writer_id.clone(),
        camera: intent.camera.clone(),
        hour_key: intent.hour_key.clone(),
        preview_path: file.path.clone(),
        unix_ms: intent.unix_ms,
        format: file.format.to_string(),
        source_segment_path: intent.segment_path.clone(),
        settings_hash: file.settings_hash.clone(),
        size: file.size,
        mtime: file.mtime,
    }
}

fn preview_generate_file(
    intent: &PreviewNativeIntent,
    format: &'static str,
    path: &str,
    settings_hash: &str,
) -> Result<PreviewGeneratedFile, String> {
    let existed = Path::new(path).is_file();

    if !intent.overwrite && existed {
        let metadata =
            fs::metadata(path).map_err(|e| format!("preview_stat_failed:{format}:{e}"))?;
        return Ok(PreviewGeneratedFile {
            format,
            path: path.to_string(),
            settings_hash: settings_hash.to_string(),
            size: metadata.len(),
            mtime: metadata_modified_unix_seconds(&metadata),
        });
    }

    let _preview_write_permit =
        preview_file_gateway_permit(format, &intent.volume_id, &intent.segment_path);
    let tmp_path = preview_tmp_path(path);

    match format {
        "jpg" => {
            license_guard::require_any(&["jpeg_preview", "archive"]).map_err(|error| {
                format!(
                    "preview_jpeg_license_failed:{}",
                    license_guard::error_string(error)
                )
            })?;
            export_jpeg(&intent.segment_path, &tmp_path, intent.jpeg_width)
        }
        "mp4" => {
            license_guard::require_any(&["mp4_export", "archive"]).map_err(|error| {
                format!(
                    "preview_mp4_license_failed:{}",
                    license_guard::error_string(error)
                )
            })?;

            let timestamp_plan = license_guard::mp4_export_timestamp_plan(&intent.segment_path)
                .map_err(|error| {
                    format!(
                        "preview_mp4_timestamp_plan_failed:{}",
                        license_guard::error_string(error)
                    )
                })?
                .unwrap_or_default();

            let max_duration =
                if intent.preview_duration.is_finite() && intent.preview_duration > 0.0 {
                    Some(intent.preview_duration)
                } else {
                    None
                };

            export_mp4(
                &intent.segment_path,
                &tmp_path,
                &timestamp_plan,
                max_duration,
                true,
                false,
                None,
            )
        }
        _other => Err(format!("unsupported_preview_format:{format}")),
    }
    .map_err(|reason| {
        let _ = fs::remove_file(&tmp_path);
        format!("preview_generate_failed:{format}:{reason}")
    })?;

    if let Some(parent) = Path::new(path).parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| format!("preview_parent_mkdir_failed:{e}"))?;
        }
    }

    let rename_result = if intent.overwrite {
        fs::rename(&tmp_path, path)
    } else {
        raw_file_rename_noreplace(&tmp_path, path)
    };

    let wrote_file = match rename_result {
        Ok(()) => true,
        Err(error) if !intent.overwrite && error.kind() == std::io::ErrorKind::AlreadyExists => {
            let _ = fs::remove_file(&tmp_path);
            false
        }
        Err(error) => {
            let _ = fs::remove_file(&tmp_path);
            return Err(format!("preview_rename_failed:{format}:{error}"));
        }
    };

    if wrote_file && intent.overwrite {
        remove_replaced_disk_live_buffer_preview(&intent.camera, &intent.volume_root, format, path);
    }

    let metadata = fs::metadata(path).map_err(|e| format!("preview_stat_failed:{format}:{e}"))?;
    if wrote_file {
        native_disk_flow_record_preview_file(metadata.len());
    }

    Ok(PreviewGeneratedFile {
        format,
        path: path.to_string(),
        settings_hash: settings_hash.to_string(),
        size: metadata.len(),
        mtime: metadata_modified_unix_seconds(&metadata),
    })
}

fn preview_tmp_path(path: &str) -> String {
    format!(
        "{}.{}.native-preview-{}.tmp",
        path,
        unix_now_milliseconds(),
        thread_id_hash()
    )
}

fn thread_id_hash() -> u64 {
    let mut hasher = Sha256::new();
    hasher.update(format!("{:?}", thread::current().id()).as_bytes());
    let digest = hasher.finalize();
    u64::from_be_bytes(digest[0..8].try_into().unwrap_or([0; 8]))
}

fn remove_replaced_disk_live_buffer_preview(
    camera: &str,
    volume_root: &str,
    format: &str,
    new_path: &str,
) {
    if !is_live_buffer_volume_root(volume_root)
        || !live_buffer_preview_path_under_camera_root(new_path, volume_root, camera)
    {
        return;
    }

    let Some(previous_path) = pidx_actual::latest_preview_path_for_camera(camera, format) else {
        return;
    };

    if previous_path.is_empty()
        || Path::new(&previous_path) == Path::new(new_path)
        || !live_buffer_preview_path_under_camera_root(&previous_path, volume_root, camera)
    {
        return;
    }

    let _ = fs::remove_file(previous_path);
}

fn is_live_buffer_volume_root(volume_root: &str) -> bool {
    Path::new(volume_root)
        .file_name()
        .and_then(|name| name.to_str())
        .map(|name| name == "live-buffer")
        .unwrap_or(false)
}

fn live_buffer_preview_path_under_camera_root(path: &str, volume_root: &str, camera: &str) -> bool {
    let path = Path::new(path);
    if !path.is_absolute()
        || path
            .components()
            .any(|component| matches!(component, std::path::Component::ParentDir))
    {
        return false;
    }

    let Some(filename) = path.file_name().and_then(|name| name.to_str()) else {
        return false;
    };
    if !filename.contains("_preview.") {
        return false;
    }

    if !path
        .components()
        .any(|component| component.as_os_str() == ".previews")
    {
        return false;
    }

    path.starts_with(Path::new(volume_root).join("segments").join(camera))
}

fn metadata_modified_unix_seconds(metadata: &fs::Metadata) -> i64 {
    metadata
        .modified()
        .ok()
        .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
        .map(|duration| duration.as_secs() as i64)
        .unwrap_or_else(unix_now_seconds)
}

pub(crate) struct CidxPatchResult {
    generation: u64,
    hour_count: u32,
    segment_count: u64,
    bytes: u64,
    retention_pending_count: u32,
    from_unix_ms: i64,
    to_unix_ms: i64,
    latest_segment_unix_ms: i64,
    updated_at_unix: i64,
    added_hours: u32,
    updated_hours: u32,
    deleted_hours: u32,
    upserted_hours: u32,
    patched_blocks: u32,
    pub(crate) written_bytes: u64,
    pub(crate) disk_header: CidxHeader,
}

pub(crate) fn cidx_patch_one_owned(request: CidxNativeRequest) -> Result<CidxPatchResult, Atom> {
    let mut header = match request.disk_header {
        Some(header) => header,
        None => {
            let _read_permit = native_io_gateway_bounded_acquire(
                NativeIoGatewayClass::IndexRead,
                &request._volume_id,
                CIDX_HEADER_SIZE,
                std::ptr::null(),
            );
            cidx_read_header_or_create(&request.path).map_err(|error| {
                if error.kind() == std::io::ErrorKind::NotFound {
                    atoms::eio()
                } else {
                    atoms::einval()
                }
            })?
        }
    };
    let original_header = header.clone();
    let original_capacity = header.capacity;

    let mut by_epoch: HashMap<i64, usize> = HashMap::new();
    for (slot, entry) in header.table.iter_slots() {
        if matches!(entry.state, CIDX_STATE_PRESENT | CIDX_STATE_DELETED) && entry.epoch_hour >= 0 {
            if let Ok(slot) = usize::try_from(slot) {
                by_epoch.insert(entry.epoch_hour, slot);
            }
        }
    }

    let mut update_by_hour: HashMap<String, CidxNativeUpdate> = HashMap::new();
    for update in request.updates {
        update_by_hour.insert(update.0.clone(), update);
    }

    let mut changed: Vec<String> = request.deleted_hour_keys;
    for hour_key in update_by_hour.keys() {
        if !changed.iter().any(|key| key == hour_key) {
            changed.push(hour_key.clone());
        }
    }

    let mut blocks: Vec<(u32, Vec<u8>)> = Vec::new();
    let mut stats = CidxPatchStats {
        deleted_hours: changed
            .iter()
            .filter(|hour_key| !update_by_hour.contains_key(*hour_key))
            .count() as u32,
        upserted_hours: update_by_hour.len() as u32,
        ..Default::default()
    };

    for hour_key in changed {
        let epoch_hour = cidx_epoch_hour_for_key(&hour_key).ok_or_else(atoms::einval)?;
        let existing_slot = by_epoch.get(&epoch_hour).copied();

        if let Some(update) = update_by_hour.get(&hour_key) {
            let slot = cidx_patch_slot(&mut header, existing_slot).ok_or_else(atoms::enospc)?;
            let block = cidx_block_from_update(epoch_hour, update);
            let encoded_block = cidx_encode_block(&block);
            let table_entry = cidx_table_entry_from_block(
                CIDX_STATE_PRESENT,
                slot as u32,
                &block,
                &encoded_block,
            );

            if matches!(header.table.get(slot), Some(entry) if entry.state == CIDX_STATE_PRESENT) {
                stats.updated_hours += 1;
            } else {
                stats.added_hours += 1;
            }

            header.table.set(slot as u32, table_entry.clone());
            by_epoch.insert(epoch_hour, slot);
            stats.patched_blocks += 1;
            stats.written_bytes += encoded_block.len() as u64;
            blocks.push((slot as u32, encoded_block));
        } else {
            let slot = cidx_patch_slot(&mut header, existing_slot).ok_or_else(atoms::enospc)?;
            header.table.set(
                slot as u32,
                cidx_deleted_table_entry(epoch_hour, slot as u32),
            );
            by_epoch.insert(epoch_hour, slot);
        }
    }

    header.generation = header.generation.saturating_add(1);
    header.slot = if header.slot == 0 { 1 } else { 0 };
    header.updated_at_unix = unix_now_seconds();

    let summary = cidx_summary_from_table(&header.table);
    let header_payload = cidx_encode_header(&header, &summary);
    let header_offset = if header.slot == 0 {
        CIDX_HEADER_A_OFFSET
    } else {
        CIDX_HEADER_B_OFFSET
    } as u64;

    // Materializer disk IO goes through the native gateway (IndexWrite) so cidx patch
    // bursts appear in the ledger that arbitrates segment writes instead of saturating
    // the disks invisibly (the burst engine used to bypass all governance).
    let _io_permit = native_io_gateway_bounded_acquire(
        NativeIoGatewayClass::IndexWrite,
        &request._volume_id,
        header_payload.len().saturating_add(
            blocks
                .iter()
                .map(|(_slot, payload)| payload.len())
                .sum::<usize>(),
        ),
        std::ptr::null(),
    );

    // Open the file directly and only create the parent directory when the open reports the
    // path is missing (ENOENT). `create_dir_all` on an already-existing directory still costs
    // metadata syscalls (seeks on a cold HDD dentry cache), and the camera directory is created
    // once at setup — so paying it on every patch was pure overhead. `.create(true)` still
    // creates the .cidx file itself when the directory exists but the file does not.
    let open_cidx = || {
        fs::OpenOptions::new()
            .write(true)
            .create(true)
            .open(&request.path)
    };
    let mut file = match open_cidx() {
        Ok(file) => file,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            if let Some(parent) = PathBuf::from(&request.path).parent() {
                if !parent.as_os_str().is_empty() {
                    fs::create_dir_all(parent).map_err(|_| atoms::eio())?;
                }
            }
            open_cidx().map_err(|_| atoms::eio())?
        }
        Err(_) => return Err(atoms::eio()),
    };

    let logical_len = CIDX_BLOCKS_OFFSET as u64 + header.capacity as u64 * CIDX_BLOCK_SIZE as u64;

    if file
        .metadata()
        .map(|metadata| metadata.len() < logical_len)
        .unwrap_or(true)
    {
        file.set_len(logical_len).map_err(|_| atoms::eio())?;
    }

    if header.capacity > original_capacity {
        let previous_header_payload =
            cidx_grown_previous_header_payload(original_header, header.capacity)
                .ok_or_else(atoms::enospc)?;
        let previous_header_offset = if previous_header_payload.0 == 0 {
            CIDX_HEADER_A_OFFSET
        } else {
            CIDX_HEADER_B_OFFSET
        } as u64;

        raw_file_write_all_at(
            &mut file,
            previous_header_offset,
            &previous_header_payload.1,
        )
        .map_err(|_| atoms::eio())?;
        stats.written_bytes += previous_header_payload.1.len() as u64;
    }

    for (slot, payload) in blocks {
        raw_file_write_all_at(
            &mut file,
            (CIDX_BLOCKS_OFFSET + slot as usize * CIDX_BLOCK_SIZE) as u64,
            &payload,
        )
        .map_err(|_| atoms::eio())?;
    }

    raw_file_write_all_at(&mut file, header_offset, &header_payload).map_err(|_| atoms::eio())?;
    stats.written_bytes += header_payload.len() as u64;

    Ok(CidxPatchResult {
        generation: header.generation,
        hour_count: summary.hour_count,
        segment_count: summary.segment_count,
        bytes: summary.bytes,
        retention_pending_count: summary.retention_pending_count,
        from_unix_ms: summary.from_unix_ms,
        to_unix_ms: summary.to_unix_ms,
        latest_segment_unix_ms: summary.latest_segment_unix_ms,
        updated_at_unix: header.updated_at_unix,
        added_hours: stats.added_hours,
        updated_hours: stats.updated_hours,
        deleted_hours: stats.deleted_hours,
        upserted_hours: stats.upserted_hours,
        patched_blocks: stats.patched_blocks,
        written_bytes: stats.written_bytes,
        disk_header: header,
    })
}

struct CidxSummary {
    hour_count: u32,
    segment_count: u64,
    bytes: u64,
    retention_pending_count: u32,
    from_unix_ms: i64,
    to_unix_ms: i64,
    latest_segment_unix_ms: i64,
}

fn cidx_summary_from_table(table: &CidxTable) -> CidxSummary {
    let present = table
        .iter_entries()
        .filter(|entry| entry.state == CIDX_STATE_PRESENT)
        .collect::<Vec<_>>();

    CidxSummary {
        hour_count: present.len() as u32,
        segment_count: present.iter().map(|entry| entry.segment_count as u64).sum(),
        bytes: present.iter().map(|entry| entry.bytes).sum(),
        retention_pending_count: present
            .iter()
            .filter(|entry| entry.retention_pending)
            .count() as u32,
        from_unix_ms: present
            .iter()
            .filter_map(|entry| cidx_present_i64(entry.from_unix_ms))
            .min()
            .unwrap_or(CIDX_NIL_I64),
        to_unix_ms: present
            .iter()
            .filter_map(|entry| cidx_present_i64(entry.to_unix_ms))
            .max()
            .unwrap_or(CIDX_NIL_I64),
        latest_segment_unix_ms: present
            .iter()
            .filter_map(|entry| cidx_present_i64(entry.latest_segment_unix_ms))
            .max()
            .unwrap_or(CIDX_NIL_I64),
    }
}

fn cidx_present_i64(value: i64) -> Option<i64> {
    if value >= 0 {
        Some(value)
    } else {
        None
    }
}

fn cidx_read_header(path: &str) -> std::io::Result<CidxHeader> {
    let mut file = fs::File::open(path)?;
    let mut body = vec![0_u8; CIDX_BLOCKS_OFFSET];
    file.read_exact(&mut body)?;

    [CIDX_HEADER_A_OFFSET, CIDX_HEADER_B_OFFSET]
        .iter()
        .filter_map(|offset| cidx_decode_header_slot(&body[*offset..*offset + CIDX_HEADER_SIZE]))
        .max_by_key(|header| header.generation)
        .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::InvalidData, "invalid cidx"))
}

pub(crate) fn cidx_load_snapshot(
    volume_id: &str,
    path: &str,
) -> Result<Option<CidxSnapshot>, String> {
    // Baseline cold-load reads go through the gateway (IndexRead) like every other disk
    // touch: after a restart hundreds of these can queue at once on cold caches.
    let _io_permit = native_io_gateway_bounded_acquire(
        NativeIoGatewayClass::IndexRead,
        volume_id,
        CIDX_HEADER_SIZE,
        std::ptr::null(),
    );
    let header = match cidx_read_header(path) {
        Ok(header) => header,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("cidx_read_failed:{error}")),
    };

    let mut entries = header
        .table
        .iter_entries()
        .filter(|entry| entry.state == CIDX_STATE_PRESENT && entry.epoch_hour >= 0)
        .filter_map(cidx_snapshot_entry)
        .collect::<Vec<_>>();
    entries.sort_by(|left, right| left.hour_key.cmp(&right.hour_key));

    Ok(Some(CidxSnapshot {
        generation: header.generation,
        header,
        entries,
    }))
}

fn cidx_snapshot_entry(entry: &CidxTableEntry) -> Option<CidxSnapshotEntry> {
    Some(CidxSnapshotEntry {
        hour_key: cidx_hour_key_for_epoch_hour(entry.epoch_hour)?,
        generation: entry.hour_generation,
        from_unix_ms: cidx_present_i64(entry.from_unix_ms),
        to_unix_ms: cidx_present_i64(entry.to_unix_ms),
        segment_count: entry.segment_count as u64,
        bytes: entry.bytes,
    })
}

fn cidx_hour_key_for_epoch_hour(epoch_hour: i64) -> Option<String> {
    let seconds = epoch_hour.checked_mul(3_600)?;
    let datetime = time::OffsetDateTime::from_unix_timestamp(seconds).ok()?;
    let month: u8 = datetime.month().into();
    Some(format!(
        "{:04}/{:02}/{:02}/{:02}",
        datetime.year(),
        month,
        datetime.day(),
        datetime.hour()
    ))
}

fn cidx_read_header_or_create(path: &str) -> std::io::Result<CidxHeader> {
    match cidx_read_header(path) {
        Ok(header) => Ok(header),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(cidx_empty_header()),
        Err(error) => Err(error),
    }
}

pub(crate) fn cidx_header_term<'a>(env: Env<'a>, header: &CidxHeader) -> Term<'a> {
    (
        (
            header.slot,
            header.generation,
            header.capacity,
            header.retention_hours,
        ),
        (header.created_at_unix, header.updated_at_unix, header.flags),
        header
            .table
            .dense_entries(header.capacity)
            .into_iter()
            .map(|entry| {
                (
                    (
                        entry.state,
                        entry.block_index,
                        entry.epoch_hour,
                        entry.hour_generation,
                    ),
                    (
                        entry.block_crc,
                        entry.from_unix_ms,
                        entry.to_unix_ms,
                        entry.latest_segment_unix_ms,
                    ),
                    (entry.segment_count, entry.retention_pending, entry.bytes),
                )
            })
            .collect::<Vec<_>>(),
    )
        .encode(env)
}

pub(crate) fn cidx_decode_header_term(term: Term) -> NifResult<CidxHeader> {
    let (
        (slot, generation, capacity, retention_hours),
        (created_at_unix, updated_at_unix, flags),
        table,
    ): CidxNativeHeaderTerm = term.decode()?;

    if slot > 1 || capacity == 0 || capacity as usize != table.len() {
        return Err(rustler::Error::BadArg);
    }

    let table = table
        .into_iter()
        .map(
            |(
                (state, block_index, epoch_hour, hour_generation),
                (block_crc, from_unix_ms, to_unix_ms, latest_segment_unix_ms),
                (segment_count, retention_pending, bytes),
            )| CidxTableEntry {
                state,
                block_index,
                epoch_hour,
                hour_generation,
                block_crc,
                from_unix_ms,
                to_unix_ms,
                latest_segment_unix_ms,
                segment_count,
                retention_pending,
                bytes,
            },
        )
        .collect::<Vec<_>>();

    Ok(CidxHeader {
        slot,
        generation,
        capacity,
        retention_hours,
        created_at_unix,
        updated_at_unix,
        flags,
        table: CidxTable::from_dense(table),
    })
}

fn cidx_decode_header_context(term: Term) -> NifResult<Option<CidxHeader>> {
    if let Ok(context) = term.decode::<String>() {
        return match context.as_str() {
            "new" => Ok(Some(cidx_empty_header())),
            "none" => Ok(None),
            _other => Err(rustler::Error::BadArg),
        };
    }

    cidx_decode_header_term(term).map(Some)
}

pub(crate) fn cidx_empty_header() -> CidxHeader {
    let now = unix_now_seconds();
    let capacity = CIDX_MAX_CAPACITY;

    CidxHeader {
        slot: 0,
        generation: 0,
        capacity,
        retention_hours: CIDX_DEFAULT_RETENTION_HOURS,
        created_at_unix: now,
        updated_at_unix: now,
        flags: 0,
        table: CidxTable::empty(),
    }
}

fn cidx_decode_header_slot(input: &[u8]) -> Option<CidxHeader> {
    if input.len() < CIDX_HEADER_SIZE || &input[0..16] != CIDX_HEADER_MAGIC {
        return None;
    }

    let version = read_u16(input, 16)?;
    let slot = read_u16(input, 18)?;
    let generation = read_u64(input, 20)?;
    let capacity = read_u32(input, 28)?;
    let retention_hours = read_u32(input, 32)?;
    let block_size = read_u32(input, 36)?;
    let created_at_unix = read_i64(input, 40)?;
    let updated_at_unix = read_i64(input, 48)?;
    let _from_unix_ms = read_i64(input, 56)?;
    let _to_unix_ms = read_i64(input, 64)?;
    let _latest_segment_unix_ms = read_i64(input, 72)?;
    let _hour_count = read_u32(input, 80)?;
    let _segment_count = read_u64(input, 84)?;
    let _bytes = read_u64(input, 92)?;
    let _retention_pending_count = read_u32(input, 100)?;
    let flags = read_u32(input, 104)?;
    let table_bytes = read_u32(input, 108)? as usize;
    let table_crc = read_u32(input, 112)?;

    if version != CIDX_VERSION
        || slot > 1
        || capacity == 0
        || block_size != CIDX_BLOCK_SIZE as u32
        || table_bytes != capacity as usize * CIDX_TABLE_ENTRY_SIZE
        || CIDX_HEADER_PREFIX_BYTES + table_bytes + 4 > input.len()
    {
        return None;
    }

    let table_start = CIDX_HEADER_PREFIX_BYTES;
    let table_end = table_start + table_bytes;
    let table = &input[table_start..table_end];
    let crc = read_u32(input, table_end)?;

    if crc32fast::hash(table) != table_crc || crc32fast::hash(&input[0..table_end]) != crc {
        return None;
    }

    Some(CidxHeader {
        slot,
        generation,
        capacity,
        retention_hours,
        created_at_unix,
        updated_at_unix,
        flags,
        table: cidx_decode_table(table)?,
    })
}

fn cidx_decode_table(table: &[u8]) -> Option<CidxTable> {
    if table.len() % CIDX_TABLE_ENTRY_SIZE != 0 {
        return None;
    }

    let mut entries = Vec::with_capacity(table.len() / CIDX_TABLE_ENTRY_SIZE);

    for chunk in table.chunks_exact(CIDX_TABLE_ENTRY_SIZE) {
        entries.push(CidxTableEntry {
            state: *chunk.get(0)?,
            block_index: read_u32(chunk, 1)?,
            epoch_hour: read_i64(chunk, 5)?,
            hour_generation: read_u64(chunk, 13)?,
            block_crc: read_u32(chunk, 21)?,
            from_unix_ms: read_i64(chunk, 25)?,
            to_unix_ms: read_i64(chunk, 33)?,
            latest_segment_unix_ms: read_i64(chunk, 41)?,
            segment_count: read_u32(chunk, 49)?,
            retention_pending: *chunk.get(53)? != 0,
            bytes: read_u64(chunk, 54)?,
        });
    }

    Some(CidxTable::from_dense(entries))
}

fn cidx_encode_header(header: &CidxHeader, summary: &CidxSummary) -> Vec<u8> {
    let table = cidx_encode_table(&header.table, header.capacity);
    let table_crc = crc32fast::hash(&table);
    let mut body = Vec::with_capacity(CIDX_HEADER_PREFIX_BYTES + table.len());

    body.extend_from_slice(CIDX_HEADER_MAGIC);
    body.extend_from_slice(&CIDX_VERSION.to_be_bytes());
    body.extend_from_slice(&header.slot.to_be_bytes());
    body.extend_from_slice(&header.generation.to_be_bytes());
    body.extend_from_slice(&header.capacity.to_be_bytes());
    body.extend_from_slice(&header.retention_hours.to_be_bytes());
    body.extend_from_slice(&(CIDX_BLOCK_SIZE as u32).to_be_bytes());
    body.extend_from_slice(&header.created_at_unix.to_be_bytes());
    body.extend_from_slice(&header.updated_at_unix.to_be_bytes());
    body.extend_from_slice(&summary.from_unix_ms.to_be_bytes());
    body.extend_from_slice(&summary.to_unix_ms.to_be_bytes());
    body.extend_from_slice(&summary.latest_segment_unix_ms.to_be_bytes());
    body.extend_from_slice(&summary.hour_count.to_be_bytes());
    body.extend_from_slice(&summary.segment_count.to_be_bytes());
    body.extend_from_slice(&summary.bytes.to_be_bytes());
    body.extend_from_slice(&summary.retention_pending_count.to_be_bytes());
    body.extend_from_slice(&header.flags.to_be_bytes());
    body.extend_from_slice(&(table.len() as u32).to_be_bytes());
    body.extend_from_slice(&table_crc.to_be_bytes());
    body.extend_from_slice(&table);

    let crc = crc32fast::hash(&body);
    let mut payload = body;
    payload.extend_from_slice(&crc.to_be_bytes());
    payload
}

fn cidx_encode_table(table: &CidxTable, capacity: u32) -> Vec<u8> {
    let mut payload = Vec::with_capacity(capacity as usize * CIDX_TABLE_ENTRY_SIZE);
    let mut entries = table.entries.iter().peekable();

    for slot in 0..capacity {
        let canonical_empty = cidx_empty_table_entry(slot);
        let entry = match entries.peek() {
            Some(table_slot) if table_slot.slot == slot => {
                let entry = &table_slot.entry;
                entries.next();
                entry
            }
            _ => &canonical_empty,
        };
        payload.push(entry.state);
        payload.extend_from_slice(&entry.block_index.to_be_bytes());
        payload.extend_from_slice(&entry.epoch_hour.to_be_bytes());
        payload.extend_from_slice(&entry.hour_generation.to_be_bytes());
        payload.extend_from_slice(&entry.block_crc.to_be_bytes());
        payload.extend_from_slice(&entry.from_unix_ms.to_be_bytes());
        payload.extend_from_slice(&entry.to_unix_ms.to_be_bytes());
        payload.extend_from_slice(&entry.latest_segment_unix_ms.to_be_bytes());
        payload.extend_from_slice(&entry.segment_count.to_be_bytes());
        payload.push(if entry.retention_pending { 1 } else { 0 });
        payload.extend_from_slice(&entry.bytes.to_be_bytes());
        payload.extend_from_slice(&0_u16.to_be_bytes());
    }

    payload
}

fn cidx_block_from_update(epoch_hour: i64, update: &CidxNativeUpdate) -> CidxBlock {
    let (
        generation,
        from_unix_ms,
        to_unix_ms,
        latest_segment_unix_ms,
        segment_count,
        bytes,
        retention_pending,
        ranges,
    ) = &update.1;

    CidxBlock {
        epoch_hour,
        generation: *generation,
        from_unix_ms: *from_unix_ms,
        to_unix_ms: *to_unix_ms,
        latest_segment_unix_ms: *latest_segment_unix_ms,
        segment_count: *segment_count,
        bytes: *bytes,
        retention_pending: *retention_pending,
        coverage_bitmap: cidx_coverage_bitmap(epoch_hour, ranges),
    }
}

fn cidx_table_entry_from_block(
    state: u8,
    slot: u32,
    block: &CidxBlock,
    encoded_block: &[u8],
) -> CidxTableEntry {
    let crc_offset = CIDX_BLOCK_BODY_BYTES;
    let block_crc = u32::from_be_bytes([
        encoded_block[crc_offset],
        encoded_block[crc_offset + 1],
        encoded_block[crc_offset + 2],
        encoded_block[crc_offset + 3],
    ]);

    CidxTableEntry {
        state,
        block_index: slot,
        epoch_hour: block.epoch_hour,
        hour_generation: block.generation,
        block_crc,
        from_unix_ms: block.from_unix_ms,
        to_unix_ms: block.to_unix_ms,
        latest_segment_unix_ms: block.latest_segment_unix_ms,
        segment_count: block.segment_count,
        retention_pending: block.retention_pending,
        bytes: block.bytes,
    }
}

fn cidx_deleted_table_entry(epoch_hour: i64, slot: u32) -> CidxTableEntry {
    CidxTableEntry {
        state: CIDX_STATE_DELETED,
        block_index: slot,
        epoch_hour,
        hour_generation: 0,
        block_crc: 0,
        from_unix_ms: CIDX_NIL_I64,
        to_unix_ms: CIDX_NIL_I64,
        latest_segment_unix_ms: CIDX_NIL_I64,
        segment_count: 0,
        retention_pending: false,
        bytes: 0,
    }
}

fn cidx_empty_table_entry(slot: u32) -> CidxTableEntry {
    CidxTableEntry {
        state: CIDX_STATE_EMPTY,
        block_index: slot,
        epoch_hour: CIDX_NIL_I64,
        hour_generation: 0,
        block_crc: 0,
        from_unix_ms: CIDX_NIL_I64,
        to_unix_ms: CIDX_NIL_I64,
        latest_segment_unix_ms: CIDX_NIL_I64,
        segment_count: 0,
        retention_pending: false,
        bytes: 0,
    }
}

fn cidx_is_canonical_empty_table_entry(slot: u32, entry: &CidxTableEntry) -> bool {
    entry.state == CIDX_STATE_EMPTY
        && entry.block_index == slot
        && entry.epoch_hour == CIDX_NIL_I64
        && entry.hour_generation == 0
        && entry.block_crc == 0
        && entry.from_unix_ms == CIDX_NIL_I64
        && entry.to_unix_ms == CIDX_NIL_I64
        && entry.latest_segment_unix_ms == CIDX_NIL_I64
        && entry.segment_count == 0
        && !entry.retention_pending
        && entry.bytes == 0
}

fn cidx_encode_block(block: &CidxBlock) -> Vec<u8> {
    let mut body = Vec::with_capacity(CIDX_BLOCK_BODY_BYTES);
    body.extend_from_slice(CIDX_BLOCK_MAGIC);
    body.extend_from_slice(&CIDX_VERSION.to_be_bytes());
    body.push(CIDX_STATE_PRESENT);
    body.push(if block.retention_pending { 1 } else { 0 });
    body.extend_from_slice(&block.epoch_hour.to_be_bytes());
    body.extend_from_slice(&block.generation.to_be_bytes());
    body.extend_from_slice(&block.from_unix_ms.to_be_bytes());
    body.extend_from_slice(&block.to_unix_ms.to_be_bytes());
    body.extend_from_slice(&block.latest_segment_unix_ms.to_be_bytes());
    body.extend_from_slice(&block.segment_count.to_be_bytes());
    body.extend_from_slice(&block.bytes.to_be_bytes());
    body.push(0);
    body.extend_from_slice(&0_u32.to_be_bytes());
    body.extend_from_slice(&block.coverage_bitmap);

    let crc = crc32fast::hash(&body);
    let mut payload = body;
    payload.extend_from_slice(&crc.to_be_bytes());
    payload.resize(CIDX_BLOCK_SIZE, 0);
    payload
}

fn cidx_reusable_slot(header: &CidxHeader) -> Option<usize> {
    for slot in 0..header.capacity as usize {
        if header
            .table
            .get(slot)
            .map(|entry| entry.state == CIDX_STATE_EMPTY)
            .unwrap_or(true)
        {
            return Some(slot);
        }
    }

    for slot in 0..header.capacity as usize {
        if header
            .table
            .get(slot)
            .is_some_and(|entry| entry.state == CIDX_STATE_DELETED)
        {
            return Some(slot);
        }
    }

    None
}

fn cidx_patch_slot(header: &mut CidxHeader, existing_slot: Option<usize>) -> Option<usize> {
    if let Some(slot) = existing_slot {
        return Some(slot);
    }

    if let Some(slot) = cidx_reusable_slot(header) {
        return Some(slot);
    }

    cidx_grow_slot(header)
}

fn cidx_grow_slot(header: &mut CidxHeader) -> Option<usize> {
    let slot = header.capacity as usize;

    if header.capacity as usize != slot || header.capacity >= CIDX_MAX_CAPACITY {
        return None;
    }

    let slot_u32 = u32::try_from(slot).ok()?;

    if slot_u32 >= CIDX_MAX_CAPACITY {
        return None;
    }

    header.capacity = header.capacity.checked_add(1)?;

    Some(slot)
}

fn cidx_grown_previous_header_payload(
    mut header: CidxHeader,
    target_capacity: u32,
) -> Option<(u16, Vec<u8>)> {
    while header.capacity < target_capacity {
        cidx_grow_slot(&mut header)?;
    }

    let slot = header.slot;
    let summary = cidx_summary_from_table(&header.table);

    Some((slot, cidx_encode_header(&header, &summary)))
}

fn cidx_coverage_bitmap(
    epoch_hour: i64,
    ranges: &[CidxNativeRange],
) -> [u8; CIDX_COVERAGE_BITMAP_BYTES] {
    let mut bitmap = [0_u8; CIDX_COVERAGE_BITMAP_BYTES];
    let hour_start = (epoch_hour as f64) * 3_600.0;

    for (from, duration) in ranges {
        if !from.is_finite() || !duration.is_finite() || *duration <= 0.0 {
            continue;
        }

        let start = ((*from - hour_start).floor() as i64).clamp(0, CIDX_COVERAGE_SECONDS as i64);
        let end =
            ((*from + *duration - hour_start).ceil() as i64).clamp(0, CIDX_COVERAGE_SECONDS as i64);

        if end <= start {
            continue;
        }

        for second in start..end {
            let second = second as usize;
            let byte = second / 8;
            let bit = 7 - (second % 8);
            bitmap[byte] |= 1 << bit;
        }
    }

    bitmap
}

fn cidx_epoch_hour_for_key(hour_key: &str) -> Option<i64> {
    let parts = hour_key.split('/').collect::<Vec<_>>();
    if parts.len() != 4 {
        return None;
    }

    let year = parts[0].parse::<i32>().ok()?;
    let month = parts[1].parse::<u8>().ok()?;
    let day = parts[2].parse::<u8>().ok()?;
    let hour = parts[3].parse::<u8>().ok()?;

    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || hour > 23 {
        return None;
    }

    let days = days_from_civil(year, month as u32, day as u32);
    Some((days * 24) + hour as i64)
}

fn days_from_civil(year: i32, month: u32, day: u32) -> i64 {
    let year = year - if month <= 2 { 1 } else { 0 };
    let era = if year >= 0 { year } else { year - 399 } / 400;
    let yoe = year - era * 400;
    let month = month as i32;
    let day = day as i32;
    let doy = (153 * (month + if month > 2 { -3 } else { 9 }) + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    (era * 146_097 + doe - 719_468) as i64
}

fn unix_now_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs() as i64)
        .unwrap_or(0)
}

fn unix_now_milliseconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis() as i64)
        .unwrap_or(0)
}

fn read_u16(input: &[u8], offset: usize) -> Option<u16> {
    Some(u16::from_be_bytes(
        input.get(offset..offset + 2)?.try_into().ok()?,
    ))
}

fn read_u32(input: &[u8], offset: usize) -> Option<u32> {
    Some(u32::from_be_bytes(
        input.get(offset..offset + 4)?.try_into().ok()?,
    ))
}

fn read_u64(input: &[u8], offset: usize) -> Option<u64> {
    Some(u64::from_be_bytes(
        input.get(offset..offset + 8)?.try_into().ok()?,
    ))
}

fn read_i64(input: &[u8], offset: usize) -> Option<i64> {
    Some(i64::from_be_bytes(
        input.get(offset..offset + 8)?.try_into().ok()?,
    ))
}

#[derive(Clone, Copy)]
enum IngestOutputMode {
    HlsFmp4Fragments,
    ArchiveFmp4Segments,
    ArchiveFmp4Direct,
    ArchiveFmp4LiveBuffer,
    ArchiveFmp4Discard,
    ArchiveFmp4TempOnly,
    StaticImageLive,
}

impl IngestOutputMode {
    fn from_name(value: &str) -> Option<Self> {
        match value {
            "" | "hls_fmp4_fragments" => Some(Self::HlsFmp4Fragments),
            "archive_fmp4_segments" => Some(Self::ArchiveFmp4Segments),
            "archive_fmp4_direct" => Some(Self::ArchiveFmp4Direct),
            "archive_fmp4_live_buffer" => Some(Self::ArchiveFmp4LiveBuffer),
            "archive_fmp4_discard" => Some(Self::ArchiveFmp4Discard),
            "archive_fmp4_temp_only" => Some(Self::ArchiveFmp4TempOnly),
            "static_image_live" => Some(Self::StaticImageLive),
            _ => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::HlsFmp4Fragments => "hls_fmp4_fragments",
            Self::ArchiveFmp4Segments => "archive_fmp4_segments",
            Self::ArchiveFmp4Direct => "archive_fmp4_direct",
            Self::ArchiveFmp4LiveBuffer => "archive_fmp4_live_buffer",
            Self::ArchiveFmp4Discard => "archive_fmp4_discard",
            Self::ArchiveFmp4TempOnly => "archive_fmp4_temp_only",
            Self::StaticImageLive => "static_image_live",
        }
    }

    fn direct_archive_like(self) -> bool {
        matches!(
            self,
            Self::ArchiveFmp4Direct | Self::ArchiveFmp4LiveBuffer | Self::ArchiveFmp4TempOnly
        )
    }

    fn archive_temp_only(self) -> bool {
        matches!(self, Self::ArchiveFmp4TempOnly)
    }

    fn writes_native_hidx(self) -> bool {
        matches!(self, Self::ArchiveFmp4Direct)
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum AudioCodecMode {
    Disabled,
    Copy,
    Aac,
}

impl AudioCodecMode {
    fn from_name(value: &str) -> Option<Self> {
        match value.trim().to_ascii_lowercase().as_str() {
            "" | "copy" | "source" | "passthrough" => Some(Self::Copy),
            "aac" => Some(Self::Aac),
            "none" | "disabled" | "off" => Some(Self::Disabled),
            _other => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::Disabled => "none",
            Self::Copy => "copy",
            Self::Aac => "aac",
        }
    }
}

fn effective_audio_codec_name(copy_audio: bool, audio_codec: AudioCodecMode) -> &'static str {
    if copy_audio && !matches!(audio_codec, AudioCodecMode::Disabled) {
        audio_codec.as_str()
    } else {
        "none"
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum RtspTransport {
    Tcp,
    Udp,
}

impl RtspTransport {
    fn from_name(value: &str) -> Option<Self> {
        match value.trim().to_ascii_lowercase().as_str() {
            "tcp" => Some(Self::Tcp),
            "udp" => Some(Self::Udp),
            _other => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::Tcp => "tcp",
            Self::Udp => "udp",
        }
    }
}

mod atoms {
    rustler::atoms! {
        ok,
        error,
        busy,
        disabled,
        feature_disabled,
        running,
        stopped,
        failed,
        reconnecting,
        missing,
        unsafe_path,
        eacces,
        eexist,
        einval,
        eisdir,
        enoent,
        enospc,
        enotdir,
        enotempty,
        eperm,
        exdev,
        eio,
        archive_fmp4,
        base_decode_time,
        bytes,
        camera,
        count,
        created_at_unix,
        duration,
        file_count,
        fragment_count,
        from,
        from_unix_ms,
        folder_fingerprint,
        generation,
        hour_key,
        init_byterange,
        init_signature,
        layout,
        length,
        mtime,
        offset,
        payload,
        payload_bytes,
        payload_ref,
        ranges,
        samples,
        segment_byterange,
        sesame_dvr_archive_target_request,
        sesame_dvr_archive_segment_committed,
        sesame_dvr_raw_file_io_result,
        size,
        summary,
        to_unix_ms,
        updated_at_unix,
        version
    }
}

#[derive(Clone)]
struct IngestConfig {
    camera_name: String,
    source: String,
    source_type: String,
    fallback_source: Option<String>,
    lossy_input: bool,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport: RtspTransport,
    input_options_snapshot: Vec<(String, String)>,
    copy_audio: bool,
    webrtc_fast_start: bool,
    audio_codec: AudioCodecMode,
    direct_video_timeline_repair_mode_override: Option<DirectArchiveVideoTimelineRepairMode>,
    output_mode: IngestOutputMode,
    archive_target_plan: SharedArchiveTargetPlan,
    target_request_pid: Option<LocalPid>,
    commit_event_pid: Option<LocalPid>,
    timestamp_plan: license_guard::IngestTimestampPlan,
}

type SharedArchiveTargetPlan = Arc<Mutex<Option<ArchiveTargetPlan>>>;

#[derive(Clone)]
struct ArchiveTargetPlan {
    mode: ArchiveTargetPlanMode,
    volumes: Vec<ArchiveTargetPlanVolume>,
    preview: Option<ArchivePreviewTargetPlan>,
    jpeg_preview: Option<ArchivePreviewTargetPlan>,
    live_buffer_segment_limit: usize,
    cursor: Arc<AtomicUsize>,
}

#[derive(Clone)]
enum ArchiveTargetPlanMode {
    Single,
    RoundRobin,
}

#[derive(Clone)]
struct ArchiveTargetPlanVolume {
    id: String,
    root: String,
    hour_index_writer_id: Option<String>,
    memory_avio: bool,
}

#[derive(Clone)]
struct ArchivePreviewTargetPlan {
    mode: String,
    format: String,
    duration: f64,
    settings_hash: String,
    min_interval_ms: u64,
    jpeg_width: u32,
}

#[derive(Clone)]
struct ArchivePreviewTarget {
    mode: String,
    format: String,
    path: String,
    tmp_path: String,
    duration: f64,
    settings_hash: String,
    min_interval_ms: u64,
    jpeg_width: u32,
}

struct ArchivePreviewGenerated {
    target: ArchivePreviewTarget,
    fact: Option<PreviewGeneratedFact>,
    payload: Option<Vec<u8>>,
}

#[derive(Clone)]
struct ArchiveTarget {
    volume_id: String,
    volume_root: String,
    writer_id: String,
    tmp_path: String,
    segment_path: String,
    relative: String,
    hour_key: String,
    hidx_path: Option<String>,
    cidx_path: Option<String>,
    memory_avio: bool,
    preview_target: Option<ArchivePreviewTarget>,
    jpeg_preview_target: Option<ArchivePreviewTarget>,
}

#[derive(rustler::NifMap)]
struct ActualSegmentCommitContextTerm {
    durable_indexed: bool,
    payload_ref: String,
    payload_bytes: u64,
    writer_id: String,
    cidx_path: String,
}

#[derive(Clone)]
struct HidxHeader {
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

struct HidxPrefixTrimRequest {
    generation: u64,
    live_count: u64,
    created_at_unix: i64,
    updated_at_unix: i64,
    from_unix_ms: Option<i64>,
    to_unix_ms: Option<i64>,
    latest_segment_unix_ms: Option<i64>,
    bytes_total: u64,
    flags: u32,
    layout: u16,
    coverage_bitmap: [u8; HIDX_COVERAGE_BITMAP_BYTES],
    deleted_count: u64,
}

#[derive(Clone)]
struct HidxWriteOp {
    offset: u64,
    payload: Vec<u8>,
}

#[derive(Clone)]
struct HidxAppendIntent {
    writes: Vec<HidxWriteOp>,
    bytes: usize,
}

#[derive(Clone)]
struct HidxIntentGroup {
    path: String,
    volume_id: String,
    queued_ms: i64,
    intents: Vec<HidxAppendIntent>,
}

struct HidxIntentFlushWork {
    by_volume: HashMap<String, VecDeque<HidxIntentGroup>>,
    volume_order: Vec<String>,
    active_by_volume: HashMap<String, usize>,
    remaining: usize,
    max_workers_per_volume: usize,
    cursor: usize,
}

#[derive(Default)]
struct HidxIntentQueue {
    groups: HashMap<String, HidxIntentGroup>,
    enqueue_calls: u64,
    enqueued_groups: u64,
    enqueued_intents: u64,
    coalesced_groups: u64,
    flush_calls: u64,
    flushed_groups: u64,
    flushed_intents: u64,
    failed_groups: u64,
}

#[derive(Clone, Copy, Default)]
struct HidxIntentStats {
    pending_groups: usize,
    pending_intents: usize,
    oldest_queued_ms: i64,
    enqueue_calls: u64,
    enqueued_groups: u64,
    enqueued_intents: u64,
    coalesced_groups: u64,
    flush_calls: u64,
    flushed_groups: u64,
    flushed_intents: u64,
    failed_groups: u64,
}

struct HidxIntentFlushResult {
    failed_group: Option<HidxIntentGroup>,
    flushed_group: bool,
    flushed_intents: u64,
}

struct OutputStreamTemplate {
    mapped: usize,
    codec_id: codec::Id,
    parameters: codec::Parameters,
    time_base: Option<Rational>,
}

struct DirectArchiveSegment {
    target: ArchiveTarget,
    output: DirectArchiveOutput,
    pending_packets: Vec<Option<ffmpeg::Packet>>,
    mux_mode: DirectArchiveMuxMode,
    // Used during startup buffering and by the fallback reorder mode. Direct
    // archive segments are committed only after they are closed, so the bounded
    // fallback buffer does not add client-visible latency. It keeps AAC
    // physically close to matching video only for streams that prove they need
    // it instead of taxing every multi-stream ingest path.
    ready_packets: BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: u64,
    ready_streams_seen: Vec<bool>,
    stream_priorities: Vec<u8>,
    output_time_bases: Vec<Rational>,
    max_sample_durations: Vec<Option<i64>>,
    video_timeline_repair_observed: bool,
    stream_start_ticks: Vec<Option<i64>>,
    last_mux_dts_by_stream: Vec<Option<i64>>,
    last_mux_duration_by_stream: Vec<Option<i64>>,
    // movenc can abort if its internal cluster DTS chain regresses. Keep the
    // per-segment sample chain we actually handed to the muxer so a bad segment
    // is discarded before libavformat can abort the BEAM process.
    mux_dts_history_by_stream: Vec<Vec<DirectArchiveMuxSample>>,
    opened_at: Instant,
    rotate_after: Instant,
    started_unix_ms: u64,
    duration_seconds: f64,
}

struct DirectArchiveOutput {
    octx: ManuallyDrop<format::context::Output>,
    io: Option<CustomAvioOutput>,
}

#[derive(Clone, Copy, Debug)]
struct DirectArchiveMuxSample {
    dts: i64,
    duration: i64,
}

impl DirectArchiveOutput {
    fn context_mut(&mut self) -> &mut format::context::Output {
        &mut self.octx
    }

    fn flush(&mut self) {
        if let Some(io) = &self.io {
            io.flush();
        }
    }

    fn take_memory_payload(&mut self) -> Option<Vec<u8>> {
        self.flush();
        self.io
            .as_mut()
            .and_then(CustomAvioOutput::take_memory_payload)
    }

    fn take_mp4_metadata_capture(&mut self) -> Option<Mp4MetadataCapture> {
        self.flush();
        self.io
            .as_mut()
            .and_then(CustomAvioOutput::take_mp4_metadata_capture)
    }

    fn aborted_reason(&self) -> Option<String> {
        self.io.as_ref().and_then(CustomAvioOutput::aborted_reason)
    }

    fn file_position(&self) -> Option<u64> {
        self.io.as_ref().and_then(CustomAvioOutput::file_position)
    }
}

impl Drop for DirectArchiveOutput {
    fn drop(&mut self) {
        unsafe {
            let context_ptr = self.octx.as_mut_ptr();
            if !context_ptr.is_null() {
                (*context_ptr).pb = ptr::null_mut();
                ffi::avformat_free_context(context_ptr);
            }
        }
    }
}

unsafe impl Send for DirectArchiveOutput {}

struct CustomAvioOutput {
    avio_ctx: *mut ffi::AVIOContext,
    opaque: *mut AvioWriter,
    stats: *const IngestStats,
}

impl CustomAvioOutput {
    fn create_file(
        path: &str,
        volume_id: &str,
        camera_name: &str,
        stats: &IngestStats,
    ) -> Result<Self, String> {
        let open_start = Instant::now();
        let file = fs::File::create(path).map_err(|e| format!("direct_file_open_failed:{e}"))?;
        add_elapsed_ns(&stats.direct_file_open_ns, open_start);
        Self::create(
            AvioWriter::File(AvioFileWriter {
                file,
                volume_id: volume_id.to_string(),
                camera_name: camera_name.to_string(),
                path: path.to_string(),
                stats,
                position: 0,
                writeback_kicked_offset: 0,
                mp4_metadata_capture: Mp4MetadataCapture::default(),
                aborted_reason: None,
            }),
            stats,
        )
    }

    fn create_memory(stats: &IngestStats) -> Result<Self, String> {
        Self::create(
            AvioWriter::Memory(AvioMemoryWriter {
                data: Vec::with_capacity(direct_archive_avio_buffer_size()),
                position: 0,
            }),
            stats,
        )
    }

    fn create(writer: AvioWriter, stats: &IngestStats) -> Result<Self, String> {
        let buffer_size = direct_archive_avio_buffer_size();
        stats
            .direct_file_avio_buffer_size
            .store(buffer_size as u64, Ordering::Relaxed);

        let buffer = unsafe { ffi::av_malloc(buffer_size) };
        if buffer.is_null() {
            return Err("direct_file_avio_buffer_alloc_failed".to_string());
        }

        let writer = Box::new(writer);
        let opaque = Box::into_raw(writer);
        let write_packet =
            Some(unsafe { std::mem::transmute(avio_file_write_packet as AvioWritePacketCallback) });
        let avio_ctx = unsafe {
            ffi::avio_alloc_context(
                buffer as *mut libc::c_uchar,
                buffer_size as libc::c_int,
                1,
                opaque as *mut libc::c_void,
                None,
                write_packet,
                Some(avio_file_seek),
            )
        };

        if avio_ctx.is_null() {
            unsafe {
                ffi::av_free(buffer);
                drop(Box::from_raw(opaque));
            }
            return Err("direct_file_avio_context_alloc_failed".to_string());
        }

        Ok(Self {
            avio_ctx,
            opaque,
            stats,
        })
    }

    fn as_ptr(&self) -> *mut ffi::AVIOContext {
        self.avio_ctx
    }

    fn flush(&self) {
        if self.avio_ctx.is_null() {
            return;
        }

        let start = Instant::now();
        unsafe {
            if !self.stats.is_null() {
                (*self.stats)
                    .direct_file_flush_calls
                    .fetch_add(1, Ordering::Relaxed);
            }

            ffi::avio_flush(self.avio_ctx);

            if !self.stats.is_null() {
                add_elapsed_ns(&(*self.stats).direct_file_flush_ns, start);
            }
        }
    }

    fn take_memory_payload(&mut self) -> Option<Vec<u8>> {
        if self.opaque.is_null() {
            return None;
        }

        unsafe {
            match &mut *self.opaque {
                AvioWriter::Memory(writer) => Some(std::mem::take(&mut writer.data)),
                AvioWriter::File(_) => None,
            }
        }
    }

    fn take_mp4_metadata_capture(&mut self) -> Option<Mp4MetadataCapture> {
        if self.opaque.is_null() {
            return None;
        }

        unsafe {
            match &mut *self.opaque {
                AvioWriter::File(writer) => Some(std::mem::take(&mut writer.mp4_metadata_capture)),
                AvioWriter::Memory(_) => None,
            }
        }
    }

    fn aborted_reason(&self) -> Option<String> {
        if self.opaque.is_null() {
            return None;
        }

        unsafe {
            match &*self.opaque {
                AvioWriter::File(writer) => writer.aborted_reason.clone(),
                AvioWriter::Memory(_) => None,
            }
        }
    }

    fn file_position(&self) -> Option<u64> {
        if self.opaque.is_null() {
            return None;
        }

        unsafe {
            match &*self.opaque {
                AvioWriter::File(writer) => Some(writer.position),
                AvioWriter::Memory(_) => None,
            }
        }
    }
}

impl Drop for CustomAvioOutput {
    fn drop(&mut self) {
        let close_start = Instant::now();
        self.flush();

        unsafe {
            if !self.avio_ctx.is_null() {
                let mut ctx = self.avio_ctx;
                if !(*ctx).buffer.is_null() {
                    ffi::av_freep(&mut (*ctx).buffer as *mut _ as *mut libc::c_void);
                }
                ffi::avio_context_free(&mut ctx);
                self.avio_ctx = ptr::null_mut();
            }

            if !self.opaque.is_null() {
                drop(Box::from_raw(self.opaque));
                self.opaque = ptr::null_mut();
            }

            if !self.stats.is_null() {
                add_elapsed_ns(&(*self.stats).direct_file_close_ns, close_start);
            }
        }
    }
}

unsafe impl Send for CustomAvioOutput {}

type AvioWritePacketCallback =
    unsafe extern "C" fn(*mut libc::c_void, *mut u8, libc::c_int) -> libc::c_int;
type AvioReadPacketCallback =
    unsafe extern "C" fn(*mut libc::c_void, *mut u8, libc::c_int) -> libc::c_int;

enum AvioWriter {
    File(AvioFileWriter),
    Memory(AvioMemoryWriter),
}

struct AvioFileWriter {
    file: fs::File,
    volume_id: String,
    camera_name: String,
    path: String,
    stats: *const IngestStats,
    position: u64,
    // Writeback pipeline: everything below this offset has already been handed to the
    // kernel via an async SYNC_FILE_RANGE_WRITE kick (only advances when the pipeline is
    // enabled and the file outgrows the chunk size).
    writeback_kicked_offset: u64,
    mp4_metadata_capture: Mp4MetadataCapture,
    aborted_reason: Option<String>,
}

struct AvioMemoryWriter {
    data: Vec<u8>,
    position: usize,
}

struct AvioMemoryReader {
    data: Vec<u8>,
    position: usize,
}

struct CustomAvioInput {
    avio_ctx: *mut ffi::AVIOContext,
    opaque: *mut AvioMemoryReader,
}

impl CustomAvioInput {
    fn create(data: Vec<u8>) -> Result<Self, String> {
        let buffer_size = direct_archive_avio_buffer_size().max(32 * 1024);
        let buffer = unsafe { ffi::av_malloc(buffer_size) };
        if buffer.is_null() {
            return Err("memory_input_avio_buffer_alloc_failed".to_string());
        }

        let reader = Box::new(AvioMemoryReader { data, position: 0 });
        let opaque = Box::into_raw(reader);
        let read_packet =
            Some(unsafe { std::mem::transmute(avio_memory_read_packet as AvioReadPacketCallback) });
        let avio_ctx = unsafe {
            ffi::avio_alloc_context(
                buffer as *mut libc::c_uchar,
                buffer_size as libc::c_int,
                0,
                opaque as *mut libc::c_void,
                read_packet,
                None,
                Some(avio_memory_seek),
            )
        };

        if avio_ctx.is_null() {
            unsafe {
                ffi::av_free(buffer);
                drop(Box::from_raw(opaque));
            }
            return Err("memory_input_avio_context_alloc_failed".to_string());
        }

        Ok(Self { avio_ctx, opaque })
    }

    fn as_ptr(&self) -> *mut ffi::AVIOContext {
        self.avio_ctx
    }
}

impl Drop for CustomAvioInput {
    fn drop(&mut self) {
        unsafe {
            if !self.avio_ctx.is_null() {
                let mut ctx = self.avio_ctx;
                if !(*ctx).buffer.is_null() {
                    ffi::av_freep(&mut (*ctx).buffer as *mut _ as *mut libc::c_void);
                }
                ffi::avio_context_free(&mut ctx);
                self.avio_ctx = ptr::null_mut();
            }

            if !self.opaque.is_null() {
                drop(Box::from_raw(self.opaque));
                self.opaque = ptr::null_mut();
            }
        }
    }
}

unsafe impl Send for CustomAvioInput {}

struct MemoryInputContext {
    ictx: ManuallyDrop<format::context::Input>,
    _avio: CustomAvioInput,
}

impl MemoryInputContext {
    fn context_mut(&mut self) -> &mut format::context::Input {
        &mut self.ictx
    }
}

impl Drop for MemoryInputContext {
    fn drop(&mut self) {
        unsafe {
            let mut context_ptr = self.ictx.as_mut_ptr();
            if !context_ptr.is_null() {
                (*context_ptr).pb = ptr::null_mut();
                ffi::avformat_close_input(&mut context_ptr);
            }
        }
    }
}

unsafe extern "C" fn avio_memory_read_packet(
    opaque: *mut libc::c_void,
    buf: *mut u8,
    buf_size: libc::c_int,
) -> libc::c_int {
    if opaque.is_null() || buf.is_null() || buf_size < 0 {
        return -libc::EINVAL;
    }

    let reader = &mut *(opaque as *mut AvioMemoryReader);
    if reader.position >= reader.data.len() {
        return ffi::AVERROR_EOF;
    }

    let requested = buf_size as usize;
    let remaining = reader.data.len().saturating_sub(reader.position);
    let count = requested.min(remaining);
    if count == 0 {
        return ffi::AVERROR_EOF;
    }

    ptr::copy_nonoverlapping(reader.data.as_ptr().add(reader.position), buf, count);
    reader.position += count;
    count as libc::c_int
}

unsafe extern "C" fn avio_memory_seek(
    opaque: *mut libc::c_void,
    offset: i64,
    whence: libc::c_int,
) -> i64 {
    if opaque.is_null() {
        return i64::from(-libc::EINVAL);
    }

    let reader = &mut *(opaque as *mut AvioMemoryReader);
    if whence == ffi::AVSEEK_SIZE {
        return reader.data.len() as i64;
    }

    let whence = whence & !ffi::AVSEEK_FORCE;
    let next = match whence {
        value if value == libc::SEEK_SET => offset,
        value if value == libc::SEEK_CUR => reader.position as i64 + offset,
        value if value == libc::SEEK_END => reader.data.len() as i64 + offset,
        _ => return i64::from(-libc::EINVAL),
    };

    if next < 0 {
        return i64::from(-libc::EINVAL);
    }

    let Ok(position) = usize::try_from(next) else {
        return i64::from(-libc::EOVERFLOW);
    };

    reader.position = position;
    next
}

unsafe extern "C" fn avio_file_write_packet(
    opaque: *mut libc::c_void,
    buf: *mut u8,
    buf_size: libc::c_int,
) -> libc::c_int {
    if opaque.is_null() || buf.is_null() || buf_size < 0 {
        return -libc::EINVAL;
    }

    if buf_size == 0 {
        return 0;
    }

    let writer = &mut *(opaque as *mut AvioWriter);
    let data = std::slice::from_raw_parts(buf, buf_size as usize);
    match writer {
        AvioWriter::File(writer) => {
            if writer.aborted_reason.is_some() {
                return -libc::ETIMEDOUT;
            }

            let acquire_start = Instant::now();
            let acquire_timeout_ms = native_io_gateway_config().archive_write_acquire_timeout_ms;
            let permit = if acquire_timeout_ms == 0 {
                NATIVE_IO_GATEWAY.acquire(
                    NativeIoGatewayClass::ArchiveWrite,
                    &writer.volume_id,
                    data.len(),
                    writer.stats,
                )
            } else {
                match NATIVE_IO_GATEWAY.acquire_with_timeout(
                    NativeIoGatewayClass::ArchiveWrite,
                    &writer.volume_id,
                    data.len(),
                    writer.stats,
                    Duration::from_millis(acquire_timeout_ms),
                ) {
                    Some(permit) => permit,
                    None => {
                        let gateway_wait_ns = duration_to_ns(acquire_start.elapsed());
                        let reason = format!(
                            "direct_archive_write_acquire_timeout:timeout_ms={}:volume={}:bytes={}",
                            acquire_timeout_ms,
                            writer.volume_id,
                            data.len()
                        );
                        writer.aborted_reason = Some(reason.clone());
                        record_avio_output_write(0, gateway_wait_ns, 0);
                        if !writer.stats.is_null() {
                            let stats = &*writer.stats;
                            stats
                                .direct_io_gateway_write_timeouts
                                .fetch_add(1, Ordering::Relaxed);
                        }
                        eprintln!(
                            "native direct archive write acquire timed out camera={} volume={} path={} bytes={} timeout_ms={}",
                            writer.camera_name,
                            writer.volume_id,
                            writer.path,
                            data.len(),
                            acquire_timeout_ms
                        );
                        return -libc::ETIMEDOUT;
                    }
                }
            };
            let gateway_wait_ns = permit.wait_ns();
            let start = Instant::now();

            let write_offset = writer.position;
            let result = writer.file.write_all(data);
            let file_write_ns = duration_to_ns(start.elapsed());
            record_avio_output_write(file_write_ns, gateway_wait_ns, data.len());
            if !writer.stats.is_null() {
                let stats = &*writer.stats;
                stats
                    .direct_file_write_calls
                    .fetch_add(1, Ordering::Relaxed);
                stats
                    .direct_file_write_bytes
                    .fetch_add(data.len() as u64, Ordering::Relaxed);
                stats
                    .direct_file_write_ns
                    .fetch_add(file_write_ns, Ordering::Relaxed);
            }

            match result {
                Ok(()) => {
                    writer
                        .mp4_metadata_capture
                        .observe_write(write_offset, data);
                    writer.position = write_offset.saturating_add(data.len() as u64);
                    if direct_archive_writeback_pipeline_enabled() {
                        let chunk_bytes = direct_archive_writeback_chunk_bytes();
                        if chunk_bytes > 0
                            && writer
                                .position
                                .saturating_sub(writer.writeback_kicked_offset)
                                >= chunk_bytes
                        {
                            // Async kick of the accumulated range: hands the chunk to the
                            // kernel elevator now instead of letting the whole file land on
                            // the writeback deadline as one burst. Never blocks.
                            writeback_kick_range(
                                &writer.file,
                                writer.writeback_kicked_offset,
                                writer.position - writer.writeback_kicked_offset,
                            );
                            writer.writeback_kicked_offset = writer.position;
                            if !writer.stats.is_null() {
                                let stats = &*writer.stats;
                                stats.direct_writeback_kicks.fetch_add(1, Ordering::Relaxed);
                            }
                        }
                    }
                    buf_size
                }
                Err(error) => avio_error_code(&error),
            }
        }
        AvioWriter::Memory(writer) => {
            let result = writer.write(data);
            record_avio_output_write(0, 0, data.len());
            match result {
                Ok(()) => buf_size,
                Err(code) => code,
            }
        }
    }
}

unsafe extern "C" fn avio_file_seek(
    opaque: *mut libc::c_void,
    offset: i64,
    whence: libc::c_int,
) -> i64 {
    if opaque.is_null() {
        return i64::from(-libc::EINVAL);
    }

    let writer = &mut *(opaque as *mut AvioWriter);
    match writer {
        AvioWriter::File(writer) => avio_file_seek_inner(writer, offset, whence),
        AvioWriter::Memory(writer) => writer.seek(offset, whence),
    }
}

unsafe fn avio_file_seek_inner(
    writer: &mut AvioFileWriter,
    offset: i64,
    whence: libc::c_int,
) -> i64 {
    if whence == ffi::AVSEEK_SIZE {
        return match writer.file.metadata() {
            Ok(metadata) => metadata.len() as i64,
            Err(error) => i64::from(avio_error_code(&error)),
        };
    }

    let start = Instant::now();
    if !writer.stats.is_null() {
        (*writer.stats)
            .direct_file_seek_calls
            .fetch_add(1, Ordering::Relaxed);
    }

    let result = match avio_seek_from(offset, whence) {
        Ok(seek_from) => {
            if let Err(error) = flush_avio_file_writer(writer) {
                Err(error)
            } else {
                writer.file.seek(seek_from)
            }
        }
        Err(error_code) => return i64::from(error_code),
    };

    if !writer.stats.is_null() {
        add_elapsed_ns(&(*writer.stats).direct_file_seek_ns, start);
    }

    match result {
        Ok(position) => {
            writer.position = position;
            writer.mp4_metadata_capture.note_position(position);
            position as i64
        }
        Err(error) => i64::from(avio_error_code(&error)),
    }
}

impl AvioMemoryWriter {
    fn write(&mut self, data: &[u8]) -> Result<(), libc::c_int> {
        let end = self
            .position
            .checked_add(data.len())
            .ok_or(-libc::EOVERFLOW)?;

        if end > self.data.len() {
            self.data.resize(end, 0);
        }

        self.data[self.position..end].copy_from_slice(data);
        self.position = end;
        Ok(())
    }

    fn seek(&mut self, offset: i64, whence: libc::c_int) -> i64 {
        if whence == ffi::AVSEEK_SIZE {
            return self.data.len() as i64;
        }

        let whence = whence & !ffi::AVSEEK_FORCE;
        let next = match whence {
            value if value == libc::SEEK_SET => offset,
            value if value == libc::SEEK_CUR => self.position as i64 + offset,
            value if value == libc::SEEK_END => self.data.len() as i64 + offset,
            _ => return i64::from(-libc::EINVAL),
        };

        if next < 0 {
            return i64::from(-libc::EINVAL);
        }

        let Ok(position) = usize::try_from(next) else {
            return i64::from(-libc::EOVERFLOW);
        };

        self.position = position;
        next
    }
}

fn flush_avio_file_writer(writer: &mut AvioFileWriter) -> Result<(), std::io::Error> {
    let start = Instant::now();
    let result = writer.file.flush();

    if !writer.stats.is_null() {
        unsafe {
            (*writer.stats)
                .direct_file_flush_calls
                .fetch_add(1, Ordering::Relaxed);
            add_elapsed_ns(&(*writer.stats).direct_file_flush_ns, start);
        }
    }

    result
}

fn avio_seek_from(offset: i64, whence: libc::c_int) -> Result<SeekFrom, libc::c_int> {
    let whence = whence & !ffi::AVSEEK_FORCE;

    match whence {
        value if value == libc::SEEK_SET => {
            if offset < 0 {
                Err(-libc::EINVAL)
            } else {
                Ok(SeekFrom::Start(offset as u64))
            }
        }
        value if value == libc::SEEK_CUR => Ok(SeekFrom::Current(offset)),
        value if value == libc::SEEK_END => Ok(SeekFrom::End(offset)),
        _ => Err(-libc::EINVAL),
    }
}

fn avio_error_code(error: &std::io::Error) -> libc::c_int {
    -error.raw_os_error().unwrap_or(libc::EIO)
}

fn direct_archive_output_as(
    path: &str,
    volume_id: &str,
    camera_name: &str,
    format_name: &str,
    stats: &IngestStats,
) -> Result<DirectArchiveOutput, String> {
    let custom_io = CustomAvioOutput::create_file(path, volume_id, camera_name, stats)?;
    let c_path = CString::new(path).map_err(|_| "direct_output_path_contains_nul".to_string())?;
    let c_format =
        CString::new(format_name).map_err(|_| "direct_output_format_contains_nul".to_string())?;
    let mut context_ptr = ptr::null_mut();

    let result = unsafe {
        ffi::avformat_alloc_output_context2(
            &mut context_ptr,
            ptr::null_mut(),
            c_format.as_ptr(),
            c_path.as_ptr(),
        )
    };

    if result != 0 || context_ptr.is_null() {
        unsafe {
            if !context_ptr.is_null() {
                ffi::avformat_free_context(context_ptr);
            }
        }
        return Err(format!("direct_output_context_alloc_failed:{result}"));
    }

    unsafe {
        (*context_ptr).pb = custom_io.as_ptr();
        (*context_ptr).flags |= ffi::AVFMT_FLAG_CUSTOM_IO;
        Ok(DirectArchiveOutput {
            octx: ManuallyDrop::new(format::context::Output::wrap(context_ptr)),
            io: Some(custom_io),
        })
    }
}

fn direct_archive_output_as_memory(
    path: &str,
    format_name: &str,
    stats: &IngestStats,
) -> Result<DirectArchiveOutput, String> {
    let custom_io = CustomAvioOutput::create_memory(stats)?;
    let c_path = CString::new(path).map_err(|_| "direct_output_path_contains_nul".to_string())?;
    let c_format =
        CString::new(format_name).map_err(|_| "direct_output_format_contains_nul".to_string())?;
    let mut context_ptr = ptr::null_mut();

    let result = unsafe {
        ffi::avformat_alloc_output_context2(
            &mut context_ptr,
            ptr::null_mut(),
            c_format.as_ptr(),
            c_path.as_ptr(),
        )
    };

    if result != 0 || context_ptr.is_null() {
        unsafe {
            if !context_ptr.is_null() {
                ffi::avformat_free_context(context_ptr);
            }
        }
        return Err(format!("direct_output_context_alloc_failed:{result}"));
    }

    unsafe {
        (*context_ptr).pb = custom_io.as_ptr();
        (*context_ptr).flags |= ffi::AVFMT_FLAG_CUSTOM_IO;
        Ok(DirectArchiveOutput {
            octx: ManuallyDrop::new(format::context::Output::wrap(context_ptr)),
            io: Some(custom_io),
        })
    }
}

fn input_from_memory(
    input_label: &str,
    payload: Vec<u8>,
    options: Dictionary,
) -> Result<MemoryInputContext, String> {
    let avio = CustomAvioInput::create(payload)?;
    let source = CString::new(input_label).map_err(|_| "memory_input_label_contains_nul")?;

    unsafe {
        let mut ps = ffi::avformat_alloc_context();
        if ps.is_null() {
            return Err("memory_input_context_alloc_failed".to_string());
        }

        (*ps).pb = avio.as_ptr();
        (*ps).flags |= ffi::AVFMT_FLAG_CUSTOM_IO;

        let mut opts = options.disown();
        let open_result =
            ffi::avformat_open_input(&mut ps, source.as_ptr(), ptr::null_mut(), &mut opts);
        Dictionary::own(opts);

        if open_result != 0 {
            if !ps.is_null() {
                (*ps).pb = ptr::null_mut();
            }
            close_or_free_input_context(&mut ps);
            return Err(format!(
                "memory_input_open_failed:{}",
                ffmpeg::Error::from(open_result)
            ));
        }

        let stream_info_result = ffi::avformat_find_stream_info(ps, ptr::null_mut());
        if stream_info_result < 0 {
            (*ps).pb = ptr::null_mut();
            ffi::avformat_close_input(&mut ps);
            return Err(format!(
                "memory_stream_info_failed:{}",
                ffmpeg::Error::from(stream_info_result)
            ));
        }

        Ok(MemoryInputContext {
            ictx: ManuallyDrop::new(format::context::Input::wrap(ps)),
            _avio: avio,
        })
    }
}

fn direct_archive_avio_buffer_size() -> usize {
    std::env::var(DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_ENV)
        .ok()
        .and_then(|value| value.trim().parse::<usize>().ok())
        .filter(|value| *value > 0)
        .map(|value| {
            value.clamp(
                DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_MIN,
                DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_MAX,
            )
        })
        .unwrap_or(DIRECT_ARCHIVE_AVIO_BUFFER_SIZE_DEFAULT)
}

struct ReadyMuxPacket {
    sort_dts_us: i64,
    stream_priority: u8,
    stream: usize,
    serial: u64,
    packet: ffmpeg::Packet,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DirectArchiveMuxMode {
    Fast,
    ReorderFallback,
}

impl DirectArchiveMuxMode {
    fn as_str(self) -> &'static str {
        match self {
            Self::Fast => "fast",
            Self::ReorderFallback => "reorder_fallback",
        }
    }

    fn as_usize(self) -> usize {
        match self {
            Self::Fast => 0,
            Self::ReorderFallback => 1,
        }
    }

    fn from_usize(value: usize) -> Self {
        match value {
            1 => Self::ReorderFallback,
            _ => Self::Fast,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DirectArchiveMp4FragmentMode {
    Keyframe,
    Segment,
}

impl DirectArchiveMp4FragmentMode {
    fn as_str(self) -> &'static str {
        match self {
            Self::Keyframe => "keyframe",
            Self::Segment => "segment",
        }
    }

    fn movflags(self) -> &'static str {
        match self {
            Self::Keyframe => DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS,
            Self::Segment => DIRECT_ARCHIVE_MP4_SEGMENT_MOVFLAGS,
        }
    }
}

fn direct_archive_mp4_fragment_mode() -> DirectArchiveMp4FragmentMode {
    let value = std::env::var(DIRECT_ARCHIVE_MP4_FRAGMENT_MODE_ENV).ok();
    direct_archive_mp4_fragment_mode_from_value(value.as_deref())
}

fn direct_archive_mp4_fragment_mode_from_value(
    value: Option<&str>,
) -> DirectArchiveMp4FragmentMode {
    match value.map(|value| value.trim().to_ascii_lowercase()) {
        Some(value) if matches!(value.as_str(), "keyframe" | "frag_keyframe") => {
            DirectArchiveMp4FragmentMode::Keyframe
        }
        Some(value)
            if matches!(
                value.as_str(),
                "segment" | "single" | "single_fragment" | "frag_custom" | "custom"
            ) =>
        {
            DirectArchiveMp4FragmentMode::Segment
        }
        // Direct archive files are already rotated on video keyframe boundaries.
        // Extra keyframe fragments inside one HLS segment increase movenc close
        // and patch churn without creating a useful HLS boundary.
        _other => DirectArchiveMp4FragmentMode::Segment,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DirectArchiveVideoTimelineRepairMode {
    Auto = 0,
    Always = 1,
    Off = 2,
}

impl DirectArchiveVideoTimelineRepairMode {
    fn as_str(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Always => "always",
            Self::Off => "off",
        }
    }

    fn as_usize(self) -> usize {
        self as usize
    }

    fn from_usize(value: usize) -> Self {
        match value {
            1 => Self::Always,
            2 => Self::Off,
            _ => Self::Auto,
        }
    }
}

fn direct_archive_video_timeline_repair_mode() -> DirectArchiveVideoTimelineRepairMode {
    DirectArchiveVideoTimelineRepairMode::from_usize(
        DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE.load(Ordering::Relaxed),
    )
}

fn direct_archive_effective_video_timeline_repair_mode(
    override_mode: Option<DirectArchiveVideoTimelineRepairMode>,
) -> (DirectArchiveVideoTimelineRepairMode, &'static str) {
    match override_mode {
        Some(mode) => (mode, "stream"),
        None => (direct_archive_video_timeline_repair_mode(), "global"),
    }
}

fn direct_archive_video_timeline_repair_mode_from_value(
    value: Option<&str>,
) -> DirectArchiveVideoTimelineRepairMode {
    match value.map(|value| value.trim().to_ascii_lowercase()) {
        Some(value) if matches!(value.as_str(), "always" | "on" | "true" | "1") => {
            DirectArchiveVideoTimelineRepairMode::Always
        }
        Some(value) if matches!(value.as_str(), "off" | "false" | "0" | "disabled") => {
            DirectArchiveVideoTimelineRepairMode::Off
        }
        _other => DirectArchiveVideoTimelineRepairMode::Auto,
    }
}

fn direct_archive_video_timeline_repair_mode_override_from_value(
    value: Option<&str>,
) -> Option<DirectArchiveVideoTimelineRepairMode> {
    match value.map(|value| value.trim().to_ascii_lowercase()) {
        Some(value) if matches!(value.as_str(), "" | "default" | "global") => None,
        Some(value) if matches!(value.as_str(), "auto") => {
            Some(DirectArchiveVideoTimelineRepairMode::Auto)
        }
        Some(value) if matches!(value.as_str(), "always" | "on" | "true" | "1") => {
            Some(DirectArchiveVideoTimelineRepairMode::Always)
        }
        Some(value) if matches!(value.as_str(), "off" | "false" | "0" | "disabled") => {
            Some(DirectArchiveVideoTimelineRepairMode::Off)
        }
        _other => None,
    }
}

fn direct_archive_store_video_timeline_repair_mode(mode: DirectArchiveVideoTimelineRepairMode) {
    DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE.store(mode.as_usize(), Ordering::Relaxed);
}

fn direct_archive_store_video_timeline_repair_mode_from_env() {
    direct_archive_store_video_timeline_repair_mode(
        direct_archive_video_timeline_repair_mode_from_value(
            std::env::var(DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE_ENV)
                .ok()
                .as_deref(),
        ),
    );
}

impl PartialEq for ReadyMuxPacket {
    fn eq(&self, other: &Self) -> bool {
        (
            self.sort_dts_us,
            self.stream_priority,
            self.stream,
            self.serial,
        ) == (
            other.sort_dts_us,
            other.stream_priority,
            other.stream,
            other.serial,
        )
    }
}

impl Eq for ReadyMuxPacket {}

impl PartialOrd for ReadyMuxPacket {
    fn partial_cmp(&self, other: &Self) -> Option<CmpOrdering> {
        Some(self.cmp(other))
    }
}

impl Ord for ReadyMuxPacket {
    fn cmp(&self, other: &Self) -> CmpOrdering {
        (
            self.sort_dts_us,
            self.stream_priority,
            self.stream,
            self.serial,
        )
            .cmp(&(
                other.sort_dts_us,
                other.stream_priority,
                other.stream,
                other.serial,
            ))
    }
}

#[derive(Clone, Debug)]
struct DirectArchiveTimelineState {
    next_fragment_sequence: u32,
    next_decode_time_by_stream: Vec<Option<u64>>,
    mux_mode: DirectArchiveMuxMode,
    last_segment_received_at: Option<Instant>,
    // Writeback pipeline stage N-1: the previous finalized segment path, waiting for its
    // WAIT_BEFORE|WRITE|WAIT_AFTER + DONTNEED at the next segment close.
    writeback_prev_segment_path: Option<String>,
}

impl DirectArchiveTimelineState {
    fn new(stream_count: usize) -> Self {
        Self {
            next_fragment_sequence: 0,
            next_decode_time_by_stream: vec![None; stream_count],
            mux_mode: DirectArchiveMuxMode::Fast,
            last_segment_received_at: None,
            writeback_prev_segment_path: None,
        }
    }
}

#[derive(Clone, Debug)]
struct DirectArchiveMp4Info {
    file_len: u64,
    moov_end: Option<u64>,
    init_signature: Option<String>,
    base_decode_time: Option<u64>,
    fragment_count: u32,
}

struct Mp4BoxHeader {
    kind: [u8; 4],
    header_size: u64,
    end: u64,
}

#[derive(Clone, Copy, Default)]
struct Mp4TfhdInfo {
    track_id: Option<u32>,
    default_sample_duration: Option<(u64, u32)>,
}

#[derive(Clone, Copy)]
struct Mp4TfdtInfo {
    version: u8,
    value_offset: u64,
    value: u64,
}

#[derive(Clone, Copy)]
struct Mp4TrunInfo {
    content_offset: u64,
    end: u64,
}

#[derive(Clone, Copy, Debug)]
struct Mp4DurationRepair {
    replacement_duration: u32,
    min_duration: u32,
    force_replacement: bool,
}

#[derive(Clone, Copy, Default)]
struct Mp4TrackDurationStats {
    sample_count: u64,
    duration_sum: u64,
}

#[derive(Clone, Default)]
struct Mp4MetadataCapture {
    ranges: Vec<Mp4CapturedRange>,
    pending_header: Vec<u8>,
    pending_header_start: u64,
    active_box: Option<Mp4CaptureBox>,
    cursor: u64,
    file_len: u64,
    captured_bytes: usize,
    invalid: bool,
}

#[derive(Clone)]
struct Mp4CapturedRange {
    offset: u64,
    data: Vec<u8>,
}

#[derive(Clone, Copy)]
struct Mp4CaptureBox {
    end: u64,
    store_payload: bool,
}

impl Mp4MetadataCapture {
    fn observe_write(&mut self, offset: u64, mut data: &[u8]) {
        if data.is_empty() || self.invalid {
            return;
        }

        if offset != self.cursor {
            self.invalidate();
            return;
        }

        self.file_len = self.file_len.max(offset.saturating_add(data.len() as u64));

        while !data.is_empty() && !self.invalid {
            if let Some(active_box) = self.active_box {
                if active_box.end < self.cursor {
                    self.invalidate();
                    break;
                }

                let remaining = active_box.end.saturating_sub(self.cursor);
                let take = remaining.min(data.len() as u64) as usize;
                if take == 0 {
                    self.active_box = None;
                    self.pending_header_start = self.cursor;
                    continue;
                }

                let chunk = &data[..take];
                if active_box.store_payload {
                    self.capture_range(self.cursor, chunk);
                }
                self.cursor = self.cursor.saturating_add(take as u64);
                data = &data[take..];

                if self.cursor >= active_box.end {
                    self.active_box = None;
                    self.pending_header_start = self.cursor;
                }
                continue;
            }

            if self.pending_header.is_empty() {
                self.pending_header_start = self.cursor;
            }

            let needed = match self.pending_header_needed() {
                Ok(needed) => needed,
                Err(()) => {
                    self.invalidate();
                    break;
                }
            };
            let remaining = needed.saturating_sub(self.pending_header.len());
            let take = remaining.min(data.len());
            self.pending_header.extend_from_slice(&data[..take]);
            self.cursor = self.cursor.saturating_add(take as u64);
            data = &data[take..];

            if self.pending_header.len() < needed {
                continue;
            }

            let Some(active_box) = self.finish_pending_header() else {
                self.invalidate();
                break;
            };
            self.active_box = Some(active_box);
            if self.cursor >= active_box.end {
                self.active_box = None;
                self.pending_header_start = self.cursor;
            }
        }
    }

    fn note_position(&mut self, position: u64) {
        if self.invalid {
            return;
        }
        if position != self.cursor {
            self.invalidate();
        }
    }

    fn usable(&self) -> bool {
        !self.invalid
            && self.pending_header.is_empty()
            && self.active_box.is_none()
            && self.file_len > 0
            && !self.ranges.is_empty()
    }

    fn pending_header_needed(&self) -> Result<usize, ()> {
        if self.pending_header.len() < 8 {
            return Ok(8);
        }

        let size32 = u32::from_be_bytes([
            self.pending_header[0],
            self.pending_header[1],
            self.pending_header[2],
            self.pending_header[3],
        ]);
        if size32 == 1 {
            Ok(16)
        } else {
            Ok(8)
        }
    }

    fn finish_pending_header(&mut self) -> Option<Mp4CaptureBox> {
        if self.pending_header.len() < 8 {
            return None;
        }

        let size32 = u32::from_be_bytes([
            self.pending_header[0],
            self.pending_header[1],
            self.pending_header[2],
            self.pending_header[3],
        ]);
        let kind = [
            self.pending_header[4],
            self.pending_header[5],
            self.pending_header[6],
            self.pending_header[7],
        ];
        let (size, header_size) = if size32 == 1 {
            if self.pending_header.len() < 16 {
                return None;
            }
            let mut largesize = [0_u8; 8];
            largesize.copy_from_slice(&self.pending_header[8..16]);
            (u64::from_be_bytes(largesize), 16_u64)
        } else if size32 == 0 {
            return None;
        } else {
            (u64::from(size32), 8_u64)
        };

        if size < header_size {
            return None;
        }
        let end = self.pending_header_start.checked_add(size)?;
        if end < self.cursor {
            return None;
        }

        let header_start = self.pending_header_start;
        let header = std::mem::take(&mut self.pending_header);
        self.capture_range(header_start, &header);
        Some(Mp4CaptureBox {
            end,
            store_payload: &kind != b"mdat",
        })
    }

    fn capture_range(&mut self, offset: u64, data: &[u8]) {
        if data.is_empty() || self.invalid {
            return;
        }

        let Some(next_captured) = self.captured_bytes.checked_add(data.len()) else {
            self.invalidate();
            return;
        };
        if next_captured > DIRECT_ARCHIVE_MP4_METADATA_CAPTURE_MAX_BYTES {
            self.invalidate();
            return;
        }

        if let Some(last) = self.ranges.last_mut() {
            let last_end = last.offset.saturating_add(last.data.len() as u64);
            if last_end == offset {
                last.data.extend_from_slice(data);
                self.captured_bytes = next_captured;
                return;
            }
        }

        self.ranges.push(Mp4CapturedRange {
            offset,
            data: data.to_vec(),
        });
        self.captured_bytes = next_captured;
    }

    fn invalidate(&mut self) {
        self.invalid = true;
        self.ranges.clear();
        self.pending_header.clear();
        self.active_box = None;
        self.captured_bytes = 0;
    }
}

struct CapturedMp4File {
    file_len: u64,
    ranges: Vec<Mp4CapturedRange>,
    writes: Vec<(u64, Vec<u8>)>,
}

impl CapturedMp4File {
    fn from_capture(capture: &Mp4MetadataCapture) -> Result<Self, String> {
        if !capture.usable() {
            return Err("direct_mp4_metadata_capture_unusable".to_string());
        }

        Ok(Self {
            file_len: capture.file_len,
            ranges: capture.ranges.clone(),
            writes: Vec::new(),
        })
    }

    fn take_writes(self) -> Vec<(u64, Vec<u8>)> {
        self.writes
    }

    fn find_range_index(&self, offset: u64) -> Option<usize> {
        self.ranges.iter().position(|range| {
            let end = range.offset.saturating_add(range.data.len() as u64);
            offset >= range.offset && offset < end
        })
    }
}

struct SharedState {
    stop: AtomicBool,
    input_watchdog_abort: AtomicBool,
    input_watchdog_reset_unix_ms: AtomicU64,
    input_open_timeout_ms: u64,
    input_stall_timeout_ms: u64,
    archive_parent_dir: Mutex<Option<String>>,
    archive_target_plan: SharedArchiveTargetPlan,
    status: Mutex<IngestStatus>,
    metadata: Mutex<Option<IngestMetadata>>,
    stats: IngestStats,
}

#[derive(Clone)]
enum IngestStatus {
    Running,
    Reconnecting(String),
    Stopped,
    Failed(String),
}

struct IngestResource {
    shared: Arc<SharedState>,
    thread: Mutex<Option<thread::JoinHandle<()>>>,
}

struct IngestStats {
    camera_name: String,
    thread_name: String,
    native_thread_id: AtomicI64,
    copy_audio: bool,
    webrtc_fast_start: bool,
    audio_codec: String,
    rtsp_transport: String,
    lossy_input: bool,
    input_options: Vec<(String, String)>,
    source_fallback_configured: bool,
    source_fallback_attempts: AtomicU64,
    source_fallback_active: AtomicBool,
    output_mode: String,
    direct_video_timeline_repair_mode_override: Option<DirectArchiveVideoTimelineRepairMode>,
    timestamp_plan_key: String,
    timestamp_anchor_backed: bool,
    timestamp_normalize: bool,
    packets_total: AtomicU64,
    bytes_in: AtomicU64,
    packet_size_buckets: [AtomicU64; PACKET_SIZE_BUCKET_COUNT],
    video_packets: AtomicU64,
    audio_packets: AtomicU64,
    skipped_packets: AtomicU64,
    audio_bitstream_filter_dropped_packets: AtomicU64,
    audio_transcode_dropped_packets: AtomicU64,
    input_open_ns: AtomicU64,
    output_setup_ns: AtomicU64,
    write_header_ns: AtomicU64,
    input_read_ns: AtomicU64,
    input_read_thread_cpu_ns: AtomicU64,
    input_read_calls: AtomicU64,
    input_read_packets: AtomicU64,
    input_read_empty: AtomicU64,
    input_read_errors: AtomicU64,
    input_recoverable_read_errors: AtomicU64,
    packet_process_ns: AtomicU64,
    packet_process_thread_cpu_ns: AtomicU64,
    direct_packet_timestamp_fill_ns: AtomicU64,
    direct_packet_webrtc_sample_ns: AtomicU64,
    direct_packet_template_repair_ns: AtomicU64,
    direct_packet_header_ready_check_ns: AtomicU64,
    direct_packet_rotate_check_ns: AtomicU64,
    direct_packet_hevc_probe_ns: AtomicU64,
    timestamp_normalize_ns: AtomicU64,
    write_packet_ns: AtomicU64,
    bitstream_filter_ns: AtomicU64,
    audio_transcode_ns: AtomicU64,
    webrtc_broadcast_ns: AtomicU64,
    archive_target_requests: AtomicU64,
    archive_target_plan_enabled: bool,
    archive_target_local_requests: AtomicU64,
    archive_target_wait_ns: AtomicU64,
    archive_target_timeouts: AtomicU64,
    archive_target_max_wait_ns: AtomicU64,
    archive_target_mkdir_ns: AtomicU64,
    archive_commit_events: AtomicU64,
    archive_commit_notify_ns: AtomicU64,
    direct_segment_opens: AtomicU64,
    direct_segment_open_ns: AtomicU64,
    direct_output_open_ns: AtomicU64,
    direct_write_header_ns: AtomicU64,
    direct_segment_close_ns: AtomicU64,
    direct_reorder_ns: AtomicU64,
    direct_output_write_ns: AtomicU64,
    direct_output_write_calls: AtomicU64,
    direct_output_write_bytes: AtomicU64,
    direct_output_write_thread_cpu_ns: AtomicU64,
    direct_output_write_self_ns: AtomicU64,
    direct_output_write_file_ns: AtomicU64,
    direct_output_write_gateway_wait_ns: AtomicU64,
    direct_output_write_avio_callbacks: AtomicU64,
    direct_output_write_avio_bytes: AtomicU64,
    direct_output_write_slow_calls: AtomicU64,
    direct_output_write_max_ns: AtomicU64,
    direct_output_write_duration_buckets: [AtomicU64; DIRECT_OUTPUT_WRITE_DURATION_BUCKET_COUNT],
    direct_output_write_single_stream_ns: AtomicU64,
    direct_output_write_single_stream_thread_cpu_ns: AtomicU64,
    direct_output_write_fast_multi_stream_ns: AtomicU64,
    direct_output_write_fast_multi_stream_thread_cpu_ns: AtomicU64,
    direct_output_write_reorder_fallback_ns: AtomicU64,
    direct_output_write_reorder_fallback_thread_cpu_ns: AtomicU64,
    direct_mux_guard_checks: AtomicU64,
    direct_mux_guard_adjustments: AtomicU64,
    direct_mux_guard_shift_ticks: AtomicU64,
    direct_mux_guard_max_shift_ticks: AtomicU64,
    direct_file_write_ns: AtomicU64,
    direct_file_write_calls: AtomicU64,
    direct_file_write_bytes: AtomicU64,
    direct_file_seek_ns: AtomicU64,
    direct_file_seek_calls: AtomicU64,
    direct_file_flush_ns: AtomicU64,
    direct_file_flush_calls: AtomicU64,
    direct_file_open_ns: AtomicU64,
    direct_file_close_ns: AtomicU64,
    direct_file_avio_buffer_size: AtomicU64,
    direct_io_gateway_permits: AtomicU64,
    direct_io_gateway_waits: AtomicU64,
    direct_io_gateway_wait_ns: AtomicU64,
    direct_io_gateway_write_permits: AtomicU64,
    direct_io_gateway_write_waits: AtomicU64,
    direct_io_gateway_write_wait_ns: AtomicU64,
    direct_io_gateway_commit_permits: AtomicU64,
    direct_io_gateway_commit_waits: AtomicU64,
    direct_io_gateway_commit_wait_ns: AtomicU64,
    direct_io_gateway_write_timeouts: AtomicU64,
    direct_archive_dropped_segments: AtomicU64,
    direct_archive_dropped_bytes: AtomicU64,
    direct_writeback_kicks: AtomicU64,
    direct_writeback_waits: AtomicU64,
    direct_writeback_wait_ns: AtomicU64,
    direct_io_gateway_global_queued_bytes_max: AtomicU64,
    direct_io_gateway_volume_queued_bytes_max: AtomicU64,
    direct_io_gateway_global_inflight_bytes_max: AtomicU64,
    direct_io_gateway_volume_inflight_bytes_max: AtomicU64,
    direct_mux_single_stream_ns: AtomicU64,
    direct_mux_single_stream_thread_cpu_ns: AtomicU64,
    direct_mux_fast_multi_stream_ns: AtomicU64,
    direct_mux_fast_multi_stream_thread_cpu_ns: AtomicU64,
    direct_mux_reorder_fallback_ns: AtomicU64,
    direct_mux_reorder_fallback_thread_cpu_ns: AtomicU64,
    direct_mux_mode: AtomicUsize,
    direct_reorder_fallbacks: AtomicU64,
    direct_reorder_fallback_max_gap_us: AtomicU64,
    direct_write_trailer_ns: AtomicU64,
    direct_mp4_patch_ns: AtomicU64,
    direct_tfdt_patch_ns: AtomicU64,
    direct_video_timeline_patch_ns: AtomicU64,
    direct_continuous_timeline_patch_ns: AtomicU64,
    direct_mp4_metadata_capture_patches: AtomicU64,
    direct_mp4_metadata_capture_fallbacks: AtomicU64,
    direct_mp4_metadata_capture_patch_bytes: AtomicU64,
    direct_video_timeline_repair_runs: AtomicU64,
    direct_video_timeline_repair_skipped: AtomicU64,
    direct_video_timeline_repair_signals: AtomicU64,
    direct_rename_ns: AtomicU64,
    finish_ns: AtomicU64,
    started_unix_ms: AtomicU64,
    last_packet_unix_ms: AtomicU64,
}

#[derive(Clone)]
struct IngestMetadata {
    streams: Vec<StreamMetadata>,
    format_bit_rate: Option<i64>,
}

#[derive(Clone)]
struct StreamMetadata {
    index: i64,
    codec_type: String,
    codec_name: String,
    profile: Option<String>,
    level: Option<i64>,
    width: Option<i64>,
    height: Option<i64>,
    avg_frame_rate: Option<String>,
    r_frame_rate: Option<String>,
    bit_rate: Option<i64>,
    sample_rate: Option<i64>,
}

impl IngestStats {
    fn new(
        camera_name: String,
        thread_name: String,
        copy_audio: bool,
        webrtc_fast_start: bool,
        audio_codec: AudioCodecMode,
        rtsp_transport: RtspTransport,
        is_rtsp_source: bool,
        lossy_input: bool,
        input_options: Vec<(String, String)>,
        source_fallback_configured: bool,
        output_mode: IngestOutputMode,
        direct_video_timeline_repair_mode_override: Option<DirectArchiveVideoTimelineRepairMode>,
        timestamp_plan: &license_guard::IngestTimestampPlan,
        archive_target_plan_enabled: bool,
    ) -> Self {
        Self {
            camera_name,
            thread_name,
            native_thread_id: AtomicI64::new(0),
            copy_audio,
            webrtc_fast_start,
            audio_codec: effective_audio_codec_name(copy_audio, audio_codec).to_string(),
            rtsp_transport: if is_rtsp_source {
                rtsp_transport.as_str().to_string()
            } else {
                String::new()
            },
            lossy_input,
            input_options,
            source_fallback_configured,
            source_fallback_attempts: AtomicU64::new(0),
            source_fallback_active: AtomicBool::new(false),
            output_mode: output_mode.as_str().to_string(),
            direct_video_timeline_repair_mode_override,
            timestamp_plan_key: timestamp_plan.plan_key.clone(),
            timestamp_anchor_backed: timestamp_plan.anchor_backed,
            timestamp_normalize: timestamp_plan.timestamp_normalize,
            packets_total: AtomicU64::new(0),
            bytes_in: AtomicU64::new(0),
            packet_size_buckets: std::array::from_fn(|_| AtomicU64::new(0)),
            video_packets: AtomicU64::new(0),
            audio_packets: AtomicU64::new(0),
            skipped_packets: AtomicU64::new(0),
            audio_bitstream_filter_dropped_packets: AtomicU64::new(0),
            audio_transcode_dropped_packets: AtomicU64::new(0),
            input_open_ns: AtomicU64::new(0),
            output_setup_ns: AtomicU64::new(0),
            write_header_ns: AtomicU64::new(0),
            input_read_ns: AtomicU64::new(0),
            input_read_thread_cpu_ns: AtomicU64::new(0),
            input_read_calls: AtomicU64::new(0),
            input_read_packets: AtomicU64::new(0),
            input_read_empty: AtomicU64::new(0),
            input_read_errors: AtomicU64::new(0),
            input_recoverable_read_errors: AtomicU64::new(0),
            packet_process_ns: AtomicU64::new(0),
            packet_process_thread_cpu_ns: AtomicU64::new(0),
            direct_packet_timestamp_fill_ns: AtomicU64::new(0),
            direct_packet_webrtc_sample_ns: AtomicU64::new(0),
            direct_packet_template_repair_ns: AtomicU64::new(0),
            direct_packet_header_ready_check_ns: AtomicU64::new(0),
            direct_packet_rotate_check_ns: AtomicU64::new(0),
            direct_packet_hevc_probe_ns: AtomicU64::new(0),
            timestamp_normalize_ns: AtomicU64::new(0),
            write_packet_ns: AtomicU64::new(0),
            bitstream_filter_ns: AtomicU64::new(0),
            audio_transcode_ns: AtomicU64::new(0),
            webrtc_broadcast_ns: AtomicU64::new(0),
            archive_target_requests: AtomicU64::new(0),
            archive_target_plan_enabled,
            archive_target_local_requests: AtomicU64::new(0),
            archive_target_wait_ns: AtomicU64::new(0),
            archive_target_timeouts: AtomicU64::new(0),
            archive_target_max_wait_ns: AtomicU64::new(0),
            archive_target_mkdir_ns: AtomicU64::new(0),
            archive_commit_events: AtomicU64::new(0),
            archive_commit_notify_ns: AtomicU64::new(0),
            direct_segment_opens: AtomicU64::new(0),
            direct_segment_open_ns: AtomicU64::new(0),
            direct_output_open_ns: AtomicU64::new(0),
            direct_write_header_ns: AtomicU64::new(0),
            direct_segment_close_ns: AtomicU64::new(0),
            direct_reorder_ns: AtomicU64::new(0),
            direct_output_write_ns: AtomicU64::new(0),
            direct_output_write_calls: AtomicU64::new(0),
            direct_output_write_bytes: AtomicU64::new(0),
            direct_output_write_thread_cpu_ns: AtomicU64::new(0),
            direct_output_write_self_ns: AtomicU64::new(0),
            direct_output_write_file_ns: AtomicU64::new(0),
            direct_output_write_gateway_wait_ns: AtomicU64::new(0),
            direct_output_write_avio_callbacks: AtomicU64::new(0),
            direct_output_write_avio_bytes: AtomicU64::new(0),
            direct_output_write_slow_calls: AtomicU64::new(0),
            direct_output_write_max_ns: AtomicU64::new(0),
            direct_output_write_duration_buckets: std::array::from_fn(|_| AtomicU64::new(0)),
            direct_output_write_single_stream_ns: AtomicU64::new(0),
            direct_output_write_single_stream_thread_cpu_ns: AtomicU64::new(0),
            direct_output_write_fast_multi_stream_ns: AtomicU64::new(0),
            direct_output_write_fast_multi_stream_thread_cpu_ns: AtomicU64::new(0),
            direct_output_write_reorder_fallback_ns: AtomicU64::new(0),
            direct_output_write_reorder_fallback_thread_cpu_ns: AtomicU64::new(0),
            direct_mux_guard_checks: AtomicU64::new(0),
            direct_mux_guard_adjustments: AtomicU64::new(0),
            direct_mux_guard_shift_ticks: AtomicU64::new(0),
            direct_mux_guard_max_shift_ticks: AtomicU64::new(0),
            direct_file_write_ns: AtomicU64::new(0),
            direct_file_write_calls: AtomicU64::new(0),
            direct_file_write_bytes: AtomicU64::new(0),
            direct_file_seek_ns: AtomicU64::new(0),
            direct_file_seek_calls: AtomicU64::new(0),
            direct_file_flush_ns: AtomicU64::new(0),
            direct_file_flush_calls: AtomicU64::new(0),
            direct_file_open_ns: AtomicU64::new(0),
            direct_file_close_ns: AtomicU64::new(0),
            direct_file_avio_buffer_size: AtomicU64::new(0),
            direct_io_gateway_permits: AtomicU64::new(0),
            direct_io_gateway_waits: AtomicU64::new(0),
            direct_io_gateway_wait_ns: AtomicU64::new(0),
            direct_io_gateway_write_permits: AtomicU64::new(0),
            direct_io_gateway_write_waits: AtomicU64::new(0),
            direct_io_gateway_write_wait_ns: AtomicU64::new(0),
            direct_io_gateway_commit_permits: AtomicU64::new(0),
            direct_io_gateway_commit_waits: AtomicU64::new(0),
            direct_io_gateway_commit_wait_ns: AtomicU64::new(0),
            direct_io_gateway_write_timeouts: AtomicU64::new(0),
            direct_archive_dropped_segments: AtomicU64::new(0),
            direct_archive_dropped_bytes: AtomicU64::new(0),
            direct_writeback_kicks: AtomicU64::new(0),
            direct_writeback_waits: AtomicU64::new(0),
            direct_writeback_wait_ns: AtomicU64::new(0),
            direct_io_gateway_global_queued_bytes_max: AtomicU64::new(0),
            direct_io_gateway_volume_queued_bytes_max: AtomicU64::new(0),
            direct_io_gateway_global_inflight_bytes_max: AtomicU64::new(0),
            direct_io_gateway_volume_inflight_bytes_max: AtomicU64::new(0),
            direct_mux_single_stream_ns: AtomicU64::new(0),
            direct_mux_single_stream_thread_cpu_ns: AtomicU64::new(0),
            direct_mux_fast_multi_stream_ns: AtomicU64::new(0),
            direct_mux_fast_multi_stream_thread_cpu_ns: AtomicU64::new(0),
            direct_mux_reorder_fallback_ns: AtomicU64::new(0),
            direct_mux_reorder_fallback_thread_cpu_ns: AtomicU64::new(0),
            direct_mux_mode: AtomicUsize::new(DirectArchiveMuxMode::Fast.as_usize()),
            direct_reorder_fallbacks: AtomicU64::new(0),
            direct_reorder_fallback_max_gap_us: AtomicU64::new(0),
            direct_write_trailer_ns: AtomicU64::new(0),
            direct_mp4_patch_ns: AtomicU64::new(0),
            direct_tfdt_patch_ns: AtomicU64::new(0),
            direct_video_timeline_patch_ns: AtomicU64::new(0),
            direct_continuous_timeline_patch_ns: AtomicU64::new(0),
            direct_mp4_metadata_capture_patches: AtomicU64::new(0),
            direct_mp4_metadata_capture_fallbacks: AtomicU64::new(0),
            direct_mp4_metadata_capture_patch_bytes: AtomicU64::new(0),
            direct_video_timeline_repair_runs: AtomicU64::new(0),
            direct_video_timeline_repair_skipped: AtomicU64::new(0),
            direct_video_timeline_repair_signals: AtomicU64::new(0),
            direct_rename_ns: AtomicU64::new(0),
            finish_ns: AtomicU64::new(0),
            started_unix_ms: AtomicU64::new(unix_epoch_ms()),
            last_packet_unix_ms: AtomicU64::new(0),
        }
    }
}

#[derive(Default)]
struct TimestampState {
    base_dts: Option<i64>,
    last_dts: Option<i64>,
    last_duration: Option<i64>,
    last_raw_dts: Option<i64>,
    wrap_offset: i64,
}

#[derive(Clone)]
struct InputStreamInfo {
    medium: media::Type,
    codec_id: codec::Id,
    audio_sample_rate: Option<u32>,
    audio_channels: Option<u8>,
    h264_parameter_sets: Vec<Vec<u8>>,
    hevc_parameter_sets: Vec<Vec<u8>>,
}

struct BufferedPacket {
    ist_index: usize,
    packet: ffmpeg::Packet,
}

struct AudioAacTranscoder {
    mapped: usize,
    filter: filter::Graph,
    decoder: codec::decoder::Audio,
    encoder: codec::encoder::audio::Encoder,
    input_time_base: Rational,
    output_time_base: Rational,
    output_parameters: codec::Parameters,
    generated_duration: i64,
    next_pts: Option<i64>,
}

impl AudioAacTranscoder {
    fn new(ist: &ffmpeg::format::stream::Stream<'_>, mapped: usize) -> Result<Self, String> {
        let input_time_base = ist.time_base();
        let input_parameters = ist.parameters();
        let decoder_codec_id = input_parameters.id();
        let mut decoder_builder =
            codec::context::Context::from_parameters(input_parameters.clone())
                .map_err(|e| format!("aac_decoder_context_failed:{e}"))?
                .decoder();
        decoder_builder.set_packet_time_base(input_time_base);
        let mut decoder = decoder_builder
            .audio()
            .map_err(|e| format!("aac_decoder_open_failed:{decoder_codec_id:?}:{e}"))?;

        let input_channel_layout = audio_decoder_channel_layout(&decoder);
        if decoder.channel_layout().is_empty() {
            decoder.set_channel_layout(input_channel_layout);
        }

        let codec =
            encoder::find(codec::Id::AAC).ok_or_else(|| "aac_encoder_not_found".to_string())?;
        let audio_codec = codec
            .audio()
            .map_err(|e| format!("aac_encoder_audio_failed:{e}"))?;
        let mut encoder = codec::context::Context::new_with_codec(codec)
            .encoder()
            .audio()
            .map_err(|e| format!("aac_encoder_context_failed:{e}"))?;

        let source_channels = input_channel_layout
            .channels()
            .max(decoder.channels() as i32)
            .max(1);
        let output_channel_layout = audio_codec
            .channel_layouts()
            .map(|layouts| layouts.best(source_channels))
            .unwrap_or_else(|| ffmpeg::ChannelLayout::default(source_channels));
        let sample_rate = hls_aac_transcode_sample_rate();
        let sample_format = audio_codec
            .formats()
            .and_then(|mut formats| formats.next())
            .unwrap_or_else(|| decoder.format());
        let bit_rate = decoder
            .bit_rate()
            .max(default_aac_bit_rate(output_channel_layout.channels()));

        encoder.set_flags(codec::Flags::GLOBAL_HEADER);
        encoder.set_rate(sample_rate as i32);
        encoder.set_channel_layout(output_channel_layout);
        encoder.set_format(sample_format);
        encoder.set_bit_rate(bit_rate);
        encoder.set_time_base((1, sample_rate as i32));

        let encoder = encoder
            .open_as(codec)
            .map_err(|e| format!("aac_encoder_open_failed:{e}"))?;
        let output_time_base = encoder.time_base();
        let output_parameters: codec::Parameters = (&encoder).into();
        let generated_duration = encoder.frame_size().max(1) as i64;
        let input_sample_rate =
            audio_filter_input_sample_rate(decoder.rate(), &input_parameters, sample_rate);
        let filter = build_audio_aac_filter(
            input_time_base,
            decoder.format(),
            input_channel_layout,
            input_sample_rate,
            sample_rate,
            &encoder,
        )?;

        Ok(Self {
            mapped,
            filter,
            decoder,
            encoder,
            input_time_base,
            output_time_base,
            output_parameters,
            generated_duration,
            next_pts: None,
        })
    }

    fn transcode_packet(
        &mut self,
        mut packet: ffmpeg::Packet,
        packet_time_base: Rational,
    ) -> Result<Vec<ffmpeg::Packet>, String> {
        packet.rescale_ts(packet_time_base, self.input_time_base);
        self.decoder
            .send_packet(&packet)
            .map_err(|e| format!("aac_decoder_send_failed:{e}"))?;
        self.receive_decoded_frames()
    }

    fn flush(&mut self) -> Result<Vec<ffmpeg::Packet>, String> {
        self.decoder
            .send_eof()
            .map_err(|e| format!("aac_decoder_eof_failed:{e}"))?;
        let mut packets = self.receive_decoded_frames()?;
        self.filter
            .get("in")
            .ok_or_else(|| "aac_filter_input_missing".to_string())?
            .source()
            .flush()
            .map_err(|e| format!("aac_filter_flush_failed:{e}"))?;
        self.drain_filtered_frames(&mut packets)?;
        self.encoder
            .send_eof()
            .map_err(|e| format!("aac_encoder_eof_failed:{e}"))?;
        self.drain_encoded_packets(&mut packets)?;
        Ok(packets)
    }

    fn receive_decoded_frames(&mut self) -> Result<Vec<ffmpeg::Packet>, String> {
        let mut packets = Vec::new();
        let mut decoded = frame::Audio::empty();

        loop {
            match self.decoder.receive_frame(&mut decoded) {
                Ok(()) => {
                    let timestamp = decoded.timestamp();
                    decoded.set_pts(timestamp);
                    self.filter
                        .get("in")
                        .ok_or_else(|| "aac_filter_input_missing".to_string())?
                        .source()
                        .add(&decoded)
                        .map_err(|e| format!("aac_filter_add_failed:{e}"))?;
                    self.drain_filtered_frames(&mut packets)?;
                    decoded = frame::Audio::empty();
                }
                Err(error) if ffmpeg_again_or_eof(&error) => break,
                Err(error) => return Err(format!("aac_decoder_receive_failed:{error}")),
            }
        }

        Ok(packets)
    }

    fn drain_filtered_frames(&mut self, packets: &mut Vec<ffmpeg::Packet>) -> Result<(), String> {
        let mut filtered = frame::Audio::empty();

        loop {
            match self
                .filter
                .get("out")
                .ok_or_else(|| "aac_filter_output_missing".to_string())?
                .sink()
                .frame(&mut filtered)
            {
                Ok(()) => {
                    self.send_frame_to_encoder(&filtered, packets)?;
                    self.drain_encoded_packets(packets)?;
                    filtered = frame::Audio::empty();
                }
                Err(error) if ffmpeg_again_or_eof(&error) => break,
                Err(error) => return Err(format!("aac_filter_receive_failed:{error}")),
            }
        }

        Ok(())
    }

    fn send_frame_to_encoder(
        &mut self,
        frame: &frame::Audio,
        packets: &mut Vec<ffmpeg::Packet>,
    ) -> Result<(), String> {
        match self.encoder.send_frame(frame) {
            Ok(()) => Ok(()),
            Err(error) if ffmpeg_eagain(&error) => {
                self.drain_encoded_packets(packets)?;
                self.encoder
                    .send_frame(frame)
                    .map_err(|e| format!("aac_encoder_send_failed:{e}"))
            }
            Err(error) => Err(format!("aac_encoder_send_failed:{error}")),
        }
    }

    fn drain_encoded_packets(&mut self, packets: &mut Vec<ffmpeg::Packet>) -> Result<(), String> {
        loop {
            let mut encoded = ffmpeg::Packet::empty();
            match self.encoder.receive_packet(&mut encoded) {
                Ok(()) => {
                    stamp_transcoded_audio_packet(
                        &mut encoded,
                        &mut self.next_pts,
                        self.generated_duration,
                    );
                    encoded.set_stream(self.mapped);
                    packets.push(encoded);
                }
                Err(error) if ffmpeg_again_or_eof(&error) => break,
                Err(error) => return Err(format!("aac_encoder_receive_failed:{error}")),
            }
        }

        Ok(())
    }
}

fn stamp_transcoded_audio_packet(
    packet: &mut ffmpeg::Packet,
    next_pts: &mut Option<i64>,
    fallback_duration: i64,
) {
    let duration = sane_duration(packet.duration(), fallback_duration).max(1);
    let timestamp = packet
        .dts()
        .or_else(|| packet.pts())
        .or(*next_pts)
        .unwrap_or(0);

    if packet.dts().is_none() {
        packet.set_dts(Some(timestamp));
    }
    if packet.pts().is_none() {
        packet.set_pts(Some(timestamp));
    }
    packet.set_duration(duration);

    let anchor = packet.dts().or_else(|| packet.pts()).unwrap_or(timestamp);
    *next_pts = Some(anchor.saturating_add(duration));
}

fn build_audio_aac_filter(
    input_time_base: Rational,
    input_format: ffmpeg::format::Sample,
    input_channel_layout: ffmpeg::ChannelLayout,
    input_sample_rate: u32,
    output_sample_rate: u32,
    encoder: &codec::encoder::audio::Encoder,
) -> Result<filter::Graph, String> {
    let mut graph = filter::Graph::new();
    let args = format!(
        "time_base={}:sample_rate={}:sample_fmt={}:channel_layout=0x{:x}",
        input_time_base,
        input_sample_rate,
        input_format.name(),
        input_channel_layout.bits()
    );

    graph
        .add(
            &filter::find("abuffer").ok_or_else(|| "aac_filter_abuffer_missing".to_string())?,
            "in",
            &args,
        )
        .map_err(|e| format!("aac_filter_abuffer_failed:{e}"))?;
    graph
        .add(
            &filter::find("abuffersink")
                .ok_or_else(|| "aac_filter_abuffersink_missing".to_string())?,
            "out",
            "",
        )
        .map_err(|e| format!("aac_filter_abuffersink_failed:{e}"))?;

    {
        let mut out = graph
            .get("out")
            .ok_or_else(|| "aac_filter_output_missing".to_string())?;

        out.set_sample_format(encoder.format());
        out.set_channel_layout(encoder.channel_layout());
        out.set_sample_rate(output_sample_rate);
    }

    graph
        .output("in", 0)
        .map_err(|e| format!("aac_filter_output_link_failed:{e}"))?
        .input("out", 0)
        .map_err(|e| format!("aac_filter_input_link_failed:{e}"))?
        .parse(&aac_audio_filter_spec(
            output_sample_rate,
            encoder.format(),
            encoder.channel_layout(),
        ))
        .map_err(|e| format!("aac_filter_parse_failed:{e}"))?;
    graph
        .validate()
        .map_err(|e| format!("aac_filter_validate_failed:{e}"))?;

    if let Some(codec) = encoder.codec() {
        if !codec
            .capabilities()
            .contains(codec::Capabilities::VARIABLE_FRAME_SIZE)
        {
            graph
                .get("out")
                .ok_or_else(|| "aac_filter_output_missing".to_string())?
                .sink()
                .set_frame_size(encoder.frame_size());
        }
    }

    Ok(graph)
}

fn aac_audio_filter_spec(
    output_sample_rate: u32,
    output_format: ffmpeg::format::Sample,
    output_channel_layout: ffmpeg::ChannelLayout,
) -> String {
    format!(
        "aresample={},aformat=sample_fmts={}:sample_rates={}:channel_layouts=0x{:x}",
        output_sample_rate,
        output_format.name(),
        output_sample_rate,
        output_channel_layout.bits()
    )
}

fn audio_decoder_channel_layout(decoder: &codec::decoder::Audio) -> ffmpeg::ChannelLayout {
    let layout = decoder.channel_layout();
    if !layout.is_empty() {
        return layout;
    }

    ffmpeg::ChannelLayout::default((decoder.channels() as i32).max(1))
}

fn default_aac_bit_rate(channels: i32) -> usize {
    if channels > 1 {
        128_000
    } else {
        64_000
    }
}

fn hls_aac_transcode_sample_rate() -> u32 {
    HLS_AAC_TRANSCODE_SAMPLE_RATE
}

fn audio_filter_input_sample_rate(
    decoder_sample_rate: u32,
    input_parameters: &codec::Parameters,
    fallback_sample_rate: u32,
) -> u32 {
    if decoder_sample_rate > 0 {
        decoder_sample_rate
    } else {
        audio_parameters_sample_rate(input_parameters).unwrap_or(fallback_sample_rate)
    }
}

fn audio_parameters_sample_rate(parameters: &codec::Parameters) -> Option<u32> {
    unsafe { positive_u32((*parameters.as_ptr()).sample_rate) }
}

fn ffmpeg_again_or_eof(error: &ffmpeg::Error) -> bool {
    ffmpeg_eagain(error) || matches!(error, ffmpeg::Error::Eof)
}

fn ffmpeg_eagain(error: &ffmpeg::Error) -> bool {
    matches!(
        error,
        ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        }
    )
}

fn ffmpeg_eio(error: &ffmpeg::Error) -> bool {
    matches!(
        error,
        ffmpeg::Error::Other { errno } if *errno == ffi::AVERROR(libc::EIO)
    )
}

#[repr(C)]
struct AVBitStreamFilterCompat {
    _private: [u8; 0],
}

#[repr(C)]
struct AVBSFContextCompat {
    av_class: *const libc::c_void,
    filter: *const AVBitStreamFilterCompat,
    #[cfg(libavcodec_bsf_has_internal)]
    internal: *mut libc::c_void,
    priv_data: *mut libc::c_void,
    par_in: *mut ffi::AVCodecParameters,
    par_out: *mut ffi::AVCodecParameters,
    time_base_in: ffi::AVRational,
    time_base_out: ffi::AVRational,
}

unsafe extern "C" {
    fn av_bsf_get_by_name(name: *const libc::c_char) -> *const AVBitStreamFilterCompat;
    fn av_bsf_alloc(
        filter: *const AVBitStreamFilterCompat,
        ctx: *mut *mut AVBSFContextCompat,
    ) -> libc::c_int;
    fn av_bsf_init(ctx: *mut AVBSFContextCompat) -> libc::c_int;
    fn av_bsf_free(ctx: *mut *mut AVBSFContextCompat);
    fn av_bsf_send_packet(ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket) -> libc::c_int;
    fn av_bsf_receive_packet(ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket) -> libc::c_int;
}

struct BitstreamFilter {
    ctx: *mut AVBSFContextCompat,
    error_prefix: &'static str,
}

impl BitstreamFilter {
    fn aac_adtstoasc(parameters: &codec::Parameters, time_base: Rational) -> Result<Self, String> {
        Self::new("aac_adtstoasc", parameters, time_base, "aac_bsf")
    }

    fn extract_extradata(
        parameters: &codec::Parameters,
        time_base: Rational,
    ) -> Result<Self, String> {
        Self::new(
            "extract_extradata",
            parameters,
            time_base,
            "extract_extradata_bsf",
        )
    }

    fn new(
        name: &str,
        parameters: &codec::Parameters,
        time_base: Rational,
        error_prefix: &'static str,
    ) -> Result<Self, String> {
        unsafe {
            let name = CString::new(name).map_err(|_| format!("{error_prefix}_name_invalid"))?;
            let filter = av_bsf_get_by_name(name.as_ptr());

            if filter.is_null() {
                return Err(format!("{error_prefix}_not_found"));
            }

            let mut ctx = std::ptr::null_mut();
            let alloc_result = av_bsf_alloc(filter, &mut ctx);

            if alloc_result < 0 {
                return Err(format_av_error(
                    &format!("{error_prefix}_alloc_failed"),
                    alloc_result,
                ));
            }

            if ctx.is_null() {
                return Err(format!("{error_prefix}_alloc_returned_null"));
            }

            let copy_result = ffi::avcodec_parameters_copy((*ctx).par_in, parameters.as_ptr());

            if copy_result < 0 {
                av_bsf_free(&mut ctx);
                return Err(format_av_error(
                    &format!("{error_prefix}_parameters_copy_failed"),
                    copy_result,
                ));
            }

            (*ctx).time_base_in = time_base.into();

            let init_result = av_bsf_init(ctx);

            if init_result < 0 {
                av_bsf_free(&mut ctx);
                return Err(format_av_error(
                    &format!("{error_prefix}_init_failed"),
                    init_result,
                ));
            }

            Ok(Self { ctx, error_prefix })
        }
    }

    fn output_parameters(&self) -> Result<codec::Parameters, String> {
        unsafe {
            let mut parameters = codec::Parameters::new();
            let copy_result =
                ffi::avcodec_parameters_copy(parameters.as_mut_ptr(), (*self.ctx).par_out);

            if copy_result < 0 {
                return Err(format_av_error(
                    &format!("{}_output_parameters_copy_failed", self.error_prefix),
                    copy_result,
                ));
            }

            Ok(parameters)
        }
    }

    fn filter_packet(&mut self, mut packet: ffmpeg::Packet) -> Result<Vec<ffmpeg::Packet>, String> {
        unsafe {
            let send_result = av_bsf_send_packet(self.ctx, packet.as_mut_ptr());

            if send_result < 0 {
                return Err(format_av_error(
                    &format!("{}_send_packet_failed", self.error_prefix),
                    send_result,
                ));
            }

            let mut packets = Vec::new();

            loop {
                let mut filtered = ffmpeg::Packet::empty();
                let receive_result = av_bsf_receive_packet(self.ctx, filtered.as_mut_ptr());

                if receive_result == 0 {
                    packets.push(filtered);
                    continue;
                }

                if receive_result == ffi::AVERROR(libc::EAGAIN)
                    || receive_result == ffi::AVERROR_EOF
                {
                    break;
                }

                return Err(format_av_error(
                    &format!("{}_receive_packet_failed", self.error_prefix),
                    receive_result,
                ));
            }

            Ok(packets)
        }
    }
}

impl Drop for BitstreamFilter {
    fn drop(&mut self) {
        unsafe {
            av_bsf_free(&mut self.ctx);
        }
    }
}

fn recoverable_audio_bitstream_filter_error(
    config: &IngestConfig,
    info: &InputStreamInfo,
    reason: &str,
) -> bool {
    config.lossy_input
        && info.medium == media::Type::Audio
        && info.codec_id == codec::Id::AAC
        && (reason.starts_with("aac_bsf_receive_packet_failed:")
            || reason.starts_with("aac_bsf_send_packet_failed:"))
}

fn recoverable_audio_transcode_error(
    config: &IngestConfig,
    info: &InputStreamInfo,
    reason: &str,
) -> bool {
    config.lossy_input
        && info.medium == media::Type::Audio
        && (reason.starts_with("aac_decoder_send_failed:")
            || reason.starts_with("aac_decoder_receive_failed:"))
}

fn record_recoverable_audio_bitstream_filter_drop(stats: &IngestStats) {
    stats
        .audio_bitstream_filter_dropped_packets
        .fetch_add(1, Ordering::Relaxed);
    stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
}

fn record_recoverable_audio_transcode_drop(stats: &IngestStats) {
    stats
        .audio_transcode_dropped_packets
        .fetch_add(1, Ordering::Relaxed);
    stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
}

static FFMPEG_INIT: Lazy<Result<(), String>> = Lazy::new(|| {
    ffmpeg::init().map_err(|e| format!("ffmpeg_init_failed:{e}"))?;
    ffmpeg::format::network::init();
    log::set_level(log::Level::Error);
    unsafe {
        ffi::av_log_set_level(ffmpeg_log_level_from_env());
        ffi::av_log_set_callback(Some(sesame_ffmpeg_log_callback));
    }
    Ok(())
});

static FFMPEG_LOG_LIMITER: Lazy<Mutex<FfmpegLogLimiter>> =
    Lazy::new(|| Mutex::new(FfmpegLogLimiter::from_env()));

thread_local! {
    static FFMPEG_LOG_STREAM_NAME: RefCell<Option<String>> = const { RefCell::new(None) };
    static CURRENT_AVIO_OUTPUT_WRITE_COUNTERS: Cell<*mut AvioOutputWriteCounters> =
        const { Cell::new(ptr::null_mut()) };
}

#[derive(Clone, Copy, Default)]
struct AvioOutputWriteCounters {
    file_write_ns: u64,
    gateway_wait_ns: u64,
    callbacks: u64,
    bytes: u64,
}

struct AvioOutputWriteCountersScope;

impl Drop for AvioOutputWriteCountersScope {
    fn drop(&mut self) {
        CURRENT_AVIO_OUTPUT_WRITE_COUNTERS.with(|slot| slot.set(ptr::null_mut()));
    }
}

fn with_avio_output_write_counters<F, R>(fun: F) -> (R, AvioOutputWriteCounters)
where
    F: FnOnce() -> R,
{
    let mut counters = AvioOutputWriteCounters::default();
    let counters_ptr = &mut counters as *mut AvioOutputWriteCounters;

    // FFmpeg calls our custom AVIO write callback synchronously on the current
    // ingest thread while av_write_frame runs. Keep this scoped TLS pointer only
    // for that call so the callback can split mux wall time into movenc self,
    // gateway wait and real file write without changing the write path.
    CURRENT_AVIO_OUTPUT_WRITE_COUNTERS.with(|slot| slot.set(counters_ptr));
    let _scope = AvioOutputWriteCountersScope;
    let result = fun();

    (result, counters)
}

fn record_avio_output_write(file_write_ns: u64, gateway_wait_ns: u64, bytes: usize) {
    CURRENT_AVIO_OUTPUT_WRITE_COUNTERS.with(|slot| {
        let counters = slot.get();
        if counters.is_null() {
            return;
        }

        unsafe {
            (*counters).file_write_ns = (*counters).file_write_ns.saturating_add(file_write_ns);
            (*counters).gateway_wait_ns =
                (*counters).gateway_wait_ns.saturating_add(gateway_wait_ns);
            (*counters).callbacks = (*counters).callbacks.saturating_add(1);
            (*counters).bytes = (*counters).bytes.saturating_add(bytes as u64);
        }
    });
}

fn record_direct_output_write_duration(stats: &IngestStats, duration_ns: u64) {
    let bucket_index = DIRECT_OUTPUT_WRITE_DURATION_BUCKET_LIMITS_NS
        .iter()
        .position(|limit| duration_ns <= *limit)
        .unwrap_or(DIRECT_OUTPUT_WRITE_DURATION_BUCKET_COUNT - 1);

    stats.direct_output_write_duration_buckets[bucket_index].fetch_add(1, Ordering::Relaxed);
}

struct FfmpegLogStreamScope;

#[cfg(any(target_arch = "aarch64", target_arch = "arm"))]
type FfmpegVaList = ffi::va_list;

#[cfg(not(any(target_arch = "aarch64", target_arch = "arm")))]
type FfmpegVaList = *mut ffi::__va_list_tag;

impl FfmpegLogStreamScope {
    fn new(stream_name: &str) -> Self {
        FFMPEG_LOG_STREAM_NAME.with(|slot| {
            *slot.borrow_mut() = Some(stream_name.to_string());
        });

        Self
    }
}

impl Drop for FfmpegLogStreamScope {
    fn drop(&mut self) {
        FFMPEG_LOG_STREAM_NAME.with(|slot| {
            *slot.borrow_mut() = None;
        });
    }
}

#[derive(Hash, Eq, PartialEq)]
struct FfmpegLogKey {
    stream: String,
    signature: String,
}

struct FfmpegLogWindow {
    started_at: Instant,
    emitted: usize,
    suppressed: u64,
}

struct FfmpegLogLimiter {
    window_ms: u64,
    burst: usize,
    global_per_second: usize,
    max_entries: usize,
    entries: HashMap<FfmpegLogKey, FfmpegLogWindow>,
    global_started_at: Instant,
    global_emitted: usize,
    global_suppressed: u64,
    calls_since_prune: u64,
}

struct FfmpegLogDecision {
    emit_current: bool,
    summaries: Vec<Vec<u8>>,
}

impl FfmpegLogLimiter {
    fn from_env() -> Self {
        Self {
            window_ms: env_u64(
                NATIVE_FFMPEG_LOG_WINDOW_MS_ENV,
                NATIVE_FFMPEG_LOG_WINDOW_MS_DEFAULT,
            )
            .clamp(1_000, 10 * 60_000),
            burst: env_usize(NATIVE_FFMPEG_LOG_BURST_ENV, NATIVE_FFMPEG_LOG_BURST_DEFAULT)
                .clamp(1, 100),
            global_per_second: env_usize(
                NATIVE_FFMPEG_LOG_GLOBAL_PER_SECOND_ENV,
                NATIVE_FFMPEG_LOG_GLOBAL_PER_SECOND_DEFAULT,
            )
            .min(100_000),
            max_entries: env_usize(
                NATIVE_FFMPEG_LOG_SIGNATURE_MAX_ENTRIES_ENV,
                NATIVE_FFMPEG_LOG_SIGNATURE_MAX_ENTRIES_DEFAULT,
            )
            .clamp(128, 131_072),
            entries: HashMap::new(),
            global_started_at: Instant::now(),
            global_emitted: 0,
            global_suppressed: 0,
            calls_since_prune: 0,
        }
    }

    fn observe(&mut self, stream_name: Option<&str>, signature: &str) -> FfmpegLogDecision {
        let now = Instant::now();
        let mut summaries = Vec::new();
        self.calls_since_prune = self.calls_since_prune.saturating_add(1);

        if now.duration_since(self.global_started_at) >= Duration::from_secs(1) {
            if self.global_suppressed > 0 {
                summaries.push(
                    format!(
                        "ffmpeg global log suppressed count={} window_ms=1000\n",
                        self.global_suppressed
                    )
                    .into_bytes(),
                );
            }

            self.global_started_at = now;
            self.global_emitted = 0;
            self.global_suppressed = 0;
        }

        if self.global_per_second > 0 && self.global_emitted >= self.global_per_second {
            self.global_suppressed = self.global_suppressed.saturating_add(1);
            return FfmpegLogDecision {
                emit_current: false,
                summaries,
            };
        }

        if self.entries.len() > self.max_entries && self.calls_since_prune % 1024 == 0 {
            self.prune(now);
        }

        let stream = stream_name.unwrap_or("unscoped").to_string();
        let key = FfmpegLogKey {
            stream,
            signature: signature.to_string(),
        };

        let entry = self.entries.entry(key).or_insert_with(|| FfmpegLogWindow {
            started_at: now,
            emitted: 0,
            suppressed: 0,
        });

        if now.duration_since(entry.started_at) >= Duration::from_millis(self.window_ms) {
            if entry.suppressed > 0 {
                summaries.push(ffmpeg_log_suppressed_summary(
                    stream_name,
                    signature,
                    entry.suppressed,
                    self.window_ms,
                ));
            }

            entry.started_at = now;
            entry.emitted = 0;
            entry.suppressed = 0;
        }

        let emit_current = if entry.emitted < self.burst {
            entry.emitted = entry.emitted.saturating_add(1);
            true
        } else {
            entry.suppressed = entry.suppressed.saturating_add(1);
            false
        };

        self.global_emitted = self
            .global_emitted
            .saturating_add(summaries.len())
            .saturating_add(usize::from(emit_current));

        FfmpegLogDecision {
            emit_current,
            summaries,
        }
    }

    fn prune(&mut self, now: Instant) {
        let max_age = Duration::from_millis(self.window_ms.saturating_mul(2));
        self.entries
            .retain(|_key, window| now.duration_since(window.started_at) <= max_age);

        if self.entries.len() > self.max_entries {
            self.entries.clear();
        }
    }
}

unsafe extern "C" fn sesame_ffmpeg_log_callback(
    avcl: *mut libc::c_void,
    level: libc::c_int,
    fmt: *const libc::c_char,
    vl: FfmpegVaList,
) {
    if level > ffi::av_log_get_level() {
        return;
    }

    let mut line = [0 as libc::c_char; 2048];
    let mut print_prefix: libc::c_int = 1;
    let written = ffi::av_log_format_line2(
        avcl,
        level,
        fmt,
        vl,
        line.as_mut_ptr(),
        line.len() as libc::c_int,
        &mut print_prefix,
    );

    let line = if written >= 0 {
        CStr::from_ptr(line.as_ptr()).to_bytes()
    } else {
        b"ffmpeg_log_format_failed\n"
    };
    let stream_name = FFMPEG_LOG_STREAM_NAME.with(|slot| slot.borrow().clone());
    let signature = ffmpeg_log_signature(line);
    let decision = match FFMPEG_LOG_LIMITER.lock() {
        Ok(mut limiter) => limiter.observe(stream_name.as_deref(), &signature),
        Err(_) => FfmpegLogDecision {
            emit_current: true,
            summaries: Vec::new(),
        },
    };

    for summary in decision.summaries {
        write_stderr(&summary);
    }

    if decision.emit_current {
        let output = ffmpeg_log_output(stream_name.as_deref(), line);
        write_stderr(&output);
    }
}

fn ffmpeg_log_level_from_env() -> libc::c_int {
    let value = std::env::var(NATIVE_FFMPEG_LOG_LEVEL_ENV)
        .unwrap_or_else(|_| "error".to_string())
        .trim()
        .to_ascii_lowercase();

    match value.as_str() {
        "quiet" | "off" | "none" => -8,
        "panic" => 0,
        "fatal" => 8,
        "error" | "err" => 16,
        "warning" | "warn" => 24,
        "info" => 32,
        "verbose" => 40,
        "debug" => 48,
        "trace" => 56,
        _ => 16,
    }
}

fn ffmpeg_log_output(stream_name: Option<&str>, line: &[u8]) -> Vec<u8> {
    match stream_name {
        Some(stream_name) => {
            let mut output = Vec::with_capacity(stream_name.len() + line.len() + 16);
            output.extend_from_slice(b"[stream ");
            output.extend_from_slice(stream_name.as_bytes());
            output.extend_from_slice(b"] ");
            output.extend_from_slice(line);
            output
        }
        None => line.to_vec(),
    }
}

fn ffmpeg_log_suppressed_summary(
    stream_name: Option<&str>,
    signature: &str,
    count: u64,
    window_ms: u64,
) -> Vec<u8> {
    let line = format!(
        "ffmpeg log suppressed signature=\"{}\" count={} window_ms={}\n",
        signature, count, window_ms
    );
    ffmpeg_log_output(stream_name, line.as_bytes())
}

fn ffmpeg_log_signature(line: &[u8]) -> String {
    let text = String::from_utf8_lossy(line);
    let message = strip_ffmpeg_log_prefixes(&text);
    let lower = message.to_ascii_lowercase();

    if lower.contains("decode_slice_header error") {
        "decode_slice_header error".to_string()
    } else if lower.contains("non-existing pps") {
        "non-existing PPS".to_string()
    } else if lower.contains("no frame") {
        "no frame".to_string()
    } else if lower.contains("error parsing au headers") {
        "Error parsing AU headers".to_string()
    } else if lower.contains("a non-intra slice in an idr nal unit") {
        "A non-intra slice in an IDR NAL unit".to_string()
    } else if lower.contains("error while decoding mb") {
        "error while decoding MB".to_string()
    } else if lower.contains("slice type") && lower.contains("too large") {
        "slice type too large".to_string()
    } else {
        normalize_ffmpeg_log_signature(message)
    }
}

fn strip_ffmpeg_log_prefixes(mut text: &str) -> &str {
    loop {
        let trimmed = text.trim_start();

        if !trimmed.starts_with('[') {
            return trimmed.trim_end();
        }

        let Some(end) = trimmed.find("] ") else {
            return trimmed.trim();
        };

        text = &trimmed[end + 2..];
    }
}

fn normalize_ffmpeg_log_signature(text: &str) -> String {
    let mut signature = String::new();
    let mut previous_space = false;
    let mut previous_digit = false;

    for ch in text.trim().chars() {
        if ch.is_ascii_digit() {
            if !previous_digit {
                signature.push('#');
            }

            previous_digit = true;
            previous_space = false;
        } else if ch.is_whitespace() {
            if !previous_space {
                signature.push(' ');
            }

            previous_space = true;
            previous_digit = false;
        } else {
            signature.push(ch);
            previous_space = false;
            previous_digit = false;
        }

        if signature.len() >= 160 {
            break;
        }
    }

    if signature.is_empty() {
        "ffmpeg log".to_string()
    } else {
        signature
    }
}

fn write_stderr(bytes: &[u8]) {
    unsafe {
        let _ = libc::write(
            libc::STDERR_FILENO,
            bytes.as_ptr() as *const libc::c_void,
            bytes.len(),
        );
    }
}

static NATIVE_PANIC_HOOK: Lazy<()> = Lazy::new(|| {
    let previous = panic::take_hook();

    panic::set_hook(Box::new(move |info| {
        eprintln!("sesame_dvr_native panic: {info}");
        eprintln!(
            "sesame_dvr_native panic backtrace:\n{}",
            Backtrace::force_capture()
        );
        previous(info);
    }));
});

fn format_av_error(prefix: &str, code: libc::c_int) -> String {
    format!("{prefix}:{}", ffmpeg::Error::from(code))
}

fn reserve_ingest_session() -> Result<(), license_guard::NativeLicenseError> {
    loop {
        let used = ACTIVE_INGEST_SESSIONS.load(Ordering::Acquire);
        license_guard::require_limit_available("maxStreams", used)?;

        if ACTIVE_INGEST_SESSIONS
            .compare_exchange(
                used,
                used.saturating_add(1),
                Ordering::AcqRel,
                Ordering::Acquire,
            )
            .is_ok()
        {
            return Ok(());
        }
    }
}

fn release_ingest_session() {
    let _ = ACTIVE_INGEST_SESSIONS.fetch_update(Ordering::AcqRel, Ordering::Acquire, |used| {
        used.checked_sub(1)
    });
}

fn load(env: Env, _term: Term) -> bool {
    Lazy::force(&NATIVE_PANIC_HOOK);
    let _ = rustler::resource!(IngestResource, env);
    let _ = rustler::resource!(NativeIoGatewayPermitResource, env);
    srt_router::register_resource(env);
    segment_index::register_resources(env);
    direct_archive_store_video_timeline_repair_mode_from_env();
    preview_intent_store_config_from_env();
    DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.store(
        env_truthy(DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENV),
        Ordering::Relaxed,
    );
    DIRECT_ARCHIVE_MUX_GUARD_ENABLED.store(
        env_truthy_default(DIRECT_ARCHIVE_MUX_GUARD_ENABLED_ENV, true),
        Ordering::Relaxed,
    );
    direct_archive_store_segment_close_jitter_ms(env_u64(
        DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_ENV,
        DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_DEFAULT,
    ));
    direct_archive_store_writeback_pipeline_enabled(env_truthy_default(
        DIRECT_ARCHIVE_WRITEBACK_PIPELINE_ENV,
        true,
    ));
    direct_archive_store_writeback_chunk_bytes(env_u64(
        DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES_ENV,
        DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES_DEFAULT,
    ));
    true
}

#[rustler::nif]
fn nif_version() -> NifResult<String> {
    match &*FFMPEG_INIT {
        Ok(_) => Ok(ffmpeg::util::version().to_string()),
        Err(e) => Err(Error::Term(Box::new(e.clone()))),
    }
}

#[rustler::nif]
fn nif_native_io_gateway_acquire<'a>(
    env: Env<'a>,
    class_name: String,
    volume_id: String,
    bytes: u64,
) -> NifResult<Term<'a>> {
    let _config = native_io_gateway_config();

    let Some(class) = NativeIoGatewayClass::from_name(class_name.trim()) else {
        return Ok((
            atoms::error(),
            format!("unknown_gateway_class:{class_name}"),
        )
            .encode(env));
    };

    let gateway: &'static NativeIoGateway = &NATIVE_IO_GATEWAY;
    match gateway.try_acquire(class, &volume_id, bytes.max(1) as usize, ptr::null()) {
        Some(permit) => {
            let resource = ResourceArc::new(NativeIoGatewayPermitResource {
                permit: Mutex::new(Some(permit)),
            });

            Ok((atoms::ok(), resource).encode(env))
        }
        None => Ok(atoms::busy().encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_native_io_gateway_register_volumes(
    volumes: Vec<(String, String)>,
) -> NifResult<(Atom, u64)> {
    let mut registered: u64 = 0;

    for (volume_id, volume_root) in volumes {
        if native_io_gateway_register_volume_device(&volume_id, &volume_root) {
            registered = registered.saturating_add(1);
        }
    }

    native_io_gateway_prune_stale_idle_buckets(&NATIVE_IO_GATEWAY);
    // A registration can raise the bulk-worker cap; wake sleeping pool
    // workers so already-queued bulk jobs become poppable without waiting
    // for the next enqueue.
    RAW_FILE_IO_WORKER_POOL.kick();

    Ok((atoms::ok(), registered))
}

#[rustler::nif]
fn nif_native_io_gateway_release(resource: ResourceArc<NativeIoGatewayPermitResource>) -> Atom {
    if let Ok(mut permit) = resource.permit.lock() {
        let _ = permit.take();
    }

    atoms::ok()
}

#[rustler::nif]
fn nif_native_io_gateway_configure(
    global_max_active: u64,
    volume_max_active: u64,
    global_max_queued: u64,
    volume_max_queued: u64,
    global_max_queued_bytes: u64,
    volume_max_queued_bytes: u64,
    global_max_inflight_bytes: u64,
    volume_max_inflight_bytes: u64,
    archive_write_acquire_timeout_ms: u64,
    archive_write_weight: u64,
    archive_commit_weight: u64,
    index_write_weight: u64,
    delete_file_weight: u64,
    delete_dir_weight: u64,
    repair_background_weight: u64,
    preview_jpeg_weight: u64,
) -> Atom {
    native_io_gateway_store_config(NativeIoGatewayConfig {
        global_max_active: u64_to_usize(global_max_active),
        volume_max_active: u64_to_usize(volume_max_active),
        global_max_queued: u64_to_usize(global_max_queued),
        volume_max_queued: u64_to_usize(volume_max_queued),
        global_max_queued_bytes: u64_to_usize(global_max_queued_bytes),
        volume_max_queued_bytes: u64_to_usize(volume_max_queued_bytes),
        global_max_inflight_bytes: u64_to_usize(global_max_inflight_bytes),
        volume_max_inflight_bytes: u64_to_usize(volume_max_inflight_bytes),
        archive_write_acquire_timeout_ms,
    });
    native_io_gateway_store_weights(
        u64_to_usize(archive_write_weight),
        u64_to_usize(archive_commit_weight),
        u64_to_usize(index_write_weight),
        u64_to_usize(delete_file_weight),
        u64_to_usize(delete_dir_weight),
        u64_to_usize(repair_background_weight),
        u64_to_usize(preview_jpeg_weight),
    );
    NATIVE_IO_GATEWAY.notify_config_changed();

    atoms::ok()
}

#[rustler::nif]
fn nif_direct_archive_configure(
    video_timeline_repair_mode: String,
    segment_close_jitter_ms: u64,
    direct_write_cpu_profile_enabled: bool,
    direct_archive_mux_guard_enabled: bool,
    writeback_pipeline_enabled: bool,
    writeback_chunk_bytes: u64,
) -> Atom {
    direct_archive_store_video_timeline_repair_mode(
        direct_archive_video_timeline_repair_mode_from_value(Some(&video_timeline_repair_mode)),
    );
    direct_archive_store_segment_close_jitter_ms(segment_close_jitter_ms);
    direct_output_write_store_cpu_profile_enabled(direct_write_cpu_profile_enabled);
    direct_archive_store_mux_guard_enabled(direct_archive_mux_guard_enabled);
    direct_archive_store_writeback_pipeline_enabled(writeback_pipeline_enabled);
    direct_archive_store_writeback_chunk_bytes(writeback_chunk_bytes);

    atoms::ok()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_live_buffer_payload_get<'a>(env: Env<'a>, payload_ref: String) -> NifResult<Term<'a>> {
    match live_buffer_payload_store_get(&payload_ref) {
        Some(payload) => {
            let mut binary = OwnedBinary::new(payload.len())
                .ok_or_else(|| Error::Term(Box::new("live_buffer_payload_alloc_failed")))?;
            binary.as_mut_slice().copy_from_slice(&payload);
            Ok((atoms::ok(), binary.release(env)).encode(env))
        }
        None => Ok(atoms::missing().encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_live_buffer_payload_put<'a>(env: Env<'a>, payload: Binary<'a>) -> NifResult<Term<'a>> {
    let data = payload.as_slice().to_vec();

    match live_buffer_payload_store_put(data) {
        Some(handle) => Ok((atoms::ok(), handle.id, handle.bytes as u64).encode(env)),
        None => Ok((atoms::error(), "live_buffer_payload_rejected").encode(env)),
    }
}

fn ok_binary_term<'a>(
    env: Env<'a>,
    payload: Vec<u8>,
    alloc_error: &'static str,
) -> NifResult<Term<'a>> {
    let mut binary =
        OwnedBinary::new(payload.len()).ok_or_else(|| Error::Term(Box::new(alloc_error)))?;
    binary.as_mut_slice().copy_from_slice(&payload);
    Ok((atoms::ok(), binary.release(env)).encode(env))
}

#[rustler::nif]
fn nif_live_buffer_payload_release(payload_ref: String) -> Atom {
    let _ = live_buffer_payload_store_release(&payload_ref);
    atoms::ok()
}

#[rustler::nif]
fn nif_live_buffer_payload_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let stats = live_buffer_payload_store_stats();

    Term::map_new(env)
        .map_put("entries", stats.entries as u64)?
        .map_put("bytes", stats.bytes as u64)?
        .map_put("puts", stats.puts)?
        .map_put("gets", stats.gets)?
        .map_put("misses", stats.misses)?
        .map_put("releases", stats.releases)?
        .map_put("evictions", stats.evictions)?
        .map_put("rejectedPuts", stats.rejected_puts)?
        .map_put("rejectedBytes", stats.rejected_bytes)?
        .map_put("maxBytes", stats.max_bytes as u64)?
        .map_put("maxEntries", stats.max_entries as u64)
}

#[rustler::nif]
fn nif_native_disk_flow_counters<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put(
            "writtenBytes",
            NATIVE_DISK_FLOW_COUNTERS
                .written_bytes_total
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveWrittenBytes",
            NATIVE_DISK_FLOW_COUNTERS
                .archive_written_bytes_total
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveSegments",
            NATIVE_DISK_FLOW_COUNTERS
                .archive_segments_total
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "previewWrittenBytes",
            NATIVE_DISK_FLOW_COUNTERS
                .preview_written_bytes_total
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "previewFiles",
            NATIVE_DISK_FLOW_COUNTERS
                .preview_files_total
                .load(Ordering::Relaxed),
        )
}

#[rustler::nif]
fn nif_native_archive_stream_counters<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let counters = native_disk_flow_archive_stream_counters();

    let terms = counters
        .iter()
        .map(|(name, counter)| archive_stream_counter_term(env, name, counter))
        .collect::<NifResult<Vec<_>>>()?;

    Ok(terms.encode(env))
}

#[rustler::nif]
fn nif_native_archive_stream_counter<'a>(env: Env<'a>, camera: String) -> NifResult<Term<'a>> {
    match native_disk_flow_archive_stream_counter(&camera) {
        Some(counter) => archive_stream_counter_term(env, &camera, &counter),
        None => Ok(Option::<u8>::None.encode(env)),
    }
}

#[rustler::nif]
fn nif_native_disk_flow_reset() -> Atom {
    native_disk_flow_reset();
    atoms::ok()
}

#[rustler::nif]
fn nif_update_archive_target_plan<'a>(
    env: Env<'a>,
    camera_name: String,
    archive_target_plan_json: String,
) -> NifResult<Term<'a>> {
    let camera_name = camera_name.trim();

    if camera_name.is_empty() {
        return Ok((atoms::error(), "missing_camera_name").encode(env));
    }

    let next_plan = match archive_target_plan_from_json(&archive_target_plan_json) {
        Ok(plan) => plan,
        Err(reason) => {
            return Ok((
                atoms::error(),
                format!("invalid_archive_target_plan:{reason}"),
            )
                .encode(env))
        }
    };

    let Some(shared) = ingest_thread_shared_by_camera(camera_name) else {
        return Ok((atoms::error(), "native_thread_not_found").encode(env));
    };

    let mut plan = match shared.archive_target_plan.lock() {
        Ok(plan) => plan,
        Err(poisoned) => poisoned.into_inner(),
    };

    let previous_cursor = plan
        .as_ref()
        .map(|previous| previous.cursor.load(Ordering::Relaxed))
        .unwrap_or(0);

    if let Some(next) = next_plan.as_ref() {
        next.cursor.store(previous_cursor, Ordering::Relaxed);
    }

    let previous_enabled = plan.is_some();
    let next_enabled = next_plan.is_some();
    let previous_volume_count = plan.as_ref().map(|plan| plan.volumes.len()).unwrap_or(0);
    let next_volume_count = next_plan
        .as_ref()
        .map(|plan| plan.volumes.len())
        .unwrap_or(0);

    *plan = next_plan;

    Term::map_new(env)
        .map_put("ok", true)?
        .map_put("cameraName", camera_name)?
        .map_put("previousEnabled", previous_enabled)?
        .map_put("enabled", next_enabled)?
        .map_put("previousVolumeCount", previous_volume_count as u64)?
        .map_put("volumeCount", next_volume_count as u64)
}

fn archive_stream_counter_term<'a>(
    env: Env<'a>,
    name: &str,
    counter: &NativeArchiveStreamCounter,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("name", name)?
        .map_put("bytes", counter.bytes)?
        .map_put("segments", counter.segments)?
        .map_put("lastSegmentUnixMs", counter.last_segment_unix_ms)?
        .map_put("archiveCommitUnixMs", counter.archive_commit_unix_ms)?
        .map_put("volumeId", counter.volume_id.as_str())?
        .map_put("path", counter.path.as_str())
}

#[rustler::nif]
fn nif_native_io_gateway_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let config = native_io_gateway_config();
    let state = match NATIVE_IO_GATEWAY.state.lock() {
        Ok(state) => state,
        Err(poisoned) => poisoned.into_inner(),
    };

    let mut class_terms = Vec::new();
    for class in NativeIoGatewayClass::all() {
        let stats = native_io_gateway_class_stats_snapshot(&state.class_stats, class);
        class_terms.push(native_io_gateway_class_stats_term(env, class, &stats)?);
    }

    let mut volume_terms = Vec::new();
    let mut volumes = state.volumes.iter().collect::<Vec<_>>();
    volumes.sort_by(|left, right| {
        let left_pressure = left.1.active.saturating_add(left.1.queued);
        let right_pressure = right.1.active.saturating_add(right.1.queued);
        right_pressure
            .cmp(&left_pressure)
            .then_with(|| right.1.inflight_bytes.cmp(&left.1.inflight_bytes))
            .then_with(|| left.0.cmp(right.0))
    });

    let display_names = native_io_gateway_volume_display_names();

    for (volume_id, volume) in volumes {
        let mut volume_class_terms = Vec::new();
        for class in NativeIoGatewayClass::all() {
            let stats = native_io_gateway_class_stats_snapshot(&volume.class_stats, class);
            volume_class_terms.push(native_io_gateway_class_stats_term(env, class, &stats)?);
        }

        // volumeId stays the raw ledger bucket key: metric consumers join
        // consecutive polls by it, so it must be stable and unique per row.
        // The human-readable name (registered ids sharing the device) goes
        // into a separate display field.
        let display_name = display_names
            .get(volume_id)
            .cloned()
            .unwrap_or_else(|| volume_id.clone());

        volume_terms.push(
            Term::map_new(env)
                .map_put("volumeId", volume_id.clone())?
                .map_put("displayName", display_name)?
                .map_put("active", volume.active as u64)?
                .map_put("queued", volume.queued as u64)?
                .map_put("inflightBytes", volume.inflight_bytes as u64)?
                .map_put("queuedBytes", volume.queued_bytes as u64)?
                .map_put("archiveWriteWaiters", volume.archive_write_waiters as u64)?
                .map_put("classes", volume_class_terms)?,
        );
    }

    Term::map_new(env)
        .map_put("enabled", true)?
        .map_put("globalMaxActive", config.global_max_active as u64)?
        .map_put("volumeMaxActive", config.volume_max_active as u64)?
        .map_put("globalMaxQueued", config.global_max_queued as u64)?
        .map_put("volumeMaxQueued", config.volume_max_queued as u64)?
        .map_put(
            "globalMaxQueuedBytes",
            config.global_max_queued_bytes as u64,
        )?
        .map_put(
            "volumeMaxQueuedBytes",
            config.volume_max_queued_bytes as u64,
        )?
        .map_put(
            "globalMaxInflightBytes",
            config.global_max_inflight_bytes as u64,
        )?
        .map_put(
            "volumeMaxInflightBytes",
            config.volume_max_inflight_bytes as u64,
        )?
        .map_put(
            "archiveWriteAcquireTimeoutMs",
            config.archive_write_acquire_timeout_ms,
        )?
        .map_put("globalActive", state.global_active as u64)?
        .map_put("globalQueued", state.global_queued as u64)?
        .map_put("globalInflightBytes", state.global_inflight_bytes as u64)?
        .map_put("globalQueuedBytes", state.global_queued_bytes as u64)?
        .map_put(
            "globalArchiveWriteWaiters",
            state.global_archive_write_waiters as u64,
        )?
        .map_put(
            "boundedAcquireTimeoutMs",
            *NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUT_MS,
        )?
        .map_put(
            "boundedAcquireTimeouts",
            NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUTS.load(Ordering::Relaxed),
        )?
        .map_put(
            "rawFileIoJobPanics",
            RAW_FILE_IO_JOB_PANICS.load(Ordering::Relaxed),
        )?
        .map_put("phaseWindowMs", native_io_gateway_phase_window_ms())?
        .map_put(
            "phaseBucketCount",
            NATIVE_IO_GATEWAY_PHASE_BUCKET_COUNT as u64,
        )?
        .map_put("classes", class_terms)?
        .map_put("volumes", volume_terms)
}

#[rustler::nif]
fn nif_native_hour_index_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put(
            "commit",
            native_hidx_op_stats_term(
                env,
                &NATIVE_HIDX_COMMIT_COUNT,
                &NATIVE_HIDX_COMMIT_BYTES,
                &NATIVE_HIDX_COMMIT_NS,
                &NATIVE_HIDX_COMMIT_MAX_NS,
            )?,
        )?
        .map_put(
            "create",
            native_hidx_op_stats_term(
                env,
                &NATIVE_HIDX_CREATE_COUNT,
                &NATIVE_HIDX_CREATE_BYTES,
                &NATIVE_HIDX_CREATE_NS,
                &NATIVE_HIDX_CREATE_MAX_NS,
            )?,
        )?
        .map_put(
            "appendRecord",
            native_hidx_op_stats_term(
                env,
                &NATIVE_HIDX_APPEND_RECORD_COUNT,
                &NATIVE_HIDX_APPEND_RECORD_BYTES,
                &NATIVE_HIDX_APPEND_RECORD_NS,
                &NATIVE_HIDX_APPEND_RECORD_MAX_NS,
            )?,
        )?
        .map_put(
            "headerPatch",
            native_hidx_op_stats_term(
                env,
                &NATIVE_HIDX_HEADER_PATCH_COUNT,
                &NATIVE_HIDX_HEADER_PATCH_BYTES,
                &NATIVE_HIDX_HEADER_PATCH_NS,
                &NATIVE_HIDX_HEADER_PATCH_MAX_NS,
            )?,
        )?
        .map_put(
            "prefixTrim",
            native_hidx_op_stats_term(
                env,
                &NATIVE_HIDX_PREFIX_TRIM_COUNT,
                &NATIVE_HIDX_PREFIX_TRIM_BYTES,
                &NATIVE_HIDX_PREFIX_TRIM_NS,
                &NATIVE_HIDX_PREFIX_TRIM_MAX_NS,
            )?,
        )?
        .map_put("failures", NATIVE_HIDX_FAILURES.load(Ordering::Relaxed))?
        .map_put("fallbacks", NATIVE_HIDX_FALLBACKS.load(Ordering::Relaxed))?
        .map_put("intentQueue", native_hidx_intent_stats_term(env)?)
}

#[rustler::nif]
fn nif_actual_index_state_stats<'a>(
    env: Env<'a>,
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
) -> NifResult<Term<'a>> {
    actual_index_state::stats_term_with_ttl(
        env,
        actual_index_state::ActualIndexTtlConfig::new(
            hidx_actual_head_ttl_ms,
            hidx_actual_tail_ttl_ms,
            hidx_disk_mirror_ttl_ms,
            cidx_actual_ttl_ms,
            cidx_disk_mirror_ttl_ms,
            hidx_actual_max_entries,
            hidx_actual_max_bytes,
            hidx_disk_mirror_max_entries,
            hidx_disk_mirror_max_bytes,
            cidx_actual_max_entries,
            cidx_actual_max_bytes,
            cidx_disk_mirror_max_entries,
            cidx_disk_mirror_max_bytes,
        ),
    )
}

#[rustler::nif]
fn nif_actual_index_configure_hidx_materializer(
    enabled: bool,
    interval_ms: u64,
    limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_recovery_hint_enabled: bool,
) -> Atom {
    actual_index_state::configure_hidx_materializer(
        enabled,
        interval_ms,
        limit,
        hidx_actual_tail_ttl_ms,
        hidx_disk_mirror_ttl_ms,
        cidx_recovery_hint_enabled,
    );
    atoms::ok()
}

#[rustler::nif]
fn nif_actual_index_configure_cidx_materializer(
    enabled: bool,
    interval_ms: u64,
    limit: u64,
) -> Atom {
    actual_index_state::configure_cidx_materializer(enabled, interval_ms, limit);
    atoms::ok()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_drain_materializers<'a>(
    env: Env<'a>,
    timeout_ms: u64,
    hidx_limit: u64,
    hidx_actual_tail_ttl_ms: i64,
    hidx_disk_mirror_ttl_ms: i64,
    cidx_limit: u64,
) -> NifResult<Term<'a>> {
    actual_index_state::drain_materializers_term(
        env,
        timeout_ms,
        hidx_limit,
        hidx_actual_tail_ttl_ms,
        hidx_disk_mirror_ttl_ms,
        cidx_limit,
    )
}

// Plain (non-dirty) NIF. The durable-commit path no longer reads any index from disk:
// both the HIDX and CIDX on-disk baselines are now cold-loaded by their materializers off
// the BEAM schedulers (see actual_index_state::segment_committed and *_materialize_pending).
// What remains here is bounded in-memory work under short-held mutexes, so dirty-IO
// scheduling would only add latency and make every commit contend with real dirty-IO NIFs.
#[rustler::nif]
fn nif_actual_index_segment_committed(
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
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
    materialized_hidx_generation: u64,
    materialized_hidx_header: Term,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    materialized_summary_count: u64,
    materialized_summary_from_unix_ms: i64,
    materialized_summary_to_unix_ms: i64,
    materialized_summary_bytes: u64,
    materialized_summary_ranges: Vec<(i64, i64)>,
    commit_context: Term,
) -> Atom {
    let commit_context = actual_segment_commit_context_from_term(commit_context).unwrap_or(
        ActualSegmentCommitContextTerm {
            durable_indexed: true,
            payload_ref: String::new(),
            payload_bytes: 0,
            writer_id: String::new(),
            cidx_path: String::new(),
        },
    );

    actual_index_state::segment_committed(
        volume_id,
        camera,
        hour_key,
        volume_root,
        commit_context.writer_id,
        commit_context.cidx_path,
        hour_path,
        hidx_path,
        segment_id,
        path,
        unix_ms,
        duration_ms,
        bytes,
        duration_exact,
        duration_from_wall_clock,
        layout,
        init_byterange_offset,
        init_byterange_length,
        segment_byterange_offset,
        segment_byterange_length,
        base_decode_time,
        fragment_count,
        init_signature,
        loaded_from,
        materialized_hidx_generation,
        actual_index_state::hidx_header_from_term(materialized_hidx_header),
        hidx_actual_ttl_ms,
        cidx_actual_ttl_ms,
        materialized_summary_count,
        materialized_summary_from_unix_ms,
        materialized_summary_to_unix_ms,
        materialized_summary_bytes,
        materialized_summary_ranges,
        commit_context.durable_indexed,
        commit_context.payload_ref,
        commit_context.payload_bytes,
    );
    atoms::ok()
}

#[rustler::nif]
#[allow(clippy::too_many_arguments)]
fn nif_segment_commit<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    writer_id: String,
    cidx_path: String,
    _hour_path: String,
    hidx_path: String,
    _segment_id: String,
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
    materialized_hidx_generation: u64,
    materialized_hidx_header: Term,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    materialized_summary_count: u64,
    materialized_summary_from_unix_ms: i64,
    materialized_summary_to_unix_ms: i64,
    materialized_summary_bytes: u64,
    materialized_summary_ranges: Vec<(i64, i64)>,
    durable_indexed: bool,
    payload_ref: String,
    payload_bytes: u64,
    payload: Binary<'a>,
) -> NifResult<Term<'a>> {
    let memory_payload = if payload.as_slice().is_empty() {
        None
    } else {
        Some(payload.as_slice().to_vec())
    };

    let commit_result = segment_commit_to_actual(
        volume_id,
        camera,
        hour_key,
        volume_root,
        writer_id,
        cidx_path,
        hidx_path,
        path,
        unix_ms,
        duration_ms,
        bytes,
        duration_exact,
        duration_from_wall_clock,
        layout,
        init_byterange_offset,
        init_byterange_length,
        segment_byterange_offset,
        segment_byterange_length,
        base_decode_time,
        fragment_count,
        init_signature,
        loaded_from,
        materialized_hidx_generation,
        actual_index_state::hidx_header_from_term(materialized_hidx_header),
        hidx_actual_ttl_ms,
        cidx_actual_ttl_ms,
        materialized_summary_count,
        materialized_summary_from_unix_ms,
        materialized_summary_to_unix_ms,
        materialized_summary_bytes,
        materialized_summary_ranges,
        durable_indexed,
        payload_ref,
        payload_bytes,
        0,
        memory_payload,
    );

    match commit_result {
        Ok(_result) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

fn actual_segment_commit_context_from_term(
    term: Term,
) -> Result<ActualSegmentCommitContextTerm, rustler::Error> {
    term.decode()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_hidx_hour_snapshot<'a>(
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
    actual_index_state::hidx_hour_snapshot_term(
        env,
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
    )
}

#[rustler::nif]
fn nif_actual_index_retention_candidates<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    cutoff_ms: i64,
    limit: u64,
) -> NifResult<Term<'a>> {
    actual_index_state::candidates_term(
        env,
        actual_index_state::retention_candidates(volume_id, camera, cutoff_ms, limit),
    )
}

#[rustler::nif]
fn nif_actual_index_retention_hour_candidates<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    hour_key: String,
    cutoff_ms: i64,
    limit: u64,
) -> NifResult<Term<'a>> {
    actual_index_state::candidates_term(
        env,
        actual_index_state::retention_hour_candidates(
            volume_id, camera, hour_key, cutoff_ms, limit,
        ),
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_retention_plan<'a>(
    env: Env<'a>,
    requests: Vec<actual_index_state::RetentionPlanRequestTerm>,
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
) -> NifResult<Term<'a>> {
    actual_index_state::retention_plan_term(
        env,
        actual_index_state::retention_plan(
            requests,
            actual_index_state::ActualIndexTtlConfig::new(
                hidx_actual_head_ttl_ms,
                hidx_actual_tail_ttl_ms,
                hidx_disk_mirror_ttl_ms,
                cidx_actual_ttl_ms,
                cidx_disk_mirror_ttl_ms,
                hidx_actual_max_entries,
                hidx_actual_max_bytes,
                hidx_disk_mirror_max_entries,
                hidx_disk_mirror_max_bytes,
                cidx_actual_max_entries,
                cidx_actual_max_bytes,
                cidx_disk_mirror_max_entries,
                cidx_disk_mirror_max_bytes,
            ),
        ),
    )
}

#[rustler::nif]
fn nif_actual_index_hour_known(volume_id: String, camera: String, hour_key: String) -> bool {
    actual_index_state::hour_known(volume_id, camera, hour_key)
}

#[rustler::nif]
fn nif_actual_index_mark_delete_queued(
    volume_id: String,
    camera: String,
    hour_key: String,
    segment_ids: Vec<String>,
    delete_task_id: String,
) -> u64 {
    actual_index_state::mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id)
}

#[rustler::nif]
fn nif_actual_index_mark_hour_delete_queued(
    volume_id: String,
    camera: String,
    hour_key: String,
    delete_task_id: String,
    cidx_actual_ttl_ms: i64,
) -> u64 {
    actual_index_state::mark_hour_delete_queued(
        volume_id,
        camera,
        hour_key,
        delete_task_id,
        cidx_actual_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_actual_index_mark_delete_queued_batch(
    entries: Vec<actual_index_state::DeleteQueuedMarkTerm>,
    cidx_actual_ttl_ms: i64,
) -> u64 {
    actual_index_state::mark_delete_queued_batch(entries, cidx_actual_ttl_ms)
}

#[rustler::nif]
fn nif_actual_index_mark_delete_active(delete_task_id: String) -> u64 {
    actual_index_state::mark_delete_active(delete_task_id)
}

#[rustler::nif]
fn nif_actual_index_mark_delete_done(delete_task_id: String) -> u64 {
    actual_index_state::mark_delete_done(delete_task_id)
}

fn actual_index_retention_delete_batch_run<'a>(
    env: Env<'a>,
    tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> (u64, Vec<(String, Atom)>) {
    let mut successful_actual = Vec::new();
    let mut successful_previews = Vec::new();
    let mut failures: Vec<(String, Atom)> = Vec::new();

    for task in tasks {
        if raw_file_unsafe_path(&task.path) {
            failures.push((task.path.clone(), atoms::unsafe_path()));
            continue;
        }

        if task.kind == "hour"
            && actual_index_state::write_retention_hour_deleted_cidx_recovery_hint(&task).is_err()
        {
            failures.push((task.path.clone(), atoms::eio()));
            continue;
        }

        match raw_file_rm_path(&task.path, task.recursive) {
            Ok(()) if task.kind == "preview" => successful_previews.push(task),
            Ok(()) => successful_actual.push(task),
            Err(error) => failures.push((task.path.clone(), raw_file_error_atom(&error))),
        }
    }

    let successful_hour_deletes = successful_actual
        .iter()
        .filter(|task| task.kind == "hour")
        .cloned()
        .collect::<Vec<_>>();

    let actual_marked = actual_index_state::mark_retention_delete_done_batch(
        successful_actual,
        hidx_actual_tail_ttl_ms,
        cidx_actual_ttl_ms,
    );
    let mut preview_marked = 0_u64;

    for task in successful_hour_deletes {
        if !task.volume_root.is_empty() && !task.camera.is_empty() && !task.hour_key.is_empty() {
            let _ = pidx_actual::retention_cleanup(
                env,
                task.volume_id,
                task.volume_root,
                task.writer_id,
                task.camera,
                Vec::new(),
                vec![task.hour_key],
                0,
                0,
            );
        }
    }

    for task in successful_previews {
        if pidx_actual::preview_delete_done(
            env,
            task.volume_id,
            task.volume_root,
            task.writer_id,
            task.camera,
            task.hour_key,
            task.path,
            0,
            0,
        )
        .is_ok()
        {
            preview_marked = preview_marked.saturating_add(1);
        }
    }

    (actual_marked.saturating_add(preview_marked), failures)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_retention_delete_batch<'a>(
    env: Env<'a>,
    tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    Ok(actual_index_retention_delete_batch_result_term(
        env,
        tasks,
        hidx_actual_tail_ttl_ms,
        cidx_actual_ttl_ms,
    ))
}

#[rustler::nif]
fn nif_actual_index_retention_delete_batch_async<'a>(
    env: Env<'a>,
    tasks: Vec<actual_index_state::RetentionDeleteTaskTerm>,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    let request_id = RAW_FILE_IO_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let pid = env.pid();
    let job = RawFileIoJob::RetentionDeleteBatch {
        request_id,
        pid,
        tasks,
        hidx_actual_tail_ttl_ms,
        cidx_actual_ttl_ms,
    };

    match RAW_FILE_IO_WORKER_POOL.enqueue(job) {
        Ok(()) => Ok((atoms::ok(), request_id).encode(env)),
        Err(_) => Ok((atoms::error(), atoms::eio()).encode(env)),
    }
}

#[rustler::nif]
fn nif_actual_index_mark_delete_failed(delete_task_id: String) -> u64 {
    actual_index_state::mark_delete_failed(delete_task_id)
}

#[rustler::nif]
fn nif_actual_index_mark_hour_deleted(
    volume_id: String,
    camera: String,
    hour_key: String,
    hidx_actual_tail_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
) -> bool {
    actual_index_state::mark_hour_deleted(
        volume_id,
        camera,
        hour_key,
        hidx_actual_tail_ttl_ms,
        cidx_actual_ttl_ms,
    )
}

#[rustler::nif]
fn nif_actual_index_cidx_restore_entries(
    entries: Vec<actual_index_state::CidxRestoreEntryTerm>,
) -> u64 {
    actual_index_state::cidx_restore_entries(entries)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_cidx_camera_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    actual_index_state::cidx_camera_snapshot_term(
        env,
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_actual_index_cidx_latest_by_camera<'a>(
    env: Env<'a>,
    camera_names: Vec<String>,
) -> NifResult<Term<'a>> {
    actual_index_state::cidx_latest_segment_unix_ms_by_camera_term(env, camera_names)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_cidx_ensure_loaded(
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    actual_index_state::cidx_ensure_camera_loaded(
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_cidx_ensure_disk_baseline(
    volume_id: String,
    camera: String,
    volume_root: String,
    camera_path: String,
    cidx_path: String,
    cidx_actual_ttl_ms: i64,
    cidx_disk_mirror_ttl_ms: i64,
) -> bool {
    actual_index_state::cidx_ensure_disk_baseline(
        volume_id,
        camera,
        volume_root,
        camera_path,
        cidx_path,
        cidx_actual_ttl_ms,
        cidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_cidx_recovery_hint_rotate(volume_root: String) -> NifResult<Vec<String>> {
    actual_index_state::rotate_cidx_recovery_hint(&volume_root)
        .map_err(|reason| Error::Term(Box::new(reason)))
}

#[rustler::nif]
fn nif_actual_index_hidx_ack_materialized(
    volume_id: String,
    camera: String,
    hour_key: String,
    generation: u64,
    disk_header: Term,
    hidx_disk_mirror_ttl_ms: i64,
) -> bool {
    actual_index_state::hidx_ack_materialized(
        volume_id,
        camera,
        hour_key,
        generation,
        actual_index_state::hidx_header_from_term(disk_header),
        hidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_upsert_preview<'a>(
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
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::upsert_preview(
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
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_replace_latest_preview<'a>(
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
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::replace_latest_preview(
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
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_retention_cleanup<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    changed_hour_keys: Vec<String>,
    deleted_hour_keys: Vec<String>,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::retention_cleanup(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        changed_hour_keys,
        deleted_hour_keys,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_retention_plan<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    cutoff_ms: i64,
    limit: u64,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::retention_plan(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        cutoff_ms,
        limit,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_hour_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_dir_abs: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::hour_snapshot(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_dir_abs,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_camera_snapshot<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::camera_snapshot(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_migrate_legacy_camera<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::migrate_legacy_camera_term(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_rebuild_camera_from_daily_index<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::rebuild_camera_from_daily_index_term(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_actual_index_pidx_latest_preview<'a>(
    env: Env<'a>,
    camera: String,
    format: String,
) -> NifResult<Term<'a>> {
    pidx_actual::latest_preview(env, camera, format)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_actual_index_pidx_nearest_preview<'a>(
    env: Env<'a>,
    camera: String,
    unix_ms: i64,
    format: String,
    window_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::nearest_preview(env, camera, unix_ms, format, window_ms)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_preview_delete_done<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::preview_delete_done(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_preview_mark_status<'a>(
    env: Env<'a>,
    volume_id: String,
    volume_root: String,
    writer_id: String,
    camera: String,
    hour_key: String,
    preview_path: String,
    status: String,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::preview_mark_status(
        env,
        volume_id,
        volume_root,
        writer_id,
        camera,
        hour_key,
        preview_path,
        status,
        pidx_actual_ttl_ms,
        pidx_disk_mirror_ttl_ms,
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_pidx_materialize_pending<'a>(
    env: Env<'a>,
    limit: u64,
    pidx_actual_ttl_ms: i64,
    pidx_disk_mirror_ttl_ms: i64,
) -> NifResult<Term<'a>> {
    pidx_actual::materialize_pending_term(env, limit, pidx_actual_ttl_ms, pidx_disk_mirror_ttl_ms)
}

#[rustler::nif]
fn nif_actual_index_pidx_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    pidx_actual::stats_term(env)
}

#[rustler::nif]
fn nif_actual_index_pidx_reset_for_test() -> Atom {
    pidx_actual::reset_for_test();
    atoms::ok()
}

#[rustler::nif]
fn nif_actual_index_note_legacy_direct_usage(kind: String) -> Atom {
    actual_index_state::note_legacy_direct_usage(kind);
    atoms::ok()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_actual_index_repair_volume<'a>(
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
    actual_index_state::repair_volume_term(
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
    )
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_hidx_prefix_trim_enqueue<'a>(
    env: Env<'a>,
    path: String,
    volume_id: String,
    generation: u64,
    live_count: u64,
    created_at_unix: i64,
    updated_at_unix: i64,
    from_unix_ms: i64,
    to_unix_ms: i64,
    latest_segment_unix_ms: i64,
    bytes_total: u64,
    flags: u32,
    layout: u16,
    coverage_bitmap: Binary<'a>,
    deleted_count: u64,
) -> NifResult<Term<'a>> {
    let coverage_slice = coverage_bitmap.as_slice();
    if coverage_slice.len() != HIDX_COVERAGE_BITMAP_BYTES {
        return Ok((atoms::error(), "hidx_invalid_coverage_bitmap").encode(env));
    }

    let mut owned_coverage = [0_u8; HIDX_COVERAGE_BITMAP_BYTES];
    owned_coverage.copy_from_slice(coverage_slice);

    let request = HidxPrefixTrimRequest {
        generation,
        live_count,
        created_at_unix,
        updated_at_unix,
        from_unix_ms: hidx_nullable_i64(from_unix_ms),
        to_unix_ms: hidx_nullable_i64(to_unix_ms),
        latest_segment_unix_ms: hidx_nullable_i64(latest_segment_unix_ms),
        bytes_total,
        flags,
        layout,
        coverage_bitmap: owned_coverage,
        deleted_count,
    };

    match native_hidx_enqueue_prefix_trim(&path, &volume_id, request) {
        Ok(header) => Ok((atoms::ok(), hidx_header_tuple_term(env, &header)?).encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

fn native_hidx_op_stats_term<'a>(
    env: Env<'a>,
    count: &AtomicU64,
    bytes: &AtomicU64,
    total_ns: &AtomicU64,
    max_ns: &AtomicU64,
) -> NifResult<Term<'a>> {
    let count = count.load(Ordering::Relaxed);
    let bytes = bytes.load(Ordering::Relaxed);
    let total_ns = total_ns.load(Ordering::Relaxed);
    let max_ns = max_ns.load(Ordering::Relaxed);

    Term::map_new(env)
        .map_put("count", count)?
        .map_put("bytes", bytes)?
        .map_put("avgBytes", native_hidx_safe_div(bytes, count))?
        .map_put("totalMs", native_hidx_ns_to_ms(total_ns as f64))?
        .map_put(
            "avgMs",
            native_hidx_ns_to_ms(native_hidx_safe_div(total_ns, count)),
        )?
        .map_put("maxMs", native_hidx_ns_to_ms(max_ns as f64))
}

fn native_hidx_intent_stats_term<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let stats = hidx_intent_stats_owned();
    let oldest_queued_ms = queued_age_ms(unix_now_milliseconds(), stats.oldest_queued_ms);
    Term::map_new(env)
        .map_put("pendingGroups", stats.pending_groups as u64)?
        .map_put("pendingIntents", stats.pending_intents as u64)?
        .map_put("oldestQueuedMs", oldest_queued_ms)?
        .map_put("enqueueCalls", stats.enqueue_calls)?
        .map_put("enqueuedGroups", stats.enqueued_groups)?
        .map_put("enqueuedIntents", stats.enqueued_intents)?
        .map_put("coalescedGroups", stats.coalesced_groups)?
        .map_put("flushCalls", stats.flush_calls)?
        .map_put("flushedGroups", stats.flushed_groups)?
        .map_put("flushedIntents", stats.flushed_intents)?
        .map_put("failedGroups", stats.failed_groups)?
        .map_put(
            "flusherRunning",
            NATIVE_HIDX_INTENT_FLUSHER_RUNNING.load(Ordering::Relaxed),
        )
}

fn native_hidx_record_op(
    count: &AtomicU64,
    bytes_total: &AtomicU64,
    ns_total: &AtomicU64,
    max_ns: &AtomicU64,
    bytes: usize,
    elapsed_ns: u64,
) {
    count.fetch_add(1, Ordering::Relaxed);
    bytes_total.fetch_add(bytes as u64, Ordering::Relaxed);
    ns_total.fetch_add(elapsed_ns, Ordering::Relaxed);
    update_atomic_max(max_ns, elapsed_ns);
}

fn native_hidx_safe_div(value: u64, count: u64) -> f64 {
    if count == 0 {
        0.0
    } else {
        value as f64 / count as f64
    }
}

fn native_hidx_ns_to_ms(ns: f64) -> f64 {
    ns / 1_000_000.0
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_write<'a>(
    env: Env<'a>,
    path: String,
    payload: Binary<'a>,
    append: bool,
) -> NifResult<Term<'a>> {
    let mut options = fs::OpenOptions::new();
    options.write(true).create(true);

    if append {
        options.append(true);
    } else {
        options.truncate(true);
    }

    let result = options
        .open(path)
        .and_then(|mut file| file.write_all(payload.as_slice()));

    Ok(raw_file_io_result_term(env, result))
}

#[rustler::nif]
fn nif_raw_file_pwrite_async<'a>(
    env: Env<'a>,
    path: String,
    writes: Vec<(u64, Binary<'a>)>,
) -> NifResult<Term<'a>> {
    let request_id = RAW_FILE_IO_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let pid = env.pid();
    let mut owned_writes = Vec::with_capacity(writes.len());

    for (offset, payload) in writes {
        owned_writes.push((offset, payload.as_slice().to_vec()));
    }

    let job = RawFileIoJob::Pwrite {
        request_id,
        pid,
        path,
        writes: owned_writes,
    };

    match RAW_FILE_IO_WORKER_POOL.enqueue(job) {
        Ok(()) => Ok((atoms::ok(), request_id).encode(env)),
        Err(_) => Ok((atoms::error(), atoms::eio()).encode(env)),
    }
}

#[rustler::nif]
fn nif_raw_file_pwrite_batch_async<'a>(
    env: Env<'a>,
    batch: Vec<(String, Vec<(u64, Binary<'a>)>)>,
) -> NifResult<Term<'a>> {
    let request_id = RAW_FILE_IO_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let pid = env.pid();
    let mut owned_batch = Vec::with_capacity(batch.len());

    for (path, writes) in batch {
        let mut owned_writes = Vec::with_capacity(writes.len());

        for (offset, payload) in writes {
            owned_writes.push((offset, payload.as_slice().to_vec()));
        }

        owned_batch.push((path, owned_writes));
    }

    let job = RawFileIoJob::PwriteBatch {
        request_id,
        pid,
        batch: owned_batch,
    };

    match RAW_FILE_IO_WORKER_POOL.enqueue(job) {
        Ok(()) => Ok((atoms::ok(), request_id).encode(env)),
        Err(_) => Ok((atoms::error(), atoms::eio()).encode(env)),
    }
}

#[rustler::nif]
fn nif_raw_file_rm_batch_async<'a>(
    env: Env<'a>,
    paths: Vec<String>,
    recursive: bool,
) -> NifResult<Term<'a>> {
    let request_id = RAW_FILE_IO_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let pid = env.pid();
    let job = RawFileIoJob::RmBatch {
        request_id,
        pid,
        paths,
        recursive,
    };

    match RAW_FILE_IO_WORKER_POOL.enqueue(job) {
        Ok(()) => Ok((atoms::ok(), request_id).encode(env)),
        Err(_) => Ok((atoms::error(), atoms::eio()).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_cidx_patch_batch<'a>(env: Env<'a>, requests: Vec<Term<'a>>) -> NifResult<Term<'a>> {
    let requests = requests
        .into_iter()
        .map(cidx_decode_patch_request)
        .collect::<NifResult<Vec<_>>>()?;

    let results = cidx_patch_batch_owned(requests)
        .into_iter()
        .map(|result| cidx_patch_result_term(env, result))
        .collect::<Vec<_>>();

    Ok((atoms::ok(), results).encode(env))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_cidx_intent_enqueue(intent: Term) -> NifResult<Atom> {
    let intent = cidx_decode_intent(intent)?;
    cidx_intent_enqueue_owned(intent);
    Ok(atoms::ok())
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_cidx_intent_flush<'a>(
    env: Env<'a>,
    max_groups: usize,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> NifResult<Term<'a>> {
    let (results, stats) = cidx_intent_flush_owned(max_groups, max_workers, max_workers_per_volume);

    let results = results
        .into_iter()
        .map(|(meta, result)| (meta, cidx_patch_result_term(env, result)).encode(env))
        .collect::<Vec<_>>();

    Ok((atoms::ok(), results, cidx_intent_stats_term(stats)).encode(env))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_cidx_intent_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok((
        atoms::ok(),
        cidx_intent_stats_term(cidx_intent_stats_owned()),
    )
        .encode(env))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_preview_intent_enqueue(intent: Term) -> NifResult<Atom> {
    let intent = preview_decode_intent(intent)?;
    preview_intent_enqueue_owned(intent);
    Ok(atoms::ok())
}

#[rustler::nif]
fn nif_preview_intent_configure(
    max_workers: usize,
    max_workers_per_volume: usize,
    max_retries: usize,
) -> Atom {
    preview_intent_store_config(max_workers, max_workers_per_volume, max_retries);
    atoms::ok()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_preview_intent_flush<'a>(
    env: Env<'a>,
    max_jobs: usize,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> NifResult<Term<'a>> {
    let (results, stats) =
        preview_intent_flush_owned(max_jobs, max_workers, max_workers_per_volume);

    let results = results
        .into_iter()
        .map(|(meta, result)| (meta, preview_process_result_term(env, result)).encode(env))
        .collect::<Vec<_>>();

    Ok((atoms::ok(), results, preview_intent_stats_term(stats)).encode(env))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_preview_intent_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok((
        atoms::ok(),
        preview_intent_stats_term(preview_intent_stats_owned()),
    )
        .encode(env))
}

fn cidx_decode_patch_request(term: Term) -> NifResult<CidxNativeRequest> {
    let decoded_with_header: Result<
        (String, String, String, String, Vec<String>, Vec<Term>, Term),
        rustler::Error,
    > = term.decode();

    if let Ok((path, volume_id, camera, writer_id, deleted_hour_keys, updates, header_context)) =
        decoded_with_header
    {
        let updates = updates
            .into_iter()
            .map(cidx_decode_patch_update)
            .collect::<NifResult<Vec<_>>>()?;

        return Ok(CidxNativeRequest {
            path,
            _volume_id: volume_id,
            _camera: camera,
            _writer_id: writer_id,
            deleted_hour_keys,
            updates,
            disk_header: cidx_decode_header_context(header_context)?,
        });
    }

    let (path, volume_id, camera, writer_id, deleted_hour_keys, updates): (
        String,
        String,
        String,
        String,
        Vec<String>,
        Vec<Term>,
    ) = term.decode()?;

    let updates = updates
        .into_iter()
        .map(cidx_decode_patch_update)
        .collect::<NifResult<Vec<_>>>()?;

    Ok(CidxNativeRequest {
        path,
        _volume_id: volume_id,
        _camera: camera,
        _writer_id: writer_id,
        deleted_hour_keys,
        updates,
        disk_header: None,
    })
}

fn cidx_decode_intent(term: Term) -> NifResult<CidxNativeIntent> {
    let (
        (path, volume_id, volume_root, camera, writer_id),
        (skip_volume_index, queued_ms),
        deleted_hour_keys,
        updates,
    ): (
        (String, String, String, String, String),
        (bool, i64),
        Vec<String>,
        Vec<Term>,
    ) = term.decode()?;

    let updates = updates
        .into_iter()
        .map(cidx_decode_patch_update)
        .collect::<NifResult<Vec<_>>>()?;

    Ok((
        (path, volume_id, volume_root, camera, writer_id),
        (skip_volume_index, queued_ms),
        deleted_hour_keys,
        updates,
    ))
}

fn cidx_decode_patch_update(term: Term) -> NifResult<CidxNativeUpdate> {
    let (
        hour_key,
        (
            generation,
            from_unix_ms,
            to_unix_ms,
            latest_segment_unix_ms,
            segment_count,
            bytes,
            retention_pending,
        ),
        ranges,
    ): (
        String,
        (u64, i64, i64, i64, u32, u64, bool),
        Vec<CidxNativeRange>,
    ) = term.decode()?;

    Ok((
        hour_key,
        (
            generation,
            from_unix_ms,
            to_unix_ms,
            latest_segment_unix_ms,
            segment_count,
            bytes,
            retention_pending,
            ranges,
        ),
    ))
}

fn preview_decode_intent(term: Term) -> NifResult<PreviewNativeIntent> {
    let (
        (camera, volume_id, volume_root, writer_id, segment_path),
        (hour_key, preview_dir, hour_pidx_path, camera_pidx_path),
        (jpg_path, mp4_path, jpg_settings_hash, mp4_settings_hash),
        (unix_ms, preview_duration, jpeg_width, overwrite, queued_ms),
    ): PreviewIntentTerm = term.decode()?;

    Ok(PreviewNativeIntent {
        camera,
        volume_id,
        volume_root,
        writer_id,
        segment_path,
        hour_key,
        preview_dir,
        hour_pidx_path,
        camera_pidx_path,
        jpg_path,
        mp4_path,
        jpg_settings_hash,
        mp4_settings_hash,
        unix_ms,
        preview_duration,
        jpeg_width,
        overwrite,
        queued_ms,
        attempts: 0,
    })
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_pwrite<'a>(
    env: Env<'a>,
    path: String,
    writes: Vec<(u64, Binary<'a>)>,
) -> NifResult<Term<'a>> {
    let result = fs::OpenOptions::new()
        .write(true)
        .open(path)
        .and_then(|mut file| raw_file_pwrite_all(&mut file, writes));

    Ok(raw_file_io_result_term(env, result))
}

fn raw_file_pwrite_all<'a>(
    file: &mut fs::File,
    writes: Vec<(u64, Binary<'a>)>,
) -> std::io::Result<()> {
    for (offset, payload) in writes {
        raw_file_write_all_at(file, offset, payload.as_slice())?;
    }

    Ok(())
}

#[cfg(unix)]
fn raw_file_write_all_at(
    file: &mut fs::File,
    mut offset: u64,
    mut payload: &[u8],
) -> std::io::Result<()> {
    while !payload.is_empty() {
        match file.write_at(payload, offset) {
            Ok(0) => {
                return Err(std::io::Error::new(
                    std::io::ErrorKind::WriteZero,
                    "failed to write whole buffer",
                ));
            }
            Ok(bytes) => {
                offset += bytes as u64;
                payload = &payload[bytes..];
            }
            Err(error) => return Err(error),
        }
    }

    Ok(())
}

#[cfg(not(unix))]
fn raw_file_write_all_at(file: &mut fs::File, offset: u64, payload: &[u8]) -> std::io::Result<()> {
    file.seek(SeekFrom::Start(offset))?;
    file.write_all(payload)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rename<'a>(env: Env<'a>, source: String, target: String) -> NifResult<Term<'a>> {
    Ok(raw_file_io_result_term(env, fs::rename(source, target)))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rename_noreplace<'a>(
    env: Env<'a>,
    source: String,
    target: String,
) -> NifResult<Term<'a>> {
    Ok(raw_file_io_result_term(
        env,
        raw_file_rename_noreplace(&source, &target),
    ))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rm<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>> {
    Ok(raw_file_io_result_term(env, fs::remove_file(path)))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rmdir<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>> {
    Ok(raw_file_io_result_term(env, fs::remove_dir(path)))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rm_rf<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>> {
    Ok(raw_file_rm_rf_term(env, &path))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_raw_file_rm_batch<'a>(
    env: Env<'a>,
    paths: Vec<String>,
    recursive: bool,
) -> NifResult<Term<'a>> {
    Ok(raw_file_rm_batch_result_term(
        env,
        raw_file_rm_batch_owned(paths, recursive),
    ))
}

fn raw_file_io_result_term<'a>(env: Env<'a>, result: std::io::Result<()>) -> Term<'a> {
    match result {
        Ok(()) => atoms::ok().encode(env),
        Err(error) => (atoms::error(), raw_file_error_atom(&error)).encode(env),
    }
}

fn raw_file_rm_batch_result_term<'a>(
    env: Env<'a>,
    result: Result<(), (String, std::io::Error)>,
) -> Term<'a> {
    match result {
        Ok(()) => atoms::ok().encode(env),
        Err((path, error)) => (atoms::error(), (path, raw_file_error_atom(&error))).encode(env),
    }
}

#[cfg(target_os = "linux")]
fn raw_file_rename_noreplace(source: &str, target: &str) -> std::io::Result<()> {
    let source_c = CString::new(source).map_err(|_error| {
        std::io::Error::new(std::io::ErrorKind::InvalidInput, "source contains NUL byte")
    })?;
    let target_c = CString::new(target).map_err(|_error| {
        std::io::Error::new(std::io::ErrorKind::InvalidInput, "target contains NUL byte")
    })?;

    let result = unsafe {
        libc::syscall(
            libc::SYS_renameat2,
            libc::AT_FDCWD,
            source_c.as_ptr(),
            libc::AT_FDCWD,
            target_c.as_ptr(),
            libc::RENAME_NOREPLACE,
        )
    };

    if result == 0 {
        Ok(())
    } else {
        Err(std::io::Error::last_os_error())
    }
}

#[cfg(not(target_os = "linux"))]
fn raw_file_rename_noreplace(source: &str, target: &str) -> std::io::Result<()> {
    match fs::symlink_metadata(target) {
        Ok(_metadata) => Err(std::io::Error::from(std::io::ErrorKind::AlreadyExists)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => fs::rename(source, target),
        Err(error) => Err(error),
    }
}

fn cidx_intent_stats_term(
    stats: CidxIntentStats,
) -> (
    (usize, usize, usize, usize, i64),
    (u64, u64, u64, u64, u64, u64),
    (u64, u64, u64, u64, u64),
) {
    (
        (
            stats.pending_groups,
            stats.pending_hours,
            stats.pending_upserts,
            stats.pending_deletes,
            stats.oldest_queued_ms,
        ),
        (
            stats.enqueue_calls,
            stats.enqueued_groups,
            stats.enqueued_upserts,
            stats.enqueued_deletes,
            stats.coalesced_groups,
            stats.replaced_upserts,
        ),
        (
            stats.flush_calls,
            stats.flushed_groups,
            stats.flushed_upserts,
            stats.flushed_deletes,
            stats.failed_groups,
        ),
    )
}

fn preview_intent_stats_term(
    stats: PreviewIntentStats,
) -> (
    (usize, i64),
    (u64, u64, u64),
    (u64, u64, u64, u64, u64, u64),
    (u64, u64, u64, u64),
    (u64, u64, u64, u64, u64),
    (usize, usize, usize),
) {
    let oldest_queued_ms = queued_age_ms(unix_now_milliseconds(), stats.oldest_queued_ms);
    (
        (stats.pending_jobs, oldest_queued_ms),
        (
            stats.enqueue_calls,
            stats.enqueued_jobs,
            stats.coalesced_jobs,
        ),
        (
            stats.flush_calls,
            stats.flushed_jobs,
            stats.generated_jpg,
            stats.generated_mp4,
            stats.indexed_hour,
            stats.indexed_camera,
        ),
        (
            stats.failed_jobs,
            stats.failed_jpg,
            stats.failed_mp4,
            stats.failed_index,
        ),
        (
            stats.retried_jobs,
            stats.dropped_jobs,
            stats.dropped_jpg,
            stats.dropped_mp4,
            stats.dropped_index,
        ),
        (
            stats.max_workers,
            stats.max_workers_per_volume,
            stats.max_retries,
        ),
    )
}

fn cidx_patch_result_term<'a>(env: Env<'a>, result: Result<CidxPatchResult, Atom>) -> Term<'a> {
    match result {
        Ok(result) => (
            atoms::ok(),
            (
                (
                    result.generation,
                    result.hour_count,
                    result.segment_count,
                    result.bytes,
                    result.retention_pending_count,
                ),
                (
                    result.from_unix_ms,
                    result.to_unix_ms,
                    result.latest_segment_unix_ms,
                    result.updated_at_unix,
                ),
                (
                    result.added_hours,
                    result.updated_hours,
                    result.deleted_hours,
                    result.upserted_hours,
                    result.patched_blocks,
                    result.written_bytes,
                ),
                cidx_header_term(env, &result.disk_header),
            ),
        )
            .encode(env),
        Err(reason) => (atoms::error(), reason).encode(env),
    }
}

fn preview_process_result_term<'a>(
    env: Env<'a>,
    result: Result<PreviewProcessStats, PreviewProcessError>,
) -> Term<'a> {
    match result {
        Ok(stats) => {
            let generated_files = stats
                .generated_files
                .iter()
                .map(preview_generated_fact_term)
                .collect::<Vec<_>>();

            (
                atoms::ok(),
                (
                    (
                        stats.generated_jpg,
                        stats.generated_mp4,
                        stats.indexed_hour,
                        stats.indexed_camera,
                    ),
                    (stats.failed_jpg, stats.failed_mp4, stats.failed_index),
                    generated_files,
                ),
            )
                .encode(env)
        }
        Err(error) => (atoms::error(), error.reason).encode(env),
    }
}

fn preview_generated_fact_term(
    fact: &PreviewGeneratedFact,
) -> (
    (String, String, String, String, String),
    (String, i64, String, String, String),
    (u64, i64),
) {
    (
        (
            fact.volume_id.clone(),
            fact.volume_root.clone(),
            fact.writer_id.clone(),
            fact.camera.clone(),
            fact.hour_key.clone(),
        ),
        (
            fact.preview_path.clone(),
            fact.unix_ms,
            fact.format.clone(),
            fact.source_segment_path.clone(),
            fact.settings_hash.clone(),
        ),
        (fact.size, fact.mtime),
    )
}

#[allow(dead_code)]
fn preview_process_result_term_legacy<'a>(
    env: Env<'a>,
    result: Result<PreviewProcessStats, PreviewProcessError>,
) -> Term<'a> {
    match result {
        Ok(stats) => (
            atoms::ok(),
            (
                stats.generated_jpg,
                stats.generated_mp4,
                stats.indexed_hour,
                stats.indexed_camera,
                stats.failed_jpg,
                stats.failed_mp4,
                stats.failed_index,
            ),
        )
            .encode(env),
        Err(error) => (atoms::error(), error.reason).encode(env),
    }
}

fn raw_file_rm_rf_term<'a>(env: Env<'a>, path: &str) -> Term<'a> {
    if raw_file_unsafe_path(path) {
        return (atoms::error(), atoms::unsafe_path()).encode(env);
    }

    match raw_file_remove_tree(path) {
        Ok(RawFileRemoveTreeStatus::Removed) => atoms::ok().encode(env),
        Ok(RawFileRemoveTreeStatus::Missing) => atoms::missing().encode(env),
        Err(error) => (atoms::error(), raw_file_error_atom(&error)).encode(env),
    }
}

enum RawFileRemoveTreeStatus {
    Removed,
    Missing,
}

fn raw_file_remove_tree(path: &str) -> std::io::Result<RawFileRemoveTreeStatus> {
    if raw_file_unsafe_path(path) {
        return Err(std::io::Error::from_raw_os_error(libc::EINVAL));
    }

    match fs::symlink_metadata(path) {
        Ok(metadata) if metadata.is_dir() => {
            fs::remove_dir_all(path)?;
            Ok(RawFileRemoveTreeStatus::Removed)
        }
        Ok(_metadata) => {
            fs::remove_file(path)?;
            Ok(RawFileRemoveTreeStatus::Removed)
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            Ok(RawFileRemoveTreeStatus::Missing)
        }
        Err(error) => Err(error),
    }
}

fn raw_file_unsafe_path(path: &str) -> bool {
    let trimmed = path.trim();
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." {
        return true;
    }

    let without_trailing_slashes = trimmed.trim_end_matches('/');
    without_trailing_slashes.is_empty()
        || without_trailing_slashes == "."
        || without_trailing_slashes == ".."
}

fn raw_file_error_atom(error: &std::io::Error) -> Atom {
    match error.raw_os_error() {
        Some(libc::EACCES) => atoms::eacces(),
        Some(libc::EEXIST) => atoms::eexist(),
        Some(libc::EINVAL) => atoms::einval(),
        Some(libc::EISDIR) => atoms::eisdir(),
        Some(libc::ENOENT) => atoms::enoent(),
        Some(libc::ENOSPC) => atoms::enospc(),
        Some(libc::ENOTDIR) => atoms::enotdir(),
        Some(libc::ENOTEMPTY) => atoms::enotempty(),
        Some(libc::EPERM) => atoms::eperm(),
        Some(libc::EXDEV) => atoms::exdev(),
        _ => match error.kind() {
            std::io::ErrorKind::NotFound => atoms::enoent(),
            std::io::ErrorKind::PermissionDenied => atoms::eacces(),
            std::io::ErrorKind::AlreadyExists => atoms::eexist(),
            std::io::ErrorKind::InvalidInput => atoms::einval(),
            _ => atoms::eio(),
        },
    }
}

fn native_io_gateway_class_stats_term<'a>(
    env: Env<'a>,
    class: NativeIoGatewayClass,
    stats: &NativeIoGatewayClassState,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("class", class.name())?
        .map_put("weight", native_io_gateway_class_weight(class) as u64)?
        .map_put("active", stats.active as u64)?
        .map_put("queued", stats.queued as u64)?
        .map_put("inflightBytes", stats.inflight_bytes as u64)?
        .map_put("queuedBytes", stats.queued_bytes as u64)?
        .map_put("permits", stats.permits)?
        .map_put("releases", stats.releases)?
        .map_put("waits", stats.waits)?
        .map_put("waitNs", stats.wait_ns)?
        .map_put("heldNs", stats.held_ns)?
        .map_put("maxWaitNs", stats.max_wait_ns)?
        .map_put("maxHeldNs", stats.max_held_ns)?
        .map_put("blockedByGlobalActive", stats.blocked_by_global_active)?
        .map_put("blockedByVolumeActive", stats.blocked_by_volume_active)?
        .map_put("blockedByGlobalBytes", stats.blocked_by_global_bytes)?
        .map_put("blockedByVolumeBytes", stats.blocked_by_volume_bytes)?
        .map_put(
            "blockedByWeightedPriority",
            stats.blocked_by_weighted_priority,
        )?
        .map_put(
            "blockedByArchiveWritePriority",
            stats.blocked_by_archive_write_priority,
        )?
        .map_put("phaseBuckets", native_io_gateway_phase_terms(env, class)?)
}

fn native_io_gateway_phase_terms<'a>(
    env: Env<'a>,
    class: NativeIoGatewayClass,
) -> NifResult<Vec<Term<'a>>> {
    let Some(buckets) = native_io_gateway_phase_buckets(class) else {
        return Ok(Vec::new());
    };

    buckets
        .iter()
        .enumerate()
        .map(|(index, bucket)| {
            Term::map_new(env)
                .map_put("bucket", index as u64)?
                .map_put("permits", bucket.permits.load(Ordering::Relaxed))?
                .map_put("waits", bucket.waits.load(Ordering::Relaxed))?
                .map_put("bytes", bucket.bytes.load(Ordering::Relaxed))?
                .map_put("waitNs", bucket.wait_ns.load(Ordering::Relaxed))?
                .map_put("heldNs", bucket.held_ns.load(Ordering::Relaxed))
        })
        .collect()
}

#[rustler::nif]
fn nif_start<'a>(
    env: Env<'a>,
    camera_name: String,
    source: String,
    source_type: String,
    fallback_source: Option<String>,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport: String,
    copy_audio: bool,
    webrtc_fast_start: bool,
    audio_codec: String,
    direct_video_timeline_repair_mode: String,
    output_mode: String,
    archive_target_plan_json: String,
    target_request_pid: Option<LocalPid>,
    commit_event_pid: Option<LocalPid>,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["ffmpeg_ingest", "ffmpeg_nif"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Err(Error::Term(Box::new(e.clone())));
    }

    let camera_name = non_empty_value(&camera_name).unwrap_or_else(|| "unknown".to_string());
    let output_mode = match IngestOutputMode::from_name(&output_mode) {
        Some(mode) => mode,
        None => {
            return Ok((atoms::error(), format!("invalid_output_mode:{output_mode}")).encode(env))
        }
    };
    let audio_codec = match AudioCodecMode::from_name(&audio_codec) {
        Some(codec) => codec,
        None => {
            return Ok((atoms::error(), format!("invalid_audio_codec:{audio_codec}")).encode(env))
        }
    };
    let rtsp_transport = match RtspTransport::from_name(&rtsp_transport) {
        Some(transport) => transport,
        None => {
            return Ok((
                atoms::error(),
                format!("invalid_rtsp_transport:{rtsp_transport}"),
            )
                .encode(env))
        }
    };
    let archive_target_plan = match archive_target_plan_from_json(&archive_target_plan_json) {
        Ok(plan) => plan,
        Err(reason) => {
            return Ok((
                atoms::error(),
                format!("invalid_archive_target_plan:{reason}"),
            )
                .encode(env))
        }
    };
    let archive_target_plan = shared_archive_target_plan(archive_target_plan);
    let copy_audio = copy_audio && !matches!(audio_codec, AudioCodecMode::Disabled);
    let fallback_source = normalize_ingest_fallback_source(&source, fallback_source);
    let lossy_input = config_has_lossy_input(&source, fallback_source.as_deref(), rtsp_transport);
    let timestamp_plan =
        match license_guard::ingest_timestamp_plan(&camera_name, &source, copy_audio) {
            Ok(Some(plan)) => plan,
            Ok(None) => license_guard::IngestTimestampPlan::default(),
            Err(error) => {
                return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env))
            }
        };

    if let Err(error) = reserve_ingest_session() {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    let thread_name = ingest_thread_name(&camera_name);

    let mut config = IngestConfig {
        camera_name: camera_name.clone(),
        source,
        source_type,
        fallback_source,
        lossy_input,
        playlist_path,
        segment_pattern,
        init_filename,
        segment_duration: if segment_duration.is_finite() && segment_duration > 0.0 {
            segment_duration
        } else {
            4.0
        },
        rtsp_transport,
        input_options_snapshot: Vec::new(),
        copy_audio,
        webrtc_fast_start,
        audio_codec,
        direct_video_timeline_repair_mode_override:
            direct_archive_video_timeline_repair_mode_override_from_value(Some(
                &direct_video_timeline_repair_mode,
            )),
        output_mode,
        archive_target_plan: Arc::clone(&archive_target_plan),
        target_request_pid,
        commit_event_pid,
        timestamp_plan,
    };
    config.input_options_snapshot = input_options_snapshot_for_config(&config);
    if config.output_mode.direct_archive_like() {
        native_io_gateway_observe_segment_duration_ms(config.segment_duration);
    }

    let shared = Arc::new(SharedState {
        stop: AtomicBool::new(false),
        input_watchdog_abort: AtomicBool::new(false),
        input_watchdog_reset_unix_ms: AtomicU64::new(unix_epoch_ms()),
        input_open_timeout_ms: input_open_timeout_ms_for_config(&config),
        input_stall_timeout_ms: input_stall_timeout_ms_for_config(&config),
        archive_parent_dir: Mutex::new(None),
        archive_target_plan: Arc::clone(&archive_target_plan),
        status: Mutex::new(IngestStatus::Running),
        metadata: Mutex::new(None),
        stats: IngestStats::new(
            camera_name,
            thread_name.clone(),
            config.copy_audio,
            config.webrtc_fast_start,
            config.audio_codec,
            config.rtsp_transport,
            rtsp_source(&config.source),
            config.lossy_input,
            config.input_options_snapshot.clone(),
            config.fallback_source.is_some(),
            config.output_mode,
            config.direct_video_timeline_repair_mode_override,
            &config.timestamp_plan,
            archive_target_plan_enabled(&config.archive_target_plan),
        ),
    });

    let thread_shared = Arc::clone(&shared);
    let handle = thread::Builder::new()
        .name(thread_name)
        .stack_size(NIF_THREAD_STACK_SIZE)
        .spawn(move || {
            let _ffmpeg_log_scope = FfmpegLogStreamScope::new(&config.camera_name);
            let thread_id = native_thread_id();
            thread_shared
                .stats
                .native_thread_id
                .store(thread_id, Ordering::Relaxed);
            register_ingest_thread(thread_id, &thread_shared);

            let result = run_ingest(config, Arc::clone(&thread_shared));
            trim_native_heap();

            let next_status = match result {
                Ok(()) => IngestStatus::Stopped,
                Err(reason) => {
                    if thread_shared.stop.load(Ordering::Relaxed) {
                        IngestStatus::Stopped
                    } else {
                        IngestStatus::Failed(reason)
                    }
                }
            };

            if let Ok(mut status) = thread_shared.status.lock() {
                *status = next_status;
            }

            unregister_ingest_thread(thread_id);
            release_ingest_session();
        })
        .map_err(|e| {
            release_ingest_session();
            Error::Term(Box::new(format!("thread_spawn_failed:{e}")))
        })?;

    let resource = ResourceArc::new(IngestResource {
        shared,
        thread: Mutex::new(Some(handle)),
    });

    Ok((atoms::ok(), resource).encode(env))
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_srt_router_start<'a>(
    env: Env<'a>,
    bind_host: String,
    port: u16,
    latency_ms: u64,
    passphrase: Option<String>,
    pbkeylen: u16,
    local_connect_timeout_ms: u64,
    event_pid: LocalPid,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["ffmpeg_ingest", "ffmpeg_nif"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    let pbkeylen = match pbkeylen {
        0 | 16 | 24 | 32 => pbkeylen,
        _other => 16,
    };

    match srt_router::start(srt_router::SrtRouterConfig {
        bind_host,
        port,
        latency_ms,
        passphrase,
        pbkeylen,
        local_connect_timeout_ms,
        event_pid,
    }) {
        Ok(resource) => Ok((atoms::ok(), resource).encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_srt_router_set_routes<'a>(
    env: Env<'a>,
    resource: ResourceArc<srt_router::SrtRouterResource>,
    routes: Vec<(String, String, u16)>,
) -> NifResult<Term<'a>> {
    match srt_router::set_routes(&resource, routes) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_srt_router_stop<'a>(
    env: Env<'a>,
    resource: ResourceArc<srt_router::SrtRouterResource>,
    timeout_ms: u64,
) -> NifResult<Term<'a>> {
    match srt_router::stop(&resource, timeout_ms) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif]
fn nif_srt_router_stats<'a>(
    env: Env<'a>,
    resource: ResourceArc<srt_router::SrtRouterResource>,
) -> NifResult<Term<'a>> {
    srt_router::stats(env, &resource)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_static_image_fmp4_segment<'a>(
    env: Env<'a>,
    camera_name: String,
    source: String,
    segment_duration: f64,
    base_decode_time_ms: i64,
    fragment_sequence_number: u32,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["hls_playlist", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Err(Error::Term(Box::new(e.clone())));
    }

    match build_static_image_fmp4_segment(
        &camera_name,
        &source,
        segment_duration,
        base_decode_time_ms,
        fragment_sequence_number,
    ) {
        Ok(data) => {
            let mut binary = OwnedBinary::new(data.len())
                .ok_or_else(|| Error::Term(Box::new("static_image_binary_alloc_failed")))?;
            binary.as_mut_slice().copy_from_slice(&data);
            Ok((atoms::ok(), binary.release(env)).encode(env))
        }
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_webrtc_whep_offer(
    camera_name: String,
    offer_sdp: String,
    video_codec: String,
    audio_codec: String,
    udp_port_min: u16,
    udp_port_max: u16,
) -> NifResult<(Atom, String, String)> {
    if let Err(error) = license_guard::require_any(&["webrtc_whep", "webrtc"]) {
        return Ok((
            atoms::error(),
            String::new(),
            license_guard::error_string(error),
        ));
    }

    let Some(codec) = webrtc_live::WebrtcVideoCodec::from_name(&video_codec) else {
        return Ok((
            atoms::error(),
            String::new(),
            format!("webrtc_unsupported_codec:{video_codec}"),
        ));
    };

    let audio_codec = webrtc_live::WebrtcAudioCodec::from_name(&audio_codec);
    let udp_port_range = match webrtc_live::WebrtcUdpPortRange::new(udp_port_min, udp_port_max) {
        Ok(range) => range,
        Err(reason) => return Ok((atoms::error(), String::new(), reason)),
    };
    let sample_plan = match license_guard::webrtc_codec_sample_plan(
        &camera_name,
        codec.label(),
        audio_codec.map(|codec| codec.label()),
    ) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::WebrtcSamplePlan::default(),
        Err(error) => {
            return Ok((
                atoms::error(),
                String::new(),
                license_guard::error_string(error),
            ))
        }
    };

    match webrtc_live::whep_offer(
        camera_name,
        offer_sdp,
        codec,
        audio_codec,
        sample_plan,
        udp_port_range,
    ) {
        Ok(answer) => Ok((atoms::ok(), answer.session_id, answer.answer_sdp)),
        Err(reason) => Ok((atoms::error(), String::new(), reason)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_webrtc_static_image_whep_offer(
    camera_name: String,
    source: String,
    offer_sdp: String,
    udp_port_min: u16,
    udp_port_max: u16,
) -> NifResult<(Atom, String, String)> {
    if let Err(error) = license_guard::require_any(&["webrtc_whep", "webrtc"]) {
        return Ok((
            atoms::error(),
            String::new(),
            license_guard::error_string(error),
        ));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Err(Error::Term(Box::new(e.clone())));
    }

    let udp_port_range = match webrtc_live::WebrtcUdpPortRange::new(udp_port_min, udp_port_max) {
        Ok(range) => range,
        Err(reason) => return Ok((atoms::error(), String::new(), reason)),
    };
    let sample_plan = match license_guard::webrtc_codec_sample_plan(&camera_name, "h264", None) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::WebrtcSamplePlan::default(),
        Err(error) => {
            return Ok((
                atoms::error(),
                String::new(),
                license_guard::error_string(error),
            ))
        }
    };

    let samples = match static_image_webrtc_samples(&source) {
        Ok(samples) => samples,
        Err(reason) => return Ok((atoms::error(), String::new(), reason)),
    };

    match webrtc_live::whep_offer(
        camera_name.clone(),
        offer_sdp,
        webrtc_live::WebrtcVideoCodec::H264,
        None,
        sample_plan,
        udp_port_range,
    ) {
        Ok(answer) => {
            if let Err(reason) =
                spawn_static_image_webrtc_sender(camera_name, answer.session_id.clone(), samples)
            {
                let _ = webrtc_live::close_session(&answer.session_id);
                Ok((atoms::error(), String::new(), reason))
            } else {
                Ok((atoms::ok(), answer.session_id, answer.answer_sdp))
            }
        }
        Err(reason) => Ok((atoms::error(), String::new(), reason)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_webrtc_add_ice_candidate(
    camera_name: String,
    session_id: String,
    candidate: String,
    sdp_mid: String,
    sdp_mline_index: i32,
    username_fragment: String,
) -> (Atom, String) {
    let sdp_mid = if sdp_mid.is_empty() {
        None
    } else {
        Some(sdp_mid)
    };

    let sdp_mline_index = if sdp_mline_index < 0 {
        None
    } else {
        u16::try_from(sdp_mline_index).ok()
    };

    let username_fragment = if username_fragment.is_empty() {
        None
    } else {
        Some(username_fragment)
    };

    match webrtc_live::add_ice_candidate(
        camera_name,
        session_id,
        candidate,
        sdp_mid,
        sdp_mline_index,
        username_fragment,
    ) {
        Ok(()) => (atoms::ok(), String::new()),
        Err(reason) => (atoms::error(), reason),
    }
}

#[rustler::nif]
fn nif_webrtc_close(session_id: String) -> Atom {
    let _ = webrtc_live::close_session(&session_id);
    atoms::ok()
}

#[rustler::nif]
fn nif_webrtc_sessions() -> Vec<(String, String, u64, u64, bool, String, bool)> {
    webrtc_live::list_sessions()
        .into_iter()
        .map(|session| {
            (
                session.id,
                session.camera_name,
                session.created_unix_ms,
                session.age_ms,
                session.closed,
                session.sample_plan_key,
                session.sample_plan_anchor_backed,
            )
        })
        .collect()
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_stop(resource: ResourceArc<IngestResource>, timeout_ms: u64) -> (Atom, String) {
    resource.shared.stop.store(true, Ordering::Relaxed);

    match stop_ingest_resource_thread(&resource, Duration::from_millis(timeout_ms.min(60_000))) {
        Ok(()) => (atoms::ok(), String::new()),
        Err(reason) => (atoms::error(), reason),
    }
}

#[rustler::nif]
fn nif_request_stop(resource: ResourceArc<IngestResource>) -> (Atom, String) {
    resource.shared.stop.store(true, Ordering::Relaxed);
    (atoms::ok(), String::new())
}

#[rustler::nif]
fn nif_ingest_threads() -> Vec<(i64, String, String, String)> {
    ingest_thread_snapshots()
}

#[rustler::nif]
fn nif_ingest_metrics_snapshot<'a>(env: Env<'a>) -> NifResult<Vec<Term<'a>>> {
    let shared_states = {
        let Ok(mut registry) = INGEST_THREAD_REGISTRY.lock() else {
            return Ok(Vec::new());
        };

        let mut shared_states = Vec::with_capacity(registry.len());

        registry.retain(|_native_thread_id, weak| {
            let Some(shared) = weak.upgrade() else {
                return false;
            };

            shared_states.push(shared);
            true
        });

        shared_states
    };

    let mut samples = Vec::with_capacity(shared_states.len());

    for shared in shared_states {
        if !matches!(shared_status(&shared), IngestStatus::Running) {
            continue;
        }

        samples.push(ingest_metrics_term(env, &shared.stats)?);
    }

    Ok(samples)
}

fn ingest_metrics_term<'a>(env: Env<'a>, stats: &IngestStats) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("cameraName", stats.camera_name.clone())?
        .map_put(
            "nativeThreadId",
            stats.native_thread_id.load(Ordering::Relaxed),
        )?
        .map_put("nativeThreadName", stats.thread_name.clone())?
        .map_put("copyAudio", stats.copy_audio)?
        .map_put("webrtcFastStart", stats.webrtc_fast_start)?
        .map_put("audioCodec", stats.audio_codec.clone())?
        .map_put("rtspTransport", stats.rtsp_transport.clone())?
        .map_put("outputMode", stats.output_mode.clone())?
        .map_put(
            "archiveWritesSuppressed",
            stats.output_mode == (IngestOutputMode::ArchiveFmp4Discard).as_str(),
        )?
        .map_put(
            "archiveTempOnly",
            stats.output_mode == (IngestOutputMode::ArchiveFmp4TempOnly).as_str(),
        )?
        .map_put("timestampPlanKey", stats.timestamp_plan_key.clone())?
        .map_put("timestampAnchorBacked", stats.timestamp_anchor_backed)?
        .map_put("timestampNormalize", stats.timestamp_normalize)?
        .map_put("packetsTotal", stats.packets_total.load(Ordering::Relaxed))?
        .map_put("bytesIn", stats.bytes_in.load(Ordering::Relaxed))?
        .map_put(
            "packetSizeBuckets",
            packet_size_buckets_term(env, &stats.packet_size_buckets)?,
        )?
        .map_put("videoPackets", stats.video_packets.load(Ordering::Relaxed))?
        .map_put("audioPackets", stats.audio_packets.load(Ordering::Relaxed))?
        .map_put(
            "skippedPackets",
            stats.skipped_packets.load(Ordering::Relaxed),
        )?
        .map_put("inputReadNs", stats.input_read_ns.load(Ordering::Relaxed))?
        .map_put(
            "inputReadThreadCpuNs",
            stats.input_read_thread_cpu_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadCalls",
            stats.input_read_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadPackets",
            stats.input_read_packets.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadEmpty",
            stats.input_read_empty.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadErrors",
            stats.input_read_errors.load(Ordering::Relaxed),
        )?
        .map_put(
            "packetProcessNs",
            stats.packet_process_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "packetProcessThreadCpuNs",
            stats.packet_process_thread_cpu_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketTimestampFillNs",
            stats
                .direct_packet_timestamp_fill_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketWebrtcSampleNs",
            stats.direct_packet_webrtc_sample_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketTemplateRepairNs",
            stats
                .direct_packet_template_repair_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketHeaderReadyCheckNs",
            stats
                .direct_packet_header_ready_check_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketRotateCheckNs",
            stats.direct_packet_rotate_check_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketHevcProbeNs",
            stats.direct_packet_hevc_probe_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "timestampNormalizeNs",
            stats.timestamp_normalize_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "writePacketNs",
            stats.write_packet_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "bitstreamFilterNs",
            stats.bitstream_filter_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "audioTranscodeNs",
            stats.audio_transcode_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "webrtcBroadcastNs",
            stats.webrtc_broadcast_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetRequests",
            stats.archive_target_requests.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetPlanEnabled",
            stats.archive_target_plan_enabled,
        )?
        .map_put(
            "archiveTargetLocalRequests",
            stats.archive_target_local_requests.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetWaitNs",
            stats.archive_target_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetTimeouts",
            stats.archive_target_timeouts.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetMaxWaitNs",
            stats.archive_target_max_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetMkdirNs",
            stats.archive_target_mkdir_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveCommitEvents",
            stats.archive_commit_events.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveCommitNotifyNs",
            stats.archive_commit_notify_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentOpens",
            stats.direct_segment_opens.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentOpenNs",
            stats.direct_segment_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputOpenNs",
            stats.direct_output_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWriteHeaderNs",
            stats.direct_write_header_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentCloseNs",
            stats.direct_segment_close_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directReorderNs",
            stats.direct_reorder_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteNs",
            stats.direct_output_write_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteCalls",
            stats.direct_output_write_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteBytes",
            stats.direct_output_write_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteThreadCpuNs",
            stats
                .direct_output_write_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSelfNs",
            stats.direct_output_write_self_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFileNs",
            stats.direct_output_write_file_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteGatewayWaitNs",
            stats
                .direct_output_write_gateway_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteAvioCallbacks",
            stats
                .direct_output_write_avio_callbacks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteAvioBytes",
            stats.direct_output_write_avio_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSlowCalls",
            stats.direct_output_write_slow_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteMaxNs",
            stats.direct_output_write_max_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteDurationBucketUpperBoundsNs",
            DIRECT_OUTPUT_WRITE_DURATION_BUCKET_LIMITS_NS.to_vec(),
        )?
        .map_put(
            "directOutputWriteDurationBuckets",
            stats
                .direct_output_write_duration_buckets
                .iter()
                .map(|bucket| bucket.load(Ordering::Relaxed))
                .collect::<Vec<_>>(),
        )?
        .map_put(
            "directOutputWriteSingleStreamNs",
            stats
                .direct_output_write_single_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSingleStreamThreadCpuNs",
            stats
                .direct_output_write_single_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFastMultiStreamNs",
            stats
                .direct_output_write_fast_multi_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFastMultiStreamThreadCpuNs",
            stats
                .direct_output_write_fast_multi_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteReorderFallbackNs",
            stats
                .direct_output_write_reorder_fallback_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteReorderFallbackThreadCpuNs",
            stats
                .direct_output_write_reorder_fallback_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardChecks",
            stats.direct_mux_guard_checks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardAdjustments",
            stats.direct_mux_guard_adjustments.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardShiftTicks",
            stats.direct_mux_guard_shift_ticks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardMaxShiftTicks",
            stats
                .direct_mux_guard_max_shift_ticks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteNs",
            stats.direct_file_write_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteCalls",
            stats.direct_file_write_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteBytes",
            stats.direct_file_write_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileSeekNs",
            stats.direct_file_seek_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileSeekCalls",
            stats.direct_file_seek_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileFlushNs",
            stats.direct_file_flush_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileFlushCalls",
            stats.direct_file_flush_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileOpenNs",
            stats.direct_file_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileCloseNs",
            stats.direct_file_close_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileAvioBufferSize",
            stats.direct_file_avio_buffer_size.load(Ordering::Relaxed),
        )?
        .map_put("directIoGatewayEnabled", true)?
        .map_put(
            "directIoGatewayPermits",
            stats.direct_io_gateway_permits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWaits",
            stats.direct_io_gateway_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWaitNs",
            stats.direct_io_gateway_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWritePermits",
            stats
                .direct_io_gateway_write_permits
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteWaits",
            stats.direct_io_gateway_write_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteWaitNs",
            stats
                .direct_io_gateway_write_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteTimeouts",
            stats
                .direct_io_gateway_write_timeouts
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directArchiveDroppedSegments",
            stats
                .direct_archive_dropped_segments
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directArchiveDroppedBytes",
            stats.direct_archive_dropped_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackKicks",
            stats.direct_writeback_kicks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackWaits",
            stats.direct_writeback_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackWaitNs",
            stats.direct_writeback_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitPermits",
            stats
                .direct_io_gateway_commit_permits
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitWaits",
            stats.direct_io_gateway_commit_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitWaitNs",
            stats
                .direct_io_gateway_commit_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayGlobalQueuedBytesMax",
            stats
                .direct_io_gateway_global_queued_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayVolumeQueuedBytesMax",
            stats
                .direct_io_gateway_volume_queued_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayGlobalInflightBytesMax",
            stats
                .direct_io_gateway_global_inflight_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayVolumeInflightBytesMax",
            stats
                .direct_io_gateway_volume_inflight_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteCpuProfileEnabled",
            DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxSingleStreamNs",
            stats.direct_mux_single_stream_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxSingleStreamThreadCpuNs",
            stats
                .direct_mux_single_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxFastMultiStreamNs",
            stats
                .direct_mux_fast_multi_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxFastMultiStreamThreadCpuNs",
            stats
                .direct_mux_fast_multi_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxReorderFallbackNs",
            stats.direct_mux_reorder_fallback_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxReorderFallbackThreadCpuNs",
            stats
                .direct_mux_reorder_fallback_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxMode",
            DirectArchiveMuxMode::from_usize(stats.direct_mux_mode.load(Ordering::Relaxed))
                .as_str(),
        )?
        .map_put(
            "directMp4FragmentMode",
            direct_archive_mp4_fragment_mode().as_str(),
        )?
        .map_put(
            "directReorderFallbacks",
            stats.direct_reorder_fallbacks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directReorderFallbackMaxGapUs",
            stats
                .direct_reorder_fallback_max_gap_us
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directWriteTrailerNs",
            stats.direct_write_trailer_ns.load(Ordering::Relaxed),
        )?
        .map_put("directVideoTimelineRepairMode", {
            let (mode, _source) = direct_archive_effective_video_timeline_repair_mode(
                stats.direct_video_timeline_repair_mode_override,
            );
            mode.as_str()
        })?
        .map_put("directVideoTimelineRepairModeSource", {
            let (_mode, source) = direct_archive_effective_video_timeline_repair_mode(
                stats.direct_video_timeline_repair_mode_override,
            );
            source
        })?
        .map_put(
            "directMp4PatchNs",
            stats.direct_mp4_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directTfdtPatchNs",
            stats.direct_tfdt_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelinePatchNs",
            stats.direct_video_timeline_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directContinuousTimelinePatchNs",
            stats
                .direct_continuous_timeline_patch_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCapturePatches",
            stats
                .direct_mp4_metadata_capture_patches
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCaptureFallbacks",
            stats
                .direct_mp4_metadata_capture_fallbacks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCapturePatchBytes",
            stats
                .direct_mp4_metadata_capture_patch_bytes
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairRuns",
            stats
                .direct_video_timeline_repair_runs
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairSkipped",
            stats
                .direct_video_timeline_repair_skipped
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairSignals",
            stats
                .direct_video_timeline_repair_signals
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directRenameNs",
            stats.direct_rename_ns.load(Ordering::Relaxed),
        )?
        .map_put("finishNs", stats.finish_ns.load(Ordering::Relaxed))?
        .map_put(
            "lastPacketUnixMs",
            stats.last_packet_unix_ms.load(Ordering::Relaxed),
        )
}

#[rustler::nif]
fn nif_stop_ingest_thread(native_thread_id: i64) -> (Atom, String) {
    match request_ingest_thread_stop(native_thread_id) {
        Ok(()) => (atoms::ok(), String::new()),
        Err(reason) => (atoms::error(), reason),
    }
}

#[rustler::nif]
fn nif_alive(resource: ResourceArc<IngestResource>) -> bool {
    if let Ok(thread) = resource.thread.lock() {
        if let Some(handle) = thread.as_ref() {
            return !handle.is_finished();
        }
    }

    if resource.shared.stop.load(Ordering::Relaxed) {
        return false;
    }
    matches!(status(&resource), IngestStatus::Running)
}

#[rustler::nif]
fn nif_status(resource: ResourceArc<IngestResource>) -> (Atom, String) {
    match status(&resource) {
        IngestStatus::Running => (atoms::running(), String::new()),
        IngestStatus::Reconnecting(reason) => (atoms::reconnecting(), reason),
        IngestStatus::Stopped => (atoms::stopped(), String::new()),
        IngestStatus::Failed(reason) => (atoms::failed(), reason),
    }
}

#[rustler::nif]
fn nif_health<'a>(env: Env<'a>, resource: ResourceArc<IngestResource>) -> NifResult<Term<'a>> {
    let stats = &resource.shared.stats;
    let alive = if let Ok(thread) = resource.thread.lock() {
        if let Some(handle) = thread.as_ref() {
            !handle.is_finished()
        } else if resource.shared.stop.load(Ordering::Relaxed) {
            false
        } else {
            matches!(status(&resource), IngestStatus::Running)
        }
    } else if resource.shared.stop.load(Ordering::Relaxed) {
        false
    } else {
        matches!(status(&resource), IngestStatus::Running)
    };
    let (status, failure_reason) = match status(&resource) {
        IngestStatus::Running => ("running", String::new()),
        IngestStatus::Reconnecting(reason) => ("reconnecting", reason),
        IngestStatus::Stopped => ("stopped", String::new()),
        IngestStatus::Failed(reason) => ("failed", reason),
    };

    Term::map_new(env)
        .map_put("alive", alive)?
        .map_put("status", status)?
        .map_put("failureReason", failure_reason)?
        .map_put(
            "nativeThreadId",
            stats.native_thread_id.load(Ordering::Relaxed),
        )?
        .map_put("nativeThreadName", stats.thread_name.clone())?
        .map_put("packetsTotal", stats.packets_total.load(Ordering::Relaxed))?
        .map_put("bytesIn", stats.bytes_in.load(Ordering::Relaxed))?
        .map_put("videoPackets", stats.video_packets.load(Ordering::Relaxed))?
        .map_put("audioPackets", stats.audio_packets.load(Ordering::Relaxed))?
        .map_put(
            "lastPacketUnixMs",
            stats.last_packet_unix_ms.load(Ordering::Relaxed),
        )
}

#[rustler::nif]
fn nif_stats<'a>(env: Env<'a>, resource: ResourceArc<IngestResource>) -> NifResult<Term<'a>> {
    let stats = &resource.shared.stats;
    let metadata = resource
        .shared
        .metadata
        .lock()
        .ok()
        .and_then(|metadata| metadata.clone());

    Term::map_new(env)
        .map_put("cameraName", stats.camera_name.clone())?
        .map_put(
            "nativeThreadId",
            stats.native_thread_id.load(Ordering::Relaxed),
        )?
        .map_put("nativeThreadName", stats.thread_name.clone())?
        .map_put("copyAudio", stats.copy_audio)?
        .map_put("webrtcFastStart", stats.webrtc_fast_start)?
        .map_put("audioCodec", stats.audio_codec.clone())?
        .map_put("rtspTransport", stats.rtsp_transport.clone())?
        .map_put("lossyInput", stats.lossy_input)?
        .map_put(
            "inputOptions",
            input_options_term(env, &stats.input_options)?,
        )?
        .map_put("sourceFallbackConfigured", stats.source_fallback_configured)?
        .map_put(
            "sourceFallbackAttempts",
            stats.source_fallback_attempts.load(Ordering::Relaxed),
        )?
        .map_put(
            "sourceFallbackActive",
            stats.source_fallback_active.load(Ordering::Relaxed),
        )?
        .map_put("outputMode", stats.output_mode.clone())?
        .map_put(
            "archiveWritesSuppressed",
            stats.output_mode == (IngestOutputMode::ArchiveFmp4Discard).as_str(),
        )?
        .map_put(
            "archiveTempOnly",
            stats.output_mode == (IngestOutputMode::ArchiveFmp4TempOnly).as_str(),
        )?
        .map_put("timestampPlanKey", stats.timestamp_plan_key.clone())?
        .map_put("timestampAnchorBacked", stats.timestamp_anchor_backed)?
        .map_put("timestampNormalize", stats.timestamp_normalize)?
        .map_put("packetsTotal", stats.packets_total.load(Ordering::Relaxed))?
        .map_put("bytesIn", stats.bytes_in.load(Ordering::Relaxed))?
        .map_put(
            "packetSizeBuckets",
            packet_size_buckets_term(env, &stats.packet_size_buckets)?,
        )?
        .map_put("videoPackets", stats.video_packets.load(Ordering::Relaxed))?
        .map_put("audioPackets", stats.audio_packets.load(Ordering::Relaxed))?
        .map_put(
            "skippedPackets",
            stats.skipped_packets.load(Ordering::Relaxed),
        )?
        .map_put(
            "audioBitstreamFilterDroppedPackets",
            stats
                .audio_bitstream_filter_dropped_packets
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "audioTranscodeDroppedPackets",
            stats
                .audio_transcode_dropped_packets
                .load(Ordering::Relaxed),
        )?
        .map_put("inputOpenNs", stats.input_open_ns.load(Ordering::Relaxed))?
        .map_put(
            "outputSetupNs",
            stats.output_setup_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "writeHeaderNs",
            stats.write_header_ns.load(Ordering::Relaxed),
        )?
        .map_put("inputReadNs", stats.input_read_ns.load(Ordering::Relaxed))?
        .map_put(
            "inputReadThreadCpuNs",
            stats.input_read_thread_cpu_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadCalls",
            stats.input_read_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadPackets",
            stats.input_read_packets.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadEmpty",
            stats.input_read_empty.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputReadErrors",
            stats.input_read_errors.load(Ordering::Relaxed),
        )?
        .map_put(
            "inputRecoverableReadErrors",
            stats.input_recoverable_read_errors.load(Ordering::Relaxed),
        )?
        .map_put(
            "packetProcessNs",
            stats.packet_process_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "packetProcessThreadCpuNs",
            stats.packet_process_thread_cpu_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketTimestampFillNs",
            stats
                .direct_packet_timestamp_fill_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketWebrtcSampleNs",
            stats.direct_packet_webrtc_sample_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketTemplateRepairNs",
            stats
                .direct_packet_template_repair_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketHeaderReadyCheckNs",
            stats
                .direct_packet_header_ready_check_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketRotateCheckNs",
            stats.direct_packet_rotate_check_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directPacketHevcProbeNs",
            stats.direct_packet_hevc_probe_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "timestampNormalizeNs",
            stats.timestamp_normalize_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "writePacketNs",
            stats.write_packet_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "bitstreamFilterNs",
            stats.bitstream_filter_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "audioTranscodeNs",
            stats.audio_transcode_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "webrtcBroadcastNs",
            stats.webrtc_broadcast_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetRequests",
            stats.archive_target_requests.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetPlanEnabled",
            stats.archive_target_plan_enabled,
        )?
        .map_put(
            "archiveTargetLocalRequests",
            stats.archive_target_local_requests.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetWaitNs",
            stats.archive_target_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetTimeouts",
            stats.archive_target_timeouts.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetMaxWaitNs",
            stats.archive_target_max_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveTargetMkdirNs",
            stats.archive_target_mkdir_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveCommitEvents",
            stats.archive_commit_events.load(Ordering::Relaxed),
        )?
        .map_put(
            "archiveCommitNotifyNs",
            stats.archive_commit_notify_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentOpens",
            stats.direct_segment_opens.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentOpenNs",
            stats.direct_segment_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputOpenNs",
            stats.direct_output_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWriteHeaderNs",
            stats.direct_write_header_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directSegmentCloseNs",
            stats.direct_segment_close_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directReorderNs",
            stats.direct_reorder_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteNs",
            stats.direct_output_write_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteCalls",
            stats.direct_output_write_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteBytes",
            stats.direct_output_write_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteThreadCpuNs",
            stats
                .direct_output_write_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSelfNs",
            stats.direct_output_write_self_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFileNs",
            stats.direct_output_write_file_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteGatewayWaitNs",
            stats
                .direct_output_write_gateway_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteAvioCallbacks",
            stats
                .direct_output_write_avio_callbacks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteAvioBytes",
            stats.direct_output_write_avio_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSlowCalls",
            stats.direct_output_write_slow_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteMaxNs",
            stats.direct_output_write_max_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteDurationBucketUpperBoundsNs",
            DIRECT_OUTPUT_WRITE_DURATION_BUCKET_LIMITS_NS.to_vec(),
        )?
        .map_put(
            "directOutputWriteDurationBuckets",
            stats
                .direct_output_write_duration_buckets
                .iter()
                .map(|bucket| bucket.load(Ordering::Relaxed))
                .collect::<Vec<_>>(),
        )?
        .map_put(
            "directOutputWriteSingleStreamNs",
            stats
                .direct_output_write_single_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteSingleStreamThreadCpuNs",
            stats
                .direct_output_write_single_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFastMultiStreamNs",
            stats
                .direct_output_write_fast_multi_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteFastMultiStreamThreadCpuNs",
            stats
                .direct_output_write_fast_multi_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteReorderFallbackNs",
            stats
                .direct_output_write_reorder_fallback_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteReorderFallbackThreadCpuNs",
            stats
                .direct_output_write_reorder_fallback_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardChecks",
            stats.direct_mux_guard_checks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardAdjustments",
            stats.direct_mux_guard_adjustments.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardShiftTicks",
            stats.direct_mux_guard_shift_ticks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxGuardMaxShiftTicks",
            stats
                .direct_mux_guard_max_shift_ticks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteNs",
            stats.direct_file_write_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteCalls",
            stats.direct_file_write_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileWriteBytes",
            stats.direct_file_write_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileSeekNs",
            stats.direct_file_seek_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileSeekCalls",
            stats.direct_file_seek_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileFlushNs",
            stats.direct_file_flush_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileFlushCalls",
            stats.direct_file_flush_calls.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileOpenNs",
            stats.direct_file_open_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileCloseNs",
            stats.direct_file_close_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directFileAvioBufferSize",
            stats.direct_file_avio_buffer_size.load(Ordering::Relaxed),
        )?
        .map_put("directIoGatewayEnabled", true)?
        .map_put(
            "directIoGatewayPermits",
            stats.direct_io_gateway_permits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWaits",
            stats.direct_io_gateway_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWaitNs",
            stats.direct_io_gateway_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWritePermits",
            stats
                .direct_io_gateway_write_permits
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteWaits",
            stats.direct_io_gateway_write_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteWaitNs",
            stats
                .direct_io_gateway_write_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayWriteTimeouts",
            stats
                .direct_io_gateway_write_timeouts
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directArchiveDroppedSegments",
            stats
                .direct_archive_dropped_segments
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directArchiveDroppedBytes",
            stats.direct_archive_dropped_bytes.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackKicks",
            stats.direct_writeback_kicks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackWaits",
            stats.direct_writeback_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directWritebackWaitNs",
            stats.direct_writeback_wait_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitPermits",
            stats
                .direct_io_gateway_commit_permits
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitWaits",
            stats.direct_io_gateway_commit_waits.load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayCommitWaitNs",
            stats
                .direct_io_gateway_commit_wait_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayGlobalQueuedBytesMax",
            stats
                .direct_io_gateway_global_queued_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayVolumeQueuedBytesMax",
            stats
                .direct_io_gateway_volume_queued_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayGlobalInflightBytesMax",
            stats
                .direct_io_gateway_global_inflight_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directIoGatewayVolumeInflightBytesMax",
            stats
                .direct_io_gateway_volume_inflight_bytes_max
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directOutputWriteCpuProfileEnabled",
            DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxSingleStreamNs",
            stats.direct_mux_single_stream_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxSingleStreamThreadCpuNs",
            stats
                .direct_mux_single_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxFastMultiStreamNs",
            stats
                .direct_mux_fast_multi_stream_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxFastMultiStreamThreadCpuNs",
            stats
                .direct_mux_fast_multi_stream_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxReorderFallbackNs",
            stats.direct_mux_reorder_fallback_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxReorderFallbackThreadCpuNs",
            stats
                .direct_mux_reorder_fallback_thread_cpu_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMuxMode",
            DirectArchiveMuxMode::from_usize(stats.direct_mux_mode.load(Ordering::Relaxed))
                .as_str(),
        )?
        .map_put(
            "directMp4FragmentMode",
            direct_archive_mp4_fragment_mode().as_str(),
        )?
        .map_put(
            "directReorderFallbacks",
            stats.direct_reorder_fallbacks.load(Ordering::Relaxed),
        )?
        .map_put(
            "directReorderFallbackMaxGapUs",
            stats
                .direct_reorder_fallback_max_gap_us
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directWriteTrailerNs",
            stats.direct_write_trailer_ns.load(Ordering::Relaxed),
        )?
        .map_put("directVideoTimelineRepairMode", {
            let (mode, _source) = direct_archive_effective_video_timeline_repair_mode(
                stats.direct_video_timeline_repair_mode_override,
            );
            mode.as_str()
        })?
        .map_put("directVideoTimelineRepairModeSource", {
            let (_mode, source) = direct_archive_effective_video_timeline_repair_mode(
                stats.direct_video_timeline_repair_mode_override,
            );
            source
        })?
        .map_put(
            "directMp4PatchNs",
            stats.direct_mp4_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directTfdtPatchNs",
            stats.direct_tfdt_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelinePatchNs",
            stats.direct_video_timeline_patch_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "directContinuousTimelinePatchNs",
            stats
                .direct_continuous_timeline_patch_ns
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCapturePatches",
            stats
                .direct_mp4_metadata_capture_patches
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCaptureFallbacks",
            stats
                .direct_mp4_metadata_capture_fallbacks
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directMp4MetadataCapturePatchBytes",
            stats
                .direct_mp4_metadata_capture_patch_bytes
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairRuns",
            stats
                .direct_video_timeline_repair_runs
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairSkipped",
            stats
                .direct_video_timeline_repair_skipped
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directVideoTimelineRepairSignals",
            stats
                .direct_video_timeline_repair_signals
                .load(Ordering::Relaxed),
        )?
        .map_put(
            "directRenameNs",
            stats.direct_rename_ns.load(Ordering::Relaxed),
        )?
        .map_put("finishNs", stats.finish_ns.load(Ordering::Relaxed))?
        .map_put(
            "lastPacketUnixMs",
            stats.last_packet_unix_ms.load(Ordering::Relaxed),
        )?
        .map_put("metadata", metadata_term(env, metadata.as_ref())?)
}

#[rustler::nif]
fn nif_resolve_archive_target(
    request_id: u64,
    ok: bool,
    volume_id: String,
    tmp_path: String,
    segment_path: String,
    relative: String,
    hour_key: String,
    preview_target_json: String,
    reason: String,
) -> Atom {
    let sender = ARCHIVE_TARGET_REQUESTS
        .lock()
        .ok()
        .and_then(|mut requests| requests.remove(&request_id));

    if let Some(sender) = sender {
        let preview_target = if ok {
            match archive_preview_target_from_json(&preview_target_json) {
                Ok(preview_target) => preview_target,
                Err(_reason) => None,
            }
        } else {
            None
        };

        let result = if ok {
            Ok(ArchiveTarget {
                volume_id,
                volume_root: String::new(),
                writer_id: String::new(),
                tmp_path,
                segment_path,
                relative,
                hour_key,
                hidx_path: None,
                cidx_path: None,
                memory_avio: false,
                preview_target,
                jpeg_preview_target: None,
            })
        } else {
            Err(reason)
        };

        let _ = sender.send(result);
    }

    atoms::ok()
}

fn archive_target_plan_from_json(raw: &str) -> Result<Option<ArchiveTargetPlan>, String> {
    let raw = raw.trim();

    if raw.is_empty() {
        return Ok(None);
    }

    let value: serde_json::Value =
        serde_json::from_str(raw).map_err(|e| format!("json_decode_failed:{e}"))?;

    let mode = match value.get("mode").and_then(|mode| mode.as_str()) {
        Some("single") => ArchiveTargetPlanMode::Single,
        Some("round_robin") => ArchiveTargetPlanMode::RoundRobin,
        Some(other) => return Err(format!("unsupported_mode:{other}")),
        None => return Err("missing_mode".to_string()),
    };
    let volumes_value = value
        .get("volumes")
        .and_then(|volumes| volumes.as_array())
        .ok_or_else(|| "missing_volumes".to_string())?;

    let mut volumes = Vec::with_capacity(volumes_value.len());

    for volume_value in volumes_value {
        let id = volume_value
            .get("id")
            .and_then(|id| id.as_str())
            .map(str::trim)
            .filter(|id| !id.is_empty())
            .ok_or_else(|| "volume_missing_id".to_string())?;
        let root = volume_value
            .get("root")
            .and_then(|root| root.as_str())
            .map(str::trim)
            .filter(|root| !root.is_empty())
            .ok_or_else(|| format!("volume_missing_root:{id}"))?;
        let hour_index_writer_id = volume_value
            .get("hourIndexWriterId")
            .and_then(|writer_id| writer_id.as_str())
            .map(str::trim)
            .filter(|writer_id| !writer_id.is_empty())
            .map(str::to_string);
        let memory_avio = volume_value
            .get("memoryAvio")
            .and_then(|enabled| enabled.as_bool())
            .unwrap_or(false);

        if id.contains('\0')
            || root.contains('\0')
            || hour_index_writer_id
                .as_ref()
                .map(|writer_id| writer_id.contains('\0') || writer_id.contains('/'))
                .unwrap_or(false)
        {
            return Err(format!("volume_invalid_nul:{id}"));
        }

        volumes.push(ArchiveTargetPlanVolume {
            id: id.to_string(),
            root: root.to_string(),
            hour_index_writer_id,
            memory_avio,
        });
    }

    if volumes.is_empty() {
        return Err("empty_volumes".to_string());
    }

    let initial_cursor = value
        .get("initialCursor")
        .and_then(|cursor| cursor.as_u64())
        .unwrap_or(0) as usize;
    let preview = archive_preview_target_plan_from_value(value.get("preview"))?;
    let jpeg_preview = archive_preview_target_plan_from_value(
        value
            .get("jpegPreview")
            .or_else(|| value.get("jpgPreview"))
            .or_else(|| value.get("jpeg_preview"))
            .or_else(|| value.get("jpg_preview")),
    )?;
    let live_buffer_segment_limit = value
        .get("liveBufferSegmentLimit")
        .or_else(|| value.get("live_buffer_segment_limit"))
        .and_then(|limit| limit.as_u64())
        .unwrap_or(0)
        .min(usize::MAX as u64) as usize;

    Ok(Some(ArchiveTargetPlan {
        mode,
        volumes,
        preview,
        jpeg_preview,
        live_buffer_segment_limit,
        cursor: Arc::new(AtomicUsize::new(initial_cursor)),
    }))
}

fn shared_archive_target_plan(plan: Option<ArchiveTargetPlan>) -> SharedArchiveTargetPlan {
    Arc::new(Mutex::new(plan))
}

fn archive_target_plan_snapshot(handle: &SharedArchiveTargetPlan) -> Option<ArchiveTargetPlan> {
    handle
        .lock()
        .map(|plan| plan.clone())
        .unwrap_or_else(|poisoned| poisoned.into_inner().clone())
}

fn archive_target_plan_enabled(handle: &SharedArchiveTargetPlan) -> bool {
    handle
        .lock()
        .map(|plan| plan.is_some())
        .unwrap_or_else(|poisoned| poisoned.into_inner().is_some())
}

fn archive_target_plan_live_buffer_segment_limit(handle: &SharedArchiveTargetPlan) -> usize {
    archive_target_plan_snapshot(handle)
        .map(|plan| plan.live_buffer_segment_limit)
        .unwrap_or(0)
}

fn archive_preview_target_plan_from_value(
    value: Option<&serde_json::Value>,
) -> Result<Option<ArchivePreviewTargetPlan>, String> {
    let Some(value) = value else {
        return Ok(None);
    };
    let Some(_object) = value.as_object() else {
        return Ok(None);
    };

    let mode = archive_json_string(value, &["mode"])
        .map(str::trim)
        .filter(|mode| !mode.is_empty())
        .ok_or_else(|| "preview_missing_mode".to_string())?;
    if !matches!(mode, "archive" | "disk_live_buffer" | "memory_live_buffer") {
        return Err(format!("preview_unsupported_mode:{mode}"));
    }

    let format = archive_json_string(value, &["format"])
        .map(str::trim)
        .filter(|format| !format.is_empty())
        .unwrap_or("mp4");
    let format = match format {
        "mp4" => "mp4",
        "jpg" | "jpeg" => "jpg",
        other => return Err(format!("preview_unsupported_format:{other}")),
    };

    let settings_hash = archive_json_string(value, &["settingsHash", "settings_hash"])
        .map(str::trim)
        .unwrap_or("");
    let duration = archive_json_f64(value, &["duration"], 0.0);
    let min_interval_ms = archive_json_u64(value, &["minIntervalMs", "min_interval_ms"], 0);
    let jpeg_width = archive_json_u64(value, &["jpegWidth", "jpeg_width"], 0).min(u32::MAX as u64);

    if mode.contains('\0') || format.contains('\0') || settings_hash.contains('\0') {
        return Err("preview_invalid_nul".to_string());
    }

    Ok(Some(ArchivePreviewTargetPlan {
        mode: mode.to_string(),
        format: format.to_string(),
        duration,
        settings_hash: settings_hash.to_string(),
        min_interval_ms,
        jpeg_width: jpeg_width as u32,
    }))
}

fn archive_preview_target_from_json(raw: &str) -> Result<Option<ArchivePreviewTarget>, String> {
    let raw = raw.trim();

    if raw.is_empty() {
        return Ok(None);
    }

    let value: serde_json::Value =
        serde_json::from_str(raw).map_err(|e| format!("preview_json_decode_failed:{e}"))?;
    let Some(_object) = value.as_object() else {
        return Ok(None);
    };

    let Some(plan) = archive_preview_target_plan_from_value(Some(&value))? else {
        return Ok(None);
    };

    let path = archive_json_string(&value, &["path"])
        .map(str::trim)
        .unwrap_or("");
    let tmp_path = archive_json_string(&value, &["tmpPath", "tmp_path"])
        .map(str::trim)
        .unwrap_or("");

    if path.contains('\0') || tmp_path.contains('\0') {
        return Err("preview_target_invalid_nul".to_string());
    }

    Ok(Some(ArchivePreviewTarget {
        mode: plan.mode,
        format: plan.format,
        path: path.to_string(),
        tmp_path: tmp_path.to_string(),
        duration: plan.duration,
        settings_hash: plan.settings_hash,
        min_interval_ms: plan.min_interval_ms,
        jpeg_width: plan.jpeg_width,
    }))
}

fn archive_json_string<'a>(value: &'a serde_json::Value, keys: &[&str]) -> Option<&'a str> {
    keys.iter()
        .find_map(|key| value.get(*key).and_then(|field| field.as_str()))
}

fn archive_json_f64(value: &serde_json::Value, keys: &[&str], default: f64) -> f64 {
    keys.iter()
        .find_map(|key| value.get(*key))
        .and_then(|field| {
            field
                .as_f64()
                .or_else(|| field.as_i64().map(|value| value as f64))
        })
        .filter(|value| value.is_finite())
        .unwrap_or(default)
}

fn archive_json_u64(value: &serde_json::Value, keys: &[&str], default: u64) -> u64 {
    keys.iter()
        .find_map(|key| value.get(*key))
        .and_then(|field| {
            field
                .as_u64()
                .or_else(|| field.as_i64().map(|value| value.max(0) as u64))
        })
        .unwrap_or(default)
}

fn select_archive_target(
    config: &IngestConfig,
    stats: &IngestStats,
    unix_ms: u64,
    timeout: Duration,
) -> Result<ArchiveTarget, String> {
    if let Some(plan) = archive_target_plan_snapshot(&config.archive_target_plan) {
        return archive_target_from_plan(config, stats, &plan, unix_ms);
    }

    request_archive_target(config, stats, unix_ms, timeout)
}

fn archive_target_from_plan(
    config: &IngestConfig,
    stats: &IngestStats,
    plan: &ArchiveTargetPlan,
    unix_ms: u64,
) -> Result<ArchiveTarget, String> {
    let request_index = stats
        .archive_target_local_requests
        .fetch_add(1, Ordering::Relaxed)
        + 1;
    let volume = archive_target_plan_volume(plan)?;
    let (hour_key, filename, relative) = archive_fmp4_target_parts(unix_ms)?;

    let mut hour_path = PathBuf::from(&volume.root);
    hour_path.push("segments");
    hour_path.push(&config.camera_name);

    for part in hour_key.split('/') {
        hour_path.push(part);
    }

    let mut segment_path = hour_path.clone();
    segment_path.push(&filename);

    let tmp_filename = format!(".{filename}.native-{request_index}.tmp");
    let writer_id = volume.hour_index_writer_id.clone().unwrap_or_default();
    let hidx_path = if config.output_mode.writes_native_hidx() {
        Some(archive_target_hidx_path(
            &hour_path,
            &volume.hour_index_writer_id,
        )?)
    } else {
        None
    };
    let cidx_path = if config.output_mode.writes_native_hidx() {
        Some(archive_target_cidx_path(
            &volume.root,
            &config.camera_name,
            &writer_id,
        )?)
    } else {
        None
    };
    let preview_target = archive_preview_target_from_plan(
        &hour_path,
        plan.preview.as_ref(),
        unix_ms,
        request_index,
    )?;
    let jpeg_preview_target = archive_preview_target_from_plan(
        &hour_path,
        plan.jpeg_preview.as_ref(),
        unix_ms,
        request_index,
    )?;
    let mut tmp_path = hour_path;
    tmp_path.push(tmp_filename);

    Ok(ArchiveTarget {
        volume_id: volume.id.clone(),
        volume_root: volume.root.clone(),
        writer_id,
        tmp_path: path_to_string(tmp_path)?,
        segment_path: path_to_string(segment_path)?,
        relative,
        hour_key,
        hidx_path: hidx_path.map(path_to_string).transpose()?,
        cidx_path: cidx_path.map(path_to_string).transpose()?,
        memory_avio: volume.memory_avio,
        preview_target,
        jpeg_preview_target,
    })
}

fn archive_preview_target_from_plan(
    hour_path: &Path,
    plan: Option<&ArchivePreviewTargetPlan>,
    unix_ms: u64,
    request_index: u64,
) -> Result<Option<ArchivePreviewTarget>, String> {
    let Some(plan) = plan else {
        return Ok(None);
    };

    if plan.mode == "memory_live_buffer" {
        return Ok(Some(ArchivePreviewTarget {
            mode: plan.mode.clone(),
            format: plan.format.clone(),
            path: String::new(),
            tmp_path: String::new(),
            duration: plan.duration,
            settings_hash: plan.settings_hash.clone(),
            min_interval_ms: plan.min_interval_ms,
            jpeg_width: plan.jpeg_width,
        }));
    }

    let filename = format!("{unix_ms}_preview.{}", plan.format);
    let mut preview_path = hour_path.to_path_buf();
    preview_path.push(".previews");
    preview_path.push(filename);

    let preview_path = path_to_string(preview_path)?;
    let tmp_path = format!("{preview_path}.native-preview-{request_index}.tmp");

    Ok(Some(ArchivePreviewTarget {
        mode: plan.mode.clone(),
        format: plan.format.clone(),
        path: preview_path,
        tmp_path,
        duration: plan.duration,
        settings_hash: plan.settings_hash.clone(),
        min_interval_ms: plan.min_interval_ms,
        jpeg_width: plan.jpeg_width,
    }))
}

fn maybe_generate_archive_preview(
    config: &IngestConfig,
    target: &ArchiveTarget,
    unix_ms: u64,
    source_segment_path: &str,
    memory_payload: Option<&[u8]>,
) -> Option<ArchivePreviewGenerated> {
    match generate_archive_preview(config, target, unix_ms, source_segment_path, memory_payload) {
        Ok(generated) => generated,
        Err(_reason) => None,
    }
}

fn generate_archive_preview(
    config: &IngestConfig,
    target: &ArchiveTarget,
    unix_ms: u64,
    source_segment_path: &str,
    memory_payload: Option<&[u8]>,
) -> Result<Option<ArchivePreviewGenerated>, String> {
    let Some(preview) = target.preview_target.as_ref() else {
        return Ok(None);
    };

    if preview.format != "mp4" {
        return Ok(None);
    }

    if !archive_preview_commit_due(&config.camera_name, preview, unix_ms) {
        return Ok(None);
    }

    if preview.mode == "memory_live_buffer" {
        return generate_archive_memory_preview(preview, source_segment_path, memory_payload);
    }

    if preview.path.is_empty() {
        return Ok(None);
    }

    generate_archive_file_preview(config, target, preview, unix_ms, source_segment_path)
}

fn generate_archive_memory_preview(
    preview: &ArchivePreviewTarget,
    source_segment_path: &str,
    memory_payload: Option<&[u8]>,
) -> Result<Option<ArchivePreviewGenerated>, String> {
    let Some(memory_payload) = memory_payload else {
        return Ok(None);
    };

    license_guard::require_any(&["mp4_export", "archive"]).map_err(|error| {
        format!(
            "preview_mp4_license_failed:{}",
            license_guard::error_string(error)
        )
    })?;
    let timestamp_plan = license_guard::mp4_export_timestamp_plan(source_segment_path)
        .map_err(|error| {
            format!(
                "preview_mp4_timestamp_plan_failed:{}",
                license_guard::error_string(error)
            )
        })?
        .unwrap_or_default();

    let payload = export_mp4_preview_from_memory_payload(
        source_segment_path,
        memory_payload.to_vec(),
        &timestamp_plan,
        preview_max_duration(preview),
    )?;

    Ok(Some(ArchivePreviewGenerated {
        target: preview.clone(),
        fact: None,
        payload: Some(payload),
    }))
}

fn generate_archive_file_preview(
    config: &IngestConfig,
    target: &ArchiveTarget,
    preview: &ArchivePreviewTarget,
    unix_ms: u64,
    source_segment_path: &str,
) -> Result<Option<ArchivePreviewGenerated>, String> {
    let _preview_write_permit =
        preview_archive_write_gateway_permit(&target.volume_id, source_segment_path);
    let tmp_path = if preview.tmp_path.is_empty() {
        preview_tmp_path(&preview.path)
    } else {
        preview.tmp_path.clone()
    };

    if let Some(parent) = Path::new(&tmp_path).parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| format!("preview_parent_mkdir_failed:{e}"))?;
        }
    }

    license_guard::require_any(&["mp4_export", "archive"]).map_err(|error| {
        format!(
            "preview_mp4_license_failed:{}",
            license_guard::error_string(error)
        )
    })?;
    let timestamp_plan = license_guard::mp4_export_timestamp_plan(source_segment_path)
        .map_err(|error| {
            format!(
                "preview_mp4_timestamp_plan_failed:{}",
                license_guard::error_string(error)
            )
        })?
        .unwrap_or_default();

    if let Err(reason) = export_mp4(
        source_segment_path,
        &tmp_path,
        &timestamp_plan,
        preview_max_duration(preview),
        true,
        false,
        None,
    ) {
        let _ = fs::remove_file(&tmp_path);
        return Err(format!("preview_generate_failed:mp4:{reason}"));
    }

    if let Some(parent) = Path::new(&preview.path).parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| format!("preview_parent_mkdir_failed:{e}"))?;
        }
    }

    fs::rename(&tmp_path, &preview.path).map_err(|error| {
        let _ = fs::remove_file(&tmp_path);
        format!("preview_rename_failed:mp4:{error}")
    })?;
    if preview.mode == "disk_live_buffer" {
        remove_replaced_disk_live_buffer_preview(
            &config.camera_name,
            &target.volume_root,
            &preview.format,
            &preview.path,
        );
    }

    let metadata =
        fs::metadata(&preview.path).map_err(|e| format!("preview_stat_failed:mp4:{e}"))?;
    native_disk_flow_record_preview_file(metadata.len());

    Ok(Some(ArchivePreviewGenerated {
        target: preview.clone(),
        fact: Some(PreviewGeneratedFact {
            volume_id: target.volume_id.clone(),
            volume_root: target.volume_root.clone(),
            writer_id: target.writer_id.clone(),
            camera: config.camera_name.clone(),
            hour_key: target.hour_key.clone(),
            preview_path: preview.path.clone(),
            unix_ms: unix_ms as i64,
            format: preview.format.clone(),
            source_segment_path: source_segment_path.to_string(),
            settings_hash: preview.settings_hash.clone(),
            size: metadata.len(),
            mtime: metadata_modified_unix_seconds(&metadata),
        }),
        payload: None,
    }))
}

fn preview_max_duration(preview: &ArchivePreviewTarget) -> Option<f64> {
    if preview.duration.is_finite() && preview.duration > 0.0 {
        Some(preview.duration)
    } else {
        None
    }
}

fn archive_preview_stable_phase_ms(
    camera_name: &str,
    preview: &ArchivePreviewTarget,
    min_interval_ms: i64,
) -> i64 {
    if min_interval_ms <= 1 {
        return 0;
    }

    let mut hasher = Sha256::new();
    hasher.update(camera_name.as_bytes());
    hasher.update(b"\0");
    hasher.update(preview.format.as_bytes());
    hasher.update(b"\0");
    hasher.update(preview.settings_hash.as_bytes());
    let digest = hasher.finalize();
    let value = u64::from_be_bytes(digest[0..8].try_into().unwrap_or([0; 8]));

    (value % min_interval_ms as u64) as i64
}

fn archive_preview_phase_window_ms(min_interval_ms: i64) -> i64 {
    if min_interval_ms <= 0 {
        return 0;
    }

    let window = min_interval_ms
        .saturating_div(NATIVE_PREVIEW_DUE_PHASE_WINDOW_DIVISOR)
        .clamp(
            NATIVE_PREVIEW_DUE_PHASE_WINDOW_MIN_MS,
            NATIVE_PREVIEW_DUE_PHASE_WINDOW_MAX_MS,
        );

    window.min(min_interval_ms)
}

fn archive_preview_phase_bucket(now_ms: i64, min_interval_ms: i64, phase_ms: i64) -> i64 {
    if min_interval_ms <= 0 {
        return 0;
    }

    let bucket = ((now_ms as i128) - (phase_ms as i128)).div_euclid(min_interval_ms as i128);
    bucket.clamp(i64::MIN as i128, i64::MAX as i128) as i64
}

fn archive_preview_phase_elapsed_ms(now_ms: i64, min_interval_ms: i64, phase_ms: i64) -> i64 {
    if min_interval_ms <= 0 {
        return 0;
    }

    ((now_ms as i128) - (phase_ms as i128)).rem_euclid(min_interval_ms as i128) as i64
}

fn archive_preview_commit_due(
    camera_name: &str,
    preview: &ArchivePreviewTarget,
    unix_ms: u64,
) -> bool {
    let latest_key = (unix_ms / 60_000).min(i64::MAX as u64) as i64;
    let now_ms = unix_now_milliseconds();
    let min_interval_ms = i64::try_from(preview.min_interval_ms).unwrap_or(i64::MAX);
    let phase_ms = archive_preview_stable_phase_ms(camera_name, preview, min_interval_ms);
    let phase_bucket = archive_preview_phase_bucket(now_ms, min_interval_ms, phase_ms);
    let phase_allowed = if min_interval_ms > 0 {
        archive_preview_phase_elapsed_ms(now_ms, min_interval_ms, phase_ms)
            < archive_preview_phase_window_ms(min_interval_ms)
    } else {
        true
    };
    let key = format!(
        "{}\0{}\0{}",
        camera_name, preview.format, preview.settings_hash
    );
    let mut attempts = PREVIEW_COMMIT_ATTEMPTS.lock().unwrap();

    let due = match attempts.get(&key) {
        Some(attempt) if attempt.latest_key == latest_key => false,
        Some(attempt) if min_interval_ms > 0 && attempt.phase_bucket == phase_bucket => false,
        Some(_attempt) if min_interval_ms > 0 => phase_allowed,
        _other if min_interval_ms > 0 => phase_allowed,
        _other => true,
    };

    if due {
        attempts.insert(
            key,
            PreviewCommitAttempt {
                latest_key,
                phase_bucket,
            },
        );
    }

    due
}

fn archive_target_hidx_path(
    hour_path: &std::path::Path,
    hour_index_writer_id: &Option<String>,
) -> Result<PathBuf, String> {
    let filename = match hour_index_writer_id.as_deref() {
        Some(writer_id) if !writer_id.is_empty() => format!(".hour_index.{writer_id}.hidx"),
        _ => ".hour_index.hidx".to_string(),
    };

    if filename.contains('/') || filename.contains('\0') {
        return Err("archive_target_invalid_hidx_filename".to_string());
    }

    Ok(hour_path.join(filename))
}

fn archive_target_cidx_path(
    volume_root: &str,
    camera_name: &str,
    writer_id: &str,
) -> Result<PathBuf, String> {
    let filename = if writer_id.is_empty() {
        ".camera_index.cidx".to_string()
    } else {
        format!(".camera_index.{writer_id}.cidx")
    };

    if filename.contains('/') || filename.contains('\0') || camera_name.contains('\0') {
        return Err("archive_target_invalid_cidx_filename".to_string());
    }

    let mut path = PathBuf::from(volume_root);
    path.push("segments");
    path.push(camera_name);
    path.push(filename);

    Ok(path)
}

fn archive_target_plan_volume(
    plan: &ArchiveTargetPlan,
) -> Result<&ArchiveTargetPlanVolume, String> {
    let count = plan.volumes.len();

    if count == 0 {
        return Err("archive_target_plan_empty".to_string());
    }

    let index = match plan.mode {
        ArchiveTargetPlanMode::Single => 0,
        ArchiveTargetPlanMode::RoundRobin => plan.cursor.fetch_add(1, Ordering::Relaxed) % count,
    };

    plan.volumes
        .get(index)
        .ok_or_else(|| "archive_target_plan_index_out_of_range".to_string())
}

fn archive_fmp4_target_parts(unix_ms: u64) -> Result<(String, String, String), String> {
    let seconds = (unix_ms / 1_000) as i64;
    let datetime = time::OffsetDateTime::from_unix_timestamp(seconds)
        .map_err(|e| format!("archive_target_bad_unix:{e}"))?;
    let month: u8 = datetime.month().into();
    let hour_key = format!(
        "{:04}/{:02}/{:02}/{:02}",
        datetime.year(),
        month,
        datetime.day(),
        datetime.hour()
    );
    let filename = format!("{unix_ms}.fmp4");
    let relative = format!("{hour_key}/{filename}");

    Ok((hour_key, filename, relative))
}

fn path_to_string(path: PathBuf) -> Result<String, String> {
    path.into_os_string()
        .into_string()
        .map_err(|_| "archive_target_non_utf8_path".to_string())
}

fn request_archive_target(
    config: &IngestConfig,
    stats: &IngestStats,
    unix_ms: u64,
    timeout: Duration,
) -> Result<ArchiveTarget, String> {
    let wait_start = Instant::now();
    stats
        .archive_target_requests
        .fetch_add(1, Ordering::Relaxed);

    let Some(pid) = config.target_request_pid else {
        record_archive_target_wait(stats, wait_start);
        return Err("archive_target_request_pid_not_configured".to_string());
    };

    let request_id = ARCHIVE_TARGET_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let (sender, receiver) = mpsc::sync_channel(1);

    {
        let mut requests = match ARCHIVE_TARGET_REQUESTS.lock() {
            Ok(requests) => requests,
            Err(_) => {
                record_archive_target_wait(stats, wait_start);
                return Err("archive_target_request_lock_poisoned".to_string());
            }
        };
        requests.insert(request_id, sender);
    }

    let send_result = {
        let mut env = OwnedEnv::new();
        let camera_name = config.camera_name.clone();
        let output_mode = config.output_mode.as_str().to_string();

        env.send_and_clear(&pid, |env| {
            (
                atoms::sesame_dvr_archive_target_request(),
                request_id,
                camera_name,
                unix_ms,
                output_mode,
            )
                .encode(env)
        })
    };

    if send_result.is_err() {
        remove_archive_target_request(request_id);
        record_archive_target_wait(stats, wait_start);
        return Err("archive_target_request_send_failed".to_string());
    }

    match receiver.recv_timeout(timeout) {
        Ok(result) => {
            record_archive_target_wait(stats, wait_start);
            result
        }
        Err(mpsc::RecvTimeoutError::Timeout) => {
            remove_archive_target_request(request_id);
            stats
                .archive_target_timeouts
                .fetch_add(1, Ordering::Relaxed);
            record_archive_target_wait(stats, wait_start);
            Err("archive_target_request_timeout".to_string())
        }
        Err(mpsc::RecvTimeoutError::Disconnected) => {
            remove_archive_target_request(request_id);
            record_archive_target_wait(stats, wait_start);
            Err("archive_target_request_disconnected".to_string())
        }
    }
}

fn record_archive_target_wait(stats: &IngestStats, start: Instant) {
    let elapsed_ns = duration_to_ns(start.elapsed());
    stats
        .archive_target_wait_ns
        .fetch_add(elapsed_ns, Ordering::Relaxed);
    update_atomic_max(&stats.archive_target_max_wait_ns, elapsed_ns);
}

fn ensure_archive_target_parent(
    shared: &SharedState,
    volume_id: &str,
    path: &str,
) -> Result<(), String> {
    let Some(parent) = std::path::Path::new(path).parent() else {
        return Ok(());
    };

    let parent_key = parent.to_string_lossy().into_owned();

    if shared
        .archive_parent_dir
        .lock()
        .map(|cached| cached.as_deref() == Some(parent_key.as_str()))
        .unwrap_or(false)
    {
        return Ok(());
    }

    let mkdir_start = Instant::now();
    // Cache miss = a NEW hour dir: at hour rollover every camera x volume pair mkdirs at
    // once, so the burst is arbitrated like any other write to the volume.
    let _io_permit = NATIVE_IO_GATEWAY.acquire(
        NativeIoGatewayClass::ArchiveWrite,
        volume_id,
        1,
        ptr::null(),
    );
    let mkdir_result =
        fs::create_dir_all(parent).map_err(|e| format!("archive_target_mkdir_failed:{e}"));
    add_elapsed_ns(&shared.stats.archive_target_mkdir_ns, mkdir_start);
    mkdir_result?;

    if let Ok(mut cached) = shared.archive_parent_dir.lock() {
        *cached = Some(parent_key);
    }

    Ok(())
}

fn remove_archive_target_request(request_id: u64) {
    if let Ok(mut requests) = ARCHIVE_TARGET_REQUESTS.lock() {
        requests.remove(&request_id);
    }
}

fn notify_archive_segment_committed(
    config: &IngestConfig,
    target: &ArchiveTarget,
    unix_ms: u64,
    duration: f64,
    mp4_info: Option<&DirectArchiveMp4Info>,
    preview_generated: Option<&ArchivePreviewGenerated>,
    memory_payload: Option<Vec<u8>>,
) {
    let Some(pid) = config.commit_event_pid else {
        return;
    };

    let mut env = OwnedEnv::new();
    let camera_name = config.camera_name.clone();
    let volume_id = target.volume_id.clone();
    let segment_path = target.segment_path.clone();
    let relative = target.relative.clone();
    let hour_key = target.hour_key.clone();
    let mp4_info = mp4_info.cloned();
    let preview_target = target.preview_target.clone();
    let preview_generated = preview_generated.map(|generated| ArchivePreviewGenerated {
        target: generated.target.clone(),
        fact: generated.fact.clone(),
        payload: generated.payload.clone(),
    });
    let memory_payload_ref = memory_payload
        .filter(|payload| !payload.is_empty())
        .and_then(live_buffer_payload_store_put);

    let _ = env.send_and_clear(&pid, |env| {
        let metadata = direct_archive_metadata_term(
            env,
            mp4_info.as_ref(),
            preview_target.as_ref(),
            preview_generated.as_ref(),
            memory_payload_ref.as_ref(),
        )
        .unwrap_or_else(|_| Term::map_new(env));

        tuple::make_tuple(
            env,
            &[
                atoms::sesame_dvr_archive_segment_committed().encode(env),
                camera_name.encode(env),
                volume_id.encode(env),
                segment_path.encode(env),
                relative.encode(env),
                hour_key.encode(env),
                unix_ms.encode(env),
                duration.encode(env),
                metadata,
            ],
        )
    });
}

fn segment_commit_archive_target(
    config: &IngestConfig,
    target: &ArchiveTarget,
    unix_ms: u64,
    duration: f64,
    mp4_info: Option<&DirectArchiveMp4Info>,
    preview_generated: Option<&ArchivePreviewGenerated>,
    memory_payload: Option<Vec<u8>>,
) -> bool {
    if !native_segment_commit_supported(config, target) {
        return false;
    }

    let duration_ms = if duration.is_finite() && duration > 0.0 {
        (duration * 1000.0).round().max(0.0) as i64
    } else {
        0
    };
    let bytes = mp4_info
        .map(|info| info.file_len)
        .or_else(|| {
            fs::metadata(&target.segment_path)
                .ok()
                .map(|metadata| metadata.len())
        })
        .unwrap_or(0);
    let (init_offset, init_length, segment_offset, segment_length) =
        actual_segment_byteranges(mp4_info);

    let commit_result = match segment_commit_to_actual(
        target.volume_id.clone(),
        config.camera_name.clone(),
        target.hour_key.clone(),
        target.volume_root.clone(),
        target.writer_id.clone(),
        target.cidx_path.clone().unwrap_or_default(),
        target.hidx_path.as_ref().cloned().unwrap_or_default(),
        target.segment_path.clone(),
        unix_ms as i64,
        duration_ms,
        bytes,
        duration_ms > 0,
        false,
        "archive_fmp4".to_string(),
        init_offset,
        init_length,
        segment_offset,
        segment_length,
        mp4_info
            .and_then(|info| info.base_decode_time)
            .map(|value| value as i64)
            .unwrap_or(-1),
        mp4_info.map(|info| info.fragment_count as u64).unwrap_or(0),
        mp4_info
            .and_then(|info| info.init_signature.clone())
            .unwrap_or_default(),
        if live_buffer_volume_id(&target.volume_id) {
            "live_buffer".to_string()
        } else {
            "ingest".to_string()
        },
        0,
        None,
        NATIVE_ACTUAL_HEAD_TTL_MS,
        NATIVE_ACTUAL_CIDX_TTL_MS,
        0,
        -1,
        -1,
        0,
        Vec::new(),
        !live_buffer_volume_id(&target.volume_id),
        String::new(),
        0,
        archive_target_plan_live_buffer_segment_limit(&config.archive_target_plan),
        memory_payload,
    ) {
        Ok(result) => result,
        Err(_reason) => return false,
    };

    if !live_buffer_volume_id(&target.volume_id) {
        native_disk_flow_record_archive_segment(
            &config.camera_name,
            &target.volume_id,
            &target.segment_path,
            bytes,
            unix_ms as i64,
        );
    } else {
        let limit = archive_target_plan_live_buffer_segment_limit(&config.archive_target_plan);
        if limit > 0 {
            native_live_buffer_segment_ring_insert(&commit_result, limit);
        }
    }
    delete_stale_disk_live_buffer_segments(commit_result.live_buffer_delete_tasks);

    commit_archive_preview_to_pidx(preview_generated);
    enqueue_archive_jpeg_preview_intent(config, target, unix_ms, &target.segment_path);
    true
}

fn native_live_buffer_segment_ring_insert(commit: &SegmentCommitActualResult, limit: usize) {
    if limit == 0 || commit.payload_ref.is_empty() || !live_buffer_volume_id(&commit.volume_id) {
        return;
    }

    let slot = NativeLiveBufferSegmentSlot {
        volume_id: commit.volume_id.clone(),
        camera: commit.camera.clone(),
        hour_key: commit.hour_key.clone(),
        segment_id: commit.segment_id.clone(),
        payload_ref: commit.payload_ref.clone(),
    };
    let stale_slots = {
        let key = NativeLiveBufferRingKey {
            volume_id: commit.volume_id.clone(),
            camera: commit.camera.clone(),
        };
        let mut rings = match NATIVE_LIVE_BUFFER_SEGMENT_RINGS.lock() {
            Ok(rings) => rings,
            Err(poisoned) => poisoned.into_inner(),
        };
        let ring = rings.entry(key).or_default();
        ring.push_back(slot);

        let mut stale_slots = Vec::new();
        while ring.len() > limit {
            if let Some(stale) = ring.pop_front() {
                stale_slots.push(stale);
            } else {
                break;
            }
        }
        stale_slots
    };

    for stale in stale_slots {
        actual_index_state::mark_live_buffer_segment_deleted(
            stale.volume_id,
            stale.camera,
            stale.hour_key,
            stale.segment_id,
        );
        let _ = live_buffer_payload_store_release(&stale.payload_ref);
    }
}

fn delete_stale_disk_live_buffer_segments(tasks: Vec<actual_index_state::LiveBufferDeleteTask>) {
    for task in tasks {
        let _ = actual_index_state::mark_delete_active(task.delete_task_id.clone());
        // Every unlink goes through the gateway: these run on the ingest thread right
        // after a live-buffer commit and used to hit the volume invisibly.
        let _io_permit = NATIVE_IO_GATEWAY.acquire(
            NativeIoGatewayClass::DeleteFile,
            &task.volume_id,
            1,
            ptr::null(),
        );
        match fs::remove_file(&task.path) {
            Ok(()) => {
                let _ = actual_index_state::compact_live_buffer_disk_segment_delete_done(task);
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                let _ = actual_index_state::compact_live_buffer_disk_segment_delete_done(task);
            }
            Err(_error) => {
                let _ = actual_index_state::mark_delete_failed(task.delete_task_id);
            }
        }
    }
}

fn native_segment_commit_supported(config: &IngestConfig, target: &ArchiveTarget) -> bool {
    matches!(
        config.output_mode,
        IngestOutputMode::ArchiveFmp4Direct | IngestOutputMode::ArchiveFmp4LiveBuffer
    ) && archive_target_plan_enabled(&config.archive_target_plan)
        && !target.volume_id.is_empty()
        && !target.volume_root.is_empty()
        && !target.segment_path.is_empty()
}

#[allow(clippy::too_many_arguments)]
fn segment_commit_to_actual(
    volume_id: String,
    camera: String,
    hour_key: String,
    volume_root: String,
    writer_id: String,
    cidx_path: String,
    hidx_path: String,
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
    materialized_hidx_generation: u64,
    materialized_hidx_header: Option<actual_index_state::HidxHeader>,
    hidx_actual_ttl_ms: i64,
    cidx_actual_ttl_ms: i64,
    materialized_summary_count: u64,
    materialized_summary_from_unix_ms: i64,
    materialized_summary_to_unix_ms: i64,
    materialized_summary_bytes: u64,
    materialized_summary_ranges: Vec<(i64, i64)>,
    durable_indexed: bool,
    payload_ref: String,
    payload_bytes: u64,
    live_buffer_segment_limit: usize,
    memory_payload: Option<Vec<u8>>,
) -> Result<SegmentCommitActualResult, String> {
    if volume_id.is_empty() || camera.is_empty() || hour_key.is_empty() || path.is_empty() {
        return Err("segment_commit_missing_required_field".to_string());
    }

    let segment_id = Path::new(&path)
        .file_name()
        .and_then(|filename| filename.to_str())
        .map(str::to_string)
        .ok_or_else(|| "segment_commit_missing_segment_id".to_string())?;
    let hour_path = Path::new(&path)
        .parent()
        .and_then(|path| path.to_str())
        .map(str::to_string)
        .ok_or_else(|| "segment_commit_missing_hour_path".to_string())?;

    let mut final_payload_ref = payload_ref;
    let mut final_payload_bytes = payload_bytes;
    let mut final_bytes = bytes;

    if final_payload_ref.is_empty() {
        if let Some(payload) = memory_payload.filter(|payload| !payload.is_empty()) {
            final_bytes = final_bytes.max(payload.len() as u64);
            if live_buffer_volume_id(&volume_id) {
                let handle = live_buffer_payload_store_put(payload)
                    .ok_or_else(|| "segment_commit_payload_rejected".to_string())?;
                final_payload_ref = handle.id;
                final_payload_bytes = handle.bytes as u64;
            }
        }
    }

    if volume_id == LIVE_BUFFER_MEMORY_VOLUME_ID && final_payload_ref.is_empty() {
        return Err("segment_commit_memory_payload_missing".to_string());
    }

    if final_bytes == 0 {
        // Rare fallback stat (callers normally pass the size). ArchiveCommit keeps the
        // commit path exempt from lower-class queues while still visible in the ledger.
        let _io_permit = native_io_gateway_bounded_acquire(
            NativeIoGatewayClass::ArchiveCommit,
            &volume_id,
            1,
            ptr::null(),
        );
        final_bytes = fs::metadata(&path)
            .ok()
            .map(|metadata| metadata.len())
            .unwrap_or(0);
    }

    let actual_durable_indexed = durable_indexed && !live_buffer_volume_id(&volume_id);

    actual_index_state::segment_committed(
        volume_id.clone(),
        camera.clone(),
        hour_key.clone(),
        volume_root,
        writer_id,
        cidx_path,
        hour_path,
        hidx_path,
        segment_id.clone(),
        path,
        unix_ms,
        duration_ms,
        final_bytes,
        duration_exact,
        duration_from_wall_clock,
        layout,
        init_byterange_offset,
        init_byterange_length,
        segment_byterange_offset,
        segment_byterange_length,
        base_decode_time,
        fragment_count,
        init_signature,
        loaded_from,
        materialized_hidx_generation,
        materialized_hidx_header,
        hidx_actual_ttl_ms,
        cidx_actual_ttl_ms,
        materialized_summary_count,
        materialized_summary_from_unix_ms,
        materialized_summary_to_unix_ms,
        materialized_summary_bytes,
        materialized_summary_ranges,
        actual_durable_indexed,
        final_payload_ref.clone(),
        final_payload_bytes,
    );
    let live_buffer_delete_tasks =
        if live_buffer_disk_volume_id(&volume_id) && !actual_durable_indexed {
            actual_index_state::queue_stale_live_buffer_disk_deletes(
                volume_id.clone(),
                camera.clone(),
                live_buffer_segment_limit,
            )
        } else {
            Vec::new()
        };

    Ok(SegmentCommitActualResult {
        volume_id,
        camera,
        hour_key,
        segment_id,
        payload_ref: final_payload_ref,
        live_buffer_delete_tasks,
    })
}

fn actual_segment_byteranges(mp4_info: Option<&DirectArchiveMp4Info>) -> (i64, i64, i64, i64) {
    if let Some(info) = mp4_info {
        if let Some(moov_end) = info.moov_end.filter(|moov_end| *moov_end < info.file_len) {
            return (
                0,
                moov_end as i64,
                moov_end as i64,
                info.file_len.saturating_sub(moov_end) as i64,
            );
        }
    }

    (-1, -1, -1, -1)
}

fn commit_archive_preview_to_pidx(preview_generated: Option<&ArchivePreviewGenerated>) {
    let Some(generated) = preview_generated else {
        return;
    };
    let Some(fact) = generated.fact.as_ref() else {
        return;
    };
    if fact.volume_id.is_empty()
        || fact.volume_root.is_empty()
        || fact.camera.is_empty()
        || fact.hour_key.is_empty()
        || fact.preview_path.is_empty()
        || fact.unix_ms < 0
    {
        return;
    }

    let mode = if generated.target.mode == "disk_live_buffer" {
        pidx_actual::PreviewUpsertMode::ReplaceLatest
    } else {
        pidx_actual::PreviewUpsertMode::Append
    };

    let _ = commit_preview_fact_to_pidx(fact, mode);
    maybe_trigger_native_pidx_materializer();
}

fn enqueue_archive_jpeg_preview_intent(
    config: &IngestConfig,
    target: &ArchiveTarget,
    unix_ms: u64,
    source_segment_path: &str,
) {
    let Some(preview) = target.jpeg_preview_target.as_ref() else {
        return;
    };

    if preview.format != "jpg"
        || preview.mode == "memory_live_buffer"
        || preview.path.is_empty()
        || !archive_preview_commit_due(&config.camera_name, preview, unix_ms)
    {
        return;
    }

    let Some(preview_dir) = Path::new(&preview.path)
        .parent()
        .and_then(|path| path.to_str())
        .map(str::to_string)
    else {
        return;
    };

    let overwrite = preview.mode == "disk_live_buffer";
    preview_intent_enqueue_owned(PreviewNativeIntent {
        camera: config.camera_name.clone(),
        volume_id: target.volume_id.clone(),
        volume_root: target.volume_root.clone(),
        writer_id: target.writer_id.clone(),
        segment_path: source_segment_path.to_string(),
        hour_key: target.hour_key.clone(),
        preview_dir,
        hour_pidx_path: String::new(),
        camera_pidx_path: String::new(),
        jpg_path: preview.path.clone(),
        mp4_path: String::new(),
        jpg_settings_hash: preview.settings_hash.clone(),
        mp4_settings_hash: String::new(),
        unix_ms: unix_ms.min(i64::MAX as u64) as i64,
        preview_duration: preview.duration,
        jpeg_width: preview.jpeg_width,
        overwrite,
        queued_ms: unix_now_milliseconds(),
        attempts: 0,
    });
}

fn commit_preview_fact_to_pidx(
    fact: &PreviewGeneratedFact,
    mode: pidx_actual::PreviewUpsertMode,
) -> bool {
    if fact.volume_id.is_empty()
        || fact.volume_root.is_empty()
        || fact.camera.is_empty()
        || fact.hour_key.is_empty()
        || fact.preview_path.is_empty()
        || fact.unix_ms < 0
    {
        return false;
    }

    let env = OwnedEnv::new();
    env.run(|env| {
        let _ = pidx_actual::upsert_preview_with_mode(
            env,
            fact.volume_id.clone(),
            fact.volume_root.clone(),
            fact.writer_id.clone(),
            fact.camera.clone(),
            fact.hour_key.clone(),
            fact.preview_path.clone(),
            fact.unix_ms,
            fact.format.clone(),
            fact.unix_ms,
            fact.source_segment_path.clone(),
            fact.settings_hash.clone(),
            NATIVE_PIDX_ACTUAL_TTL_MS,
            NATIVE_PIDX_DISK_MIRROR_TTL_MS,
            mode,
        );
    });
    true
}

fn maybe_trigger_native_pidx_materializer() {
    let now = unix_now_milliseconds();
    let last = NATIVE_PIDX_MATERIALIZER_LAST_TRIGGER_MS.load(Ordering::Relaxed);
    if now.saturating_sub(last) < NATIVE_PIDX_MATERIALIZER_TRIGGER_MIN_INTERVAL_MS {
        return;
    }
    if NATIVE_PIDX_MATERIALIZER_LAST_TRIGGER_MS
        .compare_exchange(last, now, Ordering::Relaxed, Ordering::Relaxed)
        .is_err()
    {
        return;
    }
    if NATIVE_PIDX_MATERIALIZER_RUNNING
        .compare_exchange(false, true, Ordering::AcqRel, Ordering::Relaxed)
        .is_err()
    {
        return;
    }

    let spawn_result = thread::Builder::new()
        .name("sesame-pidx-materializer".to_string())
        .spawn(|| {
            let env = OwnedEnv::new();
            env.run(|env| loop {
                let result = pidx_actual::materialize_pending(
                    env,
                    NATIVE_PIDX_MATERIALIZER_LIMIT,
                    NATIVE_PIDX_ACTUAL_TTL_MS,
                    NATIVE_PIDX_DISK_MIRROR_TTL_MS,
                );

                if result.attempted == 0 || result.failed > 0 {
                    break;
                }
            });
            NATIVE_PIDX_MATERIALIZER_RUNNING.store(false, Ordering::Release);
        });

    if spawn_result.is_err() {
        NATIVE_PIDX_MATERIALIZER_RUNNING.store(false, Ordering::Release);
    }
}

fn direct_archive_metadata_term<'a>(
    env: Env<'a>,
    mp4_info: Option<&DirectArchiveMp4Info>,
    preview_target: Option<&ArchivePreviewTarget>,
    preview_generated: Option<&ArchivePreviewGenerated>,
    memory_payload_ref: Option<&LiveBufferPayloadHandle>,
) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env);

    if let Some(info) = mp4_info {
        term = term.map_put(atoms::size(), info.file_len)?;

        if let Some(moov_end) = info.moov_end.filter(|moov_end| *moov_end < info.file_len) {
            term = term
                .map_put(atoms::init_byterange(), byterange_term(env, 0, moov_end)?)?
                .map_put(
                    atoms::segment_byterange(),
                    byterange_term(env, moov_end, info.file_len.saturating_sub(moov_end))?,
                )?;
        }

        if let Some(signature) = &info.init_signature {
            term = term.map_put(atoms::init_signature(), signature.clone())?;
        }

        if let Some(base_decode_time) = info.base_decode_time {
            term = term.map_put(atoms::base_decode_time(), base_decode_time)?;
        }

        if info.fragment_count > 0 {
            term = term.map_put(atoms::fragment_count(), info.fragment_count)?;
        }
    }

    if let Some(target) = preview_target {
        term = term.map_put("previewTarget", archive_preview_target_term(env, target)?)?;
    }

    if let Some(generated) = preview_generated {
        term = term.map_put(
            "previewGenerated",
            archive_preview_generated_term(env, generated)?,
        )?;
    }

    if let Some(payload_ref) = memory_payload_ref {
        term = term
            .map_put(atoms::payload_ref(), payload_ref.id.clone())?
            .map_put(atoms::payload_bytes(), payload_ref.bytes as u64)?;
    }

    Ok(term)
}

fn archive_preview_target_term<'a>(
    env: Env<'a>,
    target: &ArchivePreviewTarget,
) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put("mode", target.mode.clone())?
        .map_put("format", target.format.clone())?
        .map_put("path", target.path.clone())?
        .map_put("tmpPath", target.tmp_path.clone())?
        .map_put("duration", target.duration)?
        .map_put("settingsHash", target.settings_hash.clone())?
        .map_put("minIntervalMs", target.min_interval_ms)?
        .map_put("jpegWidth", target.jpeg_width)
}

fn archive_preview_generated_term<'a>(
    env: Env<'a>,
    generated: &ArchivePreviewGenerated,
) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env).map_put(
        "target",
        archive_preview_target_term(env, &generated.target)?,
    )?;

    if let Some(fact) = &generated.fact {
        term = term
            .map_put("volumeId", fact.volume_id.clone())?
            .map_put("volumeRoot", fact.volume_root.clone())?
            .map_put("writerId", fact.writer_id.clone())?
            .map_put("camera", fact.camera.clone())?
            .map_put("hourKey", fact.hour_key.clone())?
            .map_put("previewPath", fact.preview_path.clone())?
            .map_put("unixMs", fact.unix_ms)?
            .map_put("format", fact.format.clone())?
            .map_put("sourceSegmentPath", fact.source_segment_path.clone())?
            .map_put("settingsHash", fact.settings_hash.clone())?
            .map_put("size", fact.size)?
            .map_put("mtime", fact.mtime)?;
    }

    if let Some(payload) = &generated.payload {
        term = term.map_put(
            "payload",
            binary_term(env, payload, "preview_payload_alloc_failed")?,
        )?;
    }

    Ok(term)
}

fn binary_term<'a>(env: Env<'a>, payload: &[u8], alloc_error: &'static str) -> NifResult<Term<'a>> {
    let mut binary =
        OwnedBinary::new(payload.len()).ok_or_else(|| Error::Term(Box::new(alloc_error)))?;
    binary.as_mut_slice().copy_from_slice(payload);
    Ok(binary.release(env).encode(env))
}

fn byterange_term<'a>(env: Env<'a>, offset: u64, length: u64) -> NifResult<Term<'a>> {
    Term::map_new(env)
        .map_put(atoms::offset(), offset)?
        .map_put(atoms::length(), length)
}

fn hidx_header_tuple_term<'a>(env: Env<'a>, header: &HidxHeader) -> NifResult<Term<'a>> {
    let mut coverage = OwnedBinary::new(header.coverage_bitmap.len())
        .ok_or_else(|| Error::Term(Box::new("hidx_coverage_alloc_failed")))?;
    coverage
        .as_mut_slice()
        .copy_from_slice(&header.coverage_bitmap);
    let terms = vec![
        header.slot.encode(env),
        header.generation.encode(env),
        header.committed_offset.encode(env),
        header.record_count.encode(env),
        header.live_count.encode(env),
        header.deleted_through_seq.encode(env),
        header.created_at_unix.encode(env),
        header.updated_at_unix.encode(env),
        hidx_optional_i64(header.from_unix_ms).encode(env),
        hidx_optional_i64(header.to_unix_ms).encode(env),
        hidx_optional_i64(header.latest_segment_unix_ms).encode(env),
        header.bytes_total.encode(env),
        header.flags.encode(env),
        header.layout.encode(env),
        coverage.release(env).encode(env),
    ];

    Ok(tuple::make_tuple(env, &terms))
}

fn hidx_intent_enqueue_owned(group: HidxIntentGroup) {
    let intent_count = group.intents.len() as u64;
    let mut queue = HIDX_INTENT_QUEUE.lock().unwrap();
    let new_group = !queue.groups.contains_key(&group.path);
    queue.enqueue_calls = queue.enqueue_calls.saturating_add(1);
    queue.enqueued_intents = queue.enqueued_intents.saturating_add(intent_count);
    if new_group {
        queue.enqueued_groups = queue.enqueued_groups.saturating_add(1);
    } else {
        queue.coalesced_groups = queue.coalesced_groups.saturating_add(1);
    }

    match queue.groups.get_mut(&group.path) {
        Some(existing) => {
            existing.queued_ms = cidx_min_positive_ms(existing.queued_ms, group.queued_ms);
            existing.intents.extend(group.intents);
        }
        None => {
            queue.groups.insert(group.path.clone(), group);
        }
    }
    drop(queue);

    hidx_intent_maybe_spawn_flusher();
}

fn hidx_intent_maybe_spawn_flusher() {
    if NATIVE_HIDX_INTENT_FLUSHER_RUNNING
        .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
        .is_err()
    {
        return;
    }

    if thread::Builder::new()
        .name("sesame-hidx-intent-flusher".to_string())
        .spawn(hidx_intent_flusher_loop)
        .is_err()
    {
        NATIVE_HIDX_INTENT_FLUSHER_RUNNING.store(false, Ordering::Release);
    }
}

fn hidx_intent_flusher_loop() {
    const MAX_GROUPS_PER_DRAIN: usize = 512;
    const MAX_WORKERS: usize = 8;
    const MAX_WORKERS_PER_VOLUME: usize = 1;

    loop {
        let groups = {
            let mut queue = HIDX_INTENT_QUEUE.lock().unwrap();
            queue.flush_calls = queue.flush_calls.saturating_add(1);
            queue.pop_oldest(MAX_GROUPS_PER_DRAIN)
        };

        if groups.is_empty() {
            NATIVE_HIDX_INTENT_FLUSHER_RUNNING.store(false, Ordering::Release);
            let has_more = !HIDX_INTENT_QUEUE.lock().unwrap().groups.is_empty();
            if has_more
                && NATIVE_HIDX_INTENT_FLUSHER_RUNNING
                    .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
                    .is_ok()
            {
                continue;
            }
            break;
        }

        let results = hidx_intent_flush_groups_owned(groups, MAX_WORKERS, MAX_WORKERS_PER_VOLUME);
        let mut failed = Vec::new();
        let mut flushed_groups = 0_u64;
        let mut flushed_intents = 0_u64;
        let mut failed_groups = 0_u64;

        for result in results {
            if result.flushed_group {
                flushed_groups = flushed_groups.saturating_add(1);
            }
            flushed_intents = flushed_intents.saturating_add(result.flushed_intents);
            if let Some(group) = result.failed_group {
                failed_groups = failed_groups.saturating_add(1);
                failed.push(group);
            }
        }

        let mut queue = HIDX_INTENT_QUEUE.lock().unwrap();
        queue.flushed_groups = queue.flushed_groups.saturating_add(flushed_groups);
        queue.flushed_intents = queue.flushed_intents.saturating_add(flushed_intents);
        queue.failed_groups = queue.failed_groups.saturating_add(failed_groups);
        for group in failed {
            queue.merge_group(group);
        }
    }
}

fn hidx_intent_flush_groups_owned(
    groups: Vec<HidxIntentGroup>,
    max_workers: usize,
    max_workers_per_volume: usize,
) -> Vec<HidxIntentFlushResult> {
    if groups.is_empty() {
        return Vec::new();
    }

    if max_workers <= 1 {
        return groups
            .into_iter()
            .map(hidx_intent_flush_group_owned)
            .collect();
    }

    let expected = groups.len();
    let work = Arc::new(Mutex::new(HidxIntentFlushWork::new(
        groups,
        max_workers_per_volume,
    )));
    let (sender, receiver) = mpsc::channel();

    thread::scope(|scope| {
        for _worker_index in 0..max_workers.max(1) {
            let work = Arc::clone(&work);
            let sender = sender.clone();

            scope.spawn(move || {
                while let Some(group) = hidx_intent_flush_take_group(&work) {
                    let volume_id = group.volume_id.clone();
                    let result = hidx_intent_flush_group_owned(group);
                    hidx_intent_flush_finish_group(&work, &volume_id);

                    if sender.send(result).is_err() {
                        break;
                    }
                }
            });
        }

        drop(sender);

        let mut results = Vec::with_capacity(expected);
        for result in receiver {
            results.push(result);
        }
        results
    })
}

fn hidx_intent_flush_group_owned(group: HidxIntentGroup) -> HidxIntentFlushResult {
    let bytes = group
        .intents
        .iter()
        .map(|intent| intent.bytes)
        .sum::<usize>();
    let _permit = NATIVE_IO_GATEWAY.acquire(
        NativeIoGatewayClass::IndexWrite,
        &group.volume_id,
        bytes,
        ptr::null(),
    );

    let mut flushed_intents = 0_u64;
    for (index, intent) in group.intents.iter().enumerate() {
        if hidx_apply_intent_owned(&group.path, intent).is_err() {
            let mut failed_group = group.clone();
            failed_group.intents = group.intents[index..].to_vec();
            return HidxIntentFlushResult {
                failed_group: Some(failed_group),
                flushed_group: false,
                flushed_intents,
            };
        }
        flushed_intents = flushed_intents.saturating_add(1);
    }

    HidxIntentFlushResult {
        failed_group: None,
        flushed_group: true,
        flushed_intents,
    }
}

fn hidx_apply_intent_owned(path: &str, intent: &HidxAppendIntent) -> Result<(), String> {
    let started = Instant::now();

    let mut file = fs::OpenOptions::new()
        .write(true)
        .open(path)
        .map_err(|e| format!("hidx_open_failed:{e}"))?;

    for write in &intent.writes {
        let write_started = Instant::now();
        raw_file_write_all_at(&mut file, write.offset, &write.payload)
            .map_err(|e| format!("hidx_write_failed:{e}"))?;
        let elapsed_ns = duration_to_ns(write_started.elapsed());

        native_hidx_record_op(
            &NATIVE_HIDX_HEADER_PATCH_COUNT,
            &NATIVE_HIDX_HEADER_PATCH_BYTES,
            &NATIVE_HIDX_HEADER_PATCH_NS,
            &NATIVE_HIDX_HEADER_PATCH_MAX_NS,
            write.payload.len(),
            elapsed_ns,
        );
        native_hidx_record_op(
            &NATIVE_HIDX_PREFIX_TRIM_COUNT,
            &NATIVE_HIDX_PREFIX_TRIM_BYTES,
            &NATIVE_HIDX_PREFIX_TRIM_NS,
            &NATIVE_HIDX_PREFIX_TRIM_MAX_NS,
            write.payload.len(),
            elapsed_ns,
        );
    }

    native_hidx_record_op(
        &NATIVE_HIDX_COMMIT_COUNT,
        &NATIVE_HIDX_COMMIT_BYTES,
        &NATIVE_HIDX_COMMIT_NS,
        &NATIVE_HIDX_COMMIT_MAX_NS,
        intent.bytes,
        duration_to_ns(started.elapsed()),
    );
    Ok(())
}

fn hidx_intent_flush_take_group(work: &Arc<Mutex<HidxIntentFlushWork>>) -> Option<HidxIntentGroup> {
    work.lock().unwrap().take_group()
}

fn hidx_intent_flush_finish_group(work: &Arc<Mutex<HidxIntentFlushWork>>, volume_id: &str) {
    work.lock().unwrap().finish_group(volume_id);
}

fn hidx_intent_stats_owned() -> HidxIntentStats {
    HIDX_INTENT_QUEUE.lock().unwrap().stats()
}

impl HidxIntentQueue {
    fn pop_oldest(&mut self, max_groups: usize) -> Vec<HidxIntentGroup> {
        if max_groups == 0 || self.groups.is_empty() {
            return Vec::new();
        }

        let mut keys = self
            .groups
            .iter()
            .map(|(key, group)| (group.queued_ms, key.clone()))
            .collect::<Vec<_>>();
        keys.sort_by(|left, right| left.0.cmp(&right.0).then_with(|| left.1.cmp(&right.1)));

        keys.into_iter()
            .take(max_groups)
            .filter_map(|(_queued_ms, key)| self.groups.remove(&key))
            .collect()
    }

    fn merge_group(&mut self, group: HidxIntentGroup) {
        match self.groups.get_mut(&group.path) {
            Some(existing) => {
                existing.queued_ms = cidx_min_positive_ms(existing.queued_ms, group.queued_ms);
                existing.intents.extend(group.intents);
            }
            None => {
                self.groups.insert(group.path.clone(), group);
            }
        }
    }

    fn stats(&self) -> HidxIntentStats {
        let mut stats = HidxIntentStats {
            pending_groups: self.groups.len(),
            enqueue_calls: self.enqueue_calls,
            enqueued_groups: self.enqueued_groups,
            enqueued_intents: self.enqueued_intents,
            coalesced_groups: self.coalesced_groups,
            flush_calls: self.flush_calls,
            flushed_groups: self.flushed_groups,
            flushed_intents: self.flushed_intents,
            failed_groups: self.failed_groups,
            ..Default::default()
        };

        for group in self.groups.values() {
            stats.pending_intents += group.intents.len();
            stats.oldest_queued_ms = cidx_min_positive_ms(stats.oldest_queued_ms, group.queued_ms);
        }

        stats
    }
}

impl HidxIntentFlushWork {
    fn new(groups: Vec<HidxIntentGroup>, max_workers_per_volume: usize) -> Self {
        let mut by_volume: HashMap<String, VecDeque<HidxIntentGroup>> = HashMap::new();
        let mut volume_order = Vec::new();

        for group in groups {
            let volume_id = group.volume_id.clone();
            if !by_volume.contains_key(&volume_id) {
                volume_order.push(volume_id.clone());
            }
            by_volume.entry(volume_id).or_default().push_back(group);
        }

        let remaining = by_volume.values().map(VecDeque::len).sum();

        Self {
            by_volume,
            volume_order,
            active_by_volume: HashMap::new(),
            remaining,
            max_workers_per_volume: max_workers_per_volume.max(1),
            cursor: 0,
        }
    }

    fn take_group(&mut self) -> Option<HidxIntentGroup> {
        if self.remaining == 0 || self.volume_order.is_empty() {
            return None;
        }

        let volume_count = self.volume_order.len();
        for offset in 0..volume_count {
            let index = (self.cursor + offset) % volume_count;
            let volume_id = self.volume_order[index].clone();
            let active = *self.active_by_volume.get(&volume_id).unwrap_or(&0);
            if active >= self.max_workers_per_volume {
                continue;
            }

            let Some(queue) = self.by_volume.get_mut(&volume_id) else {
                continue;
            };
            let Some(group) = queue.pop_front() else {
                continue;
            };

            self.remaining = self.remaining.saturating_sub(1);
            *self.active_by_volume.entry(volume_id).or_insert(0) += 1;
            self.cursor = (index + 1) % volume_count;
            return Some(group);
        }

        None
    }

    fn finish_group(&mut self, volume_id: &str) {
        if let Some(active) = self.active_by_volume.get_mut(volume_id) {
            *active = active.saturating_sub(1);
        }
    }
}

fn native_hidx_enqueue_prefix_trim(
    path: &str,
    volume_id: &str,
    request: HidxPrefixTrimRequest,
) -> Result<HidxHeader, String> {
    if path.contains('\0') {
        return Err("hidx_invalid_nul".to_string());
    }

    if request.deleted_count == 0 {
        let headers = HIDX_ACTUAL_HEADERS.lock().unwrap();
        return headers
            .get(path)
            .cloned()
            .ok_or_else(|| "hidx_missing_header".to_string());
    }

    let mut headers = HIDX_ACTUAL_HEADERS.lock().unwrap();
    let previous = match headers.get(path).cloned() {
        Some(header) => header,
        None => native_hidx_load_header(path)?.ok_or_else(|| "hidx_missing_header".to_string())?,
    };

    let deleted_through_seq =
        hidx_prefix_trim_deleted_through_seq(&previous, request.deleted_count)?;

    let mut header = HidxHeader {
        slot: hidx_next_slot(previous.slot),
        generation: request
            .generation
            .max(previous.generation.saturating_add(1))
            .max(hidx_generation_now()),
        committed_offset: previous.committed_offset,
        record_count: previous.record_count,
        live_count: request.live_count,
        deleted_through_seq,
        created_at_unix: request.created_at_unix,
        updated_at_unix: request.updated_at_unix,
        from_unix_ms: request.from_unix_ms,
        to_unix_ms: request.to_unix_ms,
        latest_segment_unix_ms: request.latest_segment_unix_ms,
        bytes_total: request.bytes_total,
        flags: request.flags,
        layout: request.layout,
        coverage_bitmap: request.coverage_bitmap,
    };

    if header.created_at_unix <= 0 {
        header.created_at_unix = previous.created_at_unix;
    }
    if header.updated_at_unix <= 0 {
        header.updated_at_unix = (unix_epoch_ms() / 1_000) as i64;
    }

    let superblock = hidx_encode_superblock(&header)?;
    let intent = HidxAppendIntent {
        bytes: superblock.len(),
        writes: vec![HidxWriteOp {
            offset: hidx_superblock_offset(header.slot),
            payload: superblock,
        }],
    };

    headers.insert(path.to_string(), header.clone());
    drop(headers);

    hidx_intent_enqueue_owned(HidxIntentGroup {
        path: path.to_string(),
        volume_id: volume_id.to_string(),
        queued_ms: unix_now_milliseconds(),
        intents: vec![intent],
    });

    Ok(header)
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

fn native_hidx_load_header(path: &str) -> Result<Option<HidxHeader>, String> {
    let file = match fs::OpenOptions::new().read(true).open(path) {
        Ok(file) => file,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("hidx_open_failed:{error}")),
    };

    let mut header_body = vec![0_u8; HIDX_RECORDS_OFFSET as usize];
    raw_file_read_exact_at(&file, 0, &mut header_body)
        .map_err(|e| format!("hidx_read_header_failed:{e}"))?;
    let header =
        hidx_decode_header_pair(&header_body).ok_or_else(|| "hidx_invalid_header".to_string())?;
    Ok(Some(header))
}

fn hidx_decode_header_pair(body: &[u8]) -> Option<HidxHeader> {
    if body.len() < HIDX_RECORDS_OFFSET as usize {
        return None;
    }

    let first = hidx_decode_superblock(&body[0..HIDX_SUPERBLOCK_SIZE]);
    let second = hidx_decode_superblock(&body[HIDX_SUPERBLOCK_SIZE..HIDX_SUPERBLOCK_SIZE * 2]);

    [first, second]
        .into_iter()
        .flatten()
        .max_by_key(|header| header.generation)
}

fn hidx_decode_superblock(block: &[u8]) -> Option<HidxHeader> {
    if block.len() < HIDX_SUPERBLOCK_SIZE || &block[0..16] != HIDX_SUPERBLOCK_MAGIC {
        return None;
    }

    let body = &block[..HIDX_SUPERBLOCK_BODY_BYTES];
    let crc_offset = HIDX_SUPERBLOCK_BODY_BYTES;
    let crc = read_u32_be(block, crc_offset)?;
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
    if committed_offset < HIDX_RECORDS_OFFSET {
        return None;
    }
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
    let from_unix_ms = hidx_nullable_i64(read_i64_be(block, offset)?);
    offset += 8;
    let to_unix_ms = hidx_nullable_i64(read_i64_be(block, offset)?);
    offset += 8;
    let latest_segment_unix_ms = hidx_nullable_i64(read_i64_be(block, offset)?);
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

fn hidx_encode_superblock(header: &HidxHeader) -> Result<Vec<u8>, String> {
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
    let mut payload = body;
    push_u32_be(&mut payload, crc);
    payload.resize(HIDX_SUPERBLOCK_SIZE, 0);
    Ok(payload)
}

fn hidx_generation_now() -> u64 {
    unix_epoch_ms()
        .saturating_mul(1_000_000)
        .saturating_add(HIDX_GENERATION_COUNTER.fetch_add(1, Ordering::Relaxed))
}

fn hidx_next_slot(slot: u16) -> u16 {
    if slot == 0 {
        1
    } else {
        0
    }
}

fn hidx_superblock_offset(slot: u16) -> u64 {
    if slot == 0 {
        0
    } else {
        HIDX_SUPERBLOCK_SIZE as u64
    }
}

fn hidx_nullable_i64(value: i64) -> Option<i64> {
    if value == HIDX_NIL_I64 {
        None
    } else {
        Some(value)
    }
}

fn hidx_optional_i64(value: Option<i64>) -> i64 {
    value.unwrap_or(HIDX_NIL_I64)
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

#[cfg(unix)]
fn raw_file_read_exact_at(
    file: &fs::File,
    mut offset: u64,
    mut payload: &mut [u8],
) -> std::io::Result<()> {
    while !payload.is_empty() {
        match file.read_at(payload, offset) {
            Ok(0) => {
                return Err(std::io::Error::new(
                    std::io::ErrorKind::UnexpectedEof,
                    "failed to read whole buffer",
                ));
            }
            Ok(bytes) => {
                offset += bytes as u64;
                payload = &mut payload[bytes..];
            }
            Err(error) => return Err(error),
        }
    }

    Ok(())
}

#[cfg(not(unix))]
fn raw_file_read_exact_at(
    file: &mut fs::File,
    offset: u64,
    payload: &mut [u8],
) -> std::io::Result<()> {
    file.seek(SeekFrom::Start(offset))?;
    file.read_exact(payload)
}

fn metadata_term<'a>(env: Env<'a>, metadata: Option<&IngestMetadata>) -> NifResult<Term<'a>> {
    let Some(metadata) = metadata else {
        return Term::map_new(env)
            .map_put("streams", Vec::<Term>::new())?
            .map_put("format", Term::map_new(env));
    };

    let streams = metadata
        .streams
        .iter()
        .map(|stream| stream_metadata_term(env, stream))
        .collect::<NifResult<Vec<_>>>()?;

    let mut format = Term::map_new(env);
    if let Some(bit_rate) = metadata.format_bit_rate {
        format = format.map_put("bit_rate", bit_rate)?;
    }

    Term::map_new(env)
        .map_put("streams", streams)?
        .map_put("format", format)
}

fn input_options_term<'a>(env: Env<'a>, options: &[(String, String)]) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env);

    for (key, value) in options {
        term = term.map_put(key.as_str(), value.as_str())?;
    }

    Ok(term)
}

fn packet_size_buckets_term<'a>(
    env: Env<'a>,
    buckets: &[AtomicU64; PACKET_SIZE_BUCKET_COUNT],
) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env);

    for (index, (name, _limit)) in PACKET_SIZE_BUCKETS.iter().enumerate() {
        term = term.map_put(*name, buckets[index].load(Ordering::Relaxed))?;
    }

    Ok(term)
}

fn stream_metadata_term<'a>(env: Env<'a>, stream: &StreamMetadata) -> NifResult<Term<'a>> {
    let mut term = Term::map_new(env)
        .map_put("index", stream.index)?
        .map_put("codec_type", stream.codec_type.clone())?
        .map_put("codec_name", stream.codec_name.clone())?;

    if let Some(profile) = &stream.profile {
        term = term.map_put("profile", profile.clone())?;
    }

    if let Some(level) = stream.level {
        term = term.map_put("level", level)?;
    }

    if let Some(width) = stream.width {
        term = term.map_put("width", width)?;
    }

    if let Some(height) = stream.height {
        term = term.map_put("height", height)?;
    }

    if let Some(avg_frame_rate) = &stream.avg_frame_rate {
        term = term.map_put("avg_frame_rate", avg_frame_rate.clone())?;
    }

    if let Some(r_frame_rate) = &stream.r_frame_rate {
        term = term.map_put("r_frame_rate", r_frame_rate.clone())?;
    }

    if let Some(bit_rate) = stream.bit_rate {
        term = term.map_put("bit_rate", bit_rate)?;
    }

    if let Some(sample_rate) = stream.sample_rate {
        term = term.map_put("sample_rate", sample_rate)?;
    }

    Ok(term)
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_mp4<'a>(env: Env<'a>, input_url: String, output_path: String) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let timestamp_plan = match license_guard::mp4_export_timestamp_plan(&input_url) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::IngestTimestampPlan::default(),
        Err(error) => {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    };

    match export_mp4(
        &input_url,
        &output_path,
        &timestamp_plan,
        None,
        false,
        false,
        None,
    ) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_mp4_preview<'a>(
    env: Env<'a>,
    input_url: String,
    output_path: String,
    duration_seconds: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let timestamp_plan = match license_guard::mp4_export_timestamp_plan(&input_url) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::IngestTimestampPlan::default(),
        Err(error) => {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    };

    let max_duration = if duration_seconds.is_finite() && duration_seconds > 0.0 {
        Some(duration_seconds)
    } else {
        None
    };

    match export_mp4(
        &input_url,
        &output_path,
        &timestamp_plan,
        max_duration,
        true,
        false,
        None,
    ) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_mp4_preview_from_live_buffer<'a>(
    env: Env<'a>,
    payload_ref: String,
    input_label: String,
    duration_seconds: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let Some(payload) = live_buffer_payload_store_get(&payload_ref) else {
        return Ok((atoms::error(), "live_buffer_payload_missing").encode(env));
    };

    let timestamp_plan = match license_guard::mp4_export_timestamp_plan(&input_label) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::IngestTimestampPlan::default(),
        Err(error) => {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    };

    let max_duration = if duration_seconds.is_finite() && duration_seconds > 0.0 {
        Some(duration_seconds)
    } else {
        None
    };

    match export_mp4_preview_from_memory_payload(
        &input_label,
        payload,
        &timestamp_plan,
        max_duration,
    ) {
        Ok(payload) => ok_binary_term(env, payload, "memory_mp4_preview_alloc_failed"),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_fmp4_preview<'a>(
    env: Env<'a>,
    input_url: String,
    output_path: String,
    duration_seconds: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let timestamp_plan = match license_guard::mp4_export_timestamp_plan(&input_url) {
        Ok(Some(plan)) => plan,
        Ok(None) => license_guard::IngestTimestampPlan::default(),
        Err(error) => {
            return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
        }
    };

    let max_duration = if duration_seconds.is_finite() && duration_seconds > 0.0 {
        Some(duration_seconds)
    } else {
        None
    };

    match export_mp4(
        &input_url,
        &output_path,
        &timestamp_plan,
        max_duration,
        true,
        true,
        max_duration,
    ) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_fmp4_concat<'a>(
    env: Env<'a>,
    input_paths: Vec<String>,
    output_path: String,
    frame_duration_seconds: f64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    match export_fmp4_concat(&input_paths, &output_path, frame_duration_seconds) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_export_fmp4_timelapse_transcode<'a>(
    env: Env<'a>,
    input_paths: Vec<String>,
    output_path: String,
    frame_duration_seconds: f64,
    max_width: u32,
    bit_rate: usize,
    crf: u8,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["mp4_export", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    match export_fmp4_timelapse_transcode(
        &input_paths,
        &output_path,
        frame_duration_seconds,
        max_width,
        bit_rate,
        crf,
    ) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_jpeg<'a>(
    env: Env<'a>,
    input_url: String,
    output_path: String,
    target_width: u32,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["jpeg_preview", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let _io_permit = native_io_gateway_bounded_acquire(
        NativeIoGatewayClass::PreviewJpeg,
        "",
        NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MIN,
        ptr::null(),
    );
    match export_jpeg(&input_url, &output_path, target_width) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_jpeg_from_live_buffer<'a>(
    env: Env<'a>,
    payload_ref: String,
    input_label: String,
    target_width: u32,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["jpeg_preview", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    let Some(payload) = live_buffer_payload_store_get(&payload_ref) else {
        return Ok((atoms::error(), "live_buffer_payload_missing").encode(env));
    };

    match export_jpeg_from_memory_payload(&input_label, payload, target_width) {
        Ok(payload) => ok_binary_term(env, payload, "memory_jpeg_preview_alloc_failed"),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

fn status(resource: &IngestResource) -> IngestStatus {
    shared_status(&resource.shared)
}

fn shared_status(shared: &SharedState) -> IngestStatus {
    shared
        .status
        .lock()
        .map(|status| status.clone())
        .unwrap_or_else(|_| IngestStatus::Failed("status_lock_poisoned".to_string()))
}

fn status_name(status: IngestStatus) -> &'static str {
    match status {
        IngestStatus::Running => "running",
        IngestStatus::Reconnecting(_) => "reconnecting",
        IngestStatus::Stopped => "stopped",
        IngestStatus::Failed(_) => "failed",
    }
}

fn register_ingest_thread(native_thread_id: i64, shared: &Arc<SharedState>) {
    if native_thread_id <= 0 {
        return;
    }

    if let Ok(mut registry) = INGEST_THREAD_REGISTRY.lock() {
        registry.insert(native_thread_id, Arc::downgrade(shared));
    }
}

fn unregister_ingest_thread(native_thread_id: i64) {
    if native_thread_id <= 0 {
        return;
    }

    if let Ok(mut registry) = INGEST_THREAD_REGISTRY.lock() {
        registry.remove(&native_thread_id);
    }
}

fn ingest_thread_snapshots() -> Vec<(i64, String, String, String)> {
    let mut snapshots = Vec::new();

    let Ok(mut registry) = INGEST_THREAD_REGISTRY.lock() else {
        return snapshots;
    };

    registry.retain(|native_thread_id, weak| {
        let Some(shared) = weak.upgrade() else {
            return false;
        };

        snapshots.push((
            *native_thread_id,
            shared.stats.camera_name.clone(),
            shared.stats.thread_name.clone(),
            status_name(shared_status(&shared)).to_string(),
        ));

        true
    });

    snapshots
}

fn ingest_thread_shared_by_camera(camera_name: &str) -> Option<Arc<SharedState>> {
    let Ok(mut registry) = INGEST_THREAD_REGISTRY.lock() else {
        return None;
    };

    let mut found = None;

    registry.retain(|_native_thread_id, weak| {
        let Some(shared) = weak.upgrade() else {
            return false;
        };

        if found.is_none() && shared.stats.camera_name == camera_name {
            found = Some(shared);
        }

        true
    });

    found
}

fn request_ingest_thread_stop(native_thread_id: i64) -> Result<(), String> {
    if native_thread_id <= 0 {
        return Err("invalid_native_thread_id".to_string());
    }

    let shared = {
        let mut registry = INGEST_THREAD_REGISTRY
            .lock()
            .map_err(|_| "ingest_thread_registry_lock_poisoned".to_string())?;

        match registry.get(&native_thread_id).and_then(Weak::upgrade) {
            Some(shared) => Some(shared),
            None => {
                registry.remove(&native_thread_id);
                None
            }
        }
    };

    let Some(shared) = shared else {
        return Err("native_thread_not_found".to_string());
    };

    shared.stop.store(true, Ordering::Relaxed);
    Ok(())
}

fn stop_ingest_resource_thread(
    resource: &ResourceArc<IngestResource>,
    timeout: Duration,
) -> Result<(), String> {
    let mut thread = resource
        .thread
        .lock()
        .map_err(|_| "ingest_thread_handle_lock_poisoned".to_string())?;

    let Some(handle) = thread.take() else {
        return Ok(());
    };

    match wait_join(handle, timeout) {
        None => Ok(()),
        Some(handle) => {
            *thread = Some(handle);
            Err("native_thread_still_running".to_string())
        }
    }
}

fn wait_join(handle: thread::JoinHandle<()>, timeout: Duration) -> Option<thread::JoinHandle<()>> {
    let start = Instant::now();

    if handle.is_finished() {
        let _ = handle.join();
        return None;
    }

    while start.elapsed() < timeout {
        if handle.is_finished() {
            let _ = handle.join();
            return None;
        }

        thread::sleep(Duration::from_millis(10));
    }

    Some(handle)
}

fn store_metadata(shared: &Arc<SharedState>, metadata: IngestMetadata) {
    if let Ok(mut current) = shared.metadata.lock() {
        *current = Some(metadata);
    }
}

fn input_metadata(ictx: &format::context::Input) -> IngestMetadata {
    let streams = ictx
        .streams()
        .map(|stream| {
            let parameters = stream.parameters();
            let codec_id = parameters.id();
            let medium = parameters.medium();

            let (profile, level, width, height, bit_rate, sample_rate) = unsafe {
                let params = parameters.as_ptr();
                (
                    codec_profile_name(codec_id, (*params).profile),
                    positive_i64((*params).level.into()),
                    positive_i64((*params).width.into()),
                    positive_i64((*params).height.into()),
                    positive_i64((*params).bit_rate),
                    positive_i64((*params).sample_rate.into()),
                )
            };

            StreamMetadata {
                index: stream.index() as i64,
                codec_type: codec_type_name(medium).to_string(),
                codec_name: codec_id.name().to_string(),
                profile,
                level,
                width,
                height,
                avg_frame_rate: rational_string(stream.avg_frame_rate()),
                r_frame_rate: rational_string(stream.rate()),
                bit_rate,
                sample_rate,
            }
        })
        .collect();

    IngestMetadata {
        streams,
        format_bit_rate: positive_i64(ictx.bit_rate()),
    }
}

fn codec_type_name(medium: media::Type) -> &'static str {
    match medium {
        media::Type::Video => "video",
        media::Type::Audio => "audio",
        media::Type::Data => "data",
        media::Type::Subtitle => "subtitle",
        media::Type::Attachment => "attachment",
        media::Type::Unknown => "unknown",
    }
}

fn codec_profile_name(codec_id: codec::Id, profile: i32) -> Option<String> {
    if profile <= 0 {
        return None;
    }

    unsafe {
        let decoder = ffi::avcodec_find_decoder(codec_id.into());
        if decoder.is_null() {
            return None;
        }

        let name = ffi::av_get_profile_name(decoder, profile);
        if name.is_null() {
            None
        } else {
            CStr::from_ptr(name).to_str().ok().and_then(non_empty_value)
        }
    }
}

fn rational_string(value: Rational) -> Option<String> {
    let numerator = value.numerator();
    let denominator = value.denominator();

    if numerator > 0 && denominator > 0 {
        Some(format!("{numerator}/{denominator}"))
    } else {
        None
    }
}

fn positive_i64(value: i64) -> Option<i64> {
    if value > 0 {
        Some(value)
    } else {
        None
    }
}

fn positive_u32(value: i32) -> Option<u32> {
    u32::try_from(value).ok().filter(|value| *value > 0)
}

fn audio_channels_from_parameters(parameters: &codec::Parameters) -> Option<u8> {
    let channels = audio_channel_count_from_parameters(parameters);

    u8::try_from(channels)
        .ok()
        .filter(|channels| (1..=7).contains(channels))
}

#[cfg(libavcodec_parameters_has_ch_layout)]
fn audio_channel_count_from_parameters(parameters: &codec::Parameters) -> i32 {
    unsafe { (*parameters.as_ptr()).ch_layout.nb_channels }
}

#[cfg(not(libavcodec_parameters_has_ch_layout))]
fn audio_channel_count_from_parameters(parameters: &codec::Parameters) -> i32 {
    unsafe { (*parameters.as_ptr()).channels }
}

extern "C" fn ingest_interrupt_callback(opaque: *mut libc::c_void) -> libc::c_int {
    if opaque.is_null() {
        return 0;
    }

    let shared = unsafe { &*(opaque as *const SharedState) };
    if shared.stop.load(Ordering::Relaxed) {
        return 1;
    }

    if shared.stats.lossy_input {
        return 0;
    }

    if input_watchdog_timed_out(shared, unix_epoch_ms()) {
        shared.input_watchdog_abort.store(true, Ordering::Relaxed);
        return 1;
    }

    0
}

fn input_watchdog_timed_out(shared: &SharedState, now_ms: u64) -> bool {
    if now_ms == 0 {
        return false;
    }

    let last_packet_ms = shared.stats.last_packet_unix_ms.load(Ordering::Relaxed);
    let reset_ms = shared.input_watchdog_reset_unix_ms.load(Ordering::Relaxed);
    if last_packet_ms == 0 {
        let started_ms = shared.stats.started_unix_ms.load(Ordering::Relaxed);
        let base_ms = started_ms.max(reset_ms);
        return base_ms > 0 && now_ms.saturating_sub(base_ms) > shared.input_open_timeout_ms;
    }

    let activity_ms = last_packet_ms.max(reset_ms);
    now_ms.saturating_sub(activity_ms) > shared.input_stall_timeout_ms
}

fn reset_input_watchdog(shared: &SharedState) {
    shared.input_watchdog_abort.store(false, Ordering::Relaxed);
    shared
        .input_watchdog_reset_unix_ms
        .store(unix_epoch_ms(), Ordering::Relaxed);
}

fn input_watchdog_aborted(shared: &SharedState) -> bool {
    shared.input_watchdog_abort.load(Ordering::Relaxed)
}

fn input_read_error_reason(shared: &SharedState, error: ffmpeg::Error) -> String {
    if input_watchdog_aborted(shared) {
        "input_watchdog_timeout".to_string()
    } else {
        format!("input_read_failed:{error}")
    }
}

fn input_eof_reason(config: &IngestConfig, shared: &SharedState) -> Option<String> {
    if input_watchdog_aborted(shared) {
        Some("input_watchdog_timeout".to_string())
    } else if config.source_type == "video_file" {
        Some("video_file_eof".to_string())
    } else if continuous_network_source(config) {
        Some("input_eof".to_string())
    } else {
        None
    }
}

fn retry_hls_playlist_eof(config: &IngestConfig, shared: &SharedState) -> Result<bool, String> {
    if !hls_playlist_source(&config.source) {
        return Ok(false);
    }

    if shared.stop.load(Ordering::Relaxed) {
        return Ok(false);
    }

    if input_watchdog_timed_out(shared, unix_epoch_ms()) {
        shared.input_watchdog_abort.store(true, Ordering::Relaxed);
        return Err("input_watchdog_timeout".to_string());
    }

    thread::sleep(Duration::from_millis(HLS_LIVE_EOF_RETRY_DELAY_MS));
    Ok(true)
}

fn retry_recoverable_lossy_input_eof(config: &IngestConfig, shared: &SharedState) -> bool {
    if !config.lossy_input || shared.stop.load(Ordering::Relaxed) {
        return false;
    }

    shared
        .stats
        .input_recoverable_read_errors
        .fetch_add(1, Ordering::Relaxed);
    thread::sleep(Duration::from_millis(LOSSY_INPUT_READ_RETRY_DELAY_MS));
    true
}

fn read_input_packet(
    ictx: &mut format::context::Input,
) -> Result<Option<(usize, Packet)>, ffmpeg::Error> {
    let mut packet = Packet::empty();

    match packet.read(ictx) {
        Ok(()) => Ok(Some((packet.stream(), packet))),
        Err(ffmpeg::Error::Eof) => Ok(None),
        Err(error) => Err(error),
    }
}

fn read_input_packet_with_stats(
    ictx: &mut format::context::Input,
    stats: &IngestStats,
) -> Result<Option<(usize, Packet)>, ffmpeg::Error> {
    stats.input_read_calls.fetch_add(1, Ordering::Relaxed);

    match read_input_packet(ictx) {
        Ok(Some(packet)) => {
            stats.input_read_packets.fetch_add(1, Ordering::Relaxed);
            Ok(Some(packet))
        }
        Ok(None) => {
            stats.input_read_empty.fetch_add(1, Ordering::Relaxed);
            Ok(None)
        }
        Err(error) => {
            stats.input_read_errors.fetch_add(1, Ordering::Relaxed);
            Err(error)
        }
    }
}

fn retry_recoverable_lossy_input_read_error(
    config: &IngestConfig,
    shared: &SharedState,
    error: &ffmpeg::Error,
) -> bool {
    if !config.lossy_input || !ffmpeg_eio(error) {
        return false;
    }

    if shared.stop.load(Ordering::Relaxed) {
        return false;
    }

    shared.input_watchdog_abort.store(false, Ordering::Relaxed);
    shared
        .stats
        .input_recoverable_read_errors
        .fetch_add(1, Ordering::Relaxed);
    thread::sleep(Duration::from_millis(LOSSY_INPUT_READ_RETRY_DELAY_MS));
    true
}

fn configure_http_input_options(options: &mut Dictionary, hls_playlist: bool) {
    options.set("rw_timeout", HTTP_IO_TIMEOUT_US);
    options.set("reconnect", "1");
    options.set("reconnect_on_network_error", "1");
    options.set("reconnect_on_http_error", "4xx,5xx");
    options.set("reconnect_delay_max", HTTP_RECONNECT_DELAY_MAX_SECONDS);
    options.set(
        "reconnect_delay_total_max",
        HTTP_RECONNECT_DELAY_TOTAL_MAX_SECONDS,
    );

    if hls_playlist {
        options.set("live_start_index", HLS_LIVE_START_INDEX);
        options.set("max_reload", HLS_MAX_RELOAD);
        options.set("m3u8_hold_counters", HLS_M3U8_HOLD_COUNTERS);
        options.set("seg_max_retry", HLS_SEG_MAX_RETRY);
        options.set("http_seekable", "0");
    } else {
        options.set("reconnect_at_eof", "1");
        options.set("reconnect_streamed", "1");
    }
}

fn http_source(source: &str) -> bool {
    source_has_scheme(source, "http://") || source_has_scheme(source, "https://")
}

fn hls_playlist_source(source: &str) -> bool {
    let without_fragment = source.split('#').next().unwrap_or(source);
    let without_query = without_fragment
        .split('?')
        .next()
        .unwrap_or(without_fragment);

    without_query
        .get(without_query.len().saturating_sub(5)..)
        .is_some_and(|suffix| suffix.eq_ignore_ascii_case(".m3u8"))
}

fn static_jpeg_source_path(source: &str) -> Option<String> {
    static_image_source_path(source, true)
}

fn static_image_live_source_path(source: &str) -> Option<String> {
    static_image_source_path(source, false)
}

fn static_image_source_path(source: &str, require_jpeg_suffix: bool) -> Option<String> {
    let trimmed = source.trim();
    let path = trimmed
        .strip_prefix("jpeg://")
        .or_else(|| trimmed.strip_prefix("image://"))
        .or_else(|| trimmed.strip_prefix("file://"))
        .unwrap_or(trimmed);

    let without_fragment = path.split('#').next().unwrap_or(path);
    let without_query = without_fragment
        .split('?')
        .next()
        .unwrap_or(without_fragment);
    let lower = without_query.to_ascii_lowercase();

    if !require_jpeg_suffix || lower.ends_with(".jpg") || lower.ends_with(".jpeg") {
        Some(without_query.to_string())
    } else {
        None
    }
}

fn video_file_input_source(config: &IngestConfig) -> String {
    if config.source_type != "video_file" {
        return config.source.clone();
    }

    let trimmed = config.source.trim();
    let path = trimmed
        .strip_prefix("video://")
        .or_else(|| trimmed.strip_prefix("file://"))
        .unwrap_or(trimmed);
    let without_fragment = path.split('#').next().unwrap_or(path);
    let without_query = without_fragment
        .split('?')
        .next()
        .unwrap_or(without_fragment);

    without_query.to_string()
}

fn input_open_timeout_ms_for_source(source: &str) -> u64 {
    if local_tcp_listen_source(source) {
        PUSH_LISTENER_NO_PACKET_OPEN_TIMEOUT_MS
    } else {
        INGEST_NO_PACKET_OPEN_TIMEOUT_MS
    }
}

fn input_open_timeout_ms_for_config(config: &IngestConfig) -> u64 {
    let fallback_timeout = config
        .fallback_source
        .as_deref()
        .map(input_open_timeout_ms_for_source)
        .unwrap_or(0);

    input_open_timeout_ms_for_source(&config.source).max(fallback_timeout)
}

fn input_stall_timeout_ms_for_source(source: &str) -> u64 {
    if hls_playlist_source(source) {
        HLS_INGEST_NO_PACKET_STALL_TIMEOUT_MS
    } else {
        INGEST_NO_PACKET_STALL_TIMEOUT_MS
    }
}

fn input_stall_timeout_ms_for_config(config: &IngestConfig) -> u64 {
    let fallback_timeout = config
        .fallback_source
        .as_deref()
        .map(input_stall_timeout_ms_for_source)
        .unwrap_or(0);

    input_stall_timeout_ms_for_source(&config.source).max(fallback_timeout)
}

fn rtsp_source(source: &str) -> bool {
    source_has_scheme(source, "rtsp://") || source_has_scheme(source, "rtsps://")
}

fn lossy_packet_source(source: &str, rtsp_transport: RtspTransport) -> bool {
    source_has_scheme(source, "udp://")
        || source_has_scheme(source, "rtp://")
        || (rtsp_transport == RtspTransport::Udp && rtsp_source(source))
}

fn config_has_lossy_input(
    source: &str,
    fallback_source: Option<&str>,
    rtsp_transport: RtspTransport,
) -> bool {
    lossy_packet_source(source, rtsp_transport)
        || fallback_source.is_some_and(|fallback| lossy_packet_source(fallback, rtsp_transport))
}

fn normalize_ingest_fallback_source(primary: &str, fallback: Option<String>) -> Option<String> {
    fallback
        .and_then(|source| non_empty_value(&source))
        .filter(|source| !source.eq_ignore_ascii_case(primary))
}

fn local_tcp_listen_source(source: &str) -> bool {
    if !source_has_scheme(source, "tcp://") {
        return false;
    }

    let Some(query) = source.split('?').nth(1) else {
        return false;
    };

    query.split('&').any(|param| {
        let param = param.to_ascii_lowercase();
        param == "listen" || param == "listen=1" || param.starts_with("listen=1#")
    })
}

fn continuous_network_source(config: &IngestConfig) -> bool {
    http_source(&config.source)
        || rtsp_source(&config.source)
        || source_has_scheme(&config.source, "srt://")
        || source_has_scheme(&config.source, "tcp://")
}

fn source_has_scheme(source: &str, scheme: &str) -> bool {
    source
        .get(..scheme.len())
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(scheme))
}

fn input_with_dictionary_interrupt(
    config: &IngestConfig,
    options: Dictionary,
    shared: &Arc<SharedState>,
) -> Result<format::context::Input, ffmpeg::Error> {
    unsafe {
        let mut ps = ffi::avformat_alloc_context();
        if ps.is_null() {
            return Err(ffmpeg::Error::Bug);
        }

        (*ps).interrupt_callback = ffi::AVIOInterruptCB {
            callback: Some(ingest_interrupt_callback),
            opaque: Arc::as_ptr(shared) as *mut libc::c_void,
        };

        let input_source = video_file_input_source(config);
        let source = match CString::new(input_source.as_str()) {
            Ok(source) => source,
            Err(_) => {
                close_or_free_input_context(&mut ps);
                return Err(ffmpeg::Error::InvalidData);
            }
        };
        let mut opts = options.disown();
        let res = ffi::avformat_open_input(&mut ps, source.as_ptr(), ptr::null_mut(), &mut opts);

        Dictionary::own(opts);

        match res {
            0 => {
                discard_input_streams_for_config(ps, config);
                let probe_discards = if skip_hls_audio_stream_info_probe(config) {
                    temporarily_discard_audio_streams(ps)
                } else {
                    Vec::new()
                };

                let stream_info_result = ffi::avformat_find_stream_info(ps, ptr::null_mut());
                restore_input_stream_discards(ps, probe_discards);

                match stream_info_result {
                    r if r >= 0 => Ok(format::context::Input::wrap(ps)),
                    e => {
                        ffi::avformat_close_input(&mut ps);
                        Err(ffmpeg::Error::from(e))
                    }
                }
            }
            e => {
                close_or_free_input_context(&mut ps);
                Err(ffmpeg::Error::from(e))
            }
        }
    }
}

fn skip_hls_audio_stream_info_probe(config: &IngestConfig) -> bool {
    hls_playlist_source(&config.source) && transcode_audio_to_aac(config)
}

unsafe fn temporarily_discard_audio_streams(
    ps: *mut ffi::AVFormatContext,
) -> Vec<(usize, ffi::AVDiscard)> {
    if ps.is_null() {
        return Vec::new();
    }

    let stream_count = (*ps).nb_streams as usize;
    let streams = (*ps).streams;

    if streams.is_null() {
        return Vec::new();
    }

    let mut saved = Vec::new();

    for index in 0..stream_count {
        let stream = *streams.add(index);

        if stream.is_null() || (*stream).codecpar.is_null() {
            continue;
        }

        let parameters = (*stream).codecpar;
        let medium = media::Type::from((*parameters).codec_type);

        if medium != media::Type::Audio {
            continue;
        }

        saved.push((index, (*stream).discard));
        (*stream).discard = ffi::AVDiscard::AVDISCARD_ALL;
    }

    saved
}

unsafe fn restore_input_stream_discards(
    ps: *mut ffi::AVFormatContext,
    saved: Vec<(usize, ffi::AVDiscard)>,
) {
    if ps.is_null() || saved.is_empty() {
        return;
    }

    let stream_count = (*ps).nb_streams as usize;
    let streams = (*ps).streams;

    if streams.is_null() {
        return;
    }

    for (index, discard) in saved {
        if index >= stream_count {
            continue;
        }

        let stream = *streams.add(index);

        if stream.is_null() {
            continue;
        }

        (*stream).discard = discard;
    }
}

unsafe fn discard_input_streams_for_config(ps: *mut ffi::AVFormatContext, config: &IngestConfig) {
    if ps.is_null() {
        return;
    }

    let stream_count = (*ps).nb_streams as usize;
    let streams = (*ps).streams;

    if streams.is_null() {
        return;
    }

    for index in 0..stream_count {
        let stream = *streams.add(index);

        if stream.is_null() || (*stream).codecpar.is_null() {
            continue;
        }

        let parameters = (*stream).codecpar;
        let medium = media::Type::from((*parameters).codec_type);

        if medium != media::Type::Audio {
            continue;
        }

        let codec_id = codec::Id::from((*parameters).codec_id);

        if discard_audio_stream_for_config(config, codec_id) {
            (*stream).discard = ffi::AVDiscard::AVDISCARD_ALL;
        }
    }
}

fn discard_audio_stream_for_config(config: &IngestConfig, codec_id: codec::Id) -> bool {
    if !config.copy_audio || matches!(config.audio_codec, AudioCodecMode::Disabled) {
        return true;
    }

    matches!(config.audio_codec, AudioCodecMode::Copy)
        && hls_playlist_source(&config.source)
        && !hls_audio_codec_compatible(codec_id)
}

unsafe fn close_or_free_input_context(ps: &mut *mut ffi::AVFormatContext) {
    if ps.is_null() {
        return;
    }

    ffi::avformat_close_input(ps);

    if !ps.is_null() {
        ffi::avformat_free_context(*ps);
        *ps = ptr::null_mut();
    }
}

pub(crate) fn trim_native_heap() {
    #[cfg(all(target_os = "linux", target_env = "gnu"))]
    unsafe {
        libc::malloc_trim(0);
    }
}

fn input_options_for_config(config: &IngestConfig) -> Dictionary<'_> {
    let mut input_options = Dictionary::new();

    if rtsp_source(&config.source) {
        let options = if config.input_options_snapshot.is_empty() {
            input_options_snapshot_for_config(config)
        } else {
            config.input_options_snapshot.clone()
        };

        for (name, value) in options {
            input_options.set(name.as_str(), value.as_str());
        }
    }

    if http_source(&config.source) {
        configure_http_input_options(&mut input_options, hls_playlist_source(&config.source));
    }

    input_options
}

fn input_options_snapshot_for_config(config: &IngestConfig) -> Vec<(String, String)> {
    if rtsp_source(&config.source) {
        let mut options = rtsp_input_option_pairs_for_config(config);

        if !config.copy_audio {
            options.push(("allowed_media_types".to_string(), "video".to_string()));
        }

        options
    } else {
        Vec::new()
    }
}

fn rtsp_input_option_pairs_for_config(config: &IngestConfig) -> Vec<(String, String)> {
    let mut options = vec![
        (
            "rtsp_transport".to_string(),
            config.rtsp_transport.as_str().to_string(),
        ),
        ("stimeout".to_string(), RTSP_IO_TIMEOUT_US.to_string()),
        ("rw_timeout".to_string(), RTSP_IO_TIMEOUT_US.to_string()),
    ];

    append_rtsp_input_option_pairs_from_lookup(&mut options, |name| std::env::var(name).ok());
    options
}

#[cfg(test)]
fn apply_rtsp_input_options_from_lookup<F>(options: &mut Dictionary, lookup: F)
where
    F: Fn(&str) -> Option<String>,
{
    let mut pairs = Vec::new();
    append_rtsp_input_option_pairs_from_lookup(&mut pairs, lookup);

    for (option_name, value) in pairs {
        options.set(option_name.as_str(), value.as_str());
    }
}

fn append_rtsp_input_option_pairs_from_lookup<F>(options: &mut Vec<(String, String)>, lookup: F)
where
    F: Fn(&str) -> Option<String>,
{
    for (env_name, option_name) in RTSP_INPUT_OPTION_ENV_MAP {
        let Some(value) = lookup(env_name).and_then(|value| normalize_ffmpeg_option_value(&value))
        else {
            continue;
        };

        options.push((option_name.to_string(), value));
    }
}

fn normalize_ffmpeg_option_value(value: &str) -> Option<String> {
    let trimmed = value.trim();
    if trimmed.is_empty() || trimmed.contains('\0') {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn open_ingest_input(
    config: &IngestConfig,
    shared: &Arc<SharedState>,
) -> Result<format::context::Input, String> {
    reset_input_watchdog(shared);

    let input_options = input_options_for_config(config);
    let input_open_start = Instant::now();
    let ictx = input_with_dictionary_interrupt(config, input_options, shared).map_err(|e| {
        if input_watchdog_aborted(shared) {
            "input_watchdog_timeout".to_string()
        } else {
            format!("input_open_failed:{e}")
        }
    })?;
    add_elapsed_ns(&shared.stats.input_open_ns, input_open_start);
    store_metadata(shared, input_metadata(&ictx));

    Ok(ictx)
}

fn run_ingest(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String> {
    let mut reconnect_failures = 0_u64;

    loop {
        if shared.stop.load(Ordering::Relaxed) {
            return Ok(());
        }

        set_ingest_status(&shared, IngestStatus::Running);

        match run_ingest_attempt(config.clone(), Arc::clone(&shared)) {
            Ok(()) => return Ok(()),
            Err(_reason) if shared.stop.load(Ordering::Relaxed) => return Ok(()),
            Err(reason) if retryable_ingest_failure(&config, &reason) => {
                reconnect_failures = reconnect_failures.saturating_add(1);
                set_ingest_status(&shared, IngestStatus::Reconnecting(reason.clone()));
                trim_native_heap();

                let delay_ms = ingest_reconnect_delay_ms(&config, &reason, reconnect_failures);
                if delay_ms > 0 && !sleep_or_stopped(&shared, Duration::from_millis(delay_ms)) {
                    return Ok(());
                }
            }
            Err(reason) => return Err(reason),
        }
    }
}

fn run_ingest_attempt(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String> {
    let fallback_source = config.fallback_source.clone();
    shared
        .stats
        .source_fallback_active
        .store(false, Ordering::Relaxed);
    let primary_result = run_ingest_once(config.clone(), Arc::clone(&shared));

    match (primary_result, fallback_source) {
        (Err(primary_reason), Some(source)) if !shared.stop.load(Ordering::Relaxed) => {
            shared
                .stats
                .source_fallback_attempts
                .fetch_add(1, Ordering::Relaxed);
            shared
                .stats
                .source_fallback_active
                .store(true, Ordering::Relaxed);

            let mut fallback_config = config;
            fallback_config.source = source;
            fallback_config.fallback_source = None;
            fallback_config.input_options_snapshot =
                input_options_snapshot_for_config(&fallback_config);

            match run_ingest_once(fallback_config, shared) {
                Ok(()) => Ok(()),
                Err(fallback_reason) => Err(format!(
                    "primary_failed:{primary_reason};fallback_failed:{fallback_reason}"
                )),
            }
        }

        (result, _fallback_source) => result,
    }
}

fn set_ingest_status(shared: &SharedState, status: IngestStatus) {
    if let Ok(mut current) = shared.status.lock() {
        *current = status;
    }
}

fn retryable_ingest_failure(config: &IngestConfig, reason: &str) -> bool {
    if config.source_type == "video_file" && reason.contains("video_file_eof") {
        return true;
    }

    if !retryable_ingest_source(config) {
        return false;
    }

    reason.contains("input_open_failed:")
        || reason.contains("input_watchdog_timeout")
        || reason.contains("input_eof")
        || reason.contains("input_read_failed:")
}

fn retryable_ingest_source(config: &IngestConfig) -> bool {
    continuous_network_source(config)
        || config.fallback_source.as_deref().is_some_and(|source| {
            http_source(source)
                || rtsp_source(source)
                || source_has_scheme(source, "srt://")
                || source_has_scheme(source, "tcp://")
        })
}

fn ingest_reconnect_delay_ms(config: &IngestConfig, reason: &str, reconnect_failures: u64) -> u64 {
    if config.source_type == "video_file" && reason.contains("video_file_eof") {
        return 0;
    }

    let exponent = reconnect_failures.saturating_sub(1).min(10);
    let factor = 1_u64.checked_shl(exponent as u32).unwrap_or(1 << 10);
    let base_delay_ms = (INGEST_RECONNECT_BASE_DELAY_MS.saturating_mul(factor))
        .min(INGEST_RECONNECT_BACKOFF_MAX_MS);
    base_delay_ms.saturating_add(ingest_reconnect_jitter_ms(
        config,
        reconnect_failures,
        base_delay_ms,
    ))
}

fn ingest_reconnect_jitter_ms(
    config: &IngestConfig,
    reconnect_failures: u64,
    delay_ms: u64,
) -> u64 {
    if delay_ms == 0 {
        return 0;
    }

    let jitter_window_ms = (delay_ms / 2).clamp(1_000, INGEST_RECONNECT_JITTER_MAX_MS);
    deterministic_reconnect_hash(&config.camera_name, reconnect_failures) % (jitter_window_ms + 1)
}

fn deterministic_reconnect_hash(camera_name: &str, reconnect_failures: u64) -> u64 {
    let mut hash = 14_695_981_039_346_656_037_u64 ^ reconnect_failures;

    for byte in camera_name.as_bytes() {
        hash ^= *byte as u64;
        hash = hash.wrapping_mul(1_099_511_628_211);
    }

    hash
}

fn sleep_or_stopped(shared: &SharedState, duration: Duration) -> bool {
    let deadline = Instant::now() + duration;

    while !shared.stop.load(Ordering::Relaxed) {
        let now = Instant::now();
        if now >= deadline {
            return true;
        }

        thread::sleep((deadline - now).min(Duration::from_millis(250)));
    }

    false
}

fn run_ingest_once(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String> {
    if matches!(config.output_mode, IngestOutputMode::StaticImageLive) {
        let path = static_image_live_source_path(&config.source)
            .ok_or_else(|| "static_image_source_path_unavailable".to_string())?;
        return run_static_image_live(config, shared, path);
    }

    if matches!(config.output_mode, IngestOutputMode::ArchiveFmp4Direct) {
        if let Some(path) = static_jpeg_source_path(&config.source) {
            return run_static_image_archive(config, shared, path);
        }
    }

    let mut ictx = open_ingest_input(&config, &shared)?;

    if config.output_mode.direct_archive_like() {
        return run_archive_fmp4_direct(config, shared, ictx);
    }

    if matches!(config.output_mode, IngestOutputMode::ArchiveFmp4Discard) {
        return run_archive_fmp4_discard(config, shared, ictx);
    }

    if transcode_audio_to_aac(&config) {
        return Err("aac_audio_transcoding_requires_archive_fmp4_direct".to_string());
    }

    let output_setup_start = Instant::now();
    let (mut octx, output_options) = output_context(&config)?;

    let input_stream_infos = input_stream_infos(&ictx);

    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut generated_durations = vec![1_i64; ictx.nb_streams() as usize];
    let mut generated_next_dts = vec![None; ictx.nb_streams() as usize];
    let mut bitstream_filters = (0..ictx.nb_streams())
        .map(|_| None)
        .collect::<Vec<Option<BitstreamFilter>>>();
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut audio_selected = false;
    let mut selected_video_mapping = None;

    for (ist_index, ist) in ictx.streams().enumerate() {
        if ist.discard() == ffmpeg::Discard::All {
            continue;
        }

        let parameters = ist.parameters();
        let medium = parameters.medium();
        let codec_id = parameters.id();

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] = ingest_generated_duration(
            medium,
            codec_id,
            ist.time_base(),
            ist.avg_frame_rate(),
            ist.rate(),
        );

        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio if copy_audio_stream(&config, codec_id) && !audio_selected => {
                audio_selected = true;
                true
            }
            _ => false,
        };

        if !include {
            continue;
        }

        stream_mapping[ist_index] = ost_index;
        ost_index += 1;

        let mut ost = octx
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("output_stream_create_failed:{e}"))?;

        if medium == media::Type::Audio && codec_id == codec::Id::AAC {
            let filter = BitstreamFilter::aac_adtstoasc(&parameters, ist.time_base())?;
            ost.set_parameters(filter.output_parameters()?);
            bitstream_filters[ist_index] = Some(filter);
        } else {
            ost.set_parameters(parameters);
        }

        set_output_codec_tag(&mut ost, codec_id);

        if medium == media::Type::Video {
            selected_video_mapping =
                Some((ist_index, stream_mapping[ist_index] as usize, codec_id));
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let mut preheader_packets = Vec::new();

    if let Some((video_ist_index, video_ost_index, video_codec_id)) =
        selected_video_mapping.filter(|(_, video_ost_index, video_codec_id)| {
            output_stream_needs_video_header_probe(&octx, *video_ost_index, *video_codec_id)
                .unwrap_or(false)
        })
    {
        probe_output_video_header_before_write(
            &config,
            &shared,
            &mut ictx,
            &input_stream_infos,
            video_ist_index,
            video_ost_index,
            video_codec_id,
            &mut octx,
            &mut preheader_packets,
        )?;
    }

    probe_output_aac_header_before_write(
        &config,
        &shared,
        &mut ictx,
        &input_stream_infos,
        &stream_mapping,
        &mut octx,
        &mut preheader_packets,
    )?;

    let write_header_start = Instant::now();
    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;
    add_elapsed_ns(&shared.stats.write_header_ns, write_header_start);

    let mut timestamp_states = (0..ost_index)
        .map(|_| TimestampState::default())
        .collect::<Vec<_>>();
    let mut pending_packets = (0..ost_index).map(|_| None).collect::<Vec<_>>();

    let mut ingest_result = Ok(());

    for buffered in preheader_packets {
        if let Err(reason) = process_ingest_packet(
            &config,
            &shared,
            &input_stream_infos,
            buffered.ist_index,
            buffered.packet,
            &ist_time_bases,
            &generated_durations,
            &mut generated_next_dts,
            &mut timestamp_states,
            &stream_mapping,
            &mut bitstream_filters,
            &mut pending_packets,
            &mut octx,
        ) {
            ingest_result = Err(reason);
            break;
        }
    }

    loop {
        if ingest_result.is_err() {
            break;
        }

        if shared.stop.load(Ordering::Relaxed) {
            break;
        }

        let input_read_start = Instant::now();
        let input_read_cpu_start = native_stage_cpu_start(&shared.stats);
        let next_packet = match read_input_packet_with_stats(&mut ictx, &shared.stats) {
            Ok(next_packet) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );
                next_packet
            }
            Err(error) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );

                if shared.stop.load(Ordering::Relaxed) {
                    break;
                }

                if retry_recoverable_lossy_input_read_error(&config, &shared, &error) {
                    continue;
                }

                ingest_result = Err(input_read_error_reason(&shared, error));
                break;
            }
        };

        let Some((ist_index, packet)) = next_packet else {
            match retry_hls_playlist_eof(&config, &shared) {
                Ok(true) => continue,
                Ok(false) => {}
                Err(reason) => {
                    ingest_result = Err(reason);
                    break;
                }
            }

            if retry_recoverable_lossy_input_eof(&config, &shared) {
                continue;
            }

            if let Some(reason) = input_eof_reason(&config, &shared) {
                ingest_result = Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(
            &shared,
            info.medium,
            packet.data().map_or(0, |data| data.len()),
        );

        let packet_result = process_ingest_packet(
            &config,
            &shared,
            &input_stream_infos,
            ist_index,
            packet,
            &ist_time_bases,
            &generated_durations,
            &mut generated_next_dts,
            &mut timestamp_states,
            &stream_mapping,
            &mut bitstream_filters,
            &mut pending_packets,
            &mut octx,
        );

        if let Err(reason) = packet_result {
            ingest_result = Err(reason);
            break;
        }
    }

    let stopping = shared.stop.load(Ordering::Relaxed);
    if stopping {
        return Ok(());
    }

    if input_watchdog_aborted(&shared) {
        return Err("input_watchdog_timeout".to_string());
    }

    let finish_start = Instant::now();
    let cleanup_result = finish_output(&mut pending_packets, &mut octx);
    add_elapsed_ns(&shared.stats.finish_ns, finish_start);

    ingest_result.and(cleanup_result)
}

#[allow(clippy::too_many_arguments)]
fn probe_output_video_header_before_write(
    config: &IngestConfig,
    shared: &SharedState,
    ictx: &mut format::context::Input,
    input_stream_infos: &[InputStreamInfo],
    video_ist_index: usize,
    video_ost_index: usize,
    video_codec_id: codec::Id,
    octx: &mut format::context::Output,
    preheader_packets: &mut Vec<BufferedPacket>,
) -> Result<(), String> {
    let (input_time_base, input_parameters) = {
        let input_stream = ictx
            .stream(video_ist_index)
            .ok_or_else(|| "video_header_probe_input_stream_missing".to_string())?;

        (input_stream.time_base(), input_stream.parameters())
    };
    let mut working_parameters = output_stream_parameters(octx, video_ost_index)?;
    let mut extractor =
        BitstreamFilter::extract_extradata(&working_parameters, input_time_base).ok();
    let mut decoder = maybe_open_video_header_decoder(&input_parameters);
    let mut video_packets = 0usize;
    let scan_start = Instant::now();

    while preheader_packets.len() < VIDEO_HEADER_PROBE_MAX_PACKETS
        && scan_start.elapsed() < VIDEO_HEADER_PROBE_MAX_WAIT
    {
        if output_stream_ready_for_fmp4_header(octx, video_ost_index, video_codec_id)? {
            return Ok(());
        }

        if shared.stop.load(Ordering::Relaxed) {
            return Ok(());
        }

        let input_read_start = Instant::now();
        let input_read_cpu_start = native_stage_cpu_start(&shared.stats);
        let next_packet = match read_input_packet_with_stats(ictx, &shared.stats) {
            Ok(next_packet) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );
                next_packet
            }
            Err(error) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );

                if shared.stop.load(Ordering::Relaxed) {
                    return Ok(());
                }

                if retry_recoverable_lossy_input_read_error(config, shared, &error) {
                    continue;
                }

                return Err(input_read_error_reason(shared, error));
            }
        };

        let Some((ist_index, packet)) = next_packet else {
            match retry_hls_playlist_eof(config, shared) {
                Ok(true) => continue,
                Ok(false) => {}
                Err(reason) => return Err(reason),
            }

            if retry_recoverable_lossy_input_eof(config, shared) {
                continue;
            }

            if let Some(reason) = input_eof_reason(config, shared) {
                return Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(
            shared,
            info.medium,
            packet.data().map_or(0, |data| data.len()),
        );

        if ist_index == video_ist_index {
            video_packets += 1;

            if probe_video_header_parameters_from_packet(
                &mut working_parameters,
                video_codec_id,
                &packet,
                &mut extractor,
                &mut decoder,
            )? {
                apply_output_stream_parameters(
                    octx,
                    video_ost_index,
                    video_codec_id,
                    working_parameters.clone(),
                )?;
            }
        }

        preheader_packets.push(BufferedPacket { ist_index, packet });
    }

    let parameters = output_stream_parameters(octx, video_ost_index)?;
    let diagnostic = codec_parameters_header_diagnostic(&parameters, video_codec_id);

    if video_packets == 0 {
        Err(format!("video_header_probe_no_video_packets:{diagnostic}"))
    } else {
        Err(format!(
            "video_header_probe_incomplete:{diagnostic},packets={video_packets}"
        ))
    }
}

fn run_static_image_archive(
    config: IngestConfig,
    shared: Arc<SharedState>,
    image_path: String,
) -> Result<(), String> {
    let output_setup_start = Instant::now();
    let frame = decode_static_jpeg_frame(&image_path)?;
    store_static_image_metadata(&shared, &frame);
    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let segment_duration = static_image_segment_duration(config.segment_duration);
    let segment_duration_ms = static_image_segment_duration_ms(segment_duration);
    let mut base_decode_time_ms: i64 = 0;

    while !shared.stop.load(Ordering::Relaxed) {
        let segment_deadline = Instant::now() + segment_duration;
        let _fragment_count = write_static_image_segment(
            &config,
            &shared,
            &frame,
            segment_duration,
            base_decode_time_ms,
            0,
        )?;
        base_decode_time_ms = base_decode_time_ms.saturating_add(segment_duration_ms);

        if !sleep_until_or_stopped(&shared, segment_deadline) {
            break;
        }
    }

    Ok(())
}

fn run_static_image_live(
    _config: IngestConfig,
    shared: Arc<SharedState>,
    image_path: String,
) -> Result<(), String> {
    let output_setup_start = Instant::now();
    let frame = decode_static_jpeg_frame(&image_path)?;
    store_static_image_metadata(&shared, &frame);
    count_packet_stats(&shared, media::Type::Video, STATIC_IMAGE_BIT_RATE / 8);
    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    while !shared.stop.load(Ordering::Relaxed) {
        thread::sleep(Duration::from_millis(250));
    }

    Ok(())
}

fn static_image_segment_duration(configured_seconds: f64) -> Duration {
    if configured_seconds.is_finite() && configured_seconds > 0.0 {
        Duration::from_secs_f64(configured_seconds.max(0.1))
    } else {
        Duration::from_secs(4)
    }
}

fn static_image_segment_duration_ms(segment_duration: Duration) -> i64 {
    segment_duration.as_millis().clamp(1, i64::MAX as u128) as i64
}

fn static_image_frame_plan(segment_duration: Duration) -> Vec<(i64, i64)> {
    let duration_ms = static_image_segment_duration_ms(segment_duration);
    let interval_ms = duration_ms.min(STATIC_IMAGE_FRAME_INTERVAL_MS).max(1);
    let mut frames = Vec::new();
    let mut packet_time_ms = 0_i64;

    while packet_time_ms < duration_ms {
        let next_packet_time_ms = packet_time_ms.saturating_add(interval_ms).min(duration_ms);
        let packet_duration_ms = next_packet_time_ms.saturating_sub(packet_time_ms).max(1);
        frames.push((packet_time_ms, packet_duration_ms));

        if next_packet_time_ms <= packet_time_ms {
            break;
        }

        packet_time_ms = next_packet_time_ms;
    }

    if frames.is_empty() {
        frames.push((0, duration_ms.max(1)));
    }

    frames
}

fn sleep_until_or_stopped(shared: &SharedState, deadline: Instant) -> bool {
    while !shared.stop.load(Ordering::Relaxed) {
        let now = Instant::now();
        if now >= deadline {
            return true;
        }

        thread::sleep((deadline - now).min(Duration::from_millis(100)));
    }

    false
}

fn write_static_image_segment(
    config: &IngestConfig,
    shared: &Arc<SharedState>,
    frame: &frame::Video,
    segment_duration: Duration,
    base_decode_time_ms: i64,
    fragment_sequence_number: u32,
) -> Result<u32, String> {
    let started_unix_ms = unix_epoch_ms();
    let target = select_archive_target(
        config,
        &shared.stats,
        started_unix_ms,
        Duration::from_secs(10),
    )?;
    ensure_archive_target_parent(shared, &target.volume_id, &target.tmp_path)?;

    let _io_permit = NATIVE_IO_GATEWAY.acquire(
        NativeIoGatewayClass::ArchiveWrite,
        &target.volume_id,
        NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MIN,
        ptr::null(),
    );
    let write_result = write_static_image_segment_file(
        &target.tmp_path,
        &config.camera_name,
        frame,
        segment_duration,
        base_decode_time_ms,
        &shared.stats,
        true,
    );

    let base_decode_time_output_ticks = match write_result {
        Ok(base_decode_time_output_ticks) => base_decode_time_output_ticks,
        Err(reason) => {
            let _ = fs::remove_file(&target.tmp_path);
            return Err(reason);
        }
    };

    let mp4_patch_start = Instant::now();
    let tfdt_patch_start = Instant::now();
    patch_direct_archive_tfdt(&target.tmp_path, &[Some(base_decode_time_output_ticks)])?;
    add_elapsed_ns(&shared.stats.direct_tfdt_patch_ns, tfdt_patch_start);
    let fragment_count =
        patch_direct_archive_mfhd_sequence_with_advice(&target.tmp_path, fragment_sequence_number)?;
    add_elapsed_ns(&shared.stats.direct_mp4_patch_ns, mp4_patch_start);

    if shared.stop.load(Ordering::Relaxed) {
        let _ = fs::remove_file(&target.tmp_path);
        return Ok(fragment_count);
    }

    let rename_start = Instant::now();
    let rename_result = fs::rename(&target.tmp_path, &target.segment_path)
        .map_err(|e| format!("direct_segment_rename_failed:{e}"));
    add_elapsed_ns(&shared.stats.direct_rename_ns, rename_start);
    rename_result?;

    let preview_generated = maybe_generate_archive_preview(
        config,
        &target,
        started_unix_ms,
        &target.segment_path,
        None,
    );

    let commit_start = Instant::now();
    shared
        .stats
        .archive_commit_events
        .fetch_add(1, Ordering::Relaxed);
    let native_actual_committed = segment_commit_archive_target(
        config,
        &target,
        started_unix_ms,
        segment_duration.as_secs_f64().max(0.001),
        None,
        preview_generated.as_ref(),
        None,
    );
    if !native_actual_committed {
        notify_archive_segment_committed(
            config,
            &target,
            started_unix_ms,
            segment_duration.as_secs_f64().max(0.001),
            None,
            preview_generated.as_ref(),
            None,
        );
    }
    add_elapsed_ns(&shared.stats.archive_commit_notify_ns, commit_start);

    Ok(fragment_count)
}

fn build_static_image_fmp4_segment(
    camera_name: &str,
    source: &str,
    segment_duration_seconds: f64,
    base_decode_time_ms: i64,
    fragment_sequence_number: u32,
) -> Result<Vec<u8>, String> {
    let image_path = static_image_live_source_path(source)
        .ok_or_else(|| "static_image_source_path_unavailable".to_string())?;
    let frame = decode_static_jpeg_frame(&image_path)?;
    let segment_duration = static_image_segment_duration(segment_duration_seconds);
    let tmp_path = static_image_temp_path(camera_name, "fmp4");
    let timestamp_plan = license_guard::IngestTimestampPlan::default();
    let stats = IngestStats::new(
        camera_name.to_string(),
        "static-image-hls".to_string(),
        false,
        false,
        AudioCodecMode::Disabled,
        RtspTransport::Tcp,
        false,
        false,
        Vec::new(),
        false,
        IngestOutputMode::StaticImageLive,
        None,
        &timestamp_plan,
        false,
    );

    let write_result = write_static_image_segment_file(
        &tmp_path,
        camera_name,
        &frame,
        segment_duration,
        base_decode_time_ms.max(0),
        &stats,
        false,
    );

    let base_decode_time_output_ticks = match write_result {
        Ok(value) => value,
        Err(reason) => {
            let _ = fs::remove_file(&tmp_path);
            return Err(reason);
        }
    };

    if let Err(reason) =
        patch_direct_archive_tfdt(&tmp_path, &[Some(base_decode_time_output_ticks)])
    {
        let _ = fs::remove_file(&tmp_path);
        return Err(reason);
    }

    if let Err(reason) =
        patch_direct_archive_mfhd_sequence_with_advice(&tmp_path, fragment_sequence_number)
    {
        let _ = fs::remove_file(&tmp_path);
        return Err(reason);
    }

    let data = match fs::read(&tmp_path) {
        Ok(data) => data,
        Err(error) => {
            let _ = fs::remove_file(&tmp_path);
            return Err(format!("static_image_segment_read_failed:{error}"));
        }
    };

    let _ = fs::remove_file(&tmp_path);
    Ok(data)
}

fn static_image_temp_path(camera_name: &str, suffix: &str) -> String {
    let safe_camera = safe_temp_component(camera_name);
    let seq = STATIC_IMAGE_TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir()
        .join(format!(
            "sesame-static-{safe_camera}-{}-{}-{seq}.{}",
            std::process::id(),
            unix_epoch_ms(),
            suffix
        ))
        .to_string_lossy()
        .into_owned()
}

fn safe_temp_component(value: &str) -> String {
    let mut out = value
        .chars()
        .map(|ch| {
            if ch.is_ascii_alphanumeric() || ch == '-' || ch == '_' || ch == '.' {
                ch
            } else {
                '_'
            }
        })
        .take(48)
        .collect::<String>();

    if out.is_empty() {
        out.push_str("camera");
    }

    out
}

fn write_static_image_segment_file(
    tmp_path: &str,
    camera_name: &str,
    frame: &frame::Video,
    segment_duration: Duration,
    base_decode_time_ms: i64,
    stats: &IngestStats,
    broadcast_webrtc: bool,
) -> Result<i64, String> {
    let output_open_start = Instant::now();
    let mut octx =
        format::output_as(tmp_path, "mp4").map_err(|e| format!("direct_output_open_failed:{e}"))?;
    add_elapsed_ns(&stats.direct_output_open_ns, output_open_start);
    let frame_plan = static_image_frame_plan(segment_duration);
    let static_image_gop = frame_plan.len().clamp(1, u32::MAX as usize) as u32;

    let (codec, use_x264_options) = if let Some(codec) = encoder::find_by_name("libx264") {
        (codec, true)
    } else if let Some(codec) = encoder::find(codec::Id::H264) {
        (codec, false)
    } else {
        return Err("h264_encoder_not_found".to_string());
    };

    let global_header = octx.format().flags().contains(format::Flags::GLOBAL_HEADER);
    let output_stream_index;
    let mut encoder = {
        let mut ost = octx
            .add_stream(codec)
            .map_err(|e| format!("static_output_stream_create_failed:{e}"))?;
        output_stream_index = ost.index();

        let mut encoder = codec::context::Context::new_with_codec(codec)
            .encoder()
            .video()
            .map_err(|e| format!("static_encoder_create_failed:{e}"))?;

        ost.set_time_base(STATIC_IMAGE_TIME_BASE);
        encoder.set_width(frame.width());
        encoder.set_height(frame.height());
        encoder.set_format(format::Pixel::YUV420P);
        encoder.set_time_base(STATIC_IMAGE_TIME_BASE);
        encoder.set_frame_rate(Some(STATIC_IMAGE_FRAME_RATE));
        encoder.set_gop(static_image_gop);
        encoder.set_max_b_frames(0);
        encoder.set_bit_rate(STATIC_IMAGE_BIT_RATE);

        if global_header {
            encoder.set_flags(codec::Flags::GLOBAL_HEADER);
        }

        ost.set_parameters(&encoder);
        let opened = if use_x264_options {
            let mut options = Dictionary::new();
            options.set("preset", "ultrafast");
            options.set("tune", "stillimage");
            options.set("crf", "30");
            options.set("repeat_headers", "1");
            encoder
                .open_as_with(codec, options)
                .map_err(|e| format!("static_h264_encoder_open_failed:{e}"))?
        } else {
            encoder
                .open_as(codec)
                .map_err(|e| format!("static_h264_encoder_open_failed:{e}"))?
        };
        ost.set_parameters(&opened);
        set_output_codec_tag(&mut ost, codec::Id::H264);
        opened
    };

    let h264_parameter_sets = h264_encoder_parameter_sets(&encoder);
    let mut output_options = Dictionary::new();
    output_options.set("movflags", DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS);
    output_options.set("flush_packets", "0");
    let write_header_start = Instant::now();
    octx.write_header_with(output_options)
        .map_err(|e| format!("direct_write_header_failed:{e}"))?;
    add_elapsed_ns(&stats.direct_write_header_ns, write_header_start);
    let output_time_base = octx
        .stream(output_stream_index)
        .map(|stream| stream.time_base())
        .ok_or_else(|| "static_output_stream_missing".to_string())?;

    let base_decode_time_output_ticks =
        base_decode_time_ms.rescale(STATIC_IMAGE_TIME_BASE, output_time_base);

    let mut packet_count = 0_usize;
    let mut last_frame = (0_i64, 1_i64);

    for (packet_time_ms, packet_duration_ms) in frame_plan {
        let mut frame = frame.clone();
        // Keep packet timestamps local to this tiny self-initializing MP4. The fMP4
        // fragment timeline is made continuous by patching tfdt after muxing.
        frame.set_pts(Some(packet_time_ms));
        last_frame = (packet_time_ms, packet_duration_ms);

        encoder
            .send_frame(&frame)
            .map_err(|e| format!("static_h264_send_frame_failed:{e}"))?;
        packet_count += drain_static_image_encoder_packets(
            &mut encoder,
            &mut octx,
            output_time_base,
            packet_duration_ms,
            packet_time_ms,
            camera_name,
            &h264_parameter_sets,
            stats,
            broadcast_webrtc,
        )?;
    }

    encoder
        .send_eof()
        .map_err(|e| format!("static_h264_send_eof_failed:{e}"))?;
    packet_count += drain_static_image_encoder_packets(
        &mut encoder,
        &mut octx,
        output_time_base,
        last_frame.1,
        last_frame.0,
        camera_name,
        &h264_parameter_sets,
        stats,
        broadcast_webrtc,
    )?;

    if packet_count == 0 {
        return Err("static_h264_encoder_no_packet".to_string());
    }

    octx.write_trailer()
        .map_err(|e| format!("direct_write_trailer_failed:{e}"))?;

    Ok(base_decode_time_output_ticks)
}

fn drain_static_image_encoder_packets(
    encoder: &mut ffmpeg::codec::encoder::video::Encoder,
    octx: &mut format::context::Output,
    output_time_base: Rational,
    duration_ms: i64,
    packet_time_ms: i64,
    camera_name: &str,
    h264_parameter_sets: &[Vec<u8>],
    stats: &IngestStats,
    broadcast_webrtc: bool,
) -> Result<usize, String> {
    let mut packet_count = 0usize;

    loop {
        let mut packet = Packet::empty();

        match encoder.receive_packet(&mut packet) {
            Ok(()) => {
                let bytes = packet.data().map_or(0, |data| data.len());
                let packet_time_ms = packet.pts().unwrap_or(packet_time_ms);
                if broadcast_webrtc {
                    maybe_broadcast_static_image_webrtc_sample(
                        camera_name,
                        stats,
                        &packet,
                        duration_ms,
                        h264_parameter_sets,
                    );
                }
                packet.set_pts(Some(packet_time_ms));
                packet.set_dts(Some(packet_time_ms));
                packet.set_duration(duration_ms);
                packet.rescale_ts(STATIC_IMAGE_TIME_BASE, output_time_base);
                packet.set_position(-1);
                packet.set_stream(0);
                let write_start = Instant::now();
                write_packet_to_output(&mut packet, octx, false)
                    .map_err(|e| format!("static_h264_packet_write_failed:{e}"))?;
                add_elapsed_ns(&stats.write_packet_ns, write_start);
                count_ingest_packet_stats(stats, media::Type::Video, bytes);
                packet_count += 1;
            }

            Err(ffmpeg::Error::Other {
                errno: ffmpeg::error::EAGAIN,
            })
            | Err(ffmpeg::Error::Eof) => return Ok(packet_count),

            Err(e) => return Err(format!("static_h264_packet_receive_failed:{e}")),
        }
    }
}

fn maybe_broadcast_static_image_webrtc_sample(
    camera_name: &str,
    stats: &IngestStats,
    packet: &ffmpeg::Packet,
    duration_ms: i64,
    h264_parameter_sets: &[Vec<u8>],
) {
    if !webrtc_live::has_any_sessions() || !webrtc_live::has_h264_sessions(camera_name) {
        return;
    }

    let Some(data) = packet.data() else {
        return;
    };

    let Some(sample_data) = h264_sample_bytes(data, h264_parameter_sets, packet.is_key()) else {
        return;
    };

    let _broadcast_timer = elapsed_counter(&stats.webrtc_broadcast_ns);
    let duration = Duration::from_millis(duration_ms.max(1) as u64);
    webrtc_live::broadcast_h264_sample(
        camera_name,
        webrtc_live::WebrtcSample {
            data: sample_data,
            duration,
            keyframe: packet.is_key(),
        },
    );
}

fn static_image_webrtc_samples(source: &str) -> Result<Vec<webrtc_live::WebrtcSample>, String> {
    let image_path = static_image_live_source_path(source)
        .ok_or_else(|| "static_image_source_path_unavailable".to_string())?;
    let frame = decode_static_jpeg_frame(&image_path)?;
    encode_static_image_webrtc_samples(&frame, Duration::from_secs(1))
}

fn encode_static_image_webrtc_samples(
    frame: &frame::Video,
    sample_duration: Duration,
) -> Result<Vec<webrtc_live::WebrtcSample>, String> {
    let frame_plan = static_image_frame_plan(sample_duration);
    let static_image_gop = frame_plan.len().clamp(1, u32::MAX as usize) as u32;
    let (codec, use_x264_options) = if let Some(codec) = encoder::find_by_name("libx264") {
        (codec, true)
    } else if let Some(codec) = encoder::find(codec::Id::H264) {
        (codec, false)
    } else {
        return Err("h264_encoder_not_found".to_string());
    };

    let mut encoder = codec::context::Context::new_with_codec(codec)
        .encoder()
        .video()
        .map_err(|e| format!("static_webrtc_encoder_create_failed:{e}"))?;
    encoder.set_width(frame.width());
    encoder.set_height(frame.height());
    encoder.set_format(format::Pixel::YUV420P);
    encoder.set_time_base(STATIC_IMAGE_TIME_BASE);
    encoder.set_frame_rate(Some(STATIC_IMAGE_FRAME_RATE));
    encoder.set_gop(static_image_gop);
    encoder.set_max_b_frames(0);
    encoder.set_bit_rate(STATIC_IMAGE_BIT_RATE);

    let mut encoder = if use_x264_options {
        let mut options = Dictionary::new();
        options.set("preset", "ultrafast");
        options.set("tune", "stillimage");
        options.set("crf", "30");
        options.set("repeat_headers", "1");
        encoder
            .open_as_with(codec, options)
            .map_err(|e| format!("static_webrtc_h264_encoder_open_failed:{e}"))?
    } else {
        encoder
            .open_as(codec)
            .map_err(|e| format!("static_webrtc_h264_encoder_open_failed:{e}"))?
    };

    let h264_parameter_sets = h264_encoder_parameter_sets(&encoder);
    let mut samples = Vec::new();
    let mut last_frame = (0_i64, 1_i64);

    for (packet_time_ms, packet_duration_ms) in frame_plan {
        let mut frame = frame.clone();
        frame.set_pts(Some(packet_time_ms));
        last_frame = (packet_time_ms, packet_duration_ms);

        encoder
            .send_frame(&frame)
            .map_err(|e| format!("static_webrtc_h264_send_frame_failed:{e}"))?;
        drain_static_image_webrtc_encoder_packets(
            &mut encoder,
            packet_duration_ms,
            packet_time_ms,
            &h264_parameter_sets,
            &mut samples,
        )?;
    }

    encoder
        .send_eof()
        .map_err(|e| format!("static_webrtc_h264_send_eof_failed:{e}"))?;
    drain_static_image_webrtc_encoder_packets(
        &mut encoder,
        last_frame.1,
        last_frame.0,
        &h264_parameter_sets,
        &mut samples,
    )?;

    if samples.is_empty() {
        Err("static_webrtc_h264_encoder_no_packet".to_string())
    } else {
        Ok(samples)
    }
}

fn drain_static_image_webrtc_encoder_packets(
    encoder: &mut ffmpeg::codec::encoder::video::Encoder,
    duration_ms: i64,
    packet_time_ms: i64,
    h264_parameter_sets: &[Vec<u8>],
    samples: &mut Vec<webrtc_live::WebrtcSample>,
) -> Result<(), String> {
    loop {
        let mut packet = Packet::empty();

        match encoder.receive_packet(&mut packet) {
            Ok(()) => {
                let Some(data) = packet.data() else {
                    continue;
                };
                let packet_time_ms = packet.pts().unwrap_or(packet_time_ms);
                let Some(sample_data) =
                    h264_sample_bytes(data, h264_parameter_sets, packet.is_key())
                else {
                    continue;
                };
                let _ = packet_time_ms;

                samples.push(webrtc_live::WebrtcSample {
                    data: sample_data,
                    duration: Duration::from_millis(duration_ms.max(1) as u64),
                    keyframe: packet.is_key(),
                });
            }

            Err(ffmpeg::Error::Other {
                errno: ffmpeg::error::EAGAIN,
            })
            | Err(ffmpeg::Error::Eof) => return Ok(()),

            Err(e) => return Err(format!("static_webrtc_h264_packet_receive_failed:{e}")),
        }
    }
}

fn spawn_static_image_webrtc_sender(
    camera_name: String,
    session_id: String,
    samples: Vec<webrtc_live::WebrtcSample>,
) -> Result<(), String> {
    if samples.is_empty() {
        return Err("static_webrtc_no_samples".to_string());
    }

    let thread_name = format!(
        "static-webrtc-{}",
        safe_temp_component(&camera_name)
            .chars()
            .take(28)
            .collect::<String>()
    );

    thread::Builder::new()
        .name(thread_name)
        .stack_size(NIF_THREAD_STACK_SIZE)
        .spawn(move || {
            let interval = Duration::from_secs(1);

            while webrtc_live::session_active(&camera_name, &session_id) {
                let deadline = Instant::now() + interval;

                for sample in &samples {
                    if !webrtc_live::send_h264_sample_to_session(
                        &camera_name,
                        &session_id,
                        sample.clone(),
                    ) {
                        return;
                    }
                }

                while Instant::now() < deadline {
                    if !webrtc_live::session_active(&camera_name, &session_id) {
                        return;
                    }

                    let now = Instant::now();
                    if now >= deadline {
                        break;
                    }

                    thread::sleep((deadline - now).min(Duration::from_millis(100)));
                }
            }
        })
        .map(|_| ())
        .map_err(|e| format!("static_webrtc_thread_spawn_failed:{e}"))
}

fn decode_static_jpeg_frame(input_path: &str) -> Result<frame::Video, String> {
    let mut ictx =
        format::input(input_path).map_err(|e| format!("static_image_open_failed:{e}"))?;

    let input = ictx
        .streams()
        .best(media::Type::Video)
        .ok_or_else(|| "static_image_no_video_stream".to_string())?;
    let video_stream_index = input.index();

    let mut decoder = codec::context::Context::from_parameters(input.parameters())
        .map_err(|e| format!("static_image_decoder_context_create_failed:{e}"))?
        .decoder()
        .video()
        .map_err(|e| format!("static_image_decoder_open_failed:{e}"))?;

    for (stream, packet) in ictx.packets() {
        if stream.index() != video_stream_index {
            continue;
        }

        decoder
            .send_packet(&packet)
            .map_err(|e| format!("static_image_decode_packet_failed:{e}"))?;

        if let Some(frame) = receive_static_image_frame(&mut decoder)? {
            return Ok(frame);
        }
    }

    decoder
        .send_eof()
        .map_err(|e| format!("static_image_decode_eof_failed:{e}"))?;

    if let Some(frame) = receive_static_image_frame(&mut decoder)? {
        return Ok(frame);
    }

    Err("static_image_no_decoded_frame".to_string())
}

fn receive_static_image_frame(
    decoder: &mut ffmpeg::decoder::Video,
) -> Result<Option<frame::Video>, String> {
    let mut decoded = frame::Video::empty();

    match decoder.receive_frame(&mut decoded) {
        Ok(()) => convert_static_image_frame(&decoded).map(Some),

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        })
        | Err(ffmpeg::Error::Eof) => Ok(None),

        Err(e) => Err(format!("static_image_decode_frame_failed:{e}")),
    }
}

fn convert_static_image_frame(decoded: &frame::Video) -> Result<frame::Video, String> {
    let source_format = decoded.format();
    let source_width = decoded.width();
    let source_height = decoded.height();

    if source_format.descriptor().is_none() {
        return Err("static_image_invalid_pixel_format".to_string());
    }

    let (video_width, video_height) = static_image_video_dimensions(source_width, source_height)?;

    let mut scaler = software::scaling::context::Context::get(
        source_format,
        source_width,
        source_height,
        format::Pixel::YUV420P,
        video_width,
        video_height,
        software::scaling::flag::Flags::BILINEAR,
    )
    .map_err(|e| format!("static_image_scaler_create_failed:{e}"))?;

    let mut converted = frame::Video::empty();

    scaler
        .run(decoded, &mut converted)
        .map_err(|e| format!("static_image_scale_frame_failed:{e}"))?;

    converted.set_pts(Some(0));
    converted.set_color_range(color::Range::MPEG);

    Ok(converted)
}

fn static_image_video_dimensions(
    input_width: u32,
    input_height: u32,
) -> Result<(u32, u32), String> {
    if input_width == 0 || input_height == 0 {
        return Err("static_image_invalid_dimensions".to_string());
    }

    Ok((
        even_video_dimension(input_width),
        even_video_dimension(input_height),
    ))
}

fn even_video_dimension(value: u32) -> u32 {
    let bounded = value.max(2).min(u32::MAX - 1);
    if bounded % 2 == 0 {
        bounded
    } else {
        bounded + 1
    }
}

fn store_static_image_metadata(shared: &Arc<SharedState>, frame: &frame::Video) {
    store_metadata(
        shared,
        IngestMetadata {
            streams: vec![StreamMetadata {
                index: 0,
                codec_type: "video".to_string(),
                codec_name: "h264".to_string(),
                profile: None,
                level: None,
                width: Some(i64::from(frame.width())),
                height: Some(i64::from(frame.height())),
                avg_frame_rate: Some("1/1".to_string()),
                r_frame_rate: Some("1/1".to_string()),
                bit_rate: Some(STATIC_IMAGE_BIT_RATE as i64),
                sample_rate: None,
            }],
            format_bit_rate: Some(STATIC_IMAGE_BIT_RATE as i64),
        },
    );
}

fn run_archive_fmp4_direct(
    config: IngestConfig,
    shared: Arc<SharedState>,
    mut ictx: format::context::Input,
) -> Result<(), String> {
    let output_setup_start = Instant::now();
    let input_stream_infos = input_stream_infos(&ictx);
    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut generated_durations = vec![1_i64; ictx.nb_streams() as usize];
    let mut generated_next_dts = vec![None; ictx.nb_streams() as usize];
    let mut bitstream_filters = (0..ictx.nb_streams())
        .map(|_| None)
        .collect::<Vec<Option<BitstreamFilter>>>();
    let mut audio_transcoders = (0..ictx.nb_streams())
        .map(|_| None)
        .collect::<Vec<Option<AudioAacTranscoder>>>();
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut audio_selected = false;

    for (ist_index, ist) in ictx.streams().enumerate() {
        if ist.discard() == ffmpeg::Discard::All {
            continue;
        }

        let parameters = ist.parameters();
        let medium = parameters.medium();
        let codec_id = parameters.id();

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] = ingest_generated_duration(
            medium,
            codec_id,
            ist.time_base(),
            ist.avg_frame_rate(),
            ist.rate(),
        );

        let transcode_audio =
            medium == media::Type::Audio && transcode_audio_to_aac(&config) && !audio_selected;

        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio if transcode_audio => {
                audio_selected = true;
                true
            }
            media::Type::Audio if copy_audio_stream(&config, codec_id) && !audio_selected => {
                audio_selected = true;
                true
            }
            _ => false,
        };

        if !include {
            continue;
        }

        stream_mapping[ist_index] = ost_index;
        let mapped = ost_index as usize;
        ost_index += 1;

        if transcode_audio {
            audio_transcoders[ist_index] = Some(AudioAacTranscoder::new(&ist, mapped)?);
        } else if medium == media::Type::Audio && codec_id == codec::Id::AAC {
            bitstream_filters[ist_index] = Some(BitstreamFilter::aac_adtstoasc(
                &parameters,
                ist.time_base(),
            )?);
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    let mut output_templates = output_stream_templates(
        &ictx,
        &stream_mapping,
        &bitstream_filters,
        &audio_transcoders,
    )?;
    repair_direct_archive_aac_templates_from_stream_info(
        &input_stream_infos,
        &stream_mapping,
        &mut output_templates,
    )?;
    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let mut timestamp_states = (0..output_templates.len())
        .map(|_| TimestampState::default())
        .collect::<Vec<_>>();
    let mut timeline_state = DirectArchiveTimelineState::new(output_templates.len());
    let mut segment: Option<DirectArchiveSegment> = None;
    let mut ingest_result = Ok(());

    loop {
        if shared.stop.load(Ordering::Relaxed) {
            break;
        }

        let input_read_start = Instant::now();
        let input_read_cpu_start = native_stage_cpu_start(&shared.stats);
        let next_packet = match read_input_packet_with_stats(&mut ictx, &shared.stats) {
            Ok(next_packet) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );
                next_packet
            }
            Err(error) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );

                if shared.stop.load(Ordering::Relaxed) {
                    break;
                }

                if retry_recoverable_lossy_input_read_error(&config, &shared, &error) {
                    continue;
                }

                if hls_playlist_source(&config.source) && input_watchdog_aborted(&shared) {
                    match reopen_hls_direct_archive_input(
                        &config,
                        &shared,
                        &mut segment,
                        &input_stream_infos,
                        &mut ist_time_bases,
                        &mut generated_durations,
                        &mut timeline_state,
                    ) {
                        Ok(reopened) => {
                            ictx = reopened;
                            continue;
                        }
                        Err(reason) => {
                            ingest_result = Err(format!("hls_reopen_failed:{reason}"));
                            break;
                        }
                    }
                }

                ingest_result = Err(input_read_error_reason(&shared, error));
                break;
            }
        };

        let Some((ist_index, packet)) = next_packet else {
            match retry_hls_playlist_eof(&config, &shared) {
                Ok(true) => continue,
                Ok(false) => {}
                Err(reason) => {
                    if hls_playlist_source(&config.source) && reason == "input_watchdog_timeout" {
                        match reopen_hls_direct_archive_input(
                            &config,
                            &shared,
                            &mut segment,
                            &input_stream_infos,
                            &mut ist_time_bases,
                            &mut generated_durations,
                            &mut timeline_state,
                        ) {
                            Ok(reopened) => {
                                ictx = reopened;
                                continue;
                            }
                            Err(reason) => {
                                ingest_result = Err(format!("hls_reopen_failed:{reason}"));
                                break;
                            }
                        }
                    }

                    ingest_result = Err(reason);
                    break;
                }
            }

            if retry_recoverable_lossy_input_eof(&config, &shared) {
                continue;
            }

            if let Some(reason) = input_eof_reason(&config, &shared) {
                ingest_result = Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(
            &shared,
            info.medium,
            packet.data().map_or(0, |data| data.len()),
        );

        let packet_result = process_direct_archive_packet(
            &config,
            &shared,
            &input_stream_infos,
            ist_index,
            packet,
            &ist_time_bases,
            &generated_durations,
            &mut generated_next_dts,
            &stream_mapping,
            &mut bitstream_filters,
            &mut audio_transcoders,
            &mut output_templates,
            &mut timestamp_states,
            &mut timeline_state,
            &mut segment,
        );

        if let Err(reason) = packet_result {
            ingest_result = Err(reason);
            break;
        }

        if hls_direct_archive_segment_stale(&config, segment.as_ref()) {
            match reopen_hls_direct_archive_input(
                &config,
                &shared,
                &mut segment,
                &input_stream_infos,
                &mut ist_time_bases,
                &mut generated_durations,
                &mut timeline_state,
            ) {
                Ok(reopened) => {
                    ictx = reopened;
                    continue;
                }
                Err(reason) => {
                    ingest_result = Err(format!("hls_reopen_failed:{reason}"));
                    break;
                }
            }
        }
    }

    if ingest_result.is_ok() && !shared.stop.load(Ordering::Relaxed) {
        if let Err(reason) = flush_direct_archive_audio_transcoders(
            &config,
            &shared,
            &input_stream_infos,
            &stream_mapping,
            &mut audio_transcoders,
            &mut output_templates,
            &mut timestamp_states,
            &mut timeline_state,
            &mut segment,
        ) {
            ingest_result = Err(reason);
        }
    }

    if let Some(segment) = segment.take() {
        let finish_start = Instant::now();
        let result = close_direct_archive_segment(&config, &shared, segment, &mut timeline_state);
        add_elapsed_ns(&shared.stats.finish_ns, finish_start);

        if ingest_result.is_ok() {
            ingest_result = result;
        }
    }

    ingest_result
}

fn run_archive_fmp4_discard(
    config: IngestConfig,
    shared: Arc<SharedState>,
    mut ictx: format::context::Input,
) -> Result<(), String> {
    let output_setup_start = Instant::now();
    let input_stream_infos = input_stream_infos(&ictx);
    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut generated_durations = vec![1_i64; ictx.nb_streams() as usize];
    let mut generated_next_dts = vec![None; ictx.nb_streams() as usize];
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut audio_selected = false;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let parameters = ist.parameters();
        let medium = parameters.medium();
        let codec_id = parameters.id();

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] = ingest_generated_duration(
            medium,
            codec_id,
            ist.time_base(),
            ist.avg_frame_rate(),
            ist.rate(),
        );

        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio if config.copy_audio && !audio_selected => {
                audio_selected = true;
                true
            }
            _ => false,
        };

        if include {
            stream_mapping[ist_index] = ost_index;
            ost_index += 1;
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let mut timestamp_states = (0..ost_index.max(0) as usize)
        .map(|_| TimestampState::default())
        .collect::<Vec<_>>();
    let mut ingest_result = Ok(());

    loop {
        if shared.stop.load(Ordering::Relaxed) {
            break;
        }

        let input_read_start = Instant::now();
        let input_read_cpu_start = native_stage_cpu_start(&shared.stats);
        let next_packet = match read_input_packet_with_stats(&mut ictx, &shared.stats) {
            Ok(next_packet) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );
                next_packet
            }
            Err(error) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );

                if shared.stop.load(Ordering::Relaxed) {
                    break;
                }

                if retry_recoverable_lossy_input_read_error(&config, &shared, &error) {
                    continue;
                }

                if hls_playlist_source(&config.source) && input_watchdog_aborted(&shared) {
                    match reopen_hls_discard_input(
                        &config,
                        &shared,
                        &mut ist_time_bases,
                        &mut generated_durations,
                    ) {
                        Ok(reopened) => {
                            ictx = reopened;
                            continue;
                        }
                        Err(reason) => {
                            ingest_result = Err(format!("hls_reopen_failed:{reason}"));
                            break;
                        }
                    }
                }

                ingest_result = Err(input_read_error_reason(&shared, error));
                break;
            }
        };

        let Some((ist_index, packet)) = next_packet else {
            match retry_hls_playlist_eof(&config, &shared) {
                Ok(true) => continue,
                Ok(false) => {}
                Err(reason) => {
                    if hls_playlist_source(&config.source) && reason == "input_watchdog_timeout" {
                        match reopen_hls_discard_input(
                            &config,
                            &shared,
                            &mut ist_time_bases,
                            &mut generated_durations,
                        ) {
                            Ok(reopened) => {
                                ictx = reopened;
                                continue;
                            }
                            Err(reason) => {
                                ingest_result = Err(format!("hls_reopen_failed:{reason}"));
                                break;
                            }
                        }
                    }

                    ingest_result = Err(reason);
                    break;
                }
            }

            if retry_recoverable_lossy_input_eof(&config, &shared) {
                continue;
            }

            if let Some(reason) = input_eof_reason(&config, &shared) {
                ingest_result = Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(
            &shared,
            info.medium,
            packet.data().map_or(0, |data| data.len()),
        );

        if let Err(reason) = process_discard_archive_packet(
            &config,
            &shared,
            info,
            ist_index,
            packet,
            &ist_time_bases,
            &generated_durations,
            &mut generated_next_dts,
            &stream_mapping,
            &mut timestamp_states,
        ) {
            ingest_result = Err(reason);
            break;
        }
    }

    ingest_result
}

fn reopen_hls_discard_input(
    config: &IngestConfig,
    shared: &Arc<SharedState>,
    ist_time_bases: &mut [Rational],
    generated_durations: &mut [i64],
) -> Result<format::context::Input, String> {
    thread::sleep(Duration::from_millis(HLS_LIVE_EOF_RETRY_DELAY_MS));

    let ictx = open_ingest_input(config, shared)?;
    let input_stream_infos = input_stream_infos(&ictx);
    refresh_reopened_input_stream_timings(
        &ictx,
        &input_stream_infos,
        ist_time_bases,
        generated_durations,
    )?;

    Ok(ictx)
}

fn reopen_hls_direct_archive_input(
    config: &IngestConfig,
    shared: &Arc<SharedState>,
    segment: &mut Option<DirectArchiveSegment>,
    input_stream_infos: &[InputStreamInfo],
    ist_time_bases: &mut [Rational],
    generated_durations: &mut [i64],
    timeline_state: &mut DirectArchiveTimelineState,
) -> Result<format::context::Input, String> {
    reset_input_watchdog(shared);

    if let Some(closing) = segment.take() {
        let finish_start = Instant::now();
        let result = close_direct_archive_segment(config, shared, closing, timeline_state);
        add_elapsed_ns(&shared.stats.finish_ns, finish_start);
        result?;
    }

    thread::sleep(Duration::from_millis(HLS_LIVE_EOF_RETRY_DELAY_MS));

    let ictx = open_ingest_input(config, shared)?;
    refresh_reopened_input_stream_timings(
        &ictx,
        input_stream_infos,
        ist_time_bases,
        generated_durations,
    )?;

    Ok(ictx)
}

fn hls_direct_archive_segment_stale(
    config: &IngestConfig,
    segment: Option<&DirectArchiveSegment>,
) -> bool {
    let Some(segment) = segment else {
        return false;
    };

    if !hls_playlist_source(&config.source) {
        return false;
    }

    let max_open_seconds = (config.segment_duration * 8.0).max(30.0);
    segment.opened_at.elapsed().as_secs_f64() > max_open_seconds
}

fn input_stream_infos(ictx: &format::context::Input) -> Vec<InputStreamInfo> {
    ictx.streams()
        .map(|stream| input_stream_info(&stream))
        .collect()
}

fn input_stream_info(stream: &ffmpeg::format::stream::Stream<'_>) -> InputStreamInfo {
    let parameters = stream.parameters();
    let medium = parameters.medium();
    let codec_id = parameters.id();
    let audio_sample_rate = if medium == media::Type::Audio {
        unsafe { positive_u32((*parameters.as_ptr()).sample_rate) }
    } else {
        None
    };
    let audio_channels = if medium == media::Type::Audio {
        audio_channels_from_parameters(&parameters)
    } else {
        None
    };

    InputStreamInfo {
        medium,
        codec_id,
        audio_sample_rate,
        audio_channels,
        h264_parameter_sets: h264_parameter_sets(stream),
        hevc_parameter_sets: hevc_parameter_sets(stream),
    }
}

fn refresh_reopened_input_stream_timings(
    ictx: &format::context::Input,
    expected_infos: &[InputStreamInfo],
    ist_time_bases: &mut [Rational],
    generated_durations: &mut [i64],
) -> Result<(), String> {
    if ictx.nb_streams() as usize != expected_infos.len() {
        return Err(format!(
            "hls_reopen_stream_count_changed:{}:{}",
            expected_infos.len(),
            ictx.nb_streams()
        ));
    }

    for (ist_index, ist) in ictx.streams().enumerate() {
        let Some(expected) = expected_infos.get(ist_index) else {
            return Err("hls_reopen_stream_index_missing".to_string());
        };

        let parameters = ist.parameters();
        if parameters.medium() != expected.medium || parameters.id() != expected.codec_id {
            return Err(format!(
                "hls_reopen_stream_changed:{}:{}:{}",
                ist_index,
                codec_type_name(parameters.medium()),
                parameters.id().name()
            ));
        }

        if let Some(time_base) = ist_time_bases.get_mut(ist_index) {
            *time_base = ist.time_base();
        }

        if let Some(duration) = generated_durations.get_mut(ist_index) {
            *duration = ingest_generated_duration(
                expected.medium,
                expected.codec_id,
                ist.time_base(),
                ist.avg_frame_rate(),
                ist.rate(),
            );
        }
    }

    Ok(())
}

fn codec_parameters_dimensions(parameters: &codec::Parameters) -> (Option<u32>, Option<u32>) {
    unsafe {
        let params = parameters.as_ptr();

        if params.is_null() {
            return (None, None);
        }

        (
            positive_u32((*params).width),
            positive_u32((*params).height),
        )
    }
}

fn codec_parameters_extradata_size(parameters: &codec::Parameters) -> usize {
    unsafe {
        let params = parameters.as_ptr();

        if params.is_null() || (*params).extradata.is_null() || (*params).extradata_size <= 0 {
            0
        } else {
            (*params).extradata_size as usize
        }
    }
}

fn codec_parameters_ready_for_fmp4_header(
    parameters: &codec::Parameters,
    codec_id: codec::Id,
) -> bool {
    match codec_id {
        codec::Id::H264 | codec::Id::HEVC => {
            let (width, height) = codec_parameters_dimensions(parameters);

            width.is_some() && height.is_some() && codec_parameters_extradata_size(parameters) > 0
        }
        _other => true,
    }
}

fn codec_parameters_header_diagnostic(
    parameters: &codec::Parameters,
    codec_id: codec::Id,
) -> String {
    let (width, height) = codec_parameters_dimensions(parameters);

    format!(
        "codec={},width={},height={},extradata={}",
        codec_id.name(),
        width
            .map(|value| value.to_string())
            .unwrap_or_else(|| "missing".to_string()),
        height
            .map(|value| value.to_string())
            .unwrap_or_else(|| "missing".to_string()),
        codec_parameters_extradata_size(parameters)
    )
}

fn codec_parameters_hevc_extradata_needs_packet_repair(parameters: &codec::Parameters) -> bool {
    unsafe {
        let params = parameters.as_ptr();

        if params.is_null()
            || (*params).codec_id != codec::Id::HEVC.into()
            || (*params).extradata.is_null()
            || (*params).extradata_size <= 0
        {
            return false;
        }

        let extradata =
            std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);

        hevc_extradata_needs_packet_repair(extradata)
    }
}

fn output_stream_parameters(
    octx: &format::context::Output,
    output_stream_index: usize,
) -> Result<codec::Parameters, String> {
    octx.stream(output_stream_index)
        .map(|stream| stream.parameters())
        .ok_or_else(|| "output_stream_missing".to_string())
}

fn output_stream_ready_for_fmp4_header(
    octx: &format::context::Output,
    output_stream_index: usize,
    codec_id: codec::Id,
) -> Result<bool, String> {
    let parameters = output_stream_parameters(octx, output_stream_index)?;

    Ok(
        codec_parameters_ready_for_fmp4_header(&parameters, codec_id)
            && !codec_parameters_hevc_extradata_needs_packet_repair(&parameters),
    )
}

fn output_stream_needs_video_header_probe(
    octx: &format::context::Output,
    output_stream_index: usize,
    codec_id: codec::Id,
) -> Result<bool, String> {
    Ok(!output_stream_ready_for_fmp4_header(
        octx,
        output_stream_index,
        codec_id,
    )?)
}

fn apply_output_stream_parameters(
    octx: &mut format::context::Output,
    output_stream_index: usize,
    codec_id: codec::Id,
    parameters: codec::Parameters,
) -> Result<(), String> {
    let mut stream = octx
        .stream_mut(output_stream_index)
        .ok_or_else(|| "output_stream_missing".to_string())?;

    stream.set_parameters(parameters);
    set_output_codec_tag(&mut stream, codec_id);
    Ok(())
}

fn probe_output_aac_header_before_write(
    config: &IngestConfig,
    shared: &SharedState,
    ictx: &mut format::context::Input,
    input_stream_infos: &[InputStreamInfo],
    stream_mapping: &[i32],
    octx: &mut format::context::Output,
    preheader_packets: &mut Vec<BufferedPacket>,
) -> Result<(), String> {
    if output_aac_headers_ready(input_stream_infos, stream_mapping, octx)? {
        return Ok(());
    }

    let mut index = 0usize;
    while index < preheader_packets.len() {
        let buffered = &preheader_packets[index];
        maybe_repair_output_aac_header_from_packet(
            input_stream_infos,
            stream_mapping,
            octx,
            buffered.ist_index,
            &buffered.packet,
        )?;

        if output_aac_headers_ready(input_stream_infos, stream_mapping, octx)? {
            return Ok(());
        }

        index += 1;
    }

    let scan_start = Instant::now();
    while preheader_packets.len() < VIDEO_HEADER_PROBE_MAX_PACKETS
        && scan_start.elapsed() < VIDEO_HEADER_PROBE_MAX_WAIT
    {
        if shared.stop.load(Ordering::Relaxed) {
            return Ok(());
        }

        let input_read_start = Instant::now();
        let input_read_cpu_start = native_stage_cpu_start(&shared.stats);
        let next_packet = match read_input_packet_with_stats(ictx, &shared.stats) {
            Ok(next_packet) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );
                next_packet
            }
            Err(error) => {
                add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);
                add_native_stage_cpu_ns(
                    &shared.stats.input_read_thread_cpu_ns,
                    input_read_cpu_start,
                );

                if shared.stop.load(Ordering::Relaxed) {
                    return Ok(());
                }

                if retry_recoverable_lossy_input_read_error(config, shared, &error) {
                    continue;
                }

                return Err(input_read_error_reason(shared, error));
            }
        };

        let Some((ist_index, packet)) = next_packet else {
            match retry_hls_playlist_eof(config, shared) {
                Ok(true) => continue,
                Ok(false) => {}
                Err(reason) => return Err(reason),
            }

            if retry_recoverable_lossy_input_eof(config, shared) {
                continue;
            }

            if let Some(reason) = input_eof_reason(config, shared) {
                return Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(
            shared,
            info.medium,
            packet.data().map_or(0, |data| data.len()),
        );

        maybe_repair_output_aac_header_from_packet(
            input_stream_infos,
            stream_mapping,
            octx,
            ist_index,
            &packet,
        )?;

        preheader_packets.push(BufferedPacket { ist_index, packet });

        if output_aac_headers_ready(input_stream_infos, stream_mapping, octx)? {
            return Ok(());
        }
    }

    Err("aac_header_probe_incomplete".to_string())
}

fn output_aac_headers_ready(
    input_stream_infos: &[InputStreamInfo],
    stream_mapping: &[i32],
    octx: &format::context::Output,
) -> Result<bool, String> {
    for (ist_index, info) in input_stream_infos.iter().enumerate() {
        if info.medium != media::Type::Audio || info.codec_id != codec::Id::AAC {
            continue;
        }

        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
        if mapped < 0 {
            continue;
        }

        let parameters = output_stream_parameters(octx, mapped as usize)?;
        if codec_parameters_extradata_size(&parameters) == 0 {
            return Ok(false);
        }
    }

    Ok(true)
}

fn maybe_repair_output_aac_header_from_packet(
    input_stream_infos: &[InputStreamInfo],
    stream_mapping: &[i32],
    octx: &mut format::context::Output,
    ist_index: usize,
    packet: &ffmpeg::Packet,
) -> Result<bool, String> {
    let Some(info) = input_stream_infos.get(ist_index) else {
        return Ok(false);
    };

    if info.medium != media::Type::Audio || info.codec_id != codec::Id::AAC {
        return Ok(false);
    }

    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
    if mapped < 0 {
        return Ok(false);
    }

    let mut parameters = output_stream_parameters(octx, mapped as usize)?;
    if codec_parameters_extradata_size(&parameters) > 0 {
        return Ok(true);
    }

    let Some(data) = packet.data() else {
        return Ok(false);
    };

    let Some(extradata) = aac_audio_specific_config_from_adts(data) else {
        return Ok(false);
    };

    unsafe {
        replace_codecpar_extradata(parameters.as_mut_ptr(), &extradata)?;
    }

    apply_output_stream_parameters(octx, mapped as usize, info.codec_id, parameters)?;
    Ok(true)
}

fn output_template_ready_for_fmp4_header(template: &OutputStreamTemplate) -> bool {
    codec_parameters_ready_for_fmp4_header(&template.parameters, template.codec_id)
        && !codec_parameters_hevc_extradata_needs_packet_repair(&template.parameters)
}

fn output_template_ready_for_direct_archive_header(template: &OutputStreamTemplate) -> bool {
    output_template_ready_for_fmp4_header(template)
        && (template.codec_id != codec::Id::AAC
            || codec_parameters_extradata_size(&template.parameters) > 0)
}

fn output_templates_ready_for_direct_archive_header(
    output_templates: &[OutputStreamTemplate],
) -> bool {
    output_templates
        .iter()
        .all(output_template_ready_for_direct_archive_header)
}

fn output_template_needs_video_header_probe(template: &OutputStreamTemplate) -> bool {
    !output_template_ready_for_fmp4_header(template)
}

fn maybe_open_video_header_decoder(
    parameters: &codec::Parameters,
) -> Option<ffmpeg::decoder::Video> {
    let mut context = codec::context::Context::from_parameters(parameters.clone()).ok()?;

    unsafe {
        // Header probing is a compatibility path for bad streams. Keep it single-threaded so
        // many broken cameras cannot create a large decoder CPU spike.
        (*context.as_mut_ptr()).thread_count = 1;
    }

    context.decoder().video().ok()
}

fn probe_video_header_parameters_from_packet(
    parameters: &mut codec::Parameters,
    codec_id: codec::Id,
    packet: &ffmpeg::Packet,
    extractor: &mut Option<BitstreamFilter>,
    decoder: &mut Option<ffmpeg::decoder::Video>,
) -> Result<bool, String> {
    let mut changed = false;

    if let Some(data) = packet.data() {
        if codec_id == codec::Id::H264
            && matches!(
                repair_h264_parameters_extradata(parameters, data)?,
                Some(true)
            )
        {
            changed = true;
        }

        if codec_id == codec::Id::HEVC {
            if matches!(
                repair_hevc_parameters_extradata(parameters, data)?,
                Some(true)
            ) {
                changed = true;
            }
        }
    }

    if let Some(filter) = extractor.as_mut() {
        let filter_result = filter
            .filter_packet(packet.clone())
            .and_then(|_| filter.output_parameters());

        match filter_result {
            Ok(candidate) => {
                if merge_video_parameters_from_candidate(parameters, &candidate)? {
                    changed = true;
                }
            }
            Err(_reason) => {
                *extractor = None;
            }
        }
    }

    if let Some(active_decoder) = decoder.as_mut() {
        match active_decoder.send_packet(packet) {
            Ok(()) => {
                while let Some(candidate) = receive_video_header_probe_parameters(active_decoder)? {
                    if merge_video_parameters_from_candidate(parameters, &candidate)? {
                        changed = true;
                    }
                }
            }
            Err(ffmpeg::Error::Other {
                errno: ffmpeg::error::EAGAIN,
            }) => {}
            Err(_reason) => {
                *decoder = None;
            }
        }
    }

    Ok(changed)
}

fn receive_video_header_probe_parameters(
    decoder: &mut ffmpeg::decoder::Video,
) -> Result<Option<codec::Parameters>, String> {
    let mut decoded = frame::Video::empty();

    match decoder.receive_frame(&mut decoded) {
        Ok(()) => {
            let mut parameters = codec::Parameters::new();

            unsafe {
                let result =
                    ffi::avcodec_parameters_from_context(parameters.as_mut_ptr(), decoder.as_ptr());

                if result < 0 {
                    return Err(format_av_error(
                        "video_header_probe_decoder_parameters_failed",
                        result,
                    ));
                }

                let params = parameters.as_mut_ptr();
                if (*params).width <= 0 {
                    (*params).width = decoded.width() as i32;
                }
                if (*params).height <= 0 {
                    (*params).height = decoded.height() as i32;
                }
            }

            Ok(Some(parameters))
        }

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        })
        | Err(ffmpeg::Error::Eof) => Ok(None),

        Err(_reason) => Ok(None),
    }
}

fn merge_video_parameters_from_candidate(
    target: &mut codec::Parameters,
    candidate: &codec::Parameters,
) -> Result<bool, String> {
    unsafe {
        let target_params = target.as_mut_ptr();
        let candidate_params = candidate.as_ptr();

        if target_params.is_null() || candidate_params.is_null() {
            return Ok(false);
        }

        let mut changed = false;

        if (*target_params).width <= 0 && (*candidate_params).width > 0 {
            (*target_params).width = (*candidate_params).width;
            changed = true;
        }

        if (*target_params).height <= 0 && (*candidate_params).height > 0 {
            (*target_params).height = (*candidate_params).height;
            changed = true;
        }

        if (*target_params).format < 0 && (*candidate_params).format >= 0 {
            (*target_params).format = (*candidate_params).format;
            changed = true;
        }

        if (*target_params).profile == ffi::FF_PROFILE_UNKNOWN
            && (*candidate_params).profile != ffi::FF_PROFILE_UNKNOWN
        {
            (*target_params).profile = (*candidate_params).profile;
            changed = true;
        }

        if (*target_params).level < 0 && (*candidate_params).level >= 0 {
            (*target_params).level = (*candidate_params).level;
            changed = true;
        }

        if (*target_params).sample_aspect_ratio.num == 0
            && (*candidate_params).sample_aspect_ratio.num > 0
            && (*candidate_params).sample_aspect_ratio.den > 0
        {
            (*target_params).sample_aspect_ratio = (*candidate_params).sample_aspect_ratio;
            changed = true;
        }

        if !(*candidate_params).extradata.is_null() && (*candidate_params).extradata_size > 0 {
            let candidate_size = (*candidate_params).extradata_size as usize;
            let target_size =
                if (*target_params).extradata.is_null() || (*target_params).extradata_size <= 0 {
                    0
                } else {
                    (*target_params).extradata_size as usize
                };

            if target_size == 0 || candidate_size > target_size {
                let extradata =
                    std::slice::from_raw_parts((*candidate_params).extradata, candidate_size)
                        .to_vec();
                replace_codecpar_extradata(target_params, &extradata)?;
                changed = true;
            }
        }

        Ok(changed)
    }
}

fn merge_codec_extradata_from_candidate(
    target: &mut codec::Parameters,
    candidate: &codec::Parameters,
) -> Result<bool, String> {
    unsafe {
        let target_params = target.as_mut_ptr();
        let candidate_params = candidate.as_ptr();

        if target_params.is_null()
            || candidate_params.is_null()
            || (*target_params).extradata_size > 0
            || (*candidate_params).extradata.is_null()
            || (*candidate_params).extradata_size <= 0
        {
            return Ok(false);
        }

        let extradata = std::slice::from_raw_parts(
            (*candidate_params).extradata,
            (*candidate_params).extradata_size as usize,
        )
        .to_vec();
        replace_codecpar_extradata(target_params, &extradata)?;
        Ok(true)
    }
}

fn output_stream_templates(
    ictx: &format::context::Input,
    stream_mapping: &[i32],
    bitstream_filters: &[Option<BitstreamFilter>],
    audio_transcoders: &[Option<AudioAacTranscoder>],
) -> Result<Vec<OutputStreamTemplate>, String> {
    let mut templates = Vec::new();

    for (ist_index, ist) in ictx.streams().enumerate() {
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

        if mapped < 0 {
            continue;
        }

        let (codec_id, parameters, explicit_time_base) =
            match audio_transcoders.get(ist_index).and_then(Option::as_ref) {
                Some(transcoder) => (
                    codec::Id::AAC,
                    transcoder.output_parameters.clone(),
                    Some(transcoder.output_time_base),
                ),
                None => {
                    let parameters = match bitstream_filters.get(ist_index).and_then(Option::as_ref)
                    {
                        Some(filter) => filter.output_parameters()?,
                        None => ist.parameters().clone(),
                    };

                    (ist.parameters().id(), parameters, None)
                }
            };
        let time_base = explicit_time_base
            .or_else(|| copied_audio_output_time_base(parameters.medium(), codec_id, &parameters));

        templates.push(OutputStreamTemplate {
            mapped: mapped as usize,
            codec_id,
            parameters,
            time_base,
        });
    }

    templates.sort_by_key(|template| template.mapped);
    Ok(templates)
}

fn copied_audio_output_time_base(
    medium: media::Type,
    codec_id: codec::Id,
    parameters: &codec::Parameters,
) -> Option<Rational> {
    if medium != media::Type::Audio || codec_id != codec::Id::AAC {
        return None;
    }

    let sample_rate = unsafe { positive_u32((*parameters.as_ptr()).sample_rate) }?;
    let sample_rate = i32::try_from(sample_rate).ok()?;
    Some(Rational(1, sample_rate))
}

#[allow(clippy::too_many_arguments)]
fn process_direct_archive_packet(
    config: &IngestConfig,
    shared: &SharedState,
    input_stream_infos: &[InputStreamInfo],
    ist_index: usize,
    mut packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    generated_next_dts: &mut [Option<i64>],
    stream_mapping: &[i32],
    bitstream_filters: &mut [Option<BitstreamFilter>],
    audio_transcoders: &mut [Option<AudioAacTranscoder>],
    output_templates: &mut [OutputStreamTemplate],
    timestamp_states: &mut [TimestampState],
    timeline_state: &mut DirectArchiveTimelineState,
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    let _process_timer = elapsed_counter(&shared.stats.packet_process_ns);
    let _process_cpu_timer =
        native_stage_cpu_counter(&shared.stats.packet_process_thread_cpu_ns, &shared.stats);
    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
    let info = input_stream_infos
        .get(ist_index)
        .ok_or_else(|| "input_stream_info_missing".to_string())?;

    if mapped < 0 {
        {
            let _webrtc_sample_timer =
                elapsed_counter(&shared.stats.direct_packet_webrtc_sample_ns);
            maybe_broadcast_webrtc_sample(
                config,
                &shared.stats,
                info,
                &packet,
                ist_time_bases[ist_index],
                generated_durations[ist_index],
            );
        }
        shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
        return Ok(());
    }

    {
        let _timestamp_fill_timer = elapsed_counter(&shared.stats.direct_packet_timestamp_fill_ns);
        fill_missing_input_timestamps(
            &mut packet,
            &mut generated_next_dts[ist_index],
            generated_durations[ist_index],
        );
    }
    {
        let _webrtc_sample_timer = elapsed_counter(&shared.stats.direct_packet_webrtc_sample_ns);
        maybe_broadcast_webrtc_sample(
            config,
            &shared.stats,
            info,
            &packet,
            ist_time_bases[ist_index],
            generated_durations[ist_index],
        );
    }

    if let Some(transcoder) = audio_transcoders
        .get_mut(ist_index)
        .and_then(Option::as_mut)
    {
        let output_time_base = transcoder.output_time_base;
        let generated_duration = transcoder.generated_duration;
        let encoded_packets = match {
            let _transcode_timer = elapsed_counter(&shared.stats.audio_transcode_ns);
            transcoder.transcode_packet(packet, ist_time_bases[ist_index])
        } {
            Ok(packets) => packets,
            Err(reason) if recoverable_audio_transcode_error(config, info, &reason) => {
                record_recoverable_audio_transcode_drop(&shared.stats);
                return Ok(());
            }
            Err(reason) => return Err(reason),
        };

        for packet in encoded_packets {
            write_direct_archive_packet_with_time_base(
                config,
                shared,
                info,
                mapped as usize,
                packet,
                output_time_base,
                generated_duration,
                output_templates,
                timestamp_states,
                timeline_state,
                segment,
            )?;
        }

        return Ok(());
    }

    {
        let _template_repair_timer =
            elapsed_counter(&shared.stats.direct_packet_template_repair_ns);
        repair_direct_archive_aac_template_from_packet(
            info,
            mapped as usize,
            &packet,
            output_templates,
        )?;
    }

    if let Some(filter) = bitstream_filters
        .get_mut(ist_index)
        .and_then(Option::as_mut)
    {
        let filtered_packets = match {
            let _filter_timer = elapsed_counter(&shared.stats.bitstream_filter_ns);
            filter.filter_packet(packet)
        } {
            Ok(packets) => packets,
            Err(reason) if recoverable_audio_bitstream_filter_error(config, info, &reason) => {
                record_recoverable_audio_bitstream_filter_drop(&shared.stats);
                return Ok(());
            }
            Err(reason) => return Err(reason),
        };
        {
            let _template_repair_timer =
                elapsed_counter(&shared.stats.direct_packet_template_repair_ns);
            repair_direct_archive_aac_template_from_filter(
                info,
                mapped as usize,
                filter,
                output_templates,
            )?;
        }

        for packet in filtered_packets {
            write_direct_archive_packet(
                config,
                shared,
                info,
                ist_index,
                mapped as usize,
                packet,
                ist_time_bases,
                generated_durations,
                output_templates,
                timestamp_states,
                timeline_state,
                segment,
            )?;
        }

        return Ok(());
    }

    write_direct_archive_packet(
        config,
        shared,
        info,
        ist_index,
        mapped as usize,
        packet,
        ist_time_bases,
        generated_durations,
        output_templates,
        timestamp_states,
        timeline_state,
        segment,
    )
}

#[allow(clippy::too_many_arguments)]
fn flush_direct_archive_audio_transcoders(
    config: &IngestConfig,
    shared: &SharedState,
    input_stream_infos: &[InputStreamInfo],
    stream_mapping: &[i32],
    audio_transcoders: &mut [Option<AudioAacTranscoder>],
    output_templates: &mut [OutputStreamTemplate],
    timestamp_states: &mut [TimestampState],
    timeline_state: &mut DirectArchiveTimelineState,
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    for (ist_index, transcoder) in audio_transcoders.iter_mut().enumerate() {
        let Some(transcoder) = transcoder.as_mut() else {
            continue;
        };
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
        if mapped < 0 {
            continue;
        }
        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        let output_time_base = transcoder.output_time_base;
        let generated_duration = transcoder.generated_duration;
        let packets = {
            let _transcode_timer = elapsed_counter(&shared.stats.audio_transcode_ns);
            transcoder.flush()?
        };

        for packet in packets {
            write_direct_archive_packet_with_time_base(
                config,
                shared,
                info,
                mapped as usize,
                packet,
                output_time_base,
                generated_duration,
                output_templates,
                timestamp_states,
                timeline_state,
                segment,
            )?;
        }
    }

    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn write_direct_archive_packet(
    config: &IngestConfig,
    shared: &SharedState,
    info: &InputStreamInfo,
    ist_index: usize,
    mapped: usize,
    packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    output_templates: &mut [OutputStreamTemplate],
    timestamp_states: &mut [TimestampState],
    timeline_state: &mut DirectArchiveTimelineState,
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    write_direct_archive_packet_with_time_base(
        config,
        shared,
        info,
        mapped,
        packet,
        ist_time_bases[ist_index],
        generated_durations[ist_index],
        output_templates,
        timestamp_states,
        timeline_state,
        segment,
    )
}

#[allow(clippy::too_many_arguments)]
fn write_direct_archive_packet_with_time_base(
    config: &IngestConfig,
    shared: &SharedState,
    info: &InputStreamInfo,
    mapped: usize,
    mut packet: ffmpeg::Packet,
    input_time_base: Rational,
    generated_duration: i64,
    output_templates: &mut [OutputStreamTemplate],
    timestamp_states: &mut [TimestampState],
    timeline_state: &mut DirectArchiveTimelineState,
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    if segment.is_none() && !(info.medium == media::Type::Video && packet.is_key()) {
        shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
        return Ok(());
    }

    if segment.is_none() {
        let video_template_ready = if info.medium == media::Type::Video && packet.is_key() {
            let _template_repair_timer =
                elapsed_counter(&shared.stats.direct_packet_template_repair_ns);
            repair_direct_archive_video_template_from_keyframe(
                info,
                mapped,
                &packet,
                input_time_base,
                output_templates,
            )?
        } else {
            true
        };

        if !video_template_ready {
            shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
            return Ok(());
        }

        let header_ready = {
            let _header_ready_timer =
                elapsed_counter(&shared.stats.direct_packet_header_ready_check_ns);
            output_templates_ready_for_direct_archive_header(output_templates)
        };
        if !header_ready {
            shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
            return Ok(());
        }

        let hevc_repair_packet = {
            let _hevc_probe_timer = elapsed_counter(&shared.stats.direct_packet_hevc_probe_ns);
            if info.medium == media::Type::Video
                && info.codec_id == codec::Id::HEVC
                && packet.is_key()
            {
                packet.data().map(|data| (mapped, data))
            } else {
                None
            }
        };

        *segment = match open_direct_archive_segment(
            config,
            shared,
            output_templates,
            hevc_repair_packet,
            timeline_state.mux_mode,
        ) {
            Ok(segment) => Some(segment),
            Err(reason) if direct_archive_segment_drop_error(&reason) => {
                timeline_state.last_segment_received_at = None;
                return Ok(());
            }
            Err(reason) => return Err(reason),
        };
    } else if {
        let _rotate_check_timer = elapsed_counter(&shared.stats.direct_packet_rotate_check_ns);
        should_rotate_direct_archive_segment(config, info, &packet, segment.as_ref())
    } {
        if let Some(closing) = segment.take() {
            let finish_start = Instant::now();
            close_direct_archive_segment(config, shared, closing, timeline_state)?;
            add_elapsed_ns(&shared.stats.finish_ns, finish_start);
        }

        let video_template_ready = if info.medium == media::Type::Video && packet.is_key() {
            let _template_repair_timer =
                elapsed_counter(&shared.stats.direct_packet_template_repair_ns);
            repair_direct_archive_video_template_from_keyframe(
                info,
                mapped,
                &packet,
                input_time_base,
                output_templates,
            )?
        } else {
            true
        };

        if !video_template_ready {
            shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
            return Ok(());
        }

        let header_ready = {
            let _header_ready_timer =
                elapsed_counter(&shared.stats.direct_packet_header_ready_check_ns);
            output_templates_ready_for_direct_archive_header(output_templates)
        };
        if !header_ready {
            shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
            return Ok(());
        }

        let hevc_repair_packet = {
            let _hevc_probe_timer = elapsed_counter(&shared.stats.direct_packet_hevc_probe_ns);
            if info.medium == media::Type::Video
                && info.codec_id == codec::Id::HEVC
                && packet.is_key()
            {
                packet.data().map(|data| (mapped, data))
            } else {
                None
            }
        };

        *segment = match open_direct_archive_segment(
            config,
            shared,
            output_templates,
            hevc_repair_packet,
            timeline_state.mux_mode,
        ) {
            Ok(segment) => Some(segment),
            Err(reason) if direct_archive_segment_drop_error(&reason) => {
                timeline_state.last_segment_received_at = None;
                return Ok(());
            }
            Err(reason) => return Err(reason),
        };
    }

    let (result, aborted_reason, dropped_bytes) = {
        let Some(segment) = segment.as_mut() else {
            return Err("direct_archive_segment_not_open".to_string());
        };

        // `open_direct_archive_segment/4` captures finalized output time bases
        // immediately after `write_header_with/1`. Looking the stream up through
        // FFmpeg again for every packet is pure hot-path overhead on 900+ native
        // ingest threads, and the value is not expected to change while the segment
        // is open.
        let output_time_base = segment
            .output_time_bases
            .get(mapped)
            .copied()
            .ok_or_else(|| "output_time_base_missing".to_string())?;
        // Keep the stricter sample-duration guard scoped to video. Applying it to
        // copied AAC would collapse 1024-sample frames to near-zero duration and
        // create a different A/V timeline drift.
        let max_sample_duration = segment
            .max_sample_durations
            .get(mapped)
            .copied()
            .flatten()
            .or_else(|| {
                direct_archive_stream_max_sample_duration_ticks(
                    info.medium,
                    info.codec_id,
                    output_time_base,
                )
            });
        let max_duration_multiplier = if max_sample_duration.is_some() {
            DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER
        } else {
            SANE_DURATION_MAX_MULTIPLIER
        };

        let timestamp_start = Instant::now();
        let original_duration = packet.duration();
        packet.rescale_ts(input_time_base, output_time_base);
        normalize_packet_duration_with_limits(
            &mut packet,
            input_time_base,
            output_time_base,
            generated_duration,
            max_duration_multiplier,
            max_sample_duration,
        );
        packet.set_position(-1);
        packet.set_stream(mapped);
        // Continuous RTSP inputs sometimes emit large RTP/DTS jumps inside an
        // otherwise healthy live stream. Let missing packets create archive gaps,
        // but do not encode those jumps as huge sample durations inside one HLS
        // segment; browsers and VLC then hold the first frame for tens of seconds.
        let previous_dts = timestamp_states[mapped].last_dts;
        normalize_packet_timestamps(
            &mut packet,
            &mut timestamp_states[mapped],
            &config.timestamp_plan,
            true,
        );
        let monotonic_repaired = force_monotonic_direct_archive_timestamps(
            &mut packet,
            &mut timestamp_states[mapped],
            previous_dts,
            max_sample_duration,
        );
        if max_sample_duration.is_some()
            && (monotonic_repaired || packet.duration() != original_duration)
        {
            segment.video_timeline_repair_observed = true;
        }
        update_direct_archive_duration(segment, mapped, &packet, output_time_base);
        rebase_direct_archive_packet_for_movenc(&mut packet, &segment.stream_start_ticks, mapped);
        add_elapsed_ns(&shared.stats.timestamp_normalize_ns, timestamp_start);

        let write_start = Instant::now();
        let mux_start = Instant::now();
        let mux_pending_packet_count = segment.pending_packets.len();
        let mux_mode_before = segment.mux_mode;
        let cpu_start = if direct_output_write_cpu_profile_enabled(
            shared
                .stats
                .direct_output_write_calls
                .load(Ordering::Relaxed)
                .saturating_add(1),
        ) {
            thread_cpu_time_ns()
        } else {
            None
        };
        let result = write_direct_archive_packet_with_reorder(
            packet,
            mapped,
            &segment.output_time_bases,
            &segment.max_sample_durations,
            &segment.stream_priorities,
            &mut segment.pending_packets,
            &mut segment.ready_packets,
            &mut segment.ready_serial,
            &mut segment.ready_streams_seen,
            &mut segment.mux_mode,
            segment.output.context_mut(),
            &shared.stats,
            &mut segment.last_mux_dts_by_stream,
            &mut segment.last_mux_duration_by_stream,
            &mut segment.mux_dts_history_by_stream,
            max_duration_multiplier,
            max_sample_duration,
        );
        let mux_bucket = direct_archive_mux_bucket(
            mux_pending_packet_count,
            mapped,
            mux_mode_before,
            segment.mux_mode,
        );
        timeline_state.mux_mode = segment.mux_mode;
        let mux_elapsed_ns = duration_to_ns(mux_start.elapsed());
        shared
            .stats
            .direct_reorder_ns
            .fetch_add(mux_elapsed_ns, Ordering::Relaxed);
        add_direct_archive_mux_bucket_ns(&shared.stats, mux_bucket, mux_elapsed_ns);
        if let (Some(start), Some(finish)) = (cpu_start, thread_cpu_time_ns()) {
            add_direct_archive_mux_bucket_cpu_ns(
                &shared.stats,
                mux_bucket,
                finish.saturating_sub(start),
            );
        }
        add_elapsed_ns(&shared.stats.write_packet_ns, write_start);
        (
            result,
            segment.output.aborted_reason(),
            segment.output.file_position().unwrap_or(0),
        )
    };

    if let Some(aborted_reason) = aborted_reason {
        shared
            .stats
            .direct_archive_dropped_segments
            .fetch_add(1, Ordering::Relaxed);
        shared
            .stats
            .direct_archive_dropped_bytes
            .fetch_add(dropped_bytes, Ordering::Relaxed);
        if let Some(dropped) = segment.take() {
            discard_direct_archive_segment(dropped);
        }
        // The dropped wall span is a legal archive GAP: reset the wall-duration anchor so
        // the NEXT committed segment is not stretched across it by the wall-duration
        // override (which would record an inflated range overlapping the following
        // segment and slow-motion the repaired video).
        timeline_state.last_segment_received_at = None;
        eprintln!(
            "native direct archive segment dropped camera={} reason={} bytes={}",
            config.camera_name, aborted_reason, dropped_bytes
        );
        return Ok(());
    }

    result
}

fn repair_direct_archive_aac_template_from_packet(
    info: &InputStreamInfo,
    mapped: usize,
    packet: &ffmpeg::Packet,
    output_templates: &mut [OutputStreamTemplate],
) -> Result<bool, String> {
    if info.medium != media::Type::Audio || info.codec_id != codec::Id::AAC {
        return Ok(true);
    }

    let Some(template) = output_templates
        .iter_mut()
        .find(|template| template.mapped == mapped)
    else {
        return Err("direct_archive_output_template_missing".to_string());
    };

    if codec_parameters_extradata_size(&template.parameters) > 0 {
        return Ok(true);
    }

    let Some(data) = packet.data() else {
        return Ok(false);
    };

    let Some(extradata) = aac_audio_specific_config_from_adts(data) else {
        return repair_direct_archive_aac_template_from_stream_info(info, mapped, output_templates);
    };

    unsafe {
        replace_codecpar_extradata(template.parameters.as_mut_ptr(), &extradata)?;
    }

    Ok(true)
}

#[allow(clippy::too_many_arguments)]
fn process_discard_archive_packet(
    config: &IngestConfig,
    shared: &SharedState,
    info: &InputStreamInfo,
    ist_index: usize,
    mut packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    generated_next_dts: &mut [Option<i64>],
    stream_mapping: &[i32],
    timestamp_states: &mut [TimestampState],
) -> Result<(), String> {
    let _process_timer = elapsed_counter(&shared.stats.packet_process_ns);
    let _process_cpu_timer =
        native_stage_cpu_counter(&shared.stats.packet_process_thread_cpu_ns, &shared.stats);
    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

    if mapped < 0 {
        maybe_broadcast_webrtc_sample(
            config,
            &shared.stats,
            info,
            &packet,
            ist_time_bases[ist_index],
            generated_durations[ist_index],
        );
        shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
        return Ok(());
    }

    fill_missing_input_timestamps(
        &mut packet,
        &mut generated_next_dts[ist_index],
        generated_durations[ist_index],
    );
    maybe_broadcast_webrtc_sample(
        config,
        &shared.stats,
        info,
        &packet,
        ist_time_bases[ist_index],
        generated_durations[ist_index],
    );

    let mapped = mapped as usize;
    let timestamp_state = timestamp_states
        .get_mut(mapped)
        .ok_or_else(|| "discard_timestamp_state_missing".to_string())?;
    let timestamp_start = Instant::now();
    normalize_packet_duration(
        &mut packet,
        ist_time_bases[ist_index],
        ist_time_bases[ist_index],
        generated_durations[ist_index],
    );
    packet.set_position(-1);
    packet.set_stream(mapped);
    let previous_dts = timestamp_state.last_dts;
    normalize_packet_timestamps(&mut packet, timestamp_state, &config.timestamp_plan, true);
    force_monotonic_direct_archive_timestamps(&mut packet, timestamp_state, previous_dts, None);
    add_elapsed_ns(&shared.stats.timestamp_normalize_ns, timestamp_start);

    Ok(())
}

fn repair_direct_archive_aac_templates_from_stream_info(
    input_stream_infos: &[InputStreamInfo],
    stream_mapping: &[i32],
    output_templates: &mut [OutputStreamTemplate],
) -> Result<(), String> {
    for (ist_index, info) in input_stream_infos.iter().enumerate() {
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

        if mapped >= 0 {
            repair_direct_archive_aac_template_from_stream_info(
                info,
                mapped as usize,
                output_templates,
            )?;
        }
    }

    Ok(())
}

fn repair_direct_archive_aac_template_from_stream_info(
    info: &InputStreamInfo,
    mapped: usize,
    output_templates: &mut [OutputStreamTemplate],
) -> Result<bool, String> {
    if info.medium != media::Type::Audio || info.codec_id != codec::Id::AAC {
        return Ok(true);
    }

    let Some(template) = output_templates
        .iter_mut()
        .find(|template| template.mapped == mapped)
    else {
        return Err("direct_archive_output_template_missing".to_string());
    };

    if codec_parameters_extradata_size(&template.parameters) > 0 {
        return Ok(true);
    }

    let Some(extradata) = aac_audio_specific_config_from_parameters(&template.parameters)
        .or_else(|| aac_audio_specific_config_from_stream_info(info))
    else {
        return Ok(false);
    };

    unsafe {
        replace_codecpar_extradata(template.parameters.as_mut_ptr(), &extradata)?;
    }

    Ok(true)
}

fn repair_direct_archive_aac_template_from_filter(
    info: &InputStreamInfo,
    mapped: usize,
    filter: &BitstreamFilter,
    output_templates: &mut [OutputStreamTemplate],
) -> Result<bool, String> {
    if info.medium != media::Type::Audio || info.codec_id != codec::Id::AAC {
        return Ok(true);
    }

    let Some(template) = output_templates
        .iter_mut()
        .find(|template| template.mapped == mapped)
    else {
        return Err("direct_archive_output_template_missing".to_string());
    };

    if codec_parameters_extradata_size(&template.parameters) > 0 {
        return Ok(true);
    }

    let candidate = filter.output_parameters()?;

    if merge_codec_extradata_from_candidate(&mut template.parameters, &candidate)? {
        return Ok(true);
    }

    let Some(extradata) = aac_audio_specific_config_from_parameters(&candidate)
        .or_else(|| aac_audio_specific_config_from_stream_info(info))
    else {
        return Ok(false);
    };

    unsafe {
        replace_codecpar_extradata(template.parameters.as_mut_ptr(), &extradata)?;
    }

    Ok(true)
}

fn repair_direct_archive_video_template_from_keyframe(
    info: &InputStreamInfo,
    mapped: usize,
    packet: &ffmpeg::Packet,
    input_time_base: Rational,
    output_templates: &mut [OutputStreamTemplate],
) -> Result<bool, String> {
    let Some(template) = output_templates
        .iter_mut()
        .find(|template| template.mapped == mapped)
    else {
        return Err("direct_archive_output_template_missing".to_string());
    };

    if !output_template_needs_video_header_probe(template) {
        return Ok(true);
    }

    let mut extractor =
        BitstreamFilter::extract_extradata(&template.parameters, input_time_base).ok();
    let mut decoder = maybe_open_video_header_decoder(&template.parameters);

    let _changed = probe_video_header_parameters_from_packet(
        &mut template.parameters,
        info.codec_id,
        packet,
        &mut extractor,
        &mut decoder,
    )?;

    Ok(output_template_ready_for_fmp4_header(template))
}

fn direct_archive_segment_duration_ms(segment_duration_seconds: f64) -> u64 {
    if segment_duration_seconds.is_finite() && segment_duration_seconds > 0.0 {
        (segment_duration_seconds * 1000.0)
            .round()
            .clamp(1.0, u64::MAX as f64) as u64
    } else {
        4_000
    }
}

fn direct_archive_camera_jitter_ms(camera_name: &str, jitter_window_ms: u64) -> u64 {
    if jitter_window_ms == 0 {
        return 0;
    }

    u64::from(crc32fast::hash(camera_name.as_bytes())) % jitter_window_ms
}

fn direct_archive_next_segment_boundary_ms(
    started_unix_ms: u64,
    segment_duration_ms: u64,
    phase_ms: u64,
) -> u64 {
    let duration_ms = segment_duration_ms.max(1);
    let phase_ms = phase_ms % duration_ms;
    let position_ms = started_unix_ms % duration_ms;
    let delay_ms = if phase_ms >= position_ms {
        phase_ms - position_ms
    } else {
        duration_ms - (position_ms - phase_ms)
    };

    started_unix_ms.saturating_add(delay_ms)
}

fn direct_archive_segment_rotate_after(
    config: &IngestConfig,
    opened_at: Instant,
    started_unix_ms: u64,
    segment_duration_seconds: f64,
) -> Instant {
    let duration_ms = direct_archive_segment_duration_ms(segment_duration_seconds);
    let jitter_window_ms = direct_archive_segment_close_jitter_window_ms().min(duration_ms);
    let rotate_delay_ms = if jitter_window_ms == 0 {
        duration_ms
    } else {
        let phase_ms = direct_archive_camera_jitter_ms(&config.camera_name, jitter_window_ms);
        direct_archive_segment_rotate_delay_ms(started_unix_ms, duration_ms, phase_ms)
    };

    opened_at
        .checked_add(Duration::from_millis(rotate_delay_ms))
        .unwrap_or(opened_at)
}

fn direct_archive_segment_rotate_delay_ms(
    started_unix_ms: u64,
    segment_duration_ms: u64,
    phase_ms: u64,
) -> u64 {
    let duration_ms = segment_duration_ms.max(1);
    let boundary_ms =
        direct_archive_next_segment_boundary_ms(started_unix_ms, duration_ms, phase_ms);
    let mut delay_ms = boundary_ms.saturating_sub(started_unix_ms);

    // If the stream starts just before its phase boundary, closing immediately
    // would produce a tiny transition segment. Use the next phase in that one
    // case; once a stream is aligned, the next boundary is normally almost a
    // full segment away.
    if delay_ms < duration_ms / 2 {
        delay_ms = delay_ms.saturating_add(duration_ms);
    }

    delay_ms.max(1)
}

fn should_rotate_direct_archive_segment(
    _config: &IngestConfig,
    info: &InputStreamInfo,
    packet: &ffmpeg::Packet,
    segment: Option<&DirectArchiveSegment>,
) -> bool {
    let Some(segment) = segment else {
        return false;
    };

    info.medium == media::Type::Video && packet.is_key() && Instant::now() >= segment.rotate_after
}

fn open_direct_archive_segment(
    config: &IngestConfig,
    shared: &SharedState,
    output_templates: &[OutputStreamTemplate],
    hevc_repair_packet: Option<(usize, &[u8])>,
    mux_mode: DirectArchiveMuxMode,
) -> Result<DirectArchiveSegment, String> {
    let _open_timer = elapsed_counter(&shared.stats.direct_segment_open_ns);
    shared
        .stats
        .direct_segment_opens
        .fetch_add(1, Ordering::Relaxed);
    shared
        .stats
        .direct_mux_mode
        .store(mux_mode.as_usize(), Ordering::Relaxed);
    let started_unix_ms = unix_epoch_ms();
    let target = select_archive_target(
        config,
        &shared.stats,
        started_unix_ms,
        Duration::from_secs(10),
    )?;
    if !target.memory_avio {
        ensure_archive_target_parent(shared, &target.volume_id, &target.tmp_path)?;
    }

    let output_open_start = Instant::now();
    let mut output = if target.memory_avio {
        direct_archive_output_as_memory(&target.segment_path, "mp4", &shared.stats)?
    } else {
        direct_archive_output_as(
            &target.tmp_path,
            &target.volume_id,
            &config.camera_name,
            "mp4",
            &shared.stats,
        )?
    };
    add_elapsed_ns(&shared.stats.direct_output_open_ns, output_open_start);

    for template in output_templates {
        let mut ost = output
            .context_mut()
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("direct_output_stream_create_failed:{e}"))?;
        ost.set_parameters(template.parameters.clone());
        if let Some(time_base) = template.time_base {
            ost.set_time_base(time_base);
        }
        set_output_codec_tag(&mut ost, template.codec_id);
    }

    if let Some((output_stream_index, packet_data)) = hevc_repair_packet {
        if output_hevc_extradata_needs_packet_repair(output.context_mut(), output_stream_index)
            .unwrap_or(false)
        {
            let _ = repair_output_hevc_extradata(
                output.context_mut(),
                output_stream_index,
                packet_data,
            )?;
        }
    }

    let mut output_options = Dictionary::new();
    output_options.set("movflags", direct_archive_mp4_fragment_mode().movflags());
    // Packets are DTS-reordered before direct writes below. Keep AAC payload
    // close to matching video samples for Apple HLS clients, but avoid
    // packet-by-packet fragment interleave: on some RTSP inputs movenc then
    // collapses video sample durations to 1 tick.
    output_options.set("frag_interleave", "2");
    output_options.set("flush_packets", "0");
    let write_header_start = Instant::now();
    let write_header_error = {
        let result = output.context_mut().write_header_with(output_options);
        result.err()
    };
    if let Some(error) = write_header_error {
        if let Some(aborted_reason) = output.aborted_reason() {
            let dropped_bytes = output.file_position().unwrap_or(0);
            shared
                .stats
                .direct_archive_dropped_segments
                .fetch_add(1, Ordering::Relaxed);
            shared
                .stats
                .direct_archive_dropped_bytes
                .fetch_add(dropped_bytes, Ordering::Relaxed);
            eprintln!(
                "native direct archive segment dropped camera={} reason={} bytes={} header_error={}",
                config.camera_name, aborted_reason, dropped_bytes, error
            );
            drop(output);
            if !target.memory_avio {
                let _ = fs::remove_file(&target.tmp_path);
            }
            return Err(format!("direct_archive_segment_dropped:{aborted_reason}"));
        }

        // Non-abort header failures also leave a just-created tmp file behind; it is
        // garbage either way.
        drop(output);
        if !target.memory_avio {
            let _ = fs::remove_file(&target.tmp_path);
        }
        return Err(format!("direct_write_header_failed:{error}"));
    }
    add_elapsed_ns(&shared.stats.direct_write_header_ns, write_header_start);

    // Resolve the cap from the finalized output stream as well as the input
    // metadata. Some cameras/probes report shaky stream metadata, but movenc
    // ultimately uses the output stream time base when it derives fMP4 sample
    // durations from DTS deltas.
    let mut max_sample_durations = (0..output_templates.len())
        .map(|_| None)
        .collect::<Vec<_>>();
    let mut output_time_bases = (0..output_templates.len())
        .map(|_| Rational(1, 1))
        .collect::<Vec<_>>();
    let mut stream_priorities = vec![2; output_templates.len()];
    for template in output_templates {
        if let Some(stream) = output.context_mut().stream(template.mapped) {
            output_time_bases[template.mapped] = stream.time_base();
            max_sample_durations[template.mapped] = direct_archive_stream_max_sample_duration_ticks(
                template.parameters.medium(),
                template.codec_id,
                stream.time_base(),
            );
            stream_priorities[template.mapped] =
                direct_archive_reorder_stream_priority(template.parameters.medium());
        }
    }

    let opened_at = Instant::now();
    let rotate_after = direct_archive_segment_rotate_after(
        config,
        opened_at,
        started_unix_ms,
        config.segment_duration,
    );

    Ok(DirectArchiveSegment {
        target,
        output,
        pending_packets: (0..output_templates.len()).map(|_| None).collect(),
        mux_mode,
        ready_packets: BinaryHeap::new(),
        ready_serial: 0,
        ready_streams_seen: vec![false; output_templates.len()],
        stream_priorities,
        output_time_bases,
        max_sample_durations,
        video_timeline_repair_observed: false,
        stream_start_ticks: (0..output_templates.len()).map(|_| None).collect(),
        last_mux_dts_by_stream: (0..output_templates.len()).map(|_| None).collect(),
        last_mux_duration_by_stream: (0..output_templates.len()).map(|_| None).collect(),
        mux_dts_history_by_stream: vec![Vec::new(); output_templates.len()],
        opened_at,
        rotate_after,
        started_unix_ms,
        duration_seconds: 0.0,
    })
}

fn close_direct_archive_segment(
    config: &IngestConfig,
    shared: &SharedState,
    mut segment: DirectArchiveSegment,
    timeline_state: &mut DirectArchiveTimelineState,
) -> Result<(), String> {
    let segment_received_at = Instant::now();
    let _close_timer = elapsed_counter(&shared.stats.direct_segment_close_ns);
    if should_discard_direct_archive_segment(shared) {
        discard_direct_archive_segment(segment);
        return Ok(());
    }

    {
        let mux_start = Instant::now();
        let mux_bucket = direct_archive_mux_bucket(
            segment.pending_packets.len(),
            0,
            segment.mux_mode,
            segment.mux_mode,
        );
        let cpu_start = if direct_output_write_cpu_profile_enabled(
            shared
                .stats
                .direct_output_write_calls
                .load(Ordering::Relaxed)
                .saturating_add(1),
        ) {
            thread_cpu_time_ns()
        } else {
            None
        };
        let flush_result = match segment.mux_mode {
            DirectArchiveMuxMode::Fast => flush_direct_archive_fast_packets(
                &mut segment.pending_packets,
                &mut segment.ready_packets,
                &mut segment.ready_serial,
                &mut segment.ready_streams_seen,
                &segment.stream_priorities,
                &segment.output_time_bases,
                &segment.max_sample_durations,
                segment.output.context_mut(),
                &shared.stats,
                &mut segment.last_mux_dts_by_stream,
                &mut segment.last_mux_duration_by_stream,
                &mut segment.mux_dts_history_by_stream,
                mux_bucket,
            ),
            DirectArchiveMuxMode::ReorderFallback => flush_direct_archive_reorder(
                &mut segment.pending_packets,
                &mut segment.ready_packets,
                &mut segment.ready_serial,
                &mut segment.ready_streams_seen,
                &segment.stream_priorities,
                &segment.output_time_bases,
                &segment.max_sample_durations,
                segment.output.context_mut(),
                &shared.stats,
                &mut segment.last_mux_dts_by_stream,
                &mut segment.last_mux_duration_by_stream,
                &mut segment.mux_dts_history_by_stream,
            ),
        };
        if let Err(error) = flush_result {
            if let Some(aborted_reason) = segment.output.aborted_reason() {
                let dropped_bytes = segment.output.file_position().unwrap_or(0);
                shared
                    .stats
                    .direct_archive_dropped_segments
                    .fetch_add(1, Ordering::Relaxed);
                shared
                    .stats
                    .direct_archive_dropped_bytes
                    .fetch_add(dropped_bytes, Ordering::Relaxed);
                eprintln!(
                    "native direct archive segment dropped camera={} reason={} bytes={} flush_error={}",
                    config.camera_name, aborted_reason, dropped_bytes, error
                );
                discard_direct_archive_segment(segment);
                // Same as the packet-path drop: the gap must not be bridged by the
                // wall-duration override on the next commit.
                timeline_state.last_segment_received_at = None;
                return Ok(());
            }

            return Err(error);
        }
        let mux_elapsed_ns = duration_to_ns(mux_start.elapsed());
        shared
            .stats
            .direct_reorder_ns
            .fetch_add(mux_elapsed_ns, Ordering::Relaxed);
        add_direct_archive_mux_bucket_ns(&shared.stats, mux_bucket, mux_elapsed_ns);
        if let (Some(start), Some(finish)) = (cpu_start, thread_cpu_time_ns()) {
            add_direct_archive_mux_bucket_cpu_ns(
                &shared.stats,
                mux_bucket,
                finish.saturating_sub(start),
            );
        }
    }

    if should_discard_direct_archive_segment(shared) {
        discard_direct_archive_segment(segment);
        return Ok(());
    }

    if let Err(reason) = validate_direct_archive_segment_before_trailer(&segment) {
        discard_direct_archive_segment(segment);
        return Err(reason);
    }

    let (repair_mode, _) = direct_archive_effective_video_timeline_repair_mode(
        config.direct_video_timeline_repair_mode_override,
    );
    if let Some(wall_duration_seconds) = direct_archive_wall_duration_override_seconds(
        timeline_state,
        repair_mode,
        segment_received_at,
        segment.duration_seconds,
    ) {
        segment.duration_seconds = wall_duration_seconds;
        segment.video_timeline_repair_observed = true;
    }

    let trailer_start = Instant::now();
    if let Err(error) = segment.output.context_mut().write_trailer() {
        if let Some(aborted_reason) = segment.output.aborted_reason() {
            let dropped_bytes = segment.output.file_position().unwrap_or(0);
            shared
                .stats
                .direct_archive_dropped_segments
                .fetch_add(1, Ordering::Relaxed);
            shared
                .stats
                .direct_archive_dropped_bytes
                .fetch_add(dropped_bytes, Ordering::Relaxed);
            eprintln!(
                "native direct archive segment dropped camera={} reason={} bytes={} trailer_error={}",
                config.camera_name, aborted_reason, dropped_bytes, error
            );
            discard_direct_archive_segment(segment);
            // Same as the packet-path drop: the gap must not be bridged by the
            // wall-duration override on the next commit.
            timeline_state.last_segment_received_at = None;
            return Ok(());
        }

        return Err(format!("direct_write_trailer_failed:{error}"));
    }
    add_elapsed_ns(&shared.stats.direct_write_trailer_ns, trailer_start);
    segment.output.flush();
    if let Some(aborted_reason) = segment.output.aborted_reason() {
        let dropped_bytes = segment.output.file_position().unwrap_or(0);
        shared
            .stats
            .direct_archive_dropped_segments
            .fetch_add(1, Ordering::Relaxed);
        shared
            .stats
            .direct_archive_dropped_bytes
            .fetch_add(dropped_bytes, Ordering::Relaxed);
        eprintln!(
            "native direct archive segment dropped camera={} reason={} bytes={} phase=flush",
            config.camera_name, aborted_reason, dropped_bytes
        );
        discard_direct_archive_segment(segment);
        // Same as the packet-path drop: the gap must not be bridged by the
        // wall-duration override on the next commit.
        timeline_state.last_segment_received_at = None;
        return Ok(());
    }

    let mp4_metadata_capture = if segment.target.memory_avio {
        None
    } else {
        segment.output.take_mp4_metadata_capture()
    };
    let mp4_info;
    let mut memory_payload = None;

    if segment.target.memory_avio {
        let mp4_patch_start = Instant::now();
        if segment.video_timeline_repair_observed {
            shared
                .stats
                .direct_video_timeline_repair_signals
                .fetch_add(1, Ordering::Relaxed);
        }
        let mut payload = segment
            .output
            .take_memory_payload()
            .ok_or_else(|| "direct_memory_payload_unavailable".to_string())?;
        if direct_archive_video_timeline_repair_needed(
            repair_mode,
            &segment.max_sample_durations,
            segment.video_timeline_repair_observed,
        ) {
            shared
                .stats
                .direct_video_timeline_repair_runs
                .fetch_add(1, Ordering::Relaxed);
            let video_patch_start = Instant::now();
            patch_direct_archive_video_timeline_memory(
                &mut payload,
                &segment.max_sample_durations,
                segment.duration_seconds,
            )?;
            add_elapsed_ns(
                &shared.stats.direct_video_timeline_patch_ns,
                video_patch_start,
            );
        } else if direct_archive_video_timeline_has_caps(&segment.max_sample_durations) {
            shared
                .stats
                .direct_video_timeline_repair_skipped
                .fetch_add(1, Ordering::Relaxed);
        }
        let continuous_patch_start = Instant::now();
        mp4_info = patch_direct_archive_continuous_timeline_memory(&mut payload, timeline_state)?;
        add_elapsed_ns(
            &shared.stats.direct_continuous_timeline_patch_ns,
            continuous_patch_start,
        );
        add_elapsed_ns(&shared.stats.direct_mp4_patch_ns, mp4_patch_start);

        if config.output_mode.archive_temp_only() {
            drop(segment);
            return Ok(());
        }

        if should_discard_direct_archive_segment(shared) {
            drop(segment);
            return Ok(());
        }

        memory_payload = Some(payload);
    } else {
        let _permit = direct_archive_close_gateway_permit(config, shared, &segment);

        let mp4_patch_start = Instant::now();
        if segment.video_timeline_repair_observed {
            shared
                .stats
                .direct_video_timeline_repair_signals
                .fetch_add(1, Ordering::Relaxed);
        }
        let repair_video_timeline = direct_archive_video_timeline_repair_needed(
            repair_mode,
            &segment.max_sample_durations,
            segment.video_timeline_repair_observed,
        );
        if repair_video_timeline {
            shared
                .stats
                .direct_video_timeline_repair_runs
                .fetch_add(1, Ordering::Relaxed);
        } else if direct_archive_video_timeline_has_caps(&segment.max_sample_durations) {
            shared
                .stats
                .direct_video_timeline_repair_skipped
                .fetch_add(1, Ordering::Relaxed);
        }

        let captured_patch_result = if let Some(capture) = mp4_metadata_capture.as_ref() {
            match patch_direct_archive_captured_metadata(
                &segment.target.tmp_path,
                capture,
                repair_video_timeline,
                &segment.max_sample_durations,
                segment.duration_seconds,
                timeline_state,
                &shared.stats,
            ) {
                Ok(result) => Some(result),
                Err(error) if error.starts_with("direct_mp4_metadata_patch_") => {
                    return Err(error);
                }
                Err(_error) => {
                    shared
                        .stats
                        .direct_mp4_metadata_capture_fallbacks
                        .fetch_add(1, Ordering::Relaxed);
                    None
                }
            }
        } else {
            None
        };

        if let Some((captured_mp4_info, next_timeline_state)) = captured_patch_result {
            mp4_info = captured_mp4_info;
            *timeline_state = next_timeline_state;
        } else {
            if repair_video_timeline {
                let video_patch_start = Instant::now();
                patch_direct_archive_video_timeline_inner(
                    &segment.target.tmp_path,
                    &segment.max_sample_durations,
                    segment.duration_seconds,
                    false,
                )?;
                add_elapsed_ns(
                    &shared.stats.direct_video_timeline_patch_ns,
                    video_patch_start,
                );
            }
            let continuous_patch_start = Instant::now();
            mp4_info = patch_direct_archive_continuous_timeline_inner(
                &segment.target.tmp_path,
                timeline_state,
                false,
            )?;
            add_elapsed_ns(
                &shared.stats.direct_continuous_timeline_patch_ns,
                continuous_patch_start,
            );
        }
        add_elapsed_ns(&shared.stats.direct_mp4_patch_ns, mp4_patch_start);

        if config.output_mode.archive_temp_only() {
            drop(segment);
            return Ok(());
        }

        if should_discard_direct_archive_segment(shared) {
            drop(_permit);
            discard_direct_archive_segment(segment);
            return Ok(());
        }

        let rename_start = Instant::now();
        let rename_result = fs::rename(&segment.target.tmp_path, &segment.target.segment_path)
            .map_err(|e| format!("direct_segment_rename_failed:{e}"));
        add_elapsed_ns(&shared.stats.direct_rename_ns, rename_start);
        rename_result?;
        drop(_permit);
    }
    if !segment.target.memory_avio {
        if direct_archive_writeback_pipeline_enabled() {
            // Stage 1 for THIS segment (all data touches, including the mp4 patches on the
            // tmp path, happened before the rename): async writeback kick, never blocks.
            if let Ok(file) = fs::File::open(&segment.target.segment_path) {
                writeback_kick_range(&file, 0, 0);
                shared
                    .stats
                    .direct_writeback_kicks
                    .fetch_add(1, Ordering::Relaxed);
            }
            // Stage 2 for the PREVIOUS segment: its kick ran a full segment interval ago,
            // so waiting for writeback completion is ~free on a healthy volume and honest
            // bounded back-pressure on a lagging one; only then DONTNEED actually releases
            // the (now clean) pages.
            if let Some(prev_path) = timeline_state.writeback_prev_segment_path.take() {
                if let Ok(file) = fs::File::open(&prev_path) {
                    let wait_start = Instant::now();
                    writeback_wait_file(&file);
                    let wait_ns = duration_to_ns(wait_start.elapsed());
                    shared
                        .stats
                        .direct_writeback_waits
                        .fetch_add(1, Ordering::Relaxed);
                    shared
                        .stats
                        .direct_writeback_wait_ns
                        .fetch_add(wait_ns, Ordering::Relaxed);
                    advise_file_dontneed(&file);
                }
            }
            timeline_state.writeback_prev_segment_path = Some(segment.target.segment_path.clone());
        } else {
            advise_path_dontneed(&segment.target.segment_path);
        }
    }

    let duration = if segment.duration_seconds > 0.0 {
        segment.duration_seconds
    } else {
        segment.opened_at.elapsed().as_secs_f64()
    }
    .max(0.001);
    let preview_generated = maybe_generate_archive_preview(
        config,
        &segment.target,
        segment.started_unix_ms,
        &segment.target.segment_path,
        memory_payload.as_deref(),
    );
    let commit_start = Instant::now();
    shared
        .stats
        .archive_commit_events
        .fetch_add(1, Ordering::Relaxed);
    let native_actual_committed = if native_segment_commit_supported(config, &segment.target) {
        segment_commit_archive_target(
            config,
            &segment.target,
            segment.started_unix_ms,
            duration,
            Some(&mp4_info),
            preview_generated.as_ref(),
            memory_payload.take(),
        )
    } else {
        false
    };

    if !native_actual_committed {
        notify_archive_segment_committed(
            config,
            &segment.target,
            segment.started_unix_ms,
            duration,
            Some(&mp4_info),
            preview_generated.as_ref(),
            memory_payload.take(),
        );
    }
    add_elapsed_ns(&shared.stats.archive_commit_notify_ns, commit_start);
    Ok(())
}

fn should_discard_direct_archive_segment(shared: &SharedState) -> bool {
    shared.stop.load(Ordering::Relaxed) || input_watchdog_aborted(shared)
}

fn direct_archive_segment_drop_error(reason: &str) -> bool {
    reason.starts_with("direct_archive_segment_dropped:")
}

fn direct_archive_wall_duration_override_seconds(
    timeline_state: &mut DirectArchiveTimelineState,
    repair_mode: DirectArchiveVideoTimelineRepairMode,
    received_at: Instant,
    media_duration_seconds: f64,
) -> Option<f64> {
    let previous_received_at = timeline_state
        .last_segment_received_at
        .replace(received_at)?;
    if repair_mode == DirectArchiveVideoTimelineRepairMode::Off {
        return None;
    }

    let wall_duration_seconds = received_at
        .checked_duration_since(previous_received_at)?
        .as_secs_f64();
    if !wall_duration_seconds.is_finite() || wall_duration_seconds <= 0.0 {
        return None;
    }
    if !media_duration_seconds.is_finite() || media_duration_seconds <= 0.0 {
        return None;
    }

    if media_duration_seconds > wall_duration_seconds * DIRECT_ARCHIVE_WALL_DURATION_MAX_RATIO
        || media_duration_seconds < wall_duration_seconds * DIRECT_ARCHIVE_WALL_DURATION_MIN_RATIO
    {
        Some(wall_duration_seconds.max(0.001))
    } else {
        None
    }
}

fn direct_archive_video_timeline_has_caps(max_sample_durations: &[Option<i64>]) -> bool {
    max_sample_durations.iter().any(Option::is_some)
}

fn direct_archive_video_timeline_repair_needed(
    mode: DirectArchiveVideoTimelineRepairMode,
    max_sample_durations: &[Option<i64>],
    repair_observed: bool,
) -> bool {
    let has_caps = direct_archive_video_timeline_has_caps(max_sample_durations);

    match mode {
        DirectArchiveVideoTimelineRepairMode::Always => has_caps,
        DirectArchiveVideoTimelineRepairMode::Off => false,
        DirectArchiveVideoTimelineRepairMode::Auto => has_caps && repair_observed,
    }
}

fn native_io_gateway_archive_commit_bytes() -> usize {
    NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_BYTES
}

fn native_io_gateway_preview_write_bytes(source_segment_path: &str) -> usize {
    fs::metadata(source_segment_path)
        .map(|metadata| metadata.len().min(usize::MAX as u64) as usize)
        .unwrap_or(NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MIN)
        .clamp(
            NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MIN,
            NATIVE_IO_GATEWAY_PREVIEW_WRITE_BYTES_MAX,
        )
}

fn preview_archive_write_gateway_permit(
    volume_id: &str,
    source_segment_path: &str,
) -> Option<NativeIoGatewayPermit<'static>> {
    preview_file_gateway_permit("mp4", volume_id, source_segment_path)
}

fn preview_file_gateway_permit(
    format: &str,
    volume_id: &str,
    source_segment_path: &str,
) -> Option<NativeIoGatewayPermit<'static>> {
    let class = match format {
        "jpg" => NativeIoGatewayClass::PreviewJpeg,
        _other => NativeIoGatewayClass::ArchiveWrite,
    };

    // Reachable both from NIF export paths and ingest preview generation;
    // bounded (fail-open) keeps the NIF side from wedging a scheduler.
    native_io_gateway_bounded_acquire(
        class,
        volume_id,
        native_io_gateway_preview_write_bytes(source_segment_path),
        ptr::null(),
    )
}

fn direct_archive_close_gateway_permit<'a>(
    config: &IngestConfig,
    shared: &'a SharedState,
    segment: &DirectArchiveSegment,
) -> Option<NativeIoGatewayPermit<'a>> {
    if !direct_archive_close_uses_archive_commit_gateway(config.output_mode) {
        return None;
    }

    Some(NATIVE_IO_GATEWAY.acquire(
        NativeIoGatewayClass::ArchiveCommit,
        &segment.target.volume_id,
        native_io_gateway_archive_commit_bytes(),
        &shared.stats as *const IngestStats,
    ))
}

fn direct_archive_close_uses_archive_commit_gateway(output_mode: IngestOutputMode) -> bool {
    // Live-buffer segments are short-lived and not durable archive commits.
    // Closing them through the archive_commit gateway lane lets no-archive
    // streams compete with real archive finalization. Keep this path direct;
    // memory AVIO already bypasses file close work earlier in this function.
    !matches!(output_mode, IngestOutputMode::ArchiveFmp4LiveBuffer)
}

fn discard_direct_archive_segment(segment: DirectArchiveSegment) {
    if segment.target.memory_avio {
        drop(segment);
        return;
    }

    let tmp_path = segment.target.tmp_path.clone();
    drop(segment);
    let _ = fs::remove_file(tmp_path);
}

fn validate_direct_archive_segment_before_trailer(
    segment: &DirectArchiveSegment,
) -> Result<(), String> {
    validate_direct_archive_trailer_state(
        segment.pending_packets.iter().any(Option::is_some),
        !segment.ready_packets.is_empty(),
        &segment.last_mux_dts_by_stream,
        &segment.last_mux_duration_by_stream,
        &segment.mux_dts_history_by_stream,
        &segment.max_sample_durations,
    )
}

fn validate_direct_archive_trailer_state(
    has_pending_packets: bool,
    has_ready_packets: bool,
    last_mux_dts_by_stream: &[Option<i64>],
    last_mux_duration_by_stream: &[Option<i64>],
    mux_dts_history_by_stream: &[Vec<DirectArchiveMuxSample>],
    max_sample_durations: &[Option<i64>],
) -> Result<(), String> {
    if has_pending_packets || has_ready_packets {
        return Err("direct_archive_movenc_trailer_guard_unflushed_packets".to_string());
    }

    for (stream, last_dts) in last_mux_dts_by_stream.iter().enumerate() {
        let Some(last_dts) = *last_dts else {
            continue;
        };

        let max_duration = max_sample_durations.get(stream).copied().flatten();
        let duration = last_mux_duration_by_stream
            .get(stream)
            .copied()
            .flatten()
            .unwrap_or(1);
        let duration = direct_archive_movenc_safe_duration(duration, max_duration);

        if last_dts < 0 {
            return Err(format!(
                "direct_archive_movenc_trailer_guard_negative_dts:stream={stream}:dts={last_dts}"
            ));
        }

        if last_dts > i64::MAX.saturating_sub(duration) {
            return Err(format!(
                "direct_archive_movenc_trailer_guard_overflow:stream={stream}:dts={last_dts}:duration={duration}"
            ));
        }
    }

    validate_direct_archive_mux_dts_history(mux_dts_history_by_stream)?;

    Ok(())
}

fn validate_direct_archive_mux_dts_history(
    mux_dts_history_by_stream: &[Vec<DirectArchiveMuxSample>],
) -> Result<(), String> {
    for (stream, history) in mux_dts_history_by_stream.iter().enumerate() {
        let mut previous: Option<DirectArchiveMuxSample> = None;

        for current in history.iter().copied() {
            if current.dts < 0 {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_negative_cluster_dts:stream={stream}:dts={}",
                    current.dts
                ));
            }

            if current.duration < 1 {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_bad_cluster_duration:stream={stream}:dts={}:duration={}",
                    current.dts, current.duration
                ));
            }

            if current.duration > DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_cluster_duration_overflow:stream={stream}:dts={}:duration={}",
                    current.dts, current.duration
                ));
            }

            if current.dts > i64::MAX.saturating_sub(current.duration) {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_cluster_next_dts_overflow:stream={stream}:dts={}:duration={}",
                    current.dts, current.duration
                ));
            }

            let Some(previous_sample) = previous else {
                previous = Some(current);
                continue;
            };

            if current.dts < previous_sample.dts {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_non_monotonic_cluster:stream={stream}:previous={}:current={}",
                    previous_sample.dts, current.dts
                ));
            }

            let previous_next_dts = previous_sample.dts.saturating_add(previous_sample.duration);
            if current.dts < previous_next_dts {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_overlapping_cluster:stream={stream}:previous={}:previous_duration={}:previous_next={}:current={}",
                    previous_sample.dts, previous_sample.duration, previous_next_dts, current.dts
                ));
            }

            let cluster_gap = current.dts.saturating_sub(previous_sample.dts);
            if cluster_gap > DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS {
                return Err(format!(
                    "direct_archive_movenc_trailer_guard_cluster_gap_overflow:stream={stream}:previous={}:current={}:duration={cluster_gap}",
                    previous_sample.dts, current.dts
                ));
            }

            previous = Some(current);
        }
    }

    Ok(())
}

fn update_direct_archive_duration(
    segment: &mut DirectArchiveSegment,
    stream_index: usize,
    packet: &ffmpeg::Packet,
    time_base: Rational,
) {
    let Some(seconds) = direct_archive_packet_elapsed_seconds(
        &mut segment.stream_start_ticks,
        stream_index,
        packet,
        time_base,
    ) else {
        return;
    };

    if seconds > segment.duration_seconds {
        segment.duration_seconds = seconds;
    }
}

fn direct_archive_packet_elapsed_seconds(
    stream_start_ticks: &mut [Option<i64>],
    stream_index: usize,
    packet: &ffmpeg::Packet,
    time_base: Rational,
) -> Option<f64> {
    let timestamp = packet.dts().or_else(|| packet.pts())?;
    let stream_start = stream_start_ticks.get_mut(stream_index)?;
    let start_ticks = *stream_start.get_or_insert(timestamp);
    let duration = packet.duration().max(0);
    let end_ticks = timestamp.saturating_add(duration);
    let elapsed_ticks = end_ticks.saturating_sub(start_ticks);
    let numerator = i64::from(time_base.0).max(1) as f64;
    let denominator = i64::from(time_base.1).max(1) as f64;
    let seconds = elapsed_ticks as f64 * numerator / denominator;

    if seconds.is_finite() {
        Some(seconds)
    } else {
        None
    }
}

fn rebase_direct_archive_packet_for_movenc(
    packet: &mut ffmpeg::Packet,
    stream_start_ticks: &[Option<i64>],
    stream_index: usize,
) {
    let Some(Some(start_ticks)) = stream_start_ticks.get(stream_index) else {
        return;
    };

    let dts = packet
        .dts()
        .map(|dts| dts.saturating_sub(*start_ticks).max(0));
    if let Some(dts) = dts {
        packet.set_dts(Some(dts));
    }

    let pts_floor = dts.unwrap_or(0);
    if let Some(pts) = packet.pts() {
        packet.set_pts(Some(pts.saturating_sub(*start_ticks).max(pts_floor)));
    }
}

fn patch_direct_archive_tfdt(
    path: &str,
    stream_start_ticks: &[Option<i64>],
) -> Result<DirectArchiveMp4Info, String> {
    patch_direct_archive_tfdt_inner(path, stream_start_ticks, false)
}

fn patch_direct_archive_tfdt_inner(
    path: &str,
    stream_start_ticks: &[Option<i64>],
    advise_dontneed: bool,
) -> Result<DirectArchiveMp4Info, String> {
    let mut file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|e| format!("direct_tfdt_open_failed:{e}"))?;
    let file_len = file
        .metadata()
        .map_err(|e| format!("direct_tfdt_metadata_failed:{e}"))?
        .len();

    let mut result = patch_mp4_tfdt_range(&mut file, 0, file_len, stream_start_ticks);
    if let Ok(info) = &mut result {
        if let Some(moov_end) = info.moov_end {
            info.init_signature = sha256_hex_range(&mut file, 0, moov_end).ok();
        }
    }

    if result.is_ok() && advise_dontneed {
        advise_file_dontneed(&file);
    }
    result
}

fn patch_direct_archive_continuous_timeline_inner(
    path: &str,
    state: &mut DirectArchiveTimelineState,
    advise_dontneed: bool,
) -> Result<DirectArchiveMp4Info, String> {
    let mut file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|e| format!("direct_continuity_open_failed:{e}"))?;
    let file_len = file
        .metadata()
        .map_err(|e| format!("direct_continuity_metadata_failed:{e}"))?
        .len();

    let mut result = patch_mp4_continuous_timeline_range(&mut file, 0, file_len, state);
    if let Ok(info) = &mut result {
        if let Some(moov_end) = info.moov_end {
            info.init_signature = sha256_hex_range(&mut file, 0, moov_end).ok();
        }
    }

    if result.is_ok() && advise_dontneed {
        advise_file_dontneed(&file);
    }
    result
}

fn patch_direct_archive_continuous_timeline_memory(
    data: &mut Vec<u8>,
    state: &mut DirectArchiveTimelineState,
) -> Result<DirectArchiveMp4Info, String> {
    let file_len = data.as_slice().len() as u64;
    let mut result = patch_mp4_continuous_timeline_range(data, 0, file_len, state);

    if let Ok(info) = &mut result {
        if let Some(moov_end) = info.moov_end {
            info.init_signature = sha256_hex_range(data, 0, moov_end).ok();
        }
    }

    result
}

fn patch_direct_archive_captured_metadata(
    path: &str,
    capture: &Mp4MetadataCapture,
    repair_video_timeline: bool,
    max_sample_durations: &[Option<i64>],
    target_duration_seconds: f64,
    timeline_state: &DirectArchiveTimelineState,
    stats: &IngestStats,
) -> Result<(DirectArchiveMp4Info, DirectArchiveTimelineState), String> {
    let mut captured = CapturedMp4File::from_capture(capture)?;
    let file_len = captured.file_len;
    let mut video_patch_ns = 0_u64;

    if repair_video_timeline {
        let video_patch_start = Instant::now();
        patch_mp4_video_timeline_range(
            &mut captured,
            0,
            file_len,
            max_sample_durations,
            target_duration_seconds,
        )?;
        video_patch_ns = duration_to_ns(video_patch_start.elapsed());
    }

    let mut next_timeline_state = timeline_state.clone();
    let continuous_patch_start = Instant::now();
    let mut info =
        patch_mp4_continuous_timeline_range(&mut captured, 0, file_len, &mut next_timeline_state)?;
    let continuous_patch_ns = duration_to_ns(continuous_patch_start.elapsed());
    if let Some(moov_end) = info.moov_end {
        info.init_signature = sha256_hex_range(&mut captured, 0, moov_end).ok();
    }

    let patch_bytes = apply_mp4_captured_patch_writes(path, captured.take_writes())?;
    stats
        .direct_mp4_metadata_capture_patches
        .fetch_add(1, Ordering::Relaxed);
    stats
        .direct_mp4_metadata_capture_patch_bytes
        .fetch_add(patch_bytes, Ordering::Relaxed);

    if video_patch_ns > 0 {
        stats
            .direct_video_timeline_patch_ns
            .fetch_add(video_patch_ns, Ordering::Relaxed);
    }
    stats
        .direct_continuous_timeline_patch_ns
        .fetch_add(continuous_patch_ns, Ordering::Relaxed);

    Ok((info, next_timeline_state))
}

fn apply_mp4_captured_patch_writes(path: &str, writes: Vec<(u64, Vec<u8>)>) -> Result<u64, String> {
    if writes.is_empty() {
        return Ok(0);
    }

    let mut file = fs::OpenOptions::new()
        .write(true)
        .open(path)
        .map_err(|e| format!("direct_mp4_metadata_patch_open_failed:{e}"))?;

    let mut bytes = 0_u64;
    for (offset, payload) in writes {
        raw_file_write_all_at(&mut file, offset, &payload)
            .map_err(|e| format!("direct_mp4_metadata_patch_write_failed:{e}"))?;
        bytes = bytes.saturating_add(payload.len() as u64);
    }

    Ok(bytes)
}

trait Mp4ReadWrite {
    fn read_exact_at(&mut self, offset: u64, buffer: &mut [u8]) -> Result<(), String>;
    fn write_all_at(&mut self, offset: u64, payload: &[u8]) -> Result<(), String>;
}

impl Mp4ReadWrite for fs::File {
    fn read_exact_at(&mut self, offset: u64, buffer: &mut [u8]) -> Result<(), String> {
        self.seek(SeekFrom::Start(offset))
            .map_err(|e| format!("direct_mp4_seek_failed:{e}"))?;
        self.read_exact(buffer)
            .map_err(|e| format!("direct_mp4_read_failed:{e}"))
    }

    fn write_all_at(&mut self, offset: u64, payload: &[u8]) -> Result<(), String> {
        self.seek(SeekFrom::Start(offset))
            .map_err(|e| format!("direct_mp4_seek_failed:{e}"))?;
        self.write_all(payload)
            .map_err(|e| format!("direct_mp4_write_failed:{e}"))
    }
}

impl Mp4ReadWrite for Vec<u8> {
    fn read_exact_at(&mut self, offset: u64, buffer: &mut [u8]) -> Result<(), String> {
        let offset =
            usize::try_from(offset).map_err(|_| "direct_mp4_offset_overflow".to_string())?;
        let end = offset
            .checked_add(buffer.len())
            .ok_or_else(|| "direct_mp4_range_overflow".to_string())?;

        if end > self.as_slice().len() {
            return Err("direct_mp4_read_out_of_bounds".to_string());
        }

        buffer.copy_from_slice(&self.as_slice()[offset..end]);
        Ok(())
    }

    fn write_all_at(&mut self, offset: u64, payload: &[u8]) -> Result<(), String> {
        let offset =
            usize::try_from(offset).map_err(|_| "direct_mp4_offset_overflow".to_string())?;
        let end = offset
            .checked_add(payload.len())
            .ok_or_else(|| "direct_mp4_range_overflow".to_string())?;

        if end > self.as_slice().len() {
            return Err("direct_mp4_write_out_of_bounds".to_string());
        }

        self[offset..end].copy_from_slice(payload);
        Ok(())
    }
}

impl Mp4ReadWrite for CapturedMp4File {
    fn read_exact_at(&mut self, mut offset: u64, mut buffer: &mut [u8]) -> Result<(), String> {
        while !buffer.is_empty() {
            let Some(index) = self.find_range_index(offset) else {
                return Err("direct_mp4_metadata_capture_read_gap".to_string());
            };
            let range = &self.ranges[index];
            let range_pos = usize::try_from(offset.saturating_sub(range.offset))
                .map_err(|_| "direct_mp4_metadata_capture_offset_overflow".to_string())?;
            let available = range.data.len().saturating_sub(range_pos);
            let take = available.min(buffer.len());
            if take == 0 {
                return Err("direct_mp4_metadata_capture_empty_read".to_string());
            }

            buffer[..take].copy_from_slice(&range.data[range_pos..range_pos + take]);
            offset = offset.saturating_add(take as u64);
            buffer = &mut buffer[take..];
        }

        Ok(())
    }

    fn write_all_at(&mut self, offset: u64, payload: &[u8]) -> Result<(), String> {
        let mut cursor = offset;
        let mut remaining = payload;

        while !remaining.is_empty() {
            let Some(index) = self.find_range_index(cursor) else {
                return Err("direct_mp4_metadata_capture_write_gap".to_string());
            };
            let range = &mut self.ranges[index];
            let range_pos = usize::try_from(cursor.saturating_sub(range.offset))
                .map_err(|_| "direct_mp4_metadata_capture_offset_overflow".to_string())?;
            let available = range.data.len().saturating_sub(range_pos);
            let take = available.min(remaining.len());
            if take == 0 {
                return Err("direct_mp4_metadata_capture_empty_write".to_string());
            }

            range.data[range_pos..range_pos + take].copy_from_slice(&remaining[..take]);
            cursor = cursor.saturating_add(take as u64);
            remaining = &remaining[take..];
        }

        self.writes.push((offset, payload.to_vec()));
        Ok(())
    }
}

fn patch_mp4_continuous_timeline_range(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    state: &mut DirectArchiveTimelineState,
) -> Result<DirectArchiveMp4Info, String> {
    let mut offset = start;
    let mut info = DirectArchiveMp4Info {
        file_len: end.saturating_sub(start),
        moov_end: None,
        init_signature: None,
        base_decode_time: None,
        fragment_count: 0,
    };
    let mut first_file_tfdt_by_stream = vec![None; state.next_decode_time_by_stream.len()];
    let mut track_timescale_by_stream = vec![None; state.next_decode_time_by_stream.len()];
    let mut file_base_by_stream = vec![None; state.next_decode_time_by_stream.len()];
    let mut next_decode_time_by_stream = state.next_decode_time_by_stream.clone();

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"moov" {
            info.moov_end = Some(header.end);
            read_moov_track_timescales(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                &mut track_timescale_by_stream,
            )?;
        } else if &header.kind == b"moof" {
            info.fragment_count = info.fragment_count.saturating_add(1);
            if patch_moof_mfhd_sequence(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                state.next_fragment_sequence,
            )? {
                state.next_fragment_sequence = state.next_fragment_sequence.wrapping_add(1);
            }

            let base_decode_time = patch_moof_continuous_tfdt(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                state,
                &mut first_file_tfdt_by_stream,
                &mut file_base_by_stream,
                &mut next_decode_time_by_stream,
            )?;

            if info.base_decode_time.is_none() {
                info.base_decode_time = base_decode_time;
            }
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_box_progress".to_string());
        }

        offset = header.end;
    }

    align_next_decode_times_to_common_duration(
        &file_base_by_stream,
        &track_timescale_by_stream,
        &mut next_decode_time_by_stream,
    );
    state.next_decode_time_by_stream = next_decode_time_by_stream;
    Ok(info)
}

fn patch_moof_continuous_tfdt(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    state: &DirectArchiveTimelineState,
    first_file_tfdt_by_stream: &mut Vec<Option<u64>>,
    file_base_by_stream: &mut Vec<Option<u64>>,
    next_decode_time_by_stream: &mut Vec<Option<u64>>,
) -> Result<Option<u64>, String> {
    let mut offset = start;
    let mut traf_index = 0usize;
    let mut first_base_decode_time = None;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"traf" {
            let base_decode_time = patch_traf_continuous_tfdt(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                traf_index,
                state,
                first_file_tfdt_by_stream,
                file_base_by_stream,
                next_decode_time_by_stream,
            )?;

            if first_base_decode_time.is_none() {
                first_base_decode_time = base_decode_time;
            }

            traf_index = traf_index.saturating_add(1);
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_moof_progress".to_string());
        }

        offset = header.end;
    }

    Ok(first_base_decode_time)
}

fn patch_traf_continuous_tfdt(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    traf_index: usize,
    state: &DirectArchiveTimelineState,
    first_file_tfdt_by_stream: &mut Vec<Option<u64>>,
    file_base_by_stream: &mut Vec<Option<u64>>,
    next_decode_time_by_stream: &mut Vec<Option<u64>>,
) -> Result<Option<u64>, String> {
    let mut offset = start;
    let mut tfhd = Mp4TfhdInfo::default();
    let mut tfdt = None;
    let mut truns = Vec::new();

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"tfhd" {
            tfhd = read_tfhd_info(file, content_offset, header.end)?;
        } else if &header.kind == b"tfdt" {
            tfdt = read_tfdt_info(file, content_offset, header.end)?;
        } else if &header.kind == b"trun" {
            truns.push(Mp4TrunInfo {
                content_offset,
                end: header.end,
            });
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_traf_progress".to_string());
        }

        offset = header.end;
    }

    let Some(tfdt) = tfdt else {
        return Ok(None);
    };
    let stream_index = tfhd
        .track_id
        .and_then(|id| id.checked_sub(1))
        .map(|id| id as usize)
        .unwrap_or(traf_index);
    ensure_stream_slot(first_file_tfdt_by_stream, stream_index);
    ensure_stream_slot(file_base_by_stream, stream_index);
    ensure_stream_slot(next_decode_time_by_stream, stream_index);

    let first_file_tfdt = *first_file_tfdt_by_stream[stream_index].get_or_insert(tfdt.value);
    let stream_base = state
        .next_decode_time_by_stream
        .get(stream_index)
        .copied()
        .flatten()
        .unwrap_or(0);
    let rewritten = stream_base.saturating_add(tfdt.value.saturating_sub(first_file_tfdt));

    if rewritten != tfdt.value {
        write_tfdt_base_decode_time(file, tfdt.value_offset, tfdt.version, rewritten)?;
    }
    file_base_by_stream[stream_index].get_or_insert(rewritten);

    let mut duration_sum = 0_u64;
    for trun in truns {
        duration_sum = duration_sum.saturating_add(trun_duration_sum(
            file,
            trun,
            tfhd.default_sample_duration.map(|(_, value)| value),
        )?);
    }

    if duration_sum > 0 {
        let next = rewritten.saturating_add(duration_sum);
        let slot = &mut next_decode_time_by_stream[stream_index];
        if slot.map_or(true, |current| next > current) {
            *slot = Some(next);
        }
    }

    Ok(Some(rewritten))
}

fn align_next_decode_times_to_common_duration(
    file_base_by_stream: &[Option<u64>],
    track_timescale_by_stream: &[Option<u32>],
    next_decode_time_by_stream: &mut [Option<u64>],
) {
    let mut common_duration_seconds = 0.0_f64;

    for (stream_index, base) in file_base_by_stream.iter().enumerate() {
        let Some(base) = *base else {
            continue;
        };
        let Some(Some(next)) = next_decode_time_by_stream.get(stream_index) else {
            continue;
        };
        let Some(Some(timescale)) = track_timescale_by_stream.get(stream_index) else {
            continue;
        };
        if *timescale == 0 || *next <= base {
            continue;
        }

        let duration_seconds = next.saturating_sub(base) as f64 / f64::from(*timescale);
        if duration_seconds.is_finite() && duration_seconds > common_duration_seconds {
            common_duration_seconds = duration_seconds;
        }
    }

    if common_duration_seconds <= 0.0 {
        return;
    }

    for (stream_index, base) in file_base_by_stream.iter().enumerate() {
        let Some(base) = *base else {
            continue;
        };
        let Some(Some(timescale)) = track_timescale_by_stream.get(stream_index) else {
            continue;
        };
        if *timescale == 0 {
            continue;
        }

        let duration_ticks = (common_duration_seconds * f64::from(*timescale))
            .round()
            .clamp(0.0, u64::MAX as f64) as u64;
        let aligned_next = base.saturating_add(duration_ticks);
        if let Some(slot) = next_decode_time_by_stream.get_mut(stream_index) {
            if slot.map_or(true, |current| aligned_next > current) {
                *slot = Some(aligned_next);
            }
        }
    }
}

fn read_moov_track_timescales(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    track_timescale_by_stream: &mut Vec<Option<u32>>,
) -> Result<(), String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"trak" {
            if let Some((track_id, timescale)) = read_trak_track_timescale(
                file,
                offset.saturating_add(header.header_size),
                header.end,
            )? {
                if let Some(stream_index) = track_id.checked_sub(1).map(|id| id as usize) {
                    ensure_stream_slot(track_timescale_by_stream, stream_index);
                    track_timescale_by_stream[stream_index] = Some(timescale);
                }
            }
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_moov_progress".to_string());
        }

        offset = header.end;
    }

    Ok(())
}

fn read_trak_track_timescale(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
) -> Result<Option<(u32, u32)>, String> {
    let mut offset = start;
    let mut track_id = None;
    let mut timescale = None;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"tkhd" {
            track_id = read_tkhd_track_id(file, content_offset, header.end)?;
        } else if &header.kind == b"mdia" {
            timescale = read_mdia_timescale(file, content_offset, header.end)?;
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_trak_progress".to_string());
        }

        offset = header.end;
    }

    Ok(track_id.zip(timescale))
}

fn read_mdia_timescale(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
) -> Result<Option<u32>, String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"mdhd" {
            return read_mdhd_timescale(
                file,
                offset.saturating_add(header.header_size),
                header.end,
            );
        }

        if header.end <= offset {
            return Err("direct_continuity_invalid_mdia_progress".to_string());
        }

        offset = header.end;
    }

    Ok(None)
}

fn read_tkhd_track_id(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
) -> Result<Option<u32>, String> {
    if start.saturating_add(4) > end {
        return Ok(None);
    }

    let mut version = [0_u8; 1];
    read_exact_at(file, start, &mut version)?;
    let track_id_offset = if version[0] == 1 {
        start.saturating_add(4 + 8 + 8)
    } else {
        start.saturating_add(4 + 4 + 4)
    };

    if track_id_offset.saturating_add(4) > end {
        return Ok(None);
    }

    Ok(Some(read_u32_at(file, track_id_offset)?))
}

fn read_mdhd_timescale(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
) -> Result<Option<u32>, String> {
    if start.saturating_add(4) > end {
        return Ok(None);
    }

    let mut version = [0_u8; 1];
    read_exact_at(file, start, &mut version)?;
    let timescale_offset = if version[0] == 1 {
        start.saturating_add(4 + 8 + 8)
    } else {
        start.saturating_add(4 + 4 + 4)
    };

    if timescale_offset.saturating_add(4) > end {
        return Ok(None);
    }

    Ok(Some(read_u32_at(file, timescale_offset)?))
}

fn ensure_stream_slot<T: Clone>(values: &mut Vec<Option<T>>, index: usize) {
    if values.len() <= index {
        values.resize(index + 1, None);
    }
}

fn trun_duration_sum(
    file: &mut dyn Mp4ReadWrite,
    trun: Mp4TrunInfo,
    default_sample_duration: Option<u32>,
) -> Result<u64, String> {
    let content_offset = trun.content_offset;
    if content_offset.saturating_add(8) > trun.end {
        return Err("direct_continuity_invalid_trun_size".to_string());
    }

    let flags = read_u32_at(file, content_offset)? & 0x00ff_ffff;
    let sample_count = read_u32_at(file, content_offset.saturating_add(4))?;
    let has_duration = flags & 0x000100 != 0;
    let has_size = flags & 0x000200 != 0;
    let has_flags = flags & 0x000400 != 0;
    let has_cto = flags & 0x000800 != 0;
    let mut offset = content_offset.saturating_add(8);

    if flags & 0x000001 != 0 {
        offset = offset.saturating_add(4);
    }
    if flags & 0x000004 != 0 {
        offset = offset.saturating_add(4);
    }

    let mut duration_sum = 0_u64;
    for _ in 0..sample_count {
        let duration = if has_duration {
            if offset.saturating_add(4) > trun.end {
                return Err("direct_continuity_invalid_trun_duration".to_string());
            }
            let duration = read_u32_at(file, offset)?;
            offset = offset.saturating_add(4);
            duration
        } else {
            default_sample_duration.unwrap_or(0)
        };
        duration_sum = duration_sum.saturating_add(u64::from(duration));

        if has_size {
            offset = offset.saturating_add(4);
        }
        if has_flags {
            offset = offset.saturating_add(4);
        }
        if has_cto {
            offset = offset.saturating_add(4);
        }

        if offset > trun.end {
            return Err("direct_continuity_trun_out_of_bounds".to_string());
        }
    }

    Ok(duration_sum)
}

fn patch_direct_archive_video_timeline_inner(
    path: &str,
    max_sample_durations: &[Option<i64>],
    target_duration_seconds: f64,
    advise_dontneed: bool,
) -> Result<u32, String> {
    let mut file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|e| format!("direct_timeline_open_failed:{e}"))?;
    let file_len = file
        .metadata()
        .map_err(|e| format!("direct_timeline_metadata_failed:{e}"))?
        .len();

    let result = patch_mp4_video_timeline_range(
        &mut file,
        0,
        file_len,
        max_sample_durations,
        target_duration_seconds,
    );
    if result.is_ok() && advise_dontneed {
        advise_file_dontneed(&file);
    }
    result
}

fn patch_direct_archive_video_timeline_memory(
    data: &mut Vec<u8>,
    max_sample_durations: &[Option<i64>],
    target_duration_seconds: f64,
) -> Result<u32, String> {
    let file_len = data.as_slice().len() as u64;
    patch_mp4_video_timeline_range(
        data,
        0,
        file_len,
        max_sample_durations,
        target_duration_seconds,
    )
}

fn patch_mp4_video_timeline_range(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    max_sample_durations: &[Option<i64>],
    target_duration_seconds: f64,
) -> Result<u32, String> {
    let mut offset = start;
    let mut patched_fragments = 0_u32;
    let mut next_tfdt_by_stream = vec![None; max_sample_durations.len()];
    let duration_repairs = mp4_duration_repairs_for_tiny_tracks(
        file,
        start,
        end,
        max_sample_durations,
        target_duration_seconds,
    )?;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"moof" {
            patched_fragments = patched_fragments.saturating_add(patch_moof_video_timeline(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                max_sample_durations,
                &duration_repairs,
                &mut next_tfdt_by_stream,
            )?);
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_box_progress".to_string());
        }

        offset = header.end;
    }

    Ok(patched_fragments)
}

fn patch_moof_video_timeline(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    max_sample_durations: &[Option<i64>],
    duration_repairs: &[Option<Mp4DurationRepair>],
    next_tfdt_by_stream: &mut [Option<u64>],
) -> Result<u32, String> {
    let mut offset = start;
    let mut traf_index = 0usize;
    let mut patched_fragments = 0_u32;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"traf" {
            patched_fragments = patched_fragments.saturating_add(patch_traf_video_timeline(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                traf_index,
                max_sample_durations,
                duration_repairs,
                next_tfdt_by_stream,
            )?);
            traf_index = traf_index.saturating_add(1);
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_moof_progress".to_string());
        }

        offset = header.end;
    }

    Ok(patched_fragments)
}

fn patch_traf_video_timeline(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    traf_index: usize,
    max_sample_durations: &[Option<i64>],
    duration_repairs: &[Option<Mp4DurationRepair>],
    next_tfdt_by_stream: &mut [Option<u64>],
) -> Result<u32, String> {
    let mut offset = start;
    let mut tfhd = Mp4TfhdInfo::default();
    let mut tfdt = None;
    let mut truns = Vec::new();

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"tfhd" {
            tfhd = read_tfhd_info(file, content_offset, header.end)?;
        } else if &header.kind == b"tfdt" {
            tfdt = read_tfdt_info(file, content_offset, header.end)?;
        } else if &header.kind == b"trun" {
            truns.push(Mp4TrunInfo {
                content_offset,
                end: header.end,
            });
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_traf_progress".to_string());
        }

        offset = header.end;
    }

    let stream_index = tfhd
        .track_id
        .and_then(|id| id.checked_sub(1))
        .map(|id| id as usize)
        .filter(|index| *index < max_sample_durations.len())
        .unwrap_or(traf_index);
    let Some(max_duration) = max_sample_durations.get(stream_index).copied().flatten() else {
        return Ok(0);
    };
    let Some(tfdt) = tfdt else {
        return Ok(0);
    };

    let cap = mp4_sample_duration_cap(max_duration);
    let duration_repair = duration_repairs.get(stream_index).copied().flatten();
    let mut replacement_duration = duration_repair.map(|repair| repair.replacement_duration);
    let force_replacement = duration_repair
        .map(|repair| repair.force_replacement)
        .unwrap_or(false);
    if replacement_duration.is_none() {
        for trun in &truns {
            if let Some(duration) = find_sane_trun_duration(
                file,
                *trun,
                tfhd.default_sample_duration.map(|(_, value)| value),
                cap,
            )? {
                replacement_duration = Some(duration);
                break;
            }
        }
    }
    let replacement_duration = replacement_duration.unwrap_or(cap);
    let min_duration = duration_repair
        .map(|repair| repair.min_duration)
        .unwrap_or(1);

    if let Some((offset, default_duration)) = tfhd.default_sample_duration {
        if force_replacement
            || default_duration > cap
            || default_duration == 0
            || default_duration < min_duration
        {
            write_u32_at(file, offset, replacement_duration)?;
        }
    }

    // movenc can still serialize a bad first video duration into tfhd/trun even
    // after the packet path clamps timestamps. The HLS playlist duration is
    // already based on sane segment timing, so repair the fragment-local MP4
    // timeline here: cap oversized video sample durations and make following
    // tfdt values advance by the patched durations instead of by the bad source
    // jump. Audio is intentionally left untouched to avoid changing AAC cadence.
    let fragment_start = next_tfdt_by_stream
        .get(stream_index)
        .copied()
        .flatten()
        .unwrap_or(tfdt.value);
    if fragment_start != tfdt.value {
        write_tfdt_base_decode_time(file, tfdt.value_offset, tfdt.version, fragment_start)?;
    }

    let mut fragment_duration = 0_u64;
    for trun in truns {
        fragment_duration = fragment_duration.saturating_add(patch_trun_sample_durations(
            file,
            trun,
            tfhd.default_sample_duration.map(|(_, value)| value),
            replacement_duration,
            cap,
            min_duration,
            force_replacement,
        )?);
    }

    if fragment_duration > 0 {
        if let Some(next_tfdt) = next_tfdt_by_stream.get_mut(stream_index) {
            *next_tfdt = Some(fragment_start.saturating_add(fragment_duration));
        }
        Ok(1)
    } else {
        Ok(0)
    }
}

fn read_tfhd_info(
    file: &mut dyn Mp4ReadWrite,
    content_offset: u64,
    end: u64,
) -> Result<Mp4TfhdInfo, String> {
    if content_offset.saturating_add(8) > end {
        return Err("direct_timeline_invalid_tfhd_size".to_string());
    }

    let flags = read_u32_at(file, content_offset)? & 0x00ff_ffff;
    let mut offset = content_offset.saturating_add(4);
    let track_id = Some(read_u32_at(file, offset)?);
    offset = offset.saturating_add(4);
    if flags & 0x000001 != 0 {
        offset = offset.saturating_add(8);
    }
    if flags & 0x000002 != 0 {
        offset = offset.saturating_add(4);
    }

    let default_sample_duration = if flags & 0x000008 != 0 {
        if offset.saturating_add(4) > end {
            return Err("direct_timeline_invalid_tfhd_duration".to_string());
        }
        let value = read_u32_at(file, offset)?;
        Some((offset, value))
    } else {
        None
    };

    Ok(Mp4TfhdInfo {
        track_id,
        default_sample_duration,
    })
}

fn read_tfdt_info(
    file: &mut dyn Mp4ReadWrite,
    content_offset: u64,
    end: u64,
) -> Result<Option<Mp4TfdtInfo>, String> {
    if content_offset.saturating_add(8) > end {
        return Ok(None);
    }

    let mut version = [0_u8; 1];
    read_exact_at(file, content_offset, &mut version)?;
    let value_offset = content_offset.saturating_add(4);
    let value_size = if version[0] == 1 { 8 } else { 4 };

    if value_offset.saturating_add(value_size) > end {
        return Err("direct_timeline_invalid_tfdt_size".to_string());
    }

    Ok(Some(Mp4TfdtInfo {
        version: version[0],
        value_offset,
        value: read_tfdt_base_decode_time(file, value_offset, version[0])?,
    }))
}

fn mp4_duration_repairs_for_tiny_tracks(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    max_sample_durations: &[Option<i64>],
    target_duration_seconds: f64,
) -> Result<Vec<Option<Mp4DurationRepair>>, String> {
    let mut repairs = vec![None; max_sample_durations.len()];

    if !target_duration_seconds.is_finite() || target_duration_seconds <= 0.0 {
        return Ok(repairs);
    }

    let mut stats = vec![Mp4TrackDurationStats::default(); max_sample_durations.len()];
    collect_mp4_duration_stats_range(file, start, end, max_sample_durations, &mut stats)?;

    for (stream_index, max_duration) in max_sample_durations.iter().enumerate() {
        let Some(max_duration) = max_duration.and_then(|duration| u64::try_from(duration).ok())
        else {
            continue;
        };
        if max_duration == 0 {
            continue;
        }

        let Some(stat) = stats.get(stream_index).copied() else {
            continue;
        };
        if stat.sample_count == 0 {
            continue;
        }

        let target_ticks = (target_duration_seconds * max_duration as f64
            / DIRECT_ARCHIVE_VIDEO_MAX_SAMPLE_SECONDS as f64)
            .round()
            .clamp(1.0, u64::MAX as f64) as u64;
        if target_ticks == 0 {
            continue;
        }
        let duration_sum_x5 = u128::from(stat.duration_sum).saturating_mul(5);
        let target_ticks = u128::from(target_ticks);
        let force_replacement = duration_sum_x5 < target_ticks.saturating_mul(4)
            || duration_sum_x5 > target_ticks.saturating_mul(6);
        if !force_replacement {
            continue;
        }

        let replacement = ((target_ticks + u128::from(stat.sample_count / 2))
            / u128::from(stat.sample_count))
        .clamp(1, u128::from(max_duration)) as u32;
        if replacement <= 1 {
            continue;
        }

        repairs[stream_index] = Some(Mp4DurationRepair {
            replacement_duration: replacement,
            min_duration: 1,
            force_replacement,
        });
    }

    Ok(repairs)
}

fn collect_mp4_duration_stats_range(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    max_sample_durations: &[Option<i64>],
    stats: &mut [Mp4TrackDurationStats],
) -> Result<(), String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"moof" {
            collect_moof_duration_stats(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                max_sample_durations,
                stats,
            )?;
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_stats_progress".to_string());
        }

        offset = header.end;
    }

    Ok(())
}

fn collect_moof_duration_stats(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    max_sample_durations: &[Option<i64>],
    stats: &mut [Mp4TrackDurationStats],
) -> Result<(), String> {
    let mut offset = start;
    let mut traf_index = 0usize;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"traf" {
            collect_traf_duration_stats(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                traf_index,
                max_sample_durations,
                stats,
            )?;
            traf_index = traf_index.saturating_add(1);
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_moof_stats_progress".to_string());
        }

        offset = header.end;
    }

    Ok(())
}

fn collect_traf_duration_stats(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    traf_index: usize,
    max_sample_durations: &[Option<i64>],
    stats: &mut [Mp4TrackDurationStats],
) -> Result<(), String> {
    let mut offset = start;
    let mut tfhd = Mp4TfhdInfo::default();
    let mut truns = Vec::new();

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"tfhd" {
            tfhd = read_tfhd_info(file, content_offset, header.end)?;
        } else if &header.kind == b"trun" {
            truns.push(Mp4TrunInfo {
                content_offset,
                end: header.end,
            });
        }

        if header.end <= offset {
            return Err("direct_timeline_invalid_traf_stats_progress".to_string());
        }

        offset = header.end;
    }

    let stream_index = tfhd
        .track_id
        .and_then(|id| id.checked_sub(1))
        .map(|id| id as usize)
        .filter(|index| *index < max_sample_durations.len())
        .unwrap_or(traf_index);
    let Some(max_duration) = max_sample_durations.get(stream_index).copied().flatten() else {
        return Ok(());
    };
    let Some(stat) = stats.get_mut(stream_index) else {
        return Ok(());
    };

    let cap = mp4_sample_duration_cap(max_duration);
    for trun in truns {
        let (duration_sum, _) = scan_trun_durations(file, trun, cap, None)?;
        stat.duration_sum = stat.duration_sum.saturating_add(duration_sum);
        stat.sample_count = stat
            .sample_count
            .saturating_add(u64::from(trun_sample_count(file, trun)?));
    }

    Ok(())
}

fn trun_sample_count(file: &mut dyn Mp4ReadWrite, trun: Mp4TrunInfo) -> Result<u32, String> {
    if trun.content_offset.saturating_add(8) > trun.end {
        return Err("direct_timeline_invalid_trun_size".to_string());
    }

    read_u32_at(file, trun.content_offset.saturating_add(4))
}

fn find_sane_trun_duration(
    file: &mut dyn Mp4ReadWrite,
    trun: Mp4TrunInfo,
    default_sample_duration: Option<u32>,
    cap: u32,
) -> Result<Option<u32>, String> {
    if default_sample_duration.is_some_and(|duration| duration > 0 && duration <= cap) {
        return Ok(default_sample_duration);
    }
    scan_trun_durations(file, trun, cap, None).map(|(_, duration)| duration)
}

fn patch_trun_sample_durations(
    file: &mut dyn Mp4ReadWrite,
    trun: Mp4TrunInfo,
    default_sample_duration: Option<u32>,
    replacement_duration: u32,
    cap: u32,
    min_duration: u32,
    force_replacement: bool,
) -> Result<u64, String> {
    let default_duration = if force_replacement {
        replacement_duration
    } else {
        default_sample_duration
            .filter(|duration| *duration >= min_duration && *duration <= cap)
            .unwrap_or(replacement_duration)
    };
    scan_trun_durations(
        file,
        trun,
        cap,
        Some((
            default_duration,
            replacement_duration,
            min_duration,
            force_replacement,
        )),
    )
    .map(|(duration_sum, _)| duration_sum)
}

fn scan_trun_durations(
    file: &mut dyn Mp4ReadWrite,
    trun: Mp4TrunInfo,
    cap: u32,
    patch: Option<(u32, u32, u32, bool)>,
) -> Result<(u64, Option<u32>), String> {
    let content_offset = trun.content_offset;
    if content_offset.saturating_add(8) > trun.end {
        return Err("direct_timeline_invalid_trun_size".to_string());
    }

    let flags = read_u32_at(file, content_offset)? & 0x00ff_ffff;
    let sample_count = read_u32_at(file, content_offset.saturating_add(4))?;
    let has_duration = flags & 0x000100 != 0;
    let has_size = flags & 0x000200 != 0;
    let has_flags = flags & 0x000400 != 0;
    let has_cto = flags & 0x000800 != 0;
    let mut offset = content_offset.saturating_add(8);

    if flags & 0x000001 != 0 {
        offset = offset.saturating_add(4);
    }
    if flags & 0x000004 != 0 {
        offset = offset.saturating_add(4);
    }

    let mut duration_sum = 0_u64;
    let mut first_sane_duration = None;

    for _ in 0..sample_count {
        let duration = if has_duration {
            if offset.saturating_add(4) > trun.end {
                return Err("direct_timeline_invalid_trun_duration".to_string());
            }
            let duration_offset = offset;
            let duration = read_u32_at(file, duration_offset)?;
            offset = offset.saturating_add(4);

            let patched_duration = if let Some((
                _default_duration,
                replacement_duration,
                min_duration,
                force_replacement,
            )) = patch
            {
                if force_replacement {
                    if duration != replacement_duration {
                        write_u32_at(file, duration_offset, replacement_duration)?;
                    }
                    replacement_duration
                } else if duration == 0 || duration > cap || duration < min_duration {
                    write_u32_at(file, duration_offset, replacement_duration)?;
                    replacement_duration
                } else {
                    duration
                }
            } else {
                duration
            };

            if first_sane_duration.is_none() && patched_duration > 0 && patched_duration <= cap {
                first_sane_duration = Some(patched_duration);
            }

            patched_duration
        } else if let Some((
            default_duration,
            _replacement_duration,
            _min_duration,
            _force_replacement,
        )) = patch
        {
            default_duration
        } else {
            0
        };

        duration_sum = duration_sum.saturating_add(u64::from(duration));

        if has_size {
            offset = offset.saturating_add(4);
        }
        if has_flags {
            offset = offset.saturating_add(4);
        }
        if has_cto {
            offset = offset.saturating_add(4);
        }

        if offset > trun.end {
            return Err("direct_timeline_trun_out_of_bounds".to_string());
        }
    }

    Ok((duration_sum, first_sane_duration))
}

fn mp4_sample_duration_cap(max_duration: i64) -> u32 {
    u32::try_from(max_duration.max(1)).unwrap_or(u32::MAX)
}

fn patch_direct_archive_mfhd_sequence_with_advice(
    path: &str,
    sequence_number: u32,
) -> Result<u32, String> {
    patch_direct_archive_mfhd_sequence_inner(path, sequence_number, true)
}

fn patch_direct_archive_mfhd_sequence_inner(
    path: &str,
    sequence_number: u32,
    advise_dontneed: bool,
) -> Result<u32, String> {
    let mut file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|e| format!("direct_mfhd_open_failed:{e}"))?;
    let file_len = file
        .metadata()
        .map_err(|e| format!("direct_mfhd_metadata_failed:{e}"))?
        .len();

    let result = patch_mp4_mfhd_sequence_range(&mut file, 0, file_len, sequence_number);
    if result.is_ok() && advise_dontneed {
        advise_file_dontneed(&file);
    }
    result
}

/// Non-blocking writeback kick: start writing the given byte range (0 len = whole file)
/// without waiting. Linux-only; a no-op elsewhere.
#[cfg(any(target_os = "linux", target_os = "android"))]
fn writeback_kick_range(file: &fs::File, offset: u64, nbytes: u64) {
    unsafe {
        let _ = libc::sync_file_range(
            file.as_raw_fd(),
            offset as libc::off64_t,
            nbytes as libc::off64_t,
            libc::SYNC_FILE_RANGE_WRITE,
        );
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn writeback_kick_range(_file: &fs::File, _offset: u64, _nbytes: u64) {}

/// Blocking writeback completion for the whole file (WAIT_BEFORE|WRITE|WAIT_AFTER): after
/// it returns, the file's data pages are clean and POSIX_FADV_DONTNEED can actually drop
/// them. Bounded back-pressure: on a healthy volume the previous segment has already been
/// written back in the background and this returns immediately.
#[cfg(any(target_os = "linux", target_os = "android"))]
fn writeback_wait_file(file: &fs::File) {
    unsafe {
        let _ = libc::sync_file_range(
            file.as_raw_fd(),
            0,
            0,
            libc::SYNC_FILE_RANGE_WAIT_BEFORE
                | libc::SYNC_FILE_RANGE_WRITE
                | libc::SYNC_FILE_RANGE_WAIT_AFTER,
        );
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn writeback_wait_file(_file: &fs::File) {}

#[cfg(any(target_os = "linux", target_os = "android"))]
fn advise_file_dontneed(file: &fs::File) {
    unsafe {
        let _ = libc::posix_fadvise(file.as_raw_fd(), 0, 0, libc::POSIX_FADV_DONTNEED);
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn advise_file_dontneed(_file: &fs::File) {}

#[cfg(any(target_os = "linux", target_os = "android"))]
fn advise_path_dontneed(path: &str) {
    if let Ok(file) = fs::File::open(path) {
        advise_file_dontneed(&file);
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn advise_path_dontneed(_path: &str) {}

fn patch_mp4_mfhd_sequence_range(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    mut sequence_number: u32,
) -> Result<u32, String> {
    let mut offset = start;
    let mut patched_fragments = 0_u32;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"moof" {
            let patched = patch_moof_mfhd_sequence(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                sequence_number,
            )?;

            if patched {
                patched_fragments = patched_fragments.wrapping_add(1).max(1);
                sequence_number = sequence_number.wrapping_add(1).max(1);
            }
        }

        if header.end <= offset {
            return Err("direct_mfhd_invalid_box_progress".to_string());
        }

        offset = header.end;
    }

    Ok(patched_fragments)
}

fn patch_moof_mfhd_sequence(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    sequence_number: u32,
) -> Result<bool, String> {
    let mut offset = start;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"mfhd" {
            let sequence_offset = content_offset.saturating_add(4);

            if sequence_offset.saturating_add(4) > header.end {
                return Err("direct_mfhd_invalid_value_size".to_string());
            }

            file.write_all_at(sequence_offset, &sequence_number.to_be_bytes())?;
            return Ok(true);
        }

        if header.end <= offset {
            return Err("direct_mfhd_invalid_moof_progress".to_string());
        }

        offset = header.end;
    }

    Ok(false)
}

fn patch_mp4_tfdt_range(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    stream_start_ticks: &[Option<i64>],
) -> Result<DirectArchiveMp4Info, String> {
    let mut offset = start;
    let mut info = DirectArchiveMp4Info {
        file_len: end.saturating_sub(start),
        moov_end: None,
        init_signature: None,
        base_decode_time: None,
        fragment_count: 0,
    };

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"moov" {
            info.moov_end = Some(header.end);
        } else if &header.kind == b"moof" {
            info.fragment_count = info.fragment_count.saturating_add(1);
            let base_decode_time = patch_moof_tfdt(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                stream_start_ticks,
            )?;

            if info.base_decode_time.is_none() {
                info.base_decode_time = base_decode_time;
            }
        }

        if header.end <= offset {
            return Err("direct_tfdt_invalid_box_progress".to_string());
        }

        offset = header.end;
    }

    Ok(info)
}

fn patch_moof_tfdt(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    stream_start_ticks: &[Option<i64>],
) -> Result<Option<u64>, String> {
    let mut offset = start;
    let mut traf_index = 0usize;
    let mut first_base_decode_time = None;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };

        if &header.kind == b"traf" {
            let base_decode_time = patch_traf_tfdt(
                file,
                offset.saturating_add(header.header_size),
                header.end,
                traf_index,
                stream_start_ticks,
            )?;

            if first_base_decode_time.is_none() {
                first_base_decode_time = base_decode_time;
            }

            traf_index = traf_index.saturating_add(1);
        }

        if header.end <= offset {
            return Err("direct_tfdt_invalid_moof_progress".to_string());
        }

        offset = header.end;
    }

    Ok(first_base_decode_time)
}

fn patch_traf_tfdt(
    file: &mut dyn Mp4ReadWrite,
    start: u64,
    end: u64,
    traf_index: usize,
    stream_start_ticks: &[Option<i64>],
) -> Result<Option<u64>, String> {
    let mut offset = start;
    let mut track_id = None;
    let mut tfdt = None;

    while offset.saturating_add(8) <= end {
        let Some(header) = read_mp4_box_header(file, offset, end)? else {
            break;
        };
        let content_offset = offset.saturating_add(header.header_size);

        if &header.kind == b"tfhd" && content_offset.saturating_add(8) <= header.end {
            let mut payload = [0_u8; 8];
            read_exact_at(file, content_offset, &mut payload)?;
            track_id = Some(u32::from_be_bytes([
                payload[4], payload[5], payload[6], payload[7],
            ]));
        } else if &header.kind == b"tfdt" && content_offset.saturating_add(8) <= header.end {
            let mut version = [0_u8; 1];
            read_exact_at(file, content_offset, &mut version)?;
            let value_offset = content_offset.saturating_add(4);
            let value_size = if version[0] == 1 { 8 } else { 4 };

            if value_offset.saturating_add(value_size) > header.end {
                return Err("direct_tfdt_invalid_value_size".to_string());
            }

            let current_ticks = read_tfdt_base_decode_time(file, value_offset, version[0])?;
            tfdt = Some((version[0], value_offset, current_ticks));
        }

        if header.end <= offset {
            return Err("direct_tfdt_invalid_traf_progress".to_string());
        }

        offset = header.end;
    }

    let Some((version, value_offset, fragment_offset_ticks)) = tfdt else {
        return Ok(None);
    };

    let stream_index = track_id
        .and_then(|id| id.checked_sub(1))
        .map(|id| id as usize)
        .filter(|index| *index < stream_start_ticks.len())
        .unwrap_or(traf_index);

    let Some(Some(ticks)) = stream_start_ticks.get(stream_index) else {
        return Ok(Some(fragment_offset_ticks));
    };

    let base_ticks = (*ticks).max(0) as u64;
    let written_ticks = base_ticks.saturating_add(fragment_offset_ticks);
    write_tfdt_base_decode_time(file, value_offset, version, written_ticks)?;
    Ok(Some(written_ticks))
}

fn read_tfdt_base_decode_time(
    file: &mut dyn Mp4ReadWrite,
    offset: u64,
    version: u8,
) -> Result<u64, String> {
    if version == 1 {
        let mut value = [0_u8; 8];
        read_exact_at(file, offset, &mut value)?;
        Ok(u64::from_be_bytes(value))
    } else {
        let mut value = [0_u8; 4];
        read_exact_at(file, offset, &mut value)?;
        Ok(u64::from(u32::from_be_bytes(value)))
    }
}

fn write_tfdt_base_decode_time(
    file: &mut dyn Mp4ReadWrite,
    offset: u64,
    version: u8,
    ticks: u64,
) -> Result<(), String> {
    if version == 1 {
        file.write_all_at(offset, &ticks.to_be_bytes())
    } else {
        let ticks =
            u32::try_from(ticks).map_err(|_| "direct_tfdt_version0_overflow".to_string())?;
        file.write_all_at(offset, &ticks.to_be_bytes())
    }
}

fn read_mp4_box_header(
    file: &mut dyn Mp4ReadWrite,
    offset: u64,
    limit: u64,
) -> Result<Option<Mp4BoxHeader>, String> {
    if offset.saturating_add(8) > limit {
        return Ok(None);
    }

    let mut header = [0_u8; 8];
    read_exact_at(file, offset, &mut header)?;
    let size32 = u32::from_be_bytes([header[0], header[1], header[2], header[3]]);
    let kind = [header[4], header[5], header[6], header[7]];
    let (size, header_size) = if size32 == 1 {
        let mut largesize = [0_u8; 8];
        read_exact_at(file, offset.saturating_add(8), &mut largesize)?;
        (u64::from_be_bytes(largesize), 16)
    } else if size32 == 0 {
        (limit.saturating_sub(offset), 8)
    } else {
        (u64::from(size32), 8)
    };

    if size < header_size {
        return Err("direct_tfdt_invalid_box_size".to_string());
    }

    let end = offset.saturating_add(size);
    if end > limit || end <= offset {
        return Err("direct_tfdt_box_out_of_bounds".to_string());
    }

    Ok(Some(Mp4BoxHeader {
        kind,
        header_size,
        end,
    }))
}

fn read_exact_at(
    file: &mut dyn Mp4ReadWrite,
    offset: u64,
    buffer: &mut [u8],
) -> Result<(), String> {
    file.read_exact_at(offset, buffer)
}

fn read_u32_at(file: &mut dyn Mp4ReadWrite, offset: u64) -> Result<u32, String> {
    let mut value = [0_u8; 4];
    read_exact_at(file, offset, &mut value)?;
    Ok(u32::from_be_bytes(value))
}

fn write_u32_at(file: &mut dyn Mp4ReadWrite, offset: u64, value: u32) -> Result<(), String> {
    file.write_all_at(offset, &value.to_be_bytes())
}

fn sha256_hex_range(
    file: &mut dyn Mp4ReadWrite,
    offset: u64,
    length: u64,
) -> Result<String, String> {
    let length = usize::try_from(length).map_err(|_| "direct_mp4_init_too_large".to_string())?;
    let mut data = vec![0_u8; length];
    read_exact_at(file, offset, &mut data)?;
    Ok(sha256_hex(&data))
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut digest = Sha256::new();
    digest.update(bytes);
    digest
        .finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>()
}

#[allow(clippy::too_many_arguments)]
fn process_ingest_packet(
    config: &IngestConfig,
    shared: &SharedState,
    input_stream_infos: &[InputStreamInfo],
    ist_index: usize,
    mut packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    generated_next_dts: &mut [Option<i64>],
    timestamp_states: &mut [TimestampState],
    stream_mapping: &[i32],
    bitstream_filters: &mut [Option<BitstreamFilter>],
    pending_packets: &mut [Option<ffmpeg::Packet>],
    octx: &mut format::context::Output,
) -> Result<(), String> {
    let _process_timer = elapsed_counter(&shared.stats.packet_process_ns);
    let _process_cpu_timer =
        native_stage_cpu_counter(&shared.stats.packet_process_thread_cpu_ns, &shared.stats);
    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
    let info = input_stream_infos
        .get(ist_index)
        .ok_or_else(|| "input_stream_info_missing".to_string())?;

    if mapped < 0 {
        maybe_broadcast_webrtc_sample(
            config,
            &shared.stats,
            info,
            &packet,
            ist_time_bases[ist_index],
            generated_durations[ist_index],
        );
        shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
        return Ok(());
    }

    fill_missing_input_timestamps(
        &mut packet,
        &mut generated_next_dts[ist_index],
        generated_durations[ist_index],
    );
    maybe_broadcast_webrtc_sample(
        config,
        &shared.stats,
        info,
        &packet,
        ist_time_bases[ist_index],
        generated_durations[ist_index],
    );

    if let Some(filter) = bitstream_filters
        .get_mut(ist_index)
        .and_then(Option::as_mut)
    {
        let filtered_packets = match {
            let _filter_timer = elapsed_counter(&shared.stats.bitstream_filter_ns);
            filter.filter_packet(packet)
        } {
            Ok(packets) => packets,
            Err(reason) if recoverable_audio_bitstream_filter_error(config, info, &reason) => {
                record_recoverable_audio_bitstream_filter_drop(&shared.stats);
                return Ok(());
            }
            Err(reason) => return Err(reason),
        };

        for packet in filtered_packets {
            write_mapped_ingest_packet(
                &config.timestamp_plan,
                shared,
                ist_index,
                mapped as usize,
                packet,
                ist_time_bases,
                generated_durations,
                timestamp_states,
                pending_packets,
                octx,
            )?;
        }

        return Ok(());
    }

    write_mapped_ingest_packet(
        &config.timestamp_plan,
        shared,
        ist_index,
        mapped as usize,
        packet,
        ist_time_bases,
        generated_durations,
        timestamp_states,
        pending_packets,
        octx,
    )
}

#[allow(clippy::too_many_arguments)]
fn write_mapped_ingest_packet(
    timestamp_plan: &license_guard::IngestTimestampPlan,
    shared: &SharedState,
    ist_index: usize,
    mapped: usize,
    mut packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    timestamp_states: &mut [TimestampState],
    pending_packets: &mut [Option<ffmpeg::Packet>],
    octx: &mut format::context::Output,
) -> Result<(), String> {
    let ost = octx
        .stream(mapped)
        .ok_or_else(|| "output_stream_missing".to_string())?;

    let timestamp_start = Instant::now();
    packet.rescale_ts(ist_time_bases[ist_index], ost.time_base());
    normalize_packet_duration(
        &mut packet,
        ist_time_bases[ist_index],
        ost.time_base(),
        generated_durations[ist_index],
    );
    packet.set_position(-1);
    packet.set_stream(mapped);
    // Preserve source timestamp gaps in archive media duration; clamping them creates timeline holes.
    normalize_packet_timestamps(
        &mut packet,
        &mut timestamp_states[mapped],
        timestamp_plan,
        false,
    );
    add_elapsed_ns(&shared.stats.timestamp_normalize_ns, timestamp_start);

    let write_start = Instant::now();
    let interleaved_output = pending_packets.len() > 1;
    write_packet_with_next_duration(
        packet,
        &mut pending_packets[mapped],
        octx,
        interleaved_output,
    )
    .map(|result| {
        add_elapsed_ns(&shared.stats.write_packet_ns, write_start);
        result
    })
    .map_err(|reason| {
        add_elapsed_ns(&shared.stats.write_packet_ns, write_start);
        reason
    })
}

fn count_packet_stats(shared: &SharedState, medium: media::Type, bytes_in: usize) {
    count_ingest_packet_stats(&shared.stats, medium, bytes_in);
}

fn count_ingest_packet_stats(stats: &IngestStats, medium: media::Type, bytes_in: usize) {
    stats.packets_total.fetch_add(1, Ordering::Relaxed);
    stats.bytes_in.fetch_add(bytes_in as u64, Ordering::Relaxed);
    stats.packet_size_buckets[packet_size_bucket_index(bytes_in)].fetch_add(1, Ordering::Relaxed);
    stats
        .last_packet_unix_ms
        .store(unix_epoch_ms(), Ordering::Relaxed);

    match medium {
        media::Type::Video => {
            stats.video_packets.fetch_add(1, Ordering::Relaxed);
        }
        media::Type::Audio => {
            stats.audio_packets.fetch_add(1, Ordering::Relaxed);
        }
        _ => {}
    }
}

fn packet_size_bucket_index(bytes_in: usize) -> usize {
    PACKET_SIZE_BUCKETS
        .iter()
        .position(|(_name, limit)| bytes_in <= *limit)
        .unwrap_or(PACKET_SIZE_BUCKET_COUNT - 1)
}

fn fill_missing_input_timestamps(
    packet: &mut ffmpeg::Packet,
    next_dts: &mut Option<i64>,
    estimated_duration: i64,
) {
    let duration = sane_duration(packet.duration(), estimated_duration.max(1));

    let timestamp = match (packet.dts(), packet.pts()) {
        (Some(dts), _pts) => dts,
        (_dts, Some(pts)) => pts,
        (None, None) => next_dts.unwrap_or(0),
    };

    if packet.dts().is_none() {
        packet.set_dts(Some(timestamp));
    }

    if packet.pts().is_none() {
        packet.set_pts(Some(timestamp));
    }

    if packet.duration() != duration {
        packet.set_duration(duration);
    }

    *next_dts = Some(timestamp.saturating_add(duration));
}

fn estimated_frame_duration(time_base: Rational, avg_frame_rate: Rational, rate: Rational) -> i64 {
    let frame_rate = if avg_frame_rate.numerator() > 0 && avg_frame_rate.denominator() > 0 {
        avg_frame_rate
    } else {
        rate
    };

    if time_base.numerator() <= 0
        || time_base.denominator() <= 0
        || frame_rate.numerator() <= 0
        || frame_rate.denominator() <= 0
    {
        return 1;
    }

    let numerator = i128::from(frame_rate.denominator()) * i128::from(time_base.denominator());
    let denominator = i128::from(frame_rate.numerator()) * i128::from(time_base.numerator());

    if denominator <= 0 {
        return 1;
    }

    let rounded = (numerator + denominator / 2) / denominator;
    rounded.clamp(1, i128::from(i64::MAX)) as i64
}

fn ingest_generated_duration(
    medium: media::Type,
    codec_id: codec::Id,
    time_base: Rational,
    avg_frame_rate: Rational,
    rate: Rational,
) -> i64 {
    if medium == media::Type::Audio && matches!(codec_id, codec::Id::AAC) {
        aac_frame_duration_ticks(time_base)
    } else {
        estimated_frame_duration(time_base, avg_frame_rate, rate)
    }
}

fn normalize_packet_duration(
    packet: &mut ffmpeg::Packet,
    input_time_base: Rational,
    output_time_base: Rational,
    estimated_input_duration: i64,
) {
    normalize_packet_duration_with_max_multiplier(
        packet,
        input_time_base,
        output_time_base,
        estimated_input_duration,
        SANE_DURATION_MAX_MULTIPLIER,
    );
}

fn normalize_packet_duration_with_max_multiplier(
    packet: &mut ffmpeg::Packet,
    input_time_base: Rational,
    output_time_base: Rational,
    estimated_input_duration: i64,
    max_multiplier: i64,
) {
    normalize_packet_duration_with_limits(
        packet,
        input_time_base,
        output_time_base,
        estimated_input_duration,
        max_multiplier,
        None,
    );
}

fn normalize_packet_duration_with_limits(
    packet: &mut ffmpeg::Packet,
    input_time_base: Rational,
    output_time_base: Rational,
    estimated_input_duration: i64,
    max_multiplier: i64,
    max_duration: Option<i64>,
) {
    let mut estimated_output_duration = estimated_input_duration
        .max(1)
        .rescale(input_time_base, output_time_base)
        .max(1);
    estimated_output_duration = cap_duration(estimated_output_duration, max_duration);

    let duration = sane_packet_duration_with_limits(
        packet.duration(),
        estimated_output_duration,
        max_multiplier,
        max_duration,
    );

    if packet.duration() != duration {
        packet.set_duration(duration);
    }
}

fn cap_duration(duration: i64, max_duration: Option<i64>) -> i64 {
    let duration = duration.max(1);

    match max_duration {
        Some(max_duration) => duration.min(max_duration.max(1)),
        None => duration,
    }
}

fn direct_archive_stream_max_sample_duration_ticks(
    medium: media::Type,
    codec_id: codec::Id,
    time_base: Rational,
) -> Option<i64> {
    // This is a corruption guard, not a GOP or outage model. Real missing
    // video is represented by absent segments/ranges; encoding it as one huge
    // sample duration makes fMP4/HLS clients wait on a frozen frame.
    if medium == media::Type::Video || matches!(codec_id, codec::Id::H264 | codec::Id::HEVC) {
        Some(duration_seconds_to_ticks(
            DIRECT_ARCHIVE_VIDEO_MAX_SAMPLE_SECONDS,
            time_base,
        ))
    } else if medium == media::Type::Audio && matches!(codec_id, codec::Id::AAC) {
        Some(aac_frame_duration_ticks(time_base))
    } else {
        None
    }
}

fn aac_frame_duration_ticks(_time_base: Rational) -> i64 {
    // Direct AAC copy uses an output time base of 1/sample_rate, so one AAC-LC
    // access unit is 1024 ticks. Keeping sparse AAC packets short prevents a
    // single tiny copied packet from becoming a multi-second MP4 sample.
    1_024
}

fn duration_seconds_to_ticks(seconds: i64, time_base: Rational) -> i64 {
    if seconds <= 0 || time_base.0 <= 0 || time_base.1 <= 0 {
        return 1;
    }

    let numerator = i128::from(seconds) * i128::from(time_base.1);
    let denominator = i128::from(time_base.0);

    if denominator <= 0 {
        return 1;
    }

    let rounded = (numerator + denominator / 2) / denominator;
    rounded.clamp(1, i128::from(i64::MAX)) as i64
}

fn sane_packet_duration_with_limits(
    duration: i64,
    estimated_duration: i64,
    max_multiplier: i64,
    max_duration: Option<i64>,
) -> i64 {
    cap_duration(
        sane_duration_with_max_multiplier(
            duration,
            cap_duration(estimated_duration, max_duration),
            max_multiplier,
        ),
        max_duration,
    )
}

fn sane_duration(duration: i64, estimated_duration: i64) -> i64 {
    sane_duration_with_max_multiplier(duration, estimated_duration, SANE_DURATION_MAX_MULTIPLIER)
}

fn sane_duration_with_max_multiplier(
    duration: i64,
    estimated_duration: i64,
    max_multiplier: i64,
) -> i64 {
    let estimated_duration = estimated_duration.max(1);
    let max_reasonable = estimated_duration
        .saturating_mul(max_multiplier.max(1))
        .max(estimated_duration);

    if duration <= 0 || duration > max_reasonable {
        estimated_duration
    } else {
        duration
    }
}

fn export_mp4(
    input_url: &str,
    output_path: &str,
    timestamp_plan: &license_guard::IngestTimestampPlan,
    max_duration_seconds: Option<f64>,
    video_only: bool,
    fragmented: bool,
    force_single_video_frame_duration_seconds: Option<f64>,
) -> Result<(), String> {
    let mut input_options = Dictionary::new();
    input_options.set("fflags", "+genpts");

    let mut ictx = format::input_with_dictionary(input_url, input_options)
        .map_err(|e| format!("input_open_failed:{e}"))?;

    let mut octx =
        format::output_as(output_path, "mp4").map_err(|e| format!("output_open_failed:{e}"))?;

    export_mp4_context(
        &mut ictx,
        &mut octx,
        timestamp_plan,
        max_duration_seconds,
        video_only,
        fragmented,
        force_single_video_frame_duration_seconds,
    )
}

fn export_mp4_context(
    ictx: &mut format::context::Input,
    octx: &mut format::context::Output,
    timestamp_plan: &license_guard::IngestTimestampPlan,
    max_duration_seconds: Option<f64>,
    video_only: bool,
    fragmented: bool,
    force_single_video_frame_duration_seconds: Option<f64>,
) -> Result<(), String> {
    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut generated_durations = vec![1_i64; ictx.nb_streams() as usize];
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut video_output_index = None;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let include = match ist.parameters().medium() {
            media::Type::Video => {
                video_selected = true;
                true
            }
            media::Type::Audio => !video_only,
            _ => false,
        };

        if !include {
            continue;
        }

        stream_mapping[ist_index] = ost_index;

        if ist.parameters().medium() == media::Type::Video && video_output_index.is_none() {
            video_output_index = Some(ost_index as usize);
        }

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] =
            estimated_frame_duration(ist.time_base(), ist.avg_frame_rate(), ist.rate());
        ost_index += 1;

        let mut ost = octx
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("output_stream_create_failed:{e}"))?;
        ost.set_parameters(ist.parameters());

        set_output_codec_tag(&mut ost, ist.parameters().id());
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    let mut output_options = Dictionary::new();
    if fragmented {
        output_options.set(
            "movflags",
            "+frag_keyframe+empty_moov+default_base_moof+skip_trailer",
        );
    } else {
        output_options.set("movflags", "faststart");
    }
    octx.set_metadata(ictx.metadata().to_owned());
    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;

    let mut timestamp_states = (0..ost_index)
        .map(|_| TimestampState::default())
        .collect::<Vec<_>>();
    let mut pending_packets = (0..ost_index).map(|_| None).collect::<Vec<_>>();
    let video_limit_ticks = match (
        max_duration_seconds,
        video_output_index.and_then(|index| octx.stream(index)),
    ) {
        (Some(seconds), Some(stream)) => duration_limit_ticks(seconds, stream.time_base()),
        _ => None,
    };
    let forced_video_duration_ticks = match (
        force_single_video_frame_duration_seconds,
        video_output_index.and_then(|index| octx.stream(index)),
    ) {
        (Some(seconds), Some(stream)) => duration_limit_ticks(seconds, stream.time_base()),
        _ => None,
    };

    for (stream, mut packet) in ictx.packets() {
        let ist_index = stream.index();
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

        if mapped < 0 {
            continue;
        }

        let ost = octx
            .stream(mapped as usize)
            .ok_or_else(|| "output_stream_missing".to_string())?;

        packet.rescale_ts(ist_time_bases[ist_index], ost.time_base());
        normalize_packet_duration(
            &mut packet,
            ist_time_bases[ist_index],
            ost.time_base(),
            generated_durations[ist_index],
        );
        packet.set_position(-1);
        packet.set_stream(mapped as usize);
        normalize_packet_timestamps(
            &mut packet,
            &mut timestamp_states[mapped as usize],
            timestamp_plan,
            false,
        );

        let video_packet = Some(mapped as usize) == video_output_index;

        if video_packet {
            if let (Some(limit_ticks), Some(dts)) = (video_limit_ticks, packet.dts()) {
                if dts >= limit_ticks {
                    break;
                }
            }

            if let Some(duration_ticks) = forced_video_duration_ticks {
                packet.set_duration(duration_ticks);
            }
        }

        let interleaved_output = pending_packets.len() > 1;
        write_packet_with_next_duration(
            packet,
            &mut pending_packets[mapped as usize],
            &mut *octx,
            interleaved_output,
        )?;

        if video_packet && forced_video_duration_ticks.is_some() {
            break;
        }
    }

    flush_pending_packets(&mut pending_packets, &mut *octx)?;

    octx.write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"))?;

    Ok(())
}

fn export_mp4_preview_from_memory_payload(
    input_label: &str,
    payload: Vec<u8>,
    timestamp_plan: &license_guard::IngestTimestampPlan,
    max_duration_seconds: Option<f64>,
) -> Result<Vec<u8>, String> {
    let mut input_options = Dictionary::new();
    input_options.set("fflags", "+genpts");

    let mut ictx = input_from_memory(input_label, payload, input_options)?;
    let preview_stats = preview_memory_output_stats();
    let mut output =
        direct_archive_output_as_memory("memory-live-buffer-preview.mp4", "mp4", &preview_stats)?;

    export_mp4_context(
        ictx.context_mut(),
        output.context_mut(),
        timestamp_plan,
        max_duration_seconds,
        true,
        true,
        None,
    )?;

    output
        .take_memory_payload()
        .ok_or_else(|| "memory_preview_payload_missing".to_string())
}

fn preview_memory_output_stats() -> IngestStats {
    let timestamp_plan = license_guard::IngestTimestampPlan::default();

    IngestStats::new(
        "preview".to_string(),
        "preview".to_string(),
        false,
        false,
        AudioCodecMode::Disabled,
        RtspTransport::Tcp,
        false,
        false,
        Vec::new(),
        false,
        IngestOutputMode::ArchiveFmp4LiveBuffer,
        None,
        &timestamp_plan,
        false,
    )
}

fn export_fmp4_concat(
    input_paths: &[String],
    output_path: &str,
    frame_duration_seconds: f64,
) -> Result<(), String> {
    if input_paths.is_empty() {
        return Err("empty_input_list".to_string());
    }

    let frame_duration_seconds =
        if frame_duration_seconds.is_finite() && frame_duration_seconds > 0.0 {
            frame_duration_seconds
        } else {
            return Err("invalid_frame_duration".to_string());
        };

    let mut first_ictx = open_concat_input(&input_paths[0])?;
    let mut octx =
        format::output_as(output_path, "mp4").map_err(|e| format!("output_open_failed:{e}"))?;

    let (first_stream_index, first_time_base, first_codec_id, output_stream_index) = {
        let first_stream = first_ictx
            .streams()
            .best(media::Type::Video)
            .ok_or_else(|| "no_video_stream".to_string())?;
        let first_stream_index = first_stream.index();
        let first_time_base = first_stream.time_base();
        let first_codec_id = first_stream.parameters().id();

        let mut ost = octx
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("output_stream_create_failed:{e}"))?;
        ost.set_parameters(first_stream.parameters());
        set_output_codec_tag(&mut ost, first_codec_id);

        (
            first_stream_index,
            first_time_base,
            first_codec_id,
            ost.index(),
        )
    };

    let mut output_options = Dictionary::new();
    output_options.set("movflags", DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS);
    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;

    let output_time_base = octx
        .stream(output_stream_index)
        .ok_or_else(|| "output_stream_missing".to_string())?
        .time_base();
    let frame_duration_ticks = duration_limit_ticks(frame_duration_seconds, output_time_base)
        .ok_or_else(|| "invalid_frame_duration".to_string())?
        .max(1);
    let mut next_dts = 0_i64;
    let mut frames_written = 0_usize;

    if write_first_video_packet_for_concat(
        &mut first_ictx,
        &input_paths[0],
        first_stream_index,
        first_time_base,
        first_codec_id,
        &mut octx,
        output_stream_index,
        output_time_base,
        frame_duration_ticks,
        &mut next_dts,
    )? {
        frames_written += 1;
    }

    for input_path in input_paths.iter().skip(1) {
        let mut ictx = open_concat_input(input_path)?;
        let (stream_index, time_base, codec_id) = {
            let stream = ictx
                .streams()
                .best(media::Type::Video)
                .ok_or_else(|| format!("no_video_stream:{input_path}"))?;
            (stream.index(), stream.time_base(), stream.parameters().id())
        };

        if codec_id != first_codec_id {
            return Err(format!(
                "video_codec_mismatch:{}:{:?}!={:?}",
                input_path, codec_id, first_codec_id
            ));
        }

        if write_first_video_packet_for_concat(
            &mut ictx,
            input_path,
            stream_index,
            time_base,
            first_codec_id,
            &mut octx,
            output_stream_index,
            output_time_base,
            frame_duration_ticks,
            &mut next_dts,
        )? {
            frames_written += 1;
        }
    }

    if frames_written == 0 {
        return Err("no_video_packets".to_string());
    }

    octx.write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"))?;

    Ok(())
}

fn export_fmp4_timelapse_transcode(
    input_paths: &[String],
    output_path: &str,
    frame_duration_seconds: f64,
    max_width: u32,
    bit_rate: usize,
    crf: u8,
) -> Result<(), String> {
    if input_paths.is_empty() {
        return Err("empty_input_list".to_string());
    }

    let frame_duration_seconds =
        if frame_duration_seconds.is_finite() && frame_duration_seconds > 0.0 {
            frame_duration_seconds
        } else {
            return Err("invalid_frame_duration".to_string());
        };

    let first_decoded = decode_first_timelapse_frame(&input_paths[0])?;
    let (output_width, output_height) =
        timelapse_output_dimensions(first_decoded.width(), first_decoded.height(), max_width)?;
    let first_frame = convert_timelapse_frame(&first_decoded, output_width, output_height)?;

    let mut octx =
        format::output_as(output_path, "mp4").map_err(|e| format!("output_open_failed:{e}"))?;

    let (codec, use_x264_options) = if let Some(codec) = encoder::find_by_name("libx264") {
        (codec, true)
    } else if let Some(codec) = encoder::find(codec::Id::H264) {
        (codec, false)
    } else {
        return Err("h264_encoder_not_found".to_string());
    };

    let frame_duration_ticks =
        duration_limit_ticks(frame_duration_seconds, TIMELAPSE_TRANSCODE_TIME_BASE)
            .ok_or_else(|| "invalid_frame_duration".to_string())?
            .max(1);
    let gop = input_paths.len().clamp(1, u32::MAX as usize) as u32;
    let frame_rate = timelapse_frame_rate(frame_duration_seconds);
    let global_header = octx.format().flags().contains(format::Flags::GLOBAL_HEADER);
    let output_stream_index;
    let mut encoder = {
        let mut ost = octx
            .add_stream(codec)
            .map_err(|e| format!("timelapse_output_stream_create_failed:{e}"))?;
        output_stream_index = ost.index();

        let mut encoder = codec::context::Context::new_with_codec(codec)
            .encoder()
            .video()
            .map_err(|e| format!("timelapse_encoder_create_failed:{e}"))?;

        ost.set_time_base(TIMELAPSE_TRANSCODE_TIME_BASE);
        encoder.set_width(output_width);
        encoder.set_height(output_height);
        encoder.set_format(format::Pixel::YUV420P);
        encoder.set_time_base(TIMELAPSE_TRANSCODE_TIME_BASE);
        encoder.set_frame_rate(Some(frame_rate));
        encoder.set_gop(gop);
        encoder.set_max_b_frames(0);

        // Default timelapse output is CRF-driven. A fixed/source-like bitrate would keep
        // sparse timelapse chunks close to the original stream size, which is the bloat
        // this path is meant to remove.
        if bit_rate > 0 {
            encoder.set_bit_rate(bit_rate);
        }

        if global_header {
            encoder.set_flags(codec::Flags::GLOBAL_HEADER);
        }

        ost.set_parameters(&encoder);
        let opened = if use_x264_options {
            let mut options = Dictionary::new();
            let crf_value = crf.min(51).to_string();
            let x264_params = format!("keyint={gop}:min-keyint={gop}:scenecut=0");
            // Use one keyframe per chunk, not per source frame. The old packet-copy path
            // made every timelapse frame independently decodable and overloaded HLS startup.
            options.set("preset", "veryfast");
            options.set("crf", &crf_value);
            options.set("repeat_headers", "1");
            options.set("x264-params", &x264_params);
            encoder
                .open_as_with(codec, options)
                .map_err(|e| format!("timelapse_h264_encoder_open_failed:{e}"))?
        } else {
            encoder
                .open_as(codec)
                .map_err(|e| format!("timelapse_h264_encoder_open_failed:{e}"))?
        };
        ost.set_parameters(&opened);
        set_output_codec_tag(&mut ost, codec::Id::H264);
        opened
    };

    let mut output_options = Dictionary::new();
    output_options.set("movflags", DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS);
    output_options.set("flush_packets", "0");
    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;

    let output_time_base = octx
        .stream(output_stream_index)
        .map(|stream| stream.time_base())
        .ok_or_else(|| "timelapse_output_stream_missing".to_string())?;

    let mut frames_written = 0_usize;
    encode_timelapse_frame(
        &mut encoder,
        &mut octx,
        output_stream_index,
        output_time_base,
        &first_frame,
        0,
        frame_duration_ticks,
    )?;
    frames_written += 1;

    for (index, input_path) in input_paths.iter().enumerate().skip(1) {
        let decoded = decode_first_timelapse_frame(input_path)?;
        let converted = convert_timelapse_frame(&decoded, output_width, output_height)?;
        let pts = (index as i64).saturating_mul(frame_duration_ticks);
        encode_timelapse_frame(
            &mut encoder,
            &mut octx,
            output_stream_index,
            output_time_base,
            &converted,
            pts,
            frame_duration_ticks,
        )?;
        frames_written += 1;
    }

    encoder
        .send_eof()
        .map_err(|e| format!("timelapse_h264_send_eof_failed:{e}"))?;
    drain_timelapse_encoder_packets(
        &mut encoder,
        &mut octx,
        output_stream_index,
        output_time_base,
        frame_duration_ticks,
    )?;

    if frames_written == 0 {
        return Err("no_decoded_frames".to_string());
    }

    octx.write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"))?;

    Ok(())
}

fn encode_timelapse_frame(
    encoder: &mut ffmpeg::codec::encoder::video::Encoder,
    octx: &mut format::context::Output,
    output_stream_index: usize,
    output_time_base: Rational,
    frame: &frame::Video,
    pts: i64,
    frame_duration_ticks: i64,
) -> Result<(), String> {
    let mut frame = frame.clone();
    frame.set_pts(Some(pts));

    encoder
        .send_frame(&frame)
        .map_err(|e| format!("timelapse_h264_send_frame_failed:{e}"))?;

    drain_timelapse_encoder_packets(
        encoder,
        octx,
        output_stream_index,
        output_time_base,
        frame_duration_ticks,
    )
    .map(|_| ())
}

fn drain_timelapse_encoder_packets(
    encoder: &mut ffmpeg::codec::encoder::video::Encoder,
    octx: &mut format::context::Output,
    output_stream_index: usize,
    output_time_base: Rational,
    frame_duration_ticks: i64,
) -> Result<usize, String> {
    let mut packet_count = 0usize;

    loop {
        let mut packet = Packet::empty();

        match encoder.receive_packet(&mut packet) {
            Ok(()) => {
                let pts = packet.pts().unwrap_or_else(|| {
                    packet.dts().unwrap_or_else(|| {
                        (packet_count as i64).saturating_mul(frame_duration_ticks)
                    })
                });
                packet.set_pts(Some(pts));
                packet.set_dts(packet.dts().or(Some(pts)));
                packet.set_duration(frame_duration_ticks);
                packet.rescale_ts(TIMELAPSE_TRANSCODE_TIME_BASE, output_time_base);
                packet.set_position(-1);
                packet.set_stream(output_stream_index);
                write_packet_to_output(&mut packet, octx, false)
                    .map_err(|e| format!("timelapse_h264_packet_write_failed:{e}"))?;
                packet_count += 1;
            }

            Err(ffmpeg::Error::Other {
                errno: ffmpeg::error::EAGAIN,
            })
            | Err(ffmpeg::Error::Eof) => return Ok(packet_count),

            Err(e) => return Err(format!("timelapse_h264_packet_receive_failed:{e}")),
        }
    }
}

fn timelapse_frame_rate(frame_duration_seconds: f64) -> Rational {
    let fps = if frame_duration_seconds.is_finite() && frame_duration_seconds > 0.0 {
        (1.0 / frame_duration_seconds).round().clamp(1.0, 240.0) as i32
    } else {
        25
    };

    Rational(fps, 1)
}

fn decode_first_timelapse_frame(input_path: &str) -> Result<frame::Video, String> {
    let mut ictx = open_concat_input(input_path)?;
    let input = ictx
        .streams()
        .best(media::Type::Video)
        .ok_or_else(|| format!("no_video_stream:{input_path}"))?;
    let video_stream_index = input.index();

    let mut decoder = codec::context::Context::from_parameters(input.parameters())
        .map_err(|e| format!("decoder_context_create_failed:{input_path}:{e}"))?
        .decoder()
        .video()
        .map_err(|e| format!("video_decoder_open_failed:{input_path}:{e}"))?;

    for (stream, packet) in ictx.packets() {
        if stream.index() != video_stream_index {
            continue;
        }

        decoder
            .send_packet(&packet)
            .map_err(|e| format!("decode_packet_failed:{input_path}:{e}"))?;

        if let Some(frame) = receive_timelapse_frame(&mut decoder)? {
            return Ok(frame);
        }
    }

    decoder
        .send_eof()
        .map_err(|e| format!("decode_eof_failed:{input_path}:{e}"))?;

    if let Some(frame) = receive_timelapse_frame(&mut decoder)? {
        return Ok(frame);
    }

    Err(format!("no_decoded_frame:{input_path}"))
}

fn receive_timelapse_frame(
    decoder: &mut ffmpeg::decoder::Video,
) -> Result<Option<frame::Video>, String> {
    let mut decoded = frame::Video::empty();

    match decoder.receive_frame(&mut decoded) {
        Ok(()) => Ok(Some(decoded)),

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        })
        | Err(ffmpeg::Error::Eof) => Ok(None),

        Err(e) => Err(format!("decode_frame_failed:{e}")),
    }
}

fn convert_timelapse_frame(
    decoded: &frame::Video,
    target_width: u32,
    target_height: u32,
) -> Result<frame::Video, String> {
    let source_format = decoded.format();
    let source_width = decoded.width();
    let source_height = decoded.height();

    if source_format.descriptor().is_none() {
        return Err("invalid_decoded_pixel_format".to_string());
    }

    let mut scaler = software::scaling::context::Context::get(
        source_format,
        source_width,
        source_height,
        format::Pixel::YUV420P,
        target_width,
        target_height,
        software::scaling::flag::Flags::BILINEAR,
    )
    .map_err(|e| format!("timelapse_scaler_create_failed:{e}"))?;

    let mut converted = frame::Video::empty();

    scaler
        .run(decoded, &mut converted)
        .map_err(|e| format!("timelapse_scale_frame_failed:{e}"))?;

    converted.set_pts(Some(0));

    Ok(converted)
}

fn timelapse_output_dimensions(
    input_width: u32,
    input_height: u32,
    max_width: u32,
) -> Result<(u32, u32), String> {
    if input_width == 0 || input_height == 0 {
        return Err("invalid_video_dimensions".to_string());
    }

    let mut output_width = input_width;
    let mut output_height = input_height;

    if max_width > 0 && input_width > max_width {
        output_width = max_width;
        let scaled_height = (u64::from(input_height) * u64::from(output_width)
            + u64::from(input_width / 2))
            / u64::from(input_width);
        output_height = scaled_height.max(2).min(u64::from(u32::MAX - 1)) as u32;
    }

    output_width = output_width.max(2);
    output_height = output_height.max(2);

    if output_width % 2 != 0 {
        output_width -= 1;
    }

    if output_height % 2 != 0 {
        output_height += 1;
    }

    Ok((output_width, output_height))
}

fn open_concat_input(input_path: &str) -> Result<format::context::Input, String> {
    let mut input_options = Dictionary::new();
    input_options.set("fflags", "+genpts");

    format::input_with_dictionary(input_path, input_options)
        .map_err(|e| format!("input_open_failed:{input_path}:{e}"))
}

fn write_first_video_packet_for_concat(
    ictx: &mut format::context::Input,
    input_path: &str,
    input_stream_index: usize,
    input_time_base: Rational,
    expected_codec_id: codec::Id,
    octx: &mut format::context::Output,
    output_stream_index: usize,
    output_time_base: Rational,
    frame_duration_ticks: i64,
    next_dts: &mut i64,
) -> Result<bool, String> {
    for (stream, mut packet) in ictx.packets() {
        if stream.index() != input_stream_index {
            continue;
        }

        if stream.parameters().id() != expected_codec_id {
            return Err(format!("video_codec_mismatch:{input_path}"));
        }

        packet.rescale_ts(input_time_base, output_time_base);
        packet.set_stream(output_stream_index);
        packet.set_position(-1);
        packet.set_pts(Some(*next_dts));
        packet.set_dts(Some(*next_dts));
        packet.set_duration(frame_duration_ticks);
        write_packet_to_output(&mut packet, octx, false)?;
        *next_dts = (*next_dts).saturating_add(frame_duration_ticks);
        return Ok(true);
    }

    Err(format!("no_video_packet:{input_path}"))
}

fn duration_limit_ticks(seconds: f64, time_base: Rational) -> Option<i64> {
    if !seconds.is_finite() || seconds <= 0.0 {
        return None;
    }

    let numerator = time_base.numerator();
    let denominator = time_base.denominator();

    if numerator <= 0 || denominator <= 0 {
        return None;
    }

    let ticks = seconds * f64::from(denominator) / f64::from(numerator);

    if !ticks.is_finite() || ticks <= 0.0 {
        return None;
    }

    Some(ticks.ceil().clamp(1.0, i64::MAX as f64) as i64)
}

fn export_jpeg(input_url: &str, output_path: &str, target_width: u32) -> Result<(), String> {
    let mut ictx = format::input(input_url).map_err(|e| format!("input_open_failed:{e}"))?;
    let data = export_jpeg_from_context(&mut ictx, target_width)?;
    fs::write(output_path, data).map_err(|e| format!("jpeg_write_failed:{e}"))?;
    Ok(())
}

fn export_jpeg_from_memory_payload(
    input_label: &str,
    payload: Vec<u8>,
    target_width: u32,
) -> Result<Vec<u8>, String> {
    let mut input_options = Dictionary::new();
    input_options.set("fflags", "+genpts");
    let mut ictx = input_from_memory(input_label, payload, input_options)?;
    export_jpeg_from_context(ictx.context_mut(), target_width)
}

fn export_jpeg_from_context(
    ictx: &mut format::context::Input,
    target_width: u32,
) -> Result<Vec<u8>, String> {
    let input = ictx
        .streams()
        .best(media::Type::Video)
        .ok_or_else(|| "no_video_stream".to_string())?;
    let video_stream_index = input.index();

    let mut decoder = codec::context::Context::from_parameters(input.parameters())
        .map_err(|e| format!("decoder_context_create_failed:{e}"))?
        .decoder()
        .video()
        .map_err(|e| format!("video_decoder_open_failed:{e}"))?;

    for (stream, packet) in ictx.packets() {
        if stream.index() != video_stream_index {
            continue;
        }

        decoder
            .send_packet(&packet)
            .map_err(|e| format!("decode_packet_failed:{e}"))?;

        if let Some(frame) = receive_jpeg_frame(&mut decoder, target_width)? {
            return encode_jpeg_frame(&frame);
        }
    }

    decoder
        .send_eof()
        .map_err(|e| format!("decode_eof_failed:{e}"))?;

    if let Some(frame) = receive_jpeg_frame(&mut decoder, target_width)? {
        return encode_jpeg_frame(&frame);
    }

    Err("no_decoded_frame".to_string())
}

fn jpeg_preview_dimensions(
    input_width: u32,
    input_height: u32,
    target_width: u32,
) -> Result<(u32, u32), String> {
    if input_width == 0 || input_height == 0 {
        return Err("invalid_video_dimensions".to_string());
    }

    if target_width == 0 {
        return Ok((input_width, input_height));
    }

    let scaled_height = (u64::from(input_height) * u64::from(target_width)
        + u64::from(input_width / 2))
        / u64::from(input_width);
    let max_even_height = u64::from(u32::MAX - 1);
    let mut target_height = scaled_height.max(2).min(max_even_height) as u32;

    if target_height % 2 != 0 {
        target_height += 1;
    }

    Ok((target_width, target_height))
}

fn receive_jpeg_frame(
    decoder: &mut ffmpeg::decoder::Video,
    target_width: u32,
) -> Result<Option<frame::Video>, String> {
    let mut decoded = frame::Video::empty();

    match decoder.receive_frame(&mut decoded) {
        Ok(()) => convert_jpeg_frame(&decoded, target_width).map(Some),

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        })
        | Err(ffmpeg::Error::Eof) => Ok(None),

        Err(e) => Err(format!("decode_frame_failed:{e}")),
    }
}

fn convert_jpeg_frame(decoded: &frame::Video, target_width: u32) -> Result<frame::Video, String> {
    let source_format = decoded.format();
    let source_width = decoded.width();
    let source_height = decoded.height();

    if source_format.descriptor().is_none() {
        return Err("invalid_decoded_pixel_format".to_string());
    }

    let (jpeg_width, jpeg_height) =
        jpeg_preview_dimensions(source_width, source_height, target_width)?;

    let mut scaler = software::scaling::context::Context::get(
        source_format,
        source_width,
        source_height,
        format::Pixel::YUVJ420P,
        jpeg_width,
        jpeg_height,
        software::scaling::flag::Flags::BILINEAR,
    )
    .map_err(|e| format!("scaler_create_failed:{e}"))?;

    let mut converted = frame::Video::empty();

    scaler
        .run(decoded, &mut converted)
        .map_err(|e| format!("scale_frame_failed:{e}"))?;

    converted.set_pts(Some(0));
    converted.set_color_range(color::Range::JPEG);

    Ok(converted)
}

fn encode_jpeg_frame(frame: &frame::Video) -> Result<Vec<u8>, String> {
    let codec =
        encoder::find(codec::Id::MJPEG).ok_or_else(|| "mjpeg_encoder_not_found".to_string())?;

    let mut encoder = codec::context::Context::new_with_codec(codec)
        .encoder()
        .video()
        .map_err(|e| format!("jpeg_encoder_create_failed:{e}"))?;

    encoder.set_width(frame.width());
    encoder.set_height(frame.height());
    encoder.set_format(frame.format());
    encoder.set_time_base(Rational(1, 1));
    encoder.set_frame_rate(Some(Rational(1, 1)));
    encoder.set_color_range(color::Range::JPEG);
    encoder.set_flags(codec::Flags::QSCALE);
    encoder.set_global_quality(3 * ffi::FF_QP2LAMBDA);

    let mut encoder = encoder
        .open_as(codec)
        .map_err(|e| format!("jpeg_encoder_open_failed:{e}"))?;

    encoder
        .send_frame(frame)
        .map_err(|e| format!("jpeg_encode_frame_failed:{e}"))?;

    let mut packet = Packet::empty();

    match encoder.receive_packet(&mut packet) {
        Ok(()) => {
            let data = packet
                .data()
                .ok_or_else(|| "jpeg_packet_empty".to_string())?;

            Ok(data.to_vec())
        }

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        }) => {
            encoder
                .send_eof()
                .map_err(|e| format!("jpeg_encode_eof_failed:{e}"))?;

            let mut packet = Packet::empty();

            match encoder.receive_packet(&mut packet) {
                Ok(()) => {
                    let data = packet
                        .data()
                        .ok_or_else(|| "jpeg_packet_empty".to_string())?;

                    Ok(data.to_vec())
                }

                Err(e) => Err(format!("jpeg_packet_receive_failed:{e}")),
            }
        }

        Err(e) => Err(format!("jpeg_packet_receive_failed:{e}")),
    }
}

fn normalize_packet_timestamps(
    packet: &mut ffmpeg::Packet,
    state: &mut TimestampState,
    plan: &license_guard::IngestTimestampPlan,
    clamp_large_gaps: bool,
) {
    if !plan.timestamp_normalize {
        return;
    }

    // Match ffmpeg CLI muxing behavior for RTSP cameras that emit slightly
    // non-monotonic or near-wrap RTP timestamps; libavformat alone rejects
    // those packets in a NIF or passes oversized fMP4 timestamps to movenc.
    if packet.dts().is_none() {
        packet.set_dts(packet.pts());
    }

    let Some(raw_dts) = packet.dts() else {
        return;
    };

    if packet.pts().is_none() {
        packet.set_pts(Some(raw_dts));
    }

    let unwrapped_dts = if plan.rtp_wrap {
        unwrap_dts(raw_dts, state)
    } else {
        state.last_raw_dts = Some(raw_dts);
        raw_dts
    };
    let base_dts = *state.base_dts.get_or_insert(unwrapped_dts);
    let mut dts = unwrapped_dts.saturating_sub(base_dts);

    let mut pts = packet
        .pts()
        .map(|pts| {
            if plan.rtp_wrap {
                unwrap_pts(pts, state.wrap_offset, unwrapped_dts)
            } else {
                pts
            }
        })
        .unwrap_or(unwrapped_dts)
        .saturating_sub(base_dts);

    let duration_step = timestamp_duration_step(packet, state);

    if plan.monotonic_dts {
        if let Some(previous_dts) = state.last_dts {
            if dts <= previous_dts {
                let adjusted_dts =
                    previous_dts.saturating_add(timestamp_monotonic_step(duration_step));
                let delta = adjusted_dts.saturating_sub(dts);
                dts = adjusted_dts;
                pts = pts.saturating_add(delta);
            } else if clamp_large_gaps && duration_step > 0 {
                let gap = dts.saturating_sub(previous_dts);
                let max_gap = duration_step.saturating_mul(TIMESTAMP_GAP_CLAMP_MULTIPLIER);

                if gap > max_gap {
                    let adjusted_dts = previous_dts.saturating_add(duration_step);
                    let delta = dts.saturating_sub(adjusted_dts);
                    dts = adjusted_dts;
                    pts = pts.saturating_sub(delta);
                }
            }
        }
    }

    if plan.pts_clamp && pts < dts {
        pts = dts;
    }

    packet.set_dts(Some(dts));
    packet.set_pts(Some(pts));
    state.last_dts = Some(dts);
    if duration_step > 0 {
        state.last_duration = Some(duration_step);
    }
}

fn force_monotonic_direct_archive_timestamps(
    packet: &mut ffmpeg::Packet,
    state: &mut TimestampState,
    previous_dts: Option<i64>,
    max_duration: Option<i64>,
) -> bool {
    let Some(mut dts) = packet.dts() else {
        return false;
    };
    let mut repaired = false;

    // The MP4 muxer can derive sample duration from neighboring DTS values,
    // so a bad video duration must also limit the forward-gap clamp. Otherwise
    // one bogus 80s packet duration makes the 80s DTS jump look acceptable.
    let duration_step = cap_duration(timestamp_duration_step(packet, state), max_duration);
    if packet.duration() != duration_step {
        packet.set_duration(duration_step);
        repaired = true;
    }

    if let Some(previous_dts) = previous_dts {
        if dts <= previous_dts {
            let adjusted_dts = previous_dts.saturating_add(timestamp_monotonic_step(duration_step));
            let delta = adjusted_dts.saturating_sub(dts);
            dts = adjusted_dts;
            packet.set_dts(Some(dts));
            repaired = true;

            let adjusted_pts = packet
                .pts()
                .map(|pts| pts.saturating_add(delta))
                .unwrap_or(dts);
            packet.set_pts(Some(adjusted_pts));
        } else if direct_archive_forward_gap_too_large(dts, previous_dts, duration_step) {
            let adjusted_dts = previous_dts.saturating_add(timestamp_monotonic_step(duration_step));
            let delta = dts.saturating_sub(adjusted_dts);
            dts = adjusted_dts;
            packet.set_dts(Some(dts));
            repaired = true;

            let adjusted_pts = packet
                .pts()
                .map(|pts| pts.saturating_sub(delta).max(dts))
                .unwrap_or(dts);
            packet.set_pts(Some(adjusted_pts));
        }
    } else if packet.pts().is_none() {
        packet.set_pts(Some(dts));
        repaired = true;
    }

    if let Some(pts) = packet.pts() {
        if pts < dts {
            packet.set_pts(Some(dts));
            repaired = true;
        }
    }

    state.last_dts = Some(dts);
    if duration_step > 0 {
        state.last_duration = Some(duration_step);
    }

    repaired
}

fn direct_archive_forward_gap_too_large(dts: i64, previous_dts: i64, duration_step: i64) -> bool {
    duration_step > 0
        && dts.saturating_sub(previous_dts)
            > duration_step.saturating_mul(TIMESTAMP_GAP_CLAMP_MULTIPLIER)
}

fn timestamp_monotonic_step(duration_step: i64) -> i64 {
    duration_step.max(1)
}

fn timestamp_duration_step(packet: &ffmpeg::Packet, state: &TimestampState) -> i64 {
    let duration = packet.duration();
    if duration > 0 {
        duration
    } else {
        state.last_duration.unwrap_or(0)
    }
}

fn write_packet_with_next_duration(
    packet: ffmpeg::Packet,
    pending_packet: &mut Option<ffmpeg::Packet>,
    octx: &mut format::context::Output,
    interleaved: bool,
) -> Result<(), String> {
    write_packet_with_next_duration_with_max_multiplier(
        packet,
        pending_packet,
        octx,
        interleaved,
        SANE_DURATION_MAX_MULTIPLIER,
    )
}

fn write_packet_with_next_duration_with_max_multiplier(
    packet: ffmpeg::Packet,
    pending_packet: &mut Option<ffmpeg::Packet>,
    octx: &mut format::context::Output,
    interleaved: bool,
    max_duration_multiplier: i64,
) -> Result<(), String> {
    write_packet_with_next_duration_with_limits(
        packet,
        pending_packet,
        octx,
        interleaved,
        max_duration_multiplier,
        None,
    )
}

fn write_packet_with_next_duration_with_limits(
    packet: ffmpeg::Packet,
    pending_packet: &mut Option<ffmpeg::Packet>,
    octx: &mut format::context::Output,
    interleaved: bool,
    max_duration_multiplier: i64,
    max_duration: Option<i64>,
) -> Result<(), String> {
    let current_dts = packet.dts();

    if let Some(mut previous_packet) = pending_packet.replace(packet) {
        let duration = duration_from_next_dts_with_limits(
            previous_packet.dts(),
            current_dts,
            previous_packet.duration(),
            max_duration_multiplier,
            max_duration,
        );
        previous_packet.set_duration(duration);
        write_packet_to_output(&mut previous_packet, octx, interleaved)?;
    }

    Ok(())
}

fn write_direct_archive_packet_with_reorder(
    packet: ffmpeg::Packet,
    mapped: usize,
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    stream_priorities: &[u8],
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
    mux_mode: &mut DirectArchiveMuxMode,
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    max_duration_multiplier: i64,
    max_duration: Option<i64>,
) -> Result<(), String> {
    if pending_packets.len() == 1 && mapped == 0 {
        return write_direct_archive_single_stream_packet(
            packet,
            pending_packets,
            ready_streams_seen,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            max_duration_multiplier,
            max_duration,
        );
    }

    if *mux_mode == DirectArchiveMuxMode::Fast {
        return write_direct_archive_fast_multi_stream_packet(
            packet,
            mapped,
            output_time_bases,
            max_sample_durations,
            stream_priorities,
            pending_packets,
            ready_packets,
            ready_serial,
            ready_streams_seen,
            mux_mode,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            max_duration_multiplier,
            max_duration,
        );
    }

    write_direct_archive_reorder_fallback_packet(
        packet,
        mapped,
        output_time_bases,
        max_sample_durations,
        stream_priorities,
        pending_packets,
        ready_packets,
        ready_serial,
        ready_streams_seen,
        octx,
        stats,
        last_mux_dts_by_stream,
        last_mux_duration_by_stream,
        mux_dts_history_by_stream,
        max_duration_multiplier,
        max_duration,
    )
}

fn direct_archive_mux_bucket(
    pending_packet_count: usize,
    mapped: usize,
    mux_mode_before: DirectArchiveMuxMode,
    mux_mode_after: DirectArchiveMuxMode,
) -> DirectArchiveMuxBucket {
    if mux_mode_before == DirectArchiveMuxMode::ReorderFallback
        || mux_mode_after == DirectArchiveMuxMode::ReorderFallback
    {
        DirectArchiveMuxBucket::ReorderFallback
    } else if pending_packet_count == 1 && mapped == 0 {
        DirectArchiveMuxBucket::SingleStream
    } else {
        DirectArchiveMuxBucket::FastMultiStream
    }
}

#[derive(Clone, Copy)]
enum DirectArchiveMuxBucket {
    SingleStream,
    FastMultiStream,
    ReorderFallback,
}

fn add_direct_archive_mux_bucket_ns(stats: &IngestStats, bucket: DirectArchiveMuxBucket, ns: u64) {
    let counter = match bucket {
        DirectArchiveMuxBucket::SingleStream => &stats.direct_mux_single_stream_ns,
        DirectArchiveMuxBucket::FastMultiStream => &stats.direct_mux_fast_multi_stream_ns,
        DirectArchiveMuxBucket::ReorderFallback => &stats.direct_mux_reorder_fallback_ns,
    };
    counter.fetch_add(ns, Ordering::Relaxed);
}

fn add_direct_archive_mux_bucket_cpu_ns(
    stats: &IngestStats,
    bucket: DirectArchiveMuxBucket,
    ns: u64,
) {
    let counter = match bucket {
        DirectArchiveMuxBucket::SingleStream => &stats.direct_mux_single_stream_thread_cpu_ns,
        DirectArchiveMuxBucket::FastMultiStream => {
            &stats.direct_mux_fast_multi_stream_thread_cpu_ns
        }
        DirectArchiveMuxBucket::ReorderFallback => &stats.direct_mux_reorder_fallback_thread_cpu_ns,
    };
    counter.fetch_add(ns, Ordering::Relaxed);
}

fn add_direct_output_write_bucket_ns(
    stats: &IngestStats,
    bucket: Option<DirectArchiveMuxBucket>,
    ns: u64,
) {
    let Some(bucket) = bucket else {
        return;
    };
    let counter = match bucket {
        DirectArchiveMuxBucket::SingleStream => &stats.direct_output_write_single_stream_ns,
        DirectArchiveMuxBucket::FastMultiStream => &stats.direct_output_write_fast_multi_stream_ns,
        DirectArchiveMuxBucket::ReorderFallback => &stats.direct_output_write_reorder_fallback_ns,
    };
    counter.fetch_add(ns, Ordering::Relaxed);
}

fn add_direct_output_write_bucket_cpu_ns(
    stats: &IngestStats,
    bucket: Option<DirectArchiveMuxBucket>,
    ns: u64,
) {
    let Some(bucket) = bucket else {
        return;
    };
    let counter = match bucket {
        DirectArchiveMuxBucket::SingleStream => {
            &stats.direct_output_write_single_stream_thread_cpu_ns
        }
        DirectArchiveMuxBucket::FastMultiStream => {
            &stats.direct_output_write_fast_multi_stream_thread_cpu_ns
        }
        DirectArchiveMuxBucket::ReorderFallback => {
            &stats.direct_output_write_reorder_fallback_thread_cpu_ns
        }
    };
    counter.fetch_add(ns, Ordering::Relaxed);
}

#[allow(clippy::too_many_arguments)]
fn write_direct_archive_reorder_fallback_packet(
    packet: ffmpeg::Packet,
    mapped: usize,
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    stream_priorities: &[u8],
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    max_duration_multiplier: i64,
    max_duration: Option<i64>,
) -> Result<(), String> {
    let current_dts = packet.dts();

    if let Some(mut previous_packet) = pending_packets[mapped].replace(packet) {
        let duration = duration_from_next_dts_with_limits(
            previous_packet.dts(),
            current_dts,
            previous_packet.duration(),
            max_duration_multiplier,
            max_duration,
        );
        previous_packet.set_duration(duration);
        push_direct_archive_ready_packet(
            mapped,
            previous_packet,
            output_time_bases,
            stream_priorities,
            ready_packets,
            ready_serial,
            ready_streams_seen,
        );
    }

    drain_direct_archive_ready_packets(
        pending_packets,
        output_time_bases,
        max_sample_durations,
        ready_streams_seen,
        ready_packets,
        octx,
        stats,
        last_mux_dts_by_stream,
        last_mux_duration_by_stream,
        mux_dts_history_by_stream,
        DirectArchiveMuxBucket::ReorderFallback,
        false,
    )
}

#[allow(clippy::too_many_arguments)]
fn write_direct_archive_fast_multi_stream_packet(
    packet: ffmpeg::Packet,
    mapped: usize,
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    stream_priorities: &[u8],
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
    mux_mode: &mut DirectArchiveMuxMode,
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    max_duration_multiplier: i64,
    max_duration: Option<i64>,
) -> Result<(), String> {
    let current_dts = packet.dts();

    let Some(mut previous_packet) = pending_packets[mapped].replace(packet) else {
        return Ok(());
    };

    let duration = duration_from_next_dts_with_limits(
        previous_packet.dts(),
        current_dts,
        previous_packet.duration(),
        max_duration_multiplier,
        max_duration,
    );
    previous_packet.set_duration(duration);

    if let Some(seen) = ready_streams_seen.get_mut(mapped) {
        *seen = true;
    }

    if !direct_archive_reorder_ready_to_start(ready_streams_seen) || !ready_packets.is_empty() {
        push_direct_archive_ready_packet(
            mapped,
            previous_packet,
            output_time_bases,
            stream_priorities,
            ready_packets,
            ready_serial,
            ready_streams_seen,
        );

        return drain_direct_archive_ready_packets(
            pending_packets,
            output_time_bases,
            max_sample_durations,
            ready_streams_seen,
            ready_packets,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            DirectArchiveMuxBucket::FastMultiStream,
            false,
        );
    }

    if let Some(gap_us) = direct_archive_fast_interleave_fallback_gap_us(
        mapped,
        &previous_packet,
        output_time_bases,
        pending_packets,
    ) {
        *mux_mode = DirectArchiveMuxMode::ReorderFallback;
        stats
            .direct_mux_mode
            .store(mux_mode.as_usize(), Ordering::Relaxed);
        stats
            .direct_reorder_fallbacks
            .fetch_add(1, Ordering::Relaxed);
        stats
            .direct_reorder_fallback_max_gap_us
            .fetch_max(gap_us, Ordering::Relaxed);

        push_direct_archive_ready_packet(
            mapped,
            previous_packet,
            output_time_bases,
            stream_priorities,
            ready_packets,
            ready_serial,
            ready_streams_seen,
        );

        return drain_direct_archive_ready_packets(
            pending_packets,
            output_time_bases,
            max_sample_durations,
            ready_streams_seen,
            ready_packets,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            DirectArchiveMuxBucket::ReorderFallback,
            false,
        );
    }

    write_direct_packet_to_output(
        &mut previous_packet,
        mapped,
        octx,
        stats,
        last_mux_dts_by_stream,
        last_mux_duration_by_stream,
        mux_dts_history_by_stream,
        false,
        Some(DirectArchiveMuxBucket::FastMultiStream),
        max_duration,
    )
}

fn write_direct_archive_single_stream_packet(
    packet: ffmpeg::Packet,
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_streams_seen: &mut [bool],
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    max_duration_multiplier: i64,
    max_duration: Option<i64>,
) -> Result<(), String> {
    // Most cameras on the large live nodes are video-only. They still need the
    // one-packet delay below so the previous sample duration can be derived
    // from the next DTS, but they do not need the multi-stream BinaryHeap
    // watermark path used to keep copied AAC close to matching video.
    let current_dts = packet.dts();

    if let Some(mut previous_packet) = pending_packets[0].replace(packet) {
        let duration = duration_from_next_dts_with_limits(
            previous_packet.dts(),
            current_dts,
            previous_packet.duration(),
            max_duration_multiplier,
            max_duration,
        );
        previous_packet.set_duration(duration);
        if let Some(seen) = ready_streams_seen.get_mut(0) {
            *seen = true;
        }
        write_direct_packet_to_output(
            &mut previous_packet,
            0,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            false,
            Some(DirectArchiveMuxBucket::SingleStream),
            max_duration,
        )?;
    }

    Ok(())
}

fn push_direct_archive_ready_packet(
    mapped: usize,
    packet: ffmpeg::Packet,
    output_time_bases: &[Rational],
    stream_priorities: &[u8],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
) {
    let sort_dts_us = output_time_bases
        .get(mapped)
        .map(|time_base| packet_sort_dts_us(&packet, *time_base))
        .unwrap_or_else(|| packet_sort_dts(&packet));
    let stream_priority = stream_priorities.get(mapped).copied().unwrap_or(2);
    let ready_packet = ReadyMuxPacket {
        sort_dts_us,
        stream_priority,
        stream: mapped,
        serial: *ready_serial,
        packet,
    };
    *ready_serial = ready_serial.wrapping_add(1);
    if let Some(seen) = ready_streams_seen.get_mut(mapped) {
        *seen = true;
    }
    ready_packets.push(Reverse(ready_packet));
}

fn drain_direct_archive_ready_packets(
    pending_packets: &[Option<ffmpeg::Packet>],
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    ready_streams_seen: &[bool],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    mux_bucket: DirectArchiveMuxBucket,
    force: bool,
) -> Result<(), String> {
    // Ready packets are already ordered on a common DTS timeline here. Feeding
    // them back into av_interleaved_write_frame lets movenc buffer a whole
    // segment and can collapse video default-sample-duration to 1 tick on some
    // AAC+H264 RTSP inputs, so use direct muxer writes for this path.
    let interleaved_output = false;
    let startup_ready = force || direct_archive_reorder_ready_to_start(ready_streams_seen);
    let watermark = if force {
        Some(i64::MAX)
    } else if !startup_ready {
        None
    } else {
        direct_archive_reorder_watermark(pending_packets, output_time_bases)
    };

    loop {
        let should_write = if !startup_ready {
            ready_packets.len() > DIRECT_ARCHIVE_REORDER_MAX_PACKETS
        } else if let Some(watermark) = watermark {
            ready_packets
                .peek()
                .map(|Reverse(packet)| packet.sort_dts_us <= watermark)
                .unwrap_or(false)
        } else {
            ready_packets.len() > DIRECT_ARCHIVE_REORDER_MAX_PACKETS
        };

        if !should_write {
            break;
        }

        let Some(Reverse(mut packet)) = ready_packets.pop() else {
            break;
        };
        write_direct_packet_to_output(
            &mut packet.packet,
            packet.stream,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            interleaved_output,
            Some(mux_bucket),
            max_sample_durations.get(packet.stream).copied().flatten(),
        )?;
    }

    while ready_packets.len() > DIRECT_ARCHIVE_REORDER_MAX_PACKETS {
        let Some(Reverse(mut packet)) = ready_packets.pop() else {
            break;
        };
        write_direct_packet_to_output(
            &mut packet.packet,
            packet.stream,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            interleaved_output,
            Some(mux_bucket),
            max_sample_durations.get(packet.stream).copied().flatten(),
        )?;
    }

    Ok(())
}

fn direct_archive_reorder_ready_to_start(ready_streams_seen: &[bool]) -> bool {
    ready_streams_seen.iter().all(|seen| *seen)
}

fn direct_archive_reorder_stream_priority(medium: media::Type) -> u8 {
    match medium {
        // If video and audio share the same DTS, write audio first. Some HLS
        // clients start live playback near the live edge and are sensitive to
        // initial audio being physically delayed behind a video burst.
        media::Type::Audio => 0,
        media::Type::Video => 1,
        _ => 2,
    }
}

fn direct_archive_reorder_watermark(
    pending_packets: &[Option<ffmpeg::Packet>],
    output_time_bases: &[Rational],
) -> Option<i64> {
    let mut watermark: Option<i64> = None;

    for (stream, packet) in pending_packets.iter().enumerate() {
        let packet = packet.as_ref()?;
        let time_base = output_time_bases
            .get(stream)
            .copied()
            .unwrap_or(Rational(1, 1));
        let dts_us = packet_sort_dts_us(packet, time_base);
        watermark = Some(watermark.map_or(dts_us, |current| current.min(dts_us)));
    }

    watermark
}

fn direct_archive_fast_interleave_fallback_gap_us(
    mapped: usize,
    packet: &ffmpeg::Packet,
    output_time_bases: &[Rational],
    pending_packets: &[Option<ffmpeg::Packet>],
) -> Option<u64> {
    let packet_dts_us = output_time_bases
        .get(mapped)
        .map(|time_base| packet_sort_dts_us(packet, *time_base))
        .unwrap_or_else(|| packet_sort_dts(packet));

    let oldest_other_pending_us = pending_packets
        .iter()
        .enumerate()
        .filter_map(|(stream, pending_packet)| {
            if stream == mapped {
                return None;
            }

            let pending_packet = pending_packet.as_ref()?;
            let time_base = output_time_bases
                .get(stream)
                .copied()
                .unwrap_or(Rational(1, 1));
            Some(packet_sort_dts_us(pending_packet, time_base))
        })
        .min()?;

    let gap_us = packet_dts_us.saturating_sub(oldest_other_pending_us);

    if gap_us > DIRECT_ARCHIVE_REORDER_FALLBACK_GAP_US {
        Some(gap_us as u64)
    } else {
        None
    }
}

fn flush_direct_archive_fast_packets(
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
    stream_priorities: &[u8],
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    mux_bucket: DirectArchiveMuxBucket,
) -> Result<(), String> {
    if !ready_packets.is_empty() {
        drain_direct_archive_ready_packets(
            pending_packets,
            output_time_bases,
            max_sample_durations,
            ready_streams_seen,
            ready_packets,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            mux_bucket,
            true,
        )?;
    }

    for (mapped, pending_packet) in pending_packets.iter_mut().enumerate() {
        if let Some(mut packet) = pending_packet.take() {
            if !ready_packets.is_empty() {
                push_direct_archive_ready_packet(
                    mapped,
                    packet,
                    output_time_bases,
                    stream_priorities,
                    ready_packets,
                    ready_serial,
                    ready_streams_seen,
                );
            } else {
                write_direct_packet_to_output(
                    &mut packet,
                    mapped,
                    octx,
                    stats,
                    last_mux_dts_by_stream,
                    last_mux_duration_by_stream,
                    mux_dts_history_by_stream,
                    false,
                    Some(mux_bucket),
                    max_sample_durations.get(mapped).copied().flatten(),
                )?;
            }
        }
    }

    if !ready_packets.is_empty() {
        drain_direct_archive_ready_packets(
            pending_packets,
            output_time_bases,
            max_sample_durations,
            ready_streams_seen,
            ready_packets,
            octx,
            stats,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            mux_dts_history_by_stream,
            mux_bucket,
            true,
        )?;
    }

    Ok(())
}

fn flush_direct_archive_reorder(
    pending_packets: &mut [Option<ffmpeg::Packet>],
    ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>,
    ready_serial: &mut u64,
    ready_streams_seen: &mut [bool],
    stream_priorities: &[u8],
    output_time_bases: &[Rational],
    max_sample_durations: &[Option<i64>],
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
) -> Result<(), String> {
    for (mapped, pending_packet) in pending_packets.iter_mut().enumerate() {
        if let Some(packet) = pending_packet.take() {
            push_direct_archive_ready_packet(
                mapped,
                packet,
                output_time_bases,
                stream_priorities,
                ready_packets,
                ready_serial,
                ready_streams_seen,
            );
        }
    }

    drain_direct_archive_ready_packets(
        pending_packets,
        output_time_bases,
        max_sample_durations,
        ready_streams_seen,
        ready_packets,
        octx,
        stats,
        last_mux_dts_by_stream,
        last_mux_duration_by_stream,
        mux_dts_history_by_stream,
        DirectArchiveMuxBucket::ReorderFallback,
        true,
    )
}

fn packet_sort_dts(packet: &ffmpeg::Packet) -> i64 {
    packet.dts().or_else(|| packet.pts()).unwrap_or(0)
}

fn packet_sort_dts_us(packet: &ffmpeg::Packet, time_base: Rational) -> i64 {
    let ticks = i128::from(packet_sort_dts(packet));
    let numerator = i128::from(time_base.0).max(1);
    let denominator = i128::from(time_base.1).max(1);
    let value = ticks.saturating_mul(numerator).saturating_mul(1_000_000) / denominator;
    value.clamp(i128::from(i64::MIN), i128::from(i64::MAX)) as i64
}

fn sanitize_direct_archive_packet_for_movenc(packet: &mut ffmpeg::Packet) {
    sanitize_direct_archive_packet_for_movenc_with_limits(packet, None);
}

fn direct_archive_movenc_safe_duration(duration: i64, max_duration: Option<i64>) -> i64 {
    let max_duration = max_duration
        .unwrap_or(DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS)
        .clamp(1, DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS);
    duration.clamp(1, max_duration)
}

fn direct_archive_movenc_max_timestamp(packet: &ffmpeg::Packet, max_duration: Option<i64>) -> i64 {
    let duration = direct_archive_movenc_safe_duration(packet.duration(), max_duration);
    i64::MAX.saturating_sub(duration.max(0))
}

fn sanitize_direct_archive_packet_for_movenc_with_limits(
    packet: &mut ffmpeg::Packet,
    max_duration: Option<i64>,
) {
    // This is the last barrier before libavformat/movenc. Earlier ingest
    // normalization keeps ordinary RTSP jitter monotonic, but a rare malformed
    // packet can still reach the muxer during segment flush/reorder. movenc has
    // process-aborting asserts such as `next_dts >= 0`; because this runs inside
    // the BEAM NIF process, never let a single stream hand it negative DTS or a
    // negative/overflowing next DTS.
    let original_dts = packet.dts();
    let original_pts = packet.pts();
    let original_duration = packet.duration();

    let duration = direct_archive_movenc_safe_duration(original_duration, max_duration);
    let max_timestamp = i64::MAX.saturating_sub(duration.max(0));

    let mut dts = original_dts.or(original_pts).unwrap_or(0);
    if dts < 0 {
        dts = 0;
    }
    if dts > max_timestamp {
        dts = max_timestamp;
    }

    let mut pts = original_pts.unwrap_or(dts);
    if pts < dts {
        pts = dts;
    }
    if pts > max_timestamp {
        pts = max_timestamp;
    }

    if original_dts != Some(dts) {
        packet.set_dts(Some(dts));
    }
    if original_pts != Some(pts) {
        packet.set_pts(Some(pts));
    }
    if original_duration != duration {
        packet.set_duration(duration);
    }
}

fn direct_archive_mux_guard_step(packet: &ffmpeg::Packet, max_duration: Option<i64>) -> i64 {
    cap_duration(packet.duration().max(1), max_duration)
}

fn enforce_direct_archive_muxer_monotonicity(
    packet: &mut ffmpeg::Packet,
    mapped: usize,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &[Option<i64>],
    stats: Option<&IngestStats>,
    max_duration: Option<i64>,
) {
    sanitize_direct_archive_packet_for_movenc_with_limits(packet, max_duration);
    if let Some(stats) = stats {
        stats
            .direct_mux_guard_checks
            .fetch_add(1, Ordering::Relaxed);
    }

    let Some(last_mux_dts) = last_mux_dts_by_stream.get_mut(mapped) else {
        return;
    };

    let Some(previous_dts) = *last_mux_dts else {
        *last_mux_dts = packet.dts();
        return;
    };

    let Some(current_dts) = packet.dts() else {
        return;
    };

    let max_timestamp = direct_archive_movenc_max_timestamp(packet, max_duration);
    let previous_dts = previous_dts.max(0).min(max_timestamp);
    let previous_duration = last_mux_duration_by_stream
        .get(mapped)
        .copied()
        .flatten()
        .map(|duration| direct_archive_movenc_safe_duration(duration, max_duration))
        .unwrap_or_else(|| direct_archive_mux_guard_step(packet, max_duration));
    let minimum_dts = previous_dts
        .saturating_add(previous_duration)
        .min(max_timestamp);

    if current_dts < minimum_dts {
        let shift = minimum_dts.saturating_sub(current_dts);
        if let Some(stats) = stats {
            let shift_ticks = shift.max(0) as u64;
            stats
                .direct_mux_guard_adjustments
                .fetch_add(1, Ordering::Relaxed);
            stats
                .direct_mux_guard_shift_ticks
                .fetch_add(shift_ticks, Ordering::Relaxed);
            update_atomic_max(&stats.direct_mux_guard_max_shift_ticks, shift_ticks);
        }
        packet.set_dts(Some(minimum_dts));
        packet.set_pts(Some(
            packet
                .pts()
                .map(|pts| pts.saturating_add(shift).max(minimum_dts))
                .unwrap_or(minimum_dts),
        ));
        sanitize_direct_archive_packet_for_movenc_with_limits(packet, max_duration);
        let dts = packet.dts().unwrap_or(minimum_dts);
        *last_mux_dts = Some(dts);
        return;
    }

    *last_mux_dts = Some(current_dts);
}

fn validate_direct_archive_packet_for_movenc(
    packet: &ffmpeg::Packet,
    mapped: usize,
    max_duration: Option<i64>,
) -> Result<(), String> {
    let dts = packet.dts().or_else(|| packet.pts()).unwrap_or(0);
    let duration = direct_archive_movenc_safe_duration(packet.duration(), max_duration);

    if dts < 0 {
        return Err(format!(
            "direct_archive_movenc_packet_guard_negative_dts:stream={mapped}:dts={dts}"
        ));
    }

    if packet.pts().unwrap_or(dts) < dts {
        return Err(format!(
            "direct_archive_movenc_packet_guard_pts_before_dts:stream={mapped}:pts={}:dts={dts}",
            packet.pts().unwrap_or(dts)
        ));
    }

    if dts > i64::MAX.saturating_sub(duration) {
        return Err(format!(
            "direct_archive_movenc_packet_guard_next_dts_overflow:stream={mapped}:dts={dts}:duration={duration}"
        ));
    }

    Ok(())
}

fn flush_pending_packets(
    pending_packets: &mut [Option<ffmpeg::Packet>],
    octx: &mut format::context::Output,
) -> Result<(), String> {
    let interleaved_output = pending_packets.len() > 1;

    for pending_packet in pending_packets {
        if let Some(mut packet) = pending_packet.take() {
            write_packet_to_output(&mut packet, octx, interleaved_output)?;
        }
    }

    Ok(())
}

fn write_packet_to_output(
    packet: &mut ffmpeg::Packet,
    octx: &mut format::context::Output,
    interleaved: bool,
) -> Result<(), String> {
    sanitize_direct_archive_packet_for_movenc(packet);
    write_packet_to_output_raw(packet, octx, interleaved)
}

fn write_packet_to_output_raw(
    packet: &mut ffmpeg::Packet,
    octx: &mut format::context::Output,
    interleaved: bool,
) -> Result<(), String> {
    if interleaved {
        packet
            .write_interleaved(octx)
            .map_err(|e| format!("write_packet_failed:{e}"))
    } else {
        packet
            .write(octx)
            .map(|_| ())
            .map_err(|e| format!("write_packet_failed:{e}"))
    }
}

fn record_direct_archive_mux_dts(
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    mapped: usize,
    dts: Option<i64>,
    duration: i64,
) {
    let Some(dts) = dts else {
        return;
    };
    let Some(history) = mux_dts_history_by_stream.get_mut(mapped) else {
        return;
    };
    let sample = DirectArchiveMuxSample {
        dts,
        duration: duration.max(1),
    };
    if history.last().map(|last| last.dts) != Some(dts) {
        history.push(sample);
    } else if let Some(last) = history.last_mut() {
        *last = sample;
    }
}

fn write_direct_packet_to_output(
    packet: &mut ffmpeg::Packet,
    mapped: usize,
    octx: &mut format::context::Output,
    stats: &IngestStats,
    last_mux_dts_by_stream: &mut [Option<i64>],
    last_mux_duration_by_stream: &mut [Option<i64>],
    mux_dts_history_by_stream: &mut [Vec<DirectArchiveMuxSample>],
    interleaved: bool,
    mux_bucket: Option<DirectArchiveMuxBucket>,
    max_duration: Option<i64>,
) -> Result<(), String> {
    // `writePacketNs` covers timestamp/reorder/mux bookkeeping around the
    // packet. This counter isolates the actual FFmpeg muxer write, so live
    // CPU diagnosis can tell whether the cost is our Rust hot path or
    // av_write_frame/movenc/syscall work.
    let call_count = stats
        .direct_output_write_calls
        .fetch_add(1, Ordering::Relaxed)
        .saturating_add(1);
    if let Some(data) = packet.data() {
        stats
            .direct_output_write_bytes
            .fetch_add(data.len() as u64, Ordering::Relaxed);
    }

    // Last guard before movenc for the direct archive path. The normal timestamp
    // normalization runs before packets enter the one-packet delay/reorder
    // queues, but a late malformed RTSP packet can still become non-monotonic
    // relative to packets already handed to movenc during segment flush.
    if direct_archive_mux_guard_enabled() {
        enforce_direct_archive_muxer_monotonicity(
            packet,
            mapped,
            last_mux_dts_by_stream,
            last_mux_duration_by_stream,
            Some(stats),
            max_duration,
        );
    } else {
        // A/B diagnostic mode: keep the non-negative movenc safety sanitize but
        // skip late monotonic DTS shifts to prove whether that guard perturbs the
        // FFmpeg muxer hot path under production load.
        sanitize_direct_archive_packet_for_movenc_with_limits(packet, max_duration);
    }
    validate_direct_archive_packet_for_movenc(packet, mapped, max_duration)?;
    // The guard/sanitize path above already applies the movenc barrier. Keep the
    // hot direct path on the raw writer so every packet is sanitized once, and
    // so directOutputWrite measures the FFmpeg write call instead of guard
    // bookkeeping.
    let cpu_start = if direct_output_write_cpu_profile_enabled(call_count) {
        thread_cpu_time_ns()
    } else {
        None
    };
    let write_start = Instant::now();
    let (result, avio_counters) =
        with_avio_output_write_counters(|| write_packet_to_output_raw(packet, octx, interleaved));
    let write_elapsed_ns = duration_to_ns(write_start.elapsed());
    let write_self_ns = write_elapsed_ns
        .saturating_sub(avio_counters.file_write_ns)
        .saturating_sub(avio_counters.gateway_wait_ns);
    stats
        .direct_output_write_ns
        .fetch_add(write_elapsed_ns, Ordering::Relaxed);
    stats
        .direct_output_write_self_ns
        .fetch_add(write_self_ns, Ordering::Relaxed);
    stats
        .direct_output_write_file_ns
        .fetch_add(avio_counters.file_write_ns, Ordering::Relaxed);
    stats
        .direct_output_write_gateway_wait_ns
        .fetch_add(avio_counters.gateway_wait_ns, Ordering::Relaxed);
    stats
        .direct_output_write_avio_callbacks
        .fetch_add(avio_counters.callbacks, Ordering::Relaxed);
    stats
        .direct_output_write_avio_bytes
        .fetch_add(avio_counters.bytes, Ordering::Relaxed);
    record_direct_output_write_duration(stats, write_elapsed_ns);
    update_atomic_max(&stats.direct_output_write_max_ns, write_elapsed_ns);
    if write_elapsed_ns >= DIRECT_OUTPUT_WRITE_SLOW_CALL_NS {
        stats
            .direct_output_write_slow_calls
            .fetch_add(1, Ordering::Relaxed);
    }
    // Mux bucket CPU counters intentionally wrap this call. Bucketed output-write
    // counters let BEAM subtract the nested write cost from labels like
    // `fallbackCPU`, so reorder diagnostics do not blame FFmpeg/syscall writes.
    add_direct_output_write_bucket_ns(stats, mux_bucket, write_elapsed_ns);

    if let (Some(start), Some(finish)) = (cpu_start, thread_cpu_time_ns()) {
        let cpu_elapsed_ns = finish.saturating_sub(start);
        stats
            .direct_output_write_thread_cpu_ns
            .fetch_add(cpu_elapsed_ns, Ordering::Relaxed);
        add_direct_output_write_bucket_cpu_ns(stats, mux_bucket, cpu_elapsed_ns);
    }

    if result.is_ok() {
        record_direct_archive_mux_dts(
            mux_dts_history_by_stream,
            mapped,
            packet.dts(),
            direct_archive_movenc_safe_duration(packet.duration(), max_duration),
        );
        if let Some(last_duration) = last_mux_duration_by_stream.get_mut(mapped) {
            *last_duration = Some(packet.duration());
        }
    }

    result
}

fn finish_output(
    pending_packets: &mut [Option<ffmpeg::Packet>],
    octx: &mut format::context::Output,
) -> Result<(), String> {
    let flush_result = flush_pending_packets(pending_packets, octx);
    let trailer_result = octx
        .write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"));

    flush_result.and(trailer_result)
}

fn maybe_broadcast_webrtc_sample(
    config: &IngestConfig,
    stats: &IngestStats,
    stream_info: &InputStreamInfo,
    packet: &ffmpeg::Packet,
    input_time_base: Rational,
    estimated_duration: i64,
) {
    let Some(data) = packet.data() else {
        return;
    };

    if data.is_empty() {
        return;
    }

    let any_sessions = webrtc_live::has_any_sessions();

    match stream_info.medium {
        media::Type::Video => match stream_info.codec_id {
            codec::Id::H264 => {
                let has_viewers =
                    any_sessions && webrtc_live::has_h264_sessions(&config.camera_name);

                if !has_viewers && !config.webrtc_fast_start {
                    return;
                }

                if !has_viewers && !packet.is_key() {
                    return;
                }

                if !has_viewers && webrtc_live::h264_startup_keyframe_fresh(&config.camera_name) {
                    return;
                }

                let duration =
                    sample_duration(packet.duration(), input_time_base, estimated_duration);
                let parameter_sets = if packet.is_key() {
                    stream_info.h264_parameter_sets.clone()
                } else {
                    Vec::new()
                };

                let Some(sample_data) = h264_sample_bytes(data, &parameter_sets, packet.is_key())
                else {
                    return;
                };

                let sample = webrtc_live::WebrtcSample {
                    data: sample_data,
                    duration,
                    keyframe: packet.is_key(),
                };

                if sample.keyframe && (has_viewers || config.webrtc_fast_start) {
                    webrtc_live::cache_h264_keyframe(&config.camera_name, sample.clone());
                }

                if has_viewers {
                    let _broadcast_timer = elapsed_counter(&stats.webrtc_broadcast_ns);
                    webrtc_live::broadcast_h264_sample(&config.camera_name, sample);
                }
            }

            codec::Id::HEVC => {
                let has_viewers =
                    any_sessions && webrtc_live::has_h265_sessions(&config.camera_name);

                if !has_viewers && !config.webrtc_fast_start {
                    return;
                }

                if !has_viewers && !packet.is_key() {
                    return;
                }

                if !has_viewers && webrtc_live::h265_startup_keyframe_fresh(&config.camera_name) {
                    return;
                }

                let duration =
                    sample_duration(packet.duration(), input_time_base, estimated_duration);
                let parameter_sets = if packet.is_key() {
                    stream_info.hevc_parameter_sets.clone()
                } else {
                    Vec::new()
                };

                let Some(sample_data) = hevc_sample_bytes(data, &parameter_sets, packet.is_key())
                else {
                    return;
                };

                let sample = webrtc_live::WebrtcSample {
                    data: sample_data,
                    duration,
                    keyframe: packet.is_key(),
                };

                if sample.keyframe && (has_viewers || config.webrtc_fast_start) {
                    webrtc_live::cache_h265_keyframe(&config.camera_name, sample.clone());
                }

                if has_viewers {
                    let _broadcast_timer = elapsed_counter(&stats.webrtc_broadcast_ns);
                    webrtc_live::broadcast_h265_sample(&config.camera_name, sample);
                }
            }

            _other => {}
        },

        media::Type::Audio => {
            if !config.copy_audio || !any_sessions {
                return;
            }

            let Some(duration) = g711_passthrough_duration(
                data.len(),
                packet.duration(),
                input_time_base,
                estimated_duration,
                stream_info.audio_sample_rate,
            ) else {
                return;
            };

            let sample = webrtc_live::WebrtcSample {
                data: bytes::Bytes::copy_from_slice(data),
                duration,
                keyframe: false,
            };

            match stream_info.codec_id {
                codec::Id::PCM_ALAW => {
                    if webrtc_live::has_pcma_sessions(&config.camera_name) {
                        let _broadcast_timer = elapsed_counter(&stats.webrtc_broadcast_ns);
                        webrtc_live::broadcast_pcma_sample(&config.camera_name, sample);
                    }
                }

                codec::Id::PCM_MULAW => {
                    if webrtc_live::has_pcmu_sessions(&config.camera_name) {
                        let _broadcast_timer = elapsed_counter(&stats.webrtc_broadcast_ns);
                        webrtc_live::broadcast_pcmu_sample(&config.camera_name, sample);
                    }
                }

                _other => {}
            }
        }

        _other => {}
    }
}

fn hls_audio_codec_compatible(codec_id: codec::Id) -> bool {
    matches!(
        codec_id,
        codec::Id::AAC | codec::Id::AAC_LATM | codec::Id::AC3 | codec::Id::EAC3
    )
}

fn copy_audio_stream(config: &IngestConfig, codec_id: codec::Id) -> bool {
    config.copy_audio
        && matches!(config.audio_codec, AudioCodecMode::Copy)
        && hls_audio_codec_compatible(codec_id)
}

fn transcode_audio_to_aac(config: &IngestConfig) -> bool {
    config.copy_audio && matches!(config.audio_codec, AudioCodecMode::Aac)
}

fn aac_audio_specific_config_from_adts(data: &[u8]) -> Option<[u8; 2]> {
    if data.len() < 7 {
        return None;
    }

    if data[0] != 0xff || (data[1] & 0xf0) != 0xf0 {
        return None;
    }

    let layer = (data[1] & 0x06) >> 1;
    if layer != 0 {
        return None;
    }

    let audio_object_type = ((data[2] & 0xc0) >> 6).saturating_add(1);
    let sampling_frequency_index = (data[2] & 0x3c) >> 2;
    let channel_configuration = ((data[2] & 0x01) << 2) | ((data[3] & 0xc0) >> 6);

    if audio_object_type == 0 || audio_object_type > 31 || sampling_frequency_index == 0x0f {
        return None;
    }

    aac_audio_specific_config_from_parts(
        audio_object_type,
        sampling_frequency_index,
        channel_configuration,
    )
}

fn aac_audio_specific_config_from_parameters(parameters: &codec::Parameters) -> Option<[u8; 2]> {
    let (sample_rate, profile) = unsafe {
        let params = parameters.as_ptr();
        (positive_u32((*params).sample_rate), (*params).profile)
    };

    aac_audio_specific_config_from_stream_values(
        sample_rate?,
        audio_channels_from_parameters(parameters),
        Some(profile),
    )
}

fn aac_audio_specific_config_from_stream_info(info: &InputStreamInfo) -> Option<[u8; 2]> {
    aac_audio_specific_config_from_stream_values(info.audio_sample_rate?, info.audio_channels, None)
}

fn aac_audio_specific_config_from_stream_values(
    sample_rate: u32,
    channels: Option<u8>,
    profile: Option<i32>,
) -> Option<[u8; 2]> {
    let sampling_frequency_index = aac_sampling_frequency_index(sample_rate)?;
    let channel_configuration = channels
        .filter(|channels| (1..=7).contains(channels))
        .unwrap_or(1);
    let audio_object_type = aac_audio_object_type_from_profile(profile);

    aac_audio_specific_config_from_parts(
        audio_object_type,
        sampling_frequency_index,
        channel_configuration,
    )
}

fn aac_audio_specific_config_from_parts(
    audio_object_type: u8,
    sampling_frequency_index: u8,
    channel_configuration: u8,
) -> Option<[u8; 2]> {
    if audio_object_type == 0
        || audio_object_type > 31
        || sampling_frequency_index > 12
        || channel_configuration > 7
    {
        return None;
    }

    Some([
        (audio_object_type << 3) | (sampling_frequency_index >> 1),
        ((sampling_frequency_index & 0x01) << 7) | (channel_configuration << 3),
    ])
}

fn aac_sampling_frequency_index(sample_rate: u32) -> Option<u8> {
    match sample_rate {
        96_000 => Some(0),
        88_200 => Some(1),
        64_000 => Some(2),
        48_000 => Some(3),
        44_100 => Some(4),
        32_000 => Some(5),
        24_000 => Some(6),
        22_050 => Some(7),
        16_000 => Some(8),
        12_000 => Some(9),
        11_025 => Some(10),
        8_000 => Some(11),
        7_350 => Some(12),
        _ => None,
    }
}

fn aac_audio_object_type_from_profile(profile: Option<i32>) -> u8 {
    match profile {
        Some(value) if value == ffi::FF_PROFILE_AAC_MAIN => 1,
        Some(value) if value == ffi::FF_PROFILE_AAC_SSR => 3,
        Some(value) if value == ffi::FF_PROFILE_AAC_LTP => 4,
        _ => 2,
    }
}

fn g711_passthrough_duration(
    data_len: usize,
    packet_duration: i64,
    input_time_base: Rational,
    estimated_duration: i64,
    sample_rate: Option<u32>,
) -> Option<Duration> {
    let sample_rate = sample_rate.unwrap_or(8_000);

    if data_len == 0 || sample_rate != 8_000 {
        return None;
    }

    if packet_duration > 1 || estimated_duration > 1 {
        return Some(sample_duration(
            packet_duration,
            input_time_base,
            estimated_duration,
        ));
    }

    let seconds = (data_len as f64 / f64::from(sample_rate)).clamp(0.001, 1.0);
    Some(Duration::from_secs_f64(seconds))
}

fn h264_sample_bytes(
    data: &[u8],
    parameter_sets: &[Vec<u8>],
    keyframe: bool,
) -> Option<bytes::Bytes> {
    if data.is_empty() {
        return None;
    }

    let mut sample = if has_annex_b_start_code(data) {
        data.to_vec()
    } else if let Some(converted) = avcc_to_annex_b(data) {
        converted
    } else {
        data.to_vec()
    };

    if keyframe && !parameter_sets.is_empty() && !h264_sample_has_parameter_sets(&sample) {
        let mut prefixed = Vec::with_capacity(parameter_sets_size(parameter_sets) + sample.len());

        for parameter_set in parameter_sets {
            prefixed.extend_from_slice(&[0, 0, 0, 1]);
            prefixed.extend_from_slice(parameter_set);
        }

        prefixed.append(&mut sample);
        sample = prefixed;
    }

    Some(bytes::Bytes::from(sample))
}

fn hevc_sample_bytes(
    data: &[u8],
    parameter_sets: &[Vec<u8>],
    keyframe: bool,
) -> Option<bytes::Bytes> {
    let nals = hevc_packet_nals(data);
    if nals.is_empty() {
        return None;
    }

    let mut sample = annex_b_sample(&nals);

    if keyframe && !parameter_sets.is_empty() && !hevc_sample_has_parameter_sets(&sample) {
        let mut prefixed = Vec::with_capacity(parameter_sets_size(parameter_sets) + sample.len());

        for parameter_set in parameter_sets {
            prefixed.extend_from_slice(&[0, 0, 0, 1]);
            prefixed.extend_from_slice(parameter_set);
        }

        prefixed.append(&mut sample);
        sample = prefixed;
    }

    Some(bytes::Bytes::from(sample))
}

fn repair_output_hevc_extradata(
    octx: &mut format::context::Output,
    output_stream_index: usize,
    packet_data: &[u8],
) -> Result<Option<bool>, String> {
    let mut stream = octx
        .stream_mut(output_stream_index)
        .ok_or_else(|| "hevc_output_stream_missing".to_string())?;

    unsafe {
        let stream_ptr = stream.as_mut_ptr();
        if stream_ptr.is_null() || (*stream_ptr).codecpar.is_null() {
            return Ok(None);
        }

        repair_hevc_codecpar_extradata((*stream_ptr).codecpar, packet_data)
    }
}

fn repair_h264_parameters_extradata(
    parameters: &mut codec::Parameters,
    packet_data: &[u8],
) -> Result<Option<bool>, String> {
    let packet_sets = h264_packet_parameter_sets(packet_data);

    if packet_sets.is_empty() {
        return Ok(None);
    }

    let Some(avcc) = h264_avcc_from_parameter_sets(&packet_sets) else {
        return Ok(None);
    };

    unsafe {
        let params = parameters.as_mut_ptr();

        if params.is_null() || (*params).codec_id != codec::Id::H264.into() {
            return Ok(None);
        }

        let existing_size = if (*params).extradata.is_null() || (*params).extradata_size <= 0 {
            0
        } else {
            (*params).extradata_size as usize
        };

        if existing_size >= avcc.len() {
            return Ok(Some(false));
        }

        replace_codecpar_extradata(params, &avcc)?;
        Ok(Some(true))
    }
}

fn repair_hevc_parameters_extradata(
    parameters: &mut codec::Parameters,
    packet_data: &[u8],
) -> Result<Option<bool>, String> {
    unsafe { repair_hevc_codecpar_extradata(parameters.as_mut_ptr(), packet_data) }
}

unsafe fn repair_hevc_codecpar_extradata(
    params: *mut ffi::AVCodecParameters,
    packet_data: &[u8],
) -> Result<Option<bool>, String> {
    let packet_sets = hevc_packet_parameter_sets(packet_data);

    if packet_sets.is_empty() {
        return Ok(None);
    }

    if params.is_null()
        || (*params).codec_id != codec::Id::HEVC.into()
        || (*params).extradata.is_null()
        || (*params).extradata_size <= 0
    {
        return Ok(None);
    }

    let extradata =
        std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);
    let Some(repair) = repair_hevc_extradata_parameter_sets(extradata, &packet_sets) else {
        return Ok(None);
    };

    match repair {
        HevcExtradataRepair::Unchanged => Ok(Some(false)),
        HevcExtradataRepair::Repaired(repaired) => {
            replace_codecpar_extradata(params, &repaired)?;
            Ok(Some(true))
        }
    }
}

fn output_hevc_extradata_needs_packet_repair(
    octx: &mut format::context::Output,
    output_stream_index: usize,
) -> Result<bool, String> {
    let mut stream = octx
        .stream_mut(output_stream_index)
        .ok_or_else(|| "hevc_output_stream_missing".to_string())?;

    unsafe {
        let stream_ptr = stream.as_mut_ptr();
        if stream_ptr.is_null() || (*stream_ptr).codecpar.is_null() {
            return Ok(false);
        }

        let params = (*stream_ptr).codecpar;
        if (*params).codec_id != codec::Id::HEVC.into()
            || (*params).extradata.is_null()
            || (*params).extradata_size <= 0
        {
            return Ok(false);
        }

        let extradata =
            std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);

        Ok(hevc_extradata_needs_packet_repair(extradata))
    }
}

unsafe fn replace_codecpar_extradata(
    params: *mut ffi::AVCodecParameters,
    extradata: &[u8],
) -> Result<(), String> {
    let padding = ffi::AV_INPUT_BUFFER_PADDING_SIZE as usize;
    let allocation_size = extradata
        .len()
        .checked_add(padding)
        .ok_or_else(|| "codecpar_extradata_too_large".to_string())?;
    let ptr = ffi::av_mallocz(allocation_size) as *mut u8;

    if ptr.is_null() {
        return Err("codecpar_extradata_alloc_failed".to_string());
    }

    std::ptr::copy_nonoverlapping(extradata.as_ptr(), ptr, extradata.len());

    if !(*params).extradata.is_null() {
        ffi::av_free((*params).extradata as *mut libc::c_void);
    }

    (*params).extradata = ptr;
    (*params).extradata_size = extradata.len() as i32;
    Ok(())
}

enum HevcExtradataRepair {
    Unchanged,
    Repaired(Vec<u8>),
}

fn hevc_extradata_needs_packet_repair(extradata: &[u8]) -> bool {
    if extradata.len() >= 23 && extradata[0] == 1 {
        return hevc_hvcc_needs_packet_repair(extradata);
    }

    if has_annex_b_start_code(extradata) {
        return hevc_annex_b_needs_packet_repair(extradata);
    }

    false
}

fn hevc_hvcc_needs_packet_repair(hvcc: &[u8]) -> bool {
    if hvcc.len() < 23 || hvcc[0] != 1 {
        return false;
    }

    let mut pos = 23usize;
    let mut has_vps = false;
    let mut has_sps = false;
    let mut has_pps = false;
    let mut has_short_parameter_set = false;

    for _ in 0..hvcc[22] {
        if pos + 3 > hvcc.len() {
            return false;
        }

        let nal_type = hvcc[pos] & 0x3f;
        pos += 1;

        let count = u16::from_be_bytes([hvcc[pos], hvcc[pos + 1]]) as usize;
        pos += 2;

        for _ in 0..count {
            let Some(nal) = read_hvcc_nal(hvcc, &mut pos) else {
                return false;
            };

            match nal_type {
                HEVC_NAL_VPS => {
                    has_vps = true;
                    has_short_parameter_set |= nal.len() < 12;
                }
                HEVC_NAL_SPS => {
                    has_sps = true;
                    has_short_parameter_set |= nal.len() < 20;
                }
                HEVC_NAL_PPS => {
                    has_pps = true;
                    has_short_parameter_set |= nal.len() < 5;
                }
                _ => {}
            }
        }
    }

    pos == hvcc.len() && (has_short_parameter_set || !has_vps || !has_sps || !has_pps)
}

fn hevc_annex_b_needs_packet_repair(data: &[u8]) -> bool {
    let mut has_vps = false;
    let mut has_sps = false;
    let mut has_pps = false;
    let mut has_short_parameter_set = false;

    for nal in split_annex_b_nals(data) {
        let Some(nal_type) = hevc_nal_type(&nal) else {
            continue;
        };

        match nal_type {
            HEVC_NAL_VPS => {
                has_vps = true;
                has_short_parameter_set |= nal.len() < 12;
            }
            HEVC_NAL_SPS => {
                has_sps = true;
                has_short_parameter_set |= nal.len() < 20;
            }
            HEVC_NAL_PPS => {
                has_pps = true;
                has_short_parameter_set |= nal.len() < 5;
            }
            _ => {}
        }
    }

    has_short_parameter_set || !has_vps || !has_sps || !has_pps
}

fn repair_hevc_extradata_parameter_sets(
    extradata: &[u8],
    packet_sets: &[(u8, Vec<u8>)],
) -> Option<HevcExtradataRepair> {
    if extradata.len() >= 23 && extradata[0] == 1 {
        return repair_hevc_hvcc_parameter_sets(extradata, packet_sets);
    }

    if has_annex_b_start_code(extradata) {
        return repair_hevc_annex_b_parameter_sets(extradata, packet_sets);
    }

    None
}

fn repair_hevc_hvcc_parameter_sets(
    hvcc: &[u8],
    packet_sets: &[(u8, Vec<u8>)],
) -> Option<HevcExtradataRepair> {
    if hvcc.len() < 23 || hvcc[0] != 1 {
        return None;
    }

    let mut pos = 23usize;
    let mut changed = false;
    let mut out = Vec::with_capacity(hvcc.len() + 32);
    out.extend_from_slice(&hvcc[..23]);

    for _ in 0..hvcc[22] {
        if pos + 3 > hvcc.len() {
            return None;
        }

        let header = hvcc[pos];
        pos += 1;
        let nal_type = header & 0x3f;
        let count = u16::from_be_bytes([hvcc[pos], hvcc[pos + 1]]) as usize;
        pos += 2;

        let mut nals = Vec::with_capacity(count.max(1));

        for _ in 0..count {
            let nal = read_hvcc_nal(hvcc, &mut pos)?;
            nals.push(nal);
        }

        if matches!(nal_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS) {
            if let Some(packet_nal) = packet_sets
                .iter()
                .find_map(|(packet_type, nal)| (*packet_type == nal_type).then_some(nal))
            {
                let should_replace = nals.is_empty()
                    || nals
                        .iter()
                        .any(|existing| existing.len() < packet_nal.len());

                if should_replace {
                    nals.clear();
                    nals.push(packet_nal.clone());
                    changed = true;
                }
            }
        }

        out.push(header);
        out.extend_from_slice(&(nals.len() as u16).to_be_bytes());

        for nal in nals {
            if nal.len() > u16::MAX as usize {
                return None;
            }

            out.extend_from_slice(&(nal.len() as u16).to_be_bytes());
            out.extend_from_slice(&nal);
        }
    }

    if pos != hvcc.len() {
        return None;
    }

    Some(if changed {
        HevcExtradataRepair::Repaired(out)
    } else {
        HevcExtradataRepair::Unchanged
    })
}

fn repair_hevc_annex_b_parameter_sets(
    data: &[u8],
    packet_sets: &[(u8, Vec<u8>)],
) -> Option<HevcExtradataRepair> {
    let mut nals = split_annex_b_nals(data);

    if nals.is_empty() {
        return None;
    }

    let mut changed = false;

    for nal in &mut nals {
        let Some(nal_type) = hevc_nal_type(nal) else {
            continue;
        };

        if !matches!(nal_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS) {
            continue;
        }

        if let Some(packet_nal) = packet_sets
            .iter()
            .find_map(|(packet_type, packet_nal)| (*packet_type == nal_type).then_some(packet_nal))
        {
            if nal.len() < packet_nal.len() {
                *nal = packet_nal.clone();
                changed = true;
            }
        }
    }

    let mut existing_types = nals
        .iter()
        .filter_map(|nal| hevc_nal_type(nal))
        .collect::<Vec<_>>();

    for (packet_type, packet_nal) in packet_sets {
        if matches!(*packet_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS)
            && !existing_types
                .iter()
                .any(|existing| existing == packet_type)
        {
            nals.push(packet_nal.clone());
            existing_types.push(*packet_type);
            changed = true;
        }
    }

    if !changed {
        return Some(HevcExtradataRepair::Unchanged);
    }

    let mut out = Vec::with_capacity(data.len() + 32);

    for nal in nals {
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(&nal);
    }

    Some(HevcExtradataRepair::Repaired(out))
}

fn read_hvcc_nal(data: &[u8], pos: &mut usize) -> Option<Vec<u8>> {
    if *pos + 2 > data.len() {
        return None;
    }

    let len = u16::from_be_bytes([data[*pos], data[*pos + 1]]) as usize;
    *pos += 2;

    if len == 0 || *pos + len > data.len() {
        return None;
    }

    let nal = data[*pos..*pos + len].to_vec();
    *pos += len;
    Some(nal)
}

fn hevc_packet_parameter_sets(data: &[u8]) -> Vec<(u8, Vec<u8>)> {
    hevc_packet_nals(data)
        .into_iter()
        .filter_map(|nal| {
            let nal_type = hevc_nal_type(&nal)?;

            if matches!(nal_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS) {
                Some((nal_type, nal))
            } else {
                None
            }
        })
        .fold(Vec::new(), |mut acc, (nal_type, nal)| {
            if !acc
                .iter()
                .any(|(existing_type, _)| *existing_type == nal_type)
            {
                acc.push((nal_type, nal));
            }

            acc
        })
}

fn hevc_packet_nals(data: &[u8]) -> Vec<Vec<u8>> {
    if data.is_empty() {
        return Vec::new();
    }

    if has_annex_b_start_code(data) {
        return split_annex_b_nals(data);
    }

    for length_size in [4usize, 2, 3, 1] {
        if let Some(nals) = length_prefixed_nals(data, length_size) {
            return nals;
        }
    }

    hevc_nal_type(data)
        .map(|_| vec![data.to_vec()])
        .unwrap_or_default()
}

fn annex_b_sample(nals: &[Vec<u8>]) -> Vec<u8> {
    let mut sample = Vec::with_capacity(parameter_sets_size(nals));

    for nal in nals {
        sample.extend_from_slice(&[0, 0, 0, 1]);
        sample.extend_from_slice(nal);
    }

    sample
}

fn length_prefixed_nals(data: &[u8], length_size: usize) -> Option<Vec<Vec<u8>>> {
    if length_size == 0 || length_size > 4 {
        return None;
    }

    let mut pos = 0usize;
    let mut nals = Vec::new();

    while pos + length_size <= data.len() {
        let mut len = 0usize;

        for byte in &data[pos..pos + length_size] {
            len = (len << 8) | usize::from(*byte);
        }

        pos += length_size;

        if len == 0 || pos + len > data.len() {
            return None;
        }

        nals.push(data[pos..pos + len].to_vec());
        pos += len;
    }

    if pos == data.len() && !nals.is_empty() {
        Some(nals)
    } else {
        None
    }
}

fn hevc_nal_type(nal: &[u8]) -> Option<u8> {
    nal.first().map(|header| (header >> 1) & 0x3f)
}

fn has_annex_b_start_code(data: &[u8]) -> bool {
    data.starts_with(&[0, 0, 1]) || data.starts_with(&[0, 0, 0, 1])
}

fn avcc_to_annex_b(data: &[u8]) -> Option<Vec<u8>> {
    let mut pos = 0usize;
    let mut units = 0usize;
    let mut out = Vec::with_capacity(data.len() + 16);

    while pos + 4 <= data.len() {
        let len =
            u32::from_be_bytes([data[pos], data[pos + 1], data[pos + 2], data[pos + 3]]) as usize;
        pos += 4;

        if len == 0 || pos + len > data.len() {
            return None;
        }

        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(&data[pos..pos + len]);
        pos += len;
        units += 1;
    }

    if pos == data.len() && units > 0 {
        Some(out)
    } else {
        None
    }
}

fn h264_parameter_sets(stream: &ffmpeg::format::stream::Stream<'_>) -> Vec<Vec<u8>> {
    let parameters = stream.parameters();

    unsafe {
        let params = parameters.as_ptr();

        if params.is_null() || (*params).extradata.is_null() || (*params).extradata_size <= 0 {
            return Vec::new();
        }

        let data =
            std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);

        if has_annex_b_start_code(data) {
            return annex_b_parameter_sets(data);
        }

        avcc_parameter_sets(data)
    }
}

fn h264_encoder_parameter_sets(encoder: &ffmpeg::codec::encoder::video::Encoder) -> Vec<Vec<u8>> {
    unsafe {
        let context = encoder.as_ptr();

        if context.is_null() || (*context).extradata.is_null() || (*context).extradata_size <= 0 {
            return Vec::new();
        }

        let data =
            std::slice::from_raw_parts((*context).extradata, (*context).extradata_size as usize);

        if has_annex_b_start_code(data) {
            return annex_b_parameter_sets(data);
        }

        avcc_parameter_sets(data)
    }
}

fn hevc_parameter_sets(stream: &ffmpeg::format::stream::Stream<'_>) -> Vec<Vec<u8>> {
    let parameters = stream.parameters();

    unsafe {
        let params = parameters.as_ptr();

        if params.is_null() || (*params).extradata.is_null() || (*params).extradata_size <= 0 {
            return Vec::new();
        }

        let data =
            std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);

        if has_annex_b_start_code(data) {
            return annex_b_hevc_parameter_sets(data);
        }

        hvcc_parameter_sets(data)
    }
}

fn hvcc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>> {
    if data.len() < 23 || data[0] != 1 {
        return Vec::new();
    }

    let mut pos = 23usize;
    let mut sets = Vec::new();

    for _ in 0..data[22] {
        if pos + 3 > data.len() {
            return Vec::new();
        }

        let nal_type = data[pos] & 0x3f;
        pos += 1;
        let count = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
        pos += 2;

        for _ in 0..count {
            let Some(nal) = read_hvcc_nal(data, &mut pos) else {
                return Vec::new();
            };

            if matches!(nal_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS) {
                sets.push(nal);
            }
        }
    }

    if pos == data.len() {
        sets
    } else {
        Vec::new()
    }
}

fn avcc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>> {
    if data.len() < 7 || data[0] != 1 {
        return Vec::new();
    }

    let mut pos = 6usize;
    let sps_count = data[5] & 0x1f;
    let mut sets = Vec::new();

    for _ in 0..sps_count {
        let Some(nal) = read_avcc_nal(data, &mut pos) else {
            return Vec::new();
        };
        sets.push(nal);
    }

    if pos >= data.len() {
        return sets;
    }

    let pps_count = data[pos];
    pos += 1;

    for _ in 0..pps_count {
        let Some(nal) = read_avcc_nal(data, &mut pos) else {
            return Vec::new();
        };
        sets.push(nal);
    }

    sets
}

fn h264_packet_parameter_sets(data: &[u8]) -> Vec<(u8, Vec<u8>)> {
    h264_packet_nals(data)
        .into_iter()
        .filter_map(|nal| {
            let nal_type = h264_nal_type(&nal)?;

            if matches!(nal_type, H264_NAL_SPS | H264_NAL_PPS) {
                Some((nal_type, nal))
            } else {
                None
            }
        })
        .fold(Vec::new(), |mut acc, (nal_type, nal)| {
            if !acc
                .iter()
                .any(|(existing_type, _)| *existing_type == nal_type)
            {
                acc.push((nal_type, nal));
            }

            acc
        })
}

fn h264_avcc_from_parameter_sets(packet_sets: &[(u8, Vec<u8>)]) -> Option<Vec<u8>> {
    let sps = packet_sets
        .iter()
        .find_map(|(nal_type, nal)| (*nal_type == H264_NAL_SPS).then_some(nal))?;
    let pps = packet_sets
        .iter()
        .find_map(|(nal_type, nal)| (*nal_type == H264_NAL_PPS).then_some(nal))?;

    if sps.len() < 4 || sps.len() > u16::MAX as usize || pps.len() > u16::MAX as usize {
        return None;
    }

    let mut avcc = Vec::with_capacity(11 + sps.len() + pps.len());
    avcc.push(1);
    avcc.push(sps[1]);
    avcc.push(sps[2]);
    avcc.push(sps[3]);
    avcc.push(0xff);
    avcc.push(0xe1);
    avcc.extend_from_slice(&(sps.len() as u16).to_be_bytes());
    avcc.extend_from_slice(sps);
    avcc.push(1);
    avcc.extend_from_slice(&(pps.len() as u16).to_be_bytes());
    avcc.extend_from_slice(pps);
    Some(avcc)
}

fn h264_packet_nals(data: &[u8]) -> Vec<Vec<u8>> {
    if data.is_empty() {
        return Vec::new();
    }

    if has_annex_b_start_code(data) {
        return split_annex_b_nals(data);
    }

    for length_size in [4usize, 2, 3, 1] {
        if let Some(nals) = length_prefixed_nals(data, length_size) {
            return nals;
        }
    }

    h264_nal_type(data)
        .map(|_| vec![data.to_vec()])
        .unwrap_or_default()
}

fn h264_nal_type(nal: &[u8]) -> Option<u8> {
    nal.first().map(|header| header & 0x1f)
}

fn read_avcc_nal(data: &[u8], pos: &mut usize) -> Option<Vec<u8>> {
    if *pos + 2 > data.len() {
        return None;
    }

    let len = u16::from_be_bytes([data[*pos], data[*pos + 1]]) as usize;
    *pos += 2;

    if len == 0 || *pos + len > data.len() {
        return None;
    }

    let nal = data[*pos..*pos + len].to_vec();
    *pos += len;
    Some(nal)
}

fn annex_b_parameter_sets(data: &[u8]) -> Vec<Vec<u8>> {
    split_annex_b_nals(data)
        .into_iter()
        .filter(|nal| {
            nal.first()
                .map(|header| matches!(header & 0x1f, 7 | 8))
                .unwrap_or(false)
        })
        .collect()
}

fn h264_sample_has_parameter_sets(sample: &[u8]) -> bool {
    split_annex_b_nals(sample).into_iter().any(|nal| {
        nal.first()
            .map(|header| matches!(header & 0x1f, 7 | 8))
            .unwrap_or(false)
    })
}

fn hevc_sample_has_parameter_sets(sample: &[u8]) -> bool {
    let mut has_vps = false;
    let mut has_sps = false;
    let mut has_pps = false;

    for nal_type in split_annex_b_nals(sample)
        .into_iter()
        .filter_map(|nal| hevc_nal_type(&nal))
    {
        match nal_type {
            HEVC_NAL_VPS => has_vps = true,
            HEVC_NAL_SPS => has_sps = true,
            HEVC_NAL_PPS => has_pps = true,
            _other => {}
        }
    }

    has_vps && has_sps && has_pps
}

fn annex_b_hevc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>> {
    split_annex_b_nals(data)
        .into_iter()
        .filter(|nal| {
            hevc_nal_type(nal)
                .map(|nal_type| matches!(nal_type, HEVC_NAL_VPS | HEVC_NAL_SPS | HEVC_NAL_PPS))
                .unwrap_or(false)
        })
        .collect()
}

fn split_annex_b_nals(data: &[u8]) -> Vec<Vec<u8>> {
    let mut nals = Vec::new();
    let mut pos = 0usize;

    while let Some((start, prefix_len)) = find_annex_b_start_code(data, pos) {
        let nal_start = start + prefix_len;
        let next = find_annex_b_start_code(data, nal_start)
            .map(|(next_start, _)| next_start)
            .unwrap_or(data.len());

        if nal_start < next {
            nals.push(data[nal_start..next].to_vec());
        }

        pos = next;
    }

    nals
}

fn find_annex_b_start_code(data: &[u8], start: usize) -> Option<(usize, usize)> {
    let mut pos = start;

    while pos + 3 <= data.len() {
        if data[pos..].starts_with(&[0, 0, 1]) {
            return Some((pos, 3));
        }

        if pos + 4 <= data.len() && data[pos..].starts_with(&[0, 0, 0, 1]) {
            return Some((pos, 4));
        }

        pos += 1;
    }

    None
}

fn parameter_sets_size(parameter_sets: &[Vec<u8>]) -> usize {
    parameter_sets
        .iter()
        .map(|parameter_set| 4 + parameter_set.len())
        .sum()
}

fn sample_duration(
    packet_duration: i64,
    input_time_base: Rational,
    estimated_duration: i64,
) -> Duration {
    let ticks = sane_duration(packet_duration, estimated_duration.max(1)).max(1);
    let numerator = i64::from(input_time_base.0).max(1) as f64;
    let denominator = i64::from(input_time_base.1).max(1) as f64;
    let seconds = (ticks as f64 * numerator / denominator).clamp(0.001, 1.0);
    Duration::from_secs_f64(seconds)
}

#[cfg(test)]
fn duration_from_next_dts(
    previous_dts: Option<i64>,
    current_dts: Option<i64>,
    fallback: i64,
) -> i64 {
    duration_from_next_dts_with_limits(
        previous_dts,
        current_dts,
        fallback,
        SANE_DURATION_MAX_MULTIPLIER,
        None,
    )
}

fn duration_from_next_dts_with_limits(
    previous_dts: Option<i64>,
    current_dts: Option<i64>,
    fallback: i64,
    max_multiplier: i64,
    max_duration: Option<i64>,
) -> i64 {
    let fallback = cap_duration(fallback, max_duration);

    match (previous_dts, current_dts) {
        (Some(previous_dts), Some(current_dts)) if current_dts > previous_dts => {
            sane_packet_duration_with_limits(
                current_dts.saturating_sub(previous_dts),
                fallback,
                max_multiplier,
                max_duration,
            )
        }
        _other => fallback,
    }
}

fn unwrap_dts(raw_dts: i64, state: &mut TimestampState) -> i64 {
    if let Some(last_raw_dts) = state.last_raw_dts {
        if raw_dts < last_raw_dts
            && last_raw_dts.saturating_sub(raw_dts) > RTP_TIMESTAMP_WRAP_THRESHOLD
        {
            state.wrap_offset = state.wrap_offset.saturating_add(RTP_TIMESTAMP_WRAP);
        } else if raw_dts > last_raw_dts
            && raw_dts.saturating_sub(last_raw_dts) > RTP_TIMESTAMP_WRAP_THRESHOLD
        {
            state.wrap_offset = state.wrap_offset.saturating_sub(RTP_TIMESTAMP_WRAP);
        }
    }

    state.last_raw_dts = Some(raw_dts);
    raw_dts.saturating_add(state.wrap_offset)
}

fn unwrap_pts(raw_pts: i64, wrap_offset: i64, unwrapped_dts: i64) -> i64 {
    let mut pts = raw_pts.saturating_add(wrap_offset);

    if pts.saturating_add(RTP_TIMESTAMP_WRAP_THRESHOLD) < unwrapped_dts {
        pts = pts.saturating_add(RTP_TIMESTAMP_WRAP);
    }

    pts
}

fn set_output_codec_tag(ost: &mut ffmpeg::format::stream::StreamMut<'_>, codec_id: codec::Id) {
    let codec_tag = match codec_id {
        // Fragmented MP4/HLS rejects some HEVC RTSP streams unless the output
        // sample entry is explicitly marked as hvc1, matching ffmpeg -tag:v hvc1.
        codec::Id::HEVC => u32::from_le_bytes(*b"hvc1"),
        _other => 0,
    };

    unsafe {
        (*ost.parameters().as_mut_ptr()).codec_tag = codec_tag;
    }
}

fn output_context(
    config: &IngestConfig,
) -> Result<(format::context::Output, Dictionary<'_>), String> {
    let mut output_options = Dictionary::new();

    match config.output_mode {
        IngestOutputMode::HlsFmp4Fragments => {
            output_options.set(
                "hls_time",
                &format_segment_duration(config.segment_duration),
            );
            output_options.set("hls_segment_type", "fmp4");
            output_options.set("hls_list_size", HLS_LIST_SIZE);
            output_options.set("hls_fmp4_init_filename", &config.init_filename);
            output_options.set("strftime", "1");
            output_options.set("strftime_mkdir", "1");
            output_options.set("hls_flags", "second_level_segment_index");
            output_options.set("hls_segment_filename", &config.segment_pattern);

            let octx = format::output_as(&config.playlist_path, "hls")
                .map_err(|e| format!("output_open_failed:{e}"))?;

            Ok((octx, output_options))
        }
        IngestOutputMode::ArchiveFmp4Segments
        | IngestOutputMode::ArchiveFmp4Direct
        | IngestOutputMode::ArchiveFmp4LiveBuffer => {
            output_options.set(
                "segment_time",
                &format_segment_duration(config.segment_duration),
            );
            output_options.set("segment_format", "mp4");
            output_options.set(
                "segment_format_options",
                "movflags=+frag_keyframe+empty_moov+default_base_moof",
            );
            output_options.set("segment_list", &config.playlist_path);
            output_options.set("segment_list_type", "m3u8");
            output_options.set("segment_list_size", "0");
            output_options.set("reset_timestamps", "1");
            output_options.set("strftime", "1");

            let octx = format::output_as(&config.segment_pattern, "segment")
                .map_err(|e| format!("output_open_failed:{e}"))?;

            Ok((octx, output_options))
        }
        IngestOutputMode::ArchiveFmp4Discard => {
            Err("archive_fmp4_discard_has_no_output_context".to_string())
        }
        IngestOutputMode::ArchiveFmp4TempOnly => {
            Err("archive_fmp4_temp_only_uses_direct_archive_context".to_string())
        }
        IngestOutputMode::StaticImageLive => {
            Err("static_image_live_has_no_output_context".to_string())
        }
    }
}

fn format_segment_duration(duration: f64) -> String {
    if duration.fract() == 0.0 {
        format!("{}", duration as i64)
    } else {
        let mut value = format!("{duration:.3}");
        while value.contains('.') && value.ends_with('0') {
            value.pop();
        }
        if value.ends_with('.') {
            value.pop();
        }
        value
    }
}

fn non_empty_value(value: &str) -> Option<String> {
    let trimmed = value.trim();

    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn ingest_thread_name(camera_name: &str) -> String {
    let suffix = camera_name
        .chars()
        .filter(|character| character.is_ascii_alphanumeric())
        .collect::<String>();
    let suffix = if suffix.is_empty() {
        "unknown"
    } else {
        &suffix
    };
    format!("dvr:{}", take_ascii_prefix(suffix, 11))
}

fn take_ascii_prefix(value: &str, max_len: usize) -> &str {
    if value.len() <= max_len {
        return value;
    }

    let mut end = 0;

    for (index, character) in value.char_indices() {
        if index >= max_len {
            break;
        }
        end = index + character.len_utf8();
    }

    &value[..end]
}

fn add_elapsed_ns(counter: &AtomicU64, start: Instant) {
    counter.fetch_add(duration_to_ns(start.elapsed()), Ordering::Relaxed);
}

fn direct_output_write_cpu_profile_enabled(call_count: u64) -> bool {
    native_stage_cpu_profile_enabled(call_count)
}

fn direct_output_write_store_cpu_profile_enabled(enabled: bool) {
    DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.store(enabled, Ordering::Relaxed);
    DIRECT_OUTPUT_WRITE_CPU_PROFILE_RUNTIME_OVERRIDE.store(true, Ordering::Relaxed);
}

fn direct_archive_store_mux_guard_enabled(enabled: bool) {
    DIRECT_ARCHIVE_MUX_GUARD_ENABLED.store(enabled, Ordering::Relaxed);
}

fn direct_archive_mux_guard_enabled() -> bool {
    DIRECT_ARCHIVE_MUX_GUARD_ENABLED.load(Ordering::Relaxed)
}

fn direct_archive_writeback_pipeline_enabled() -> bool {
    DIRECT_ARCHIVE_WRITEBACK_PIPELINE_ENABLED.load(Ordering::Relaxed)
}

fn direct_archive_store_writeback_pipeline_enabled(value: bool) {
    DIRECT_ARCHIVE_WRITEBACK_PIPELINE_ENABLED.store(value, Ordering::Relaxed);
}

fn direct_archive_writeback_chunk_bytes() -> u64 {
    DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES.load(Ordering::Relaxed)
}

fn direct_archive_store_writeback_chunk_bytes(value: u64) {
    DIRECT_ARCHIVE_WRITEBACK_CHUNK_BYTES.store(value, Ordering::Relaxed);
}

fn direct_archive_store_segment_close_jitter_ms(value: u64) {
    DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS.store(
        value.min(DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS_MAX),
        Ordering::Relaxed,
    );
}

fn direct_archive_segment_close_jitter_window_ms() -> u64 {
    DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS.load(Ordering::Relaxed)
}

fn native_stage_cpu_profile_enabled(sample_count: u64) -> bool {
    if !DIRECT_OUTPUT_WRITE_CPU_PROFILE_RUNTIME_OVERRIDE.load(Ordering::Relaxed)
        && (sample_count == 1 || (sample_count > 1 && sample_count % 1024 == 0))
    {
        DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.store(
            env_truthy(DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENV),
            Ordering::Relaxed,
        );
    }

    DIRECT_OUTPUT_WRITE_CPU_PROFILE_ENABLED.load(Ordering::Relaxed)
}

fn native_io_gateway_config() -> NativeIoGatewayConfig {
    let call_count = NATIVE_IO_GATEWAY_CONFIG_CALLS
        .fetch_add(1, Ordering::Relaxed)
        .saturating_add(1);

    // Env is the startup/default source. Live runtime tuning applies through
    // nif_native_io_gateway_configure updates Rust atomics immediately.
    // Do not periodically re-read env here: BEAM System.put_env is not a
    // reliable synchronization boundary for this native hot path, and an env
    // reload can overwrite live tuning with stale startup values.
    if call_count == 1 {
        native_io_gateway_store_config(native_io_gateway_env_config());
        native_io_gateway_store_weights(
            env_usize(
                NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT_DEFAULT,
            ),
            env_usize(
                NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT_DEFAULT,
            ),
        );
        NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT.store(
            env_usize(
                NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT_ENV,
                NATIVE_IO_GATEWAY_INDEX_READ_WEIGHT_DEFAULT,
            )
            .max(1),
            Ordering::Relaxed,
        );
    }

    NativeIoGatewayConfig {
        global_max_active: NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE.load(Ordering::Relaxed),
        volume_max_active: NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE.load(Ordering::Relaxed),
        global_max_queued: NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED.load(Ordering::Relaxed),
        volume_max_queued: NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED.load(Ordering::Relaxed),
        global_max_queued_bytes: NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES.load(Ordering::Relaxed),
        volume_max_queued_bytes: NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES.load(Ordering::Relaxed),
        global_max_inflight_bytes: NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES
            .load(Ordering::Relaxed),
        volume_max_inflight_bytes: NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES
            .load(Ordering::Relaxed),
        archive_write_acquire_timeout_ms: NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS
            .load(Ordering::Relaxed),
    }
}

fn native_io_gateway_env_config() -> NativeIoGatewayConfig {
    NativeIoGatewayConfig {
        global_max_active: env_usize(
            NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_ENV,
            NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_DEFAULT,
        ),
        volume_max_active: env_usize(
            NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_ENV,
            NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_DEFAULT,
        ),
        global_max_queued: env_usize(
            NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_ENV,
            NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_DEFAULT,
        ),
        volume_max_queued: env_usize(
            NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_ENV,
            NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_DEFAULT,
        ),
        global_max_queued_bytes: env_usize(
            NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES_ENV,
            NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES_DEFAULT,
        ),
        volume_max_queued_bytes: env_usize(
            NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES_ENV,
            NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES_DEFAULT,
        ),
        global_max_inflight_bytes: env_usize(
            NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_ENV,
            NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_DEFAULT,
        ),
        volume_max_inflight_bytes: env_usize(
            NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_ENV,
            NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_DEFAULT,
        ),
        archive_write_acquire_timeout_ms: env_u64(
            NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS_ENV,
            NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS_DEFAULT,
        ),
    }
}

fn native_io_gateway_store_config(config: NativeIoGatewayConfig) {
    NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE.store(config.global_max_active, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE.store(config.volume_max_active, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED.store(config.global_max_queued, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED.store(config.volume_max_queued, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES
        .store(config.global_max_queued_bytes, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES
        .store(config.volume_max_queued_bytes, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES
        .store(config.global_max_inflight_bytes, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES
        .store(config.volume_max_inflight_bytes, Ordering::Relaxed);
    NATIVE_IO_GATEWAY_ARCHIVE_WRITE_ACQUIRE_TIMEOUT_MS
        .store(config.archive_write_acquire_timeout_ms, Ordering::Relaxed);
}

fn native_io_gateway_store_weights(
    archive_write_weight: usize,
    archive_commit_weight: usize,
    index_write_weight: usize,
    delete_file_weight: usize,
    delete_dir_weight: usize,
    repair_background_weight: usize,
    preview_jpeg_weight: usize,
) {
    NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT.store(archive_write_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT.store(archive_commit_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT.store(index_write_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT.store(delete_file_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT.store(delete_dir_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT
        .store(repair_background_weight.max(1), Ordering::Relaxed);
    NATIVE_IO_GATEWAY_PREVIEW_JPEG_WEIGHT.store(preview_jpeg_weight.max(1), Ordering::Relaxed);
}

fn u64_to_usize(value: u64) -> usize {
    value.min(usize::MAX as u64) as usize
}

fn env_usize(name: &str, default: usize) -> usize {
    std::env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<usize>().ok())
        .unwrap_or(default)
}

fn env_u64(name: &str, default: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<u64>().ok())
        .unwrap_or(default)
}

fn env_truthy(name: &str) -> bool {
    match std::env::var(name) {
        Ok(value) => matches!(
            value.trim().to_ascii_lowercase().as_str(),
            "1" | "true" | "yes" | "on" | "enabled"
        ),
        Err(_) => false,
    }
}

fn env_truthy_default(name: &str, default: bool) -> bool {
    match std::env::var(name) {
        Ok(value) => matches!(
            value.trim().to_ascii_lowercase().as_str(),
            "1" | "true" | "yes" | "on" | "enabled"
        ),
        Err(_) => default,
    }
}

#[cfg(any(target_os = "linux", target_os = "android"))]
fn thread_cpu_time_ns() -> Option<u64> {
    let mut ts = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };

    let rc = unsafe { libc::clock_gettime(libc::CLOCK_THREAD_CPUTIME_ID, &mut ts) };

    if rc == 0 {
        Some(
            (ts.tv_sec as u64)
                .saturating_mul(1_000_000_000)
                .saturating_add(ts.tv_nsec as u64),
        )
    } else {
        None
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn thread_cpu_time_ns() -> Option<u64> {
    None
}

struct CpuElapsedCounter<'a> {
    counter: &'a AtomicU64,
    start: Option<u64>,
}

impl Drop for CpuElapsedCounter<'_> {
    fn drop(&mut self) {
        add_native_stage_cpu_ns(self.counter, self.start);
    }
}

fn native_stage_cpu_counter<'a>(
    counter: &'a AtomicU64,
    stats: &IngestStats,
) -> CpuElapsedCounter<'a> {
    CpuElapsedCounter {
        counter,
        start: native_stage_cpu_start(stats),
    }
}

fn native_stage_cpu_start(stats: &IngestStats) -> Option<u64> {
    if native_stage_cpu_profile_enabled(stats.packets_total.load(Ordering::Relaxed)) {
        thread_cpu_time_ns()
    } else {
        None
    }
}

fn add_native_stage_cpu_ns(counter: &AtomicU64, start: Option<u64>) {
    if let (Some(start), Some(finish)) = (start, thread_cpu_time_ns()) {
        counter.fetch_add(finish.saturating_sub(start), Ordering::Relaxed);
    }
}

struct ElapsedCounter<'a> {
    counter: &'a AtomicU64,
    start: Instant,
}

impl Drop for ElapsedCounter<'_> {
    fn drop(&mut self) {
        add_elapsed_ns(self.counter, self.start);
    }
}

fn elapsed_counter(counter: &AtomicU64) -> ElapsedCounter<'_> {
    ElapsedCounter {
        counter,
        start: Instant::now(),
    }
}

fn update_atomic_max(counter: &AtomicU64, value: u64) {
    let mut current = counter.load(Ordering::Relaxed);

    while value > current {
        match counter.compare_exchange_weak(current, value, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(next) => current = next,
        }
    }
}

fn duration_to_ns(duration: Duration) -> u64 {
    duration.as_nanos().min(u128::from(u64::MAX)) as u64
}

fn unix_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(u128::from(u64::MAX)) as u64)
        .unwrap_or(0)
}

#[cfg(target_os = "linux")]
fn native_thread_id() -> i64 {
    unsafe { libc::syscall(libc::SYS_gettid) as i64 }
}

#[cfg(not(target_os = "linux"))]
fn native_thread_id() -> i64 {
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    static NATIVE_IO_GATEWAY_TEST_LOCK: Lazy<Mutex<()>> = Lazy::new(|| Mutex::new(()));

    fn test_ffmpeg_log_limiter(
        burst: usize,
        window_ms: u64,
        global_per_second: usize,
    ) -> FfmpegLogLimiter {
        FfmpegLogLimiter {
            window_ms,
            burst,
            global_per_second,
            max_entries: 1024,
            entries: HashMap::new(),
            global_started_at: Instant::now(),
            global_emitted: 0,
            global_suppressed: 0,
            calls_since_prune: 0,
        }
    }

    #[test]
    fn ffmpeg_log_signature_groups_noisy_h264_messages() {
        assert_eq!(
            ffmpeg_log_signature(b"[h264 @ 0x70de48441200] decode_slice_header error\n"),
            "decode_slice_header error"
        );
        assert_eq!(
            ffmpeg_log_signature(b"[h264 @ 0x70de48441200] non-existing PPS 9 referenced\n"),
            "non-existing PPS"
        );
        assert_eq!(
            ffmpeg_log_signature(b"[h264 @ 0x70de48441200] no frame!\n"),
            "no frame"
        );
        assert_eq!(
            ffmpeg_log_signature(b"[rtsp @ 0x70dedc250500] Error parsing AU headers\n"),
            "Error parsing AU headers"
        );
    }

    #[test]
    fn ffmpeg_log_signature_normalizes_variable_numbers() {
        assert_eq!(
            ffmpeg_log_signature(b"[h264 @ 0xabc] mmco: unref short failure 123 at 45\n"),
            "mmco: unref short failure # at #"
        );
    }

    #[test]
    fn ffmpeg_log_limiter_suppresses_repeated_signature_until_window_rollover() {
        let mut limiter = test_ffmpeg_log_limiter(2, 60_000, 0);

        assert!(
            limiter
                .observe(Some("cam1"), "decode_slice_header error")
                .emit_current
        );
        assert!(
            limiter
                .observe(Some("cam1"), "decode_slice_header error")
                .emit_current
        );

        let third = limiter.observe(Some("cam1"), "decode_slice_header error");
        assert!(!third.emit_current);
        assert!(third.summaries.is_empty());

        for window in limiter.entries.values_mut() {
            window.started_at = Instant::now() - Duration::from_millis(61_000);
        }

        let after_rollover = limiter.observe(Some("cam1"), "decode_slice_header error");
        assert!(after_rollover.emit_current);
        assert_eq!(after_rollover.summaries.len(), 1);
        assert!(String::from_utf8_lossy(&after_rollover.summaries[0])
            .contains("ffmpeg log suppressed signature=\"decode_slice_header error\" count=1"));
    }

    #[test]
    fn ffmpeg_log_limiter_applies_global_safety_cap() {
        let mut limiter = test_ffmpeg_log_limiter(10, 60_000, 2);

        assert!(limiter.observe(Some("cam1"), "one").emit_current);
        assert!(limiter.observe(Some("cam1"), "two").emit_current);
        assert!(!limiter.observe(Some("cam1"), "three").emit_current);

        limiter.global_started_at = Instant::now() - Duration::from_millis(1_100);
        let after_rollover = limiter.observe(Some("cam1"), "four");

        assert!(after_rollover.emit_current);
        assert_eq!(after_rollover.summaries.len(), 1);
        assert!(String::from_utf8_lossy(&after_rollover.summaries[0])
            .contains("ffmpeg global log suppressed count=1"));
    }

    fn cidx_test_update(
        hour_key: &str,
        generation: u64,
        segment_count: u32,
        bytes: u64,
    ) -> CidxNativeUpdate {
        let epoch_hour = cidx_epoch_hour_for_key(hour_key).unwrap();
        let from_unix_ms = epoch_hour * 3_600 * 1_000;
        let to_unix_ms = from_unix_ms + 8_000;

        (
            hour_key.to_string(),
            (
                generation,
                from_unix_ms,
                to_unix_ms,
                to_unix_ms,
                segment_count,
                bytes,
                false,
                vec![(epoch_hour as f64 * 3_600.0, 8.0)],
            ),
        )
    }

    #[test]
    fn cidx_compact_table_preserves_dense_header_bytes() {
        let update = cidx_test_update("2026/05/09/12", 1, 10, 1_000);
        let epoch_hour = cidx_epoch_hour_for_key(&update.0).unwrap();
        let block = cidx_block_from_update(epoch_hour, &update);
        let encoded_block = cidx_encode_block(&block);
        let present_entry =
            cidx_table_entry_from_block(CIDX_STATE_PRESENT, 0, &block, &encoded_block);
        let deleted_entry = cidx_deleted_table_entry(epoch_hour - 1, 2);
        let mut non_canonical_empty = cidx_empty_table_entry(1);
        non_canonical_empty.block_index = 99;
        non_canonical_empty.hour_generation = 7;

        let dense_table = vec![
            present_entry.clone(),
            non_canonical_empty.clone(),
            deleted_entry.clone(),
            cidx_empty_table_entry(3),
        ];
        let compact_table = CidxTable::from_dense(dense_table);

        assert_eq!(compact_table.entries.len(), 3);
        assert_eq!(compact_table.get(0).unwrap().epoch_hour, epoch_hour);
        assert_eq!(compact_table.get(1).unwrap().block_index, 99);
        assert_eq!(compact_table.get(1).unwrap().hour_generation, 7);
        assert_eq!(compact_table.get(2).unwrap().state, CIDX_STATE_DELETED);
        assert!(compact_table.get(3).is_none());

        let table_bytes = cidx_encode_table(&compact_table, 4);
        let decoded_table = cidx_decode_table(&table_bytes).unwrap();

        assert_eq!(decoded_table.entries.len(), 3);
        assert_eq!(decoded_table.get(1).unwrap().block_index, 99);
        assert_eq!(cidx_encode_table(&decoded_table, 4), table_bytes);

        let header = CidxHeader {
            slot: 0,
            generation: 1,
            capacity: 4,
            retention_hours: 1,
            created_at_unix: unix_now_seconds(),
            updated_at_unix: unix_now_seconds(),
            flags: 0,
            table: compact_table,
        };
        let summary = cidx_summary_from_table(&header.table);
        let encoded_header = cidx_encode_header(&header, &summary);
        let mut header_slot = vec![0_u8; CIDX_HEADER_SIZE];
        header_slot[..encoded_header.len()].copy_from_slice(&encoded_header);

        let decoded_header = cidx_decode_header_slot(&header_slot).unwrap();
        let decoded_summary = cidx_summary_from_table(&decoded_header.table);
        let reencoded_header = cidx_encode_header(&decoded_header, &decoded_summary);

        assert_eq!(decoded_header.capacity, 4);
        assert_eq!(decoded_header.table.entries.len(), 3);
        assert_eq!(decoded_header.table.get(1).unwrap().block_index, 99);
        assert_eq!(reencoded_header, encoded_header);
    }

    #[test]
    fn disk_live_buffer_preview_cleanup_only_accepts_live_buffer_roots() {
        assert!(is_live_buffer_volume_root("/var/dvr/live-buffer"));
        assert!(is_live_buffer_volume_root("/srv/sesame/live-buffer"));
        assert!(!is_live_buffer_volume_root("/var/dvr/segments"));
        assert!(!is_live_buffer_volume_root("/var/dvr/live-buffer-old"));
        assert!(!is_live_buffer_volume_root(""));
    }

    #[test]
    fn disk_live_buffer_preview_cleanup_only_accepts_camera_preview_paths() {
        let root = "/var/dvr/live-buffer";

        assert!(live_buffer_preview_path_under_camera_root(
            "/var/dvr/live-buffer/segments/cam1/2026/06/30/07/.previews/123_preview.mp4",
            root,
            "cam1"
        ));
        assert!(live_buffer_preview_path_under_camera_root(
            "/var/dvr/live-buffer/segments/cam1/2026/06/30/07/.previews/123_preview.jpg",
            root,
            "cam1"
        ));

        assert!(!live_buffer_preview_path_under_camera_root(
            "/var/dvr/live-buffer/segments/cam2/2026/06/30/07/.previews/123_preview.mp4",
            root,
            "cam1"
        ));
        assert!(!live_buffer_preview_path_under_camera_root(
            "/var/dvr/live-buffer/segments/cam1/2026/06/30/07/.previews/123.fmp4",
            root,
            "cam1"
        ));
        assert!(!live_buffer_preview_path_under_camera_root(
            "/var/dvr/archive/segments/cam1/2026/06/30/07/.previews/123_preview.mp4",
            root,
            "cam1"
        ));
        assert!(!live_buffer_preview_path_under_camera_root(
            "/var/dvr/live-buffer/segments/cam1/2026/06/30/07/123_preview.mp4",
            root,
            "cam1"
        ));
        assert!(!live_buffer_preview_path_under_camera_root(
            "../live-buffer/segments/cam1/2026/06/30/07/.previews/123_preview.mp4",
            root,
            "cam1"
        ));
    }

    #[test]
    fn cidx_patch_grows_capacity_when_no_reusable_slot_remains() {
        let temp_dir = std::env::temp_dir().join(format!(
            "sesame_cidx_grow_{}_{}",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::create_dir_all(&temp_dir).unwrap();
        let path = temp_dir.join("index.cidx");
        let path_string = path.to_string_lossy().into_owned();

        let first_update = cidx_test_update("2026/05/09/12", 1, 10, 1_000);
        let first_epoch_hour = cidx_epoch_hour_for_key(&first_update.0).unwrap();
        let first_block = cidx_block_from_update(first_epoch_hour, &first_update);
        let first_encoded_block = cidx_encode_block(&first_block);
        let first_table_entry =
            cidx_table_entry_from_block(CIDX_STATE_PRESENT, 0, &first_block, &first_encoded_block);

        let initial_header = CidxHeader {
            slot: 0,
            generation: 1,
            capacity: 1,
            retention_hours: 1,
            created_at_unix: unix_now_seconds(),
            updated_at_unix: unix_now_seconds(),
            flags: 0,
            table: CidxTable::from_dense(vec![first_table_entry]),
        };
        let initial_summary = cidx_summary_from_table(&initial_header.table);
        let initial_header_payload = cidx_encode_header(&initial_header, &initial_summary);
        let mut file_payload = vec![0_u8; CIDX_BLOCKS_OFFSET + CIDX_BLOCK_SIZE];
        file_payload[CIDX_HEADER_A_OFFSET..CIDX_HEADER_A_OFFSET + initial_header_payload.len()]
            .copy_from_slice(&initial_header_payload);
        file_payload[CIDX_BLOCKS_OFFSET..CIDX_BLOCKS_OFFSET + first_encoded_block.len()]
            .copy_from_slice(&first_encoded_block);
        fs::write(&path, file_payload).unwrap();

        let second_update = cidx_test_update("2026/05/09/13", 2, 11, 1_100);
        let result = cidx_patch_one_owned(CidxNativeRequest {
            path: path_string.clone(),
            _volume_id: "Archive".to_string(),
            _camera: "cam1".to_string(),
            _writer_id: "writer-a".to_string(),
            deleted_hour_keys: Vec::new(),
            updates: vec![second_update],
            disk_header: None,
        })
        .unwrap();

        assert_eq!(result.added_hours, 1);
        assert_eq!(result.updated_hours, 0);
        assert_eq!(result.hour_count, 2);
        assert_eq!(result.segment_count, 21);
        assert_eq!(result.patched_blocks, 1);
        assert_eq!(
            fs::metadata(&path).unwrap().len(),
            (CIDX_BLOCKS_OFFSET + 2 * CIDX_BLOCK_SIZE) as u64
        );

        let grown_header = cidx_read_header(&path_string).unwrap();
        assert_eq!(grown_header.capacity, 2);
        assert_eq!(
            grown_header
                .table
                .iter_entries()
                .filter(|entry| entry.state == CIDX_STATE_PRESENT)
                .count(),
            2
        );

        let body = fs::read(&path).unwrap();
        let header_a = cidx_decode_header_slot(
            &body[CIDX_HEADER_A_OFFSET..CIDX_HEADER_A_OFFSET + CIDX_HEADER_SIZE],
        )
        .unwrap();
        let header_b = cidx_decode_header_slot(
            &body[CIDX_HEADER_B_OFFSET..CIDX_HEADER_B_OFFSET + CIDX_HEADER_SIZE],
        )
        .unwrap();
        assert_eq!(header_a.generation, 1);
        assert_eq!(header_a.capacity, 2);
        assert_eq!(header_b.generation, 2);
        assert_eq!(header_b.capacity, 2);

        let _ = fs::remove_dir_all(temp_dir);
    }

    fn native_io_gateway_test_config() -> NativeIoGatewayConfig {
        NativeIoGatewayConfig {
            global_max_active: 4,
            volume_max_active: 2,
            global_max_queued: 0,
            volume_max_queued: 0,
            global_max_queued_bytes: 0,
            volume_max_queued_bytes: 0,
            global_max_inflight_bytes: 1024 * 1024,
            volume_max_inflight_bytes: 512 * 1024,
            archive_write_acquire_timeout_ms: 0,
        }
    }

    #[test]
    fn native_io_gateway_weights_archive_writes_over_metadata_waiters() {
        let config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        state.global_active = 1;
        native_io_gateway_class_stats_mut(
            &mut state.class_stats,
            NativeIoGatewayClass::ArchiveCommit,
        )
        .active = 1;
        {
            let volume = state.volumes.entry("volume-a".to_string()).or_default();
            volume.active = 1;
            native_io_gateway_class_stats_mut(
                &mut volume.class_stats,
                NativeIoGatewayClass::ArchiveCommit,
            )
            .active = 1;
        }

        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            config
        ));

        assert!(!native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            config
        ));
    }

    #[test]
    fn native_io_gateway_archive_commit_yields_to_waiting_archive_writes_after_soft_cap() {
        let config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        state.global_active = 1;
        native_io_gateway_class_stats_mut(
            &mut state.class_stats,
            NativeIoGatewayClass::ArchiveCommit,
        )
        .active = 1;
        {
            let volume = state.volumes.entry("volume-a".to_string()).or_default();
            volume.active = 1;
            native_io_gateway_class_stats_mut(
                &mut volume.class_stats,
                NativeIoGatewayClass::ArchiveCommit,
            )
            .active = 1;
        }

        let reasons = native_io_gateway_block_reasons(
            &state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            config,
        );

        assert!(reasons.archive_write_priority);
        assert!(!native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            config
        ));

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            reasons,
        );
        assert_eq!(
            state
                .class_stats
                .get(&NativeIoGatewayClass::ArchiveCommit)
                .map(|stats| stats.blocked_by_archive_write_priority)
                .unwrap_or_default(),
            1
        );
    }

    #[test]
    fn native_io_gateway_archive_commit_is_not_soft_capped_without_write_waiters() {
        let mut config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();
        config.global_max_active = 0;
        config.volume_max_active = 0;

        state.global_active = 32;
        native_io_gateway_class_stats_mut(
            &mut state.class_stats,
            NativeIoGatewayClass::ArchiveCommit,
        )
        .active = 32;
        {
            let volume = state.volumes.entry("volume-a".to_string()).or_default();
            volume.active = 32;
            native_io_gateway_class_stats_mut(
                &mut volume.class_stats,
                NativeIoGatewayClass::ArchiveCommit,
            )
            .active = 32;
        }

        let reasons = native_io_gateway_block_reasons(
            &state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            config,
        );

        assert!(!reasons.archive_write_priority);
        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            config
        ));
    }

    #[test]
    fn archive_commit_not_blocked_by_queued_index_writes() {
        // Fix for the close-starvation inversion: a queued IndexWrite (now that
        // materializer IO is gated) must NOT block ArchiveCommit via the weighted
        // fair-share — commits yield only to ArchiveWrite (segment payload).
        let mut stats: HashMap<NativeIoGatewayClass, NativeIoGatewayClassState> = HashMap::new();
        native_io_gateway_class_stats_mut(&mut stats, NativeIoGatewayClass::IndexWrite).queued = 4;
        native_io_gateway_class_stats_mut(&mut stats, NativeIoGatewayClass::ArchiveCommit).active =
            8;

        assert!(!native_io_gateway_weighted_priority_blocked_for(
            &stats,
            NativeIoGatewayClass::ArchiveCommit,
            9,
            16,
        ));

        // Sanity: the same shape still blocks a non-commit class that is over its share
        // while IndexWrite is under-served.
        native_io_gateway_class_stats_mut(&mut stats, NativeIoGatewayClass::DeleteFile).active = 8;
        assert!(native_io_gateway_weighted_priority_blocked_for(
            &stats,
            NativeIoGatewayClass::DeleteFile,
            17,
            16,
        ));
    }

    #[test]
    fn native_io_gateway_weighted_priority_does_not_starve_index_writes() {
        let config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::IndexWrite,
            "volume-a",
            4096,
            config
        ));

        state.global_active = 1;
        native_io_gateway_class_stats_mut(
            &mut state.class_stats,
            NativeIoGatewayClass::IndexWrite,
        )
        .active = 1;
        {
            let volume = state.volumes.entry("volume-a".to_string()).or_default();
            volume.active = 1;
            native_io_gateway_class_stats_mut(
                &mut volume.class_stats,
                NativeIoGatewayClass::IndexWrite,
            )
            .active = 1;
        }

        assert!(!native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::IndexWrite,
            "volume-a",
            4096,
            config
        ));
        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            config
        ));
    }

    #[test]
    fn native_io_gateway_commit_waiters_do_not_block_archive_writes() {
        let config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveCommit,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            config
        ));
    }

    #[test]
    fn native_io_gateway_archive_commit_uses_bounded_metadata_budget() {
        let commit_bytes = native_io_gateway_archive_commit_bytes();

        assert_eq!(commit_bytes, 64 * 1024);
        assert!(commit_bytes < NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES_DEFAULT);
        assert!(commit_bytes < NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES_DEFAULT);
    }

    #[test]
    fn direct_archive_live_buffer_skips_archive_commit_gateway() {
        assert!(direct_archive_close_uses_archive_commit_gateway(
            IngestOutputMode::ArchiveFmp4Direct
        ));
        assert!(!direct_archive_close_uses_archive_commit_gateway(
            IngestOutputMode::ArchiveFmp4LiveBuffer
        ));
    }

    #[test]
    fn native_io_gateway_queue_limits_are_opt_in_backpressure() {
        let mut config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        config.global_max_queued = 2;
        config.volume_max_queued = 1;

        assert!(native_io_gateway_queue_fits(
            &state, "volume-a", 4096, config
        ));

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        assert!(!native_io_gateway_queue_fits(
            &state, "volume-a", 4096, config
        ));
        assert!(native_io_gateway_queue_fits(
            &state, "volume-b", 4096, config
        ));

        config.global_max_queued = 0;
        assert!(!native_io_gateway_queue_fits(
            &state, "volume-a", 4096, config
        ));

        config.volume_max_queued = 0;
        assert!(native_io_gateway_queue_fits(
            &state, "volume-a", 4096, config
        ));

        config.global_max_queued_bytes = 8191;
        assert!(!native_io_gateway_queue_fits(
            &state, "volume-b", 4096, config
        ));

        config.global_max_queued_bytes = 8192;
        config.volume_max_queued_bytes = 4095;
        assert!(!native_io_gateway_queue_fits(
            &state, "volume-b", 4096, config
        ));

        config.volume_max_queued_bytes = 4096;
        assert!(native_io_gateway_queue_fits(
            &state, "volume-b", 4096, config
        ));
    }

    #[test]
    fn native_io_gateway_live_config_wakes_and_reloads_waiters() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let gateway = Arc::new(NativeIoGateway::new());
        let mut config = native_io_gateway_test_config();
        config.global_max_active = 1;
        config.volume_max_active = 1;
        config.global_max_queued = 8;
        config.volume_max_queued = 8;
        native_io_gateway_store_config(config);
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(1, Ordering::Relaxed);

        let first = gateway.acquire(
            NativeIoGatewayClass::ArchiveWrite,
            "volume-live-config",
            1,
            ptr::null(),
        );
        let acquired = Arc::new(AtomicBool::new(false));
        let waiter_acquired = Arc::clone(&acquired);
        let waiter_gateway = Arc::clone(&gateway);
        let waiter = thread::spawn(move || {
            let _permit = waiter_gateway.acquire(
                NativeIoGatewayClass::ArchiveCommit,
                "volume-live-config",
                1,
                ptr::null(),
            );
            waiter_acquired.store(true, Ordering::SeqCst);
        });

        for _ in 0..100 {
            let queued = gateway
                .state
                .lock()
                .map(|state| state.global_queued)
                .unwrap_or_default();
            if queued > 0 {
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }
        assert_eq!(gateway.state.lock().unwrap().global_queued, 1);

        config.global_max_active = 2;
        config.volume_max_active = 2;
        native_io_gateway_store_config(config);
        gateway.notify_config_changed();

        for _ in 0..100 {
            if acquired.load(Ordering::SeqCst) {
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }

        assert!(acquired.load(Ordering::SeqCst));
        drop(first);
        waiter.join().unwrap();
        native_io_gateway_store_config(native_io_gateway_env_config());
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(0, Ordering::Relaxed);
    }

    #[test]
    fn native_io_gateway_try_acquire_does_not_block_or_queue_when_busy() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let gateway = NativeIoGateway::new();
        let mut config = native_io_gateway_test_config();
        config.global_max_active = 1;
        config.volume_max_active = 1;
        config.global_max_queued = 8;
        config.volume_max_queued = 8;
        native_io_gateway_store_config(config);
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(1, Ordering::Relaxed);

        let first = gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "volume-try-acquire",
                1,
                ptr::null(),
            )
            .expect("first permit");

        assert!(gateway
            .try_acquire(
                NativeIoGatewayClass::DeleteFile,
                "volume-try-acquire",
                1,
                ptr::null(),
            )
            .is_none());

        {
            let state = gateway.state.lock().unwrap();
            assert_eq!(state.global_queued, 0);
            assert_eq!(
                state
                    .volumes
                    .get("volume-try-acquire")
                    .map(|volume| volume.queued)
                    .unwrap_or_default(),
                0
            );
        }

        drop(first);

        assert!(gateway
            .try_acquire(
                NativeIoGatewayClass::DeleteFile,
                "volume-try-acquire",
                1,
                ptr::null(),
            )
            .is_some());

        native_io_gateway_store_config(native_io_gateway_env_config());
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(0, Ordering::Relaxed);
    }

    #[test]
    fn native_io_gateway_bucket_resolution_uses_registered_device() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let temp_root = std::env::temp_dir();
        let temp_root = temp_root.to_string_lossy();

        assert!(native_io_gateway_register_volume_device(
            "stdev-resolve-a",
            &temp_root
        ));
        assert!(native_io_gateway_register_volume_device(
            "stdev-resolve-b",
            &temp_root
        ));

        let bucket_a = native_io_gateway_bucket_for_volume_id("stdev-resolve-a");
        let bucket_b = native_io_gateway_bucket_for_volume_id("stdev-resolve-b");
        assert!(bucket_a.starts_with("dev:"));
        assert_eq!(bucket_a, bucket_b);

        assert_eq!(
            native_io_gateway_bucket_for_volume_id("stdev-resolve-unregistered"),
            "stdev-resolve-unregistered"
        );
        assert_eq!(native_io_gateway_bucket_for_volume_id(""), "_unknown");
    }

    #[test]
    fn native_io_gateway_register_volume_device_drops_unresolvable_root() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let temp_root = std::env::temp_dir();
        let temp_root = temp_root.to_string_lossy();

        assert!(native_io_gateway_register_volume_device(
            "stdev-lost-mount",
            &temp_root
        ));
        assert!(native_io_gateway_bucket_for_volume_id("stdev-lost-mount").starts_with("dev:"));

        assert!(!native_io_gateway_register_volume_device(
            "stdev-lost-mount",
            "/nonexistent/sesame-dvr-stdev-test"
        ));
        assert_eq!(
            native_io_gateway_bucket_for_volume_id("stdev-lost-mount"),
            "stdev-lost-mount"
        );
    }

    #[test]
    fn native_io_gateway_volumes_on_same_device_share_ledger_bucket() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let gateway = NativeIoGateway::new();
        let mut config = native_io_gateway_test_config();
        config.global_max_active = 8;
        config.volume_max_active = 1;
        config.global_max_queued = 8;
        config.volume_max_queued = 8;
        native_io_gateway_store_config(config);
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(1, Ordering::Relaxed);

        native_io_gateway_register_volume_device_key_for_test(
            "stdev-shared-a",
            "dev:test-shared-ledger",
        );
        native_io_gateway_register_volume_device_key_for_test(
            "stdev-shared-b",
            "dev:test-shared-ledger",
        );

        let first = gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-shared-a",
                1,
                ptr::null(),
            )
            .expect("first permit under shared device bucket");

        // Different volume id, same physical device: the per-volume cap must
        // apply to the shared bucket, not to each configured id separately.
        assert!(gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-shared-b",
                1,
                ptr::null(),
            )
            .is_none());

        {
            let state = gateway.state.lock().unwrap();
            assert_eq!(
                state
                    .volumes
                    .get("dev:test-shared-ledger")
                    .map(|volume| volume.active),
                Some(1)
            );
            assert!(!state.volumes.contains_key("stdev-shared-a"));
            assert!(!state.volumes.contains_key("stdev-shared-b"));
        }

        drop(first);

        assert!(gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-shared-b",
                1,
                ptr::null(),
            )
            .is_some());

        native_io_gateway_store_config(native_io_gateway_env_config());
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(0, Ordering::Relaxed);
    }

    #[test]
    fn native_io_gateway_volume_display_names_merge_registered_ids() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        native_io_gateway_register_volume_device_key_for_test(
            "stdev-display-b",
            "dev:test-display",
        );
        native_io_gateway_register_volume_device_key_for_test(
            "stdev-display-a",
            "dev:test-display",
        );

        let display_names = native_io_gateway_volume_display_names();
        assert_eq!(
            display_names.get("dev:test-display").map(String::as_str),
            Some("stdev-display-a+stdev-display-b")
        );
    }

    #[test]
    fn native_io_gateway_prunes_stale_idle_buckets_after_registration() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let gateway = NativeIoGateway::new();
        let mut config = native_io_gateway_test_config();
        config.global_max_active = 8;
        config.volume_max_active = 4;
        native_io_gateway_store_config(config);
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(1, Ordering::Relaxed);

        // Boot-window shape: traffic lands in the string bucket before the
        // volume id is registered onto a device.
        let permit = gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-prune-shadowed",
                1,
                ptr::null(),
            )
            .expect("string-bucket permit");
        drop(permit);
        assert!(gateway
            .state
            .lock()
            .unwrap()
            .volumes
            .contains_key("stdev-prune-shadowed"));

        native_io_gateway_register_volume_device_key_for_test(
            "stdev-prune-shadowed",
            "dev:test-prune-current",
        );

        // Remount shape: the volume id used to resolve to another device.
        native_io_gateway_register_volume_device_key_for_test(
            "stdev-prune-remounted",
            "dev:test-prune-old",
        );
        let permit = gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-prune-remounted",
                1,
                ptr::null(),
            )
            .expect("old-device permit");
        drop(permit);
        native_io_gateway_register_volume_device_key_for_test(
            "stdev-prune-remounted",
            "dev:test-prune-new",
        );

        // A busy bucket must survive even when its key is shadowed.
        let held = gateway
            .try_acquire(
                NativeIoGatewayClass::IndexWrite,
                "stdev-prune-remounted",
                1,
                ptr::null(),
            )
            .expect("live-device permit");

        native_io_gateway_prune_stale_idle_buckets(&gateway);

        {
            let state = gateway.state.lock().unwrap();
            assert!(!state.volumes.contains_key("stdev-prune-shadowed"));
            assert!(!state.volumes.contains_key("dev:test-prune-old"));
            assert!(state.volumes.contains_key("dev:test-prune-new"));
        }

        drop(held);
        native_io_gateway_prune_stale_idle_buckets(&gateway);
        assert!(gateway
            .state
            .lock()
            .unwrap()
            .volumes
            .contains_key("dev:test-prune-new"));

        native_io_gateway_store_config(native_io_gateway_env_config());
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(0, Ordering::Relaxed);
    }

    #[test]
    fn raw_file_io_two_tier_queues_prefer_latency_and_cap_bulk() {
        let mut queues: RawFileIoTwoTierQueues<u32> = RawFileIoTwoTierQueues::new();
        queues.bulk.push_back(10);
        queues.bulk.push_back(11);
        queues.latency.push_back(1);
        queues.latency.push_back(2);

        // Latency drains first even though bulk was enqueued earlier.
        assert_eq!(queues.pop_next(|| 1), Some((1, false)));
        assert_eq!(queues.pop_next(|| 1), Some((2, false)));

        // Bulk respects the in-flight cap.
        assert_eq!(queues.pop_next(|| 1), Some((10, true)));
        assert_eq!(queues.pop_next(|| 1), None);
        queues.release_bulk();
        assert_eq!(queues.pop_next(|| 1), Some((11, true)));
        assert_eq!(queues.pop_next(|| 1), None);
        queues.release_bulk();
        assert_eq!(queues.pop_next(|| 1), None);

        // A zero cap still admits one bulk job: deletes must not starve.
        queues.bulk.push_back(12);
        assert_eq!(queues.pop_next(|| 0), Some((12, true)));
    }

    #[test]
    fn raw_file_io_bulk_worker_cap_follows_registered_devices() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        if RAW_FILE_IO_BULK_WORKERS_OVERRIDE.is_some() {
            // Explicit env override in this environment: the formula is
            // bypassed by design, nothing to assert.
            return;
        }

        // The registry is shared across tests: register a known set of
        // devices and assert against the count observed right afterwards.
        native_io_gateway_register_volume_device_key_for_test(
            "bulk-cap-a",
            "dev:test-bulk-cap-1",
        );
        native_io_gateway_register_volume_device_key_for_test(
            "bulk-cap-b",
            "dev:test-bulk-cap-2",
        );
        let devices = native_io_gateway_registered_device_count();
        assert!(devices >= 2);

        let cap = raw_file_io_bulk_worker_cap(16);
        assert_eq!(cap, devices.min(8));
        // A tiny pool still reserves a latency worker.
        assert_eq!(raw_file_io_bulk_worker_cap(2), 1);
    }

    #[test]
    fn native_io_gateway_bounded_acquire_times_out_and_counts_when_saturated() {
        let _guard = NATIVE_IO_GATEWAY_TEST_LOCK.lock().unwrap();
        let gateway = NativeIoGateway::new();
        let mut config = native_io_gateway_test_config();
        config.global_max_active = 1;
        config.volume_max_active = 1;
        config.global_max_queued = 8;
        config.volume_max_queued = 8;
        native_io_gateway_store_config(config);
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(1, Ordering::Relaxed);

        // Free capacity: bounded acquire grants immediately.
        let first = native_io_gateway_bounded_acquire_with(
            &gateway,
            NativeIoGatewayClass::IndexWrite,
            "stdev-bounded",
            1,
            ptr::null(),
            50,
        )
        .expect("bounded acquire with free capacity");

        // Saturated: bounded acquire returns None after ~timeout and counts it.
        let timeouts_before = NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUTS.load(Ordering::Relaxed);
        let started = Instant::now();
        let second = native_io_gateway_bounded_acquire_with(
            &gateway,
            NativeIoGatewayClass::IndexWrite,
            "stdev-bounded",
            1,
            ptr::null(),
            50,
        );
        assert!(second.is_none());
        assert!(started.elapsed() >= Duration::from_millis(45));
        assert_eq!(
            NATIVE_IO_GATEWAY_BOUNDED_ACQUIRE_TIMEOUTS.load(Ordering::Relaxed),
            timeouts_before + 1
        );

        // The timed-out waiter must not leave queue accounting behind.
        {
            let state = gateway.state.lock().unwrap();
            assert_eq!(state.global_queued, 0);
            assert_eq!(
                state
                    .volumes
                    .get("stdev-bounded")
                    .map(|volume| volume.queued)
                    .unwrap_or_default(),
                0
            );
        }

        drop(first);
        assert!(native_io_gateway_bounded_acquire_with(
            &gateway,
            NativeIoGatewayClass::IndexWrite,
            "stdev-bounded",
            1,
            ptr::null(),
            50,
        )
        .is_some());

        native_io_gateway_store_config(native_io_gateway_env_config());
        NATIVE_IO_GATEWAY_CONFIG_CALLS.store(0, Ordering::Relaxed);
    }

    #[test]
    fn live_buffer_payload_store_prunes_before_insert() {
        let mut store = LiveBufferPayloadStore::with_limits(10, 0);

        let first = store.put(vec![1; 6]).expect("first payload");
        let second = store.put(vec![2; 4]).expect("second payload");
        let third = store.put(vec![3; 7]).expect("third payload");

        assert!(store.get(&first.id).is_none());
        assert!(store.get(&second.id).is_none());
        assert_eq!(store.get(&third.id), Some(vec![3; 7]));

        let stats = store.stats();
        assert_eq!(stats.entries, 1);
        assert_eq!(stats.bytes, 7);
        assert_eq!(stats.puts, 3);
        assert_eq!(stats.evictions, 2);
        assert_eq!(stats.rejected_puts, 0);
    }

    #[test]
    fn live_buffer_payload_store_rejects_payload_larger_than_hard_limit() {
        let mut store = LiveBufferPayloadStore::with_limits(10, 0);

        assert!(store.put(vec![1; 11]).is_none());

        let stats = store.stats();
        assert_eq!(stats.entries, 0);
        assert_eq!(stats.bytes, 0);
        assert_eq!(stats.puts, 0);
        assert_eq!(stats.rejected_puts, 1);
        assert_eq!(stats.rejected_bytes, 11);
    }

    #[test]
    fn native_live_buffer_ring_releases_evicted_segment_payloads() {
        let camera = format!("native-live-buffer-ring-{}", unix_epoch_ms());
        let hour_key = "2026/06/29/14".to_string();
        let before = live_buffer_payload_store_stats();

        let first = test_memory_live_buffer_segment_commit(&camera, &hour_key, "1.m4s", 1_000);
        let first_ref = first.payload_ref.clone();
        native_live_buffer_segment_ring_insert(&first, 2);
        let second = test_memory_live_buffer_segment_commit(&camera, &hour_key, "2.m4s", 5_000);
        let second_ref = second.payload_ref.clone();
        native_live_buffer_segment_ring_insert(&second, 2);
        let third = test_memory_live_buffer_segment_commit(&camera, &hour_key, "3.m4s", 9_000);
        let third_ref = third.payload_ref.clone();
        native_live_buffer_segment_ring_insert(&third, 2);

        assert!(live_buffer_payload_store_get(&first_ref).is_none());
        assert!(live_buffer_payload_store_get(&second_ref).is_some());
        assert!(live_buffer_payload_store_get(&third_ref).is_some());

        let after = live_buffer_payload_store_stats();
        assert!(after.releases >= before.releases.saturating_add(1));
    }

    fn test_memory_live_buffer_segment_commit(
        camera: &str,
        hour_key: &str,
        filename: &str,
        unix_ms: i64,
    ) -> SegmentCommitActualResult {
        let path = format!("/tmp/sesame-native-live-buffer/{camera}/{hour_key}/{filename}");

        segment_commit_to_actual(
            LIVE_BUFFER_MEMORY_VOLUME_ID.to_string(),
            camera.to_string(),
            hour_key.to_string(),
            "/tmp/sesame-native-live-buffer".to_string(),
            String::new(),
            String::new(),
            String::new(),
            path,
            unix_ms,
            4_000,
            0,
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
            NATIVE_ACTUAL_HEAD_TTL_MS,
            NATIVE_ACTUAL_CIDX_TTL_MS,
            0,
            -1,
            -1,
            0,
            Vec::new(),
            false,
            String::new(),
            0,
            0,
            Some(vec![42; 16]),
        )
        .expect("memory live-buffer segment commit")
    }

    #[test]
    fn native_io_gateway_delete_classes_are_lower_weight_than_archive_writes() {
        let config = native_io_gateway_test_config();
        let mut state = NativeIoGatewayState::default();

        assert!(matches!(
            NativeIoGatewayClass::from_name("delete_file"),
            Some(NativeIoGatewayClass::DeleteFile)
        ));
        assert!(matches!(
            NativeIoGatewayClass::from_name("delete_dir"),
            Some(NativeIoGatewayClass::DeleteDir)
        ));

        native_io_gateway_enqueue_waiter(
            &mut state,
            NativeIoGatewayClass::ArchiveWrite,
            "volume-a",
            4096,
            NativeIoGatewayBlockReasons::default(),
        );

        assert!(native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::DeleteFile,
            "volume-a",
            4096,
            config
        ));

        state.global_active = 1;
        native_io_gateway_class_stats_mut(
            &mut state.class_stats,
            NativeIoGatewayClass::DeleteFile,
        )
        .active = 1;
        {
            let volume = state.volumes.entry("volume-a".to_string()).or_default();
            volume.active = 1;
            native_io_gateway_class_stats_mut(
                &mut volume.class_stats,
                NativeIoGatewayClass::DeleteFile,
            )
            .active = 1;
        }

        assert!(!native_io_gateway_can_start(
            &state,
            NativeIoGatewayClass::DeleteFile,
            "volume-a",
            4096,
            config
        ));
    }

    #[test]
    fn ingest_output_modes_include_archive_canaries() {
        assert_eq!(
            IngestOutputMode::from_name("archive_fmp4_discard").map(IngestOutputMode::as_str),
            Some("archive_fmp4_discard")
        );
        assert_eq!(
            IngestOutputMode::from_name("archive_fmp4_temp_only").map(IngestOutputMode::as_str),
            Some("archive_fmp4_temp_only")
        );
        assert_eq!(
            IngestOutputMode::from_name("archive_fmp4_live_buffer").map(IngestOutputMode::as_str),
            Some("archive_fmp4_live_buffer")
        );
        assert!(IngestOutputMode::from_name("archive_fmp4_live_buffer")
            .unwrap()
            .direct_archive_like());
        assert!(IngestOutputMode::from_name("archive_fmp4_temp_only")
            .unwrap()
            .archive_temp_only());
    }

    #[test]
    fn sane_duration_replaces_invalid_and_oversized_values() {
        assert_eq!(sane_duration(-600, 3600), 3600);
        assert_eq!(sane_duration(0, 3600), 3600);
        assert_eq!(sane_duration(4_065_921_355, 3600), 3600);
        assert_eq!(sane_duration(7200, 3600), 7200);
    }

    #[test]
    fn direct_archive_fragment_mode_defaults_to_one_fragment_per_segment() {
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(None),
            DirectArchiveMp4FragmentMode::Segment
        );
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(Some("unknown")),
            DirectArchiveMp4FragmentMode::Segment
        );
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(Some("default")).movflags(),
            DIRECT_ARCHIVE_MP4_SEGMENT_MOVFLAGS
        );
    }

    #[test]
    fn direct_archive_fragment_mode_keeps_keyframe_fragments_as_explicit_opt_out() {
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(Some("frag_keyframe")).movflags(),
            DIRECT_ARCHIVE_MP4_KEYFRAME_MOVFLAGS
        );
    }

    #[test]
    fn direct_archive_fragment_mode_canary_uses_one_fragment_per_segment() {
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(Some("segment")),
            DirectArchiveMp4FragmentMode::Segment
        );
        assert_eq!(
            direct_archive_mp4_fragment_mode_from_value(Some("single_fragment")).movflags(),
            DIRECT_ARCHIVE_MP4_SEGMENT_MOVFLAGS
        );
    }

    #[test]
    fn direct_archive_video_timeline_repair_mode_controls_patch_pass() {
        let caps = [None, Some(90_000)];
        let no_caps = [None, None];

        assert_eq!(
            direct_archive_video_timeline_repair_mode_from_value(Some("always")),
            DirectArchiveVideoTimelineRepairMode::Always
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_from_value(Some("off")),
            DirectArchiveVideoTimelineRepairMode::Off
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_from_value(Some("unknown")),
            DirectArchiveVideoTimelineRepairMode::Auto
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_override_from_value(Some("default")),
            None
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_override_from_value(Some("global")),
            None
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_override_from_value(Some("always")),
            Some(DirectArchiveVideoTimelineRepairMode::Always)
        );
        assert_eq!(
            direct_archive_video_timeline_repair_mode_override_from_value(Some("off")),
            Some(DirectArchiveVideoTimelineRepairMode::Off)
        );
        direct_archive_store_video_timeline_repair_mode(DirectArchiveVideoTimelineRepairMode::Off);
        assert_eq!(
            direct_archive_effective_video_timeline_repair_mode(None),
            (DirectArchiveVideoTimelineRepairMode::Off, "global")
        );
        assert_eq!(
            direct_archive_effective_video_timeline_repair_mode(Some(
                DirectArchiveVideoTimelineRepairMode::Always
            )),
            (DirectArchiveVideoTimelineRepairMode::Always, "stream")
        );
        direct_archive_store_video_timeline_repair_mode(DirectArchiveVideoTimelineRepairMode::Auto);
        assert!(!direct_archive_video_timeline_repair_needed(
            DirectArchiveVideoTimelineRepairMode::Auto,
            &caps,
            false
        ));
        assert!(direct_archive_video_timeline_repair_needed(
            DirectArchiveVideoTimelineRepairMode::Auto,
            &caps,
            true
        ));
        assert!(direct_archive_video_timeline_repair_needed(
            DirectArchiveVideoTimelineRepairMode::Always,
            &caps,
            false
        ));
        assert!(!direct_archive_video_timeline_repair_needed(
            DirectArchiveVideoTimelineRepairMode::Off,
            &caps,
            true
        ));
        assert!(!direct_archive_video_timeline_repair_needed(
            DirectArchiveVideoTimelineRepairMode::Always,
            &no_caps,
            true
        ));
    }

    #[test]
    fn direct_archive_sane_duration_rejects_short_hls_freeze_gaps() {
        assert_eq!(
            sane_duration_with_max_multiplier(
                810_000,
                4_500,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER
            ),
            4_500
        );
        assert_eq!(
            sane_duration_with_max_multiplier(810_000, 4_500, SANE_DURATION_MAX_MULTIPLIER),
            810_000
        );
    }

    #[test]
    fn direct_archive_video_duration_cap_rejects_bad_frame_rate_fallbacks() {
        let max_duration = Some(duration_seconds_to_ticks(1, Rational(1, 90_000)));

        assert_eq!(
            sane_packet_duration_with_limits(
                25_432_000,
                25_432_000,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
                max_duration,
            ),
            90_000
        );
    }

    #[test]
    fn direct_archive_video_duration_rejects_dozen_frame_freezes() {
        assert_eq!(
            sane_packet_duration_with_limits(
                197_540,
                4_635,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
                None,
            ),
            4_635
        );
    }

    #[test]
    fn direct_archive_video_cap_uses_codec_when_medium_is_missing() {
        assert_eq!(
            direct_archive_stream_max_sample_duration_ticks(
                media::Type::Unknown,
                codec::Id::H264,
                Rational(1, 90_000),
            ),
            Some(90_000)
        );
        assert_eq!(
            direct_archive_stream_max_sample_duration_ticks(
                media::Type::Audio,
                codec::Id::AAC,
                Rational(1, 8_000),
            ),
            Some(1_024)
        );
    }

    #[test]
    fn direct_archive_aac_copy_duration_keeps_regular_frames() {
        let mut packet = Packet::empty();
        packet.set_duration(1_024);

        normalize_packet_duration_with_limits(
            &mut packet,
            Rational(1, 8_000),
            Rational(1, 8_000),
            1_024,
            DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
            Some(1_024),
        );

        assert_eq!(packet.duration(), 1_024);
    }

    #[test]
    fn direct_archive_aac_copy_duration_clamps_sparse_timestamp_gaps() {
        assert_eq!(
            duration_from_next_dts_with_limits(
                Some(0),
                Some(258_640),
                1_024,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
                Some(1_024),
            ),
            1_024
        );
    }

    #[test]
    fn direct_archive_reorder_watermark_uses_common_timebase() {
        let time_bases = [Rational(1, 90_000), Rational(1, 8_000)];
        let mut video = Packet::empty();
        video.set_dts(Some(9_000));
        let mut audio = Packet::empty();
        audio.set_dts(Some(800));

        assert_eq!(
            direct_archive_reorder_watermark(&[Some(video), None], &time_bases),
            None
        );
        assert_eq!(
            direct_archive_reorder_watermark(
                &[
                    {
                        let mut packet = Packet::empty();
                        packet.set_dts(Some(9_000));
                        Some(packet)
                    },
                    Some(audio)
                ],
                &time_bases,
            ),
            Some(100_000)
        );
    }

    #[test]
    fn direct_archive_ready_packets_are_ordered_by_wall_clock_dts() {
        let time_bases = [Rational(1, 90_000), Rational(1, 8_000)];
        let stream_priorities = [1, 0];
        let mut ready_packets = BinaryHeap::new();
        let mut serial = 0;
        let mut ready_streams_seen = [false, false];

        let mut video = Packet::empty();
        video.set_dts(Some(9_000));
        push_direct_archive_ready_packet(
            0,
            video,
            &time_bases,
            &stream_priorities,
            &mut ready_packets,
            &mut serial,
            &mut ready_streams_seen,
        );

        let mut audio = Packet::empty();
        audio.set_dts(Some(640));
        push_direct_archive_ready_packet(
            1,
            audio,
            &time_bases,
            &stream_priorities,
            &mut ready_packets,
            &mut serial,
            &mut ready_streams_seen,
        );

        let first = ready_packets.pop().map(|Reverse(packet)| packet).unwrap();
        let second = ready_packets.pop().map(|Reverse(packet)| packet).unwrap();

        assert_eq!(ready_streams_seen, [true, true]);
        assert_eq!(first.stream, 1);
        assert_eq!(first.sort_dts_us, 80_000);
        assert_eq!(second.stream, 0);
        assert_eq!(second.sort_dts_us, 100_000);
    }

    #[test]
    fn direct_archive_ready_packets_put_audio_first_for_equal_dts() {
        let time_bases = [Rational(1, 90_000), Rational(1, 8_000)];
        let stream_priorities = [1, 0];
        let mut ready_packets = BinaryHeap::new();
        let mut serial = 0;
        let mut ready_streams_seen = [false, false];

        let mut video = Packet::empty();
        video.set_dts(Some(0));
        push_direct_archive_ready_packet(
            0,
            video,
            &time_bases,
            &stream_priorities,
            &mut ready_packets,
            &mut serial,
            &mut ready_streams_seen,
        );

        let mut audio = Packet::empty();
        audio.set_dts(Some(0));
        push_direct_archive_ready_packet(
            1,
            audio,
            &time_bases,
            &stream_priorities,
            &mut ready_packets,
            &mut serial,
            &mut ready_streams_seen,
        );

        let first = ready_packets.pop().map(|Reverse(packet)| packet).unwrap();
        let second = ready_packets.pop().map(|Reverse(packet)| packet).unwrap();

        assert_eq!(first.stream, 1);
        assert_eq!(second.stream, 0);
    }

    #[test]
    fn direct_archive_fast_interleave_gap_keeps_small_audio_video_jitter_fast() {
        let time_bases = [Rational(1, 90_000), Rational(1, 8_000)];
        let mut video = Packet::empty();
        video.set_dts(Some(90_000));
        let mut audio = Packet::empty();
        audio.set_dts(Some(7_700));

        assert_eq!(
            direct_archive_fast_interleave_fallback_gap_us(
                0,
                &video,
                &time_bases,
                &[None, Some(audio)]
            ),
            None
        );
    }

    #[test]
    fn direct_archive_fast_interleave_gap_triggers_reorder_fallback_for_bursts() {
        let time_bases = [Rational(1, 90_000), Rational(1, 8_000)];
        let mut video = Packet::empty();
        video.set_dts(Some(180_000));
        let mut audio = Packet::empty();
        audio.set_dts(Some(8_000));

        assert_eq!(
            direct_archive_fast_interleave_fallback_gap_us(
                0,
                &video,
                &time_bases,
                &[None, Some(audio)]
            ),
            Some(1_000_000)
        );
    }

    #[test]
    fn direct_archive_reorder_start_waits_for_all_streams() {
        assert!(!direct_archive_reorder_ready_to_start(&[true, false]));
        assert!(direct_archive_reorder_ready_to_start(&[true, true]));
    }

    #[test]
    fn duration_from_next_dts_prefers_observed_delta() {
        assert_eq!(
            duration_from_next_dts(Some(10_000), Some(10_510), 3600),
            510
        );
        assert_eq!(
            duration_from_next_dts(Some(10_000), Some(10_000), 3600),
            3600
        );
        assert_eq!(duration_from_next_dts(None, Some(10_510), 3600), 3600);
    }

    #[test]
    fn direct_archive_duration_from_next_dts_clamps_short_hls_freeze_gap() {
        assert_eq!(
            duration_from_next_dts_with_limits(
                Some(0),
                Some(810_000),
                4_500,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
                Some(90_000),
            ),
            4_500
        );
        assert_eq!(
            duration_from_next_dts_with_limits(
                Some(0),
                Some(25_432_000),
                25_432_000,
                DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
                Some(90_000),
            ),
            90_000
        );
    }

    #[test]
    fn direct_archive_timestamp_chain_clamps_duration_backed_video_gap() {
        let plan = license_guard::IngestTimestampPlan {
            timestamp_normalize: true,
            monotonic_dts: true,
            pts_clamp: true,
            rtp_wrap: false,
            ..license_guard::IngestTimestampPlan::default()
        };
        let mut state = TimestampState::default();

        let mut first = Packet::empty();
        first.set_dts(Some(0));
        first.set_pts(Some(0));
        first.set_duration(810_000);
        normalize_packet_duration_with_limits(
            &mut first,
            Rational(1, 90_000),
            Rational(1, 90_000),
            4_500,
            DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
            Some(90_000),
        );
        normalize_packet_timestamps(&mut first, &mut state, &plan, true);
        force_monotonic_direct_archive_timestamps(&mut first, &mut state, None, Some(90_000));

        let mut second = Packet::empty();
        second.set_dts(Some(810_000));
        second.set_pts(Some(810_000));
        second.set_duration(4_500);
        normalize_packet_duration_with_limits(
            &mut second,
            Rational(1, 90_000),
            Rational(1, 90_000),
            4_500,
            DIRECT_ARCHIVE_DURATION_MAX_MULTIPLIER,
            Some(90_000),
        );
        let previous_dts = state.last_dts;
        normalize_packet_timestamps(&mut second, &mut state, &plan, true);
        force_monotonic_direct_archive_timestamps(
            &mut second,
            &mut state,
            previous_dts,
            Some(90_000),
        );

        assert_eq!(first.duration(), 4_500);
        assert_eq!(second.dts(), Some(4_500));
        assert_eq!(second.pts(), Some(4_500));
    }

    #[test]
    fn direct_archive_video_cap_clamps_gap_even_when_packet_duration_is_huge() {
        let mut state = TimestampState {
            last_dts: Some(0),
            last_duration: Some(4_500),
            ..TimestampState::default()
        };
        let mut packet = Packet::empty();
        packet.set_dts(Some(7_720_000));
        packet.set_pts(Some(7_720_000));
        packet.set_duration(7_720_000);

        force_monotonic_direct_archive_timestamps(&mut packet, &mut state, Some(0), Some(90_000));

        assert_eq!(packet.duration(), 90_000);
        assert_eq!(packet.dts(), Some(90_000));
        assert_eq!(packet.pts(), Some(90_000));
        assert_eq!(state.last_dts, Some(90_000));
        assert_eq!(state.last_duration, Some(90_000));
    }

    #[test]
    fn direct_archive_movenc_guard_removes_negative_next_dts_inputs() {
        let mut packet = Packet::empty();
        packet.set_dts(Some(-90));
        packet.set_pts(Some(-45));
        packet.set_duration(-4500);

        sanitize_direct_archive_packet_for_movenc(&mut packet);

        assert_eq!(packet.dts(), Some(0));
        assert_eq!(packet.pts(), Some(0));
        assert_eq!(packet.duration(), 1);
    }

    #[test]
    fn direct_archive_movenc_guard_keeps_pts_not_behind_dts() {
        let mut packet = Packet::empty();
        packet.set_dts(Some(9000));
        packet.set_pts(Some(4500));
        packet.set_duration(3000);

        sanitize_direct_archive_packet_for_movenc(&mut packet);

        assert_eq!(packet.dts(), Some(9000));
        assert_eq!(packet.pts(), Some(9000));
        assert_eq!(packet.duration(), 3000);
    }

    #[test]
    fn direct_archive_movenc_guard_keeps_written_dts_monotonic() {
        let mut last_mux_dts_by_stream = vec![Some(9000)];
        let last_mux_duration_by_stream = vec![Some(3000)];
        let mut packet = Packet::empty();
        packet.set_dts(Some(8000));
        packet.set_pts(Some(8500));
        packet.set_duration(3000);

        enforce_direct_archive_muxer_monotonicity(
            &mut packet,
            0,
            &mut last_mux_dts_by_stream,
            &last_mux_duration_by_stream,
            None,
            None,
        );

        assert_eq!(packet.dts(), Some(12000));
        assert_eq!(packet.pts(), Some(12500));
        assert_eq!(packet.duration(), 3000);
        assert_eq!(last_mux_dts_by_stream[0], Some(12000));
    }

    #[test]
    fn direct_archive_movenc_guard_is_per_stream() {
        let mut last_mux_dts_by_stream = vec![Some(9000), None];
        let last_mux_duration_by_stream = vec![Some(3000), None];
        let mut packet = Packet::empty();
        packet.set_dts(Some(1000));
        packet.set_pts(Some(1000));
        packet.set_duration(3000);

        enforce_direct_archive_muxer_monotonicity(
            &mut packet,
            1,
            &mut last_mux_dts_by_stream,
            &last_mux_duration_by_stream,
            None,
            None,
        );

        assert_eq!(packet.dts(), Some(1000));
        assert_eq!(packet.pts(), Some(1000));
        assert_eq!(last_mux_dts_by_stream, vec![Some(9000), Some(1000)]);
    }

    #[test]
    fn direct_archive_movenc_guard_prevents_next_dts_overflow() {
        let mut packet = Packet::empty();
        packet.set_dts(Some(i64::MAX - 10));
        packet.set_pts(Some(i64::MAX - 5));
        packet.set_duration(90);

        sanitize_direct_archive_packet_for_movenc_with_limits(&mut packet, Some(90));

        let safe_timestamp = i64::MAX - 90;
        assert_eq!(packet.dts(), Some(safe_timestamp));
        assert_eq!(packet.pts(), Some(safe_timestamp));
        assert_eq!(packet.duration(), 90);
    }

    #[test]
    fn direct_archive_movenc_guard_caps_duration_to_movenc_int_limit() {
        let mut packet = Packet::empty();
        packet.set_dts(Some(1_000));
        packet.set_pts(Some(1_000));
        packet.set_duration(i64::MAX);

        sanitize_direct_archive_packet_for_movenc(&mut packet);

        assert_eq!(packet.dts(), Some(1_000));
        assert_eq!(packet.pts(), Some(1_000));
        assert_eq!(packet.duration(), DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS);
    }

    #[test]
    fn direct_archive_trailer_guard_rejects_last_sample_overflow() {
        let result = validate_direct_archive_trailer_state(
            false,
            false,
            &[Some(i64::MAX - 10)],
            &[Some(90_000)],
            &[vec![DirectArchiveMuxSample {
                dts: i64::MAX - 10,
                duration: 90_000,
            }]],
            &[Some(90_000)],
        );

        assert!(
            matches!(result, Err(reason) if reason.starts_with("direct_archive_movenc_trailer_guard_overflow"))
        );
    }

    #[test]
    fn direct_archive_trailer_guard_rejects_non_monotonic_cluster_dts() {
        let result = validate_direct_archive_trailer_state(
            false,
            false,
            &[Some(90)],
            &[Some(1)],
            &[vec![
                DirectArchiveMuxSample {
                    dts: 100,
                    duration: 1,
                },
                DirectArchiveMuxSample {
                    dts: 90,
                    duration: 1,
                },
            ]],
            &[Some(90_000)],
        );

        assert!(
            matches!(result, Err(reason) if reason.starts_with("direct_archive_movenc_trailer_guard_non_monotonic_cluster"))
        );
    }

    #[test]
    fn direct_archive_trailer_guard_rejects_cluster_duration_overflow() {
        let too_large = DIRECT_ARCHIVE_MOVENC_MAX_DURATION_TICKS + 1;
        let result = validate_direct_archive_trailer_state(
            false,
            false,
            &[Some(too_large)],
            &[Some(1)],
            &[vec![
                DirectArchiveMuxSample {
                    dts: 0,
                    duration: 1,
                },
                DirectArchiveMuxSample {
                    dts: too_large,
                    duration: 1,
                },
            ]],
            &[Some(90_000)],
        );

        assert!(
            matches!(result, Err(reason) if reason.starts_with("direct_archive_movenc_trailer_guard_cluster_gap_overflow"))
        );
    }

    #[test]
    fn direct_archive_movenc_guard_avoids_previous_sample_overlap() {
        let mut last_mux_dts_by_stream = vec![Some(9000)];
        let last_mux_duration_by_stream = vec![Some(3000)];
        let mut packet = Packet::empty();
        packet.set_dts(Some(10_000));
        packet.set_pts(Some(10_000));
        packet.set_duration(3000);

        enforce_direct_archive_muxer_monotonicity(
            &mut packet,
            0,
            &mut last_mux_dts_by_stream,
            &last_mux_duration_by_stream,
            None,
            None,
        );

        assert_eq!(packet.dts(), Some(12_000));
        assert_eq!(packet.pts(), Some(12_000));
        assert_eq!(packet.duration(), 3000);
        assert_eq!(last_mux_dts_by_stream[0], Some(12_000));
    }

    #[test]
    fn direct_archive_trailer_guard_rejects_overlapping_cluster() {
        let result = validate_direct_archive_trailer_state(
            false,
            false,
            &[Some(10_000)],
            &[Some(3_000)],
            &[vec![
                DirectArchiveMuxSample {
                    dts: 9_000,
                    duration: 3_000,
                },
                DirectArchiveMuxSample {
                    dts: 10_000,
                    duration: 3_000,
                },
            ]],
            &[Some(90_000)],
        );

        assert!(
            matches!(result, Err(reason) if reason.starts_with("direct_archive_movenc_trailer_guard_overlapping_cluster"))
        );
    }

    #[test]
    fn direct_archive_movenc_guard_caps_monotonic_shift_before_overflow() {
        let mut last_mux_dts_by_stream = vec![Some(i64::MAX - 2)];
        let last_mux_duration_by_stream = vec![Some(90)];
        let mut packet = Packet::empty();
        packet.set_dts(Some(i64::MAX - 120));
        packet.set_pts(Some(i64::MAX - 120));
        packet.set_duration(90);

        enforce_direct_archive_muxer_monotonicity(
            &mut packet,
            0,
            &mut last_mux_dts_by_stream,
            &last_mux_duration_by_stream,
            None,
            Some(90),
        );

        let safe_timestamp = i64::MAX - 90;
        assert_eq!(packet.dts(), Some(safe_timestamp));
        assert_eq!(packet.pts(), Some(safe_timestamp));
        assert_eq!(packet.duration(), 90);
        assert_eq!(last_mux_dts_by_stream[0], Some(safe_timestamp));
    }

    #[test]
    fn jpeg_preview_dimensions_scale_to_thumbnail_width() {
        assert_eq!(
            jpeg_preview_dimensions(1920, 1080, 320).unwrap(),
            (320, 180)
        );
        assert_eq!(jpeg_preview_dimensions(1280, 720, 480).unwrap(), (480, 270));
        assert_eq!(jpeg_preview_dimensions(704, 576, 320).unwrap(), (320, 262));
    }

    #[test]
    fn jpeg_preview_dimensions_keeps_original_size_when_width_is_zero() {
        assert_eq!(
            jpeg_preview_dimensions(1920, 1080, 0).unwrap(),
            (1920, 1080)
        );
    }

    #[test]
    fn jpeg_preview_dimensions_reject_zero_dimensions() {
        assert_eq!(
            jpeg_preview_dimensions(0, 1080, 320).unwrap_err(),
            "invalid_video_dimensions"
        );
        assert_eq!(
            jpeg_preview_dimensions(1920, 0, 320).unwrap_err(),
            "invalid_video_dimensions"
        );
    }

    #[test]
    fn duration_limit_ticks_uses_output_time_base() {
        assert_eq!(duration_limit_ticks(0.2, Rational(1, 1000)), Some(200));
        assert_eq!(
            duration_limit_ticks(1.25, Rational(1, 90_000)),
            Some(112_500)
        );
        assert_eq!(duration_limit_ticks(0.0, Rational(1, 1000)), None);
    }

    #[test]
    fn direct_archive_duration_is_relative_to_segment_start() {
        let mut stream_start_ticks = vec![None];
        let mut first = Packet::empty();
        first.set_dts(Some(90_000));
        first.set_pts(Some(90_000));
        first.set_duration(3_600);

        let first_seconds = direct_archive_packet_elapsed_seconds(
            &mut stream_start_ticks,
            0,
            &first,
            Rational(1, 90_000),
        )
        .unwrap();

        let mut second = Packet::empty();
        second.set_dts(Some(450_000));
        second.set_pts(Some(450_000));
        second.set_duration(3_600);

        let second_seconds = direct_archive_packet_elapsed_seconds(
            &mut stream_start_ticks,
            0,
            &second,
            Rational(1, 90_000),
        )
        .unwrap();

        assert!((first_seconds - 0.04).abs() < 0.000_001);
        assert!((second_seconds - 4.04).abs() < 0.000_001);
    }

    #[test]
    fn direct_archive_wall_duration_override_uses_received_segment_spacing() {
        let mut state = DirectArchiveTimelineState::new(1);
        let first_received = Instant::now();

        assert!(direct_archive_wall_duration_override_seconds(
            &mut state,
            DirectArchiveVideoTimelineRepairMode::Auto,
            first_received,
            3.9,
        )
        .is_none());

        let second_received = first_received + Duration::from_millis(7_800);
        let override_seconds = direct_archive_wall_duration_override_seconds(
            &mut state,
            DirectArchiveVideoTimelineRepairMode::Auto,
            second_received,
            3.9,
        )
        .unwrap();
        assert!((override_seconds - 7.8).abs() < 0.000_001);

        let third_received = second_received + Duration::from_millis(8_000);
        assert!(direct_archive_wall_duration_override_seconds(
            &mut state,
            DirectArchiveVideoTimelineRepairMode::Always,
            third_received,
            8.4,
        )
        .is_none());

        let fourth_received = third_received + Duration::from_millis(8_000);
        assert!(direct_archive_wall_duration_override_seconds(
            &mut state,
            DirectArchiveVideoTimelineRepairMode::Off,
            fourth_received,
            3.9,
        )
        .is_none());
    }

    #[test]
    fn direct_archive_rebases_mux_timestamps_to_segment_start() {
        let stream_start_ticks = vec![Some(90_000)];
        let mut packet = Packet::empty();
        packet.set_dts(Some(180_000));
        packet.set_pts(Some(184_500));
        packet.set_duration(3_600);

        rebase_direct_archive_packet_for_movenc(&mut packet, &stream_start_ticks, 0);

        assert_eq!(packet.dts(), Some(90_000));
        assert_eq!(packet.pts(), Some(94_500));
        assert_eq!(packet.duration(), 3_600);
    }

    #[test]
    fn direct_archive_rebase_clamps_regressions_before_movenc() {
        let stream_start_ticks = vec![Some(90_000)];
        let mut packet = Packet::empty();
        packet.set_dts(Some(89_000));
        packet.set_pts(Some(89_500));
        packet.set_duration(3_600);

        rebase_direct_archive_packet_for_movenc(&mut packet, &stream_start_ticks, 0);

        assert_eq!(packet.dts(), Some(0));
        assert_eq!(packet.pts(), Some(0));
        assert_eq!(packet.duration(), 3_600);
    }

    #[test]
    fn patch_direct_archive_tfdt_updates_fragment_decode_time() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(tfdt_moof_for_test(1, 0));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-tfdt-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        patch_direct_archive_tfdt(path.to_str().unwrap(), &[Some(123_456)]).unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);
        let tfdt_pos = patched
            .windows(4)
            .position(|window| window == b"tfdt")
            .unwrap();
        let value_offset = tfdt_pos + 4 + 4;
        let value = u64::from_be_bytes(patched[value_offset..value_offset + 8].try_into().unwrap());

        assert_eq!(value, 123_456);
    }

    #[test]
    fn patch_direct_archive_tfdt_preserves_fragment_offsets() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(tfdt_moof_for_test(1, 0));
        bytes.extend(tfdt_moof_for_test(1, 3_600));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-tfdt-offset-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        patch_direct_archive_tfdt(path.to_str().unwrap(), &[Some(123_456)]).unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);
        let values = patched
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window == b"tfdt" {
                    let value_offset = index + 4 + 4;
                    Some(u64::from_be_bytes(
                        patched[value_offset..value_offset + 8].try_into().unwrap(),
                    ))
                } else {
                    None
                }
            })
            .collect::<Vec<_>>();

        assert_eq!(values, vec![123_456, 127_056]);
    }

    #[test]
    fn patch_direct_archive_mfhd_sequence_updates_fragments() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(mfhd_moof_for_test(1));
        bytes.extend(mfhd_moof_for_test(1));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-mfhd-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        let patched_fragments =
            patch_direct_archive_mfhd_sequence_with_advice(path.to_str().unwrap(), 42).unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);
        let values = patched
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window == b"mfhd" {
                    let value_offset = index + 4 + 4;
                    Some(u32::from_be_bytes(
                        patched[value_offset..value_offset + 4].try_into().unwrap(),
                    ))
                } else {
                    None
                }
            })
            .collect::<Vec<_>>();

        assert_eq!(patched_fragments, 2);
        assert_eq!(values, vec![42, 43]);
    }

    #[test]
    fn patch_direct_archive_continuous_timeline_advances_across_files() {
        let mut state = DirectArchiveTimelineState::new(1);
        let first_path = std::env::temp_dir().join(format!(
            "sesame-dvr-continuity-first-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        let second_path = std::env::temp_dir().join(format!(
            "sesame-dvr-continuity-second-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));

        let mut first = Vec::new();
        first.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        first.extend(continuous_timeline_moof_for_test(
            0,
            1,
            10_000,
            40,
            &[40, 40],
        ));
        first.extend(continuous_timeline_moof_for_test(1, 1, 10_080, 40, &[40]));
        fs::write(&first_path, first).unwrap();

        let first_info = patch_direct_archive_continuous_timeline_inner(
            first_path.to_str().unwrap(),
            &mut state,
            false,
        )
        .unwrap();
        let first_patched = fs::read(&first_path).unwrap();
        let _ = fs::remove_file(&first_path);

        let mut second = Vec::new();
        second.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        second.extend(continuous_timeline_moof_for_test(
            0,
            1,
            50_000,
            40,
            &[40, 40],
        ));
        fs::write(&second_path, second).unwrap();

        let second_info = patch_direct_archive_continuous_timeline_inner(
            second_path.to_str().unwrap(),
            &mut state,
            false,
        )
        .unwrap();
        let second_patched = fs::read(&second_path).unwrap();
        let _ = fs::remove_file(&second_path);

        assert_eq!(first_info.base_decode_time, Some(0));
        assert_eq!(first_info.fragment_count, 2);
        assert_eq!(tfdt_values_for_test(&first_patched), vec![0, 80]);
        assert_eq!(mfhd_values_for_test(&first_patched), vec![0, 1]);
        assert_eq!(second_info.base_decode_time, Some(120));
        assert_eq!(tfdt_values_for_test(&second_patched), vec![120]);
        assert_eq!(mfhd_values_for_test(&second_patched), vec![2]);
        assert_eq!(state.next_decode_time_by_stream, vec![Some(200)]);
        assert_eq!(state.next_fragment_sequence, 3);
    }

    #[test]
    fn patch_direct_archive_continuous_timeline_aligns_tracks_to_common_duration() {
        let mut state = DirectArchiveTimelineState::new(2);
        let first_path = std::env::temp_dir().join(format!(
            "sesame-dvr-av-continuity-first-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        let second_path = std::env::temp_dir().join(format!(
            "sesame-dvr-av-continuity-second-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));

        let mut first = Vec::new();
        first.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        first.extend(continuous_timeline_moov_for_test(&[(1, 1_000), (2, 100)]));
        first.extend(continuous_timeline_moof_for_test(
            0,
            1,
            10_000,
            300,
            &[300, 300, 300],
        ));
        first.extend(continuous_timeline_moof_for_test(
            1,
            2,
            20_000,
            50,
            &[50, 50],
        ));
        fs::write(&first_path, first).unwrap();

        patch_direct_archive_continuous_timeline_inner(
            first_path.to_str().unwrap(),
            &mut state,
            false,
        )
        .unwrap();
        let first_patched = fs::read(&first_path).unwrap();
        let _ = fs::remove_file(&first_path);

        let mut second = Vec::new();
        second.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        second.extend(continuous_timeline_moov_for_test(&[(1, 1_000), (2, 100)]));
        second.extend(continuous_timeline_moof_for_test(
            0,
            1,
            50_000,
            300,
            &[300, 300, 300],
        ));
        second.extend(continuous_timeline_moof_for_test(
            1,
            2,
            70_000,
            50,
            &[50, 50],
        ));
        fs::write(&second_path, second).unwrap();

        patch_direct_archive_continuous_timeline_inner(
            second_path.to_str().unwrap(),
            &mut state,
            false,
        )
        .unwrap();
        let second_patched = fs::read(&second_path).unwrap();
        let _ = fs::remove_file(&second_path);

        assert_eq!(tfdt_values_for_test(&first_patched), vec![0, 0]);
        assert_eq!(tfdt_values_for_test(&second_patched), vec![1_000, 100]);
        assert_eq!(
            state.next_decode_time_by_stream,
            vec![Some(2_000), Some(200)]
        );
    }

    #[test]
    fn patch_direct_archive_video_timeline_caps_first_fragment_duration() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(video_timeline_moof_for_test(
            1,
            1_000,
            10_000,
            &[10_000, 40, 40],
        ));
        bytes.extend(video_timeline_moof_for_test(1, 11_080, 40, &[40, 40]));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-video-timeline-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        let patched_fragments = patch_direct_archive_video_timeline_inner(
            path.to_str().unwrap(),
            &[Some(90)],
            0.0,
            false,
        )
        .unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);

        assert_eq!(patched_fragments, 2);
        assert_eq!(tfdt_values_for_test(&patched), vec![1_000, 1_120]);
        assert_eq!(tfhd_default_durations_for_test(&patched), vec![40, 40]);
        assert_eq!(
            trun_sample_durations_for_test(&patched),
            vec![vec![40, 40, 40], vec![40, 40]]
        );
    }

    #[test]
    fn patch_direct_archive_video_timeline_repairs_tiny_fragment_durations() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(video_timeline_moof_for_test(1, 0, 1, &[1, 1, 1, 1, 1]));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-video-tiny-duration-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        let patched_fragments = patch_direct_archive_video_timeline_inner(
            path.to_str().unwrap(),
            &[Some(90_000)],
            5.0,
            false,
        )
        .unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);

        assert_eq!(patched_fragments, 1);
        assert_eq!(tfdt_values_for_test(&patched), vec![0]);
        assert_eq!(tfhd_default_durations_for_test(&patched), vec![90_000]);
        assert_eq!(
            trun_sample_durations_for_test(&patched),
            vec![vec![90_000, 90_000, 90_000, 90_000, 90_000]]
        );
    }

    #[test]
    fn patch_direct_archive_video_timeline_repairs_wall_duration_mismatch() {
        let sample_durations = vec![1_800_u32; 195];
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(video_timeline_moof_for_test(1, 0, 1_800, &sample_durations));

        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-video-wall-duration-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        let patched_fragments = patch_direct_archive_video_timeline_inner(
            path.to_str().unwrap(),
            &[Some(90_000)],
            7.8,
            false,
        )
        .unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);

        assert_eq!(patched_fragments, 1);
        assert_eq!(tfhd_default_durations_for_test(&patched), vec![3_600]);
        assert_eq!(
            trun_sample_durations_for_test(&patched),
            vec![vec![3_600; 195]]
        );
    }

    #[test]
    fn mp4_metadata_capture_skips_mdat_and_records_patch_writes() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        let mdat_payload_offset = bytes.len() + 8;
        let mdat_payload = vec![0x55; 4096];
        bytes.extend(mp4_box_for_test(b"mdat", &mdat_payload));
        bytes.extend(continuous_timeline_moof_for_test(
            7,
            1,
            10_000,
            40,
            &[40, 40],
        ));

        let capture = capture_mp4_metadata_for_test(&bytes);
        assert!(capture.usable());
        assert!(capture.captured_bytes < bytes.len());

        let mut captured = CapturedMp4File::from_capture(&capture).unwrap();
        let file_len = captured.file_len;
        let mut state = DirectArchiveTimelineState {
            next_fragment_sequence: 42,
            next_decode_time_by_stream: vec![Some(1_000)],
            mux_mode: DirectArchiveMuxMode::Fast,
            last_segment_received_at: None,
            writeback_prev_segment_path: None,
        };

        let info =
            patch_mp4_continuous_timeline_range(&mut captured, 0, file_len, &mut state).unwrap();
        let writes = captured.take_writes();
        assert_eq!(info.fragment_count, 1);
        assert!(!writes.is_empty());

        let mut patched = bytes.clone();
        apply_patch_writes_for_test(&mut patched, &writes);
        assert_eq!(mfhd_values_for_test(&patched), vec![42]);
        assert_eq!(tfdt_values_for_test(&patched), vec![1_000]);
        assert_eq!(
            &patched[mdat_payload_offset..mdat_payload_offset + mdat_payload.len()],
            mdat_payload.as_slice()
        );
        assert_eq!(state.next_decode_time_by_stream, vec![Some(1_080)]);
        assert_eq!(state.next_fragment_sequence, 43);
    }

    #[test]
    fn patch_direct_archive_captured_metadata_patches_file_from_capture() {
        let mut bytes = Vec::new();
        bytes.extend(mp4_box_for_test(b"ftyp", &[0, 0, 0, 0]));
        bytes.extend(mp4_box_for_test(b"mdat", &[1, 2, 3, 4, 5, 6, 7, 8]));
        bytes.extend(video_timeline_moof_for_test(
            1,
            1_000,
            10_000,
            &[10_000, 40, 40],
        ));

        let capture = capture_mp4_metadata_for_test(&bytes);
        let path = std::env::temp_dir().join(format!(
            "sesame-dvr-captured-metadata-test-{}-{}.mp4",
            std::process::id(),
            unix_epoch_ms()
        ));
        fs::write(&path, bytes).unwrap();

        let state = DirectArchiveTimelineState::new(1);
        let stats = ingest_stats_for_test();
        let (info, next_state) = patch_direct_archive_captured_metadata(
            path.to_str().unwrap(),
            &capture,
            true,
            &[Some(90)],
            0.0,
            &state,
            &stats,
        )
        .unwrap();
        let patched = fs::read(&path).unwrap();
        let _ = fs::remove_file(&path);

        assert_eq!(info.fragment_count, 1);
        assert_eq!(info.base_decode_time, Some(0));
        assert_eq!(tfdt_values_for_test(&patched), vec![0]);
        assert_eq!(mfhd_values_for_test(&patched), Vec::<u32>::new());
        assert_eq!(tfhd_default_durations_for_test(&patched), vec![40]);
        assert_eq!(
            trun_sample_durations_for_test(&patched),
            vec![vec![40, 40, 40]]
        );
        assert_eq!(next_state.next_decode_time_by_stream, vec![Some(120)]);
        assert_eq!(
            stats
                .direct_mp4_metadata_capture_patches
                .load(Ordering::Relaxed),
            1
        );
        assert!(
            stats
                .direct_mp4_metadata_capture_patch_bytes
                .load(Ordering::Relaxed)
                > 0
        );
    }

    fn capture_mp4_metadata_for_test(bytes: &[u8]) -> Mp4MetadataCapture {
        let mut capture = Mp4MetadataCapture::default();
        let mut offset = 0usize;
        for chunk_size in [3usize, 5, 17, 257, 4096] {
            if offset >= bytes.len() {
                break;
            }
            let end = (offset + chunk_size).min(bytes.len());
            capture.observe_write(offset as u64, &bytes[offset..end]);
            offset = end;
        }
        if offset < bytes.len() {
            capture.observe_write(offset as u64, &bytes[offset..]);
        }
        capture
    }

    fn apply_patch_writes_for_test(bytes: &mut [u8], writes: &[(u64, Vec<u8>)]) {
        for (offset, payload) in writes {
            let offset = *offset as usize;
            bytes[offset..offset + payload.len()].copy_from_slice(payload);
        }
    }

    fn ingest_stats_for_test() -> IngestStats {
        let timestamp_plan = license_guard::IngestTimestampPlan::default();
        IngestStats::new(
            "test".to_string(),
            "test".to_string(),
            false,
            false,
            AudioCodecMode::Disabled,
            RtspTransport::Tcp,
            false,
            false,
            Vec::new(),
            false,
            IngestOutputMode::ArchiveFmp4Direct,
            None,
            &timestamp_plan,
            false,
        )
    }

    fn tfdt_moof_for_test(track_id: u32, base_decode_time: u64) -> Vec<u8> {
        let mut tfhd = vec![0, 0, 0, 0];
        tfhd.extend(track_id.to_be_bytes());
        let mut tfdt = vec![1, 0, 0, 0];
        tfdt.extend(base_decode_time.to_be_bytes());
        let mut traf = Vec::new();
        traf.extend(mp4_box_for_test(b"tfhd", &tfhd));
        traf.extend(mp4_box_for_test(b"tfdt", &tfdt));
        mp4_box_for_test(b"moof", &mp4_box_for_test(b"traf", &traf))
    }

    fn mfhd_moof_for_test(sequence_number: u32) -> Vec<u8> {
        let mut mfhd = vec![0, 0, 0, 0];
        mfhd.extend(sequence_number.to_be_bytes());
        mp4_box_for_test(b"moof", &mp4_box_for_test(b"mfhd", &mfhd))
    }

    fn continuous_timeline_moov_for_test(tracks: &[(u32, u32)]) -> Vec<u8> {
        let mut moov = Vec::new();

        for (track_id, timescale) in tracks {
            let mut tkhd = vec![0, 0, 0, 0];
            tkhd.extend(0_u32.to_be_bytes());
            tkhd.extend(0_u32.to_be_bytes());
            tkhd.extend(track_id.to_be_bytes());
            tkhd.extend(0_u32.to_be_bytes());

            let mut mdhd = vec![0, 0, 0, 0];
            mdhd.extend(0_u32.to_be_bytes());
            mdhd.extend(0_u32.to_be_bytes());
            mdhd.extend(timescale.to_be_bytes());
            mdhd.extend(0_u32.to_be_bytes());

            let mut trak = Vec::new();
            trak.extend(mp4_box_for_test(b"tkhd", &tkhd));
            trak.extend(mp4_box_for_test(b"mdia", &mp4_box_for_test(b"mdhd", &mdhd)));
            moov.extend(mp4_box_for_test(b"trak", &trak));
        }

        mp4_box_for_test(b"moov", &moov)
    }

    fn continuous_timeline_moof_for_test(
        sequence_number: u32,
        track_id: u32,
        base_decode_time: u64,
        default_sample_duration: u32,
        sample_durations: &[u32],
    ) -> Vec<u8> {
        let mut mfhd = vec![0, 0, 0, 0];
        mfhd.extend(sequence_number.to_be_bytes());
        let mut tfhd = vec![0, 0, 0, 8];
        tfhd.extend(track_id.to_be_bytes());
        tfhd.extend(default_sample_duration.to_be_bytes());
        let mut tfdt = vec![1, 0, 0, 0];
        tfdt.extend(base_decode_time.to_be_bytes());
        let mut trun = vec![0, 0, 1, 0];
        trun.extend((sample_durations.len() as u32).to_be_bytes());
        for duration in sample_durations {
            trun.extend(duration.to_be_bytes());
        }
        let mut traf = Vec::new();
        traf.extend(mp4_box_for_test(b"tfhd", &tfhd));
        traf.extend(mp4_box_for_test(b"tfdt", &tfdt));
        traf.extend(mp4_box_for_test(b"trun", &trun));
        let mut moof = Vec::new();
        moof.extend(mp4_box_for_test(b"mfhd", &mfhd));
        moof.extend(mp4_box_for_test(b"traf", &traf));
        mp4_box_for_test(b"moof", &moof)
    }

    fn video_timeline_moof_for_test(
        track_id: u32,
        base_decode_time: u64,
        default_sample_duration: u32,
        sample_durations: &[u32],
    ) -> Vec<u8> {
        let mut tfhd = vec![0, 0, 0, 8];
        tfhd.extend(track_id.to_be_bytes());
        tfhd.extend(default_sample_duration.to_be_bytes());
        let mut tfdt = vec![1, 0, 0, 0];
        tfdt.extend(base_decode_time.to_be_bytes());
        let mut trun = vec![0, 0, 1, 0];
        trun.extend((sample_durations.len() as u32).to_be_bytes());
        for duration in sample_durations {
            trun.extend(duration.to_be_bytes());
        }

        let mut traf = Vec::new();
        traf.extend(mp4_box_for_test(b"tfhd", &tfhd));
        traf.extend(mp4_box_for_test(b"tfdt", &tfdt));
        traf.extend(mp4_box_for_test(b"trun", &trun));
        mp4_box_for_test(b"moof", &mp4_box_for_test(b"traf", &traf))
    }

    fn tfdt_values_for_test(bytes: &[u8]) -> Vec<u64> {
        bytes
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window == b"tfdt" {
                    let value_offset = index + 8;
                    Some(u64::from_be_bytes(
                        bytes[value_offset..value_offset + 8].try_into().unwrap(),
                    ))
                } else {
                    None
                }
            })
            .collect()
    }

    fn mfhd_values_for_test(bytes: &[u8]) -> Vec<u32> {
        bytes
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window == b"mfhd" {
                    let value_offset = index + 4 + 4;
                    Some(u32::from_be_bytes(
                        bytes[value_offset..value_offset + 4].try_into().unwrap(),
                    ))
                } else {
                    None
                }
            })
            .collect()
    }

    fn tfhd_default_durations_for_test(bytes: &[u8]) -> Vec<u32> {
        bytes
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window == b"tfhd" {
                    let value_offset = index + 12;
                    Some(u32::from_be_bytes(
                        bytes[value_offset..value_offset + 4].try_into().unwrap(),
                    ))
                } else {
                    None
                }
            })
            .collect()
    }

    fn trun_sample_durations_for_test(bytes: &[u8]) -> Vec<Vec<u32>> {
        bytes
            .windows(4)
            .enumerate()
            .filter_map(|(index, window)| {
                if window != b"trun" {
                    return None;
                }

                let sample_count =
                    u32::from_be_bytes(bytes[index + 8..index + 12].try_into().unwrap()) as usize;
                let mut offset = index + 12;
                let mut durations = Vec::new();
                for _ in 0..sample_count {
                    durations.push(u32::from_be_bytes(
                        bytes[offset..offset + 4].try_into().unwrap(),
                    ));
                    offset += 4;
                }
                Some(durations)
            })
            .collect()
    }

    fn mp4_box_for_test(kind: &[u8; 4], payload: &[u8]) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(payload.len() + 8);
        bytes.extend(((payload.len() + 8) as u32).to_be_bytes());
        bytes.extend(kind);
        bytes.extend(payload);
        bytes
    }

    #[test]
    fn g711_duration_uses_packet_duration_when_available() {
        assert_eq!(
            g711_passthrough_duration(160, 160, Rational(1, 8000), 1, Some(8_000)),
            Some(Duration::from_millis(20))
        );
    }

    #[test]
    fn g711_duration_falls_back_to_payload_size_for_generated_duration() {
        assert_eq!(
            g711_passthrough_duration(160, 1, Rational(1, 8000), 1, Some(8_000)),
            Some(Duration::from_millis(20))
        );
    }

    #[test]
    fn g711_duration_rejects_non_8khz_passthrough() {
        assert_eq!(
            g711_passthrough_duration(160, 160, Rational(1, 16000), 1, Some(16_000)),
            None
        );
    }

    #[test]
    fn hls_audio_compatibility_excludes_g711_passthrough_codecs() {
        assert!(hls_audio_codec_compatible(codec::Id::AAC));
        assert!(!hls_audio_codec_compatible(codec::Id::MP3));
        assert!(!hls_audio_codec_compatible(codec::Id::PCM_ALAW));
        assert!(!hls_audio_codec_compatible(codec::Id::PCM_MULAW));
    }

    #[test]
    fn aac_transcode_can_resolve_mp2_decoder_explicitly() {
        assert!(codec::decoder::find(codec::Id::MP2).is_some());
    }

    #[test]
    fn audio_channels_are_read_from_codec_parameters() {
        let mut parameters = codec::Parameters::new();
        unsafe {
            (*parameters.as_mut_ptr()).codec_type = ffi::AVMediaType::AVMEDIA_TYPE_AUDIO;
            set_audio_channel_count_for_test(&mut parameters, 2);
        }

        assert_eq!(audio_channels_from_parameters(&parameters), Some(2));
    }

    #[cfg(libavcodec_parameters_has_ch_layout)]
    unsafe fn set_audio_channel_count_for_test(parameters: &mut codec::Parameters, channels: i32) {
        unsafe {
            (*parameters.as_mut_ptr()).ch_layout.nb_channels = channels;
        }
    }

    #[cfg(not(libavcodec_parameters_has_ch_layout))]
    unsafe fn set_audio_channel_count_for_test(parameters: &mut codec::Parameters, channels: i32) {
        unsafe {
            (*parameters.as_mut_ptr()).channels = channels;
        }
    }

    #[test]
    fn fmp4_header_readiness_only_requires_dimensions_for_video() {
        let audio = codec::Parameters::new();
        assert!(codec_parameters_ready_for_fmp4_header(
            &audio,
            codec::Id::AAC
        ));

        let video = codec::Parameters::new();
        assert!(!codec_parameters_ready_for_fmp4_header(
            &video,
            codec::Id::H264
        ));
    }

    #[test]
    fn direct_archive_aac_template_requires_extradata_but_not_dimensions() {
        let mut parameters = codec::Parameters::new();
        let empty_template = OutputStreamTemplate {
            mapped: 1,
            codec_id: codec::Id::AAC,
            parameters: parameters.clone(),
            time_base: None,
        };
        assert!(!output_template_ready_for_direct_archive_header(
            &empty_template
        ));

        unsafe {
            replace_codecpar_extradata(parameters.as_mut_ptr(), &[0x15, 0x88]).unwrap();
        }

        let ready_template = OutputStreamTemplate {
            mapped: 1,
            codec_id: codec::Id::AAC,
            parameters,
            time_base: None,
        };
        assert!(output_template_ready_for_direct_archive_header(
            &ready_template
        ));
    }

    #[test]
    fn copied_aac_output_time_base_uses_sample_rate() {
        let mut parameters = codec::Parameters::new();

        unsafe {
            (*parameters.as_mut_ptr()).codec_type = ffi::AVMediaType::AVMEDIA_TYPE_AUDIO;
            (*parameters.as_mut_ptr()).sample_rate = 8_000;
        }

        assert_eq!(
            copied_audio_output_time_base(media::Type::Audio, codec::Id::AAC, &parameters),
            Some(Rational(1, 8_000))
        );
        assert_eq!(
            copied_audio_output_time_base(media::Type::Video, codec::Id::AAC, &parameters),
            None
        );
        assert_eq!(
            copied_audio_output_time_base(media::Type::Audio, codec::Id::MP3, &parameters),
            None
        );
    }

    #[test]
    fn transcoded_audio_packets_generate_contiguous_timestamps_when_encoder_omits_them() {
        let mut next_pts = None;
        let mut first = Packet::empty();
        first.set_duration(0);
        stamp_transcoded_audio_packet(&mut first, &mut next_pts, 1024);

        let mut second = Packet::empty();
        second.set_duration(2048);
        stamp_transcoded_audio_packet(&mut second, &mut next_pts, 1024);

        assert_eq!(first.pts(), Some(0));
        assert_eq!(first.dts(), Some(0));
        assert_eq!(first.duration(), 1024);
        assert_eq!(second.pts(), Some(1024));
        assert_eq!(second.dts(), Some(1024));
        assert_eq!(second.duration(), 2048);
        assert_eq!(next_pts, Some(3072));
    }

    #[test]
    fn transcoded_audio_packets_keep_encoder_timestamps() {
        let mut next_pts = None;
        let mut packet = Packet::empty();
        packet.set_pts(Some(48_000));
        packet.set_dts(Some(48_000));
        packet.set_duration(960);

        stamp_transcoded_audio_packet(&mut packet, &mut next_pts, 1024);

        assert_eq!(packet.pts(), Some(48_000));
        assert_eq!(packet.dts(), Some(48_000));
        assert_eq!(packet.duration(), 960);
        assert_eq!(next_pts, Some(48_960));
    }

    #[test]
    fn hls_aac_transcode_uses_ios_friendly_sample_rate() {
        assert_eq!(hls_aac_transcode_sample_rate(), 48_000);
    }

    #[test]
    fn audio_filter_uses_real_input_sample_rate_when_available() {
        let mut parameters = codec::Parameters::new();

        unsafe {
            (*parameters.as_mut_ptr()).sample_rate = 8_000;
        }

        assert_eq!(
            audio_filter_input_sample_rate(16_000, &parameters, 48_000),
            16_000
        );
        assert_eq!(
            audio_filter_input_sample_rate(0, &parameters, 48_000),
            8_000
        );

        unsafe {
            (*parameters.as_mut_ptr()).sample_rate = 0;
        }

        assert_eq!(
            audio_filter_input_sample_rate(0, &parameters, 48_000),
            48_000
        );
    }

    #[test]
    fn aac_filter_spec_resamples_to_ios_friendly_rate() {
        assert_eq!(
            aac_audio_filter_spec(
                48_000,
                ffmpeg::format::Sample::F32(ffmpeg::format::sample::Type::Planar),
                ffmpeg::ChannelLayout::MONO,
            ),
            "aresample=48000,aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=0x4"
        );
    }

    #[test]
    fn aac_audio_specific_config_is_derived_from_adts_header() {
        let aac_lc_8khz_mono = [0xff, 0xf1, 0x6c, 0x40, 0, 0, 0];
        assert_eq!(
            aac_audio_specific_config_from_adts(&aac_lc_8khz_mono),
            Some([0x15, 0x88])
        );

        let aac_lc_44khz_stereo = [0xff, 0xf1, 0x50, 0x80, 0, 0, 0];
        assert_eq!(
            aac_audio_specific_config_from_adts(&aac_lc_44khz_stereo),
            Some([0x12, 0x10])
        );
    }

    #[test]
    fn aac_audio_specific_config_rejects_non_adts_payloads() {
        assert_eq!(aac_audio_specific_config_from_adts(&[0; 7]), None);
        assert_eq!(
            aac_audio_specific_config_from_adts(&[0xff, 0xf7, 0x50, 0x80, 0, 0, 0]),
            None
        );
        assert_eq!(
            aac_audio_specific_config_from_adts(&[0xff, 0xf1, 0x7c, 0x80, 0, 0, 0]),
            None
        );
    }

    #[test]
    fn aac_audio_specific_config_is_derived_from_stream_values() {
        assert_eq!(
            aac_audio_specific_config_from_stream_values(8_000, Some(1), None),
            Some([0x15, 0x88])
        );
        assert_eq!(
            aac_audio_specific_config_from_stream_values(
                44_100,
                Some(2),
                Some(ffi::FF_PROFILE_AAC_LOW)
            ),
            Some([0x12, 0x10])
        );
        assert_eq!(
            aac_audio_specific_config_from_stream_values(
                44_100,
                Some(2),
                Some(ffi::FF_PROFILE_AAC_MAIN)
            ),
            Some([0x0a, 0x10])
        );
        assert_eq!(
            aac_audio_specific_config_from_stream_values(12_345, Some(1), None),
            None
        );
    }

    #[test]
    fn aac_audio_specific_config_falls_back_to_stream_info() {
        let info = InputStreamInfo {
            medium: media::Type::Audio,
            codec_id: codec::Id::AAC,
            audio_sample_rate: Some(8_000),
            audio_channels: None,
            h264_parameter_sets: Vec::new(),
            hevc_parameter_sets: Vec::new(),
        };

        assert_eq!(
            aac_audio_specific_config_from_stream_info(&info),
            Some([0x15, 0x88])
        );
    }

    #[test]
    fn aac_audio_specific_config_falls_back_to_parameters() {
        let mut parameters = codec::Parameters::new();

        unsafe {
            (*parameters.as_mut_ptr()).sample_rate = 8_000;
            (*parameters.as_mut_ptr()).profile = ffi::FF_PROFILE_UNKNOWN;
        }

        assert_eq!(
            aac_audio_specific_config_from_parameters(&parameters),
            Some([0x15, 0x88])
        );
    }

    #[test]
    fn codec_extradata_merge_copies_missing_candidate_data() {
        let mut target = codec::Parameters::new();
        let mut candidate = codec::Parameters::new();

        unsafe {
            replace_codecpar_extradata(candidate.as_mut_ptr(), &[0x15, 0x88]).unwrap();
        }

        assert_eq!(codec_parameters_extradata_size(&target), 0);
        assert!(merge_codec_extradata_from_candidate(&mut target, &candidate).unwrap());
        assert_eq!(codec_parameters_extradata_size(&target), 2);

        unsafe {
            let params = target.as_ptr();
            let extradata =
                std::slice::from_raw_parts((*params).extradata, (*params).extradata_size as usize);
            assert_eq!(extradata, &[0x15, 0x88]);
        }
    }

    #[test]
    fn http_source_detects_http_and_https_case_insensitively() {
        assert!(http_source("http://example.test/live.ts"));
        assert!(http_source("HTTPS://example.test/live.ts"));
        assert!(!http_source("rtsp://example.test/live"));
        assert!(!http_source("/var/dvr/live.ts"));
    }

    #[test]
    fn hls_playlist_source_detects_m3u8_with_query_or_fragment() {
        assert!(hls_playlist_source("https://example.test/live.m3u8"));
        assert!(hls_playlist_source(
            "https://example.test/live.M3U8?token=abc#frag"
        ));
        assert!(!hls_playlist_source("https://example.test/live.ts"));
        assert!(!hls_playlist_source(
            "https://example.test/live.m3u8/segment.ts"
        ));
    }

    #[test]
    fn static_jpeg_source_path_detects_local_jpeg_sources() {
        assert_eq!(
            static_jpeg_source_path("/var/dvr/static-sources/cam.jpg"),
            Some("/var/dvr/static-sources/cam.jpg".to_string())
        );
        assert_eq!(
            static_jpeg_source_path("file:///var/dvr/static-sources/cam.JPEG?token=abc"),
            Some("/var/dvr/static-sources/cam.JPEG".to_string())
        );
        assert_eq!(
            static_jpeg_source_path("image:///var/dvr/static-sources/cam.png"),
            None
        );
    }

    #[test]
    fn static_image_video_dimensions_are_even_for_h264() {
        assert_eq!(static_image_video_dimensions(641, 479).unwrap(), (642, 480));
        assert_eq!(static_image_video_dimensions(640, 480).unwrap(), (640, 480));
        assert_eq!(
            static_image_video_dimensions(0, 480).unwrap_err(),
            "static_image_invalid_dimensions"
        );
    }

    #[test]
    fn static_image_frame_plan_uses_short_samples_inside_segment() {
        assert_eq!(
            static_image_frame_plan(Duration::from_secs(4)),
            vec![(0, 1000), (1000, 1000), (2000, 1000), (3000, 1000)]
        );
        assert_eq!(
            static_image_frame_plan(Duration::from_millis(2500)),
            vec![(0, 1000), (1000, 1000), (2000, 500)]
        );
        assert_eq!(
            static_image_frame_plan(Duration::from_millis(250)),
            vec![(0, 250)]
        );
    }

    #[test]
    fn hls_playlist_source_uses_shorter_stall_timeout() {
        assert_eq!(
            input_stall_timeout_ms_for_source("https://example.test/live.m3u8"),
            HLS_INGEST_NO_PACKET_STALL_TIMEOUT_MS
        );
        assert_eq!(
            input_stall_timeout_ms_for_source("https://example.test/live.ts"),
            INGEST_NO_PACKET_STALL_TIMEOUT_MS
        );
    }

    #[test]
    fn local_tcp_listen_source_uses_push_open_timeout() {
        assert!(local_tcp_listen_source("tcp://127.0.0.1:20080?listen=1"));
        assert!(local_tcp_listen_source(
            "TCP://127.0.0.1:20080?timeout=5000&listen=1"
        ));
        assert!(!local_tcp_listen_source("tcp://127.0.0.1:20080"));
        assert!(!local_tcp_listen_source(
            "rtsp://127.0.0.1:8554/live?listen=1"
        ));

        assert_eq!(
            input_open_timeout_ms_for_source("tcp://127.0.0.1:20080?listen=1"),
            PUSH_LISTENER_NO_PACKET_OPEN_TIMEOUT_MS
        );
        assert_eq!(
            input_open_timeout_ms_for_source("rtsp://example.test/live"),
            INGEST_NO_PACKET_OPEN_TIMEOUT_MS
        );
    }

    #[test]
    fn hls_http_input_options_use_live_playlist_retries() {
        let mut options = Dictionary::new();
        configure_http_input_options(&mut options, true);

        assert_eq!(options.get("live_start_index"), Some(HLS_LIVE_START_INDEX));
        assert_eq!(options.get("max_reload"), Some(HLS_MAX_RELOAD));
        assert_eq!(
            options.get("m3u8_hold_counters"),
            Some(HLS_M3U8_HOLD_COUNTERS)
        );
        assert_eq!(options.get("seg_max_retry"), Some(HLS_SEG_MAX_RETRY));
        assert_eq!(options.get("http_seekable"), Some("0"));
        assert_eq!(options.get("reconnect_at_eof"), None);
        assert_eq!(options.get("reconnect_streamed"), None);
    }

    #[test]
    fn rtsp_input_options_use_explicit_tcp_transport() {
        let config = ingest_config("rtsp://example.test/live", true);

        let options = input_options_for_config(&config);

        assert_eq!(options.get("rtsp_transport"), Some("tcp"));
        assert_eq!(options.get("stimeout"), Some(RTSP_IO_TIMEOUT_US));
        assert_eq!(options.get("rw_timeout"), Some(RTSP_IO_TIMEOUT_US));
    }

    #[test]
    fn retryable_ingest_failure_accepts_network_input_failures() {
        let config = ingest_config("rtsp://example.test/live", true);

        assert!(retryable_ingest_failure(
            &config,
            "input_open_failed:Connection refused"
        ));
        assert!(retryable_ingest_failure(
            &config,
            "primary_failed:input_open_failed:Network is unreachable;fallback_failed:input_watchdog_timeout"
        ));
        assert!(retryable_ingest_failure(&config, "input_eof"));
        assert!(!retryable_ingest_failure(
            &config,
            "write_header_failed:Invalid argument"
        ));
    }

    #[test]
    fn lossy_udp_eio_retry_ignores_native_watchdog_timeout() {
        let config = ingest_config("udp://233.166.192.90:1234", true);
        let shared = shared_state(&config);
        let now_ms = unix_epoch_ms();

        shared.stats.started_unix_ms.store(
            now_ms.saturating_sub(INGEST_NO_PACKET_OPEN_TIMEOUT_MS + 5_000),
            Ordering::Relaxed,
        );
        shared.input_watchdog_reset_unix_ms.store(
            now_ms.saturating_sub(INGEST_NO_PACKET_OPEN_TIMEOUT_MS + 5_000),
            Ordering::Relaxed,
        );

        let error = ffmpeg::Error::Other {
            errno: ffi::AVERROR(libc::EIO),
        };

        assert!(config.lossy_input);
        assert!(input_watchdog_timed_out(&shared, now_ms));
        assert!(retry_recoverable_lossy_input_read_error(
            &config, &shared, &error
        ));
        assert!(!input_watchdog_aborted(&shared));
    }

    #[test]
    fn lossy_udp_eof_retries_until_explicit_stop() {
        let config = ingest_config("udp://233.166.192.90:1234", true);
        let shared = shared_state(&config);

        assert!(retry_recoverable_lossy_input_eof(&config, &shared));

        shared.stop.store(true, Ordering::Relaxed);
        assert!(!retry_recoverable_lossy_input_eof(&config, &shared));
    }

    #[test]
    fn retryable_ingest_failure_rejects_non_network_input_sources() {
        let config = ingest_config("/tmp/local.mp4", true);

        assert!(!retryable_ingest_failure(
            &config,
            "input_open_failed:No such file or directory"
        ));
    }

    #[test]
    fn retryable_ingest_failure_accepts_looped_video_file_eof() {
        let mut config = ingest_config("/tmp/loop.mp4", true);
        config.source_type = "video_file".to_string();

        assert!(retryable_ingest_failure(&config, "video_file_eof"));
        assert_eq!(ingest_reconnect_delay_ms(&config, "video_file_eof", 10), 0);
    }

    #[test]
    fn ingest_reconnect_delay_backs_off_to_max_with_jitter() {
        let config = ingest_config("rtsp://example.test/live", true);

        let first = ingest_reconnect_delay_ms(&config, "input_open_failed:refused", 1);
        let later = ingest_reconnect_delay_ms(&config, "input_open_failed:refused", 8);

        assert!(first >= INGEST_RECONNECT_BASE_DELAY_MS);
        assert!(first <= INGEST_RECONNECT_BASE_DELAY_MS + INGEST_RECONNECT_JITTER_MAX_MS);
        assert!(later > first);
        assert!(later <= INGEST_RECONNECT_BACKOFF_MAX_MS + INGEST_RECONNECT_JITTER_MAX_MS);
    }

    #[test]
    fn rtsp_input_options_can_force_udp_transport() {
        let config = ingest_config("rtsp://example.test/live", false);

        let options = input_options_for_config(&config);

        assert_eq!(options.get("rtsp_transport"), Some("udp"));
        assert_eq!(options.get("stimeout"), Some(RTSP_IO_TIMEOUT_US));
        assert_eq!(options.get("rw_timeout"), Some(RTSP_IO_TIMEOUT_US));
    }

    #[test]
    fn rtsp_input_options_can_be_extended_from_env_values() {
        let mut options = Dictionary::new();
        apply_rtsp_input_options_from_lookup(&mut options, |name| match name {
            "SESAME_DVR_FFMPEG_NIF_RTSP_BUFFER_SIZE" => Some(" 1048576 ".to_string()),
            "SESAME_DVR_FFMPEG_NIF_RTSP_RECV_BUFFER_SIZE" => Some("2097152".to_string()),
            "SESAME_DVR_FFMPEG_NIF_RTSP_TCP_NODELAY" => Some("1".to_string()),
            "SESAME_DVR_FFMPEG_NIF_RTSP_MAX_DELAY_US" => Some("500000".to_string()),
            "SESAME_DVR_FFMPEG_NIF_RTSP_REORDER_QUEUE_SIZE" => Some("".to_string()),
            "SESAME_DVR_FFMPEG_NIF_RTSP_FFLAGS" => Some(" nobuffer ".to_string()),
            _ => None,
        });

        assert_eq!(options.get("buffer_size"), Some("1048576"));
        assert_eq!(options.get("recv_buffer_size"), Some("2097152"));
        assert_eq!(options.get("tcp_nodelay"), Some("1"));
        assert_eq!(options.get("max_delay"), Some("500000"));
        assert_eq!(options.get("fflags"), Some("nobuffer"));
        assert_eq!(options.get("reorder_queue_size"), None);
    }

    #[test]
    fn non_rtsp_input_options_do_not_set_rtsp_transport() {
        let config = ingest_config("https://example.test/live.m3u8", true);

        let options = input_options_for_config(&config);

        assert_eq!(options.get("rtsp_transport"), None);
    }

    #[test]
    fn rtsp_input_options_disable_audio_media_when_not_copying_audio() {
        let mut config = ingest_config("rtsp://example.test/live", true);
        config.copy_audio = false;

        let options = input_options_for_config(&config);

        assert_eq!(options.get("allowed_media_types"), Some("video"));
    }

    #[test]
    fn rtsp_input_options_snapshot_matches_effective_rtsp_options() {
        let mut config = ingest_config("rtsp://example.test/live", true);
        config.copy_audio = false;

        let snapshot = input_options_snapshot_for_config(&config);

        assert!(snapshot.contains(&("rtsp_transport".to_string(), "tcp".to_string())));
        assert!(snapshot.contains(&("stimeout".to_string(), RTSP_IO_TIMEOUT_US.to_string())));
        assert!(snapshot.contains(&("rw_timeout".to_string(), RTSP_IO_TIMEOUT_US.to_string())));
        assert!(snapshot.contains(&("allowed_media_types".to_string(), "video".to_string())));
    }

    #[test]
    fn rtsp_input_options_keep_audio_media_when_copying_audio() {
        let mut config = ingest_config("rtsp://example.test/live", true);
        config.copy_audio = true;

        let options = input_options_for_config(&config);

        assert_eq!(options.get("allowed_media_types"), None);
    }

    #[test]
    fn hls_input_discards_audio_codecs_that_are_not_fmp4_copy_safe() {
        let mut config = ingest_config("https://example.test/live.m3u8", true);
        config.copy_audio = true;
        config.audio_codec = AudioCodecMode::Copy;

        assert!(discard_audio_stream_for_config(&config, codec::Id::MP2));
        assert!(discard_audio_stream_for_config(&config, codec::Id::MP3));
        assert!(!discard_audio_stream_for_config(&config, codec::Id::AAC));
    }

    #[test]
    fn hls_input_keeps_audio_for_aac_transcode() {
        let mut config = ingest_config("https://example.test/live.m3u8", true);
        config.copy_audio = true;
        config.audio_codec = AudioCodecMode::Aac;

        assert!(!discard_audio_stream_for_config(&config, codec::Id::MP2));
        assert!(!discard_audio_stream_for_config(&config, codec::Id::MP3));
        assert!(!discard_audio_stream_for_config(&config, codec::Id::AAC));
    }

    #[test]
    fn input_discards_audio_when_disabled() {
        let mut config = ingest_config("https://example.test/live.m3u8", true);
        config.copy_audio = false;

        assert!(discard_audio_stream_for_config(&config, codec::Id::AAC));
    }

    #[test]
    fn packet_size_bucket_index_uses_expected_boundaries() {
        assert_eq!(packet_size_bucket_index(0), 0);
        assert_eq!(packet_size_bucket_index(512), 0);
        assert_eq!(packet_size_bucket_index(513), 1);
        assert_eq!(packet_size_bucket_index(1024), 1);
        assert_eq!(packet_size_bucket_index(4097), 3);
        assert_eq!(packet_size_bucket_index(65_536), 4);
        assert_eq!(packet_size_bucket_index(65_537), 5);
    }

    #[test]
    fn continuous_network_source_detects_live_protocols() {
        assert!(continuous_network_source(&ingest_config(
            "https://example.test/live.ts",
            false,
        )));
        assert!(continuous_network_source(&ingest_config(
            "rtsps://example.test/live",
            false,
        )));
        assert!(continuous_network_source(&ingest_config(
            "srt://0.0.0.0:10080?mode=listener",
            false,
        )));
        assert!(continuous_network_source(&ingest_config(
            "tcp://127.0.0.1:20080?listen=1",
            false,
        )));
        assert!(!continuous_network_source(&ingest_config(
            "/var/dvr/live.ts",
            false,
        )));
    }

    #[test]
    fn video_file_input_source_strips_scheme_query_and_fragment() {
        let mut config = ingest_config("video:///var/dvr/static/cam.loop.mp4?v=123#tail", false);
        config.source_type = "video_file".to_string();

        assert_eq!(
            video_file_input_source(&config),
            "/var/dvr/static/cam.loop.mp4"
        );

        let config = ingest_config("/var/dvr/static/cam.loop.mp4?v=123", false);
        assert_eq!(
            video_file_input_source(&config),
            "/var/dvr/static/cam.loop.mp4?v=123"
        );
    }

    #[test]
    fn video_file_eof_restarts_ingest_loop() {
        let mut config = ingest_config("/var/dvr/static/cam.loop.mp4", false);
        config.source_type = "video_file".to_string();
        let shared = shared_state(&config);

        assert_eq!(
            input_eof_reason(&config, &shared).as_deref(),
            Some("video_file_eof")
        );
    }

    #[test]
    fn normalize_packet_timestamps_clamps_large_forward_gaps_for_ingest() {
        let plan = license_guard::IngestTimestampPlan {
            rtp_wrap: false,
            ..license_guard::IngestTimestampPlan::default()
        };
        let mut state = TimestampState::default();
        let mut first = Packet::empty();
        first.set_dts(Some(0));
        first.set_pts(Some(0));
        first.set_duration(10);

        normalize_packet_timestamps(&mut first, &mut state, &plan, true);

        let mut second = Packet::empty();
        second.set_dts(Some(1000));
        second.set_pts(Some(1010));
        second.set_duration(10);

        normalize_packet_timestamps(&mut second, &mut state, &plan, true);

        assert_eq!(second.dts(), Some(10));
        assert_eq!(second.pts(), Some(20));
    }

    #[test]
    fn normalize_packet_timestamps_preserves_archive_and_export_gaps_when_clamp_disabled() {
        let plan = license_guard::IngestTimestampPlan {
            rtp_wrap: false,
            ..license_guard::IngestTimestampPlan::default()
        };
        let mut state = TimestampState::default();
        let mut first = Packet::empty();
        first.set_dts(Some(0));
        first.set_pts(Some(0));
        first.set_duration(10);

        normalize_packet_timestamps(&mut first, &mut state, &plan, false);

        let mut second = Packet::empty();
        second.set_dts(Some(1000));
        second.set_pts(Some(1010));
        second.set_duration(10);

        normalize_packet_timestamps(&mut second, &mut state, &plan, false);

        assert_eq!(second.dts(), Some(1000));
        assert_eq!(second.pts(), Some(1010));
    }

    #[test]
    fn normalize_packet_timestamps_stitches_reset_by_frame_duration() {
        let plan = license_guard::IngestTimestampPlan {
            rtp_wrap: false,
            ..license_guard::IngestTimestampPlan::default()
        };
        let mut state = TimestampState::default();
        let mut first = Packet::empty();
        first.set_dts(Some(900));
        first.set_pts(Some(930));
        first.set_duration(30);

        normalize_packet_timestamps(&mut first, &mut state, &plan, false);

        let mut reset = Packet::empty();
        reset.set_dts(Some(0));
        reset.set_pts(Some(30));
        reset.set_duration(30);

        normalize_packet_timestamps(&mut reset, &mut state, &plan, false);

        assert_eq!(first.dts(), Some(0));
        assert_eq!(first.pts(), Some(30));
        assert_eq!(reset.dts(), Some(30));
        assert_eq!(reset.pts(), Some(60));
    }

    #[test]
    fn normalize_packet_timestamps_keeps_normal_frame_spacing() {
        let plan = license_guard::IngestTimestampPlan {
            rtp_wrap: false,
            ..license_guard::IngestTimestampPlan::default()
        };
        let mut state = TimestampState::default();
        let mut first = Packet::empty();
        first.set_dts(Some(0));
        first.set_pts(Some(0));
        first.set_duration(10);

        normalize_packet_timestamps(&mut first, &mut state, &plan, true);

        let mut second = Packet::empty();
        second.set_dts(Some(40));
        second.set_pts(Some(50));
        second.set_duration(10);

        normalize_packet_timestamps(&mut second, &mut state, &plan, true);

        assert_eq!(second.dts(), Some(40));
        assert_eq!(second.pts(), Some(50));
    }

    #[test]
    fn force_monotonic_direct_archive_timestamps_stitches_segment_overlap() {
        let mut state = TimestampState {
            last_dts: Some(154_579),
            last_duration: Some(40),
            ..TimestampState::default()
        };
        let mut packet = Packet::empty();
        packet.set_dts(Some(154_339));
        packet.set_pts(Some(154_339));
        packet.set_duration(40);

        force_monotonic_direct_archive_timestamps(&mut packet, &mut state, Some(154_579), None);

        assert_eq!(packet.dts(), Some(154_619));
        assert_eq!(packet.pts(), Some(154_619));
        assert_eq!(state.last_dts, Some(154_619));
        assert_eq!(state.last_duration, Some(40));
    }

    #[test]
    fn force_monotonic_direct_archive_timestamps_preserves_forward_gap() {
        let mut state = TimestampState {
            last_dts: Some(1_000),
            last_duration: Some(40),
            ..TimestampState::default()
        };
        let mut packet = Packet::empty();
        packet.set_dts(Some(1_160));
        packet.set_pts(Some(1_180));
        packet.set_duration(40);

        force_monotonic_direct_archive_timestamps(&mut packet, &mut state, Some(1_000), None);

        assert_eq!(packet.dts(), Some(1_160));
        assert_eq!(packet.pts(), Some(1_180));
        assert_eq!(state.last_dts, Some(1_160));
        assert_eq!(state.last_duration, Some(40));
    }

    #[test]
    fn force_monotonic_direct_archive_timestamps_clamps_large_forward_gap() {
        let mut state = TimestampState {
            last_dts: Some(1_000),
            last_duration: Some(40),
            ..TimestampState::default()
        };
        let mut packet = Packet::empty();
        packet.set_dts(Some(9_000));
        packet.set_pts(Some(9_020));
        packet.set_duration(40);

        force_monotonic_direct_archive_timestamps(&mut packet, &mut state, Some(1_000), None);

        assert_eq!(packet.dts(), Some(1_040));
        assert_eq!(packet.pts(), Some(1_060));
        assert_eq!(state.last_dts, Some(1_040));
        assert_eq!(state.last_duration, Some(40));
    }

    #[test]
    fn unwrap_dts_preserves_monotonic_timestamps_across_rtp_wrap() {
        let mut state = TimestampState::default();

        assert_eq!(
            unwrap_dts(RTP_TIMESTAMP_WRAP - 90, &mut state),
            RTP_TIMESTAMP_WRAP - 90
        );
        assert_eq!(unwrap_dts(120, &mut state), RTP_TIMESTAMP_WRAP + 120);
    }

    #[test]
    fn unwrap_dts_treats_large_forward_jump_as_wrapped_timestamp_window() {
        let mut state = TimestampState::default();

        assert_eq!(unwrap_dts(0, &mut state), 0);
        assert_eq!(unwrap_dts(RTP_TIMESTAMP_WRAP - 90, &mut state), -90);
    }

    #[test]
    fn unwrap_pts_uses_current_wrap_window() {
        assert_eq!(
            unwrap_pts(240, RTP_TIMESTAMP_WRAP, RTP_TIMESTAMP_WRAP + 120),
            RTP_TIMESTAMP_WRAP + 240
        );
    }

    #[test]
    fn avcc_packets_are_converted_to_annex_b_for_webrtc() {
        let data = [0, 0, 0, 2, 0x65, 0xaa, 0, 0, 0, 2, 0x41, 0xbb];

        assert_eq!(
            h264_sample_bytes(&data, &[], false).map(|bytes| bytes.to_vec()),
            Some(vec![0, 0, 0, 1, 0x65, 0xaa, 0, 0, 0, 1, 0x41, 0xbb])
        );
    }

    #[test]
    fn h264_keyframes_are_prefixed_with_avcc_parameter_sets() {
        let avcc = [
            1, 0x42, 0xe0, 0x1f, 0xff, 0xe1, 0, 2, 0x67, 0x42, 1, 0, 2, 0x68, 0xce,
        ];
        let parameter_sets = avcc_parameter_sets(&avcc);
        let sample = [0, 0, 0, 1, 0x65, 0xaa];

        assert_eq!(
            h264_sample_bytes(&sample, &parameter_sets, true).map(|bytes| bytes.to_vec()),
            Some(vec![
                0, 0, 0, 1, 0x67, 0x42, 0, 0, 0, 1, 0x68, 0xce, 0, 0, 0, 1, 0x65, 0xaa
            ])
        );
    }

    #[test]
    fn h264_packet_parameter_sets_build_avcc_for_header_probe() {
        let packet = [
            0, 0, 0, 1, 0x67, 0x42, 0xe0, 0x1f, 0xaa, 0xbb, 0, 0, 0, 1, 0x68, 0xce, 0x06, 0, 0, 0,
            1, 0x65, 0x88,
        ];
        let sets = h264_packet_parameter_sets(&packet);
        let avcc = h264_avcc_from_parameter_sets(&sets).unwrap();

        assert_eq!(
            avcc,
            vec![
                1, 0x42, 0xe0, 0x1f, 0xff, 0xe1, 0, 6, 0x67, 0x42, 0xe0, 0x1f, 0xaa, 0xbb, 1, 0, 3,
                0x68, 0xce, 0x06
            ]
        );
    }

    #[test]
    fn hevc_keyframe_parameter_sets_repair_short_hvcc_pps() {
        let hvcc = hex_bytes(
            "01214000000090000000000096f000fcfdf8f800000f03\
             a00001000440010c01\
             a10001000442010121\
             a2000100044401c0f7",
        );
        let full_pps = hex_bytes("4401c0f7c0e6d9");
        let packet = length_prefixed_sample(&[
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            full_pps.clone(),
            hex_bytes("2601aabbcc"),
        ]);
        let packet_sets = hevc_packet_parameter_sets(&packet);

        let repaired = match repair_hevc_hvcc_parameter_sets(&hvcc, &packet_sets).unwrap() {
            HevcExtradataRepair::Repaired(repaired) => repaired,
            HevcExtradataRepair::Unchanged => panic!("expected repaired hvcC"),
        };

        assert!(repaired.len() > hvcc.len());
        assert!(repaired
            .windows(full_pps.len())
            .any(|window| window == full_pps));
        assert!(!repaired
            .windows(6)
            .any(|window| window == [0, 4, 0x44, 0x01, 0xc0, 0xf7]));
    }

    #[test]
    fn hevc_hvcc_short_pps_needs_packet_repair() {
        let short_hvcc = hex_bytes(
            "01214000000090000000000096f000fcfdf8f800000f03\
             a00001001840010c01ffff214000000300900000030000030096250240\
             a10001002d420101214000000300900000030000030096a003c08010e59ebb91285cd404040410000003001000000300f080\
             a2000100044401c0f7",
        );
        let repaired_hvcc = hex_bytes(
            "01214000000090000000000096f000fcfdf8f800000f03\
             a00001001840010c01ffff214000000300900000030000030096250240\
             a10001002d420101214000000300900000030000030096a003c08010e59ebb91285cd404040410000003001000000300f080\
             a2000100074401c0f7c0e6d9",
        );

        assert!(hevc_extradata_needs_packet_repair(&short_hvcc));
        assert!(!hevc_extradata_needs_packet_repair(&repaired_hvcc));
    }

    #[test]
    fn hevc_annex_b_extradata_parameter_sets_repair_short_pps() {
        let full_pps = hex_bytes("4401c0f7c0e6d9");
        let annex_b = annex_b_sample(&[
            hex_bytes("40010c01ffff214000000300900000030000030096250240"),
            hex_bytes("420101214000000300900000030000030096a003c08010e59ebb91285cd404040410000003001000000300f080"),
            hex_bytes("4401c0f7"),
        ]);
        let packet = annex_b_sample(&[
            hex_bytes("40010c01ffff214000000300900000030000030096250240"),
            hex_bytes("420101214000000300900000030000030096a003c08010e59ebb91285cd404040410000003001000000300f080"),
            full_pps.clone(),
            hex_bytes("2601aabbcc"),
        ]);
        let packet_sets = hevc_packet_parameter_sets(&packet);

        let repaired = match repair_hevc_extradata_parameter_sets(&annex_b, &packet_sets).unwrap() {
            HevcExtradataRepair::Repaired(repaired) => repaired,
            HevcExtradataRepair::Unchanged => panic!("expected repaired Annex B extradata"),
        };

        assert!(hevc_extradata_needs_packet_repair(&annex_b));
        assert!(repaired
            .windows(full_pps.len())
            .any(|window| window == full_pps));
        assert!(!hevc_extradata_needs_packet_repair(&repaired));
    }

    #[test]
    fn hevc_packet_parameter_sets_parse_length_prefixed_samples() {
        let packet = length_prefixed_sample(&[
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            hex_bytes("4401c0f7c0e6d9"),
            hex_bytes("2601aabbcc"),
        ]);

        let sets = hevc_packet_parameter_sets(&packet);

        assert_eq!(
            sets.iter()
                .map(|(nal_type, _)| *nal_type)
                .collect::<Vec<_>>(),
            vec![32, 33, 34]
        );
    }

    #[test]
    fn hevc_packet_parameter_sets_parse_two_byte_length_prefixes() {
        let packet = length_prefixed_sample_with_size(
            &[
                hex_bytes("40010c01"),
                hex_bytes("42010121"),
                hex_bytes("4401c0f7c0e6d9"),
                hex_bytes("2601aabbcc"),
            ],
            2,
        );

        let sets = hevc_packet_parameter_sets(&packet);

        assert_eq!(
            sets.iter()
                .map(|(nal_type, _)| *nal_type)
                .collect::<Vec<_>>(),
            vec![32, 33, 34]
        );
    }

    #[test]
    fn hevc_keyframes_are_prefixed_with_hvcc_parameter_sets() {
        let parameter_sets = vec![
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            hex_bytes("4401c0f7"),
        ];
        let sample = length_prefixed_sample(&[hex_bytes("2601aabbcc")]);

        assert_eq!(
            hevc_sample_bytes(&sample, &parameter_sets, true).map(|bytes| bytes.to_vec()),
            Some(hex_bytes(
                "0000000140010c01\
                 0000000142010121\
                 000000014401c0f7\
                 000000012601aabbcc"
            ))
        );
    }

    #[test]
    fn hevc_keyframes_do_not_duplicate_existing_parameter_sets() {
        let parameter_sets = vec![
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            hex_bytes("4401c0f7"),
        ];
        let sample = length_prefixed_sample(&[
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            hex_bytes("4401c0f7"),
            hex_bytes("2601aabbcc"),
        ]);

        assert_eq!(
            hevc_sample_bytes(&sample, &parameter_sets, true).map(|bytes| bytes.to_vec()),
            Some(hex_bytes(
                "0000000140010c01\
                 0000000142010121\
                 000000014401c0f7\
                 000000012601aabbcc"
            ))
        );
    }

    #[test]
    fn hevc_keyframes_with_partial_parameter_sets_are_prefixed() {
        let parameter_sets = vec![
            hex_bytes("40010c01"),
            hex_bytes("42010121"),
            hex_bytes("4401c0f7"),
        ];
        let sample = length_prefixed_sample(&[hex_bytes("40010c01"), hex_bytes("2601aabbcc")]);

        assert_eq!(
            hevc_sample_bytes(&sample, &parameter_sets, true).map(|bytes| bytes.to_vec()),
            Some(hex_bytes(
                "0000000140010c01\
                 0000000142010121\
                 000000014401c0f7\
                 0000000140010c01\
                 000000012601aabbcc"
            ))
        );
    }

    fn length_prefixed_sample(nals: &[Vec<u8>]) -> Vec<u8> {
        length_prefixed_sample_with_size(nals, 4)
    }

    fn length_prefixed_sample_with_size(nals: &[Vec<u8>], length_size: usize) -> Vec<u8> {
        let mut sample = Vec::new();

        for nal in nals {
            let len = (nal.len() as u32).to_be_bytes();
            sample.extend_from_slice(&len[4 - length_size..]);
            sample.extend_from_slice(nal);
        }

        sample
    }

    fn annex_b_sample(nals: &[Vec<u8>]) -> Vec<u8> {
        let mut sample = Vec::new();

        for nal in nals {
            sample.extend_from_slice(&[0, 0, 0, 1]);
            sample.extend_from_slice(nal);
        }

        sample
    }

    fn hex_bytes(value: &str) -> Vec<u8> {
        let clean = value
            .chars()
            .filter(|character| !character.is_whitespace())
            .collect::<String>();

        assert_eq!(clean.len() % 2, 0);

        (0..clean.len())
            .step_by(2)
            .map(|index| u8::from_str_radix(&clean[index..index + 2], 16).unwrap())
            .collect()
    }

    fn ingest_config(source: &str, rtsp_transport_tcp: bool) -> IngestConfig {
        let rtsp_transport = if rtsp_transport_tcp {
            RtspTransport::Tcp
        } else {
            RtspTransport::Udp
        };

        IngestConfig {
            camera_name: "test".to_string(),
            source: source.to_string(),
            source_type: "direct".to_string(),
            fallback_source: None,
            lossy_input: config_has_lossy_input(source, None, rtsp_transport),
            playlist_path: "/tmp/test.m3u8".to_string(),
            segment_pattern: "/tmp/test-%03d.fmp4".to_string(),
            init_filename: "init.mp4".to_string(),
            segment_duration: 4.0,
            rtsp_transport,
            input_options_snapshot: Vec::new(),
            copy_audio: false,
            webrtc_fast_start: false,
            audio_codec: AudioCodecMode::Copy,
            direct_video_timeline_repair_mode_override: None,
            output_mode: IngestOutputMode::HlsFmp4Fragments,
            archive_target_plan: shared_archive_target_plan(None),
            target_request_pid: None,
            commit_event_pid: None,
            timestamp_plan: license_guard::IngestTimestampPlan::default(),
        }
    }

    fn shared_state(config: &IngestConfig) -> SharedState {
        SharedState {
            stop: AtomicBool::new(false),
            input_watchdog_abort: AtomicBool::new(false),
            input_watchdog_reset_unix_ms: AtomicU64::new(unix_epoch_ms()),
            input_open_timeout_ms: input_open_timeout_ms_for_config(config),
            input_stall_timeout_ms: input_stall_timeout_ms_for_config(config),
            archive_parent_dir: Mutex::new(None),
            archive_target_plan: Arc::clone(&config.archive_target_plan),
            status: Mutex::new(IngestStatus::Running),
            metadata: Mutex::new(None),
            stats: IngestStats::new(
                config.camera_name.clone(),
                "test-thread".to_string(),
                config.copy_audio,
                config.webrtc_fast_start,
                config.audio_codec,
                config.rtsp_transport,
                rtsp_source(&config.source),
                config.lossy_input,
                input_options_snapshot_for_config(config),
                config.fallback_source.is_some(),
                config.output_mode,
                config.direct_video_timeline_repair_mode_override,
                &config.timestamp_plan,
                archive_target_plan_enabled(&config.archive_target_plan),
            ),
        }
    }

    #[test]
    fn direct_archive_jitter_boundary_skips_to_next_phase() {
        assert_eq!(
            direct_archive_next_segment_boundary_ms(1_500, 8_000, 2_000),
            2_000
        );
        assert_eq!(
            direct_archive_next_segment_boundary_ms(2_000, 8_000, 2_000),
            2_000
        );
        assert_eq!(
            direct_archive_next_segment_boundary_ms(2_500, 8_000, 2_000),
            10_000
        );
    }

    #[test]
    fn direct_archive_camera_jitter_is_stable_and_bounded() {
        let first = direct_archive_camera_jitter_ms("camera-a", 8_000);
        let second = direct_archive_camera_jitter_ms("camera-a", 8_000);

        assert_eq!(first, second);
        assert!(first < 8_000);
        assert_eq!(direct_archive_camera_jitter_ms("camera-a", 0), 0);
    }

    #[test]
    fn direct_archive_rotate_delay_aligns_without_tiny_segments() {
        assert_eq!(
            direct_archive_segment_rotate_delay_ms(1_500, 8_000, 2_000),
            8_500
        );
        assert_eq!(
            direct_archive_segment_rotate_delay_ms(2_100, 8_000, 2_000),
            7_900
        );
        assert_eq!(
            direct_archive_segment_rotate_delay_ms(6_000, 8_000, 2_000),
            4_000
        );
        assert_eq!(
            direct_archive_segment_rotate_delay_ms(6_001, 8_000, 2_000),
            11_999
        );
    }
}

rustler::init!("Elixir.SesameDvr.Native.FFmpegIngest", load = load);
