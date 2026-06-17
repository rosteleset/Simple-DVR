use crate::license_guard::WebrtcSamplePlan;
use bytes::Bytes;
use ice::udp_network::{EphemeralUDP, UDPNetwork};
use interceptor::registry::Registry;
use media::Sample;
use once_cell::sync::Lazy;
use std::collections::HashMap;
use std::future::Future;
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::runtime::{Builder, Runtime};
use tokio::sync::mpsc;
use tokio::time::{sleep, timeout};
use webrtc::api::interceptor_registry::register_default_interceptors;
use webrtc::api::media_engine::{
    MediaEngine, MIME_TYPE_H264, MIME_TYPE_HEVC, MIME_TYPE_PCMA, MIME_TYPE_PCMU,
};
use webrtc::api::setting_engine::SettingEngine;
use webrtc::api::APIBuilder;
use webrtc::ice_transport::ice_candidate::RTCIceCandidateInit;
use webrtc::peer_connection::configuration::RTCConfiguration;
use webrtc::peer_connection::peer_connection_state::RTCPeerConnectionState;
use webrtc::peer_connection::sdp::session_description::RTCSessionDescription;
use webrtc::peer_connection::RTCPeerConnection;
use webrtc::rtp_transceiver::rtp_codec::RTCRtpCodecCapability;
use webrtc::track::track_local::track_local_static_sample::TrackLocalStaticSample;
use webrtc::track::track_local::TrackLocal;

const GATHER_TIMEOUT: Duration = Duration::from_secs(5);
const SAMPLE_QUEUE: usize = 180;
const SESSION_CONNECT_TIMEOUT_MS: u64 = 60 * 1000;
const SESSION_TTL_MS: u64 = 15 * 60 * 1000;
const STARTUP_KEYFRAME_CACHE_TTL_MS: u64 = 15 * 1000;
const STARTUP_KEYFRAME_CACHE_MAX_ENTRIES: usize = 4096;
const STARTUP_KEYFRAME_CACHE_MAX_BYTES: usize = 4 * 1024 * 1024;

static WEBRTC_RUNTIME: Lazy<Result<Runtime, String>> = Lazy::new(|| {
    Builder::new_multi_thread()
        .worker_threads(2)
        .thread_name("sesame-dvr-webrtc")
        .enable_all()
        .build()
        .map_err(|e| format!("webrtc_runtime_start_failed:{e}"))
});

static WEBRTC_SESSIONS: Lazy<Mutex<HashMap<String, Arc<WebrtcSession>>>> =
    Lazy::new(|| Mutex::new(HashMap::new()));
static WEBRTC_STARTUP_KEYFRAMES: Lazy<
    Mutex<HashMap<(String, WebrtcVideoCodec), CachedVideoSample>>,
> = Lazy::new(|| Mutex::new(HashMap::new()));

static WEBRTC_SESSION_SEQ: AtomicU64 = AtomicU64::new(1);
static WEBRTC_SESSION_COUNT: AtomicU64 = AtomicU64::new(0);

#[derive(Clone)]
pub struct WebrtcSample {
    pub data: Bytes,
    pub duration: Duration,
    pub keyframe: bool,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum WebrtcVideoCodec {
    H264,
    H265,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum WebrtcAudioCodec {
    Pcma,
    Pcmu,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct WebrtcUdpPortRange {
    pub min: u16,
    pub max: u16,
}

impl WebrtcUdpPortRange {
    pub fn new(min: u16, max: u16) -> Result<Option<Self>, String> {
        if min == 0 && max == 0 {
            return Ok(None);
        }

        if min == 0 || max == 0 || max < min {
            return Err(format!("webrtc_invalid_udp_port_range:{min}-{max}"));
        }

        Ok(Some(Self { min, max }))
    }
}

impl WebrtcVideoCodec {
    pub fn from_name(value: &str) -> Option<Self> {
        match value.trim().to_ascii_lowercase().as_str() {
            "h264" | "avc" | "avc1" => Some(Self::H264),
            "h265" | "hevc" | "hvc1" | "hev1" => Some(Self::H265),
            _other => None,
        }
    }

    fn mime_type(self) -> &'static str {
        match self {
            Self::H264 => MIME_TYPE_H264,
            Self::H265 => MIME_TYPE_HEVC,
        }
    }

    fn sdp_encoding_names(self) -> &'static [&'static str] {
        match self {
            Self::H264 => &["H264"],
            Self::H265 => &["H265", "HEVC"],
        }
    }

    fn sdp_fmtp_line(self) -> String {
        match self {
            Self::H264 => {
                "level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f".to_owned()
            }
            Self::H265 => String::new(),
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::H264 => "h264",
            Self::H265 => "h265",
        }
    }
}

impl WebrtcAudioCodec {
    pub fn from_name(value: &str) -> Option<Self> {
        match value.trim().to_ascii_lowercase().as_str() {
            "pcma" | "pcm_alaw" | "alaw" | "g711a" => Some(Self::Pcma),
            "pcmu" | "pcm_mulaw" | "mulaw" | "g711u" => Some(Self::Pcmu),
            _other => None,
        }
    }

