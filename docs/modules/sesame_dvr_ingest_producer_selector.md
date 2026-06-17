# `SesameDvr.Ingest.ProducerSelector`

Файл: `lib/sesame_dvr/ingest/producer_selector.ex`

Небольшой модуль выбора effective ingest producer name из глобальной настройки
config и per-camera override. Сейчас поддерживается только native producer
`"ffmpeg_nif"`; любые другие непустые значения считаются ошибкой конфигурации.

## Публичные функции

### `effective_name(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает итоговое имя producer-а, которое будет использоваться для камеры.
Сейчас единственный валидный результат - `"ffmpeg_nif"`. Если `camera_name/2`
вернёт что-то неподдерживаемое, pattern match вызовет ошибку.

### `global_name(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Нормализует глобальную настройку `config.ingest_producer`; при отсутствии или
невалидном типе использует `"ffmpeg_nif"` как default.

### `camera_name(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает producer name, запрошенный камерой, с fallback на global config.
Фактическая нормализация выполняется в `requested_name/2`.

## Private helpers

### `requested_name(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Если у камеры есть binary `ingest_producer`, нормализует его с fallback на
global value. Если per-camera override не binary, нормализует global value с
default `"ffmpeg_nif"`.

### `normalize(value, default)`

Параметры:

- `value` - raw producer name value.
- `default` - fallback producer name.

Для binary value trim-ит строку, приводит к lowercase и заменяет пробелы/дефисы
на `_`. Разрешает только `"ffmpeg_nif"`, иначе бросает `ArgumentError`.
Для non-binary value с binary default рекурсивно нормализует default. Если и
default не binary, возвращает `"ffmpeg_nif"`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
