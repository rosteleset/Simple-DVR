# `native/sesame_dvr_native/src/webrtc_live.rs`

Файл: `native/sesame_dvr_native/src/webrtc_live.rs`.

Native WebRTC live runtime обслуживает WHEP offer/answer, ICE candidates, peer connections, RTP sample tracks, H.264/H.265/G.711 codec metadata, startup keyframe cache, session registry, TTL cleanup и fanout samples из ingest path.

## Сводка по группам

- `SDP matching`: 1 функций.
- `codec/config`: 12 функций.
- `public session API`: 5 функций.
- `runtime helpers`: 6 функций.
- `sample fanout`: 14 функций.
- `session registry`: 10 функций.
- `startup keyframe cache`: 11 функций.
- `tests`: 14 функций.
- Всего: 73 функций.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 83: `WebrtcUdpPortRange::new`
Контекст: `WebrtcUdpPortRange`.

Сигнатура: `pub fn new(min: u16, max: u16) -> Result<Option<Self>, String>`.

Параметры: `min: u16, max: u16`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 97: `WebrtcVideoCodec::from_name`
Контекст: `WebrtcVideoCodec`.

Сигнатура: `pub fn from_name(value: &str) -> Option<Self>`.

Параметры: `value: &str`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 105: `WebrtcVideoCodec::mime_type`
Контекст: `WebrtcVideoCodec`.

Сигнатура: `fn mime_type(self) -> &'static str`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 112: `WebrtcVideoCodec::sdp_encoding_names`
Контекст: `WebrtcVideoCodec`.

Сигнатура: `fn sdp_encoding_names(self) -> &'static [&'static str]`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 119: `WebrtcVideoCodec::sdp_fmtp_line`
Контекст: `WebrtcVideoCodec`.

Сигнатура: `fn sdp_fmtp_line(self) -> String`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 128: `WebrtcVideoCodec::label`
Контекст: `WebrtcVideoCodec`.

Сигнатура: `pub fn label(self) -> &'static str`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 137: `WebrtcAudioCodec::from_name`
Контекст: `WebrtcAudioCodec`.

Сигнатура: `pub fn from_name(value: &str) -> Option<Self>`.

Параметры: `value: &str`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 145: `WebrtcAudioCodec::mime_type`
Контекст: `WebrtcAudioCodec`.

Сигнатура: `fn mime_type(self) -> &'static str`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 152: `WebrtcAudioCodec::sdp_encoding_names`
Контекст: `WebrtcAudioCodec`.

Сигнатура: `fn sdp_encoding_names(self) -> &'static [&'static str]`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 159: `WebrtcAudioCodec::label`
Контекст: `WebrtcAudioCodec`.

Сигнатура: `pub fn label(self) -> &'static str`.

Параметры: `self`.

Назначение: Codec/config helper: нормализует codec names, MIME/SDP metadata или UDP port range для WHEP/WebRTC setup.

### line 218: `WebrtcSession::is_expired`
Контекст: `WebrtcSession`.

Сигнатура: `fn is_expired(&self, now_ms: u64) -> bool`.

Параметры: `&self, now_ms: u64`.

Назначение: Session state helper: проверяет TTL/closed/connected состояние конкретной WebRTC session.

### line 228: `whep_offer`
Контекст: `free`.

Сигнатура: `pub fn whep_offer( camera_name: String, offer_sdp: String, video_codec: WebrtcVideoCodec, audio_codec: Option<WebrtcAudioCodec>, sample_plan: WebrtcSamplePlan, udp_port_range: Option<WebrtcUdpPortRange>, ) -> Result<WhepAnswer, String>`.

Параметры: `camera_name: String, offer_sdp: String, video_codec: WebrtcVideoCodec, audio_codec: Option<WebrtcAudioCodec>, sample_plan: WebrtcSamplePlan, udp_port_range: Option<WebrtcUdpPortRange>,`.

Назначение: Public WebRTC session API вызываемый из `lib.rs` NIF layer: создаёт WHEP answer, добавляет ICE, закрывает и перечисляет sessions.

