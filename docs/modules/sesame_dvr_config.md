# `SesameDvr.Config`

Файл: `lib/sesame_dvr/config.ex`

Главный struct конфигурации DVR. Хранит глобальные настройки runtime,
storage topology, камеры, multi-bitrate streams, ONVIF devices, edge agents и
agent cameras. В этом же файле объявлены вложенные config structs.

## Struct fields

- `dvr_root` - корень DVR storage.
- `ffmpeg_restart_delay_ms` - задержка restart ingest producer.
- `camera_stop_timeout_ms` - timeout stop камеры.
- `interface_language` - язык UI.
- `admin_ui_password_hash` - hash пароля admin UI.
- `management_token_hash` - hash management token.
- `metrics_auth_mode` - режим auth metrics endpoint.
- `metrics_bearer_token_hash` - hash bearer token metrics.
- `metrics_basic_username` - basic auth username metrics.
- `metrics_basic_password_hash` - basic auth password hash metrics.
- `preview_enabled`, `preview_mp4_cache_enabled`, `preview_duration` - preview
  настройки.
- `preview_jpeg_enabled`, `preview_jpeg_scale` - JPEG preview настройки.
- `preview_check_interval`, `preview_max_concurrency`,
  `preview_min_interval_ms` - scheduling preview generation.
- `ffprobe_max_concurrency` - concurrency FFprobe.
- `onvif_event_pull_interval_ms` - default pull interval ONVIF events.
- `segment_duration` - длительность сегмента.
- `live_window` - live HLS window.
- `ingest_producer` - default ingest producer.
- `cleanup_interval_minutes` - retention cleanup interval.
- `archive_stale_restart_enabled`, `archive_stale_restart_after_seconds` -
  restart stale archive writer.
- `auth_backend_url` - внешний auth backend.
- `whep_external_base_url` - внешний WHEP URL для NAT/proxy сценариев.
- `webrtc_udp_port_range` - UDP port range для WebRTC.
- `storage` - `%SesameDvr.Config.Storage{}` или `nil`.
- `cameras` - список `%SesameDvr.Config.Camera{}`.
- `multi_bitrate_streams` - список multi-bitrate streams.
- `onvif_devices` - список ONVIF devices.
- `agents` - список edge agents.
- `agent_cameras` - список камер, опубликованных agents.

## Публичные функции

### `supported_interface_languages()`

Параметры: нет.

Возвращает список поддерживаемых языков интерфейса.

### `preview_jpeg_scales()`

Параметры: нет.

Возвращает список допустимых масштабов JPEG preview.

### `metrics_auth_modes()`

Параметры: нет.

Возвращает список допустимых режимов auth для metrics.

### `stream_name_pattern()`

Параметры: нет.

Возвращает строковый regexp pattern для новых технических имён потоков:
ASCII буква/цифра в начале, дальше ASCII буквы/цифры, `.`, `_`, `-`.

### `stream_name_max_length()`

Параметры: нет.

Возвращает максимальную длину технического имени потока в bytes.

### `valid_stream_name?(name)`

Параметры:

- `name` - проверяемое техническое имя потока.

Для binary проверяет непустую строку, длину не больше max и соответствие
ASCII pattern. Для не-binary возвращает `false`.

### `legacy_valid_stream_name?(name)`

Параметры:

- `name` - legacy имя потока.

Проверяет legacy Unicode pattern для старых конфигов: первая буква/цифра,
дальше Unicode буквы/цифры, `.`, `_`, `-`. Для не-binary возвращает `false`.

### `valid_udp_port_range?(range)`

Параметры:

- `range` - tuple `{min, max}` или другое значение.

Возвращает `true`, если оба значения integer, `min > 0`, `max <= 65535` и
`min <= max`.

### `udp_port_range_to_string(range)`

Параметры:

- `range` - `nil` или tuple `{min, max}`.

`nil` возвращает как `nil`; tuple форматирует как `"min-max"`.

### `fetch_camera(config, name)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `name` - technical camera name.

Ищет камеру по `camera.name`. Возвращает `{:ok, camera}` или `:error`.

### `camera_names(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает список имён камер в порядке config.

### `fetch_multi_bitrate_stream(config, name)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `name` - technical stream name.

Ищет multi-bitrate stream по name. Возвращает `{:ok, stream}` или `:error`.

### `multi_bitrate_stream_names(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает список имён multi-bitrate streams.

### `fetch_agent(config, id)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `id` - id edge agent.

Ищет agent по id. Возвращает `{:ok, agent}` или `:error`.

### `agent_camera_key(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.AgentCamera{}`.

Возвращает compound key `"agent_id|agent_camera_id"`.

### `onvif_device_key(device)`

Параметры:

- `device` - `%SesameDvr.Config.OnvifDevice{}`.

Возвращает normalized key по host, port, username и path. Host lower-case и
trimmed, username/path trimmed.

### `segments_root(config_or_dvr_root)`

Параметры:

- `config_or_dvr_root` - `%SesameDvr.Config{}` или binary `dvr_root`.

Возвращает путь `<dvr_root>/segments`.

### `previews_root(config_or_dvr_root)`

Параметры:

- `config_or_dvr_root` - `%SesameDvr.Config{}` или binary `dvr_root`.

Возвращает путь `<dvr_root>/previews`.

### `static_sources_root(config_or_dvr_root)`

Параметры:

- `config_or_dvr_root` - `%SesameDvr.Config{}` или binary `dvr_root`.

Возвращает путь `<dvr_root>/static-sources`.

### `segment_camera_path(config, camera_name)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera_name` - technical camera name.

Возвращает путь к segment directory камеры внутри default segments root.

### `preview_camera_path(config, camera_name)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera_name` - technical camera name.

Возвращает путь к preview directory камеры.

### `storage(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Если `config.storage` уже `%Storage{}`, возвращает его. Иначе строит
`default_storage(config.dvr_root)`.

### `storage_volumes(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает список volumes из `storage(config)`.

### `storage_volume(config, volume_id)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `volume_id` - id volume.

Ищет volume по id и возвращает volume или `nil`.

### `default_storage?(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает `true`, если `storage(config)` равен `default_storage(config.dvr_root)`.

### `default_storage(dvr_root)`

Параметры:

- `dvr_root` - binary путь root storage.

Строит single-volume storage с volume id `"default"`, root `dvr_root`,
write policy `%WritePolicy{type: "single", scope: "camera", volume_id: "default"}`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
