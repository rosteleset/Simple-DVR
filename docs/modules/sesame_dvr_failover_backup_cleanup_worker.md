# `SesameDvr.Failover.BackupCleanupWorker`

Periodic worker для BackupCleanup.

- Исходник: `lib/sesame_dvr/failover/backup_cleanup_worker.ex`
- Функций/клауза: 15

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Periodic worker для BackupCleanup. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 16: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/worker/store процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 20: `def status`

```elixir
def status(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 29: `def run_now`

```elixir
def run_now(camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.

### line 34: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 40: `def handle_call`

```elixir
def handle_call({:status, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:status, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 44: `def handle_call`

```elixir
def handle_call({:run_now, camera_name}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `{:run_now, camera_name}` - camera/stream config или failover runtime state.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 62: `def handle_info`

```elixir
def handle_info(:tick, state) do
```

**Роль.** callback GenServer/OTP lifecycle для failover состояния.

**Параметры.**

- `:tick` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 71: `defp poll_backup_cleanup_streams`

```elixir
defp poll_backup_cleanup_streams(state) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `state` - состояние GenServer/worker/event store.

### line 87: `defp schedule`

```elixir
defp schedule(delay_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 91: `defp backup_stream`

```elixir
defp backup_stream?(%Camera{failover: %Failover{mode: "backup"}}), do: true
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(%Camera{failover: %Failover{mode: "backup"}})` - camera/stream config или failover runtime state.

### line 92: `defp backup_stream`

```elixir
defp backup_stream?(_camera), do: false
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `?(_camera)` - camera/stream config или failover runtime state.

### line 94: `defp run_cleanup`

```elixir
defp run_cleanup(config, %Camera{} = camera, state) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `state` - состояние GenServer/worker/event store.

### line 108: `defp cleanup_entry`

```elixir
defp cleanup_entry({:ok, summary}, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `{:ok, summary}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `defp cleanup_entry`

```elixir
defp cleanup_entry({:error, reason}, now_ms) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 126: `defp prune_removed_streams`

```elixir
defp prune_removed_streams(state, cameras) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `state` - состояние GenServer/worker/event store.
- `cameras` - camera/stream config или failover runtime state.
