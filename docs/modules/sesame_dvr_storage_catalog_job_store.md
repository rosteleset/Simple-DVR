# `SesameDvr.Storage.CatalogJobStore`

Хранилище состояния долгих rebuild/repair catalog jobs для UI и API.

- Исходник: `lib/sesame_dvr/storage/catalog_job_store.ex`
- Функций/клауза: 94

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Хранилище состояния долгих rebuild/repair catalog jobs для UI и API. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 22: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/queue/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 26: `def start_volume_job`

```elixir
def start_volume_job(%Config{} = config, volume_id, opts \\ []) when is_binary(volume_id) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 35: `def start_camera_job`

```elixir
def start_camera_job(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 41: `def get`

```elixir
def get(job_id) when is_binary(job_id) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.

### line 47: `def list`

```elixir
def list(filters \\ %{}) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `filters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 53: `def cancel`

```elixir
def cancel(job_id) when is_binary(job_id) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.

### line 59: `def set_concurrency`

```elixir
def set_concurrency(job_id, value) when is_binary(job_id) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 65: `def current_concurrency`

```elixir
def current_concurrency(job_id) when is_binary(job_id) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.

### line 71: `def update_progress`

```elixir
def update_progress(job_id, progress) when is_binary(job_id) and is_map(progress) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 77: `def complete`

```elixir
def complete(job_id, result) when is_binary(job_id) do
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `def init`

```elixir
def init(_opts) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 89: `def handle_call`

```elixir
def handle_call({:start_volume_job, config, volume_id, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:start_volume_job, config, volume_id, opts}` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 115: `def handle_call`

```elixir
def handle_call({:start_camera_job, config, camera_name, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:start_camera_job, config, camera_name, opts}` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 146: `def handle_call`

```elixir
def handle_call({:get, job_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:get, job_id}` - описание rebuild/repair job или его идентификатор.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 154: `def handle_call`

```elixir
def handle_call({:list, filters}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:list, filters}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 166: `def handle_call`

```elixir
def handle_call({:cancel, job_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:cancel, job_id}` - описание rebuild/repair job или его идентификатор.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 183: `def handle_call`

```elixir
def handle_call({:set_concurrency, job_id, value}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:set_concurrency, job_id, value}` - описание rebuild/repair job или его идентификатор.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 215: `def handle_call`

```elixir
def handle_call({:current_concurrency, job_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:current_concurrency, job_id}` - описание rebuild/repair job или его идентификатор.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 226: `def handle_cast`

```elixir
def handle_cast({:update_progress, job_id, progress}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:update_progress, job_id, progress}` - описание rebuild/repair job или его идентификатор.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 250: `def handle_cast`

```elixir
def handle_cast({:complete, job_id, result}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:complete, job_id, result}` - описание rebuild/repair job или его идентификатор.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 267: `def handle_info`

```elixir
def handle_info({:DOWN, monitor, :process, _pid, reason}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для внутреннего состояния процесса.

**Параметры.**

- `{:DOWN, monitor, :process, _pid, reason}` - ключ или идентификатор записи/задачи/индекса.
- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.

### line 280: `defp start_job`

```elixir
defp start_job(state, job_fun) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `job_fun` - описание rebuild/repair job или его идентификатор.

### line 303: `defp run_volume_job`

```elixir
defp run_volume_job(job_id, config, volume_id, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.
- `config` - runtime/configuration структура или snapshot настроек.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 326: `defp run_camera_job`

```elixir
defp run_camera_job(job_id, config, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job_id` - описание rebuild/repair job или его идентификатор.
- `config` - runtime/configuration структура или snapshot настроек.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 349: `defp complete_job`

```elixir
defp complete_job(job, {:ok, report}, now) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.
- `{:ok, report}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 363: `defp complete_job`

```elixir
defp complete_job(job, {:error, reason}, now) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 379: `defp cancel_job`

```elixir
defp cancel_job(job, now) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 397: `defp completed_progress`

```elixir
defp completed_progress(job, report) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.
- `report` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 413: `defp terminal_progress`

```elixir
defp terminal_progress(progress, attrs) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 432: `defp maybe_log_progress`

```elixir
defp maybe_log_progress(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 444: `defp log_started`

```elixir
defp log_started(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 460: `defp log_progress`

```elixir
defp log_progress(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 493: `defp log_concurrency_changed`

```elixir
defp log_concurrency_changed(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 515: `defp log_cancelled`

```elixir
defp log_cancelled(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 529: `defp log_completed`

```elixir
defp log_completed(%{result: report} = job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 565: `defp log_completed`

```elixir
defp log_completed(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 579: `defp storage_volume_catalog_event_level`

```elixir
defp storage_volume_catalog_event_level("ok"), do: :info
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 580: `defp storage_volume_catalog_event_level`

```elixir
defp storage_volume_catalog_event_level(_status), do: :warning
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 582: `defp catalog_job_started_message`

```elixir
defp catalog_job_started_message(%{type: "stream_catalog", cameraName: camera_name}) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 586: `defp catalog_job_started_message`

```elixir
defp catalog_job_started_message(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 590: `defp catalog_job_progress_message`

```elixir
defp catalog_job_progress_message(%{type: "stream_catalog", cameraName: camera_name}) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 594: `defp catalog_job_progress_message`

```elixir
defp catalog_job_progress_message(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 598: `defp catalog_job_cancelled_message`

```elixir
defp catalog_job_cancelled_message(%{type: "stream_catalog", cameraName: camera_name}) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 602: `defp catalog_job_cancelled_message`

```elixir
defp catalog_job_cancelled_message(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 606: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message( %{type: "stream_catalog", action: "audit", cameraName: camera_name}, "ok", _volume ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level key.

### line 614: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message( %{type: "stream_catalog", action: "audit", cameraName: camera_name}, _status, _volume ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level key.

### line 622: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message( %{type: "stream_catalog", action: "rebuild_catalog", cameraName: camera_name}, "ok", _volume ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level key.

### line 630: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message( %{type: "stream_catalog", action: "rebuild_catalog", cameraName: camera_name}, _status, _volume ) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_volume` - storage volume, volume id/root или volume-level key.

### line 638: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message(%{action: "audit"}, "ok", volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 642: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message(%{action: "audit"}, _status, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 646: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message(%{action: "rebuild_catalog"}, "ok", volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 650: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message(%{action: "rebuild_catalog"}, _status, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 654: `defp storage_volume_catalog_event_message`

```elixir
defp storage_volume_catalog_event_message(_job, _status, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_job` - описание rebuild/repair job или его идентификатор.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - storage volume, volume id/root или volume-level key.

### line 658: `defp storage_volume_catalog_event_name`

```elixir
defp storage_volume_catalog_event_name("audit", "ok"), do: "storage_volume_audit_completed"
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `"audit"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 659: `defp storage_volume_catalog_event_name`

```elixir
defp storage_volume_catalog_event_name("audit", _status), do: "storage_volume_audit_warning"
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `"audit"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 661: `defp storage_volume_catalog_event_name`

```elixir
defp storage_volume_catalog_event_name("rebuild_catalog", "ok"), do: "storage_volume_catalog_rebuild_completed"
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `"rebuild_catalog"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"ok"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 664: `defp storage_volume_catalog_event_name`

```elixir
defp storage_volume_catalog_event_name("rebuild_catalog", _status), do: "storage_volume_catalog_rebuild_warning"
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `"rebuild_catalog"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 667: `defp storage_volume_catalog_event_name`

```elixir
defp storage_volume_catalog_event_name(_action, _status), do: "storage_volume_catalog_action_completed"
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `_action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 670: `defp put_job`

```elixir
defp put_job(state, job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `job` - описание rebuild/repair job или его идентификатор.

### line 680: `defp public_job`

```elixir
defp public_job(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 686: `defp put_public_timing`

```elixir
defp put_public_timing(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 706: `defp elapsed_ms`

```elixir
defp elapsed_ms(nil, _end_ms), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 707: `defp elapsed_ms`

```elixir
defp elapsed_ms(start_ms, end_ms), do: max(end_ms - start_ms, 0)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `start_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `end_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 709: `defp estimate_eta_ms`

```elixir
defp estimate_eta_ms(%{status: "running"} = job, elapsed_ms) when is_integer(elapsed_ms) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.
- `elapsed_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp estimate_eta_ms`

```elixir
defp estimate_eta_ms(_job, _elapsed_ms), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_job` - описание rebuild/repair job или его идентификатор.
- `_elapsed_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 721: `defp progress_percent`

```elixir
defp progress_percent(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 737: `defp job_matches_filters`

```elixir
defp job_matches_filters?(job, filters) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(job, filters) do` - описание rebuild/repair job или его идентификатор.

### line 745: `defp filter_match`

```elixir
defp filter_match?(job, filters, field, aliases) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(job, filters, field, aliases) do` - описание rebuild/repair job или его идентификатор.

### line 751: `defp filter_values`

```elixir
defp filter_values(filters, aliases) when is_map(filters) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `filters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `aliases` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 757: `defp filter_values`

```elixir
defp filter_values(filters, aliases) when is_list(filters) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `filters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `aliases` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 765: `defp filter_values`

```elixir
defp filter_values(_filters, _aliases), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_filters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_aliases` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 767: `defp split_filter_values`

```elixir
defp split_filter_values(nil), do: []
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 769: `defp split_filter_values`

```elixir
defp split_filter_values(value) when is_list(value) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 775: `defp split_filter_values`

```elixir
defp split_filter_values(value) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 783: `defp initial_progress`

```elixir
defp initial_progress(action, volume_id, now, opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 808: `defp maybe_put_catalog_rebuild_mode`

```elixir
defp maybe_put_catalog_rebuild_mode(progress, "rebuild_catalog", opts) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `"rebuild_catalog"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 818: `defp maybe_put_catalog_rebuild_mode`

```elixir
defp maybe_put_catalog_rebuild_mode(progress, _action, _opts), do: progress
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_action` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 820: `defp initial_catalog_concurrency`

```elixir
defp initial_catalog_concurrency(opts, limits) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `limits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 830: `defp normalize_catalog_concurrency`

```elixir
defp normalize_catalog_concurrency(value, progress) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 842: `defp effective_catalog_concurrency`

```elixir
defp effective_catalog_concurrency(progress) when is_map(progress) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 855: `defp effective_catalog_concurrency`

```elixir
defp effective_catalog_concurrency(_progress) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 859: `defp catalog_concurrency_limits`

```elixir
defp catalog_concurrency_limits(progress) when is_map(progress) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 871: `defp catalog_concurrency_limits`

```elixir
defp catalog_concurrency_limits(_progress), do: VolumeIndex.concurrency_limits()
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 873: `defp parse_concurrency`

```elixir
defp parse_concurrency(value) when is_integer(value), do: value
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 875: `defp parse_concurrency`

```elixir
defp parse_concurrency(value) when is_binary(value) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 882: `defp parse_concurrency`

```elixir
defp parse_concurrency(_value), do: nil
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 884: `defp normalize_progress`

```elixir
defp normalize_progress(progress, now) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `progress` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 891: `defp clear_task`

```elixir
defp clear_task(job) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `job` - описание rebuild/repair job или его идентификатор.

### line 899: `defp find_job_by_monitor`

```elixir
defp find_job_by_monitor(state, monitor) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `state` - состояние GenServer/cache/job state, обновляемое этой операцией.
- `monitor` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 905: `defp compact_event_meta`

```elixir
defp compact_event_meta(meta) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `meta` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 911: `defp action_name`

```elixir
defp action_name(opts) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 915: `defp new_job_id`

```elixir
defp new_job_id do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- Нет явных параметров.

### line 919: `defp now_iso`

```elixir
defp now_iso do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- Нет явных параметров.

### line 923: `defp now_ms`

```elixir
defp now_ms do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- Нет явных параметров.
