# `SesameDvr.Ingest.Producer`

Файл: `lib/sesame_dvr/ingest/producer.ex`

Behaviour и facade для ingest producer implementations. Модуль валидирует, что
config ссылается только на поддерживаемые producer names, выбирает конкретный
producer module для камеры и предоставляет общий contract, которым пользуется
`Camera.FFmpegRunner`.

## Behaviour callbacks

### `name()`

Параметры: нет.

Возвращает строковое имя producer implementation, например `"ffmpeg_nif"`.

### `log_source()`

Параметры: нет.

Возвращает source label для логов producer-а.

### `start(config, camera, now_unix)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `now_unix` - текущее unix-время в секундах, переданное runner-ом.

Запускает ingest producer для камеры. Возвращает `{:ok, state_map}` с runtime
state producer-а или `{:error, reason}`.

### `stop(state, timeout_ms, kill_timeout_ms)`

Параметры:

- `state` - map, который producer вернул из `start/3`.
- `timeout_ms` - время graceful stop.
- `kill_timeout_ms` - дополнительный timeout до принудительного завершения.

Останавливает producer. Contract возвращает `:ok`.

### `request_stop(state)`

Параметры:

- `state` - producer state map или `nil`.

Опциональный callback для двухфазной остановки: быстро попросить producer
остановиться без ожидания полного join. Возвращает `:ok` или `{:error, reason}`.

### `alive?(state)`

Параметры:

- `state` - producer state map или `nil`.

Возвращает true, если underlying producer ещё считается живым.

### `runtime_info(state)`

Параметры:

- `state` - producer state map или `nil`.

Возвращает runtime diagnostics producer-а: native state, thread info, counters,
output mode и другие поля, зависящие от implementation.

## Публичные функции

### `validate_config(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Проверяет global и per-camera ingest producer names через
`ProducerSelector.camera_name/2` и `ProducerSelector.global_name/1`. Возвращает
`:ok` или `{:error, :invalid_ingest_producer}` при `ArgumentError`.

### `validate_config!(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Strict-версия `validate_config/1`. Возвращает `:ok` для валидного config и
бросает `ArgumentError, "invalid ingest producer"` при ошибке.

### `module(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает модуль implementation для effective producer name камеры. Сейчас
поддерживает только `"ffmpeg_nif"` и возвращает
`SesameDvr.Ingest.FFmpegNifProducer`; для любого другого имени бросает
`ArgumentError`.

### `name(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает canonical name выбранного producer-а через `module(config,
camera).name()`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
