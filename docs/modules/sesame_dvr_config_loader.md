# `SesameDvr.Config.Loader`

Файл: `lib/sesame_dvr/config/loader.ex`

Загружает JSON-конфигурацию DVR и превращает raw maps в typed structs из
`SesameDvr.Config.*`. Модуль одновременно выполняет нормализацию legacy-полей,
подстановку defaults и валидацию ссылок между потоками, multi-bitrate streams,
edge agents, ONVIF devices и storage volumes.

## Публичные функции

### `load(path \\ SesameDvr.config_path())`

Параметры:

- `path` - путь к JSON config file.

Читает файл через `File.read/1`, декодирует JSON через `Jason.decode/1` и
передаёт результат в `build_config/1`. Возвращает `{:ok, %Config{}}` или
`{:error, reason}`.

### `load!(path \\ SesameDvr.config_path())`

Параметры:

- `path` - путь к JSON config file.

Обёртка над `load/1`: возвращает `%Config{}` при успехе и raises exception с
путём и reason при ошибке.

### `from_map(raw)`

Параметры:

- `raw` - decoded config map.

Для map вызывает `build_config/1`. Для любого другого значения возвращает
`{:error, :invalid_config_format}`.

### `build_camera(raw)`

Параметры:

- `raw` - map одной камеры из config.

Собирает `%SesameDvr.Config.Camera{}`. Проверяет `name`, `sourceType`,
обязательность `source` для direct/image/udp multicast, retention/event archive,
timelapse, auth, ingest producer, audio, failover и push-настройки. Для invalid
format возвращает `{:error, :invalid_camera_format}`.

### `build_multi_bitrate_stream(raw)`

Параметры:

- `raw` - map virtual multi-bitrate stream.

Собирает `%SesameDvr.Config.MultiBitrateStream{}` с variants, auth и display
metadata. Проверяет name и вызывает `build_multi_bitrate_variants/1`.

### `build_agent(raw)`

Параметры:

- `raw` - map edge-agent.

Собирает `%SesameDvr.Config.Agent{}`. Если `id` не задан, генерирует его из
`name` через `agent_id/1`. Проверяет формат id и переносит credentials/status.

### `build_agent_camera(raw)`

Параметры:

- `raw` - map камеры, опубликованной edge-agent-ом.

Собирает `%SesameDvr.Config.AgentCamera{}`. Проверяет `agentId` и
`agentCameraId`/`id`, переносит redacted URLs, status fields и media/onvif
metadata.

### `build_onvif_device(raw)`

Параметры:

- `raw` - map ONVIF device.

Собирает `%SesameDvr.Config.OnvifDevice{}`. Проверяет host/port/path, события,
capabilities metadata и генерирует deterministic id через `onvif_device_id/1`,
если id не задан.

## Private config pipeline

### `build_config(raw)`

Параметры:

- `raw` - decoded root config map.

Собирает `%Config{}` из root config. Последовательно строит cameras,
multi-bitrate streams, ONVIF devices, agents, agent cameras, ingest producer,
WebRTC UDP range и storage. Также валидирует playback namespace и ссылки
variants на реальные камеры.

### `metrics_auth_mode_value(raw, key, default)`

Параметры:

- `raw` - root config map.
- `key` - имя поля auth mode.
- `default` - fallback mode.

Читает строковое значение и оставляет только режимы из
`Config.metrics_auth_modes/0`; иначе возвращает default.

### `secret_hash_value(raw, hash_key, plain_key, kind)`

Параметры:

- `raw` - root config map.
- `hash_key` - поле, где может лежать готовый hash.
- `plain_key` - legacy/plain secret поле.
- `kind` - `:token` или `:password`.

Возвращает уже сохранённый hash или строит hash из plain secret через
`maybe_hash_plain_secret/2`.

### `maybe_hash_plain_secret(secret, kind)`

Параметры:

- `secret` - plain token/password или другое значение.
- `kind` - тип секрета: `:token`, `:password` или fallback.

Для token вызывает `Web.ManagementToken.hash_token/1`, для password -
`Web.AdminPassword.hash_password/1`. Для пустого/неподдержанного значения
возвращает `nil`.

## Cameras

