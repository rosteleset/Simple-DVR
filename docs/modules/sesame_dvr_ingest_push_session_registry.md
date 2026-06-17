# `SesameDvr.Ingest.PushSessionRegistry`

Runtime registry активных push ingest sessions.

- Исходник: `lib/sesame_dvr/ingest/push_session_registry.ex`
- Функций/клауза: 78

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime registry активных push ingest sessions. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 16: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer registry push sessions.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 20: `def authorize`

```elixir
def authorize(stream_name, token, attrs \\ []) when is_binary(stream_name) and is_binary(token) and is_list(attrs) do
```

**Роль.** проверяет publish token и создаёт session при успехе.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `token` - token, используемый для авторизации publish/pull session.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `attrs \\ []`.

### line 25: `def trusted_connect`

```elixir
def trusted_connect(stream_name, attrs \\ []) when is_binary(stream_name) and is_list(attrs) do
```

**Роль.** создаёт trusted session без внешней token-проверки.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `attrs \\ []`.

### line 29: `def trusted_heartbeat`

```elixir
def trusted_heartbeat(stream_name, stats \\ %{}) when is_binary(stream_name) and is_map(stats) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 34: `def trusted_finish`

```elixir
def trusted_finish(stream_name, reason \\ "disconnect") when is_binary(stream_name) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 38: `def heartbeat`

```elixir
def heartbeat(session_id, stats \\ %{}) when is_binary(session_id) and is_map(stats) do
```

**Роль.** обновляет heartbeat/statistics активной session.

**Параметры.**

- `session_id` - идентификатор или структура push session.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 42: `def finish`

```elixir
def finish(session_id, reason \\ "disconnect") when is_binary(session_id) do
```

**Роль.** закрывает session по session id.

**Параметры.**

- `session_id` - идентификатор или структура push session.
- `reason` - причина ошибки, остановки или fallback-сценария.

### line 46: `def list`

```elixir
def list do
```

**Роль.** возвращает публичный список sessions.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 50: `def snapshot`

```elixir
def snapshot do
```

**Роль.** возвращает state snapshot для диагностики.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 54: `def auth_failures`

```elixir
def auth_failures do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 58: `def latest_auth_failure`

```elixir
def latest_auth_failure(stream_name) when is_binary(stream_name) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 62: `def stream_session`

```elixir
def stream_session(stream_name) when is_binary(stream_name) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 66: `def session`

```elixir
def session(session_id) when is_binary(session_id) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `session_id` - идентификатор или структура push session.

### line 70: `def cleanup_stale`

```elixir
def cleanup_stale do
```

**Роль.** закрывает устаревшие sessions.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 75: `def init`

```elixir
def init(state) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 81: `def handle_call`

```elixir
def handle_call({:authorize, stream_name, token, attrs}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:authorize, stream_name, token, attrs}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 108: `def handle_call`

```elixir
def handle_call({:trusted_connect, stream_name, attrs}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:trusted_connect, stream_name, attrs}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 135: `def handle_call`

```elixir
def handle_call({:heartbeat, session_id, stats}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:heartbeat, session_id, stats}` - идентификатор или структура push session.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 159: `def handle_call`

```elixir
def handle_call({:trusted_heartbeat, stream_name, stats}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:trusted_heartbeat, stream_name, stats}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 170: `def handle_call`

```elixir
def handle_call({:finish, session_id, reason}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:finish, session_id, reason}` - идентификатор или структура push session.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 184: `def handle_call`

