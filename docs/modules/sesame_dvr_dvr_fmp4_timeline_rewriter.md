# `SesameDvr.DVR.FMP4TimelineRewriter`

Файл: `lib/sesame_dvr/dvr/fmp4_timeline_rewriter.ex`.

`FMP4TimelineRewriter` переписывает timeline в fMP4 fragment binary уже в памяти.
Он не открывает файлы: входной `data` - binary с MP4/fMP4 payload. Основные
операции: смещение `mfhd.sequence_number`, смещение или нормализация `tfdt`
base decode time, нормализация подозрительно длинного первого sample duration в
`trun`, а также извлечение track timescales из `moov/trak/mdia/mdhd`.

Модуль используется playback proxy/export paths, где один и тот же fragment может
нужно отдать с другой HLS timeline.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `rewrite_media_timeline`
Параметры: `data, opts when is_binary(data) and is_list(opts)`.

Публичная точка переписывания fMP4 timeline. Из `opts` берёт
`:sequence_number`, `:base_decode_time`, `:base_time_us`, `:track_timescales` и
`:normalize_decode_timeline`, строит state и запускает `rewrite_boxes/4`.
Возвращает `{:ok, rewritten_data}` или `{:error, :invalid_fragment}` при
невалидном binary pattern match.

### `first_track_timescale`
Параметры:

- `data when is_binary(data)`;
- `_data`.

Находит первый `moov`, затем первый `trak` внутри него и возвращает его timescale.
Для не-binary или отсутствующего `moov` возвращает `nil`.

### `track_timescales`
Параметры:

- `data when is_binary(data)`;
- `_data`.

Возвращает map `%{track_id => timescale}` из `moov/trak` boxes. Если `moov` не
найден или вход не binary, возвращает `%{}`.

### `rewrite_boxes`
Параметры: `data, offset, end_offset, state`.

Рекурсивно проходит MP4 box tree. Для `mfhd`, `tfdt` и `trun` вызывает
соответствующие rewrite helpers. Для container boxes дополнительно спускается в
children, временно выставляя `current_track_id/current_tfhd` для `traf`.

### `maybe_rewrite_mfhd`
Параметры:

- `data, box, %{sequence_number: sequence_number} = state`;
- `data, _box, state`.

Если задан валидный target sequence number, переписывает `mfhd` так, чтобы
относительные sequence offsets внутри fragment sequence сохранялись. Первое
исходное значение запоминается в `state.first_sequence_number`.

### `maybe_rewrite_tfdt`
Параметры:

- `data, box, %{normalize_decode_timeline: true} = state`;
- `data, box, state`.

Переписывает `tfdt`. В режиме `normalize_decode_timeline` использует per-track
decode cursor из `decode_time_by_track`; если это невозможно, падает обратно на
`shift_tfdt/3`. В обычном режиме сразу вызывает `shift_tfdt/3`.

### `shift_tfdt`
Параметры: `data, box, state`.

Сдвигает `tfdt` относительно `base_decode_time` или `base_time_us`. Для каждого
track запоминает первый исходный base decode time и сохраняет относительную
разницу последующих fragments.

### `maybe_rewrite_trun`
Параметры:

- `data, box, %{normalize_decode_timeline: true} = state`;
- `data, _box, state`.

В режиме normalizing читает `trun`, исправляет подозрительный первый duration и
продвигает decode cursor на суммарную duration. В обычном режиме ничего не
меняет.

### `read_tfdt`
Параметры: `data, box`.

Читает `tfdt` full box. Возвращает `{:ok, base_decode_time, version,
base_offset}` для version `0` и `1`, либо `:error` при коротком/неподдержанном
payload.

### `put_tfdt`
Параметры:

- `data, 1, base_offset, value`;
- `data, 0, base_offset, value when value <= 0xFFFFFFFF`;
- `_data, _version, _base_offset, _value`.

Записывает base decode time обратно в `tfdt`: 64-bit для version `1`, 32-bit для
version `0`. При невозможности записать возвращает `:error`.

