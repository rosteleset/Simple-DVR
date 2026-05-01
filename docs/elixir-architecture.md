# Elixir Architecture

Russian version: [elixir-architecture.ru.md](./elixir-architecture.ru.md)

This document describes the current Elixir runtime after the ffmpeg_nif,
dashboard, and CPU optimization work. The old Membrane ingest backend is now
experimental reference code under `experimental/membrane_ingest/` and is not
part of the default build or runtime.

## Runtime Overview

SimpleDVR is an Elixir supervision tree around camera ingest, DVR indexing,
HLS playlist synthesis, native WebRTC/WHEP, preview generation, retention
cleanup, SRS monitoring, and the admin API. The filesystem under `dvrRoot`
remains the source of truth; there is no database.

`ffmpeg_nif` is the default ingest producer. It uses FFmpeg libraries through a
Rustler NIF for HLS/fMP4 ingest and native H.264 WebRTC/WHEP without a separate
`ffmpeg` OS process; when the `.so` is unavailable or camera options are
unsupported, it falls back to the regular ffmpeg CLI producer. `ingestProducer:
"ffmpeg"`/`"ffmpeg_cli"` force the CLI producer. The module name
`SimpleMediaServer.Camera.FFmpegRunner` is historical: it now owns the lifecycle
of the selected ingest producer, not necessarily an `ffmpeg` OS process.

## Supervision Topology

Top-level runtime children:

```text
SimpleMediaServer.Supervisor
├─ Config.Store
├─ EventLogStore
├─ Camera.RuntimeState
├─ Camera.FFmpegLogStore
├─ Camera.FFprobeStore / FFprobeRetry
├─ Streams.BulkJobStore
├─ Web.HLSSessionStore
├─ Registry (SimpleMediaServer.Registry)
├─ DynamicSupervisor (SegmentIndexDynamicSupervisor)
├─ DynamicSupervisor (CameraDynamicSupervisor)
├─ Task supervisors (bulk, archive, preview, ffprobe)
├─ SRS.StreamMonitor
├─ DVR.SegmentWatcher
├─ Boot
├─ Camera.RuntimeReconciler
├─ Retention.Scheduler
├─ Previews.Scheduler
└─ Bandit -> Web.Router
```

Per configured camera, `Boot` ensures:

- a camera archive directory under `dvrRoot/segments/<camera>`;
- a preview directory under `dvrRoot/previews/<camera>`;
- one `DVR.SegmentIndex` process under `SegmentIndexDynamicSupervisor`.

The camera runtime subtree is separate and exists only when the stream is
currently desired to run:

```text
Camera.Supervisor(<camera>)
└─ Camera.FFmpegRunner
   └─ selected ingest producer:
      ├─ Ingest.FFmpegNifProducer
      └─ Ingest.FFmpegProducer
```

Disabled or runtime-stopped streams keep their `SegmentIndex` available for
archive reads, but stopped indexes hibernate and do not keep periodic recent
reconciliation loops running.

## Filesystem Contract

With the default `dvrRoot=/var/dvr`, durable archive and previews are split:

```text
/var/dvr/segments/<camera>/...
/var/dvr/previews/<camera>/...
```

Self-initializing archive fMP4 segments use this durable layout:

```text
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
```

Each `.fmp4` file is self-initializing: it contains the MP4 init boxes and the
media fragment in the same immutable file. Public segment URLs still use
`/dvr/<camera>/...`.

Current `ffmpeg_nif` and `ffmpeg` HLS/fMP4 output uses:

```text
YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
init.mp4
init-<from>.mp4
init_map.json
index.m3u8
```

At this stage `ffmpeg_nif` writes the same HLS/fMP4 output through libavformat,
but from a native thread inside the BEAM OS process instead of a separate
`ffmpeg` process. H.264 video packets can also be forwarded to the native
WebRTC/WHEP broadcaster without RTMP/SRS and without transcoding. For H.264
streams with audio disabled or known AAC audio copy it can still use the legacy
native libavformat `tee` output to write HLS/fMP4 and publish a second FLV/RTMP
copy to `rtmpPushUrl`; H.265/HEVC streams must keep RTMP disabled unless another
component transcodes them to H.264.

Preview files are separate from archive segments:

```text
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.jpg
```

JPEG previews are generated only when `previewJpegEnabled` is enabled. They are
served as `/:camera/preview.jpg` for the latest image and
`/:camera/:timestamp-preview.jpg` for a Unix timestamp; timestamp requests fall
back to the nearest available JPEG preview when the exact minute is missing.

## Recording Flow

1. `Camera.FFmpegRunner` refreshes config and chooses a producer via
   `Ingest.ProducerSelector`.
