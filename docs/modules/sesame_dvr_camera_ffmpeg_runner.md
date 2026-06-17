# `SesameDvr.Camera.FFmpegRunner`

Файл: `lib/sesame_dvr/camera/ffmpeg_runner.ex`

GenServer lifecycle runner одного ingest producer-а камеры. Он не реализует
сам FFmpeg loop, а управляет выбранным producer module: стартует, останавливает,
рестартует с backoff/jitter, публикует runtime status, собирает logs, держит
start-gate slot до появления входных пакетов и восстанавливает producer при
health check.

## Публичные функции

### `child_spec(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Возвращает child spec worker-а для dynamic/per-camera supervisor. `id` включает
имя камеры, restart policy - `:permanent`, shutdown timeout - 15s.

### `start_link(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Стартует runner GenServer под registry/name key из
`Names.ffmpeg_runner(camera.name)`. Включает `hibernate_after`, чтобы idle
runner освобождал heap.

### `status(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Ищет runner в `SesameDvr.Registry` и синхронно запрашивает `:status`. Возвращает
`{:ok, status}` или `{:error, :not_found | reason}`.

### `restart(camera_name, reason)`

Параметры:

- `camera_name` - technical camera name.
- `reason` - причина ручного/внешнего restart request.

Отправляет runner-у cast `{:restart, reason}`. Если runner не найден,
возвращает `{:error, :not_found}`.

### `request_stop(camera_name)`

Параметры:

- `camera_name` - technical camera name.

Отправляет runner-у быстрый stop request без ожидания фактического join native
thread. Используется bulk stop/update path.

## GenServer callbacks

### `init(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Включает trap exits/full sweep policy, читает текущий config, вычисляет
`recording_enabled`, выбирает producer module и, если запись разрешена, ставит
первичный `:start_ffmpeg` с deterministic startup jitter. Публикует начальный
runtime status.

### `handle_call(:status, from, state)`

Параметры:

- `from` - caller metadata.
- `state` - current runner state.

Строит `runtime_status/1`, обновляет `RuntimeState` и отвечает caller-у.

### `handle_info(message, state)`

Параметры:

- `message` - одно из runtime сообщений runner-а.
- `state` - current runner state.

Обрабатывает:

- `:start_ffmpeg` - запускает producer через start-gate.
- `{:ffmpeg_start_gate_granted, ref}` - продолжает старт после получения slot.
- `{:ffmpeg_start_gate_release_check, ref}` - периодически проверяет, можно ли
  отпустить start gate.
- `:health_check` - refresh config/runtime state, recovery и metadata persist.
- `{port, {:data, data}}` - добавляет output producer-а в `FFmpegLogStore`.
- `{port, {:exit_status, status}}` и `{:EXIT, port, reason}` - запускает
  restart после выхода port/producer.
- dropped alias/unknown messages - игнорирует.

### `handle_cast(message, state)`

Параметры:

- `message` - cast-команда runner-а.
- `state` - current runner state.

Обрабатывает:

- `{:restart, reason}` - останавливает текущий producer и запускает новый, если
  runtime всё ещё enabled.
- `:request_stop` - снимает start gate, отменяет restart timer, просит producer
  остановиться и переводит state в stopping/stopped intent.

### `terminate(reason, state)`

Параметры:

- `reason` - причина завершения GenServer.
- `state` - current runner state.

Освобождает start gate, останавливает producer, чистит status в
`RuntimeState`.

## Start/restart flow

### `maybe_start_ffmpeg(state, start_slot)`

Параметры:

- `state` - current runner state.
- `start_slot` - `:reserve_start_slot` или `{:reserved_start_slot, ref}`.

Обновляет config/runtime state и решает, надо ли стартовать producer. Если
runtime disabled, producer уже alive или ещё останавливается перед restart,
корректно выходит/перепланирует. Иначе резервирует start slot или запускает
producer.

### `maybe_reserve_start_slot(config, state, start_slot)`

Параметры:

- `config` - текущий `%SesameDvr.Config{}`.
- `state` - current runner state.
- `start_slot` - режим резервации.

Для `:reserve_start_slot` запрашивает `FFmpegStartGate.request/1` и ждёт grant.
Для `{:reserved_start_slot, ref}` вызывает `do_start_ffmpeg/3`.

