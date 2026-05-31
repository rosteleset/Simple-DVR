# DRAFT TODO: Failover для кластера SesameDVR

Дата создания: 2026-05-30.

Цель: спроектировать прикладное резервирование потоков между несколькими
SesameDVR-нодами. Если Master DVR для части камер выходит из строя, заранее
назначенные Backup DVR-ноды должны автоматически начать запись этих камер и
удержать архив на время ремонта. После восстановления Master должен уметь
забрать недостающие интервалы с Backup и заделать пропуски в своём архиве.

## Короткое решение

MVP должен быть stream-level failover, а не полная распределённая файловая
система:

- для каждого защищённого потока задаётся ровно один Master и один Backup;
- Backup заранее сконфигурирован, но не пишет основной архив постоянно;
- Backup запускает запись только при устойчиво отрицательном health-check
  Master-потока;
- Backup останавливает запись только при устойчивом восстановлении Master;
- Master после восстановления может опросить Backup, найти пропуски в своём
  архиве, скачать недостающие сегменты и смерджить индексы;
- после подтверждённого восстановления Master может разрешить Backup удалить
  уже реплицированные backup-фрагменты.
- Portal в первых этапах не участвует в принятии failover-решений, старте,
  остановке, repair и распределении ролей. Вся MVP-логика должна жить на DVR.

Полностью бесшовный playback через несколько DVR-нод можно оставить следующим
этапом. Для первого практического результата достаточно, чтобы запись не
пропадала во время ремонта вылетевшей ноды, а оператор видел, где сейчас
активен поток.

## Термины

- `Master` - основной DVR для потока. В штатном режиме именно он пишет архив и
  отдаёт live/archive пользователям.
- `Backup` - резервный DVR для того же потока. В штатном режиме находится в
  standby или пишет короткий hot-buffer, а при отказе Master начинает писать
  полноценный backup-архив.
- `Failover pair` - связка `{stream, master_node, backup_node}`.
- Failover pair не версионируется: изменение Master или имени потока считается
  ручной перенастройкой с явным предупреждением о последствиях для repair.
- `Active node` - DVR-нода, которая сейчас должна принимать live/archive
  трафик для потока.
- `Repair` - процесс догрузки недостающих archive intervals на Master с Backup.
- `Stable failure` - отказ Master, подтверждённый несколькими подряд
  отрицательными проверками.
- `Stable recovery` - восстановление Master, подтверждённое несколькими подряд
  положительными проверками и свежей записью архива.

## Режимы записи потока

В настройках каждого потока нужен явный режим failover:

```text
failoverMode:
  none    - без резервирования, значение по умолчанию;
  master  - основной поток с привязанным Backup;
  backup  - резервный поток, стартующий по trigger/health-check.
```

### `none`

- Текущее поведение без резервирования.
- Нет failover health-check, repair и remote archive cleanup.

### `master`

Поток пишет архив штатно и отдаёт Backup health endpoint плюс существующие
playback read endpoints для будущего repair.

Минимальные настройки:

- `peerUrl` - canonical URL связанного Backup-потока;
- `repairEnabled` - включено ли восстановление пропусков;
- `repairPollIntervalSec` - как часто искать пропуски и опрашивать Backup;
- `repairLookbackHours` - глубина поиска пропусков для автоматического repair;
- `repairMaxBandwidthBytesPerSec` - лимит скорости скачивания с Backup;
- `repairMaxConcurrentDownloads` - параллельность скачивания сегментов;
- `repairDeleteOnBackup` - разрешать ли Backup удалять успешно
  реплицированные фрагменты;
- `repairDeleteGraceSec` - задержка перед удалением на Backup после ack.

### `backup`

Поток готов стартовать запись, когда Master-поток считается недоступным.

Минимальные настройки:

- `peerUrl` - canonical URL связанного Master-потока;
- `pollIntervalSec` - частота проверки Master;
- `failureThreshold` - сколько подряд отрицательных проверок нужно для старта;
- `recoveryThreshold` - сколько подряд положительных проверок нужно для
  остановки;
