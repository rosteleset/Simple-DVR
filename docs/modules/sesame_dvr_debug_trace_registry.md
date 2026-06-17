# `SesameDvr.Debug.TraceRegistry`

Debug trace capture registry с ручным capture/snapshot.

- Исходник: `lib/sesame_dvr/debug/trace_registry.ex`
- Функций/клауза: 115

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Debug trace capture registry с ручным capture/snapshot. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 17: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/history/debug процесс.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 21: `def enabled`

```elixir
def enabled? do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 25: `def snapshot`

```elixir
def snapshot(timeout \\ 1_000) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `timeout` - таймаут ожидания ответа в миллисекундах.

### line 29: `def capture_next`

```elixir
def capture_next(kind, opts \\ []) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 36: `def add_manual`

```elixir
def add_manual(object, opts \\ []) when is_map(object) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 43: `def delete`

```elixir
def delete(trace_id) when is_binary(trace_id) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `trace_id` - debug trace/capture record.

### line 50: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- Нет явных параметров.

### line 68: `def capture_or_event`

```elixir
def capture_or_event(kind, object, stage, attrs \\ %{}) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 76: `def event_for_path`

```elixir
def event_for_path(path, stage, attrs \\ %{})
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 78: `def event_for_path`

```elixir
def event_for_path(path, stage, attrs) when is_binary(path) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 86: `def event_for_path`

```elixir
def event_for_path(_path, _stage, _attrs), do: :ok
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 88: `def event_for_object`

```elixir
def event_for_object(object, stage, attrs \\ %{})
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 90: `def event_for_object`

```elixir
def event_for_object(%{} = object, stage, attrs) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 98: `def event_for_object`

```elixir
def event_for_object(_object, _stage, _attrs), do: :ok
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `_object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `def event_for_archive_registrations`

```elixir
def event_for_archive_registrations(registrations, stage, attrs \\ %{})
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `registrations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `def event_for_archive_registrations`

```elixir
def event_for_archive_registrations(registrations, stage, attrs) when is_list(registrations) do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `registrations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 110: `def event_for_archive_registrations`

```elixir
def event_for_archive_registrations(_registrations, _stage, _attrs), do: :ok
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- `_registrations` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 139: `def handle_call`

