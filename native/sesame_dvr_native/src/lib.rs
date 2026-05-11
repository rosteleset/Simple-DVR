#![allow(non_local_definitions)]

use ffmpeg::{
    codec, codec::packet::Mut as PacketMut, color, encoder, ffi, format, frame, log, media,
    software, Dictionary, Packet, Rational, Rescale,
};
use ffmpeg_next as ffmpeg;
use once_cell::sync::Lazy;
use rustler::types::tuple;
use rustler::{Atom, Encoder, Env, Error, LocalPid, NifResult, OwnedEnv, ResourceArc, Term};
use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::fs;
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, AtomicUsize, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Mutex, Weak};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

mod hls_playlist;
mod license_guard;
mod segment_index;
mod webrtc_live;

const HLS_LIST_SIZE: &str = "120";
const NIF_THREAD_STACK_SIZE: usize = 1024 * 1024;
const RTSP_IO_TIMEOUT_US: &str = "15000000";
const HTTP_IO_TIMEOUT_US: &str = "15000000";
const HTTP_RECONNECT_DELAY_MAX_SECONDS: &str = "5";
const HTTP_RECONNECT_DELAY_TOTAL_MAX_SECONDS: &str = "30";
const RTP_TIMESTAMP_WRAP: i64 = 1_i64 << 32;
const RTP_TIMESTAMP_WRAP_THRESHOLD: i64 = 1_i64 << 31;
const TIMESTAMP_GAP_CLAMP_MULTIPLIER: i64 = 5;
const DIRECT_ARCHIVE_MP4_MOVFLAGS: &str =
    "+frag_keyframe+empty_moov+default_base_moof+skip_trailer";
const HEVC_HEADER_REPAIR_MAX_PACKETS: usize = 8192;
const HEVC_HEADER_REPAIR_MAX_WAIT: Duration = Duration::from_secs(35);
const INGEST_NO_PACKET_OPEN_TIMEOUT_MS: u64 = 15_000;
const INGEST_NO_PACKET_STALL_TIMEOUT_MS: u64 = 30_000;
const HEVC_NAL_VPS: u8 = 32;
const HEVC_NAL_SPS: u8 = 33;
const HEVC_NAL_PPS: u8 = 34;

static ACTIVE_INGEST_SESSIONS: AtomicUsize = AtomicUsize::new(0);
static INGEST_THREAD_REGISTRY: Lazy<Mutex<HashMap<i64, Weak<SharedState>>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static ARCHIVE_TARGET_REQUEST_ID: AtomicU64 = AtomicU64::new(1);
static ARCHIVE_TARGET_REQUESTS: Lazy<
    Mutex<HashMap<u64, SyncSender<Result<ArchiveTarget, String>>>>,
> = Lazy::new(|| Mutex::new(HashMap::new()));

#[derive(Clone, Copy)]
enum IngestOutputMode {
    HlsFmp4Fragments,
    ArchiveFmp4Segments,
    ArchiveFmp4Direct,
}

impl IngestOutputMode {
    fn from_name(value: &str) -> Option<Self> {
        match value {
            "" | "hls_fmp4_fragments" => Some(Self::HlsFmp4Fragments),
            "archive_fmp4_segments" => Some(Self::ArchiveFmp4Segments),
            "archive_fmp4_direct" => Some(Self::ArchiveFmp4Direct),
            _ => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::HlsFmp4Fragments => "hls_fmp4_fragments",
            Self::ArchiveFmp4Segments => "archive_fmp4_segments",
            Self::ArchiveFmp4Direct => "archive_fmp4_direct",
        }
    }
}

mod atoms {
    rustler::atoms! {
        ok,
        error,
        feature_disabled,
        running,
        stopped,
        failed,
        sesame_dvr_archive_target_request,
        sesame_dvr_archive_segment_committed
    }
}

#[derive(Clone)]
struct IngestConfig {
    camera_name: String,
    source: String,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport_tcp: bool,
    copy_audio: bool,
    output_mode: IngestOutputMode,
    target_request_pid: Option<LocalPid>,
    timestamp_plan: license_guard::IngestTimestampPlan,
}

#[derive(Clone)]
struct ArchiveTarget {
    volume_id: String,
    tmp_path: String,
    segment_path: String,
    relative: String,
    hour_key: String,
}

struct OutputStreamTemplate {
    mapped: usize,
    codec_id: codec::Id,
    parameters: codec::Parameters,
}

struct DirectArchiveSegment {
    target: ArchiveTarget,
    octx: format::context::Output,
    pending_packets: Vec<Option<ffmpeg::Packet>>,
    timestamp_states: Vec<TimestampState>,
    opened_at: Instant,
    started_unix_ms: u64,
    duration_seconds: f64,
}

struct SharedState {
    stop: AtomicBool,
    input_watchdog_abort: AtomicBool,
    status: Mutex<IngestStatus>,
    metadata: Mutex<Option<IngestMetadata>>,
    stats: IngestStats,
}