- `recoveryMinStableSec` - минимальное время устойчивого восстановления;
- `masterFreshSegmentMaxAgeSec` - максимальный возраст последнего сегмента
  Master, при котором он считается пишущим;
- `failoverStartCooldownSec` - защита от частых старт/стоп;
- `failoverStopDelaySec` - задержка остановки после recovery, чтобы не потерять
  короткую сетевую просадку;
- `backupRetentionMaxBytes` - максимальный суммарный размер backup-архива для
  этого потока;
- максимальная глубина backup-архива берётся из уже существующего
  `retentionDays` потока; отдельный `backupRetentionMaxHours` не нужен;
- `hotBufferEnabled` - писать ли короткий буфер в штатном режиме;
- `hotBufferDurationSec` - глубина hot-buffer, если он включён.
- `hotBufferMaxBytes` - необязательная отдельная byte-quota для standby
  hot-buffer хвоста.

`peerUrl` должен быть единственным пользовательским полем связи между Master и
Backup. Из него DVR должен получить:

- base URL peer DVR-ноды;
- имя или id связанного peer-потока;
- URL health endpoint;
- URL ranges endpoints;
- URL HLS archive playlist endpoint;
- URL segment download/repair endpoints;
- обычный playback token связанного peer-потока.

Практичный формат для MVP:

```text
https://dvr-node-2.example/api/failover/streams/guma-cam-1-backup?token=...
```

В UI и логах такой URL нужно маскировать как secret. В будущем лучше сделать
opaque generated URL, где secret не выглядит как обычный query-параметр, но
для конфигурации всё равно остаётся одно поле.

Если у уже настроенного failover-потока меняется failover identity
(`mode`/peer DVR/peer stream из `peerUrl`), DVR API требует явного
`confirmFailoverIdentityChange=true`. Без подтверждения update возвращает
409 с описанием риска. Дополнительно можно передать
`purgeOldFailoverArchive=true`, чтобы удалить локальный archive layout этого
потока, связанный со старой failover-связью. Имя существующего stream через
`PUT/PATCH /api/streams/:name` менять нельзя; для rename требуется явное
создание нового stream и отдельное решение по старому архиву.

## Health-check и trigger

Backup не должен принимать решение только по TCP-доступности Master DVR. Нужно
проверять именно состояние резервируемого потока.

Целевой health endpoint Master:

```text
GET /api/failover/streams/:stream/health
```

Ответ должен включать:

- `streamName`;
- `nodeId`;
- `role`;
- `recordingState`: `recording`, `starting`, `stopped`, `error`;
- `liveState`: `online`, `offline`, `degraded`;
- `lastSegmentUnixMs`;
- `lastSegmentAgeSec`;
- `archiveWritable`;
- `storageWritable`;
- `currentError`;
- `startedAt`;
- `updatedAt`;
- `generation` или `bootId`, чтобы видеть рестарты.

Отрицательный результат:

- HTTP timeout;
- HTTP 5xx;
- auth error;
- `recordingState != recording`;
- `liveState == offline`;
- `archiveWritable == false`;
- `lastSegmentAgeSec > masterFreshSegmentMaxAgeSec`;
- неконсистентный или слишком старый `updatedAt`.

Положительный результат:

- HTTP 200;
- поток пишет;
- архив writable;
- `lastSegmentAgeSec` в допустимом окне;
- состояние удержалось `recoveryThreshold` раз подряд и не меньше
  `recoveryMinStableSec`.

Для предотвращения flapping нужны hysteresis и cooldown:

- старт только после `failureThreshold` подряд ошибок;
- остановка только после `recoveryThreshold` подряд успехов;
- после старта Backup не останавливать его раньше `failoverStopDelaySec`;
- после stop/start хранить cooldown, чтобы не дёргать ffmpeg при нестабильной
  сети.

