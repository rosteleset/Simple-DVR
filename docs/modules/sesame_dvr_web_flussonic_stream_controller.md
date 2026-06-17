# `SesameDvr.Web.FlussonicStreamController`

Flussonic-compatible stream API layer.

- Исходник: `lib/sesame_dvr/web/flussonic_stream_controller.ex`
- Функций/клауза: 89

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Flussonic-compatible stream API layer. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 12: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 27: `def show`

```elixir
def show(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 34: `def put`

```elixir
def put(conn, name) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 47: `defp put_stream`

```elixir
defp put_stream(name, patch) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 64: `defp flussonic_to_sesame_patch`

```elixir
defp flussonic_to_sesame_patch(name, body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - HTTP/API payload или request body.

### line 90: `defp validate_name`

```elixir
defp validate_name(path_name, %{"name" => body_name}) when is_binary(body_name) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `path_name` - путь к static asset, segment, playlist или export файлу.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 98: `defp validate_name`

```elixir
defp validate_name(_path_name, _body), do: :ok
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_path_name` - путь к static asset, segment, playlist или export файлу.
- `_body` - HTTP/API payload или request body.

### line 100: `defp source_patch`

```elixir
defp source_patch(%{"inputs" => inputs}) when is_list(inputs) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 107: `defp source_patch`

```elixir
defp source_patch(%{"inputs" => _inputs}), do: {:error, :invalid_inputs}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `defp source_patch`

```elixir
defp source_patch(_body), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 110: `defp input_url`

```elixir
defp input_url(%{"url" => url}) when is_binary(url) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 115: `defp input_url`

```elixir
defp input_url(_input), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `defp enabled_patch`

```elixir
defp enabled_patch(%{"disabled" => disabled}) when is_boolean(disabled) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 121: `defp enabled_patch`

```elixir
defp enabled_patch(%{"disabled" => disabled}) when is_binary(disabled) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 129: `defp enabled_patch`

```elixir
defp enabled_patch(%{"disabled" => _disabled}), do: {:error, :invalid_disabled}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 130: `defp enabled_patch`

```elixir
defp enabled_patch(_body), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 132: `defp retention_patch`

```elixir
defp retention_patch(%{"dvr" => %{"expiration" => expiration}}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 139: `defp retention_patch`

```elixir
defp retention_patch(%{"dvr" => nil}), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp retention_patch`

```elixir
defp retention_patch(%{"dvr" => dvr}) when is_map(dvr), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 141: `defp retention_patch`

```elixir
defp retention_patch(%{"dvr" => _dvr}), do: {:error, :invalid_dvr}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp retention_patch`

```elixir
defp retention_patch(_body), do: {:ok, %{}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 144: `defp display_name_value`

```elixir
defp display_name_value(body) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 148: `defp optional_string`

```elixir
defp optional_string(raw, key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор session/job/cache записи.

### line 159: `defp expiration_to_retention_days`

```elixir
defp expiration_to_retention_days(seconds) when is_integer(seconds) and seconds >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 163: `defp expiration_to_retention_days`

```elixir
defp expiration_to_retention_days(seconds) when is_float(seconds) and seconds >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 167: `defp expiration_to_retention_days`

```elixir
defp expiration_to_retention_days(seconds) when is_binary(seconds) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 174: `defp expiration_to_retention_days`

```elixir
defp expiration_to_retention_days(_seconds), do: :error
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp seconds_to_days`

```elixir
defp seconds_to_days(seconds) when rem(seconds, 86_400) == 0, do: div(seconds, 86_400)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 177: `defp seconds_to_days`

```elixir
defp seconds_to_days(seconds), do: seconds / 86_400
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 179: `defp maybe_apply_auth_backend_url`

```elixir
defp maybe_apply_auth_backend_url(body) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `body` - HTTP/API payload или request body.

### line 186: `defp normalize_store_result`

```elixir
defp normalize_store_result({:ok, _config}), do: :ok
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `{:ok, _config}` - config snapshot или settings payload из API.

### line 187: `defp normalize_store_result`

```elixir
defp normalize_store_result({:error, reason}), do: {:error, {:persist_failed, reason}}
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 188: `defp normalize_store_result`

```elixir
defp normalize_store_result(:ok), do: :ok
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 190: `defp on_play_url`

```elixir
defp on_play_url(%{"on_play" => %{"url" => url}}) when is_binary(url) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 195: `defp on_play_url`

```elixir
defp on_play_url(_body), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_body` - HTTP/API payload или request body.

### line 197: `defp filter_streams`

```elixir
defp filter_streams(streams, params) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `params` - HTTP request params или route params.

### line 205: `defp filter_match`

```elixir
defp filter_match?(_stream, _path, nil), do: true
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(_stream, _path, nil)` - имя камеры/stream или stream config.

### line 207: `defp filter_match`

```elixir
defp filter_match?(stream, "stats.alive", expected) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(stream, "stats.alive", expected) do` - имя камеры/stream или stream config.

### line 211: `defp filter_match`

```elixir
defp filter_match?(stream, "stats.running", expected) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(stream, "stats.running", expected) do` - имя камеры/stream или stream config.

### line 215: `defp filter_match`

```elixir
defp filter_match?(stream, "stats.bytes_in", expected) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(stream, "stats.bytes_in", expected) do` - имя камеры/stream или stream config.

### line 219: `defp compare_bool`

```elixir
defp compare_bool(value, expected) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 227: `defp compare_integer`

```elixir
defp compare_integer(value, expected) when is_integer(value) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 234: `defp compare_integer`

```elixir
defp compare_integer(_value, _expected), do: false
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 236: `defp apply_limit`

```elixir
defp apply_limit(streams, limit) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp apply_select`

```elixir
defp apply_select(streams, nil), do: streams
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp apply_select`

```elixir
defp apply_select(streams, ""), do: streams
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp apply_select`

```elixir
defp apply_select(streams, select) when is_binary(select) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `streams` - имя камеры/stream или stream config.
- `select` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 261: `defp select_fields`

```elixir
defp select_fields(stream, fields) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `fields` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 270: `defp select_field`

```elixir
defp select_field(stream, "name"), do: {:ok, :name, stream.name}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"name"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp select_field`

```elixir
defp select_field(stream, "title"), do: {:ok, :title, stream.title}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"title"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 272: `defp select_field`

```elixir
defp select_field(stream, "disabled"), do: {:ok, :disabled, stream.disabled}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"disabled"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 273: `defp select_field`

```elixir
defp select_field(stream, "inputs"), do: {:ok, :inputs, stream.inputs}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"inputs"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 274: `defp select_field`

```elixir
defp select_field(stream, "dvr"), do: {:ok, :dvr, stream.dvr}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"dvr"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp select_field`

```elixir
defp select_field(stream, "stats"), do: {:ok, :stats, stream.stats}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"stats"` - status/metrics данные для API или Dashboard.

### line 276: `defp select_field`

```elixir
defp select_field(stream, "stats.alive"), do: {:ok, :stats, %{alive: stream.stats.alive}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"stats.alive"` - status/metrics данные для API или Dashboard.

### line 277: `defp select_field`

```elixir
defp select_field(stream, "stats.running"), do: {:ok, :stats, %{running: stream.stats.running}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"stats.running"` - status/metrics данные для API или Dashboard.

### line 279: `defp select_field`

```elixir
defp select_field(stream, "stats.bytes_in"), do: {:ok, :stats, %{bytes_in: stream.stats.bytes_in}}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"stats.bytes_in"` - status/metrics данные для API или Dashboard.

### line 282: `defp select_field`

```elixir
defp select_field(stream, "effective"), do: {:ok, :effective, stream.effective}
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `"effective"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 283: `defp select_field`

```elixir
defp select_field(_stream, _field), do: :error
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_stream` - имя камеры/stream или stream config.
- `_field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 285: `defp to_flussonic_stream`

```elixir
defp to_flussonic_stream(stream, position \\ nil) do
```

**Роль.** обрабатывает stream/camera API операцию.

**Параметры.**

- `stream` - имя камеры/stream или stream config.
- `position` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 326: `defp current_input_bytes`

```elixir
defp current_input_bytes(true, bytes_in_total, last_packet_unix_ms)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes_in_total` - временной диапазон playback/status запроса.
- `last_packet_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 335: `defp current_input_bytes`

```elixir
defp current_input_bytes(_running, _bytes_in_total, _last_packet_unix_ms), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_running` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes_in_total` - временной диапазон playback/status запроса.
- `_last_packet_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 337: `defp stat_non_negative_integer`

```elixir
defp stat_non_negative_integer(stats, key) when is_map(stats) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stats` - status/metrics данные для API или Dashboard.
- `key` - ключ или идентификатор session/job/cache записи.

### line 346: `defp stat_non_negative_integer`

```elixir
defp stat_non_negative_integer(_stats, _key), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_stats` - status/metrics данные для API или Dashboard.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 348: `defp stat_positive_integer`

```elixir
defp stat_positive_integer(stats, key) when is_map(stats) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stats` - status/metrics данные для API или Dashboard.
- `key` - ключ или идентификатор session/job/cache записи.

### line 355: `defp stat_positive_integer`

```elixir
defp stat_positive_integer(_stats, _key), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_stats` - status/metrics данные для API или Dashboard.
- `_key` - ключ или идентификатор session/job/cache записи.

### line 357: `defp stat_value`

```elixir
defp stat_value(stats, key) when is_atom(key) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stats` - status/metrics данные для API или Dashboard.
- `key` - ключ или идентификатор session/job/cache записи.

### line 361: `defp parse_non_negative_integer`

```elixir
defp parse_non_negative_integer(value) do
```

**Роль.** парсит или нормализует HTTP/API payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp on_play_config`

```elixir
defp on_play_config(%{authMode: "authBackend"}) do
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 375: `defp on_play_config`

```elixir
defp on_play_config(_stream), do: nil
```

**Роль.** читает или изменяет config/runtime settings.

**Параметры.**

- `_stream` - имя камеры/stream или stream config.

### line 377: `defp retention_expiration`

```elixir
defp retention_expiration(retention_days) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 385: `defp read_json_object`

```elixir
defp read_json_object(conn) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 397: `defp read_body`

```elixir
defp read_body(conn, acc) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 422: `defp send_error`

```elixir
defp send_error(conn, :not_found) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:not_found` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `defp send_error`

```elixir
defp send_error(conn, :already_exists) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:already_exists` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 430: `defp send_error`

```elixir
defp send_error(conn, :name_mismatch) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:name_mismatch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 434: `defp send_error`

```elixir
defp send_error(conn, :missing_input_url) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:missing_input_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp send_error`

```elixir
defp send_error(conn, :invalid_inputs) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_inputs` - ключ или идентификатор session/job/cache записи.

### line 442: `defp send_error`

```elixir
defp send_error(conn, :invalid_disabled) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_disabled` - ключ или идентификатор session/job/cache записи.

### line 446: `defp send_error`

```elixir
defp send_error(conn, :invalid_dvr) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_dvr` - ключ или идентификатор session/job/cache записи.

### line 450: `defp send_error`

```elixir
defp send_error(conn, :invalid_dvr_expiration) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_dvr_expiration` - ключ или идентификатор session/job/cache записи.

### line 454: `defp send_error`

```elixir
defp send_error(conn, :invalid_json) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json` - ключ или идентификатор session/job/cache записи.

### line 458: `defp send_error`

```elixir
defp send_error(conn, :invalid_json_object) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:invalid_json_object` - ключ или идентификатор session/job/cache записи.

### line 462: `defp send_error`

```elixir
defp send_error(conn, :body_too_large) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `:body_too_large` - временной диапазон playback/status запроса.

### line 466: `defp send_error`

```elixir
defp send_error(conn, {:body_read_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:body_read_failed, reason}` - HTTP/API payload или request body.

### line 470: `defp send_error`

```elixir
defp send_error(conn, {:invalid_camera, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:invalid_camera, reason}` - имя камеры/stream или stream config.

### line 474: `defp send_error`

```elixir
defp send_error(conn, {:persist_failed, reason}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:persist_failed, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 481: `defp send_error`

```elixir
defp send_error(conn, {:retention_days_exceeds_license_limit, retention_days, limit}) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `{:retention_days_exceeds_license_limit, retention_days, limit}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 489: `defp send_error`

```elixir
defp send_error(conn, reason) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
