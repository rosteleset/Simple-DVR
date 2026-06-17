# `SesameDvr.Camera.FFmpegLogStore`

Файл: `lib/sesame_dvr/camera/ffmpeg_log_store.ex`

Singleton GenServer для bounded in-memory логов FFmpeg/producer по камерам. Для
каждой камеры хранит общий stream последних сообщений и отдельный compact stream
warning/error сообщений, который быстро отдаёт summary по группе камер.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Стартует GenServer с state `%{seq: 0, streams: %{}, warnings: %{}}`,
регистрирует его под именем модуля и включает `hibernate_after`.

### `append(camera_name, level, message, meta \\ %{})`

Параметры:

- `camera_name` - technical camera name.
- `level` - atom/string log level.
- `message` - log message.
- `meta` - metadata map, добавляемая к entry.

Если `SesameDvr.ffmpeg_log_store_enabled?/0` true, нормализует entry и
асинхронно добавляет его в store. Всегда возвращает `:ok`.

### `append_many(camera_name, entries, meta \\ %{})`

Параметры:

- `camera_name` - technical camera name.
- `entries` - список raw entries: maps, `{level, message}` или строки.
- `meta` - metadata map, добавляемая ко всем entries.

Нормализует пачку entries, отбрасывает неподдержанные значения и одним cast-ом
добавляет непустую пачку в store.

### `list(camera_name, limit \\ @default_limit)`

Параметры:

- `camera_name` - technical camera name.
- `limit` - max count; integer или строка с integer.

Возвращает последние entries камеры в хронологическом порядке, ограниченные
`limit`. Если log store выключен, возвращает `[]`.

### `clear(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Удаляет общий и warning stream для камеры.

### `recent_warnings(camera_names, window_seconds)`

Параметры:

- `camera_names` - список technical camera names.
- `window_seconds` - окно свежести warning/error entries.

Возвращает map `camera_name => warning_summary` только для камер, у которых
есть warning/error entries после cutoff. При выключенном store или timeout
возвращает `%{}`.

## GenServer callbacks

### `init(state)`

Параметры:

- `state` - initial state map.

Включает `fullsweep_after` и hibernate.

### `handle_cast({:append, camera_name, entry}, state)`

Параметры:

- `camera_name` - technical camera name.
- `entry` - normalized log entry.
- `state` - current store state.

Добавляет один entry в streams/warnings через `append_entries/3`.

### `handle_cast({:append_many, camera_name, entries}, state)`

Параметры:

- `camera_name` - technical camera name.
- `entries` - список normalized entries.
- `state` - current store state.

Добавляет пачку entries в streams/warnings.

### `handle_cast({:clear, camera_name}, state)`

Параметры:

- `camera_name` - technical camera name.
- `state` - current store state.

Удаляет camera entries из `:streams` и `:warnings`, затем hibernate.

### `handle_call({:list, camera_name, limit}, from, state)`

Параметры:

- `camera_name` - technical camera name.
- `limit` - нормализованный limit.
- `from` - caller metadata.
- `state` - current store state.

Достаёт stream камеры, берёт `limit` newest entries и разворачивает их в
хронологический порядок.

### `handle_call({:recent_warnings, camera_names, window_seconds}, from, state)`

Параметры:

- `camera_names` - список camera names.
- `window_seconds` - окно свежести.
- `from` - caller metadata.
- `state` - current store state.

Для каждой unique камеры фильтрует warning stream по cutoff и строит summary.

## Internal stream helpers

### `append_entries(state, camera_name, entries)`

Параметры:

- `state` - current store state.
- `camera_name` - technical camera name.
- `entries` - normalized entries.

Присваивает monotonic `seq`, timestamp, считает serialized size, prepends
entries в stream камеры, trim-ит общий stream и обновляет warning stream.

### `stream_entries(entries)`

Параметры:

- `entries` - stream map `%{entries: ...}`, list или другое значение.