SLA обнаружения отказа для MVP задаётся настройками Backup-потока. Значения по
умолчанию `pollIntervalSec=10` и `failureThreshold=3` дают практический target
около 30-45 секунд с учётом polling jitter и сетевых timeout. Если нужна более
быстрая реакция, оператор уменьшает эти параметры, понимая риск false-positive.
Для стабильного repair все DVR-ноды в failover pair должны использовать NTP или
эквивалентную синхронизацию времени: имена сегментов и сравнение ranges
опираются на wall-clock timestamp.

## Поведение Backup

Состояния backup-потока:

```text
standby
  -> probing_master
  -> recording_due_to_failover
  -> master_recovery_observed
  -> stopping_after_recovery
  -> standby
```

Правила:

- в `standby` обычная запись выключена, если `hotBufferEnabled=false`;
- при stable failure Backup запускает ingest тем же source URL камеры;
- backup-сегменты пишутся в обычный archive layout без обязательных marker'ов в
  каждом segment file;
- failover metadata хранится отдельно в локальном failover event log/index на
  Backup: event interval, state, acknowledged ranges, cleanup status;
- при stable recovery Backup не удаляет данные сразу, а переводит их в
  `awaiting_repair_ack`;
- если Master снова пропадает во время `stopping_after_recovery`, Backup
  остаётся активным;
- если quota backup-архива исчерпана, Backup чистит самые старые
  уже-acknowledged фрагменты, затем просто самые старые failover-фрагменты;
  hot-buffer-фрагменты удаляются только в самую последнюю очередь. При
  корректной настройке до этого не должно доходить, потому что hot-buffer
  обычно покрывает несколько минут и должен быть существенно меньше общей
  backup-quota на downtime window.

## Split-brain и сетевые разделения

Нужно исходить из того, что Master и Backup могут одновременно писать один и тот
же поток:

- Master жив, но Backup не может до него достучаться;
- камера допускает несколько RTSP-подключений;
- Portal/supervisor видит одну картину, Backup - другую.

В MVP не пытаемся делать жёсткое fencing выключением Master. Вместо этого:

- допускаем перекрывающиеся интервалы в архивах;
- merge/repair обязан уметь триммить или игнорировать дубли;
- конфликтные интервалы помечаются в audit/diagnostics;
- автоматическое удаление на Backup разрешено только после явного ack от Master;
- UI должен показывать состояние `split_brain_suspected`, если оба узла
  репортят запись одного failover pair.

В будущем можно добавить supervisor lock/fencing:

- Portal выдаёт lease на активную запись;
- DVR продлевает lease перед ingest;
- Backup стартует только если lease Master истёк;
- Master после восстановления ждёт решения supervisor, прежде чем снова писать.

## Восстановление архива на Master

После восстановления Master должен выполнять repair недостающих интервалов.

Для чтения архива не нужно сразу проектировать отдельный параллельный API.
Предпочтительный MVP read path - использовать те же endpoints, которыми уже
пользуется embed/player:

```text
GET /:camera/timeline_ranges.json?from=...&to=...
GET /:camera/recording_status.json
GET /:camera/dvr.m3u8?start=...&end=...
GET /:camera/index-:from-:duration.fmp4.m3u8
GET /dvr/<camera>/...
GET /dvr/v/<volume_id>/<camera>/...
```

Смысл:

- ranges можно брать из `timeline_ranges.json` или `recording_status.json`;
- список сегментов для конкретного missing interval можно получить из HLS
  playlist `dvr.m3u8` / `index-*.fmp4.m3u8`;
- сами media bytes можно скачать по segment URLs из playlist, включая
  MultiVolume `/dvr/v/...`;
- byte-range докачка уже поддерживается обычными media endpoints через
  `Accept-Ranges`.

Новые failover-specific endpoints нужны только там, где playback API не
закрывает задачу:

```text
GET  /api/failover/streams/:stream/health
POST /api/failover/streams/:stream/repair-ack
```

Опционально позже можно добавить dedicated manifest endpoint, если HLS playlist
окажется недостаточно удобен для больших repair-окон или для строгой проверки:

```text
GET /api/failover/streams/:stream/segments?from=...&to=...
```

