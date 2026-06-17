# `SesameDvr.Web.InternalPlaybackToken`

Генерация/проверка внутренних signed playback URLs.

- Исходник: `lib/sesame_dvr/web/internal_playback_token.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Генерация/проверка внутренних signed playback URLs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 13: `def query_param`

```elixir
def query_param, do: @param
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- Нет явных параметров.

### line 15: `def append_query`

```elixir
def append_query(query_string, camera_name, opts \\ [])
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `query_string` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_name` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 25: `def authorized`

```elixir
def authorized?(%Plug.Conn{} = conn, camera_name) when is_binary(camera_name) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(%Plug.Conn{}` - Plug.Conn request/response, который читает или изменяет controller.

### line 39: `def authorized`

```elixir
def authorized?(_conn, _camera_name), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_conn, _camera_name)` - Plug.Conn request/response, который читает или изменяет controller.

### line 41: `defp issue`

```elixir
defp issue(camera_name, opts) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `camera_name` - имя камеры/stream или stream config.
- `opts` - keyword/options map с web/API/playback flags.

### line 59: `defp ttl_ms`

```elixir
defp ttl_ms(value) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 60: `defp ttl_ms`

```elixir
defp ttl_ms(_value), do: @default_ttl_ms
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 62: `defp valid_payload`

```elixir
defp valid_payload?(attrs, camera_name, now_ms) when is_map(attrs) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(attrs, camera_name, now_ms)` - имя камеры/stream или stream config.

### line 68: `defp valid_payload`

```elixir
defp valid_payload?(_attrs, _camera_name, _now_ms), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_attrs, _camera_name, _now_ms)` - имя камеры/stream или stream config.

### line 70: `defp expires_at_valid`

```elixir
defp expires_at_valid?(expires_at_ms, now_ms)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(expires_at_ms, now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 74: `defp expires_at_valid`

```elixir
defp expires_at_valid?(_expires_at_ms, _now_ms), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_expires_at_ms, _now_ms)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 76: `defp now_ms`

```elixir
defp now_ms, do: System.system_time(:millisecond)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 78: `defp secret`

```elixir
defp secret do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.
