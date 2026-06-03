# Sesame DVR build benchmark

Скрипт:

```bash
scripts/sesame-dvr-build-benchmark.sh
```

Он снимает сопоставимый JSON-срез живого сервера:

- version/build metadata;
- `/api/system/status` samples;
- прямые RPC samples Retention planner, `DeleteQueue`, `ArchiveIndexQueue` и `IndexMutationQueue`;
- latency основных API;
- media probes для выбранной камеры;
- direct archive lookup через release RPC;
- CPU сервиса через `pidstat`;
- итоговый `summary`.

## Запуск через jump host без зависания SSH

Для длинных прогонов через вложенный SSH используй `--ssh-safe` и заранее заданный
`--output-file`. В этом режиме скрипт не держит stdout/stderr на SSH-канале во
время benchmark: полный log, summary и done-marker пишутся на сервере рядом с JSON.

```bash
OUT="/var/lib/sesame-dvr/benchmarks/final-stability-$(date -u +%Y%m%dT%H%M%SZ).json"

ssh root@license.sesameware.com \
  "ssh -T root@sesamedvr-node1.apsny.camera 'bash -s -- \
    --camera sukhum_svalka \
    --status-samples 10 \
    --status-interval 60 \
    --api-repeats 3 \
    --api-sleep 3 \
    --cpu-interval 10 \
    --cpu-samples 12 \
    --skip-media \
    --skip-direct \
    --output-file $OUT \
    --ssh-safe'" \
  < scripts/sesame-dvr-build-benchmark.sh

ssh root@license.sesameware.com \
  "ssh root@sesamedvr-node1.apsny.camera 'cat $OUT.done; echo; cat ${OUT%.json}.summary.txt'"
```

Если локальный SSH всё равно был прерван снаружи, сначала проверяй `$OUT.done`.
`exitCode=0` в этом файле означает, что benchmark на node завершился и JSON можно
считать валидным.

## Retention/Delete Метрики

Retention RPC samples пишутся в поле `retentionRpc.samples[]`.
Они снимаются рядом с `/api/system/status` samples, без отдельного ожидания между сериями.
По умолчанию retention RPC включен. Для чистого HTTP/media benchmark его можно отключить
флагом `--skip-retention-rpc`.

Для отдельного retention-среза без тяжелых media probes удобно запускать короткую серию
с большим интервалом между samples, чтобы увидеть реальный прогресс удаления:

```bash
ssh root@license.sesameware.com \
  "ssh root@sesamedvr-node1.apsny.camera 'bash -s -- \
    --camera sukhum_svalka \
    --status-samples 10 \
    --status-interval 60 \
    --api-repeats 1 \
    --api-sleep 1 \
    --skip-media \
    --skip-direct \
    --output-file /var/lib/sesame-dvr/benchmarks/retention-delete-$(date -u +%Y%m%dT%H%M%SZ).json'" \
  < scripts/sesame-dvr-build-benchmark.sh
```

Каждый sample содержит:

- `planner`: результат `SesameDvr.Retention.Scheduler.metrics(5000)`;
- `deleteQueue`: результат `SesameDvr.Retention.DeleteQueue.stats(5000)`;
- `archiveIndexQueue`: результат `SesameDvr.Ingest.ArchiveIndexQueue.stats(5000)`;
- `indexMutationQueue`: результат `SesameDvr.Retention.IndexMutationQueue.stats(5000)`;
- `cameraIndex`: суммарный счетчик `CameraIndex` по `VolumeIndex` summaries;
- `processes.scheduler`, `processes.deleteQueue`, `processes.indexMutationQueue`: краткий `process_info` по очередям.

Это именно direct RPC в живую BEAM VM. Он нужен потому, что Dashboard и
`/api/system/status` могут быть закешированы или усреднены, а при расследовании
retention важно видеть текущие счетчики planner/DeleteQueue в момент sample.

Важно разделять два уровня:

- `planner` показывает логический проход retention: что он нашел по индексам, сколько камер/часов обработал, какую работу поставил на удаление и почему назначил следующий tick;
- `deleteQueue` показывает физическое удаление: сколько задач лежит в очереди, сколько воркеров реально работает и сколько байт/файлов/директорий уже удалено.

Поля `deleteQueue.deletedBytes/deletedFiles/deletedDirs` - накопительные счетчики, поэтому для сравнения билдов важны дельты между первым и последним sample. Поля `planner.archive.deletedBytes/deletedFiles/deletedDirs` относятся к последнему завершенному проходу planner; их нельзя суммировать как глобальный счетчик.

На старом архиве часть hour-dir может не иметь размера в индексах. В этом случае
planner и `DeleteQueue` удаляют целые папки, но учитывают их как
`bytes: :unknown`: `deletedDirs` растет, `deletedBytes` почти не меняется, а
место на диске освобождается. Для таких билдов/архивов обязательно сверяй
`deletedDirs` и `df`, а не только `deletedBytes`.

### Обязательный Retention Срез

Для проверки retention после обновления запускай серию хотя бы на 5-10 минут с media probes выключенными. Нужны не только итоговые значения, а динамика:

- planner не должен надолго зависать в `running`, а `totalMs` должен быть меньше интервала между samples;
- `processedCameras`, `nextCameraCursor` и `cursorComplete` должны показывать, что planner двигается по камерам;
- при заполненных дисках `planner.archive.deletedBytes` должен периодически быть больше нуля;
- `deleteQueue.activeDeletes` должен быть близок к `min(maxWorkers, pendingVolumeCount)`, когда backlog распределен по volumes;
- `deleteQueue.deletedBytes/deletedFiles/deletedDirs` должны расти между samples при ненулевом `pending`;
- `deleteQueue.failures` должен оставаться стабильным.

Если `planner` планирует удаление, но `deleteQueue.deleted*` не растет, проблема в физической очереди удаления. Если `deleteQueue` пустой или почти пустой, но диски заполнены и `planner.archive.deleted*` не растет, проблема в planner/cursor/budget или в правилах выбора кандидатов.

### Retention Planner

По `retentionRpc.samples[].planner` проверяем, планирует ли retention новую работу:

- `status`: `ok`, `running`, `paused`, `pending`, `error` или `unavailable`;
- `reason` и `catchupReason`: почему planner сделал частый повтор или паузу, например `delete_backlog`, `cursor`, `deleted_bytes`, `volume_high_usage`;
- `totalMs`, `archiveMs`, `previewsMs`, `timelapseMs`, `configMs`: где planner тратит время;
- `nextCleanupDelayMs`, `maxCamerasPerTick`, `catchupCount`: насколько агрессивно он продолжит проход;
- `deleteBacklog`: snapshot `DeleteQueue`, если planner остановился из-за backlog;
- `archive`, `previews`, `timelapse`: вложенные отчеты по cleanup-проходам.

Внутри `archive` особенно полезны поля:

- `processedCameras`, `totalCameras`, `cameraCursor`, `nextCameraCursor`, `cursorComplete`;
- `deletedSegments`, `deletedHours`, `deletedFiles`, `deletedDirs`, `deletedBytes`;
- `changedHours`, `budgetExhausted`;
- `hourIndexLoadMs`, `hourIndexUpdateMs`, `catalogFlushMs`;
- `fileRmMs`, `dirRmMs`, `fileRmErrors`.

### DeleteQueue

По `retentionRpc.samples[].deleteQueue` проверяем, исполняется ли физическое удаление:

- `pending`: всего задач, включая queued и active tasks;
- `queuedDeletes`: задачи, которые еще не взяты воркерами;
- `activeDeletes`: число работающих delete workers;
- `activeDeleteTasks`: сколько задач сейчас исполняется воркерами;
- `maxWorkers`, `maxWorkersSource`, `maxTasksPerWorker`;
- `pendingVolumeCount`, `queuedVolumeCount`, `activeVolumeCount`: распределение backlog по volume;
- `maxOpsPerDrain`, `maxDirsPerDrain`, `maxDrainMs`, `drainIntervalMs`, `fastDrainPending`, `fastDrainIntervalMs`;
- `deletedBytes`, `deletedFiles`, `deletedDirs`: накопительные счетчики реального удаления;
- `missingFiles`, `missingDirs`: накопительные счетчики задач, где путь уже отсутствовал к моменту физического удаления;
- `missingDirIndexEnqueues`: сколько missing hour-dir было отправлено в `IndexMutationQueue` как tombstone;
- `missingDirIndexErrors`: ошибки отправки missing hour-dir tombstone;
- `missingDirIndexSkipped`: missing dirs, которые не похожи на archive hour-dir под известным volume root;
- `skippedCompleted`, `completedCacheSize`: сколько повторных задач было отброшено bounded cache уже завершенных delete paths;
- `stale=true`, `error=timeout`: `DeleteQueue.stats` не успел пройти через GenServer и вернул последний сохраненный snapshot;
- `failures`: накопительный счетчик ошибок удаления.

Быстрая интерпретация:

- `pending > 0`, но `activeDeletes = 0`: удаление не стартует или воркеры заблокированы;
- `activeDeletes << maxWorkers` и `pendingVolumeCount < maxWorkers`: planner нашел работу не на всех volume, параллелизм не заполнен;
- `pendingVolumeCount >= maxWorkers` и `activeDeletes = maxWorkers`: очередь насыщена и реально работает;
- `deletedBytes/deletedFiles/deletedDirs` не растут между samples при ненулевом `pending`: физическое удаление не прогрессирует;
- `missingFiles/missingDirs` быстро растут: очередь чистит stale backlog, где индекс/catalog уже поставил удаление, но путь был удален раньше;
- при росте `missingDirs` должен расти `missingDirIndexEnqueues`, а `missingDirIndexErrors` должен оставаться `0`;
- `skippedCompleted` растет: planner или старый backlog повторно ставит exact path, который queue уже удаляла или видела missing в пределах TTL;
- `failures` растет: нужно смотреть права, missing paths, filesystem errors или зависание `rm_rf`;
- `planner.status = "paused"` с `reason = "delete_backlog"` допустим, только если `DeleteQueue` при этом активно сокращает backlog.

### IndexMutationQueue и CameraIndex

По `retentionRpc.samples[].indexMutationQueue` проверяем, применяет ли async index writer логические изменения,
которые planner уже поставил:

- `pending`: сколько camera-level mutation сейчас ожидает flush;
- `flushes`, `failures`: накопительные счетчики flush-проходов и ошибок;
- `appliedMutations`: сколько camera-level mutations успешно применено;
- `upsertedHours`: сколько hour-key было upsert-нуто через retention index writer;
- `addedHours`: сколько hour-key были новыми для writer index при upsert;
- `updatedHours`: сколько hour-key уже были в writer index и были обновлены;
- `deletedHours`: сколько hour-key было tombstone/delete;
- `netHoursDelta`: накопительно `addedHours - deletedHours`.

`addedHours/updatedHours` считаются по состоянию writer index, который уже загружается при записи.
Это намеренно не делает дополнительный full merge всех `.camera_index.*` на hot path.

По `retentionRpc.samples[].archiveIndexQueue` проверяем ingest-side запись новых hour-folder в
`CameraIndex`:

- `catalogAddedHours`: сколько hour-key были впервые добавлены в durable `CameraIndex`;
- `catalogUpdatedHours`: сколько уже существующих hour-key были обновлены новым segment summary;
- `catalogUpsertedHours`: сумма add/update, примененная catalog writer'ами.