### `do_start_ffmpeg(config, state, start_gate_ref)`

Параметры:

- `config` - текущий `%SesameDvr.Config{}`.
- `state` - current runner state.
- `start_gate_ref` - reference start-gate slot.

Выбирает producer module, вызывает `producer_module.start/3`, сохраняет compact
producer handle/runtime info/args, пишет logs/events и либо держит start-gate
до появления входа, либо при ошибке ставит restart с backoff.

### `schedule_restart(state)`

Параметры:

- `state` - current runner state.

Отпускает start-gate, отменяет старый timer, увеличивает failures counter,
считает exponential backoff + jitter, пишет retry metric и ставит новый
`:start_ffmpeg`.

### `schedule_health_check()`

Параметры: нет.

Ставит следующий `:health_check` через 10 секунд.

### `recover_missing_ffmpeg(state)`

Параметры:

- `state` - current runner state.

Health-check recovery. Если runtime disabled, останавливает живой producer и
чистит process fields. Если runtime enabled и producer alive - сбрасывает
restart backoff после стабильной работы. Если producer отсутствует и restart не
запланирован - фиксирует failure reason и планирует restart.

### `restart_after_exit(state, reason)`

Параметры:

- `state` - current runner state.
- `reason` - причина выхода producer/port.

Логирует выход, чистит producer fields, сохраняет last failure, отпускает
start-gate и планирует restart только если runtime still enabled.

## Stop/producer helpers

### `stop_ffmpeg(state)`

Параметры:

- `state` - current runner state или другое значение.

Получает normalized producer handle и вызывает `module.stop/3` с configured
timeout и poll interval. `nil` handle считается уже остановленным.

### `request_stop_ffmpeg(state)`

Параметры:

- `state` - current runner state.

Если producer module экспортирует `request_stop/1`, вызывает его для быстрого
асинхронного stop signal. Иначе no-op.

### `cleanup_managed_producer_handle(state)`

Параметры:

- `state` - current runner state.

Для map handle вызывает `stop_ffmpeg/1`, чтобы не оставить managed producer
живым после unexpected exit/recovery path.

### `producer_alive?(state)`

Параметры:

- `state` - current runner state.

Вызывает `producer_module(state).alive?/1` на normalized handle.

### `producer_failure_reason(state)`

Параметры:

- `state` - current runner state.

Если producer module поддерживает `failure_reason/1`, безопасно запрашивает
последнюю причину отказа. Ошибки/exit превращаются в `nil`.

### `put_producer_failure(state, reason)`

Параметры:

- `state` - current runner state.
- `reason` - reason string или другое значение.

Для непустой строки redacts reason и сохраняет
`last_producer_failure_reason/at_unix`; остальные значения игнорируются.

### `redacted_reason(reason)`

Параметры:

- `reason` - binary или любой term.

Преобразует reason в безопасный текст через `LogRedactor`.

### `producer_runtime_info(state, opts)`

Параметры:

- `state` - current runner state.
- `opts` - options для producer runtime info.

Вызывает `runtime_info/2`, если producer module его экспортирует, иначе
`runtime_info/1`. Ошибки дают `empty_runtime_info/0`.

### `empty_runtime_info()`

Параметры: нет.

Возвращает пустой runtime info map: no native thread, metadata skipped,
пустые ingest stats.

### `producer_module(state)`

Параметры:

- `state` - current runner state.

Возвращает module из state или default `FFmpegNifProducer`.

### `producer_module_for_state(config, camera, state)`

Параметры:

- `config` - текущий config.
- `camera` - текущая camera struct.
- `state` - current runner state.

Если producer уже запущен, сохраняет текущий module. Иначе выбирает module
через `Producer.module/2`.

### `producer_handle(state)`

Параметры:

- `state` - current runner state.

Возвращает compact map handle из state. Для legacy port state собирает handle
из `port`, `os_pid`, `last_args`, `ffmpeg_started_at_unix`. Иначе `nil`.

## Start gate helpers

### `maybe_hold_start_gate(state, ref)`

Параметры:

- `state` - current runner state.
- `ref` - start-gate reference или другое значение.

После успешного старта временно держит start gate, пока producer не покажет
input, не завершится или не истечёт max hold timeout. Это ограничивает волну
стартов до реального ingest progress.