```elixir
def handle_call(:snapshot, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `:snapshot` - метрический sample/snapshot для history или Dashboard.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 145: `def handle_call`

```elixir
def handle_call({:capture_next, kind, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:capture_next, kind, opts}` - keyword/options map с metrics/profiling/debug flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 170: `def handle_call`

```elixir
def handle_call({:add_manual, object, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:add_manual, object, opts}` - keyword/options map с metrics/profiling/debug flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 194: `def handle_call`

```elixir
def handle_call({:delete, trace_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:delete, trace_id}` - debug trace/capture record.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 203: `def handle_call`

```elixir
def handle_call(:clear, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `:clear` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 214: `def handle_cast`

```elixir
def handle_cast({:capture_or_event, kind, object, stage, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:capture_or_event, kind, object, stage, attrs}` - debug trace/capture record.
- `state` - состояние GenServer/history/debug store.

### line 233: `def handle_cast`

```elixir
def handle_cast({:event_for_path, path, stage, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:event_for_path, path, stage, attrs}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 250: `def handle_cast`

```elixir
def handle_cast({:event_for_object, object, stage, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:event_for_object, object, stage, attrs}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 267: `def handle_cast`

```elixir
def handle_cast({:archive_registrations_event, registrations, stage, attrs}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:archive_registrations_event, registrations, stage, attrs}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 289: `defp call`

```elixir
defp call(message, timeout, fallback, timeout_fallback) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа в миллисекундах.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout_fallback` - таймаут ожидания ответа в миллисекундах.

### line 302: `defp cast`

```elixir
defp cast(message) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp ensure_not_overloaded`

```elixir
defp ensure_not_overloaded do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 331: `defp ensure_debug_enabled`

```elixir
defp ensure_debug_enabled do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 335: `defp overloaded`

```elixir
defp overloaded?(pid) when is_pid(pid) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(pid)` - BEAM process/scheduler profiling input.

### line 345: `defp message_queue_len`

```elixir
defp message_queue_len(pid) when is_pid(pid) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid` - BEAM process/scheduler profiling input.

### line 352: `defp self_message_queue_len`

```elixir
defp self_message_queue_len do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 359: `defp trace_registry_max_mailbox`

```elixir
defp trace_registry_max_mailbox do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- Нет явных параметров.

### line 363: `defp record_drop`

```elixir
defp record_drop(reason, queue_len) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `queue_len` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp drop_stats`

```elixir
defp drop_stats do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 388: `defp reset_drop_stats`

```elixir
defp reset_drop_stats do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 394: `defp ensure_drop_stats_table`

```elixir
defp ensure_drop_stats_table do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 413: `defp default_drop_stats`

```elixir
defp default_drop_stats do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 417: `defp record_event_for_object`

```elixir
defp record_event_for_object(state, object, stage, attrs, now_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 425: `defp maybe_capture_object`

```elixir
defp maybe_capture_object(state, kind, object, stage, attrs, now_ms) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 448: `defp take_capture_rule`

```elixir
defp take_capture_rule([], _kind), do: {:none, []}
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 450: `defp take_capture_rule`

```elixir
defp take_capture_rule([rule | rest], kind) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `[rule | rest]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 468: `defp capture_rule_matches`

```elixir
defp capture_rule_matches?(%{kind: :delete_any}, kind), do: kind in [:delete_file, :delete_dir]
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `?(%{kind: :delete_any}, kind)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 469: `defp capture_rule_matches`

```elixir
defp capture_rule_matches?(%{kind: kind}, kind), do: true
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `?(%{kind: kind}, kind)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 470: `defp capture_rule_matches`

```elixir
defp capture_rule_matches?(_rule, _kind), do: false
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `?(_rule, _kind)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 472: `defp sample_rule`

```elixir
defp sample_rule?(%{probability: probability})
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(%{probability: probability})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 477: `defp sample_rule`

```elixir
defp sample_rule?(_rule), do: true
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `?(_rule)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 479: `defp create_trace`

```elixir
defp create_trace(state, kind, object, stage, attrs, now_ms, opts) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 507: `defp put_trace`

```elixir
defp put_trace(state, trace) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `trace` - debug trace/capture record.

### line 519: `defp add_trace_event`

```elixir
defp add_trace_event(state, trace_id, stage, attrs, now_ms) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `trace_id` - debug trace/capture record.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 532: `defp add_event_to_trace`

```elixir
defp add_event_to_trace(trace, stage, attrs, now_ms, state) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `trace` - debug trace/capture record.
- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 560: `defp trace_ids_for_object`

```elixir
defp trace_ids_for_object(state, object) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 583: `defp delete_trace`

```elixir
defp delete_trace(state, trace_id) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `trace_id` - debug trace/capture record.

### line 592: `defp prune_state`

```elixir
defp prune_state(state, now_ms) do
```

**Роль.** ограничивает размер history/debug buffers.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 620: `defp drop_excess_ids`

```elixir
defp drop_excess_ids(ids, max_count) when length(ids) > max_count do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `ids` - ключ или идентификатор trace/history/cache записи.
- `max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 624: `defp drop_excess_ids`

```elixir
defp drop_excess_ids(ids, _max_count), do: ids
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `ids` - ключ или идентификатор trace/history/cache записи.
- `_max_count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp rebuild_indexes`

```elixir
defp rebuild_indexes(state) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 648: `defp snapshot_from_state`

```elixir
defp snapshot_from_state(state, now_ms) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 674: `defp snapshot_trace`

```elixir
defp snapshot_trace(trace) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `trace` - debug trace/capture record.

### line 680: `defp not_running_snapshot`

```elixir
defp not_running_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 696: `defp timeout_snapshot`

```elixir
defp timeout_snapshot do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- Нет явных параметров.

### line 716: `defp publish_enabled`

```elixir
defp publish_enabled(state) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 721: `defp enabled_state`

```elixir
defp enabled_state?(state) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(state) do` - состояние GenServer/history/debug store.

### line 725: `defp archive_registration_object`

```elixir
defp archive_registration_object({target, _opts}), do: archive_registration_object(target)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `{target, _opts}` - keyword/options map с metrics/profiling/debug flags.

### line 727: `defp archive_registration_object`

```elixir
defp archive_registration_object(%{} = target) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 741: `defp archive_registration_object`

```elixir
defp archive_registration_object(_registration), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_registration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 743: `defp normalize_object`

```elixir
defp normalize_object(%{} = object), do: object
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 744: `defp normalize_object`

```elixir
defp normalize_object(object) when is_binary(object), do: %{path: object}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 745: `defp normalize_object`

```elixir
defp normalize_object(object), do: %{value: inspect_limited(object)}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 747: `defp object_paths`

```elixir
defp object_paths(%{} = object) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 762: `defp object_paths`

```elixir
defp object_paths(_object), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 764: `defp object_keys`

```elixir
defp object_keys(%{} = object) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 777: `defp object_keys`

```elixir
defp object_keys(_object), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_object` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 779: `defp logical_key`

```elixir
defp logical_key(kind, parts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp normalize_capture_kind`

```elixir
defp normalize_capture_kind(kind) do
```

**Роль.** записывает, читает или очищает debug trace capture.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 795: `defp normalize_kind`

```elixir
defp normalize_kind(kind) when is_atom(kind), do: kind
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 797: `defp normalize_kind`

```elixir
defp normalize_kind(kind) when is_binary(kind) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 813: `defp normalize_kind`

```elixir
defp normalize_kind(_kind), do: :unknown
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 815: `defp kind_name`

```elixir
defp kind_name(kind) when is_atom(kind), do: Atom.to_string(kind)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 816: `defp kind_name`

```elixir
defp kind_name(kind) when is_binary(kind), do: kind
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 817: `defp kind_name`

```elixir
defp kind_name(kind), do: inspect_limited(kind)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 819: `defp stage_name`

```elixir
defp stage_name(stage), do: kind_name(stage)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 821: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 825: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 831: `defp json_safe`

```elixir
defp json_safe(value) when is_map(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 837: `defp json_safe`

```elixir
defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 839: `defp json_safe`

```elixir
defp json_safe(value) when is_tuple(value), do: inspect_limited(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 841: `defp json_safe`

```elixir
defp json_safe(value) when is_atom(value), do: Atom.to_string(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 843: `defp json_safe`

```elixir
defp json_safe(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 851: `defp json_safe`

```elixir
defp json_safe(value) when is_number(value) or is_boolean(value) or is_nil(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 852: `defp json_safe`

```elixir
defp json_safe(value), do: inspect_limited(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 854: `defp json_key`

```elixir
defp json_key(key) when is_atom(key), do: key
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 855: `defp json_key`

```elixir
defp json_key(key) when is_binary(key), do: key
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 856: `defp json_key`

```elixir
defp json_key(key), do: inspect_limited(key)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 858: `defp inspect_limited`

```elixir
defp inspect_limited(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 864: `defp option_int`

```elixir
defp option_int(opts, key, default, min_value) when is_list(opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 870: `defp option_int`

```elixir
defp option_int(opts, key, default, min_value) when is_map(opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp option_int`

```elixir
defp option_int(_opts, _key, default, _min_value), do: default
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 878: `defp option_float`

```elixir
defp option_float(opts, key, default) when is_list(opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 884: `defp option_float`

```elixir
defp option_float(opts, key, default) when is_map(opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 890: `defp option_float`

```elixir
defp option_float(_opts, _key, default), do: default
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 892: `defp list_option`

```elixir
defp list_option(opts, key, default) when is_atom(key), do: Keyword.get(opts, key, default)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 894: `defp list_option`

```elixir
defp list_option(opts, key, default) when is_binary(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.
- `key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 908: `defp list_option`

```elixir
defp list_option(_opts, _key, default), do: default
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_opts` - keyword/options map с metrics/profiling/debug flags.
- `_key` - ключ или идентификатор trace/history/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 910: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min_value) when is_integer(value), do: max(value, min_value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 912: `defp normalize_int`

```elixir
defp normalize_int(value, default, min_value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 919: `defp normalize_int`

```elixir
defp normalize_int(_value, default, _min_value), do: default
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_min_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 921: `defp normalize_float`

```elixir
defp normalize_float(value, _default) when is_float(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 922: `defp normalize_float`

```elixir
defp normalize_float(value, _default) when is_integer(value), do: value / 1
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 924: `defp normalize_float`

```elixir
defp normalize_float(value, default) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 931: `defp normalize_float`

```elixir
defp normalize_float(_value, default), do: default
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 933: `defp new_id`

```elixir
defp new_id(prefix) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `prefix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 937: `defp now_ms`

```elixir
defp now_ms, do: System.system_time(:millisecond)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.