Это основной cheap-счетчик для вопроса “сколько новых папок добавляет запись”. Он считается
в момент `CameraIndex.upsert_hours_with_stats`, без скана всех `.camera_index.*`.

По `retentionRpc.samples[].cameraIndex` проверяем общий размер логического архива:

- `source`: сейчас `volume_index_summaries`;
- `status`: `ok`, `partial` или `unavailable`;
- `loadedVolumes`, `missingVolumes`, `errorVolumes`;
- `cameraCount`;
- `totalHours`: сколько hour-folder суммарно числится в индексах;
- `totalSegments`;
- `retentionPendingHours`.

`cameraIndex.totalHours` считается дешево через `VolumeIndex` summaries. Это не заменяет аварийный
полный audit, но подходит для динамики: если planner ставит тысячи `deletedDirs`, а
`indexMutationQueue.deletedHours` и `cameraIndex.totalHours` не двигаются, значит логическое удаление
из индексов не успевает или не применяется.

В `summary` дополнительно попадают:

- `retentionDeletePendingMax`;
- `retentionDeleteFailuresMax`;
- `retentionPlannerTotalMsMax`;
- `retentionPlannerArchiveMsMax`;
- `retentionDeleteBytesDelta`;
- `retentionDeleteFilesDelta`;
- `retentionDeleteDirsDelta`.
- `retentionDeleteMissingFilesDelta`;
- `retentionDeleteMissingDirsDelta`;
- `retentionDeleteSkippedCompletedDelta`;
- `retentionDeleteCompletedCacheSizeMax`.
- `retentionDeleteStatsStaleCount`;
- `retentionDeleteStatsErrorCount`;
- `retentionDeleteMissingDirIndexEnqueuesDelta`;
- `retentionDeleteMissingDirIndexErrorsDelta`;
- `retentionDeleteMissingDirIndexSkippedDelta`;
- `retentionIndexAddedHoursDelta`;
- `retentionIndexUpdatedHoursDelta`;
- `retentionIndexDeletedHoursDelta`;
- `retentionIndexNetHoursDelta`;
- `archiveCatalogAddedHoursDelta`;
- `archiveCatalogUpdatedHoursDelta`;
- `archiveCatalogUpsertedHoursDelta`;
- `retentionCameraIndexTotalHoursFinal`;
- `retentionCameraIndexTotalHoursDelta`.

Эти поля нужны, чтобы сравнивать билды по реальному backlog/progress retention,
а не только по dashboard snapshot. Если нужен только внешний HTTP/API benchmark,
запускай с `--skip-retention-rpc`.

Основная проверка для проблем вроде "ничего не удаляется":

- `retentionDeleteBytesDelta` должен быть сопоставим с объемом входящего архива за тот же период, если диски уже около retention-порога;
- `retentionDeleteFilesDelta` или `retentionDeleteDirsDelta` должны расти между samples при ненулевом backlog;
- если очищается старый архив без byte-size в hour index, `retentionDeleteBytesDelta` может быть занижен; тогда смотри `retentionDeleteDirsDelta` и изменение `df`;
- `retentionDeletePendingMax` сам по себе не ошибка: он плох только вместе с нулевым или слишком маленьким прогрессом `deleted*`;
- `planner.archive.deletedBytes` показывает, сколько planner поставил на удаление/учел в проходе, а `deleteQueue.deletedBytes` показывает, сколько реально физически удалено;
- если `planner.archive.deletedBytes` растет, а `deleteQueue.deletedBytes` нет, проблема в физической очереди удаления;
- если `planner.archive.deletedBytes` не растет, а диски полные, проблема в планировании retention, cursor/budget или правилах выбора кандидатов.

Минимальный срез для сравнения двух отчетов:

```bash
jq '.summary | {
  buildId,
  retentionDeletePendingMax,
  retentionDeleteFailuresMax,
  retentionPlannerTotalMsMax,
  retentionPlannerArchiveMsMax,
  retentionDeleteBytesDelta,
  retentionDeleteFilesDelta,
  retentionDeleteDirsDelta,
  retentionIndexAddedHoursDelta,
  retentionIndexDeletedHoursDelta,
  retentionIndexNetHoursDelta,
  retentionCameraIndexTotalHoursFinal,
  retentionCameraIndexTotalHoursDelta
}' /var/lib/sesame-dvr/benchmarks/report.json
```

Retention-only итог с полезными дельтами:

```bash
jq '
  .summary as $s |
  {
    buildId: $s.buildId,
    commitSha: $s.commitSha,
    samples: (.retentionRpc.samples | length),
    plannerMsMax: $s.retentionPlannerTotalMsMax,
    plannerArchiveMsMax: $s.retentionPlannerArchiveMsMax,
    pendingMax: $s.retentionDeletePendingMax,
    failuresMax: $s.retentionDeleteFailuresMax,
    deletedGBDelta: (($s.retentionDeleteBytesDelta // 0) / 1024 / 1024 / 1024),
    deletedFilesDelta: $s.retentionDeleteFilesDelta,
    deletedDirsDelta: $s.retentionDeleteDirsDelta,
    missingFilesDelta: $s.retentionDeleteMissingFilesDelta,
    missingDirsDelta: $s.retentionDeleteMissingDirsDelta,
    missingDirIndexEnqueuesDelta: $s.retentionDeleteMissingDirIndexEnqueuesDelta,
    missingDirIndexErrorsDelta: $s.retentionDeleteMissingDirIndexErrorsDelta,
    missingDirIndexSkippedDelta: $s.retentionDeleteMissingDirIndexSkippedDelta,
    skippedCompletedDelta: $s.retentionDeleteSkippedCompletedDelta,
    indexAddedHoursDelta: $s.retentionIndexAddedHoursDelta,
    indexUpdatedHoursDelta: $s.retentionIndexUpdatedHoursDelta,
    indexDeletedHoursDelta: $s.retentionIndexDeletedHoursDelta,
    indexNetHoursDelta: $s.retentionIndexNetHoursDelta,
    archiveCatalogAddedHoursDelta: $s.archiveCatalogAddedHoursDelta,
    archiveCatalogUpdatedHoursDelta: $s.archiveCatalogUpdatedHoursDelta,
    archiveCatalogUpsertedHoursDelta: $s.archiveCatalogUpsertedHoursDelta,
    cameraIndexTotalHoursFinal: $s.retentionCameraIndexTotalHoursFinal,
    cameraIndexTotalHoursDelta: $s.retentionCameraIndexTotalHoursDelta
  }
' /var/lib/sesame-dvr/benchmarks/report.json
```

Поминутная динамика retention:

```bash
jq '.retentionRpc.samples[] | {
  t: .capturedAt,
  planner: .planner.status,
  reason: (.planner.reason // .planner.catchupReason),
  totalMs: .planner.totalMs,
  archiveMs: .planner.archiveMs,
  pending: .deleteQueue.pending,
  queued: .deleteQueue.queuedDeletes,
  active: .deleteQueue.activeDeletes,
  activeTasks: .deleteQueue.activeDeleteTasks,
  workers: .deleteQueue.maxWorkers,
  pendingVolumes: .deleteQueue.pendingVolumeCount,
  deletedBytes: .deleteQueue.deletedBytes,
  deletedFiles: .deleteQueue.deletedFiles,
  deletedDirs: .deleteQueue.deletedDirs,
  missingFiles: .deleteQueue.missingFiles,
  missingDirs: .deleteQueue.missingDirs,
  missingDirIndexEnqueues: .deleteQueue.missingDirIndexEnqueues,
  missingDirIndexErrors: .deleteQueue.missingDirIndexErrors,
  missingDirIndexSkipped: .deleteQueue.missingDirIndexSkipped,
  skippedCompleted: .deleteQueue.skippedCompleted,
  completedCacheSize: .deleteQueue.completedCacheSize,
  indexAddedHours: .indexMutationQueue.addedHours,
  indexUpdatedHours: .indexMutationQueue.updatedHours,
  indexDeletedHours: .indexMutationQueue.deletedHours,
  indexNetHoursDelta: .indexMutationQueue.netHoursDelta,
  archiveCatalogAddedHours: .archiveIndexQueue.catalogAddedHours,
  archiveCatalogUpdatedHours: .archiveIndexQueue.catalogUpdatedHours,
  archiveCatalogUpsertedHours: .archiveIndexQueue.catalogUpsertedHours,
  cameraIndexTotalHours: .cameraIndex.totalHours,
  failures: .deleteQueue.failures
}' /var/lib/sesame-dvr/benchmarks/report.json
```