2. `Ingest.FFmpegNifProducer` is the default path for simple HLS/fMP4 ingest
   native H.264 WebRTC/WHEP, and legacy H.264 RTMP push with audio disabled or
   known AAC copy, without custom input args or audio transcoding; unsupported
   cases use `Ingest.FFmpegProducer`. Native WHEP does not require
   `rtmpPushUrl`; H.264/AAC streams can still be published to `rtmpPushUrl`;
   HEVC streams are still archived, but RTMP/SRS publishing is skipped unless
   the camera or an `ffmpeg` override transcodes to H.264.
3. `DVR.SegmentWatcher` runs once for the whole `dvrRoot/segments` tree. It
   routes completed `.m4s`/`.fmp4` files and new hour-directory events to the
   right camera.
4. `DVR.SegmentIndex` applies normal monotonic append events through a fast
   path, updates recent ranges incrementally, and persists compact snapshots.
   Full or targeted reconciliation is still available for runtime start,
   retention/archive events, watcher fallback, and debug recovery.

On the SegmentIndex hot path, `entries_array` is the source of truth for
live reads, archive range reads, and snapshot persistence. `recent_hour_entries`
is a derived view used by slower reconciliation/update paths. Normal monotonic
segment appends update `entries_array`, `latest_entry`, and `ranges`
incrementally and mark the recent-hour view dirty instead of rewriting the
per-hour list for every segment. The dirty view is synchronized lazily before
slow paths that need it: out-of-order insertion, hour rotation, incremental
refresh, targeted reconciliation, or replacement of an hour.
Hour-directory metadata follows the same pattern: segment appends mark the hour
dirty, and exact filesystem `stat` metadata is refreshed in a small batch before
snapshot persistence instead of on every segment event.

Segment indexes check current/previous hour metadata every 10 seconds as a
guard against missed filesystem events. `SegmentWatcher` intentionally debounces
completed-segment notifications before calling `SegmentIndex.segment_created/2`,
so immediately after a segment write the hour-directory metadata can change
before the event reaches the index. The normal race is covered by
`SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`, which defaults to
`2000`: if the changed recent hour directories have a very fresh `mtime`, the
index waits for the next check instead of logging
`segment_index_recent_reconcile_needed` and starting targeted reconciliation.
The grace period only applies to changed recent hours; new or removed hour
directories still reconcile immediately.

## Playlist Flow

Live and archive playlists are synthesized by Elixir from `SegmentIndex`, not
served from producer-written playlists.

For self-initializing archive `.fmp4` segments:

- `DVR.MP4SegmentInfo` parses and caches top-level MP4 box ranges by
  `{path, size, mtime}`;
- `DVR.PlaylistEntries` points `#EXT-X-MAP` at the init byte range inside the
  same segment file;
- `DVR.PlaylistBuilder` emits `#EXT-X-BYTERANGE` for the media range;
- discontinuities are inserted when adjacent indexed entries have real archive
  gaps or a reset MP4 decode timeline.

For HLS fMP4 `.m4s` segments, playlists use `DVR.InitMap` to resolve the
correct `init-<from>.mp4` epoch and insert `#EXT-X-MAP` when the init file
changes.

`LiveController` reads only the live window tail. `ArchiveController` uses
binary-search bounds in `SegmentIndex.entries_in_range/3`, so archive playlist
requests do not copy or scan the full segment list.

MP4 archive export uses `Native.FFmpegIngest.export_mp4/2` first: the Rustler
NIF opens the generated archive HLS playlist through libavformat and remuxes it
to MP4 with packet copy and `faststart`. If the NIF is unavailable or the remux
fails, `Archive.Export` falls back to the regular CLI `ffmpeg` path. Export
requests pass through the same `PlaybackAuth` check as archive HLS playlists and
forward the original query string to the internal playlist URL.

## Native WebRTC/WHEP

`Web.WhepController` accepts `POST /:camera/whep/` with an SDP offer
(`application/sdp`), applies the same `PlaybackAuth` used by HLS playlists, and
calls `Native.FFmpegIngest.webrtc_whep_offer/2`. The Rust NIF creates a WebRTC
peer connection through `webrtc-rs`; ICE, DTLS, SRTP, RTP, and RTCP are handled
by the library, while SimpleDVR forwards H.264 samples from the existing
libavformat ingest loop.

WHEP sessions live in a native registry by `session_id`; the response is
`201 Created` with `Location: /:camera/whep/:session_id`, and cleanup is exposed
as `DELETE /:camera/whep/:session_id`. A bounded per-session queue protects the
ingest hot path: a slow viewer closes its own session instead of blocking
archive writing.

Current experimental limitations:

- H.264/AVC video copy only;
- no audio track yet;
- no transcoding;
- TURN/STUN configuration is not exposed yet;
- SRS remains only a legacy/diagnostic path for old RTMP/WHEP A/B tests.