### line 250: `add_ice_candidate`
Контекст: `free`.

Сигнатура: `pub fn add_ice_candidate( camera_name: String, session_id: String, candidate: String, sdp_mid: Option<String>, sdp_mline_index: Option<u16>, username_fragment: Option<String>, ) -> Result<(), String>`.

Параметры: `camera_name: String, session_id: String, candidate: String, sdp_mid: Option<String>, sdp_mline_index: Option<u16>, username_fragment: Option<String>,`.

Назначение: Public WebRTC session API вызываемый из `lib.rs` NIF layer: создаёт WHEP answer, добавляет ICE, закрывает и перечисляет sessions.

### line 289: `close_session`
Контекст: `free`.

Сигнатура: `pub fn close_session(session_id: &str) -> bool`.

Параметры: `session_id: &str`.

Назначение: Public WebRTC session API вызываемый из `lib.rs` NIF layer: создаёт WHEP answer, добавляет ICE, закрывает и перечисляет sessions.

### line 293: `has_any_sessions`
Контекст: `free`.

Сигнатура: `pub fn has_any_sessions() -> bool`.

Параметры: `нет`.

Назначение: Public WebRTC session API вызываемый из `lib.rs` NIF layer: создаёт WHEP answer, добавляет ICE, закрывает и перечисляет sessions.

### line 297: `list_sessions`
Контекст: `free`.

Сигнатура: `pub fn list_sessions() -> Vec<WebrtcSessionSnapshot>`.

Параметры: `нет`.

Назначение: Public WebRTC session API вызываемый из `lib.rs` NIF layer: создаёт WHEP answer, добавляет ICE, закрывает и перечисляет sessions.

### line 325: `broadcast_h264_sample`
Контекст: `free`.

