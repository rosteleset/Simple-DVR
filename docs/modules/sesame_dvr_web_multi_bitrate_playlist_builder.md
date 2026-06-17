# `SesameDvr.Web.MultiBitratePlaylistBuilder`

HLS playlists/master playlists для multi-bitrate variants.

- Исходник: `lib/sesame_dvr/web/multi_bitrate_playlist_builder.ex`
- Функций/клауза: 60

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HLS playlists/master playlists для multi-bitrate variants. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 18: `def live_media_playlist`

```elixir
def live_media_playlist( %Config{} = config, %MultiBitrateStream{} = stream, %Variant{} = variant, opts \\ [] ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с web/API/playback flags.

### line 55: `def live_media_anchors`

```elixir
def live_media_anchors(%Config{} = config, %MultiBitrateStream{} = stream) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `stream` - имя камеры/stream или stream config.

### line 75: `defp common_anchor_map`

```elixir
defp common_anchor_map(anchors) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `anchors` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 84: `defp with_program_date_times`

```elixir
defp with_program_date_times(entries) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 93: `defp with_segment_proxy_uris`

```elixir
defp with_segment_proxy_uris( entries, %MultiBitrateStream{} = stream, %Variant{} = variant, anchor_ms, fragment_sequence ) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream` - имя камеры/stream или stream config.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 127: `defp segment_proxy_uri`

```elixir
defp segment_proxy_uri( stream_name, variant_name, %{relative: relative} = entry, base_time_us, fragment_sequence )
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `stream_name` - имя камеры/stream или stream config.
- `variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 156: `defp segment_proxy_uri`

```elixir
defp segment_proxy_uri(_stream_name, _variant_name, _entry, _base_time_us, _fragment_sequence), do: nil
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_stream_name` - имя камеры/stream или stream config.
- `_variant_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_base_time_us` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fragment_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 159: `defp anchored_media_sequence`

```elixir
defp anchored_media_sequence(entries, selected_entries, anchor_ms, fallback_media_sequence)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `selected_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_media_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 176: `defp anchored_media_sequence`

```elixir
defp anchored_media_sequence(_entries, _selected_entries, _anchor_ms, fallback_media_sequence), do: fallback_media_sequence
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_selected_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback_media_sequence` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 179: `defp fragment_sequence_base`

```elixir
defp fragment_sequence_base(config, variant, entries, selected_entries, anchor_ms)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `selected_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp fragment_sequence_base`

```elixir
defp fragment_sequence_base(_config, _variant, _entries, _selected_entries, _anchor_ms), do: 0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_selected_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 201: `defp entry_fragment_count`

```elixir
defp entry_fragment_count(%{fragment_count: fragment_count})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 206: `defp entry_fragment_count`

```elixir
defp entry_fragment_count(_entry), do: 1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 208: `defp entry_fragment_count`

```elixir
defp entry_fragment_count(config, %Variant{} = variant, entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp entry_segment_path`

