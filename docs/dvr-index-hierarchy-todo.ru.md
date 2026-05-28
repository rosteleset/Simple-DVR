# TODO: трехуровневые индексы архива и отдельные индексы preview

Дата создания: 2026-05-29.

Цель: разделить текущий смешанный `global_segment_catalog.term` на более
естественную иерархию индексов, где быстрый read path для конкретной камеры не
требует чтения summary по всем камерам, а preview-cache индексируется отдельно
от durable archive segments.

## Контекст

Сейчас per-volume `global_segment_catalog.term` хранит одновременно:

- список камер на volume;
- summary по часам каждой камеры;
- placement и ссылку на hour index;
- ranges/count/latest-подобную информацию.

Это работает как ускоряющий слой поверх `.hour_index*.term`, но смешивает два
уровня:

- volume/global summary;
- camera-level hour summary.

Кроме того, preview-cache сейчас является производным cache от segment files, но
не имеет собственного индекса. Из-за этого часть preview lookup path вынуждена
сканировать `.previews` директории на диске, хотя рядом уже есть segment index.

## Главные ограничения

- Segment files остаются главным источником истины.
- Индексы являются переносимыми cache/metadata и должны пересобираться из
  файлов на диске.
- Данные между volumes можно переносить простым копированием с последующей
  переиндексацией.
- Поэтому имена index-файлов не должны конфликтовать при копировании данных с
  нескольких volumes в одну директорию.
- Все новые index-файлы должны быть writer/source scoped, аналогично текущим
  `.hour_index.<writer-id>.term`.
- Preview является cache, а не durable archive data: потеря preview index или
  preview files не должна ломать archive playback.

## Целевая структура

### 1. Volume index

Файл:

```text
<volume.root>/.sesame-dvr/volume_index.<writer-id>.term
```

Назначение: быстрый high-level catalog конкретного volume.

Содержимое:

- `version`;
- `volume_id`;
- `writer_id`;
- `updated_at_unix`;
- список камер на volume;
- для каждой камеры:
  - общий `from_unix_ms` / `to_unix_ms`;
  - `latest_segment_unix_ms`;
  - количество часов;
  - количество сегментов;
  - generation/fingerprint camera index.

Не хранить здесь детальную карту всех часов. Этот файл должен отвечать только на
вопрос: "есть ли на этом volume данные камеры и какой общий диапазон".

### 2. Camera segment index

Файл:

```text
<volume.root>/segments/<camera>/.camera_index.<writer-id>.term
```

Назначение: основной camera-scoped read path для archive/timeline/ranges.

Содержимое:

- `version`;
- `volume_id`;
- `writer_id`;
- `camera`;
- `updated_at_unix`;
- карта часов:
  - `hour_key`;
  - relative `hour_path`;
  - имя hour segment index;
  - `from_unix_ms` / `to_unix_ms`;
  - `segment_count`;
  - `ranges`;
  - `latest_segment_unix_ms`;
  - `generation`;
  - `fingerprint`;
  - `retention_pending`.

Этот индекс должен заменить camera/hour часть текущего
`global_segment_catalog.term`.

### 3. Hour segment index

Файл:

```text
<volume.root>/segments/<camera>/YYYY/MM/DD/HH/.hour_index.<writer-id>.term
```

Назначение: детальный индекс archive segment files одного часа.

Содержимое:

- каждый segment file;
- `unix_ms`;
- duration;
- relative/full path metadata;
- init/media byte ranges;
- codec/layout metadata;
- base decode time;
- writer/commit metadata.

Не хранить здесь preview metadata. Hour segment index должен описывать только
durable archive data.

### 4. Camera preview index

Файл:

```text
<volume.root>/segments/<camera>/.preview_camera_index.<writer-id>.term
```

Назначение: быстрый camera-scoped summary по preview-cache.

Содержимое:

- `version`;
- `volume_id`;
- `writer_id`;
- `camera`;
- `updated_at_unix`;
- карта часов, где есть preview:
  - `hour_key`;
  - relative preview dir;
  - имя hour preview index;
  - `from_unix_ms` / `to_unix_ms`;
  - counts по форматам: `mp4`, `jpg`;
  - latest preview per format;
  - generation/fingerprint.

### 5. Hour preview index

