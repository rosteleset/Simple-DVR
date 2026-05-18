# TODO: distributed DVR storage, self-initializing fMP4 и MultiVolume

Дата создания: 2026-05-04.
Дата утверждения архитектуры: 2026-05-09.

Цель: перевести хранение DVR данных SesameDVR с одного `dvrRoot/segments` на
распределённую модель, где сегменты и preview-cache могут лежать на нескольких
томах, заданных в настройках, а сервер умеет читать legacy archive, писать новые
самодостаточные `.fmp4` сегменты, восстанавливаться после crash и показывать
корректные gaps при offline volume.

Это не Linux `mdadm`, не аппаратный RAID и не единый filesystem. Это
прикладной storage layer:

- каждый volume остаётся отдельной файловой системой и отдельным mount point;
- приложение само выбирает volume для новых segment files;
- потеря volume делает недоступной только часть архива на этом volume;
- запись продолжается на остальные writable volumes;
- полная отказоустойчивость архива через второй сервер остаётся отдельным
  future-track replication/cross-replication.

Источники для модели:

- Flussonic RAID для DVR:
  https://flussonic.ru/doc/dvr/flussonic-raid/
- Flussonic cross-replication:
  https://flussonic.com/doc/dvr/cross_replication/
- ems_lite как reference prototype для RTSP -> HLS/WebRTC/DVR pipeline:
  https://gitap.ru/mmikel/ems_lite

## Принятые решения

- Source of truth:
  - segment files являются финальным источником истины;
  - `.hour_index*.term` являются переносимой картой содержимого одной hour
    folder; несколько файлов в одной папке читаются как один merged index;
  - per-volume `global_segment_catalog.term` является картой placement'а на
    конкретном volume;
  - in-memory catalog/ranges/live state являются cache и workspace для merge.
- `shard_id` в MVP не используем:
  - placement identity: `{volume_id, hour_path}`;
  - segment identity: `{camera, hour_key, filename, unix_ms, size}`;
  - checksum считаем только при конфликте одинакового имени/времени/размера.
- Writer пишет только self-initializing `.fmp4` сегменты.
- Новая запись выбирает volume per segment по настройкам storage policy.
- Legacy `.m4s + init.mp4 + init_map.json` runtime path удалён после
  подтверждения, что старые архивы и публичные `.m4s` URL больше не нужны.
- Старые данные в таком формате нужно удалить или заранее переконвертировать в
  self-initializing `.fmp4`; сервер их больше не индексирует.
- Новые данные пишутся только в writable volumes из настроек, включая legacy
  volume, если он явно включён как writable.
- Reverse merge MultiVolume -> SingleVolume должен быть возможен простым
  копированием hour folders на один volume с последующим audit/rebuild.
- Preview это cache:
  - preview лежит рядом с исходным segment shard;
  - preview можно потерять и пересоздать из segment;
  - preview не входит в global catalog как durable archive data.
- ONVIF events и прочие небольшие события остаются централизованными, как
  сейчас, чтобы их было проще бэкапить отдельно.
- Ничего, связанное с segment archive и preview cache, не хранится за пределами
  storage volumes.
- `global_segment_catalog.term` и `volume_write_state.term` хранятся на каждом
  volume отдельно и merge'ятся при старте.
- Segment URLs генерируются на лету. URL содержит `volume_id`, чтобы путь легко
  мапился через nginx и прозрачно резолвился после пересканирования volumes.
- Offline semantics:
  - status ranges показывают только online ranges;
  - playback показывает gaps для offline volume;
  - retention на offline volume ставит `retention_pending`;
  - writer исключает offline/read-only/full volumes.
- Retention MVP сразу поддерживает partial cleanup для boundary hour.
- Crash/recovery:
  - segment file главнее index/catalog;
  - startup audit восстанавливает catalogs из volumes;
  - dirty active hours пересканируются.
- Переход делаем сразу на новую storage model: новые `.hour_index*.term`
  восстанавливаются из segment files и существующих hour indexes.

## Текущее состояние

Сейчас archive model однокорневая:

- `Config.dvr_root` -> `Config.segments_root(config)` -> `dvrRoot/segments`;
- ingest пишет в `dvrRoot/segments/<camera>/...`;
- recursive `SegmentWatcher` удалён из runtime; новые сегменты индексируются
  через `ArchiveTargetBroker -> ArchiveIndexQueue -> hour/global catalog`;
- `SegmentIndex` держал полный список known entries камеры в RAM;
- `PlaylistEntries` строит URL как `/dvr/<camera>/<relative>`;
- `Router` отдаёт `/dvr/*path_parts` из одного root;
- `Retention.Cleaner` чистит один root;
- previews лежат в `dvrRoot/previews/<camera>/...`;
- ONVIF events лежат в `dvrRoot/onvif-events` или в
  `SESAME_DVR_ONVIF_EVENTS_DIR`.

