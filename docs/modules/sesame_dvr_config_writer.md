# `SesameDvr.Config.Writer`

Файл: `lib/sesame_dvr/config/writer.ex`

Сериализует typed config structs обратно в persistable JSON/maps. Это обратная
сторона `SesameDvr.Config.Loader`: module переводит `%Config{}` и вложенные
`Config.*` structs в camelCase keys, отбрасывает `nil`-поля и атомарно пишет
config file через temporary file + rename.

## Публичные функции

### `write(config, path \\ SesameDvr.config_path())`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `path` - путь к JSON config file.

Сериализует `config` через `to_map/1`, pretty-encode-ит JSON, создаёт directory,
пишет во временный файл рядом с target и затем делает `File.rename/2`. При
ошибке удаляет temporary file и возвращает `{:error, reason}`.

### `to_map(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Строит полный persistable map конфигурации: global settings, credentials hashes,
storage, cameras, multi-bitrate streams, ONVIF devices, agents и agent cameras.

### `global_to_map(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Возвращает map только для global/admin view: удаляет камеры, agents и секретные
hash values, добавляет флаги `*Configured`, источник management token и список
поддерживаемых языков.

### `camera_to_map(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Сериализует camera struct в config map: source/live/archive flags, retention,
event archive, timelapse, audio, ingest producer, failover и auth поля.

### `multi_bitrate_stream_to_map(stream)`

Параметры:

- `stream` - `%SesameDvr.Config.MultiBitrateStream{}`.

Сериализует virtual multi-bitrate stream и его variants.

### `agent_to_map(agent)`

Параметры:

- `agent` - `%SesameDvr.Config.Agent{}`.

Сериализует edge-agent metadata, credentials hashes, timestamps, version,
capabilities и status.

### `agent_camera_to_map(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.AgentCamera{}`.

Сериализует camera entry, опубликованную edge-agent-ом: agent ids, source kind,
redacted URLs, RTMP rewrite FPS и status fields.

### `onvif_device_to_map(device)`

Параметры:

- `device` - `%SesameDvr.Config.OnvifDevice{}`.

Сериализует ONVIF device: endpoint, credentials, capabilities metadata,
event settings и source stream bindings.

## Failover serialization

### `put_failover(map, failover)`

Параметры:

- `map` - camera map.
- `failover` - `%Failover{}` или другое значение.

Добавляет `"failover"` только если failover struct есть и не является пустым
`mode: "none"`. Для invalid/non-failover значения возвращает map без изменений.

### `empty_failover?(failover)`

Параметры:

- `failover` - `%Failover{}`.

Проверяет равенство struct default `%Failover{}`.

### `failover_to_map(failover)`

Параметры:

- `failover` - `%Failover{}`.

Сериализует общие failover settings: mode, peer URL, repair, polling,
thresholds, cooldowns, backup retention и hot buffer.

### `repair_to_map(failover)`

Параметры:

- `failover` - `%Failover{}`.

Для `mode: "master"` возвращает map repair settings. Для других режимов
возвращает `nil`.

### `hot_buffer_to_map(failover)`

Параметры:

- `failover` - `%Failover{}`.

Для `mode: "backup"` возвращает map hot-buffer settings. Для других режимов
возвращает `nil`.

## Nested entities

### `multi_bitrate_variant_to_map(variant)`

Параметры:

- `variant` - `%MultiBitrateVariant{}`.

Сериализует variant: name, streamName, bandwidth, averageBandwidth, resolution,
frameRate и codecs.

### `push_to_map(push)`

Параметры:

- `push` - `nil` или `%Camera.Push{}`.

Для `nil` возвращает `nil`. Для push struct сериализует transport,
publisherKind, streamName, requested flags, token hash и agent bindings.

## Storage serialization

### `put_storage(map, config)`

Параметры:

- `map` - root config map.
- `config` - `%Config{}`.

Добавляет `"storage"` через `storage_to_map(Config.storage(config))`.

### `maybe_delete_default_storage(map, config)`

Параметры:

- `map` - root/global config map.
- `config` - `%Config{}`.

Удаляет `"storage"` из output, если config использует default storage.
Используется в `global_to_map/1`, чтобы UI не показывал лишний default dump.

### `storage_to_map(storage)`

Параметры:

- `storage` - `%Storage{}`.

Сериализует storage topology: mode, requireMountpoints, volumes и optional
writePolicy.

### `volume_to_map(volume)`

Параметры:

- `volume` - `%Storage.Volume{}`.

Сериализует volume id/root/enabled/writable/weight и optional thresholds/role.

### `write_policy_to_map(policy)`

Параметры:

- `policy` - `nil` или `%Storage.WritePolicy{}`.

Для `nil` возвращает `nil`. Для policy struct сериализует type, scope,
volumeId и optional fallback.

## Generic helpers and status flags

### `put_optional(map, key, value)`

Параметры:

- `map` - output map.
- `key` - JSON key.
- `value` - value или `nil`.

Добавляет key только если value не `nil`.

### `management_token_configured?(config)`

Параметры:

- `config` - `%Config{}` или другое значение.

Возвращает true, если management token hash задан в config, либо если token
приходит из environment через `SesameDvr.management_token/0`.

### `configured_hash?(hash)`

Параметры:

- `hash` - hash string или другое значение.

Возвращает true для непустого binary hash.

### `admin_password_configured?(config)`

Параметры:

- `config` - `%Config{}` или другое значение.

Возвращает true, если `admin_ui_password_hash` задан и не пуст.

### `management_token_source(config)`

Параметры:

- `config` - `%Config{}` или другое значение.

Возвращает `"config"`, если token hash хранится в config; `"environment"`,
если token есть в env; иначе `"local"`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
