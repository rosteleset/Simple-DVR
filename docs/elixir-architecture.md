# Elixir Architecture

Russian version: [elixir-architecture.ru.md](./elixir-architecture.ru.md)

This document describes the current Elixir runtime after the ffmpeg_nif,
dashboard, and CPU optimization work. The old Membrane ingest backend is now
experimental reference code under `experimental/membrane_ingest/` and is not
part of the default build or runtime.

## Runtime Overview

Sesame DVR is an Elixir supervision tree around camera ingest, DVR indexing,
HLS playlist synthesis, native WebRTC/WHEP, preview generation, retention
cleanup, and the admin API. The filesystem under `dvrRoot`
remains the source of truth for the default volume, and in MultiVolume mode the
segment files on each storage volume are the source of truth; there is no
database.

`ffmpeg_nif` is the default ingest producer. It uses FFmpeg libraries through a
Rustler NIF to write self-initializing fMP4 segments directly into the archive
volume and to forward native H.264 plus browser-supported HEVC WebRTC/WHEP
without a separate `ffmpeg` OS process. In protected runtime, an unavailable
native `.so` fails startup with `ffmpeg_nif_unavailable`; CLI fallback remains
available only for dev/unprotected scenarios. Manual
`ffmpegInputArgs`/`ffmpegArgs` belong only to the CLI producer and do not affect
`ffmpeg_nif` selection or startup: the NIF opens the source through libavformat,
discovers video/audio codecs internally, and chooses compatible muxing itself.
`ingestProducer: "ffmpeg"`/`"ffmpeg_cli"` force the CLI producer. The module name
`SesameDvr.Camera.FFmpegRunner` is historical: it now owns the lifecycle
of the selected ingest producer, not necessarily an `ffmpeg` OS process.

## Supervision Topology

Top-level runtime children:

```text
SesameDvr.Supervisor
├─ Config.Store
├─ EventLogStore
├─ Camera.RuntimeState
├─ Camera.FFmpegLogStore
├─ Camera.FFprobeStore / FFprobeRetry
├─ Streams.BulkJobStore
├─ Web.HLSSessionStore
├─ Registry (SesameDvr.Registry)
├─ DynamicSupervisor (SegmentIndexDynamicSupervisor)
├─ DynamicSupervisor (CameraDynamicSupervisor)
├─ Task supervisors (bulk, archive, preview, ffprobe)
├─ DVR.SegmentWatcher
├─ Boot
├─ Camera.RuntimeReconciler
├─ Retention.Scheduler
├─ Previews.Scheduler
└─ Bandit -> Web.Router
```

Per configured camera, `Boot` ensures:

- a camera archive directory under the default volume
  `dvrRoot/segments/<camera>` or the selected storage volume;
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

With the default `dvrRoot=/var/dvr`, the default durable archive and previews are split:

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
`/dvr/<camera>/...` for the default volume and
`/dvr/v/<volume_id>/<camera>/...` for MultiVolume.

The legacy CLI `ffmpeg` producer can still create the old HLS/fMP4 output:

```text
YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s
init.mp4
init-<from>.mp4
init_map.json
index.m3u8
```

Production `ffmpeg_nif` no longer writes through the staging HLS/fMP4 committer
path: it receives a target from `ArchiveTargetBroker` and passes
`archive_fmp4_direct` to the native writer. H.264 and HEVC video packets can
also be forwarded to the native WebRTC/WHEP broadcaster without transcoding.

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
2. `Ingest.FFmpegNifProducer` is the default path for direct fMP4 archive ingest
   and native H.264 plus browser-supported HEVC WebRTC/WHEP without custom
   input args or audio transcoding. `Ingest.FFmpegProducer` is used only when
   the CLI producer is explicitly selected in dev/unprotected runtime.
3. `ArchiveTargetBroker` selects a writable storage volume and gives the
   producer the target path for the next self-initializing `.fmp4` segment.
4. `DVR.SegmentWatcher` routes completed `.fmp4` files and new hour-directory
   events to the right camera.
5. `DVR.SegmentIndex` applies normal monotonic append events through a fast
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
`SESAME_DVR_SEGMENT_INDEX_RECENT_MTIME_GRACE_MS`, which defaults to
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
to MP4 with packet copy and `faststart`. Protected runtime fails closed on
native/license errors; dev/unprotected builds can fall back to the regular CLI
`ffmpeg` path for diagnostics. Export requests pass through the same
`PlaybackAuth` check as archive HLS playlists and forward the original query
string to the internal playlist URL.

