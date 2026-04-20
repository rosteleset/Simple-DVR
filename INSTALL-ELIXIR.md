# Elixir Installation and Runtime

## Overview

This repository now includes an Elixir implementation that replaces the Node.js control layer while keeping:

- `ffmpeg` as the media engine
- the same `config.json`
- the same DVR file layout
- compatible HTTP endpoints
- optional `SRS` and `nginx` integration

## Requirements

- Elixir 1.19+
- Erlang/OTP 28+
- `ffmpeg`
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

That makes local loopback archive export work even without nginx, although nginx is still recommended in production.

## Production build

```bash
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix compile
MIX_ENV=prod mix release
```

Run the release:

```bash
PORT=3000 \
SIMPLE_MEDIA_SERVER_CONFIG_PATH=/opt/simple-dvr/config.json \
_build/prod/rel/simple_media_server/bin/simple_media_server start
```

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
ExecStart=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server start
ExecStop=/opt/simple-dvr/_build/prod/rel/simple_media_server/bin/simple_media_server stop
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

## nginx

You can keep the current deployment shape:

- nginx serves `/dvr/` from disk
- nginx proxies `/` to `127.0.0.1:3000`

## Config behavior

- `SIMPLE_MEDIA_SERVER_CONFIG_PATH` changes the config file path
- most runtime settings are read on application start
- cleanup rereads `config.json` on each cycle to pick up `retentionDays` changes

If cameras, sources, or global intervals change, restart the service.
