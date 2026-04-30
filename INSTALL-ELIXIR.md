# Installation and Runtime

## Overview

Simple DVR is an Elixir service that keeps:

- `ffmpeg_nif` as the default ingest engine without one external `ffmpeg` OS process per compatible stream, regular ffmpeg CLI as fallback/override, and Membrane as an explicit backend for supported RTSP and direct HTTP(S) MPEG-TS `.ts` sources
- `config.json` based configuration
- the DVR file layout under `dvrRoot/segments` and `dvrRoot/previews`
- HTTP endpoints for live, archive, preview, export, and status
- optional `SRS` and `nginx` integration

## Requirements

- Elixir 1.19+
- Erlang/OTP 28+
- `ffmpeg` for preview generation, explicit `ingestProducer: "ffmpeg"`/`"ffmpeg_cli"` streams, and fallback when `ffmpeg_nif` cannot handle a camera or MP4 archive export
- for default `ingestProducer: "ffmpeg_nif"`: Rust/Cargo, `pkg-config`, `libclang` for bindgen, and FFmpeg development headers/libraries (`libavformat`, `libavcodec`, `libavutil`, `libavdevice`, `libswresample`, `libswscale`); if the NIF is not built or cannot be loaded, the service falls back to the regular `ffmpeg` producer
- `inotifywait` from `inotify-tools` on Linux for event-driven archive indexing
- `nginx` for the usual production `/dvr/` alias setup
- `SRS` if you use the current RTMP/WebRTC flow

## Config

The Elixir service reads the same `config.json`.

Default path:

```text
./config.json
```

Override it with:

