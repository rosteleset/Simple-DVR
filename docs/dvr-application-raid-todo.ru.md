# TODO: прикладной RAID/JBOD для DVR-архива

Дата создания: 2026-05-04.

Цель: реализовать в Sesame DVR аналог Flussonic RAID для DVR: не Linux
`mdadm`, не аппаратный RAID и не единый filesystem, а прикладной storage layer,
где несколько отдельных mount points используются как единый пул для архива.
При отказе одного HDD запись должна продолжаться на остальные диски, а
недоступной становится только та часть архива, которая физически лежала на
отказавшем диске.

Источники для модели:

- Flussonic RAID для DVR:
  https://flussonic.ru/doc/dvr/flussonic-raid/
- Flussonic cross-replication:
  https://flussonic.com/doc/dvr/cross_replication/

## Что именно повторяем

Нам нужен "умный JBOD":

- каждый диск остается отдельной файловой системой и отдельным mount point;
- приложение само выбирает, на какой диск писать архив;
- можно ограничить число одновременно активных write-дисков;
- диск можно вывести из записи, добавить новый или пометить недоступным без
  остановки всего DVR;
- потеря диска не ломает весь архив и не останавливает запись остальных камер;
- резервирования на уровне одного сервера нет: для полной копии архива нужен
  отдельный future-track replication/cross-replication.

## Текущее состояние Sesame DVR

Сейчас архивная модель однокорневая:

- `Config.dvr_root` -> `Config.segments_root(config)` -> `dvrRoot/segments`;
- ingest пишет в `dvrRoot/segments/<camera>/...`;
- `SegmentWatcher` следит за одним root `Config.segments_root(config)`;
- `SegmentIndex` хранит записи как `relative` внутри одного
  `camera_path = dvrRoot/segments/<camera>`;
- `PlaylistEntries` строит segment URI как `/dvr/<camera>/<relative>`;
- `Router` отдаёт `/dvr/*path_parts` из одного root;
- `Retention.Cleaner` чистит один root;
- `.segment_index.term`, `init.mp4`, `init_map.json`, `index.m3u8` лежат рядом
  с сегментами внутри директории камеры.

Из-за этого нельзя просто добавить список дисков в config. Нужно сначала
ввести storage abstraction, потому что иначе один отвалившийся mount point
будет выглядеть как исчезнувшая часть одного filesystem.

## Целевая config-модель

Сохраняем `dvrRoot` как legacy/default и metadata root. Добавляем optional
`dvrStorage`; если блока нет, всё работает как сейчас.

Пример:

```json
{
  "dvrRoot": "/var/dvr",
  "dvrStorage": {
    "mode": "applicationRaid0",
    "metadataRoot": "/var/dvr",
    "requireMountpoints": true,
    "active": 2,
    "minFreeBytes": 107374182400,
    "placement": "leastBusy",
    "volumes": [
      {
        "id": "d1",
        "path": "/storage/d1",
        "enabled": true,
        "weight": 1
      },
      {
        "id": "d2",
        "path": "/storage/d2",
        "enabled": true,
        "weight": 1
      }
    ]
  }
}
```

Семантика:

- `metadataRoot`: стабильное место для config-adjacent metadata, snapshots,
  init maps и service state; не должно зависеть от любого одного archive HDD.
- `volumes[].path`: отдельный mount point. Данные хранятся внутри
  `<path>/segments/<camera>/...`.
- `requireMountpoints=true`: production default; если path не является
  реальным mount point, volume считается `unmounted` и в него нельзя писать.
- `active`: максимум одновременно активных write-volumes. Если не задано,
  доступны все healthy volumes с достаточным free space.
- `placement`: начально `leastBusy`; позже можно добавить `roundRobin`,
  `weightedLeastBusy`, `cameraHash`, `manual`.
- `minFreeBytes`: reserve guard, чтобы не добивать диск до нуля.

## Новые runtime-компоненты

- [ ] `SesameDvr.DVR.Volume` struct:
  - `id`;
  - `path`;
  - `segments_root`;
  - `enabled`;
  - `write_enabled`;
  - `draining`;
  - `mounted`;
  - `healthy`;
  - `free_bytes`;
  - `total_bytes`;
  - `last_error`;
  - `weight`.
