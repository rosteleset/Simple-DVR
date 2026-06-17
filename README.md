# Sesame DVR

A lightweight DVR service built with Elixir + FFmpeg for:

- live HLS streaming from cameras and other video source URLs;
- archive playback by time range;
- MP4 archive export;
- automatic retention cleanup using `retentionDays`;
- native WebRTC/WHEP playback for H.264 and browser-supported HEVC live streams
  with optional G.711 audio passthrough.

Repository: `https://gitap.ru/SesameWare/SesameDVR.git`

## What the service does

- Starts and supervises one ingest producer per enabled camera from `config.json`.
- Adds, removes, starts, stops, and modifies streams at runtime through HTTP API or CLI.
- Provides a built-in web panel for stream administration and archive monitoring.
- Stores durable archive segments under the default volume `/var/dvr/segments/<camera>/...` or configured `storage` volumes.
- Uses `ffmpeg_nif` as the default protected ingest producer: FFmpeg libraries run through a Rustler NIF instead of one external `ffmpeg` OS process per compatible stream and write self-initializing fMP4 segments directly into the archive volume.
- Supports static JPEG sources: an uploaded JPEG is stored under `/var/dvr/static-sources` and `ffmpeg_nif` turns it into a static H.264/fMP4 stream for archive/HLS and WHEP.
- Indexes DVR segments through hour indexes and per-volume catalogs for fast restarts and cheap archive status checks.
- Serves live and archive playlists over HTTP.
- Generates minute MP4 preview clips in `/var/dvr/previews/<camera>/YYYY-MM-DD/HH/*.mp4`
  by default and, when enabled, matching JPEG previews. MP4 preview caching can
  be disabled so preview endpoints serve the nearest archive segment instead.
- Stores ONVIF motion-event JSONL files under `/var/dvr/onvif-events`.
- Runs retention cleanup inside the Elixir supervision tree.
- Enforces license limits for cameras, retention, and active playback client users.

## Quick Start

1. Install Elixir/Erlang and media tools for source/dev runs. Production
   protected installs use the artifact-only flow from
   [docs/INSTALL-PROTECTED.ru.md](./docs/INSTALL-PROTECTED.ru.md); customer
   servers do not need source code, Mix, or Cargo.

2. Copy the config template:

```bash
cp config.example.json config.json
```

3. Update `source` URLs and camera settings in `config.json`.

4. Install Mix dependencies and run tests:

```bash
mix deps.get
mix test
```

5. Run locally:

```bash
mix run --no-halt
```

If you use the default `/var/dvr`, run the service as the same user that should own DVR files.

## Main endpoints

- `GET /:camera/live.m3u8` (aliases: `index.m3u8`, `video.m3u8`, `*.fmp4.m3u8`)
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>&sliding=1` growing archive HLS playlist for opt-in embed playback
- `GET /:camera/motion_dvr.m3u8?start=<ISO>&end=<ISO>` motion-only archive HLS playlist for the embed player
- `GET /:camera/motion_dvr_map.json?start=<ISO>&end=<ISO>` media-time to archive-time map for motion-only playback
- `GET /:camera/timelapse.m3u8` full saved timelapse HLS playlist when per-stream timelapse recording is enabled; optional `start=<ISO>&end=<ISO>` limits it to an archive window
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/embed.html?dvr=true&token=<token>` user embed player
- `POST /:camera/whep/` native WebRTC/WHEP SDP offer endpoint
- `DELETE /:camera/whep/:session_id` native WebRTC/WHEP session cleanup
- `GET /:camera/recording_status.json`
- `GET /:camera/motion_events.json?from=<unix>&to=<unix>` ONVIF motion events for the timeline
- `GET /:camera/preview.mp4` latest MP4 preview or nearest archive segment when MP4 preview caching is disabled
- `GET /:camera/preview.jpg` latest JPEG preview when `previewJpegEnabled` is enabled
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /:camera/:timestamp-preview.jpg` JPEG preview nearest to the Unix timestamp
- `GET /dvr/...` direct DVR file access
- `GET /dvr/v/:volume_id/...` direct DVR file access for MultiVolume archive data
- `GET /admin` built-in administration, monitoring, and server dashboard panel
- `GET /dashboard` compatibility redirect to `/admin#dashboard`
- `GET /api/system/status`
- `GET /api/system/ingest_profile`
- `GET /api/system/version`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/storage/volumes`
- `GET /api/storage/catalog-jobs/:job_id`
- `POST /api/storage/volumes/:volume_id/audit`
- `POST /api/storage/volumes/:volume_id/rebuild-catalog`
- `POST /api/storage/volumes/:volume_id/enable`
- `POST /api/storage/volumes/:volume_id/disable`
- `POST /api/storage/volumes/:volume_id/writable-on`
- `POST /api/storage/volumes/:volume_id/writable-off`
- `POST /api/storage/volumes/:volume_id/drain`
- `GET /api/onvif/devices`
- `POST /api/onvif/devices/scan`
- `POST /api/onvif/devices/scan-stream`
- `POST /api/onvif/devices`
- `PUT /api/onvif/devices/:id` or `PATCH /api/onvif/devices/:id`
- `POST /api/onvif/devices/:id/check`
- `DELETE /api/onvif/devices/:id`
- `GET /api/onvif/devices/:id/events` (`from`/`to` filters the returned page; initial `motionTransition.from=null` samples are hidden from the list. `page`/`pageSize` and `before`/`after` load list chunks. `timeline=true` adds a bounded timeline chunk; use `timelineFrom`/`timelineTo` to choose the chunk, `timelineCarry=true` to include the last event before the chunk, and `events=false` for timeline-only reads.)
- `GET /api/onvif/devices/:id/events/status`
- `POST /api/onvif/devices/:id/events/subscribe`
- `POST /api/onvif/devices/:id/events/unsubscribe`
- `GET /api/onvif/events/subscriptions`
- `POST /api/onvif/events/subscriptions/bulk`
- `GET /api/streams`
- `GET /api/streams/:name`
- `GET /api/streams/:name/logs`
- `GET /api/streams/:name/ffprobe`
- `POST /api/streams/:name/ffprobe`
- `PUT /api/streams/:name/static-image` upload a JPEG source for `sourceType=image`
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name` or `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`
- `GET /streamer/api/v3/streams`
- `GET /streamer/api/v3/streams/:name`
- `PUT /streamer/api/v3/streams/:name`

