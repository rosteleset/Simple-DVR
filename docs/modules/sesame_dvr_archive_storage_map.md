# `SesameDvr.Archive.StorageMap`

Строит карту storage volumes/cameras/index coverage для admin UI.

- Исходник: `lib/sesame_dvr/archive/storage_map.ex`
- Функций/клауза: 66

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Строит карту storage volumes/cameras/index coverage для admin UI. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в archive tooling pipeline.

## Функции

### line 16: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/worker процесс модуля.

**Параметры.**

- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 20: `def snapshot`

```elixir
def snapshot(timeout \\ @call_timeout_ms) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `timeout` - таймаут ожидания ответа в миллисекундах.

### line 26: `def refresh`

```elixir
def refresh(opts \\ [], timeout \\ @call_timeout_ms) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `opts` - keyword/options map с режимами archive/export/storage map операции.
- `timeout` - таймаут ожидания ответа в миллисекундах.

### line 32: `def build_snapshot`

```elixir
def build_snapshot(config \\ Store.get(), opts \\ [])
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 34: `def build_snapshot`

```elixir
def build_snapshot(%Config{} = config, opts) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `config` - конфигурация камеры/storage/runtime.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 76: `def build_snapshot`

```elixir
def build_snapshot(_config, _opts) do
```

**Роль.** публичная функция archive tool модуля.

**Параметры.**

- `_config` - конфигурация камеры/storage/runtime.
- `_opts` - keyword/options map с режимами archive/export/storage map операции.

### line 81: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 94: `def handle_call`

```elixir
def handle_call(:snapshot, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `:snapshot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - временной диапазон архива/export.
- `state` - состояние GenServer/job/cache операции.

### line 98: `def handle_call`

