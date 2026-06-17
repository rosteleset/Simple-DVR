# `SesameDvr.Ingest.ArchiveCatalogQueue`

Очередь handoff HourIndex summaries/deltas в каскад CameraIndex/VolumeIndex материализации.

- Исходник: `lib/sesame_dvr/ingest/archive_catalog_queue.ex`
- Функций/клауза: 178

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очередь handoff HourIndex summaries/deltas в каскад CameraIndex/VolumeIndex материализации. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 59: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает shard очереди catalog handoff.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 64: `def pid`

```elixir
def pid do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 68: `def pid_for_update`

```elixir
def pid_for_update(catalog_update) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `catalog_update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `catalog_update`.

### line 79: `def enqueue`

```elixir
def enqueue(catalog_updates) when is_list(catalog_updates) do
```

**Роль.** добавляет HourIndex catalog updates для последующей материализации.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 95: `def flush`

```elixir
def flush(timeout_or_opts \\ 30_000) def flush(opts) when is_list(opts) do
```

**Роль.** дожидается flush текущих catalog updates.

**Параметры.**

- `timeout_or_opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 97: `def flush`

```elixir
def flush(opts) when is_list(opts) do
```

**Роль.** дожидается flush текущих catalog updates.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 102: `def flush`

```elixir
def flush(timeout) do
```

**Роль.** дожидается flush текущих catalog updates.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 106: `def flush`

```elixir
def flush(timeout, opts) when is_list(opts) do
```

**Роль.** дожидается flush текущих catalog updates.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 129: `def request_flush`

```elixir
def request_flush do
```

**Роль.** просит очередь начать flush вне обычного таймера.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 140: `def prioritize_cameras`

```elixir
def prioritize_cameras(cameras) when is_list(cameras) do
```

**Роль.** поднимает указанные камеры в priority flush path.

**Параметры.**

- `cameras` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 160: `def stats`

```elixir
def stats(timeout_or_opts \\ 5_000) def stats(opts) when is_list(opts) do
```

**Роль.** возвращает backlog/flush/materializer handoff статистику.

**Параметры.**

- `timeout_or_opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 162: `def stats`

```elixir
def stats(opts) when is_list(opts) do
```

**Роль.** возвращает backlog/flush/materializer handoff статистику.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 167: `def stats`

```elixir
def stats(timeout) do
```

**Роль.** возвращает backlog/flush/materializer handoff статистику.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 171: `def stats`

```elixir
def stats(timeout, opts) when is_list(opts) do
```

**Роль.** возвращает backlog/flush/materializer handoff статистику.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 193: `def update_runtime`

```elixir
def update_runtime(updates, timeout \\ 5_000) when is_map(updates) do
```

**Роль.** применяет runtime tuning параметров очереди.

**Параметры.**

- `updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 222: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 351: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `reason` - причина ошибки, остановки или fallback-сценария.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 367: `def handle_cast`

```elixir
def handle_cast({:enqueue, []}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, []}` - структура очереди с pending keys/items.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 369: `def handle_cast`

```elixir
def handle_cast({:enqueue, catalog_updates}, state) when is_list(catalog_updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 378: `def handle_cast`

```elixir
def handle_cast(:request_flush, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:request_flush` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:request_flush`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 398: `def handle_cast`

```elixir
def handle_cast({:prioritize_cameras, cameras}, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:prioritize_cameras, cameras}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 410: `def handle_call`

```elixir
def handle_call(:flush, from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:flush`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 430: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 517: `def handle_call`

```elixir
def handle_call({:update_runtime, updates}, _from, state) when is_map(updates) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:update_runtime, updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 522: `def handle_info`

```elixir
def handle_info(:flush_catalog, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:flush_catalog`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 533: `def handle_info`

```elixir
def handle_info(:shrink_heap, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:shrink_heap` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:shrink_heap`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 542: `def handle_info`

```elixir
def handle_info({:catalog_flush_done, pid, result}, %{flush_task_pid: pid} = state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:catalog_flush_done, pid, result}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `%{flush_task_pid: pid}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 546: `def handle_info`

```elixir
def handle_info({:catalog_flush_done, _pid, _result}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:catalog_flush_done, _pid, _result}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 548: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, _pid, reason}, %{flush_task_ref: ref} = state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:DOWN, ref, :process, _pid, reason}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `%{flush_task_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 552: `def handle_info`

```elixir
def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:EXIT, pid, reason}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 556: `defp reply_after_flush`

