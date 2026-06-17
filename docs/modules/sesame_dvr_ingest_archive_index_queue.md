# `SesameDvr.Ingest.ArchiveIndexQueue`

Очередь батчинга регистрации archive segments в HourIndex и SegmentIndex.

- Исходник: `lib/sesame_dvr/ingest/archive_index_queue.ex`
- Функций/клауза: 145

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очередь батчинга регистрации archive segments в HourIndex и SegmentIndex. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 40: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает очередь батчинга регистрации сегментов.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 45: `def pid`

```elixir
def pid do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 49: `def enqueue`

```elixir
def enqueue(registrations) when is_list(registrations) do
```

**Роль.** принимает регистрации новых archive segments.

**Параметры.**

- `registrations` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 66: `def drain_once`

```elixir
def drain_once(timeout \\ 5_000) do
```

**Роль.** синхронно выполняет один drain batch.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 70: `def flush`

```elixir
def flush(timeout \\ 30_000) do
```

**Роль.** дожидается полного слива текущей очереди регистраций.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 76: `def stats`

```elixir
def stats(timeout \\ 5_000, opts \\ []) do
```

**Роль.** возвращает runtime/backlog/timing статистику очереди.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 106: `def init`

```elixir
def init(opts) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 165: `def terminate`

```elixir
def terminate(_reason, state) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `reason` - причина ошибки, остановки или fallback-сценария.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 177: `def handle_cast`

```elixir
def handle_cast({:enqueue, []}, state), do: {:noreply, state}
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, []}` - структура очереди с pending keys/items.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 179: `def handle_cast`

```elixir
def handle_cast({:enqueue, registrations}, state) when is_list(registrations) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:enqueue, registrations}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 193: `def handle_call`

