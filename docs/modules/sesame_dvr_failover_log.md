# `SesameDvr.Failover.Log`

Пишет failover события в per-camera/system logs.

- Исходник: `lib/sesame_dvr/failover/log.ex`
- Функций/клауза: 5

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Пишет failover события в per-camera/system logs. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 7: `def append`

```elixir
def append(camera_name, level, message, meta \\ %{})
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 9: `def append`

```elixir
def append(camera_name, level, message, meta)
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 24: `def append`

```elixir
def append(_camera_name, _level, _message, _meta), do: :ok
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `_camera_name` - camera/stream config или failover runtime state.
- `_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 26: `defp normalize_meta`

```elixir
defp normalize_meta(meta) when is_map(meta), do: meta
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 27: `defp normalize_meta`

```elixir
defp normalize_meta(_meta), do: %{}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
