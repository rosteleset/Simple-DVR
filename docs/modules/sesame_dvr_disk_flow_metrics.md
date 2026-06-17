# `SesameDvr.DiskFlowMetrics`

Файл: `lib/sesame_dvr/disk_flow_metrics.ex`.

`DiskFlowMetrics` хранит накопительные counters по файловому потоку DVR в ETS:
записанные и удалённые bytes, archive/preview/timelapse write totals, logical
retention delete totals, per-camera archive segment counters, last archive
commit time и input retry counters.

Модуль не имеет GenServer-а: все операции идут напрямую в named ETS table,
создаваемую лениво через `ensure_table/0`.

## Публичный API

### `record_archive_segment`

Параметры: `camera_name`, `path`, `segment_unix_ms \\ nil`.

Смотрит размер segment file по `path`, добавляет bytes в общий write/archive
counters, обновляет per-camera archive bytes/segments и last segment timestamp.
Всегда записывает archive commit timestamp для камеры.

### `record_archive_segment_metadata`

Параметры: `camera_name`, `metadata`, `segment_unix_ms \\ nil`.

То же, что `record_archive_segment/3`, но размер берёт из metadata: напрямую из
`size` или вычисляет по init/segment byteranges. Если metadata неполная, всё
равно записывает archive commit.

### `record_archive_commit`

Параметры: `camera_name`.

Сохраняет в ETS текущее `System.system_time(:millisecond)` для камеры. Нужен
для определения, пишет ли камера архив прямо сейчас.

### `record_input_retry`

Параметры: `camera_name`.

Увеличивает per-camera retry counter для input ingest.

### `record_file_written`

Параметры: `path`.

Смотрит размер обычного файла и добавляет его в общий `writtenBytes`.

### `record_preview_file_written`

Параметры: `path`.

Смотрит размер preview file и добавляет его в общий write counter, preview bytes
и preview files.

### `record_timelapse_file_written`

Параметры: `path`.

Смотрит размер timelapse file и добавляет его в общий write counter, timelapse
bytes и timelapse files.

### `record_archive_bytes`

Параметры: `camera_name`, `bytes`, `segment_unix_ms \\ nil`.

Добавляет уже известный размер archive segment без `File.stat/1`, обновляет
per-camera archive counters и archive commit timestamp.

### `record_written_bytes`

Параметры: `bytes`.

Увеличивает общий counter записанных bytes.

### `record_deleted_bytes`

Параметры: `bytes`.

Увеличивает общий counter физически удалённых bytes.

### `record_retention_logical_delete`

Параметры: `bytes`.

Увеличивает число logical retention delete tasks и logical deleted bytes.
Используется для метрики "поставлено на удаление", включая фантомную работу из
индексов.

### `record_retention_logical_delete_bytes`

Параметры: `bytes`.

Увеличивает только logical deleted bytes counter.

### `counters`

Параметры: нет.

Возвращает aggregate counters: written/deleted/archive/preview/timelapse bytes,
file/segment counts и retention logical delete totals.

### `archive_stream_counters`

Параметры: нет.

Читает ETS и возвращает список `%{name, bytes, segments,
lastSegmentUnixMs}` по камерам.

### `input_retry_counters`

Параметры: нет.

Возвращает список `%{name, retries}` по камерам, отсортированный по имени.

### `archive_commit_unix_ms`

Параметры: `camera_name`.

Возвращает последний timestamp archive commit для камеры или `nil`.

### `archive_stream_last_segment_unix_ms`

Параметры: `camera_name`.

Возвращает последний segment timestamp, переданный вместе с archive segment
metrics, или `nil`.

### `archive_writing?`

Параметры: `camera_name`, `stale_ms`.

Возвращает `true`, если последний archive commit камеры был не старше
`stale_ms`.

### `reset!`

Параметры: нет.

Очищает ETS table, если она существует. Используется тестами/диагностикой.

## Archive stream counters

### `record_archive_stream_bytes`

Параметры: `camera_name`, `bytes`, `segment_unix_ms`.

Увеличивает per-camera archive bytes и segments, затем обновляет last segment
timestamp, если он передан.

### `record_archive_written_bytes`

Параметры: `bytes`.

Увеличивает общий written counter, archive written bytes и archive segments.

### `record_preview_written_bytes`

Параметры: `bytes`.

Увеличивает общий written counter, preview written bytes и preview files.

### `record_timelapse_written_bytes`

Параметры: `bytes`.

Увеличивает общий written counter, timelapse written bytes и timelapse files.

### `maybe_record_last_segment_unix_ms`

Параметры: `table`, `camera_name`, `segment_unix_ms`.

Пишет last segment timestamp для камеры, только если timestamp целый и
неотрицательный.

## ETS helpers

### `increment`

Параметры: `key`, `bytes`.

Увеличивает ETS counter по ключу на положительное integer значение.

### `lookup_counter`

Параметры: `table`, `key`.

Читает integer counter из ETS, при отсутствии возвращает `0`.

### `ensure_table`

Параметры: нет.

Создаёт named public ETS table с `read_concurrency: true`, если её ещё нет.

## Key builders

### `archive_commit_key`

Параметры: `camera_name`.

Возвращает ETS key для last archive commit timestamp.

### `input_retry_key`

Параметры: `camera_name`.

Возвращает ETS key для input retry counter.

### `archive_stream_bytes_key`

Параметры: `camera_name`.

Возвращает ETS key для per-camera archive bytes counter.

### `archive_stream_segments_key`

Параметры: `camera_name`.

Возвращает ETS key для per-camera archive segments counter.

### `archive_stream_last_segment_key`

Параметры: `camera_name`.

Возвращает ETS key для per-camera last segment timestamp.

## Counter aggregation

### `archive_stream_counter_entry`

Параметры: `entry`, `acc`.

Обрабатывает одну ETS entry archive-stream семейства и добавляет bytes,
segments или lastSegmentUnixMs в accumulator.

### `put_archive_stream_counter`

Параметры: `acc`, `name`, `key`, `value`.

Обновляет aggregate map для камеры `name`, выставляя поле `key`.

## Size helpers

### `file_size`

Параметры: `path`.

Возвращает размер файла через `File.stat/1`, если stat успешен и размер integer;
иначе `nil`.

### `metadata_file_size`

Параметры: `metadata`.

Возвращает размер из metadata `size` или вычисляет его как максимальный конец
из init/segment byteranges.

### `byterange_end`

Параметры: `byterange`.

Для map с `offset` и `length` возвращает `offset + length`; для invalid
byterange возвращает `nil`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
