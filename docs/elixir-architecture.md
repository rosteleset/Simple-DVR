# Elixir Architecture

Russian version: [elixir-architecture.ru.md](./elixir-architecture.ru.md)

This document describes the current Elixir implementation of `SimpleMediaServer`: runtime architecture, process topology, storage model, module responsibilities, and the purpose of each function.

The implementation is intentionally simple:

- `ffmpeg` does ingest, transmuxing to fragmented MP4 HLS, optional RTMP tee output, preview extraction, and MP4 export.
- Elixir does process supervision, configuration loading and runtime updates, DVR indexing, HLS playlist synthesis, HTTP serving, preview lookup, and retention cleanup.
- The filesystem under `dvr_root` is the primary source of truth. There is no database.

## Runtime Overview

At boot the application loads config, creates shared supervisors, starts the HTTP server, and then starts one camera subtree per configured camera. A disabled camera still has indexing/watch processes, but its `ffmpeg` recording process is not launched.

Each camera subtree has two long-lived processes:

- `SimpleMediaServer.Camera.FFmpegRunner`: owns the `ffmpeg` OS process for that camera when `enabled` is true.
- `SimpleMediaServer.DVR.SegmentIndex`: scans DVR files and keeps an in-memory index of segments and contiguous archive ranges.

Supporting background processes:

- `SimpleMediaServer.Previews.Scheduler`: periodically asks for latest preview generation for enabled cameras.
- `SimpleMediaServer.Retention.Scheduler`: periodically deletes expired DVR data.
- `Bandit` + `Plug.Router`: serves live playlists, archive playlists, previews, status, static DVR files, and the admin panel.
- `SimpleMediaServer.Streams`: runtime stream management facade used by both HTTP API and CLI.

## Supervision Tree

Top-level supervision tree:

```text
SimpleMediaServer.Supervisor
├─ SimpleMediaServer.Config.Store
├─ Registry (SimpleMediaServer.Registry)
├─ DynamicSupervisor (SimpleMediaServer.CameraDynamicSupervisor)
├─ Task.Supervisor (SimpleMediaServer.ArchiveTaskSupervisor)
├─ Task.Supervisor (SimpleMediaServer.PreviewTaskSupervisor)
├─ SimpleMediaServer.Boot
├─ SimpleMediaServer.Retention.Scheduler
├─ SimpleMediaServer.Previews.Scheduler
└─ Bandit -> SimpleMediaServer.Web.Router
```

Per-camera subtree started dynamically by `SimpleMediaServer.Boot`:

```text
SimpleMediaServer.Camera.Supervisor(<camera>)
├─ SimpleMediaServer.DVR.SegmentIndex
├─ SimpleMediaServer.DVR.SegmentWatcher
├─ SimpleMediaServer.Camera.FFmpegRunner
└─ SimpleMediaServer.SRS.StreamMonitor (optional)
```

Important consequences:

- A crash in one camera process does not affect other cameras.
- `FFmpegRunner` and `SegmentIndex` restart independently because the camera supervisor uses `:one_for_one`.
- `SegmentIndex` is intentionally separate from `ffmpeg`: archive browsing can continue even if ingest temporarily restarts.

## Filesystem Contract

For each camera, files live under:

```text
<dvr_root>/<camera>/
```

Important files:

- `index.m3u8`: event playlist written by `ffmpeg`.
- `init.mp4`: current init segment path, implemented as a symlink to the current epoch file.
- `init-<from>.mp4`: versioned init segment for one DVR epoch.
- `init_map.json`: mapping from Unix-time ranges to versioned `init-*.mp4`.
- `YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s`: DVR media segments.
- `YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4`: minute-level preview MP4.

The `init_map.json` file is critical for old archive playback after restarts. When `ffmpeg` restarts and creates a new init segment, Elixir starts a new epoch and keeps the previous init file mapped to older segment time ranges.

## Data Flow

### 1. Boot and camera startup

1. `SimpleMediaServer.Application` starts shared infrastructure.
2. `SimpleMediaServer.Boot` reads `Config.Store`, creates camera directories, and starts one dynamic camera supervisor per camera.
3. `SimpleMediaServer.Camera.FFmpegRunner` starts `ffmpeg` only when the camera has `enabled: true`.
4. Before `ffmpeg` is launched, `SimpleMediaServer.DVR.InitMap.start_epoch/3` allocates a new epoch-specific init file and updates `init_map.json`.

### 2. Recording path

1. `ffmpeg` reads the camera source.
2. `ffmpeg` writes fMP4 HLS segments into the DVR tree and updates `index.m3u8`.
3. `SegmentIndex` periodically scans segment files and keeps:
   - ordered segment entries
   - last entry
   - contiguous recording ranges
4. Live and archive playlists are not served directly from `ffmpeg`'s playlist. Elixir synthesizes playlists from the indexed segment list and the init-map.

### 3. Live HLS request

1. Client requests `/:camera/live.m3u8` or one of its aliases.
2. `LiveController.show/2` takes the tail of indexed entries according to `live_window`.
3. For each segment it asks `InitMap.init_uri_for_segment/3` which init file should be used.
4. `PlaylistBuilder.build_entries/4` emits HLS with `#EXT-X-MAP` and `#EXT-X-DISCONTINUITY` when the init file changes across epochs.

### 4. Archive HLS request

1. Client requests `/:camera/dvr.m3u8?start=...&end=...` or `/:camera/index-<from>-<duration>.fmp4.m3u8`.
2. `ArchiveController` filters indexed entries by Unix time.
3. For each selected segment it resolves the matching init file from `init_map.json`.
4. `PlaylistBuilder` emits a VOD playlist with one or more `#EXT-X-MAP` sections.

### 5. Preview request

1. `Previews.Scheduler` periodically asks `Previews.Generator` to make a preview from the latest segment.
2. `Generator` concatenates `init` + segment through `ffmpeg` and writes a tiny MP4.
3. `PreviewController` serves the exact preview if it exists or the nearest preview within a fallback window.

### 6. Retention cleanup

1. `Retention.Scheduler` periodically reloads config from disk.
2. `Retention.Cleaner` removes whole expired day/hour directories based on local time boundaries and `retention_days`.

### 7. Runtime stream management

1. API clients or the Mix CLI call `SimpleMediaServer.Streams`.
2. `Streams` validates the camera payload through `Config.Loader.build_camera/1`.
3. `Config.Store` updates the in-memory config and persists a normalized `config.json` through `Config.Writer`.
4. `Camera.Manager` starts, stops, or restarts the camera subtree under `CameraDynamicSupervisor`.
5. `add`, `modify`, `start`, and `stop` keep the stream in config. `delete` removes the stream from config and stops its runtime subtree, but does not delete DVR files.

## Architectural Notes

