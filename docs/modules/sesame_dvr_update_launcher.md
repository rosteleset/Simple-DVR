# `SesameDvr.UpdateLauncher`

Запуск installer/update launcher и support tools из runtime/API.

- Исходник: `lib/sesame_dvr/update_launcher.ex`
- Функций/клауза: 70

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Запуск installer/update launcher и support tools из runtime/API. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 16: `def status`

```elixir
def status(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 23: `def clear_status_cache`

```elixir
def clear_status_cache do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 30: `defp build_status`

```elixir
defp build_status(opts) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 38: `def start`

```elixir
def start(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 66: `def rollback`

```elixir
def rollback(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 99: `defp launcher_status`

```elixir
defp launcher_status(opts) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 119: `defp cached_status`

```elixir
defp cached_status(opts, ttl_ms) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `ttl_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 134: `defp status_cache_ttl_ms`

```elixir
defp status_cache_ttl_ms(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 144: `defp status_cache_key`

```elixir
defp status_cache_key(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 165: `defp cache_get`

```elixir
defp cache_get(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 178: `defp cache_put`

```elixir
defp cache_put(key, value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 187: `defp ensure_cache_table`

```elixir
defp ensure_cache_table do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 206: `defp rollback_status`

```elixir
defp rollback_status(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 220: `defp configured`

```elixir
defp configured?(%{loadState: "loaded"}, _opts), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{loadState: "loaded"}, _opts)` - keyword/options map с license/update/hot patch flags.

### line 221: `defp configured`

```elixir
defp configured?(_systemd, opts), do: Keyword.get(opts, :configured, false)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_systemd, opts)` - keyword/options map с license/update/hot patch flags.

### line 223: `defp running`

```elixir
defp running?(%{activeState: state}, _status_doc) when state in ["activating", "active"], do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{activeState: state}, _status_doc)` - состояние GenServer/license/update/hotpatch процесса.

### line 226: `defp running`

```elixir
defp running?(_systemd, %{"status" => "running"}), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_systemd, %{"status"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 227: `defp running`

```elixir
defp running?(_systemd, _status_doc), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_systemd, _status_doc)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 229: `defp launcher_status_name`

```elixir
defp launcher_status_name(_systemd, %{"status" => status}, true, true)
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_systemd` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 233: `defp launcher_status_name`

```elixir
defp launcher_status_name(_systemd, _status_doc, _configured, true), do: "running"
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_systemd` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status_doc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_configured` - runtime/config snapshot, влияющий на license/update behavior.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 235: `defp launcher_status_name`

```elixir
defp launcher_status_name(_systemd, %{"status" => status}, true, false) when is_binary(status), do: status
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_systemd` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 238: `defp launcher_status_name`

```elixir
defp launcher_status_name(%{result: "success"}, _status_doc, true, false), do: "success"
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status_doc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 240: `defp launcher_status_name`

```elixir
defp launcher_status_name(%{result: result}, _status_doc, true, false)
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status_doc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp launcher_status_name`

```elixir
defp launcher_status_name(_systemd, _status_doc, false, false), do: "not_configured"
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_systemd` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status_doc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp launcher_status_name`

```elixir
defp launcher_status_name(_systemd, _status_doc, true, false), do: "idle"
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_systemd` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status_doc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 246: `defp unit_name`

```elixir
defp unit_name(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 253: `defp rollback_unit_name`

```elixir
defp rollback_unit_name(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 260: `defp status_path`

```elixir
defp status_path(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 267: `defp rollback_state_path`

```elixir
defp rollback_state_path(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 274: `defp log_path`

```elixir
defp log_path(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 281: `defp state_dir`

```elixir
defp state_dir(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 288: `defp read_status_doc`

```elixir
defp read_status_doc(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 297: `defp read_log_tail`

```elixir
defp read_log_tail(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 309: `defp log_tail_data_to_string`

```elixir
defp log_tail_data_to_string(:eof), do: ""
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:eof` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 310: `defp log_tail_data_to_string`

```elixir
defp log_tail_data_to_string(data) when is_binary(data), do: data
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 312: `defp rollback_available`

```elixir
defp rollback_available?(%{"available" => false}), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{"available"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp rollback_available`

```elixir
defp rollback_available?(%{"previous" => %{"releasePath" => path}})
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{"previous"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 319: `defp rollback_available`

```elixir
defp rollback_available?(_state), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_state)` - состояние GenServer/license/update/hotpatch процесса.

### line 321: `defp systemd_status`

```elixir
defp systemd_status(unit, opts, kind) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `unit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 356: `defp systemd_opt_key`

```elixir
defp systemd_opt_key(:rollback), do: :rollback_systemd
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:rollback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp systemd_opt_key`

```elixir
defp systemd_opt_key(_kind), do: :systemd
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 359: `defp systemd_env_key`

```elixir
defp systemd_env_key(:rollback), do: :rollback_systemd_status
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:rollback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp systemd_env_key`

```elixir
defp systemd_env_key(_kind), do: :update_systemd_status
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 362: `defp systemctl_show_opt_key`

```elixir
defp systemctl_show_opt_key(:rollback), do: :rollback_systemctl_show
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:rollback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp systemctl_show_opt_key`

```elixir
defp systemctl_show_opt_key(_kind), do: :systemctl_show
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 365: `defp systemctl_show_env_key`

```elixir
defp systemctl_show_env_key(:rollback), do: :rollback_systemctl_show
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:rollback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 366: `defp systemctl_show_env_key`

```elixir
defp systemctl_show_env_key(_kind), do: :update_systemctl_show
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_kind` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp normalize_systemd_result`

```elixir
defp normalize_systemd_result({:ok, value}), do: normalize_systemd_status(value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, value}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 370: `defp normalize_systemd_result`

```elixir
defp normalize_systemd_result({:error, reason}), do: %{loadState: "error", error: inspect(reason)}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp normalize_systemd_result`

```elixir
defp normalize_systemd_result(value), do: normalize_systemd_status(value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 375: `defp normalize_systemd_status`

```elixir
defp normalize_systemd_status(%{} = status), do: status
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp normalize_systemd_status`

```elixir
defp normalize_systemd_status(_other), do: %{loadState: "unknown"}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 378: `defp parse_systemctl_show`

```elixir
defp parse_systemctl_show(output) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `output` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp start_unit`

```elixir
defp start_unit(unit, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `unit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 435: `defp normalize_start_result`

```elixir
defp normalize_start_result(:ok), do: {:ok, %{exitStatus: 0, output: ""}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 436: `defp normalize_start_result`

```elixir
defp normalize_start_result({:ok, value}) when is_map(value), do: {:ok, value}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, value}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 438: `defp normalize_start_result`

```elixir
defp normalize_start_result({:ok, output}) when is_binary(output), do: {:ok, %{exitStatus: 0, output: output}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, output}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 441: `defp normalize_start_result`

```elixir
defp normalize_start_result({:error, reason}), do: {:error, reason}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 442: `defp normalize_start_result`

```elixir
defp normalize_start_result(other), do: {:error, {:invalid_start_result, other}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 444: `defp start_error`

```elixir
defp start_error({:start_failed, status, output}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:start_failed, status, output}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 448: `defp start_error`

```elixir
defp start_error(reason) when is_atom(reason), do: %{code: Atom.to_string(reason)}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 449: `defp start_error`

```elixir
defp start_error(reason), do: %{code: "start_failed", reason: inspect(reason)}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp system_cmd`

```elixir
defp system_cmd(opts, command, args, cmd_opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `args` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cmd_opts` - keyword/options map с license/update/hot patch flags.

### line 460: `defp systemctl_path`

```elixir
defp systemctl_path(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 466: `defp sudo_path`

```elixir
defp sudo_path(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 472: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 479: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 481: `defp blank_to_nil`

```elixir
defp blank_to_nil(""), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 482: `defp blank_to_nil`

```elixir
defp blank_to_nil(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 484: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
