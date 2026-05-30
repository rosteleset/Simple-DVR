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

Поток пишет архив штатно и публикует health/archive-map endpoints для Backup и
для будущего repair.

Минимальные настройки:

- `backupNodeUrl` - base URL Backup DVR;
- `backupStreamName` - имя связанного backup-потока;
- `backupAuth` - токен или другой способ авторизации межсерверного API;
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

- `masterHealthUrl` - URL проверки доступности Master-потока;
- `masterArchiveMapUrl` - URL, по которому потом можно сверять интервалы;
- `masterStreamName` - имя связанного Master-потока;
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
- `backupRetentionMaxHours` - максимальная глубина backup-архива;
- `hotBufferEnabled` - писать ли короткий буфер в штатном режиме;
- `hotBufferDurationSec` - глубина hot-buffer, если он включён.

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
- backup-сегменты пишутся в обычный archive layout, но с metadata/source marker
  `failover_role=backup`, `master_node_id`, `failover_event_id`;
- при stable recovery Backup не удаляет данные сразу, а переводит их в
  `awaiting_repair_ack`;
- если Master снова пропадает во время `stopping_after_recovery`, Backup
  остаётся активным;
- если quota backup-архива исчерпана, Backup чистит самые старые
  уже-acknowledged фрагменты, затем самые старые hot-buffer-фрагменты, и только
  потом вынужденно режет failover-архив с алертом.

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

Целевой протокол:

```text
GET  /api/failover/streams/:stream/archive-map?from=...&to=...
GET  /api/failover/streams/:stream/segments?from=...&to=...
GET  /api/failover/streams/:stream/segments/:segment_id
POST /api/failover/streams/:stream/repair-ack
```

`archive-map` должен возвращать компактную карту:

- ranges;
- gaps;
- список hour keys;
- segment count;
- first/last unix ms;
- generation/fingerprint индексов;
- storage pressure/quota status на Backup.

Алгоритм repair:

1. Master строит карту своих archive ranges за `repairLookbackHours`.
2. Master запрашивает карту Backup за тот же интервал.
3. Master вычисляет missing ranges с небольшим overlap-window, чтобы не
   потерять boundary keyframe/pre-roll.
4. Master скачивает segment manifest и сами сегменты с Backup.
5. Каждый сегмент проверяется по размеру, duration, timestamp metadata и,
   желательно, checksum.
6. Segment импортируется в archive layout Master как обычный durable segment,
   но с metadata `imported_from_backup`.
7. Hour/camera/volume индексы пересобираются или обновляются через штатный
   index merge.
8. После успешного merge Master отправляет Backup `repair-ack` с диапазонами,
   которые можно считать реплицированными.
9. Backup удаляет acked-фрагменты только после `repairDeleteGraceSec` и только
   если они не нужны для локального hot-buffer/failover playback.

Repair должен быть идемпотентным:

- повторный запуск не должен плодить дубли;
- частично скачанный сегмент должен докачиваться или удаляться как temp;
- конфликт одинакового времени должен решаться через deterministic priority:
  локальный Master segment важнее, Backup segment заполняет только gap;
- перекрывающийся leading pre-roll должен триммиться или отбрасываться на
  уровне segment import/proxy, чтобы playback не получал немонотонные DTS/PTS.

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
- требуется отдельная quota и агрессивная cleanup-политика.

Для MVP hot-buffer лучше оставить выключенным по умолчанию.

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

Будущий planner может быть частью Portal/supervisor:

- собрать инвентарь DVR-нод;
- собрать bitrate/retention по камерам;
- предложить backup placement;
- показать, какие ноды перегружены;
- применить конфиг через admin API DVR;
- пересчитать план при добавлении камер или дисков.

## Portal / supervisor

Варианты ответственности:

### Вариант A: DVR-only

Backup сам опрашивает Master и сам решает старт/стоп.

Плюсы:

- меньше зависимостей;
- failover работает даже если Portal недоступен.

Минусы:

- сложнее централизованно видеть active node;
- выше риск split-brain;
- Portal должен отдельно узнавать, где сейчас поток активен.