Файл:

```text
<volume.root>/segments/<camera>/YYYY/MM/DD/HH/.previews/.preview_index.<writer-id>.term
```

Назначение: детальный индекс preview files одного часа.

Содержимое:

- `unix_ms`;
- `format`: `mp4` или `jpg`;
- relative path;
- source segment identity:
  - segment `unix_ms`;
  - segment filename/path;
  - segment generation/fingerprint, если доступно;
- `size`;
- `mtime`;
- preview generation settings hash:
  - для mp4: duration/settings;
  - для jpg: scale/width/settings;
- status: `ready`, `stale`, `missing` при необходимости.

## Writer/source scoped имена

Нельзя использовать фиксированные имена вида:

```text
.camera_index.term
.preview_camera_index.term
.preview_index.term
```

Нужно использовать writer-scoped имена:

```text
.camera_index.<writer-id>.term
.preview_camera_index.<writer-id>.term
.preview_index.<writer-id>.term
```

`writer-id` должен быть стабильным и достаточно уникальным для источника данных.
Можно переиспользовать текущую схему `HourIndex.writer_id_for_volume(volume)`:

```text
<safe-volume-id>-<root-hash>
```

При копировании данных с нескольких volumes в одну директорию index-файлы не
должны перетирать друг друга. Rebuild/audit должен уметь прочитать несколько
writer-scoped index-файлов и смерджить их.

## Segment write path

При commit нового segment:

1. Writer атомарно переименовывает tmp segment в final `.fmp4`.
2. Commit event попадает в `ArchiveCommitQueue` / `ArchiveIndexQueue`.
3. Обновляется hour segment index:
   - append/merge segment entry;
   - пересчёт summary/ranges часа.
4. Обновляется camera segment index:
   - summary часа;
   - latest segment;
   - camera ranges/high-level summary.
5. Обновляется volume index:
   - camera summary;
   - общий диапазон камеры на volume.
6. Hot `SegmentIndex` получает event для in-memory projection.

Важно: preview indexes на этом этапе не обновляются.

## Preview write path

При генерации preview:

1. `Previews.Generator` создаёт tmp preview file.
2. Preview file атомарно переименовывается в final path.
3. Generator отправляет отдельное событие, например:

```elixir
{:preview_committed, camera, volume_id, hour_key, source_segment_unix_ms,
 format, path, size, mtime, settings_hash}
```

4. Index update queue обновляет:
   - hour preview index;
   - camera preview index.

Preview generator не должен напрямую переписывать segment indexes.

## Read path для архива

Для `entries_in_range`, archive HLS, timeline ranges:

1. По volume index выбираются volumes, где есть нужная camera.
2. По camera segment index выбираются часы, пересекающиеся с requested range.
3. Читаются только нужные hour segment indexes.
4. Entries merge'ятся по `unix_ms`/identity.

Fallback:

- если camera index отсутствует или битый, читаем hour indexes напрямую;
- если hour index отсутствует, разрешён targeted filesystem scan конкретного
  часа;
- полный filesystem scan только для rebuild/audit/manual recovery.

## Read path для preview

Если MP4 preview cache включён:

1. По preview camera index выбираются часы в окне lookup, например ±10 минут.
2. Читаются только нужные hour preview indexes.
3. Выбирается ближайший preview нужного формата.
4. Перед отдачей делается дешёвый `File.stat`/`File.exists?`, чтобы защититься
   от stale index.
5. Если preview index отсутствует или stale:
   - fallback на segment index -> expected preview path -> `File.exists?`;
   - затем targeted scan `.previews` для нужных часов;
   - затем async rebuild preview index.

Если MP4 preview cache выключен:

1. Preview index не используется.
2. Через segment index ищется ближайший archive segment.
3. Segment отдаётся как MP4 preview.

Для JPG preview:

- использовать preview index;
- если JPG отсутствует, 404 или async generation, в зависимости от текущего API
  поведения.

## Rebuild и audit

Rebuild должен идти снизу вверх:

1. Scan segment files в hour directory.
2. Построить/обновить `.hour_index.<writer-id>.term`.
3. Scan `.previews` в hour directory.
4. Построить/обновить `.previews/.preview_index.<writer-id>.term`.
5. Смерджить hour summaries в `.camera_index.<writer-id>.term`.
6. Смерджить preview summaries в `.preview_camera_index.<writer-id>.term`.
7. Смерджить camera summaries в `.sesame-dvr/volume_index.<writer-id>.term`.

