# `SesameDvr.Onvif.EventStore`

Bounded storage последних ONVIF events.

- Исходник: `lib/sesame_dvr/onvif/event_store.ex`
- Функций/клауза: 169

## Актуальность

- Описание соответствует source commit `f1813b4a` (`2026-06-17 16:05:22 +0400`) - Handle non-empty indexed retention dirs.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Bounded storage последних ONVIF events. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 25: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/subscriber/cache процесс модуля.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 29: `def append`

```elixir
def append(device_id, event, retention_days) when is_binary(device_id) and is_map(event) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `event` - ONVIF event/pull message или нормализованная event запись.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 35: `def append_unique`

```elixir
def append_unique(device_id, event, retention_days)
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `event` - ONVIF event/pull message или нормализованная event запись.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 42: `def list`

```elixir
def list(device_id, params \\ %{}) when is_binary(device_id) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 54: `defp event_dir`

```elixir
defp event_dir do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 60: `defp event_motion_dir`

```elixir
defp event_motion_dir do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- Нет явных параметров.

### line 66: `def clear`

```elixir
def clear(device_id) when is_binary(device_id) do
```

**Роль.** публичная функция ONVIF модуля.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 72: `def rebuild_motion_ranges`

```elixir
def rebuild_motion_ranges(opts \\ []) when is_list(opts) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 82: `def start_motion_ranges_rebuild`

```elixir
def start_motion_ranges_rebuild(opts \\ []) when is_list(opts) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 88: `def motion_ranges_rebuild_status`

```elixir
def motion_ranges_rebuild_status do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- Нет явных параметров.

### line 94: `def cancel_motion_ranges_rebuild`