Такой endpoint не должен быть новым способом отдавать медиа, а только
машиночитаемым manifest поверх тех же segment files. Он может вернуть то, чего
нет в обычном HLS playlist:

- checksum;
- file size;
- точный `volume_id`;
- writer/source metadata, если она есть в индексах;
- generation/fingerprint индексов;
- acknowledged state из failover event log/index.

Текущий repair path использует playback-first схему: сначала
`recording_status.json` для ranges Backup, затем `dvr.m3u8?start=...&end=...`
для segment URLs конкретных missing intervals, затем обычные `/dvr/...` или
`/dvr/v/...` media URLs. Dedicated `/api/failover/.../segments` остаётся
доступным manifest endpoint для metadata-heavy сценариев и тестовых hooks, но
не является отдельным media path.

Для потоков в режиме `failover.mode=backup` пользовательские playback limits не
должны применяться. Такой поток существует как резервный источник записи и
repair-read, поэтому чтение его архива не должно расходовать viewer slots,
попадать в HLS/WebRTC session accounting как обычный пользовательский просмотр
и зависеть от короткой browser-session auth. Auth всё равно нужен: `peerUrl`
должен содержать обычный playback token peer-потока. Этого достаточно для
health/read-side failover запросов и для чтения архива через существующий
`PlaybackAuth`. В текущей реализации это именно тот же playback token, который
используется обычными URL потока; отдельного `archive-read` token нет.

Failover должен иметь отдельный license feature-name `dvr_failover`. Без этой
feature защищённый runtime не должен принимать `failover.mode=master|backup`,
должен возвращать `403 license_feature_disabled` на `/api/failover/...` и
останавливать активные Backup/hot-buffer runtime при потере feature из lease.

Алгоритм repair:

1. Master строит карту своих archive ranges за `repairLookbackHours`.
2. Master запрашивает ranges Backup через `timeline_ranges.json` или
   `recording_status.json` за тот же интервал.
3. Master вычисляет missing ranges с небольшим overlap-window, чтобы не
   потерять boundary keyframe/pre-roll.
4. Master запрашивает HLS playlist Backup для missing interval и получает
   segment URLs.
5. Master скачивает segment files по URLs из playlist.
6. Каждый сегмент проверяется по размеру, duration, timestamp metadata и,
   желательно, checksum.
7. Segment импортируется в archive layout Master как обычный durable segment,
   но с metadata `imported_from_backup`.
8. Hour/camera/volume индексы пересобираются или обновляются через штатный
   index merge.
9. После успешного merge Master отправляет Backup `repair-ack` с диапазонами,
   которые можно считать реплицированными.
10. Backup удаляет acked-фрагменты только после `repairDeleteGraceSec` и только
   если они не нужны для локального hot-buffer/failover playback.

Repair должен быть идемпотентным:

- повторный запуск не должен плодить дубли;
- частично скачанный сегмент должен докачиваться или удаляться как temp;
- конфликт одинакового времени должен решаться через deterministic priority:
  локальный Master segment важнее, Backup segment заполняет только gap;
- в текущем MVP перекрывающийся Backup segment не импортируется, если он
  пересекается с уже существующим локальным Master segment. Такой сегмент
  попадает в repair summary как `overlaps_local_archive`, выставляется
  `splitBrainSuspected=true`, и пишется warning/audit event. Это отбрасывает
  leading pre-roll целиком и не даёт playback получить немонотонные DTS/PTS.
  Более точный trim внутри fMP4 можно добавить позже, если потребуется
  сохранить часть перекрывающегося segment.

## Hot-buffer режим

Опциональный режим для Backup:

```text
hotBufferEnabled=true
hotBufferDurationSec=300
```

Смысл: Backup всегда держит короткий буфер последних нескольких минут, чтобы при
падении Master потерять меньше данных или не потерять их совсем.

Плюсы:

- почти мгновенное покрытие отказа;
- repair может закрыть интервал прямо перед моментом падения Master;
- меньше зависимость от скорости обнаружения failure.

Минусы:

- постоянная x2 нагрузка на сеть от камеры;
- постоянная x2 нагрузка на камеры/RTSP-серверы;
- часть камер может разрешать только одного клиента;
- растёт CPU/RAM/IO на Backup;
- требуется отдельная небольшая quota, но hot-buffer не должен быть первым
  кандидатом на cleanup при исчерпании общей backup-quota.

Для MVP hot-buffer лучше оставить выключенным по умолчанию.
В текущей DVR-реализации `hotBuffer.enabled=true` заставляет Backup runtime
оставаться запущенным даже когда Master здоров. Cleanup отдельно ограничивает
standby hot-buffer по `hotBuffer.durationSec` и, если задано, по
`hotBuffer.maxBytes`. Когда начинается failover, последние
`hotBuffer.durationSec` секунд перед failover transition считаются частью
repair-relevant интервала, чтобы Master мог закрыть gap между реальным отказом
и моментом обнаружения. В UI есть warning, что hot-buffer открывает второе
постоянное подключение к камере и может не работать с single-client RTSP
камерами.

## Resource-aware распределение Backup потоков

Для первого этапа распределение можно делать на стадии конфигурирования:

- для каждого Master-потока выбирается Backup-нода из оставшихся DVR;
- нельзя назначать Backup на тот же physical host;
- учитываются лимиты CPU/RAM/storage/write throughput;
- учитывается bitrate камеры и ожидаемый максимальный downtime;
- итоговая конфигурация записывается в Master/Backup stream settings.

Метрики ноды:

- `cpuLoad`;
- `cpuCores`;
- `memoryTotalBytes`;
- `memoryAvailableBytes`;
- `storageFreeBytes`;
- `storageWritableBytes`;
- `archiveWriteBytesPerSec`;
- `activeIngestCount`;
- `standbyBackupCount`;
- `activeFailoverCount`;
- `estimatedBackupBytesReserved`.

Пример расчёта storage quota:

```text
requiredBackupBytes =
  cameraBitrateBytesPerSec
  * maxCoveredDowntimeSec
  * safetyFactor
```

Где `safetyFactor` лучше держать 1.2-1.5 на overhead, variable bitrate и
погрешность оценки.

В MVP это ручная/внешняя конфигурация на DVR. Будущий planner может быть частью
Portal:

- собрать инвентарь DVR-нод;
- собрать bitrate/retention по камерам;
- задать кластер DVR-серверов;
- настроить Master-Backup / Master-Slave связки;
- автоматически распределить роли и параметры резервирования в кластере;
- предложить backup placement;
- показать, какие ноды перегружены;
- применить конфиг через admin API DVR;
- пересчитать план при добавлении камер или дисков.

Текущая DVR-реализация содержит server-side internals для такого расчёта без
Portal UI: `GET /api/failover/nodes/local/resources` отдаёт resource snapshot
ноды, `POST /api/failover/placement/plan` делает dry-run placement по
capacity/weights, estimated bitrate и required backup storage, а
`POST /api/failover/placement/apply` применяет только patches, относящиеся к
текущей DVR-ноде. Portal остаётся внешним future configurator'ом.

## Portal / supervisor

Решение для MVP: Portal не участвует в failover.

Правила:

- Backup сам опрашивает Master и сам решает старт/стоп;
- Master сам выполняет repair с Backup после восстановления;
- failover должен работать даже если Portal полностью недоступен;
- Portal не является источником lease/fencing/active-node decisions;
- Portal не нужен для runtime failover state transitions.

Future track для Portal:

- задать в Portal кластер DVR-серверов;
- видеть ресурсы DVR-нод и protected streams;
- планировать Master-Backup / Master-Slave связки по capacity/weights;
- автоматически распределять роли и параметры резервирования;
- применять сгенерированную конфигурацию на DVR через admin API;
- показывать состояние failover pair и предупреждения;
- позже, отдельным этапом, рассмотреть Portal/supervisor с lease/fencing.

## UI

### Stream settings

Добавить секцию `Failover`:

- select `Режим резервирования`:
  - `Без резервирования`;
  - `Master`;
  - `Backup`;
