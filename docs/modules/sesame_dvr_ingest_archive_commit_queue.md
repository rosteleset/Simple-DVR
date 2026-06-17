# `SesameDvr.Ingest.ArchiveCommitQueue`

Очередь commit/finalization для archive segments после native writer.

- Исходник: `lib/sesame_dvr/ingest/archive_commit_queue.ex`
- Функций/клауза: 64

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очередь commit/finalization для archive segments после native writer. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 21: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает основной или вспомогательный shard очереди commit.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 26: `def pid`

```elixir
def pid do
```

**Роль.** возвращает PID нужного shard процесса.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 30: `def pid`

```elixir
def pid(camera_name) when is_binary(camera_name) do
```

**Роль.** возвращает PID нужного shard процесса.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 41: `def pid`

```elixir
def pid(_camera_name), do: pid()
```

**Роль.** возвращает PID нужного shard процесса.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 43: `def enqueue`

```elixir
def enqueue( {:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative, _hour_key, _unix_ms, _duration} = event ) do
```

**Роль.** принимает событие commit/finalization сегмента и маршрутизирует его в shard.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative, _hour_key, _unix_ms, _duration}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 57: `def enqueue`

```elixir
def enqueue( {:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative, _hour_key, _unix_ms, _duration, _metadata} = event ) do
```

**Роль.** принимает событие commit/finalization сегмента и маршрутизирует его в shard.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, _volume_id, _segment_path, _relative, _hour_key, _unix_ms, _duration, _metadata}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 71: `def enqueue`

```elixir
def enqueue(_event), do: :ok
```

**Роль.** принимает событие commit/finalization сегмента и маршрутизирует его в shard.

**Параметры.**

- `event` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_event`.

### line 73: `def stats`

```elixir
def stats(timeout \\ 5_000) do
```

**Роль.** собирает агрегированную статистику очереди commit по shard-ам.

**Параметры.**

- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.

### line 86: `def init`

```elixir
def init(opts) do
```

**Роль.** строит начальное состояние GenServer и запускает вспомогательные shard-ы.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 94: `def handle_call`

```elixir
def handle_call(:stats, _from, state) do
```

**Роль.** обрабатывает синхронные запросы к очереди.

**Параметры.**

- `:stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 117: `def handle_info`

```elixir
def handle_info( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, _duration} = event, state )
```

**Роль.** обрабатывает commit-события, таймеры shrink и EXIT вспомогательных shard-ов.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, _duration}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 127: `def handle_info`

```elixir
def handle_info( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, _duration, _metadata} = event, state )
```

**Роль.** обрабатывает commit-события, таймеры shrink и EXIT вспомогательных shard-ов.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, _duration, _metadata}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 137: `def handle_info`

```elixir
def handle_info(:shrink_heap, state) do
```

**Роль.** обрабатывает commit-события, таймеры shrink и EXIT вспомогательных shard-ов.

**Параметры.**

- `:shrink_heap` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:shrink_heap`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 146: `def handle_info`

```elixir
def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
```

**Роль.** обрабатывает commit-события, таймеры shrink и EXIT вспомогательных shard-ов.

**Параметры.**

- `{:EXIT, pid, reason}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 150: `def handle_info`

```elixir
def handle_info(message, state) do
```

**Роль.** обрабатывает commit-события, таймеры shrink и EXIT вспомогательных shard-ов.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 155: `defp commit_once`

```elixir
defp commit_once(event) do
```

**Роль.** выполняет один commit-сценарий без state-loop.

**Параметры.**

- `event` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `event`.

### line 160: `defp process_commit`

```elixir
defp process_commit( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration}, state ) do
```

**Роль.** финализирует segment commit: file contract, index queue, trace и метрики.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 172: `defp process_commit`

```elixir
defp process_commit( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata}, state ) do
```

**Роль.** финализирует segment commit: file contract, index queue, trace и метрики.

**Параметры.**

- `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 237: `defp segment_trace_object`

```elixir
defp segment_trace_object( camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration ) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `volume_id` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `volume_id`.
- `segment_path` - путь к файлу или директории archive/staging.
- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `relative`.
- `hour_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `hour_key`.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `unix_ms`.
- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `duration`.

### line 259: `def cache_drop_required`

```elixir
def cache_drop_required?(metadata) when is_map(metadata) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `?(metadata)` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 263: `def cache_drop_required`

```elixir
def cache_drop_required?(_metadata), do: true
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `?(_metadata)` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 265: `defp maybe_enqueue_cache_drop`

```elixir
defp maybe_enqueue_cache_drop(segment_path, metadata) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `segment_path` - путь к файлу или директории archive/staging.
- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 273: `defp native_direct_archive_cache_advised`

```elixir
defp native_direct_archive_cache_advised?(metadata) when is_map(metadata) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(metadata)` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 281: `defp initial_state`

```elixir
defp initial_state(opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 304: `defp running_shards`

```elixir
defp running_shards do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 310: `defp call_shards`