```bash
export SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json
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
- `GET /api/config`
- `GET /api/sessions`
- `GET /api/logs`
- `GET /api/streams`
- `GET /api/streams/:name`
- `GET /api/streams/:name/logs`
- `GET /api/streams/:name/ffprobe`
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

That makes local loopback archive export work even without nginx, although nginx is still recommended in production.

## Runtime stream management

Create or update stream payloads use the same camera fields as `config.json`: `name`, `source`, `enabled`, `retentionDays`, `disableAudio`, `audioArgs`, `ffmpegInputArgs`, `ffmpegArgs`, `rtmpPushUrl`, `ingestProducer`, `membraneStorage`, `authMode`, and `authToken`. `name` is used in API paths and archive paths; `/`, `.`, and `..` are rejected, so use `_` or `-` instead of path separators. `retentionDays` accepts a number of days or a string with `d`, `h`, or `m` suffix, for example `1`, `3d`, `6h`, or `180m`; persisted configs are normalized back to days.

Disabled streams remain in config and in `GET /api/streams`, but their camera runtime supervisor is not started at boot. When a stream is enabled, the runtime supervisor, ingest producer runner, and optional SRS monitor are started lazily; disabling the stream stops them again. Segment indexes are managed separately so archive metadata can still be read without holding per-camera runtime processes.

`start` and `stop` are runtime-only operations. They do not update `config.json`: `start` can temporarily run a disabled stream, and `stop` can temporarily stop an enabled stream. `enable` and `disable` are persistent operations: they change `enabled` in config, clear any temporary runtime override, and synchronize runtime with the new desired state.

SimpleDVR also runs a runtime reconciler and an ingest producer health check. If a desired stream loses its camera supervisor, the reconciler starts it again. If a producer runner is alive but has no producer process and no restart already scheduled, the health check schedules a restart and writes an event to the global SimpleDVR log. If the producer is alive but the archive is stale and no new segments appear for longer than `archiveStaleRestartAfterSeconds` (300 seconds by default), the reconciler restarts the producer and writes an `archive_stale_restart` event.

SimpleDVR writes durable archive segments under `dvrRoot/segments/<camera>/...` and preview MP4 files under `dvrRoot/previews/<camera>/...`. `ingestProducer` defaults to `ffmpeg_nif`: FFmpeg libraries run through a Rustler NIF for HLS/fMP4 ingest without an external `ffmpeg` OS process and can also publish H.264 video with audio disabled or known AAC audio copy to `rtmpPushUrl` through a native libavformat `tee` output. It does not support custom `ffmpegInputArgs`, arbitrary `ffmpegArgs`, or audio transcoding, so those cameras select the regular ffmpeg CLI producer. If the `.so` is not built or cannot be loaded, `ffmpeg_nif` also delegates startup to regular ffmpeg. Set `ingestProducer: "ffmpeg"` or `"ffmpeg_cli"` globally or per camera to force the CLI ffmpeg producer. Set `ingestProducer: "membrane"` to force Membrane for supported RTSP and direct HTTP(S) MPEG-TS `.ts` sources; the Membrane producer writes self-initializing EMS-lite `.fmp4` archive files directly under `dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4` and can publish H.264/AAC streams to `rtmpPushUrl`. Keep `rtmpPushUrl` disabled for H.265/HEVC cameras unless the camera or another component transcodes to H.264. When EMS-lite mirror is enabled for ffmpeg/ffmpeg_nif ingest, the producer writes transient HLS/fMP4 output under `dvrRoot/segments/_ingest/<camera>/...`; the watcher mirrors those media-only `.m4s` files into durable self-initializing `.fmp4` archive files. Public HLS segment URLs still use `/dvr/<camera>/...`; the HTTP handler maps them to `dvrRoot/segments` and does not serve `_ingest`.

`membraneStorage` defaults to `archive`. Set it to `blackhole` only for profiling/debugging: the Membrane ingest pipeline still runs, but video segments are discarded instead of being written to the archive or indexed.

SimpleDVR runs one root segment watcher for `dvrRoot/segments` instead of one watcher per camera. On Linux it starts `inotifywait` directly and subscribes only to `close_write`, `moved_to`, and `create`, so in-progress `.m4s` `modify` noise does not enter the BEAM mailbox. Completed `.m4s` events are routed by either archive path or `_ingest` path, while new archive hour directories trigger a targeted archive reconciliation. If `inotifywait` cannot watch `dvrRoot/segments`, the watcher writes a warning to the global log, enables polling in segment indexes, and retries with backoff from 1 to 60 seconds. Runtime start also requests an initial archive rescan. For `ffmpeg` and fallback producers, the segment index checks current/previous hour-dir metadata every 10 seconds; if archive files appear without a watcher event, the index is rebuilt from disk. Membrane streams do not run this frequent recent check because the Membrane storage callback writes the archive segment and immediately sends `SegmentIndex.segment_created(...)` itself. Preview generation writes outside the watched segment tree, so preview file creation does not affect segment directory metadata.

By default the management API is local-only. Direct `127.0.0.1`/`::1` requests are accepted, while proxied requests with non-local `X-Forwarded-For` or `X-Real-IP` are rejected. Do not publish `/api/streams`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/status` through nginx unless remote management is intentionally enabled.

Playback authorization:

- Global `authBackendUrl` is managed through `GET/PATCH /api/config`.
- Per-stream `authMode` accepts `none`, `static`, or `authBackend`.
- `static` compares `?token=...` against per-stream `authToken`.
- `authBackend` sends a Flussonic-compatible play authorization request to `authBackendUrl`; unavailable fields are sent as `NonAvailable`.
- HLS authorization is checked on playlist endpoints. Generated playlists keep `/dvr/...` segment URLs clean and do not append token query parameters.

Optional security settings:

```bash
export SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN='change-this-token'
export SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=false
```

When `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` is set, every management request must include either `Authorization: Bearer <token>` or `X-Management-Token: <token>`. Remote clients are accepted only when `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true` and the token is valid.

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
```

Bulk `action` accepts `start`, `stop`, `enable`, `disable`, and `delete`. `POST /api/streams/bulk` is asynchronous: it validates the request, creates an in-memory job, returns `202 Accepted`, and runs the selected streams in the background. Poll `GET /api/streams/bulk/:id` until `status` becomes `completed` or `failed`. `start`/`stop` are runtime-only; `enable`/`disable` persist `enabled` to config.

The source-tree CLI wraps the same HTTP API:

```bash
mix simple_media_server.streams list
mix simple_media_server.streams add --name cam3 --source rtsp://login:password@camera-host/stream
mix simple_media_server.streams modify cam3 --retention-days 180m
mix simple_media_server.streams stop cam3
mix simple_media_server.streams start cam3
mix simple_media_server.streams disable cam3
mix simple_media_server.streams enable cam3
mix simple_media_server.streams delete cam3
mix simple_media_server.streams bulk start cam1 cam2
mix simple_media_server.streams bulk-status bulk-1
mix simple_media_server.streams stop cam1 cam2
```

The CLI uses `SIMPLE_MEDIA_SERVER_API_URL`, or `http://127.0.0.1:$PORT`, or `http://127.0.0.1:3000`. Use `--base-url` to override it. Pass a token through `--token` or `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN`.

