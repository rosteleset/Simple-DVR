# `SesameDvr.DVR.Timestamps`

Файл: `lib/sesame_dvr/dvr/timestamps.ex`.

`Timestamps` собирает helpers для timestamp parsing/formatting в DVR playback и
preview paths. Модуль парсит archive segment filenames `<unix_ms>.fmp4`, request
datetime из API/UI, переводит local naive time в unix seconds и строит preview
directory keys в локальной time zone.

Парсинг segment filename сначала делегируется native `Native.SegmentIndex`; Elixir
fallback включается только если это разрешено runtime-ом и фиксируется в
`FallbackJournal`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `parse_segment_filename`
Параметры: `filename`.

Публичный parser segment filename в unix seconds. Сначала вызывает
`NativeSegmentIndex.parse_segment_filename/1`. Native `{:error, :bad_filename}`
возвращается как есть; native `:error` переводится в
`parse_segment_filename_fallback/1`.

### `parse_segment_filename_unix_ms`
Параметры:

- `filename when is_binary(filename)`;
- `_filename`.

Парсит filename вида `<unix_ms>.fmp4` и возвращает `{:ok, unix_ms}`. В отличие от
`parse_segment_filename/1`, значение остаётся в milliseconds. Некорректный ввод
даёт `{:error, :bad_filename}`.

### `parse_segment_filename_fallback`
Параметры: `filename`.

Elixir fallback parser для segment filename. Если fallback разрешён, пишет bounded
событие в `FallbackJournal` и вызывает `parse_segment_filename_elixir/1`. Если
fallback запрещён, возвращает `{:error, :native_unavailable}`.

### `parse_segment_filename_elixir`
Параметры: `filename`.

Regex parser `<unix_ms>.fmp4`. Успешное значение делит на `1000` и возвращает unix
seconds.

### `parse_request_time`
Параметры: `value when is_binary(value)`.

Парсит datetime из request parameter. Сначала пробует ISO8601 с offset через
`parse_offset_datetime/1`, затем local naive ISO8601 через
`parse_local_naive_datetime/1`. Если оба варианта не подошли, возвращает
`{:error, :invalid_datetime}`.

### `local_naive_to_unix`
Параметры: `%NaiveDateTime{} = naive`.

Преобразует local naive datetime в unix seconds через
`:calendar.local_time_to_universal_time_dst/1`. При неоднозначном DST берёт первый
UTC вариант, при невозможном local time возвращает `{:error, :invalid_local_time}`.

### `preview_local_from_utc_parts`
Параметры: `year, month, day, hour, minute, second`.

Переводит UTC date/time parts в local time и формирует preview keys:
`minute_key`, `day_dir` и `hour_dir`.

### `parse_offset_datetime`
Параметры: `value`.

Private helper для `DateTime.from_iso8601/1`. Возвращает unix seconds для ISO8601
datetime с offset или `{:error, :not_offset_datetime}`.

### `parse_local_naive_datetime`
Параметры: `value`.

Private helper для `NaiveDateTime.from_iso8601/1`. Успешный local naive datetime
передаёт в `local_naive_to_unix/1`.

### `universal_to_unix`
Параметры: `datetime`.

Переводит Erlang universal datetime tuple в unix seconds, вычитая заранее
посчитанный gregorian seconds unix epoch.

### `pad`
Параметры: `value, size \\ 2`.

Форматирует integer как строку с ведущими нулями.
