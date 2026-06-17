# `SesameDvr.Camera.AsyncStopper`

Файл: `lib/sesame_dvr/camera/async_stopper.ex`

GenServer для асинхронной остановки runtime камер. Используется быстрым
stop-request path: UI/API может быстро поставить камеры в stopped state, а
фактический `Manager.stop_runtime/1` выполняется пачками через
`BulkTaskSupervisor`.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Стартует singleton GenServer под именем модуля.

### `request(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Ставит камеру в pending async stop queue. Если `AsyncStopper` не запущен,
возвращает `{:error, :not_started}`. Дубликаты pending/active requests по той
же камере схлопываются.

### `stats()`

Параметры: нет.

Возвращает lightweight snapshot: `running`, `pending`, `active`, `completed`,
`failures`, `maxConcurrency`. Если GenServer недоступен или не отвечает,
возвращает безопасный fallback с `running: false`.

## GenServer callbacks

### `init(opts)`

Параметры:

- `opts` - startup options, сейчас не используются.

Инициализирует FIFO queue, sets для pending/active камер и counters
`completed`/`failures`.

### `handle_call(:stats, from, state)`

Параметры:

- `from` - caller metadata.
- `state` - current stopper state.

Возвращает текущую статистику очереди и active workers.

### `handle_cast({:request, camera_name}, state)`

Параметры:

- `camera_name` - technical camera name.
- `state` - current stopper state.

Если камера не стоит в pending/active, добавляет её в queue, затем вызывает
`drain/1`, чтобы запустить доступные workers.

### `handle_info({ref, result}, state)`

Параметры:

- `ref` - task reference.
- `result` - результат task.
- `state` - current stopper state.

Обрабатывает успешное завершение worker task, снимает monitor, обновляет
counters и запускает следующие pending tasks.

### `handle_info({:DOWN, ref, :process, pid, reason}, state)`

Параметры:

- `ref` - task monitor reference.
- `pid` - pid завершившегося task process.
- `reason` - причина завершения.
- `state` - current stopper state.

Обрабатывает падение worker task как error result и продолжает drain.

### `handle_info(message, state)`

Параметры:

- `message` - любое другое info-сообщение.
- `state` - current stopper state.

Игнорирует неизвестные info-сообщения.

## Internal helpers

### `drain(state)`

Параметры:

- `state` - current stopper state.

Пока active workers меньше `max_concurrency/0`, достаёт камеры из FIFO queue и
запускает worker task. Если task supervisor недоступен, request считается
failure, и drain продолжает обработку следующих камер.

### `start_worker(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Стартует `Task.Supervisor.async_nolink/2` в `SesameDvr.BulkTaskSupervisor`.
Worker проверяет `RuntimeState.get(camera_name)`: если state всё ещё
`:stopped`, вызывает `Manager.stop_runtime/1`, иначе возвращает `:skipped`.

### `finish_worker(ref, result, state)`

Параметры:

- `ref` - task reference.
- `result` - результат task или error tuple.
- `state` - current stopper state.

Удаляет worker из active map/set и обновляет finished counters.

### `update_finished_counter(state, result)`

Параметры:

- `state` - current stopper state.
- `result` - результат worker-а.

Увеличивает `completed` для `:ok` и прочих non-error results, увеличивает
`failures` для `{:error, reason}`.

### `max_concurrency()`

Параметры: нет.

Читает runtime/app env настройку `:stream_async_stop_concurrency` через
`RuntimeEnv.app_env_int/3`. Default - `20`, минимум - `1`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
