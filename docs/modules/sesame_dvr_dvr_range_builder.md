# `SesameDvr.DVR.RangeBuilder`

Файл: `lib/sesame_dvr/dvr/range_builder.ex`.

`RangeBuilder` строит playback/status ranges из списка segment entries. Основной
путь делегирует тяжёлые операции native helper-ам
`SesameDvr.Native.SegmentIndex`; Elixir-реализация используется только как
fallback, если native helper вернул `:error` и runtime разрешает
`segment_index_elixir_fallback_allowed?`.

Модуль решает две задачи:

- восстановить duration для segment entries, у которых нет точной длительности;
- слить соседние entries/ranges в непрерывные ranges с допустимым небольшим gap.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `from_entries`
Параметры:

- `[], _segment_duration`;
- `entries, segment_duration`.

Строит ranges из segment entries. Для пустого списка возвращает `nil`. Для
непустого списка сначала вызывает native `ranges_from_entries/2`; при успехе
возвращает native ranges, при ошибке логирует fallback и переходит в
`ranges_from_entries_fallback/2`.

### `ranges_from_entries_fallback`
Параметры: `entries, segment_duration`.

Проверяет, разрешён ли Elixir fallback. Если да, вызывает
`from_entries_elixir/2`; если нет, бросает исключение protected runtime, потому
что native ranges обязательны.

### `from_entries_elixir`
Параметры: `entries, segment_duration`.

Elixir fallback builder. Сначала дополняет entries inferred durations через
`with_inferred_durations/2`, затем одним reduce собирает непрерывные ranges.
Новый range начинается, когда следующий entry уже не считается continuous с
текущим range.

### `merge`
Параметры:

- `nil, ranges, _segment_duration`;
- `ranges, nil, _segment_duration`;
- `ranges, [], _segment_duration`;
- `base_ranges, [first_recent | tail_recent], segment_duration`.

Сливает base ranges и recent ranges. Если одна сторона пустая, возвращает другую.
В непустом случае проверяет только границу `last_base` и `first_recent`: если они
continuous, объединяет их в один range; иначе просто конкатенирует списки.

### `with_inferred_durations`
Параметры: `entries, segment_duration`.

Добавляет duration к entries без точной длительности. Сначала вызывает native
`infer_entry_durations/2`; если длина результата совпадает с длиной entries,
применяет durations через `put_inferred_durations/2`. При native error или
некорректном результате логирует fallback и вызывает
`with_inferred_durations_fallback/2`.

### `with_inferred_durations_fallback`
Параметры: `entries, segment_duration`.

Проверяет разрешение на Elixir fallback для duration inference. При разрешении
вызывает `with_inferred_durations_elixir/2`; иначе бросает исключение protected
runtime.

### `put_inferred_durations`
Параметры: `entries, durations`.

Zip-ит entries с durations от native helper-а. Если у entry уже есть exact
duration, оставляет entry без изменений; иначе кладёт inferred duration в поле
`:duration`.

### `with_inferred_durations_elixir`
Параметры: `entries, segment_duration`.

Elixir fallback duration inference. Вычисляет ожидаемую длительность через
`expected_duration/2`, смотрит на следующий entry и использует delta между unix
timestamps, если delta выглядит нормальной. Для последнего entry или аномального
delta использует existing duration либо expected duration.

### `expected_duration`
Параметры: `entries, segment_duration`.

Оценивает типичную длительность сегмента. Стартует с fallback
`max(segment_duration, 1)`, собирает положительные delta между соседними entries
до `max(fallback * 6, 30)`, сортирует candidates и берёт нижний квартиль,
ограниченный снизу fallback-ом. Если candidates нет или всего один, возвращает
fallback.

### `normal_delta?`
Параметры: `delta, expected_duration`.

Проверяет, можно ли использовать delta между соседними segment timestamps как
duration: delta должна быть положительной и не превышать `expected_duration * 1.5`.

### `exact_duration?`
Параметры:

- `%{duration: duration} when is_float(duration) and duration > 0`;
- `_entry`.

Возвращает `true`, если entry уже содержит точную положительную float duration.
Такие entries не перезаписываются inferred duration.

### `continuous?`
Параметры: `current_end, next_start, next_duration, segment_duration`.

Определяет, можно ли склеить соседние entries/ranges. Допустимый gap равен
`max(max(next_duration, segment_duration) * 0.5, 2)`.

### `log_segment_index_fallback`
Параметры: `event, entries, segment_duration, reason \\ :native_error`.

Пишет bounded fallback event в `FallbackJournal` с причиной, количеством entries,
segment duration и component `segment_index`. Ключ `{__MODULE__, event}` не даёт
заспамить журнал одинаковыми fallback-событиями.