```elixir
def cancel_motion_ranges_rebuild do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- Нет явных параметров.

### line 101: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 122: `def handle_call`

```elixir
def handle_call({:append, device_id, event, retention_days, unique?}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `{:append, device_id, event, retention_days, unique?}` - ONVIF device config/client/event payload.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 149: `def handle_call`

```elixir
def handle_call(:dir, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 154: `def handle_call`

```elixir
def handle_call(:motion_dir, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 159: `def handle_call`

```elixir
def handle_call({:start_motion_ranges_rebuild, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `{:start_motion_ranges_rebuild, opts}` - keyword/options map с ONVIF runtime/discovery/event flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 172: `def handle_call`

```elixir
def handle_call(:motion_ranges_rebuild_status, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:motion_ranges_rebuild_status` - motion range/timeline временной интервал.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 177: `def handle_call`

```elixir
def handle_call(:cancel_motion_ranges_rebuild, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:cancel_motion_ranges_rebuild` - motion range/timeline временной интервал.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 196: `def handle_call`

```elixir
def handle_call({:clear, device_id}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `{:clear, device_id}` - ONVIF device config/client/event payload.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 219: `def handle_info`

```elixir
def handle_info({:motion_range_rebuild_slice, id}, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `{:motion_range_rebuild_slice, id}` - motion range/timeline временной интервал.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 236: `defp append_event_line`

```elixir
defp append_event_line(path, line, state) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 248: `defp write_event_line`

```elixir
defp write_event_line(path, line, state, dir) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.
- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 266: `defp ensure_event_dir`

```elixir
defp ensure_event_dir(state, dir) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 276: `defp event_dir_ready`

```elixir
defp event_dir_ready?(state, dir) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(state, dir) do` - состояние GenServer/cache/subscriber процесса.

### line 282: `defp remember_event_dir`

```elixir
defp remember_event_dir(state, dir) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 286: `defp recent_event`

```elixir
defp recent_event?(_state, _device_id, event_id) when not is_binary(event_id), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_state, _device_id, event_id)` - ONVIF device config/client/event payload.

### line 288: `defp recent_event`

```elixir
defp recent_event?(state, device_id, event_id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(state, device_id, event_id) do` - ONVIF device config/client/event payload.

### line 296: `defp remember_event_id`

```elixir
defp remember_event_id(state, _device_id, event_id, _unique?) when not is_binary(event_id), do: state
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `_device_id` - ONVIF device config/client/event payload.
- `event_id` - ONVIF event/pull message или нормализованная event запись.
- `_unique?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 299: `defp remember_event_id`

```elixir
defp remember_event_id(state, _device_id, _event_id, false), do: state
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `_device_id` - ONVIF device config/client/event payload.
- `_event_id` - ONVIF event/pull message или нормализованная event запись.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 301: `defp remember_event_id`

```elixir
defp remember_event_id(state, device_id, event_id, true) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `device_id` - ONVIF device config/client/event payload.
- `event_id` - ONVIF event/pull message или нормализованная event запись.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `defp materialize_motion_event_range`

```elixir
defp materialize_motion_event_range(state, device_id, event) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `device_id` - ONVIF device config/client/event payload.
- `event` - ONVIF event/pull message или нормализованная event запись.

### line 351: `defp motion_event_state`

```elixir
defp motion_event_state(%{"motionTransition" => %{"to" => to}}) when is_boolean(to), do: to
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 352: `defp motion_event_state`

```elixir
defp motion_event_state(%{"motion" => motion}) when is_boolean(motion), do: motion
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 353: `defp motion_event_state`

```elixir
defp motion_event_state(_event), do: nil
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_event` - ONVIF event/pull message или нормализованная event запись.

### line 355: `defp persist_motion_event_range`

```elixir
defp persist_motion_event_range(_state, _device_id, nil), do: :ok
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_state` - состояние GenServer/cache/subscriber процесса.
- `_device_id` - ONVIF device config/client/event payload.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp persist_motion_event_range`

```elixir
defp persist_motion_event_range(state, device_id, %{from_unix_ms: from_ms, to_unix_ms: to_ms}) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `device_id` - ONVIF device config/client/event payload.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp motion_range_dir`

```elixir
defp motion_range_dir(%{motion_dir: dir}) when is_binary(dir), do: dir
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 382: `defp motion_range_dir`

```elixir
defp motion_range_dir(%{dir: dir}) when is_binary(dir) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 386: `defp motion_range_dir`

```elixir
defp motion_range_dir(_state), do: MotionEventRangeStore.dir()
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_state` - состояние GenServer/cache/subscriber процесса.

### line 388: `defp source_streams_for_device`

```elixir
defp source_streams_for_device(device_id) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 406: `defp agent_event_camera`

```elixir
defp agent_event_camera?( %Camera{ source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id} }, device_id )
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?( %Camera{ source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id} }, device_id )` - ONVIF device config/client/event payload.

### line 417: `defp agent_event_camera`

```elixir
defp agent_event_camera?(_camera, _device_id), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_camera, _device_id)` - ONVIF device config/client/event payload.

### line 419: `defp new_motion_rebuild_job`

```elixir
defp new_motion_rebuild_job(state, opts) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 471: `defp run_motion_rebuild_slice`

```elixir
defp run_motion_rebuild_slice(job) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 492: `defp do_run_motion_rebuild_slice`

```elixir
defp do_run_motion_rebuild_slice(%{status: status} = job, remaining_lines)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining_lines` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 497: `defp do_run_motion_rebuild_slice`

```elixir
defp do_run_motion_rebuild_slice(job, remaining_lines) when remaining_lines <= 0 do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining_lines` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 501: `defp do_run_motion_rebuild_slice`

```elixir
defp do_run_motion_rebuild_slice(job, remaining_lines) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remaining_lines` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 525: `defp ensure_motion_rebuild_current`

```elixir
defp ensure_motion_rebuild_current(%{current: current} = job) when is_map(current), do: job
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 527: `defp ensure_motion_rebuild_current`

```elixir
defp ensure_motion_rebuild_current(%{remainingTargets: []} = job), do: job
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 529: `defp ensure_motion_rebuild_current`

```elixir
defp ensure_motion_rebuild_current(%{remainingTargets: [target | rest]} = job) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 546: `defp read_motion_rebuild_current`

```elixir
defp read_motion_rebuild_current(%{current: %{path: path, offset: offset}} = job, line_budget)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `line_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 564: `defp read_motion_rebuild_current`

```elixir
defp read_motion_rebuild_current(job, line_budget), do: {:error, job, line_budget}
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `line_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 566: `defp read_motion_rebuild_lines`

```elixir
defp read_motion_rebuild_lines(_file, job, 0), do: {:more, job, 0}
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `0` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 568: `defp read_motion_rebuild_lines`

```elixir
defp read_motion_rebuild_lines(file, job, line_budget) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `file` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `line_budget` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 602: `defp finish_motion_rebuild_current`

```elixir
defp finish_motion_rebuild_current(job, legacy_delete_mode) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `legacy_delete_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 618: `defp queue_legacy_event_file_delete`

```elixir
defp queue_legacy_event_file_delete(job, path) when is_binary(path) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 647: `defp queue_legacy_event_file_delete`

```elixir
defp queue_legacy_event_file_delete(job, _path), do: job
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp put_motion_rebuild_current`

```elixir
defp put_motion_rebuild_current(job, current) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 658: `defp complete_motion_rebuild_job`

```elixir
defp complete_motion_rebuild_job(job) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 665: `defp fail_motion_rebuild_job`

```elixir
defp fail_motion_rebuild_job(job, reason) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 674: `defp touch_motion_rebuild_job`

```elixir
defp touch_motion_rebuild_job(job), do: Map.put(job, :updatedAt, utc_iso_now())
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 676: `defp public_motion_rebuild_job`

```elixir
defp public_motion_rebuild_job(nil), do: %{status: "idle", running: false}
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 678: `defp public_motion_rebuild_job`

```elixir
defp public_motion_rebuild_job(job) when is_map(job) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 711: `defp motion_rebuild_percent`

```elixir
defp motion_rebuild_percent(%{devicesTotal: total, devicesDone: done})
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 716: `defp motion_rebuild_percent`

```elixir
defp motion_rebuild_percent(%{status: "completed"}), do: 100.0
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 717: `defp motion_rebuild_percent`

```elixir
defp motion_rebuild_percent(_job), do: 0.0
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `_job` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp motion_rebuild_job_id`

```elixir
defp motion_rebuild_job_id do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- Нет явных параметров.

### line 723: `defp utc_iso_now`

```elixir
defp utc_iso_now, do: DateTime.utc_now() |> DateTime.to_iso8601()
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 725: `defp rebuild_motion_ranges`

```elixir
defp rebuild_motion_ranges(config, event_dir, motion_dir, opts) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `config` - конфигурация ONVIF устройства или runtime settings.
- `event_dir` - ONVIF event/pull message или нормализованная event запись.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 770: `defp rebuild_motion_ranges_for_device`

```elixir
defp rebuild_motion_ranges_for_device(path, _device_id, _cameras, _motion_dir, summary, _opts)
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_device_id` - ONVIF device config/client/event payload.
- `_cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `_motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 774: `defp rebuild_motion_ranges_for_device`

```elixir
defp rebuild_motion_ranges_for_device(path, _device_id, cameras, motion_dir, summary, opts) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_device_id` - ONVIF device config/client/event payload.
- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 810: `defp rebuild_motion_range_event`

```elixir
defp rebuild_motion_range_event(event, cameras, motion_dir, started_ms, summary) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 831: `defp append_rebuild_motion_range`

```elixir
defp append_rebuild_motion_range(cameras, range, motion_dir, summary) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `range` - motion range/timeline временной интервал.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 846: `defp refresh_motion_ranges_after_clear`

```elixir
defp refresh_motion_ranges_after_clear(state, device_id) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `device_id` - ONVIF device config/client/event payload.

### line 865: `defp event_source_streams_by_device`

```elixir
defp event_source_streams_by_device(config, opts) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `config` - конфигурация ONVIF устройства или runtime settings.
- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 886: `defp configured_event_source_streams`

```elixir
defp configured_event_source_streams(%{onvif_devices: devices, cameras: cameras}) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 901: `defp configured_event_source_streams`

```elixir
defp configured_event_source_streams(_config), do: []
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_config` - конфигурация ONVIF устройства или runtime settings.

### line 903: `defp agent_event_source_stream`

```elixir
defp agent_event_source_stream(%Camera{ name: camera_name, source_type: "push", push: %{publisher_kind: "agent", agent_id: agent_id, agent_camera_id: agent_camera_id} })
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `%Camera{}` - имя камеры/stream или связь ONVIF device с камерой.

### line 912: `defp agent_event_source_stream`

```elixir
defp agent_event_source_stream(_camera), do: nil
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `_camera` - имя камеры/stream или связь ONVIF device с камерой.

### line 914: `defp filter_rebuild_cameras`

```elixir
defp filter_rebuild_cameras(cameras, nil), do: cameras
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 916: `defp filter_rebuild_cameras`

```elixir
defp filter_rebuild_cameras(cameras, camera_filter) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `cameras` - имя камеры/stream или связь ONVIF device с камерой.
- `camera_filter` - имя камеры/stream или связь ONVIF device с камерой.

### line 920: `defp camera_filter`

```elixir
defp camera_filter(opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 935: `defp clear_motion_range_cameras`

```elixir
defp clear_motion_range_cameras(camera_names, motion_dir, job_id) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera_names` - имя камеры/stream или связь ONVIF device с камерой.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job_id` - ключ или идентификатор device/event/cache записи.

### line 946: `defp stage_motion_range_camera_clears`

```elixir
defp stage_motion_range_camera_clears(camera_names, motion_dir, job_id) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `camera_names` - имя камеры/stream или связь ONVIF device с камерой.
- `motion_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `job_id` - ключ или идентификатор device/event/cache записи.

### line 979: `defp enqueue_motion_range_delete_tasks`

```elixir
defp enqueue_motion_range_delete_tasks([]), do: 0
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 981: `defp enqueue_motion_range_delete_tasks`

```elixir
defp enqueue_motion_range_delete_tasks(tasks) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `tasks` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1001: `defp rebuild_limit_reached`

```elixir
defp rebuild_limit_reached?(summary, opts) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(summary, opts) do` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 1006: `defp positive_integer_opt`

```elixir
defp positive_integer_opt(opts, key, default) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `opts` - keyword/options map с ONVIF runtime/discovery/event flags.
- `key` - ключ или идентификатор device/event/cache записи.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1022: `defp increment_summary`

```elixir
defp increment_summary(summary, key, amount \\ 1) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.
- `amount` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1026: `defp normalize_event`

```elixir
defp normalize_event(device_id, event) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `event` - ONVIF event/pull message или нормализованная event запись.

### line 1051: `defp maybe_put_received_at`

```elixir
defp maybe_put_received_at(event, received_at, true), do: Map.put_new(event, "receivedAt", received_at)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `received_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1054: `defp maybe_put_received_at`

```elixir
defp maybe_put_received_at(event, _received_at, false), do: event
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `_received_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1056: `defp stringify_keys`

```elixir
defp stringify_keys(map) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1060: `defp normalize_value`

```elixir
defp normalize_value(value) when is_map(value), do: stringify_keys(value)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1061: `defp normalize_value`

```elixir
defp normalize_value(value) when is_list(value), do: Enum.map(value, &normalize_value/1)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1062: `defp normalize_value`

```elixir
defp normalize_value(value) when is_binary(value), do: truncate(value, 8_000)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1063: `defp normalize_value`

```elixir
defp normalize_value(value) when is_boolean(value) or is_number(value), do: value
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1064: `defp normalize_value`

```elixir
defp normalize_value(nil), do: nil
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1065: `defp normalize_value`

```elixir
defp normalize_value(value), do: inspect(value)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1067: `defp event_id`

```elixir
defp event_id(device_id, received_at, event) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
- `received_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event` - ONVIF event/pull message или нормализованная event запись.

### line 1073: `defp decode_line`

```elixir
defp decode_line(line) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1080: `defp list_file`

```elixir
defp list_file(path, device_id, params) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `device_id` - ONVIF device config/client/event payload.
- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1121: `defp list_query`

```elixir
defp list_query(params) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `params` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1151: `defp scan_file`

```elixir
defp scan_file(path, query) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1167: `defp collect_timeline`

```elixir
defp collect_timeline(path, query) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1175: `defp collect_page`

```elixir
defp collect_page(path, query, total, page) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `page` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1205: `defp reduce_file`

```elixir
defp reduce_file(path, acc, fun) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1218: `defp list_event`

```elixir
defp list_event?(event, unix_ms, query) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(event, unix_ms, query) do` - ONVIF event/pull message или нормализованная event запись.

### line 1226: `defp empty_timeline_acc`

```elixir
defp empty_timeline_acc(%{timeline?: false}), do: nil
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1228: `defp empty_timeline_acc`

```elixir
defp empty_timeline_acc(%{timeline?: true}) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1232: `defp append_timeline_event`

```elixir
defp append_timeline_event(nil, _event, _unix_ms, _query), do: nil
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_event` - ONVIF event/pull message или нормализованная event запись.
- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1234: `defp append_timeline_event`

```elixir
defp append_timeline_event(acc, event, unix_ms, query) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event` - ONVIF event/pull message или нормализованная event запись.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1251: `defp append_bounded_timeline`

```elixir
defp append_bounded_timeline(acc, event) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `event` - ONVIF event/pull message или нормализованная event запись.

### line 1263: `defp timeline_acc_to_list`

```elixir
defp timeline_acc_to_list(nil), do: []
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1265: `defp timeline_acc_to_list`

```elixir
defp timeline_acc_to_list(%{carry: carry, queue: queue}) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1275: `defp initial_motion_transition`

```elixir
defp initial_motion_transition?(%{"motionTransition" => %{"from" => nil, "to" => to}})
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(%{"motionTransition"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1279: `defp initial_motion_transition`

```elixir
defp initial_motion_transition?(_event), do: false
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(_event)` - ONVIF event/pull message или нормализованная event запись.

### line 1281: `defp timeline_requested`

```elixir
defp timeline_requested?(params) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(params) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1289: `defp timeline_carry_requested`

```elixir
defp timeline_carry_requested?(params) do
```

**Роль.** обновляет или читает motion ranges/timeline.

**Параметры.**

- `?(params) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1297: `defp events_requested`

```elixir
defp events_requested?(params) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(params) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1304: `defp timeline_event`

```elixir
defp timeline_event(event, unix_ms) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1321: `defp next_before_unix_ms`

```elixir
defp next_before_unix_ms([], _page, _page_size, _total), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_page` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_page_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1323: `defp next_before_unix_ms`

```elixir
defp next_before_unix_ms(events, page, page_size, total) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `events` - ONVIF event/pull message или нормализованная event запись.
- `page` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `page_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1334: `defp maybe_trim_file`

```elixir
defp maybe_trim_file(state, path, retention_days) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1357: `defp schedule_trim`

```elixir
defp schedule_trim(state, path, next_at) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `next_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1361: `defp update_trim_next_at`

```elixir
defp update_trim_next_at(state, fun) when is_function(fun, 1) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1365: `defp stable_trim_jitter_ms`

```elixir
defp stable_trim_jitter_ms(path) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1369: `defp trim_file`

```elixir
defp trim_file(path, cutoff_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1386: `defp do_trim_file`

```elixir
defp do_trim_file(path, cutoff_ms) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cutoff_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1409: `defp retention_cutoff_ms`

```elixir
defp retention_cutoff_ms(nil), do: retention_cutoff_ms(SesameDvr.onvif_event_retention_days())
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1412: `defp retention_cutoff_ms`

```elixir
defp retention_cutoff_ms(days) when is_number(days) and days > 0 do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1418: `defp retention_cutoff_ms`

```elixir
defp retention_cutoff_ms(_days), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_days` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1420: `defp event_path`

```elixir
defp event_path(dir, device_id) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `device_id` - ONVIF device config/client/event payload.

### line 1424: `defp safe_device_id`

```elixir
defp safe_device_id(device_id) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.

### line 1434: `defp event_io_opts`

```elixir
defp event_io_opts(path) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1438: `defp normalize_limit`

```elixir
defp normalize_limit(nil), do: @default_limit
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1440: `defp normalize_limit`

```elixir
defp normalize_limit(value) when is_integer(value), do: value |> max(1) |> min(@max_limit)
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1442: `defp normalize_limit`

```elixir
defp normalize_limit(value) when is_binary(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1449: `defp normalize_limit`

```elixir
defp normalize_limit(_value), do: @default_limit
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1451: `defp normalize_page`

```elixir
defp normalize_page(nil, _total_pages), do: 1
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total_pages` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1453: `defp normalize_page`

```elixir
defp normalize_page(value, total_pages) when is_integer(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_pages` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1457: `defp normalize_page`

```elixir
defp normalize_page(value, total_pages) when is_binary(value) do
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_pages` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1464: `defp normalize_page`

```elixir
defp normalize_page(_value, _total_pages), do: 1
```

**Роль.** парсит и нормализует ONVIF payload.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total_pages` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1466: `defp unix_ms_param`

```elixir
defp unix_ms_param(nil), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1467: `defp unix_ms_param`

```elixir
defp unix_ms_param(value), do: unix_ms(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1469: `defp event_unix_ms`

```elixir
defp event_unix_ms(event) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.

### line 1478: `defp event_unix_ms`

```elixir
defp event_unix_ms(event_time, received_at, stored_unix_ms, camera_time_offset_ms) do
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `event_time` - ONVIF event/pull message или нормализованная event запись.
- `received_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stored_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `camera_time_offset_ms` - имя камеры/stream или связь ONVIF device с камерой.

### line 1508: `defp put_effective_unix_ms`

```elixir
defp put_effective_unix_ms(event, unix_ms) when is_map(event) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `event` - ONVIF event/pull message или нормализованная event запись.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1512: `defp unix_ms`

```elixir
defp unix_ms(value) when is_integer(value), do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1514: `defp unix_ms`

```elixir
defp unix_ms(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1516: `defp unix_ms`

```elixir
defp unix_ms(value) when is_binary(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1526: `defp unix_ms`

```elixir
defp unix_ms(_value), do: now_ms()
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1528: `defp unix_ms_or_nil`

```elixir
defp unix_ms_or_nil(value) when is_integer(value), do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1529: `defp unix_ms_or_nil`

```elixir
defp unix_ms_or_nil(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1531: `defp unix_ms_or_nil`

```elixir
defp unix_ms_or_nil(value) when is_binary(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1544: `defp unix_ms_or_nil`

```elixir
defp unix_ms_or_nil(_value), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1546: `defp naive_iso_ms_or_nil`

```elixir
defp naive_iso_ms_or_nil(value) when is_binary(value) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1564: `defp naive_iso_ms_or_nil`

```elixir
defp naive_iso_ms_or_nil(_value), do: nil
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1566: `defp zoned_iso8601`

```elixir
defp zoned_iso8601?(value) when is_binary(value), do: value =~ ~r/(?:z|[+-]\d{2}:?\d{2})$/i
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1569: `defp int_value`

```elixir
defp int_value(map, key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 1588: `defp skewed_event_time`

```elixir
defp skewed_event_time?(event_ms, received_ms)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(event_ms, received_ms)` - ONVIF event/pull message или нормализованная event запись.

### line 1593: `defp skewed_event_time`

```elixir
defp skewed_event_time?(_event_ms, _received_ms), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_event_ms, _received_ms)` - ONVIF event/pull message или нормализованная event запись.

### line 1595: `defp unzoned_event_time_matches_received`

```elixir
defp unzoned_event_time_matches_received?(event_local_ms, received_ms)
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(event_local_ms, received_ms)` - ONVIF event/pull message или нормализованная event запись.

### line 1600: `defp unzoned_event_time_matches_received`

```elixir
defp unzoned_event_time_matches_received?(_event_local_ms, _received_ms), do: false
```

**Роль.** обрабатывает ONVIF events/pull messages.

**Параметры.**

- `?(_event_local_ms, _received_ms)` - ONVIF event/pull message или нормализованная event запись.

### line 1602: `defp now_ms`

```elixir
defp now_ms, do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- Нет явных параметров.

### line 1604: `defp string_value`

```elixir
defp string_value(map, key) do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор device/event/cache записи.

### line 1608: `defp truncate`

```elixir
defp truncate(value, max_bytes) when byte_size(value) <= max_bytes, do: value
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1609: `defp truncate`

```elixir
defp truncate(value, max_bytes), do: String.slice(value, 0, max_bytes) <> "..."
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1611: `defp empty_response`

```elixir
defp empty_response(device_id), do: %{deviceId: device_id, total: 0, events: []}
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `device_id` - ONVIF device config/client/event payload.