Ключевая проблема: модель `camera_path + relative` не описывает multi-volume
placement и заставляет держать в памяти слишком много historical entries.

## Целевая layout-модель

### New self-initializing fMP4 volume layout

```text
<volume.root>/
  .sesame-dvr/
    global_segment_catalog.term
    global_segment_catalog.term.tmp
    volume_write_state.term
    volume_write_state.term.tmp
    recovery/
    migrations/

  segments/
    <camera>/
      2026/
        05/
          09/
            17/
              1778346000000.fmp4
              1778346004000.fmp4
              .hour_index.dvr-a-3f2c1d0a9b8e.term
              .hour_index.dvr-a-3f2c1d0a9b8e.term.tmp
              .previews/
                1778346000000_preview.mp4
                1778346000000_preview.jpg
```

### Удалённый legacy layout

```text
<legacy.root>/
  segments/
    <camera>/
      2026-05-09/
        17/
          20260509_170000.m4s
          20260509_170004.m4s
      init.mp4
      init-<epoch>.mp4
      init_map.json
```

Этот layout больше не является readable runtime contract. Для `.fmp4` отдельный
init-файл не нужен, потому что segment самодостаточный.

## Конфиг

Legacy config без `storage` загружается как default SingleVolume storage:
`default -> dvrRoot`. Это включает новый catalog/hour-index read path без
обязательной правки существующих конфигов. Старый runtime-флаг отката в
legacy `entries_array` path удалён после проверки default-storage rollout на
production data.

Пример MultiVolume:

```json
{
  "dvrRoot": "/var/dvr",
  "storage": {
    "mode": "multi_volume",
    "requireMountpoints": true,
    "volumes": [
      {
        "id": "legacy",
        "root": "/var/dvr",
        "enabled": true,
        "writable": true,
        "weight": 1,
        "minFreeBytes": 107374182400
      },
      {
        "id": "dvr-a",
        "root": "/mnt/dvr-a",
        "enabled": true,
        "writable": true,
        "weight": 1,
        "minFreeBytes": 107374182400
      },
      {
        "id": "dvr-b",
        "root": "/mnt/dvr-b",
        "enabled": true,
        "writable": true,
        "weight": 1,
        "minFreeBytes": 107374182400
      }
    ],
    "writePolicy": {
      "type": "weighted_round_robin",
      "scope": "camera",
      "fallback": "least_used"
    }
  },
  "onvifEventsRoot": "/var/dvr/onvif-events"
}
```

Rules:

- `volume.id` должен быть стабильным и уникальным.
- `volume.root` должен быть exact mount point, если `requireMountpoints=true`.
- `enabled=false`: volume не участвует в чтении и записи.
- `writable=false`: volume читается, но не принимает новые segments.
- `full/read-only/offline` volumes исключаются из writer candidates.
- Legacy root может быть writable, если это явно указано в настройках.
- ONVIF events root остаётся отдельной централизованной настройкой и не
  участвует в segment placement.

## Форматы данных

### `.hour_index*.term`

Пишется atomically рядом с hour folder.

```elixir
%{
  version: 1,
  camera: "cam-1",
  hour_key: "2026/05/09/17",
  layout: :archive_fmp4,
  generation: 42,
  created_at_unix: 1778346000,
  updated_at_unix: 1778346100,
  folder_fingerprint: %{
    mtime: {{2026, 5, 9}, {17, 1, 40}},
    size: 4096,
    file_count: 900
  },
  summary: %{
    count: 900,
    from_unix_ms: 1778346000000,
    to_unix_ms: 1778349596000,
    ranges: [%{from: 1778346000, duration: 3600.0}]
  },
  segments: [
    %{
      filename: "1778346000000.fmp4",
      unix_ms: 1778346000000,
      unix: 1778346000,
      duration: 4.0,
      duration_exact: true,
      size: 123456,
      video_codec: "h264",
      audio_codec: "aac"
    }
  ]
}
```

Rules:

- paths inside `.hour_index*.term` are relative to the hour folder;
- no absolute path;
- no `volume_id`;
- no `shard_id`;
- active writers use volume-scoped filenames
  `.hour_index.<volume-id>-<root-hash>.term`; legacy `.hour_index.term` remains
  readable;
- if several hour indexes exist in one hour folder, reader merges them by
  segment filename and ignores entries whose segment file is missing;
- if index is missing/stale, server rebuilds it from segment files;
- generation increments after local index content changes.

### Per-volume `global_segment_catalog.term`

Each volume stores only placements that physically live on this volume.