Playback and media endpoints (`m3u8`, `/dvr/...`, `/dvr/v/...`, previews,
recording status, and archive MP4 export) include CORS headers for cross-origin
player pages.
Management API endpoints under `/api/...` do not expose CORS headers.
`recording_status.json` returns Flussonic-compatible archive ranges with integer
Unix `from` values and integer `duration` values in seconds.

Full HTTP API reference, including management, playback, ONVIF, SesameAgent,
push-ingest, and Flussonic-compatible endpoints:
[docs/sesame-dvr-api.ru.md](./docs/sesame-dvr-api.ru.md).
Prometheus/OpenMetrics setup and API examples:
[docs/prometheus-metrics-endpoint.ru.md](./docs/prometheus-metrics-endpoint.ru.md).

Protected deployment is documented in
[docs/INSTALL-PROTECTED.ru.md](./docs/INSTALL-PROTECTED.ru.md). Public
evaluation install is documented in
[docs/TRIAL-INSTALL.ru.md](./docs/TRIAL-INSTALL.ru.md).

The native Sesame DVR WHEP endpoint is served by the application itself.
RTMP/SRS publishing is no longer part of the runtime path; legacy config keys
such as `rtmpPushUrl` are ignored when old configs are loaded.

## Configuration

See [config.example.json](./config.example.json).

Key parameters:

- `dvrRoot`: base DVR directory (defaults to `/var/dvr`); for the default SingleVolume, segments are written to `dvrRoot/segments`, timelapse clips to `dvrRoot/timelapse`, preview clips to `dvrRoot/previews`, uploaded static JPEG stream sources to `dvrRoot/static-sources`, and ONVIF event JSONL files to `dvrRoot/onvif-events`
- `storage`: optional SingleVolume/MultiVolume storage block; without it Sesame DVR uses volume `default` with root=`dvrRoot`. In MultiVolume mode archive URLs use `/dvr/v/<volume_id>/...`, and the writer selects a volume with policy `single`, `round_robin`, `weighted_round_robin`, or `least_used`.
- `previewEnabled`: enables periodic preview clip generation; can be disabled for large installations
- `previewMp4CacheEnabled`: when true, stores separate MP4 preview files using `previewDuration`; when false, no MP4 preview files are written and MP4 preview endpoints serve the nearest archive segment instead
- `previewJpegEnabled`: additionally stores JPEG previews next to MP4 previews and serves them through `/:camera/preview.jpg` and `/:camera/:timestamp-preview.jpg`
- `previewJpegScale`: JPEG preview width, one of `240p`, `320p`, `480p`, `720p`, `1080p`, or `original`; defaults to `320p`
- `previewCheckInterval`, `previewMaxConcurrency`, `previewMinIntervalMs`: scan interval, concurrency, and minimum retry interval for preview generation per camera
- `ffprobeMaxConcurrency`: global limit for concurrently running ffprobe tasks, defaults to 3
- `onvifEventPullIntervalMs`: default ONVIF PullPoint event polling interval in milliseconds, defaults to `5000`. A device-level `eventsPullIntervalMs` overrides it; the admin UI edits both values in seconds.
- `segmentDuration`: HLS segment duration (seconds)
- `liveWindow`: live window size (segments)
- `ingestProducer`: ingest producer, only `ffmpeg_nif` is supported; an unavailable native library fails startup with `ffmpeg_nif_unavailable`.
- `cleanupIntervalMinutes`: cleanup interval
- `archiveStaleRestartEnabled`: stale-archive watchdog; when the ingest producer is alive but new segments stop appearing, the stream is restarted
- `archiveStaleRestartAfterSeconds`: stale-archive delay before restarting the ingest producer, defaults to 300 seconds
- `authBackendUrl`: optional global authorization backend URL compatible with Flussonic play auth requests
- `metricsAuthMode`: `/metrics` availability/auth mode for Prometheus/OpenMetrics: `disabled`, `none`, `bearer`, or `basic`; `disabled` makes `/metrics` return `404`
- `metricsBearerToken`, `metricsBasicUsername`, `metricsBasicPassword`: write-only `/metrics` credentials; only hashes are stored in `config.json`
- `webrtcUdpPortRange`: optional UDP port range for native WebRTC ICE sockets, for example `40000-40100`; leave empty or omit it to use the OS ephemeral range
- `cameras[]`: camera list (`name`, `source`, `sourceType`, `enabled`, `retentionDays`, `timelapseEnabled`, `timelapseFramesPerHour`, `timelapseRetentionDays`, `timelapsePlaybackFps`, `disableAudio`, `ingestProducer`, `authMode`, `authToken`)
- `name`: stable camera id used in API paths, archive paths, and stream names; `/`, `.`, and `..` are rejected, use `_` or `-` instead of path separators
- `sourceType`: input mode, one of `direct`, `udp_multicast`, `push`, or `image`. `udp_multicast` accepts UDP multicast input through native ingest; `image` stores a JPEG source on the server and generates a static video stream from it; long-term archive is disabled by default, but the stream still keeps the last `liveWindow` fMP4 segments as a live buffer.
- `source`: input URL or path for the camera stream; for `sourceType=udp_multicast` use a UDP multicast URL such as `udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000`; for `sourceType=image` this is the stored JPEG path under `dvrRoot/static-sources`, optionally with a version query after upload
- `enabled`: desired persisted state; enabled streams start at service boot, while disabled streams stay in config
- `retentionDays`: retention in days by default; strings can use `d`, `h`, or `m`, for example `1`, `3d`, `6h`, `180m`. String values are preserved in `config.json` and shown back in the UI as entered; numeric values are treated as days for backward compatibility. If the active license has `limits.retentionDays`, stream settings above that value are rejected and cleanup caps existing or unset stream retention to the license limit.
- `timelapseEnabled`: enables a separate timelapse archive for the stream. It stores short self-initializing fMP4 snippets sampled from committed archive segments and exposes them through `/:camera/timelapse.m3u8`; optional `start`/`end` query parameters limit the playlist to a real archive window.
- `timelapseFramesPerHour`: target sampling cadence for timelapse, default `60`. The writer stores at most one timelapse frame per archive segment/slot, so the effective maximum is also bounded by archive segment cadence and keyframe cadence.
- `timelapseRetentionDays`: independent timelapse retention using the same `d`/`h`/`m` format as `retentionDays`; numeric values are days for backward compatibility. If unset, timelapse cleanup is limited only by the active license cap.
- `timelapsePlaybackFps`: FPS used by the timelapse HLS playlist, default `25`.
- `disableAudio`: forced audio off switch. When it is `false`, Sesame DVR decides per output: HLS writes only copy-compatible audio, and WebRTC publishes only supported passthrough codecs.
- `authMode`: playback authorization mode for stream playback endpoints: HLS playlists, player/archive metadata, previews, MP4 export, and Sesame DVR WHEP: `none`, `static`, or `authBackend`
- `authToken`: static playback token for `authMode=static`; clients pass it as `?token=...`
- `onvifDevices[]`: saved ONVIF inventory (`id`, `name`, `host`, `port`, `path`, `username`, `password`, `enabled`, `eventsEnabled`, optional `eventsPullIntervalMs`, and cached check metadata). If ONVIF capabilities advertise Events/Device XAddr on a different host, Sesame DVR rewrites that XAddr to the configured device host/port so PullPoint still works behind NAT/VPN and with cameras that publish an unreachable address. `eventsEnabled` persists the desired ONVIF PullPoint event collector state; enabled collectors are restarted at service boot and listed by `/api/onvif/events/subscriptions`. Each collector schedules the next PullMessages request only after the previous request returns, so polling does not create overlapping per-device request queues.

Additional DVR index runtime tuning is configured through environment variables:

- `SESAME_DVR_SEGMENT_INDEX_APPLY_DELAY_MS`: small coalescing window before pending segment events are applied inside each `SegmentIndex`, defaults to `250`. This batches `writer_committed` archive segment notifications without changing archive durability; set to `0` for immediate apply in tests or troubleshooting.
- `SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`: compatibility grace period before `segment_index_recent_reconcile_needed` for a fresh `mtime` on the current/previous hour directory, defaults to `2000`. The production catalog-storage path does not use the old recursive filesystem watcher, but the setting is kept for manual/test reconciliation paths; set it to `0` to disable the grace period.
- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_AFTER_MS`: idle delay before a high-memory `SegmentIndex` process performs delayed GC/hibernate, defaults to `15000`. Set it to `0` to disable delayed heap shrink.
- `SESAME_DVR_SEGMENT_INDEX_HEAP_SHRINK_THRESHOLD_BYTES`: per-process memory threshold for delayed `SegmentIndex` heap shrink, defaults to `67108864` bytes. Below this threshold no shrink timer is scheduled.
- `SESAME_DVR_STREAM_BULK_CONCURRENCY`: max parallel stream start/stop/enable/disable runtime operations for `POST /api/streams/bulk`, defaults to `20`. Bulk enable/disable writes persistent config once per batch, then restarts affected stream runtimes with this concurrency limit. Delete remains serialized.
- `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS`: idle debounce before `ArchiveIndexQueue` flushes pending hour-index updates into `global_segment_catalog.term`, defaults to `10000`.
- `SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS`: maximum delay for a dirty archive catalog under continuous ingest, defaults to `60000`. Hour `.term` indexes are still written immediately; this only coalesces the global catalog snapshot.
- `SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH`: max segment registrations handled by one `ArchiveIndexQueue` batch, defaults to `128`.

`ffmpeg_nif` is the only ingest backend. It opens the input with libavformat, writes self-initializing fMP4 segments directly into the archive volume, forwards native H.264 plus browser-supported HEVC WebRTC/WHEP, supports G.711 PCMA/PCMU WebRTC audio passthrough, and can generate static H.264/fMP4 live HLS plus WHEP samples from a JPEG source. Protected runtime has no CLI fallback when the native `.so` is unavailable. Build the local NIF with:

```bash
scripts/build-sesame-dvr-native.sh
```

### Native WebRTC/WHEP

The `/:camera/whep/` endpoint accepts a browser SDP offer with
`content-type: application/sdp`, creates a native WebRTC session in the Rust NIF
using `webrtc-rs`, and returns an SDP answer with `201 Created` and a `Location`
header. ICE, DTLS, SRTP, RTP, and RTCP are handled by the WebRTC library; the
ingest hot path only broadcasts copied H.264/HEVC video samples and optional
G.711 audio packets from the existing libavformat packet loop. HEVC is selected
only when the camera metadata reports HEVC/H.265 and the browser offer
advertises `H265/90000` or `HEVC/90000`.
Set `webrtcUdpPortRange`, for example `40000-40100`, when deployments need a
narrow firewall allowlist for WebRTC UDP traffic.

Current experimental scope:

- H.264/AVC or HEVC/H.265 video copy path;
- optional G.711 audio passthrough for `pcm_alaw`/`pcm_mulaw` as WebRTC
  `PCMA/8000` or `PCMU/8000`;
- no transcoding;
- HEVC playback depends on browser `video/H265`/`video/HEVC` WebRTC support;
- no TURN/STUN configuration yet, so initial testing should use direct
  connectivity to the Sesame DVR host.

## Web admin panel

The full-screen user player is available at `/:camera/embed.html`. For example:
`https://example.net/cam1/embed.html?dvr=true&token=<token>`.
It uses the existing live HLS, DVR timeline, archive seek, and MP4 export endpoints. For `authMode=static`, pass the playback token as the `token` query parameter; `dvr=false` hides archive controls.
By default archive playback uses the legacy finite VOD playlist for compatibility. Integrations can opt into a growing archive playlist with `archive_playlist=sliding`; the embed player then requests `dvr.m3u8` with `sliding=1` and the server returns an HLS `EVENT` playlist without `#EXT-X-ENDLIST`, extending the archive window while playback advances. This mode is only used through hls.js; native HLS browsers stay on the finite VOD playlist.
The embed player also has a motion-only archive mode. It requests `motion_dvr.m3u8` plus `motion_dvr_map.json`, plays only ONVIF motion windows with padding, and keeps the UI timeline in real archive time. Media fragments are served through an internal `motion-segment` proxy that rewrites fMP4 decode timestamps into one continuous media timeline, so hls.js can skip non-motion gaps without changing the media source between events.
If a stream has timelapse recording enabled, the embed player offers a Timelapse archive mode backed by `timelapse.m3u8`. In this mode the UI switches to a simple media timeline without archive availability or motion-event bars; tick labels use the compressed timelapse media time derived from `timelapseFramesPerHour` and `timelapsePlaybackFps`.

