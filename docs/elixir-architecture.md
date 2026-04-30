# Elixir Architecture

Russian version: [elixir-architecture.ru.md](./elixir-architecture.ru.md)

This document describes the current `elexir-membrane` runtime after the
Membrane ingest, EMS-lite storage, dashboard, and CPU optimization work.

## Runtime Overview

SimpleDVR is an Elixir supervision tree around camera ingest, DVR indexing,
HLS playlist synthesis, preview generation, retention cleanup, SRS monitoring,
and the admin API. The filesystem under `dvrRoot` remains the source of truth;
there is no database.

`ffmpeg_nif` is the default ingest producer. It uses FFmpeg libraries through a
Rustler NIF for HLS/fMP4 ingest without a separate `ffmpeg` OS process; when
the `.so` is unavailable or camera options are unsupported, it falls back to
the regular ffmpeg CLI producer. Membrane remains available through
`ingestProducer: "membrane"` for RTSP and direct HTTP(S) MPEG-TS `.ts` sources,
and `ingestProducer: "ffmpeg"`/`"ffmpeg_cli"` force the CLI producer. The module name
`SimpleMediaServer.Camera.FFmpegRunner` is historical: it now owns the lifecycle
of the selected ingest producer, not necessarily an `ffmpeg` OS process.

## Supervision Topology

Top-level runtime children:

```text
SimpleMediaServer.Supervisor
├─ Config.Store
├─ EventLogStore
├─ DVR.EmsLiteMirrorStats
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
      ├─ Ingest.MembraneProducer
      ├─ Ingest.FFmpegProducer
      └─ Ingest.FFmpegNifProducer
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

Current Membrane archive segments use the EMS-lite-compatible layout:

```text
dvrRoot/segments/<camera>/YYYY/MM/DD/HH/<unix_ms>.fmp4
```

Each `.fmp4` file is self-initializing: it contains the MP4 init boxes and the
media fragment in the same immutable file. Public segment URLs still use
`/dvr/<camera>/...`.

Legacy `ffmpeg` HLS/fMP4 output uses:

```text
YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
init.mp4
init-<from>.mp4
init_map.json
index.m3u8
```

At this stage `ffmpeg_nif` writes the same HLS/fMP4 output through libavformat,
but from a native thread inside the BEAM OS process instead of a separate
`ffmpeg` process. For H.264 streams with audio disabled or known AAC audio copy
it can use a native libavformat `tee` output to write HLS/fMP4 and publish a
second FLV/RTMP copy to `rtmpPushUrl`; H.265/HEVC streams must keep RTMP disabled
unless another component transcodes them to H.264. When `emsLiteMirrorEnabled` is enabled for an
`ffmpeg`/`ffmpeg_nif` stream, the producer writes that legacy output under
`dvrRoot/segments/_ingest/<camera>/...`; the root segment watcher mirrors
completed `.m4s` fragments into durable self-initializing `.fmp4` files under
`dvrRoot/segments/<camera>/...`. `_ingest` is transient and is not served by the
`/dvr/` HTTP handler.

Preview files are separate from archive segments:

```text
dvrRoot/previews/<camera>/YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4
```

## Recording Flow

1. `Camera.FFmpegRunner` refreshes config and chooses a producer via
   `Ingest.ProducerSelector`.
2. `Ingest.FFmpegNifProducer` is the default path for simple HLS/fMP4 ingest
   and H.264 RTMP push with audio disabled or known AAC copy, without custom
   input args or audio transcoding; unsupported cases use `Ingest.FFmpegProducer`.
   `Ingest.MembraneProducer` can be selected explicitly for RTSP or HTTP MPEG-TS
   sources. H.264/AAC streams can be published to `rtmpPushUrl`; HEVC streams
   are still archived, but RTMP/SRS publishing is skipped unless the camera or
   an `ffmpeg` override transcodes to H.264.
3. `Ingest.Membrane.EmsLiteStorage` writes each completed segment atomically as
   `[init, media]` iodata to the EMS-lite `.fmp4` path and sends
   `SegmentIndex.segment_created(camera, path)` after `File.rename/2`.
4. `DVR.SegmentWatcher` runs once for the whole `dvrRoot/segments` tree. It
   routes completed legacy `.m4s` files and new hour-directory events to the
   right camera, but ignores durable Membrane `.fmp4` files that were already
   indexed by the storage callback.
5. `DVR.SegmentIndex` applies normal monotonic append events through a fast
   path, updates recent ranges incrementally, and persists compact snapshots.
   Full or targeted reconciliation is still available for runtime start,
   retention/archive events, watcher fallback, and debug recovery.

For Membrane streams, frequent recent reconciliation is disabled because
SimpleDVR is the only writer and it indexes the segment immediately after the
atomic write. For `ffmpeg` and fallback streams, the index still checks
current/previous hour metadata every 10 seconds as a guard against missed
filesystem events.

## Playlist Flow

Live and archive playlists are synthesized by Elixir from `SegmentIndex`, not
served from producer-written playlists.

For self-initializing EMS-lite `.fmp4` segments:

- `DVR.MP4SegmentInfo` parses and caches top-level MP4 box ranges by
  `{path, size, mtime}`;
- `DVR.PlaylistEntries` points `#EXT-X-MAP` at the init byte range inside the
  same segment file;