```elixir
%{
  version: 1,
  volume_id: "dvr-a",
  updated_at_unix: 1778346100,
  cameras: %{
    "cam-1" => %{
      "2026/05/09/17" => [
        %{
          hour_path: "segments/cam-1/2026/05/09/17",
          index_file: ".hour_index.dvr-a-3f2c1d0a9b8e.term",
          generation: 42,
          status: :online,
          retention_pending: false,
          fingerprint: %{mtime: ..., size: ..., file_count: 900},
          summary: %{count: 900, ranges: [...]}
        }
      ]
    }
  }
}
```

Rules:

- catalog does not store all segment entries;
- catalog stores hour placements and summaries;
- in-memory global view is a merge of all online per-volume catalogs;
- lost catalog is recoverable by scanning volumes and reading `.hour_index*.term`;
- stale catalog records are repaired by startup/background audit.

### `volume_write_state.term`

Per-volume or per-node write state:

```elixir
%{
  version: 1,
  write_policy: %{type: :weighted_round_robin, scope: :camera},
  cursors: %{
    "cam-1" => "dvr-b",
    "cam-2" => "legacy"
  },
  active_writes: %{
    "cam-1" => %{
      volume_id: "dvr-b",
      hour_path: "segments/cam-1/2026/05/09/17",
      updated_at_unix: 1778346100
    }
  }
}
```

If state is lost, writer may restart from least-used or first healthy writable
volume.

## URL-модель

Generated segment URLs include volume id:

```text
/dvr/v/<volume_id>/<camera>/<relative>
```

Examples:

```text
/dvr/v/dvr-a/cam-1/2026/05/09/17/1778346000000.fmp4
```

The server always resolves through `ArchiveStorage`, not by trusting raw path
parts. If folders are moved and catalog/audit sees the new placement, new
playlists will generate new URLs.

Old compatibility URLs without explicit volume id can remain supported for
camera-level routes, but archive segment URLs use `.fmp4`:

```text
/dvr/<camera>/<relative>
```

## Implementation Plan

### Phase 0: storage model and config parser

- [x] Add `storage` block to config schema/loader/writer.
- [x] Add config-time `SesameDvr.Config.Storage.Volume` struct:
  - `id`;
  - `root`;
  - `enabled`;
  - `writable`;
  - `weight`;
  - `min_free_bytes`;
  - `max_usage_percent`;
  - `role`.
- [x] Add runtime volume status model:
  - fields `mounted`, `online`, `read_only`, `full`, `free_bytes`,
    `total_bytes`, `last_error`.
- [x] Add config normalization:
  - missing `storage` -> implicit SingleVolume from `dvrRoot`;
  - legacy root can become an explicit volume;
  - validate duplicate ids;
  - validate absolute roots.
- [x] Add mount safety:
  - parse `/proc/self/mountinfo`;
  - require exact mount point when configured;
  - reject `/`, `/var`, config dir and overlapping roots unless explicit dev
    mode.
- [x] Add storage diagnostics API model used by later UI.

### Phase 1: `ArchiveStorage` path abstraction

- [x] Add `SesameDvr.Storage.ArchiveStorage`.
- [x] Implement default SingleVolume resolver:
  - segment root;
  - camera path;
  - hour path;
  - segment full path;
  - preview full path.
- [x] Legacy init path helpers removed together with `.m4s + init_map`
  support.
- [x] Replace direct `Config.segments_root`/`Config.segment_camera_path` usage
  in read-side modules with `ArchiveStorage` where possible.
- [x] Preserve current `.fmp4` behavior for the default single-volume
  abstraction.
- [x] Add tests for path traversal protection and inside-root checks.

### Phase 2: local `HourIndex`

- [x] Add `SesameDvr.Storage.HourIndex`.
- [x] Implement `.hour_index*.term` encode/decode with version validation.
- [x] Implement hour folder scanner for self-initializing `.fmp4`.
- [x] Legacy init metadata lookup for `.m4s` hour indexes removed.
- [x] Implement local fingerprint:
  - directory `mtime`;
  - directory `size`;
  - file count.
- [x] Add extended sampled file stats for conflict/debug:
  - optional sampled file stats for conflict/debug.
- [x] Implement stale/missing detection:
  - if index missing -> scan and write;
  - if fingerprint stale -> rescan only this hour.
- [x] Add invalid-term quarantine:
  - if invalid term -> quarantine/overwrite after successful scan.
- [x] Remove obsolete per-camera snapshot migration input:
  - `.hour_index*.term` is built from segment files;
  - stale/missing indexes are recovered by filesystem scan.
- [x] Add tests:
  - build hour index from scan;
  - build hour index from filesystem scan;
  - stale index rebuild.
- [x] Add tests:
  - invalid term recovery.

### Phase 3: per-volume `GlobalCatalog`

- [x] Add `SesameDvr.Storage.GlobalCatalog`.
- [x] Store one catalog per volume:
  - `<volume.root>/.sesame-dvr/global_segment_catalog.term`;
  - atomic temp + rename writes.
