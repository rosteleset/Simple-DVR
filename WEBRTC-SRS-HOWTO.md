# Howto: Simple-DVR + SRS + nginx for WebRTC/WHEP

## Goal

Run a working single-server setup with:

- `Simple-DVR` writing HLS archive
- `SRS` serving live over WebRTC
- `nginx` exposing a convenient endpoint such as `https://<host>:8443/<camera>/whep/`

Result: one camera source, HLS archive in `Simple-DVR`, live WebRTC via `SRS`.

## Final topology

```text
Camera source
   -> Simple-DVR (Membrane by default, ffmpeg optional)
      -> HLS archive (/var/dvr/segments/<camera>/...)
      -> RTMP publish -> SRS (rtmp://127.0.0.1/live/<camera>)
SRS
   -> WebRTC WHEP play (rtc/v1/whep)
nginx
   -> proxy /<camera>/whep/ -> SRS rtc/v1/whep
```

## Prerequisites

- Ubuntu/Debian server
- working `Simple-DVR` from this repository
- `nginx` for HTTPS and WHEP proxying
- public DNS name or public IP for `rtc_server.candidate`
- `UDP 8000` reachable from clients for WebRTC media

## 1. Install SRS without Docker

The flow below was successfully used on Ubuntu.

### Dependencies

```bash
sudo apt update
sudo apt install -y git build-essential tclsh cmake pkg-config nasm ffmpeg
```

### Build

```bash
cd /opt
sudo rm -rf /opt/srs
sudo git clone -b 5.0release https://github.com/ossrs/srs.git /opt/srs
cd /opt/srs/trunk

sudo ./configure --with-rtc --sanitizer=off
sudo make -j"$(nproc)"

ls -l /opt/srs/trunk/objs/srs
```

If `objs/srs` exists, the build succeeded.

### systemd unit `/etc/systemd/system/srs.service`

```ini
[Unit]
Description=SRS Media Server
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/srs/trunk
ExecStart=/opt/srs/trunk/objs/srs -c /opt/srs/trunk/conf/srs.conf
Restart=always
RestartSec=2
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
```

Apply:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now srs
sudo systemctl status srs --no-pager -l
```

## 2. Configure SRS

File: `/opt/srs/trunk/conf/srs.conf`

```conf
# Accept RTMP only locally (Simple-DVR -> SRS)
listen              127.0.0.1:1935;
max_connections     1000;
daemon              off;

# API only locally (nginx -> SRS)
http_api {
    enabled on;
    listen 127.0.0.1:1985;
}

# Built-in SRS web server is not needed externally in production
http_server {
    enabled off;
}

rtc_server {
    enabled on;
    listen 8000;
    candidate demo.example.net;
}