```elixir
defp reply_after_flush(reply, state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `reply` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `reply`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 561: `defp noreply_after_enqueue`

```elixir
defp noreply_after_enqueue(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 571: `defp merge_catalog_updates`

```elixir
defp merge_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 579: `defp apply_runtime_updates`

```elixir
defp apply_runtime_updates(state, updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 608: `defp catalog_update_key`

```elixir
defp catalog_update_key(%{ target: %{ volume_id: volume_id, volume: %Volume{root: volume_root}, camera: camera, hour_key: hour_key, hour_path: hour_path } }) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{ target: %{ volume_id: volume_id, volume: %Volume{root: volume_root}, camera: camera, hour_key: hour_key, hour_path: hour_path } }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 620: `defp catalog_update_key`

```elixir
defp catalog_update_key(other), do: {:unknown, :erlang.phash2(other)}
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `other`.

### line 622: `defp catalog_update_camera_key`

```elixir
defp catalog_update_camera_key(%{ target: %{ volume_id: volume_id, volume: %Volume{root: volume_root}, camera: camera } }) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{ target: %{ volume_id: volume_id, volume: %Volume{root: volume_root}, camera: camera } }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 632: `defp catalog_update_camera_key`

```elixir
defp catalog_update_camera_key(%{target: %{volume_id: volume_id, camera: camera}}), do: {volume_id, camera}
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{target: %{volume_id: volume_id, camera: camera}}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 635: `defp catalog_update_camera_key`

```elixir
defp catalog_update_camera_key(other), do: {:unknown, :erlang.phash2(other)}
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `other`.

### line 637: `defp catalog_update_camera_name`

```elixir
defp catalog_update_camera_name(%{target: %{camera: camera}}) when is_binary(camera), do: camera
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{target: %{camera: camera}}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 640: `defp catalog_update_camera_name`

```elixir
defp catalog_update_camera_name(_other), do: nil
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_other`.

### line 642: `defp catalog_camera_key_name`

```elixir
defp catalog_camera_key_name({_volume_id, _volume_root, camera}) when is_binary(camera), do: camera
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `{_volume_id, _volume_root, camera}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 645: `defp catalog_camera_key_name`

```elixir
defp catalog_camera_key_name({_volume_id, camera}) when is_binary(camera), do: camera
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `{_volume_id, camera}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 646: `defp catalog_camera_key_name`

```elixir
defp catalog_camera_key_name(_camera_key), do: nil
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `camera_key` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 648: `defp split_catalog_updates_for_flush`

```elixir
defp split_catalog_updates_for_flush(state, catalog_updates) when is_map(catalog_updates) do
```

**Роль.** выбирает ограниченный slice updates для flush.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 697: `defp split_catalog_updates_for_camera_keys`

```elixir
defp split_catalog_updates_for_camera_keys( catalog_updates, camera_keys, selected_camera_keys, priority_flush?, priority_camera_names ) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `selected_camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `priority_flush?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `priority_flush?`.
- `priority_camera_names` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 726: `defp catalog_updates_camera_count`

```elixir
defp catalog_updates_camera_count(catalog_updates) when is_map(catalog_updates) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 732: `defp catalog_updates_camera_count`

```elixir
defp catalog_updates_camera_count(_catalog_updates), do: 0
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 734: `defp catalog_updates_camera_keys`

```elixir
defp catalog_updates_camera_keys(catalog_updates) when is_map(catalog_updates) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 742: `defp priority_catalog_camera_keys`

```elixir
defp priority_catalog_camera_keys(camera_keys, state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 754: `defp reject_catalog_camera_keys`

```elixir
defp reject_catalog_camera_keys(camera_keys, rejected_camera_keys) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `rejected_camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 759: `defp catalog_flush_should_continue`

```elixir
defp catalog_flush_should_continue?(remaining_updates, priority_flush?, priority_camera_names) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `?(remaining_updates, priority_flush?, priority_camera_names)` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 765: `defp prioritized_catalog_updates_pending`

```elixir
defp prioritized_catalog_updates_pending?(catalog_updates, priority_camera_names) when is_map(catalog_updates) and is_list(priority_camera_names) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(catalog_updates, priority_camera_names)` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 777: `defp prioritized_catalog_updates_pending`

```elixir
defp prioritized_catalog_updates_pending?(_catalog_updates, _priority_camera_names), do: false
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_catalog_updates, _priority_camera_names)` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 779: `defp append_catalog_flush_priority_cameras`

```elixir
defp append_catalog_flush_priority_cameras(state, []), do: state
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.

### line 781: `defp append_catalog_flush_priority_cameras`

```elixir
defp append_catalog_flush_priority_cameras(state, camera_names) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `camera_names` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 791: `defp maybe_start_priority_catalog_flush`

```elixir
defp maybe_start_priority_catalog_flush(state, []), do: state
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.

### line 793: `defp maybe_start_priority_catalog_flush`

```elixir
defp maybe_start_priority_catalog_flush(state, camera_names) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `camera_names` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 818: `defp drop_selected_catalog_flush_priority_cameras`

```elixir
defp drop_selected_catalog_flush_priority_cameras(priority_cameras, selected_updates) do
```

**Роль.** удаляет выбранные элементы из очереди/cache/state.

**Параметры.**

- `priority_cameras` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `selected_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 829: `defp drop_catalog_flush_priority_camera_names`

```elixir
defp drop_catalog_flush_priority_camera_names(state, camera_names) do
```

**Роль.** удаляет выбранные элементы из очереди/cache/state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `camera_names` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 842: `defp normalize_priority_camera_names`

```elixir
defp normalize_priority_camera_names(cameras) when is_list(cameras) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `cameras` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 852: `defp normalize_priority_camera_names`

```elixir
defp normalize_priority_camera_names(_cameras), do: []
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `cameras` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 854: `defp uniq_preserving_order`

```elixir
defp uniq_preserving_order(values) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `values` - входное значение, которое нормализуется или проверяется.

### line 867: `defp take_last`

```elixir
defp take_last(values, max_count) when is_list(values) and is_integer(max_count) and max_count > 0 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `values` - входное значение, которое нормализуется или проверяется.
- `max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `max_count`.

### line 878: `defp rotate_catalog_camera_keys`

```elixir
defp rotate_catalog_camera_keys(camera_keys, nil), do: camera_keys
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 880: `defp rotate_catalog_camera_keys`

```elixir
defp rotate_catalog_camera_keys(camera_keys, cursor_key) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `cursor_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `cursor_key`.

### line 885: `defp next_catalog_flush_cursor_key`

```elixir
defp next_catalog_flush_cursor_key([], _selected_camera_keys), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.
- `selected_camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 886: `defp next_catalog_flush_cursor_key`

```elixir
defp next_catalog_flush_cursor_key(_camera_keys, []), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.

### line 888: `defp next_catalog_flush_cursor_key`

```elixir
defp next_catalog_flush_cursor_key(camera_keys, selected_camera_keys) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `selected_camera_keys` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 894: `defp catalog_update_shard_index`

```elixir
defp catalog_update_shard_index(_catalog_update, shard_count) when shard_count <= 1, do: 0
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_catalog_update`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 896: `defp catalog_update_shard_index`

```elixir
defp catalog_update_shard_index(catalog_update, shard_count) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `catalog_update`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 902: `defp maybe_start_catalog_flush`

```elixir
defp maybe_start_catalog_flush(%{flush_task_ref: ref} = state) when not is_nil(ref), do: state
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{flush_task_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 904: `defp maybe_start_catalog_flush`

```elixir
defp maybe_start_catalog_flush(%{enabled: false} = state), do: cancel_timer(state)
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{enabled: false}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{enabled: false} = state`.

### line 906: `defp maybe_start_catalog_flush`

```elixir
defp maybe_start_catalog_flush(%{catalog_updates: catalog_updates} = state) when map_size(catalog_updates) == 0 do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 911: `defp maybe_start_catalog_flush`

```elixir
defp maybe_start_catalog_flush(%{catalog_updates: catalog_updates} = state) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 962: `defp finish_catalog_flush`

```elixir
defp finish_catalog_flush(state, :ok), do: finish_catalog_flush(state, {:ok, %{}})
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:ok`.

### line 964: `defp finish_catalog_flush`

```elixir
defp finish_catalog_flush(state, {:ok, stats}) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `{:ok, stats}` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1015: `defp finish_catalog_flush`

```elixir
defp finish_catalog_flush(state, {:error, reason}) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `{:error, reason}` - причина ошибки, остановки или fallback-сценария.

### line 1044: `defp finish_catalog_flush`

```elixir
defp finish_catalog_flush(state, other), do: finish_catalog_flush(state, {:error, other})
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `other`.

### line 1046: `defp record_flush_duration`

```elixir
defp record_flush_duration(%{flush_inflight_started_ms: started_ms} = state) when is_integer(started_ms) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `%{flush_inflight_started_ms: started_ms}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{flush_inflight_started_ms: started_ms} = state`.

### line 1056: `defp record_flush_duration`

```elixir
defp record_flush_duration(state), do: state
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1058: `defp record_catalog_phase_stats`

```elixir
defp record_catalog_phase_stats(state, stats) when is_map(stats) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1106: `defp record_catalog_phase_stats`

```elixir
defp record_catalog_phase_stats(state, _stats), do: state
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1108: `defp record_timing_phase_stats`

```elixir
defp record_timing_phase_stats(state, prefix, stats) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `prefix` - PID/ref процесса или таймера, используемый для контроля async работы.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1122: `defp record_single_timing`

```elixir
defp record_single_timing(state, last_key, max_key, total_key, stats, stat_key) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `last_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `last_key`.
- `max_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `max_key`.
- `total_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `total_key`.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `stat_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `stat_key`.

### line 1131: `defp record_phase_stats`

```elixir
defp record_phase_stats( state, count_key, last_key, max_key, total_key, stats, stats_count_key, stats_last_key, stats_max_key, stats_total_key ) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `count_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `count_key`.
- `last_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `last_key`.
- `max_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `max_key`.
- `total_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `total_key`.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `stats_count_key` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `stats_last_key` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `stats_max_key` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `stats_total_key` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1158: `defp active_flush_ms`

```elixir
defp active_flush_ms(%{flush_inflight_started_ms: started_ms}) when is_integer(started_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{flush_inflight_started_ms: started_ms}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{flush_inflight_started_ms: started_ms}`.

### line 1163: `defp active_flush_ms`

```elixir
defp active_flush_ms(_state), do: 0
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1165: `defp handoff_catalog_updates`

```elixir
defp handoff_catalog_updates(updates) do
```

**Роль.** передаёт выбранные updates в HourIndexCache/materializer path.

**Параметры.**

- `updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1172: `defp put_catalog_handoff_timing`

```elixir
defp put_catalog_handoff_timing({:ok, stats}, started_ms, finished_ms) when is_map(stats) do
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `{:ok, stats}` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `started_ms`.
- `finished_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `finished_ms`.

### line 1182: `defp put_catalog_handoff_timing`

```elixir
defp put_catalog_handoff_timing(result, _started_ms, _finished_ms), do: result
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `result`.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_started_ms`.
- `finished_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_finished_ms`.

### line 1185: `defp last_volume_index_flush_ms_after_success`

```elixir
defp last_volume_index_flush_ms_after_success(_previous, started_ms, true), do: started_ms
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_previous`.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `started_ms`.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `true`.

### line 1186: `defp last_volume_index_flush_ms_after_success`

```elixir
defp last_volume_index_flush_ms_after_success(previous, _started_ms, _include?), do: previous
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `previous`.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_started_ms`.
- `include?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_include?`.

### line 1188: `defp cancel_catalog_flush_down`

```elixir
defp cancel_catalog_flush_down(%{flush_task_ref: nil} = state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{flush_task_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1190: `defp cancel_catalog_flush_down`

```elixir
defp cancel_catalog_flush_down(state) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1195: `defp flush_running`

```elixir
defp flush_running?(state), do: not is_nil(Map.get(state, :flush_task_ref))
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(state)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(state)`.

### line 1197: `defp add_flush_waiter`

```elixir
defp add_flush_waiter(state, from), do: %{state | flush_waiters: [from | state.flush_waiters]}
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `from`.

### line 1199: `defp maybe_reply_idle_flush_waiters`

```elixir
defp maybe_reply_idle_flush_waiters(%{flush_waiters: []} = state), do: state
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{flush_waiters: []}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{flush_waiters: []} = state`.

### line 1201: `defp maybe_reply_idle_flush_waiters`

```elixir
defp maybe_reply_idle_flush_waiters(state), do: reply_flush_waiters(state, :ok)
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1203: `defp reply_flush_waiters`

```elixir
defp reply_flush_waiters(state, reply) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `reply` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `reply`.

### line 1208: `defp pending_catalog_updates`

```elixir
defp pending_catalog_updates(%{catalog_updates: catalog_updates}) when is_map(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1213: `defp pending_catalog_updates`

```elixir
defp pending_catalog_updates(_state), do: []
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1215: `defp put_shard_writer_opts`

```elixir
defp put_shard_writer_opts( %{target: %{volume: %Volume{} = volume}} = update, state, include_volume_index? ) do
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `%{target: %{volume: %Volume{}` - target archive segment с volume/path/metadata.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `include_volume_index?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `include_volume_index?`.

### line 1245: `defp put_shard_writer_opts`

```elixir
defp put_shard_writer_opts(update, _state, _include_volume_index?), do: update
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `update`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `include_volume_index?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_include_volume_index?`.

### line 1247: `defp volume_index_flush_due`

```elixir
defp volume_index_flush_due?(state, now_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(state, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(state, now_ms)`.

### line 1265: `defp volume_index_next_due_ms`

```elixir
defp volume_index_next_due_ms(state, now_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 1280: `defp initial_volume_index_flush_ms`

```elixir
defp initial_volume_index_flush_ms(_now_ms, interval_ms, _shard_index, _shard_count) when not is_integer(interval_ms) or interval_ms <= 0 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `interval_ms`.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 1285: `defp initial_volume_index_flush_ms`

```elixir
defp initial_volume_index_flush_ms(now_ms, interval_ms, shard_index, shard_count) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `interval_ms`.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 1293: `defp catalog_writer_cache_ttl_ms`

```elixir
defp catalog_writer_cache_ttl_ms(state) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1303: `defp catalog_updates_pending`

```elixir
defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates), do: map_size(catalog_updates)
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1306: `defp catalog_updates_pending`

```elixir
defp catalog_updates_pending(_catalog_updates), do: 0
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1308: `defp schedule_or_start_catalog_flush`

```elixir
defp schedule_or_start_catalog_flush(state) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1329: `defp catalog_flush_threshold_reached`

```elixir
defp catalog_flush_threshold_reached?(state) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `?(state)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(state)`.

### line 1334: `defp catalog_flush_shard_max_updates`

```elixir
defp catalog_flush_shard_max_updates(%{ catalog_flush_max_updates: max_updates }) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{ catalog_flush_max_updates: max_updates }` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1346: `defp catalog_flush_shard_max_cameras`

```elixir
defp catalog_flush_shard_max_cameras(%{ catalog_flush_max_cameras: max_cameras }) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{ catalog_flush_max_cameras: max_cameras }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 1358: `defp schedule_retry`

```elixir
defp schedule_retry(state, delay_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.

### line 1362: `defp schedule_flush`

```elixir
defp schedule_flush(state, delay_ms, opts \\ []) defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1364: `defp schedule_flush`

```elixir
defp schedule_flush(%{timer_ref: nil} = state, delay_ms, opts) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{timer_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1386: `defp schedule_flush`

```elixir
defp schedule_flush(state, _delay_ms, _opts), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_delay_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1388: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, _force_ms, false), do: delay_ms
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_force_ms`.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `false`.

### line 1391: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true) when not is_integer(force_ms) or force_ms <= 0 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `force_ms`.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `true`.

### line 1396: `defp flush_delay_with_force_window`

```elixir
defp flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `force_ms`.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `true`.

### line 1401: `defp stagger_catalog_flush_delay_ms`

```elixir
defp stagger_catalog_flush_delay_ms(delay_ms, state, now_ms, dirty_since_ms, opts) when is_integer(delay_ms) and delay_ms > 0 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `dirty_since_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1419: `defp stagger_catalog_flush_delay_ms`

```elixir
defp stagger_catalog_flush_delay_ms(delay_ms, _state, _now_ms, _dirty_since_ms, _opts), do: delay_ms
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1422: `defp force_window_remaining_ms`

```elixir
defp force_window_remaining_ms(force_ms, now_ms, dirty_since_ms) when is_integer(force_ms) and force_ms > 0 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `force_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `dirty_since_ms`.

### line 1427: `defp force_window_remaining_ms`

```elixir
defp force_window_remaining_ms(_force_ms, _now_ms, _dirty_since_ms), do: :infinity
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_force_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.

### line 1429: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{timer_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1431: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{timer_ref: timer_ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1436: `defp running_shards`

```elixir
defp running_shards do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1442: `defp call_shards`

```elixir
defp call_shards(shards, message, timeout, fallback_fun, source) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `shards` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shards`.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback_fun`.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1461: `defp aggregate_stats`

```elixir
defp aggregate_stats(shard_stats) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `shard_stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 1544: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(%{} = stats), do: stats
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{} = stats`.

### line 1545: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(:ok), do: %{pending: 0, running: true, enabled: true}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:ok`.

### line 1546: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_other`.

### line 1548: `defp hour_index_cache_live_stats`

```elixir
defp hour_index_cache_live_stats do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1569: `defp ets_table_size`

```elixir
defp ets_table_size(table_name) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `table_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `table_name`.

### line 1582: `defp sum_stats`

```elixir
defp sum_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 1588: `defp max_stats`

```elixir
defp max_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 1594: `defp min_stats`

```elixir
defp min_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 1600: `defp int_stat`

```elixir
defp int_stat(stat, key) when is_map(stat) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 1607: `defp int_stat`

```elixir
defp int_stat(_stat, _key), do: 0
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.

### line 1609: `defp stat_int`

```elixir
defp stat_int(stats, key) when is_map(stats) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 1616: `defp stat_int`

```elixir
defp stat_int(_stats, _key), do: 0
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.

### line 1618: `defp shard_stats_fallback`

```elixir
defp shard_stats_fallback(index, pid) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1629: `defp shard_flush_fallback`

```elixir
defp shard_flush_fallback(_index, _pid), do: {:error, :timeout}
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1631: `defp process_info_value`

```elixir
defp process_info_value(pid, key, default) when is_pid(pid) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1638: `defp process_info_value`

```elixir
defp process_info_value(_pid, _key, default), do: default
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1640: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 1661: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 1663: `defp start_auxiliary_shard`

```elixir
defp start_auxiliary_shard(index, shard_count, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1678: `defp maybe_restart_auxiliary_shard`

```elixir
defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{auxiliary_shards: shards}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{auxiliary_shards: shards} = state`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 1704: `defp shard_count`

```elixir
defp shard_count do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1710: `defp shard_name`

```elixir
defp shard_name(0), do: __MODULE__
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.

### line 1712: `defp shard_name`

```elixir
defp shard_name(index) when is_integer(index) and index > 0 do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.

### line 1716: `defp cast_shard`

```elixir
defp cast_shard(shard_index, message) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_index`.
- `message` - сообщение GenServer/shard call/cast.

### line 1723: `defp option_ms`

```elixir
defp option_ms(opts, key, default, min) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1729: `defp option_bool`

```elixir
defp option_bool(opts, key, default) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1735: `defp env_int`

```elixir
defp env_int(name, default) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `name`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1741: `defp safe_call`

```elixir
defp safe_call(index, pid, message, timeout, fallback, source) when is_pid(pid) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1752: `defp safe_call`

```elixir
defp safe_call(index, pid, message, timeout, fallback, source) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1757: `defp log_shard_call_fallback`

```elixir
defp log_shard_call_fallback(index, pid, message, timeout, reason, source) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `reason` - причина ошибки, остановки или fallback-сценария.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1766: `defp shard_fallback_meta`

```elixir
defp shard_fallback_meta(index, pid, message, timeout, reason, source) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `reason` - причина ошибки, остановки или fallback-сценария.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1788: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1790: `defp normalize_int`

```elixir
defp normalize_int(value, default, min) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1797: `defp normalize_int`

```elixir
defp normalize_int(_value, default, min), do: max(default, min)
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1799: `defp normalize_bool`

```elixir
defp normalize_bool(value, _default) when is_boolean(value), do: value
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_default`.

### line 1801: `defp normalize_bool`

```elixir
defp normalize_bool(value, _default) when is_binary(value), do: value in ["1", "true", "TRUE", "yes", "YES"]
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_default`.

### line 1804: `defp normalize_bool`

```elixir
defp normalize_bool(_value, default), do: default
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1806: `defp force_shrink_heap`

```elixir
defp force_shrink_heap(state) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1819: `defp maybe_shrink_heap`

```elixir
defp maybe_shrink_heap(state) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1840: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state, _now_ms) when is_reference(ref), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.

### line 1844: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(state, now_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 1856: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state) when is_reference(ref) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1861: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1863: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: nil}, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: nil}, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: nil}, _now_ms)`.

### line 1865: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: last_ms}, now_ms) when is_integer(last_ms) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: last_ms}, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: last_ms}, now_ms)`.

### line 1870: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(_state, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(_state, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(_state, _now_ms)`.

### line 1872: `defp heap_shrink_interval_ms`

```elixir
defp heap_shrink_interval_ms do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.
