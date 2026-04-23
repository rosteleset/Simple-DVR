# Simple DVR

A lightweight DVR service built with Elixir + FFmpeg for:

- live HLS streaming from cameras and other video source URLs;
- archive playback by time range;
- MP4 archive export;
- automatic retention cleanup using `retentionDays`;
- optional RTMP publishing to SRS/WebRTC while keeping DVR recording enabled.

Repository: `https://github.com/rosteleset/Simple-DVR.git`

## What the service does

- Starts and supervises one `ffmpeg` process per camera from `config.json`.
- Stores segments in `/var/dvr/<camera>/YYYY-MM-DD/HH/*.m4s`.
- Indexes DVR segments in memory and persists the index snapshot for fast restarts.
- Serves live and archive playlists over HTTP.
- Generates minute preview clips.
- Runs retention cleanup inside the Elixir supervision tree.

## Quick Start

1. Install Elixir/Erlang and media tools. See [INSTALL-ELIXIR.md](./INSTALL-ELIXIR.md) for production details.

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
- `GET /:camera/index-:timestamp-:duration.fmp4.m3u8`
- `GET /:camera/archive-:from-:duration.mp4`
- `GET /:camera/recording_status.json`
- `GET /:camera/:yyyy/:mm/:dd/:HH/:MM/:SS-preview.mp4`
- `GET /dvr/...` direct DVR file access

For full API and deployment details, see [INSTALL-ELIXIR.md](./INSTALL-ELIXIR.md).

For a complete production setup of `Simple-DVR + SRS + nginx` with WebRTC/WHEP, see [WEBRTC-SRS-HOWTO.md](./WEBRTC-SRS-HOWTO.md).

## Configuration

See [config.example.json](./config.example.json).

Key parameters:

- `dvrRoot`: DVR storage root directory (defaults to `/var/dvr`)
- `segmentDuration`: HLS segment duration (seconds)
- `liveWindow`: live window size (segments)
- `cleanupIntervalMinutes`: cleanup interval
- `cameras[]`: camera list (`name`, `source`, `retentionDays`, `audioArgs`, `ffmpegInputArgs`, `ffmpegArgs`, `rtmpPushUrl`)
- `source`: input URL or path for the camera stream
- `audioArgs`: per-camera audio args passed to ffmpeg (e.g. `["-an"]` or `["-c:a","aac","-b:a","96k"]`)
- `ffmpegInputArgs`: extra input args inserted before `-i` for this source
- `ffmpegArgs`: extra output args inserted before final playlist path for this camera; for SRS/WebRTC RTMP push, keep the exact args from the install example
- `rtmpPushUrl`: optional RTMP endpoint; when used for SRS/WebRTC, the matching `ffmpegArgs` are required, not optional tuning
- `srsStreamMonitorEnabled`: opt-in SRS API watchdog for `rtmpPushUrl` cameras; when enabled, a missing SRS stream triggers an ffmpeg restart
- `srsApiUrl`: SRS HTTP API base URL for the watchdog, usually `http://127.0.0.1:1985`

For a complete example of publishing a camera to local SRS and exposing it via WebRTC WHEP, see [WEBRTC-SRS-HOWTO.md](./WEBRTC-SRS-HOWTO.md).

## Systemd notes

If you run this as a service, verify:

- `WorkingDirectory` points to the real project directory.
- `ExecStart` points to the release executable under `_build/prod/rel/simple_media_server/bin/simple_media_server`.

## License

Licensed under [LICENSE](./LICENSE).