```elixir
def handle_call(:drain_once, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:drain_once` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:drain_once`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 198: `def handle_call`

```elixir
def handle_call(:flush, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:flush`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 216: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 240: `def handle_info`

```elixir
def handle_info(:drain, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:drain` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:drain`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 254: `def handle_info`

```elixir
def handle_info(:flush_catalog, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:flush_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:flush_catalog`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 262: `def handle_info`

```elixir
def handle_info(:shrink_heap, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:shrink_heap` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:shrink_heap`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 278: `def handle_info`

```elixir
def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:EXIT, pid, reason}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 282: `def handle_info`

```elixir
def handle_info({:EXIT, port, reason}, state) when is_port(port) and reason in [:normal, :shutdown] do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:EXIT, port, reason}` - причина ошибки, остановки или fallback-сценария.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 287: `defp reply_after_possible_idle`

```elixir
defp reply_after_possible_idle(reply, state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `reply` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `reply`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 295: `defp reply_after_idle`

```elixir
defp reply_after_idle(reply, state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `reply` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `reply`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 300: `defp noreply_after_idle`

```elixir
defp noreply_after_idle(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 305: `defp noreply_after_batch`

```elixir
defp noreply_after_batch(%{queue: queue} = state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{queue: queue}` - структура очереди с pending keys/items.

### line 319: `defp drain_all`

```elixir
defp drain_all(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 329: `defp drain_next_batch`

```elixir
defp drain_next_batch(%{queue: queue} = state, opts \\ []) do
```

**Роль.** выбирает и применяет следующую пачку регистраций.

**Параметры.**

- `%{queue: queue}` - структура очереди с pending keys/items.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 348: `defp drain_existing_batch`

```elixir
defp drain_existing_batch(state, batch) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 389: `defp drain_existing_batch_after_missing_check`

```elixir
defp drain_existing_batch_after_missing_check(state, batch) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 453: `defp new_queue`

```elixir
defp new_queue do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 463: `defp new_catalog_updates`

```elixir
defp new_catalog_updates, do: %{}
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.** Нет явных параметров.

### line 465: `defp queue_pending`

```elixir
defp queue_pending(%{pending: pending}) when is_integer(pending), do: pending
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `%{pending: pending}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{pending: pending}`.

### line 466: `defp queue_pending`

```elixir
defp queue_pending(_queue), do: 0
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.

### line 468: `defp queue_pending_key_count`

```elixir
defp queue_pending_key_count(%{queues_by_key: queues_by_key}) when is_map(queues_by_key) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `%{queues_by_key: queues_by_key}` - структура очереди с pending keys/items.

### line 472: `defp queue_pending_key_count`

```elixir
defp queue_pending_key_count(_queue), do: 0
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.

### line 474: `defp queue_due_key_count`

```elixir
defp queue_due_key_count(queue, hour_flush_delay_ms) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `hour_flush_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `hour_flush_delay_ms`.

### line 482: `defp queue_oldest_pending_age_ms`

```elixir
defp queue_oldest_pending_age_ms(queue) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.

### line 494: `defp queue_first_queued_values`

```elixir
defp queue_first_queued_values(%{key_first_queued_ms: first_queued}) when is_map(first_queued) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `%{key_first_queued_ms: first_queued}` - структура очереди с pending keys/items.

### line 501: `defp queue_first_queued_values`

```elixir
defp queue_first_queued_values(_queue), do: []
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.

### line 503: `defp catalog_updates_pending`

```elixir
defp catalog_updates_pending(catalog_updates) when is_map(catalog_updates) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 507: `defp catalog_updates_pending`

```elixir
defp catalog_updates_pending(_catalog_updates), do: 0
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 509: `defp queue_empty`

```elixir
defp queue_empty?(queue), do: queue_pending(queue) <= 0
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `?(queue)` - структура очереди с pending keys/items.

### line 511: `defp next_drain_delay_ms`

```elixir
defp next_drain_delay_ms(%{queue: queue, hour_flush_delay_ms: hour_flush_delay_ms} = state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{queue: queue, hour_flush_delay_ms: hour_flush_delay_ms}` - структура очереди с pending keys/items.

### line 519: `defp queue_next_due_delay_ms`

```elixir
defp queue_next_due_delay_ms(queue, hour_flush_delay_ms) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `hour_flush_delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `hour_flush_delay_ms`.

### line 530: `defp enqueue_registrations`

```elixir
defp enqueue_registrations(queue, registrations) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `registrations` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 535: `defp enqueue_registration`

```elixir
defp enqueue_registration(queue, registration, side, now_ms) when side in [:front, :back] do
```

**Роль.** кладёт регистрацию в key-based очередь.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.
- `side` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `side`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 556: `defp requeue_failed_batch`

```elixir
defp requeue_failed_batch(queue, []), do: queue
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.

### line 558: `defp requeue_failed_batch`

```elixir
defp requeue_failed_batch(queue, batch) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 566: `defp ensure_queued_key`

```elixir
defp ensure_queued_key(%{queued_keys: queued_keys, key_order: key_order}, key, side) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{queued_keys: queued_keys, key_order: key_order}` - структура очереди с pending keys/items.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `side` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `side`.

### line 580: `defp queue_with_registration`

```elixir
defp queue_with_registration(registration, :front), do: :queue.in_r(registration, :queue.new())
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.
- `:front` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:front`.

### line 581: `defp queue_with_registration`

```elixir
defp queue_with_registration(registration, :back), do: :queue.in(registration, :queue.new())
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.
- `:back` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:back`.

### line 583: `defp queue_with_registration`

```elixir
defp queue_with_registration(key_queue, registration, :front) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `key_queue` - структура очереди с pending keys/items.
- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.
- `:front` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:front`.

### line 587: `defp queue_with_registration`

```elixir
defp queue_with_registration(key_queue, registration, :back) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `key_queue` - структура очереди с pending keys/items.
- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.
- `:back` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:back`.

### line 591: `defp take_next_batch`

```elixir
defp take_next_batch(queue, max_segments_per_batch, opts) do
```

**Роль.** выбирает batch с учётом лимитов и hour flush delay.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `max_segments_per_batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 602: `defp take_next_batch`

```elixir
defp take_next_batch(queue, remaining, picked, _scan_remaining, _opts) when remaining <= 0 do
```

**Роль.** выбирает batch с учётом лимитов и hour flush delay.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `remaining`.
- `picked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `picked`.
- `scan_remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_scan_remaining`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 606: `defp take_next_batch`

```elixir
defp take_next_batch(queue, _remaining, picked, scan_remaining, _opts) when scan_remaining <= 0 do
```

**Роль.** выбирает batch с учётом лимитов и hour flush delay.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_remaining`.
- `picked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `picked`.
- `scan_remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `scan_remaining`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 611: `defp take_next_batch`

```elixir
defp take_next_batch(queue, remaining, picked, scan_remaining, opts) do
```

**Роль.** выбирает batch с учётом лимитов и hour flush delay.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `remaining`.
- `picked` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `picked`.
- `scan_remaining` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `scan_remaining`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 635: `defp key_due_for_hour_flush`

```elixir
defp key_due_for_hour_flush?(queue, key, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(queue, key, opts)` - keyword/options map, задающий поведение операции или runtime настройки.

### line 644: `defp queue_key_first_queued_ms`

```elixir
defp queue_key_first_queued_ms(%{key_first_queued_ms: first_queued}, key) when is_map(first_queued) do
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `%{key_first_queued_ms: first_queued}` - структура очереди с pending keys/items.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 649: `defp queue_key_first_queued_ms`

```elixir
defp queue_key_first_queued_ms(_queue, _key), do: nil
```

**Роль.** работает с внутренней key-based очередью.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.

### line 651: `defp hour_flush_due`

```elixir
defp hour_flush_due?(_first_queued_ms, _now_ms, hour_flush_delay_ms) when not is_integer(hour_flush_delay_ms) or hour_flush_delay_ms <= 0, do: true
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_first_queued_ms, _now_ms, hour_flush_delay_ms)` - структура очереди с pending keys/items.

### line 655: `defp hour_flush_due`

```elixir
defp hour_flush_due?(first_queued_ms, _now_ms, _hour_flush_delay_ms) when not is_integer(first_queued_ms), do: true
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(first_queued_ms, _now_ms, _hour_flush_delay_ms)` - структура очереди с pending keys/items.

### line 659: `defp hour_flush_due`

```elixir
defp hour_flush_due?(first_queued_ms, now_ms, hour_flush_delay_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(first_queued_ms, now_ms, hour_flush_delay_ms)` - структура очереди с pending keys/items.

### line 663: `defp pop_next_key`

```elixir
defp pop_next_key(%{key_order: key_order} = queue) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{key_order: key_order}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{key_order: key_order} = queue`.

### line 694: `defp take_from_key_queue`

```elixir
defp take_from_key_queue(key_queue, max_segments_per_batch) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `key_queue` - структура очереди с pending keys/items.
- `max_segments_per_batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 708: `defp put_key_queue`

```elixir
defp put_key_queue(queue, key, key_queue, opts \\ []) do
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `key_queue` - структура очереди с pending keys/items.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 731: `defp delete_key_queue`

```elixir
defp delete_key_queue(queue, key) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `queue` - структура очереди с pending keys/items.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 739: `defp registration_key`

```elixir
defp registration_key({target, _opts}), do: registration_key(target)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `{target, _opts}` - keyword/options map, задающий поведение операции или runtime настройки.

### line 741: `defp registration_key`

```elixir
defp registration_key(%{ volume_id: volume_id, camera: camera, hour_key: hour_key, hour_path: hour_path }) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{ volume_id: volume_id, camera: camera, hour_key: hour_key, hour_path: hour_path }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 750: `defp registration_key`

```elixir
defp registration_key(other), do: {:unknown, other}
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `other`.

### line 752: `defp enqueue_catalog_updates`

```elixir
defp enqueue_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 764: `defp merge_catalog_updates`

```elixir
defp merge_catalog_updates(state, catalog_updates) when is_list(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 772: `defp catalog_update_key`

```elixir
defp catalog_update_key(%{ target: %{ volume_id: volume_id, volume: %{root: volume_root}, camera: camera, hour_key: hour_key, hour_path: hour_path } }) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{ target: %{ volume_id: volume_id, volume: %{root: volume_root}, camera: camera, hour_key: hour_key, hour_path: hour_path } }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 784: `defp flush_catalog_updates`

```elixir
defp flush_catalog_updates(%{catalog_updates: catalog_updates} = state) when map_size(catalog_updates) == 0 do
```

**Роль.** передаёт накопленные catalog updates дальше в ArchiveCatalogQueue.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 789: `defp flush_catalog_updates`

```elixir
defp flush_catalog_updates(%{catalog_updates: catalog_updates} = state) do
```

**Роль.** передаёт накопленные catalog updates дальше в ArchiveCatalogQueue.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 803: `defp pending_catalog_updates`

```elixir
defp pending_catalog_updates(%{catalog_updates: catalog_updates}) when is_map(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{catalog_updates: catalog_updates}` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 808: `defp pending_catalog_updates`

```elixir
defp pending_catalog_updates(_state), do: []
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 810: `defp schedule_drain`

```elixir
defp schedule_drain(%{timer_ref: nil} = state, delay_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{timer_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.

### line 814: `defp schedule_drain`

```elixir
defp schedule_drain(state, _delay_ms), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_delay_ms`.

### line 816: `defp schedule_catalog_retry_if_dirty`

```elixir
defp schedule_catalog_retry_if_dirty(state, delay_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.

### line 824: `defp schedule_catalog_retry`

```elixir
defp schedule_catalog_retry(state, delay_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.

### line 828: `defp schedule_catalog_flush`

```elixir
defp schedule_catalog_flush(state, delay_ms, opts \\ []) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 850: `defp catalog_flush_delay_with_force_window`

```elixir
defp catalog_flush_delay_with_force_window( delay_ms, _now_ms, _dirty_since_ms, _force_ms, false ), do: delay_ms
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_force_ms`.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `false`.

### line 859: `defp catalog_flush_delay_with_force_window`

```elixir
defp catalog_flush_delay_with_force_window(delay_ms, _now_ms, _dirty_since_ms, force_ms, true) when not is_integer(force_ms) or force_ms <= 0 do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `force_ms`.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `true`.

### line 864: `defp catalog_flush_delay_with_force_window`

```elixir
defp catalog_flush_delay_with_force_window(delay_ms, now_ms, dirty_since_ms, force_ms, true) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `delay_ms`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `dirty_since_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `dirty_since_ms`.
- `force_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `force_ms`.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `true`.

### line 869: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: nil} = state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{timer_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 871: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer_ref: timer_ref} = state) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{timer_ref: timer_ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 876: `defp cancel_catalog_timer`

```elixir
defp cancel_catalog_timer(%{catalog_timer_ref: nil} = state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{catalog_timer_ref: nil}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 878: `defp cancel_catalog_timer`

```elixir
defp cancel_catalog_timer(%{catalog_timer_ref: timer_ref} = state) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{catalog_timer_ref: timer_ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 883: `defp maybe_clear_timer`

```elixir
defp maybe_clear_timer(%{queue: queue} = state) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{queue: queue}` - структура очереди с pending keys/items.

### line 887: `defp maybe_clear_timer`

```elixir
defp maybe_clear_timer(state), do: state
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 889: `defp call_shards`

```elixir
defp call_shards(message, timeout, source) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 901: `defp call_shards`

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

### line 920: `defp running_shards`

```elixir
defp running_shards do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 926: `defp aggregate_stats`

```elixir
defp aggregate_stats(shard_stats) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `shard_stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 953: `defp merge_catalog_queue_stats`

```elixir
defp merge_catalog_queue_stats(stats, %{running: false}), do: stats
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `%{running: false}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{running: false}`.

### line 955: `defp merge_catalog_queue_stats`

```elixir
defp merge_catalog_queue_stats(stats, catalog_stats) when is_map(catalog_stats) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `catalog_stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 966: `defp merge_catalog_queue_stats`

```elixir
defp merge_catalog_queue_stats(stats, _catalog_stats), do: stats
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `catalog_stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 968: `defp stats_catalog_timeout`

```elixir
defp stats_catalog_timeout(timeout) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 974: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(%{} = stats), do: stats
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{} = stats`.

### line 975: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_other`.

### line 977: `defp sum_stats`

```elixir
defp sum_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 983: `defp int_stat`

```elixir
defp int_stat(stat, key) when is_map(stat) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 990: `defp int_stat`

```elixir
defp int_stat(_stat, _key), do: 0
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.

### line 992: `defp max_stats`

```elixir
defp max_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 999: `defp shard_stats_fallback`

```elixir
defp shard_stats_fallback(index, pid) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1010: `defp process_info_value`

```elixir
defp process_info_value(pid, key, default) when is_pid(pid) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1017: `defp process_info_value`

```elixir
defp process_info_value(_pid, _key, default), do: default
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1019: `defp registration_shard_index`

```elixir
defp registration_shard_index(registration) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `registration`.

### line 1025: `defp registration_shard_key`

```elixir
defp registration_shard_key({target, _opts}), do: registration_shard_key(target)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `{target, _opts}` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1027: `defp registration_shard_key`

```elixir
defp registration_shard_key(%{camera: camera}) when is_binary(camera), do: camera
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{camera: camera}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 1028: `defp registration_shard_key`

```elixir
defp registration_shard_key(other), do: registration_key(other)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `other`.

### line 1030: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 1051: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 1053: `defp start_auxiliary_shard`

```elixir
defp start_auxiliary_shard(index, shard_count, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1068: `defp maybe_restart_auxiliary_shard`

```elixir
defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{auxiliary_shards: shards}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{auxiliary_shards: shards} = state`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 1094: `defp shard_count`

```elixir
defp shard_count do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1102: `defp default_shard_count`

```elixir
defp default_shard_count do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1110: `defp shard_index`

```elixir
defp shard_index(key, shard_count) when shard_count > 1 do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 1114: `defp shard_index`

```elixir
defp shard_index(_key, _shard_count), do: 0
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 1116: `defp shard_name`

```elixir
defp shard_name(0), do: __MODULE__
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.

### line 1118: `defp shard_name`

```elixir
defp shard_name(index) when is_integer(index) and index > 0 do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.

### line 1122: `defp option_ms`

```elixir
defp option_ms(opts, key, default, min) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1128: `defp option_int`

```elixir
defp option_int(opts, key, default, min) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1134: `defp env_int`

```elixir
defp env_int(name, default) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `name`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 1140: `defp safe_call`

```elixir
defp safe_call(index, server, message, timeout, fallback, source) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `server`.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `source`.

### line 1151: `defp log_shard_call_fallback`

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

### line 1160: `defp shard_fallback_meta`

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

### line 1182: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1184: `defp normalize_int`

```elixir
defp normalize_int(value, default, min) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1191: `defp normalize_int`

```elixir
defp normalize_int(_value, default, min), do: max(default, min)
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 1193: `defp force_shrink_heap`

```elixir
defp force_shrink_heap(state) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1206: `defp maybe_shrink_heap`

```elixir
defp maybe_shrink_heap(state) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1227: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state, _now_ms) when is_reference(ref), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.

### line 1231: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(state, now_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 1243: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state) when is_reference(ref) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 1248: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 1250: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: nil}, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: nil}, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: nil}, _now_ms)`.

### line 1252: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: last_ms}, now_ms) when is_integer(last_ms) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: last_ms}, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: last_ms}, now_ms)`.

### line 1257: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(_state, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(_state, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(_state, _now_ms)`.

### line 1259: `defp heap_shrink_interval_ms`

```elixir
defp heap_shrink_interval_ms do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 1265: `defp log_failure`

```elixir
defp log_failure(batch, reason) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 1271: `defp drop_missing_targets`

```elixir
defp drop_missing_targets(batch) do
```

**Роль.** удаляет выбранные элементы из очереди/cache/state.

**Параметры.**

- `batch` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 1286: `defp record_dropped_missing`

```elixir
defp record_dropped_missing(state, []), do: state
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `[]`.

### line 1288: `defp record_dropped_missing`

```elixir
defp record_dropped_missing(state, dropped) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `dropped` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `dropped`.

### line 1292: `defp registration_target_exists`

```elixir
defp registration_target_exists?({target, _opts}), do: registration_target_exists?(target)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?({target, _opts})` - keyword/options map, задающий поведение операции или runtime настройки.

### line 1294: `defp registration_target_exists`

```elixir
defp registration_target_exists?(%{segment_path: segment_path}) when is_binary(segment_path) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(%{segment_path: segment_path})` - путь к файлу или директории archive/staging.

### line 1298: `defp registration_target_exists`

```elixir
defp registration_target_exists?(_registration), do: true
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_registration)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(_registration)`.