- The DVR index is memory-backed and rebuilt from the filesystem. Nothing in the index is authoritative beyond what is present on disk.
- `Config.Store` starts with the config loaded from disk, then becomes the authoritative in-memory runtime config. The management API mutates it and writes the normalized `config.json`; `Retention.Scheduler` can still reload the file on cleanup ticks.
- Live/archive HLS generation is decoupled from `ffmpeg`'s own playlist format. That lets Elixir add correct `init` switching logic across restarts.
- Preview generation depends on the correct init file for the segment's epoch, so preview correctness and archive correctness rely on the same `InitMap` contract.

## Module Reference

### `SimpleMediaServer.MixProject`

Purpose: Mix project definition, application entrypoint, and dependency declaration.

Functions:

- `project/0`: returns Mix project metadata such as app name, version, Elixir requirement, and dependency list.
- `application/0`: declares OTP application startup and points OTP to `SimpleMediaServer.Application`.
- `deps/0` (private): returns external runtime dependencies: `bandit`, `file_system`, `plug`, and `jason`.

### `Mix.Tasks.SimpleMediaServer.Streams`

Purpose: source-tree CLI for runtime stream management. It does not start the DVR application; it calls the running HTTP API.

Functions:

- `run/1`: parses commands such as `list`, `add`, `modify`, `start`, `stop`, and `delete`, then sends the matching API request.
- `add_body/1` and `patch_body/1` (private): build JSON request bodies from CLI flags, `--file`, or `--data`.
- `request/5` (private): sends HTTP requests through Erlang `:httpc`, decodes JSON responses, and raises on non-2xx responses.
- `base_url/1` (private): resolves `--base-url`, `SIMPLE_MEDIA_SERVER_API_URL`, `PORT`, or the default `http://127.0.0.1:3000`.
- `maybe_add_token_header/2` (private): adds `Authorization: Bearer <token>` when `--token` or `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` is provided.

### `SimpleMediaServer`

Purpose: small central helper module for environment-driven runtime settings.

Functions:

- `app_port/0`: returns the HTTP port. Priority order is `PORT` env var, then application config, then the default `3000`.
- `archive_base_url/0`: returns loopback base URL used by archive export `ffmpeg` jobs.
- `config_path/0`: returns the config file path. `SIMPLE_MEDIA_SERVER_CONFIG_PATH` overrides application config and defaults to `config.json` in the current working directory.
- `segment_index_refresh_ms/0`: returns incremental index refresh interval, with env override support.
- `segment_index_full_refresh_ms/0`: returns full rescan interval, with env override support; default is one hour because normal updates are event-driven.
- `profiling_enabled?/0`: enables span-level profiling logs through `SIMPLE_MEDIA_SERVER_PROFILING_ENABLED` or application config.
- `profiling_log_threshold_ms/0`: suppresses short profiling spans below `SIMPLE_MEDIA_SERVER_PROFILING_LOG_THRESHOLD_MS`.
- `segment_index_event_driven?/0`: controls whether `SegmentIndex` expects filesystem events instead of frequent recent-hour polling.
- `segment_watcher_debounce_ms/0`: controls how long `SegmentWatcher` waits before handing a newly changed `.m4s` file to the index.
- `segment_index_reconcile_pause_ms/0`: controls the pause between low-priority hour-directory reconciliation jobs.
- `segment_index_snapshot_flush_segments/0`: controls how many newly indexed segment events can accumulate before the persisted index snapshot is flushed.
- `management_allow_remote?/0`: controls whether management API requests from non-loopback clients are accepted; defaults to false.
- `management_token/0`: returns the optional management API token from `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` or app config.
- `env_int/1` (private): parses an integer environment variable and returns `nil` on absence or invalid input.
- `env_bool/1` (private): parses common boolean environment variable values such as `true`, `false`, `1`, and `0`.
- `env_path/1` (private): returns a non-empty string environment variable or `nil`.

### `SimpleMediaServer.Profiling`

Purpose: lightweight runtime instrumentation helper for hot paths.

Functions:

- `enabled?/0`: returns whether profiling logs are currently enabled.
- `span/2`: measures a code block without extra metadata.
- `span/3`: measures a code block, logs wall time and BEAM reductions, and appends supplied metadata to the log line.

Notes:

- Profiling is off by default.
- When enabled, log lines look like `profile span=... elapsed_ms=... reductions=...`.
- `reductions` are useful to separate BEAM CPU work from wall time spent in filesystem or external waits.

### `SimpleMediaServer.Application`

Purpose: starts the top-level supervision tree.

Functions:

- `start/2`: starts shared OTP children, optionally runtime workers, and the top-level supervisor.
- `runtime_children/0` (private): conditionally adds runtime processes when `:start_runtime` is enabled; this is useful for tests that only need some services.

### `SimpleMediaServer.Boot`

Purpose: boot-time worker that creates DVR directories and starts one camera subtree per configured camera.

Functions:

- `start_link/1`: starts the boot GenServer.
- `init/1`: schedules asynchronous boot work by sending itself `:boot`.
- `handle_info/2` for `:boot`: creates the DVR root directory, creates per-camera directories, starts each camera supervisor through `Camera.Manager`, and logs completion.

### `SimpleMediaServer.Names`

Purpose: centralizes registry-based names for per-camera processes.

Functions:

- `camera_supervisor/1`: returns a `Registry` via-tuple for one camera supervisor.
- `ffmpeg_runner/1`: returns a `Registry` via-tuple for one camera's `FFmpegRunner`.
- `srs_stream_monitor/1`: returns a `Registry` via-tuple for one camera's SRS stream monitor.
- `segment_index/1`: returns a `Registry` via-tuple for one camera's `SegmentIndex`.

### `SimpleMediaServer.Config`

Purpose: defines the runtime config struct and helper accessors.

Important structs:

- `SimpleMediaServer.Config`: global runtime settings such as DVR root, segment duration, live window, scheduler intervals, optional SRS watchdog settings, and camera list.
- `SimpleMediaServer.Config.Camera`: per-camera settings such as source URL, `enabled` recording flag, retention policy, audio behavior, extra ffmpeg args, and optional RTMP push target.

Functions:

- `fetch_camera/2`: looks up a camera by name inside a loaded config struct.
- `camera_names/1`: extracts the list of configured camera names.

### `SimpleMediaServer.Config.Loader`

Purpose: reads `config.json`, validates/coerces values, and builds `Config` structs.

Functions:

- `load/1`: reads JSON from disk, decodes it, validates it, and returns `{:ok, config}` or `{:error, reason}`.
- `load!/1`: same as `load/1`, but raises on error.
- `build_config/1` (private): converts a decoded JSON object into `%Config{}` with defaults.
- `build_cameras/1` (private): validates the `cameras` array, builds each camera, and annotates errors with the failing index.
- `build_camera/1`: converts one raw camera map into `%Config.Camera{}` and enforces required `name` and `source`; used by the runtime management API for add/modify validation.
- `source_value/1` (private): supports both `source` and legacy `rtsp` keys.
- `required_string/2` (private): returns a required string or `nil` after trimming.
- `optional_string/2` (private): returns a non-empty trimmed string or `nil`.
- `string_value/3` (private): returns a string from config or the provided default.
- `string_list_value/2` (private): normalizes an array of string arguments by trimming and removing empty entries.
- `integer_value/3` (private): reads an integer-like setting and truncates floats when necessary.
- `boolean_value/3` (private): reads boolean feature flags such as `srsStreamMonitorEnabled`.
- `float_value/3` (private): reads numeric settings that are semantically floats.
- `number_value/3` (private): reads an integer or float without forcing one representation.
- `optional_number/2` (private): reads optional numeric settings such as `retentionDays`.

