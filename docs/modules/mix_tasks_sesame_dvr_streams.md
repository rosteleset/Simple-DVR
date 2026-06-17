# `Mix.Tasks.SesameDvr.Streams`

CLI управление streams через HTTP API running DVR.

- Исходник: `lib/mix/tasks/sesame_dvr.streams.ex`
- Функций/клауза: 30

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

CLI управление streams через HTTP API running DVR. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в CLI/Mix task pipeline.

## Функции

### line 76: `def run`

```elixir
def run(args) do
```

**Роль.** entrypoint Mix task, обрабатывает CLI аргументы.

**Параметры.**

- `args` - CLI аргументы Mix task.

### line 89: `defp run_command`

```elixir
defp run_command(opts, argv) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.
- `argv` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp bulk_body`

```elixir
defp bulk_body(action, names) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `names` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp add_body`

```elixir
defp add_body(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 236: `defp patch_body`

```elixir
defp patch_body(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 251: `defp body_from_input`

```elixir
defp body_from_input(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 269: `defp decode_json_object`

```elixir
defp decode_json_object!(json, source) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `!(json, source) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 277: `defp put_if_present`

```elixir
defp put_if_present(body, _key, nil), do: body
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 278: `defp put_if_present`

```elixir
defp put_if_present(body, key, value), do: Map.put(body, key, value)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `defp put_nil_if`

```elixir
defp put_nil_if(body, key, true), do: Map.put(body, key, nil)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 281: `defp put_nil_if`

```elixir
defp put_nil_if(body, _key, _value), do: body
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 283: `defp put_enabled`

```elixir
defp put_enabled(body, opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - CLI/options map для task operation.

### line 295: `defp put_retention_if_present`

```elixir
defp put_retention_if_present(body, nil), do: body
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 297: `defp put_retention_if_present`

```elixir
defp put_retention_if_present(body, value) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 309: `defp put_audio_codec_if_present`

```elixir
defp put_audio_codec_if_present(body, nil), do: body
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 311: `defp put_audio_codec_if_present`

```elixir
defp put_audio_codec_if_present(body, value) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp put_boolean_choice`

```elixir
defp put_boolean_choice(_body, key, true, true), do: Mix.raise("Conflicting #{key} flags")
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 325: `defp put_boolean_choice`

```elixir
defp put_boolean_choice(body, key, true, _enable), do: Map.put(body, key, true)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_enable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 326: `defp put_boolean_choice`

```elixir
defp put_boolean_choice(body, key, _disable, true), do: Map.put(body, key, false)
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_disable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `defp put_boolean_choice`

```elixir
defp put_boolean_choice(body, _key, _disable, _enable), do: body
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_disable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_enable` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 329: `defp request`

```elixir
defp request(method, base_url, path, body, token, json_output?) do
```

**Роль.** вызывает management API для stream операции.

**Параметры.**

- `method` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_url` - management API URL/token.
- `path` - путь к config/license/storage файлу.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `token` - management API URL/token.
- `json_output?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp maybe_add_token_header`

```elixir
defp maybe_add_token_header(headers, nil), do: headers
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `headers` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 356: `defp maybe_add_token_header`

```elixir
defp maybe_add_token_header(headers, ""), do: headers
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `headers` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp maybe_add_token_header`

```elixir
defp maybe_add_token_header(headers, token) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `headers` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `token` - management API URL/token.

### line 362: `defp print_response`

```elixir
defp print_response(response_body, _json_output?) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `response_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_json_output?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 369: `defp format_body`

```elixir
defp format_body(response_body) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `response_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp decode_response`

```elixir
defp decode_response(response_body) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `response_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 383: `defp stream_path`

```elixir
defp stream_path(name), do: "/api/streams/" <> URI.encode(name, &URI.char_unreserved?/1)
```

**Роль.** вызывает management API для stream операции.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 385: `defp base_url`

```elixir
defp base_url(opts) do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- `opts` - CLI/options map для task operation.

### line 391: `defp ensure_http_client_started`

```elixir
defp ensure_http_client_started do
```

**Роль.** внутренний helper Mix task.

**Параметры.**

- Нет явных параметров.