Поминутная динамика с дельтами физического удаления:

```bash
jq '
  (.retentionRpc.samples // []) as $samples |
  [range(0; $samples | length) as $i |
    ($samples[$i]) as $s |
    (if $i == 0 then null else $samples[$i - 1] end) as $p |
    {
      n: $i,
      t: $s.capturedAt,
      plannerStatus: $s.planner.status,
      plannerReason: ($s.planner.reason // $s.planner.catchupReason),
      plannerMs: $s.planner.totalMs,
      archiveMs: $s.planner.archiveMs,
      plannerDeletedGBThisPass: (($s.planner.archive.deletedBytes // 0) / 1024 / 1024 / 1024),
      processedCameras: $s.planner.archive.processedCameras,
      totalCameras: $s.planner.archive.totalCameras,
      nextCameraCursor: $s.planner.archive.nextCameraCursor,
      queuePending: $s.deleteQueue.pending,
      queueActive: $s.deleteQueue.activeDeletes,
      queueWorkers: $s.deleteQueue.maxWorkers,
      queueVolumes: $s.deleteQueue.pendingVolumeCount,
      queueDeletedGBDelta: (
        if $p == null then null
        else (($s.deleteQueue.deletedBytes // 0) - ($p.deleteQueue.deletedBytes // 0)) / 1024 / 1024 / 1024
        end
      ),
      queueDeletedFilesDelta: (
        if $p == null then null
        else (($s.deleteQueue.deletedFiles // 0) - ($p.deleteQueue.deletedFiles // 0))
        end
      ),
      queueDeletedDirsDelta: (
        if $p == null then null
        else (($s.deleteQueue.deletedDirs // 0) - ($p.deleteQueue.deletedDirs // 0))
        end
      ),
      queueMissingFilesDelta: (
        if $p == null then null
        else (($s.deleteQueue.missingFiles // 0) - ($p.deleteQueue.missingFiles // 0))
        end
      ),
      queueMissingDirsDelta: (
        if $p == null then null
        else (($s.deleteQueue.missingDirs // 0) - ($p.deleteQueue.missingDirs // 0))
        end
      ),
      queueSkippedCompletedDelta: (
        if $p == null then null
        else (($s.deleteQueue.skippedCompleted // 0) - ($p.deleteQueue.skippedCompleted // 0))
        end
      ),
      queueFailures: $s.deleteQueue.failures
    }
  ]' /var/lib/sesame-dvr/benchmarks/report.json
```

Диагностика "planner ставит, DeleteQueue не удаляет":

```bash
jq '
  .retentionRpc.samples
  | to_entries[]
  | {
      n: .key,
      t: .value.capturedAt,
      plannerStatus: .value.planner.status,
      plannerReason: (.value.planner.reason // .value.planner.catchupReason),
      plannerDeletedGB: ((.value.planner.archive.deletedBytes // 0) / 1024 / 1024 / 1024),
      queuePending: .value.deleteQueue.pending,
      queueActive: .value.deleteQueue.activeDeletes,
      queueWorkers: .value.deleteQueue.maxWorkers,
      queueVolumes: .value.deleteQueue.pendingVolumeCount,
      queueDeletedGB: ((.value.deleteQueue.deletedBytes // 0) / 1024 / 1024 / 1024),
      queueDeletedFiles: .value.deleteQueue.deletedFiles,
      queueDeletedDirs: .value.deleteQueue.deletedDirs,
      queueFailures: .value.deleteQueue.failures
    }
' /var/lib/sesame-dvr/benchmarks/report.json
```