### `SimpleMediaServer.Config.Writer`

Purpose: serializes the runtime config back to normalized JSON after stream management changes.

Functions:

- `write/2`: writes a `%Config{}` to the configured path using a same-directory temporary file and rename.
- `to_map/1`: converts a `%Config{}` into the JSON map shape used by `config.json`.
- `camera_to_map/1`: converts one `%Config.Camera{}` into camera JSON fields, including `enabled`.
- `put_optional/3` (private): omits optional nil fields such as `retentionDays` and `rtmpPushUrl`.

### `SimpleMediaServer.Config.Store`

Purpose: keeps the runtime config in memory behind a GenServer API and persists stream mutations.

Functions:

- `start_link/1`: starts the config store.
- `get/0`: returns the full config snapshot.
- `cameras/0`: returns the configured camera list.
- `fetch_camera/1`: looks up one camera by name using the stored config snapshot.
- `add_camera/1`: appends a new camera, rejects duplicate names, persists config, and updates state.
- `update_camera/1`: replaces an existing camera by name, persists config, and updates state.
- `delete_camera/1`: removes a camera by name, persists config, and updates state.
- `set_camera_enabled/2`: toggles the per-camera `enabled` flag, persists config, and updates state.
- `init/1`: loads config from disk at process startup using `Loader.load!/1`.
- `handle_call/3` for `:get`: replies with the full config.
- `handle_call/3` for `:cameras`: replies with `config.cameras`.
- `handle_call/3` for `{:fetch_camera, name}`: replies with `Config.fetch_camera/2`.
- `handle_call/3` for stream mutation messages: validates existence or duplicates, writes the next config through `Config.Writer`, and only swaps state after a successful write.
- `persist_and_reply/3` (private): shared write-and-state-swap helper.

### `SimpleMediaServer.Streams`

Purpose: orchestrates runtime stream management across config storage and camera supervision. This is the shared domain API behind `Web.StreamController` and the Mix CLI.

Functions:

- `list/0`: returns status maps for all configured streams.
- `fetch/1`: returns one stream status map or `:not_found`.
- `ffprobe/1`: returns the stream's last saved `ffprobe` information or `nil` if probing has not run yet.
- `add/1`: validates a full camera payload, stores it, and starts its camera subtree.
- `modify/2`: merges a partial patch with the existing camera, rejects renames, stores it, and restarts the camera subtree.
- `delete/1`: removes a stream from config and stops its camera subtree.
- `start/1`: sets `enabled: true` and restarts the camera subtree.
- `stop/1`: sets `enabled: false` and restarts the camera subtree without launching `ffmpeg`.
- `stream_status/1`: combines static camera config with runtime supervisor/ffmpeg status, SRS status, and the compact `ffprobeSummary`.

### `SimpleMediaServer.Camera.Manager`

Purpose: helper for starting, stopping, restarting, and inspecting dynamic camera subtrees.

Functions:

- `ensure_started/1`: starts `Camera.Supervisor` under the shared `DynamicSupervisor` and treats already-started/already-present as success.
- `restart/1`: stops the current camera subtree if present, then starts it with the supplied camera config.
- `stop/1`: terminates one camera subtree under `CameraDynamicSupervisor`.
- `supervisor_running?/1`: checks registry state for one camera supervisor.
- `runtime_status/1`: returns supervisor and ffmpeg process status for API responses.
- `ensure_camera_dir/1` (private): creates `<dvr_root>/<camera>` before a subtree starts.

### `SimpleMediaServer.Camera.Supervisor`

Purpose: per-camera supervisor that owns ingest and indexing.

Functions:

- `start_link/1`: starts the per-camera supervisor under a registry-based name.
- `init/1`: declares children for that camera: `SegmentIndex`, `SegmentWatcher`, `FFmpegRunner`, and optional `SRS.StreamMonitor`, in that order so the index and watcher are ready before recording starts and the watchdog starts after ingest.

### `SimpleMediaServer.Camera.FFmpegArgs`

Purpose: translates config into the concrete `ffmpeg` CLI used for ingest.

Functions:

- `build/3`: builds the full ffmpeg argument list for one camera and one init filename.
- `maybe_add_rtsp_transport/2` (private): prepends `-rtsp_transport tcp` for RTSP/RTSPS sources.
- `add_audio_args/2` (private, custom audio clause): injects explicit `audioArgs` when configured.
- `add_audio_args/2` (private, disabled audio clause): injects `-an` when audio is disabled.
- `add_audio_args/2` (private, default clause): copies audio with `-c:a copy` when nothing special is configured.
- `add_output_args/6` (private): appends either plain HLS output arguments or a tee output that writes HLS and RTMP simultaneously.
- `rtsp_source?/1` (private): detects RTSP-like URLs.
- `number_to_string/1` (private, integer clause): stringifies integer durations.
- `number_to_string/1` (private, float clause): stringifies float durations without scientific notation.

Operational note:

- The current implementation always uses fragmented MP4 HLS and injects `-hls_fmp4_init_filename <epoch-init-file>`.
- If `rtmp_push_url` is present, output switches to `tee` so the same ffmpeg process writes DVR HLS and pushes RTMP.

### `SimpleMediaServer.Camera.FFmpegRunner`

Purpose: long-lived GenServer that owns one `ffmpeg` OS process, restarts it on failure, and performs clean shutdown.

State fields:

- `camera`: camera config.
- `config`: current config snapshot from `Store`.
- `recording_enabled`: effective runtime flag from the current stored camera config.
- `port`: Elixir `Port` for the ffmpeg process.
- `os_pid`: OS pid for direct signal delivery.
- `restart_timer`: pending restart timer reference.
- `last_args`: last command-line args used to start ffmpeg.

Functions:

- `start_link/1`: starts the runner under its registry name.
- `status/1`: returns whether the runner is enabled, currently running, waiting for restart, and which OS pid/args it last used.
- `restart/2`: finds a runner by camera name and asks it to restart its ffmpeg process.
- `init/1`: enables `trap_exit`, schedules `:start_ffmpeg` only for enabled cameras, and initializes state.
- `handle_call/3` for `:status`: returns the runner status map used by `Camera.Manager`.
- `handle_info/2` for `:start_ffmpeg`: refreshes config, no-ops when recording is disabled, verifies `ffmpeg` is installed, starts a new init epoch through `InitMap.start_epoch/3`, builds args, opens the port, stores port/pid metadata, and starts `ffprobe` asynchronously, storing its result through `FFprobeStore`. `ffprobe` failures do not block `ffmpeg` startup; ffmpeg preparation failures schedule a restart.
- `handle_info/2` for `{port, {:data, _data}}`: discards ffmpeg stdout/stderr data while keeping the port alive.
- `handle_info/2` for `{port, {:exit_status, status}}`: logs exit, clears port state, and schedules restart.
- `handle_info/2` for `{:EXIT, port, reason}`: handles linked port exit notification, clears port state, and also schedules restart.
- `handle_info/2` for stale port exit messages: ignores late exit notifications from an already replaced port.
- `handle_cast/2` for `{:restart, reason}`: stops the current ffmpeg process and immediately starts a fresh one when recording is enabled; disabled streams ignore restart requests.
- `terminate/2`: stops ffmpeg when the GenServer is shutting down.
- `schedule_restart/1` (private): cancels any existing restart timer and schedules another `:start_ffmpeg`.
- `restart_after_exit/2` (private): shared ffmpeg-exit handling path for both `exit_status` and linked `EXIT`.
- `stop_ffmpeg/1` (private, nil-port clause): no-op when nothing is running.
- `stop_ffmpeg/1` (private, active-port clause): sends `SIGTERM`, waits, escalates to `SIGKILL` if needed, and closes the port.
- `wait_for_exit/2` (private, timeout exhausted clause): stops polling when timeout reaches zero.
- `wait_for_exit/2` (private, polling clause): sleeps and polls until the port disappears or timeout expires.
- `close_port/1` (private): safely closes the port if it still exists.
- `port_alive?/1` (private): checks whether the `Port` is still valid, guarding against `:badarg`.
- `refresh_runtime_state/1` (private): reloads the latest camera config from `Config.Store` before starts/restarts.

### `SimpleMediaServer.SRS.Client`

Purpose: tiny SRS HTTP API client used by the stream watchdog.

Functions:

- `stream_present?/3`: fetches `/api/v1/streams/` from `srsApiUrl`, decodes the JSON response, validates the SRS response code, and checks whether the target stream name exists.
- `stream_present_in_response?/2`: pure helper that checks a decoded SRS streams response.
- `stream_name_from_rtmp_url/1`: derives the stream name from a standard `rtmp://host/app/stream` URL.

### `SimpleMediaServer.SRS.StreamMonitor`

Purpose: optional per-camera watchdog for SRS/WebRTC deployments where `ffmpeg` writes HLS and RTMP through one `tee` output.

Behavior:

- starts only when `srsStreamMonitorEnabled` is true and the camera has `rtmpPushUrl`
- waits `srsStreamMonitorInitialDelayMs` before the first check, then polls SRS every `srsStreamMonitorIntervalMs`
- treats SRS API failures as infrastructure problems and does not restart ffmpeg on those checks
- after `srsStreamMonitorMissingThreshold` consecutive checks without the stream, calls `FFmpegRunner.restart/2`
- after requesting a restart, waits `srsStreamMonitorRestartGraceMs` before checking again

This specifically covers the failure mode where SRS restarts, the RTMP slave inside ffmpeg `tee` dies, HLS recording continues, but SRS no longer has a publisher.

### `SimpleMediaServer.DVR.RangeBuilder`

Purpose: converts an ordered list of segment entries into contiguous recording ranges.

Functions:

- `from_entries/2` for `[]`: returns `nil` when there are no segments.
- `from_entries/2` for entries: groups adjacent segments into ranges and starts a new range when the gap is greater than `segment_duration * 1.5`.

### `SimpleMediaServer.DVR.SegmentIndex`

Purpose: per-camera GenServer that indexes DVR segments from the filesystem and exposes fast in-memory query APIs for hot HTTP paths.

What it stores:

- full ordered segment list
- tuple copy of the ordered segment list for efficient slicing and binary search
- total segment count
- latest segment entry
- contiguous recording ranges
- split of historical data vs recent hour buckets
- hour-directory metadata used to detect which archive hours changed since the last persisted snapshot

How it is updated:

- startup first tries to load `<dvr_root>/<camera>/.segment_index.term`, so a restart can serve the previous in-memory index without scanning every segment file
- reconciliation refreshes list day/hour directories, compare stored hour metadata, and scan only changed or missing hour directories
- reconciliation scans run one hour directory at a time in low-priority tasks, with a configurable pause between jobs
- normal operation is event-driven: `SegmentWatcher` tells the index about one newly written `.m4s` file at a time
- if the watcher backend is unavailable, the index falls back to the older recent-hour polling path

Functions:

- `start_link/1`: starts the per-camera index server.
- `live_entries/2`: returns `%{entries, total_count}` for the requested live window without exposing the full segment list.
- `entries_in_range/3`: returns only the indexed entries whose segment Unix timestamps fall inside the inclusive `[from, to]` archive range.
- `latest_entry/1`: returns the latest indexed segment entry or `nil`.
- `ranges/1`: returns the current contiguous recording ranges without copying the full segment list.
- `segment_created/2`: event API used by `SegmentWatcher` to add one new segment path without rescanning hour directories.
- `watcher_available/1`: disables polling fallback when a filesystem watcher is active.
- `watcher_unavailable/2`: enables polling fallback when the watcher cannot start or stops.
- `init/1`: builds initial state, computes camera path and refresh settings, and schedules the first refresh.
- `handle_call/3` for `{:live_entries, window}`: slices the latest `window` entries from the tuple-backed in-memory index and returns them together with `total_count`.
- `handle_call/3` for `{:entries_in_range, from, to}`: uses binary-search bounds over the tuple-backed index and returns only the matching range.
- `handle_call/3` for `:latest_entry`: returns `state.latest_entry`.
- `handle_call/3` for `:ranges`: returns `state.ranges`.
- `handle_info/2` for `:refresh` when `refresh_in_progress` is true: drops duplicate refresh triggers while a background task is already working.
- `handle_info/2` for `:refresh`: spawns a background task that performs either full or incremental refresh and sends back `{:refresh_complete, refresh}`.
- `handle_cast/2` for `{:segment_created, path}`: validates and indexes one new segment, or queues it while a refresh is running.
- `handle_cast/2` for watcher availability messages: switches between event-driven mode and polling fallback.
- `handle_info/2` for `{:refresh_complete, refresh}`: applies refreshed data to state, applies queued segment events, schedules the next refresh, and clears `refresh_in_progress`.
- `handle_info/2` for `:reconcile_tick`: runs the next low-priority hour reconciliation job or finishes reconciliation and persists the snapshot.
- `handle_info/2` for `{:reconcile_work_complete, work, result}`: applies one reconciled hour, applies queued segment events, and schedules the next reconciliation tick.
- `load_snapshot/1` (private): restores the persisted segment list and hour metadata from `.segment_index.term` when possible.
- `start_reconciliation/1` (private): builds the changed/missing hour queue and starts background reconciliation.
- `reconciliation_queue/1` (private): lists hour directories and compares their metadata against the snapshot state.
- `apply_reconcile_result/3` (private): replaces one hour bucket or removes it if the hour directory disappeared.
- `full_refresh_due?/2` (private, initial clause): forces the first refresh to be full.
- `full_refresh_due?/2` (private, normal clause): checks whether the full-refresh interval elapsed.
- `perform_full_refresh/2` (private): scans the full camera tree, splits recent vs historical hour buckets, builds historical ranges, and packages refresh data.
- `perform_incremental_refresh/2` (private): rescans only current and previous hour directories.
- `apply_full_refresh/2` (private): replaces historical and recent state with freshly scanned data and recomputes combined outputs.
- `apply_incremental_refresh/2` (private): rolls recently dropped hours into historical storage, merges ranges, and applies newly scanned recent hours.
- `apply_segment_path/2` (private): validates one event path and adds the segment if it is new.
- `rotate_recent_hours/1` (private): moves expired recent buckets into historical state when an event arrives after an hour boundary.
- `combine_entries_and_ranges/4` (private): joins historical entries and recent hour entries into one ordered snapshot, materializes both list and tuple representations, and computes derived totals.
- `latest_entry/2` (private, recent clause): prefers the last recent entry when recent data exists.
- `latest_entry/2` (private, historical clause): falls back to the last historical entry.
- `merge_ranges/3` (private, nil-base clause): computes ranges from scratch when no base ranges exist.
- `merge_ranges/3` (private, empty-recent clause): keeps old ranges unchanged when there are no new entries.
- `merge_ranges/3` (private, merge clause): merges historical ranges with recent ranges and joins the boundary if the gap is small enough.
- `scan_all_hour_entries/2` (private): scans the full `<camera>/<day>/<hour>` tree and indexes every valid segment file.
- `scan_recent_hour_entries/3` (private): scans only selected recent hour keys.
- `split_hour_entries/2` (private): partitions hour maps into selected recent buckets and the remaining historical buckets.
- `flatten_hour_entries/1` (private): converts a `%{hour_key => entries}` map into one globally ordered entry list.
- `list_hour_dirs/1` (private): lists only valid day/hour directories and captures directory metadata.
- `persist_snapshot_async/1` (private): writes `.segment_index.term` from a low-priority task.
- `put_hour_entries/2` (private, empty clause): removes an hour key if that directory has no valid segments.
- `put_hour_entries/2` (private, populated clause): stores scanned entries for one hour key.

### `SimpleMediaServer.DVR.SegmentIndexSnapshot`

Purpose: persists and restores one camera's segment index so restart does not require an immediate full file scan.

Functions:

- `load/4`: reads `<camera_path>/.segment_index.term`, validates version/config identity, and returns decoded entries plus hour metadata.
- `save/6`: writes the current entries and hour metadata atomically through a temporary file.
- `path/1`: returns the snapshot path for one camera directory.
- `decode/1` (private): safely decodes the Erlang external term.
- `validate/4` (private): rejects snapshots from a different camera, DVR root, segment duration, or schema.
- `encode_entries/1` (private): stores only stable relative paths and Unix timestamps.
- `decode_entries/2` (private): restores full paths from the current camera path and sorts entries.

### `SimpleMediaServer.DVR.SegmentWatcher`

Purpose: per-camera filesystem event watcher that feeds new segment paths into `SegmentIndex`.

Functions:

- `start_link/1`: starts the watcher for one camera.
- `init/1`: computes the camera DVR path and schedules watcher startup.
- `handle_info/2` for `:start_watcher`: starts `FileSystem` recursively on the camera DVR path, subscribes to events, and notifies `SegmentIndex` that the watcher is available.
- `handle_info/2` for file events: filters `.m4s` changes, ignores delete/move-away events, and debounces duplicate notifications for the same path.
- `handle_info/2` for `{:segment_ready, path}`: calls `SegmentIndex.segment_created/2`.
- `start_file_system/1` (private): starts the `file_system` backend and reports `:ignore`/errors as unavailable.

Important behavior:

- On Linux, `file_system` uses the inotify backend and requires the `inotifywait` executable from `inotify-tools`.
- If the watcher cannot start or stops, `SegmentIndex` enables polling fallback so recording remains visible.
- `scan_hour_dir/3` (private): scans one hour directory, parses `.m4s` names into Unix time, and returns `{hour_key, entries}`.
- `scan_hour_entries/3` (private): scans and sorts valid segment entries inside one hour directory.
- `recent_hour_keys/0` (private): returns the current and previous local hour keys used by incremental scanning.
- `hour_key/1` (private): formats a `NaiveDateTime` as `YYYY-MM-DD/HH`.
- `safe_ls/1` (private): safely lists and sorts directory entries.
- `take_last_entries/3` (private): slices the latest `N` entries from the tuple-backed index.
- `entries_in_range/4` (private): computes the archive slice using lower/upper binary-search bounds.
- `tuple_slice/3` (private): converts a tuple slice back into a list.
- `do_tuple_slice/4` (private): builds one tuple slice iteratively.
- `lower_bound/3` and `do_lower_bound/4` (private): find the first entry whose Unix timestamp is greater than or equal to the target.
- `upper_bound/3` and `do_upper_bound/4` (private): find the first entry whose Unix timestamp is strictly greater than the target.
- `schedule_refresh/1` (private): schedules the next `:refresh` message.

Important behavior:

- Live playlist generation no longer copies the full index into controller processes just to keep the trailing window.
- Archive playlist generation no longer linearly filters the whole segment list on every request; it uses binary-search bounds over the already ordered in-memory tuple.
- `SegmentIndex` intentionally no longer exposes a public API that returns the full segment list; request handlers use targeted APIs to avoid copying long archives between processes.

### `SimpleMediaServer.DVR.Timestamps`

Purpose: central timestamp parsing and local/UTC conversions used by DVR indexing, preview lookup, and archive requests.

Functions:

- `parse_segment_filename/1`: parses `YYYYMMDD_HHMMSS.m4s` filenames and converts local wall-clock time to Unix time.
- `parse_request_time/1`: parses either an ISO8601 offset datetime or a naive local datetime string into Unix time.
- `local_naive_to_unix/1`: interprets a naive datetime as local time and converts it to Unix time using the host timezone rules.
- `preview_local_from_utc_parts/6`: converts UTC date/time parts to local preview directory components and minute key.
- `parse_offset_datetime/1` (private): parses ISO8601 datetimes with explicit timezone offsets.
- `parse_local_naive_datetime/1` (private): parses ISO8601 naive datetimes and treats them as local time.
- `naive_from_compact/2` (private): parses compact `YYYYMMDD` + `HHMMSS` strings into a `NaiveDateTime`.
- `universal_to_unix/1` (private): converts Erlang UTC datetime tuples to Unix seconds.
- `pad/2` (private): zero-pads numeric date/time components.

### `SimpleMediaServer.DVR.PlaylistBuilder`