### Вариант B: Portal как supervisor

Portal/cluster supervisor опрашивает DVR-ноды, принимает решение об active node
и отправляет команды Backup.

Плюсы:

- централизованная картина кластера;
- проще resource-aware placement;
- проще UI и аудит решений;
- можно добавить lease/fencing.

Минусы:

- Portal становится критичным для автоматического failover;
- нужна HA-модель для самого Portal/supervisor.

Практичный компромисс для MVP:

- Backup умеет автономный DVR-only failover;
- Portal читает состояния и показывает active node;
- Portal может вручную force start/stop Backup;
- позже Portal может стать supervisor с lease/fencing.

## UI

### Stream settings

Добавить секцию `Failover`:

- select `Режим резервирования`:
  - `Без резервирования`;
  - `Master`;
  - `Backup`;
- для `Master` показывать:
  - Backup DVR URL;
  - Backup stream name;
  - auth/token;
  - repair enabled;
  - repair lookback;
  - bandwidth/concurrency limits;
  - cleanup after repair;
- для `Backup` показывать:
  - Master health URL;
  - Master archive map URL;
  - poll interval;
  - failure/recovery thresholds;
  - stable recovery duration;
  - max backup storage bytes/hours;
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

MVP-варианты:

- shared token per failover pair;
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
  "failover": {
    "mode": "master",
    "backupNodeUrl": "https://dvr-node-2.example",
    "backupStreamName": "guma-cam-1-backup",
    "authTokenRef": "failover-node-2",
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
  "failover": {
    "mode": "backup",
    "masterNodeUrl": "https://dvr-node-1.example",
    "masterStreamName": "guma-cam-1",
    "masterHealthUrl": "https://dvr-node-1.example/api/failover/streams/guma-cam-1/health",
    "masterArchiveMapUrl": "https://dvr-node-1.example/api/failover/streams/guma-cam-1/archive-map",
    "pollIntervalSec": 10,
    "failureThreshold": 3,
    "recoveryThreshold": 12,
    "recoveryMinStableSec": 120,
    "masterFreshSegmentMaxAgeSec": 20,
    "failoverStartCooldownSec": 60,
    "failoverStopDelaySec": 180,
    "backupRetentionMaxBytes": 107374182400,
    "backupRetentionMaxHours": 72,
    "hotBuffer": {
      "enabled": false,
      "durationSec": 300
    }
  }
}
```

## План реализации

### Этап 0. Уточнить продуктовые решения

- [ ] Зафиксировать, является ли Portal только наблюдателем или supervisor.
- [ ] Зафиксировать, нужна ли автоматическая смена active DVR в Portal UI при
      failover.
- [ ] Зафиксировать минимальный SLA обнаружения отказа: например 30-60 секунд.
- [ ] Зафиксировать, нужен ли hot-buffer в MVP или только как future flag.
- [ ] Зафиксировать, можно ли считать NTP обязательным для всех DVR-нод.
- [ ] Зафиксировать политику split-brain: сохраняем оба архива, не удаляем без
      ack.

### Этап 1. Config/data model

- [ ] Добавить stream-level `failover.mode`.
- [ ] Добавить Master-настройки backup/repair.
- [ ] Добавить Backup-настройки trigger/hysteresis/quota/hot-buffer.
- [ ] Добавить validation: Master не может ссылаться сам на себя.
- [ ] Добавить validation: Backup должен иметь `recording=false` в standby, если
      hot-buffer выключен.
- [ ] Добавить masked secret handling для межсерверных токенов.
- [ ] Обновить config writer/loader и админский UI.
- [ ] Добавить документацию в user guide.

### Этап 2. Health endpoints

- [ ] Реализовать `/api/failover/streams/:stream/health`.
- [ ] Включить в health freshness последнего archive segment.
- [ ] Включить состояние ingest и storage writable.
- [ ] Добавить token/mTLS guard для failover API.
- [ ] Добавить тесты на healthy/stale/offline/error states.

### Этап 3. Backup trigger engine

- [ ] Добавить supervised process для backup-mode потоков.
- [ ] Реализовать polling с jitter.
- [ ] Реализовать failure/recovery counters.
- [ ] Реализовать cooldown и stop delay.
- [ ] Реализовать запуск ingest по stable failure.
- [ ] Реализовать остановку ingest по stable recovery.
- [ ] Логировать причину каждого state transition.
- [ ] Добавить manual force start/stop.

### Этап 4. Backup quota и cleanup

- [ ] Вести usage backup-архива по stream/failover event.
- [ ] Реализовать `backupRetentionMaxBytes`.
- [ ] Реализовать `backupRetentionMaxHours`.
- [ ] Не удалять не-acked failover data без явного warning.
- [ ] Отдельно чистить hot-buffer как expendable cache.
- [ ] Показывать estimated covered downtime.

### Этап 5. Archive map и repair

- [ ] Реализовать archive-map endpoint.
- [ ] Реализовать segment manifest endpoint.
- [ ] Реализовать secure segment download endpoint.
- [ ] На Master добавить gap detection against Backup.
- [ ] Импортировать Backup segments в локальный archive layout.
- [ ] Обновлять/пересобирать hour/camera indexes после import.
- [ ] Обработать overlap/pre-roll, чтобы DTS/PTS не ломали playback.
- [ ] Реализовать repair ack.
- [ ] Реализовать deferred cleanup на Backup после ack.
- [ ] Добавить retry/resume для частично скачанных сегментов.

### Этап 6. Portal awareness

- [ ] В Portal хранить failover pair/active node state или получать его из DVR.
- [ ] Показывать, что поток сейчас обслуживается Backup.
- [ ] Для live/player использовать active node, если Master down.
- [ ] Для archive playback явно показывать gaps/источник, если seamless merge
      ещё не выполнен.
- [ ] Добавить cluster dashboard.

### Этап 7. Resource-aware placement planner

- [ ] Собрать resource metrics DVR-нод.
- [ ] Считать estimated bitrate по потокам.
- [ ] Считать required backup storage по downtime target.
- [ ] Предлагать backup placement по capacity/weights.
- [ ] Проверять, что отказ одной ноды не перегружает оставшиеся.
- [ ] Добавить dry-run план и список warnings.
- [ ] Добавить применение плана через API.

### Этап 8. Hot-buffer

- [ ] Добавить режим короткой постоянной записи на Backup.
- [ ] Ограничить hot-buffer отдельной quota.
- [ ] Проверить камеры с single-client RTSP.
- [ ] Добавить UI warning про x2 network/camera load.
- [ ] В repair учитывать hot-buffer при закрытии интервала перед отказом.

### Этап 9. Тестирование и эксплуатация

- [ ] Unit tests для hysteresis.
- [ ] Integration test: Master down -> Backup starts.
- [ ] Integration test: Master recovers -> Backup stops after stable recovery.
- [ ] Integration test: repair fills Master gap.
- [ ] Integration test: split-brain overlap does not break playback.
- [ ] Load test на массовый failover одной ноды.
- [ ] Runbook: как временно отключить Master.
- [ ] Runbook: как проверить, что Backup покрывает нужный downtime.
- [ ] Runbook: как вручную запустить repair.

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
4. Если acked-фрагментов нет, система поднимает warning.
5. Не-acked failover data удаляется только по явно описанной emergency policy.

## Открытые вопросы

- Должен ли Portal быть обязательным supervisor или только UI-наблюдателем?
- Нужно ли в MVP автоматически переключать пользователя на Backup live/player?
- Какой минимальный downtime detection target нужен в продукте: 10, 30, 60
  секунд?
- Какие камеры реально выдерживают два одновременных RTSP consumer'а для
  hot-buffer?
- Нужно ли делать failover pair immutable после создания, чтобы не ломать
  repair history?
- Где хранить node identity и межсерверные secrets?
- Нужно ли запрещать backup placement на ноды с той же physical rack/power
  domain?
- Какие archive intervals можно удалять на Backup без ручного подтверждения?
- Нужен ли отдельный режим "manual failover" для планового ремонта Master?
