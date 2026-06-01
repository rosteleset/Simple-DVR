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