Purpose: builds live and VOD HLS playlists from pre-resolved segment entries using linear iodata assembly.

Functions:

- `build/5`: convenience wrapper that takes a camera name and relative segment paths and assumes a single default `init.mp4`.
- `build_entries/4`: builds a playlist from entries that already contain both `segment_uri` and `init_uri`.
- `mode_line/2` (private, live clause): emits `#EXT-X-MEDIA-SEQUENCE` for live playlists.
- `mode_line/2` (private, vod/default clause): emits `#EXT-X-PLAYLIST-TYPE:VOD`.
- `endlist_line/1` (private, live clause): omits `#EXT-X-ENDLIST` for live playlists.
- `endlist_line/1` (private, vod/default clause): emits `#EXT-X-ENDLIST`.
- `build_entry_lines/2` (private, empty clause): returns no body lines when there are no entries.
- `build_entry_lines/2` (private, populated clause): builds entry chunks via prepend-and-reverse instead of repeated list concatenation.
- `prepend_init_chunks/3` (private): emits the first `#EXT-X-MAP` or a `#EXT-X-DISCONTINUITY` plus a new `#EXT-X-MAP` when the init file changes.
- `prepend_entry_chunks/3` (private): emits `#EXTINF` and the segment URI for one entry.
- `map_line/1` (private): formats one `#EXT-X-MAP` line.
- `target_duration/1` (private, integer clause): stringifies integer target duration.
- `target_duration/1` (private, float clause): stringifies float target duration.
- `extinf_duration/1` (private): formats segment duration with three decimal places for `#EXTINF`.

Important behavior:

- `build_entries/4` assembles the playlist as iodata and converts it to a binary only once at the end, avoiding quadratic list growth on long archive playlists.
- When adjacent segments use different `init_uri`, `build_entries/4` inserts `#EXT-X-DISCONTINUITY` before the new `#EXT-X-MAP`.
- This is the key mechanism that keeps archive playback working across `ffmpeg` restarts.

### `SimpleMediaServer.DVR.InitMap`

Purpose: manages epoch-based init segments for DVR playback across restarts.

Persistent contract:

- `init.mp4` always points to the current init file.
- `init-<from>.mp4` is immutable and tied to one recording epoch.
- `init_map.json` stores ranges:
  - `from`: inclusive start Unix second
  - `to`: inclusive end Unix second, or omitted for the active epoch
  - `init`: filename of the epoch init file

Functions:

- `resolver/2`: returns a request-scoped resolver that preloads the persisted init ranges for one camera.
- `init_uri_for_segment/2`: resolves the correct HTTP init URI for a segment time using a preloaded resolver.
- `init_uri_for_segment/3`: resolves the correct HTTP init URI for a segment time, falling back to `/dvr/<camera>/init.mp4` if no map is available.
- `init_path_for_segment/2`: resolves the correct filesystem init path for a segment time using a preloaded resolver.
- `init_path_for_segment/3`: resolves the correct filesystem init path for a segment time, with the same fallback behavior.
- `default_init_uri/1`: returns the current-init URI `/dvr/<camera>/init.mp4`.
- `default_init_path/2`: returns the filesystem path to the current `init.mp4`.
- `epoch_filename/1`: formats a Unix start time as `init-<from>.mp4`.
- `load/2`: loads and decorates `init_map.json` with derived URI/path fields.
- `bootstrap_legacy_epoch/2`: migrates a legacy single-init camera directory by copying `init.mp4` to a versioned init file tied to the earliest known segment.
- `start_epoch/3`: creates or advances the active epoch, persists the new map, and repoints `init.mp4` to the new epoch file.
- `init_file_for_segment/2` (private): finds which persisted init file covers a segment Unix timestamp inside an already loaded range list.
- `load_or_default/2` (private): loads persisted ranges or returns `[]` when the map does not exist yet.
- `load_persisted_ranges/2` (private): reads and validates `init_map.json`, but first checks an ETS cache keyed by file path and file version metadata.
- `load_persisted_ranges_from_disk/1` (private): reads and decodes the JSON file when the cache is cold or stale.
- `decode_persisted_range/1` (private, valid-map clause): validates one JSON range record and converts it to the internal map form.
- `decode_persisted_range/1` (private, fallback clause): drops invalid range records.
- `decorate_range/3` (private): adds `init_uri` and `init_path` fields to a persisted range.
- `next_epoch_from/2` (private, empty clause): uses the requested start time when no previous epoch exists.
- `next_epoch_from/2` (private, existing clause): guarantees monotonic epoch starts by bumping the timestamp if needed.
- `roll_ranges_forward/3` (private): closes the previous open range, removes any duplicate start, appends the new active epoch, and sorts descending.
- `write_persisted_ranges/3` (private): atomically writes `init_map.json` through a temporary file.
- `point_current_init/3` (private): repoints `init.mp4` to the current epoch file using a symlink.
- `earliest_segment_unix/1` (private): scans existing segment files and finds the earliest known Unix timestamp.
- `copy_if_missing/2` (private): copies a file only when the target does not already exist.
- `matches_unix?/2` (private, open-range clause): checks membership in an active range with no end.
- `matches_unix?/2` (private, closed-range clause): checks membership in a closed persisted range.
- `decode_to/1` (private, integer clause): accepts an integer `to` value.
- `decode_to/1` (private, fallback clause): normalizes missing or invalid `to` values to `nil`.
- `init_map_path/2` (private): returns the path to `init_map.json`.
- `camera_path/2` (private): returns the base camera directory.
- `init_uri/2` (private): formats `/dvr/<camera>/<init-file>`.
- `init_path/3` (private): returns the absolute filesystem path of a specific init file.
- `persisted_ranges_or_empty/2` (private): resolves persisted ranges and normalizes any error to `[]` for request-scoped resolvers.
- `cache_persisted_ranges/2` (private): refreshes the ETS cache after a successful write.
- `ensure_cache_table/0` (private): lazily creates the ETS cache table with `read_concurrency`.
- `cache_version/1` (private): derives a cache version tuple from file metadata.
- `safe_init_filename?/1` (private): rejects unsafe filenames with path traversal semantics.

Important behavior:

- Request handlers can load one resolver per camera request and reuse it across every segment in the generated playlist.
- `init_map.json` is also cached in ETS across requests, so repeated lookups no longer re-read and re-decode the file for every segment.
- Successful writes refresh the ETS cache immediately, so epoch changes remain visible without waiting for a later cache miss.

### `SimpleMediaServer.Archive.Export`

Purpose: exports an archive interval into a downloadable MP4 using `ffmpeg`.

Functions:

- `create/4`: builds a temporary MP4 by pointing `ffmpeg` at the application's own archive HLS playlist URL, remuxes with `-c copy`, and returns the temp file path.

Operational note:

- Export uses HTTP loopback to the same server instead of reimplementing MP4 assembly in Elixir.

### `SimpleMediaServer.Previews.Generator`

Purpose: generates small MP4 previews from the latest segment of a camera.

