# `SesameDvr.Ingest.NativeThreadWatchdog`

Файл: `lib/sesame_dvr/ingest/native_thread_watchdog.ex`

GenServer, который периодически сравнивает список native FFmpeg ingest threads с
runtime state камер. Если native thread больше не принадлежит running
`ffmpeg_nif` камере, watchdog считает его orphan, после grace period просит
native side остановить thread, а при долгом зависании пишет escalation event.

## Публичные функции

### `start_link(opts \\ [])`

Параметры:

- `opts` - keyword options для тестов/настройки интервалов и injected функций.

Стартует singleton GenServer под именем модуля.

### `check_once(state, opts \\ [])`

Параметры:

- `state` - state map, содержащий `:orphans`.
- `opts` - keyword options: `:now_ms`, `:threads_fun`,
  `:expected_thread_ids_fun`, `:stop_fun`, `:log_fun`, интервалы grace/retry.

Выполняет один watchdog pass: получает текущие native threads, вычитает ожидаемые
thread ids из runtime state, логирует исчезнувшие orphans, обновляет orphan
state, запускает stop request или escalation при необходимости. Возвращает новый
state.

## GenServer callbacks

### `init(opts)`

Параметры:

- `opts` - keyword options.

Планирует первый `:check` и инициализирует state `%{orphans: %{}, opts: opts}`.

### `handle_info(:check, state)`

Параметры:

- `:check` - periodic watchdog tick.
- `state` - current GenServer state.

Запускает `check_once/2`, сохраняет opts обратно в state, планирует следующий
tick и возвращает `{:noreply, next_state}`.

## Thread discovery helpers

### `current_threads(opts)`

Параметры:

- `opts` - keyword options, может содержать `:threads_fun`.

Вызывает injected `threads_fun` или `FFmpegIngest.ingest_threads/0`, приводит
результат к списку normalized thread maps. Ошибки/exit дают пустой список.

### `normalize_thread(thread)`

Параметры:

- `thread` - raw thread map или другое значение.

Из raw native thread map вытаскивает положительный `nativeThreadId`,
`cameraName`, `nativeThreadName` и `status`. Некорректные записи отбрасывает.

### `expected_thread_ids(opts)`

Параметры:

- `opts` - keyword options, может содержать `:expected_thread_ids_fun`.

Возвращает `MapSet` thread ids, которые должны существовать по runtime state.
Ошибки/exit дают пустой set.

### `expected_runtime_thread_ids()`

Параметры: нет.

Берёт config и `RuntimeState.runtime_statuses/1`, затем собирает native thread ids
только для running камер с `ingest_producer == "ffmpeg_nif"`.

## Orphan state helpers

### `new_orphan(thread, now_ms)`

Параметры:

- `thread` - normalized native thread map.
- `now_ms` - current monotonic time ms.

Создаёт state записи orphan thread: first seen timestamp, stop attempt fields,
escalation flag, camera/thread name и status.

### `update_orphan_thread(orphan, thread)`

Параметры:

- `orphan` - существующая orphan state map.
- `thread` - текущая normalized thread map.

Обновляет mutable поля orphan: camera name, native thread name и status.

### `maybe_request_stop(orphan, now_ms, opts)`

Параметры:

- `orphan` - orphan state map.
- `now_ms` - current monotonic time ms.
- `opts` - keyword options с `:orphan_grace_ms`, `:stop_retry_ms`, `:stop_fun`,
  `:log_fun`.

Если orphan моложе grace или недавно уже была попытка stop, возвращает orphan
без изменений. Иначе вызывает `stop_orphan_thread/2`, увеличивает counters,
записывает первый/последний stop attempt timestamps и логирует первый/ошибочный
stop request.

### `stop_orphan_thread(native_thread_id, opts)`

Параметры:

- `native_thread_id` - native ingest thread id.
- `opts` - keyword options, может содержать `:stop_fun`.

Вызывает injected `stop_fun` или `FFmpegIngest.stop_ingest_thread/1`. Exceptions
и exits превращает в `{:error, reason}`.

### `maybe_escalate(orphan, now_ms, opts)`

Параметры:

- `orphan` - orphan state map.
- `now_ms` - current monotonic time ms.
- `opts` - keyword options с `:escalation_ms` и `:log_fun`.

Если после первой stop attempt прошло больше escalation interval и orphan всё
ещё жив, пишет error event с рекомендацией restart service и помечает orphan как
`escalated: true`.

### `maybe_log_orphan_exited(orphan, opts)`

Параметры:

- `orphan` - orphan state map.
- `opts` - keyword options с `:log_fun`.

Если orphan ранее получал stop attempts и исчез из текущего списка threads,
пишет info event `orphan_native_ffmpeg_thread_exited`.

### `orphan_label(orphan)`

Параметры:

- `orphan` - orphan state map.

Возвращает человекочитаемый label: camera name, native thread name или
`tid=<id>`.

### `orphan_metadata(orphan, extra)`

Параметры:

- `orphan` - orphan state map.
- `extra` - дополнительные поля события.

Формирует metadata map для event log: source, camera, nativeThreadId/name,
status, firstSeenMs, stopAttempts и extra fields.

## Logging and formatting

### `log_event(level, message, metadata, opts)`

Параметры:

- `level` - event level atom.
- `message` - текст события.
- `metadata` - event metadata map.
- `opts` - keyword options, может содержать `:log_fun`.

Пишет событие через injected `log_fun` или `EventLogStore.append/3`. Ошибки
логирования подавляет.

### `stop_result_text(result)`

Параметры:

- `result` - результат stop call.

Форматирует `:ok`, `{:error, reason}` или произвольный результат в строку для
metadata.

### `get_value(map, key)`

Параметры:

- `map` - source map.
- `key` - atom key.

Читает значение по atom key или string key.

### `schedule_check(delay_ms)`

Параметры:

- `delay_ms` - задержка до следующего watchdog tick.

Планирует сообщение `:check` текущему GenServer process.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