### `maybe_put_current_track_id`
Параметры:

- `data, %{type: "traf"} = box, state`;
- `_data, _box, state`.

При входе в `traf` читает его `tfhd` и кладёт в state `current_track_id` и
`current_tfhd`. Для других boxes state не меняет.

### `traf_tfhd`
Параметры: `data, box`.

Находит `tfhd` внутри `traf` и декодирует его через `read_tfhd/2`. Если `tfhd`
нет, возвращает `nil`.

### `read_tfhd`
Параметры: `data, %{payload_offset: payload_offset, end_offset: end_offset}`.

Читает `tfhd`: flags, track id, optional `default_sample_duration` и offset этого
поля. Остальные optional поля пропускаются по flags.

### `read_trun`
Параметры: `data, %{payload_offset: payload_offset, end_offset: end_offset}, tfhd`.

Читает `trun`: version, flags, sample count, optional leading fields и samples.
Возвращает map с flags, samples, sample_count и `tfhd`, либо `:error`.

### `read_trun_samples`
Параметры:

- `_data, offset, _end_offset, 0, _flags, _version, _default, acc`;
- `data, offset, end_offset, count, flags, version, default_duration, acc`.

Рекурсивно читает sample entries в `trun`. Для каждого sample определяет duration
и пропускает optional size/flags/composition-time-offset поля.

### `read_trun_sample_duration`
Параметры: `data, offset, end_offset, flags, default_duration`.

Возвращает duration одного sample. Если `trun` содержит explicit duration, читает
`u32` и возвращает offset этого поля; иначе использует `default_duration` без
продвижения offset.

### `normalize_trun_leading_duration`
Параметры:

- `data, %{samples: [first | rest]} = trun, state`;
- `data, trun, _state`.

Исправляет первый sample duration, если он подозрительно больше nominal duration
остальных samples. При исправлении патчит `trun` и, если нужно, `tfhd`
`default_sample_duration`.

### `nominal_sample_duration`
Параметры: `durations`.

Берёт список durations, оставляет положительные integers и выбирает наиболее
частую duration. При равной частоте предпочитает меньшую duration.

### `suspicious_leading_duration?`
Параметры: `duration, nominal_duration`.

Считает первый duration подозрительным, если он минимум в 10 раз больше nominal
или больше nominal как минимум на 1 tick.

### `maybe_put_tfhd_default_duration`
Параметры:

- `data, %{default_duration: old, default_duration_offset: offset}, old, new`;
- `data, _tfhd, _old, _new`.

Если `tfhd.default_sample_duration` равен старому первому duration, патчит это
поле на новый nominal duration.

### `trun_duration`
Параметры: `%{samples: samples}`.

Суммирует durations всех samples. Если встретит sample без integer duration,
возвращает `nil`.

### `decode_time_for_track`
Параметры: `state, track_key`.

Возвращает текущий decode cursor для track из `state.decode_time_by_track` или
fallback `track_base_decode_time/1`.

### `put_decode_time`
Параметры: `state, track_key, decode_time`.

Записывает per-track decode cursor в state.

### `advance_decode_time`
Параметры: `state, track_key, duration`.

Продвигает per-track decode cursor на duration, если текущий decode time валиден.

### `track_base_decode_time`
Параметры:

- `%{base_time_us: base_time_us, current_track_id: track_id, track_timescales: track_timescales}`;
- `%{base_decode_time: base_decode_time}`;
- `_state`.

Вычисляет base decode time. Приоритетно переводит `base_time_us` в ticks по
timescale текущего track; fallback - уже готовый `base_decode_time`.

### `skip_optional_tfhd_field`
Параметры: `offset, flags, flag, length`.

Если optional `tfhd` flag выставлен, двигает offset на `length`, иначе оставляет
offset как есть.

### `read_optional_tfhd_u32`
Параметры: `offset, data, flags, flag`.