## Native WebRTC/WHEP

`Web.WhepController` accepts `POST /:camera/whep/` with an SDP offer
(`application/sdp`), applies the same `PlaybackAuth` used by HLS playlists, and
calls `Native.FFmpegIngest.webrtc_whep_offer/4`. The Rust NIF creates a WebRTC
peer connection through `webrtc-rs`; ICE, DTLS, SRTP, RTP, and RTCP are handled
by the library, while Sesame DVR forwards H.264/HEVC video samples and optional
G.711 audio packets from the existing libavformat ingest loop. HEVC is selected
only when stream metadata reports HEVC/H.265 and the browser offer advertises
`H265/90000` or `HEVC/90000`.

WHEP sessions live in a native registry by `session_id`; the response is
`201 Created` with `Location: /:camera/whep/:session_id`, and cleanup is exposed
as `DELETE /:camera/whep/:session_id`. A bounded per-session queue protects the
ingest hot path: a slow viewer closes its own session instead of blocking
archive writing.

Current experimental limitations:

- H.264/AVC or HEVC/H.265 video copy only;
- optional G.711 audio passthrough for `pcm_alaw`/`pcm_mulaw` as WebRTC
  `PCMA/8000` or `PCMU/8000`;
- no transcoding;
- HEVC playback depends on browser `video/H265`/`video/HEVC` WebRTC support;
- TURN/STUN configuration is not exposed yet.

## Runtime Management

`SesameDvr.Streams` is the domain API behind the admin UI, HTTP
management endpoints, and Mix CLI. Runtime-only `start`/`stop` operations are
stored in `Camera.RuntimeState`; persistent `enable`/`disable` updates
`config.json` through `Config.Store` and `Config.Writer`.

`Camera.RuntimeReconciler` periodically ensures desired streams have a runtime
supervisor and stopped streams do not. It also performs stale-archive restarts
with jitter and cooldown, so restart storms are spread out over time.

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
`Retention.Scheduler` runs on `cleanupIntervalMinutes`; when a pass removes a
large backlog or hits a cleanup budget, it schedules a bounded set of short
catch-up passes so a disk that is near full can converge without waiting another
full interval after each long cleanup.

## Diagnostics and Dashboard

The old standalone dashboard URL redirects to `/admin#dashboard`; the admin UI
contains the Dashboard tab. `GET /api/system/status` returns cached system
metrics by default, including CPU/core load, memory, processes, network, disks,
and BEAM diagnostics. It also reports `segmentWatcher` snapshot with
`pendingSegments` and `staleMessageDrops` to track segment debounce queue churn.
Expensive BEAM state-size sampling and full OS process samples are debug-only
query options.

The Dashboard `Charts` mode reads `GET /api/system/history`. `SystemMetricsHistory`
stores compact samples in the state dir once per minute by default and retains
7 days for the 1 hour, 6 hour, 24 hour, and 7 day ranges. The backend only
filters samples by `unixMs`; it does not apply downsampling, bucket aggregation,
or rolling averages for wider ranges. The frontend `drawTimeChart` renders every
returned sample and uses the nearest raw sample for tooltips. The CPU chart is a
stacked area chart; the other history charts remain line charts. Stored values
have these meanings:

- `CPU` is the interval usage percent between neighboring samples from
  `/proc/stat` busy/total deltas.
- `Ingest CPU` is the summed per-stream CPU from `IngestProfiler`, normalized
  by logical core count; the raw `totalCpuPercent` in the profile keeps the
  "one core = 100%" scale.
- `Sesame DVR` is the sum of measurable in-service CPU layers: `Ingest`,
  `ONVIF`, and `BEAM other`. On split-runtime deployments this includes both
  `sesame-dvr.service` and `sesame-dvr-onvif.service`.
- `ONVIF` is the OS CPU attributed to `sesame-dvr-onvif.service`, found through
  `/proc/<pid>/cgroup`.
- `BEAM other` is Sesame DVR `beam.smp` OS CPU minus measured ingest CPU and
  ONVIF CPU. It includes HTTP/API, `SegmentWatcher`, `SegmentIndex`, retention,
  stores, schedulers, and other Elixir/OTP work. The Dashboard finds split
  runtime BEAM processes through `/proc/<pid>/cgroup`.
