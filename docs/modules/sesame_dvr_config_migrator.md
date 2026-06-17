# `SesameDvr.Config.Migrator`

Файл: `lib/sesame_dvr/config/migrator.ex`

Offline/runtime helper для миграции JSON config к текущей canonical schema.
Модуль загружает config через `Config.Loader`, сериализует его обратно через
`Config.Writer` и при необходимости переписывает target file в canonical form.

## Публичные функции

### `migrate(path \\ SesameDvr.config_path(), opts \\ [])`

Параметры:

- `path` - source config path.
- `opts` - keyword options:
  - `:out_path` - target path; если не задан, перезаписывается source path.
  - `:dry_run` - если true, canonical JSON строится, но файл не пишется.

Загружает source config через `Loader.load/1`, строит canonical map через
`Writer.to_map/1`, вычисляет canonical JSON, сравнивает target file с canonical
map через `target_changed?/2` и пишет target через `Writer.write/2`, если файл
изменился и это не dry run.

Возвращает `{:ok, result}` с `source_path`, `target_path`, `changed`, `dry_run`,
`config` и `canonical_json`, либо ошибку загрузки/записи.

### `canonical_json(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает pretty JSON с trailing newline для canonical representation текущего
config struct.

## Private helpers

### `target_changed?(path, canonical_map)`

Параметры:

- `path` - target file path.
- `canonical_map` - map, полученный из `Writer.to_map/1`.

Читает target JSON и сравнивает decoded map с `canonical_map`. Возвращает
`true`, если файл отсутствует, не читается, не декодируется или отличается.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