Сигнатура: `pub fn broadcast_h264_sample(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 329: `cache_h264_keyframe`
Контекст: `free`.

Сигнатура: `pub fn cache_h264_keyframe(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 333: `h264_startup_keyframe_fresh`
Контекст: `free`.

Сигнатура: `pub fn h264_startup_keyframe_fresh(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 337: `send_h264_sample_to_session`
Контекст: `free`.

Сигнатура: `pub fn send_h264_sample_to_session( camera_name: &str, session_id: &str, sample: WebrtcSample, ) -> bool`.

Параметры: `camera_name: &str, session_id: &str, sample: WebrtcSample,`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 345: `session_active`
Контекст: `free`.

Сигнатура: `pub fn session_active(camera_name: &str, session_id: &str) -> bool`.

Параметры: `camera_name: &str, session_id: &str`.

Назначение: Внутренний helper native WebRTC live модуля.

### line 354: `broadcast_h265_sample`
Контекст: `free`.

Сигнатура: `pub fn broadcast_h265_sample(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 358: `cache_h265_keyframe`
Контекст: `free`.

Сигнатура: `pub fn cache_h265_keyframe(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 362: `h265_startup_keyframe_fresh`
Контекст: `free`.

Сигнатура: `pub fn h265_startup_keyframe_fresh(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 366: `has_h264_sessions`
Контекст: `free`.

Сигнатура: `pub fn has_h264_sessions(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 370: `has_h265_sessions`
Контекст: `free`.

Сигнатура: `pub fn has_h265_sessions(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 374: `has_pcma_sessions`
Контекст: `free`.

Сигнатура: `pub fn has_pcma_sessions(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 378: `has_pcmu_sessions`
Контекст: `free`.

Сигнатура: `pub fn has_pcmu_sessions(camera_name: &str) -> bool`.

Параметры: `camera_name: &str`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 382: `broadcast_pcma_sample`
Контекст: `free`.

Сигнатура: `pub fn broadcast_pcma_sample(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 386: `broadcast_pcmu_sample`
Контекст: `free`.

Сигнатура: `pub fn broadcast_pcmu_sample(camera_name: &str, sample: WebrtcSample)`.

Параметры: `camera_name: &str, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 390: `broadcast_video_sample`
Контекст: `free`.

Сигнатура: `fn broadcast_video_sample(camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample)`.

Параметры: `camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 424: `has_video_sessions`
Контекст: `free`.

Сигнатура: `fn has_video_sessions(camera_name: &str, codec: WebrtcVideoCodec) -> bool`.

Параметры: `camera_name: &str, codec: WebrtcVideoCodec`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 435: `has_audio_sessions`
Контекст: `free`.

Сигнатура: `fn has_audio_sessions(camera_name: &str, codec: WebrtcAudioCodec) -> bool`.

Параметры: `camera_name: &str, codec: WebrtcAudioCodec`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 446: `cache_video_keyframe`
Контекст: `free`.

Сигнатура: `fn cache_video_keyframe(camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample)`.

Параметры: `camera_name: &str, codec: WebrtcVideoCodec, sample: WebrtcSample`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 469: `cached_video_keyframe`
Контекст: `free`.

Сигнатура: `fn cached_video_keyframe(camera_name: &str, codec: WebrtcVideoCodec) -> Option<WebrtcSample>`.

Параметры: `camera_name: &str, codec: WebrtcVideoCodec`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 479: `startup_keyframe_fresh`
Контекст: `free`.

Сигнатура: `fn startup_keyframe_fresh(camera_name: &str, codec: WebrtcVideoCodec) -> bool`.

Параметры: `camera_name: &str, codec: WebrtcVideoCodec`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 491: `seed_startup_keyframe`
Контекст: `free`.

Сигнатура: `fn seed_startup_keyframe(seed: &StartupKeyframeSender)`.

Параметры: `seed: &StartupKeyframeSender`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 499: `send_video_sample_to_session`
Контекст: `free`.

Сигнатура: `fn send_video_sample_to_session( camera_name: &str, session_id: &str, codec: WebrtcVideoCodec, sample: WebrtcSample, ) -> bool`.

Параметры: `camera_name: &str, session_id: &str, codec: WebrtcVideoCodec, sample: WebrtcSample,`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 532: `broadcast_audio_sample`
Контекст: `free`.

Сигнатура: `fn broadcast_audio_sample(camera_name: &str, codec: WebrtcAudioCodec, sample: WebrtcSample)`.

Параметры: `camera_name: &str, codec: WebrtcAudioCodec, sample: WebrtcSample`.

Назначение: Sample fanout helper: проверяет наличие sessions и отправляет video/audio samples в соответствующие per-session queues.

### line 570: `create_whep_session`
Контекст: `free`.

Сигнатура: `async fn create_whep_session( camera_name: String, offer_sdp: String, video_codec: WebrtcVideoCodec, audio_codec: Option<WebrtcAudioCodec>, sample_plan: WebrtcSamplePlan, udp_port_range: Option<WebrtcUdpPortRange>, ) -> Result<WhepAnswer, String>`.

Параметры: `camera_name: String, offer_sdp: String, video_codec: WebrtcVideoCodec, audio_codec: Option<WebrtcAudioCodec>, sample_plan: WebrtcSamplePlan, udp_port_range: Option<WebrtcUdpPortRange>,`.

Назначение: Async session lifecycle helper: создаёт peer connection/tracks, запускает sample writer и ставит cleanup/reaper tasks.

### line 747: `offer_supports_codec`
Контекст: `free`.

Сигнатура: `fn offer_supports_codec(offer_sdp: &str, codec: WebrtcVideoCodec) -> bool`.

Параметры: `offer_sdp: &str, codec: WebrtcVideoCodec`.

Назначение: SDP capability helper: проверяет, поддерживает ли WHEP offer нужный video/audio codec и clock rate.

### line 751: `offer_supports_audio_codec`
Контекст: `free`.

Сигнатура: `fn offer_supports_audio_codec(offer_sdp: &str, codec: WebrtcAudioCodec) -> bool`.

Параметры: `offer_sdp: &str, codec: WebrtcAudioCodec`.

Назначение: SDP capability helper: проверяет, поддерживает ли WHEP offer нужный video/audio codec и clock rate.

### line 755: `offer_supports_rtpmap`
Контекст: `free`.

Сигнатура: `fn offer_supports_rtpmap(offer_sdp: &str, encoding_names: &[&str], expected_clock: &str) -> bool`.

Параметры: `offer_sdp: &str, encoding_names: &[&str], expected_clock: &str`.

Назначение: SDP capability helper: проверяет, поддерживает ли WHEP offer нужный video/audio codec и clock rate.

### line 794: `tests::offer_supports_h264_rtpmap`
Контекст: `tests`.

Сигнатура: `fn offer_supports_h264_rtpmap()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 802: `tests::offer_supports_h265_rtpmap`
Контекст: `tests`.

Сигнатура: `fn offer_supports_h265_rtpmap()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 810: `tests::offer_supports_hevc_alias_rtpmap_case_insensitively`
Контекст: `tests`.

Сигнатура: `fn offer_supports_hevc_alias_rtpmap_case_insensitively()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 817: `tests::offer_rejects_wrong_video_clock_rate`
Контекст: `tests`.

Сигнатура: `fn offer_rejects_wrong_video_clock_rate()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 824: `tests::offer_supports_pcma_rtpmap`
Контекст: `tests`.

Сигнатура: `fn offer_supports_pcma_rtpmap()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 832: `tests::offer_supports_pcmu_rtpmap`
Контекст: `tests`.

Сигнатура: `fn offer_supports_pcmu_rtpmap()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 840: `tests::offer_rejects_wrong_audio_clock_rate`
Контекст: `tests`.

Сигнатура: `fn offer_rejects_wrong_audio_clock_rate()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 847: `tests::udp_port_range_accepts_disabled_or_bounded_range`
Контекст: `tests`.

Сигнатура: `fn udp_port_range_accepts_disabled_or_bounded_range()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 861: `tests::unconnected_sessions_expire_after_connect_timeout`
Контекст: `tests`.

Сигнатура: `fn unconnected_sessions_expire_after_connect_timeout()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 879: `tests::connected_sessions_live_until_session_ttl`
Контекст: `tests`.

Сигнатура: `fn connected_sessions_live_until_session_ttl()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 897: `tests::closed_sessions_expire_immediately`
Контекст: `tests`.

Сигнатура: `fn closed_sessions_expire_immediately()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 902: `tests::startup_keyframe_cache_keeps_recent_keyframes`
Контекст: `tests`.

Сигнатура: `fn startup_keyframe_cache_keeps_recent_keyframes()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 919: `tests::startup_keyframe_cache_ignores_non_keyframes`
Контекст: `tests`.

Сигнатура: `fn startup_keyframe_cache_ignores_non_keyframes()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 933: `tests::startup_keyframe_cache_expires_old_keyframes`
Контекст: `tests`.

Сигнатура: `fn startup_keyframe_cache_expires_old_keyframes()`.

Параметры: `нет`.

Назначение: Unit-тест WebRTC live runtime: проверяет SDP codec matching, UDP port range или session/keyframe lifecycle.

### line 956: `install_connection_cleanup`
Контекст: `free`.

Сигнатура: `fn install_connection_cleanup( pc: &Arc<RTCPeerConnection>, session_id: String, connected: Arc<AtomicBool>, startup_keyframe_sender: StartupKeyframeSender, )`.

Параметры: `pc: &Arc<RTCPeerConnection>, session_id: String, connected: Arc<AtomicBool>, startup_keyframe_sender: StartupKeyframeSender,`.

Назначение: Async session lifecycle helper: создаёт peer connection/tracks, запускает sample writer и ставит cleanup/reaper tasks.

### line 987: `spawn_sample_writer`
Контекст: `free`.

Сигнатура: `fn spawn_sample_writer( writer_state: WebrtcWriterState, track: Arc<TrackLocalStaticSample>, mut receiver: mpsc::Receiver<WebrtcSample>, kind: SampleKind, )`.

Параметры: `writer_state: WebrtcWriterState, track: Arc<TrackLocalStaticSample>, mut receiver: mpsc::Receiver<WebrtcSample>, kind: SampleKind,`.

Назначение: Async session lifecycle helper: создаёт peer connection/tracks, запускает sample writer и ставит cleanup/reaper tasks.

### line 1035: `remove_session`
Контекст: `free`.

Сигнатура: `fn remove_session(session_id: &str) -> Option<Arc<WebrtcSession>>`.

Параметры: `session_id: &str`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1045: `remove_session_if_expired`
Контекст: `free`.

Сигнатура: `fn remove_session_if_expired(session_id: &str) -> bool`.

Параметры: `session_id: &str`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1064: `prune_expired_sessions`
Контекст: `free`.

Сигнатура: `fn prune_expired_sessions(sessions: &mut HashMap<String, Arc<WebrtcSession>>)`.

Параметры: `sessions: &mut HashMap<String, Arc<WebrtcSession>>`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1084: `retire_session`
Контекст: `free`.

Сигнатура: `fn retire_session(session: Arc<WebrtcSession>)`.

Параметры: `session: Arc<WebrtcSession>`.

Назначение: Async session lifecycle helper: создаёт peer connection/tracks, запускает sample writer и ставит cleanup/reaper tasks.

### line 1101: `spawn_session_reaper`
Контекст: `free`.

Сигнатура: `fn spawn_session_reaper(session_id: String, delay_ms: u64)`.

Параметры: `session_id: String, delay_ms: u64`.

Назначение: Async session lifecycle helper: создаёт peer connection/tracks, запускает sample writer и ставит cleanup/reaper tasks.

### line 1110: `session_expired`
Контекст: `free`.

Сигнатура: `fn session_expired(created_unix_ms: u64, closed: bool, connected: bool, now_ms: u64) -> bool`.

Параметры: `created_unix_ms: u64, closed: bool, connected: bool, now_ms: u64`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1116: `decrement_session_count`
Контекст: `free`.

Сигнатура: `fn decrement_session_count()`.

Параметры: `нет`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1132: `sessions_guard`
Контекст: `free`.

Сигнатура: `fn sessions_guard() -> MutexGuard<'static, HashMap<String, Arc<WebrtcSession>>>`.

Параметры: `нет`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1138: `startup_keyframes_guard`
Контекст: `free`.

Сигнатура: `fn startup_keyframes_guard( ) -> MutexGuard<'static, HashMap<(String, WebrtcVideoCodec), CachedVideoSample>>`.

Параметры: `нет`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 1145: `prune_expired_startup_keyframes`
Контекст: `free`.

Сигнатура: `fn prune_expired_startup_keyframes( cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>, now_ms: u64, )`.

Параметры: `cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>, now_ms: u64,`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 1154: `prune_over_limit_startup_keyframes`
Контекст: `free`.

Сигнатура: `fn prune_over_limit_startup_keyframes( cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>, )`.

Параметры: `cache: &mut HashMap<(String, WebrtcVideoCodec), CachedVideoSample>,`.

Назначение: Startup keyframe cache helper: хранит последние keyframes по camera/codec и seed-ит новые sessions свежим sample.

### line 1170: `next_session_id`
Контекст: `free`.

Сигнатура: `fn next_session_id(camera_name: &str) -> String`.

Параметры: `camera_name: &str`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1175: `safe_id_part`
Контекст: `free`.

Сигнатура: `fn safe_id_part(value: &str) -> String`.

Параметры: `value: &str`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.

### line 1194: `unix_epoch_ms`
Контекст: `free`.

Сигнатура: `fn unix_epoch_ms() -> u64`.

Параметры: `нет`.

Назначение: Session registry helper: обслуживает global sessions map, TTL/closed state, ids и safe locking/access.