Open `http://127.0.0.1:3000/admin` to manage streams and monitor archive availability from a browser.

The admin UI supports direct stream links. Open
`/admin?stream=<urlencoded-stream-name>&tab=manage` to select a stream and show its
`Управление` tab immediately; if `tab` is omitted, a stream link also defaults to
`manage`. Other supported stream tabs are `monitor`, `webrtc`, `logs`, and
`ffprobe`. Token preload can be combined with the same URL, for example
`/admin?token=<management-token>&stream=cam1&tab=manage`; the token is still
stored in `sessionStorage` and removed from the address bar.

The panel can:

- list streams with current `enabled`, `runtimeDesired`, `running`, archive-writing, supervisor, restart, PID, and ingest uptime from `GET /api/streams`
- show list tags from `ffprobeSummary`: video codec, audio codec, bitrate, and native WebRTC readiness
- filter the stream list by clicking aggregate summary cards
- show aggregate stream counters for total, enabled, disabled, archive-writing, enabled streams not writing archive, running ingest producers, streams without a producer, streams with the last ffprobe error, and restarting
- search and paginate streams by name/source URL, select the visible page, and run bulk start/stop/enable/disable/delete actions
- add, modify, temporarily start/stop runtime, persistently enable/disable, and delete streams through the management API
- configure global `Auth backend URL` and per-stream playback authorization mode/token
- show bounded in-memory stdout/stderr-style logs from the selected stream's ingest producer
- show the bounded in-memory global Sesame DVR event log for stream management, ingest lifecycle, retention cleanup, archive indexing, previews, and exports
- show the last saved `ffprobe` stream information in the `Ffprobe info` tab and run ffprobe on demand
- keep FFmpeg CLI argument editing out of the normal admin surface
- show client sessions in the `Clients` tab: active playback client users, active native WebRTC/WHEP clients, and recent HLS playlist/segment clients observed by Sesame DVR
- scan and manage saved ONVIF devices in one ONVIF camera list; rows include PullPoint event collector runtime when event recording is enabled
- open an ONVIF detail screen from a camera row, then switch between `Журнал событий движения`, `Редактировать устройство`, and `ONVIF возможности`; linked streams still jump to `Потоки`, and selected streams can jump back to the matching ONVIF detail screen
- manage persistent ONVIF PullPoint event collectors from the unified ONVIF list with bulk start/stop actions while preserving `eventsEnabled`
- show a shared two-lane timeline in the motion event log: linked stream archive intervals and ONVIF motion=true intervals on the same scale, with hover tooltips for each interval
- inspect ONVIF capabilities in the detail screen: the capability list stays on the left and the selected capability workbench opens on the right
- show server state in the `Dashboard` tab from `GET /api/system/status` and `GET /api/system/ingest_profile`: CPU/core load, load average, RAM/swap, OS process counts and top processes, per-stream ingest CPU/stage counters, network counters/rates, disk usage, lightweight file write/delete rates, stream count gauges, and BEAM memory/process diagnostics
- manage `storage` volumes in Settings: SingleVolume/MultiVolume, write policy, audit, rebuild catalog, enable/disable volume, and writable on/off/drain
- show the archive timeline from `/:camera/recording_status.json`
- play live HLS from `/:camera/live.m3u8`
- play live WebRTC through the native Sesame DVR WHEP endpoint for H.264 streams and HEVC streams when the browser supports HEVC WebRTC
- play archive HLS from `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- optionally play archive HLS through a growing `EVENT` playlist when the embed URL has `archive_playlist=sliding`
- play archive in motion-only mode from `/:camera/motion_dvr.m3u8`, skipping non-motion gaps while mapping playback position back to real archive time
- play archive in timelapse mode from `/:camera/timelapse.m3u8` when per-stream timelapse recording is enabled
- build an MP4 archive link using `/:camera/archive-:from-:duration.mp4`
- require an explicit export-selection mode on the embed timeline, so motion interval clicks do not accidentally change the MP4 export selection
- show the selected stream's playback/archive and management API URLs with one-click copy buttons

The old `/dashboard` URL redirects to `/admin#dashboard` for compatibility.

The admin UI, dashboard, and embed/player load interface strings through
`/i18n/index.json` plus one language file per locale, for example
`/i18n/ru.json` or `/i18n/en.json`. Translation keys are stable English ids.
The persisted `interfaceLanguage` config field selects the default UI language;
it defaults to `ru` and can be changed from Settings. Player pages can also be
opened with `?lang=<code>` for a per-link override.

The static `/admin` page is served by the application, but management and system-status data still go through `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/*` and use the same local-only/token protection. For production access, prefer an SSH tunnel to `127.0.0.1:3000`; if you intentionally expose remote management, configure a token and set `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true`.

