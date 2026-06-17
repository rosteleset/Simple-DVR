# `SesameDvr.LicenseBlockedRuntime`

Fail-closed runtime behavior при license block.

- Исходник: `lib/sesame_dvr/license_blocked_runtime.ex`
- Функций/клауза: 12

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Fail-closed runtime behavior при license block. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 10: `def apply`

```elixir
def apply(status) when is_map(status) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 34: `def apply`

```elixir
def apply(_status), do: :ok
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 36: `def apply_disabled_feature`

```elixir
def apply_disabled_feature(status, "onvif") when is_map(status) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"onvif"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 51: `def apply_disabled_feature`

```elixir
def apply_disabled_feature(status, "dvr_failover") when is_map(status) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"dvr_failover"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 73: `def apply_disabled_feature`

```elixir
def apply_disabled_feature(_status, _feature), do: :ok
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_feature` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 75: `defp stop_camera`

```elixir
defp stop_camera(camera_name, reason) when is_binary(camera_name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `camera_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 95: `defp stop_camera`

```elixir
defp stop_camera(_camera_name, _reason), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_camera_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 97: `defp runtime_available`

```elixir
defp runtime_available? do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 103: `defp onvif_runtime_available`

```elixir
defp onvif_runtime_available? do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 109: `defp failover_backup_camera`

```elixir
defp failover_backup_camera?(%{failover: %{mode: "backup"}}), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{failover: %{mode: "backup"}})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 110: `defp failover_backup_camera`

```elixir
defp failover_backup_camera?(_camera), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_camera)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 112: `defp blocked_reason`

```elixir
defp blocked_reason(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
