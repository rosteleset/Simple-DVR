# `SesameDvr.DVR.MP4SegmentInfo`

Файл: `lib/sesame_dvr/dvr/mp4_segment_info.ex`.

`MP4SegmentInfo` читает metadata из MP4/fMP4 segment files без полного demux.
Модуль используется playback/export paths, которым нужны init/media byte ranges,
init signature, base decode time, fragment count и duration. Доступ к файлам идёт
через `RawFileIO.stat/1`, а сами MP4 boxes читаются raw `:file.pread/3`.

Результаты кэшируются в ETS по версии файла: путь, размер и mtime. Для duration
ключ дополнительно учитывает init file, если он нужен для timescale.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `for_file`
Параметры:

- `path when is_binary(path)`;
- `_path`.

Публичная точка чтения metadata segment file. Проверяет файл через
`RawFileIO.stat/1`, отбрасывает пустой файл и вызывает `cached_or_parse/3`.
Для нестрокового path возвращает `{:error, :invalid_path}`.

### `duration`
Параметры:

- `path, init_path \\ nil`;
- `path, init_path when is_binary(path)`;
- `_path, _init_path`.

Публичная точка расчёта duration. Проверяет media file через `RawFileIO.stat/1`,
затем вызывает `cached_or_parse_duration/4`. `init_path` используется как fallback
источник track timescale, если fragment сам не содержит `moov/trak/mdhd`.

### `clear_cache`
Параметры: нет.

Очищает ETS cache модуля, если таблица уже создана. Ошибки гонки с отсутствующей
таблицей подавляются и возвращается `:ok`.

### `cached_or_parse`
Параметры:

- `path, size, mtime`;
- `path, size, mtime, retry?`.

Читает cached metadata по ключу `{path, size, mtime}`. Поддерживает старый формат
entry `{key, result}` и новый `{key, result, inserted_at_ms}`. На miss вызывает
`parse_path/2`, успешный `{:ok, info}` кладёт в cache. При `ArgumentError`
повторяет один раз после пересоздания таблицы, затем парсит напрямую.

### `cached_or_parse_duration`
Параметры:

- `path, size, mtime, init_path`;
- `path, size, mtime, init_path, retry?`.

То же, что `cached_or_parse/4`, но для duration. Ключ строится через
`duration_cache_key/4`, чтобы смена init file тоже инвалидировала результат.

### `duration_cache_key`
Параметры:

- `path, size, mtime, init_path when is_binary(init_path)`;
- `path, size, mtime, _init_path`.

Строит ETS key для duration. Если задан init file, добавляет в ключ его
`{path, size, mtime}` или `{path, reason}` при ошибке `stat`.

### `insert_cached_result`
Параметры: `table, key, result`.

Записывает cache entry с `System.monotonic_time(:millisecond)` и после этого
вызывает `prune_cache_if_needed/1`.

### `prune_cache_if_needed`
Параметры: `table`.

Сравнивает текущий размер ETS table с `cache_max_entries/0`. Если лимит превышен,
запускает `prune_cache_to_size/3`.

### `prune_cache_to_size`
Параметры: `table, size, max_entries`.

Удаляет самые старые entries. Размер удаления равен превышению над лимитом либо
примерно четверти лимита, чтобы не чистить cache по одной записи.

### `cache_inserted_at`
Параметры:

- `{_key, _result, inserted_at_ms} when is_integer(inserted_at_ms)`;
- `_legacy_entry`.

Возвращает timestamp insertion для сортировки при prune. Legacy entries без
timestamp считаются самыми старыми.

### `cache_max_entries`
Параметры: нет.

Берёт runtime/app config `:mp4_segment_info_cache_max_entries`; если значение
некорректное, возвращает default `4096`.

### `normalize_cache_max_entries`
Параметры:

- `value when is_integer(value) and value > 0`;
- `_value`.

Проверяет cache limit. Положительное integer значение используется как есть,
остальное заменяется default.

### `parse_path`
Параметры: `path, size`.

Открывает файл через `with_raw_file/2` и вызывает `parse_file/2`.

### `parse_duration_path`
Параметры: `path, init_path`.

Повторно проверяет размер media file, открывает его и вызывает
`parse_duration_file/3`. Пустой файл возвращает `{:error, :empty_file}`.

### `cache_table`
Параметры: нет.

Возвращает named ETS table модуля или создаёт её как public set с read/write
concurrency. При гонке создания возвращает имя таблицы.

### `parse_file`
Параметры: `io, size`.