The panel can preload a token from `/admin?token=<token>` or `/dashboard?token=<token>`; `management_token` and `managementToken` are also accepted. The browser saves it to `sessionStorage` and removes the token from the address bar. Query-string tokens can still appear in access logs before that cleanup, so treat such links as sensitive.

Settings can rotate the management token. The server returns the generated token once, stores only `managementTokenHash` in `config.json`, and the panel keeps the new token in `sessionStorage`. Once `managementTokenHash` is present, it becomes the effective token source and the old `SESAME_DVR_MANAGEMENT_TOKEN` environment value is no longer accepted; the environment token is only a bootstrap/fallback before the first rotation. If the rotated token is lost, remove `managementTokenHash` from the config out of band and restart the service to fall back to the environment token.

When the panel is opened through the Elixir port `3000`, native WHEP is
available on the same origin. `WHEP base URL` is now only needed when the panel
must explicitly point at a different Sesame DVR/nginx origin.

The stream-list `WebRTC ready`/`WebRTC HEVC` tag means the latest stream
metadata reports H.264/AVC or HEVC/H.265 video and the browser can attempt
native WHEP playback. It does not prove that ICE/DTLS connected or that the
browser decoded frames; for browser playback diagnostics, distinguish WHEP
session establishment, ICE connection state, and actual playback in the video
element.

Sesame DVR does not run ffprobe automatically. Running `ffmpeg_nif` streams fill the ffprobe-compatible cache from libavformat metadata after the input opens, and the cache is reused while the stream `source` and stored input args stay unchanged. The admin panel or `POST /api/streams/:name/ffprobe` still runs real ffprobe on demand for diagnostics only. The global `ffprobeMaxConcurrency` setting limits those manual ffprobe tasks. If ffprobe fails, the last manual error is stored in `ffprobeSummary` until runtime libavformat metadata or a later manual ffprobe replaces it.

Playback authorization applies to stream playback endpoints: HLS playlists, player/archive metadata, previews, MP4 export, and Sesame DVR `/:camera/whep/`. DVR segment URLs under `/dvr/...` and `/dvr/v/...` are not tokenized by generated playlists. `authBackend` calls the configured `authBackendUrl` with Flussonic-compatible play auth query parameters; fields that Sesame DVR does not track are sent as `NonAvailable`.

`GET /api/sessions` returns `playbackClients`: total active playback client users, HLS/WebRTC breakdown, and the effective license limit. A client user is identified by `client_ip + User-Agent`; HLS activity lives for a short TTL after the latest playlist/segment request, while WebRTC comes from the live WHEP registry. If the license has `limits.maxClientUsers` or legacy `limits.maxClientConnections`, a new HLS/WHEP client above the limit receives `max_client_users_exceeded`.

## Hot stream management

Runtime stream management synchronizes the camera supervisor without restarting the service. `enable` and `disable` update the in-memory config, write the normalized `config.json`, and change whether the stream starts after service restart. `start` and `stop` only change the current runtime state: they can temporarily start a disabled stream or temporarily stop an enabled stream until the next explicit enable/disable/config change or service restart. Deleting a stream stops its runtime processes and removes it from config, but it does not delete existing DVR files.

Security defaults:

- management API is local-only by default: direct loopback requests are accepted, proxied requests with non-local `X-Forwarded-For`/`X-Real-IP` are rejected
- set `SESAME_DVR_MANAGEMENT_TOKEN` to require `Authorization: Bearer <token>`, `Authorization: <token>`, or `X-Management-Token: <token>`
- after token rotation from Settings, `managementTokenHash` in `config.json` takes precedence over `SESAME_DVR_MANAGEMENT_TOKEN`
- remote management requires both `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true` and a valid token

HTTP API examples:

```bash
curl http://127.0.0.1:3000/api/streams

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true,"retentionDays":7}'

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"multicast_cam","sourceType":"udp_multicast","source":"udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000","enabled":true}'

curl -X PUT http://127.0.0.1:3000/api/streams/static_cam/static-image \
  -H 'content-type: image/jpeg' \
  --data-binary @/path/to/image.jpg

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"static_cam","sourceType":"image","source":"/var/dvr/static-sources/static_cam.jpg","enabled":true}'

curl -X PUT http://127.0.0.1:3000/api/streams/cam3 \
  -H 'content-type: application/json' \
  -d '{"source":"rtsp://login:password@camera-host/new-stream","disableAudio":true,"retentionDays":"6h"}'

curl -X POST http://127.0.0.1:3000/api/streams/cam3/stop
curl -X POST http://127.0.0.1:3000/api/streams/cam3/start
curl -X POST http://127.0.0.1:3000/api/streams/cam3/restart
curl -X POST http://127.0.0.1:3000/api/streams/cam3/disable
curl -X POST http://127.0.0.1:3000/api/streams/cam3/enable
curl http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X POST http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X DELETE http://127.0.0.1:3000/api/streams/cam3

curl -X POST http://127.0.0.1:3000/api/streams/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","names":["cam1","cam2"]}'

# POST /api/streams/bulk returns 202 and a job id.
curl http://127.0.0.1:3000/api/streams/bulk/bulk-1

curl http://127.0.0.1:3000/api/storage/volumes
curl -X POST http://127.0.0.1:3000/api/storage/volumes/default/audit
curl -X POST http://127.0.0.1:3000/api/storage/volumes/default/rebuild-catalog

curl -X POST http://127.0.0.1:3000/api/onvif/devices/scan-stream \
  -H 'content-type: application/json' \
  -d '{"name":"cam1","dryRun":true}'

# Flussonic-compatible stream management facade.
curl -X PUT http://127.0.0.1:3000/streamer/api/v3/streams/sib.lenina18 \
  -H 'content-type: application/json' \
  -H 'authorization: <management-token>' \
  -d '{"name":"sib.lenina18","disabled":false,"inputs":[{"url":"rtsp://camera/stream"}],"dvr":{"expiration":259200,"reference":"raid"},"on_play":{"url":"https://auth.example/check-token"}}'

# Flussonic delete operation is intentionally represented as disable.
curl -X PUT http://127.0.0.1:3000/streamer/api/v3/streams/sib.lenina18 \
  -H 'content-type: application/json' \
  -H 'authorization: <management-token>' \
  -d '{"name":"sib.lenina18","disabled":true}'

curl 'http://127.0.0.1:3000/streamer/api/v3/streams?select=name&stats.alive=false&stats.running=true&limit=1000&stats.bytes_in=0' \
  -H 'authorization: <management-token>'

# Prometheus/OpenMetrics endpoint. Depending on metricsAuthMode, use disabled,
# no auth, Authorization: Bearer <metrics-token>, or Basic auth.
curl http://127.0.0.1:3000/metrics
```

The Flussonic-compatible `PUT /streamer/api/v3/streams/:name` maps
`inputs[0].url` to `source`, `disabled` to `enabled`, `dvr.expiration` seconds
to `retentionDays`, and `on_play.url` to the global `authBackendUrl` plus
per-stream `authMode=authBackend`. `segment_count`, per-stream
`segment_duration`, title, thumbnails, and other Flussonic-only metadata are
accepted but not persisted because Sesame DVR keeps those settings globally or
does not model them.

`stats.bytes_in` is derived from the native ingest input byte counter. It is
reported as `0` when the stream is stopped or no input packet was received in
the last 30 seconds, so
`stats.alive=false&stats.running=true&stats.bytes_in=0` finds running streams
that are not currently receiving camera data rather than streams that merely
stopped writing archive segments. `stats.bytes_in_total` exposes the cumulative
native ingest byte counter for the current producer process.

CLI examples:

```bash
mix sesame_dvr.streams list
mix sesame_dvr.streams add --name cam3 --source rtsp://login:password@camera-host/stream --retention-days 7
mix sesame_dvr.streams modify cam3 --source rtsp://login:password@camera-host/new-stream --disable-audio --retention-days 180m
mix sesame_dvr.streams stop cam3
mix sesame_dvr.streams start cam3
mix sesame_dvr.streams disable cam3
mix sesame_dvr.streams enable cam3
mix sesame_dvr.streams delete cam3
mix sesame_dvr.streams bulk start cam1 cam2
mix sesame_dvr.streams bulk-status bulk-1
mix sesame_dvr.streams stop cam1 cam2
```

When a token is configured, pass it as `--token <token>` or export `SESAME_DVR_MANAGEMENT_TOKEN`.

## Host-bound license

Sesame DVR supports an optional host-bound license check. It is disabled by default, so local development and test installs do not need a license. When `SESAME_DVR_LICENSE_REQUIRED=true` is set, the application verifies a signed JSON license at startup and refuses to start if the signature is invalid, the license is expired, or the current host fingerprint is not allowed.

The model is: keep the RSA private key off the server and outside the main repository, store the public key in `priv/license/sesame-dvr-license-public.pem`, compile that public key into the release, and ship a `license.json` that contains the allowed host fingerprint plus a signed payload. This protects against copying the same release/config to another host. It is not absolute DRM against an administrator with root access who can replace binaries or environment.

Where to store each artifact:

- main `Sesame DVR` repository: only the public verification key in `priv/license/sesame-dvr-license-public.pem`; do not add private keys or issued license files here
- private Gitap repository `SesameWare/SesameDVR-License-Keys`: production private key and production public key only
- license server database: issued license keys, activations, leases, and per-instance license metadata
- Sesame DVR server: only its own `license.json` and systemd variables `SESAME_DVR_LICENSE_REQUIRED=true` / `SESAME_DVR_LICENSE_PATH=...`; do not copy the private key to the server

Recommended private key-repo layout:

```text
private/production/sesame-dvr-license-private.pem
public/production/sesame-dvr-license-public.pem
```

Older deployments may still have a `clients/<server-name>/...` tree in the
private key repository. Current license issuance and artifact builds must not
read from or write to that tree.

Short workflow:

```bash
# Once on the license issuing machine. Write the private key only to the private key repository.
mkdir -p ../SesameDVR-License-Keys/private/production ../SesameDVR-License-Keys/public/production
openssl genrsa -out ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem 3072
openssl rsa -in ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem -pubout -out ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem

# If the key is rotated, replace priv/license/sesame-dvr-license-public.pem.
# The normal production build embeds this public key in BEAM code.
scripts/write-version-info.sh
MIX_ENV=prod mix release

# On the target server, fingerprint can be read without source code through release eval.
/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr eval \
  'IO.puts(Jason.encode!(SesameDvr.HostFingerprint.snapshot(), pretty: true))'

# On the license issuing machine, sign license.json directly to a temporary output
# when doing a manual/offline issue. Normal production issuance goes through the
# license server admin panel and database.
mix sesame_dvr.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem \
  --server-name video-server-1 \
  --out /tmp/sesame-dvr-license.json

# On the server, install the license and enable mandatory verification.
sudo install -m 0640 -o sesame-dvr -g sesame-dvr /tmp/sesame-dvr-license.json /var/lib/sesame-dvr/license.json
sudo systemctl edit sesame-dvr
```

Add this systemd override:

```ini
[Service]
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

If `license.json` exists at the configured path even without `SESAME_DVR_LICENSE_REQUIRED=true`, Sesame DVR still verifies it and refuses to start with a damaged or mismatched license.

License `limits.maxClientUsers` can cap simultaneous playback users across HLS and WebRTC.
The runtime counts unique client identities as IP plus User-Agent, so repeated HLS segment
requests from the same browser do not consume extra slots. If the limit is absent, playback
clients are not capped.

## rbt deploy

`rbt.sesameware.com` is currently deployed as a protected artifact-only install:
the release lives in `/opt/sesame-dvr`, config/license/state live in
`/var/lib/sesame-dvr`, the private key is never copied to the server, and source
or build cache are not installed on the server. The exact OTP/no-ERTS and Linux
x86-64 NIF details are maintained in
[docs/deploy-runbook.ru.md](docs/deploy-runbook.ru.md).

After deploy, run the smoke check:

```bash
RBT_HOST=openclaw@rbt.sesameware.com SERVICE=sesame-dvr scripts/rbt-smoke-check.sh
```

`scripts/deploy-rbt-unprotected.sh` remains only as an explicitly agreed
throwaway path for internal diagnostics.

## Experimental Membrane backend

The old Membrane ingest producer code is kept under `experimental/membrane_ingest/` for reference and future prototyping. It is not part of the default Mix build, is not exposed by the admin UI/API config, and is not used by the project runtime. The supported ingest producer is `ffmpeg_nif`.

## Systemd notes

If you run this as a service, verify:

- `WorkingDirectory` points to the real project directory.
- `ExecStart` points to the release executable under `_build/prod/rel/sesame_dvr/bin/sesame_dvr`.
- Production units must set `Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"`. This disables BEAM scheduler busy-wait; on hosts with hundreds of streams, leaving busy-wait enabled can make an idle `beam.smp` process consume noticeable CPU.
- Production units should keep crash diagnostics in a private service-owned path, for example `Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump` with `Environment=ERL_CRASH_DUMP_SECONDS=30`. Keep the directory mode `0750`; dumps can contain process state, environment, config values, and license/runtime data.
- `ffmpeg_nif` uses the native direct self-initializing `.fmp4` archive writer. The old HLS-fragment and BEAM `.fmp4` committer bridges through `/var/dvr/tmp/ingest` are no longer part of the runtime path.
- Production units must provide a writable state directory for the service user: preferably `StateDirectory=sesame-dvr` with `StateDirectoryMode=0750`, or a manually created `/var/lib/sesame-dvr` owned by the service user. By default this directory contains `ffprobe-cache.json`, system metrics history, and often `license.json`; old installs can also have a legacy `ffmpeg-args-rules.json`, but current runtime no longer reads or edits FFmpeg args rules.
- Run `scripts/write-version-info.sh` before production build/deploy. It writes `priv/server-version.json`, which is included in the release and shown in the admin UI through `/api/system/version`.

## License

Licensed under [LICENSE](./LICENSE).
