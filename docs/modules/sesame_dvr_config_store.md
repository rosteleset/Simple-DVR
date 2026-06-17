# `SesameDvr.Config.Store`

Файл: `lib/sesame_dvr/config/store.ex`

GenServer-источник текущей конфигурации DVR. Модуль загружает config на старте,
публикует fast-read copies через `:persistent_term`, обслуживает чтение config,
атомарные изменения камер/ONVIF/agents/storage/global settings и persistence в
JSON через `Config.Writer`.

## Публичные функции

### `start_link(opts)`

Параметры:

- `opts` - supervisor options, сейчас не используются.

Запускает GenServer под именем `SesameDvr.Config.Store`.

### `get()`

Параметры: нет.

Возвращает public `%Config{}`. При включённых fast reads сначала читает
`:persistent_term`, иначе делает `GenServer.call(:get)`.

### `reload()`

Параметры: нет.

Перезагружает config с диска через `Loader.load!/0`, валидирует ingest producer
и обновляет indexed/public cache.

### `cameras()`

Параметры: нет.

Возвращает список `%Config.Camera{}` из cached indexed config или через
GenServer.

### `camera_names_set()`

Параметры: нет.

Возвращает `MapSet` имён камер из indexed config.

### `multi_bitrate_streams()`

Параметры: нет.

Возвращает список `%Config.MultiBitrateStream{}`.

### `onvif_devices()`

Параметры: нет.

Возвращает список `%Config.OnvifDevice{}`.

### `agents()`

Параметры: нет.

Возвращает список `%Config.Agent{}`.

### `agent_cameras()`

Параметры: нет.

Возвращает все `%Config.AgentCamera{}`.

### `agent_cameras(agent_id)`

Параметры:

- `agent_id` - id edge-agent-а.

Возвращает agent cameras, принадлежащие конкретному agent.

### `fetch_onvif_device(id)`

Параметры:

- `id` - ONVIF device id.

Возвращает `{:ok, device}` или `:error`.

### `fetch_agent(id)`

Параметры:

- `id` - agent id.

Возвращает `{:ok, agent}` или `:error`.

### `fetch_camera(name)`

Параметры:

- `name` - technical camera name.

Возвращает `{:ok, camera}` или `:error`.

### `fetch_multi_bitrate_stream(name)`

Параметры:

- `name` - virtual stream name.

Возвращает `{:ok, stream}` или `:error`.

### `add_camera(camera)`

Параметры:

- `camera` - `%Config.Camera{}`.

Добавляет камеру, если имя ещё не занято. Пишет config на диск.

### `update_camera(camera)`

Параметры:

- `camera` - `%Config.Camera{}`.

Заменяет существующую камеру с тем же `name`.

### `delete_camera(name)`

Параметры:

- `name` - technical camera name.

Удаляет камеру из config и возвращает удалённую camera struct.

### `add_onvif_device(device)`

Параметры:

- `device` - `%Config.OnvifDevice{}`.

Добавляет ONVIF device, проверяя уникальность id и dedupe key.

### `update_onvif_device(device)`

Параметры:

- `device` - `%Config.OnvifDevice{}`.

Обновляет ONVIF device по id и запрещает конфликт dedupe key с другим device.

### `update_onvif_devices(devices)`

Параметры:

- `devices` - список `%Config.OnvifDevice{}`.

Batch update существующих ONVIF devices. Требует валидные structs, уникальные ids
в batch и наличие каждого id в текущем config.

### `delete_onvif_device(id)`

Параметры:

- `id` - ONVIF device id.

Удаляет один ONVIF device.

### `delete_onvif_devices(ids)`

Параметры:

- `ids` - список ONVIF device ids.

Batch delete ONVIF devices. Невалидные/non-binary ids игнорируются.

### `add_agent(agent)`

Параметры:

- `agent` - `%Config.Agent{}`.

Добавляет edge-agent, если id ещё не занят.

### `update_agent(agent)`

Параметры:

- `agent` - `%Config.Agent{}`.

Обновляет agent по id.

### `delete_agent(id)`

Параметры:

- `id` - agent id.

Удаляет agent и все связанные `agent_cameras`.

### `update_agent_cameras(agent_id, cameras)`

Параметры:

- `agent_id` - id существующего agent.
- `cameras` - список `%Config.AgentCamera{}` для этого agent.

Полностью заменяет published camera list для agent. Проверяет существование
agent, принадлежность каждой camera этому agent и отсутствие duplicate camera
keys.

### `merge_onvif_devices(devices)`

Параметры:

- `devices` - список `%Config.OnvifDevice{}`.

Добавляет только новые ONVIF devices, пропуская уже известные id/dedupe keys.

### `set_camera_enabled(name, enabled)`

Параметры:

- `name` - camera name.
- `enabled` - boolean config enabled flag.

Меняет enabled flag одной камеры.

### `set_cameras_enabled(names, enabled)`

Параметры:

- `names` - список camera names.
- `enabled` - boolean config enabled flag.

