# `SesameDvr.DVR.PlaylistEntries`

Файл: `lib/sesame_dvr/dvr/playlist_entries.ex`.

`PlaylistEntries` преобразует segment entries из `SegmentIndex`/storage catalog в
структуры, пригодные для HLS playlist renderer. На этом слое entry получает
правильный media URI, `unix_ms`, duration, fMP4 init/media byteranges,
discontinuity flags и, при live compatibility mode, query-параметры для
window-relative rewrite self-initializing fMP4 timeline.

Модуль не рендерит текст плейлиста. Он готовит нормализованный список entries для
`PlaylistBuilder`: обычные archive/live segments, legacy paths и multi-volume
volume media URLs приводятся к единой форме.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `build`
Параметры: `config, camera_name, segment_entries, opts \\ [] when is_binary(camera_name)`.

Основной entrypoint для нормального runtime config. Берёт `segments_root` из
`ArchiveStorage`, превращает segment entries в playlist entries, нормализует
durations, ставит discontinuities и при необходимости добавляет continuous
self-initializing fMP4 timeline rewrite query.

### `build_from_segments_root`
Параметры: `segments_root, segment_duration, camera_name, segment_entries, opts \\ []`.

Альтернативный entrypoint, когда caller уже знает конкретный `segments_root` и
duration. Используется для путей, где полного `Config` нет или не нужен.

### `normalize_playlist_durations`
Параметры: `entries, segment_duration`.

Восстанавливает durations через `RangeBuilder.with_inferred_durations/2`.
Сначала удаляет текущие durations для расчёта inferred values, затем возвращает
duration обратно: точные durations сохраняет, stale fallback duration может
заменить inferred duration.

### `playlist_entry`
Параметры: `config, camera_name, segments_root, entry, opts`.

Строит один playlist entry из segment entry: берёт только HLS-значимые поля,
добавляет `unix_ms`, `segment_uri`, duration и init metadata. Возвращает
`List.wrap/1`, потому что self-initializing entry без доступных metadata может
дать `nil`.

### `put_unix_ms`
Параметры:

- `%{unix_ms: unix_ms} = playlist_entry, _relative`;
- `playlist_entry, relative`.

Оставляет уже заданный `unix_ms`, если он валидный. Иначе пытается распарсить
timestamp из basename segment filename через `Timestamps.parse_segment_filename_unix_ms/1`.

### `put_duration`
Параметры: `playlist_entry, config, camera_name, segments_root, entry, opts`.

Добавляет точную duration только когда это нужно и возможно. Если entry уже
помечен `duration_exact`, ничего не делает. Если `:hydrate_media_metadata` выключен
или entry не self-initializing, оставляет entry как есть. Для self-initializing
fMP4 читает duration из файла.

### `put_duration_from_self_initializing`
Параметры: `playlist_entry, full_path`.

Читает MP4 duration через `MP4SegmentInfo.duration/1`. При успехе кладёт
`:duration` и `duration_exact: true`; при ошибке возвращает исходный entry.

### `put_init`
Параметры: `playlist_entry, config, camera_name, segments_root, entry, segment_uri, opts`.

Добавляет fMP4 init metadata только для self-initializing entries. Для обычных
segments возвращает `nil`, поэтому caller через `List.wrap/1` отфильтровывает
неподходящие entries.

### `put_self_initializing_init`
Параметры:

- `%{init_byterange: init_byterange, segment_byterange: segment_byterange} = playlist_entry, config, camera_name, segments_root, entry, segment_uri, opts`;
- `playlist_entry, config, camera_name, segments_root, entry, segment_uri, opts`.

Если init/media byteranges уже есть в entry, добавляет `init_uri`,
`init_discontinuity_key` и при необходимости fragment count. Если metadata нет и
hydration включён, читает `MP4SegmentInfo.for_file/1` и добавляет init/media
byteranges, exact duration, base decode time и fragment count. При ошибке чтения
возвращает `nil`.

### `hydrate_media_metadata?`
Параметры: `opts`.

Читает опцию `:hydrate_media_metadata`, default `true`. Управляет тем, можно ли
лезть в MP4 файл за duration/init/fragment metadata.

### `segment_uri`
Параметры:

- `%Config{} = config, camera_name, relative, entry`;
- `_config, camera_name, relative, entry`.

