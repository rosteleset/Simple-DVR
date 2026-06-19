# Installation and Runtime

## Overview

Sesame DVR is an Elixir service that keeps:

- `ffmpeg_nif` as the only ingest engine, without one external `ffmpeg` OS process per compatible stream
- `config.json` based configuration
- the DVR file layout under `dvrRoot/segments` and `dvrRoot/previews`
- HTTP endpoints for live, archive, preview, export, and status
- optional `nginx` integration for production file serving and reverse proxying

## Requirements

- Elixir 1.19+
- Erlang/OTP 28+
- `ffprobe` only for on-demand diagnostics metadata refresh
- for default `ingestProducer: "ffmpeg_nif"`: Rust/Cargo, `pkg-config`, `libclang` for bindgen, and FFmpeg development headers/libraries (`libavformat`, `libavcodec`, `libavutil`, `libavdevice`, `libswresample`, `libswscale`); protected runtime fails closed when the native library is missing or cannot be loaded
- `nginx` for the usual production `/dvr/` alias setup

## Config

The Elixir service reads the same `config.json`.

Default path:

```text
./config.json
```

Override it with:

```bash
export SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json
```

Default API port:

```text
3000
```

Override it with:

```bash
export PORT=3000
```

## Local run

Install dependencies:

```bash
mix deps.get
```

Run tests:

```bash
mix test
```

Start the service:

```bash
mix run --no-halt
```

## API compatibility

Full HTTP API reference, including payloads and query parameters:
[docs/sesame-dvr-api.ru.md](./docs/sesame-dvr-api.ru.md).

The Elixir runtime keeps these endpoints:

- `GET /:camera/live.m3u8`
- `GET /:camera/index.m3u8`
- `GET /:camera/video.m3u8`
- `GET /:camera/live.fmp4.m3u8`
- `GET /:camera/index.fmp4.m3u8`
- `GET /:camera/video.fmp4.m3u8`
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>`
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/index-:timestamp-:duration.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/recording_status.json`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`

It also serves:

- `GET /dvr/...`
- `GET /admin`
- `GET /admin/app.js`
- `GET /admin/styles.css`
- `GET /dashboard`
- `GET /dashboard/app.js`
- `GET /dashboard/styles.css`

Runtime management endpoints:

- `GET /api/system/status`
- `GET /api/system/ingest_profile`
- `GET /api/system/version`
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/onvif/devices`
- `POST /api/onvif/devices/scan`
- `POST /api/onvif/devices`
- `PUT /api/onvif/devices/:id`
- `PATCH /api/onvif/devices/:id`
- `POST /api/onvif/devices/:id/check`
- `DELETE /api/onvif/devices/:id`
- `GET /api/onvif/devices/:id/events`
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
- `PUT /api/streams/:name/static-image`
- `POST /api/streams`
- `POST /api/streams/bulk`
- `GET /api/streams/bulk/:id`
- `PUT /api/streams/:name`
- `PATCH /api/streams/:name`
- `POST /api/streams/:name/start`
- `POST /api/streams/:name/stop`
- `POST /api/streams/:name/enable`
- `POST /api/streams/:name/disable`
- `DELETE /api/streams/:name`
- `GET /streamer/api/v3/streams`
- `GET /streamer/api/v3/streams/:name`
- `PUT /streamer/api/v3/streams/:name`

That makes local loopback archive export work even without nginx, although nginx is still recommended in production.

## Runtime stream management

Create or update stream payloads use the same camera fields as `config.json`: `name`, `source`, `sourceType`, `enabled`, `retentionDays`, `disableAudio`, `ingestProducer`, `authMode`, and `authToken`. `sourceType` accepts `direct`, `push`, or `image`; for `image`, upload a JPEG with `PUT /api/streams/:name/static-image`, then store the returned `source` path in the stream config. The returned `source` may include a version query so replacing the same JPEG path still restarts ingest. Uploaded static JPEG sources are stored under `dvrRoot/static-sources`, and `ffmpeg_nif` generates a static H.264/fMP4 live HLS stream and WHEP samples from them. Static image streams disable long-term archive by default and keep only the last `liveWindow` fMP4 segments as a live buffer. `name` is used in API paths and archive paths; `/`, `.`, and `..` are rejected, so use `_` or `-` instead of path separators. `retentionDays` accepts a number of days or a string with `d`, `h`, or `m` suffix, for example `1`, `3d`, `6h`, or `180m`; string values are persisted and returned as entered, while numeric values are treated as days for backward compatibility.