### `build_cameras(cameras)`

Параметры:

- `cameras` - список raw camera maps или другое значение.

Обходит список с index, вызывает `build_camera/1`, возвращает список в исходном
порядке или ошибку `{:invalid_camera, index, reason}`. Для не-list возвращает
`:invalid_cameras`.

### `invalid_camera_name?(name)`

Параметры:

- `name` - technical stream name.

Проверяет имя через `Config.legacy_valid_stream_name?/1`, чтобы старые customer
configs с Unicode stream names оставались читаемыми.

### `source_value(raw)`

Параметры:

- `raw` - camera map.

Возвращает trimmed строку из `"source"` или `nil`.

### `source_type_value(raw)`

Параметры:

- `raw` - camera map.

Нормализует `"sourceType"`. Если есть `"push"` map, default становится
`"push"`, иначе `"direct"`. Legacy значения `udp`/`multicast` приводятся к
`"udp_multicast"`.

### `validate_source_value(source_type, source)`

Параметры:

- `source_type` - normalized source type.
- `source` - source string или `nil`.

Для `"udp_multicast"` проверяет UDP multicast URI через
`udp_multicast_source?/1`. Для остальных source types возвращает `:ok`.

### `udp_multicast_source?(source)`

Параметры:

- `source` - source URI.

Для binary парсит URI и проверяет scheme `udp`, valid port и multicast host.
Для прочих значений возвращает `false`.

### `valid_udp_port?(port)`

Параметры:

- `port` - integer port или другое значение.

Возвращает `true`, если port integer в диапазоне `1..65535`.

### `multicast_address?(host)`

Параметры:

- `host` - IPv4/IPv6 address string или другое значение.

Проверяет IPv4 multicast диапазон `224.0.0.0/4` и IPv6 multicast addresses.

## Multi-bitrate streams

### `build_multi_bitrate_streams(streams)`

Параметры:

- `streams` - список raw multi-bitrate streams.

Строит stream structs через `build_multi_bitrate_stream/1`, добавляет index в
ошибку и проверяет duplicate names через `validate_multi_bitrate_streams/1`.

### `validate_multi_bitrate_streams(streams)`

Параметры:

- `streams` - список `%MultiBitrateStream{}`.

Проверяет уникальность `stream.name`.

### `build_multi_bitrate_variants(variants)`

Параметры:

- `variants` - список raw variants.

Требует непустой list, строит variants через `build_multi_bitrate_variant/2`,
потом проверяет unique variant names.

### `build_multi_bitrate_variant(raw, index)`

Параметры:

- `raw` - raw variant map.
- `index` - zero-based index в stream variants.

Собирает `%MultiBitrateVariant{}`. Проверяет `streamName`/`stream`, optional
`name`/`label`, bandwidth, average bandwidth, resolution, frame rate и codecs.

### `validate_multi_bitrate_variants(variants)`

Параметры:

- `variants` - список `%MultiBitrateVariant{}`.

Проверяет уникальность names внутри одного multi-bitrate stream.

### `validate_playback_namespace(cameras, multi_bitrate_streams)`

Параметры:

- `cameras` - список camera structs.
- `multi_bitrate_streams` - список virtual streams.

Проверяет, что camera names уникальны, multi-bitrate names уникальны, и между
двумя namespaces нет пересечений.

### `validate_multi_bitrate_stream_references(cameras, multi_bitrate_streams)`

Параметры:

- `cameras` - список camera structs.
- `multi_bitrate_streams` - список virtual streams.

Проверяет, что каждый variant ссылается на существующую camera name.

## Agents и ONVIF

### `build_agents(agents)`

Параметры:

- `agents` - список raw agent maps.

Строит agents через `build_agent/1`, добавляет index в ошибку и проверяет
duplicate ids через `validate_agents/1`.

### `validate_agents(agents)`

Параметры:

- `agents` - список `%Agent{}`.

Проверяет уникальность `agent.id`.

### `build_agent_cameras(cameras)`

Параметры:

- `cameras` - список raw agent-camera maps.

Строит agent cameras через `build_agent_camera/1`, добавляет index в ошибку и
проверяет duplicate `{agent_id, agent_camera_id}`.