    fn mime_type(self) -> &'static str {
        match self {
            Self::Pcma => MIME_TYPE_PCMA,
            Self::Pcmu => MIME_TYPE_PCMU,
        }
    }

    fn sdp_encoding_names(self) -> &'static [&'static str] {
        match self {
            Self::Pcma => &["PCMA"],
            Self::Pcmu => &["PCMU"],
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Pcma => "pcma",
            Self::Pcmu => "pcmu",
        }
    }
}

pub struct WhepAnswer {
    pub session_id: String,
    pub answer_sdp: String,
}

pub struct WebrtcSessionSnapshot {
    pub id: String,
    pub camera_name: String,
    pub created_unix_ms: u64,
    pub age_ms: u64,
    pub closed: bool,
    pub sample_plan_key: String,
    pub sample_plan_anchor_backed: bool,
}

struct WebrtcSession {
    id: String,
    camera_name: String,
    video_codec: WebrtcVideoCodec,
    audio_codec: Option<WebrtcAudioCodec>,
    sample_plan: WebrtcSamplePlan,
    pc: Arc<RTCPeerConnection>,
    video_sender: mpsc::Sender<WebrtcSample>,
    audio_sender: Option<mpsc::Sender<WebrtcSample>>,
    created_unix_ms: u64,
    closed: Arc<AtomicBool>,
    connected: Arc<AtomicBool>,
}

#[derive(Clone)]
struct CachedVideoSample {
    sample: WebrtcSample,
    updated_unix_ms: u64,
}

#[derive(Clone)]
struct StartupKeyframeSender {
    camera_name: String,
    video_codec: WebrtcVideoCodec,
    sender: mpsc::Sender<WebrtcSample>,
}

#[derive(Clone)]
struct WebrtcWriterState {
    id: String,
    sample_plan: WebrtcSamplePlan,
    pc: Arc<RTCPeerConnection>,
    closed: Arc<AtomicBool>,
}

impl WebrtcSession {
    fn is_expired(&self, now_ms: u64) -> bool {
        session_expired(
            self.created_unix_ms,
            self.closed.load(Ordering::Relaxed),
            self.connected.load(Ordering::Relaxed),
            now_ms,
        )
    }
}

pub fn whep_offer(
    camera_name: String,
    offer_sdp: String,
    video_codec: WebrtcVideoCodec,
    audio_codec: Option<WebrtcAudioCodec>,
    sample_plan: WebrtcSamplePlan,
    udp_port_range: Option<WebrtcUdpPortRange>,
) -> Result<WhepAnswer, String> {
    let runtime = WEBRTC_RUNTIME.as_ref().map_err(Clone::clone)?;
    runtime.block_on(async move {
        create_whep_session(
            camera_name,
            offer_sdp,
            video_codec,
            audio_codec,
            sample_plan,
            udp_port_range,
        )
        .await
    })
}

pub fn add_ice_candidate(
    camera_name: String,
    session_id: String,
    candidate: String,
    sdp_mid: Option<String>,
    sdp_mline_index: Option<u16>,
    username_fragment: Option<String>,
) -> Result<(), String> {
    let runtime = WEBRTC_RUNTIME.as_ref().map_err(Clone::clone)?;
    let session = {
        let sessions = sessions_guard();
        sessions
            .get(&session_id)
            .cloned()
            .ok_or_else(|| "webrtc_session_not_found".to_string())?
    };

    if session.camera_name != camera_name {
        return Err("webrtc_session_camera_mismatch".to_string());
    }

    if session.closed.load(Ordering::Relaxed) {
        return Err("webrtc_session_closed".to_string());
    }

    let pc = Arc::clone(&session.pc);

    runtime.block_on(async move {
        pc.add_ice_candidate(RTCIceCandidateInit {
            candidate,
            sdp_mid,
            sdp_mline_index,
            username_fragment,
        })
        .await
        .map_err(|e| format!("webrtc_add_ice_candidate_failed:{e}"))
    })
}

pub fn close_session(session_id: &str) -> bool {
    remove_session(session_id).is_some()
}

pub fn has_any_sessions() -> bool {
    WEBRTC_SESSION_COUNT.load(Ordering::Relaxed) > 0
}