- [ ] `SesameDvr.DVR.VolumeManager` GenServer:
  - читает `dvrStorage`;
  - валидирует mount points через `/proc/self/mountinfo`;
  - периодически делает `statvfs`/disk stats;
  - выбирает active write volumes;
  - отдаёт `choose_write_volume(camera, reason)` для ingest;
  - отдаёт `resolve_volume(volume_id)` для read path;
  - публикует status в API/UI;
  - при недоступности диска помечает volume `unavailable` и запрещает новые
    writes.
- [ ] `SesameDvr.DVR.ArchiveStorage` или `StorageResolver`:
  - единая точка для построения путей архива;
  - legacy mode: один `dvrRoot/segments`;
  - multi-volume mode: `<volume.path>/segments/<camera>/<relative>`;
  - metadata paths: `<metadataRoot>/metadata/<camera>/...`.
- [ ] `SesameDvr.DVR.VolumeWatcher`:
  - заменить single-root `SegmentWatcher` на watcher по каждому healthy volume;
  - route event должен возвращать `{volume_id, camera_name, full_path}`;
  - при падении watcher конкретного диска не переводить весь архив в polling.

## Изменение модели segment entry

Текущий compact entry хранит `relative`. Для multi-volume нужно:

```elixir
%{
  volume_id: "d1",
  relative: "2026-05-04/18/20260504_180000.m4s",
  unix: 1777903200,
  duration: 4.0,
  layout: :hls_fmp4_m4s
}
```

Правила совместимости:

- legacy entries без `volume_id` считаются лежащими в legacy root;
- snapshot version нужно поднять, а loader должен понимать старый snapshot;
- `hydrate_entry/2` должен использовать `ArchiveStorage.full_path(entry)`, а
  не `Path.join(camera_path, relative)`;
- sort key остается `{unix, relative}`, но при одинаковом `unix/relative`
  можно добавить `volume_id`, чтобы дедуп не ломал конфликтные entries.

## Read path и URL-модель

Нужно выбрать URL, который не зависит от текущего root:

Вариант A, явный volume в URL:

```text
/dvr/v/<volume_id>/<camera>/<relative>
```

Вариант B, legacy-compatible lookup:

```text
/dvr/<camera>/<relative>?volume=<volume_id>
```

Рекомендуемый вариант: `A`.

Причины:

- путь однозначный;
- `Router` может сразу проверить конкретный volume;
- старый `/dvr/<camera>/<relative>` остается для legacy root;
- segment URLs всё равно генерируются нами в playlist, внешние клиенты не
  должны руками собирать эти пути.

TODO:

- [ ] `PlaylistEntries` должен строить segment URI с `volume_id`.
- [ ] `PlaylistEntries.put_init/5` должен резолвить full path через
  `ArchiveStorage`, а не через `segments_root`.
- [ ] `Router` должен уметь отдавать `/dvr/v/:volume/:camera/*relative`.
- [ ] `recording_status.json` может оставить старый агрегированный формат
  ranges, но debug/API должны уметь показать ranges по volume.
- [ ] при недоступном volume segment URL должен отдавать `404`, а playlist/ranges
  по возможности должны превращать эти места в gap, чтобы UI показывал потерю
  части архива.

## Write path: реалистичные фазы

Важно: текущий `ffmpeg_nif` использует FFmpeg HLS muxer с одним
`playlist_path` и одним `hls_segment_filename` pattern на весь runtime потока.
Это значит, что прямо сейчас мы не можем честно менять диск на каждый сегмент
без переделки native ingest writer.

### Phase 1: stream-level placement

Первый полезный и относительно безопасный MVP:

- [ ] при старте ingest `VolumeManager.choose_write_volume(camera, :runtime_start)`
  выбирает один write-volume;
- [ ] весь поток до следующего restart пишет в один volume;
- [ ] 900 потоков распределяются по дискам, поэтому суммарная write-нагрузка
  размазывается по HDD;