### `validate_agent_cameras(cameras)`

Параметры:

- `cameras` - список `%AgentCamera{}`.

Проверяет уникальность ключей `Config.agent_camera_key/1`.

### `build_onvif_devices(devices)`

Параметры:

- `devices` - список raw ONVIF device maps.

Строит devices через `build_onvif_device/1`, добавляет index в ошибку и затем
дедуплицирует devices через `uniq_onvif_devices/1`.

### `uniq_onvif_devices(devices)`

Параметры:

- `devices` - список `%OnvifDevice{}`.

Оставляет первое устройство для каждого `Config.onvif_device_key/1`.

### `normalize_onvif_host(host)`

Параметры:

- `host` - ONVIF host string.

Trim-ит host, удаляет квадратные скобки вокруг IPv6 и приводит к lowercase.

### `invalid_onvif_host?(host)`

Параметры:

- `host` - ONVIF host string.

Запрещает path/query/fragments в host: `/`, `\`, `?`, `#`.

### `onvif_path_value(raw, key, default)`

Параметры:

- `raw` - device map.
- `key` - имя поля path.
- `default` - default path.

Возвращает path с ведущим `/`. Если поле отсутствует, возвращает default.

### `onvif_events_retention_days_value(raw)`

Параметры:

- `raw` - ONVIF device map.

Берёт `eventsRetentionDays`, либо fallback `retentionDays`, и парсит через
`RetentionDuration.parse/1`.

### `onvif_events_pull_interval_ms_value(raw)`

Параметры:

- `raw` - ONVIF device map.

Парсит optional positive integer из `eventsPullIntervalMs`.

### `onvif_device_id(device)`

Параметры:

- `device` - `%OnvifDevice{}`.

Строит deterministic id: SHA-256 от `Config.onvif_device_key/1`, первые 16 hex
символов.

## Push ingest

### `push_value(raw, source_type)`

Параметры:

- `raw` - camera map.
- `source_type` - normalized source type.

Для non-push source types запрещает наличие `"push"` map. Для `"push"`
требует `"push"` map и вызывает `build_push/1`.

### `build_push(raw)`

Параметры:

- `raw` - raw push map.

Собирает `%Camera.Push{}`. Проверяет transport `rtmp`/`srt`, publisher kind
`external`/`agent`, `streamName`, agent fields для agent publisher и token hash.

### `push_source(push)`

Параметры:

- `push` - `%Push{stream_name: stream_name}`.

Возвращает synthetic source вида `push://stream_name`.

### `push_transport_value(raw)`

Параметры:

- `raw` - push map.

Нормализует `"transport"`, default `"rtmp"`.

### `push_publisher_kind_value(raw)`

Параметры:

- `raw` - push map.

Нормализует `"publisherKind"`, default `"external"`.

## UI/global scalar values

### `interface_language_value(raw, key, default)`

Параметры:

- `raw` - config map.
- `key` - field name.
- `default` - fallback language.

Trim/downcase-ит language и оставляет только значения из
`Config.supported_interface_languages/0`.

### `preview_jpeg_scale_value(raw, key, default)`

Параметры:

- `raw` - config map.
- `key` - field name.
- `default` - fallback scale.

Trim/downcase-ит scale и оставляет только значения из
`Config.preview_jpeg_scales/0`.

### `port_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback port.

Читает integer/float/string port, trunc-ит float и string integer. При ошибке
возвращает default.

### `webrtc_udp_port_range_value(raw)`

Параметры:

- `raw` - root config map.

Читает `"webrtcUdpPortRange"`. `nil` означает no override, string парсится
через `parse_webrtc_udp_port_range/1`, остальные значения дают ошибку.

### `parse_webrtc_udp_port_range(value)`

Параметры:

- `value` - строка вида `"min-max"` или empty string.

Empty string возвращает `{:ok, nil}`. Для range парсит оба порта и проверяет
через `Config.valid_udp_port_range?/1`.

### `retention_days_value(raw)`

Параметры:

- `raw` - camera map.

Нормализует `"retentionDays"` через `RetentionDuration.normalize_value/1`.

### `event_archive_max_bytes_value(raw)`

Параметры:

- `raw` - camera map.

