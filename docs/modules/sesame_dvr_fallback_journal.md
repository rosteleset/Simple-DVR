# `SesameDvr.FallbackJournal`

Файл: `lib/sesame_dvr/fallback_journal.ex`

Лёгкий helper для записи fallback/diagnostic событий в `EventLogStore`.
Дополнительно умеет делать безопасный snapshot состояния process, чтобы
зафиксировать контекст деградации без падения вызывающего кода.

## Публичные функции

### `process_snapshot(pid)`

Параметры:

- `pid` - PID процесса или другое значение.

Если передан PID, безопасно читает часть `Process.info/2`: registered name,
queue length, current function, status, memory, reductions и initial call.
Возвращает map с отфильтрованными `nil` значениями. Если передано не-PID
значение, возвращает `%{alive: false}`.

### `record(event, message, meta \\ %{}, opts \\ [])`

Параметры:

- `event` - atom, binary или произвольный term имени события.
- `message` - binary сообщение.
- `meta` - map метаданных, по умолчанию `%{}`.
- `opts` - keyword options.

Нормализует event name, добавляет `:event` и default `source: "fallback"` в
metadata, удаляет `nil` значения и пишет warning через
`EventLogStore.append_throttled/5`.

Поддерживаемые options:

- `:key` - throttle key; по умолчанию `{SesameDvr.FallbackJournal, event_name}`.
- `:throttle_ms` - throttle interval; по умолчанию `60000`.

## Внутренние функции

### `event_name(event)`

Параметры:

- `event` - atom, binary или произвольный term.

Atom превращает в строку, binary возвращает как есть, остальные значения
форматирует через `inspect/1`.

### `process_info(pid, keys)`

Параметры:

- `pid` - PID процесса.
- `keys` - список ключей `Process.info/2`.

Возвращает map process info. Ошибки и exits преобразуются в `%{}`.

### `info_value(info, key)`

Параметры:

- `info` - map process info или другое значение.
- `key` - ключ поля.

Возвращает `Map.get(info, key)` для map или `nil`.

### `format_registered_name(name)`

Параметры:

- `name` - registered name из process info.

Пустой список и `nil` превращает в `nil`, atom - в строку, остальные значения
форматирует через `inspect/1`.

### `format_term(term)`

Параметры:

- `term` - произвольный term.

`nil` оставляет как `nil`, остальные значения форматирует через `inspect/1`.

### `normalize_meta(meta)`

Параметры:

- `meta` - map или другое значение.

Возвращает map metadata или `%{}`.

### `drop_nil_values(meta)`

Параметры:

- `meta` - map metadata.

Удаляет пары, где value равен `nil`, и возвращает новый map.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
