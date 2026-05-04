# Sesame DVR

A lightweight DVR service built with Elixir + FFmpeg for:

- live HLS streaming from cameras and other video source URLs;
- archive playback by time range;
- MP4 archive export;
- automatic retention cleanup using `retentionDays`;
- native WebRTC/WHEP playback for H.264 and browser-supported HEVC live streams
  with optional G.711 audio passthrough.

Repository: `https://github.com/rosteleset/Simple-DVR.git`

## What the service does

- Starts and supervises one ingest producer per enabled camera from `config.json`.
- Adds, removes, starts, stops, and modifies streams at runtime through HTTP API or CLI.
- Provides a built-in web panel for stream administration and archive monitoring.
- Stores durable archive segments under `/var/dvr/segments/<camera>/...`.
- Uses `ffmpeg_nif` as the default ingest producer: FFmpeg libraries run through a Rustler NIF instead of one external `ffmpeg` OS process per stream, with codec discovery handled internally by libavformat. Set the producer to `ffmpeg` only for explicit CLI ffmpeg fallback/debug use.
- Indexes DVR segments in memory and persists the index snapshot for fast restarts.
- Serves live and archive playlists over HTTP.
- Generates minute preview clips in `/var/dvr/previews/<camera>/YYYY-MM-DD/HH/*.mp4`
  and, when enabled, matching JPEG previews.
- Runs retention cleanup inside the Elixir supervision tree.

## Quick Start

1. Install Elixir/Erlang and media tools. See [INSTALL-ELIXIR.md](./INSTALL-ELIXIR.md) for production details.

2. Copy the config template:

```bash
mkdir -p ../SimpleDVR-License-Keys/private/production ../SimpleDVR-License-Keys/public/production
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
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/embed.html?dvr=true&token=<token>` user embed player
- `POST /:camera/whep/` native WebRTC/WHEP SDP offer endpoint
- `DELETE /:camera/whep/:session_id` native WebRTC/WHEP session cleanup
- `GET /:camera/recording_status.json`
- `GET /:camera/preview.mp4` latest MP4 preview
- `GET /:camera/preview.jpg` latest JPEG preview when `previewJpegEnabled` is enabled
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /:camera/:timestamp-preview.jpg` JPEG preview nearest to the Unix timestamp
- `GET /dvr/...` direct DVR file access
- `GET /admin` built-in administration, monitoring, and server dashboard panel
- `GET /dashboard` compatibility redirect to `/admin#dashboard`
- `GET /api/system/status`
- `GET /api/system/ingest_profile`
- `GET /api/system/version`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/onvif/devices`
- `POST /api/onvif/devices/scan`
- `POST /api/onvif/devices`
- `PUT /api/onvif/devices/:id` or `PATCH /api/onvif/devices/:id`
- `POST /api/onvif/devices/:id/check`
- `DELETE /api/onvif/devices/:id`
- `GET /api/onvif/devices/:id/events` (`from`/`to` filters the returned page; initial `motionTransition.from=null` samples are hidden from the list, while `timeline=true` adds full `timelineEvents` for the zoomable UI timeline without changing pagination)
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
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name` or `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`

Playback and media endpoints (`m3u8`, `/dvr/...`, previews, recording status,
and archive MP4 export) include CORS headers for cross-origin player pages.
Management API endpoints under `/api/...` do not expose CORS headers.

For full API and deployment details, see [INSTALL-ELIXIR.md](./INSTALL-ELIXIR.md).

The native Sesame DVR WHEP endpoint is served by the application itself.
RTMP/SRS publishing is no longer part of the runtime path; legacy config keys
such as `rtmpPushUrl` are ignored when old configs are loaded.

## Configuration

See [config.example.json](./config.example.json).

Key parameters:

- `dvrRoot`: base DVR storage directory (defaults to `/var/dvr`); segments are written to `dvrRoot/segments`, preview clips to `dvrRoot/previews`
- `previewEnabled`: enables periodic preview clip generation; can be disabled for large installations
- `previewJpegEnabled`: additionally stores JPEG previews next to MP4 previews and serves them through `/:camera/preview.jpg` and `/:camera/:timestamp-preview.jpg`
- `previewCheckInterval`, `previewMaxConcurrency`, `previewMinIntervalMs`: scan interval, concurrency, and minimum retry interval for preview generation per camera
- `ffprobeMaxConcurrency`: global limit for concurrently running ffprobe tasks, defaults to 3
- `onvifEventPullIntervalMs`: default ONVIF PullPoint event polling interval in milliseconds, defaults to `5000`. A device-level `eventsPullIntervalMs` overrides it; the admin UI edits both values in seconds.
- `segmentDuration`: HLS segment duration (seconds)
- `liveWindow`: live window size (segments)
- `ingestProducer`: ingest producer, `ffmpeg_nif` by default; set `ffmpeg`/`ffmpeg_cli` globally or per camera to force CLI ffmpeg. If the native `.so` is unavailable, `ffmpeg_nif` startup delegates to the regular ffmpeg CLI producer.
- `cleanupIntervalMinutes`: cleanup interval
- `archiveStaleRestartEnabled`: stale-archive watchdog; when the ingest producer is alive but new segments stop appearing, the stream is restarted
- `archiveStaleRestartAfterSeconds`: stale-archive delay before restarting the ingest producer, defaults to 300 seconds
- `authBackendUrl`: optional global authorization backend URL compatible with Flussonic play auth requests
- `cameras[]`: camera list (`name`, `source`, `enabled`, `retentionDays`, `disableAudio`, `ffmpegInputArgs`, `ffmpegArgs`, `ingestProducer`, `authMode`, `authToken`)
- `name`: stable camera id used in API paths, archive paths, and stream names; `/`, `.`, and `..` are rejected, use `_` or `-` instead of path separators
- `source`: input URL or path for the camera stream
- `enabled`: desired persisted state; enabled streams start at service boot, while disabled streams stay in config
- `retentionDays`: retention in days by default; strings can use `d`, `h`, or `m`, for example `1`, `3d`, `6h`, `180m`
- `disableAudio`: forced audio off switch. When it is `false`, Sesame DVR decides per output: HLS writes only copy-compatible audio, and WebRTC publishes only supported passthrough codecs.
- `ffmpegInputArgs`: extra input args inserted before `-i` only when the ffmpeg CLI producer is used
- `ffmpegArgs`: extra output args inserted before final playlist path only when the ffmpeg CLI producer is used
- `authMode`: playback authorization mode for HLS playlists and the Sesame DVR WHEP endpoint: `none`, `static`, or `authBackend`
- `authToken`: static playback token for `authMode=static`; clients pass it as `?token=...`
- `onvifDevices[]`: saved ONVIF inventory (`id`, `name`, `host`, `port`, `path`, `username`, `password`, `enabled`, `eventsEnabled`, optional `eventsPullIntervalMs`, and cached check metadata). `eventsEnabled` persists the desired ONVIF PullPoint event collector state; enabled collectors are restarted at service boot and listed by `/api/onvif/events/subscriptions`. Each collector schedules the next PullMessages request only after the previous request returns, so polling does not create overlapping per-device request queues.

Additional DVR index runtime tuning is configured through environment variables:

- `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`: grace period before `segment_index_recent_reconcile_needed` for a fresh `mtime` on the current/previous hour directory, defaults to `2000`. This gives `SegmentWatcher` time to deliver the debounced segment event after a segment write and reduces false warning/reconcile cycles from the normal `inotify`/debounce race. Set it to `0` to disable the grace period.
- `SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_SNAPSHOT_COMPRESSION_LEVEL`: `.segment_index.term` compression level, `0..9`, defaults to `6`. For CPU A/B, set it to `0` or `1` when snapshot size matters less than snapshot save CPU.