## Web admin panel

The built-in browser panels are available at:

```text
http://127.0.0.1:3000/admin
http://127.0.0.1:3000/dashboard
```

They are static UIs served from the Elixir app. Stream edits, runtime start/stop, config enable/disable, bulk operations, deletion, client-session reads, and server-status reads are protected by `SimpleMediaServer.Web.ManagementAuth`.

The panel also reads monitoring and playback endpoints:

- `GET /api/streams` for stream config and runtime status
- stream responses include top-level `runtimeDesired`, `runtimeOverride`, and `running` fields; `runtimeOverride` is `started` or `stopped` only after a temporary runtime-only start/stop, while `running=true` means the ingest producer is currently running
- stream responses include `ffmpegStartedAtUnix` and `ffmpegUptimeSeconds` for the currently running ingest producer; the admin panel shows this uptime in the stream list and selected-stream status pills
- stream responses include `ffprobeSummary` with video codec, audio codec, and bitrate from the last saved `ffprobe`; the admin panel shows these values and SRS/WebRTC publish readiness as tags in the stream list
- stream responses include `archiveStatus`, where `writing=true` means the ingest producer is running and the latest indexed segment is still fresh
- aggregate stream counters, including SRS live/viewer/bitrate stats, are calculated in the browser from `GET /api/streams`
- aggregate summary cards are clickable and filter the stream list; `Total` clears search and card filter
- stream search and pagination are handled in the browser from the same loaded stream list
- stream responses include `srsStreamName` and, when SRS API is reachable, `srs` publish stats for `rtmpPushUrl` streams; the admin panel uses `srsStreamName` for WHEP URLs
- `POST /api/streams/bulk` for selected-stream bulk runtime start/stop, persistent enable/disable, and delete operations; the admin panel polls `GET /api/streams/bulk/:id` for task progress
- `GET /api/streams/:name/logs` for bounded in-memory stdout/stderr-style lines from the selected stream's ingest producer
- `GET /api/logs` for the bounded in-memory global SimpleDVR event log: stream management, ingest lifecycle, SRS watchdog, retention cleanup, archive indexing, preview generation, and archive export events
- `GET /api/streams/:name/ffprobe` for the last saved `ffprobe` information; the probe runs when the ingest producer starts, and probe failures do not block stream startup
- `GET/PATCH /api/config` for global settings such as `authBackendUrl`
- `GET /api/sessions` for client sessions: SRS playback clients are read from the SRS API, Simple-DVR RTMP publisher sessions are hidden from the table and reported as `srs.hiddenPublishers`, and HLS clients are approximated from recent playlist/segment requests seen by Simple-DVR
- `GET /:camera/recording_status.json` for archive timeline ranges
- `GET /:camera/live.m3u8` for live HLS playback
- `POST /:camera/whep/` for live WebRTC playback when the SRS/nginx WHEP proxy is configured
- `GET /:camera/dvr.m3u8?start=<ISO>&end=<ISO>` for archive HLS playback
- `GET /:camera/archive-:from-:duration.mp4` for MP4 archive export links

For the currently selected stream, the panel also shows the supported playback/archive and management API URLs and can copy them as `METHOD URL`.

