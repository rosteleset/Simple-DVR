# `SesameDvr.Camera.FFprobeStore`

Файл: `lib/sesame_dvr/camera/ffprobe_store.ex`

GenServer cache результатов `ffprobe` и runtime media metadata. Отвечает за
reservation probe-задач, ограничение частоты/параллельности, хранение текущего
результата по камере, summary для UI/API и durable cache-файл с debounce
persist.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Стартует singleton GenServer под именем модуля.

### `reserve(camera_name, source, min_interval_ms)`

Параметры:

- `camera_name` - technical camera name.
- `source` - source URL/identifier probe-а.
- `min_interval_ms` - минимальный интервал между probe runs для той же камеры.

Делегирует в `reserve/4` с `max_concurrency: :infinity`.

### `reserve(camera_name, source, min_interval_ms, max_concurrency)`

Параметры:

- `camera_name` - technical camera name.
- `source` - source URL/identifier.
- `min_interval_ms` - минимальный интервал повторного probe.
- `max_concurrency` - положительный integer или `:infinity`.

Синхронно резервирует probe slot. Возвращает `:ok` или
`{:skip, :running | :recent | :busy}`.

### `put(camera_name, info)`

Параметры:

- `camera_name` - technical camera name.
- `info` - ffprobe result map.

Принудительно кладёт info в cache, помечает probe not running и persist-ит.

### `complete(camera_name, source, info)`

Параметры:

- `camera_name` - technical camera name.
- `source` - source, для которого завершился probe.
- `info` - ffprobe result map.

Завершает ранее зарезервированный probe, если entry пустой или source совпадает
с running entry. При source mismatch ничего не перетирает.

### `put_runtime_metadata(camera_name, source, metadata)`

Параметры:

- `camera_name` - technical camera name.
- `source` - source runtime stream.
- `metadata` - metadata от runtime/native producer.

Пробует построить ffprobe-like info из runtime metadata. Возвращает
`:unavailable`, `:current` или `:stored`. Persist откладывается через debounce.

### `cancel(camera_name, source)`

Параметры:

- `camera_name` - technical camera name.
- `source` - source отменяемого probe.

Если текущий running entry относится к этому source, снимает флаг `running`.

### `get(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Возвращает raw cached info или `nil`.

### `get_current(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает info только если cached source актуален для текущей камеры.

### `summary(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Возвращает compact summary cached info без проверки source на актуальность.

### `summary_current(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает compact summary только для актуального cached source.

### `summaries(camera_names)`

Параметры:

- `camera_names` - список camera names.

Batch helper: возвращает map `camera_name => summary | nil`.

### `summaries_current(cameras)`

Параметры:

- `cameras` - список `%SesameDvr.Config.Camera{}`.

Batch helper: возвращает summaries только для актуальных sources.

### `clear(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Удаляет entry камеры из cache и сразу persist-ит.

## GenServer callbacks

### `init(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Читает `SesameDvr.ffprobe_cache_path/0`, загружает entries с диска и
инициализирует state.

### `handle_call(request, from, state)`

Параметры:

- `request` - один из публичных sync API requests.
- `from` - caller metadata.
- `state` - current store state.

Обрабатывает reserve/put/complete/runtime metadata/cancel/get/summary/clear.
Для reserve чистит stale running entries, проверяет duplicate running, recent
completed probe и global max concurrency.

### `handle_info(:persist_entries, state)`

Параметры:

- `state` - current store state.

Выполняет отложенный persist cache-файла и сбрасывает `persist_timer`/`dirty`.

## State mutation and persistence

### `put_entry(state, camera_name, entry, opts \\ [])`

Параметры:

- `state` - current store state.
- `camera_name` - technical camera name.
- `entry` - normalized cache entry.
- `opts` - options, сейчас `:persist?`.

Кладёт entry в state. `persist?: true` пишет сразу, `:deferred` ставит debounce
timer, `false` меняет только память.

### `persist_now(state)`

Параметры:

- `state` - current store state.

Отменяет pending timer, пишет entries на диск и сбрасывает dirty flags.

### `schedule_persist(state)`

Параметры:

- `state` - current store state.

Если timer ещё не стоит, ставит `:persist_entries` через debounce interval.
Если стоит, только помечает state dirty.

### `load_entries(path)`

Параметры:

- `path` - путь cache-файла.

Читает JSON cache. Поддерживает current format `%{"entries" => entries}` и
legacy format `camera_name => info`. Ошибки read/decode логирует и возвращает
пустой map.

### `persist_entries(state)`

Параметры:

- `state` - map с `:entries` и `:path`.

Фильтрует entries без info, serializes payload с version, пишет tmp file и
атомарно rename-ит его на cache path. Ошибки логирует, tmp удаляет.

### `normalize_entry(entry)`

Параметры:

- `entry` - decoded JSON entry map или другое значение.

Нормализует persisted entry в runtime map с `:source`, `:info`, `running:
false`, `completed_at_ms`. Unsupported value даёт `%{}`.

### `drop_nil_entry_fields(entry)`

Параметры:

- `entry` - entry map.

Удаляет поля со значением `nil`.

### `serializable_entry(entry)`

Параметры:

- `entry` - runtime cache entry.

Готовит persisted JSON entry с `source` и `info`.

### `normalize_info(info)`

Параметры:

- `info` - ffprobe/runtime info map.

Оставляет только whitelisted top-level keys и поддерживает atom/string ключи.
Unsupported value даёт `nil`.

### `info_value(info, key)`

Параметры:

- `info` - info map.
- `key` - atom key.

