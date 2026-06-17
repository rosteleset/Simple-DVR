# `SesameDvr.DVR.SegmentIndexShard`

Файл: `lib/sesame_dvr/dvr/segment_index_shard.ex`.

`SegmentIndexShard` - sharded GenServer-обёртка над логикой
`SesameDvr.DVR.SegmentIndex`. Вместо отдельного процесса на каждую камеру модуль
разносит камеры по фиксированному числу shard-процессов, хранит per-camera state в
`SegmentIndexStateStore` и проксирует `handle_call`/`handle_cast`/`handle_info`
самого `SegmentIndex`.

Shard `0` стартует как основной процесс с именем модуля и, если настроено больше
одного shard-а, поднимает auxiliary shards `SesameDvr.DVR.SegmentIndexShard.N`.
Выбор shard-а делается через `:erlang.phash2(camera_name, shard_count)`, поэтому
одна камера всегда обслуживается одним и тем же shard-процессом.

## Основные структуры данных

- `state.shard_index` - номер текущего shard-а.
- `state.shard_count` - общее число shard-ов из runtime/app env.
- `state.auxiliary_shards` - PID-ы auxiliary shards, которые держит основной
  shard `0`.
- `SegmentIndexStateStore` - внешний ETS/state store, где лежит состояние каждой
  камеры; shard только fetch/put/delete-ит записи.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `start_link`
Параметры: `opts \\ []`.

Запускает shard GenServer. Из `opts` читает `:shard_index`; shard `0`
регистрируется под именем `SesameDvr.DVR.SegmentIndexShard`, остальные - под
именами `SesameDvr.DVR.SegmentIndexShard.N`.

### `ensure_started`
Параметры: `%Camera{} = camera`.

Маршрутизирует запрос на shard камеры и гарантирует, что для камеры создано
состояние `SegmentIndex`. Если запись уже есть в `SegmentIndexStateStore`,
возвращает `:ok`; иначе вызывает `SegmentIndex.init/1` и кладёт полученный state в
store.

### `stop`
Параметры: `camera_name when is_binary(camera_name)`.

Отправляет в shard камеры команду удаления state из `SegmentIndexStateStore`.
Используется при остановке/удалении runtime index-а камеры.

### `call`
Параметры: `camera_name, message, timeout \\ @default_call_timeout_ms`.

Публичный synchronous proxy к per-camera `SegmentIndex.handle_call/3`. Заворачивает
payload в `{:camera_call, camera_name, message}` и отправляет его в shard,
выбранный по имени камеры.

### `cast`
Параметры: `camera_name, message`.

Публичный asynchronous proxy к per-camera `SegmentIndex.handle_cast/2`. Если state
камеры ещё не существует или shard не найден, silently возвращает `:ok`, чтобы
fire-and-forget события не валили вызывающий код.

### `pid`
Параметры: `camera_name when is_binary(camera_name)`.

Возвращает `{:ok, pid}` shard-процесса, который обслуживает камеру, только если
для камеры есть запись в `SegmentIndexStateStore`. Если state отсутствует или
shard не запущен, возвращает `:error`.

### `state_snapshot`
Параметры: `camera_name, timeout \\ @default_call_timeout_ms`.

Безопасно запрашивает `:state_snapshot` для камеры. При exit из `GenServer.call`
возвращает `:error`, чтобы diagnostic/read path не падал из-за недоступного shard.

### `shard_count`
Параметры: нет.

Читает текущее число segment-index shard-ов через `SesameDvr.segment_index_shards/0`.

### `init`
Параметры: `opts`.

Инициализирует shard state: нормализует `:shard_index` и `:shard_count`, включает
`trap_exit` для основного shard `0` и поднимает auxiliary shards, если их больше
одного.

### `handle_call`
Параметры:

- `{:ensure_started, %Camera{} = camera}, _from, state`;
- `{:stop_camera, camera_name}, _from, state`;
- `{:camera_call, camera_name, :state_snapshot}, _from, state`;
- `{:camera_call, camera_name, message}, from, state`.