Functions:

- `generate/1`: finds the latest indexed segment, derives the preview filename/path, resolves the correct epoch init file, and runs preview generation if the preview does not already exist.
- `format_duration_arg/1` (integer clause): stringifies integer preview durations.
- `format_duration_arg/1` (float clause): stringifies float preview durations while trimming redundant trailing zeroes.
- `preview_ffmpeg_args/4`: builds the ffmpeg CLI used to generate a preview MP4 from `concat:init|segment`.
- `run_preview_ffmpeg/4` (private): executes `ffmpeg`, logs failures, and returns `:ok` or `:error`.

Important behavior:

- Preview generation is intentionally idempotent per minute because it skips work when the preview file already exists.
- It also skips work when the expected init file is missing, preventing corrupt previews after restarts.

### `SimpleMediaServer.Previews.Scheduler`

Purpose: periodic trigger for preview generation tasks.

Functions:

- `start_link/1`: starts the scheduler GenServer.
- `init/1`: reads config and schedules the first preview tick.
- `handle_info/2` for `:tick`: starts one background preview task per enabled camera and schedules the next tick.
- `schedule_tick/1` (private): schedules the next tick in milliseconds.

### `SimpleMediaServer.Retention.Cleaner`

Purpose: deletes old DVR directories according to per-camera retention settings.

Functions:

- `cleanup/2`: iterates cameras and applies retention cleanup for each valid `%Camera{}`.
- `cleanup_camera/3` (private, guard clause): no-op when `retention_days` is missing, non-numeric, or negative.
- `cleanup_camera/3` (private, normal clause): computes retention window in milliseconds and scans the camera directory.
- `cleanup_day/4` (private): removes an entire day directory if its end is older than retention; otherwise scans its hour subdirectories.
- `cleanup_hour/5` (private): removes an hour directory when its end time is older than retention.
- `day_end_ms/1` (private): converts `YYYY-MM-DD` into the local end-of-day timestamp in milliseconds.
- `hour_end_ms/2` (private): converts `YYYY-MM-DD` + `HH` into the local end-of-hour timestamp in milliseconds.
- `safe_ls/1` (private): safely lists directory entries or returns `[]` on error.

### `SimpleMediaServer.Retention.Scheduler`

Purpose: periodic trigger for retention cleanup.

Functions:

- `start_link/1`: starts the scheduler GenServer.
- `init/1`: schedules the first cleanup tick using the stored config.
- `handle_info/2` for `:tick`: reloads config from disk if possible, runs cleanup, then schedules the next tick.
- `schedule_tick/1` (private): schedules the next tick in minutes.

Operational note:

- This module is the only place that explicitly reloads the config file during runtime.

### `SimpleMediaServer.Web.Router`

Purpose: the HTTP surface of the application, implemented with `Plug.Router`.

Management security:

- `/api/streams*` is guarded by `SimpleMediaServer.Web.ManagementAuth` before routing.
- By default only direct loopback requests are accepted.
- If the request passed through a proxy, `X-Forwarded-For` and `X-Real-IP` must also identify loopback clients unless remote management is explicitly enabled.
- Setting `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` requires a matching bearer/header token for all management requests.
- Remote management requires both `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true` and a valid token.
- The static `/admin` UI is intentionally separate from management authorization; its API calls are still guarded by `/api/streams*` auth.

Routes:

- `GET /admin`: serves the built-in web administration and monitoring panel.
- `GET /admin/:asset`: serves the panel JavaScript and CSS assets.
- `GET /api/streams`: list stream config and runtime state.
- `GET /api/streams/:name`: show one stream.
- `GET /api/streams/:name/ffprobe`: return the selected stream's last saved `ffprobe` information.
- `POST /api/streams`: add a stream and start its camera subtree.
- `PUT /api/streams/:name` and `PATCH /api/streams/:name`: modify a stream and restart its camera subtree.
- `POST /api/streams/:name/start`: set `enabled: true` and restart the stream.
- `POST /api/streams/:name/stop`: set `enabled: false` and stop recording.
- `DELETE /api/streams/:name`: remove a stream from config and stop its runtime subtree.
- `GET /dvr/*path_parts`: serves raw files from `dvr_root` with path traversal protection.
- `GET /:camera/dvr.m3u8`: archive playlist by query parameters.
- `GET /:camera/recording_status.json`: contiguous recording ranges.
- `GET /:camera/preview.mp4`: latest preview.
- `GET /:camera/:year/:month/:day/:hour/:minute/:resource`: preview by timestamp.
- `GET /:camera/:resource`: live playlist aliases, archive-by-resource playlist, or archive MP4 export.

Functions:

- `maybe_log_request/2` (private): skips access logging for configured hot media paths and delegates other requests to `Plug.Logger`.
- `hot_media_request?/1` (private): identifies `/dvr/*`, live playlist aliases, and archive playlist resources that should bypass request logging.
- `dvr_cache_control/1` (private): returns `immutable` cache headers for `.m4s` and versioned `init-<ts>.mp4` files, while keeping mutable files like `init.mp4` uncached.
- `inside_root?/2` (private): ensures the requested static DVR path stays inside `dvr_root`.

Important behavior:

- Hot media paths no longer go through `Plug.Logger`, which reduces access-log volume for HLS and DVR traffic.
- The application itself marks immutable segment files and versioned init files as cacheable for one year; if nginx serves `/dvr/` directly, nginx headers still take precedence.

### `SimpleMediaServer.Web.ManagementAuth`

Purpose: Plug that protects runtime stream management routes.

Functions:

- `init/1`: returns plug options.
- `call/2`: applies auth only to `/api/streams*`.
- `remote_allowed?/1` (private): allows requests when remote management is enabled or when the request is local.
- `local_request?/1` (private): requires loopback `remote_ip` and loopback forwarded client headers.
- `forwarded_ips/1` (private): extracts IPs from `X-Forwarded-For` and `X-Real-IP`.
- `token_allowed?/1` (private): allows local tokenless access only when no token is configured; remote access always needs a configured valid token.
- `provided_tokens/1` (private): reads bearer and `X-Management-Token` values.
- `secure_equal?/2` (private): compares token values without leaking prefix timing.

### `SimpleMediaServer.Web.AdminController`

Purpose: serves the static browser administration panel from `priv/admin`.

Functions:

- `index/1`: serves `priv/admin/index.html`.
- `asset/2`: serves allowlisted assets such as `app.js` and `styles.css`.
- `serve_file/3` (private): resolves assets through `Application.app_dir/2`, sets content type and `no-cache`, and sends the file.

The panel uses:

- `/api/streams*` for stream management.
- `/:camera/recording_status.json` for archive ranges.
- `/:camera/live.m3u8` for live HLS.
- `/:camera/whep/` for live WebRTC when the SRS/nginx WHEP proxy is configured. Operators can override the WHEP origin in the browser when the admin panel itself is loaded through port `3000`.
- `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>` and `/:camera/archive-:from-:duration.mp4` for archive playback/export.