Если optional `tfhd` flag выставлен, читает `u32` и возвращает `{next_offset,
value, value_offset}`; иначе `{offset, nil, nil}`.

### `skip_optional_trun_field`
Параметры: `offset, flags, flag, length`.

Двигает offset на optional leading `trun` field, если flag выставлен.

### `skip_optional_sample_field`
Параметры: `offset, end_offset, flags, flag`.

Пропускает optional per-sample `u32` field в `trun`, проверяя границу
`end_offset`.

### `skip_optional_composition_time_offset`
Параметры: `offset, end_offset, flags, _version`.

Пропускает optional sample composition time offset field. Version сейчас не
используется, потому что для сдвига нужно только пройти поле фиксированной длины.

### `full_box_flags`
Параметры: `data, payload_offset`.

Читает flags из MP4 full box header: пропускает version byte и берёт следующие
24 bits.

### `flag?`
Параметры: `flags, flag`.

Проверяет наличие bit flag через bitwise `&&&`.

### `map_value`
Параметры:

- `nil, _key`;
- `map, key when is_map(map)`;
- `_value, _key`.

Безопасно читает значение из map, возвращая `nil` для `nil` или не-map значения.

### `find_track_timescale`
Параметры: `data, moov`.

Находит первый `trak` в `moov` и возвращает его timescale через `trak_timescale/2`.

### `trak_timescale`
Параметры: `data, trak`.

Внутри `trak` находит `mdia/mdhd` и читает timescale. Если структура неполная,
возвращает `nil`.

### `trak_track_id`
Параметры: `data, trak`.

Внутри `trak` находит `tkhd` и читает track id. Если `tkhd` отсутствует или
невалиден, возвращает `nil`.

### `read_tkhd_track_id`
Параметры: `data, payload_offset, end_offset`.

Читает track id из `tkhd` для version `1` или `0`. Возвращает только
положительное integer значение.

### `read_mdhd_timescale`
Параметры: `data, payload_offset, end_offset`.

Читает timescale из `mdhd` для version `1` или `0`. Возвращает только
положительное integer значение.

### `find_box`
Параметры: `data, offset, end_offset, wanted_type`.

Рекурсивно ищет первый box с нужным type в диапазоне. В container boxes
`moof/traf/moov/trak/mdia` сначала ищет внутри, затем продолжает siblings.

### `collect_track_timescales`
Параметры: `data, offset, end_offset, acc`.

Проходит children `moov`, собирая `%{track_id => timescale}` для всех `trak` с
валидным id и timescale.

### `read_box`
Параметры: `data, offset, end_offset`.

Читает MP4 box header из binary, вычисляет size/header size и возвращает map с
type, offsets и payload range. При ошибке возвращает `:error`.

### `box_size`
Параметры:

- `_data, _offset, remaining, 0`;
- `_data, _offset, _remaining, size32 when size32 > 1`;
- `data, offset, remaining, 1 when remaining >= 16`;
- `_data, _offset, _remaining, _size32`.

Нормализует размер MP4 box: `0` означает до конца parent range, обычное значение
использует 32-bit size, `1` читает extended 64-bit size.

### `read_u32`
Параметры: `data, offset`.

Читает big-endian `u32` из binary.

### `read_u64`
Параметры: `data, offset`.

Читает big-endian `u64` из binary.

### `put_u32`
Параметры: `data, offset, value`.

Возвращает новый binary, где 4 bytes по offset заменены на big-endian `u32`.

### `put_u64`
Параметры: `data, offset, value`.

Возвращает новый binary, где 8 bytes по offset заменены на big-endian `u64`.

### `u32`
Параметры: `<<value::32>>`.

Декодирует 4-byte binary как big-endian integer.

### `byte_at`
Параметры: `data, offset`.

Возвращает byte по offset через `:binary.at/2`.

### `positive_integer`
Параметры:

- `value when is_integer(value) and value > 0`;
- `_value`.

Возвращает положительное integer значение или `nil`.
