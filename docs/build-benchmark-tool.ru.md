# Инструмент сравнения билдов на живом Sesame DVR

Скрипт:

```bash
scripts/sesame-dvr-build-benchmark.sh
```

Он фиксирует один воспроизводимый срез состояния билда:

- `buildId`, `commitSha`, protected/runtime metadata;
- несколько samples `/api/system/status`;
- прямые RPC samples Retention planner, `DeleteQueue` и `IndexMutationQueue`;
- latency основных API: `/api/system/status`, `/api/system/ingest_profile`, `/api/system/history`, `/api/streams`;
- media endpoints для выбранной камеры: live HLS, archive HLS, motion map, motion HLS, timelapse HLS, MP4 export, WHEP dummy request;
- direct catalog/hour-index lookup через release RPC;
- CPU сервиса через `pidstat`;
- итоговую summary в JSON.

## Запуск на node1 через jump host

```bash
OUT="/var/lib/sesame-dvr/benchmarks/build-benchmark-$(date -u +%Y%m%dT%H%M%SZ).json"

ssh root@isdn.sesameware.com \
  "ssh -T root@sesamedvr-node1.apsny.camera 'bash -s -- \
    --camera sukhum_svalka \
    --start 2026-05-31T12:00:00Z \
    --end 2026-05-31T13:00:00Z \
    --status-samples 6 \
    --status-interval 30 \
    --api-repeats 5 \
    --output-file $OUT \
    --ssh-safe'" \
  < scripts/sesame-dvr-build-benchmark.sh

ssh root@isdn.sesameware.com \
  "ssh root@sesamedvr-node1.apsny.camera 'cat $OUT.done; echo; cat ${OUT%.json}.summary.txt'"
```

По умолчанию отчет сохраняется на сервере в:

```text
/var/lib/sesame-dvr/benchmarks/
```

Для сравнения билдов важно использовать одинаковые `--camera`, `--start`, `--end`,
`--api-repeats`, `--cpu-samples` и `--status-samples`.

`--ssh-safe` нужен для длинных запусков через jump host. Он заранее фиксирует
путь отчёта, переводит stdout/stderr benchmark в серверный log
`${OUT%.json}.log`, пишет `${OUT%.json}.summary.txt` и `$OUT.done`. Это защищает
от повторяющейся ситуации, когда JSON уже готов на node, но локальный вложенный
SSH продолжает висеть из-за открытого transport/stdout. Если сессия была
прервана снаружи, проверяй `$OUT.done`: `exitCode=0` означает, что отчёт валиден.

## Быстрый запуск после обновления

```bash
OUT="/var/lib/sesame-dvr/benchmarks/quick-benchmark-$(date -u +%Y%m%dT%H%M%SZ).json"

ssh root@isdn.sesameware.com \
  "ssh -T root@sesamedvr-node1.apsny.camera 'bash -s -- \
    --camera sukhum_svalka \
    --start 2026-05-31T12:00:00Z \
    --end 2026-05-31T13:00:00Z \
    --output-file $OUT \
    --ssh-safe'" \
  < scripts/sesame-dvr-build-benchmark.sh
```

## Сравнение двух JSON-отчетов

```bash
jq '.summary' /var/lib/sesame-dvr/benchmarks/*.json
```

Пример полей, на которые стоит смотреть:

- `summary.finalStreams.archiveWriting`;
- `summary.finalMemory.memUsedPct`;
- `summary.finalMemory.ingestNativeRssGB`;
- `summary.finalRetention.deleteFailures`;
- `summary.finalRetention.indexFailures`;
- `summary.retentionDeletePendingMax`;
- `summary.retentionPlannerTotalMsMax`;
- `summary.retentionPlannerArchiveMsMax`;
- `summary.retentionDeleteBytesDelta`;
- `summary.retentionDeleteFilesDelta`;
- `summary.retentionDeleteDirsDelta`;
- `summary.maxApiSeconds`;
- `summary.maxMediaSeconds`;
- `summary.directLookupAvgMs`;
- `summary.hostCpuPercentAvg`.

## Примечания

- `timelapse_hls` может вернуть `404 Timelapse is empty`, если в выбранном диапазоне еще нет собранного timelapse-сегмента. Это не равно crash endpoint.
- `whep_dummy` отправляет минимальный невалидный SDP и обычно получает `400`; это проверка доступности WHEP endpoint, а не полноценная WebRTC playback-сессия.
- MP4 export реально запускает export и скачивает файл, поэтому этот probe дороже обычных playlist-запросов.
- Retention RPC samples снимаются рядом с `/api/system/status` samples и не ждут отдельный интервал.
  Они нужны, чтобы видеть реальный `Scheduler.metrics`, `DeleteQueue.stats`, активные delete tasks,
  backlog, failures и дельты удалённых файлов/директорий/байт даже если dashboard snapshot кэширован
  или HTTP status не успел получить queue stats за короткий timeout.
  Если нужен только внешний API benchmark, используй `--skip-retention-rpc`.