Парсит полный metadata набор для segment file. Читает top-level boxes, находит
конец `moov`, проверяет наличие media payload после `moov`, строит `init` и
`media` byte ranges, `init_signature`, `base_decode_time`, `fragment_count` и
по возможности добавляет `duration`.

### `parse_duration_file`
Параметры: `io, size, init_path`.

Парсит только duration. Проверяет fragment boxes, получает track timescales,
суммирует ticks по fragments и переводит их в секунды.

### `maybe_put_duration`
Параметры: `info, io, boxes`.

Пытается дополнить `info` полем `:duration`. Если timescale или fragment duration
не найдены, возвращает исходный `info` без ошибки.

### `validate_fragment_boxes`
Параметры: `io, boxes`.

Проверяет, что fragment содержит `moof` и непустой media `mdat`. Если payload не
найден, возвращает `{:error, :missing_media_payload}`.

### `validate_media_boxes`
Параметры: `io, boxes`.

Для combined init+media файла находит `moov`, берёт boxes после него и проверяет
наличие `moof` и непустого `mdat`. Ошибки: `:missing_moov` или
`:missing_media_payload`.

### `media_mdat?`
Параметры:

- `_io, %{type: "mdat", size: size, header_size: header_size}`;
- `_io, _box`.

Возвращает `true`, если box является `mdat` и содержит payload больше header.

### `moov_end`
Параметры: `boxes`.

Возвращает `{:ok, end_offset}` первого `moov` box или `{:error, :missing_moov}`.

### `init_signature`
Параметры:

- `io, length when is_integer(length) and length > 0`;
- `_io, _length`.

Читает init range `[0, length)` и возвращает sha256 hex signature. При ошибке
чтения или некорректной длине возвращает `nil`.

### `first_base_decode_time`
Параметры: `io, boxes`.

Находит первый `moof` и передаёт его в `find_base_decode_time/2`. Если `moof`
нет, возвращает `nil`.

### `find_base_decode_time`
Параметры: `io, box`.

Рекурсивно обходит container boxes `moof/traf`, пока не найдёт `tfdt`. Возвращает
base decode time или `nil`, если box tree не читается.

### `read_tfdt_base_decode_time`
Параметры:

- `io, %{type: "tfdt", offset: offset, header_size: header_size}`;
- `_io, _box`.

Читает payload `tfdt`. Поддерживает version `1` с 64-bit base decode time и
version `0` с 32-bit значением.

### `fragment_count`
Параметры: `boxes`.

Считает top-level `moof` boxes. Если count положительный, возвращает его, иначе
`nil`.

### `duration_timescales`
Параметры: `io, boxes, init_path`.

Пытается взять track timescales из текущего файла через `track_timescales/2`.
Если их нет, читает init file через `track_timescales_from_init/1`.

### `track_timescales_from_init`
Параметры:

- `init_path when is_binary(init_path)`;
- `_init_path`.

Открывает init file, читает boxes и извлекает track timescales. Возвращает
ошибки `:empty_init_file`, `:missing_track_timescale`, `:missing_init` или reason
от filesystem.

### `with_raw_file`
Параметры: `path, fun when is_function(fun, 1)`.

Открывает файл в `[:read, :raw, :binary]`, вызывает `fun.(file)` и гарантированно
закрывает file descriptor.

### `track_timescales`
Параметры: `io, boxes`.

Из `moov` children находит `trak`, читает `track_id` и `timescale` для каждого
track и возвращает map `%{track_id => timescale}`.

### `track_info`
Параметры: `io, trak`.

Читает children конкретного `trak`: `tkhd` даёт track id, `mdia/mdhd` даёт
timescale. Возвращает `%{track_id, timescale}` или `nil`.

### `mdia_timescale`
Параметры:

- `io, %{type: "mdia"} = mdia`;
- `_io, _box`.

Для `mdia` box ищет child `mdhd` и читает timescale. Для других boxes возвращает
`nil`.

### `read_tkhd_track_id`
Параметры:

- `io, %{type: "tkhd", offset: offset, header_size: header_size}`;
- `_io, _box`.

Читает track id из `tkhd`. Поддерживает version `1` и fallback на version `0`.
Некорректные или неположительные значения возвращают `nil`.

### `read_mdhd_timescale`
Параметры:

- `io, %{type: "mdhd", offset: offset, header_size: header_size}`;
- `_io, _box`.

Читает timescale из `mdhd` для version `1` или `0`. Возвращает только
положительное integer значение.

### `fragment_track_ticks`
Параметры: `io, boxes`.

Для всех `moof` boxes проходит `traf` children и собирает суммарные duration
ticks по track id. Если ни одного duration нет, возвращает
`{:error, :missing_fragment_duration}`.

