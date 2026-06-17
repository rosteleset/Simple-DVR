# `SesameDvr.Retention.Diagnostics`

Сбор детальной retention/delete/index диагностики для Dashboard.

- Исходник: `lib/sesame_dvr/retention/diagnostics.ex`
- Функций/клауза: 13

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Сбор детальной retention/delete/index диагностики для Dashboard. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 8: `def camera_index_totals`

```elixir
def camera_index_totals(config \\ Store.get())
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 10: `def camera_index_totals`

```elixir
def camera_index_totals(%Config{} = config) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 18: `def camera_index_totals`

```elixir
def camera_index_totals(_config) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 32: `defp volume_index_totals`

```elixir
defp volume_index_totals(volume) do
```

**Роль.** обновляет или диагностирует index mutation/tombstone feedback.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level cleanup key.

### line 46: `defp count_camera_summaries`

```elixir
defp count_camera_summaries(cameras) when is_map(cameras) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `cameras` - имя камеры, camera config или camera-level cleanup key.

### line 76: `defp count_legacy_hours`

```elixir
defp count_legacy_hours(hours) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `hours` - hour key/path или hour-level retention/index record.

### line 91: `defp aggregate_volume_totals`

```elixir
defp aggregate_volume_totals(totals, volume_count) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `totals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_count` - storage volume, volume id/root или volume-level cleanup key.

### line 111: `defp sum_field`

```elixir
defp sum_field(items, key), do: Enum.reduce(items, 0, &(&2 + int_value(&1, key)))
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `items` - запись retention/index/cache состояния.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 113: `defp int_value`

```elixir
defp int_value(map, key) when is_map(map) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор cleanup/index/delete сущности.

### line 120: `defp int_value`

```elixir
defp int_value(_map, _key), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор cleanup/index/delete сущности.

### line 122: `defp placement_count`

```elixir
defp placement_count(%{segment_count: count}) when is_integer(count), do: count
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 123: `defp placement_count`

```elixir
defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 124: `defp placement_count`

```elixir
defp placement_count(_placement), do: 0
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_placement` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
