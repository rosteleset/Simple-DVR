# `SesameDvr.Ingest.FFmpegNifProducer`

Файл: `lib/sesame_dvr/ingest/ffmpeg_nif_producer.ex`

Implementation `SesameDvr.Ingest.Producer` для native FFmpeg ingest через
`SesameDvr.Native.FFmpegIngest`. Модуль проверяет license/лимиты, собирает opts
для native writer, выбирает archive output mode, передаёт broker/commit pids,
управляет stop/request_stop и отдаёт runtime diagnostics runner-у.

## Behaviour implementation

### `name()`

Параметры: нет.

Возвращает canonical producer name `"ffmpeg_nif"`.

### `log_source()`

Параметры: нет.

Возвращает source label `"ffmpeg_nif"` для логов.

### `start(config, camera, start_unix)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `start_unix` - unix-время старта в секундах.

Проверяет license feature `ffmpeg_nif`/`ffmpeg_ingest`, stream limit и
доступность native NIF. Затем строит output/source/metadata source/ingest opts,
вызывает `FFmpegIngest.start/1` и возвращает producer handle с native `ref`,
camera/source metadata, compact args и временем старта.

### `stop(handle, timeout_ms, signal_poll_ms)`

Параметры:

- `handle` - producer handle map, `nil` или другое значение.
- `timeout_ms` - timeout остановки native ingest.
- `signal_poll_ms` - legacy/contract параметр, в этом producer не используется.

Для handle с `ref` вызывает `FFmpegIngest.stop/2`. Если в handle есть
`committer_pid`/`committer_module`, дополнительно останавливает committer.
Комбинирует ошибки native stop и committer stop. `nil` и неизвестные handles
считает уже остановленными.

### `request_stop(handle)`

Параметры:

- `handle` - producer handle map, `nil` или другое значение.

Быстро просит native ingest остановиться через `FFmpegIngest.request_stop/1`.
Используется для двухфазной bulk stop/update остановки без ожидания полного join.

### `alive?(handle)`

Параметры:

- `handle` - producer handle map, `nil` или другое значение.

Возвращает true, если native ingest `ref` ещё жив и, если committer требуется,
его process также жив.

### `failure_reason(handle)`

Параметры:

- `handle` - producer handle map, `nil` или другое значение.

Возвращает failure reason native ingest или `"archive_committer_not_running"`,
если committer pid умер. Для неизвестного handle возвращает `nil`.

### `runtime_info(handle)`

Параметры:

- `handle` - producer handle map, `nil` или другое значение.

Для валидного handle делегирует в `runtime_info/2` с `persist_metadata: true`.
Для пустого/невалидного handle возвращает пустую runtime info map с nil/empty
значениями.

### `runtime_info(handle, opts)`

Параметры:

- `handle` - producer handle map.
- `opts` - keyword options, сейчас используется `:persist_metadata`.

Читает native ingest stats, опционально сохраняет runtime media metadata в
`FFprobeStore`, и возвращает map для `RuntimeState`: compact args, native thread
id/name, committer status, metadata persist result и raw ingest stats.

## Native lifecycle helpers

### `ingest_alive?(ref)`

Параметры:

- `ref` - native ingest reference.

Безопасно вызывает `FFmpegIngest.alive?/1`; любые exceptions трактует как false.

### `native_failure_reason(ref)`

Параметры:

- `ref` - native ingest reference.

Читает `FFmpegIngest.status/1` и возвращает непустую binary reason из
`{:failed, reason}`. Ошибки/exit подавляет и возвращает `nil`.

### `committer_alive_or_not_required?(pid)`

Параметры:

- `pid` - committer process pid или другое значение.

Если передан pid, проверяет `Process.alive?/1`; иначе считает committer не
обязательным и возвращает true.

### `committer_failure_reason(pid)`

Параметры:

- `pid` - committer process pid или другое значение.

Для умершего pid возвращает `"archive_committer_not_running"`, для живого или
отсутствующего committer - `nil`.

### `start_native_unavailable(config, camera, start_unix)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `start_unix` - unix-время старта.

Возвращает `{:error, :ffmpeg_nif_unavailable}`. Используется, когда native
backend недоступен.

### `native_available?()`

Параметры: нет.

Проверяет override `:ffmpeg_ingest_available?` в app env или вызывает
`FFmpegIngest.available?/0`. Exceptions и exits трактует как недоступность.

### `require_stream_capacity(config)`

Параметры:

- `config` - `%SesameDvr.Config{}`.

Считает текущие running камеры с producer `"ffmpeg_nif"` и проверяет license
limit `"maxStreams"`.

## Native ingest options

### `ingest_opts(config, camera, source, output, init_filename)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `source` - effective ingest source URL.
- `output` - output map с `:playlist_path`, `:segment_pattern`, `:output_mode`.
- `init_filename` - init segment filename marker для native writer.

Собирает полный opts map для `FFmpegIngest.start/1`: camera/source, segment
duration, RTSP transport, audio options, WebRTC fast start, direct archive repair
mode, output mode, archive target plan JSON, target broker pid и commit queue pid.

### `effective_segment_duration(config, camera, source)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `source` - effective source URL.

Возвращает `config.segment_duration`. Параметры камеры/source оставлены для
будущих per-camera/per-source override rules.