#[derive(Clone)]
enum IngestStatus {
    Running,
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
    output_mode: String,
    timestamp_plan_key: String,
    timestamp_anchor_backed: bool,
    timestamp_normalize: bool,
    packets_total: AtomicU64,
    video_packets: AtomicU64,
    audio_packets: AtomicU64,
    skipped_packets: AtomicU64,
    input_open_ns: AtomicU64,
    output_setup_ns: AtomicU64,
    write_header_ns: AtomicU64,
    input_read_ns: AtomicU64,
    timestamp_normalize_ns: AtomicU64,
    write_packet_ns: AtomicU64,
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
        output_mode: IngestOutputMode,
        timestamp_plan: &license_guard::IngestTimestampPlan,
    ) -> Self {
        Self {
            camera_name,
            thread_name,
            native_thread_id: AtomicI64::new(0),
            copy_audio,
            output_mode: output_mode.as_str().to_string(),
            timestamp_plan_key: timestamp_plan.plan_key.clone(),
            timestamp_anchor_backed: timestamp_plan.anchor_backed,
            timestamp_normalize: timestamp_plan.timestamp_normalize,
            packets_total: AtomicU64::new(0),
            video_packets: AtomicU64::new(0),
            audio_packets: AtomicU64::new(0),
            skipped_packets: AtomicU64::new(0),
            input_open_ns: AtomicU64::new(0),
            output_setup_ns: AtomicU64::new(0),
            write_header_ns: AtomicU64::new(0),
            input_read_ns: AtomicU64::new(0),
            timestamp_normalize_ns: AtomicU64::new(0),
            write_packet_ns: AtomicU64::new(0),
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
    h264_parameter_sets: Vec<Vec<u8>>,
    hevc_parameter_sets: Vec<Vec<u8>>,
}

struct BufferedPacket {
    ist_index: usize,
    packet: ffmpeg::Packet,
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
}

impl BitstreamFilter {
    fn aac_adtstoasc(parameters: &codec::Parameters, time_base: Rational) -> Result<Self, String> {
        unsafe {
            let name = CStr::from_bytes_with_nul(b"aac_adtstoasc\0")
                .map_err(|_| "aac_bsf_name_invalid".to_string())?;
            let filter = av_bsf_get_by_name(name.as_ptr());

            if filter.is_null() {
                return Err("aac_adtstoasc_bsf_not_found".to_string());
            }

            let mut ctx = std::ptr::null_mut();
            let alloc_result = av_bsf_alloc(filter, &mut ctx);

            if alloc_result < 0 {
                return Err(format_av_error("aac_bsf_alloc_failed", alloc_result));
            }

            if ctx.is_null() {
                return Err("aac_bsf_alloc_returned_null".to_string());
            }

            let copy_result = ffi::avcodec_parameters_copy((*ctx).par_in, parameters.as_ptr());

            if copy_result < 0 {
                av_bsf_free(&mut ctx);
                return Err(format_av_error(
                    "aac_bsf_parameters_copy_failed",
                    copy_result,
                ));
            }

            (*ctx).time_base_in = time_base.into();

            let init_result = av_bsf_init(ctx);

            if init_result < 0 {
                av_bsf_free(&mut ctx);
                return Err(format_av_error("aac_bsf_init_failed", init_result));
            }

            Ok(Self { ctx })
        }
    }

    fn output_parameters(&self) -> Result<codec::Parameters, String> {
        unsafe {
            let mut parameters = codec::Parameters::new();
            let copy_result =
                ffi::avcodec_parameters_copy(parameters.as_mut_ptr(), (*self.ctx).par_out);

            if copy_result < 0 {
                return Err(format_av_error(
                    "aac_bsf_output_parameters_copy_failed",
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
                return Err(format_av_error("aac_bsf_send_packet_failed", send_result));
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
                    "aac_bsf_receive_packet_failed",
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

static FFMPEG_INIT: Lazy<Result<(), String>> = Lazy::new(|| {
    ffmpeg::init().map_err(|e| format!("ffmpeg_init_failed:{e}"))?;
    ffmpeg::format::network::init();
    log::set_level(log::Level::Warning);
    Ok(())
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
    let _ = rustler::resource!(IngestResource, env);
    segment_index::register_resources(env);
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
fn nif_start<'a>(
    env: Env<'a>,
    camera_name: String,
    source: String,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport_tcp: bool,
    copy_audio: bool,
    output_mode: String,
    target_request_pid: Option<LocalPid>,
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

    let config = IngestConfig {
        camera_name: camera_name.clone(),
        source,
        playlist_path,
        segment_pattern,
        init_filename,
        segment_duration: if segment_duration.is_finite() && segment_duration > 0.0 {
            segment_duration
        } else {
            4.0
        },
        rtsp_transport_tcp,
        copy_audio,
        output_mode,
        target_request_pid,
        timestamp_plan,
    };

    let shared = Arc::new(SharedState {
        stop: AtomicBool::new(false),
        input_watchdog_abort: AtomicBool::new(false),
        status: Mutex::new(IngestStatus::Running),
        metadata: Mutex::new(None),
        stats: IngestStats::new(
            camera_name,
            thread_name.clone(),
            config.copy_audio,
            config.output_mode,
            &config.timestamp_plan,
        ),
    });

    let thread_shared = Arc::clone(&shared);
    let handle = thread::Builder::new()
        .name(thread_name)
        .stack_size(NIF_THREAD_STACK_SIZE)
        .spawn(move || {
            let thread_id = native_thread_id();
            thread_shared
                .stats
                .native_thread_id
                .store(thread_id, Ordering::Relaxed);
            register_ingest_thread(thread_id, &thread_shared);

            let result = run_ingest(config, Arc::clone(&thread_shared));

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
fn nif_webrtc_whep_offer(
    camera_name: String,
    offer_sdp: String,
    video_codec: String,
    audio_codec: String,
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

    match webrtc_live::whep_offer(camera_name, offer_sdp, codec, audio_codec, sample_plan) {
        Ok(answer) => Ok((atoms::ok(), answer.session_id, answer.answer_sdp)),
        Err(reason) => Ok((atoms::error(), String::new(), reason)),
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
fn nif_ingest_threads() -> Vec<(i64, String, String, String)> {
    ingest_thread_snapshots()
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
        IngestStatus::Stopped => (atoms::stopped(), String::new()),
        IngestStatus::Failed(reason) => (atoms::failed(), reason),
    }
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
        .map_put("outputMode", stats.output_mode.clone())?
        .map_put("timestampPlanKey", stats.timestamp_plan_key.clone())?
        .map_put("timestampAnchorBacked", stats.timestamp_anchor_backed)?
        .map_put("timestampNormalize", stats.timestamp_normalize)?
        .map_put("packetsTotal", stats.packets_total.load(Ordering::Relaxed))?
        .map_put("videoPackets", stats.video_packets.load(Ordering::Relaxed))?
        .map_put("audioPackets", stats.audio_packets.load(Ordering::Relaxed))?
        .map_put(
            "skippedPackets",
            stats.skipped_packets.load(Ordering::Relaxed),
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
            "timestampNormalizeNs",
            stats.timestamp_normalize_ns.load(Ordering::Relaxed),
        )?
        .map_put(
            "writePacketNs",
            stats.write_packet_ns.load(Ordering::Relaxed),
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
    reason: String,
) -> Atom {
    let sender = ARCHIVE_TARGET_REQUESTS
        .lock()
        .ok()
        .and_then(|mut requests| requests.remove(&request_id));

    if let Some(sender) = sender {
        let result = if ok {
            Ok(ArchiveTarget {
                volume_id,
                tmp_path,
                segment_path,
                relative,
                hour_key,
            })
        } else {
            Err(reason)
        };

        let _ = sender.send(result);
    }

    atoms::ok()
}

fn request_archive_target(
    config: &IngestConfig,
    unix_ms: u64,
    timeout: Duration,
) -> Result<ArchiveTarget, String> {
    let Some(pid) = config.target_request_pid else {
        return Err("archive_target_request_pid_not_configured".to_string());
    };

    let request_id = ARCHIVE_TARGET_REQUEST_ID.fetch_add(1, Ordering::Relaxed);
    let (sender, receiver) = mpsc::sync_channel(1);

    {
        let mut requests = ARCHIVE_TARGET_REQUESTS
            .lock()
            .map_err(|_| "archive_target_request_lock_poisoned".to_string())?;
        requests.insert(request_id, sender);
    }

    let send_result = {
        let mut env = OwnedEnv::new();
        let camera_name = config.camera_name.clone();

        env.send_and_clear(&pid, |env| {
            (
                atoms::sesame_dvr_archive_target_request(),
                request_id,
                camera_name,
                unix_ms,
            )
                .encode(env)
        })
    };

    if send_result.is_err() {
        remove_archive_target_request(request_id);
        return Err("archive_target_request_send_failed".to_string());
    }

    match receiver.recv_timeout(timeout) {
        Ok(result) => result,
        Err(_timeout) => {
            remove_archive_target_request(request_id);
            Err("archive_target_request_timeout".to_string())
        }
    }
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
) {
    let Some(pid) = config.target_request_pid else {
        return;
    };

    let mut env = OwnedEnv::new();
    let camera_name = config.camera_name.clone();
    let volume_id = target.volume_id.clone();
    let segment_path = target.segment_path.clone();
    let relative = target.relative.clone();
    let hour_key = target.hour_key.clone();

    let _ = env.send_and_clear(&pid, |env| {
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
            ],
        )
    });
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

    match export_mp4(&input_url, &output_path, &timestamp_plan) {
        Ok(()) => Ok(atoms::ok().encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn nif_export_jpeg<'a>(
    env: Env<'a>,
    input_url: String,
    output_path: String,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_any(&["jpeg_preview", "archive"]) {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    if let Err(e) = &*FFMPEG_INIT {
        return Ok((atoms::error(), e.clone()).encode(env));
    }

    match export_jpeg(&input_url, &output_path) {
        Ok(()) => Ok(atoms::ok().encode(env)),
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

extern "C" fn ingest_interrupt_callback(opaque: *mut libc::c_void) -> libc::c_int {
    if opaque.is_null() {
        return 0;
    }

    let shared = unsafe { &*(opaque as *const SharedState) };
    if shared.stop.load(Ordering::Relaxed) {
        return 1;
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
    if last_packet_ms == 0 {
        let started_ms = shared.stats.started_unix_ms.load(Ordering::Relaxed);
        return started_ms > 0
            && now_ms.saturating_sub(started_ms) > INGEST_NO_PACKET_OPEN_TIMEOUT_MS;
    }

    now_ms.saturating_sub(last_packet_ms) > INGEST_NO_PACKET_STALL_TIMEOUT_MS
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
    } else if continuous_network_source(config) {
        Some("input_eof".to_string())
    } else {
        None
    }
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

fn configure_http_input_options(options: &mut Dictionary) {
    options.set("rw_timeout", HTTP_IO_TIMEOUT_US);
    options.set("reconnect", "1");
    options.set("reconnect_at_eof", "1");
    options.set("reconnect_on_network_error", "1");
    options.set("reconnect_on_http_error", "4xx,5xx");
    options.set("reconnect_streamed", "1");
    options.set("reconnect_delay_max", HTTP_RECONNECT_DELAY_MAX_SECONDS);
    options.set(
        "reconnect_delay_total_max",
        HTTP_RECONNECT_DELAY_TOTAL_MAX_SECONDS,
    );
}

fn http_source(source: &str) -> bool {
    source_has_scheme(source, "http://") || source_has_scheme(source, "https://")
}

fn rtsp_source(source: &str) -> bool {
    source_has_scheme(source, "rtsp://") || source_has_scheme(source, "rtsps://")
}

fn continuous_network_source(config: &IngestConfig) -> bool {
    http_source(&config.source) || config.rtsp_transport_tcp || rtsp_source(&config.source)
}

fn source_has_scheme(source: &str, scheme: &str) -> bool {
    source
        .get(..scheme.len())
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(scheme))
}

fn input_with_dictionary_interrupt(
    source: &str,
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

        let source = CString::new(source).map_err(|_| ffmpeg::Error::InvalidData)?;
        let mut opts = options.disown();
        let res = ffi::avformat_open_input(&mut ps, source.as_ptr(), ptr::null_mut(), &mut opts);

        Dictionary::own(opts);

        match res {
            0 => match ffi::avformat_find_stream_info(ps, ptr::null_mut()) {
                r if r >= 0 => Ok(format::context::Input::wrap(ps)),
                e => {
                    ffi::avformat_close_input(&mut ps);
                    Err(ffmpeg::Error::from(e))
                }
            },
            e => Err(ffmpeg::Error::from(e)),
        }
    }
}

fn run_ingest(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String> {
    let mut input_options = Dictionary::new();

    if config.rtsp_transport_tcp {
        input_options.set("rtsp_transport", "tcp");
        input_options.set("stimeout", RTSP_IO_TIMEOUT_US);
        input_options.set("rw_timeout", RTSP_IO_TIMEOUT_US);
    }

    if http_source(&config.source) {
        configure_http_input_options(&mut input_options);
    }

    let input_open_start = Instant::now();
    let mut ictx = input_with_dictionary_interrupt(&config.source, input_options, &shared)
        .map_err(|e| {
            if input_watchdog_aborted(&shared) {
                "input_watchdog_timeout".to_string()
            } else {
                format!("input_open_failed:{e}")
            }
        })?;
    add_elapsed_ns(&shared.stats.input_open_ns, input_open_start);
    store_metadata(&shared, input_metadata(&ictx));

    if matches!(config.output_mode, IngestOutputMode::ArchiveFmp4Direct) {
        return run_archive_fmp4_direct(config, shared, ictx);
    }

    let output_setup_start = Instant::now();
    let (mut octx, output_options) = output_context(&config)?;

    let input_stream_infos = ictx
        .streams()
        .map(|stream| {
            let parameters = stream.parameters();
            let medium = parameters.medium();
            let codec_id = parameters.id();
            let audio_sample_rate = if medium == media::Type::Audio {
                unsafe { positive_u32((*parameters.as_ptr()).sample_rate) }
            } else {
                None
            };

            InputStreamInfo {
                medium,
                codec_id,
                audio_sample_rate,
                h264_parameter_sets: h264_parameter_sets(&stream),
                hevc_parameter_sets: hevc_parameter_sets(&stream),
            }
        })
        .collect::<Vec<_>>();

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
    let mut hevc_video_mapping = None;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let parameters = ist.parameters();
        let medium = parameters.medium();
        let codec_id = parameters.id();

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] =
            estimated_frame_duration(ist.time_base(), ist.avg_frame_rate(), ist.rate());

        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio
                if config.copy_audio && hls_audio_codec_compatible(codec_id) && !audio_selected =>
            {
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

        if medium == media::Type::Video && codec_id == codec::Id::HEVC {
            hevc_video_mapping = Some((ist_index, stream_mapping[ist_index] as usize));
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let mut preheader_packets = Vec::new();

    if let Some((hevc_ist_index, hevc_ost_index)) =
        hevc_video_mapping.filter(|(_, hevc_ost_index)| {
            output_hevc_extradata_needs_packet_repair(&mut octx, *hevc_ost_index).unwrap_or(false)
        })
    {
        let scan_start = Instant::now();

        // Some cameras expose truncated HEVC hvcC parameter sets in extradata, while full
        // VPS/SPS/PPS arrive only in-band on the first keyframe.
        while preheader_packets.len() < HEVC_HEADER_REPAIR_MAX_PACKETS
            && scan_start.elapsed() < HEVC_HEADER_REPAIR_MAX_WAIT
        {
            if shared.stop.load(Ordering::Relaxed) {
                return Ok(());
            }

            let input_read_start = Instant::now();
            let next_packet = match read_input_packet(&mut ictx) {
                Ok(next_packet) => next_packet,
                Err(error) => {
                    if shared.stop.load(Ordering::Relaxed) {
                        return Ok(());
                    }

                    return Err(input_read_error_reason(&shared, error));
                }
            };
            add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);

            let Some((ist_index, packet)) = next_packet else {
                if let Some(reason) = input_eof_reason(&config, &shared) {
                    return Err(reason);
                }
                break;
            };

            let Some(info) = input_stream_infos.get(ist_index) else {
                continue;
            };

            count_packet_stats(&shared, info.medium);

            let hevc_packet = ist_index == hevc_ist_index;
            let repair_result = if hevc_packet {
                match packet.data() {
                    Some(data) => repair_output_hevc_extradata(&mut octx, hevc_ost_index, data)?,
                    None => None,
                }
            } else {
                None
            };

            if matches!(repair_result, Some(true)) {
                preheader_packets.clear();
                preheader_packets.push(BufferedPacket { ist_index, packet });
                break;
            }

            preheader_packets.push(BufferedPacket { ist_index, packet });
        }
    }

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
        let next_packet = match read_input_packet(&mut ictx) {
            Ok(next_packet) => next_packet,
            Err(error) => {
                if shared.stop.load(Ordering::Relaxed) {
                    break;
                }

                ingest_result = Err(input_read_error_reason(&shared, error));
                break;
            }
        };
        add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);

        let Some((ist_index, packet)) = next_packet else {
            if let Some(reason) = input_eof_reason(&config, &shared) {
                ingest_result = Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(&shared, info.medium);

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
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut audio_selected = false;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let parameters = ist.parameters();
        let medium = parameters.medium();
        let codec_id = parameters.id();

        ist_time_bases[ist_index] = ist.time_base();
        generated_durations[ist_index] =
            estimated_frame_duration(ist.time_base(), ist.avg_frame_rate(), ist.rate());

        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio
                if config.copy_audio && hls_audio_codec_compatible(codec_id) && !audio_selected =>
            {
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

        if medium == media::Type::Audio && codec_id == codec::Id::AAC {
            bitstream_filters[ist_index] = Some(BitstreamFilter::aac_adtstoasc(
                &parameters,
                ist.time_base(),
            )?);
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    let output_templates = output_stream_templates(&ictx, &stream_mapping, &bitstream_filters)?;
    add_elapsed_ns(&shared.stats.output_setup_ns, output_setup_start);

    let mut segment: Option<DirectArchiveSegment> = None;
    let mut ingest_result = Ok(());

    loop {
        if shared.stop.load(Ordering::Relaxed) {
            break;
        }

        let input_read_start = Instant::now();
        let next_packet = match read_input_packet(&mut ictx) {
            Ok(next_packet) => next_packet,
            Err(error) => {
                if shared.stop.load(Ordering::Relaxed) {
                    break;
                }

                ingest_result = Err(input_read_error_reason(&shared, error));
                break;
            }
        };
        add_elapsed_ns(&shared.stats.input_read_ns, input_read_start);

        let Some((ist_index, packet)) = next_packet else {
            if let Some(reason) = input_eof_reason(&config, &shared) {
                ingest_result = Err(reason);
            }
            break;
        };

        let Some(info) = input_stream_infos.get(ist_index) else {
            continue;
        };

        count_packet_stats(&shared, info.medium);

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
            &output_templates,
            &mut segment,
        );

        if let Err(reason) = packet_result {
            ingest_result = Err(reason);
            break;
        }
    }

    if let Some(segment) = segment.take() {
        let finish_start = Instant::now();
        let result = close_direct_archive_segment(&config, &shared, segment);
        add_elapsed_ns(&shared.stats.finish_ns, finish_start);

        if ingest_result.is_ok() {
            ingest_result = result;
        }
    }

    ingest_result
}

fn input_stream_infos(ictx: &format::context::Input) -> Vec<InputStreamInfo> {
    ictx.streams()
        .map(|stream| {
            let parameters = stream.parameters();
            let medium = parameters.medium();
            let codec_id = parameters.id();
            let audio_sample_rate = if medium == media::Type::Audio {
                unsafe { positive_u32((*parameters.as_ptr()).sample_rate) }
            } else {
                None
            };

            InputStreamInfo {
                medium,
                codec_id,
                audio_sample_rate,
                h264_parameter_sets: h264_parameter_sets(&stream),
                hevc_parameter_sets: hevc_parameter_sets(&stream),
            }
        })
        .collect()
}

fn output_stream_templates(
    ictx: &format::context::Input,
    stream_mapping: &[i32],
    bitstream_filters: &[Option<BitstreamFilter>],
) -> Result<Vec<OutputStreamTemplate>, String> {
    let mut templates = Vec::new();

    for (ist_index, ist) in ictx.streams().enumerate() {
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

        if mapped < 0 {
            continue;
        }

        let parameters = match bitstream_filters.get(ist_index).and_then(Option::as_ref) {
            Some(filter) => filter.output_parameters()?,
            None => ist.parameters().clone(),
        };

        templates.push(OutputStreamTemplate {
            mapped: mapped as usize,
            codec_id: ist.parameters().id(),
            parameters,
        });
    }

    templates.sort_by_key(|template| template.mapped);
    Ok(templates)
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
    output_templates: &[OutputStreamTemplate],
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
    let info = input_stream_infos
        .get(ist_index)
        .ok_or_else(|| "input_stream_info_missing".to_string())?;

    if mapped < 0 {
        maybe_broadcast_webrtc_sample(
            config,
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
        info,
        &packet,
        ist_time_bases[ist_index],
        generated_durations[ist_index],
    );

    if let Some(filter) = bitstream_filters
        .get_mut(ist_index)
        .and_then(Option::as_mut)
    {
        for packet in filter.filter_packet(packet)? {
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
        segment,
    )
}

#[allow(clippy::too_many_arguments)]
fn write_direct_archive_packet(
    config: &IngestConfig,
    shared: &SharedState,
    info: &InputStreamInfo,
    ist_index: usize,
    mapped: usize,
    mut packet: ffmpeg::Packet,
    ist_time_bases: &[Rational],
    generated_durations: &[i64],
    output_templates: &[OutputStreamTemplate],
    segment: &mut Option<DirectArchiveSegment>,
) -> Result<(), String> {
    if segment.is_none() && !(info.medium == media::Type::Video && packet.is_key()) {
        shared.stats.skipped_packets.fetch_add(1, Ordering::Relaxed);
        return Ok(());
    }

    if segment.is_none() {
        let hevc_repair_packet = if info.medium == media::Type::Video
            && info.codec_id == codec::Id::HEVC
            && packet.is_key()
        {
            packet.data().map(|data| (mapped, data))
        } else {
            None
        };

        *segment = Some(open_direct_archive_segment(
            config,
            output_templates,
            hevc_repair_packet,
        )?);
    } else if should_rotate_direct_archive_segment(config, info, &packet, segment.as_ref()) {
        if let Some(closing) = segment.take() {
            let finish_start = Instant::now();
            close_direct_archive_segment(config, shared, closing)?;
            add_elapsed_ns(&shared.stats.finish_ns, finish_start);
        }

        let hevc_repair_packet = if info.medium == media::Type::Video
            && info.codec_id == codec::Id::HEVC
            && packet.is_key()
        {
            packet.data().map(|data| (mapped, data))
        } else {
            None
        };

        *segment = Some(open_direct_archive_segment(
            config,
            output_templates,
            hevc_repair_packet,
        )?);
    }

    let Some(segment) = segment.as_mut() else {
        return Err("direct_archive_segment_not_open".to_string());
    };

    let ost = segment
        .octx
        .stream(mapped)
        .ok_or_else(|| "output_stream_missing".to_string())?;
    let output_time_base = ost.time_base();

    let timestamp_start = Instant::now();
    packet.rescale_ts(ist_time_bases[ist_index], output_time_base);
    normalize_packet_duration(
        &mut packet,
        ist_time_bases[ist_index],
        output_time_base,
        generated_durations[ist_index],
    );
    packet.set_position(-1);
    packet.set_stream(mapped);
    // Preserve source timestamp gaps in archive media duration; clamping them creates timeline holes.
    normalize_packet_timestamps(
        &mut packet,
        &mut segment.timestamp_states[mapped],
        &config.timestamp_plan,
        false,
    );
    update_direct_archive_duration(segment, &packet, output_time_base);
    add_elapsed_ns(&shared.stats.timestamp_normalize_ns, timestamp_start);

    let write_start = Instant::now();
    write_packet_with_next_duration(
        packet,
        &mut segment.pending_packets[mapped],
        &mut segment.octx,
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

fn should_rotate_direct_archive_segment(
    config: &IngestConfig,
    info: &InputStreamInfo,
    packet: &ffmpeg::Packet,
    segment: Option<&DirectArchiveSegment>,
) -> bool {
    let Some(segment) = segment else {
        return false;
    };

    info.medium == media::Type::Video
        && packet.is_key()
        && segment.opened_at.elapsed().as_secs_f64() >= config.segment_duration
}

fn open_direct_archive_segment(
    config: &IngestConfig,
    output_templates: &[OutputStreamTemplate],
    hevc_repair_packet: Option<(usize, &[u8])>,
) -> Result<DirectArchiveSegment, String> {
    let started_unix_ms = unix_epoch_ms();
    let target = request_archive_target(config, started_unix_ms, Duration::from_secs(10))?;

    if let Some(parent) = std::path::Path::new(&target.tmp_path).parent() {
        fs::create_dir_all(parent).map_err(|e| format!("archive_target_mkdir_failed:{e}"))?;
    }

    let mut octx = format::output_as(&target.tmp_path, "mp4")
        .map_err(|e| format!("direct_output_open_failed:{e}"))?;

    for template in output_templates {
        let mut ost = octx
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("direct_output_stream_create_failed:{e}"))?;
        ost.set_parameters(template.parameters.clone());
        set_output_codec_tag(&mut ost, template.codec_id);
    }

    if let Some((output_stream_index, packet_data)) = hevc_repair_packet {
        if output_hevc_extradata_needs_packet_repair(&mut octx, output_stream_index)
            .unwrap_or(false)
        {
            let _ = repair_output_hevc_extradata(&mut octx, output_stream_index, packet_data)?;
        }
    }

    let mut output_options = Dictionary::new();
    output_options.set("movflags", DIRECT_ARCHIVE_MP4_MOVFLAGS);
    octx.write_header_with(output_options)
        .map_err(|e| format!("direct_write_header_failed:{e}"))?;

    Ok(DirectArchiveSegment {
        target,
        octx,
        pending_packets: (0..output_templates.len()).map(|_| None).collect(),
        timestamp_states: (0..output_templates.len())
            .map(|_| TimestampState::default())
            .collect(),
        opened_at: Instant::now(),
        started_unix_ms,
        duration_seconds: 0.0,
    })
}

fn close_direct_archive_segment(
    config: &IngestConfig,
    shared: &SharedState,
    mut segment: DirectArchiveSegment,
) -> Result<(), String> {
    if should_discard_direct_archive_segment(shared) {
        discard_direct_archive_segment(segment);
        return Ok(());
    }

    flush_pending_packets(&mut segment.pending_packets, &mut segment.octx)?;

    if should_discard_direct_archive_segment(shared) {
        discard_direct_archive_segment(segment);
        return Ok(());
    }

    segment
        .octx
        .write_trailer()
        .map_err(|e| format!("direct_write_trailer_failed:{e}"))?;

    if should_discard_direct_archive_segment(shared) {
        discard_direct_archive_segment(segment);
        return Ok(());
    }

    fs::rename(&segment.target.tmp_path, &segment.target.segment_path)
        .map_err(|e| format!("direct_segment_rename_failed:{e}"))?;

    let duration = if segment.duration_seconds > 0.0 {
        segment.duration_seconds
    } else {
        segment.opened_at.elapsed().as_secs_f64()
    }
    .max(0.001);
    notify_archive_segment_committed(config, &segment.target, segment.started_unix_ms, duration);
    Ok(())
}

fn should_discard_direct_archive_segment(shared: &SharedState) -> bool {
    shared.stop.load(Ordering::Relaxed) || input_watchdog_aborted(shared)
}

fn discard_direct_archive_segment(segment: DirectArchiveSegment) {
    let tmp_path = segment.target.tmp_path.clone();
    drop(segment);
    let _ = fs::remove_file(tmp_path);
}

fn update_direct_archive_duration(
    segment: &mut DirectArchiveSegment,
    packet: &ffmpeg::Packet,
    time_base: Rational,
) {
    let Some(timestamp) = packet.pts().or_else(|| packet.dts()) else {
        return;
    };

    let duration = packet.duration().max(0);
    let end_ticks = timestamp.saturating_add(duration).max(0);
    let numerator = i64::from(time_base.0).max(1) as f64;
    let denominator = i64::from(time_base.1).max(1) as f64;
    let seconds = end_ticks as f64 * numerator / denominator;

    if seconds.is_finite() && seconds > segment.duration_seconds {
        segment.duration_seconds = seconds;
    }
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
    let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);
    let info = input_stream_infos
        .get(ist_index)
        .ok_or_else(|| "input_stream_info_missing".to_string())?;

    if mapped < 0 {
        maybe_broadcast_webrtc_sample(
            config,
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
        info,
        &packet,
        ist_time_bases[ist_index],
        generated_durations[ist_index],
    );

    if let Some(filter) = bitstream_filters
        .get_mut(ist_index)
        .and_then(Option::as_mut)
    {
        for packet in filter.filter_packet(packet)? {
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
    write_packet_with_next_duration(packet, &mut pending_packets[mapped], octx)
        .map(|result| {
            add_elapsed_ns(&shared.stats.write_packet_ns, write_start);
            result
        })
        .map_err(|reason| {
            add_elapsed_ns(&shared.stats.write_packet_ns, write_start);
            reason
        })
}

fn count_packet_stats(shared: &SharedState, medium: media::Type) {
    shared.stats.packets_total.fetch_add(1, Ordering::Relaxed);
    shared
        .stats
        .last_packet_unix_ms
        .store(unix_epoch_ms(), Ordering::Relaxed);

    match medium {
        media::Type::Video => {
            shared.stats.video_packets.fetch_add(1, Ordering::Relaxed);
        }
        media::Type::Audio => {
            shared.stats.audio_packets.fetch_add(1, Ordering::Relaxed);
        }
        _ => {}
    }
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

fn normalize_packet_duration(
    packet: &mut ffmpeg::Packet,
    input_time_base: Rational,
    output_time_base: Rational,
    estimated_input_duration: i64,
) {
    let estimated_output_duration = estimated_input_duration
        .max(1)
        .rescale(input_time_base, output_time_base)
        .max(1);

    let duration = sane_duration(packet.duration(), estimated_output_duration);

    if packet.duration() != duration {
        packet.set_duration(duration);
    }
}

fn sane_duration(duration: i64, estimated_duration: i64) -> i64 {
    let estimated_duration = estimated_duration.max(1);
    let max_reasonable = estimated_duration
        .saturating_mul(10_000)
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
) -> Result<(), String> {
    let mut input_options = Dictionary::new();
    input_options.set("fflags", "+genpts");

    let mut ictx = format::input_with_dictionary(input_url, input_options)
        .map_err(|e| format!("input_open_failed:{e}"))?;

    let mut octx =
        format::output_as(output_path, "mp4").map_err(|e| format!("output_open_failed:{e}"))?;

    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut generated_durations = vec![1_i64; ictx.nb_streams() as usize];
    let mut ost_index = 0i32;
    let mut video_selected = false;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let include = match ist.parameters().medium() {
            media::Type::Video => {
                video_selected = true;
                true
            }
            media::Type::Audio => true,
            _ => false,
        };

        if !include {
            continue;
        }

        stream_mapping[ist_index] = ost_index;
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
    output_options.set("movflags", "faststart");
    octx.set_metadata(ictx.metadata().to_owned());
    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;

    let mut timestamp_states = (0..ost_index)
        .map(|_| TimestampState::default())
        .collect::<Vec<_>>();
    let mut pending_packets = (0..ost_index).map(|_| None).collect::<Vec<_>>();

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

        write_packet_with_next_duration(packet, &mut pending_packets[mapped as usize], &mut octx)?;
    }

    flush_pending_packets(&mut pending_packets, &mut octx)?;

    octx.write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"))?;

    Ok(())
}

fn export_jpeg(input_url: &str, output_path: &str) -> Result<(), String> {
    let mut ictx = format::input(input_url).map_err(|e| format!("input_open_failed:{e}"))?;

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

    let mut scaler = software::scaling::context::Context::get(
        decoder.format(),
        decoder.width(),
        decoder.height(),
        format::Pixel::YUVJ420P,
        decoder.width(),
        decoder.height(),
        software::scaling::flag::Flags::BILINEAR,
    )
    .map_err(|e| format!("scaler_create_failed:{e}"))?;

    for (stream, packet) in ictx.packets() {
        if stream.index() != video_stream_index {
            continue;
        }

        decoder
            .send_packet(&packet)
            .map_err(|e| format!("decode_packet_failed:{e}"))?;

        if let Some(frame) = receive_jpeg_frame(&mut decoder, &mut scaler)? {
            return encode_jpeg_frame(&frame, output_path);
        }
    }

    decoder
        .send_eof()
        .map_err(|e| format!("decode_eof_failed:{e}"))?;

    if let Some(frame) = receive_jpeg_frame(&mut decoder, &mut scaler)? {
        return encode_jpeg_frame(&frame, output_path);
    }

    Err("no_decoded_frame".to_string())
}

fn receive_jpeg_frame(
    decoder: &mut ffmpeg::decoder::Video,
    scaler: &mut software::scaling::context::Context,
) -> Result<Option<frame::Video>, String> {
    let mut decoded = frame::Video::empty();

    match decoder.receive_frame(&mut decoded) {
        Ok(()) => {
            let mut converted = frame::Video::empty();

            scaler
                .run(&decoded, &mut converted)
                .map_err(|e| format!("scale_frame_failed:{e}"))?;

            converted.set_pts(Some(0));
            converted.set_color_range(color::Range::JPEG);

            Ok(Some(converted))
        }

        Err(ffmpeg::Error::Other {
            errno: ffmpeg::error::EAGAIN,
        })
        | Err(ffmpeg::Error::Eof) => Ok(None),

        Err(e) => Err(format!("decode_frame_failed:{e}")),
    }
}

fn encode_jpeg_frame(frame: &frame::Video, output_path: &str) -> Result<(), String> {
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

            fs::write(output_path, data).map_err(|e| format!("jpeg_write_failed:{e}"))?;
            Ok(())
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

                    fs::write(output_path, data).map_err(|e| format!("jpeg_write_failed:{e}"))?;
                    Ok(())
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
) -> Result<(), String> {
    let current_dts = packet.dts();

    if let Some(mut previous_packet) = pending_packet.replace(packet) {
        let duration = duration_from_next_dts(
            previous_packet.dts(),
            current_dts,
            previous_packet.duration(),
        );
        previous_packet.set_duration(duration);
        previous_packet
            .write_interleaved(octx)
            .map_err(|e| format!("write_packet_failed:{e}"))?;
    }

    Ok(())
}

fn flush_pending_packets(
    pending_packets: &mut [Option<ffmpeg::Packet>],
    octx: &mut format::context::Output,
) -> Result<(), String> {
    for pending_packet in pending_packets {
        if let Some(packet) = pending_packet.take() {
            packet
                .write_interleaved(octx)
                .map_err(|e| format!("write_packet_failed:{e}"))?;
        }
    }

    Ok(())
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
    stream_info: &InputStreamInfo,
    packet: &ffmpeg::Packet,
    input_time_base: Rational,
    estimated_duration: i64,
) {
    if !webrtc_live::has_any_sessions() {
        return;
    }

    let Some(data) = packet.data() else {
        return;
    };

    if data.is_empty() {
        return;
    }

    match stream_info.medium {
        media::Type::Video => {
            let duration = sample_duration(packet.duration(), input_time_base, estimated_duration);

            match stream_info.codec_id {
                codec::Id::H264 => {
                    let parameter_sets = if packet.is_key() {
                        stream_info.h264_parameter_sets.clone()
                    } else {
                        Vec::new()
                    };

                    let Some(sample_data) =
                        h264_sample_bytes(data, &parameter_sets, packet.is_key())
                    else {
                        return;
                    };

                    webrtc_live::broadcast_h264_sample(
                        &config.camera_name,
                        webrtc_live::WebrtcSample {
                            data: sample_data,
                            duration,
                        },
                    );
                }

                codec::Id::HEVC => {
                    let parameter_sets = if packet.is_key() {
                        stream_info.hevc_parameter_sets.clone()
                    } else {
                        Vec::new()
                    };

                    let Some(sample_data) =
                        hevc_sample_bytes(data, &parameter_sets, packet.is_key())
                    else {
                        return;
                    };

                    webrtc_live::broadcast_h265_sample(
                        &config.camera_name,
                        webrtc_live::WebrtcSample {
                            data: sample_data,
                            duration,
                        },
                    );
                }

                _other => {}
            }
        }

        media::Type::Audio => {
            if !config.copy_audio {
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
            };

            match stream_info.codec_id {
                codec::Id::PCM_ALAW => {
                    webrtc_live::broadcast_pcma_sample(&config.camera_name, sample);
                }

                codec::Id::PCM_MULAW => {
                    webrtc_live::broadcast_pcmu_sample(&config.camera_name, sample);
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
        codec::Id::AAC | codec::Id::AAC_LATM | codec::Id::MP3 | codec::Id::AC3 | codec::Id::EAC3
    )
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
    let packet_sets = hevc_packet_parameter_sets(packet_data);

    if packet_sets.is_empty() {
        return Ok(None);
    }

    let mut stream = octx
        .stream_mut(output_stream_index)
        .ok_or_else(|| "hevc_output_stream_missing".to_string())?;

    unsafe {
        let stream_ptr = stream.as_mut_ptr();
        if stream_ptr.is_null() || (*stream_ptr).codecpar.is_null() {
            return Ok(None);
        }

        let params = (*stream_ptr).codecpar;
        if (*params).codec_id != codec::Id::HEVC.into()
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
        .ok_or_else(|| "hevc_extradata_too_large".to_string())?;
    let ptr = ffi::av_mallocz(allocation_size) as *mut u8;

    if ptr.is_null() {
        return Err("hevc_extradata_alloc_failed".to_string());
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

fn duration_from_next_dts(
    previous_dts: Option<i64>,
    current_dts: Option<i64>,
    fallback: i64,
) -> i64 {
    let fallback = fallback.max(1);

    match (previous_dts, current_dts) {
        (Some(previous_dts), Some(current_dts)) if current_dts > previous_dts => {
            sane_duration(current_dts.saturating_sub(previous_dts), fallback)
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
        IngestOutputMode::ArchiveFmp4Segments | IngestOutputMode::ArchiveFmp4Direct => {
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

    #[test]
    fn sane_duration_replaces_invalid_and_oversized_values() {
        assert_eq!(sane_duration(-600, 3600), 3600);
        assert_eq!(sane_duration(0, 3600), 3600);
        assert_eq!(sane_duration(4_065_921_355, 3600), 3600);
        assert_eq!(sane_duration(7200, 3600), 7200);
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
        assert!(hls_audio_codec_compatible(codec::Id::MP3));
        assert!(!hls_audio_codec_compatible(codec::Id::PCM_ALAW));
        assert!(!hls_audio_codec_compatible(codec::Id::PCM_MULAW));
    }

    #[test]
    fn http_source_detects_http_and_https_case_insensitively() {
        assert!(http_source("http://example.test/live.ts"));
        assert!(http_source("HTTPS://example.test/live.ts"));
        assert!(!http_source("rtsp://example.test/live"));
        assert!(!http_source("/var/dvr/live.ts"));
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
            "/var/dvr/live.ts",
            true,
        )));
        assert!(!continuous_network_source(&ingest_config(
            "/var/dvr/live.ts",
            false,
        )));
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
        IngestConfig {
            camera_name: "test".to_string(),
            source: source.to_string(),
            playlist_path: "/tmp/test.m3u8".to_string(),
            segment_pattern: "/tmp/test-%03d.m4s".to_string(),
            init_filename: "init.mp4".to_string(),
            segment_duration: 4.0,
            rtsp_transport_tcp,
            copy_audio: false,
            output_mode: IngestOutputMode::HlsFmp4Fragments,
            target_request_pid: None,
            timestamp_plan: license_guard::IngestTimestampPlan::default(),
        }
    }
}

rustler::init!("Elixir.SesameDvr.Native.FFmpegIngest", load = load);