Если нужно проверить только живой VM без запуска полного benchmark-скрипта:

```bash
ssh root@license.sesameware.com \
  "ssh root@sesamedvr-node1.apsny.camera \
    \"/opt/sesame-dvr/current/bin/sesame_dvr rpc '%{
      planner: SesameDvr.Retention.Scheduler.metrics(5000),
      deleteQueue: SesameDvr.Retention.DeleteQueue.stats(5000)
    } |> Jason.encode!() |> IO.puts()'\""
```

Расширенный live-срез `DeleteQueue` с типами задач и разбивкой pending по volume.
Используй его для разовой диагностики, когда нужно понять, что именно держит
очередь. Не запускай его частым циклом: `:sys.get_state/1` копирует состояние
GenServer-процесса.

```bash
ssh -o BatchMode=yes root@license.sesameware.com \
  "ssh -o BatchMode=yes root@sesamedvr-node1.apsny.camera \
    \"/opt/sesame-dvr/current/bin/sesame_dvr rpc '
      state = :sys.get_state(SesameDvr.Retention.DeleteQueue)
      pending = Map.values(state.tasks)

      inflight =
        state.inflight
        |> Map.values()
        |> Enum.flat_map(fn {tasks, _monitor} -> tasks end)

      task_key = fn task -> {Map.get(task, :type), Map.get(task, :path)} end
      task_type = fn task -> task |> Map.get(:type, :unknown) |> to_string() end

      type_counts = fn tasks ->
        Enum.frequencies_by(tasks, task_type)
      end

      pending_volume = fn task ->
        state.task_volumes
        |> Map.get(task_key.(task), {:path, Path.dirname(Map.get(task, :path) || inspect(:root))})
        |> inspect()
      end

      top_pending_volumes =
        pending
        |> Enum.frequencies_by(pending_volume)
        |> Enum.sort_by(fn {_volume, count} -> -count end)
        |> Enum.take(20)
        |> Enum.map(fn {volume, count} -> %{volume: volume, count: count} end)

      %{
        planner: SesameDvr.Retention.Scheduler.metrics(5000),
        deleteQueue: SesameDvr.Retention.DeleteQueue.stats(5000),
        pendingTasks: length(pending),
        pendingTypes: type_counts.(pending),
        inflightTasks: length(inflight),
        inflightTypes: type_counts.(inflight),
        topPendingVolumes: top_pending_volumes
      }
      |> Jason.encode!()
      |> IO.puts()
    '\""
```

В этом срезе:

- `pendingTypes.dir/file` показывает, забита очередь целыми hour-dir или отдельными segment-файлами;
- `inflightTypes.dir/file` показывает, какие задачи реально сейчас исполняются воркерами;
- `topPendingVolumes` показывает перекос backlog по дискам;
- `deleteQueue.activeDeletes = 0` при ненулевом `pendingTasks` означает, что проблема уже не в planner, а в запуске/диспетчеризации физического удаления.

## Запуск Через Node1

```bash
ssh root@license.sesameware.com \
  "ssh root@sesamedvr-node1.apsny.camera 'bash -s -- \
    --camera sukhum_svalka \
    --start 2026-05-31T12:00:00Z \
    --end 2026-05-31T13:00:00Z \
    --status-samples 6 \
    --status-interval 30 \
    --api-repeats 5'" \
  < scripts/sesame-dvr-build-benchmark.sh
```

Подробное описание флагов также есть в `docs/build-benchmark-tool.ru.md`.
