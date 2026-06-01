# Sesame DVR build benchmark

Скрипт:

```bash
scripts/sesame-dvr-build-benchmark.sh
```

Он снимает сопоставимый JSON-срез живого сервера:

- version/build metadata;
- `/api/system/status` samples;
- прямые RPC samples Retention planner, `DeleteQueue` и `IndexMutationQueue`;
- latency основных API;
- media probes для выбранной камеры;
- direct archive lookup через release RPC;
- CPU сервиса через `pidstat`;
- итоговый `summary`.

## Retention/Delete Метрики

Retention RPC samples пишутся в поле `retentionRpc.samples[]`.
Они снимаются рядом с `/api/system/status` samples, без отдельного ожидания между сериями.

Каждый sample содержит:

- `planner`: результат `SesameDvr.Retention.Scheduler.metrics(5000)`;
- `deleteQueue`: результат `SesameDvr.Retention.DeleteQueue.stats(5000)`;
- `indexMutationQueue`: результат `SesameDvr.Retention.IndexMutationQueue.stats(5000)`;
- `processes.scheduler`, `processes.deleteQueue`, `processes.indexMutationQueue`: краткий `process_info` по очередям.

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
- `failures`: накопительный счетчик ошибок удаления.

Быстрая интерпретация:

- `pending > 0`, но `activeDeletes = 0`: удаление не стартует или воркеры заблокированы;
- `activeDeletes << maxWorkers` и `pendingVolumeCount < maxWorkers`: planner нашел работу не на всех volume, параллелизм не заполнен;
- `pendingVolumeCount >= maxWorkers` и `activeDeletes = maxWorkers`: очередь насыщена и реально работает;
- `deletedBytes/deletedFiles/deletedDirs` не растут между samples при ненулевом `pending`: физическое удаление не прогрессирует;
- `failures` растет: нужно смотреть права, missing paths, filesystem errors или зависание `rm_rf`;
- `planner.status = "paused"` с `reason = "delete_backlog"` допустим, только если `DeleteQueue` при этом активно сокращает backlog.

В `summary` дополнительно попадают:

- `retentionDeletePendingMax`;
- `retentionDeleteFailuresMax`;
- `retentionPlannerTotalMsMax`;
- `retentionPlannerArchiveMsMax`;
- `retentionDeleteBytesDelta`;
- `retentionDeleteFilesDelta`;
- `retentionDeleteDirsDelta`.

Эти поля нужны, чтобы сравнивать билды по реальному backlog/progress retention,
а не только по dashboard snapshot. Если нужен только внешний HTTP/API benchmark,
запускай с `--skip-retention-rpc`.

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
  retentionDeleteDirsDelta
}' /var/lib/sesame-dvr/benchmarks/report.json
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
  failures: .deleteQueue.failures
}' /var/lib/sesame-dvr/benchmarks/report.json
```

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