- [x] Implement startup load:
  - read all online volume catalogs;
  - merge into in-memory catalog;
  - mark missing/offline volume placements unavailable.
- [x] Implement audit/rebuild foundation:
  - scan each online volume for hour folders;
  - ensure `.hour_index*.term`;
  - rebuild missing/stale local indexes;
  - rebuild volume catalog from local hour summaries.
- [x] Start background catalog audit during boot when explicit `storage` is
  configured.
- [x] Implement conflict handling:
  - [x] duplicate identical segments across volumes dedup in read path;
  - [x] same `{camera, hour_key, filename, unix_ms}` with different size -> conflict
    report and warning event;
  - [x] checksum only when needed to resolve equal-size suspicious duplicates.
- [x] Implement catalog cache invalidation by `{volume_id, hour_path,
  generation}`.
- [x] Add tests:
  - merge catalogs from two volumes.
- [x] Add tests:
  - [x] recover lost catalog from hour indexes;
  - [x] detect duplicate/collision.

### Phase 4: SegmentIndex rewrite around catalog/hour indexes

- [x] Add `CatalogReader` foundation:
  - load online per-volume catalogs;
  - compute online ranges from catalog summaries;
  - load needed `.hour_index*.term` files for range queries;
  - attach `volume_id` to returned segment entries.
- [x] Wire explicit-storage `ranges/1`, `entries_in_range/3`, and
  `archive_playlist/3` through `CatalogReader` while leaving legacy mode on the
  existing SegmentIndex path.
- [x] Replace full historical in-memory `entries_array` ownership for explicit
  storage mode:
  - catalog view is loaded from per-volume catalogs;
  - live/range/archive reads use `CatalogReader`;
  - LRU hour index cache is keyed by `{volume_id, hour_path, generation}`;
  - `entries_array` is no longer a full historical owner in explicit storage
    SegmentIndex processes; it is only a bounded hot overlay while deferred
    catalog writes catch up.
- [x] Switch loaded SingleVolume configs through explicit storage by default:
  configs without `storage` now derive a `default` volume rooted at `dvrRoot`,
  so new writes go through the catalog/hour-index contract without changing the
  on-disk path.
- [x] Retire legacy SingleVolume `entries_array` after this default-storage
  rollout has been verified on production data.
- [x] Keep public API compatibility:
  - [x] `live_entries/2`;
  - [x] `live_playlist/2`;
  - [x] `entries_in_range/3`;
  - [x] `archive_playlist/3`;
  - [x] `ranges/1`;
  - [x] `latest_entry/1`.
- [x] Implement `ranges/1` from catalog summaries only.
- [x] Implement `entries_in_range/3`:
  - find intersecting hours;
  - load only needed `.hour_index*.term`;
  - filter by range;
  - merge by `{unix_ms, filename, volume_id}`;
  - dedup identical segments.
- [x] Implement archive playlist from merged entries.
- [x] Implement live restore after restart:
  - find newest online hours from catalog;
  - load needed hour indexes;
  - return live window from catalog while hot cache is empty.
- [x] Remove per-camera snapshot as migration/runtime input.
- [x] Add tests:
  - [x] status ranges without full entries in RAM;
  - [x] archive query across multiple volumes;
  - [x] offline volume produces gaps;
  - [x] duplicate segment dedup;
  - [x] live entries from catalog after restart;
  - [x] legacy archive read.

### Phase 5: HTTP router and nginx-friendly volume URLs

- [x] Add route:
  - `GET /dvr/v/:volume_id/:camera/*relative`.
- [x] Resolve through `ArchiveStorage` and catalog-generated URLs, not raw
  unvalidated path joins.
- [x] Preserve legacy `/dvr/:camera/*relative` read path for old URLs.
- [x] Add CORS/range/cache headers matching current DVR media behavior.
- [x] Add tests:
  - valid volume segment;
  - disabled/offline volume 404 behavior;
  - path traversal rejected;
  - legacy URL still works.

### Phase 6: preview cache beside source shard

- [x] Move preview path resolver behind `ArchiveStorage`.
- [x] New preview path for fMP4 shard:
  - `<hour_path>/.previews/<unix_ms>_preview.mp4`;
  - `<hour_path>/.previews/<unix_ms>_preview.jpg`.
- [x] For legacy mode, keep current preview lookup until migration, then allow
  regeneration beside source shard.
- [x] Latest preview lookup:
  - ask SegmentIndex/latest entry;
  - resolve preview path beside that entry;
  - if missing, fallback to generation workflow.
- [x] Timestamp preview lookup:
  - find nearest segment entry through catalog/hour indexes;
  - resolve preview beside entry;
  - regenerate if missing and source segment is online.
- [x] Retention:
  - deleting a segment/hour deletes adjacent `.previews`;
  - losing previews is acceptable.
