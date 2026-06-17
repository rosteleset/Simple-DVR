# `SesameDvr.DVR.StorageLayout`

Файл: `lib/sesame_dvr/dvr/storage_layout.ex`.

`StorageLayout` описывает текущую on-disk схему archive fMP4 segments:
`YYYY/MM/DD/HH/<unix_ms>.fmp4`. Модуль нормализует relative/full paths,
проверяет hour keys, строит target paths для новых сегментов, перечисляет hour
directories и отдаёт metadata, нужную retention, playback, failover и repair
paths.

Основной parser relative path делегирует в native `Native.SegmentIndex`; Elixir
fallback используется только если runtime разрешает fallback и фиксируется в
`FallbackJournal`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### `segment_file?`
Параметры:

- `path when is_binary(path)`;
- `_path`.

Проверяет, что basename пути заканчивается на `.fmp4`. Для нестрокового значения
возвращает `false`.

### `immutable_media_file?`
Параметры: `path when is_binary(path)`.

Проверяет, относится ли файл к immutable media files. Сейчас это alias на
`segment_file?/1`.

### `self_initializing?`
Параметры:

- `%{layout: :archive_fmp4}`;
- `%{relative: relative}`;
- `relative when is_binary(relative)`;
- `_entry`.

Определяет, является ли segment self-initializing fMP4. Для map с layout сразу
возвращает `true`; для relative path парсит entry и проверяет layout.

### `segment_entry_from_path`
Параметры:

- `camera_path, full_path when is_binary(camera_path) and is_binary(full_path)`;
- `_camera_path, _full_path`.

Преобразует абсолютный path segment file в segment entry. Проверяет, что файл
лежит внутри camera root, является regular file, затем строит relative path и
вызывает `segment_entry_from_relative/1`. Успешный entry дополняется `:full_path`.

### `segment_entry_from_relative`
Параметры:

- `relative when is_binary(relative)`;
- `_relative`.

Парсит relative path segment-а. Сначала вызывает native
`NativeSegmentIndex.entry_from_relative/1`; при `:error` переходит в
`segment_entry_from_relative_fallback/1`.

### `segment_entry_from_relative_fallback`
Параметры: `relative`.

Elixir fallback parser для relative path. Если fallback запрещён, возвращает
`{:error, :native_unavailable}`. Если разрешён, пишет bounded событие в
`FallbackJournal` и вызывает `segment_entry_from_relative_elixir/1`.

### `segment_entry_from_relative_elixir`
Параметры: `relative`.

Парсит relative path через `Path.split/1`. Ожидает ровно
`[year, month, day, hour_name, filename]` и передаёт части в
`archive_fmp4_entry/6`; остальные формы игнорирует.

### `hour_key_from_relative`
Параметры:

- `relative when is_binary(relative)`;
- `_relative`.

Возвращает `hour_key` из segment relative path или `nil`, если path не парсится.

### `valid_hour_key?`
Параметры:

- `hour_key when is_binary(hour_key)`;
- `_hour_key`.

Проверяет формат hour key через `archive_fmp4_hour_key?/1`.

### `list_hour_dirs`
Параметры:

- `camera_path when is_binary(camera_path)`;
- `_camera_path`.

Возвращает отсортированный список hour directories под camera path. Каждый элемент
содержит `hour_key`, `path` и `metadata`.

### `hour_dir_for_key`
Параметры:

- `camera_path, hour_key when is_binary(camera_path) and is_binary(hour_key)`;
- `_camera_path, _hour_key`.

Строит path конкретного hour directory по `hour_key`, проверяет, что директория
существует через `RawFileIO.stat_optional/1`, и возвращает metadata. При ошибке
возвращает `:error`.

### `recent_hour_keys`
Параметры: нет.

Возвращает recent hour keys через `archive_fmp4_recent_hour_keys/0`: текущий UTC
час и предыдущий час.

### `hour_end_ms`
Параметры:

- `hour_key when is_binary(hour_key)`;
- `_hour_key`.

Возвращает `{:ok, unix_ms}` конца часа (`HH:59:59.999`) для валидного hour key
или `{:error, :bad_hour}`.

### `archive_fmp4_relative_for_unix`
Параметры:

- `unix when is_integer(unix) and unix >= 0`;
- `_unix`.

Строит relative path для unix seconds, умножая значение на `1000` и делегируя в
`archive_fmp4_relative_for_unix_ms/1`.

