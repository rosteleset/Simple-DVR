# `SesameDvr.LicenseGuard`

Runtime license state, checks, protected feature gates.

- Исходник: `lib/sesame_dvr/license_guard.ex`
- Функций/клауза: 117

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Runtime license state, checks, protected feature gates. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 29: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/license/update процесс.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 39: `def status`

```elixir
def status(server \\ __MODULE__) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 46: `def refresh`

```elixir
def refresh(server \\ __MODULE__) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 53: `def renew_lease`

```elixir
def renew_lease(server \\ __MODULE__, timeout \\ @renew_call_timeout_ms) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 60: `def valid`

```elixir
def valid?(server \\ __MODULE__) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `?(server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 64: `def require_valid`

```elixir
def require_valid(server \\ __MODULE__) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 71: `def require_feature`

```elixir
def require_feature(feature, server \\ __MODULE__) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `feature` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 75: `def require_any_feature`

```elixir
def require_any_feature(features, server \\ __MODULE__)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `def require_any_feature`

```elixir
def require_any_feature(feature, server) when is_binary(feature) or is_atom(feature) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `feature` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 81: `def require_any_feature`

```elixir
def require_any_feature(features, server) when is_list(features) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 90: `def limit`

```elixir
def limit(name, default \\ nil, server \\ __MODULE__) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 96: `def retention_days_limit`

```elixir
def retention_days_limit(server \\ __MODULE__) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 102: `def require_limit_available`