```elixir
defp entry_segment_path(%Config{} = config, %Variant{stream_name: stream_name}, %{ relative: relative, volume_id: volume_id })
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `%Variant{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 236: `defp entry_segment_path`

```elixir
defp entry_segment_path(%Config{} = config, %Variant{stream_name: stream_name}, %{ relative: relative })
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `%Variant{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 243: `defp entry_segment_path`

```elixir
defp entry_segment_path(_config, _variant, _entry), do: nil
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
- `_variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 245: `defp segment_base_time_us`

```elixir
defp segment_base_time_us(entry, anchor_ms) when is_integer(anchor_ms) and anchor_ms >= 0 do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 253: `defp segment_base_time_us`

```elixir
defp segment_base_time_us(_entry, _anchor_ms), do: 0
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 255: `defp playlist_anchor_ms`

```elixir
defp playlist_anchor_ms(_entries, anchor_ms) when is_integer(anchor_ms) and anchor_ms >= 0 do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 259: `defp playlist_anchor_ms`

```elixir
defp playlist_anchor_ms(entries, _anchor_ms) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_anchor_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 269: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 273: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{unix: unix}) when is_float(unix), do: round(unix * 1_000)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 275: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(%{relative: relative}) when is_binary(relative) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 285: `defp entry_unix_ms`

```elixir
defp entry_unix_ms(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 287: `defp hls_relative`

```elixir
defp hls_relative(relative) do
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `relative` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 295: `defp maybe_add_volume_query`

```elixir
defp maybe_add_volume_query(params, %{volume_id: volume_id}) when is_binary(volume_id) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 299: `defp maybe_add_volume_query`

```elixir
defp maybe_add_volume_query(params, _entry), do: params
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `params` - HTTP request params или route params.
- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 301: `defp put_proxy_init_uri`

```elixir
defp put_proxy_init_uri(%{init_uri: init_uri} = entry, segment_uri) when is_binary(init_uri) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `segment_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 305: `defp put_proxy_init_uri`

```elixir
defp put_proxy_init_uri(entry, _segment_uri), do: entry
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_segment_uri` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 307: `defp encode_path_segment`

```elixir
defp encode_path_segment(segment), do: URI.encode(segment, &URI.char_unreserved?/1)
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `segment` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 309: `defp entry_program_date_time`

```elixir
defp entry_program_date_time(%{unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 313: `defp entry_program_date_time`

```elixir
defp entry_program_date_time(%{unix: unix}) when is_integer(unix) and unix >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 317: `defp entry_program_date_time`

```elixir
defp entry_program_date_time(%{unix: unix}) when is_float(unix) and unix >= 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 324: `defp entry_program_date_time`

```elixir
defp entry_program_date_time(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 326: `defp format_program_date_time`

```elixir
defp format_program_date_time(value, unit) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `unit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 333: `defp insert_program_date_times`

```elixir
defp insert_program_date_times(playlist, entries) when is_binary(playlist) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `playlist` - HLS playlist/master playlist данные.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 360: `defp load_snapshots`

```elixir
defp load_snapshots(%Config{} = config, %MultiBitrateStream{variants: variants}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `%MultiBitrateStream{}` - имя камеры/stream или stream config.

### line 375: `defp variant_snapshot`

```elixir
defp variant_snapshot(config, %Variant{stream_name: stream_name} = variant) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 391: `defp safe_live_entries`

```elixir
defp safe_live_entries(stream_name, window) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `stream_name` - имя камеры/stream или stream config.
- `window` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 399: `defp common_live_edge`

```elixir
defp common_live_edge(snapshots, config) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `snapshots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - config snapshot или settings payload из API.

### line 409: `defp latest_entry_end`

```elixir
defp latest_entry_end([], _config), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_config` - config snapshot или settings payload из API.

### line 411: `defp latest_entry_end`

```elixir
defp latest_entry_end(entries, config) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - config snapshot или settings payload из API.

### line 421: `defp snapshot_for_variant`

```elixir
defp snapshot_for_variant(snapshots, %Variant{name: variant_name}) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `snapshots` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `%Variant{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 428: `defp synchronized_entries`

```elixir
defp synchronized_entries(%{entries: entries, total_count: total_count}, config, common_edge) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - config snapshot или settings payload из API.
- `common_edge` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 454: `defp entry_overlaps_window`

```elixir
defp entry_overlaps_window?(entry, config, window_start, common_edge) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(entry, config, window_start, common_edge) do` - config snapshot или settings payload из API.

### line 462: `defp entry_end`

```elixir
defp entry_end(entry, config) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - config snapshot или settings payload из API.

### line 469: `defp valid_entry_unix`

```elixir
defp valid_entry_unix?(entry) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `?(entry) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 476: `defp entry_unix`

```elixir
defp entry_unix(%{unix: unix}) when is_integer(unix), do: unix * 1.0
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 477: `defp entry_unix`

```elixir
defp entry_unix(%{unix: unix}) when is_float(unix), do: unix
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 478: `defp entry_unix`

```elixir
defp entry_unix(_entry), do: nil
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 480: `defp entry_duration`

```elixir
defp entry_duration(%{duration: duration}, _config) when is_number(duration) and duration > 0 do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_config` - config snapshot или settings payload из API.

### line 484: `defp entry_duration`

```elixir
defp entry_duration(_entry, config), do: segment_duration(config)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `config` - config snapshot или settings payload из API.

### line 486: `defp sample_window`

```elixir
defp sample_window(config) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.

### line 491: `defp target_window_seconds`

```elixir
defp target_window_seconds(config), do: live_window(config) * segment_duration(config)
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `config` - config snapshot или settings payload из API.

### line 493: `defp live_window`

```elixir
defp live_window(%Config{live_window: live_window})
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.

### line 498: `defp live_window`

```elixir
defp live_window(_config), do: 1
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `_config` - config snapshot или settings payload из API.

### line 500: `defp segment_duration`

```elixir
defp segment_duration(%Config{segment_duration: duration})
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `%Config{}` - config snapshot или settings payload из API.

### line 505: `defp segment_duration`

```elixir
defp segment_duration(_config), do: 1.0
```

**Роль.** обслуживает playback endpoint/session/playlist.

**Параметры.**

- `_config` - config snapshot или settings payload из API.
