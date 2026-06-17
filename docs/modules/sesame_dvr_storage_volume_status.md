# `SesameDvr.Storage.VolumeStatus`

Снимает mount/disk usage/status snapshot по configured volumes.

- Исходник: `lib/sesame_dvr/storage/volume_status.ex`
- Функций/клауза: 64

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Снимает mount/disk usage/status snapshot по configured volumes. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 13: `def snapshot`

```elixir
def snapshot(%Config{} = config, opts \\ []) do
```

**Роль.** строит полный status snapshot по volumes.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся volumes, roots и политики.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 49: `def production_readiness`

```elixir
def production_readiness(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** оценивает готовность storage к production записи.

**Параметры.**

- `%{volumes: volumes}` - storage volume, volume id или volume-related status/cursor.

### line 84: `def production_readiness`

```elixir
def production_readiness(_status_snapshot) do
```

**Роль.** оценивает готовность storage к production записи.

**Параметры.**

- `status_snapshot` - снимок состояния volumes/status/cache.

### line 98: `def parse_mountinfo`

```elixir
def parse_mountinfo(content) when is_binary(content) do
```

**Роль.** парсит `/proc/self/mountinfo`.

**Параметры.**

- `content` - аргумент функции; конкретный смысл задаётся pattern match/guard `content`.

### line 104: `def parse_mountinfo`

```elixir
def parse_mountinfo(_content), do: []
```

**Роль.** парсит `/proc/self/mountinfo`.

**Параметры.**

- `content` - аргумент функции; конкретный смысл задаётся pattern match/guard `_content`.

### line 106: `defp volume_status`

```elixir
defp volume_status(%Volume{} = volume, require_mountpoints, mounts, opts) do
```

**Роль.** строит status одной volume.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `require_mountpoints` - аргумент функции; конкретный смысл задаётся pattern match/guard `require_mountpoints`.
- `mounts` - аргумент функции; конкретный смысл задаётся pattern match/guard `mounts`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 169: `defp summary`

```elixir
defp summary(volumes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 183: `defp write_policy`

```elixir
defp write_policy(%WritePolicy{} = policy) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `%WritePolicy{}` - storage write policy, определяющая выбор volume.

### line 192: `defp write_policy`

```elixir
defp write_policy(_policy), do: nil
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `policy` - storage write policy, определяющая выбор volume.

### line 194: `defp volume_enabled?`

```elixir
defp volume_enabled?(volume), do: Map.get(volume, :enabled, true)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.

### line 196: `defp filesystem_groups`

```elixir
defp filesystem_groups(volumes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.

### line 209: `defp maybe_reason`

```elixir
defp maybe_reason(reasons, true, reason), do: [reason | reasons]
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `reasons` - причина ошибки/fallback/rewrite.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `reason` - причина ошибки/fallback/rewrite.

### line 210: `defp maybe_reason`

```elixir
defp maybe_reason(reasons, false, _reason), do: reasons
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `reasons` - причина ошибки/fallback/rewrite.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `reason` - причина ошибки/fallback/rewrite.

### line 212: `defp mounted?`

```elixir
defp mounted?(_root_exists?, mount, mounts, _disk_error) when mounts != [] do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mount` - аргумент функции; конкретный смысл задаётся pattern match/guard `mount`.
- `mounts` - аргумент функции; конкретный смысл задаётся pattern match/guard `mounts`.
- `disk_error` - причина ошибки/fallback/rewrite.

### line 216: `defp mounted?`

```elixir
defp mounted?(root_exists?, _mount, _mounts, nil), do: root_exists?
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mount` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mount`.
- `mounts` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounts`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 217: `defp mounted?`

```elixir
defp mounted?(_root_exists?, _mount, _mounts, _disk_error), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mount` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mount`.
- `mounts` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounts`.
- `disk_error` - причина ошибки/fallback/rewrite.

### line 219: `defp parse_mountinfo_line`

```elixir
defp parse_mountinfo_line(line) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `line` - аргумент функции; конкретный смысл задаётся pattern match/guard `line`.

### line 241: `defp mount_for_path`

```elixir
defp mount_for_path(path, mounts) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `mounts` - аргумент функции; конкретный смысл задаётся pattern match/guard `mounts`.

### line 247: `defp inside_mount?`

```elixir
defp inside_mount?(path, mount_point) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `mount_point` - аргумент функции; конкретный смысл задаётся pattern match/guard `mount_point`.

### line 251: `defp mountinfo_unescape`

```elixir
defp mountinfo_unescape(value) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 259: `defp exists?`

```elixir
defp exists?(path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 266: `defp root_exists?`

```elixir
defp root_exists?(_root, true, _opts), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `root` - filesystem path/root, используемый для чтения или записи storage data.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 267: `defp root_exists?`

```elixir
defp root_exists?(root, _exact_mountpoint?, opts), do: exists?(root, opts)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `root` - filesystem path/root, используемый для чтения или записи storage data.
- `exact_mountpoint?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact_mountpoint?`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 269: `defp df`

```elixir
defp df(path, opts) do
```

**Роль.** получает usage filesystem.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 282: `defp put_default_df_results`

```elixir
defp put_default_df_results(volumes, opts) when is_list(volumes) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 296: `defp put_default_df_results`

```elixir
defp put_default_df_results(_volumes, opts), do: opts
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `volumes` - storage volume, volume id или volume-related status/cursor.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 298: `defp volume_root`

```elixir
defp volume_root(%Volume{root: root}) when is_binary(root), do: Path.expand(root)
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id или volume-related status/cursor.

### line 299: `defp volume_root`

```elixir
defp volume_root(root) when is_binary(root), do: Path.expand(root)
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `root` - filesystem path/root, используемый для чтения или записи storage data.

### line 300: `defp volume_root`

```elixir
defp volume_root(_other), do: nil
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `other` - аргумент функции; конкретный смысл задаётся pattern match/guard `_other`.

### line 302: `defp default_df`

```elixir
defp default_df(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 318: `defp default_df_many`

```elixir
defp default_df_many(paths) when is_list(paths) do
```

**Роль.** батчит `df` по paths.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.

### line 334: `defp default_df_many`

```elixir
defp default_df_many(_paths), do: %{}
```

**Роль.** батчит `df` по paths.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.

### line 336: `defp batch_default_df`

```elixir
defp batch_default_df(paths) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.

### line 356: `defp individual_default_df`

```elixir
defp individual_default_df(paths) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.

### line 360: `defp df_executable`

```elixir
defp df_executable do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 372: `defp parse_df_line`

```elixir
defp parse_df_line(line) when is_binary(line) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `line` - аргумент функции; конкретный смысл задаётся pattern match/guard `line`.

### line 393: `defp parse_df_line`

```elixir
defp parse_df_line(_line), do: {:error, :df_parse_failed}
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `line` - аргумент функции; конкретный смысл задаётся pattern match/guard `_line`.

### line 395: `defp full?`

```elixir
defp full?(%Volume{} = volume, disk) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `disk` - аргумент функции; конкретный смысл задаётся pattern match/guard `disk`.

### line 407: `defp state`

```elixir
defp state(%Volume{enabled: false}, _online?, _read_only?, _full?, _writable?), do: "disabled"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `%Volume{enabled: false}` - storage volume, volume id или volume-related status/cursor.
- `online?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_online?`.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 408: `defp state`

```elixir
defp state(_volume, false, _read_only?, _full?, _writable?), do: "offline"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 409: `defp state`

```elixir
defp state(_volume, true, true, _full?, _writable?), do: "read_only"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 410: `defp state`

```elixir
defp state(_volume, true, _read_only?, true, _writable?), do: "full"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `writable?` - ETS table или имя таблицы cache/metrics.

### line 411: `defp state`

```elixir
defp state(_volume, true, _read_only?, _full?, true), do: "writable"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 412: `defp state`

```elixir
defp state(_volume, true, _read_only?, _full?, false), do: "online"
```

**Роль.** классифицирует состояние volume.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 414: `defp last_error`

```elixir
defp last_error( %Volume{enabled: false}, _root_exists?, _mounted?, _exact?, _require?, _disk_error, _read_only?, _full? ), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{enabled: false}` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 426: `defp last_error`

```elixir
defp last_error( _volume, false, _mounted?, _exact?, _require?, _disk_error, _read_only?, _full? ), do: "root_missing"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 438: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, false, _exact?, _require?, _disk_error, _read_only?, _full? ), do: "not_mounted"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 450: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, _mounted?, false, true, _disk_error, _read_only?, _full? ), do: "mountpoint_required"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 462: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, _mounted?, _exact?, _require?, disk_error, _read_only?, _full? ) when not is_nil(disk_error), do: Atom.to_string(disk_error)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 475: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, _mounted?, _exact?, _require?, _disk_error, true, _full? ), do: "read_only"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 487: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, _mounted?, _exact?, _require?, _disk_error, _read_only?, true ), do: "full"
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 499: `defp last_error`

```elixir
defp last_error( _volume, _root_exists?, _mounted?, _exact?, _require?, _disk_error, _read_only?, _full? ), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `root_exists?` - filesystem path/root, используемый для чтения или записи storage data.
- `mounted?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mounted?`.
- `exact?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_exact?`.
- `require?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_require?`.
- `disk_error` - причина ошибки/fallback/rewrite.
- `read_only?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_read_only?`.
- `full?` - аргумент функции; конкретный смысл задаётся pattern match/guard `_full?`.

### line 511: `defp catalog_counts`

```elixir
defp catalog_counts(_volume, false), do: {0, 0}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 513: `defp catalog_counts`

```elixir
defp catalog_counts(%Volume{} = volume, true) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%Volume{}` - storage volume, volume id или volume-related status/cursor.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 520: `defp count_catalog`

```elixir
defp count_catalog(cameras) when is_map(cameras) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `cameras` - имя камеры или camera-level ключ.

### line 541: `defp parse_int`

```elixir
defp parse_int(nil), do: nil
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 542: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 544: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 551: `defp blocks_to_bytes`

```elixir
defp blocks_to_bytes(nil), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 552: `defp blocks_to_bytes`

```elixir
defp blocks_to_bytes(blocks), do: blocks * 1024
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `blocks` - аргумент функции; конкретный смысл задаётся pattern match/guard `blocks`.

### line 554: `defp percent_value`

```elixir
defp percent_value(value, _total, _used) when is_binary(value) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `_total`.
- `used` - аргумент функции; конкретный смысл задаётся pattern match/guard `_used`.

### line 564: `defp percent_value`

```elixir
defp percent_value(_value, total, used) when is_integer(total) and total > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `total`.
- `used` - аргумент функции; конкретный смысл задаётся pattern match/guard `used`.

### line 568: `defp percent_value`

```elixir
defp percent_value(_value, _total, _used), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `_total`.
- `used` - аргумент функции; конкретный смысл задаётся pattern match/guard `_used`.

### line 570: `defp read_mountinfo`

```elixir
defp read_mountinfo do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.
