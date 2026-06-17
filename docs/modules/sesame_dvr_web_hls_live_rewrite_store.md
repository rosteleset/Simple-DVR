# `SesameDvr.Web.HLSLiveRewriteStore`

State/cache для live HLS URL rewrite/session rewrite.

- Исходник: `lib/sesame_dvr/web/hls_live_rewrite_store.ex`
- Функций/клауза: 8

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

State/cache для live HLS URL rewrite/session rewrite. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 10: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/store/cache процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с web/API/playback flags.

### line 14: `def resolve`

```elixir
def resolve(camera_name, session_id, base_time_us, fragment_sequence)
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `session_id` - playback/client session identity или accounting запись.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 24: `def resolve`

```elixir
def resolve(_camera_name, _session_id, base_time_us, fragment_sequence), do: {base_time_us, fragment_sequence}
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `_camera_name` - имя камеры/stream или stream config.
- `_session_id` - playback/client session identity или accounting запись.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 27: `def clear`

```elixir
def clear do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 35: `defp do_resolve`

```elixir
defp do_resolve(key, base_time_us, fragment_sequence) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `key` - ключ или идентификатор session/job/cache записи.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 70: `defp prune_sessions`

```elixir
defp prune_sessions(sessions, now_ms) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 78: `defp limit_sessions`

```elixir
defp limit_sessions(sessions) when map_size(sessions) <= @max_sessions, do: sessions
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.

### line 80: `defp limit_sessions`

```elixir
defp limit_sessions(sessions) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `sessions` - playback/client session identity или accounting запись.