- [ ] при падении volume потоки, которые писали туда, рестартятся и получают
  другой healthy volume;
- [ ] уже записанная часть архива на упавшем volume становится недоступной, но
  остальные камеры/диски продолжают работать.

Ограничение: один очень тяжёлый поток всё ещё упирается в один диск. Для нашей
модели с сотнями камер это приемлемый первый шаг.

### Phase 2: epoch/hour-level placement

Следующий шаг без полного custom muxer:

- [ ] volume assignment можно менять на границах epoch/hour через controlled
  ingest restart;
- [ ] перезапуск не должен быть частым: например, не чаще часа или при
  дисковом pressure;
- [ ] `InitMap`/playlist discontinuity должны корректно отражать смену output
  root.

Ограничение: это всё ещё не per-segment RAID, но позволяет постепенно
переносить новые часы на другие диски.

### Phase 3: real per-segment placement

Полная модель ближе к Flussonic:

- [ ] отказаться от FFmpeg HLS muxer как владельца файловой раскладки или
  добавить custom segment writer в `ffmpeg_nif`;
- [ ] сначала сохранить HLS fMP4 `.m4s` model, но сделать init-файлы
  volume-safe: versioned init files должны лежать в metadata root и
  дублироваться на все readable volumes, где есть или могут появиться сегменты
  этой камеры;
- [ ] позже рассмотреть self-initializing fMP4 segments
  `YYYY/MM/DD/HH/<unix_ms>.fmp4`, чтобы каждый segment был самодостаточным.
  Это не MVP, а способ упростить дальнейший per-segment writer и убрать
  отдельную init-зависимость полностью;
- [ ] перед записью каждого segment спрашивать `VolumeManager` о target volume;
- [ ] писать во временный файл на том же volume и atomically rename в финальный
  path;
- [ ] после rename отправлять `SegmentIndex.segment_created(camera, path,
  %{volume_id: id, duration: duration})`;
- [ ] при ошибке записи быстро retry на другом healthy volume, если segment
  ещё можно сохранить без нарушения timeline.

## Metadata, init files и snapshots

Для multi-volume нельзя держать критичную metadata только на archive HDD:

- [ ] перенести `.segment_index.term` в
  `<metadataRoot>/metadata/segment_indexes/<camera>.term`;
- [ ] перенести `init_map.json` и canonical versioned init files в
  `<metadataRoot>/metadata/init/<camera>/...`;
- [ ] добавить `InitReplicator`: при старте камеры, смене epoch/init и
  добавлении нового volume копировать актуальные init files на все readable
  volumes; запись делать через temp file + rename;
- [ ] playlist может ссылаться либо на stable metadata URL для init, либо на
  volume-local copy. Для HLS compatibility проще начать с stable metadata URL,
  а volume-local copies оставить как recovery/cache слой;
- [ ] legacy loader должен читать старые `.segment_index.term` из camera dir,
  но новый save должен писать в metadata root;
- [ ] snapshot должен включать storage schema version и volume ids.

## Retention

- [ ] `Retention.Cleaner.cleanup/3` должен принимать не один `segments_root`, а
  storage snapshot/volume list.
- [ ] cleanup должен проходить по всем healthy/readable volumes.
- [ ] недоступный volume не должен блокировать cleanup остальных.
- [ ] после удаления на любом volume вызывать
  `SegmentIndex.archive_changed(camera, {:retention_deleted, volume_id})`.
- [ ] budgets (`max expired dirs/files`) должны применяться per volume, чтобы
  один диск не монополизировал cleanup window.

## Disk health и mount safety

Обязательные production guards:

- [ ] path volume должен быть exact mount point из `/proc/self/mountinfo`;
- [ ] path не должен совпадать с `/`, `/var`, `dvrRoot` или metadata root,
  если это не явный dev-mode;
- [ ] если mount point исчез, volume сразу становится unavailable для write;
- [ ] если free space ниже reserve, volume становится read-only/full;
- [ ] boot не должен создавать archive volume directory поверх
  несмонтированного HDD, иначе можно случайно начать писать в root filesystem;