The `/dashboard` page polls `GET /api/system/status` and shows CPU/core load, load average, RAM/swap, process counts and top processes, network counters/rates, and disk usage. Linux hosts expose the richest data through `/proc`; non-Linux hosts return the available fallback metrics. It now also exposes `segmentWatcher` diagnostics:
`pendingSegments` (active segment debounce entries) and `staleMessageDrops` (discarded stale `segment_ready` events), useful for diagnosing mailbox backpressure on heavy starts.
Dashboard accepts the same query/session management token as `/admin`, but intentionally does not render a visible token form.

Security notes:

- Local use through `http://127.0.0.1:3000/admin` or `/dashboard` follows the default local-only management policy.
- For production remote use, prefer an SSH tunnel to the local service port.
- If you intentionally expose remote management through nginx, set `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN`, set `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true`, and make sure nginx forwards `X-Forwarded-For` and `X-Real-IP`.
- Do not expose `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, or `/api/system/status` tokenless.
- To open a panel with a prefilled token, use `/admin?token=<token>` or `/dashboard?token=<token>`. The panels also accept `management_token` and `managementToken`, save the token to `sessionStorage`, and remove it from the address bar. Query-string tokens can still be logged by proxies before cleanup.

WebRTC note:

- WHEP is served by the nginx/SRS endpoint, not by the Elixir port `3000`.
- If operators open the panel through `http://127.0.0.1:3000/admin`, set `WHEP base URL` in the panel to the public WHEP origin, for example `https://example.net:8443`.
- Streams without `rtmpPushUrl` are not available through WebRTC.
- `SRS publish ok` means RTMP publish is visible in SRS and ffprobe reported H.264. It does not guarantee browser playback. Distinguish SRS publish, WHEP session establishment, and actual decoded video frames.
- For SRS WebRTC without transcoding, prefer H.264 Baseline or Constrained Baseline and a 2-5 second GOP/keyframe interval. Do not set `rtmpPushUrl` for H.265/HEVC cameras unless you transcode them to H.264.
- H.264 WebRTC cameras usually need only `rtmpPushUrl` with the default `ffmpeg_nif` backend when audio is disabled or AAC-copy compatible. If a camera is forced to `ingestProducer: "ffmpeg"`/`"ffmpeg_cli"`, start with `ffmpegArgs: ["-bsf:v","dump_extra","-max_interleave_delta","0"]`. Add `ffmpegInputArgs: ["-fflags","+genpts"]` only for cameras with timestamp problems. HLS/fMP4-only flags such as `-tag:v hvc1` must not be used on an ffmpeg camera that also writes RTMP/FLV through `tee`.

## Production build

```bash
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix compile
MIX_ENV=prod mix release
```

If `/tmp` is constrained on build hosts, set a larger temp directory explicitly:

```bash
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix deps.get --only prod
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix compile
TMPDIR=/var/dvr/tmp MIX_ENV=prod mix release
```

Run the release:

```bash
PORT=3000 \
SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json \
_build/prod/rel/simple_media_server/bin/simple_media_server start
```

## Optional host-bound license

The service can be bound to a specific server with a signed `license.json`. This is off by default. Enable it only after you have built the release with the repository public key or another chosen public key and installed a matching license file.

Storage locations:

- main `SimpleDVR` repository: `priv/license/simple-dvr-license-public.pem`
- private Gitap repository `SesameWare/SimpleDVR-License-Keys`: `private/production/simple-dvr-license-private.pem`, `public/production/simple-dvr-license-public.pem`, `clients/<server>/fingerprint.txt`, `clients/<server>/license.json`, and optionally `clients/<server>/public/`
- production server: only the installed `license.json`, for example `/var/lib/simple-dvr/license.json` or another path from `SIMPLE_DVR_LICENSE_PATH`

Generate a production signing key once and write the private key only to the private key repository:

```bash
mkdir -p ../SimpleDVR-License-Keys/private/production ../SimpleDVR-License-Keys/public/production
openssl genrsa -out ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem 3072
openssl rsa -in ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem -pubout -out ../SimpleDVR-License-Keys/public/production/simple-dvr-license-public.pem
```

The default public verification key is stored in `priv/license/simple-dvr-license-public.pem` and is compiled into the release. If you rotate the signing key, replace that public key file before building:

```bash
cp ../SimpleDVR-License-Keys/public/production/simple-dvr-license-public.pem priv/license/simple-dvr-license-public.pem
MIX_ENV=prod mix release
```

For one-off builds you can also override the public key at compile time with `SIMPLE_DVR_LICENSE_PUBLIC_KEY_PATH=/secure/simple-dvr-license-public.pem`.

Get the target server fingerprint. With source code available you can use the Mix task:

```bash
mix simple_media_server.license fingerprint
```

On a source-less release host, use release eval instead:

```bash
/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server eval \
  'IO.puts(Jason.encode!(SimpleMediaServer.HostFingerprint.snapshot(), pretty: true))'
```

Sign a license on the license issuing machine:

```bash
mix simple_media_server.license sign \
  --fingerprint <fingerprint> \
  --private-key ../SimpleDVR-License-Keys/private/production/simple-dvr-license-private.pem \
  --server-name video-server-1 \
  --out ../SimpleDVR-License-Keys/clients/video-server-1/license.json
```

Optional license fields:

- `--license-id ID`
- `--not-before 2026-04-28T00:00:00Z`
- `--expires-at 2027-04-28T00:00:00Z`
- repeated `--fingerprint FP` values for a license that allows several hosts

Install and enable the license:

```bash
sudo install -m 0640 -o simple-dvr -g simple-dvr ../SimpleDVR-License-Keys/clients/video-server-1/license.json /var/lib/simple-dvr/license.json
sudo systemctl edit simple-dvr
```

Systemd override:

```ini
[Service]
Environment=SIMPLE_DVR_LICENSE_REQUIRED=true
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/license.json
```

You can verify a license before restarting:

```bash
mix simple_media_server.license verify --path license.json --fingerprint <fingerprint>
```

This check prevents accidental or casual reuse of the same release on another machine. It is not a cryptographic guarantee against someone who has root access and can replace the release or alter the runtime environment.

## Unprotected rbt test deploy

For fast internal testing, deploy an unprotected build to `rbt` without issuing `license.json`:

```bash
scripts/deploy-rbt-unprotected.sh
```

The script:

- syncs the current checkout to `rbt:/opt/simple-dvr`;
- does not copy or overwrite `config.json`;
- builds the `MIX_ENV=prod` release on `rbt`;
- installs the `zz-unprotected-rbt.conf` systemd override;
- restarts the `simple-dvr` unit.

The override explicitly disables mandatory licensing and points the license path at a separate non-existent file, so the test host is not coupled to an old `/var/lib/simple-dvr/license.json`:

```ini
[Service]
Environment=SIMPLE_DVR_LICENSE_REQUIRED=false
Environment=SIMPLE_DVR_LICENSE_PATH=/var/lib/simple-dvr/unprotected-license-disabled.json
```

If the host, install path, config path, service name, or port differs:

```bash
RBT_HOST=rbt \
REMOTE_DIR=/opt/simple-dvr \
REMOTE_CONFIG_PATH=/opt/simple-dvr/config.json \
SERVICE=simple-dvr \
PORT=3000 \
BUILD_TMP_DIR=/var/dvr/tmp \
scripts/deploy-rbt-unprotected.sh
```

Use this mode only for internal testing, for example to validate the EMS-lite-compatible DVR layout and the next steps of the ffmpeg-to-Membrane migration.

Run a post-deploy smoke check from the source tree:

```bash
RBT_HOST=rbt \
SERVICE=simple-dvr \
scripts/rbt-smoke-check.sh
```

The check reports service state, effective ingest producer, recent archive
growth, live playlist segment availability, preview HTTP status, and recent
producer journal events. It does not print camera source URLs.

## systemd example