pub fn list_sessions() -> Vec<WebrtcSessionSnapshot> {
    let now_ms = unix_epoch_ms();
    let mut sessions = sessions_guard();
    prune_expired_sessions(&mut sessions);

    let mut rows = sessions
        .values()
        .map(|session| WebrtcSessionSnapshot {
            id: session.id.clone(),
            camera_name: session.camera_name.clone(),
            created_unix_ms: session.created_unix_ms,
            age_ms: now_ms.saturating_sub(session.created_unix_ms),
            closed: session.closed.load(Ordering::Relaxed),
            sample_plan_key: session.sample_plan.plan_key.clone(),
            sample_plan_anchor_backed: session.sample_plan.anchor_backed,
        })
        .collect::<Vec<_>>();

    rows.sort_by(|left, right| {
        left.camera_name
            .cmp(&right.camera_name)
            .then_with(|| left.created_unix_ms.cmp(&right.created_unix_ms))
            .then_with(|| left.id.cmp(&right.id))
    });

    rows
}

pub fn broadcast_h264_sample(camera_name: &str, sample: WebrtcSample) {
    broadcast_video_sample(camera_name, WebrtcVideoCodec::H264, sample);
}

pub fn cache_h264_keyframe(camera_name: &str, sample: WebrtcSample) {
    cache_video_keyframe(camera_name, WebrtcVideoCodec::H264, sample);
}

pub fn h264_startup_keyframe_fresh(camera_name: &str) -> bool {
    startup_keyframe_fresh(camera_name, WebrtcVideoCodec::H264)
}

pub fn send_h264_sample_to_session(
    camera_name: &str,
    session_id: &str,
    sample: WebrtcSample,
) -> bool {
    send_video_sample_to_session(camera_name, session_id, WebrtcVideoCodec::H264, sample)
}

pub fn session_active(camera_name: &str, session_id: &str) -> bool {
    let mut sessions = sessions_guard();
    prune_expired_sessions(&mut sessions);

    sessions.get(session_id).is_some_and(|session| {
        session.camera_name == camera_name && !session.closed.load(Ordering::Relaxed)
    })
}

pub fn broadcast_h265_sample(camera_name: &str, sample: WebrtcSample) {
    broadcast_video_sample(camera_name, WebrtcVideoCodec::H265, sample);
}

pub fn cache_h265_keyframe(camera_name: &str, sample: WebrtcSample) {
    cache_video_keyframe(camera_name, WebrtcVideoCodec::H265, sample);
}

pub fn h265_startup_keyframe_fresh(camera_name: &str) -> bool {
    startup_keyframe_fresh(camera_name, WebrtcVideoCodec::H265)
}

pub fn has_h264_sessions(camera_name: &str) -> bool {
    has_video_sessions(camera_name, WebrtcVideoCodec::H264)
}

pub fn has_h265_sessions(camera_name: &str) -> bool {
    has_video_sessions(camera_name, WebrtcVideoCodec::H265)
}

pub fn has_pcma_sessions(camera_name: &str) -> bool {
    has_audio_sessions(camera_name, WebrtcAudioCodec::Pcma)
}

pub fn has_pcmu_sessions(camera_name: &str) -> bool {
    has_audio_sessions(camera_name, WebrtcAudioCodec::Pcmu)
}

pub fn broadcast_pcma_sample(camera_name: &str, sample: WebrtcSample) {
    broadcast_audio_sample(camera_name, WebrtcAudioCodec::Pcma, sample);
}

pub fn broadcast_pcmu_sample(camera_name: &str, sample: WebrtcSample) {
    broadcast_audio_sample(camera_name, WebrtcAudioCodec::Pcmu, sample);
}

fn broadcast_video_sample(camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample) {
    let sessions = {
        let mut sessions = sessions_guard();
        prune_expired_sessions(&mut sessions);

        sessions
            .values()
            .filter(|session| {
                session.camera_name == camera_name
                    && session.video_codec == codec
                    && !session.closed.load(Ordering::Relaxed)
            })
            .cloned()
            .collect::<Vec<_>>()
    };

    if sessions.is_empty() {
        return;
    }

    let mut failed_ids = Vec::new();

    for session in sessions {
        if session.video_sender.try_send(sample.clone()).is_err() {
            session.closed.store(true, Ordering::Relaxed);
            failed_ids.push(session.id.clone());
        }
    }

    for id in failed_ids {
        let _ = remove_session(&id);
    }
}

fn has_video_sessions(camera_name: &str, codec: WebrtcVideoCodec) -> bool {
    let mut sessions = sessions_guard();
    prune_expired_sessions(&mut sessions);

    sessions.values().any(|session| {
        session.camera_name == camera_name
            && session.video_codec == codec
            && !session.closed.load(Ordering::Relaxed)
    })
}