`ffmpeg_nif` is the default backend. It supports the simple HLS/fMP4 ingest path, native H.264 plus browser-supported HEVC WebRTC/WHEP forwarding, and G.711 PCMA/PCMU WebRTC audio passthrough. It opens the input with libavformat, discovers video/audio codecs internally, chooses HLS-compatible audio copy only when possible, and sets codec-specific muxing details such as HEVC `hvc1` itself. Manual `ffmpegInputArgs` and `ffmpegArgs` are CLI-only advanced fields; the admin UI shows them only when the selected stream producer is explicitly `ffmpeg`. If the native `.so` is not built or cannot be loaded, `FFmpegNifProducer` delegates startup to the regular `ffmpeg` producer. Build the local NIF with:

```bash
scripts/build-ffmpeg-ingest-nif.sh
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

Open `http://127.0.0.1:3000/admin` to manage streams and monitor archive availability from a browser.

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
- expose manual `ffmpegInputArgs`/`ffmpegArgs` only for streams explicitly configured to use the CLI `ffmpeg` producer
- show client sessions in the `Clients` tab: active native WebRTC/WHEP clients and recent HLS playlist/segment clients observed by Sesame DVR
- scan and manage saved ONVIF devices in one ONVIF camera list; rows include PullPoint event collector runtime when event recording is enabled
- open an ONVIF detail screen from a camera row, then switch between `Журнал событий движения`, `Редактировать устройство`, and `ONVIF возможности`; linked streams still jump to `Потоки`, and selected streams can jump back to the matching ONVIF detail screen
- manage persistent ONVIF PullPoint event collectors from the unified ONVIF list with bulk start/stop actions while preserving `eventsEnabled`
- show a shared two-lane timeline in the motion event log: linked stream archive intervals and ONVIF motion=true intervals on the same scale, with hover tooltips for each interval
- inspect ONVIF capabilities in the detail screen: the capability list stays on the left and the selected capability workbench opens on the right
- show server state in the `Dashboard` tab from `GET /api/system/status` and `GET /api/system/ingest_profile`: CPU/core load, load average, RAM/swap, OS process counts and top processes, per-stream ingest CPU/stage counters, network counters/rates, disk usage, and BEAM memory/process diagnostics
- includes `segmentWatcher` diagnostics for watcher backlog: `pendingSegments` (debounced pending segment writes) and `staleMessageDrops` (stale debounce events discarded)
- show the archive timeline from `/:camera/recording_status.json`
- play live HLS from `/:camera/live.m3u8`
- play live WebRTC through the native Sesame DVR WHEP endpoint for H.264 streams and HEVC streams when the browser supports HEVC WebRTC
- play archive HLS from `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- build an MP4 archive link using `/:camera/archive-:from-:duration.mp4`
- show the selected stream's playback/archive and management API URLs with one-click copy buttons

The old `/dashboard` URL redirects to `/admin#dashboard` for compatibility.

The static `/admin` page is served by the application, but management and system-status data still go through `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/*` and use the same local-only/token protection. For production access, prefer an SSH tunnel to `127.0.0.1:3000`; if you intentionally expose remote management, configure a token and set `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true`.

The panel can preload a token from `/admin?token=<token>` or `/dashboard?token=<token>`; `management_token` and `managementToken` are also accepted. The browser saves it to `sessionStorage` and removes the token from the address bar. Query-string tokens can still appear in access logs before that cleanup, so treat such links as sensitive.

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

Playback authorization applies to HLS playlist endpoints and the Sesame DVR `/:camera/whep/` endpoint. DVR segment URLs under `/dvr/...` are not tokenized by generated playlists. `authBackend` calls the configured `authBackendUrl` with Flussonic-compatible play auth query parameters; fields that Sesame DVR does not track are sent as `NonAvailable`.

## Hot stream management