```ini
[Unit]
Description=Simple Media Server (Elixir)
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/simple-dvr
Environment=PORT=3000
Environment=SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json
Environment=ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none
ExecStart=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server start
ExecStop=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server stop
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

The `ERL_AFLAGS` line is required for production deployments, especially hosts with hundreds of streams. It disables BEAM scheduler busy-wait for normal, dirty CPU, and dirty IO schedulers. Without it, an otherwise idle `beam.smp` process can keep burning CPU simply because the VM is spinning scheduler threads. On `video-server.freedom1.ru`, this lowered empty-service `beam.smp` CPU from roughly `13.4%` to `2.5-2.9%` of one core on a 20-second `/proc` sample.

## nginx

You can keep the current deployment shape:

- nginx serves `/dvr/` from disk
- nginx proxies `/` to `127.0.0.1:3000`
- proxy locations should pass `X-Forwarded-For` and `X-Real-IP` so local-only management protection can distinguish external clients from direct loopback requests

With the default `dvrRoot=/var/dvr`, the `/dvr/` alias should point at `/var/dvr/segments/`, not at `/var/dvr/`.

## DVR Layout Migration

Versions before the split storage layout wrote everything under `/var/dvr/<camera>/...`: segments, init files, `init_map.json`, and preview MP4 files. The new layout uses:

- `/var/dvr/segments/<camera>/...` for the HLS/fMP4 archive;
- `/var/dvr/previews/<camera>/...` for `*_preview.mp4`;
- public segment URLs remain `/dvr/<camera>/...`.

If you update the code and nginx alias without migrating the data, old archive files under `/var/dvr/<camera>/...` will not be found. Run the migration while SimpleDVR is stopped so ffmpeg cannot write into the old tree during the move.

Commands for the default `dvrRoot=/var/dvr`. Set `SERVICE` to the systemd unit that actually runs the Elixir service: new installs usually use `simple-dvr`, while older staging hosts may use `simple-media-server`.

```bash
SERVICE=simple-dvr
# SERVICE=simple-media-server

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
```

Then update the nginx alias:

```nginx
location /dvr/ {
    alias /var/dvr/segments/;
}
```

Apply the config and restart SimpleDVR:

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
systemctl status simple-dvr --no-pager
```

The final `find` in `segments` should normally print nothing: preview files should no longer live next to segment files.

## Config behavior

- `SIMPLE_MEDIA_SERVER_CONFIG_PATH` changes the config file path
- `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` protects `/api/streams*`, `/api/config`, `/api/logs`, `/api/sessions`, and `/api/system/status` with a bearer/header token
- `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE` is `false` by default; remote management also requires a valid token
- stream management API/CLI updates the in-memory config and writes the normalized `config.json`
- `enabled: false` keeps a stream configured and prevents it from auto-starting; `POST /start` can still run it temporarily until config changes or the service restarts
- `membraneStorage: "blackhole"` is a profiling/debug mode for Membrane streams; it discards archive segments and must not be used for production recording
- `emsLiteMirrorEnabled` enables the experimental mirror from ffmpeg `.m4s` + init into EMS-lite-compatible self-initializing `.fmp4`; it can be set globally or per camera
- `emsLitePruneMirroredLegacyEnabled` lets retention cycles prune mirrored legacy `.m4s` files automatically after verification
- `emsLitePruneMirroredLegacyMinAgeSeconds` controls the minimum automatic prune age; default is 3600 seconds
- most global runtime settings are still read on application start
- cleanup rereads `config.json` on each cycle to pick up `retentionDays` changes

Camera, source, and per-stream changes no longer require a service restart when applied through the management API or CLI. Restart the service for global interval changes.

For already stored legacy archive data, use the dry-run backfill task:

```bash
mix simple_media_server.dvr.mirror_backfill --camera cam1 --limit 100
```

Actual `.fmp4` writes require the explicit `--write` flag.

After the mirror is verified, prune mirrored legacy `.m4s` files with a dry-run first:

```bash
mix simple_media_server.dvr.prune_mirrored_legacy --camera cam1 --limit 1000
```

Actual deletion requires `--write`. By default the task only considers mirrored
legacy files older than one hour; override with `--min-age SECONDS` when needed.

After a successful dry-run/write verification, enable
`emsLitePruneMirroredLegacyEnabled` to keep new mirrored legacy files from
accumulating during normal retention cycles. When enabled, the watcher also
prunes newly mirrored `.m4s` files immediately after creating the matching
`.fmp4` once `emsLitePruneMirroredLegacyMinAgeSeconds` allows it.