```elixir
def handle_call({:trusted_finish, stream_name, reason}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:trusted_finish, stream_name, reason}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 195: `def handle_call`

```elixir
def handle_call(:list, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:list` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:list`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 200: `def handle_call`

```elixir
def handle_call(:snapshot, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:snapshot`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 205: `def handle_call`

```elixir
def handle_call(:auth_failures, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:auth_failures` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:auth_failures`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 210: `def handle_call`

```elixir
def handle_call({:latest_auth_failure, stream_name}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:latest_auth_failure, stream_name}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 216: `def handle_call`

```elixir
def handle_call({:stream_session, stream_name}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:stream_session, stream_name}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 230: `def handle_call`

```elixir
def handle_call({:session, session_id}, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `{:session, session_id}` - идентификатор или структура push session.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 235: `def handle_call`

```elixir
def handle_call(:cleanup_stale, _from, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:cleanup_stale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:cleanup_stale`.
- `from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_from`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 243: `def handle_info`

```elixir
def handle_info(:cleanup_stale, state) do
```

**Роль.** обрабатывает callback GenServer и обновляет состояние процесса.

**Параметры.**

- `:cleanup_stale` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `:cleanup_stale`.
- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 251: `defp initial_state`

```elixir
defp initial_state do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 255: `defp new_session`

```elixir
defp new_session(publish, attrs, now_ms, now) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `publish` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `publish`.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `attrs`.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now`.

### line 280: `defp trusted_publish`

```elixir
defp trusted_publish(stream_name) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 308: `defp normalize_transport`

```elixir
defp normalize_transport(value) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 318: `defp normalize_transport`

```elixir
defp normalize_transport(_value), do: "rtmp"
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 320: `defp ensure_no_active_publisher`

```elixir
defp ensure_no_active_publisher(state, stream_name) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 327: `defp require_stream_capacity`

```elixir
defp require_stream_capacity(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 331: `defp active_stream_count`

```elixir
defp active_stream_count(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 335: `defp active_push_session_count`

```elixir
defp active_push_session_count(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 339: `defp running_direct_stream_count`

```elixir
defp running_direct_stream_count do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 358: `defp active_session_for_stream`

```elixir
defp active_session_for_stream(state, stream_name) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 373: `defp put_session`

```elixir
defp put_session(state, session) do
```

**Роль.** добавляет или обновляет поле в map/state.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `session` - идентификатор или структура push session.

### line 386: `defp merge_stats`

```elixir
defp merge_stats(session, stats) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `session` - идентификатор или структура push session.
- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 392: `defp normalize_stats`

```elixir
defp normalize_stats(stats) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `stats` - карта статистики или счётчиков, которые нормализуются/агрегируются.

### line 426: `defp record_auth_failure`

```elixir
defp record_auth_failure(state, stream_name, reason, attrs, now) do
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `reason` - причина ошибки, остановки или fallback-сценария.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `attrs`.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now`.

### line 440: `defp cleanup_stale`

```elixir
defp cleanup_stale(state, now_ms, now) do
```

**Роль.** закрывает устаревшие sessions.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now`.

### line 445: `defp cleanup_stale_counted`

```elixir
defp cleanup_stale_counted(state, now_ms, now) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now_ms`.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now`.

### line 456: `defp stale_session`

```elixir
defp stale_session?( %{status: "active", lastSeenAtMs: last_seen, staleAfterMs: stale_after}, now_ms )
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?( %{status: "active", lastSeenAtMs: last_seen, staleAfterMs: stale_after}, now_ms )` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?( %{status: "active", lastSeenAtMs: last_seen, staleAfterMs: stale_after}, now_ms )`.

### line 464: `defp stale_session`

```elixir
defp stale_session?(_session, _now_ms), do: false
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_session, _now_ms)` - идентификатор или структура push session.

### line 466: `defp close_session`

```elixir
defp close_session(session, reason, now) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `session` - идентификатор или структура push session.
- `reason` - причина ошибки, остановки или fallback-сценария.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `now`.

### line 483: `defp public_sessions`

```elixir
defp public_sessions(state) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `state` - внутреннее состояние GenServer/очереди, которое читается или обновляется.

### line 490: `defp public_session_or_nil`

```elixir
defp public_session_or_nil(nil), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 491: `defp public_session_or_nil`

```elixir
defp public_session_or_nil(session), do: public_session(session)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `session` - идентификатор или структура push session.

### line 493: `defp public_session`

```elixir
defp public_session(session) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `session` - идентификатор или структура push session.

### line 500: `defp configured_stale_after_ms`

```elixir
defp configured_stale_after_ms(attrs) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `attrs`.

### line 507: `defp stale_after_ms`

```elixir
defp stale_after_ms(nil), do: @default_stale_after_ms
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 509: `defp stale_after_ms`

```elixir
defp stale_after_ms(value) when is_integer(value) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 515: `defp stale_after_ms`

```elixir
defp stale_after_ms(value) when is_binary(value) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 522: `defp stale_after_ms`

```elixir
defp stale_after_ms(_value), do: @default_stale_after_ms
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 524: `defp non_negative_integer`

```elixir
defp non_negative_integer(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 525: `defp non_negative_integer`

```elixir
defp non_negative_integer(value) when is_float(value) and value >= 0, do: trunc(value)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 527: `defp non_negative_integer`

```elixir
defp non_negative_integer(value) when is_binary(value) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 534: `defp non_negative_integer`

```elixir
defp non_negative_integer(_value), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 536: `defp non_negative_number`

```elixir
defp non_negative_number(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 537: `defp non_negative_number`

```elixir
defp non_negative_number(value) when is_float(value) and value >= 0, do: value
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 539: `defp non_negative_number`

```elixir
defp non_negative_number(value) when is_binary(value) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 546: `defp non_negative_number`

```elixir
defp non_negative_number(_value), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 548: `defp normalize_string`

```elixir
defp normalize_string(nil), do: nil
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 550: `defp normalize_string`

```elixir
defp normalize_string(value) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 559: `defp normalize_string`

```elixir
defp normalize_string(value), do: value |> to_string() |> normalize_string()
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 561: `defp error_code`

```elixir
defp error_code({:feature_disabled, feature}), do: "license_feature_disabled:#{feature}"
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `{:feature_disabled, feature}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `{:feature_disabled, feature}`.

### line 562: `defp error_code`

```elixir
defp error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `reason` - причина ошибки, остановки или fallback-сценария.

### line 563: `defp error_code`

```elixir
defp error_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `reason` - причина ошибки, остановки или fallback-сценария.

### line 565: `defp maybe_put`

```elixir
defp maybe_put(map, _key, nil), do: map
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `map`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 566: `defp maybe_put`

```elixir
defp maybe_put(map, _key, ""), do: map
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `map`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `""`.

### line 567: `defp maybe_put`

```elixir
defp maybe_put(map, key, value), do: Map.put(map, key, value)
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `map`.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `value` - входное значение, которое нормализуется или проверяется.

### line 569: `defp now_iso8601`

```elixir
defp now_iso8601 do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 575: `defp schedule_cleanup`

```elixir
defp schedule_cleanup do
```

**Роль.** планирует таймер или отложенную работу очереди.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 579: `defp call`

```elixir
defp call(message, fallback) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `message` - сообщение GenServer/shard call/cast.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `fallback`.