Runtime stream management synchronizes the camera supervisor without restarting the service. `enable` and `disable` update the in-memory config, write the normalized `config.json`, and change whether the stream starts after service restart. `start` and `stop` only change the current runtime state: they can temporarily start a disabled stream or temporarily stop an enabled stream until the next explicit enable/disable/config change or service restart. Deleting a stream stops its runtime processes and removes it from config, but it does not delete existing DVR files.

Security defaults:

- management API is local-only by default: direct loopback requests are accepted, proxied requests with non-local `X-Forwarded-For`/`X-Real-IP` are rejected
- set `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` to require `Authorization: Bearer <token>` or `X-Management-Token: <token>`
- remote management requires both `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true` and a valid token

HTTP API examples:

```bash
curl http://127.0.0.1:3000/api/streams

curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true,"retentionDays":7}'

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
```

CLI examples:

```bash
mix simple_media_server.streams list
mix simple_media_server.streams add --name cam3 --source rtsp://login:password@camera-host/stream --retention-days 7
mix simple_media_server.streams modify cam3 --source rtsp://login:password@camera-host/new-stream --disable-audio --retention-days 180m
mix simple_media_server.streams stop cam3
mix simple_media_server.streams start cam3
mix simple_media_server.streams disable cam3
mix simple_media_server.streams enable cam3
mix simple_media_server.streams delete cam3
mix simple_media_server.streams bulk start cam1 cam2
mix simple_media_server.streams bulk-status bulk-1
mix simple_media_server.streams stop cam1 cam2
```

When a token is configured, pass it as `--token <token>` or export `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN`.

For complex `ffmpegArgs` or `ffmpegInputArgs`, prefer `--file camera.json` or `--data '{"ffmpegArgs":["-bsf:v","dump_extra"]}'` so shell option parsing does not consume ffmpeg flags.

## Host-bound license

Sesame DVR supports an optional host-bound license check. It is disabled by default, so local development and test installs do not need a license. When `SESAME_DVR_LICENSE_REQUIRED=true` is set, the application verifies a signed JSON license at startup and refuses to start if the signature is invalid, the license is expired, or the current host fingerprint is not allowed.

The model is: keep the RSA private key off the server and outside the main repository, store the public key in `priv/license/simple-dvr-license-public.pem`, compile that public key into the release, and ship a `license.json` that contains the allowed host fingerprint plus a signed payload. This protects against copying the same release/config to another host. It is not absolute DRM against an administrator with root access who can replace binaries or environment.

Where to store each artifact:

- main `Sesame DVR` repository: only the public verification key in `priv/license/simple-dvr-license-public.pem`; do not add private keys or issued license files here
- private Gitap repository `SesameWare/SimpleDVR-License-Keys`: production private key, production public key, server fingerprints, and issued `license.json` files
- Sesame DVR server: only its own `license.json` and systemd variables `SESAME_DVR_LICENSE_REQUIRED=true` / `SESAME_DVR_LICENSE_PATH=...`; do not copy the private key to the server

Recommended private key-repo layout:

```text
private/production/simple-dvr-license-private.pem
public/production/simple-dvr-license-public.pem
clients/<server-name>/fingerprint.txt
clients/<server-name>/license.json
clients/<server-name>/public/
```

Use `clients/<server-name>/public/` for customer/operator public keys if they are needed for access exchange, integrations, or future rotation. Do not store customer secret keys there.

Short workflow:

```bash
# Once on the license issuing machine. Write the private key only to the private key repository.
mkdir -p ../SimpleDVR-License-Keys/private/production ../SimpleDVR-License-Keys/public/production
openssl genrsa -out ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem 3072
openssl rsa -in ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem -pubout -out ../SimpleDVR-License-Keys/public/production/simple-dvr-license-public.pem

# If the key is rotated, replace priv/license/simple-dvr-license-public.pem.
# The normal production build embeds this public key in BEAM code.
scripts/write-version-info.sh
MIX_ENV=prod mix release

# On the target server, fingerprint can be read without source code through release eval.
/opt/sesame-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server eval \
  'IO.puts(Jason.encode!(SimpleMediaServer.HostFingerprint.snapshot(), pretty: true))'

# On the license issuing machine, sign license.json.
mix simple_media_server.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SimpleDVR-License-Keys/clients/video-server-1/license.json

# On the server, install the license and enable mandatory verification.
sudo install -m 0640 -o sesame-dvr -g sesame-dvr ../SimpleDVR-License-Keys/clients/video-server-1/license.json /var/lib/sesame-dvr/license.json
sudo systemctl edit sesame-dvr
```

Add this systemd override:

```ini
[Service]
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

If `license.json` exists at the configured path even without `SESAME_DVR_LICENSE_REQUIRED=true`, Sesame DVR still verifies it and refuses to start with a damaged or mismatched license.

## Unprotected rbt test deploy

For the internal `rbt` test host, changes can be deployed without issuing a host-bound license:

```bash
scripts/deploy-rbt-unprotected.sh
```

The script syncs the current checkout to `openclaw@rbt.sesameware.com:/opt/sesame-dvr`, builds the `MIX_ENV=prod` release on the server, and installs this systemd override:

```ini
[Service]
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=SESAME_DVR_LICENSE_REQUIRED=false
Environment=SESAME_DVR_LICENSE_PATH=/opt/sesame-dvr/unprotected-license-disabled.json
```

It intentionally does not copy or overwrite `config.json` or `license.json`. Override paths or the service name with environment variables:

```bash
RBT_HOST=openclaw@rbt.sesameware.com REMOTE_DIR=/opt/sesame-dvr SERVICE=simple-media-server \
REMOTE_CONFIG_PATH=/opt/sesame-dvr/config.json scripts/deploy-rbt-unprotected.sh
```

Build step temp files are written using `TMPDIR`, which you can force to a safe large path for remote hosts with constrained `/tmp`:

```bash
BUILD_TMP_DIR=/var/dvr/tmp RBT_HOST=openclaw@rbt.sesameware.com ... scripts/deploy-rbt-unprotected.sh
```

After deploy, run the smoke check to verify service state, per-camera producer
selection, recent archive growth, live playlist output, preview output, and
recent error-like journal lines without printing source URLs:

```bash
RBT_HOST=openclaw@rbt.sesameware.com SERVICE=simple-media-server scripts/rbt-smoke-check.sh
```

Use this mode only for internal testing of deployment and ingest changes.

## Experimental Membrane backend

The old Membrane ingest producer code is kept under `experimental/membrane_ingest/` for reference and future prototyping. It is not part of the default Mix build, is not exposed by the admin UI/API config, and is not used by the project runtime. Current supported ingest producers are only `ffmpeg_nif` and `ffmpeg`.

## Systemd notes

If you run this as a service, verify:

- `WorkingDirectory` points to the real project directory.
- `ExecStart` points to the release executable under `_build/prod/rel/simple_media_server/bin/simple_media_server`.
- Production units must set `Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"`. This disables BEAM scheduler busy-wait; on hosts with hundreds of streams, leaving busy-wait enabled can make an idle `beam.smp` process consume noticeable CPU.
- Production units must provide a writable state directory for the service user: preferably `StateDirectory=sesame-dvr` with `StateDirectoryMode=0750`, or a manually created `/var/lib/sesame-dvr` owned by the service user. By default this directory contains `ffprobe-cache.json`, system metrics history, and often `license.json`; old installs can also have a legacy `ffmpeg-args-rules.json`, but current runtime no longer reads or edits FFmpeg args rules.
- Run `scripts/write-version-info.sh` before production build/deploy. It writes `priv/server-version.json`, which is included in the release and shown in the admin UI through `/api/system/version`.

## License

Licensed under [LICENSE](./LICENSE).
