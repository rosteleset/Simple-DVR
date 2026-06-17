# `SesameDvr.Camera.FFmpegStartGate`

Файл: `lib/sesame_dvr/camera/ffmpeg_start_gate.ex`

GenServer-gate для ограничения волны одновременных стартов FFmpeg ingest. Caller
запрашивает слот, ждёт сообщение `{:ffmpeg_start_gate_granted, ref}` и затем
освобождает слот через `release/2`. Если gate process не запущен, слот
выдаётся immediately, чтобы старт камер не зависел от optional limiter.

## Публичные функции

### `start_link(opts \\ [])`

Параметры:

- `opts` - GenServer options. Поддерживает `:name` и `:max_concurrent`.

Стартует gate process. По умолчанию регистрируется как сам модуль.

### `request(camera_name, caller \\ self(), server \\ __MODULE__)`

Параметры:

- `camera_name` - technical camera name, используется как контекст запроса.
- `caller` - pid процесса, которому надо отправить grant message.
- `server` - имя/pid gate process.

Создаёт unique `ref` и ставит request в gate. Если server доступен, отправляет
cast `{:request, caller, ref, camera_name}`. Если server недоступен, сразу
посылает caller-у grant message. Возвращает `ref`.

### `release(ref, server \\ __MODULE__)`

Параметры:

- `ref` - reference, полученный из `request/3`.
- `server` - имя/pid gate process.

Освобождает занятый слот. Для не-reference значений no-op.

### `cancel(ref)`

Параметры:

- `ref` - reference request-а.

Alias для `release/1`: убирает request из active или queued state.

## GenServer callbacks

### `init(opts)`

Параметры:

- `opts` - options из `start_link/1`.

Инициализирует state: `max_concurrent`, FIFO queue, set активных refs и
monitors. Значение `max_concurrent` берётся из `opts[:max_concurrent]`, затем
из `SESAME_DVR_FFMPEG_START_CONCURRENCY`, затем из app env
`:ffmpeg_start_concurrency`, затем default `32`.

### `handle_cast({:request, caller, ref, camera_name}, state)`

Параметры:

- `caller` - pid requester-а.
- `ref` - request reference.
- `camera_name` - technical camera name, сейчас не используется в логике.
- `state` - current gate state.

Мониторит caller, кладёт request в FIFO queue и пытается выдать свободные
слоты.

### `handle_cast({:release, ref}, state)`

Параметры:

- `ref` - request reference.
- `state` - current gate state.

Освобождает ref из active/queued state, снимает monitor и выдаёт следующий
свободный слот.

### `handle_cast(message, state)`

Параметры:

- `message` - любой неподдержанный cast.
- `state` - current gate state.

Игнорирует неизвестные cast-сообщения.

### `handle_info({:DOWN, monitor, :process, pid, reason}, state)`

Параметры:

- `monitor` - monitor reference caller process.
- `pid` - pid завершившегося caller-а.
- `reason` - причина завершения.
- `state` - current gate state.

Если caller умер, освобождает связанные refs и продолжает выдавать очередь.

### `handle_info(message, state)`

Параметры:

- `message` - любое другое info-сообщение.
- `state` - current gate state.

Игнорирует неизвестные info-сообщения.

## Internal helpers

### `enqueue_request(state, caller, ref)`

Параметры:

- `state` - current gate state.
- `caller` - pid requester-а.
- `ref` - request reference.

Добавляет `{caller, ref}` в конец FIFO queue.

### `grant_available_slots(state)`

Параметры:

- `state` - current gate state.

Пока active count меньше `max_concurrent`, достаёт queue head и отправляет
живому caller-у `{:ffmpeg_start_gate_granted, ref}`. Мёртвые caller-ы
пропускает и освобождает.

### `release_ref(state, ref)`

Параметры:

- `state` - current gate state.
- `ref` - request reference.

Удаляет ref из active set и queue, а также снимает monitor.

### `release_monitor(state, ref)`

Параметры:

- `state` - current gate state.
- `ref` - request reference.

Достаёт monitor для ref из state, вызывает `Process.demonitor/2` с `:flush`.

### `drop_queued_ref(queue, ref)`

Параметры:

- `queue` - `:queue` pending requests.
- `ref` - request reference.

Удаляет все pending entries с указанным ref.

### `option_int(opts, key, default, min)`

Параметры:

- `opts` - keyword options.
- `key` - option key.
- `default` - default value.
- `min` - минимально допустимое значение.

Читает integer/float option, приводит float к integer и применяет нижнюю
границу.

### `env_int(name)`

Параметры:

- `name` - имя environment variable.

Парсит env variable как integer. Возвращает `nil`, если переменная не задана
или содержит нецелое значение.

### `server_pid(server)`

Параметры:

- `server` - pid, atom name или другое значение.

Возвращает pid server-а: для pid возвращает его, для atom делает
`Process.whereis/1`, для остальных значений возвращает `nil`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
