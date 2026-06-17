# `native/sesame_dvr_native/src/hls_playlist.rs`

Файл: `native/sesame_dvr_native/src/hls_playlist.rs`.

Native HLS playlist builder принимает Elixir playlist entries как Rustler terms,
валидирует license gate через `license_guard`, декодирует entry maps в Rust
структуры и рендерит HLS text для live/event/VOD режимов. Модуль отвечает за
`EXT-X-TARGETDURATION`, `EXT-X-MEDIA-SEQUENCE`, `EXT-X-DISCONTINUITY-SEQUENCE`,
`EXT-X-MAP`, byte ranges, `EXT-X-PROGRAM-DATE-TIME`, `EXTINF` и `EXT-X-ENDLIST`.

Логика почти полностью дублирует Elixir fallback `SesameDvr.DVR.PlaylistBuilder`,
но работает как DirtyCpu NIF, чтобы горячий playlist path не грузил BEAM.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `nif_hls_playlist_build_entries`
Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, mode: String, segment_duration: f64, media_sequence: i64`.

Rustler NIF entrypoint. Проверяет `license_guard::require_hls_playlist_if_loaded`.
При ошибке license возвращает `{:error, reason}` как term. При успехе вызывает
`build_playlist_from_terms/4` и кодирует `{:ok, playlist}` или `{:error, reason}`.

### `build_playlist_from_terms`
Параметры: `entries: Vec<Term>, mode: &str, segment_duration: f64, media_sequence: i64`.

Декодирует каждый Elixir term через `entry_from_term/1` в `PlaylistEntry`, затем
передаёт готовый slice в `build_playlist/4`.

### `build_playlist`
Параметры: `entries: &[PlaylistEntry], mode: &str, segment_duration: f64, media_sequence: i64`.

Рендерит полный HLS playlist. Добавляет header, version, target duration, mode
specific строки live/event/VOD, entry lines и endlist для не-live/event режимов.

### `append_entry_lines`
Параметры: `playlist: &mut String, entries: &[PlaylistEntry], segment_duration: f64`.

Добавляет строки каждого playlist entry. Отслеживает предыдущий `EXT-X-MAP` и
discontinuity key, вставляет `EXT-X-DISCONTINUITY`, повторяет map после
discontinuity, пишет `PROGRAM-DATE-TIME`, `EXTINF`, optional byte range и segment
URI.

### `is_self_initializing_key`
Параметры: `key: Option<&str>`.

Проверяет, описывает ли discontinuity key self-initializing fMP4. Поддерживает
формы `entry:self_initializing_fmp4`, `entry:self_initializing_fmp4:*`,
`self_initializing_fmp4` и `self_initializing_fmp4:*`.

### `append_map_line`
Параметры: `playlist: &mut String, map: &InitMap`.

Добавляет строку `#EXT-X-MAP:URI="..."` и optional `BYTERANGE="..."`.

### `continuous_live_discontinuities`
Параметры: `entries: &[PlaylistEntry]`.

Возвращает `true`, если playlist содержит больше одного entry и все entries после
первого помечены `discontinuity`. Используется для live
`EXT-X-DISCONTINUITY-SEQUENCE`.

### `target_duration`
Параметры: `entries: &[PlaylistEntry], fallback_duration: f64`.

Вычисляет `EXT-X-TARGETDURATION`: для пустого списка использует fallback, иначе
максимальную entry duration. Значение округляется вверх и ограничивается
минимумом `1`.

### `entry_duration`
Параметры: `entry: &PlaylistEntry, fallback_duration: f64`.

Возвращает положительную finite duration из entry или нормализованный fallback
через `fallback_duration_value/1`.

### `fallback_duration_value`
Параметры: `value: f64`.

Нормализует fallback duration: положительное finite значение используется как
есть, иначе возвращается `1.0`.

### `entry_from_term`
Параметры: `term: Term`.

Декодирует Elixir map/term в `PlaylistEntry`. Поле `segment_uri` обязательно.
Остальные поля (`init_uri`, byteranges, discontinuity, duration,
program_date_time`) читаются optional helpers.

### `init_map_from_term`
Параметры: `term: Term`.

Пытается построить `InitMap` из `init_uri` и optional `init_byterange`. Если
`init_uri` отсутствует или не строка, возвращает `None`.

### `discontinuity_key_from_term`
Параметры: `term: Term, init_map: Option<&InitMap>`.

Строит discontinuity key. Приоритет имеет explicit `init_discontinuity_key` как
atom или string с prefix `entry:`. Если explicit key есть, но не декодируется,
возвращает sentinel `entry:init_discontinuity_key`. Иначе key строится из
`InitMap` через `map_key/1`.

### `map_key`
Параметры: `map: &InitMap`.

Формирует stable key для `EXT-X-MAP`: `map:<uri>:<byterange>` или
`map:<uri>:` без byte range.

### `optional_bool`
Параметры: `term: Option<Term>`.

Безопасно декодирует optional boolean. Missing/invalid значение трактуется как
`false`.

### `optional_number`
Параметры: `term: Option<Term>`.

Декодирует optional number как `f64` или `i64 -> f64`. Возвращает только
положительные finite значения.

### `optional_string_value`
Параметры: `term: Option<Term>`.

Декодирует optional string и отбрасывает пустые строки.

### `optional_byterange_value`
Параметры: `term: Option<Term>`.

Нормализует Elixir byte range term в HLS string. Поддерживает tuple
`{length, offset}`, integer `length` и map `%{length, offset?}`.

### `builds_vod_playlist_with_map_discontinuity_and_endlist`
Параметры: нет.

Тест: проверяет VOD playlist с двумя разными maps, discontinuity между ними,
target duration по максимальному duration и наличие `EXT-X-ENDLIST`.

### `emits_program_date_time_before_segment_duration`
Параметры: нет.

Тест: проверяет, что `EXT-X-PROGRAM-DATE-TIME` выводится перед `EXTINF`.

### `builds_live_playlist_with_byteranges`
Параметры: нет.

Тест: проверяет live playlist с media sequence, `EXT-X-MAP` byte range, segment
byte range и отсутствием `EXT-X-ENDLIST`.

### `builds_event_playlist_without_endlist`
Параметры: нет.

Тест: проверяет event playlist: `EXT-X-PLAYLIST-TYPE:EVENT`, media sequence и
отсутствие endlist.

### `builds_live_playlist_with_discontinuity_sequence_for_sliding_discontinuities`
Параметры: нет.

Тест: проверяет live sliding playlist, где все entries после первого являются
discontinuity: должен появиться `EXT-X-DISCONTINUITY-SEQUENCE`, maps и byte
ranges должны повториться корректно.

### `reuses_map_for_compatible_self_initializing_fmp4_segments`
Параметры: нет.

Тест: проверяет reuse предыдущего `EXT-X-MAP` для self-initializing fMP4 entries с
одинаковым discontinuity key без discontinuity line.

### `repeats_byte_range_map_when_self_initializing_signature_changes`
Параметры: нет.

Тест: проверяет, что при изменении self-initializing signature/key map
повторяется, вставляется discontinuity и segment byte ranges сохраняются.

### `target_duration_does_not_include_fallback_when_entries_have_durations`
Параметры: нет.

Тест: проверяет, что target duration считается по entry durations и не
раздувается fallback segment duration, если entries уже несут duration.
