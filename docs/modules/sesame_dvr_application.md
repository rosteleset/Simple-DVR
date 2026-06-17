# `SesameDvr.Application`

Файл: `lib/sesame_dvr/application.ex`

OTP application entrypoint. Проверяет license, настраивает logger, повторно
применяет persisted hot patches и собирает supervision tree в зависимости от
runtime role: `:dvr`, `:onvif` или `:all`.

## Публичные функции

### `start(type, args)`

Параметры:

- `type` - тип старта OTP application; в текущей реализации не используется.
- `args` - аргументы старта OTP application; в текущей реализации не используются.

Выполняет startup-проверку license, настраивает фильтр логов, replay hot patch
journal, вычисляет роль через `SesameDvr.runtime_role/0`, собирает base children,
role-specific children и runtime children. Запускает supervisor
`SesameDvr.Supervisor` со стратегией `:one_for_one`.

## Внутренние функции

### `role_children(role)`

Параметры:

- `role` - atom роли runtime: `:onvif`, `:dvr` или `:all`.

Возвращает список supervision children, относящихся к статической части роли.
Для `:onvif` включает ONVIF event store/supervisor, для `:dvr` добавляет DVR
children и ONVIF event store, для `:all` объединяет ONVIF и DVR trees.

### `dvr_children()`

Параметры: нет.

Возвращает основной список DVR children: runtime state, ingest stores,
diagnostic stores, edge-agent state, system histories, playback stores,
failover, storage caches, IO scheduler, materializers, archive/index queues,
retention queues, dynamic supervisors и task supervisors. `nil` children
отфильтровываются.

### `onvif_children()`

Параметры: нет.

Возвращает ONVIF event store и dynamic supervisor для ONVIF event subscribers.

### `segment_index_state_store_child()`

Параметры: нет.

Возвращает `{SesameDvr.DVR.SegmentIndexStateStore, []}`, если включён sharded
segment index. Иначе возвращает `nil`.

### `segment_index_shard_child()`

Параметры: нет.

Возвращает `{SesameDvr.DVR.SegmentIndexShard, []}`, если включён sharded segment
index. Иначе возвращает `nil`.

### `runtime_children(role)`

Параметры:

- `role` - atom роли runtime.

Если app env `:start_runtime` не равен `false`, возвращает runtime children для
роли через `runtime_children_for_role/1`. Иначе возвращает пустой список.

### `runtime_children_for_role(role)`

Параметры:

- `role` - `:onvif`, `:dvr` или `:all`.

Для `:onvif` возвращает ONVIF runtime children, для `:dvr` - DVR runtime
children, для `:all` - DVR runtime children плюс `SesameDvr.Onvif.Boot`.

### `dvr_runtime_children()`

Параметры: нет.

Возвращает runtime workers DVR: HTTP web child, retention scheduler, optional
catalog warmup, boot process, runtime reconciler, failover workers, native
thread watchdog, startup cleanup и preview scheduler. `nil` children
отфильтровываются.

### `web_child()`

Параметры: нет.

Возвращает Bandit HTTP child для `SesameDvr.Web.Router` на порту
`SesameDvr.app_port/0`.

### `onvif_runtime_children()`

Параметры: нет.

Возвращает ONVIF boot process и локальный Bandit HTTP child для
`SesameDvr.Web.OnvifRuntimeRouter` на `127.0.0.1:<onvif_runtime_port>`.

### `retention_catalog_warmup_child()`

Параметры: нет.

Возвращает `{SesameDvr.Retention.CatalogWarmup, []}`, если warmup включён через
`SesameDvr.Retention.CatalogWarmup.enabled?/0`. Иначе возвращает `nil`.

### `configure_logger()`

Параметры: нет.

Удаляет старый primary filter для RTSP connection failures и добавляет новый
filter `:sesame_dvr_rtsp_connection_failure_reports`.

### `replay_hot_patches()`

Параметры: нет.

Вызывает `SesameDvr.HotPatch.replay_journal/0`. При успешном replay с
ненулевым количеством patches пишет info-log с effective build id; при ошибке
пишет warning.

### `drop_rtsp_connection_failure_report(event, config)`

Параметры:

- `event` - logger event map или другое значение.
- `config` - logger filter config; не используется.

Останавливает logger events уровня `:error`, если сообщение содержит
`"RTSP connection failed, reason:"`. Все остальные events игнорируются
фильтром.

### `logger_message_contains?(msg, needle)`

Параметры:

- `msg` - logger message в одном из форматов logger.
- `needle` - строка для поиска.

Преобразует logger message в binary и проверяет `String.contains?/2`. При
ошибке возвращает `false`.

### `logger_message_to_binary(message)`

Параметры:

- `message` - logger message: `{:string, iodata}`, `{:format, format, args}`,
  `{:report, report}`, binary, iodata list или произвольный term.

Нормализует logger message в binary: строки и iodata через
`IO.iodata_to_binary/1`, format через `:io_lib.format/2`, report и произвольные
terms через `inspect/1`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