Merge rules:

- несколько writer-scoped index files в одной директории читаются как один
  logical index;
- конфликт одинакового segment identity решается по generation/fingerprint;
- при сомнении segment file главнее index;
- preview file главнее preview index;
- missing files помечаются stale или удаляются из нового rebuilt index.

## Migration plan

### Phase 1. Index modules and file contracts

- Добавить modules для:
  - `VolumeIndex`;
  - `CameraIndex`;
  - `PreviewCameraIndex`;
  - `PreviewHourIndex`.
- Вынести writer-id naming в общий helper, чтобы все индексы использовали один
  source-scoped формат.
- Добавить encode/decode/validate для новых index-файлов.
- Добавить merge нескольких writer-scoped index-файлов.

### Phase 2. Segment index write path

- На segment commit писать новые hour/camera/volume segment indexes.
- Старые `.hour_index*.term` оставить совместимыми.
- Текущий `global_segment_catalog.term` временно продолжать писать или
  пересобирать как legacy compatibility layer.

### Phase 3. Preview index write path

- Добавить preview commit event.
- Обновлять hour preview index и camera preview index.
- Preview generator должен быть идемпотентным: если preview уже есть и index
  актуален, не пересоздавать файл.

### Phase 4. Read path switch

- `SegmentIndex.entries_in_range` перевести на camera indexes как primary path.
- `PreviewController` перевести на preview indexes как primary path.
- Убрать primary `File.ls(".previews")` из hot path; оставить только fallback.
- `latest preview` и date-based preview должны использовать одинаковую
  индексную модель.

### Phase 5. Rebuild/audit

- Обновить storage audit/rebuild:
  - строить новые indexes снизу вверх;
  - проверять stale/missing preview files;
  - поддержать простое копирование volumes в одну директорию.
- Добавить CLI/API для targeted rebuild:
  - whole volume;
  - one camera;
  - one hour;
  - preview indexes only.

### Phase 6. Docs and diagnostics

- Обновить storage docs.
- Обновить segment index docs.
- В diagnostics показывать:
  - volume index status;
  - camera index status;
  - preview index status;
  - stale/missing index counts.

### Phase 7. Legacy cleanup

- После стабилизации сделать `global_segment_catalog.term` legacy fallback.
- Отдельно решить, когда перестать писать старый global catalog.
- Удаление старого формата делать только после production validation.

## Тесты

- Unit tests:
  - writer-scoped filenames не конфликтуют;
  - decode/validate новых index formats;
  - merge нескольких writer-scoped indexes;
  - conflict resolution по generation/fingerprint;
  - preview settings hash меняет stale status.
- Segment integration tests:
  - segment commit обновляет hour/camera/volume indexes;
  - `entries_in_range` читает только нужные hours;
  - latest/ranges совпадают со старой моделью.
- Preview integration tests:
  - preview commit обновляет preview indexes;
  - date-based preview lookup идёт через index;
  - latest preview и date-based preview выбирают одинаковую модель;
  - MP4 preview cache disabled отдаёт ближайший segment через segment index;
  - stale preview index падает в fallback и не ломает ответ.
- Copy/reindex tests:
  - скопировать данные с двух volumes в один target;
  - убедиться, что index files не перетёрлись;
  - rebuild создаёт merged logical view;
  - archive playback и preview lookup работают после merge.
- Retention tests:
  - deletion segment files обновляет segment indexes;
  - deletion preview files обновляет preview indexes;
  - preview cleanup не портит archive indexes.

## Acceptance criteria

- Camera-scoped archive запросы не читают summary по всем камерам.
- Date-based preview lookup не сканирует `.previews` как primary path.
- Preview indexes отделены от segment indexes.
- Segment archive остаётся работоспособным при полной потере preview indexes.
- Простое копирование данных между volumes не приводит к конфликту index
  filenames.
- Rebuild/audit восстанавливает все индексы из файлов на диске.
- Legacy `global_segment_catalog.term` остаётся читаемым до явного удаления
  compatibility layer.