```elixir
defp call_shards(shards, message, timeout, fallback_fun) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `shards` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shards`.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback_fun`.

### line 329: `defp aggregate_stats`

```elixir
defp aggregate_stats(shard_stats) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `shard_stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 349: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(%{} = stats), do: stats
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{} = stats`.

### line 350: `defp normalize_shard_stats`

```elixir
defp normalize_shard_stats(_other), do: %{pending: 0, running: false, error: :bad_stats}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_other`.

### line 352: `defp sum_stats`

```elixir
defp sum_stats(stats, key) do
```

**Роль.** агрегирует статистику по shard-ам/счётчикам.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 358: `defp int_stat`

```elixir
defp int_stat(stat, key) when is_map(stat) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.

### line 365: `defp int_stat`

```elixir
defp int_stat(_stat, _key), do: 0
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stat` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_stat`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.

### line 367: `defp safe_call`

```elixir
defp safe_call(pid, message, timeout, fallback) when is_pid(pid) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.

### line 375: `defp safe_call`

```elixir
defp safe_call(_pid, message, timeout, fallback) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.

### line 380: `defp log_shard_call_fallback`

```elixir
defp log_shard_call_fallback(message, timeout, reason) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `timeout` - таймаут ожидания ответа или flush/drain операции в миллисекундах.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 394: `defp shard_stats_fallback`

```elixir
defp shard_stats_fallback(index, pid) do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 405: `defp process_info_value`

```elixir
defp process_info_value(pid, key, default) when is_pid(pid) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 412: `defp process_info_value`

```elixir
defp process_info_value(_pid, _key, default), do: default
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 414: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 435: `defp maybe_start_auxiliary_shards`

```elixir
defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `shard_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 437: `defp start_auxiliary_shard`

```elixir
defp start_auxiliary_shard(index, shard_count, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 452: `defp maybe_restart_auxiliary_shard`

```elixir
defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{auxiliary_shards: shards}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{auxiliary_shards: shards} = state`.
- `pid` - PID/ref процесса или таймера, используемый для контроля async работы.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 478: `defp noreply_after_commit`

```elixir
defp noreply_after_commit(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 488: `defp shard_count`

```elixir
defp shard_count do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 494: `defp shard_index`

```elixir
defp shard_index(camera_name, shard_count) when is_binary(camera_name) and shard_count > 1 do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `shard_count`.

### line 498: `defp shard_index`

```elixir
defp shard_index(_camera_name, _shard_count), do: 0
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `shard_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_shard_count`.

### line 500: `defp shard_name`

```elixir
defp shard_name(0), do: __MODULE__
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `0`.

### line 502: `defp shard_name`

```elixir
defp shard_name(index) when is_integer(index) and index > 0 do
```

**Роль.** обслуживает shard discovery/call/fallback механику.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `index`.

### line 506: `defp option_int`

```elixir
defp option_int(opts, key, default, min) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 512: `defp config_context`

```elixir
defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state) when is_integer(cached_at_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{config_cache: %{cached_at_ms: cached_at_ms}` - конфигурация DVR/storage, из которой берутся пути и политики.

### line 523: `defp config_context`

```elixir
defp config_context(state), do: refresh_config_context(state, System.monotonic_time(:millisecond))
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 526: `defp refresh_config_context`

```elixir
defp refresh_config_context(state, now_ms) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 535: `defp force_shrink_heap`

```elixir
defp force_shrink_heap(state) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 548: `defp maybe_shrink_heap`

```elixir
defp maybe_shrink_heap(state) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 565: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state, _now_ms) when is_reference(ref), do: state
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_now_ms`.

### line 569: `defp schedule_heap_shrink_timer`

```elixir
defp schedule_heap_shrink_timer(state, now_ms) do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.

### line 581: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: ref} = state) when is_reference(ref) do
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `%{heap_shrink_timer_ref: ref}` - PID/ref процесса или таймера, используемый для контроля async работы.

### line 586: `defp cancel_heap_shrink_timer`

```elixir
defp cancel_heap_shrink_timer(state), do: state
```

**Роль.** отменяет активный timer/ref и обновляет state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 588: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: nil}, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: nil}, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: nil}, _now_ms)`.

### line 590: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(%{last_heap_shrink_ms: last_ms}, now_ms) when is_integer(last_ms) do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(%{last_heap_shrink_ms: last_ms}, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{last_heap_shrink_ms: last_ms}, now_ms)`.

### line 595: `defp heap_shrink_due`

```elixir
defp heap_shrink_due?(_state, _now_ms), do: true
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `?(_state, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(_state, _now_ms)`.

### line 597: `defp heap_shrink_interval_ms`

```elixir
defp heap_shrink_interval_ms do
```

**Роль.** управляет периодическим shrink heap для долгоживущего процесса.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 606: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `min`.

### line 607: `defp normalize_int`

```elixir
defp normalize_int(_value, default, _min), do: default
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_min`.