Возвращает значение по atom key или string key.

### `map_key(map, key)`

Параметры:

- `map` - map.
- `key` - string key.

Возвращает значение по string key или atom key, созданному из строки.

### `string_key(map, key)`

Параметры:

- `map` - map.
- `key` - string key.

Возвращает значение key только если оно binary.

## Reservation helpers

### `max_concurrency_reached?(state, max_concurrency)`

Параметры:

- `state` - current store state.
- `max_concurrency` - positive integer или `:infinity`.

Проверяет, достигнут ли global лимит running probes.

### `running_count(state)`

Параметры:

- `state` - current store state.

Считает entries с `running: true`.

### `clear_stale_running(state, now_ms)`

Параметры:

- `state` - current store state.
- `now_ms` - monotonic time ms.

Снимает `running` с entries, которые считаются stale.

### `stale_running?(entry, now_ms)`

Параметры:

- `entry` - cache entry.
- `now_ms` - monotonic time ms.

Возвращает true для running entry старше `@running_stale_ms` или running entry
без корректного `started_at_ms`.

### `recent?(completed_at_ms, now_ms, min_interval_ms)`

Параметры:

- `completed_at_ms` - monotonic completion time или nil.
- `now_ms` - current monotonic time.
- `min_interval_ms` - минимальный интервал.

Возвращает true, если completed probe ещё слишком свежий.

## Current-source helpers

### `current_info(entry, camera)`

Параметры:

- `entry` - cache entry.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает info, если entry без source legacy-compatible или source актуален для
камеры; иначе `nil`.

### `current_info_sufficient?(entry, source)`

Параметры:

- `entry` - cache entry.
- `source` - source runtime metadata.

Проверяет, что cached info относится к source и уже содержит ok video summary с
codec/width/height.

### `same_probe?(entry, source)`

Параметры:

- `entry` - cache entry.
- `source` - source string.

Сравнивает entry source с source.

### `current_probe?(entry, camera)`

Параметры:

- `entry` - cache entry.
- `camera` - `%SesameDvr.Config.Camera{}`.

Проверяет, входит ли entry source в список current sources камеры.

### `current_sources(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Для обычной камеры возвращает `[camera.source]`. Для push-камеры также
добавляет pull URL и `push://name`.

### `maybe_prepend_source(sources, source)`

Параметры:

- `sources` - список source aliases.
- `source` - optional primary source.

Добавляет source в начало, если это binary.

## Runtime metadata normalization

### `runtime_metadata_info(source, metadata)`

Параметры:

- `source` - source string.
- `metadata` - runtime/native metadata map.

Строит ffprobe-like ok info из runtime streams/format, если среди streams есть
video stream с codec name.

### `normalize_runtime_streams(streams)`

Параметры:

- `streams` - runtime stream list.

Фильтрует maps, нормализует каждый stream и отбрасывает пустые stream maps.

### `normalize_runtime_stream(stream)`

Параметры:

- `stream` - runtime stream map.

Перекладывает известные atom/string fields в ffprobe-like string keys:
codec/type/profile/level/resolution/fps/bitrate/sample rate.

### `normalize_runtime_format(format)`

Параметры:

- `format` - runtime format map.

Оставляет только `bit_rate`, если он приводится к integer.

### `runtime_video_stream?(streams)`

Параметры:

- `streams` - normalized runtime streams.

Возвращает true, если есть video stream с непустым codec name.

### `first_map_value(map, keys)`

Параметры:

- `map` - source map.
- `keys` - список atom/string keys.

Возвращает первое найденное значение по keys.

### `map_value(map, atom_key, string_key)`

Параметры:

- `map` - source map.
- `atom_key` - atom key.
- `string_key` - string key.

Читает значение по atom или string key.

### `integer_value(value)`

Параметры:

- `value` - integer/string/другое значение.

Возвращает integer или `nil`.

### `binary_value(value)`

Параметры:

- `value` - binary/другое значение.

Trim-ит binary и возвращает непустую строку или `nil`.

## Summary helpers

### `summarize_info(info)`

Параметры:

- `info` - normalized info map или nil.

Для error возвращает compact error summary. Для ok вытаскивает video/audio
codec, resolution, FPS и bitrate. Unsupported/nil даёт `nil`.

### `find_stream(streams, codec_type)`

Параметры:

- `streams` - list streams.
- `codec_type` - `"video"` или `"audio"`.

Возвращает первый stream с нужным codec type.

### `stream_codec(stream)`

Параметры:

- `stream` - stream map или nil.

Возвращает непустой `codec_name`.

### `stream_int(stream, key)`

Параметры:

- `stream` - stream map или nil.
- `key` - string field name.

Возвращает integer value stream field.

### `stream_fps(stream)`

Параметры:

- `stream` - stream map или nil.

Парсит `avg_frame_rate` через `parse_ratio/1`.

### `bitrate(format, streams)`

Параметры:

- `format` - format map.
- `streams` - stream list.

Возвращает format bitrate или сумму bitrates streams.

### `stream_bitrate(streams)`

Параметры:

- `streams` - stream list.

Суммирует integer `bit_rate` по streams.

### `parse_int(value)`

Параметры:

- `value` - integer/string/другое значение.

Парсит integer или возвращает `nil`.

### `parse_ratio(value)`

Параметры:

- `value` - строка вида `num/den` или число строкой.

Возвращает float ratio/FPS, округлённый до 2 знаков, или `nil`.

### `blank_to_nil(value)`

Параметры:

- `value` - любое значение.

Преобразует `nil` и пустую строку в `nil`, остальное возвращает как есть.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