### `release_start_gate(state)`

Параметры:

- `state` - current runner state.

Отменяет release-check timer, освобождает ref в `FFmpegStartGate` и чистит
start-gate fields.

### `schedule_start_gate_release_check(state)`

Параметры:

- `state` - current runner state.

Ставит timer `{:ffmpeg_start_gate_release_check, ref}` для повторной проверки
освобождения start slot.

### `start_gate_release_ready?(state)`

Параметры:

- `state` - current runner state.

Возвращает true, если producer уже не alive, уже получил input или start-gate
hold timeout истёк.

### `start_gate_hold_expired?(state)`

Параметры:

- `state` - current runner state.

Сравнивает `start_gate_granted_at_ms` с max hold timeout.

### `producer_has_input?(state)`

Параметры:

- `state` - current runner state.

Смотрит lightweight ingest stats (`lastPacketUnixMs`, `packetsTotal`, `bytesIn`,
`writePacketNs`) и возвращает true, если producer уже реально получает/пишет
данные.

### `stat_int(stats, key)`

Параметры:

- `stats` - map ingest stats.
- `key` - atom key; проверяется и atom, и string key.

Нормализует integer/float stat в integer, иначе возвращает `0`.

## Runtime status/metadata

### `ffmpeg_uptime_seconds(running, started_at_unix)`

Параметры:

- `running` - bool producer alive.
- `started_at_unix` - unix timestamp старта.

Возвращает non-negative uptime в секундах только для running producer.

### `runtime_status(state)`

Параметры:

- `state` - current runner state.

Собирает status map для `RuntimeState`: enabled/running/stopping/restarting,
restart failures, pid/native thread info, ingest stats, last args/failure и
runner pid.

### `maybe_persist_runtime_metadata(state)`

Параметры:

- `state` - current runner state.

Если producer alive и metadata persist due, вызывает `producer_runtime_info/2`
с `persist_metadata: true` и помечает metadata persisted при result
`:stored`/`:current`.

### `metadata_persist_due?(state)`

Параметры:

- `state` - current runner state.

Возвращает true, если persist metadata ещё не пробовали или с последней попытки
прошёл retry interval.

### `publish_runtime_status(state)`

Параметры:

- `state` - current runner state.

Публикует `runtime_status/1` в `RuntimeState` для камеры из state.

### `publish_runtime_status(state, status)`

Параметры:

- `state` - current runner state.
- `status` - уже собранный status map.

Пишет готовый status в `RuntimeState`, если state содержит camera name.

### `noreply(state)`

Параметры:

- `state` - current runner state.

Публикует runtime status и возвращает `{:noreply, state}` или hibernate tuple,
если heap процесса стал большим.

### `noreply(state, timeout)`

Параметры:

- `state` - current runner state.
- `timeout` - GenServer timeout/hibernate atom.

Публикует runtime status и возвращает `{:noreply, state, timeout}`.

### `reply_status(status, state)`

Параметры:

- `status` - status map для ответа.
- `state` - current runner state.

Возвращает GenServer reply tuple; при большом heap добавляет `:hibernate`.

### `large_process_heap?()`

Параметры: нет.

Проверяет `Process.info(self(), :memory)` и включает hibernate, если процесс
превысил threshold.

### `refresh_runtime_state(state)`

Параметры:

- `state` - current runner state.

Перечитывает config и camera из `Config.Store`, обновляет producer module,
`recording_enabled`, restart delay и stop timeout. Если камера исчезла,
выключает recording.

## Log helpers

### `capture_ffmpeg_output(data, state)`

Параметры:

- `data` - binary output chunk producer-а.
- `state` - current runner state.

Склеивает chunk с partial line, разбивает на строки, sanitizes/redacts,
классифицирует уровень и пишет пачку в `FFmpegLogStore`.

### `safe_text(data)`

Параметры:

- `data` - binary output.

Возвращает valid UTF-8 string; invalid binary превращает через byte list.

### `split_log_lines(text)`

Параметры:

- `text` - строка output buffer.

Разбивает текст по CR/LF. Если последняя строка неполная, возвращает её как
partial для следующего chunk-а.

### `sanitize_log_line(line)`

Параметры:

- `line` - одна строка output.

Удаляет ANSI escape sequences, trim-ит и redacts credentials/secrets.