Обрабатывает synchronous API shard-а. Для camera calls достаёт per-camera state из
`SegmentIndexStateStore`, вызывает соответствующий `SegmentIndex.handle_call/3`,
после чего сохраняет обновлённый camera state через `camera_callback_reply/3`.
Если state камеры отсутствует, отвечает `:error`.

### `handle_cast`
Параметры: `{:camera_cast, camera_name, message}, state`.

Обрабатывает asynchronous camera events: достаёт state камеры, вызывает
`SegmentIndex.handle_cast/2` и сохраняет обновлённый state через
`camera_callback_noreply/3`.

### `handle_info`
Параметры:

- `{:segment_index_message, camera_name, message}, state`;
- `{:EXIT, pid, reason}, %{auxiliary_shards: auxiliary_shards} = state`;
- `_message, state`.

Передаёт delayed/internal сообщения в `SegmentIndex.handle_info/2`. Для основного
shard-а также отслеживает падение auxiliary shards: если один из них завершился,
останавливает основной shard с причиной `{:auxiliary_shard_exited, pid, reason}`.
Незнакомые сообщения игнорируются.

### `call_shard`
Параметры: `camera_name, message, timeout`.

Внутренний synchronous helper: находит PID shard-а через `shard_pid/1` и вызывает
`GenServer.call/3`. Если shard не запущен, возвращает
`{:error, :segment_index_shard_not_running}`.

### `shard_pid`
Параметры: `camera_name`.

Вычисляет shard index по имени камеры, строит registered name shard-а и ищет
процесс через `Process.whereis/1`.

### `with_camera_state`
Параметры: `camera_name, shard_state, fun`.

Общий helper для cast/info paths. Если camera state найден, вызывает `fun` с этим
state; если отсутствует, возвращает `{:noreply, shard_state}` без побочных
эффектов.

### `camera_callback_reply`
Параметры:

- `{:reply, reply, camera_state, _timeout}, camera_name, shard_state`;
- `other, camera_name, shard_state`.

Нормализует результат `SegmentIndex.handle_call/3`. Ожидаемый `{:reply, ...}`
сохраняет в `SegmentIndexStateStore` и возвращает reply shard-а. Неожиданную форму
логирует как warning и отвечает `{:error, :unexpected_segment_index_reply}`.

### `camera_callback_noreply`
Параметры:

- `{:noreply, camera_state}, camera_name, shard_state`;
- `{:noreply, camera_state, _timeout}, camera_name, shard_state`;
- `{:stop, reason, camera_state}, camera_name, shard_state`;
- `other, camera_name, shard_state`.

Нормализует результаты `SegmentIndex.handle_cast/2` и `SegmentIndex.handle_info/2`.
Для обычных noreply/timeout paths сохраняет обновлённый camera state. Для
`{:stop, reason, camera_state}` сохраняет state и останавливает shard. Неожиданную
форму логирует и продолжает работу shard-а.

### `put_camera_state`
Параметры: `camera_name, camera_state when is_map(camera_state)`.

Единая точка записи per-camera state обратно в `SegmentIndexStateStore`.

### `maybe_start_auxiliary_shards`
Параметры:

- `_opts, shard_index, _shard_count when shard_index != 0`;
- `_opts, 0, shard_count when shard_count <= 1`;
- `opts, 0, shard_count`.

Стартует auxiliary shards только из основного shard `0` и только когда
`shard_count > 1`. Возвращает список PID-ов запущенных auxiliary shards; для
auxiliary shard-ов и single-shard режима возвращает пустой список.

### `shard_index`
Параметры: `camera_name, shard_count`.

Вычисляет стабильный номер shard-а для камеры через `:erlang.phash2/2`.

### `shard_name`
Параметры:

- `0`;
- `index`.

Возвращает registered name shard-а: для `0` это сам модуль, для остальных -
атом вида `:"SesameDvr.DVR.SegmentIndexShard.N"`.

### `option_int`
Параметры: `opts, key, default, min_value`.

Читает integer option из keyword list. Если значение отсутствует, не integer или
меньше `min_value`, возвращает `default`.