For Flussonic-compatible integrations Sesame DVR also exposes
`/streamer/api/v3/streams`. `PUT /streamer/api/v3/streams/<name>` accepts a
Flussonic stream body: `inputs[0].url` becomes `source`, `disabled` becomes the
inverse of `enabled`, `dvr.expiration` is converted from seconds to
`retentionDays`, and `on_play.url` sets global `authBackendUrl` while marking the
stream as `authMode=authBackend`. Deletion through this compatibility layer is
done by `PUT` with `{"name":"<name>","disabled":true}`; the Flussonic `DELETE`
endpoint is intentionally not implemented. `GET /streamer/api/v3/streams`
supports the operational filter used to find broken running streams:
`select=name&stats.alive=false&stats.running=true&limit=1000&stats.bytes_in=0`.

ONVIF inventory is stored in `config.json` as `onvifDevices[]`. `POST /api/onvif/devices/scan` builds candidates from camera RTSP `source` URLs, reusing host, login, and password, then verifies `GetDeviceInformation` with WS-Security UsernameToken and adds only successful non-duplicates. If ONVIF capabilities advertise Events/Device XAddr on a different host, Sesame DVR rewrites that XAddr to the configured device host/port so PullPoint still works behind NAT/VPN and with cameras that publish an unreachable address. `eventsEnabled` persists the desired ONVIF PullPoint event collector state; enabled collectors are restarted at service boot, and the current collector list is available through `GET /api/onvif/events/subscriptions`. The global `onvifEventPullIntervalMs` setting defaults collector polling to 5000 ms; device-level `eventsPullIntervalMs` overrides it. A collector schedules its next PullMessages request only after the previous request finishes.

The global `interfaceLanguage` setting controls the default language for the
admin UI, dashboard, and embed/player. It defaults to `ru`. Supported values are
`ru`, `en`, `de`, `fr`, `es`, `it`, `pt`, `bg`, `pl`, `zh`, `ja`, `ko`, and
`ar`. Translation files live as separate JSON files under `priv/i18n/`, with
English string ids and localized values.

Disabled streams remain in config and in `GET /api/streams`, but their camera runtime supervisor is not started at boot. When a stream is enabled, the runtime supervisor and ingest producer runner are started lazily; disabling the stream stops them again. Segment indexes are managed separately so archive metadata can still be read without holding per-camera runtime processes.

`start` and `stop` are runtime-only operations. They do not update `config.json`: `start` can temporarily run a disabled stream, and `stop` can temporarily stop an enabled stream. `enable` and `disable` are persistent operations: they change `enabled` in config, clear any temporary runtime override, and synchronize runtime with the new desired state.

Sesame DVR also runs a runtime reconciler and an ingest producer health check. If a desired stream loses its camera supervisor, the reconciler starts it again. If a producer runner is alive but has no producer process and no restart already scheduled, the health check schedules a restart and writes an event to the global Sesame DVR log. If the producer is alive but the archive is stale and no new segments appear for longer than `archiveStaleRestartAfterSeconds` (300 seconds by default), the reconciler restarts the producer and writes an `archive_stale_restart` event.

Sesame DVR writes durable archive segments under `dvrRoot/segments/<camera>/...`, preview MP4 files under `dvrRoot/previews/<camera>/...`, and uploaded static JPEG stream sources under `dvrRoot/static-sources`. `ingestProducer` defaults to `ffmpeg_nif`: FFmpeg libraries run through a Rustler NIF for HLS/fMP4 ingest without an external `ffmpeg` OS process. It has internal codec discovery, can generate static H.264/fMP4 live HLS plus WHEP samples from `sourceType=image`, and does not need ffprobe-based FFmpeg argument recommendations. In protected runtime a missing or unloadable native `.so` returns an error instead of delegating to CLI ffmpeg. Public HLS segment URLs use `/dvr/<camera>/...`; the HTTP handler maps them to `dvrRoot/segments`.

