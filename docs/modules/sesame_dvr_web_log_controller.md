# `SesameDvr.Web.LogController`

Event logs/ONVIF logs API.

- Исходник: `lib/sesame_dvr/web/log_controller.ex`
- Функций/клауза: 9

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Event logs/ONVIF logs API. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 11: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 18: `defp merged_logs`

```elixir
defp merged_logs(limit) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 38: `defp normalize_limit`

```elixir
defp normalize_limit(limit) when is_binary(limit) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 45: `defp normalize_limit`

```elixir
defp normalize_limit(limit) when is_integer(limit) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 51: `defp normalize_limit`

```elixir
defp normalize_limit(_limit), do: @default_limit
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 53: `defp log_sort_key`

```elixir
defp log_sort_key(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 57: `defp log_identity`

```elixir
defp log_identity(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 69: `defp log_value`

```elixir
defp log_value(entry, key) when is_map(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 73: `defp log_value`

```elixir
defp log_value(_entry, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.