Парсит optional non-negative integer из `"eventArchiveMaxBytes"`.

### `event_archive_max_duration_value(raw)`

Параметры:

- `raw` - camera map.

Нормализует `"eventArchiveMaxDuration"` через `RetentionDuration.normalize_value/1`.

### `event_archive_max_age_value(raw)`

Параметры:

- `raw` - camera map.

Нормализует `"eventArchiveMaxAge"` через `RetentionDuration.normalize_value/1`.

### `timelapse_retention_days_value(raw)`

Параметры:

- `raw` - camera map.

Нормализует `"timelapseRetentionDays"` через `RetentionDuration.normalize_value/1`.

## Failover

### `failover_value(raw, camera_name, camera_enabled)`

Параметры:

- `raw` - camera map.
- `camera_name` - name текущей камеры.
- `camera_enabled` - текущий enabled flag камеры.

Собирает `%Failover{}` из nested `"failover"`, `"repair"` и `"hotBuffer"`.
Парсит mode, peer URL, repair polling/lookback/bandwidth/delete/concurrency,
thresholds, cooldowns, backup retention и hot buffer settings. После сборки
вызывает `validate_failover_standby/2`.

### `failover_mode_value(raw)`

Параметры:

- `raw` - failover map.

Нормализует `"mode"` и разрешает только `none`, `master`, `backup`.

### `failover_peer_url_value(raw, mode, camera_name)`

Параметры:

- `raw` - failover map.
- `mode` - normalized failover mode.
- `camera_name` - name текущей камеры.

Для `none` возвращает `nil`. Для master/backup требует `peerUrl`/`peerURL`,
парсит через `Failover.PeerUrl.parse/1` и запрещает self-reference.

### `validate_failover_peer_stream(peer, camera_name)`

Параметры:

- `peer` - parsed peer URL map.
- `camera_name` - текущая camera name.

Проверяет, что peer stream name не равен текущей camera name.

### `validate_failover_standby(failover, camera_enabled)`

Параметры:

- `failover` - `%Failover{}`.
- `camera_enabled` - camera enabled flag.

Запрещает enabled camera в backup mode без hot buffer. Иначе возвращает
`{:ok, failover}`.

### `repair_raw(raw)`

Параметры:

- `raw` - failover map.

Возвращает nested `"repair"` map или `%{}`.

### `hot_buffer_raw(raw)`

Параметры:

- `raw` - failover map.

Возвращает nested `"hotBuffer"` map или `%{}`.

### `repair_concurrency_key(raw)`

Параметры:

- `raw` - failover repair map.

Поддерживает legacy key `"maxConcurrentDownloads"` и новый `"maxConcurrency"`.

### `recovery_min_stable_key(raw)`

Параметры:

- `raw` - failover map.

Поддерживает legacy key `"recoveryMinStableSec"` и новый
`"stableRecoveryDurationSec"`.

## Auth, ingest и media options

### `auth_mode_value(raw)`

Параметры:

- `raw` - camera или multi-bitrate stream map.

Читает `"authMode"` и вызывает `normalize_auth_mode/1`.

### `normalize_auth_mode(value)`

Параметры:

- `value` - raw auth mode string или `nil`.

Нормализует `none`, `static`, `authBackend`/`backend`. Для неизвестного значения
возвращает `{:error, :invalid_auth_mode}`.

### `ingest_producer_value(raw, key, default)`

Параметры:

- `raw` - config map.
- `key` - field name.
- `default` - fallback producer.

Читает producer override и нормализует через `normalize_ingest_producer/2`.

### `optional_ingest_producer(raw, key)`

Параметры:

- `raw` - camera map.
- `key` - field name.

Читает optional producer override. Если field отсутствует, возвращает
`{:ok, nil}`.

### `normalize_optional_ingest_producer(value)`

Параметры:

- `value` - optional producer string.

Для `nil` возвращает `{:ok, nil}`, иначе делегирует в
`normalize_ingest_producer/2`.

### `normalize_ingest_producer(value, default)`

Параметры:

- `value` - raw producer string или `nil`.
- `default` - fallback producer.

Разрешает только `"ffmpeg_nif"` после trim/lowercase/replace. Для `nil`
возвращает default.

