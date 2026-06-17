# `SesameDvr.Onvif.RuntimeProxy`

Proxy/adapter ONVIF runtime API в отдельной role/process.

- Исходник: `lib/sesame_dvr/onvif/runtime_proxy.ex`
- Функций/клауза: 15

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Proxy/adapter ONVIF runtime API в отдельной role/process. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 6: `def enabled`

```elixir
def enabled? do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 10: `def list_event_collectors`

```elixir
def list_event_collectors do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 14: `def list_logs`

```elixir
def list_logs(limit) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 19: `def events_status`

```elixir
def events_status(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 23: `def reload_config`

```elixir
def reload_config do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- Нет явных параметров.

### line 27: `def subscribe_events`

```elixir
def subscribe_events(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 31: `def unsubscribe_events`

```elixir
def unsubscribe_events(id) when is_binary(id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `id` - ключ или идентификатор device/event/cache записи.

### line 35: `defp get_json`

```elixir
defp get_json(path), do: request_json(:get, path, nil)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 37: `defp post_json`

```elixir
defp post_json(path, body), do: request_json(:post, path, Jason.encode!(body))
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 39: `defp request_json`

```elixir
defp request_json(method, path, body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `method` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 67: `defp url`

```elixir
defp url(path) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 74: `defp base_url`

```elixir
defp base_url do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 85: `defp headers`

```elixir
defp headers do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 97: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 104: `defp decode_error_body`

```elixir
defp decode_error_body(body) when is_binary(body) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