- для `Master` показывать:
  - peer URL связанного Backup-потока;
  - repair enabled;
  - repair lookback;
  - bandwidth/concurrency limits;
  - cleanup after repair;
- для `Backup` показывать:
  - peer URL связанного Master-потока;
  - poll interval;
  - failure/recovery thresholds;
  - stable recovery duration;
  - max backup storage bytes;
  - effective backup age по существующему `retentionDays`;
  - hot-buffer toggle/duration;
  - текущий state и last failure reason.

### Cluster page

Нужна обзорная страница:

- DVR-ноды и их ресурсы;
- protected streams count;
- standby backup streams count;
- active failover streams count;
- estimated covered downtime per node;
- список stream pairs;
- предупреждения:
  - нет Backup;
  - Backup на той же ноде;
  - storage quota недостаточна;
  - hot-buffer включает x2 нагрузку;
  - master/backup auth не работает;
  - split-brain suspected.

### Manual operations

- `Проверить health Master`;
- `Симулировать отказ`;
- `Запустить Backup`;
- `Остановить Backup после восстановления`;
- `Запустить repair сейчас`;
- `Показать gaps Master vs Backup`;
- `Разрешить cleanup на Backup`.

## API и безопасность

Межсерверные endpoints должны быть защищены отдельно от пользовательского UI.

Текущий MVP:

- обычный playback token peer-потока в `peerUrl` для health/archive-read;

Возможные будущие усиления:

- static node token;
- allowlist по IP плюс token.

Лучший будущий вариант:

- mTLS между DVR-нодами;
- node identity;
- scoped tokens для `health`, `archive-read`, `repair-ack`, `control`.

Нужно логировать:

- кто изменил failover config;
- кто запустил/остановил Backup;
- почему Backup стартовал автоматически;
- какие intervals были repaired;
- какие intervals были удалены на Backup;
- split-brain/conflict events.

## Конфигурационный черновик

Пример `master`:

```json
{
  "name": "guma-cam-1",
  "url": "rtsp://camera/stream1",
  "recording": true,
  "retentionDays": "3d",
  "failover": {
    "mode": "master",
    "peerUrl": "https://dvr-node-2.example/api/failover/streams/guma-cam-1-backup?token=...",
    "repair": {
      "enabled": true,
      "pollIntervalSec": 300,
      "lookbackHours": 72,
      "maxBandwidthBytesPerSec": 10485760,
      "maxConcurrentDownloads": 2,
      "deleteOnBackup": true,
      "deleteGraceSec": 3600
    }
  }
}
```

Пример `backup`:

```json
{
  "name": "guma-cam-1-backup",
  "url": "rtsp://camera/stream1",
  "recording": false,
  "retentionDays": "3d",
  "failover": {
    "mode": "backup",
    "peerUrl": "https://dvr-node-1.example/api/failover/streams/guma-cam-1?token=...",
    "pollIntervalSec": 10,
    "failureThreshold": 3,
    "recoveryThreshold": 12,
    "recoveryMinStableSec": 120,
    "masterFreshSegmentMaxAgeSec": 20,
    "failoverStartCooldownSec": 60,
    "failoverStopDelaySec": 180,
    "backupRetentionMaxBytes": 107374182400,
    "hotBuffer": {
      "enabled": false,
      "durationSec": 300,
      "maxBytes": 104857600
    }
  }
}
```

## План реализации

### Этап 0. Уточнить продуктовые решения

- [x] MVP работает без участия Portal: решения принимает DVR-side logic.
- [x] Зафиксировать минимальный SLA обнаружения отказа: например 30-60 секунд.
- [x] Зафиксировать, нужен ли hot-buffer в MVP или только как future flag.
- [x] Зафиксировать, можно ли считать NTP обязательным для всех DVR-нод.
- [x] Зафиксировать политику split-brain: сохраняем оба архива, не удаляем без
      ack.

### Этап 1. Config/data model

- [x] Добавить stream-level `failover.mode`.
- [x] Добавить единое поле `failover.peerUrl` для связи Master/Backup.
- [x] Реализовать parser/resolver `peerUrl` в node URL, stream identity,
      endpoints и auth context.