### `optional_audio_codec(raw)`

Параметры:

- `raw` - camera map.

Читает `"audioCodec"` и нормализует через `normalize_optional_audio_codec/1`.

### `normalize_optional_audio_codec(value)`

Параметры:

- `value` - optional audio codec string.

Разрешает `copy`/`source`/`passthrough` как `"copy"` и `aac` как `"aac"`.
Пустое значение означает `nil`.

### `optional_direct_archive_video_timeline_repair_mode(raw)`

Параметры:

- `raw` - camera map.

Читает `"directArchiveVideoTimelineRepairMode"` и нормализует через
`normalize_optional_direct_archive_video_timeline_repair_mode/1`.

### `normalize_optional_direct_archive_video_timeline_repair_mode(value)`

Параметры:

- `value` - optional timeline repair mode string.

Нормализует default/global к `nil`, `auto`, on/true/always к `"always"` и
off/false/disabled к `"off"`.

## Storage

### `storage_value(raw, dvr_root)`

Параметры:

- `raw` - root config map.
- `dvr_root` - default DVR root.

Если `"storage"` отсутствует, возвращает `Config.default_storage/1`. Если
storage map задан, вызывает `build_storage/2`.

### `build_storage(raw, dvr_root)`

Параметры:

- `raw` - storage map.
- `dvr_root` - default DVR root.

Собирает `%Storage{}` с mode, require mountpoints, volumes и write policy.

### `storage_volumes_value(raw, dvr_root)`

Параметры:

- `raw` - storage map.
- `dvr_root` - default DVR root.

Если volumes отсутствуют, берёт default volume из `Config.default_storage/1`.
Если volumes list задан, строит каждый через `build_storage_volume/1`, добавляя
index в ошибку, затем валидирует список.

### `build_storage_volume(raw)`

Параметры:

- `raw` - storage volume map.

Собирает `%Storage.Volume{}`. Требует `id`, absolute `root`, валидирует id и
читает enabled/writable/weight/minFreeBytes/maxUsagePercent/role.

### `validate_storage_volumes(volumes, raw)`

Параметры:

- `volumes` - список `%Storage.Volume{}`.
- `raw` - storage map.

Требует непустой список, проверяет duplicate volume ids и safety roots, если
unsafe roots явно не разрешены.

### `unsafe_storage_roots_allowed?(raw)`

Параметры:

- `raw` - storage map.

Возвращает true, если `"allowUnsafeRoots"` включён или env
`SESAME_DVR_ALLOW_UNSAFE_STORAGE_ROOTS` равен `1`/`true`/`yes`.

### `validate_storage_volume_safety(volumes)`

Параметры:

- `volumes` - список `%Storage.Volume{}`.

Проверяет, что roots не равны опасным путям, не совпадают с config dir и не
пересекаются между собой.

### `dangerous_storage_root?(root, config_dir)`

Параметры:

- `root` - expanded storage root.
- `config_dir` - directory текущего config file.

Считает опасными `/`, `/var`, config dir, parent config dir и child config dir.

### `overlapping_roots?(roots)`

Параметры:

- `roots` - список expanded roots.

Проверяет, пересекаются ли storage roots между собой.

### `path_contains?(parent, child)`

Параметры:

- `parent` - parent path.
- `child` - child path.

Расширяет оба пути и проверяет, начинается ли `child` с `parent <> "/"`.

### `write_policy_value(raw, volumes)`

Параметры:

- `raw` - storage map.
- `volumes` - список configured volumes.

Собирает `%Storage.WritePolicy{}` из nested `"writePolicy"`. Проверяет, что
выбранный `volumeId` существует; default volume - первый configured volume.

### `storage_mode_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback mode.

Нормализует storage mode и разрешает `single_volume`, `multi_volume`, `hybrid`.

### `storage_policy_type_value(raw, key, default)`

Параметры:

- `raw` - write policy map.
- `key` - field name.
- `default` - fallback policy type.

Нормализует policy type и разрешает `single`, `round_robin`,
`weighted_round_robin`, `least_used`.

### `storage_policy_scope_value(raw, key, default)`

Параметры:

- `raw` - write policy map.
- `key` - field name.
- `default` - fallback scope.

Нормализует policy scope и разрешает `global`, `camera`, `camera_segment`.

## Generic validation and parsing helpers

### `optional_positive_integer(value)`

Параметры:

- `value` - optional integer/float/string.

Парсит optional positive integer. Используется для ONVIF event pull interval.

### `optional_positive_int(raw, key, error_reason)`

Параметры:

- `raw` - map.
- `key` - field name.
- `error_reason` - atom ошибки.

Парсит optional positive integer из `raw[key]`.

### `optional_non_negative_int(raw, key, error_reason)`

Параметры:

- `raw` - map.
- `key` - field name.
- `error_reason` - atom ошибки.

Парсит optional non-negative integer из `raw[key]`.

### `positive_int_value(raw, key, default, error_reason)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - default integer.
- `error_reason` - atom ошибки.

Возвращает parsed positive integer или default, если поле отсутствует.

### `optional_positive_float(raw, key, error_reason)`

Параметры:

- `raw` - map.
- `key` - field name.
- `error_reason` - atom ошибки.

Парсит optional positive float из `raw[key]`.

### `optional_resolution(raw)`

Параметры:

- `raw` - variant map.

Проверяет optional `"resolution"` в формате `WIDTHxHEIGHT`.

### `normalize_token(value, default)`

Параметры:

- `value` - optional string.
- `default` - fallback token.

Для string делает trim/lowercase и заменяет whitespace/hyphen на `_`. Для `nil`
возвращает default.

### `invalid_volume_id?(id)`

Параметры:

- `id` - storage volume id.

Разрешает только `[A-Za-z0-9_.-]`.

### `invalid_agent_id?(id)`

Параметры:

- `id` - agent id.

Разрешает только `[A-Za-z0-9_.:-]`.

### `invalid_agent_camera_id?(id)`

Параметры:

- `id` - agent camera id.

Делегирует в `invalid_agent_id?/1`.

### `invalid_push_stream_name?(name)`

Параметры:

- `name` - push stream name.

Разрешает только `[A-Za-z0-9_.:-]`.

### `agent_status_value(raw)`

Параметры:

- `raw` - agent map.

Нормализует `"status"` и разрешает `offline`, `online`, `disabled`, `unknown`.
Для неизвестного значения возвращает `"offline"`.

### `agent_id(name)`

Параметры:

- `name` - agent display/internal name.

Строит deterministic id `agt-<slug>-<8hex>` из lowercase slug и SHA-256 от
исходного имени.

### `positive_integer_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback value.

Возвращает positive integer из `raw[key]` или default.

### `optional_non_negative_integer(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает non-negative integer или `nil`.

### `optional_percent(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает integer percent в диапазоне `0..100` или `nil`.

### `required_string(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает trimmed non-empty string из `optional_string/2` или `nil`.

### `optional_string(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает trimmed non-empty binary или `nil`.

### `display_name(raw)`

Параметры:

- `raw` - map.

Возвращает `"displayName"` или legacy `"title"`.

### `string_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback string.

Возвращает optional string или default.

### `string_list_value(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Для list оставляет только binary элементы, trim-ит их и удаляет пустые строки.

### `map_value(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает nested map или `nil`.

### `integer_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback integer.

Возвращает integer, trunc-нутый float или default.

### `integer_parse(value)`

Параметры:

- `value` - integer, float, string или другое значение.

Парсит integer-compatible value. Float trunc-ится, string должен полностью
парситься как integer, иначе возвращается `nil`.

### `float_parse(value)`

Параметры:

- `value` - integer, float, string или другое значение.

Парсит float-compatible value. Integer превращается в float, string должен
полностью парситься как float, иначе возвращается `nil`.

### `boolean_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback boolean.

Возвращает boolean field value или default.

### `float_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback float.

Возвращает float/integer field или default.

### `optional_float(raw, key)`

Параметры:

- `raw` - map.
- `key` - field name.

Возвращает optional float/integer field или `nil`.

### `number_value(raw, key, default)`

Параметры:

- `raw` - map.
- `key` - field name.
- `default` - fallback number.

Возвращает integer/float field или default.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