### `classify_log_line(line)`

Параметры:

- `line` - sanitized log line.

Классифицирует строку как `:error`, `:warning` или `:info` по ключевым словам.

### `truncate_partial(partial)`

Параметры:

- `partial` - накопленная неполная строка log output.

Ограничивает partial buffer последними 4KB.

## Restart/backoff helpers

### `restart_delay_ms(state)`

Параметры:

- `state` - current runner state или map с config.

Возвращает configured restart delay, не ниже нуля. Fallback - 5000ms.

### `restart_failures(state)`

Параметры:

- `state` - current runner state.

Возвращает положительный failures counter или `0`.

### `restart_backoff_ms(state, restart_failures)`

Параметры:

- `state` - current runner state.
- `restart_failures` - число подряд идущих failures.

Считает exponential backoff от base delay с ограничением max delay.

### `restart_base_delay_ms(state)`

Параметры:

- `state` - current runner state.

Возвращает configured base delay. В startup fast-restart окне ограничивает его
специальным меньшим startup delay.

### `restart_backoff_max_ms(state)`

Параметры:

- `state` - current runner state.

Возвращает max backoff. В startup fast-restart окне использует меньший лимит.

### `startup_fast_restart?(state)`

Параметры:

- `state` - current runner state.

Проверяет, находится ли runner в первых 10 минутах после старта сервиса.

### `restart_jitter_ms(state, restart_failures, delay_ms)`

Параметры:

- `state` - current runner state.
- `restart_failures` - failures counter.
- `delay_ms` - базовый delay.

Считает deterministic jitter через `:erlang.phash2/2`, чтобы камеры не
рестартовали одной волной.

### `restart_jitter_max_ms(state)`

Параметры:

- `state` - current runner state.

Возвращает max jitter: меньший в startup fast-restart окне, обычный в steady
state.

### `restart_jitter_key(state)`

Параметры:

- `state` - current runner state.

Берёт стабильный key для jitter: camera name, затем source, затем `:unknown`.

### `startup_start_jitter_ms(camera)`

Параметры:

- `camera` - `%SesameDvr.Config.Camera{}`.

Считает deterministic initial startup jitter для камеры.

### `maybe_reset_restart_backoff(state)`

Параметры:

- `state` - current runner state.

Сбрасывает failures counter, если producer достаточно долго работает стабильно.

### `stable_uptime?(state)`

Параметры:

- `state` - current runner state.

Возвращает true, если текущий uptime producer-а не меньше 120 секунд.

### `camera_stop_timeout_ms(state)`

Параметры:

- `state` - current runner state или map с config.

Возвращает configured stop timeout, не ниже нуля. Fallback - 3000ms.

## Args/log compaction helpers

### `compact_args(args)`

Параметры:

- `args` - list producer args.

Ограничивает список последними `@max_last_args` entries и compact/redact-ит
каждый аргумент.

### `compact_arg(arg)`

Параметры:

- `arg` - binary или любой term аргумента.

Redact-ит binary, длинные значения truncate-ит; non-binary inspect-ит.

### `truncate_arg(arg)`

Параметры:

- `arg` - binary аргумент.

Ограничивает аргумент 512 bytes с suffix `...`.

### `logged_args_text(args)`

Параметры:

- `args` - list compact args.

Строит безопасную строку для debug log: берёт первые 24 аргумента, добавляет
suffix с числом скрытых args и redacts итог.

### `compact_logged_arg(arg)`

Параметры:

- `arg` - binary или любой term.

Подготавливает один аргумент для короткой log-строки.

### `truncate_logged_arg(arg)`

Параметры:

- `arg` - binary аргумент.

Ограничивает logged argument 160 bytes с suffix `...`.

### `compact_producer_handle(handle, last_args)`

Параметры:

- `handle` - map producer handle или другое значение.
- `last_args` - уже compacted args.

Для map handle убирает тяжёлые `:executable`/`:args` и кладёт compacted args.
Остальные значения возвращает без изменений.

### `log_event(camera_name, level, message)`

Параметры:

- `camera_name` - technical camera name.
- `level` - уровень event/log.
- `message` - message text.

Redact-ит message, пишет в `FFmpegLogStore`, а также в общий `EventLogStore`,
кроме debug-строк с аргументами запуска.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