```elixir
def require_limit_available(name, used, server \\ __MODULE__)
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 112: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для license/update состояния.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 136: `def handle_call`

```elixir
def handle_call(:status, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для license/update состояния.

**Параметры.**

- `:status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 141: `def handle_call`

```elixir
def handle_call(:refresh, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для license/update состояния.

**Параметры.**

- `:refresh` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 151: `def handle_call`

```elixir
def handle_call(:renew_lease, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для license/update состояния.

**Параметры.**

- `:renew_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 173: `def handle_info`

```elixir
def handle_info(:refresh, state) do
```

**Роль.** callback GenServer/OTP lifecycle для license/update состояния.

**Параметры.**

- `:refresh` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 182: `defp resolve_server`

```elixir
defp resolve_server(__MODULE__), do: Process.whereis(__MODULE__)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `__MODULE__` - BEAM module или compiled module bytes для hot patch.

### line 183: `defp resolve_server`

```elixir
defp resolve_server(pid) when is_pid(pid), do: pid
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `pid` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 184: `defp resolve_server`

```elixir
defp resolve_server(server), do: server
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 186: `defp refresh_state`

```elixir
defp refresh_state(state) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 214: `defp fast_reads`

```elixir
defp fast_reads?, do: @fast_reads
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 216: `defp cached_status`

```elixir
defp cached_status(__MODULE__) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `__MODULE__` - BEAM module или compiled module bytes для hot patch.

### line 225: `defp cached_status`

```elixir
defp cached_status(_server), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_server` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 227: `defp publish_status_cache`

```elixir
defp publish_status_cache(%{name: __MODULE__, status: status} = state) when is_map(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 232: `defp publish_status_cache`

```elixir
defp publish_status_cache(state), do: state
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 234: `defp build_status`

```elixir
defp build_status( status_opts, lease_opts \\ [], refresh_interval_ms \\ @default_refresh_interval_ms, renewal_opts \\ [] ) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `status_opts` - keyword/options map с license/update/hot patch flags.
- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `refresh_interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `renewal_opts` - keyword/options map с license/update/hot patch flags.

### line 258: `defp effective_status`

```elixir
defp effective_status(offline, lease) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 277: `defp effective_valid_status`

```elixir
defp effective_valid_status(%{status: "grace"} = lease) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 287: `defp effective_valid_status`

```elixir
defp effective_valid_status(_lease), do: %{valid: true, reason: nil, message: nil}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 289: `defp status_name`

```elixir
defp status_name(offline, _lease, %{valid: false}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 296: `defp status_name`

```elixir
defp status_name(offline, _lease, %{valid: true}), do: offline.status
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 298: `defp top_level_error`

```elixir
defp top_level_error(%{valid: false, reason: reason, message: message}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 302: `defp top_level_error`

```elixir
defp top_level_error(_effective), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_effective` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 304: `defp load_anchor`

```elixir
defp load_anchor(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 353: `defp require_anchor_path`

```elixir
defp require_anchor_path(nil, true), do: {:missing, "missing_anchor"}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 354: `defp require_anchor_path`

```elixir
defp require_anchor_path(nil, false), do: {:missing, nil}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp require_anchor_path`

```elixir
defp require_anchor_path(path, _required), do: {:ok, path}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `_required` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp require_anchor_metadata_path`

```elixir
defp require_anchor_metadata_path(nil), do: {:error, "missing_anchor_metadata"}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `defp require_anchor_metadata_path`

```elixir
defp require_anchor_metadata_path(path), do: {:ok, path}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 360: `defp load_anchor_path`

```elixir
defp load_anchor_path(path, metadata) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp load_or_refresh_anchor`

```elixir
defp load_or_refresh_anchor(path, expected_sha, expected_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `expected_sha` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_key` - token/signature/key для проверки license/update integrity.

### line 393: `defp loaded_anchor_matches`

```elixir
defp loaded_anchor_matches?( %{loaded: true, valid: true} = status, path, expected_sha, expected_key ) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?( %{loaded: true, valid: true}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 404: `defp loaded_anchor_matches`

```elixir
defp loaded_anchor_matches?(_status, _path, _expected_sha, _expected_key), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_status, _path, _expected_sha, _expected_key)` - token/signature/key для проверки license/update integrity.

### line 406: `defp blank_or_equal`

```elixir
defp blank_or_equal?(nil, _actual, _case_insensitive), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(nil, _actual, _case_insensitive)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 407: `defp blank_or_equal`

```elixir
defp blank_or_equal?("", _actual, _case_insensitive), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?("", _actual, _case_insensitive)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp blank_or_equal`

```elixir
defp blank_or_equal?(expected, actual, true) when is_binary(actual) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(expected, actual, true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp blank_or_equal`

```elixir
defp blank_or_equal?(expected, actual, _case_insensitive), do: expected == actual
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(expected, actual, _case_insensitive)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 415: `defp read_anchor_metadata`

```elixir
defp read_anchor_metadata(nil), do: {:ok, %{}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp read_anchor_metadata`

```elixir
defp read_anchor_metadata(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 428: `defp anchor_metadata_candidates`

```elixir
defp anchor_metadata_candidates(opts, state_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `state_dir` - состояние GenServer/license/update/hotpatch процесса.

### line 439: `defp anchor_path_candidates`

```elixir
defp anchor_path_candidates(opts, state_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `state_dir` - состояние GenServer/license/update/hotpatch процесса.

### line 449: `defp anchor_state_dir`

```elixir
defp anchor_state_dir(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 455: `defp first_existing_path`

```elixir
defp first_existing_path(paths) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `paths` - путь к artifact, manifest, journal или executable файлу.

### line 462: `defp anchor_required`

```elixir
defp anchor_required?(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(opts) do` - keyword/options map с license/update/hot patch flags.

### line 466: `defp version_anchor_required`

```elixir
defp version_anchor_required? do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 476: `defp anchor_metadata_string`

```elixir
defp anchor_metadata_string(metadata, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 483: `defp anchor_metadata_abi`

```elixir
defp anchor_metadata_abi(metadata) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 493: `defp normalize_anchor_reason`

```elixir
defp normalize_anchor_reason(reason) when is_binary(reason), do: reason
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 494: `defp normalize_anchor_reason`

```elixir
defp normalize_anchor_reason(reason), do: inspect(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 496: `defp native_guard_status`

```elixir
defp native_guard_status do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- Нет явных параметров.

### line 517: `defp validate_required_anchor_functions`

```elixir
defp validate_required_anchor_functions(status, true) when is_map(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 529: `defp validate_required_anchor_functions`

```elixir
defp validate_required_anchor_functions(status, _required), do: status
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_required` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp validate_native_anchor_capabilities`

```elixir
defp validate_native_anchor_capabilities(capabilities, %{anchorRequired: true}, anchor)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `capabilities` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 546: `defp validate_native_anchor_capabilities`

```elixir
defp validate_native_anchor_capabilities(capabilities, _license, _anchor), do: capabilities
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `capabilities` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_license` - license payload, decoded claims или serialized license data.
- `_anchor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 548: `defp missing_anchor_functions`

```elixir
defp missing_anchor_functions(%{} = status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 558: `defp missing_anchor_functions`

```elixir
defp missing_anchor_functions(_status), do: @required_anchor_functions
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 560: `defp truthy_map_value`

```elixir
defp truthy_map_value?(map, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(map, key) do` - token/signature/key для проверки license/update integrity.

### line 565: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 572: `defp schedule_refresh`

```elixir
defp schedule_refresh(%{refresh_interval_ms: interval} = state)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 577: `defp schedule_refresh`

```elixir
defp schedule_refresh(state), do: %{state | timer: nil}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 579: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer: nil} = state), do: state
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 581: `defp cancel_timer`

```elixir
defp cancel_timer(%{timer: timer} = state) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 586: `defp maybe_apply_blocked_runtime`

```elixir
defp maybe_apply_blocked_runtime(state, status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 594: `defp blocked_transition`

```elixir
defp blocked_transition?(old_status, new_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(old_status, new_status) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 598: `defp effective_valid`

```elixir
defp effective_valid?(%{effective: %{valid: valid}}), do: valid
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{effective: %{valid: valid}})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 599: `defp effective_valid`

```elixir
defp effective_valid?(%{valid: valid}), do: valid
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{valid: valid})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 600: `defp effective_valid`

```elixir
defp effective_valid?(_status), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_status)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 602: `defp start_blocked_runtime_task`

```elixir
defp start_blocked_runtime_task(nil, _status), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 604: `defp start_blocked_runtime_task`

```elixir
defp start_blocked_runtime_task(blocked_runtime, status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `blocked_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 613: `defp maybe_apply_disabled_feature_runtime`

```elixir
defp maybe_apply_disabled_feature_runtime(state, status, feature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `feature` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 621: `defp disabled_feature_transition`

```elixir
defp disabled_feature_transition?(old_status, new_status, feature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(old_status, new_status, feature) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp feature_allowed_for_status`

```elixir
defp feature_allowed_for_status?(nil, _feature), do: nil
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(nil, _feature)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 628: `defp feature_allowed_for_status`

```elixir
defp feature_allowed_for_status?(status, feature) when is_map(status) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(status, feature)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 638: `defp feature_allowed_for_status`

```elixir
defp feature_allowed_for_status?(_status, _feature), do: nil
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_status, _feature)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 640: `defp start_disabled_feature_runtime_task`

```elixir
defp start_disabled_feature_runtime_task(status, feature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `feature` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp invoke_blocked_runtime`

```elixir
defp invoke_blocked_runtime(blocked_runtime, status) when is_function(blocked_runtime, 1) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `blocked_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 657: `defp invoke_blocked_runtime`

```elixir
defp invoke_blocked_runtime({module, function, extra_args}, status)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{module, function, extra_args}` - BEAM module или compiled module bytes для hot patch.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 666: `defp invoke_blocked_runtime`

```elixir
defp invoke_blocked_runtime(_blocked_runtime, _status), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_blocked_runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 668: `defp default_blocked_runtime`

```elixir
defp default_blocked_runtime(__MODULE__) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `__MODULE__` - BEAM module или compiled module bytes для hot patch.

### line 672: `defp default_blocked_runtime`

```elixir
defp default_blocked_runtime(_name), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 674: `defp refresh_interval_ms`

```elixir
defp refresh_interval_ms(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 688: `defp next_refresh_at`

```elixir
defp next_refresh_at(interval) when is_integer(interval) and interval > 0 do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 694: `defp next_refresh_at`

```elixir
defp next_refresh_at(_interval), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_interval` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 696: `defp require_valid_status`

```elixir
defp require_valid_status(%{effective: %{valid: true}}), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 698: `defp require_valid_status`

```elixir
defp require_valid_status(%{effective: %{reason: reason}}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 702: `defp license_features`

```elixir
defp license_features(current) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 706: `defp license_limits`

```elixir
defp license_limits(current) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 710: `defp inherited_lease_opts`

```elixir
defp inherited_lease_opts(lease_opts, status_opts, offline) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `status_opts` - keyword/options map с license/update/hot patch flags.
- `offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 723: `defp put_if_missing`

```elixir
defp put_if_missing(opts, _key, nil), do: opts
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `_key` - token/signature/key для проверки license/update integrity.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 725: `defp put_if_missing`

```elixir
defp put_if_missing(opts, key, value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `key` - token/signature/key для проверки license/update integrity.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 729: `defp lease_value_or_offline`

```elixir
defp lease_value_or_offline(current, key, offline_value) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `offline_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 740: `defp lease_active_for_capabilities`

```elixir
defp lease_active_for_capabilities?(current) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(current) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 745: `defp require_parsed_limit_available`

```elixir
defp require_parsed_limit_available(limit, used) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 753: `defp normalize_retention_days_limit`

```elixir
defp normalize_retention_days_limit(value) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 760: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(_current, _current_features, []), do: :ok
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_current, _current_features, [])` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 762: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(current, nil, features) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(current, nil, features) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 766: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(current, [], features) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(current, [], features) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 770: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(_current, current_features, features)
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_current, current_features, features)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 779: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(_current, current_features, features) when is_map(current_features) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_current, current_features, features)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp any_feature_allowed`

```elixir
defp any_feature_allowed?(_current, _current_features, features), do: disabled_features_error(features)
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_current, _current_features, features)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 790: `defp missing_features_result`

```elixir
defp missing_features_result(current, features) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 798: `defp license_not_required`

```elixir
defp license_not_required?(current) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(current) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 802: `defp disabled_features_error`

```elixir
defp disabled_features_error([feature]), do: {:error, {:feature_disabled, feature}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `[feature]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 803: `defp disabled_features_error`

```elixir
defp disabled_features_error(features), do: {:error, {:feature_disabled, features}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `features` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 805: `defp feature_enabled`

```elixir
defp feature_enabled?(features, feature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(features, feature) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