fn has_audio_sessions(camera_name: &str, codec: WebrtcAudioCodec) -> bool {
    let mut sessions = sessions_guard();
    prune_expired_sessions(&mut sessions);

    sessions.values().any(|session| {
        session.camera_name == camera_name
            && session.audio_codec == Some(codec)
            && !session.closed.load(Ordering::Relaxed)
    })
}

fn cache_video_keyframe(camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample) {
    if !sample.keyframe
        || sample.data.is_empty()
        || sample.data.len() > STARTUP_KEYFRAME_CACHE_MAX_BYTES
    {
        return;
    }

    let now_ms = unix_epoch_ms();
    let mut cache = startup_keyframes_guard();
    prune_expired_startup_keyframes(&mut cache, now_ms);

    cache.insert(
        (camera_name.to_owned(), codec),
        CachedVideoSample {
            sample,
            updated_unix_ms: now_ms,
        },
    );

    prune_over_limit_startup_keyframes(&mut cache);
}

fn cached_video_keyframe(camera_name: &str, codec: WebrtcVideoCodec) -> Option<WebrtcSample> {
    let now_ms = unix_epoch_ms();
    let mut cache = startup_keyframes_guard();
    prune_expired_startup_keyframes(&mut cache, now_ms);

    cache
        .get(&(camera_name.to_owned(), codec))
        .map(|entry| entry.sample.clone())
}

fn startup_keyframe_fresh(camera_name: &str, codec: WebrtcVideoCodec) -> bool {
    let now_ms = unix_epoch_ms();
    let mut cache = startup_keyframes_guard();
    prune_expired_startup_keyframes(&mut cache, now_ms);

    cache
        .get(&(camera_name.to_owned(), codec))
        .is_some_and(|entry| {
            now_ms.saturating_sub(entry.updated_unix_ms) <= STARTUP_KEYFRAME_CACHE_TTL_MS / 2
        })
}

fn seed_startup_keyframe(seed: &StartupKeyframeSender) {
    let Some(sample) = cached_video_keyframe(&seed.camera_name, seed.video_codec) else {
        return;
    };

    let _ = seed.sender.try_send(sample);
}

fn send_video_sample_to_session(
    camera_name: &str,
    session_id: &str,
    codec: WebrtcVideoCodec,
    sample: WebrtcSample,
) -> bool {
    let session = {
        let mut sessions = sessions_guard();
        prune_expired_sessions(&mut sessions);

        sessions
            .get(session_id)
            .filter(|session| {
                session.camera_name == camera_name
                    && session.video_codec == codec
                    && !session.closed.load(Ordering::Relaxed)
            })
            .cloned()
    };

    let Some(session) = session else {
        return false;
    };

    if session.video_sender.try_send(sample).is_ok() {
        true
    } else {
        session.closed.store(true, Ordering::Relaxed);
        let _ = remove_session(session_id);
        false
    }
}

fn broadcast_audio_sample(camera_name: &str, codec: WebrtcAudioCodec, sample: WebrtcSample) {
    let sessions = {
        let mut sessions = sessions_guard();
        prune_expired_sessions(&mut sessions);

        sessions
            .values()
            .filter(|session| {
                session.camera_name == camera_name
                    && session.audio_codec == Some(codec)
                    && !session.closed.load(Ordering::Relaxed)
            })
            .cloned()
            .collect::<Vec<_>>()
    };

    if sessions.is_empty() {
        return;
    }

    let mut failed_ids = Vec::new();

    for session in sessions {
        let Some(sender) = session.audio_sender.as_ref() else {
            continue;
        };

        if sender.try_send(sample.clone()).is_err() {
            session.closed.store(true, Ordering::Relaxed);
            failed_ids.push(session.id.clone());
        }
    }

    for id in failed_ids {
        let _ = remove_session(&id);
    }
}