- [x] Add tests for preview path generation on fMP4 and legacy entries.

### Phase 7: centralized events remain outside archive volumes

- [x] Keep ONVIF event storage centralized:
  - current `SESAME_DVR_ONVIF_EVENTS_DIR`;
  - current default under configured event root.
- [x] Do not include ONVIF events in volume catalog.
- [x] Ensure backup/runbook documents events as separate backup target.
- [x] Make timeline playback tolerant of archive gaps:
  - events may exist for offline video intervals;
  - player shows video gap and event markers independently.
- [x] Keep event retention independent from segment retention.

### Phase 8: self-initializing fMP4 writer

- [x] Add native writer mode in `ffmpeg_nif` for self-initializing `.fmp4`
  segments:
  - NIF requests the next write target from Elixir before opening each segment;
  - Elixir keeps storage policy, online/offline volume state, fallback and
    catalog/index ownership;
  - NIF writes complete self-initializing `.fmp4` files directly to a temp file
    beside the final segment path;
  - NIF atomically renames the temp file to the final segment filename;
  - volume selection, fallback, index/catalog updates, and cleanup remain in
    the existing Elixir path;
  - direct writer is the production path;
  - the legacy HLS-fragment bridge through `/var/dvr/tmp/ingest` was removed
    from the runtime path after production staging growth exposed its failure
    mode;
  - the BEAM `.fmp4` committer staging fallback was removed too, so direct ingest
    no longer writes runtime artifacts under `/var/dvr/tmp/ingest`.
- [x] Remove the `ffmpeg_nif` HLS-fragment committer bridge from runtime:
  - the bridge used to write NIF fragments into DVR temp staging;
  - the bridge used to combine `init.mp4 + .m4s` into a self-initializing
    archive `.fmp4`;
  - the bridge used to commit through the storage write target contract and
    clean completed producer staging files on producer stop;
  - it was removed because old fragments can roll out of the live playlist before
    BEAM commits them, leaving unbounded orphan staging.
- [x] Target filename:
  - `YYYY/MM/DD/HH/<unix_ms>.fmp4`.
- [x] Each `.fmp4` contains init boxes and media fragment.
- [x] Writer flow:
  - [x] add Elixir write target contract that selects target volume and builds
    final `.fmp4` path;
  - [x] write temp file on same filesystem;
  - [x] atomic rename to final filename;
  - [x] accept exact per-segment metadata into `.hour_index*.term`;
  - emit exact metadata:
    - [x] `unix_ms`;
    - [x] `duration`;
    - [x] `duration_exact`;
    - [x] codecs;
    - [x] size;
    - [x] source timing/debug fields.
- [x] Update persisted hour index after committed `.fmp4`.
- [x] Update per-volume catalog incrementally after committed `.fmp4`.
- [x] Update current hour index through an archive index queue using atomic term
  snapshots, batching multiple committed segments from the same hour to reduce
  hot-path CPU and disk churn.
- [x] Update per-volume catalog from queued hour-index batches through a
  coalesced flush: `.hour_index*.term` is written immediately, while
  `global_segment_catalog.term` is deduplicated per camera/hour and flushed by
  timer, explicit queue flush, or queue shutdown.
- [x] Coalesce retention catalog updates: retention still updates durable
  `.hour_index*.term` for changed hours immediately, but `global_segment_catalog.term`
  receives one batch of deleted/changed hours per volume per cleanup pass instead
  of one write per camera/hour.
- [x] On crash, startup audit rescans dirty active hours.
- [x] Add fallback behavior:
  - [x] if selected volume offline/full/read-only, choose fallback;
  - [x] if no writable volume, log archive writer error and keep segment
    uncommitted for retry.
- [x] Add tests/smoke:
  - [x] self-initializing segment is written as init boxes plus media fragment;
  - [x] self-initializing segment probes as playable without external init;
  - [x] per-segment volume distribution;
  - [x] no writable volume keeps segment pending for retry;
  - [x] completed staging files are removed on producer stop;
  - [x] crash before hour index/catalog flush.

### Phase 9: write policy and volume state

- [x] Add `VolumeManager` GenServer:
  - track online/mounted/full/read-only state;
  - collect free/total bytes;
  - expose candidates for writer;
  - exclude unsafe volumes.
- [x] Add write policy implementation:
  - `single`;
  - `round_robin`;
  - `weighted_round_robin`;
  - `least_used` fallback;
  - scope `global` and `camera`.
- [x] Persist cursors in per-volume `volume_write_state.term`.
- [x] Recover cursors if state missing:
  - use latest online entry per camera;
  - fallback to least-used/first writable.
- [x] Add event log records for volume transitions.
- [x] Add event log records for writer fallback once MultiVolume writer is
  connected.

### Phase 10: retention in MultiVolume