### `effective_output_mode(camera, source, default_mode)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `source` - effective source URL.
- `default_mode` - mode из output map.

Корректирует archive output mode: static image без архива переводит в
`"static_image_live"`, выключенный archive для direct mode переводит в live
buffer, затем применяет env override через `archive_output_mode/1`.

### `archive_output_mode(default_mode)`

Параметры:

- `default_mode` - output mode до env override.

Для direct/live-buffer modes учитывает `SESAME_DVR_DISABLE_ARCHIVE_WRITES` и
`SESAME_DVR_INGEST_ARCHIVE_OUTPUT_MODE`. Для остальных modes возвращает исходное
значение.

### `normalize_archive_output_mode(value, default_mode)`

Параметры:

- `value` - raw env value.
- `default_mode` - fallback output mode.

Нормализует env-строки `discard/disabled/no_archive`, `temp/tmp/temp_only` и
`direct/default/live_buffer` в internal output modes. Неизвестные значения
игнорирует и возвращает default.

### `env_truthy?(value)`

Параметры:

- `value` - env value.

Возвращает false для пустой строки, `0`, `false`, `no`, `off`; любую другую
непустую строку считает true. Non-binary значения false.

### `effective_rtsp_transport(source)`

Параметры:

- `source` - effective source URL.

Для RTSP/RTSPS sources читает `SESAME_DVR_FFMPEG_NIF_RTSP_TRANSPORT` и
разрешает только `tcp`/`udp`. Для не-RTSP sources возвращает default `tcp`.

### `normalize_rtsp_transport(value)`

Параметры:

- `value` - raw env value.

Trim/lowercase нормализация RTSP transport. Разрешает `udp` или `tcp`, иначе
возвращает default `tcp`.

### `ingest_source(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Для push camera строит pull URL через `PushEndpoint.pull_url/2`; для обычной
камеры возвращает `camera.source`.

### `metadata_source(camera, ingest_source)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.
- `ingest_source` - effective source URL.

Возвращает исходный `camera.source`, если он есть, иначе effective ingest source.
Это source key, под которым runtime metadata попадёт в `FFprobeStore`.

### `producer_output(config, camera)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает direct archive output contract: marker paths
`"archive_fmp4_direct"` и output mode `"archive_fmp4_direct"`.

### `copy_audio?(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает false, если у камеры `disable_audio: true`; иначе true.

### `audio_codec(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает `"none"` при disabled audio, `"aac"` при явном `audio_codec: "aac"`,
иначе `"copy"`.

### `rtsp_source?(source)`

Параметры:

- `source` - source URL или другое значение.

Возвращает true для строк, начинающихся с `rtsp://` или `rtsps://` без учёта
регистра.

## Archive target/commit routing

### `archive_target_pid(output_mode, camera)`

Параметры:

- `output_mode` - effective output mode.
- `camera` - `%SesameDvr.Config.Camera{}`.

Для discard mode возвращает `nil`. Для остальных archive modes возвращает pid
`ArchiveTargetBroker` по имени камеры.

### `archive_target_plan_json(config, camera, output_mode)`

Параметры:

- `config` - `%SesameDvr.Config{}`.
- `camera` - `%SesameDvr.Config.Camera{}`.
- `output_mode` - effective output mode.

Строит target plan через `ArchiveTargetPlan.build/3` и кодирует его в JSON для
native side. Ошибки/exit дают пустую строку.

### `archive_commit_pid(output_mode, camera)`

Параметры:

- `output_mode` - effective output mode.
- `camera` - `%SesameDvr.Config.Camera{}`.

Для discard и temp-only modes возвращает `nil`, потому что commit в архив не
нужен. Для остальных modes возвращает pid `ArchiveCommitQueue` по камере.

### `stop_archive_committer(module, pid)`

Параметры:

- `module` - committer module atom.
- `pid` - committer process pid.

Если module/pid валидны, вызывает `module.stop(pid)`. Иначе возвращает `:ok`.

### `committer_running?(pid)`

Параметры:

- `pid` - committer process pid или другое значение.

Возвращает `Process.alive?/1` для pid, иначе false.

## Runtime metadata and stats

### `ingest_stats(ref)`

Параметры:

- `ref` - native ingest reference.

Безопасно читает `FFmpegIngest.stats/1`. Exceptions/exits возвращают пустой map.

### `persist_runtime_metadata(stats, handle)`

Параметры:

- `stats` - native stats map.
- `handle` - producer handle map.

Если stats содержит metadata со streams, а handle содержит camera name и source,
передаёт runtime metadata в `FFprobeStore.put_runtime_metadata/3`. Ошибки
возвращают `:unavailable`.

## Compact diagnostics

### `compact_args(opts)`

Параметры:

- `opts` - opts map, переданный native ingest.

Формирует безопасный compact command-like список для UI/logs: output mode,
redacted source, segment duration/HLS time, RTSP transport, audio codec и
archive target/HLS paths. Credentials в source маскируются через `LogRedactor`.

### `compact_rtsp_transport_args(opts)`

Параметры:

- `opts` - native ingest opts map.

Для RTSP sources добавляет `["--rtsp-transport", transport]`; для остальных
возвращает пустой список.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
