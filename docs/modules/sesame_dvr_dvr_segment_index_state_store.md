# `SesameDvr.DVR.SegmentIndexStateStore`

Файл: `lib/sesame_dvr/dvr/segment_index_state_store.ex`.

`SegmentIndexStateStore` - GenServer-владелец ETS-таблиц для sharded
`SegmentIndex`. Он хранит полное состояние segment index по ключу `camera_name`,
а рядом ведёт компактную stats-таблицу, чтобы Dashboard/API могли получать
агрегированную картину без обхода тяжёлых camera states.

Модуль используется `SegmentIndexShard`: shard читает state камеры через
`fetch/1`, после каждого callback-а `SegmentIndex` сохраняет обновлённый state
через `put/2`, а при остановке камеры удаляет запись через `delete/1`.

## Основные структуры данных

- `@table` (`SesameDvr.DVR.SegmentIndexStateStore`) - named ETS table
  `{camera_name, full_segment_index_state}`.
- `@stats_table` (`SesameDvr.DVR.SegmentIndexStateStore.Stats`) - named ETS
  table `{camera_name, compact_stats}`.
- `compact_stats` содержит `entries`, `pending_segment_paths`,
  `latest_unix_ms`, `updated_at_ms`.

Обе таблицы создаются как `:public`, `:named_table` с `read_concurrency` и
`write_concurrency`, потому что основная нагрузка идёт от shard/process read-write
paths и status/diagnostic readers.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `start_link`
Параметры: `opts \\ []`.

Запускает GenServer-владельца ETS-таблиц под именем модуля.

### `fetch`
Параметры: `camera_name when is_binary(camera_name)`.

Читает полное состояние segment index камеры из основной ETS-таблицы. Возвращает
`{:ok, state}` при найденной записи и `:error`, если state отсутствует или таблица
ещё недоступна.

### `put`
Параметры: `camera_name, state when is_binary(camera_name) and is_map(state)`.

Атомарно для вызывающего path обновляет две ETS-записи: полное состояние камеры в
`@table` и компактный snapshot статистики в `@stats_table`. Возвращает `:ok`.

### `delete`
Параметры: `camera_name when is_binary(camera_name)`.

Удаляет камеру из обеих ETS-таблиц: full state и compact stats. Используется при
stop/unload segment index камеры.

### `exists?`
Параметры: `camera_name when is_binary(camera_name)`.

Проверяет наличие записи камеры в основной ETS-таблице через `:ets.member/2`.
Если таблица ещё не создана, ловит `ArgumentError` и возвращает `false`.

### `camera_names`
Параметры: нет.

Возвращает список всех camera names, для которых сейчас есть full state. При
недоступной ETS-таблице возвращает пустой список.

### `stats`
Параметры: нет.

Строит агрегированный diagnostic snapshot по всем segment index states:

- число камер и total/avg/p95/max entries;
- total/avg/p95/max pending segment paths;
- latest lag avg/p95/max по камерам с известным latest segment timestamp;
- память ETS-таблиц;
- число настроенных и реально running shard-ов;
- суммарные/max message queue и process memory shard-процессов.

При недоступных таблицах или падении introspection возвращает
`%{status: "unavailable"}`.

### `init`
Параметры: `_opts`.

Создаёт две named ETS-таблицы: основную state table и stats table, затем
инициализирует пустой GenServer state.

### `table_lookup`
Параметры: `camera_name`.

Защищённая оболочка над `:ets.lookup(@table, camera_name)`. Если таблица ещё не
создана или была удалена, возвращает пустой список вместо исключения.

### `compact_stats`
Параметры: `state`.

Из полного state камеры строит маленький stats map для дешёвой агрегации:
количество entries, размер `pending_segment_paths`, timestamp latest segment и
время обновления snapshot-а.

### `positive_int`
Параметры:

- `value when is_integer(value) and value > 0`;
- `_value`.

Нормализует числовые поля stats: положительные integers оставляет как есть,
остальное превращает в `0`.

### `map_size_or_zero`
Параметры:

- `value when is_map(value)`;
- `_value`.

Возвращает размер map или `0`, если значение не является map. Используется для
`pending_segment_paths`.

### `latest_unix_ms`
Параметры:

- `%{unix_ms: unix_ms} when is_integer(unix_ms) and unix_ms > 0`;
- `%{unix: unix} when is_integer(unix) and unix > 0`;
- `_entry`.

Достаёт timestamp latest segment в миллисекундах. Поддерживает записи с
`unix_ms` и legacy/alternate записи с `unix` в секундах.

### `latest_lag_ms`
Параметры:

- `%{latest_unix_ms: unix_ms} when is_integer(unix_ms) and unix_ms > 0`;
- `_stats`.

Считает отставание latest segment от текущего system time в миллисекундах. Для
stats без latest timestamp возвращает `nil`, чтобы такие камеры не входили в
sample.

### `table_memory_bytes`
Параметры: `table`.

Читает `:ets.info(table, :memory)` и переводит количество machine words в bytes
через `:erlang.system_info(:wordsize)`. При недоступной таблице возвращает `0`.

### `shard_process_stats`
Параметры: нет.

Обходит ожидаемые имена shard-процессов от `0` до
`SesameDvr.segment_index_shards() - 1`, собирает `message_queue_len` и `memory`
через `Process.info/2` и агрегирует running count, total/max queue и total/max
memory.

### `shard_name`
Параметры:

- `0`;
- `index`.

Возвращает registered name shard-а, совпадающий с `SegmentIndexShard.shard_name/1`:
основной модуль для `0` и atom `:"SesameDvr.DVR.SegmentIndexShard.N"` для
остальных shard-ов.

### `avg`
Параметры:

- `[]`;
- `values`.

Считает arithmetic mean для списка чисел. Для пустого списка возвращает `nil`,
чтобы status payload явно показывал отсутствие sample.

### `max_value`
Параметры:

- `[]`;
- `values`.

Возвращает максимум списка или `nil` для пустого списка.

### `percentile`
Параметры:

- `[], _ratio`;
- `values, ratio`.

Сортирует значения и берёт элемент на позиции `ceil(length * ratio) - 1`.
Используется для p95 entries/pending/latest lag.