- [x] Implement retention over GlobalCatalog summaries.
- [x] Whole-hour fast path:
  - delete hour folder;
  - rebuild per-volume catalog from remaining hours.
- [x] Partial boundary cleanup:
  - load `.hour_index*.term`;
  - split expired/kept segments;
  - delete expired files;
  - delete adjacent previews;
  - rewrite `.hour_index*.term`;
  - update generation/summary in volume catalog.
- [x] Offline volume behavior:
  - mark placement `retention_pending`;
  - preserve catalog record;
  - run cleanup when volume returns online.
- [x] Writer interaction:
  - [x] never delete active open segment;
  - [x] apply grace period for current/previous hour;
  - [x] first phase does not move the writer; cleanup skips active/current/
    previous hours instead.
- [x] Add tests:
  - [x] whole-hour delete;
  - [x] boundary partial delete;
  - [x] offline retention_pending;
  - [x] active writer path survives retention cleanup;
  - [x] read path during cleanup.

### Phase 11: migration and reverse merge

- [x] SingleVolume -> new storage layer:
  - [x] normalize legacy root as volume;
  - [x] build `.hour_index*.term` from filesystem scan;
  - [x] write per-volume catalog;
  - [x] switch read path to catalog/hour indexes.
- [x] MultiVolume enablement:
  - [x] add additional writable volumes;
  - [x] run audit;
  - [x] enable self-initializing fMP4 writer bridge.
- [x] Reverse merge MultiVolume -> SingleVolume:
  - [x] stop writer or enter maintenance mode;
  - [x] copy segment files from all volumes into one target volume;
  - [x] identical duplicate files: keep one;
  - [x] same filename/time but different content: stop this hour and write conflict
    report;
  - [x] rebuild `.hour_index*.term` on target;
  - [x] rebuild catalog for target;
  - [x] verify status ranges before/after.
- [x] Add migration CLI:
  - [x] `mix sesame_dvr.storage audit`;
  - [x] `mix sesame_dvr.storage rebuild-hour-indexes`;
  - [x] `mix sesame_dvr.storage rebuild-catalog`;
  - [x] `mix sesame_dvr.storage smoke`;
  - [x] dry-run;
  - [x] `mix sesame_dvr.storage reverse-merge-report`;
  - [x] `mix sesame_dvr.storage reverse-merge`.
- [x] Add protected release storage helper:
  - [x] `scripts/sesame-dvr-storage.sh smoke`;
  - [x] bootstrap/installer installs it as `/usr/local/sbin/sesame-dvr-storage`;
  - [x] artifact publisher exposes `sesame-dvr-storage.sh` in the registry;
  - [x] smoke report includes informational `productionReadiness` fields:
    whether 2+ enabled volumes are online/writable, exact mount points, and on
    distinct filesystems. This is diagnostic only and never blocks runtime
    use of same-filesystem or non-mountpoint volumes.

### Phase 12: API/UI

- [x] Add `GET /api/storage/volumes`.
- [x] Add volume status fields:
  - online/offline;
  - mounted/unmounted;
  - writable/read-only/full;
  - free/total bytes;
  - catalog shard count;
  - retention pending count;
  - last error.
- [x] Add volume status fields:
  - active writes.
- [x] Expose the same informational `productionReadiness` diagnostics through
  `GET /api/storage/volumes` for UI warnings without blocking supported
  same-filesystem or non-mountpoint layouts.
- [x] Add actions:
  - [x] enable/disable volume;
  - [x] writable on/off;
  - [x] drain;
  - [x] rebuild catalog;
  - [x] audit volume.
- [x] Add Settings UI block for storage volumes and write policy.
  - [x] Manage `SingleVolume`/`MultiVolume`, write policy, mountpoint
    requirement, add/edit/delete configured volumes from Settings.
  - [x] Add operator docs: `docs/dvr-storage-configuration.ru.md`.
- [x] Add Dashboard storage health summary.
- [x] Add stream detail:
  - [x] current write volume/path;
  - [x] latest indexed volume/relative path;
  - [x] archive gap reasons.
- [x] Add archive timeline gap reason for offline volume.

### Phase 13: testing and rollout

- [x] Unit tests:
  - [x] config loader/writer;
  - [x] mountinfo parser;
  - [x] volume safety;
  - [x] HourIndex scan/encode/decode/rebuild;
  - [x] GlobalCatalog merge/rebuild/conflicts;
  - [x] ArchiveStorage path resolving;
  - [x] write policy;
  - [x] retention partial cleanup.
- [x] Integration tests:
  - [x] legacy SingleVolume -> new storage layer;
  - [x] two temp volumes with archive query spanning both;
  - [x] offline volume produces playback/status gaps;
  - [x] reverse merge into one volume;
  - [x] crash recovery with stale/missing catalogs.
