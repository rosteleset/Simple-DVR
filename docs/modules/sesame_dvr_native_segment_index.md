# `SesameDvr.Native.SegmentIndex`

Файл: `lib/sesame_dvr/native/segment_index.ex`.

Модуль является узкой Elixir-обёрткой над segment-index функциями из
`SesameDvr.Native.FFmpegIngest`. Он проверяет, включён ли native segment index,
нормализует аргументы, приводит native ошибки к компактному контракту
`:error`/`:ignore`/`{:ok, value}` и скрывает детали вызова NIF от `DVR.*`
модулей.

## Доступность

### `enabled?`

Параметры: нет.

Возвращает `true`, если включён runtime flag `SesameDvr.segment_index_native?/0`
и native FFmpeg NIF доступен через `FFmpegIngest.available?/0`. Любая ошибка
или exit трактуется как `false`.

## Stateless helpers

### `scan_hour_entries`

Параметры: `camera_path`, `hour_key`, `hour_path`.

Сканирует hour directory через
`FFmpegIngest.segment_index_scan_hour/3`. При успешном native ответе возвращает
`{:ok, entries}`, при отключённом native path, `:ignore` или ошибке возвращает
`:error`.

### `entry_from_path`

Параметры: `camera_path`, `full_path`.

Строит core segment-index entry из полного пути segment file. `:ignore` из
native слоя сохраняется как `:ignore`, остальные ошибки нормализуются в
`:error`.

### `entry_from_relative`

Параметры: `relative`.

Строит core entry из relative segment path. Нужен для fast paths, где уже есть
relative path и не требуется повторно вычислять его от camera root.

### `parse_segment_filename`

Параметры: `filename`.

Парсит имя segment-файла через native parser. Ошибка `:bad_filename`
сохраняется явно как `{:error, :bad_filename}`, прочие ошибки превращаются в
`:error`.

### `ranges_from_entries`

Параметры: `entries`, `segment_duration`.

Строит ranges из списка entries. Пустой список возвращает `{:ok, nil}`.
Непустой список отдаётся в native core ranges builder.

### `infer_entry_durations`

Параметры: `entries`, `segment_duration`.

Вычисляет durations для entries. Пустой список возвращает `{:ok, []}`.
Для непустого списка дополнительно проверяет, что число durations совпало с
числом entries.

### `infer_entry_durations_nif`

Параметры: `entries`, `segment_duration`.

Выбирает native функцию inference durations: core variant, если разрешён
Elixir fallback, иначе полный native `segment_index_infer_entry_durations/2`.

## Resource lifecycle

### `new`

Параметры: `camera_name`, `dvr_root`, `segment_duration`.

Создаёт пустой native segment-index resource для камеры. Все аргументы должны
быть валидными строками/числом, иначе возвращается `:error`.

### `from_entries`

Параметры: `camera_name`, `dvr_root`, `segment_duration`, `entries`.

Создаёт native resource и сразу заполняет его entries.

### `apply_relative_paths`

Параметры: `resource`, `relative_paths`.

Применяет список relative paths к существующему native resource и возвращает
`{:ok, applied}`.

### `apply_entries`

Параметры: `resource`, `entries`.

Применяет готовые segment entries к native resource.

### `replace_hour`

Параметры: `resource`, `hour_key`, `relative_paths`.

Заменяет один hour bucket в resource списком relative paths.

### `replace_hour_entries`

Параметры: `resource`, `hour_key`, `entries`.

Заменяет один hour bucket готовыми entries.

## Queries и playlists

### `live_entries`

Параметры: `resource`, `window`.

Возвращает snapshot live entries для последних `window` сегментов. Native map
возвращается как есть, ошибки превращаются в `:error`.

### `live_playlist`

Параметры: `resource`, `camera_name`, `init_ranges`, `window`,
`segment_duration`.

Строит live HLS playlist из native resource. Возвращает `{:ok, playlist}`,
`:unsupported` или `:error`.

### `entries_in_range`

Параметры: `resource`, `from_unix`, `to_unix`.

Возвращает entries в unix time диапазоне `[from_unix, to_unix]`.

### `archive_playlist`

Параметры: `resource`, `camera_name`, `init_ranges`, `from_unix`, `to_unix`,
`segment_duration`.

Строит archive HLS playlist из resource для заданного временного диапазона.

### `ranges`

Параметры: `resource`.

Возвращает ranges native segment-index resource-а.

### `latest`

Параметры: `resource`.

Возвращает latest entry из native resource.

### `snapshot`

Параметры: `resource`.

Возвращает diagnostic snapshot native resource-а как map или `:error`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