- [ ] UI должен явно показывать `mounted`, `unmounted`, `full`, `draining`,
  `read-only`, `write-active`.

## Add/remove/drain/migrate

- [ ] `enabled=false`: volume читается, но не принимает новые writes.
- [ ] `draining=true`: новые writes запрещены, retention продолжает работать.
- [ ] `remove`: безопасно только если volume пустой или пользователь
  подтверждает потерю лежащего на нём архива.
- [ ] `migrate`: future optional, copy segments с одного volume на другие с
  обновлением `volume_id` в index/snapshot. Это дорогая операция и не нужна для
  MVP.

## API/UI

Новые endpoints:

- [ ] `GET /api/storage/volumes`
  - status каждого volume;
  - mount/free/used/write load;
  - active write set;
  - counters по сегментам/камерам.
- [ ] `POST /api/storage/volumes/:id/drain`
- [ ] `POST /api/storage/volumes/:id/enable`
- [ ] `POST /api/storage/volumes/:id/disable`
- [ ] `POST /api/storage/volumes/rebalance` только после появления безопасной
  политики.

UI:

- [ ] в Settings добавить блок DVR storage;
- [ ] в Dashboard добавить storage health;
- [ ] в Streams/selected stream показывать текущий write volume;
- [ ] в archive timeline показывать gaps из-за unavailable volume как отдельную
  причину, не смешивая с отсутствием записи.

## Тестовый план

- [ ] unit: config loader/writer для `dvrStorage`.
- [ ] unit: mountinfo parser.
- [ ] unit: `ArchiveStorage` path resolving, inside-root protection.
- [ ] unit: `VolumeManager.choose_write_volume` с `active`, weights,
  free-space reserve, disabled/draining/full volumes.
- [ ] unit: `StorageLayout.segment_entry_from_path` с volume context.
- [ ] unit: `SegmentIndex` snapshot migration старый->новый.
- [ ] unit: playlist segment URI содержит volume id.
- [ ] integration: два temp volumes, один legacy root, один camera archive
  spans both volumes, ranges объединяются корректно.
- [ ] integration: volume disappears, playlist/ranges показывают gap, новые
  writes уходят на другой volume.
- [ ] integration: retention удаляет expired data на обоих volumes и не падает
  при недоступном volume.
- [ ] production smoke: 10-20 test streams на 2 mount points, затем отключение
  одного mount point и проверка продолжения записи.

## Rollout plan

- [ ] `P0`: добавить этот TODO и согласовать модель config/URL.
- [ ] `P1`: реализовать read-only storage abstraction без изменения writer:
  legacy behavior должен остаться byte-for-byte совместимым.
- [ ] `P1`: добавить `VolumeManager` и `/api/storage/volumes`, но writer ещё
  пишет в legacy root.
- [ ] `P1`: поддержать multi-volume read/index для заранее созданных тестовых
  сегментов.
- [ ] `P2`: stream-level placement для `ffmpeg_nif` и `ffmpeg` producer.
- [ ] `P2`: multi-volume `SegmentWatcher`.
- [ ] `P2`: retention по всем volumes.
- [ ] `P2`: admin UI для volume health и текущего write volume потока.
- [ ] `P3`: controlled hour-level reassignment.
- [ ] `P4`: native per-segment writer/self-initializing fMP4.
- [ ] `P4`: drain/migrate tooling.
- [ ] `P5`: отдельный replication/cross-replication track для настоящей
  отказоустойчивости архива.

## Главные риски

- `ffmpeg_nif`/FFmpeg HLS muxer сейчас не умеет динамически выбирать диск на
  каждый сегмент.
- Если оставить единственный `init.mp4` только на одном archive volume, потеря
  этого volume может ломать воспроизведение сегментов на других volume.
  Ближайшее решение проще self-initializing fMP4: canonical init files в
  metadata root плюс репликация init на все readable volumes.
- Snapshot и `relative` path без `volume_id` не описывают multi-volume архив.
- Нельзя начинать писать в directory, если HDD не смонтирован: это главный
  production footgun.
- Полная сохранность архива не решается этим RAID-0/JBOD; для неё нужен второй
  сервер и replication/backfill.