- [x] Add read-only production smoke command:
  - validates volume status;
  - audits catalog/hour index health without writing catalogs/indexes;
  - reports per-camera online ranges, latest segment path, gaps and stale
    catalog/latest-file drift.
  - protected installs can run it without source/Mix as
    `sudo sesame-dvr-storage smoke`.
- [x] Production smoke:
  - [x] `rbt.sesameware.com` devel protected build
    `7dca53775c3f-20260510093211Z` in SingleVolume mode:
    - update via protected updater succeeded;
    - per-instance anchor `anc-2f7bbf44cc5509e26979` loaded and valid;
    - `sesame-dvr-storage smoke` reported `status=ok`,
      `cameras_with_archive=4`, `missing_latest_files=0`,
      `segments=84614`;
    - internal and external HTTPS HLS init/segment URLs for `cam1` and
      `cam3` returned `200 OK`.
  - [x] `rbt.sesameware.com` devel protected build
    `944ca5bafc9c-20260510095133Z` with storage config API enabled:
    - `/api/config` accepted explicit `multi_volume` storage config;
    - 2 volumes reported online/writable through `/api/storage/volumes`;
    - write policy remained `single -> default` with `secondary` fallback;
    - `sesame-dvr-storage smoke` reported `status=ok`,
      `mode=multi_volume`, `volumes=2`, `missing_latest_files=0`,
      `segments=84731`;
    - external HTTPS HLS init/segment URLs for `cam1` and `cam3` returned
      `200 OK`.
  - [x] `rbt.sesameware.com` `cam1` write-path smoke with temporary
    `single -> secondary` write policy:
    - new `cam1` segments were written to `secondary`;
    - policy was restored to `single -> default`;
    - live HLS returned to `/dvr/v/default/...`;
    - archive playlist for the test interval contained both
      `/dvr/v/secondary/...` and `/dvr/v/default/...` entries in order;
    - direct external HTTPS reads for `secondary` segment/init URLs returned
      `200 OK`;
    - `sesame-dvr-storage smoke` reported `status=ok`, `volumes=2`,
      `missing_latest_files=0`, `segments=84938`.
  - [x] `rbt.sesameware.com` devel protected build
    `cfeb6c3a5f43-20260510101113Z` with default SingleVolume catalog rollback
    flag in runtime:
    - update via protected updater succeeded;
    - per-instance anchor `anc-ea3c145c0fd86c028497` loaded and valid;
    - `sesame-dvr-storage smoke` reported `status=ok`,
      `mode=multi_volume`, `volumes=2`, `missing_latest_files=0`,
      `segments=84680`;
    - live HLS `EXT-X-MAP` init and media segment URLs for `cam1` returned
      `200 OK` locally and through external HTTPS nginx.
  - [x] `rbt.sesameware.com` simulated offline-volume smoke:
    - `secondary` volume was temporarily disabled through `/api/config`;
    - `default` stayed online/writable and all 4 active writes continued on it;
    - live HLS for `cam1` continued to read current `default` segment URLs with
      `200 OK`;
    - smoke while `secondary` was disabled reported `status=warning`,
      `online_volumes=1`, `writable_volumes=1`, `skipped_volumes=1`,
      `cameras_with_gaps=4`, `missing_latest_files=0`;
    - after re-enabling `secondary`, smoke returned to `status=ok`,
      `online_volumes=2`, `writable_volumes=2`, `cameras_with_gaps=0`,
      `missing_latest_files=0`.
  - [x] `rbt.sesameware.com` devel protected build
    `c509e25daae2-20260510103239Z` with storage production-readiness
    diagnostics:
    - update via protected updater succeeded;
    - per-instance anchor `anc-9d69cea75b1a741e1de4` loaded and valid;
    - `sesame-dvr-storage smoke` reported `status=ok`,
      `mode=multi_volume`, `online_volumes=2`, `writable_volumes=2`,
      `cameras_with_gaps=0`, `missing_latest_files=0`, `segments=84700`;
    - diagnostic readiness reported `production_ready=False`,
      `production_reasons=volumes_are_not_exact_mountpoints,volumes_share_filesystem`,
      `distinct_filesystems=1`, `exact_mountpoint_volumes=0`. This is
      informational only: the test layout uses two directories on `/dev/vda2`,
      and runtime remains healthy.
  - [x] `rbt.sesameware.com` devel protected build
    `9e409f084aba-20260510104647Z` exposing readiness diagnostics through
    `/api/storage/volumes`:
    - update via protected updater succeeded;
    - per-instance anchor `anc-9dc7387b671091c6dca3` loaded and valid;
    - `sesame-dvr-storage smoke` reported `status=ok`,
      `mode=multi_volume`, `online_volumes=2`, `writable_volumes=2`,
      `cameras_with_gaps=0`, `missing_latest_files=0`, `segments=84809`;
    - `/api/storage/volumes` returned `productionReadiness.ready=false` with
      `volumes_are_not_exact_mountpoints` and `volumes_share_filesystem`, while
      both configured volumes remained online/writable and 4 active writes kept
      running on `default`.
  - [x] `rbt.sesameware.com` devel protected build
    `e4a76e59805e-20260510112219Z` with local storage snapshot decode fixed for
    fresh support-helper VMs:
    - update via protected updater succeeded;
    - per-instance anchor `anc-6fef62022f65426d0bf0` loaded and valid;
    - normal two-directory test layout reported `status=ok`,
      `stale_catalog_cameras=0`, `missing_latest_files=0`,
      `production_ready=False` only because both volumes are directories on
      `/dev/vda2`;
    - temporary loopback ext4 volumes were mounted as two exact mount points,
      storage was switched to `requireMountpoints=true`, and 4 test streams
      wrote 60 `.fmp4` segments to `smoke-a`;
    - `/api/storage/volumes` reported `productionReadiness.ready=true`,
      `distinctFilesystems=2`, `exactMountpointVolumes=2`, `reasons=[]`;
    - `sesame-dvr-storage smoke` on the loopback layout reported `status=ok`,
      `stale_catalog_cameras=0`, `missing_latest_files=0`,
      `production_ready=True`;
    - original storage config was restored and live writes resumed on `default`.
  - [x] `rbt.sesameware.com` devel protected build
    `1f961ec78098-20260510114139Z` with stale archive-index registration
    handling:
    - update via protected updater succeeded;
    - per-instance anchor `anc-32a33ed3eba62b2df858` loaded and valid;
    - 4 available test streams were switched to two temporary loopback ext4
      mount points with `requireMountpoints=true`;
    - before failover, `smoke-a` had `catalogShardCount=4`,
      `/api/storage/volumes` reported `productionReadiness.ready=true`, and
      smoke reported `status=ok`, `stale_catalog_cameras=0`,
      `missing_latest_files=0`, `production_ready=True`;
    - after unmounting `smoke-a`, all 4 streams switched latest writes to
      `smoke-b`, `smoke-b` reached `catalogShardCount=4`, and smoke reported
      `status=warning`, `online_volumes=1`, `writable_volumes=1`,
      `skipped_volumes=1`, `cameras_with_gaps=4`,
      `missing_latest_files=0`;
    - after remounting `smoke-a` and auditing both volumes, smoke returned to
      `status=ok`, `online_volumes=2`, `writable_volumes=2`,
      `cameras_with_gaps=0`, `stale_catalog_cameras=0`,
      `missing_latest_files=0`, `production_ready=True`.