Возвращает список raw entries без `{entry, bytes}` оболочки.

### `stream_cells(entries)`

Параметры:

- `entries` - stream map, list или другое значение.

Возвращает список normalized `{entry, bytes}` cells для общего stream.

### `trim_stream(entries)`

Параметры:

- `entries` - list cells, stream map или другое значение.

Ограничивает общий stream по count `@max_entries` и bytes
`@max_stream_bytes`, сохраняя минимум один entry.

### `append_warning_entries(warnings, camera_name, stamped_cells)`

Параметры:

- `warnings` - current warnings map.
- `camera_name` - technical camera name.
- `stamped_cells` - новые `{entry, bytes}` cells.

Отбирает только warning/error entries и обновляет warning stream камеры.

### `warning_entries(entries)`

Параметры:

- `entries` - warning stream map/list/другое значение.

Возвращает список raw warning entries.

### `warning_cells(entries)`

Параметры:

- `entries` - warning stream map/list/другое значение.

Возвращает список normalized `{entry, bytes}` cells warning stream.

### `trim_warning_stream(entries)`

Параметры:

- `entries` - list cells, stream map или другое значение.

Ограничивает warning stream по count `@max_warning_entries` и bytes
`@max_warning_stream_bytes`, сохраняя минимум один entry.

## Entry normalization

### `normalize_entry(entry, meta)`

Параметры:

- `entry` - map с `message`, tuple `{level, message}`, строка или другое.
- `meta` - metadata map.

Преобразует raw entry в normalized map через `entry/3`. Неподдержанные значения
дают `nil`.

### `entry(level, message, meta)`

Параметры:

- `level` - raw level.
- `message` - log message.
- `meta` - metadata map.

Собирает normalized entry: metadata + normalized level + truncated message.

### `normalize_meta(meta)`

Параметры:

- `meta` - raw metadata.

Возвращает map metadata или `%{}`.

### `normalize_level(level)`

Параметры:

- `level` - atom/string/другое значение.

Возвращает string level; fallback - `"info"`.

### `normalize_entry_cell(cell)`

Параметры:

- `cell` - `{entry, bytes}` или raw entry.

Возвращает `{entry, bytes}`. Для raw entry считает размер через
`term_size_bytes/1`.

### `entry_from_cell(cell)`

Параметры:

- `cell` - `{entry, bytes}` или raw entry.

Возвращает raw entry.

### `term_size_bytes(term)`

Параметры:

- `term` - любой Erlang term.

Оценивает размер term через `:erlang.external_size/1`; fallback -
`:erts_debug.flat_size/1 * wordsize`.

## Warning helpers

### `recent_warning_entry?(entry, cutoff_unix)`

Параметры:

- `entry` - log entry map.
- `cutoff_unix` - unix timestamp нижней границы.

Возвращает true для warning/error entry с timestamp не старше cutoff.

### `warning_level?(level)`

Параметры:

- `level` - string/atom/другое значение.

Считает warning levels: `warn`, `warning`, `error`.

### `warning_summary(entries)`

Параметры:

- `entries` - список warning/error entries.

Для пустого списка возвращает `nil`. Для непустого строит summary: count,
sources, latest timestamp/level/message.

### `entry_unix(entry)`

Параметры:

- `entry` - log entry map или другое значение.

Парсит ISO8601 `timestamp` и возвращает unix seconds. Ошибки дают `0`.

### `warning_sources(entries)`

Параметры:

- `entries` - список warning/error entries.

Собирает unique non-empty source names, fallback source - `"ffmpeg"`.

## Limit/message helpers

### `normalize_limit(limit)`

Параметры:

- `limit` - integer, строка integer или другое значение.

Ограничивает limit диапазоном `1..@max_entries`. Fallback -
`@default_limit`.

### `truncate_message(message)`

Параметры:

- `message` - log message binary.

Ограничивает message `@max_message_bytes`, добавляя `...` при truncation.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
