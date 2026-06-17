# `SesameDvr.DVR.PlaylistBuilder`

Файл: `lib/sesame_dvr/dvr/playlist_builder.ex`.

`PlaylistBuilder` рендерит HLS playlist text из уже подготовленных playlist
entries. Он не ищет сегменты и не читает MP4 metadata: эти данные приходят из
`PlaylistEntries`. Основной checked path сначала пробует native renderer
`Native.FFmpegIngest.hls_playlist_build_entries/4`, а Elixir renderer используется
как fallback только когда это разрешено runtime-ом.

Модуль поддерживает live/event/VOD режимы, `EXT-X-MAP`, byte ranges,
`EXT-X-DISCONTINUITY`, `EXT-X-PROGRAM-DATE-TIME`, media sequence и endlist.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `build`
Параметры: `camera, segments, mode, segment_duration, media_sequence \\ 0`.

Legacy helper для простого списка segment filenames. Строит entries с
`segment_uri: "/dvr/<camera>/<segment>"` и общим `init_uri`, затем передаёт их в
`build_entries/4`.

### `build_entries`
Параметры: `entries, mode, segment_duration, media_sequence \\ 0`.

Рендерит playlist через Elixir path без native checked builder. Оборачивает
операцию в profiling span и вызывает `build_entries_elixir/4`.

### `build_entries_checked`
Параметры:

- `entries, mode, segment_duration`;
- `entries, mode, segment_duration, media_sequence when is_integer(media_sequence)`;
- `entries, mode, segment_duration, media_sequence, opts when is_integer(media_sequence) and is_list(opts)`.

Checked renderer. Берёт native builder из `opts[:native_builder]` или использует
`FFmpegIngest.hls_playlist_build_entries/4`. При `{:ok, playlist}` возвращает
native playlist, при `{:error, reason}` или `:unavailable` вызывает
`hls_playlist_native_fallback_or_error/5`.

### `build_entries_profiled`
Параметры: `entries, mode, media_sequence, fun when is_function(fun, 0)`.

Запускает build-функцию внутри `Profiling.span/3` с атрибутами `entries_count`,
`media_sequence` и `mode`.

### `build_entries_elixir`
Параметры: `entries, mode, segment_duration, media_sequence`.

Elixir renderer playlist-а. Собирает iodata: `#EXTM3U`, version, target duration,
mode/media sequence lines, optional live discontinuity sequence, entry lines и
endlist. Возвращает binary через `IO.iodata_to_binary/1`.

### `hls_playlist_native_fallback_or_error`
Параметры: `reason, entries, mode, segment_duration, media_sequence`.

Решает, можно ли падать обратно на Elixir renderer. License errors и protected
runtime возвращают `{:error, reason}`. В обычном runtime пишет bounded событие в
`FallbackJournal` и возвращает `{:ok, build_entries_elixir(...)}`.

### `protected_runtime?`
Параметры: нет.

Возвращает `Version.protected?/0`; используется для запрета Elixir fallback-а в
protected runtime.

### `mode_line`
Параметры:

- `:live, media_sequence`;
- `:event, media_sequence`;
- `_mode, _media_sequence`.

Формирует HLS строки режима. Live получает только `EXT-X-MEDIA-SEQUENCE`, event -
`EXT-X-PLAYLIST-TYPE:EVENT` и media sequence, остальные режимы считаются VOD.

### `endlist_line`
Параметры:

- `:live`;
- `:event`;
- `_mode`.

Для live/event не добавляет `EXT-X-ENDLIST`; для VOD/прочих режимов добавляет
`#EXT-X-ENDLIST`.

### `build_entry_lines`
Параметры:

- `[], _segment_duration`;
- `entries, segment_duration`.

Рендерит строки всех entries. Для каждого entry вычисляет requested map,
discontinuity key, необходимость discontinuity line, effective map и затем
добавляет `EXT-X-DISCONTINUITY`, `EXT-X-MAP`, `EXT-X-BYTERANGE`, `EXTINF`,
`EXT-X-PROGRAM-DATE-TIME` и segment URI в правильном порядке.

### `effective_map`
Параметры:

- `:first, _previous_key, requested_map, _current_key, _discontinuity?`;
- `nil, _previous_key, requested_map, _current_key, _discontinuity?`;
- `previous_map, previous_key, requested_map, current_key, discontinuity?`.

Определяет, нужно ли вывести новый `EXT-X-MAP`. Для self-initializing fMP4 с тем
же key и без discontinuity может сохранить предыдущий map; после discontinuity или
смены key возвращает requested map.