- `nginx` is a separate OS CPU layer from nginx processes in `/proc/*/stat`.
- `Host other` is the difference between total host CPU and the measured
  `Sesame DVR`/`nginx` layers.
- `RX/TX` are byte-counter deltas between neighboring samples, converted to
  bits/sec.
- `Disk file flow` is based on monotonic ETS counters incremented only when the
  runtime commits archive segments/previews or deletes data through retention
  and orphan cleanup. It intentionally does not scan archive trees from the
  metrics sampler, so counters reset on service restart.
- `Stream counts` are cheap gauges from config/runtime state plus the last
  archive commit timestamp per stream. They do not call `Streams.list/0` or
  rebuild archive indexes.
- RAM, BEAM runtime/RSS, and disk usage are point-in-time gauges, not averages.
  `Ingest RAM` includes exact RSS/PSS for external CLI `ffmpeg` processes and
  an estimated native `ffmpeg_nif` part inside the main DVR `beam.smp`
  (`dvr beam RSS/PSS - erlang:memory(:total)` while `ffmpeg_nif` streams are
  running). The history chart plots `BEAM runtime` from `:erlang.memory(:total)`
  separately from summed `BEAM RSS / native` for all Sesame DVR `beam.smp`
  processes.

`ffmpeg`/`ffprobe` preview/probe/archive helpers are short-lived jobs in the
normal runtime path, or dev/unprotected fallbacks. Dashboard does not split them
into separate CPU layers. If their cost becomes relevant, accurate accounting
should register PID and role at job start/stop; periodic `/proc` snapshots can
miss short-lived processes.

`BEAM other` is broken down with BEAM reductions, not OS CPU percent.
`BeamProfiler` groups reductions/sec by component: `DVR index/archive`,
`Playback/API`, `WebRTC/session`, `ONVIF`, `Runtime/config`, `Retention`,
`Metrics/logs`, `Preview`, `Export`, `Probe`, and `BEAM runtime`. This explains
which Elixir/OTP paths are active inside `BEAM other`, but reductions must not
be summed with CPU percent.

`GET /api/system/ingest_profile` samples running ingest producers by stream.
For `ffmpeg_nif` it joins the native Linux thread id exposed by the NIF with
`/proc/<beam_pid>/task/<tid>/stat`, while CLI `ffmpeg` streams use their OS
process pid. The response includes per-stream CPU deltas, packet rates, and
NIF stage counters for input read, timestamp normalization, and mux/write.

`GET /api/system/beam_profile?light=true` performs a low-impact total-reduction
sample. The detailed profiler can group reductions by process, current
function, camera, and audio mode, but it can wake hibernated processes and
should be used deliberately on production hosts.

On split-runtime deployments the main DVR service exposes this endpoint on
`:3000`, while the ONVIF runtime exposes the same `/api/system/beam_profile`
on the internal `:3001` port. This allows separate reductions profiles for
`sesame-dvr` and `sesame-dvr-onvif`.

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
  keeps bounded status/log state and hibernates after idle work. Health checks
  publish runtime stats for `ffmpeg_nif`, so runners compact immediately when
  that temporary status heap grows. Runtime libavformat metadata is persisted to
  `FFprobeStore` separately from frequent status reads, only until the cache is
  current for the running source.
- `Ingest.ProducerSelector`: chooses default `ffmpeg_nif`, explicit CLI
  `ffmpeg`, and normalizes removed/unknown producer names back to supported
  values.
- `Ingest.FFmpegProducer` and `Camera.FFmpegArgs`: explicit CLI `ffmpeg`
  producer and manual CLI args builder.
- `Ingest.FFmpegNifProducer` and `Native.FFmpegIngest`: default
  libavformat/libavcodec ingest through Rustler NIF with internal codec
  discovery; also provides the first-choice MP4 archive export remuxer.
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
- `Onvif.EventSubscriber`: one PullPoint collector per configured ONVIF device;
  it schedules the next pull only after the current request completes.
- `Onvif.EventStore`: JSONL motion-event storage under
  `dvrRoot/onvif-events` by default. Appends are cheap; retention pruning is
  throttled per file instead of scanning and rewriting the history on every
  stored event. Event JSONL is centralized state, not an archive volume shard,
  and is excluded from `global_segment_catalog.term`.
- `SystemMetrics` and `BeamProfiler`: dashboard and BEAM CPU diagnostics.