Строит media URI. В multi-volume config берёт volume из entry и использует
`ArchiveStorage.volume_media_url/3`; если volume неизвестен или config отсутствует,
падает обратно на legacy `/dvr/<camera>/<relative>`. После этого применяет
`hls_segment_uri/2`.

### `hls_segment_uri`
Параметры:

- `uri, %{layout: :archive_fmp4} when is_binary(uri)`;
- `uri, _entry`.

Для archive fMP4 layout меняет публичное расширение `.fmp4` на `.mp4`, если URI
заканчивается на `.fmp4`. Для остальных layouts возвращает URI без изменений.

### `legacy_segment_uri`
Параметры: `camera_name, relative`.

Строит legacy media path `/dvr/<camera_name>/<relative>`.

### `segment_full_path`
Параметры:

- `%Config{} = config, camera_name, segments_root, entry`;
- `_config, camera_name, segments_root, entry`.

Строит filesystem path к segment file. В multi-volume режиме пытается найти path
через `ArchiveStorage.segment_path/3`; если volume/path не найден, использует
`Path.join([segments_root, camera_name, entry.relative])`.

### `entry_volume`
Параметры:

- `%Config{} = config, %{volume_id: volume_id} when is_binary(volume_id)`;
- `_config, _entry`.

Достаёт volume struct из config по `entry.volume_id`; если данных нет, возвращает
`nil`.

### `replace_duration_with_inferred?`
Параметры:

- `entry, inferred_duration, segment_duration when is_number(inferred_duration) and inferred_duration > 0`;
- `_entry, _inferred_duration, _segment_duration`.

Решает, можно ли заменить duration entry на inferred duration. Exact duration
никогда не заменяет. Existing positive duration заменяет только если она похожа
на stale fallback; missing/invalid duration заменяет inferred value.

### `stale_fallback_duration?`
Параметры:

- `duration, inferred_duration, segment_duration when is_number(segment_duration) and segment_duration > 0`;
- `_duration, _inferred_duration, _segment_duration`.

Определяет, что текущая duration похожа на старый fallback: она близка к
configured segment duration, а inferred duration существенно больше.

### `maybe_put_base_decode_time`
Параметры:

- `entry, nil`;
- `entry, base_decode_time when is_integer(base_decode_time)`.

Добавляет `:base_decode_time`, если значение есть.

### `maybe_put_fragment_count`
Параметры:

- `entry, fragment_count when is_integer(fragment_count) and fragment_count > 0`;
- `entry, _fragment_count`.

Добавляет положительный `:fragment_count`; невалидные значения игнорирует.

### `maybe_put_missing_fragment_count`
Параметры:

- `%{fragment_count: fragment_count} = entry, _config, _camera_name, _segments_root, _source_entry, _opts`;
- `entry, config, camera_name, segments_root, source_entry, opts`.

Если fragment count уже есть, оставляет entry. Иначе при включённой hydration
читает `MP4SegmentInfo.for_file/1` и добавляет fragment count из metadata.

### `self_initializing_init_key`
Параметры:

- `%{init_signature: signature} when is_binary(signature) and byte_size(signature) > 0`;
- `_info`.

Возвращает ключ discontinuity для self-initializing fMP4. При наличии signature
использует `"self_initializing_fmp4:<signature>"`, иначе общий atom
`:self_initializing_fmp4`.

### `maybe_put_exact_duration`
Параметры:

- `entry, %{duration: duration} when is_number(duration) and duration > 0`;
- `entry, _info`.

Кладёт exact duration из MP4 metadata и помечает `duration_exact: true`.

### `mark_discontinuities`
Параметры: `entries, segment_duration, opts`.

Проходит entries слева направо и ставит `discontinuity: true`, если
`discontinuity?/4` показывает gap/timeline reset/self-initializing boundary между
предыдущим и текущим entry.

### `discontinuity?`
Параметры:

- `nil, _entry, _segment_duration, _opts`;
- `previous, entry, segment_duration, opts`.

Для первого entry возвращает `false`. Для остальных считает discontinuity, если
есть archive gap, reset base decode time или self-initializing continuation,
которую надо показать как отдельную fMP4 timeline.

