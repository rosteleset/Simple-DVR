# `SesameDvr.Failover.StreamPolicy`

Правила active/passive stream playback/runtime policy.

- Исходник: `lib/sesame_dvr/failover/stream_policy.ex`
- Функций/клауза: 8

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Правила active/passive stream playback/runtime policy. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 8: `def backup_stream`

```elixir
def backup_stream?(%Camera{failover: %Camera.Failover{mode: "backup"}}), do: true
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(%Camera{failover: %Camera.Failover{mode: "backup"}})` - camera/stream config или failover runtime state.

### line 9: `def backup_stream`

```elixir
def backup_stream?(%Camera{}), do: false
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(%Camera{})` - camera/stream config или failover runtime state.

### line 11: `def backup_stream`

```elixir
def backup_stream?(stream_name) when is_binary(stream_name) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(stream_name)` - camera/stream config или failover runtime state.

### line 18: `def backup_stream`

```elixir
def backup_stream?(_stream), do: false
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(_stream)` - camera/stream config или failover runtime state.

### line 20: `def count_playback`

```elixir
def count_playback?(stream_or_camera), do: not backup_stream?(stream_or_camera)
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `?(stream_or_camera)` - camera/stream config или failover runtime state.

### line 22: `defp fetch_camera`

```elixir
defp fetch_camera(stream_name) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream_name` - camera/stream config или failover runtime state.

### line 37: `defp camera_by_name`

```elixir
defp camera_by_name(%Config{cameras: cameras}, stream_name) when is_list(cameras) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%Config{}` - failover/license/config policy snapshot.
- `stream_name` - camera/stream config или failover runtime state.

### line 44: `defp camera_by_name`

```elixir
defp camera_by_name(_config, _stream_name), do: :error
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_config` - failover/license/config policy snapshot.
- `_stream_name` - camera/stream config или failover runtime state.
