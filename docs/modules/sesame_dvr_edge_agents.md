# `SesameDvr.EdgeAgents`

Основная бизнес-логика edge-agent registration/sync/publish camera updates.

- Исходник: `lib/sesame_dvr/edge_agents.ex`
- Функций/клауза: 174

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Основная бизнес-логика edge-agent registration/sync/publish camera updates. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в edge-agent pipeline.

## Функции

### line 23: `def license_features`

```elixir
def license_features, do: @license_features
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- Нет явных параметров.

### line 25: `def list`

```elixir
def list do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- Нет явных параметров.

### line 32: `def fetch`

```elixir
def fetch(id) when is_binary(id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.

### line 39: `def cameras`

```elixir
def cameras(agent_id) when is_binary(agent_id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 54: `def metrics`

```elixir
def metrics do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- Нет явных параметров.

### line 97: `def create`

```elixir
def create(raw) when is_map(raw) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 121: `def update`

```elixir
def update(id, patch) when is_binary(id) and is_map(patch) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 135: `def delete`

```elixir
def delete(id) when is_binary(id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.

### line 147: `def set_enrollment_password`

```elixir
def set_enrollment_password(id, password) when is_binary(id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 157: `def revoke`

```elixir
def revoke(id) when is_binary(id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.

### line 167: `def rotate_secret`

```elixir
def rotate_secret(id) when is_binary(id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.

### line 179: `def enroll`

```elixir
def enroll(raw, opts \\ []) when is_map(raw) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 205: `def authenticate`

```elixir
def authenticate(agent_id, secret) when is_binary(agent_id) and is_binary(secret) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `secret` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 220: `def authenticate`

```elixir
def authenticate(_agent_id, _secret), do: {:error, :unauthorized}
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_secret` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 222: `def replace_cameras`

```elixir
def replace_cameras(agent_id, camera_maps) when is_binary(agent_id) and is_list(camera_maps) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `camera_maps` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 230: `def replace_cameras_if_changed`

```elixir
def replace_cameras_if_changed(agent_id, camera_maps)
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `camera_maps` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 246: `def commands`

```elixir
def commands(agent_id) when is_binary(agent_id) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 253: `def logs`

```elixir
def logs(agent_id) when is_binary(agent_id) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.

### line 260: `def command`

```elixir
def command(agent_id, command, payload \\ %{}, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 311: `def command_await`

```elixir
def command_await(agent_id, command, payload \\ %{}, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 321: `def update_agent_config`

```elixir
def update_agent_config(agent_id, config, reason, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `config` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 341: `def update_camera_config`

```elixir
def update_camera_config(agent_id, camera_id, camera, reason, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `camera_id` - camera/stream config, публикуемый или синхронизируемый агентом.
- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 370: `def delete_camera_config`

```elixir
def delete_camera_config(agent_id, camera_id, reason, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `camera_id` - camera/stream config, публикуемый или синхронизируемый агентом.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 387: `def restore_runtime_on_connect`

```elixir
def restore_runtime_on_connect(agent_id, opts \\ [])
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 402: `def command_ack`

```elixir
def command_ack(agent_id, command_id, attrs \\ %{})
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `attrs` - API payload/attributes от агента или UI.

### line 414: `def command_result`

```elixir
def command_result(agent_id, command_id, attrs \\ %{})
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `attrs` - API payload/attributes от агента или UI.

### line 426: `def touch`

```elixir
def touch(agent_id, attrs \\ %{}) when is_binary(agent_id) and is_map(attrs) do
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `attrs` - API payload/attributes от агента или UI.

### line 430: `def append_logs`

```elixir
def append_logs(agent_id, entries) when is_binary(agent_id) and is_list(entries) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 435: `def verify_publish_token`

```elixir
def verify_publish_token(stream_name, token, attrs \\ [])
```

**Роль.** обрабатывает registration/sync/publish workflow агента.

**Параметры.**

- `stream_name` - camera/stream config, публикуемый или синхронизируемый агентом.
- `token` - push/publish token или signed token payload.
- `attrs` - API payload/attributes от агента или UI.

### line 468: `def ingest_onvif_events`

```elixir
def ingest_onvif_events(agent_id, raw) when is_binary(agent_id) and is_map(raw) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 496: `def onvif_device_id`

```elixir
def onvif_device_id(agent_id, agent_camera_id)
```

**Роль.** публичная функция edge-agent модуля.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 501: `def onvif_events`

```elixir
def onvif_events(agent_id, agent_camera_id, params \\ %{})
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `params` - API payload/attributes от агента или UI.

### line 514: `def camera_onvif_status`

```elixir
def camera_onvif_status(agent_id, agent_camera_id)
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 530: `def camera_media_status`

```elixir
def camera_media_status(agent_id, agent_camera_id)
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 538: `defp enrollment_update`

```elixir
defp enrollment_update(%Agent{} = agent, secret, raw) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `secret` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 549: `defp find_agent_for_enrollment`

```elixir
defp find_agent_for_enrollment(nil), do: {:error, :missing_agent}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 551: `defp find_agent_for_enrollment`

```elixir
defp find_agent_for_enrollment(agent_ref) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_ref` - agent id/config/status/session или payload от edge agent.

### line 566: `defp verify_enrollment_password`

```elixir
defp verify_enrollment_password(%Agent{password_hash: hash}, password)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `%Agent{}` - agent id/config/status/session или payload от edge agent.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp verify_enrollment_password`

```elixir
defp verify_enrollment_password(_agent, _password), do: {:error, :enrollment_password_required}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_agent` - agent id/config/status/session или payload от edge agent.
- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 573: `defp build_agent_cameras`

```elixir
defp build_agent_cameras(agent_id, camera_maps) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `camera_maps` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 590: `defp fetch_config_agent`

```elixir
defp fetch_config_agent(id) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `id` - ключ или идентификатор agent/session/cache записи.

### line 597: `defp fetch_agent_camera`

```elixir
defp fetch_agent_camera(agent_id, agent_camera_id) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 606: `defp onvif_status_for_camera`

```elixir
defp onvif_status_for_camera(nil, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 608: `defp onvif_status_for_camera`

```elixir
defp onvif_status_for_camera(status, agent_camera_id) when is_map(status) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 620: `defp onvif_status_for_camera`

```elixir
defp onvif_status_for_camera(_status, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 622: `defp find_onvif_status`

```elixir
defp find_onvif_status(statuses, agent_camera_id) when is_list(statuses) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 630: `defp find_onvif_status`

```elixir
defp find_onvif_status(_statuses, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 632: `defp media_status_from_runtime`

```elixir
defp media_status_from_runtime(runtime, agent_camera_id) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 645: `defp media_status_for_camera`

```elixir
defp media_status_for_camera(nil, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 647: `defp media_status_for_camera`

```elixir
defp media_status_for_camera(status, agent_camera_id) when is_map(status) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 652: `defp media_status_for_camera`

```elixir
defp media_status_for_camera(_status, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 654: `defp find_media_status`

```elixir
defp find_media_status(statuses, agent_camera_id) when is_list(statuses) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 662: `defp find_media_status`

```elixir
defp find_media_status(_statuses, _agent_camera_id), do: nil
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.

### line 664: `defp status_bucket`

```elixir
defp status_bucket("online"), do: :online
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `"online"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 665: `defp status_bucket`

```elixir
defp status_bucket("offline"), do: :offline
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `"offline"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 666: `defp status_bucket`

```elixir
defp status_bucket("disabled"), do: :statusDisabled
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `"disabled"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 667: `defp status_bucket`

```elixir
defp status_bucket(_status), do: :unknown
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 669: `defp active_media_sessions`

```elixir
defp active_media_sessions(runtime) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 682: `defp active_onvif_collectors`

```elixir
defp active_onvif_collectors(runtime) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 695: `defp count_running_statuses`

```elixir
defp count_running_statuses(statuses) when is_list(statuses) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 699: `defp count_running_statuses`

```elixir
defp count_running_statuses(_statuses), do: 0
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 701: `defp command_count`

```elixir
defp command_count(commands, statuses) when is_list(commands) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `commands` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 707: `defp command_count`

```elixir
defp command_count(_commands, _statuses), do: 0
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_commands` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 709: `defp onvif_events_sent`

```elixir
defp onvif_events_sent(runtime) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 716: `defp onvif_events_queued`

```elixir
defp onvif_events_queued(runtime) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `runtime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 724: `defp sum_status_field`

```elixir
defp sum_status_field(statuses, key) when is_list(statuses) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.

### line 730: `defp sum_status_field`

```elixir
defp sum_status_field(_statuses, _key), do: 0
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор agent/session/cache записи.

### line 732: `defp non_negative_int`

```elixir
defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 733: `defp non_negative_int`

```elixir
defp non_negative_int(_value), do: 0
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 735: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.

### line 739: `defp map_get`

```elixir
defp map_get(map, key) when is_map(map) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.

### line 743: `defp map_get`

```elixir
defp map_get(_map, _key), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор agent/session/cache записи.

### line 745: `defp normalize_onvif_event_batch`

```elixir
defp normalize_onvif_event_batch(agent_id, raw) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 771: `defp normalize_onvif_event`

```elixir
defp normalize_onvif_event(agent_id, default_agent_camera_id, event) when is_map(event) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `default_agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `event` - agent log/event record.

### line 825: `defp normalize_onvif_event`

```elixir
defp normalize_onvif_event(_agent_id, _default_agent_camera_id, _event), do: {:error, :invalid_event}
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_default_agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `_event` - agent log/event record.

### line 828: `defp normalize_agent_patch`

```elixir
defp normalize_agent_patch(patch) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 870: `defp maybe_put_password_hash`

```elixir
defp maybe_put_password_hash(raw, nil), do: raw
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 872: `defp maybe_put_password_hash`

```elixir
defp maybe_put_password_hash(raw, password) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp enrollment_result`

```elixir
defp enrollment_result(nil), do: %{enrollmentPasswordStored: false}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 877: `defp enrollment_result`

```elixir
defp enrollment_result(_password), do: %{enrollmentPasswordStored: true}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_password` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 879: `defp normalize_password`

```elixir
defp normalize_password(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 886: `defp normalized_string`

```elixir
defp normalized_string(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 891: `defp normalized_string`

```elixir
defp normalized_string(_value), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 893: `defp integer_value`

```elixir
defp integer_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 894: `defp integer_value`

```elixir
defp integer_value(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 896: `defp integer_value`

```elixir
defp integer_value(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 903: `defp integer_value`

```elixir
defp integer_value(_value), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 905: `defp boolean_value`

```elixir
defp boolean_value(value) when is_boolean(value), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 907: `defp boolean_value`

```elixir
defp boolean_value(value) when is_binary(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 921: `defp boolean_value`

```elixir
defp boolean_value(_value), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 923: `defp nested_motion`

```elixir
defp nested_motion(event) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `event` - agent log/event record.

### line 931: `defp normalize_motion_transition`

```elixir
defp normalize_motion_transition(%{} = transition) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `transition` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 946: `defp normalize_motion_transition`

```elixir
defp normalize_motion_transition(_transition), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_transition` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 948: `defp map_or_value`

```elixir
defp map_or_value(nil), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 949: `defp map_or_value`

```elixir
defp map_or_value(value) when is_map(value), do: Redaction.redact(value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 951: `defp map_or_value`

```elixir
defp map_or_value(value) when is_binary(value), do: value |> normalized_string() |> redact_string_or_nil()
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 954: `defp map_or_value`

```elixir
defp map_or_value(value) when is_boolean(value), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 955: `defp map_or_value`

```elixir
defp map_or_value(value) when is_number(value), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 956: `defp map_or_value`

```elixir
defp map_or_value(_value), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 958: `defp redact_string_or_nil`

```elixir
defp redact_string_or_nil(nil), do: nil
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 959: `defp redact_string_or_nil`

```elixir
defp redact_string_or_nil(value), do: Redaction.redact_string(value)
```

**Роль.** маскирует чувствительные поля agent payload/log.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 961: `defp prepare_command_payload`

```elixir
defp prepare_command_payload(agent_id, command, payload, opts)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 977: `defp prepare_command_payload`

```elixir
defp prepare_command_payload(_agent_id, _command, payload, _opts), do: {:ok, command_payload(payload)}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.
- `_opts` - keyword/options map с edge-agent/runtime flags.

### line 980: `defp authorize_command_capability`

```elixir
defp authorize_command_capability(%Agent{} = agent, command) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 987: `defp command_capabilities`

```elixir
defp command_capabilities(command)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 991: `defp command_capabilities`

```elixir
defp command_capabilities(command)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 995: `defp command_capabilities`

```elixir
defp command_capabilities("test_camera"), do: ["rtmp_push", "srt_push", "media", "onvif_events"]
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `"test_camera"` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 996: `defp command_capabilities`

```elixir
defp command_capabilities("collect_diagnostics"), do: ["diagnostics"]
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `"collect_diagnostics"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 997: `defp command_capabilities`

```elixir
defp command_capabilities("get_snapshot"), do: []
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `"get_snapshot"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 999: `defp command_capabilities`

```elixir
defp command_capabilities(command)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1003: `defp command_capabilities`

```elixir
defp command_capabilities(_command), do: []
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1005: `defp authorize_agent_capability`

```elixir
defp authorize_agent_capability(%Agent{} = agent, capability) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `capability` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1013: `defp authorize_any_agent_capability`

```elixir
defp authorize_any_agent_capability(%Agent{} = agent, capabilities) do
```

**Роль.** генерирует/проверяет token или применяет rate limit auth.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `capabilities` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1021: `defp maybe_persist_onvif_request`

```elixir
defp maybe_persist_onvif_request(agent_id, command, payload)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.

### line 1040: `defp maybe_persist_onvif_request`

```elixir
defp maybe_persist_onvif_request(_agent_id, _command, _payload), do: :ok
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_payload` - API payload/attributes от агента или UI.

### line 1042: `defp await_command_result`

```elixir
defp await_command_result(agent_id, command_id, timeout_ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `timeout_ms` - таймаут ожидания ответа в миллисекундах.

### line 1057: `defp do_await_command_result`

```elixir
defp do_await_command_result(agent_id, command_id, deadline_ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `deadline_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1075: `defp wait_or_timeout`

```elixir
defp wait_or_timeout(agent_id, command_id, deadline_ms) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command_id` - ключ или идентификатор agent/session/cache записи.
- `deadline_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1086: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.

### line 1090: `defp restore_media_camera`

```elixir
defp restore_media_camera?( agent_id, %Camera{ name: camera_name, enabled: enabled, source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, requested: requested} } ) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?( agent_id, %Camera{ name: camera_name, enabled: enabled, source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, requested: requested} } ) do` - agent id/config/status/session или payload от edge agent.

### line 1103: `defp restore_media_camera`

```elixir
defp restore_media_camera?(_agent_id, _camera), do: false
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(_agent_id, _camera)` - agent id/config/status/session или payload от edge agent.

### line 1105: `defp restore_onvif_camera`

```elixir
defp restore_onvif_camera?( agent_id, %Camera{ enabled: true, source_type: "push", push: %{ publisher_kind: "agent", agent_id: agent_id, onvif_events_requested: true } } ), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?( agent_id, %Camera{ enabled: true, source_type: "push", push: %{ publisher_kind: "agent", agent_id: agent_id, onvif_events_requested: true } } )` - agent id/config/status/session или payload от edge agent.

### line 1119: `defp restore_onvif_camera`

```elixir
defp restore_onvif_camera?(_agent_id, _camera), do: false
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(_agent_id, _camera)` - agent id/config/status/session или payload от edge agent.

### line 1121: `defp restore_media_camera`

```elixir
defp restore_media_camera(%Camera{} = camera, opts) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 1142: `defp restore_onvif_camera`

```elixir
defp restore_onvif_camera(%Camera{} = camera, opts) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 1162: `defp stop_agent_sessions`

```elixir
defp stop_agent_sessions(agent_id, reason) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1182: `defp dispatch_control_command`

```elixir
defp dispatch_control_command(agent_id, command, payload, opts) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - API payload/attributes от агента или UI.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 1204: `defp agent_push_camera`

```elixir
defp agent_push_camera?( agent_id, %Camera{source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id}} ), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?( agent_id, %Camera{source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id}} )` - agent id/config/status/session или payload от edge agent.

### line 1210: `defp agent_push_camera`

```elixir
defp agent_push_camera?(_agent_id, _camera), do: false
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(_agent_id, _camera)` - agent id/config/status/session или payload от edge agent.

### line 1212: `defp find_agent_push_camera`

```elixir
defp find_agent_push_camera(agent_id, payload) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `payload` - API payload/attributes от агента или UI.

### line 1254: `defp find_push_camera_by_stream`

```elixir
defp find_push_camera_by_stream(stream_name) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `stream_name` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 1266: `defp agent_publish_payload`

```elixir
defp agent_publish_payload(%Camera{} = camera, opts) do
```

**Роль.** обрабатывает registration/sync/publish workflow агента.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `opts` - keyword/options map с edge-agent/runtime flags.

### line 1287: `defp external_publish_attrs_match`

```elixir
defp external_publish_attrs_match?(%Camera{} = camera, attrs) do
```

**Роль.** обрабатывает registration/sync/publish workflow агента.

**Параметры.**

- `?(%Camera{}` - camera/stream config, публикуемый или синхронизируемый агентом.

### line 1295: `defp blank_or_match`

```elixir
defp blank_or_match?(nil, _expected), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(nil, _expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1296: `defp blank_or_match`

```elixir
defp blank_or_match?("", _expected), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?("", _expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1297: `defp blank_or_match`

```elixir
defp blank_or_match?(value, expected), do: to_string(value) == to_string(expected)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(value, expected)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1299: `defp payload_idempotency_key`

```elixir
defp payload_idempotency_key(payload) when is_map(payload) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `payload` - API payload/attributes от агента или UI.

### line 1303: `defp payload_idempotency_key`

```elixir
defp payload_idempotency_key(_payload), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_payload` - API payload/attributes от агента или UI.

### line 1305: `defp payload_timeout_ms`

```elixir
defp payload_timeout_ms(payload) when is_map(payload) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `payload` - API payload/attributes от агента или UI.

### line 1309: `defp payload_timeout_ms`

```elixir
defp payload_timeout_ms(_payload), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_payload` - API payload/attributes от агента или UI.

### line 1311: `defp command_payload`

```elixir
defp command_payload(payload) when is_map(payload) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `payload` - API payload/attributes от агента или UI.

### line 1315: `defp command_payload`

```elixir
defp command_payload(_payload), do: %{}
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_payload` - API payload/attributes от агента или UI.

### line 1317: `defp command_result_value`

```elixir
defp command_result_value(command, key) when is_map(command) and is_binary(key) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `command` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.

### line 1329: `defp duplicate_dispatch`

```elixir
defp duplicate_dispatch?(:duplicate), do: true
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(:duplicate)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1330: `defp duplicate_dispatch`

```elixir
defp duplicate_dispatch?(_status), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(_status)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1332: `defp maybe_put`

```elixir
defp maybe_put(map, _key, nil), do: map
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор agent/session/cache записи.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1333: `defp maybe_put`

```elixir
defp maybe_put(map, key, value), do: Map.put(map, key, value)
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор agent/session/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1335: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1339: `defp first_present`

```elixir
defp first_present(nil, fallback), do: fallback
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1340: `defp first_present`

```elixir
defp first_present(value, _fallback), do: value
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1342: `defp fallback_onvif_event_id`

```elixir
defp fallback_onvif_event_id(agent_id, agent_camera_id, topic, utc_ms, payload_hash)
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `topic` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `utc_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload_hash` - API payload/attributes от агента или UI.

### line 1352: `defp fallback_onvif_event_id`

```elixir
defp fallback_onvif_event_id(_agent_id, _agent_camera_id, _topic, _utc_ms, _payload_hash), do: nil
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `_topic` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_utc_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_payload_hash` - API payload/attributes от агента или UI.

### line 1355: `defp event_payload_hash`

```elixir
defp event_payload_hash(event) when is_map(event) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `event` - agent log/event record.

### line 1370: `defp onvif_event_id`

```elixir
defp onvif_event_id(_agent_id, _agent_camera_id, nil), do: nil
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `_agent_id` - agent id/config/status/session или payload от edge agent.
- `_agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1372: `defp onvif_event_id`

```elixir
defp onvif_event_id(agent_id, agent_camera_id, event_id) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `agent_id` - agent id/config/status/session или payload от edge agent.
- `agent_camera_id` - agent id/config/status/session или payload от edge agent.
- `event_id` - agent log/event record.

### line 1376: `defp iso8601_from_unix_ms`

```elixir
defp iso8601_from_unix_ms(value) when is_integer(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1383: `defp iso8601_from_unix_ms`

```elixir
defp iso8601_from_unix_ms(_value), do: nil
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1385: `defp normalize_capabilities`

```elixir
defp normalize_capabilities(value, _default) when is_list(value) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1392: `defp normalize_capabilities`

```elixir
defp normalize_capabilities(_value, default), do: default
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1394: `defp normalized_status`

```elixir
defp normalized_status(value) do
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1403: `defp agent_public`

```elixir
defp agent_public(%Agent{} = agent, runtime_status \\ nil) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `runtime_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1427: `defp agent_status`

```elixir
defp agent_status(%Agent{enabled: false}, _runtime_status), do: "disabled"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%Agent{}` - agent id/config/status/session или payload от edge agent.
- `_runtime_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1429: `defp agent_status`

```elixir
defp agent_status(%Agent{} = agent, runtime_status), do: runtime_status[:status] || configured_status(agent)
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `agent` - agent id/config/status/session или payload от edge agent.
- `runtime_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1432: `defp enrolled`

```elixir
defp enrolled?(%Agent{secret_hash: hash}), do: is_binary(hash) and hash != ""
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `?(%Agent{secret_hash: hash})` - agent id/config/status/session или payload от edge agent.

### line 1434: `defp runtime_public`

```elixir
defp runtime_public(runtime_status) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `runtime_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1440: `defp configured_status`

```elixir
defp configured_status(%Agent{enabled: false}), do: "disabled"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%Agent{}` - agent id/config/status/session или payload от edge agent.

### line 1441: `defp configured_status`

```elixir
defp configured_status(%Agent{status: status}) when is_binary(status), do: status
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `%Agent{}` - agent id/config/status/session или payload от edge agent.

### line 1442: `defp configured_status`

```elixir
defp configured_status(_agent), do: "offline"
```

**Роль.** читает или обновляет runtime registry/status агента.

**Параметры.**

- `_agent` - agent id/config/status/session или payload от edge agent.

### line 1444: `defp agent_camera_public`

```elixir
defp agent_camera_public(%AgentCamera{} = camera, runtime_status \\ nil) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `camera` - camera/stream config, публикуемый или синхронизируемый агентом.
- `runtime_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1474: `defp generate_secret`

```elixir
defp generate_secret do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.

### line 1480: `defp command_id`

```elixir
defp command_id do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.

### line 1486: `defp control_url`

```elixir
defp control_url(opts) do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- `opts` - keyword/options map с edge-agent/runtime flags.

### line 1504: `defp now_iso8601`

```elixir
defp now_iso8601 do
```

**Роль.** внутренний helper edge-agent pipeline.

**Параметры.**

- Нет явных параметров.

### line 1510: `defp log`

```elixir
defp log(level, message, event, agent_id, metadata \\ %{}) do
```

**Роль.** записывает или возвращает agent logs/events.

**Параметры.**

- `level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `message` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event` - agent log/event record.
- `agent_id` - agent id/config/status/session или payload от edge agent.
- `metadata` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
