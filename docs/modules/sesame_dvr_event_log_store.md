# `SesameDvr.EventLogStore`

Файл: `lib/sesame_dvr/event_log_store.ex`

Bounded in-memory GenServer для системного event log, который читают admin
UI/API. Хранит последние события с sequence/timestamp, ограничивает размер по
количеству и байтам, поддерживает throttled append.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - параметры child spec; в текущей реализации не используются.

Запускает GenServer под именем `SesameDvr.EventLogStore`. Initial state:
`seq: 0`, пустой список entries, `bytes: 0`, пустой throttle map. GenServer
уходит в hibernate после `5000` ms бездействия.

### `append(level, message, meta \\ %{})`

Параметры:

- `level` - atom или binary level события.
- `message` - binary сообщение.
- `meta` - map метаданных, по умолчанию `%{}`.

Если event log включён через `SesameDvr.event_log_store_enabled?/0`, асинхронно
добавляет событие. Ошибка выхода GenServer игнорируется; функция всегда
возвращает `:ok`.

### `append_throttled(level, message, throttle_key, throttle_ms)`

Параметры:

- `level` - atom или binary level события.
- `message` - binary сообщение.
- `throttle_key` - ключ throttling.
- `throttle_ms` - минимальный интервал между событиями с тем же ключом.

Shortcut для `append_throttled/5` с пустыми метаданными.

### `append_throttled(level, message, meta, throttle_key, throttle_ms)`

Параметры:

- `level` - atom или binary level события.
- `message` - binary сообщение.
- `meta` - map метаданных.
- `throttle_key` - ключ throttling.
- `throttle_ms` - минимальный интервал в миллисекундах.

Если store включён, отправляет GenServer cast с готовым entry и
нормализованным throttle interval. Повторное событие с тем же ключом в пределах
interval не добавляется.

### `list(limit \\ @default_limit)`

Параметры:

- `limit` - integer или binary limit, по умолчанию `300`.

Возвращает последние события в chronological order. Если store выключен или
недоступен, возвращает `[]`.

### `clear()`

Параметры: нет.

Асинхронно очищает entries, bytes и throttle state. Если store недоступен,
ошибка игнорируется. Возвращает `:ok`.

## Callback-функции

### `init(state)`

Параметры:

- `state` - initial state.

Устанавливает `Process.flag(:fullsweep_after, 10)` и переводит процесс в
hibernate.

### `handle_cast({:append, entry}, state)`

Параметры:

- `entry` - уже нормализованный event entry.
- `state` - текущий state.

Добавляет entry через `append_entry/2`.

### `handle_cast({:append_throttled, entry, throttle_key, throttle_ms}, state)`

Параметры:

- `entry` - event entry.
- `throttle_key` - ключ throttling.
- `throttle_ms` - минимальный интервал.
- `state` - текущий state.

Проверяет последнее время события по ключу. Если интервал ещё не прошёл,
оставляет state без изменений; иначе добавляет entry и обновляет throttle map.

### `handle_cast(:clear, state)`

Параметры:

- `state` - текущий state.

Очищает entries, bytes и throttle map, затем hibernate.

### `handle_call({:list, limit}, from, state)`

Параметры:

- `limit` - уже нормализованный limit.
- `from` - caller GenServer; не используется.
- `state` - текущий state.

Берёт последние `limit` entries, преобразует cells в entries и возвращает их в
chronological order.

## Внутренние функции

### `entry(level, message, meta)`

Параметры:

- `level` - atom, binary или другое значение.
- `message` - binary сообщение.
- `meta` - map или другое значение.

Нормализует metadata, level и message, собирая entry map без seq/timestamp.

### `normalize_meta(meta)`

Параметры:

- `meta` - map или другое значение.

Возвращает map metadata или `%{}`.

### `normalize_level(level)`

Параметры:

- `level` - atom, binary или другое значение.

Atom превращает в строку, binary возвращает как есть, всё остальное заменяет на
`"info"`.

### `normalize_throttle_ms(value)`

Параметры:

- `value` - ожидаемый positive integer interval.

Возвращает positive integer или дефолт `60000`.

### `normalize_limit(limit)`

Параметры:

- `limit` - binary, integer или другое значение.

Binary парсится как integer. Integer ограничивается диапазоном `1..1000`.
Невалидные значения дают дефолт `300`.

### `truncate_message(message)`

Параметры:

- `message` - binary сообщение.

Если сообщение длиннее `4000` bytes, обрезает его до `4000` bytes и добавляет
`...`.

### `append_entry(state, entry)`

Параметры:

- `state` - текущий state.
- `entry` - event entry.

Инкрементирует seq, добавляет UTC timestamp, считает размер serialized term,
кладёт entry в начало списка и применяет `trim_entries/1`.

### `trim_throttle(throttle)`

Параметры:

- `throttle` - map throttle key -> timestamp_ms.

Если ключей больше `1000`, оставляет `1000` самых свежих.

### `trim_entries(entries)`

Параметры:

- `entries` - список cells `{entry, bytes}` или legacy entries.

Оставляет не больше `1000` entries и не больше `2_000_000` bytes суммарно, но
всегда сохраняет хотя бы самое новое событие.

### `normalize_entry_cell(cell)`

Параметры:

- `cell` - `{entry, bytes}` или legacy entry.

Возвращает `{entry, bytes}`, досчитывая размер для legacy entry.

### `entry_from_cell(cell)`

Параметры:

- `cell` - `{entry, bytes}` или legacy entry.

Возвращает сам entry.

### `term_size_bytes(term)`

Параметры:

- `term` - произвольный Erlang/Elixir term.

Сначала считает размер через `:erlang.external_size/1`. При ошибке использует
`:erts_debug.flat_size(term) * wordsize`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