Batch toggle камер. Возвращает обновлённые камеры и список missing names.

### `set_auth_backend_url(url)`

Параметры:

- `url` - строка URL или `nil`.

Обновляет global `auth_backend_url` после trim/empty-to-nil normalization.

### `set_storage_volume_enabled(volume_id, enabled)`

Параметры:

- `volume_id` - storage volume id.
- `enabled` - boolean flag.

Меняет `enabled` у volume.

### `disable_storage_volume(volume_id)`

Параметры:

- `volume_id` - storage volume id.

Выключает volume и одновременно ставит `writable: false`.

### `set_storage_volume_writable(volume_id, writable)`

Параметры:

- `volume_id` - storage volume id.
- `writable` - boolean flag.

Меняет `writable` у volume.

### `update_global_config(updates)`

Параметры:

- `updates` - map global config updates из API/UI.

Валидирует допустимые global keys, нормализует values, хэширует новые пароли и
tokens, собирает raw config map, прогоняет через `Loader.from_map/1` и пишет на
диск.

## GenServer callbacks and dispatch

### `write_call(message)`

Параметры:

- `message` - tuple command для write path.

Делает `GenServer.call/3` с увеличенным timeout `60_000 ms` для операций,
которые пишут config на диск.

### `init(state)`

Параметры:

- `state` - initial supervisor state, не используется.

Загружает config с диска, валидирует ingest producer и публикует indexed cache.

### `handle_call(message, from, state)`

Параметры:

- `message` - read/write command.
- `from` - GenServer caller.
- `state` - текущий `%Config{}` с возможными runtime indexes.

Обрабатывает все public read/write calls. Read calls вызывают `ensure_index/1`
и возвращают данные. Write calls модифицируют public config, затем вызывают
`persist_and_reply/3`.

## Global config normalization

### `normalize_global_updates(updates, config)`

Параметры:

- `updates` - raw update map.
- `config` - текущий `%Config{}`.

Проверяет, что все keys входят в разрешённый набор global config fields, затем
нормализует каждое значение через `normalize_global_update/3`.

### `normalize_global_update(key, value, config)`

Параметры:

- `key` - global config field.
- `value` - raw value.
- `config` - текущий `%Config{}`.

Маршрутизирует значение в string/optional string/range/password/integer/number/
boolean/enum/structured validation. Для `adminUiPassword` отдельно запрещает
default password.

### `normalize_required_string(value)`

Параметры:

- `value` - raw value.

Требует non-empty trimmed binary.

### `normalize_password(value)`

Параметры:

- `value` - raw password/token string.

Требует non-empty trimmed binary.

### `normalize_integer(key, value)`

Параметры:

- `key` - config field.
- `value` - raw integer.

Принимает только integer, проходящий `valid_integer?/2`.

### `normalize_number(key, value)`

Параметры:

- `key` - config field.
- `value` - raw integer/float.

Принимает integer/float, проходящий `valid_number?/2`.

### `normalize_boolean(value)`

Параметры:

- `value` - raw boolean.

Принимает только boolean.

### `normalize_enum(value, allowed)`

Параметры:

- `value` - raw string.
- `allowed` - список допустимых строк.

Trim-ит string и проверяет membership в `allowed`.

### `normalize_structured_config(key, value, config)`

Параметры:

- `key` - structured global key.
- `value` - raw map/list value.
- `config` - текущий `%Config{}`.

Для `"storage"` принимает map. Для `"multiBitrateStreams"` принимает list и
дополнительно валидирует текущие/новые names.

## Multi-bitrate update validation

### `validate_current_multi_bitrate_names(raw_streams, config)`

Параметры:

- `raw_streams` - raw list для `"multiBitrateStreams"`.
- `config` - текущий `%Config{}`.

Позволяет сохранять legacy Unicode names, если они уже существовали, но требует
современный `Config.valid_stream_name?/1` для новых stream/variant names.

### `validate_current_multi_bitrate_stream_name(raw_stream, stream_index, existing_stream_names, existing_variant_names_by_stream)`

Параметры:

- `raw_stream` - raw stream map.
- `stream_index` - index stream в update list.
- `existing_stream_names` - `MapSet` текущих stream names.
- `existing_variant_names_by_stream` - map stream name -> existing variant names.

Проверяет имя multi-bitrate stream и запускает validation variant names.

### `validate_current_multi_bitrate_variant_names(raw_stream, stream_index, existing_variant_names)`

Параметры:

- `raw_stream` - raw stream map.
- `stream_index` - index stream.
- `existing_variant_names` - names variants, уже существовавшие у этого stream.

Обходит raw variants и валидирует каждое имя.

### `validate_current_multi_bitrate_variant_name(raw_variant, stream_index, variant_index, existing_variant_names)`

Параметры:

- `raw_variant` - raw variant map.
- `stream_index` - index stream.
- `variant_index` - index variant.
- `existing_variant_names` - legacy names, которые можно оставить.