### `put_traf_duration`
Параметры: `io, traf, acc`.

Из `traf` читает `tfhd`, затем duration по `trun` boxes. При успешном результате
прибавляет ticks к accumulator по `track_id`.

### `read_tfhd`
Параметры:

- `io, %{type: "tfhd", offset: offset, header_size: header_size, size: size}`;
- `_io, _box`.

Читает `tfhd`: flags, track id и optional `default_sample_duration`. Optional
поля пропускаются или извлекаются согласно flags.

### `traf_duration_ticks`
Параметры: `io, children, tfhd`.

Суммирует duration всех `trun` boxes внутри `traf`. Использует
`tfhd.default_sample_duration`, если `trun` не несёт explicit sample durations.

### `read_trun_duration`
Параметры:

- `io, %{type: "trun", offset: offset, header_size: header_size, size: size}, default_sample_duration`;
- `_io, _box, _default_sample_duration`.

Читает `trun`: sample count, optional data offset, first sample flags и duration.
Если есть explicit per-sample durations, суммирует их через
`trun_explicit_duration/4`; иначе использует `sample_count * default_sample_duration`.

### `trun_explicit_duration`
Параметры:

- `_rest, 0, _flags, acc`;
- `rest, sample_count, flags, acc`.

Рекурсивно суммирует explicit sample durations в `trun`, пропуская optional
sample size/flags/composition time offset поля. При truncated payload возвращает
`:error`.

### `duration_seconds`
Параметры: `track_ticks, timescales`.

Переводит ticks в секунды по track timescale. Если timescale только один, может
использовать его как fallback для tracks без точного совпадения. Возвращает
максимальную duration среди tracks.

### `sole_timescale`
Параметры:

- `timescales when map_size(timescales) == 1`;
- `_timescales`.

Возвращает единственный timescale из map или `nil`, если tracks несколько или map
пустой.

### `find_box?`
Параметры:

- `_io, %{type: type}, type`;
- `io, box, wanted_type`.

Проверяет наличие box нужного типа. Для container boxes `moof/traf/moov/trak/mdia`
рекурсивно читает children.

### `child_boxes`
Параметры: `io, box`.

Читает children внутри box по range `offset + header_size` / `size - header_size`.
При ошибке возвращает пустой список.

### `maybe_skip_flag`
Параметры: `rest, flags, flag, count`.

Если `flag` выставлен, пропускает `count` bytes через `skip_bytes/2`, иначе
возвращает payload без изменений.

### `maybe_take_u32_flag`
Параметры: `rest, flags, flag`.

Если `flag` выставлен, читает `u32` через `take_u32/1`; иначе возвращает
`{nil, rest}`.

### `flag?`
Параметры: `flags, flag`.

Проверяет bitmask: `band(flags, flag) == flag`.

### `take_u32`
Параметры:

- `<<value::32, rest::binary>>`;
- `_rest`.

Читает big-endian `u32` из начала binary payload. При нехватке данных возвращает
`:error`.

### `skip_bytes`
Параметры:

- `rest, count when byte_size(rest) >= count`;
- `_rest, _count`.

Пропускает `count` bytes в binary payload и возвращает остаток. При нехватке
данных возвращает `:error`.

### `positive_integer`
Параметры:

- `value when is_integer(value) and value > 0`;
- `_value`.

Возвращает положительный integer как есть, иначе `nil`.

### `read_boxes`
Параметры:

- `_io, _offset, size, acc when size <= 0`;
- `io, offset, remaining, acc`.

Последовательно читает MP4 boxes в заданном диапазоне. Accumulator хранится в
обратном порядке и разворачивается в конце.

### `read_box`
Параметры:

- `_io, _offset, remaining when remaining < 8`;
- `io, offset, remaining`.

Читает header одного MP4 box, вычисляет размер через `box_size/4` и валидирует,
что box помещается в оставшийся диапазон. Возвращает map с type, offset, size,
header_size и end_offset.

### `box_size`
Параметры:

- `_io, _offset, remaining, 0`;
- `_io, _offset, _remaining, size32 when size32 > 1`;
- `_io, _offset, remaining, 1 when remaining < 16`;
- `io, offset, _remaining, 1`;
- `_io, _offset, _remaining, _size32`.

Нормализует MP4 box size. Поддерживает `size32 = 0` до конца parent range,
обычный 32-bit size и extended 64-bit size.

### `pread`
Параметры: `io, offset, count`.

Обёртка над `:file.pread/3`, которая требует ровно `count` bytes. Short read,
`:eof` и filesystem error преобразуются в `{:error, reason}`.
