# `SesameDvr.LicenseTelemetry`

Telemetry по license/runtime для server-side license checks.

- Исходник: `lib/sesame_dvr/license_telemetry.ex`
- Функций/клауза: 33

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Telemetry по license/runtime для server-side license checks. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 11: `def snapshot`

```elixir
def snapshot(opts \\ []) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 32: `defp safe_system_metrics`

```elixir
defp safe_system_metrics(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 45: `defp safe_streams`

```elixir
defp safe_streams do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 53: `defp put_system_telemetry`

```elixir
defp put_system_telemetry(payload, {:ok, %{} = snapshot}) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `{:ok, %{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 60: `defp put_system_telemetry`

```elixir
defp put_system_telemetry(payload, {:error, error}) when is_binary(error) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `{:error, error}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 67: `defp put_system_telemetry`

```elixir
defp put_system_telemetry(payload, _other), do: payload
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 69: `defp put_streams_telemetry`

```elixir
defp put_streams_telemetry(payload, {:ok, streams}) when is_list(streams) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `{:ok, streams}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 73: `defp put_streams_telemetry`

```elixir
defp put_streams_telemetry(payload, {:error, error}) when is_binary(error) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `{:error, error}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `defp put_streams_telemetry`

```elixir
defp put_streams_telemetry(payload, _other), do: payload
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 79: `defp version_summary`

```elixir
defp version_summary(%{} = version) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version` - build/version metadata.

### line 92: `defp version_summary`

```elixir
defp version_summary(_other), do: %{}
```

**Роль.** читает build/version metadata.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 94: `defp host_summary`

```elixir
defp host_summary(%{} = host) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `host` - host fingerprint input/output.

### line 105: `defp host_summary`

```elixir
defp host_summary(_other), do: %{}
```

**Роль.** строит host fingerprint.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 107: `defp system_summary`

```elixir
defp system_summary(%{} = snapshot) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 128: `defp storage_summary`

```elixir
defp storage_summary(%{} = snapshot) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp disk_summary`

```elixir
defp disk_summary(%{} = disk) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 152: `defp disk_summary`

```elixir
defp disk_summary(_other), do: %{}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 154: `defp streams_summary`

```elixir
defp streams_summary(streams) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `streams` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 185: `defp count`

```elixir
defp count(streams, key, expected) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `streams` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 189: `defp count_value`

```elixir
defp count_value(streams, key, expected), do: count(streams, key, expected)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `streams` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 191: `defp count_archive_writing`

```elixir
defp count_archive_writing(streams) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `streams` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp count_archive_problems`

```elixir
defp count_archive_problems(streams) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `streams` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 209: `defp now_iso`

```elixir
defp now_iso(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 215: `defp value`

```elixir
defp value(%{} = map, key) when is_atom(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 225: `defp value`

```elixir
defp value(%{} = map, key) when is_binary(key), do: Map.get(map, key)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 226: `defp value`

```elixir
defp value(_other, _key), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 228: `defp blank`

```elixir
defp blank?(nil), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(nil)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 229: `defp blank`

```elixir
defp blank?(""), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?("")` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 230: `defp blank`

```elixir
defp blank?(_other), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_other)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp compact_map`

```elixir
defp compact_map(%{} = map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp compact_value`

```elixir
defp compact_value(%{} = map), do: compact_map(map)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp compact_value`

```elixir
defp compact_value(list) when is_list(list) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `list` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 256: `defp compact_value`

```elixir
defp compact_value(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
