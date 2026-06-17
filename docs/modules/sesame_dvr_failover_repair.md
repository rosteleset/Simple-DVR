# `SesameDvr.Failover.Repair`

Копирует/восстанавливает недостающие archive ranges с peer.

- Исходник: `lib/sesame_dvr/failover/repair.ex`
- Функций/клауза: 124

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Копирует/восстанавливает недостающие archive ranges с peer. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 23: `def run_once`

```elixir
def run_once(camera, opts \\ [])
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 25: `def run_once`

```elixir
def run_once( %Camera{failover: %Failover{mode: "master", repair_enabled: true}} = camera, opts ) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 41: `def run_once`

```elixir
def run_once(%Camera{} = camera, _opts) do
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `camera` - camera/stream config или failover runtime state.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 45: `def run_once`

```elixir
def run_once(_camera, _opts), do: {:error, :invalid_camera}
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- `_camera` - camera/stream config или failover runtime state.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 47: `def plan_missing`

```elixir
def plan_missing(local_entries, remote_segments)
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `local_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remote_segments` - archive range/segment, проверяемый или копируемый repair.

### line 54: `def plan_segments`

```elixir
def plan_segments(local_entries, remote_segments)
```

**Роль.** планирует размещение streams по nodes/volumes.

**Параметры.**

- `local_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `remote_segments` - archive range/segment, проверяемый или копируемый repair.

### line 77: `defp repair_window`