Определяет effective variant name из `name`/`label`/`streamName` и проверяет,
что новое имя соответствует `Config.valid_stream_name?/1`.

### `trimmed_optional_string(value)`

Параметры:

- `value` - raw string или другое значение.

Возвращает trimmed non-empty string или `nil`.

## Scalar validation helpers

### `valid_integer?(key, value)`

Параметры:

- `key` - config field.
- `value` - integer.

Задаёт field-specific integer constraints: например `liveWindow > 0`,
`previewMaxConcurrency >= 0`, `cleanupIntervalMinutes > 0`.

### `valid_number?(key, value)`

Параметры:

- `key` - config field.
- `value` - integer/float.

Для `segmentDuration` требует `> 0`, для остальных number fields - `>= 0`.

### `duplicate_values?(values)`

Параметры:

- `values` - enumerable значений.

Возвращает true, если встречается duplicate.

### `normalize_optional_string(value)`

Параметры:

- `value` - raw string или другое значение.

Trim-ит binary, пустую строку превращает в `nil`, non-binary тоже `nil`.

### `normalize_optional_range_string(value)`

Параметры:

- `value` - raw string или `nil`.

Для `nil` возвращает `{:ok, nil}`, для binary возвращает normalized optional
string, для остальных значений - error.

## Secret hashing helpers

### `maybe_put_admin_password_hash(raw, password)`

Параметры:

- `raw` - raw config map.
- `password` - plain password или `nil`.

Если password задан, кладёт `"adminUiPasswordHash"` через
`AdminPassword.hash_password/1`.

### `maybe_put_management_token_hash(raw, token)`

Параметры:

- `raw` - raw config map.
- `token` - plain management token или `nil`.

Если token задан, кладёт `"managementTokenHash"` через
`ManagementToken.hash_token/1`.

### `maybe_put_metrics_bearer_token_hash(raw, token)`

Параметры:

- `raw` - raw config map.
- `token` - plain metrics bearer token или `nil`.

Если token задан, кладёт `"metricsBearerTokenHash"`.

### `maybe_put_metrics_basic_password_hash(raw, password)`

Параметры:

- `raw` - raw config map.
- `password` - plain metrics basic password или `nil`.

Если password задан, кладёт `"metricsBasicPasswordHash"`.

## Persistence, storage and indexes

### `update_storage_volume(state, volume_id, update_fun)`

Параметры:

- `state` - текущий config state.
- `volume_id` - storage volume id.
- `update_fun` - function `%Volume{} -> %Volume{}`.

Находит volume, применяет update function, обновляет storage в config и пишет
результат через `persist_and_reply/3`.

### `maybe_drop_default_storage_for_validation(raw, config)`

Параметры:

- `raw` - raw config map из `Writer.to_map/1`.
- `config` - текущий `%Config{}`.

Удаляет `"storage"` перед validation, если текущий config использует default
storage. Это сохраняет поведение Loader defaults.

### `persist_and_reply(next_config, reply, previous_state)`

Параметры:

- `next_config` - новый `%Config{}`.
- `reply` - success reply для caller.
- `previous_state` - state до изменения.

Удаляет runtime indexes через `public_config/1`, валидирует ingest producer,
пишет JSON через `Writer.write/1`, затем rebuild-ит indexes и публикует cache.
При ошибке возвращает предыдущий state.

### `ensure_index(config)`

Параметры:

- `config` - `%Config{}` возможно без runtime indexes.

Проверяет, соответствуют ли cached indexes текущим спискам cameras,
multi-bitrate streams, ONVIF devices, agents и agent cameras. Если нет -
вызывает `indexed_config/1`.

### `indexed_config(config)`

Параметры:

- `config` - public `%Config{}`.

Добавляет runtime-only indexes: `camera_by_name`, `camera_names_set`,
`multi_bitrate_stream_by_name`, `onvif_by_id`, `onvif_dedupe_keys`,
`agent_by_id`, `agent_camera_by_key` и source snapshots для проверки freshness.

### `public_config(config)`

Параметры:

- `config` - `%Config{}` с возможными runtime indexes.

Удаляет runtime-only index fields перед отдачей наружу или записью на диск.

### `fast_reads?()`

Параметры: нет.

Возвращает compile-time flag `:config_store_fast_reads`.

### `cached_public_config()`

Параметры: нет.

Если fast reads включены, читает public config из `:persistent_term`; иначе
возвращает `nil`.

### `cached_indexed_config()`

Параметры: нет.

Если fast reads включены, читает indexed config из `:persistent_term`; иначе
возвращает `nil`.

### `fetch_from_index(config, index_key, value)`

Параметры:

- `config` - indexed `%Config{}`.
- `index_key` - atom поля index map.
- `value` - lookup key.

Достаёт entry из runtime index и возвращает `{:ok, entry}` или `:error`.

### `publish_cache(state)`

Параметры:

- `state` - indexed `%Config{}`.

Если fast reads включены, публикует indexed и public config в `:persistent_term`.
Возвращает state без изменений.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
