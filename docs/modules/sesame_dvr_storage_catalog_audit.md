# `SesameDvr.Storage.CatalogAudit`

Проверки консистентности catalog/indexes и диагностический аудит storage-иерархии.

- Исходник: `lib/sesame_dvr/storage/catalog_audit.ex`
- Функций/клауза: 23

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Проверки консистентности catalog/indexes и диагностический аудит storage-иерархии. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 13: `def start_async`

```elixir
def start_async(%Config{} = config, opts \\ []) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 27: `def audit`

```elixir
def audit(%Config{} = config, opts \\ []) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 53: `def audit_volume`

```elixir
def audit_volume(%Config{} = config, volume_id, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 103: `defp audit_volume_report`

```elixir
defp audit_volume_report(%Volume{} = volume, %{online: true} = status, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 157: `defp audit_volume_report`

```elixir
defp audit_volume_report(%Volume{} = volume, status, _opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 174: `defp audit_rebuild_opts`

```elixir
defp audit_rebuild_opts(opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 181: `defp maybe_put_hour_index_rebuild_mode_opts`

```elixir
defp maybe_put_hour_index_rebuild_mode_opts(opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 194: `defp maybe_put_catalog_rebuild_mode`

```elixir
defp maybe_put_catalog_rebuild_mode(report, opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 208: `defp volume_report_status`

```elixir
defp volume_report_status(%{status: "audited"}), do: "ok"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 209: `defp volume_report_status`

```elixir
defp volume_report_status(%{status: status}) when is_binary(status), do: status
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 210: `defp volume_report_status`

```elixir
defp volume_report_status(_report), do: "error"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 212: `defp skip_reason`

```elixir
defp skip_reason(nil), do: "status_unavailable"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 213: `defp skip_reason`

```elixir
defp skip_reason(%{lastError: error}) when is_binary(error), do: error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 214: `defp skip_reason`

```elixir
defp skip_reason(%{state: state}) when is_binary(state), do: state
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp skip_reason`

```elixir
defp skip_reason(_status), do: "offline"
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 217: `defp report_status`

```elixir
defp report_status(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.

### line 225: `defp summary`

```elixir
defp summary(volumes) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volumes` - storage volume, volume id/root или volume-level key.

### line 238: `defp catalog_counts`

```elixir
defp catalog_counts(%{cameras: cameras}) when is_map(cameras) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp catalog_counts`

```elixir
defp catalog_counts(%{ cameras: cameras, hours: hours, segments: segments, retention_pending: retention_pending }) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `defp catalog_counts`

```elixir
defp catalog_counts(_catalog), do: {0, 0, 0, 0}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_catalog` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 282: `defp emit_progress`

```elixir
defp emit_progress(opts, update) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 296: `defp log_report`

```elixir
defp log_report(%{status: "ok"} = report) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp log_report`

```elixir
defp log_report(report) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