# Simple-DVR publishes to rtmp://127.0.0.1/live/<camera>, so SRS sees vhost=127.0.0.1.
vhost 127.0.0.1 {
    rtc {
        enabled on;
        rtmp_to_rtc on;
        rtc_to_rtmp off;
    }
}
```

Important:

- replace `candidate demo.example.net;` with the real public DNS name or IP of the server
- make sure `UDP 8000` is reachable from outside, otherwise WebRTC may negotiate but media will fail
- `1935` and `1985` are intentionally bound to `127.0.0.1`

Apply:

```bash
sudo systemctl restart srs
sudo ss -ltnup | grep -E ':(1935|1985|8000)\b'
curl -sS http://127.0.0.1:1985/api/v1/versions
```

Expected listeners:

- `127.0.0.1:1935` for local RTMP publish
- `127.0.0.1:1985` for local API
- `0.0.0.0:8000/udp` or the server interface for WebRTC media

## 3. Configure Simple-DVR to publish RTMP into SRS

The current code in this repository already supports:

- `source` as the primary input field
- legacy fallback to `rtsp`
- `rtmpPushUrl`
- Membrane RTMP publish for supported H.264/AAC RTSP and HTTP MPEG-TS sources
- optional ffmpeg `tee` output for `HLS + RTMP` when `ingestProducer: "ffmpeg"` is set
- optional SRS stream watchdog through `srsStreamMonitorEnabled`
- explicit `-map 0:v:0` in the ffmpeg producer

### WebRTC status model

Do not treat `SRS publish ok` in the admin panel as proof that the browser will play video. It only means that the stream has `rtmpPushUrl`, ffprobe reported H.264, and the SRS API sees the published stream.

Separate these states when debugging:

- SRS publish OK: Simple-DVR is publishing RTMP and SRS sees the stream.
- WHEP session OK: the browser created a WebRTC session through WHEP, ICE/DTLS connected, and SRS is sending RTP.
- Playback OK: the browser received a track, video frames are being decoded, and the video element is actually playing.

A stream can pass the first two checks and still show a spinner if the browser cannot decode the H.264 bitstream announced by the SRS RTMP-to-RTC path.

### Codec requirements for browser WebRTC

For WebRTC through this SRS RTMP-to-RTC flow, prefer camera-side H.264 Baseline or Constrained Baseline with `packetization-mode=1`. Avoid High/Main profiles when this SRS/browser combination cannot decode them reliably. A known failure mode is a camera sending H.264 Main level 4.2 while SRS announces a lower `profile-level-id` in SDP: WHEP may establish successfully and RTP may flow, but the browser can still fail to render frames.

Simple-DVR normally copies video; without transcoding it cannot fix an incompatible H.264 profile, level, SPS/PPS, or GOP structure. If the camera allows it, set the keyframe/GOP interval to 2-5 seconds.

Do not use `rtmpPushUrl` for H.265/HEVC streams unless you add transcoding to H.264. H.265 may be archived as HLS/fMP4 with copy-stream, but RTMP/FLV plus SRS WebRTC should be treated as H.264-only in this setup.

### Important ffmpeg args

These options apply only to cameras forced to `ingestProducer: "ffmpeg"`. For
Membrane-supported H.264/AAC sources, start with only `rtmpPushUrl` and camera
codec settings.

Recommended ffmpeg baseline for H.264 cameras with SRS/WebRTC:

```json
"ffmpegArgs": ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
```

Use these options by scope:

- `-bsf:v dump_extra`: use for H.264 RTMP push when SRS/WebRTC does not receive SPS/PPS reliably or new viewers see black video until a keyframe. It adds codec extra data to keyframes.
- `-max_interleave_delta 0`: use when ffmpeg logs interleave/timestamp warnings or one branch of `tee` output delays the other branch. It is often useful for `HLS + RTMP`.
- `-fflags +genpts`: input arg; add through `ffmpegInputArgs` for RTSP cameras with broken or missing PTS, `Timestamps are unset`, `Non-monotonous DTS`, or unstable HLS/RTMP output.
- `-use_wallclock_as_timestamps 1`: input arg; try only when `+genpts` does not help and the camera has clearly bad timestamps. It can make some streams worse, so do not make it global.
- `-tag:v hvc1`: HLS/fMP4-only workaround for HEVC when ffmpeg reports `Stream HEVC is not hvc1, you should use tag:v hvc1`. Do not apply it to a camera that also uses `rtmpPushUrl`, because the same ffmpeg process writes an FLV/RTMP branch and this tag can break the FLV header.
- `-tag:v 7`: RTMP/FLV-specific H.264 codec-tag workaround. Do not make it default. In current tests, the safer common baseline for SRS/WebRTC is `["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]`.

Argument placement matters:

- `ffmpegInputArgs` are inserted before `-i`.
- Simple-DVR adds common video args such as `-map 0:v:0` and `-c:v copy`.
- `ffmpegArgs` are common output args. With `rtmpPushUrl`, they are applied before the `tee` output and affect both HLS/fMP4 and RTMP/FLV branches.
- HLS/fMP4-only args are safe only for cameras without `rtmpPushUrl` in the current config model.
- RTMP/FLV-only args cannot currently be targeted separately through `ffmpegArgs`; avoid mixing output-specific flags unless the code is extended with per-output args.

### Example working Membrane `config.json`

```json
{
  "dvrRoot": "/var/dvr",
  "segmentDuration": 4,
  "liveWindow": 6,
  "cleanupIntervalMinutes": 5,
  "srsApiUrl": "http://127.0.0.1:1985",
  "srsStreamMonitorEnabled": true,
  "srsStreamMonitorInitialDelayMs": 30000,
  "srsStreamMonitorIntervalMs": 15000,
  "srsStreamMonitorMissingThreshold": 3,
  "srsStreamMonitorRequestTimeoutMs": 2000,
  "srsStreamMonitorRestartGraceMs": 30000,
  "cameras": [
    {
      "name": "example-camera",
      "source": "https://streams.example.test/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/video1.ts",
      "retentionDays": 1,
      "audioArgs": ["-an"],
      "rtmpPushUrl": "rtmp://127.0.0.1/live/example-camera"
    }
  ]
}
```

### Example ffmpeg override

Use this shape only when you intentionally need ffmpeg-specific arguments or an
unsupported source:

```json
{
  "dvrRoot": "/var/dvr",
  "segmentDuration": 4,
  "liveWindow": 6,
  "cleanupIntervalMinutes": 5,
  "srsApiUrl": "http://127.0.0.1:1985",
  "srsStreamMonitorEnabled": true,
  "cameras": [
    {
      "name": "example-camera",
      "source": "rtsp://camera.example.test/stream1",
      "ingestProducer": "ffmpeg",
      "retentionDays": 1,
      "rtmpPushUrl": "rtmp://127.0.0.1/live/example-camera",
      "ffmpegArgs": ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    }
  ]
}
```

Important:

- do not duplicate `-map 0:v:0` inside `ffmpegArgs` if the code already adds it
- for ffmpeg H.264 cameras with WebRTC, start with the baseline `ffmpegArgs` shown above, then add timestamp input args only for cameras that need them
- for H.265 cameras without transcoding, do not set `rtmpPushUrl`; archive them as HLS/fMP4 only, and apply `-tag:v hvc1` only to HLS/fMP4 output when ffmpeg asks for it
- camera names or RTMP stream path segments containing dots or other unsafe characters are normalized before publishing to SRS, for example `vi.pribrejny-cam4` becomes `vi-pribrejny-cam4`; use the `srsStreamName` value from `GET /api/streams` for WHEP URLs when it differs from the camera name
- keep `srsStreamMonitorEnabled` enabled for SRS deployments: if a publisher disappears from SRS after an SRS restart, the watchdog detects the missing stream in SRS API and restarts the ingest producer
- prefer running `simple-dvr` as `www-data:www-data` to avoid `root:root` files inside `/var/dvr`

Restart and verify:

```bash
sudo systemctl restart simple-dvr
sudo journalctl -u simple-dvr -n 120 --no-pager -o cat | grep -E 'Starting (membrane|ffmpeg)|ingest producer exited|example-camera'
curl -sS http://127.0.0.1:1985/api/v1/streams/ | grep -E '"name":"example-camera"|"publish"|"video"|"clients"'
```

Expected:

- `publish.active: true`
- `video` is not `null`

## 4. Configure nginx

### DVR + API on plain HTTP

If you want a plain HTTP endpoint for DVR/API, use a separate server block:

```nginx
server {
    listen 5080 default_server;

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

    location / {
        proxy_pass http://127.0.0.1:3000;
        add_header Cache-Control no-cache;
    }
}
```

### HTTPS + WHEP endpoint on `8443`

```nginx
server {
    listen 8443 ssl http2 default_server;

    ssl_certificate     /etc/ssl/cert.pem;
    ssl_certificate_key /etc/ssl/key.pem;

    client_max_body_size 100M;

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

    location ~ ^/(?<cam>[A-Za-z0-9_-]+)/whep/?$ {

        if ($request_method = OPTIONS) {
            add_header Access-Control-Allow-Origin "*" always;
            add_header Access-Control-Allow-Methods "POST, OPTIONS" always;
            add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
            add_header Content-Length 0;
            add_header Content-Type text/plain;
            return 204;
        }

        if ($request_method != POST) { return 405; }

        rewrite ^/(?<cam>[A-Za-z0-9_-]+)/whep/?$ /rtc/v1/whep/?app=live&stream=$cam break;

        proxy_pass http://127.0.0.1:1985;
        proxy_http_version 1.1;
        proxy_set_header Host 127.0.0.1;
        proxy_set_header Connection "";
        proxy_buffering off;
        proxy_request_buffering off;

        proxy_hide_header Access-Control-Allow-Origin;
        proxy_hide_header Access-Control-Allow-Methods;
        proxy_hide_header Access-Control-Allow-Headers;

        add_header Access-Control-Allow-Origin "*" always;
        add_header Access-Control-Allow-Methods "POST, OPTIONS" always;
        add_header Access-Control-Allow-Headers "Content-Type, Authorization" always;
    }

    location / {
        proxy_pass http://127.0.0.1:3000;
        add_header Cache-Control no-cache;
    }
}
```

Apply:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

Route checks:

```bash
curl -k -i -X OPTIONS https://demo.example.net:8443/example-camera/whep/
curl -k -i https://demo.example.net:8443/example-camera/whep/
```

Expected:

- `OPTIONS` -> `204`
- `GET` -> `405`, which is normal

Actual playback requires a WebRTC client that sends a `POST` SDP offer to `/example-camera/whep/`.

## 5. Autostart and reboot checks

```bash
sudo systemctl enable srs simple-dvr
sudo systemctl status srs simple-dvr --no-pager
```

After reboot:

```bash
curl -sS http://127.0.0.1:1985/api/v1/streams/ | grep -E '"name":"example-camera"|"publish"|"video"'
```

## 6. What can be cleaned under `/opt/srs`

Safe to remove to save disk space:

```bash
sudo rm -rf /opt/srs/.git
sudo rm -rf /opt/srs/trunk/objs/Platform-*
sudo find /opt/srs/trunk/objs -maxdepth 1 -type f -name '*.log' -delete
```

Do not remove:

- `/opt/srs/trunk/objs/srs`
- `/opt/srs/trunk/conf/srs.conf`
- `/opt/srs/trunk/objs/nginx/html` if you use SRS built-in static/test pages

## 7. Note about "WHEP"

In this setup the external `/.../whep/` URL proxies into the SRS `rtc/v1/whep` API. The trailing slash matters for the SRS test player: its JavaScript validates the URL by checking for the `/whep/` substring.