- `DVR.PlaylistBuilder` emits `#EXT-X-BYTERANGE` for the media range;
- discontinuities are inserted when adjacent indexed entries have real archive
  gaps or a reset MP4 decode timeline.

For legacy `.m4s` segments, playlists still use `DVR.InitMap` to resolve the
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

`GET /api/system/beam_profile?light=true` performs a low-impact total-reduction
sample. The detailed profiler can group reductions by process, current
function, Membrane component, camera, codec, resolution, FPS label, RTMP push,
and audio mode, but it can wake hibernated processes and should be used
deliberately on production hosts.

Production systemd units must set:

```ini
Environment=ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none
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
- `Ingest.ProducerSelector`: chooses default `ffmpeg_nif`, explicit `membrane`
  for RTSP and direct HTTP(S) MPEG-TS `.ts` sources, and falls back to CLI
  `ffmpeg` for unsupported options or explicit `ffmpeg`/`ffmpeg_cli`.
- `Ingest.MembraneProducer`: owns the Membrane pipeline process, reconnect
  backoff, RTMP failure classification, and segment watchdog.
- `Ingest.Membrane.EmsLiteStorage`: writes self-initializing EMS-lite `.fmp4`
  archive segments and reports created paths to the runner.
- `Ingest.FFmpegProducer` and `Camera.FFmpegArgs`: legacy/fallback `ffmpeg`
  producer and CLI builder.
- `Ingest.FFmpegNifProducer` and `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest through Rustler NIF with fallback to
  `FFmpegProducer`; also provides the first-choice MP4 archive export remuxer.
- `DVR.SegmentWatcher`: one root `inotifywait` watcher for `dvrRoot/segments`.
- `DVR.SegmentIndex`: per-camera in-memory archive index with snapshots,
  event-driven append, targeted reconciliation, and hibernation.
- `DVR.StorageLayout`: parses both EMS-lite `.fmp4` and legacy `.m4s` layouts.
- `DVR.PlaylistEntries`, `DVR.PlaylistBuilder`, `DVR.MP4SegmentInfo`: transform
  indexed segment entries into HLS playlists, including byte-range playlists
  for self-initializing `.fmp4` segments.
- `DVR.InitMap`: legacy epoch-init support for `.m4s` archives.
- `Previews.Scheduler` and `Previews.Generator`: bounded preview generation.
- `Retention.Cleaner`: archive, preview, and mirrored-legacy cleanup.
- `SystemMetrics` and `BeamProfiler`: dashboard and BEAM CPU diagnostics.