```elixir
defp repair_window( %Config{} = config, %Camera{} = camera, %Failover{} = failover, from_unix, to_unix, opts ) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 146: `defp fetch_repair_segments`

```elixir
defp fetch_repair_segments(%PeerUrl{} = peer, local_entries, from_unix, to_unix, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `local_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 156: `defp repairable_remote_segments`

```elixir
defp repairable_remote_segments(remote_segments, _from_unix, to_unix, opts)
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `remote_segments` - archive range/segment, проверяемый или копируемый repair.
- `_from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 165: `defp remote_segment_complete_before`

```elixir
defp remote_segment_complete_before?(segment, to_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(segment, to_unix) do` - archive range/segment, проверяемый или копируемый repair.

### line 178: `defp fetch_segments_via_playback`

```elixir
defp fetch_segments_via_playback(%PeerUrl{} = peer, local_entries, from_unix, to_unix, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `local_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 191: `defp fetch_playlist_segments_for_ranges`

```elixir
defp fetch_playlist_segments_for_ranges(%PeerUrl{} = peer, ranges, opts) when is_list(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `ranges` - archive range/segment, проверяемый или копируемый repair.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 205: `defp fetch_segments`

```elixir
defp fetch_segments(%PeerUrl{} = peer, from_unix, to_unix, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 221: `defp coverage_from_unix`

```elixir
defp coverage_from_unix(%Config{} = config, from_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp repair_to_unix`

```elixir
defp repair_to_unix(%Config{} = config, %Failover{} = failover, now_unix, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 240: `defp auto_repair_settle_sec`

```elixir
defp auto_repair_settle_sec(%Config{} = config, %Failover{} = failover, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 259: `defp seconds_value`

```elixir
defp seconds_value(value) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 260: `defp seconds_value`

```elixir
defp seconds_value(value) when is_float(value) and value > 0, do: ceil(value)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 261: `defp seconds_value`

```elixir
defp seconds_value(_value), do: 0
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 263: `defp fetch_remote_ranges`

```elixir
defp fetch_remote_ranges(%PeerUrl{} = peer, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 279: `defp normalize_recording_status_result`

```elixir
defp normalize_recording_status_result({:ok, status}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, status}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 294: `defp normalize_recording_status_result`

```elixir
defp normalize_recording_status_result({:error, _reason} = error), do: error
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 295: `defp normalize_recording_status_result`

```elixir
defp normalize_recording_status_result(other), do: {:error, {:bad_recording_status, other}}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 297: `defp fetch_playlist_segments`

```elixir
defp fetch_playlist_segments(%PeerUrl{} = peer, from_unix, to_unix, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 313: `defp normalize_playlist_result`

```elixir
defp normalize_playlist_result({:ok, playlist}, %PeerUrl{} = peer) when is_binary(playlist) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, playlist}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `peer` - peer DVR URL/config или нормализованный endpoint.

### line 317: `defp normalize_playlist_result`

```elixir
defp normalize_playlist_result({:error, _reason} = error, _peer), do: error
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_peer` - peer DVR URL/config или нормализованный endpoint.

### line 318: `defp normalize_playlist_result`

```elixir
defp normalize_playlist_result(other, _peer), do: {:error, {:bad_hls_playlist, other}}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_peer` - peer DVR URL/config или нормализованный endpoint.

### line 320: `defp parse_hls_playlist_segments`

```elixir
defp parse_hls_playlist_segments(%PeerUrl{} = peer, playlist) when is_binary(playlist) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `playlist` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 352: `defp parse_extinf_duration`

```elixir
defp parse_extinf_duration(line) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp parse_byterange_line`

```elixir
defp parse_byterange_line(line) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 366: `defp parse_map_byterange`

```elixir
defp parse_map_byterange(line) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 373: `defp parse_byterange_spec`

```elixir
defp parse_byterange_spec(spec) when is_binary(spec) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 392: `defp parse_byterange_spec`

```elixir
defp parse_byterange_spec(_spec), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_spec` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 394: `defp playlist_segment_from_uri`

```elixir
defp playlist_segment_from_uri(%PeerUrl{} = peer, uri, state) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/worker/event store.

### line 413: `defp relative_from_media_uri`

```elixir
defp relative_from_media_uri(camera_name, uri) when is_binary(camera_name) and is_binary(uri) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 450: `defp relative_from_media_uri`

```elixir
defp relative_from_media_uri(_camera_name, _uri), do: {:error, :invalid_hls_segment_uri}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_camera_name` - camera/stream config или failover runtime state.
- `_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 452: `defp hls_segment_relative_to_archive_relative`

```elixir
defp hls_segment_relative_to_archive_relative(relative) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 460: `defp range_bounds_from_status`

```elixir
defp range_bounds_from_status(%{} = range) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `range` - archive range/segment, проверяемый или копируемый repair.

### line 477: `defp range_bounds_from_status`

```elixir
defp range_bounds_from_status(_range), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_range` - archive range/segment, проверяемый или копируемый repair.

### line 479: `defp clip_ranges`

```elixir
defp clip_ranges(ranges, from_unix, to_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 486: `defp subtract_ranges`

```elixir
defp subtract_ranges(remote_ranges, local_ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `remote_ranges` - archive range/segment, проверяемый или копируемый repair.
- `local_ranges` - archive range/segment, проверяемый или копируемый repair.

### line 497: `defp subtract_range_from_fragments`

```elixir
defp subtract_range_from_fragments({local_from, local_to}, fragments) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{local_from, local_to}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragments` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 518: `defp merge_ranges`

```elixir
defp merge_ranges(ranges) when is_list(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 538: `defp dedupe_segments`

```elixir
defp dedupe_segments(segments) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `segments` - archive range/segment, проверяемый или копируемый repair.

### line 544: `defp normalize_fetch_result`

```elixir
defp normalize_fetch_result({:ok, %{"segments" => segments}}) when is_list(segments), do: {:ok, segments}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, %{"segments"` - archive range/segment, проверяемый или копируемый repair.

### line 547: `defp normalize_fetch_result`

```elixir
defp normalize_fetch_result({:ok, %{segments: segments}}) when is_list(segments), do: {:ok, segments}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, %{segments: segments}}` - archive range/segment, проверяемый или копируемый repair.

### line 550: `defp normalize_fetch_result`

```elixir
defp normalize_fetch_result({:ok, segments}) when is_list(segments), do: {:ok, segments}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, segments}` - archive range/segment, проверяемый или копируемый repair.

### line 551: `defp normalize_fetch_result`

```elixir
defp normalize_fetch_result({:error, _reason} = error), do: error
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 552: `defp normalize_fetch_result`

```elixir
defp normalize_fetch_result(other), do: {:error, {:bad_segments_manifest, other}}
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 554: `defp http_get_json`

```elixir
defp http_get_json(url) when is_binary(url) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.

### line 574: `defp http_get_text`

```elixir
defp http_get_text(url) when is_binary(url) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.

### line 593: `defp http_post_json`

```elixir
defp http_post_json(url, payload) when is_binary(url) and is_map(payload) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 614: `defp local_entries`

```elixir
defp local_entries(camera_name, from_unix, to_unix) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 622: `defp import_segment`

```elixir
defp import_segment(%Config{} = config, %Camera{} = camera, %PeerUrl{} = peer, segment, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `peer` - peer DVR URL/config или нормализованный endpoint.
- `segment` - archive range/segment, проверяемый или копируемый repair.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 659: `defp import_segment_to_path`

```elixir
defp import_segment_to_path( %Config{} = config, %Camera{} = camera, %PeerUrl{} = peer, segment, opts, full_path, %Volume{} = volume, relative_entry ) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `peer` - peer DVR URL/config или нормализованный endpoint.
- `segment` - archive range/segment, проверяемый или копируемый repair.
- `opts` - keyword/options map с failover/repair/runtime flags.
- `full_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `volume` - volume/node placement candidate или summary.
- `relative_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 710: `defp overlap_result`

```elixir
defp overlap_result(segment) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `segment` - archive range/segment, проверяемый или копируемый repair.

### line 721: `defp maybe_log_overlap_warning`

```elixir
defp maybe_log_overlap_warning(_camera_name, [], _peer_url), do: :ok
```

**Роль.** пишет или читает failover events/logs.

**Параметры.**

- `_camera_name` - camera/stream config или failover runtime state.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_peer_url` - peer DVR URL/config или нормализованный endpoint.

### line 723: `defp maybe_log_overlap_warning`

```elixir
defp maybe_log_overlap_warning(camera_name, overlapping_segments, peer_url) do
```

**Роль.** пишет или читает failover events/logs.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `overlapping_segments` - archive range/segment, проверяемый или копируемый repair.
- `peer_url` - peer DVR URL/config или нормализованный endpoint.

### line 747: `defp maybe_ack_repaired_segments`

```elixir
defp maybe_ack_repaired_segments( _camera_name, _peer, %Failover{repair_delete_on_backup: false}, summary, _missing_segments, _import_results, _overlapping_segments, _opts ) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `_camera_name` - camera/stream config или failover runtime state.
- `_peer` - peer DVR URL/config или нормализованный endpoint.
- `%Failover{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_missing_segments` - archive range/segment, проверяемый или копируемый repair.
- `_import_results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_overlapping_segments` - archive range/segment, проверяемый или копируемый repair.
- `_opts` - keyword/options map с failover/repair/runtime flags.

### line 760: `defp maybe_ack_repaired_segments`

```elixir
defp maybe_ack_repaired_segments( camera_name, %PeerUrl{} = peer, %Failover{repair_delete_on_backup: true} = failover, summary, missing_segments, import_results, overlapping_segments, opts ) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `peer` - peer DVR URL/config или нормализованный endpoint.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `summary` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `missing_segments` - archive range/segment, проверяемый или копируемый repair.
- `import_results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `overlapping_segments` - archive range/segment, проверяемый или копируемый repair.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 835: `defp successfully_repaired_segments`

```elixir
defp successfully_repaired_segments(missing_segments, import_results) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `missing_segments` - archive range/segment, проверяемый или копируемый repair.
- `import_results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 843: `defp repaired_result`

```elixir
defp repaired_result?(%{status: :imported}), do: true
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(%{status: :imported})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 844: `defp repaired_result`

```elixir
defp repaired_result?(%{status: :skipped, reason: :already_exists}), do: true
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(%{status: :skipped, reason: :already_exists})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 845: `defp repaired_result`

```elixir
defp repaired_result?(_result), do: false
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(_result)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 847: `defp ack_overlapping_segments`

```elixir
defp ack_overlapping_segments?(opts, missing_segments) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(opts, missing_segments) do` - keyword/options map с failover/repair/runtime flags.

### line 851: `defp ack_ranges_from_segments`

```elixir
defp ack_ranges_from_segments(segments) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `segments` - archive range/segment, проверяемый или копируемый repair.

### line 865: `defp merge_ack_ranges`

```elixir
defp merge_ack_ranges(ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `ranges` - archive range/segment, проверяемый или копируемый repair.

### line 880: `defp post_repair_ack`

```elixir
defp post_repair_ack(%PeerUrl{} = peer, payload, opts) when is_map(payload) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `payload` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 894: `defp normalize_repair_ack_result`

```elixir
defp normalize_repair_ack_result(:ok), do: :ok
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 895: `defp normalize_repair_ack_result`

```elixir
defp normalize_repair_ack_result({:ok, _body}), do: :ok
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `{:ok, _body}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 896: `defp normalize_repair_ack_result`

```elixir
defp normalize_repair_ack_result({:error, _reason} = error), do: error
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 897: `defp normalize_repair_ack_result`

```elixir
defp normalize_repair_ack_result(other), do: {:error, {:bad_repair_ack_response, other}}
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 899: `defp default_write_volume`

```elixir
defp default_write_volume(%Config{} = config) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.

### line 906: `defp download_segment_to_file`

```elixir
defp download_segment_to_file(%PeerUrl{} = peer, %{media_url: media_url}, tmp_path, opts) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `peer` - peer DVR URL/config или нормализованный endpoint.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 918: `defp with_retry`

```elixir
defp with_retry(opts, fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `opts` - keyword/options map с failover/repair/runtime flags.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 932: `defp retry`

```elixir
defp retry(fun, attempts_left, delay_ms) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `attempts_left` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 943: `defp normalize_attempts`

```elixir
defp normalize_attempts(value) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 944: `defp normalize_attempts`

```elixir
defp normalize_attempts(_value), do: @default_repair_attempts
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 946: `defp normalize_retry_delay_ms`

```elixir
defp normalize_retry_delay_ms(value) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 947: `defp normalize_retry_delay_ms`

```elixir
defp normalize_retry_delay_ms(_value), do: @default_retry_delay_ms
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 949: `defp download_chunk`

```elixir
defp download_chunk(url, offset, opts) when is_binary(url) and is_integer(offset) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 957: `defp http_get_binary`

```elixir
defp http_get_binary(url, offset) when is_binary(url) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `url` - peer DVR URL/config или нормализованный endpoint.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 989: `defp write_download_chunk`

```elixir
defp write_download_chunk({:ok, body}, tmp_path, offset) when is_binary(body) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, body}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 993: `defp write_download_chunk`

```elixir
defp write_download_chunk({:ok, body, :replace}, tmp_path, _offset) when is_binary(body) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:ok, body, :replace}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 997: `defp write_download_chunk`

```elixir
defp write_download_chunk({:error, {:partial_body, body, reason}}, tmp_path, offset)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, {:partial_body, body, reason}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1003: `defp write_download_chunk`

```elixir
defp write_download_chunk({:error, {:partial_body, body, :replace, reason}}, tmp_path, _offset)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, {:partial_body, body, :replace, reason}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1009: `defp write_download_chunk`

```elixir
defp write_download_chunk({:error, _reason} = error, _tmp_path, _offset), do: error
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `{:error, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1011: `defp append_or_replace_download_body`

```elixir
defp append_or_replace_download_body(tmp_path, body, offset, mode)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1026: `defp file_size`

```elixir
defp file_size(path) when is_binary(path) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1033: `defp write_download_body`

```elixir
defp write_download_body(tmp_path, body, write_mode) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `tmp_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `write_mode` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1041: `defp register_segment`

```elixir
defp register_segment( %Config{} = config, %Camera{} = camera, %Volume{} = volume, full_path, relative_entry, segment ) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `config` - failover/license/config policy snapshot.
- `camera` - camera/stream config или failover runtime state.
- `volume` - volume/node placement candidate или summary.
- `full_path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `relative_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment` - archive range/segment, проверяемый или копируемый repair.

### line 1077: `defp normalize_segment`

```elixir
defp normalize_segment(%{} = segment) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `segment` - archive range/segment, проверяемый или копируемый repair.

### line 1106: `defp normalize_segment`

```elixir
defp normalize_segment(_segment), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_segment` - archive range/segment, проверяемый или копируемый repair.

### line 1108: `defp covered_by_local_archive`

```elixir
defp covered_by_local_archive?(segment, local_ranges) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `?(segment, local_ranges) do` - archive range/segment, проверяемый или копируемый repair.

### line 1114: `defp entry_range`

```elixir
defp entry_range(%{} = entry, fallback_duration) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1132: `defp entry_range`

```elixir
defp entry_range(_entry, _fallback_duration), do: []
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1134: `defp segment_range`

```elixir
defp segment_range(%{unix: unix, duration: duration}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1138: `defp max_duration`

```elixir
defp max_duration(duration) when is_number(duration) and duration > 0, do: max(duration, 1)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1139: `defp max_duration`

```elixir
defp max_duration(_duration), do: 1
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1141: `defp local_entry_duration`

```elixir
defp local_entry_duration(duration, _fallback_duration)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1146: `defp local_entry_duration`

```elixir
defp local_entry_duration(_duration, fallback_duration), do: fallback_duration
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_duration` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1148: `defp local_segment_duration`

```elixir
defp local_segment_duration do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 1160: `defp value`

```elixir
defp value(map, key, fallback_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.
- `fallback_key` - ключ или идентификатор failover сущности.

### line 1164: `defp int_value`

```elixir
defp int_value(map, key, fallback_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.
- `fallback_key` - ключ или идентификатор failover сущности.

### line 1173: `defp parse_int`

```elixir
defp parse_int(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1180: `defp number_value`

```elixir
defp number_value(map, key, fallback_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.
- `fallback_key` - ключ или идентификатор failover сущности.

### line 1189: `defp parse_float`

```elixir
defp parse_float(value) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1196: `defp byterange_value`

```elixir
defp byterange_value(map, key, fallback_key) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор failover сущности.
- `fallback_key` - ключ или идентификатор failover сущности.

### line 1204: `defp byterange`

```elixir
defp byterange(offset, length)
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `length` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1209: `defp byterange`

```elixir
defp byterange(_offset, _length), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_offset` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_length` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1211: `defp count_results`

```elixir
defp count_results(results, status), do: Enum.count(results, &(Map.get(&1, :status) == status))
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `results` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1213: `defp auto_repair`

```elixir
defp auto_repair?(opts), do: Keyword.get(opts, :auto, false) == true
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(opts)` - keyword/options map с failover/repair/runtime flags.

### line 1215: `defp log_repair_attempt`

```elixir
defp log_repair_attempt?(opts, missing_segments) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(opts, missing_segments) do` - keyword/options map с failover/repair/runtime flags.

### line 1219: `defp log_repair_result`

```elixir
defp log_repair_result?(opts, {:ok, summary}) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(opts, {:ok, summary}) do` - keyword/options map с failover/repair/runtime flags.

### line 1227: `defp log_repair_result`

```elixir
defp log_repair_result?(_opts, {:error, _reason}), do: true
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `?(_opts, {:error, _reason})` - keyword/options map с failover/repair/runtime flags.

### line 1229: `defp maybe_log_repair_result`

```elixir
defp maybe_log_repair_result(camera_name, result, opts) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `result` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с failover/repair/runtime flags.

### line 1235: `defp log_repair_started`

```elixir
defp log_repair_started(camera_name, %Failover{} = failover, from_unix, to_unix) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `failover` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `from_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `to_unix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1246: `defp log_repair_result`

```elixir
defp log_repair_result(camera_name, {:ok, summary}) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `{:ok, summary}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1266: `defp log_repair_result`

```elixir
defp log_repair_result(camera_name, {:error, reason}) do
```

**Роль.** выполняет repair/copy недостающего archive range.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1275: `defp record_result`

```elixir
defp record_result(camera_name, {:ok, summary}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `{:ok, summary}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1279: `defp record_result`

```elixir
defp record_result(camera_name, {:error, reason}) do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `camera_name` - camera/stream config или failover runtime state.
- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1283: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- Нет явных параметров.

### line 1293: `defp response_error`

```elixir
defp response_error(body) when is_binary(body) and byte_size(body) > 0 do
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1297: `defp response_error`

```elixir
defp response_error(_body), do: nil
```

**Роль.** внутренний helper failover pipeline.

**Параметры.**

- `_body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