Sesame DVR does not run the old recursive filesystem watcher in the production
catalog-storage path. New segment metadata is registered by
`ArchiveIndexQueue` as part of the ingest commit flow and written into
per-hour indexes plus a coalesced `global_segment_catalog.term`. Runtime start
requests an initial archive reconciliation, and targeted rebuild/audit endpoints
remain available for recovery after manual filesystem changes.

The previous Membrane ingest producer is preserved only as experimental reference code under `experimental/membrane_ingest/`. It is outside the default Mix build, not available in the admin UI or config API, and not used by the current project runtime. The supported `ingestProducer` value is `ffmpeg_nif`.

By default the management API is local-only. Direct `127.0.0.1`/`::1` requests are accepted, while proxied requests with non-local `X-Forwarded-For` or `X-Real-IP` are rejected. Do not publish `/api/streams`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/*` through nginx unless remote management is intentionally enabled.

Playback authorization:

- Global `authBackendUrl` is managed through `GET/PATCH /api/config`.
- Per-stream `authMode` accepts `none`, `static`, or `authBackend`.
- `static` compares `?token=...` against per-stream `authToken`.
- `authBackend` sends a Flussonic-compatible play authorization request to `authBackendUrl`; unavailable fields are sent as `NonAvailable`.
- Playback authorization is checked on stream playback endpoints: HLS playlists, player/archive metadata, previews, MP4 export, and WHEP. Generated playlists keep `/dvr/...` segment URLs clean and do not append token query parameters.

Optional security settings:

```bash
export SESAME_DVR_MANAGEMENT_TOKEN='change-this-token'
export SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=false
```

When `SESAME_DVR_MANAGEMENT_TOKEN` is set, every management request must include `Authorization: Bearer <token>`, `Authorization: <token>`, or `X-Management-Token: <token>`. Remote clients are accepted only when `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true` and the token is valid.

Examples:

```bash
curl -X POST http://127.0.0.1:3000/api/streams \
  -H 'content-type: application/json' \
  -d '{"name":"cam3","source":"rtsp://login:password@camera-host/stream","enabled":true}'

curl -X PATCH http://127.0.0.1:3000/api/streams/cam3 \
  -H 'content-type: application/json' \
  -d '{"retentionDays":"6h"}'

curl -X POST http://127.0.0.1:3000/api/streams/cam3/stop
curl -X POST http://127.0.0.1:3000/api/streams/cam3/start
curl -X POST http://127.0.0.1:3000/api/streams/cam3/disable
curl -X POST http://127.0.0.1:3000/api/streams/cam3/enable
curl http://127.0.0.1:3000/api/streams/cam3/ffprobe
curl -X DELETE http://127.0.0.1:3000/api/streams/cam3

curl -X POST http://127.0.0.1:3000/api/streams/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","names":["cam1","cam2"]}'

# The bulk POST returns 202 Accepted with id/pollUrl.
curl http://127.0.0.1:3000/api/streams/bulk/bulk-1

curl http://127.0.0.1:3000/api/onvif/events/subscriptions
curl -X POST http://127.0.0.1:3000/api/onvif/events/subscriptions/bulk \
  -H 'content-type: application/json' \
  -d '{"action":"start","ids":["onvif-device-id"]}'
```

Bulk `action` accepts `start`, `stop`, `enable`, `disable`, and `delete`. `POST /api/streams/bulk` is asynchronous: it validates the request, creates an in-memory job, returns `202 Accepted`, and runs the selected streams in the background. Poll `GET /api/streams/bulk/:id` until `status` becomes `completed` or `failed`. `start`/`stop` are runtime-only; `enable`/`disable` persist `enabled` to config.

The source-tree CLI wraps the same HTTP API:

```bash
mix sesame_dvr.streams list
mix sesame_dvr.streams add --name cam3 --source rtsp://login:password@camera-host/stream
mix sesame_dvr.streams modify cam3 --retention-days 180m
mix sesame_dvr.streams stop cam3
mix sesame_dvr.streams start cam3
mix sesame_dvr.streams disable cam3
mix sesame_dvr.streams enable cam3
mix sesame_dvr.streams delete cam3
mix sesame_dvr.streams bulk start cam1 cam2
mix sesame_dvr.streams bulk-status bulk-1
mix sesame_dvr.streams stop cam1 cam2
```

The CLI uses `SESAME_DVR_API_URL`, or `http://127.0.0.1:$PORT`, or `http://127.0.0.1:3000`. Use `--base-url` to override it. Pass a token through `--token` or `SESAME_DVR_MANAGEMENT_TOKEN`.

## Web admin panel

The built-in browser panels are available at:

```text
http://127.0.0.1:3000/admin
http://127.0.0.1:3000/dashboard
```

They are static UIs served from the Elixir app. Stream edits, runtime start/stop, config enable/disable, bulk operations, deletion, client-session reads, and server-status reads are protected by `SesameDvr.Web.ManagementAuth`.

The panel also reads monitoring and playback endpoints:

- `GET /api/streams` for stream config and runtime status
- stream responses include top-level `runtimeDesired`, `runtimeOverride`, and `running` fields; `runtimeOverride` is `started` or `stopped` only after a temporary runtime-only start/stop, while `running=true` means the ingest producer is currently running
- stream responses include `ffmpegStartedAtUnix` and `ffmpegUptimeSeconds` for the currently running ingest producer; the admin panel shows this uptime in the stream list and selected-stream status pills
- stream responses include `ffprobeSummary` with video codec, audio codec, and bitrate from the last saved `ffprobe`; the admin panel shows these values and WebRTC codec readiness as tags in the stream list
- stream responses include `archiveStatus`, where `writing=true` means the ingest producer is running and the latest indexed segment is still fresh
- aggregate stream counters are calculated in the browser from `GET /api/streams`
- aggregate summary cards are clickable and filter the stream list; `Total` clears search and card filter
- stream search and pagination are handled in the browser from the same loaded stream list
- `POST /api/streams/bulk` for selected-stream bulk runtime start/stop, persistent enable/disable, and delete operations; the admin panel polls `GET /api/streams/bulk/:id` for task progress
- `GET /api/streams/:name/logs` for bounded in-memory stdout/stderr-style lines from the selected stream's ingest producer
- `GET /api/logs` for the bounded in-memory global Sesame DVR event log: stream management, ingest lifecycle, retention cleanup, archive indexing, preview generation, and archive export events
- `GET /api/streams/:name/ffprobe` for the cached `ffprobe` information matching the current stream source/input args; `POST /api/streams/:name/ffprobe` runs ffprobe on demand
- ffprobe-based FFmpeg argument recommendation endpoints and editable FFmpeg args rules were removed from the normal admin surface; `ffprobe` remains an on-demand diagnostic endpoint only
- `GET/PATCH /api/config` for global settings such as `authBackendUrl`
- `GET/POST/PUT/PATCH/DELETE /api/onvif/devices*` for saved ONVIF inventory, manual editing, RTSP URL based scans, and the ONVIF `Камеры` UI section with row selection and stream navigation
- `GET /api/onvif/events/subscriptions` and `POST /api/onvif/events/subscriptions/bulk` for the ONVIF `События` UI section, persistent PullPoint event collectors, event-log row selection, and bulk start/stop through `eventsEnabled`
- `GET /api/sessions` for client sessions: native WebRTC sessions are read from the NIF, and HLS clients are approximated from recent playlist/segment requests seen by Sesame DVR
- `GET /:camera/recording_status.json` for archive timeline ranges
- `GET /:camera/live.m3u8` for live HLS playback
- `POST /:camera/whep/` for native live WebRTC playback
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>` for archive HLS playback
- `GET /:camera/archive-:from-:duration.mp4` for MP4 archive export links

For the currently selected stream, the panel also shows the supported playback/archive and management API URLs and can copy them as `METHOD URL`.

The `/dashboard` page polls `GET /api/system/status` and `GET /api/system/ingest_profile`, then shows CPU/core load, load average, RAM/swap, process counts and top processes, per-stream ingest CPU/stage counters, network counters/rates, disk usage, lightweight file write/delete rates, and stream count gauges. Linux hosts expose the richest data through `/proc`; non-Linux hosts return the available fallback metrics. It now also exposes `segmentWatcher` diagnostics:
`pendingSegments` (active segment debounce entries) and `staleMessageDrops` (discarded stale `segment_ready` events), useful for diagnosing mailbox backpressure on heavy starts.
Dashboard accepts the same query/session management token as `/admin`, but intentionally does not render a visible token form.

Security notes:

- Local use through `http://127.0.0.1:3000/admin` or `/dashboard` follows the default local-only management policy.
- For production remote use, prefer an SSH tunnel to the local service port.
- If you intentionally expose remote management through nginx, set `SESAME_DVR_MANAGEMENT_TOKEN`, set `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE=true`, and make sure nginx forwards `X-Forwarded-For` and `X-Real-IP`.
- Do not expose `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/*` tokenless.
- To open a panel with a prefilled token, use `/admin?token=<token>` or `/dashboard?token=<token>`. The panels also accept `management_token` and `managementToken`, save the token to `sessionStorage`, and remove it from the address bar. Query-string tokens can still be logged by proxies before cleanup.
- To rotate the token, use the Settings button or `POST /api/admin/management-token/rotate` while already authenticated. The response contains the new token once; the config stores only `managementTokenHash`. After rotation, the config hash takes precedence over `SESAME_DVR_MANAGEMENT_TOKEN`. Losing the rotated token requires out-of-band config recovery: remove `managementTokenHash` and restart the service.

WebRTC note:

- WHEP is served by the Elixir application at `POST /:camera/whep/`; nginx may reverse-proxy this endpoint in production.
- If operators open the panel through a different origin, set `WHEP base URL` in the panel to the public Sesame DVR origin.
- WebRTC playback requires an active `ffmpeg_nif` producer and H.264/AVC or HEVC/H.265 video.
- HEVC WebRTC is used only when the browser offer advertises `H265/90000` or `HEVC/90000`; unsupported browsers should use HLS or an H.264 source/transcode fallback.
- G.711 audio is passthrough-only: `pcm_alaw` and `pcm_mulaw` can be published as WebRTC `PCMA/8000` and `PCMU/8000` when the browser offer includes those codecs.
- For browser WebRTC without transcoding, prefer H.264 Baseline/Constrained Baseline for widest compatibility, or HEVC only on clients whose WebRTC capabilities include `video/H265`/`video/HEVC`; use a 2-5 second GOP/keyframe interval.

## Production build

```bash
MIX_ENV=prod mix deps.get --only prod
scripts/write-version-info.sh
MIX_ENV=prod mix compile
scripts/build-sesame-dvr-native.sh
MIX_ENV=prod mix release
test -f _build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so
```

If `/tmp` is constrained on build hosts, set a larger temp directory explicitly:

```bash
install -d -m 1777 /tmp
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix deps.get --only prod
scripts/write-version-info.sh
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix compile
TMPDIR=/var/dvr/tmp scripts/build-sesame-dvr-native.sh
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix release
test -f _build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so
```

`sesame_dvr_native.so` must be built before `mix release`: the release copies
`priv/native/sesame_dvr_native.so` at build time. If the NIF is missing from the
release, protected runtime must fail smoke/preflight instead of silently running
external `/usr/bin/ffmpeg` ingest processes. Production deploy must fail if
`_build/prod/rel/sesame_dvr/lib/sesame_dvr-0.1.0/priv/native/sesame_dvr_native.so`
is missing instead of installing a degraded build.

If `rustup` or `mktemp` fails while creating `/tmp/tmp.XXXXXXXXXX`, recreate the
standard `/tmp` directory with `1777` permissions, but keep build/cache data in
`/var/dvr/tmp`:

```bash
install -d -m 1777 /tmp
export TMPDIR=/var/dvr/tmp
export CARGO_HOME=/var/dvr/tmp/cargo
export RUSTUP_HOME=/var/dvr/tmp/rustup
export CARGO_TARGET_DIR=/var/dvr/tmp/sesame_dvr_native-target
```

`scripts/write-version-info.sh` writes `priv/server-version.json` from the
current Git checkout. The file is included in the release and is exposed through
`GET /api/system/version`; the admin UI shows the commit and commit date in the
top bar. On CI/Gitap Actions, generate this file in the checked-out workspace
before building or deploying the release. Do not auto-commit it back to the
branch: the auto-commit would have a different SHA than the build it describes.

Run the release:

```bash
PORT=3000 \
SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json \
_build/prod/rel/sesame_dvr/bin/sesame_dvr start
```

## Optional host-bound license

The service can be bound to a specific server with a signed `license.json`. This is off by default. Enable it only after you have built the release with the repository public key or another chosen public key and installed a matching license file.

Storage locations:

- main `Sesame DVR` repository: `priv/license/sesame-dvr-license-public.pem`
- private Gitap repository `SesameWare/SesameDVR-License-Keys`: `private/production/sesame-dvr-license-private.pem`, `public/production/sesame-dvr-license-public.pem`, `clients/<server>/fingerprint.txt`, `clients/<server>/license.json`, and optionally `clients/<server>/public/`
- production server: only the installed `license.json`, for example `/var/lib/sesame-dvr/license.json` or another path from `SESAME_DVR_LICENSE_PATH`

Generate a production signing key once and write the private key only to the private key repository:

```bash
mkdir -p ../SesameDVR-License-Keys/private/production ../SesameDVR-License-Keys/public/production
openssl genrsa -out ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem 3072
openssl rsa -in ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem -pubout -out ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem
```

The default public verification key is stored in `priv/license/sesame-dvr-license-public.pem` and is compiled into the release. If you rotate the signing key, replace that public key file before building:

```bash
cp ../SesameDVR-License-Keys/public/production/sesame-dvr-license-public.pem priv/license/sesame-dvr-license-public.pem
MIX_ENV=prod mix release
```

For one-off builds you can also override the public key at compile time with `SESAME_DVR_LICENSE_PUBLIC_KEY_PATH=/secure/sesame-dvr-license-public.pem`.

Get the target server fingerprint. With source code available you can use the Mix task:

```bash
mix sesame_dvr.license fingerprint
```

On a source-less release host, use release eval instead:

```bash
/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr eval \
  'IO.puts(Jason.encode!(SesameDvr.HostFingerprint.snapshot(), pretty: true))'
```

Sign a license on the license issuing machine:

```bash
mix sesame_dvr.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SesameDVR-License-Keys/private/production/sesame-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SesameDVR-License-Keys/clients/video-server-1/license.json
```

Optional license fields:

- `--license-id ID`
- `--not-before 2026-04-28T00:00:00Z`
- `--expires-at 2027-04-28T00:00:00Z`
- repeated `--fingerprint FP` values for a license that allows several hosts

Install and enable the license:

```bash
sudo install -m 0640 -o sesame-dvr -g sesame-dvr ../SesameDVR-License-Keys/clients/video-server-1/license.json /var/lib/sesame-dvr/license.json
sudo systemctl edit sesame-dvr
```

Systemd override:

```ini
[Service]
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH=/var/lib/sesame-dvr/license.json
```

You can verify a license before restarting:

```bash
mix sesame_dvr.license verify --path license.json --fingerprint <fingerprint>
```

This check prevents accidental or casual reuse of the same release on another machine. It is not a cryptographic guarantee against someone who has root access and can replace the release or alter the runtime environment.

## rbt deploy

`rbt.sesameware.com` is currently deployed as a protected artifact-only install.
Server-specific details are maintained in
[docs/deploy-runbook.ru.md](docs/deploy-runbook.ru.md): unit `sesame-dvr`,
release in `/opt/sesame-dvr`, config/license/state in `/var/lib/sesame-dvr`,
build only outside RBT, private key never copied to the server, SRS removed, and
`/:camera/whep/` proxied by nginx to Sesame DVR `127.0.0.1:3000`.

`scripts/deploy-rbt-unprotected.sh` remains only as an explicitly agreed
throwaway path for internal diagnostics.

Run a post-deploy smoke check from the source tree:

```bash
RBT_HOST=openclaw@rbt.sesameware.com \
SERVICE=sesame-dvr \
CONFIG_PATH=/var/lib/sesame-dvr/config.json \
scripts/rbt-smoke-check.sh
```

The check reports service state, effective ingest producer, recent archive
growth, live playlist segment availability, preview HTTP status, and recent
producer journal events. It does not print camera source URLs.

## systemd example

```ini
[Unit]
Description=Sesame DVR
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/sesame-dvr
StateDirectory=sesame-dvr
StateDirectoryMode=0750
Environment=PORT=3000
Environment=SESAME_DVR_CONFIG_PATH=/opt/sesame-dvr/config.json
Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump
Environment=ERL_CRASH_DUMP_SECONDS=30
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=RUST_BACKTRACE=full
ExecStart=/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr start
ExecStop=/opt/sesame-dvr/_build/prod/rel/sesame_dvr/bin/sesame_dvr stop
Restart=always
RestartSec=3
LimitCORE=infinity

[Install]
WantedBy=multi-user.target
```

The quoted `ERL_AFLAGS` line is required for production deployments, especially hosts with hundreds of streams. It disables BEAM scheduler busy-wait for normal, dirty CPU, and dirty IO schedulers. Without it, an otherwise idle `beam.smp` process can keep burning CPU simply because the VM is spinning scheduler threads. On `video-server.freedom1.ru`, this lowered empty-service `beam.smp` CPU from roughly `13.4%` to `2.5-2.9%` of one core on a 20-second `/proc` sample.

Production units should keep crash diagnostics in a private service-owned path, for example `ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump` with `ERL_CRASH_DUMP_SECONDS=30`. BEAM crash dumps can include process state, environment, config values, and license/runtime data, so keep the crash directory mode `0750` and review dumps before sharing. Set `LimitCORE=infinity` if native/systemd coredumps are needed, and use a bounded `/etc/systemd/coredump.conf.d` policy on production hosts.

`ffmpeg_nif` writes self-initializing `.fmp4` archive segments directly. The old HLS-fragment and BEAM `.fmp4` committer bridges through `/var/dvr/tmp/ingest` are no longer part of the runtime path.

`StateDirectory=sesame-dvr` creates `/var/lib/sesame-dvr` owned by the service user (`www-data` in this example). The Sesame DVR process must be able to write this directory: by default it stores `ffprobe-cache.json` and system metrics history there, and protected installs often keep `license.json` there too. ONVIF event JSONL files are data, not state, and default to `dvrRoot/onvif-events` (normally `/var/dvr/onvif-events`). If you do not use `StateDirectory`, create the directory manually, for example `sudo install -d -o www-data -g www-data -m 0750 /var/lib/sesame-dvr`, or point `SESAME_DVR_STATE_DIR` at a writable path.

## nginx

You can keep the current deployment shape:

- nginx serves `/dvr/` from `dvrRoot/segments` and `/dvr/t/default/` from `dvrRoot/timelapse`
- nginx proxies `/` to `127.0.0.1:3000`
- proxy locations should pass `X-Forwarded-For` and `X-Real-IP` so local-only management protection can distinguish external clients from direct loopback requests

With the default `dvrRoot=/var/dvr`, the `/dvr/` alias should point at `/var/dvr/segments/`, not at `/var/dvr/`. If timelapse is enabled, `/dvr/t/default/` should point at `/var/dvr/timelapse/`; non-default timelapse volumes under `/dvr/t/<volume>/...` can be proxied to Sesame DVR.
If player pages are served from another origin, add CORS headers to this nginx
`/dvr/` location too; playlists can be proxied by Elixir, but fMP4 media
segments are usually served directly by nginx.

The nginx worker also needs traverse/read access to the public media root. Keep
state/config directories private, but make sure `/var/dvr`, `/var/dvr/segments`,
and `/var/dvr/timelapse` are executable by nginx, for example with
`sudo chmod 755 /var/dvr /var/dvr/segments /var/dvr/timelapse`. If this is missing, HLS playlists
can still return `200`, but `/dvr/.../*.fmp4` segment requests return `403`; the
browser player then reports `The element has no supported sources`.

## DVR Layout Migration

Versions before the split storage layout wrote everything under `/var/dvr/<camera>/...`: segments, init files, `init_map.json`, and preview MP4 files. The new layout uses:

- `/var/dvr/segments/<camera>/...` for the HLS/fMP4 archive;
- `/var/dvr/previews/<camera>/...` for `*_preview.mp4`;
- `/var/dvr/onvif-events/...` for ONVIF motion-event JSONL files;
- public segment URLs remain `/dvr/<camera>/...`.

If you update the code and nginx alias without migrating the data, old archive files under `/var/dvr/<camera>/...` will not be found. Run the migration while Sesame DVR is stopped so ingest cannot write into the old tree during the move.

Commands for the default `dvrRoot=/var/dvr`. Set `SERVICE` to the systemd unit that actually runs the Elixir service; the rbt staging host uses `sesame-dvr`.

```bash
SERVICE=sesame-dvr

sudo systemctl stop "$SERVICE"

sudo mkdir -p /var/dvr/segments /var/dvr/previews

# Move old top-level camera directories into segments.
sudo find /var/dvr -mindepth 1 -maxdepth 1 -type d \
  ! -name segments ! -name previews -print0 |
sudo xargs -0 -r -I{} mv "{}" /var/dvr/segments/

# Move already generated preview files out of segments while preserving camera/day/hour path.
sudo find /var/dvr/segments -type f -name '*_preview.mp4' -print0 |
sudo bash -c '
while IFS= read -r -d "" path; do
  rel="${path#/var/dvr/segments/}"
  dest="/var/dvr/previews/$rel"
  mkdir -p "$(dirname "$dest")"
  mv "$path" "$dest"
done
'

DVR_USER="$(systemctl show "$SERVICE" -p User --value)"
DVR_GROUP="$(systemctl show "$SERVICE" -p Group --value)"
[ -n "$DVR_USER" ] || DVR_USER=www-data
[ -n "$DVR_GROUP" ] || DVR_GROUP="$DVR_USER"
sudo chown -R "$DVR_USER:$DVR_GROUP" /var/dvr

# nginx must be able to traverse the public media root. Otherwise the playlist
# opens, but /dvr/.../*.fmp4 returns 403.
sudo chmod 755 /var/dvr /var/dvr/segments
```

Then update the nginx alias:

```nginx
location /dvr/ {
    alias /var/dvr/segments/;
    types {
        application/vnd.apple.mpegurl m3u8;
        video/mp4 mp4 m4s fmp4;
    }
    access_log off;
    add_header Cache-Control no-cache always;
    add_header Access-Control-Allow-Origin "*" always;
    add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS" always;
    add_header Access-Control-Allow-Headers "accept, content-type, origin, range" always;
    add_header Access-Control-Expose-Headers "accept-ranges, cache-control, content-length, content-range, content-type" always;
    if ($request_method = OPTIONS) { return 204; }
}
```

Apply the config and restart Sesame DVR:

```bash
sudo nginx -t
sudo systemctl reload nginx
sudo systemctl start "$SERVICE"
```

Post-migration checks:

```bash
find /var/dvr/segments -mindepth 1 -maxdepth 1 -type d | head
find /var/dvr/previews -type f -name '*_preview.mp4' | head
find /var/dvr/segments -type f -name '*_preview.mp4' | head
systemctl status sesame-dvr --no-pager
```

The final `find` in `segments` should normally print nothing: preview files should no longer live next to segment files.

## Config behavior

- `SESAME_DVR_CONFIG_PATH` changes the config file path
- `SESAME_DVR_MANAGEMENT_TOKEN` protects `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, `/api/system/*`, and `/streamer/api/v3/*` with a bearer/raw/header token
- `managementTokenHash` in `config.json`, created by Settings token rotation, takes precedence over `SESAME_DVR_MANAGEMENT_TOKEN` and stores no plaintext token
- `SESAME_DVR_MANAGEMENT_ALLOW_REMOTE` is `false` by default; remote management also requires a valid token
- stream management API/CLI updates the in-memory config and writes the normalized `config.json`
- `enabled: false` keeps a stream configured and prevents it from auto-starting; `POST /start` can still run it temporarily until config changes or the service restarts
- most global runtime settings are still read on application start
- cleanup rereads `config.json` on each cycle to pick up `retentionDays` changes
- retention normally follows `cleanupIntervalMinutes`, but if a cleanup deletes a large archive backlog or exhausts its budget it schedules up to three short catch-up passes before returning to the normal interval

Camera, source, and per-stream changes no longer require a service restart when applied through the management API or CLI. Restart the service for global interval changes.
