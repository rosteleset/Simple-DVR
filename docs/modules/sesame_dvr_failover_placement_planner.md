# `SesameDvr.Failover.PlacementPlanner`

Планирует размещение streams по узлам/volumes при failover.

- Исходник: `lib/sesame_dvr/failover/placement_planner.ex`
- Функций/клауза: 111

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Планирует размещение streams по узлам/volumes при failover. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 18: `def local_resources`

```elixir
def local_resources(opts \\ []) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `opts` - keyword/options map с failover/repair/runtime flags.

### line 64: `def plan`

```elixir
def plan(payload, opts \\ [])
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 66: `def plan`

```elixir
def plan(payload, opts) when is_map(payload) do
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 92: `def plan`

```elixir
def plan(_payload, _opts), do: {:error, :invalid_placement_payload}
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `_payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 94: `def apply`

```elixir
def apply(payload, opts \\ [])
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 96: `def apply`

```elixir
def apply(payload, opts) when is_map(payload) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 125: `def apply`

```elixir
def apply(_payload, _opts), do: {:error, :invalid_placement_payload}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `_payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 127: `defp planning_defaults`

```elixir
defp planning_defaults(payload) do
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `defp nodes_payload`

```elixir
defp nodes_payload(payload, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 146: `defp streams_payload`

```elixir
defp streams_payload(payload), do: value(payload, "streams", :streams)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 148: `defp normalize_nodes`

```elixir
defp normalize_nodes(nodes, _opts) when is_list(nodes) and nodes != [] do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nodes` - volume/node placement candidate или summary.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 174: `defp normalize_nodes`

```elixir
defp normalize_nodes(_nodes, _opts), do: {:error, :missing_nodes}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_nodes` - volume/node placement candidate или summary.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 176: `defp normalize_node`

```elixir
defp normalize_node(%{} = node, index) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `node` - volume/node placement candidate или summary.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 222: `defp normalize_node`

```elixir
defp normalize_node(_node, index), do: {:error, {:invalid_node, index}}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_node` - volume/node placement candidate или summary.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp normalize_streams`

```elixir
defp normalize_streams(nil, %Config{} = config, defaults, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - failover/license/config policy snapshot.
- `defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 235: `defp normalize_streams`

```elixir
defp normalize_streams(streams, _config, defaults, _opts)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `streams` - camera/stream config или failover runtime state.
- `_config` - failover/license/config policy snapshot.
- `defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 251: `defp normalize_streams`

```elixir
defp normalize_streams(_streams, _config, _defaults, _opts), do: {:error, :missing_streams}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_streams` - camera/stream config или failover runtime state.
- `_config` - failover/license/config policy snapshot.
- `_defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 253: `defp stream_from_camera`

```elixir
defp stream_from_camera(%Camera{} = camera, local_node_id, defaults) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `local_node_id` - volume/node placement candidate или summary.
- `defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 273: `defp normalize_stream`

```elixir
defp normalize_stream(%{} = stream, index, defaults) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 323: `defp normalize_stream`

```elixir
defp normalize_stream(_stream, index, _defaults), do: {:error, {:invalid_stream, index}}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_stream` - camera/stream config или failover runtime state.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 325: `defp assign_streams`

```elixir
defp assign_streams(streams, nodes) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `streams` - camera/stream config или failover runtime state.
- `nodes` - volume/node placement candidate или summary.

### line 346: `defp assign_stream`

```elixir
defp assign_stream(stream, node_states) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.
- `node_states` - состояние GenServer/worker/event store.

### line 399: `defp assignment`

```elixir
defp assignment(stream, nil, warnings) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp assignment`