- [x] Не версионировать failover pair/generation.
- [x] При смене Master или имени потока показывать предупреждение о риске
      потери возможности восстановления старых backup-интервалов.
- [x] При такой смене явно спрашивать, нужно ли удалить существующие архивы от
      старого Master.
- [x] Добавить Master-настройки backup/repair.
- [x] Добавить Backup-настройки trigger/hysteresis/quota/hot-buffer.
- [x] Добавить validation: Master не может ссылаться сам на себя.
- [x] Добавить validation: Backup должен иметь `recording=false` в standby, если
      hot-buffer выключен.
- [x] Добавить masked secret handling для `peerUrl`, если он содержит token.
- [x] Обновить config writer/loader и админский UI.
- [x] Добавить документацию в user guide.

### Этап 2. Health endpoints

- [x] Реализовать `/api/failover/streams/:stream/health`.
- [x] Включить в health freshness последнего archive segment.
- [x] Включить состояние ingest и storage writable.
- [x] Добавить token/mTLS guard для failover API.
- [x] Добавить тесты на healthy/stale/offline/error states.

### Этап 3. Backup trigger engine

- [x] Добавить supervised process для backup-mode потоков.
- [x] Реализовать polling с jitter.
- [x] Реализовать failure/recovery counters.
- [x] Реализовать cooldown и stop delay.
- [x] Реализовать запуск ingest по stable failure.
- [x] Реализовать остановку ingest по stable recovery.
- [x] Логировать причину каждого state transition.
- [x] Добавить manual force start/stop.

### Этап 4. Backup quota и cleanup

- [x] Добавить локальный failover event log/index на Backup.
- [x] Вести usage backup-архива по failover event intervals.
- [x] Хранить acknowledged ranges и cleanup status отдельно от media segments.
- [x] Реализовать `backupRetentionMaxBytes`.
- [x] Использовать существующий `retentionDays` как age-limit backup-архива.
- [x] Не удалять не-acked failover data без явного warning.
- [x] Удалять hot-buffer только последним fallback после acknowledged и самых
      старых failover-фрагментов.
- [x] Добавить ручной запуск cleanup-прохода через failover API.
- [x] Показывать estimated covered downtime.

### Этап 5. Playback read path и repair

- [x] Переиспользовать `timeline_ranges.json` / `recording_status.json` для
      карты доступных ranges на Backup.
- [x] Переиспользовать `dvr.m3u8` / `index-*.fmp4.m3u8` как segment manifest
      для missing intervals.
- [x] Переиспользовать `/dvr/...` и `/dvr/v/...` для скачивания segment bytes.
- [x] Использовать обычный playback token из `peerUrl` для межсерверного
      health/archive-read.
- [x] Не применять пользовательские playback client limits к потокам с
      `failover.mode=backup`.
- [x] Не учитывать чтение backup-потоков в HLS/WebRTC session accounting как
      обычный пользовательский просмотр.
- [x] Опционально добавить dedicated manifest endpoint только если HLS playlist
      недостаточен для checksum/metadata/больших окон.
- [x] На Master добавить gap detection against Backup.
- [x] Импортировать Backup segments в локальный archive layout.
- [x] Обновлять/пересобирать hour/camera indexes после import.
- [x] Обработать overlap/pre-roll, чтобы DTS/PTS не ломали playback: в MVP
      перекрывающиеся Backup segments детерминированно не импортируются и
      логируются как split-brain/overlap diagnostics.
- [x] Реализовать repair ack.
- [x] Реализовать deferred cleanup на Backup после ack.
- [x] Добавить ручной запуск repair-прохода через failover API.
- [x] Добавить retry для segment manifest/media downloads.
- [x] Добавить byte-range resume для частично скачанных сегментов.

### Этап 6. Hot-buffer

- [x] Добавить режим короткой постоянной записи на Backup.
- [x] Ограничить hot-buffer отдельной quota.
- [x] Проверить камеры с single-client RTSP через явный operator warning:
      hot-buffer включает второе постоянное подключение и может не работать с
      такими камерами.