async fn create_whep_session(
    camera_name: String,
    offer_sdp: String,
    video_codec: WebrtcVideoCodec,
    audio_codec: Option<WebrtcAudioCodec>,
    sample_plan: WebrtcSamplePlan,
    udp_port_range: Option<WebrtcUdpPortRange>,
) -> Result<WhepAnswer, String> {
    if !offer_supports_codec(&offer_sdp, video_codec) {
        return Err(format!(
            "webrtc_offer_missing_codec:{}",
            video_codec.label()
        ));
    }

    let audio_codec = audio_codec.filter(|codec| offer_supports_audio_codec(&offer_sdp, *codec));
    let session_id = next_session_id(&camera_name);
    let mut media_engine = MediaEngine::default();
    media_engine
        .register_default_codecs()
        .map_err(|e| format!("webrtc_register_codecs_failed:{e}"))?;

    let registry = register_default_interceptors(Registry::new(), &mut media_engine)
        .map_err(|e| format!("webrtc_register_interceptors_failed:{e}"))?;

    let mut setting_engine = SettingEngine::default();
    if let Some(range) = udp_port_range {
        let udp_network = EphemeralUDP::new(range.min, range.max)
            .map_err(|e| format!("webrtc_udp_port_range_failed:{e}"))?;
        setting_engine.set_udp_network(UDPNetwork::Ephemeral(udp_network));
    }

    let api = APIBuilder::new()
        .with_setting_engine(setting_engine)
        .with_media_engine(media_engine)
        .with_interceptor_registry(registry)
        .build();

    let config = RTCConfiguration::default();

    let pc = Arc::new(
        api.new_peer_connection(config)
            .await
            .map_err(|e| format!("webrtc_peer_connection_failed:{e}"))?,
    );

    let video_track = Arc::new(TrackLocalStaticSample::new(
        RTCRtpCodecCapability {
            mime_type: video_codec.mime_type().to_owned(),
            clock_rate: 90_000,
            sdp_fmtp_line: video_codec.sdp_fmtp_line(),
            ..Default::default()
        },
        format!("{session_id}-video"),
        camera_name.clone(),
    ));

    pc.add_track(Arc::clone(&video_track) as Arc<dyn TrackLocal + Send + Sync>)
        .await
        .map_err(|e| format!("webrtc_add_track_failed:{e}"))?;

    let audio_track = if let Some(codec) = audio_codec {
        let track = Arc::new(TrackLocalStaticSample::new(
            RTCRtpCodecCapability {
                mime_type: codec.mime_type().to_owned(),
                clock_rate: 8_000,
                ..Default::default()
            },
            format!("{session_id}-audio"),
            camera_name.clone(),
        ));

        pc.add_track(Arc::clone(&track) as Arc<dyn TrackLocal + Send + Sync>)
            .await
            .map_err(|e| format!("webrtc_add_track_failed:{e}"))?;

        Some(track)
    } else {
        None
    };

    let offer = RTCSessionDescription::offer(offer_sdp)
        .map_err(|e| format!("webrtc_offer_parse_failed:{e}"))?;
    pc.set_remote_description(offer)
        .await
        .map_err(|e| format!("webrtc_set_remote_description_failed:{e}"))?;

    let answer = pc
        .create_answer(None)
        .await
        .map_err(|e| format!("webrtc_create_answer_failed:{e}"))?;

    let mut gather_complete = pc.gathering_complete_promise().await;
    pc.set_local_description(answer)
        .await
        .map_err(|e| format!("webrtc_set_local_description_failed:{e}"))?;

    let _ = timeout(GATHER_TIMEOUT, gather_complete.recv()).await;

    let answer_sdp = pc
        .local_description()
        .await
        .ok_or_else(|| "webrtc_missing_local_description".to_string())?
        .sdp;

    let (video_sender, video_receiver) = mpsc::channel(SAMPLE_QUEUE);
    let (audio_sender, audio_receiver) = if audio_track.is_some() {
        let (sender, receiver) = mpsc::channel(SAMPLE_QUEUE);
        (Some(sender), Some(receiver))
    } else {
        (None, None)
    };

    let closed = Arc::new(AtomicBool::new(false));
    let connected = Arc::new(AtomicBool::new(false));

    let session = Arc::new(WebrtcSession {
        id: session_id.clone(),
        camera_name: camera_name.clone(),
        video_codec,
        audio_codec,
        sample_plan,
        pc: Arc::clone(&pc),
        video_sender: video_sender.clone(),
        audio_sender,
        created_unix_ms: unix_epoch_ms(),
        closed: Arc::clone(&closed),
        connected: Arc::clone(&connected),
    });

    let startup_keyframe_sender = StartupKeyframeSender {
        camera_name: camera_name.clone(),
        video_codec,
        sender: video_sender.clone(),
    };

    install_connection_cleanup(
        &pc,
        session_id.clone(),
        connected,
        startup_keyframe_sender.clone(),
    );
    let writer_state = WebrtcWriterState {
        id: session_id.clone(),
        sample_plan: session.sample_plan.clone(),
        pc: Arc::clone(&pc),
        closed,
    };
    spawn_sample_writer(
        writer_state.clone(),
        video_track,
        video_receiver,
        SampleKind::Video,
    );

    if let (Some(track), Some(receiver)) = (audio_track, audio_receiver) {
        spawn_sample_writer(writer_state, track, receiver, SampleKind::Audio);
    }

    {
        let mut sessions = sessions_guard();
        prune_expired_sessions(&mut sessions);
        sessions.insert(session_id.clone(), session);
        WEBRTC_SESSION_COUNT.fetch_add(1, Ordering::Relaxed);
    }

    seed_startup_keyframe(&startup_keyframe_sender);

    spawn_session_reaper(session_id.clone(), SESSION_CONNECT_TIMEOUT_MS);
    spawn_session_reaper(session_id.clone(), SESSION_TTL_MS);

    Ok(WhepAnswer {
        session_id,
        answer_sdp,
    })
}