### `self_initializing_key?`
Параметры:

- `:self_initializing_fmp4`;
- `key when is_binary(key)`;
- `_key`.

Проверяет, относится ли discontinuity key к self-initializing fMP4.

### `discontinuity_line?`
Параметры:

- `:first, _current_key, _entry`;
- `previous_key, current_key, entry`.

Для первого entry discontinuity не нужна. Для остальных возвращает `true`, если
entry явно помечен `discontinuity: true` или изменился discontinuity key.

### `live_discontinuity_sequence_line`
Параметры:

- `:live, entries, media_sequence when is_integer(media_sequence) and media_sequence > 0`;
- `_mode, _entries, _media_sequence`.

Для live playlist добавляет `EXT-X-DISCONTINUITY-SEQUENCE`, если playlist состоит
из последовательных discontinuities и media sequence положительный. Для других
режимов возвращает пустой список.

### `continuous_live_discontinuities?`
Параметры:

- `[_entry | rest] when rest != []`;
- `_entries`.

Проверяет, что все entries после первого помечены `discontinuity: true`. Это
используется для live discontinuity sequence.

### `prepend_discontinuity_chunks`
Параметры:

- `acc, :first, _current_key, _entry`;
- `acc, previous_key, current_key, entry`.

Добавляет chunk `#EXT-X-DISCONTINUITY\n` в accumulator, если entry явно
discontinuous или изменился key. Для первого entry ничего не добавляет.

### `prepend_map_chunks`
Параметры:

- `acc, :first, nil`;
- `acc, :first, map`;
- `acc, map, map`;
- `acc, _previous_map, nil`;
- `acc, _previous_map, map`.

Добавляет `EXT-X-MAP` только когда нужен новый map: первый непустой map или map,
отличный от предыдущего. Повтор одинакового map не выводит.

### `prepend_entry_chunks`
Параметры:

- `acc, segment_uri, duration, nil, program_date_time`;
- `acc, segment_uri, duration, byterange, program_date_time`.

Добавляет HLS строки конкретного media segment. Без byterange пишет `EXTINF` и
URI; с byterange дополнительно пишет `EXT-X-BYTERANGE`. `PROGRAM-DATE-TIME`
добавляется через `append_program_date_time_chunk/2`.

### `append_program_date_time_chunk`
Параметры:

- `chunks, value when is_binary(value) and byte_size(value) > 0`;
- `chunks, _value`.

Добавляет `#EXT-X-PROGRAM-DATE-TIME:<value>` к chunks, если timestamp непустой.

### `map_spec`
Параметры:

- `%{init_uri: nil}`;
- `%{init_uri: init_uri, init_byterange: range}`;
- `%{init_uri: init_uri} when is_binary(init_uri)`;
- `_entry`.

Преобразует playlist entry в internal map spec `%{uri, byterange}` для
`EXT-X-MAP`. Если init URI отсутствует, возвращает `nil`.

### `discontinuity_key`
Параметры:

- `%{init_discontinuity_key: key}, _map`;
- `_entry, map`.

Возвращает explicit init discontinuity key из entry или fallback на сам map spec.

### `map_line`
Параметры:

- `%{uri: uri, byterange: nil}`;
- `%{uri: uri, byterange: byterange}`.

Рендерит строку `EXT-X-MAP`, включая `BYTERANGE`, если он есть.

### `byterange_line`
Параметры: `byterange`.

Рендерит строку `#EXT-X-BYTERANGE:<value>` через `byterange_value/1`.

### `byterange_value`
Параметры:

- `%{length: length, offset: offset}`;
- `%{length: length}`;
- `{length, offset}`;
- `length when is_integer(length)`.

Нормализует разные формы byte range в HLS формат `length@offset` или `length`.

### `target_duration`
Параметры: `entries, fallback_duration`.

Вычисляет `EXT-X-TARGETDURATION`: берёт максимальную entry duration или fallback,
округляет вверх, ограничивает минимумом `1` и возвращает строку.

### `extinf_duration`
Параметры: `value`.

Форматирует duration для `EXTINF` как decimal string с тремя знаками после точки.

### `entry_duration`
Параметры:

- `%{duration: duration}, _fallback_duration when is_number(duration) and duration > 0`;
- `_entry, fallback_duration when is_number(fallback_duration) and fallback_duration > 0`;
- `_entry, _fallback_duration`.

Возвращает duration entry, затем fallback segment duration, затем `1`.

### `ceil_number`
Параметры:

- `value when is_integer(value)`;
- `value when is_float(value)`.

Округляет число вверх только для float; integer возвращает без изменений.