### `SimpleMediaServer.Web.StreamController`

Purpose: HTTP JSON controller for runtime stream management.

Functions:

- `index/1`: returns all stream status maps.
- `show/2`: returns one stream status map.
- `ffprobe/2`: returns one stream's last saved `ffprobe` information.
- `create/1`: reads a JSON camera object and calls `Streams.add/1`.
- `update/2`: reads a JSON patch object and calls `Streams.modify/2`.
- `delete/2`: calls `Streams.delete/1`.
- `start/2`: calls `Streams.start/1`.
- `stop/2`: calls `Streams.stop/1`.
- `read_json_object/1` (private): reads and decodes a bounded JSON request body.
- `read_body/2` (private): accumulates the Plug request body up to 1 MB.
- `send_error/2` (private): maps domain errors to JSON HTTP responses.

### `SimpleMediaServer.Web.ControllerHelpers`

Purpose: small shared HTTP helpers.

Functions:

- `fetch_camera/1`: validates that a camera exists and returns `{config, camera}` context for controllers.
- `send_json/3`: JSON-encodes a body, sets content type, and sends the response.

### `SimpleMediaServer.Web.LiveController`

Purpose: serves the synthetic live HLS playlist for one camera.

Functions:

- `show/2`: fetches the camera config, asks `SegmentIndex.live_entries/2` for the live window, resolves per-segment init URIs through one shared `InitMap` resolver, builds the live playlist, and returns it with `no-cache`.

### `SimpleMediaServer.Web.ArchiveController`

Purpose: serves archive playlists and on-demand MP4 exports.

Functions:

- `playlist_from_query/3`: parses `start` and `end` from query params and delegates to archive playlist generation.
- `playlist_from_resource/3`: parses `index-<from>-<duration>.fmp4.m3u8` style resource names and delegates to archive playlist generation.
- `export_mp4/3`: parses `archive-<from>-<duration>.mp4` resource names and delegates to MP4 export.
- `playlist/4` (private): asks `SegmentIndex.entries_in_range/3` for the exact archive interval, resolves init URIs through one shared `InitMap` resolver, builds a VOD playlist, and sends it.
- `do_export_mp4/4` (private): runs `Archive.Export.create/4` in a supervised async task, streams the resulting file to the client, and deletes the temp file shortly afterward.

Implementation detail:

- Archive selection uses inclusive bounds on segment Unix timestamps.
- Archive requests no longer fetch or linearly filter the full in-memory segment snapshot.
- Archive playlists can span multiple init epochs because each selected segment carries its own `init_uri`.

### `SimpleMediaServer.Web.PreviewController`

Purpose: serves preview MP4s, including byte-range responses for media players.

Functions:

- `show/8`: resolves a timestamped preview request, converts request UTC path parts into local preview directory parts, and serves the exact or nearest preview.
- `latest/2`: serves the most recent preview for a camera.
- `latest_preview_path/2` (private): prefers index-based lookup and falls back to filesystem scanning.
- `latest_preview_path_from_index/2` (private): checks the latest indexed segment first and resolves the matching preview path.
- `latest_preview_path_from_filesystem/2` (private): scans day directories in reverse order when index lookup does not find a preview.
- `latest_preview_in_day/1` (private): scans hour directories in reverse order inside one day.
- `latest_preview_in_dir/1` (private): picks the lexicographically latest preview candidate inside one hour directory.
- `preview_parts_from_unix/1` (private): converts a segment Unix timestamp to preview day/hour/minute components.
- `resolve_preview_path/3` (private): tries the exact preview path first, then falls back to the nearest preview in the same directory.
- `fetch_camera_config/1` (private): wraps `ControllerHelpers.fetch_camera/1` for local use.
- `parse_preview_resource/1` (private): parses `<ss>-preview.mp4` and extracts requested seconds.
- `nearest_preview_path/2` (private): picks the closest preview minute within the fallback window.
- `list_preview_candidates/1` (private): lists preview files and extracts their minute keys.
- `descending_ls/1` (private): safely lists directory entries sorted descending.
- `requested_minute/1` (private): extracts the minute part from a preview minute key.
- `serve_preview/2` (private): stats the file, sets headers, and dispatches either full or partial file serving.
- `send_preview_file/3` (private): serves the whole preview or a byte range, or returns `416` for invalid ranges.
- `preview_range/2` (private): reads the request `Range` header and decides whether to serve full or partial content.
- `parse_range_header/2` (private, bytes clause): parses `Range: bytes=...`.
- `parse_range_header/2` (private, fallback clause): rejects unsupported range syntaxes.
- `build_range/3` (private, empty clause): rejects an empty range specification.
- `build_range/3` (private, suffix clause): handles `bytes=-N` suffix requests.
- `build_range/3` (private, open-ended clause): handles `bytes=N-` requests.
- `build_range/3` (private, bounded clause): handles `bytes=N-M` requests.

Important behavior:

- The controller serves `video/mp4` with `accept-ranges: bytes`.
- Preview lookup is resilient: it can answer from the in-memory index or by scanning the filesystem directly.

### `SimpleMediaServer.Web.StatusController`

Purpose: returns recording ranges for one camera in the JSON shape expected by clients.

Functions:

- `show/2`: validates the camera, fetches indexed ranges from `SegmentIndex.ranges/1`, returns `404` when there are no ranges, otherwise returns JSON with `stream` and `ranges`.

## Common Developer Scenarios

### If you need to change ingest behavior

Start here:

- `SimpleMediaServer.Camera.FFmpegArgs`
- `SimpleMediaServer.Camera.FFmpegRunner`
- `SimpleMediaServer.DVR.InitMap`

Reason:

- `FFmpegArgs` defines the exact CLI.
- `FFmpegRunner` defines process lifecycle and restart behavior.
- `InitMap` defines how restarts affect long-term DVR playback.

### If you need to change archive playback behavior

Start here:

- `SimpleMediaServer.DVR.SegmentIndex`
- `SimpleMediaServer.DVR.PlaylistBuilder`
- `SimpleMediaServer.DVR.InitMap`
- `SimpleMediaServer.Web.ArchiveController`

### If you need to change previews

Start here:

- `SimpleMediaServer.Previews.Generator`
- `SimpleMediaServer.Previews.Scheduler`
- `SimpleMediaServer.Web.PreviewController`

### If you need to change retention policy

Start here:

- `SimpleMediaServer.Retention.Cleaner`
- `SimpleMediaServer.Retention.Scheduler`
- `SimpleMediaServer.DVR.Timestamps`

## Known Constraints

- Most config is not hot-reloaded. In practice, camera topology and most runtime parameters still require an application restart.
- Segment timestamps are derived from local wall-clock time encoded in filenames, so host timezone configuration matters.
- Preview generation and archive playback both depend on correct `init_map.json` maintenance.
- The HTTP layer is intentionally thin. Most behavior lives in filesystem conventions and GenServer state rather than a separate domain layer.