### `self_initializing_fmp4_continuation?`
Параметры: `previous, entry, opts`.

Если включён режим continuous self-initializing fMP4 timeline, возвращает `false`;
иначе делегирует в `discontinuous_self_initializing_fmp4_continuation?/2`.

### `discontinuous_self_initializing_fmp4_continuation?`
Параметры: `previous, entry`.

Возвращает `true`, когда и предыдущий, и текущий entries являются
self-initializing fMP4. Это заставляет HLS видеть каждый файл как новую timeline,
что нужно для совместимости с player-ами, ожидающими отдельную mfhd/tfdt timeline.

### `maybe_put_continuous_self_initializing_fmp4_timeline`
Параметры: `entries, segment_duration, opts`.

Если включены `self_initializing_fmp4_timeline: :continuous` и
`:self_initializing_fmp4_rewrite_query`, добавляет к media URI query parameters
для window-relative rewrite (`base_us`, `frag_seq`, optional `hls_session`).
Поддерживает cursor base time и fragment sequence между entries и сбрасывает их
на discontinuity/timeline key change.

### `non_negative_integer_opt`
Параметры: `opts, key, default`.

Читает non-negative integer option из keyword list; невалидные значения заменяет
на default.

### `hls_timeline_reset?`
Параметры:

- `:first, _current_key, _entry`;
- `previous_key, current_key, entry`.

Для первого entry reset не нужен. Для остальных reset нужен при `discontinuity:
true` или смене init discontinuity key.

### `maybe_put_self_initializing_rewrite_query`
Параметры:

- `%{segment_uri: segment_uri, segment_byterange: segment_byterange} = entry, base_time_us, fragment_sequence, hls_session`;
- `entry, _base_time_us, _fragment_sequence, _hls_session`.

Если entry является self-initializing fMP4 и имеет segment URI/media byterange,
добавляет rewrite query params к `segment_uri`. Остальные entries возвращает без
изменений.

### `rewrite_query_params`
Параметры: `base_time_us, fragment_sequence, hls_session`.

Формирует query params `base_us` и `frag_seq`, затем добавляет `hls_session`, если
он задан.

### `maybe_append_hls_session`
Параметры:

- `params, hls_session when is_binary(hls_session) and byte_size(hls_session) > 0`;
- `params, _hls_session`.

Добавляет `{"hls_session", hls_session}` к query params, если session id непустой.

### `append_query_params`
Параметры: `uri, params when is_binary(uri) and is_list(params)`.

Добавляет URL-encoded query params к URI, выбирая `?` или `&` в зависимости от
того, есть ли query string уже.

### `continuous_self_initializing_fmp4_timeline?`
Параметры: `opts`.

Проверяет, включён ли режим `self_initializing_fmp4_timeline: :continuous`.

### `duration_to_us`
Параметры:

- `duration when is_number(duration) and duration > 0`;
- `_duration`.

Переводит duration в секундах в microseconds с округлением. Невалидное значение
даёт `0`.

### `entry_fragment_count`
Параметры:

- `%{fragment_count: fragment_count} when is_integer(fragment_count) and fragment_count > 0`;
- `_entry`.

Возвращает fragment count entry или `1` по умолчанию.

### `self_initializing_key?`
Параметры:

- `:self_initializing_fmp4`;
- `key when is_binary(key)`;
- `_key`.

Проверяет, относится ли discontinuity key к self-initializing fMP4.

### `archive_gap?`
Параметры: `previous, entry, segment_duration`.

Считает gap между концом предыдущего entry и началом текущего. Gap считается
разрывом, если превышает `max(max(entry_duration(entry), segment_duration) * 0.5, 2)`.

### `timeline_reset?`
Параметры:

- `%{base_decode_time: previous}, %{base_decode_time: current} when is_integer(previous) and is_integer(current)`;
- `_previous, _entry`.

Определяет reset media timeline по `base_decode_time`: если текущий base decode
time меньше или равен предыдущему, нужна discontinuity.

### `entry_duration`
Параметры:

- `%{duration: duration}, _segment_duration when is_number(duration) and duration > 0`;
- `_entry, segment_duration when is_number(segment_duration) and segment_duration > 0`;
- `_entry, _segment_duration`.

Возвращает duration entry, затем fallback segment duration, затем `1` секунду.