```elixir
def handle_call({:refresh, _opts}, _from, %{task: {_ref, _pid}} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `{:refresh, _opts}` - keyword/options map с режимами archive/export/storage map операции.
- `_from` - временной диапазон архива/export.
- `state` - состояние GenServer/job/cache операции.

### line 102: `def handle_call`

```elixir
def handle_call({:refresh, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `{:refresh, opts}` - keyword/options map с режимами archive/export/storage map операции.
- `_from` - временной диапазон архива/export.
- `state` - состояние GenServer/job/cache операции.

### line 113: `def handle_info`

```elixir
def handle_info({ref, {:ok, snapshot}}, %{task: {ref, _pid}} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `{ref, {:ok, snapshot}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/job/cache операции.

### line 127: `def handle_info`

```elixir
def handle_info({ref, {:error, reason}}, %{task: {ref, _pid}} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `{ref, {:error, reason}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/job/cache операции.

### line 142: `def handle_info`

```elixir
def handle_info({:DOWN, ref, :process, pid, reason}, %{task: {ref, pid}} = state) do
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `{:DOWN, ref, :process, pid, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/job/cache операции.

### line 156: `def handle_info`

```elixir
def handle_info(_message, state), do: {:noreply, state}
```

**Роль.** callback GenServer/OTP lifecycle для archive tool состояния.

**Параметры.**

- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/job/cache операции.

### line 158: `defp start_refresh_task`

```elixir
defp start_refresh_task(task_supervisor, config, opts) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `task_supervisor` - задача export/orphan scan/delete или её идентификатор.
- `config` - конфигурация камеры/storage/runtime.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 167: `defp state_payload`

```elixir
defp state_payload(%{status: "running", started_at: started_at, snapshot: snapshot} = state) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `state` - состояние GenServer/job/cache операции.

### line 178: `defp state_payload`

```elixir
defp state_payload(%{snapshot: snapshot, status: status} = state) when is_map(snapshot) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `state` - состояние GenServer/job/cache операции.

### line 184: `defp state_payload`

```elixir
defp state_payload(%{status: status} = state) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `state` - состояние GenServer/job/cache операции.

### line 195: `defp maybe_put_error`

```elixir
defp maybe_put_error(map, nil), do: map
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 196: `defp maybe_put_error`

```elixir
defp maybe_put_error(map, error), do: Map.put(map, :error, error)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp volume_snapshot`

```elixir
defp volume_snapshot(%Volume{} = volume, opts) do
```

**Роль.** строит/обновляет карту storage coverage.

**Параметры.**

- `volume` - storage volume или volume-level запись карты/cleanup.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 245: `defp volume_error_snapshot`

```elixir
defp volume_error_snapshot(volume, reason, started_ms) do
```

**Роль.** строит/обновляет карту storage coverage.

**Параметры.**

- `volume` - storage volume или volume-level запись карты/cleanup.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 263: `defp camera_hour_snapshots`

```elixir
defp camera_hour_snapshots(volume, camera_names, opts) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `volume` - storage volume или volume-level запись карты/cleanup.
- `camera_names` - имя камеры или camera-level запись archive map.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 282: `defp load_camera_hours`

```elixir
defp load_camera_hours(volume, camera_name, opts) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `volume` - storage volume или volume-level запись карты/cleanup.
- `camera_name` - имя камеры или camera-level запись archive map.
- `opts` - keyword/options map с режимами archive/export/storage map операции.

### line 290: `defp camera_hours_for_volume`

```elixir
defp camera_hours_for_volume(volume, camera_name, hours) when is_map(hours) do
```

**Роль.** строит/обновляет карту storage coverage.

**Параметры.**

- `volume` - storage volume или volume-level запись карты/cleanup.
- `camera_name` - имя камеры или camera-level запись archive map.
- `hours` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 309: `defp aggregate_hours`

```elixir
defp aggregate_hours(rows) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 337: `defp new_hour_bucket`

```elixir
defp new_hour_bucket(row) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `row` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 351: `defp placement_from_unix_ms`

```elixir
defp placement_from_unix_ms(%{from_unix_ms: value}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 353: `defp placement_from_unix_ms`

```elixir
defp placement_from_unix_ms(%{summary: %{from_unix_ms: value}}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 356: `defp placement_from_unix_ms`

```elixir
defp placement_from_unix_ms(%{"from_unix_ms" => value}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp placement_from_unix_ms`

```elixir
defp placement_from_unix_ms(%{"summary" => %{"from_unix_ms" => value}}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 361: `defp placement_from_unix_ms`

```elixir
defp placement_from_unix_ms(_placement), do: nil
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp placement_to_unix_ms`

```elixir
defp placement_to_unix_ms(%{to_unix_ms: value}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 364: `defp placement_to_unix_ms`

```elixir
defp placement_to_unix_ms(%{summary: %{to_unix_ms: value}}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 365: `defp placement_to_unix_ms`

```elixir
defp placement_to_unix_ms(%{"to_unix_ms" => value}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 367: `defp placement_to_unix_ms`

```elixir
defp placement_to_unix_ms(%{"summary" => %{"to_unix_ms" => value}}) when is_integer(value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 370: `defp placement_to_unix_ms`

```elixir
defp placement_to_unix_ms(_placement), do: nil
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 372: `defp placement_count`

```elixir
defp placement_count(%{segment_count: count}) when is_integer(count) and count >= 0, do: count
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 374: `defp placement_count`

```elixir
defp placement_count(%{summary: %{count: count}}) when is_integer(count) and count >= 0, do: count
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 377: `defp placement_count`

```elixir
defp placement_count(%{"segment_count" => count}) when is_integer(count) and count >= 0, do: count
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp placement_count`

```elixir
defp placement_count(%{"summary" => %{"count" => count}}) when is_integer(count) and count >= 0, do: count
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 383: `defp placement_count`

```elixir
defp placement_count(_placement), do: 0
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 385: `defp placement_bytes`

```elixir
defp placement_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 387: `defp placement_bytes`

```elixir
defp placement_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 390: `defp placement_bytes`

```elixir
defp placement_bytes(%{"bytes" => bytes}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 392: `defp placement_bytes`

```elixir
defp placement_bytes(%{"summary" => %{"bytes" => bytes}}) when is_integer(bytes) and bytes >= 0, do: bytes
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 395: `defp placement_bytes`

```elixir
defp placement_bytes(_placement), do: 0
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 397: `defp hour_key_unix_ms`

```elixir
defp hour_key_unix_ms( <<year::binary-size(4), "/", month::binary-size(2), "/", day::binary-size(2), "/", hour::binary-size(2)>> ) do
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `<<year::binary-size(4)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"/"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `month` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"/"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `day` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"/"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `hour` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 415: `defp hour_key_unix_ms`

```elixir
defp hour_key_unix_ms(_hour_key), do: nil
```

**Роль.** строит или нормализует путь/ключ archive сущности.

**Параметры.**

- `_hour_key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp sum_field`

```elixir
defp sum_field(rows, key) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `rows` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 424: `defp min_non_nil`

```elixir
defp min_non_nil(nil, value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 425: `defp min_non_nil`

```elixir
defp min_non_nil(value, nil), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `defp min_non_nil`

```elixir
defp min_non_nil(left, right), do: min(left, right)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 428: `defp max_non_nil`

```elixir
defp max_non_nil(nil, value), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 429: `defp max_non_nil`

```elixir
defp max_non_nil(value, nil), do: value
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 430: `defp max_non_nil`

```elixir
defp max_non_nil(left, right), do: max(left, right)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `right` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 432: `defp format_error`

```elixir
defp format_error(%_{} = error), do: Exception.message(error)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 433: `defp format_error`

```elixir
defp format_error(reason), do: inspect(reason)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 435: `defp unavailable`

```elixir
defp unavailable(reason) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 445: `defp iso_now`

```elixir
defp iso_now, do: DateTime.utc_now() |> DateTime.to_iso8601()
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- Нет явных параметров.

### line 446: `defp monotonic_ms`

```elixir
defp monotonic_ms, do: System.monotonic_time(:millisecond)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- Нет явных параметров.

### line 447: `defp elapsed_ms`

```elixir
defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 449: `defp unix_ms_from_iso`

```elixir
defp unix_ms_from_iso(nil), do: nil
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp unix_ms_from_iso`

```elixir
defp unix_ms_from_iso(value) when is_binary(value) do
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 458: `defp elapsed_wall_ms`

```elixir
defp elapsed_wall_ms(nil), do: nil
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 459: `defp elapsed_wall_ms`

```elixir
defp elapsed_wall_ms(started_ms), do: max(System.system_time(:millisecond) - started_ms, 0)
```

**Роль.** внутренний helper archive tool pipeline.

**Параметры.**

- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
