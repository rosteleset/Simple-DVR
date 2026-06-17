# `SesameDvr.Failover.PeerUrl`

Нормализация URL peer DVR.

- Исходник: `lib/sesame_dvr/failover/peer_url.ex`
- Функций/клауза: 38

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Нормализация URL peer DVR. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 14: `def parse`

```elixir
def parse(nil), do: {:ok, nil}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 15: `def parse`

```elixir
def parse(""), do: {:ok, nil}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 17: `def parse`

```elixir
def parse(url) when is_binary(url) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.

### line 38: `def parse`

```elixir
def parse(_url), do: {:error, :invalid_failover_peer_url}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `_url` - peer DVR URL/config или нормализованный endpoint.

### line 40: `def health_url`

```elixir
def health_url(%__MODULE__{} = peer), do: endpoint_url(peer, ["health"])
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 42: `def recording_status_url`

```elixir
def recording_status_url(%__MODULE__{} = peer), do: camera_url(peer, "recording_status.json")
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 44: `def timeline_ranges_url`

```elixir
def timeline_ranges_url(%__MODULE__{} = peer), do: camera_url(peer, "timeline_ranges.json")
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 46: `def dvr_playlist_url`

```elixir
def dvr_playlist_url(%__MODULE__{} = peer), do: camera_url(peer, "dvr.m3u8")
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 48: `def dvr_playlist_url`

```elixir
def dvr_playlist_url(%__MODULE__{} = peer, from_unix, to_unix)
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 58: `def segments_url`

```elixir
def segments_url(%__MODULE__{} = peer, from_unix, to_unix)
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 66: `def repair_ack_url`

```elixir
def repair_ack_url(%__MODULE__{} = peer), do: endpoint_url(peer, ["repair-ack"])
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 68: `def media_url`

```elixir
def media_url(%__MODULE__{} = peer, path_or_url) when is_binary(path_or_url) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `path_or_url` - peer DVR URL/config или нормализованный endpoint.

### line 84: `def mask`

```elixir
def mask(url) when is_binary(url) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.

### line 105: `def mask`

```elixir
def mask(url), do: url
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.

### line 107: `defp validate_scheme`

```elixir
defp validate_scheme(scheme) when scheme in ["http", "https"], do: :ok
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `scheme` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `defp validate_scheme`

```elixir
defp validate_scheme(_scheme), do: {:error, :invalid_failover_peer_url}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_scheme` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 110: `defp validate_host`

```elixir
defp validate_host(host) when is_binary(host) and host != "", do: :ok
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 111: `defp validate_host`

```elixir
defp validate_host(_host), do: {:error, :invalid_failover_peer_url}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_host` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 113: `defp stream_name_from_path`

```elixir
defp stream_name_from_path(path) when is_binary(path) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 134: `defp stream_name_from_path`

```elixir
defp stream_name_from_path(_path), do: {:error, :invalid_failover_peer_url}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 136: `defp base_url`

```elixir
defp base_url(%URI{} = uri) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp query_token`

```elixir
defp query_token(nil), do: nil
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 150: `defp query_token`

```elixir
defp query_token(query) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 157: `defp endpoint_url`

```elixir
defp endpoint_url(%__MODULE__{} = peer, suffix_parts, extra_query \\ []) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `suffix_parts` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `extra_query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 167: `defp camera_url`

```elixir
defp camera_url(%__MODULE__{} = peer, resource) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `resource` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp append_token`

```elixir
defp append_token(url, nil), do: url
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 174: `defp append_token`

```elixir
defp append_token(url, ""), do: url
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp append_token`

```elixir
defp append_token(url, token) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 181: `defp append_token_once`

```elixir
defp append_token_once(url, nil), do: url
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 182: `defp append_token_once`

```elixir
defp append_token_once(url, ""), do: url
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 184: `defp append_token_once`

```elixir
defp append_token_once(url, token) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 192: `defp token_query_present`

```elixir
defp token_query_present?(url) do
```

**Роль.** проверяет failover API auth.

**Параметры.**

- `?(url) do` - peer DVR URL/config или нормализованный endpoint.

### line 210: `defp append_query`

```elixir
defp append_query(url, []), do: url
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 212: `defp append_query`

```elixir
defp append_query(url, query) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 217: `defp iso8601`

```elixir
defp iso8601(unix) when is_integer(unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 223: `defp empty_to_nil`

```elixir
defp empty_to_nil(nil), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp empty_to_nil`

```elixir
defp empty_to_nil(""), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp empty_to_nil`

```elixir
defp empty_to_nil(value), do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
