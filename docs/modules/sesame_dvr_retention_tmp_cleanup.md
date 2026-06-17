# `SesameDvr.Retention.TmpCleanup`

Очистка временных файлов, export artifacts и stale staging.

- Исходник: `lib/sesame_dvr/retention/tmp_cleanup.ex`
- Функций/клауза: 29

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Очистка временных файлов, export artifacts и stale staging. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в retention/delete pipeline.

## Функции

### line 31: `def enqueue_export_tmp_deletes`

```elixir
def enqueue_export_tmp_deletes(%Config{} = config, opts \\ []) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 89: `def cleanup_startup_tmp`

```elixir
def cleanup_startup_tmp(%Config{} = config, opts \\ []) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `config` - runtime/configuration snapshot, влияющий на retention cycle.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 131: `def tmp_root`

```elixir
def tmp_root(%Config{dvr_root: root}) when is_binary(root), do: Path.expand(Path.join(root, "tmp"))
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `%Config{}` - runtime/configuration snapshot, влияющий на retention cycle.

### line 134: `def tmp_root`

```elixir
def tmp_root(_config), do: Path.expand("/var/dvr/tmp")
```

**Роль.** публичная функция retention/delete модуля.

**Параметры.**

- `_config` - runtime/configuration snapshot, влияющий на retention cycle.

### line 136: `defp tmp_entries`

```elixir
defp tmp_entries(root, max_entries) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 161: `defp entry`

```elixir
defp entry(root, name) when is_binary(name) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 170: `defp old_regular_file`

```elixir
defp old_regular_file?(%{stat: %{type: :regular}} = entry, now_ms, min_age_ms), do: old_entry?(entry, now_ms, min_age_ms)
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{stat: %{type: :regular}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 173: `defp old_regular_file`

```elixir
defp old_regular_file?(_entry, _now_ms, _min_age_ms), do: {:ok, false}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(_entry, _now_ms, _min_age_ms)` - запись retention/index/cache состояния.

### line 175: `defp old_entry`

```elixir
defp old_entry?(%{stat: %{mtime: mtime}}, now_ms, min_age_ms) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(%{stat: %{mtime: mtime}}, now_ms, min_age_ms) do` - timestamp/deadline/cutoff для retention или TTL логики.

### line 182: `defp mtime_ms`

```elixir
defp mtime_ms({date, time}) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `{date, time}` - timestamp/deadline/cutoff для retention или TTL логики.

### line 189: `defp mtime_ms`

```elixir
defp mtime_ms(_mtime), do: {:error, :bad_mtime}
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_mtime` - timestamp/deadline/cutoff для retention или TTL логики.

### line 191: `defp delete_startup_entry`

```elixir
defp delete_startup_entry(%{path: path, stat: %{type: :directory}}, acc) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 198: `defp delete_startup_entry`

```elixir
defp delete_startup_entry(%{path: path, stat: %{size: size}}, acc) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 205: `defp mark_startup_deleted`

```elixir
defp mark_startup_deleted(acc, bytes) do
```

**Роль.** обрабатывает физическое или логическое удаление archive artifacts.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - размер данных/лимит в байтах или счётчик объёма.

### line 211: `defp enqueue_delete_tasks`

```elixir
defp enqueue_delete_tasks([], _opts), do: :ok
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 213: `defp enqueue_delete_tasks`

```elixir
defp enqueue_delete_tasks(tasks, opts) do
```

**Роль.** ставит, выбирает или коалесит задачи cleanup/delete/index feedback.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.
- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 218: `defp max_entries`

```elixir
defp max_entries(opts) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.

### line 231: `defp option_ms`

```elixir
defp option_ms(opts, key, env_name, app_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `opts` - keyword/options map с runtime, IO, retention или diagnostic flags.
- `key` - ключ или идентификатор cleanup/index/delete сущности.
- `env_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `app_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 237: `defp env_or_app_int`

```elixir
defp env_or_app_int(env_name, app_key, default) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `env_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `app_key` - ключ или идентификатор cleanup/index/delete сущности.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp normalize_int`

```elixir
defp normalize_int(value, _default, min) when is_integer(value) and value >= min, do: value
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp normalize_int`

```elixir
defp normalize_int(value, default, min) when is_binary(value) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 253: `defp normalize_int`

```elixir
defp normalize_int(_value, default, _min), do: default
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 255: `defp glob_match`

```elixir
defp glob_match?(name, globs) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `?(name, globs) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 263: `defp glob_regex`

```elixir
defp glob_regex(glob) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `glob` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 273: `defp sum_task_bytes`

```elixir
defp sum_task_bytes(tasks) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `tasks` - задача cleanup/delete/rebuild или её идентификатор.

### line 280: `defp maybe_log_export_report`

```elixir
defp maybe_log_export_report(%{exportQueuedFiles: 0, exportErrors: 0, exportListError: nil}), do: :ok
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 283: `defp maybe_log_export_report`

```elixir
defp maybe_log_export_report(report) do
```

**Роль.** внутренний helper retention/delete pipeline.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 289: `defp maybe_log_startup_report`

```elixir
defp maybe_log_startup_report(%{startupDeleted: 0, startupErrors: 0, startupListError: nil}), do: :ok
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 292: `defp maybe_log_startup_report`

```elixir
defp maybe_log_startup_report(report) do
```

**Роль.** выполняет startup preparation/cleanup перед обычной работой сервиса.

**Параметры.**

- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