- [x] Rollout order:
  - [x] hidden feature flag in legacy mode;
  - [x] SingleVolume through new storage layer;
  - [x] read path through catalog;
  - [x] self-initializing fMP4 writer on one test camera;
  - [x] MultiVolume writer on test server;
  - [x] production opt-in per server.

## Acceptance Criteria

- [x] Legacy archive continues to play without moving files.
- [x] New `.fmp4` segments are self-initializing and playable without external
  init files.
- [x] Server can rebuild catalogs from volumes after deleting all
  `global_segment_catalog.term` files.
- [x] Server can rebuild `.hour_index*.term` for a stale/missing hour.
- [x] `recording_status.json` returns only online ranges.
- [x] Archive playlist across multiple volumes is time-ordered and deduped.
- [x] Offline volume creates gaps, not server errors.
- [x] Writer skips offline/read-only/full volumes.
- [x] Retention deletes full hours and partial boundary hours correctly.
- [x] Offline retention creates `retention_pending` and clears it when volume
  returns.
- [x] Preview cache can be deleted and regenerated from online source segment.
- [x] ONVIF events remain available independently of archive volume state.
- [x] Reverse merge into one volume succeeds by copying folders, or produces a
  deterministic conflict report.
- [x] `mix sesame_dvr.storage smoke` reports storage/catalog/camera health
  before rollout without modifying catalog or hour-index files.
- [x] Storage smoke reports production layout readiness as diagnostics without
  restricting supported volume layouts.

## Главные риски

- Native direct fMP4 writer in `ffmpeg_nif` is the production path. The legacy
  HLS-fragment bridge and BEAM `.fmp4` committer fallback through
  `/var/dvr/tmp/ingest` were removed from the runtime path.
- Catalog and hour indexes are cache-like but operationally important. Startup
  audit and recovery must be reliable before production rollout.
- Partial retention must not race active writer. Current/previous hour needs
  grace or writer coordination.
- Legacy `.m4s` is no longer supported. Do not keep operational archive data in
  `init.mp4 + .m4s + init_map.json` layout.
- Reverse merge can hit filename conflicts if clocks or duplicate files differ.
  Those conflicts must stop the affected hour instead of being resolved
  silently.
