# `SesameDvr.Web.MetricsController`

Prometheus/metrics endpoints.

- Исходник: `lib/sesame_dvr/web/metrics_controller.ex`
- Функций/клауза: 42

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Prometheus/metrics endpoints. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 18: `def show`

```elixir
def show(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 37: `def render_openmetrics`

```elixir
def render_openmetrics(%Config{} = _config) do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `_config` - config snapshot или settings payload из API.

### line 131: `defp metrics_disabled`

```elixir
defp metrics_disabled?(%Config{metrics_auth_mode: "disabled"}), do: true
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `?(%Config{metrics_auth_mode: "disabled"})` - config snapshot или settings payload из API.

### line 132: `defp metrics_disabled`

```elixir
defp metrics_disabled?(_config), do: false
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `?(_config)` - config snapshot или settings payload из API.

### line 134: `defp authorized`

```elixir
defp authorized?(_conn, %Config{metrics_auth_mode: mode}) when mode in [nil, "", "none"], do: true
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_conn, %Config{metrics_auth_mode: mode})` - Plug.Conn request/response, который читает или изменяет controller.

### line 137: `defp authorized`

```elixir
defp authorized?(conn, %Config{ metrics_auth_mode: "bearer", metrics_bearer_token_hash: hash })
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn, %Config{ metrics_auth_mode: "bearer", metrics_bearer_token_hash: hash })` - Plug.Conn request/response, который читает или изменяет controller.

### line 147: `defp authorized`

```elixir
defp authorized?(conn, %Config{ metrics_auth_mode: "basic", metrics_basic_username: username, metrics_basic_password_hash: hash })
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(conn, %Config{ metrics_auth_mode: "basic", metrics_basic_username: username, metrics_basic_password_hash: hash })` - Plug.Conn request/response, который читает или изменяет controller.

### line 161: `defp authorized`

```elixir
defp authorized?(_conn, _config), do: false
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `?(_conn, _config)` - Plug.Conn request/response, который читает или изменяет controller.

### line 163: `defp put_authenticate_header`

```elixir
defp put_authenticate_header(conn, %Config{metrics_auth_mode: "basic"}) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `%Config{}` - config snapshot или settings payload из API.

### line 167: `defp put_authenticate_header`

```elixir
defp put_authenticate_header(conn, _config) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_config` - config snapshot или settings payload из API.

### line 171: `defp bearer_tokens`

```elixir
defp bearer_tokens(conn) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 182: `defp basic_credentials`

```elixir
defp basic_credentials(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 192: `defp decode_basic_credentials`

```elixir
defp decode_basic_credentials(encoded) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `encoded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 201: `defp metric`

```elixir
defp metric(name, type, help, samples) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `help` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `samples` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 218: `defp sample_line`

```elixir
defp sample_line(name, %{labels: labels, value: value}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 222: `defp labels_text`

```elixir
defp labels_text(labels) when map_size(labels) == 0, do: ""
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `labels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp labels_text`

```elixir
defp labels_text(labels) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `labels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp stream_samples`

```elixir
defp stream_samples(streams, server_id, value_fun) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `server_id` - ключ или идентификатор session/job/cache записи.
- `value_fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp stream_name`

```elixir
defp stream_name(stream), do: map_get(stream, :name) || ""
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 245: `defp archive_lag_seconds`

```elixir
defp archive_lag_seconds(stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 252: `defp stream_bitrate`

```elixir
defp stream_bitrate(stream) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 259: `defp ingest_bytes_in`

```elixir
defp ingest_bytes_in(stream), do: ingest_stat(stream, :bytesIn)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 261: `defp ingest_stat`

```elixir
defp ingest_stat(stream, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `key` - ключ или идентификатор session/job/cache записи.

### line 268: `defp boolean_metric`

```elixir
defp boolean_metric(stream, key), do: if(map_get(stream, key) == true, do: 1, else: 0)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `key` - ключ или идентификатор session/job/cache записи.

### line 270: `defp archive_writing_metric`

```elixir
defp archive_writing_metric(stream) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.

### line 274: `defp client_counts_by_stream`

```elixir
defp client_counts_by_stream do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- Нет явных параметров.

### line 287: `defp retry_counts_by_stream`

```elixir
defp retry_counts_by_stream do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- Нет явных параметров.

### line 292: `defp native_webrtc_sessions`

```elixir
defp native_webrtc_sessions do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- Нет явных параметров.

### line 300: `defp server_id`

```elixir
defp server_id do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- Нет явных параметров.

### line 307: `defp non_negative_number`

```elixir
defp non_negative_number(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 308: `defp non_negative_number`

```elixir
defp non_negative_number(value, _default) when is_float(value) and value >= 0, do: value
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp non_negative_number`

```elixir
defp non_negative_number(value, default) when is_binary(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp non_negative_number`

```elixir
defp non_negative_number(_value, default), do: default
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 319: `defp metric_value`

```elixir
defp metric_value(value) when is_integer(value), do: Integer.to_string(value)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 321: `defp metric_value`

```elixir
defp metric_value(value) when is_float(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 325: `defp metric_value`

```elixir
defp metric_value(_value), do: "0"
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `defp map_get`

```elixir
defp map_get(nil, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 329: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 333: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map), do: Map.get(map, key)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 334: `defp map_get`

```elixir
defp map_get(_value, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 336: `defp escape_label`

```elixir
defp escape_label(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 344: `defp escape_help`

```elixir
defp escape_help(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