- [x] Добавить UI warning про x2 network/camera load.
- [x] В repair учитывать hot-buffer при закрытии интервала перед отказом.

### Этап 7. Future Portal cluster planner

- [ ] В Portal задать кластер DVR-серверов.
- [ ] Получать resource metrics DVR-нод.
- [ ] Показывать protected streams и текущие failover states.
- [ ] Планировать Master-Backup / Master-Slave связки по capacity/weights.
- [ ] Автоматически распределять роли и параметры резервирования.
- [ ] Применять сгенерированную конфигурацию через DVR admin API.
- [ ] Добавить cluster dashboard и dry-run warnings.

### Этап 8. Resource-aware placement planner internals

- [x] Собрать resource metrics DVR-нод.
- [x] Считать estimated bitrate по потокам.
- [x] Считать required backup storage по downtime target.
- [x] Предлагать backup placement по capacity/weights.
- [x] Проверять, что отказ одной ноды не перегружает оставшиеся.
- [x] Добавить dry-run план и список warnings.
- [x] Добавить применение плана через API.

### Этап 9. Тестирование и эксплуатация

- [x] Unit tests для hysteresis.
- [x] Integration test: Master down -> Backup starts.
- [x] Integration test: Master recovers -> Backup stops after stable recovery.
- [x] Integration test: repair fills Master gap.
- [x] Integration test: split-brain overlap does not break playback.
- [x] Load test на массовый failover одной ноды.
- [x] Runbook: как временно отключить Master.
- [x] Runbook: как проверить, что Backup покрывает нужный downtime.
- [x] Runbook: как вручную запустить repair.

## Acceptance scenarios для MVP

### 1. Отказ Master

1. Master пишет поток.
2. Backup находится в standby.
3. Master становится недоступен.
4. Backup получает `failureThreshold` подряд отрицательных проверок.
5. Backup запускает ingest.
6. UI показывает, что поток активен на Backup.
7. Backup пишет архив до восстановления Master.

### 2. Восстановление Master

1. Master снова доступен и пишет свежие сегменты.
2. Backup получает `recoveryThreshold` подряд положительных проверок.
3. Backup ждёт `failoverStopDelaySec`.
4. Backup останавливает ingest.
5. Backup сохраняет записанные фрагменты до repair ack.

### 3. Repair пропуска

1. Master видит gap в своём архиве за время отказа.
2. Master получает archive map с Backup.
3. Master скачивает недостающие сегменты.
4. Master обновляет индексы.
5. Playback Master показывает восстановленный интервал.
6. Master отправляет ack.
7. Backup удаляет acked-фрагменты после grace period.

### 4. Недостаточная quota на Backup

1. Backup пишет failover-архив.
2. Достигается `backupRetentionMaxBytes`.
3. Если есть acked-фрагменты, они удаляются первыми.
4. Если acked-фрагментов нет, удаляются самые старые failover-фрагменты с
   warning о сокращении покрываемого downtime window.
5. Hot-buffer удаляется только в последнюю очередь; при правильной sizing-модели
   общей backup-quota этого происходить не должно.

## Открытые вопросы

- Нужен ли в будущем Portal/supervisor с lease/fencing, или Portal должен
  остаться только cluster planner/configurator?
- Нужно ли после MVP автоматически переключать пользователя на Backup
  live/player через Portal?
- Какой минимальный downtime detection target нужен в продукте: 10, 30, 60
  секунд?
- Какие камеры реально выдерживают два одновременных RTSP consumer'а для
  hot-buffer?
- Нужно ли при смене Master или имени потока по умолчанию предлагать удалить
  существующие backup-архивы старой связки или только предупреждать?
- Где хранить node identity и межсерверные secrets?
- Нужно ли запрещать backup placement на ноды с той же physical rack/power
  domain?
- Какие archive intervals можно удалять на Backup без ручного подтверждения?
- Нужен ли отдельный режим "manual failover" для планового ремонта Master?