fn offer_supports_codec(offer_sdp: &str, codec: WebrtcVideoCodec) -> bool {
    offer_supports_rtpmap(offer_sdp, codec.sdp_encoding_names(), "90000")
}

fn offer_supports_audio_codec(offer_sdp: &str, codec: WebrtcAudioCodec) -> bool {
    offer_supports_rtpmap(offer_sdp, codec.sdp_encoding_names(), "8000")
}

fn offer_supports_rtpmap(offer_sdp: &str, encoding_names: &[&str], expected_clock: &str) -> bool {
    offer_sdp.lines().any(|line| {
        let Some(rest) = line.trim().strip_prefix("a=rtpmap:") else {
            return false;
        };

        let Some(encoding) = rest.split_whitespace().nth(1) else {
            return false;
        };

        let mut encoding_parts = encoding.split('/');
        let Some(name) = encoding_parts.next() else {
            return false;
        };
        let Some(clock_rate) = encoding_parts.next() else {
            return false;
        };

        if clock_rate != expected_clock {
            return false;
        }

        encoding_names
            .iter()
            .any(|expected| name.eq_ignore_ascii_case(expected))
    })
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum SampleKind {
    Video,
    Audio,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn offer_supports_h264_rtpmap() {
        let offer = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=rtpmap:96 H264/90000\r\n";

        assert!(offer_supports_codec(offer, WebrtcVideoCodec::H264));
        assert!(!offer_supports_codec(offer, WebrtcVideoCodec::H265));
    }

    #[test]
    fn offer_supports_h265_rtpmap() {
        let offer = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 98\r\na=rtpmap:98 H265/90000\r\n";

        assert!(offer_supports_codec(offer, WebrtcVideoCodec::H265));
        assert!(!offer_supports_codec(offer, WebrtcVideoCodec::H264));
    }

    #[test]
    fn offer_supports_hevc_alias_rtpmap_case_insensitively() {
        let offer = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 98\r\na=rtpmap:98 hevc/90000\r\n";

        assert!(offer_supports_codec(offer, WebrtcVideoCodec::H265));
    }

    #[test]
    fn offer_rejects_wrong_video_clock_rate() {
        let offer = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 98\r\na=rtpmap:98 H265/8000\r\n";

        assert!(!offer_supports_codec(offer, WebrtcVideoCodec::H265));
    }

    #[test]
    fn offer_supports_pcma_rtpmap() {
        let offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 8\r\na=rtpmap:8 PCMA/8000\r\n";

        assert!(offer_supports_audio_codec(offer, WebrtcAudioCodec::Pcma));
        assert!(!offer_supports_audio_codec(offer, WebrtcAudioCodec::Pcmu));
    }

    #[test]
    fn offer_supports_pcmu_rtpmap() {
        let offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 0\r\na=rtpmap:0 pcmu/8000\r\n";

        assert!(offer_supports_audio_codec(offer, WebrtcAudioCodec::Pcmu));
        assert!(!offer_supports_audio_codec(offer, WebrtcAudioCodec::Pcma));
    }

    #[test]
    fn offer_rejects_wrong_audio_clock_rate() {
        let offer = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 8\r\na=rtpmap:8 PCMA/16000\r\n";

        assert!(!offer_supports_audio_codec(offer, WebrtcAudioCodec::Pcma));
    }

    #[test]
    fn udp_port_range_accepts_disabled_or_bounded_range() {
        assert_eq!(WebrtcUdpPortRange::new(0, 0).unwrap(), None);
        assert_eq!(
            WebrtcUdpPortRange::new(40_000, 40_100).unwrap(),
            Some(WebrtcUdpPortRange {
                min: 40_000,
                max: 40_100
            })
        );
        assert!(WebrtcUdpPortRange::new(40_100, 40_000).is_err());
        assert!(WebrtcUdpPortRange::new(0, 40_100).is_err());
    }

    #[test]
    fn unconnected_sessions_expire_after_connect_timeout() {
        let created = 1_000_000;

        assert!(!session_expired(
            created,
            false,
            false,
            created + SESSION_CONNECT_TIMEOUT_MS - 1
        ));
        assert!(session_expired(
            created,
            false,
            false,
            created + SESSION_CONNECT_TIMEOUT_MS + 1
        ));
    }

    #[test]
    fn connected_sessions_live_until_session_ttl() {
        let created = 1_000_000;

        assert!(!session_expired(
            created,
            false,
            true,
            created + SESSION_CONNECT_TIMEOUT_MS + 1
        ));
        assert!(session_expired(
            created,
            false,
            true,
            created + SESSION_TTL_MS + 1
        ));
    }

    #[test]
    fn closed_sessions_expire_immediately() {
        assert!(session_expired(1_000_000, true, true, 1_000_001));
    }

    #[test]
    fn startup_keyframe_cache_keeps_recent_keyframes() {
        let camera_name = "test-startup-keyframe-cache-keeps";
        let sample = WebrtcSample {
            data: Bytes::from_static(&[1, 2, 3]),
            duration: Duration::from_millis(40),
            keyframe: true,
        };

        cache_video_keyframe(camera_name, WebrtcVideoCodec::H264, sample.clone());

        assert_eq!(
            cached_video_keyframe(camera_name, WebrtcVideoCodec::H264).map(|sample| sample.data),
            Some(sample.data)
        );
    }

    #[test]
    fn startup_keyframe_cache_ignores_non_keyframes() {
        let camera_name = "test-startup-keyframe-cache-ignores";
        let sample = WebrtcSample {
            data: Bytes::from_static(&[1, 2, 3]),
            duration: Duration::from_millis(40),
            keyframe: false,
        };

        cache_video_keyframe(camera_name, WebrtcVideoCodec::H264, sample);

        assert!(cached_video_keyframe(camera_name, WebrtcVideoCodec::H264).is_none());
    }

    #[test]
    fn startup_keyframe_cache_expires_old_keyframes() {
        let camera_name = "test-startup-keyframe-cache-expires";
        let sample = WebrtcSample {
            data: Bytes::from_static(&[1, 2, 3]),
            duration: Duration::from_millis(40),
            keyframe: true,
        };

        cache_video_keyframe(camera_name, WebrtcVideoCodec::H264, sample);

        {
            let mut cache = startup_keyframes_guard();
            if let Some(entry) = cache.get_mut(&(camera_name.to_owned(), WebrtcVideoCodec::H264)) {
                entry.updated_unix_ms = unix_epoch_ms()
                    .saturating_sub(STARTUP_KEYFRAME_CACHE_TTL_MS)
                    .saturating_sub(1);
            }
        }

        assert!(cached_video_keyframe(camera_name, WebrtcVideoCodec::H264).is_none());
    }
}

fn install_connection_cleanup(
    pc: &Arc<RTCPeerConnection>,
    session_id: String,
    connected: Arc<AtomicBool>,
    startup_keyframe_sender: StartupKeyframeSender,
) {
    pc.on_peer_connection_state_change(Box::new(
        move |state: RTCPeerConnectionState| -> Pin<Box<dyn Future<Output = ()> + Send>> {
            let session_id = session_id.clone();
            let connected = Arc::clone(&connected);
            let startup_keyframe_sender = startup_keyframe_sender.clone();

            Box::pin(async move {
                if matches!(state, RTCPeerConnectionState::Connected) {
                    connected.store(true, Ordering::Relaxed);
                    seed_startup_keyframe(&startup_keyframe_sender);
                }

                if matches!(
                    state,
                    RTCPeerConnectionState::Failed
                        | RTCPeerConnectionState::Disconnected
                        | RTCPeerConnectionState::Closed
                ) {
                    let _ = remove_session(&session_id);
                }
            })
        },
    ));
}

fn spawn_sample_writer(
    writer_state: WebrtcWriterState,
    track: Arc<TrackLocalStaticSample>,
    mut receiver: mpsc::Receiver<WebrtcSample>,
    kind: SampleKind,
) {
    if let Ok(runtime) = WEBRTC_RUNTIME.as_ref() {
        runtime.spawn(async move {
            while let Some(sample) = receiver.recv().await {
                if writer_state.closed.load(Ordering::Relaxed) {
                    break;
                }

                let write_samples = match kind {
                    SampleKind::Video => writer_state.sample_plan.write_video_samples,
                    SampleKind::Audio => writer_state.sample_plan.write_audio_samples,
                };

                if !write_samples {
                    continue;
                }

                let duration = if sample.duration.is_zero() {
                    Duration::from_millis(writer_state.sample_plan.fallback_duration_ms)
                } else {
                    sample.duration
                };

                if track
                    .write_sample(&Sample {
                        data: sample.data,
                        duration,
                        ..Default::default()
                    })
                    .await
                    .is_err()
                {
                    break;
                }
            }

            let _ = remove_session(&writer_state.id);
            let _ = writer_state.pc.close().await;
            crate::trim_native_heap();
        });
    }
}

fn remove_session(session_id: &str) -> Option<Arc<WebrtcSession>> {
    let session = sessions_guard().remove(session_id);

    if let Some(session) = &session {
        retire_session(Arc::clone(session));
    }

    session
}

fn remove_session_if_expired(session_id: &str) -> bool {
    let session = {
        let now_ms = unix_epoch_ms();
        let mut sessions = sessions_guard();

        match sessions.get(session_id) {
            Some(session) if session.is_expired(now_ms) => sessions.remove(session_id),
            _other => None,
        }
    };

    if let Some(session) = session {
        retire_session(session);
        true
    } else {
        false
    }
}

fn prune_expired_sessions(sessions: &mut HashMap<String, Arc<WebrtcSession>>) {
    let now_ms = unix_epoch_ms();
    let expired = sessions
        .iter()
        .filter_map(|(id, session)| {
            if session.is_expired(now_ms) {
                Some(id.clone())
            } else {
                None
            }
        })
        .collect::<Vec<_>>();

    for id in expired {
        if let Some(session) = sessions.remove(&id) {
            retire_session(session);
        }
    }
}

fn retire_session(session: Arc<WebrtcSession>) {
    session.closed.store(true, Ordering::Relaxed);
    decrement_session_count();

    let pc = Arc::clone(&session.pc);
    drop(session);

    if let Ok(runtime) = WEBRTC_RUNTIME.as_ref() {
        runtime.spawn(async move {
            let _ = pc.close().await;
            crate::trim_native_heap();
        });
    } else {
        crate::trim_native_heap();
    }
}

fn spawn_session_reaper(session_id: String, delay_ms: u64) {
    if let Ok(runtime) = WEBRTC_RUNTIME.as_ref() {
        runtime.spawn(async move {
            sleep(Duration::from_millis(delay_ms)).await;
            let _ = remove_session_if_expired(&session_id);
        });
    }
}

fn session_expired(created_unix_ms: u64, closed: bool, connected: bool, now_ms: u64) -> bool {
    closed
        || now_ms.saturating_sub(created_unix_ms) > SESSION_TTL_MS
        || (!connected && now_ms.saturating_sub(created_unix_ms) > SESSION_CONNECT_TIMEOUT_MS)
}

fn decrement_session_count() {
    let mut current = WEBRTC_SESSION_COUNT.load(Ordering::Relaxed);

    while current > 0 {
        match WEBRTC_SESSION_COUNT.compare_exchange_weak(
            current,
            current - 1,
            Ordering::Relaxed,
            Ordering::Relaxed,
        ) {
            Ok(_) => break,
            Err(next) => current = next,
        }
    }
}

fn sessions_guard() -> MutexGuard<'static, HashMap<String, Arc<WebrtcSession>>> {
    WEBRTC_SESSIONS
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn startup_keyframes_guard(
) -> MutexGuard<'static, HashMap<(String, WebrtcVideoCodec), CachedVideoSample>> {
    WEBRTC_STARTUP_KEYFRAMES
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn prune_expired_startup_keyframes(
    cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>,
    now_ms: u64,
) {
    cache.retain(|_, entry| {
        now_ms.saturating_sub(entry.updated_unix_ms) <= STARTUP_KEYFRAME_CACHE_TTL_MS
    });
}

fn prune_over_limit_startup_keyframes(
    cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>,
) {
    while cache.len() > STARTUP_KEYFRAME_CACHE_MAX_ENTRIES {
        let Some(oldest_key) = cache
            .iter()
            .min_by_key(|(_, entry)| entry.updated_unix_ms)
            .map(|(key, _)| key.clone())
        else {
            break;
        };

        cache.remove(&oldest_key);
    }
}

fn next_session_id(camera_name: &str) -> String {
    let seq = WEBRTC_SESSION_SEQ.fetch_add(1, Ordering::Relaxed);
    format!("{}-{}-{seq}", safe_id_part(camera_name), unix_epoch_ms())
}

fn safe_id_part(value: &str) -> String {
    let sanitized = value
        .chars()
        .map(|ch| {
            if ch.is_ascii_alphanumeric() || ch == '-' || ch == '_' {
                ch
            } else {
                '-'
            }
        })
        .collect::<String>();

    if sanitized.is_empty() {
        "camera".to_string()
    } else {
        sanitized
    }
}

fn unix_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(u128::from(u64::MAX)) as u64)
        .unwrap_or(0)
}