```elixir
defp assignment(stream, candidate, warnings) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.
- `candidate` - ключ или идентификатор failover сущности.
- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 439: `defp best_candidate`

```elixir
defp best_candidate([], _stream), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stream` - camera/stream config или failover runtime state.

### line 441: `defp best_candidate`

```elixir
defp best_candidate(candidates, stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `candidates` - ключ или идентификатор failover сущности.
- `stream` - camera/stream config или failover runtime state.

### line 445: `defp candidate_score`

```elixir
defp candidate_score(node, stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `node` - volume/node placement candidate или summary.
- `stream` - camera/stream config или failover runtime state.

### line 460: `defp candidate_warnings`

```elixir
defp candidate_warnings(node, stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `node` - volume/node placement candidate или summary.
- `stream` - camera/stream config или failover runtime state.

### line 486: `defp failure_scenarios`

```elixir
defp failure_scenarios(assignments, node_states) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `assignments` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `node_states` - состояние GenServer/worker/event store.

### line 527: `defp failure_warnings`

```elixir
defp failure_warnings(failure_scenarios) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `failure_scenarios` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 555: `defp build_patches`

```elixir
defp build_patches(assignments, nodes) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `assignments` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nodes` - volume/node placement candidate или summary.

### line 605: `defp peer_url`

```elixir
defp peer_url(%{baseUrl: base_url}, stream_name, token) when is_binary(base_url) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream_name` - camera/stream config или failover runtime state.
- `token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 617: `defp peer_url`

```elixir
defp peer_url(_node, _stream_name, _token), do: {:error, :missing_base_url}
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `_node` - volume/node placement candidate или summary.
- `_stream_name` - camera/stream config или failover runtime state.
- `_token` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 619: `defp apply_patch_for_node`

```elixir
defp apply_patch_for_node(%{} = patch, target_node_id, dry_run?) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target_node_id` - volume/node placement candidate или summary.
- `dry_run?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 635: `defp apply_patch_for_node`

```elixir
defp apply_patch_for_node(_patch, _target_node_id, _dry_run?) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_target_node_id` - volume/node placement candidate или summary.
- `_dry_run?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 639: `defp do_apply_patch`

```elixir
defp do_apply_patch(patch, true) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp do_apply_patch`

```elixir
defp do_apply_patch(patch, false) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 693: `defp extract_patches`

```elixir
defp extract_patches(payload) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 702: `defp stream_result`

```elixir
defp stream_result(stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.

### line 718: `defp node_result`

```elixir
defp node_result(node) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `node` - volume/node placement candidate или summary.

### line 746: `defp failover_counts`

```elixir
defp failover_counts(cameras, runtime_statuses) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `cameras` - camera/stream config или failover runtime state.
- `runtime_statuses` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 766: `defp update_count`

```elixir
defp update_count(acc, key, true), do: Map.update!(acc, key, &(&1 + 1))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 767: `defp update_count`

```elixir
defp update_count(acc, _key, false), do: acc
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор failover сущности.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 769: `defp estimated_backup_bytes_reserved`

```elixir
defp estimated_backup_bytes_reserved(cameras) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `cameras` - camera/stream config или failover runtime state.

### line 778: `defp failover_mode`

```elixir
defp failover_mode(%Camera{failover: %{mode: mode}}) when is_binary(mode), do: mode
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%Camera{}` - camera/stream config или failover runtime state.

### line 779: `defp failover_mode`

```elixir
defp failover_mode(_camera), do: "none"
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.

### line 781: `defp ffprobe_bitrate`

```elixir
defp ffprobe_bitrate(%Camera{} = camera) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.

### line 791: `defp required_backup_bytes`

```elixir
defp required_backup_bytes(bitrate_bytes_per_sec, defaults) do
```

**Роль.** управляет backup stream или cleanup backup archive.

**Параметры.**

- `bitrate_bytes_per_sec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `defaults` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 795: `defp stream_bitrate_bytes`

```elixir
defp stream_bitrate_bytes(stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `stream` - camera/stream config или failover runtime state.

### line 802: `defp bitrate_estimated`

```elixir
defp bitrate_estimated?(stream) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(stream) do` - camera/stream config или failover runtime state.

### line 808: `defp bits_to_bytes`

```elixir
defp bits_to_bytes(nil), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 809: `defp bits_to_bytes`

```elixir
defp bits_to_bytes(bits), do: ceil(bits / 8)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `bits` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 811: `defp writable_candidate`

```elixir
defp writable_candidate?(node), do: writable_remaining_bytes(node) > 0
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(node)` - volume/node placement candidate или summary.

### line 813: `defp writable_remaining_bytes`

```elixir
defp writable_remaining_bytes(node) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `node` - volume/node placement candidate или summary.

### line 817: `defp write_limit_exceeded`

```elixir
defp write_limit_exceeded?(%{maxArchiveWriteBytesPerSec: nil}, _additional), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(%{maxArchiveWriteBytesPerSec: nil}, _additional)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 819: `defp write_limit_exceeded`

```elixir
defp write_limit_exceeded?(node, additional) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(node, additional) do` - volume/node placement candidate или summary.

### line 823: `defp cpu_pressure`

```elixir
defp cpu_pressure(%{cpuLoad: load, cpuCores: cores})
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 828: `defp cpu_pressure`

```elixir
defp cpu_pressure(_node), do: 0
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_node` - volume/node placement candidate или summary.

### line 830: `defp same_physical_host`

```elixir
defp same_physical_host?(_node, nil), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_node, nil)` - volume/node placement candidate или summary.

### line 832: `defp same_physical_host`

```elixir
defp same_physical_host?(node, master_node) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(node, master_node) do` - volume/node placement candidate или summary.

### line 838: `defp warning`

```elixir
defp warning(code, stream, node, severity) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream` - camera/stream config или failover runtime state.
- `node` - volume/node placement candidate или summary.
- `severity` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 849: `defp maybe_warning`

```elixir
defp maybe_warning(warnings, false, _code, _stream, _node, _severity), do: warnings
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_stream` - camera/stream config или failover runtime state.
- `_node` - volume/node placement candidate или summary.
- `_severity` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 851: `defp maybe_warning`

```elixir
defp maybe_warning(warnings, true, code, stream, node, severity) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream` - camera/stream config или failover runtime state.
- `node` - volume/node placement candidate или summary.
- `severity` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 855: `defp warning_codes`

```elixir
defp warning_codes(warnings) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 861: `defp maybe_failure_warning`

```elixir
defp maybe_failure_warning(warnings, false, _code, _scenario, _impact), do: warnings
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_scenario` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_impact` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 863: `defp maybe_failure_warning`

```elixir
defp maybe_failure_warning(warnings, true, code, scenario, impact) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `warnings` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `true` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `scenario` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `impact` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp failure_impact_safe`

```elixir
defp failure_impact_safe?(impact) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(impact) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 884: `defp warning_message`

```elixir
defp warning_message("unknown_master_node"), do: "Master node is not present in planner input."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"unknown_master_node"` - volume/node placement candidate или summary.

### line 885: `defp warning_message`

```elixir
defp warning_message("no_writable_backup_candidate"), do: "No writable backup node candidate."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"no_writable_backup_candidate"` - ключ или идентификатор failover сущности.

### line 887: `defp warning_message`

```elixir
defp warning_message("no_backup_candidate"), do: "No backup node candidate outside the master host."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"no_backup_candidate"` - ключ или идентификатор failover сущности.

### line 890: `defp warning_message`

```elixir
defp warning_message("insufficient_storage"), do: "Backup node does not have enough writable storage."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"insufficient_storage"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 893: `defp warning_message`

```elixir
defp warning_message("ingest_capacity_exceeded"), do: "Backup node ingest capacity is exceeded."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"ingest_capacity_exceeded"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 895: `defp warning_message`

```elixir
defp warning_message("write_throughput_capacity_exceeded"), do: "Backup node write throughput is exceeded."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"write_throughput_capacity_exceeded"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 898: `defp warning_message`

```elixir
defp warning_message("single_node_failure_storage_overload"), do: "A single node failure can exhaust backup storage on this node."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"single_node_failure_storage_overload"` - volume/node placement candidate или summary.

### line 901: `defp warning_message`

```elixir
defp warning_message("single_node_failure_ingest_overload"), do: "A single node failure can exceed ingest capacity on this node."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"single_node_failure_ingest_overload"` - volume/node placement candidate или summary.

### line 904: `defp warning_message`

```elixir
defp warning_message("single_node_failure_write_overload"), do: "A single node failure can exceed write throughput on this node."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `"single_node_failure_write_overload"` - volume/node placement candidate или summary.

### line 907: `defp warning_message`

```elixir
defp warning_message(_code), do: "Placement planner warning."
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_code` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 909: `defp node_id`

```elixir
defp node_id(metrics) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 915: `defp physical_host`

```elixir
defp physical_host(metrics) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 919: `defp hostname`

```elixir
defp hostname do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 926: `defp cpu_cores`

```elixir
defp cpu_cores(metrics) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 936: `defp cpu_load`

```elixir
defp cpu_load(metrics) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 951: `defp memory_value`

```elixir
defp memory_value(metrics, key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.

### line 955: `defp storage_sum`

```elixir
defp storage_sum(%{volumes: volumes}, key) when is_list(volumes) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.

### line 963: `defp storage_sum`

```elixir
defp storage_sum(_volume_status, _key), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_volume_status` - volume/node placement candidate или summary.
- `_key` - ключ или идентификатор failover сущности.

### line 965: `defp storage_writable_bytes`

```elixir
defp storage_writable_bytes(%{volumes: volumes}) when is_list(volumes) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 974: `defp storage_writable_bytes`

```elixir
defp storage_writable_bytes(_volume_status), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_volume_status` - volume/node placement candidate или summary.

### line 976: `defp archive_write_bytes_per_sec`

```elixir
defp archive_write_bytes_per_sec(metrics) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `metrics` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 983: `defp normalized_base_url`

```elixir
defp normalized_base_url(nil), do: nil
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 985: `defp normalized_base_url`

```elixir
defp normalized_base_url(value) when is_binary(value) do
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 992: `defp normalized_base_url`

```elixir
defp normalized_base_url(_value), do: nil
```

**Роль.** строит или нормализует peer DVR URL.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 994: `defp value`

```elixir
defp value(%{} = map, string_key, atom_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор failover сущности.
- `atom_key` - ключ или идентификатор failover сущности.

### line 998: `defp value`

```elixir
defp value(_map, _string_key, _atom_key), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_string_key` - ключ или идентификатор failover сущности.
- `_atom_key` - ключ или идентификатор failover сущности.

### line 1000: `defp string_value`

```elixir
defp string_value(map, string_key, atom_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `string_key` - ключ или идентификатор failover сущности.
- `atom_key` - ключ или идентификатор failover сущности.

### line 1008: `defp map_value`

```elixir
defp map_value(%{} = map, key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.

### line 1009: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор failover сущности.

### line 1011: `defp non_negative_int`

```elixir
defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1013: `defp non_negative_int`

```elixir
defp non_negative_int(value) when is_float(value) and value >= 0, do: round(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1015: `defp non_negative_int`

```elixir
defp non_negative_int(value) when is_binary(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1022: `defp non_negative_int`

```elixir
defp non_negative_int(_value), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1024: `defp positive_int`

```elixir
defp positive_int(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1031: `defp non_negative_number`

```elixir
defp non_negative_number(value) when is_number(value) and value >= 0, do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1033: `defp non_negative_number`

```elixir
defp non_negative_number(value) when is_binary(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1040: `defp non_negative_number`

```elixir
defp non_negative_number(_value), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1042: `defp positive_number`

```elixir
defp positive_number(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1049: `defp truthy`

```elixir
defp truthy?(value) when value in [true, "true", "1", "yes", "on"], do: true
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1050: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1052: `defp blank`

```elixir
defp blank?(value), do: is_nil(blank_to_nil(value))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1054: `defp blank_to_nil`

```elixir
defp blank_to_nil(value) when is_binary(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1061: `defp blank_to_nil`

```elixir
defp blank_to_nil(_value), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1063: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