## Runtime Management

`SimpleMediaServer.Streams` is the domain API behind the admin UI, HTTP
management endpoints, and Mix CLI. Runtime-only `start`/`stop` operations are
stored in `Camera.RuntimeState`; persistent `enable`/`disable` updates
`config.json` through `Config.Store` and `Config.Writer`.

`Camera.RuntimeReconciler` periodically ensures desired streams have a runtime
supervisor and stopped streams do not. It also performs stale-archive restarts
with jitter and cooldown, so restart storms are spread out over time.

`SRS.StreamMonitor` is a single shared poller, not one process per camera. It
fetches `/api/v1/streams` once per interval, builds a stream-name map, serves a
cached lookup to `/api/streams`, and restarts missing SRS publishers only after
threshold, archive-freshness, grace, and suppression checks.

## Background Work

`Previews.Scheduler` scans enabled cameras, deduplicates by preview minute key,
applies per-camera throttling via `previewMinIntervalMs`, and runs generation
with bounded concurrency. `Previews.Generator` still uses `ffmpeg` with one
thread and `ultrafast` H.264 output to create browser-friendly preview MP4
files. Preview generation can be disabled globally with `previewEnabled`.

`Retention.Cleaner` deletes expired archive hour directories and preview files
within per-camera budgets, stops scanning a current hour once filenames show
non-expired content, and sends `SegmentIndex.archive_changed/2` only when
archive data was actually removed.

## Diagnostics and Dashboard

The old standalone dashboard URL redirects to `/admin#dashboard`; the admin UI
contains the Dashboard tab. `GET /api/system/status` returns cached system
metrics by default, including CPU/core load, memory, processes, network, disks,
and BEAM diagnostics. It also reports `segmentWatcher` snapshot with
`pendingSegments` and `staleMessageDrops` to track segment debounce queue churn.
Expensive BEAM state-size sampling and full OS process samples are debug-only
query options.

`GET /api/system/ingest_profile` samples running ingest producers by stream.
For `ffmpeg_nif` it joins the native Linux thread id exposed by the NIF with
`/proc/<beam_pid>/task/<tid>/stat`, while CLI `ffmpeg` streams use their OS
process pid. The response includes per-stream CPU deltas, packet rates, and
NIF stage counters for input read, timestamp normalization, and mux/write.

`GET /api/system/beam_profile?light=true` performs a low-impact total-reduction
sample. The detailed profiler can group reductions by process, current
function, camera, RTMP push, and audio mode, but it can wake hibernated
processes and should be used deliberately on production hosts.

Production systemd units must set:

```ini
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
```

Those flags disable BEAM scheduler busy-wait. On hosts with hundreds of streams,
leaving busy-wait enabled can make an otherwise idle `beam.smp` process consume
noticeable CPU.

## Module Map

- `Application`: starts shared stores, registries, supervisors, watcher, pollers,
  schedulers, and HTTP runtime children.
- `Boot`: creates storage directories and starts `SegmentIndex` for every
  configured camera; starts runtime only for desired streams.
- `Camera.Manager`: starts/stops camera runtime supervisors and segment indexes.
- `Camera.FFmpegRunner`: lifecycle owner for the selected ingest producer;
  keeps bounded status/log state and hibernates after idle work.
- `Ingest.ProducerSelector`: chooses default `ffmpeg_nif`, explicit CLI
  `ffmpeg`, and normalizes removed/unknown producer names back to supported
  values.
- `Ingest.FFmpegProducer` and `Camera.FFmpegArgs`: legacy/fallback `ffmpeg`
  producer and CLI builder.
- `Ingest.FFmpegNifProducer` and `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest through Rustler NIF with fallback to
  `FFmpegProducer`; also provides the first-choice MP4 archive export remuxer.
- `DVR.SegmentWatcher`: one root `inotifywait` watcher for `dvrRoot/segments`.
- `DVR.SegmentIndex`: per-camera in-memory archive index with snapshots,
  event-driven append, lazy recent-hour view synchronization, targeted
  reconciliation, and hibernation.
- `DVR.StorageLayout`: parses both archive `.fmp4` and HLS fMP4 `.m4s` layouts.
- `DVR.PlaylistEntries`, `DVR.PlaylistBuilder`, `DVR.MP4SegmentInfo`: transform
  indexed segment entries into HLS playlists, including byte-range playlists
  for self-initializing `.fmp4` segments.
- `DVR.InitMap`: init-map epoch support for `.m4s` archives.
- `Previews.Scheduler` and `Previews.Generator`: bounded preview generation.
- `Retention.Cleaner`: archive and preview cleanup.
- `SystemMetrics` and `BeamProfiler`: dashboard and BEAM CPU diagnostics.