### `archive_fmp4_relative_for_unix_ms`
Параметры:

- `unix_ms when is_integer(unix_ms) and unix_ms >= 0`;
- `_unix_ms`.

Возвращает `{:ok, relative}` для unix milliseconds через
`archive_fmp4_target_parts_for_unix_ms/1`.

### `archive_fmp4_target_parts_for_unix_ms`
Параметры:

- `unix_ms when is_integer(unix_ms) and unix_ms >= 0`;
- `_unix_ms`.

Преобразует unix milliseconds в `%{hour_key, filename, relative}`. `hour_key`
формируется как `YYYY/MM/DD/HH`, filename как `<unix_ms>.fmp4`.

### `entry_sort_key`
Параметры:

- `%{unix: unix, relative: relative} when is_integer(unix)`;
- `%{relative: relative}`;
- `_entry`.

Возвращает stable sort key для segment entries: сначала timestamp, затем
relative path. Entries без unix получают timestamp `0`.

### `archive_fmp4_entry`
Параметры: `relative, year, month, day, hour_name, filename`.

Elixir parser одного archive fMP4 relative path. Валидирует date directories,
hour directory и filename `<unix_ms>.fmp4`, затем возвращает entry с layout,
relative, unix seconds, unix milliseconds и hour key.

### `archive_fmp4_hour_dirs`
Параметры: `camera_path`.

Перечисляет все year/month/day/hour directories под camera path через
`RawFileIO.dir?/1`, `safe_ls/1` и nested helpers. Если camera path не директория,
возвращает `[]`.

### `archive_fmp4_month_dirs`
Параметры: `year_path, year, month`.

Проверяет month directory и перечисляет day directories, передавая их в
`archive_fmp4_day_dirs/4`.

### `archive_fmp4_day_dirs`
Параметры: `month_path, year, month, day`.

Проверяет day directory и корректность даты, затем перечисляет hour directories
через `archive_fmp4_hour_dir/5`.

### `archive_fmp4_hour_dir`
Параметры: `day_path, year, month, day, hour_name`.

Проверяет hour directory и возвращает одноэлементный список с `%{hour_key, path,
metadata}`. При ошибке возвращает `[]`.

### `archive_fmp4_recent_hour_keys`
Параметры: нет.

Строит keys для текущего UTC часа и предыдущего часа. Используется как быстрый
hot-tail набор.

### `archive_fmp4_hour_key`
Параметры: `%DateTime{} = datetime`.

Форматирует DateTime в `YYYY/MM/DD/HH`.

### `archive_fmp4_hour_end_ms`
Параметры: `hour_key`.

Парсит hour key, строит `NaiveDateTime` на конец часа и переводит его в unix
milliseconds плюс `999`.

### `naive_hour_end`
Параметры: `year, month, day, hour_name`.

Парсит части hour key и создаёт `NaiveDateTime` `HH:59:59`. Некорректный ввод
даёт `{:error, :bad_hour}`.

### `archive_fmp4_hour_key?`
Параметры: `hour_key`.

Проверяет формат `YYYY/MM/DD/HH`: regex для каждой части и реальная календарная
дата через `valid_date/3`.

### `archive_fmp4_unix_ms`
Параметры: `filename`.

Парсит filename вида `<unix_ms>.fmp4`. Возвращает `{:ok, unix_ms}` для
неотрицательного integer или `:error`.

### `valid_date`
Параметры: `year, month, day`.

Парсит строковые части даты и вызывает `Date.new/3`.

### `hour_metadata_from_stat`
Параметры: `stat`.

Оставляет из stat только metadata, нужную callers: `%{mtime: stat.mtime, size:
stat.size}`.

### `inside_root?`
Параметры: `full_path, expanded_root`.

Проверяет, что `full_path` равен root или находится внутри root directory.

### `year_dir?`
Параметры: `value`.

Проверяет строку года regex-ом `YYYY`.

### `month_day_dir?`
Параметры: `value`.

Проверяет строку месяца или дня regex-ом `DD`.

### `hour_dir?`
Параметры: `value`.

Проверяет строку часа regex-ом `HH`.

### `safe_ls`
Параметры: `path`.

Безопасно вызывает `RawFileIO.ls_optional/1`. Успешный список сортируется, ошибка
превращается в `[]`.

### `pad`
Параметры: `value, size \\ 2`.

Форматирует integer как строку с ведущими нулями до нужной ширины.
