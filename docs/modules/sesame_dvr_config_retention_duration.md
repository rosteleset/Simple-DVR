# `SesameDvr.Config.RetentionDuration`

Файл: `lib/sesame_dvr/config/retention_duration.ex`

Парсер и нормализатор duration values, используемых в retention, event archive,
timelapse и ONVIF events settings. Поддерживает числа в днях и строки с units
`d`, `h`, `m` без потери исходной строковой формы там, где config writer должен
сохранить пользовательское значение.

## Публичные функции

### `parse(value)`

Параметры:

- `value` - `nil`, number, duration string или другое значение.

Возвращает `{:ok, days}`. `nil`, пустая строка и неподдержанный тип дают
`{:ok, nil}`. Integer/float трактуются как дни. Строки парсятся через
`parse_string/1`, поддерживая suffix `d`/`h`/`m`; hours и minutes переводятся в
дни.

### `normalize_value(value)`

Параметры:

- `value` - raw config value.

Нормализует значение для хранения в config struct. Number возвращается как
число, строка после trim возвращается в исходной строковой форме, если она
валидно парсится как duration. Invalid string возвращает
`{:error, {:invalid_retention_days, value}}`.

### `to_days(value)`

Параметры:

- `value` - raw duration value.

Удобный helper поверх `parse/1`: возвращает число дней или `nil`, если parsing
вернул ошибку.

## Private helpers

### `parse_string(value)`

Параметры:

- `value` - trimmed non-empty duration string.

Проверяет строку регулярным выражением `@duration_pattern`, парсит число как
float и переводит unit в days через `to_days/2`.

### `to_days(value, unit)`

Параметры:

- `value` - numeric duration.
- `unit` - suffix `d`/`h`/`m` или пустая строка.

Для `h` делит значение на 24, для `m` делит на `24 * 60`, для остальных units
оставляет значение как days.

### `normalize_number(value)`

Параметры:

- `value` - integer/float duration.

Если float математически целый, возвращает integer через `trunc/1`; иначе
оставляет исходное значение.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
