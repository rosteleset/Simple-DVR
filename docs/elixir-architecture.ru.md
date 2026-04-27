# Архитектура Elixir-реализации

English version: [elixir-architecture.md](./elixir-architecture.md)

Этот документ описывает текущую Elixir-реализацию `SimpleMediaServer`: архитектуру рантайма, топологию процессов, модель хранения данных, ответственность модулей и назначение каждой функции.

Реализация намеренно сделана простой:

- `ffmpeg` отвечает за ingest, remux/transmux в fragmented MP4 HLS, опциональный RTMP tee output, генерацию превью и экспорт MP4.
- Elixir отвечает за supervision процессов, загрузку и runtime-обновление конфигурации, индексацию DVR, синтез HLS-плейлистов, HTTP-выдачу, поиск превью и очистку по retention.
- Файловая система под `dvr_root` является основным источником истины. Базы данных нет.

## Обзор рантайма

При старте приложение загружает конфиг, поднимает общие supervisors, запускает HTTP-сервер, а затем поднимает отдельное поддерево процессов для каждой камеры из конфига. У отключённой камеры (`enabled: false`) остаются процессы индексации/наблюдения, но `ffmpeg` для записи не запускается.

У каждой камеры есть два долгоживущих процесса:

- `SimpleMediaServer.Camera.FFmpegRunner`: владеет `ffmpeg` OS process для этой камеры, когда `enabled` равен `true`.
- `SimpleMediaServer.DVR.SegmentIndex`: сканирует DVR-файлы и держит в памяти индекс сегментов и непрерывных архивных диапазонов.

Фоновые процессы:

- `SimpleMediaServer.Previews.Scheduler`: периодически запускает генерацию свежих превью для enabled-камер.
- `SimpleMediaServer.Retention.Scheduler`: периодически удаляет устаревшие DVR-данные.
- `Bandit` + `Plug.Router`: отдают live-плейлисты, archive-плейлисты, превью, статус, статические DVR-файлы и admin-панель.
- `SimpleMediaServer.Streams`: runtime-фасад управления потоками, который используют HTTP API и CLI.

## Дерево супервизии

Верхнеуровневое дерево супервизии:

```text
SimpleMediaServer.Supervisor
├─ SimpleMediaServer.Config.Store
├─ Registry (SimpleMediaServer.Registry)
├─ DynamicSupervisor (SimpleMediaServer.CameraDynamicSupervisor)
├─ Task.Supervisor (SimpleMediaServer.ArchiveTaskSupervisor)
├─ Task.Supervisor (SimpleMediaServer.PreviewTaskSupervisor)
├─ SimpleMediaServer.Boot
├─ SimpleMediaServer.Retention.Scheduler
├─ SimpleMediaServer.Previews.Scheduler
└─ Bandit -> SimpleMediaServer.Web.Router
```

Поддерево одной камеры, которое динамически запускает `SimpleMediaServer.Boot`:

```text
SimpleMediaServer.Camera.Supervisor(<camera>)
├─ SimpleMediaServer.DVR.SegmentIndex
├─ SimpleMediaServer.DVR.SegmentWatcher
├─ SimpleMediaServer.Camera.FFmpegRunner
└─ SimpleMediaServer.SRS.StreamMonitor (опционально)
```

Практические последствия:

- Падение процесса одной камеры не затрагивает остальные камеры.
- `FFmpegRunner` и `SegmentIndex` перезапускаются независимо, потому что camera supervisor использует стратегию `:one_for_one`.
- `SegmentIndex` намеренно отделён от `ffmpeg`: просмотр архива может продолжаться, даже если ingest-процесс временно перезапускается.

## Файловый контракт

Для каждой камеры файлы лежат под:

```text
<dvr_root>/<camera>/
```

Ключевые файлы:

- `index.m3u8`: event playlist, который пишет `ffmpeg`.
- `init.mp4`: путь к текущему init-сегменту, реализован как symlink на текущий epoch file.
- `init-<from>.mp4`: versioned init segment для одной DVR-эпохи.
- `init_map.json`: отображение диапазонов Unix-времени на versioned `init-*.mp4`.
- `YYYY-MM-DD/HH/YYYYMMDD_HHMMSS.m4s`: DVR media segments.
- `YYYY-MM-DD/HH/YYYYMMDD_HHMM_preview.mp4`: minute-level preview MP4.

Файл `init_map.json` критичен для воспроизведения старого архива после перезапусков. Когда `ffmpeg` перезапускается и создаёт новый init segment, Elixir открывает новую эпоху и сохраняет привязку предыдущего init-файла к старым диапазонам времени сегментов.

## Поток данных

### 1. Запуск приложения и камер

1. `SimpleMediaServer.Application` поднимает общую инфраструктуру.
2. `SimpleMediaServer.Boot` читает `Config.Store`, создаёт директории камер и запускает для каждой камеры отдельный dynamic supervisor.
3. `SimpleMediaServer.Camera.FFmpegRunner` запускает `ffmpeg` только для камер с `enabled: true`.
4. До запуска `ffmpeg` функция `SimpleMediaServer.DVR.InitMap.start_epoch/3` выделяет новый init-файл для эпохи и обновляет `init_map.json`.

### 2. Путь записи

1. `ffmpeg` читает источник камеры.
2. `ffmpeg` пишет fMP4 HLS сегменты в DVR-дерево и обновляет `index.m3u8`.
3. `SegmentIndex` периодически сканирует файлы сегментов и хранит:
   - упорядоченные записи сегментов
   - последний сегмент
   - непрерывные диапазоны записи
4. Live и archive плейлисты не отдаются напрямую из плейлиста, который написал `ffmpeg`. Elixir синтезирует их сам на основании индексированных сегментов и init-map.

### 3. Live HLS-запрос

1. Клиент запрашивает `/:camera/live.m3u8` или один из его alias-вариантов.
2. `LiveController.show/2` берёт хвост индексированных сегментов в соответствии с `live_window`.
3. Для каждого сегмента он спрашивает у `InitMap.init_uri_for_segment/3`, какой init-файл надо использовать.
4. `PlaylistBuilder.build_entries/4` строит HLS с `#EXT-X-MAP` и `#EXT-X-DISCONTINUITY`, когда init-файл меняется между эпохами.

### 4. Archive HLS-запрос

1. Клиент запрашивает `/:camera/dvr.m3u8?start=...&end=...` или `/:camera/index-<from>-<duration>.fmp4.m3u8`.
2. `ArchiveController` фильтрует индексированные сегменты по Unix-времени.
3. Для каждого выбранного сегмента он определяет подходящий init-файл из `init_map.json`.
4. `PlaylistBuilder` строит VOD playlist с одной или несколькими секциями `#EXT-X-MAP`.

### 5. Запрос превью

1. `Previews.Scheduler` периодически просит `Previews.Generator` собрать превью из последнего сегмента.
2. `Generator` склеивает `init` + segment через `ffmpeg` и пишет маленький MP4-файл.
3. `PreviewController` отдаёт точное превью, если оно есть, либо ближайшее превью в рамках fallback window.

### 6. Очистка по retention

1. `Retention.Scheduler` периодически перечитывает конфиг с диска.
2. `Retention.Cleaner` удаляет целые day/hour директории, срок хранения которых истёк по локальным временным границам и `retention_days`.

### 7. Runtime-управление потоками

1. API-клиент или Mix CLI вызывает `SimpleMediaServer.Streams`.
2. `Streams` валидирует camera payload через `Config.Loader.build_camera/1`.
3. `Config.Store` обновляет in-memory конфиг и сохраняет нормализованный `config.json` через `Config.Writer`.
4. `Camera.Manager` запускает, останавливает или перезапускает camera subtree под `CameraDynamicSupervisor`.
5. `add`, `modify`, `start` и `stop` оставляют поток в конфиге. `delete` удаляет поток из конфига и останавливает runtime subtree, но не удаляет DVR-файлы.

## Архитектурные заметки

- DVR-индекс хранится в памяти и пересобирается из файловой системы. Источником истины является только то, что реально лежит на диске.
- `Config.Store` стартует с конфигом, загруженным с диска, а затем является авторитетным in-memory runtime config. Management API меняет его и записывает нормализованный `config.json`; `Retention.Scheduler` всё ещё может перечитывать файл на cleanup tick.
- Генерация live/archive HLS отделена от формата плейлиста, который пишет `ffmpeg`. Это позволяет Elixir корректно вставлять переключение `init` между эпохами после рестартов.
- Генерация превью зависит от правильного init-файла для эпохи сегмента, поэтому корректность превью и корректность archive playback опираются на один и тот же контракт `InitMap`.

## Справочник по модулям

### `SimpleMediaServer.MixProject`

Назначение: определение Mix-проекта, entrypoint приложения и список зависимостей.

Функции:

- `project/0`: возвращает метаданные Mix-проекта, такие как имя приложения, версия, требуемая версия Elixir и список зависимостей.
- `application/0`: объявляет запуск OTP application и указывает OTP на `SimpleMediaServer.Application`.
- `deps/0` (private): возвращает внешние runtime-зависимости: `bandit`, `file_system`, `plug` и `jason`.

### `Mix.Tasks.SimpleMediaServer.Streams`

Назначение: CLI из исходного дерева для runtime-управления потоками. Он не запускает DVR-приложение, а вызывает уже работающий HTTP API.

Функции:

- `run/1`: разбирает команды `list`, `add`, `modify`, `start`, `stop`, `delete` и отправляет соответствующий API-запрос.
- `add_body/1` и `patch_body/1` (private): строят JSON request body из CLI-флагов, `--file` или `--data`.
- `request/5` (private): отправляет HTTP-запрос через Erlang `:httpc`, декодирует JSON-ответ и падает на non-2xx статусах.
- `base_url/1` (private): выбирает `--base-url`, `SIMPLE_MEDIA_SERVER_API_URL`, `PORT` или дефолт `http://127.0.0.1:3000`.
- `maybe_add_token_header/2` (private): добавляет `Authorization: Bearer <token>`, когда задан `--token` или `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN`.

### `SimpleMediaServer`

Назначение: небольшой центральный helper-модуль для runtime-настроек, управляемых через environment.

Функции:

- `app_port/0`: возвращает HTTP-порт. Приоритет такой: env `PORT`, затем application config, затем дефолт `3000`.
- `archive_base_url/0`: возвращает loopback base URL, который используют archive export `ffmpeg` jobs.
- `config_path/0`: возвращает путь к конфигу. `SIMPLE_MEDIA_SERVER_CONFIG_PATH` имеет приоритет над application config, по умолчанию используется `config.json` в текущей рабочей директории.
- `segment_index_refresh_ms/0`: возвращает интервал инкрементального обновления индекса с поддержкой env override.
- `segment_index_full_refresh_ms/0`: возвращает интервал полного рескана с поддержкой env override; дефолт — один час, потому что обычные обновления теперь event-driven.
- `profiling_enabled?/0`: включает profiling-логи спанов через `SIMPLE_MEDIA_SERVER_PROFILING_ENABLED` или application config.
- `profiling_log_threshold_ms/0`: подавляет короткие profiling-span'ы ниже `SIMPLE_MEDIA_SERVER_PROFILING_LOG_THRESHOLD_MS`.
- `segment_index_event_driven?/0`: управляет тем, ожидает ли `SegmentIndex` filesystem events вместо частого polling recent-hour директорий.
- `segment_watcher_debounce_ms/0`: управляет задержкой, после которой `SegmentWatcher` передаёт новый изменённый `.m4s` файл в индекс.
- `segment_index_reconcile_pause_ms/0`: задаёт паузу между low-priority задачами reconciliation по hour-директориям.
- `segment_index_snapshot_flush_segments/0`: задаёт, сколько новых segment events можно накопить перед сбросом persisted snapshot индекса.
- `management_allow_remote?/0`: управляет тем, принимаются ли management API requests от non-loopback клиентов; по умолчанию false.
- `management_token/0`: возвращает optional management API token из `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` или app config.
- `env_int/1` (private): парсит integer environment variable и возвращает `nil`, если переменная отсутствует или невалидна.
- `env_bool/1` (private): парсит типовые boolean environment variable значения вроде `true`, `false`, `1` и `0`.
- `env_path/1` (private): возвращает непустую строковую environment variable или `nil`.

### `SimpleMediaServer.Profiling`

Назначение: лёгкий helper для runtime-инструментации hot paths.

Функции:

- `enabled?/0`: возвращает, включены ли сейчас profiling-логи.
- `span/2`: измеряет блок кода без дополнительной metadata.
- `span/3`: измеряет блок кода, пишет wall time и BEAM reductions, а также добавляет переданную metadata в лог-строку.

Примечания:

- Profiling по умолчанию выключен.
- Включённые логи выглядят как `profile span=... elapsed_ms=... reductions=...`.
- `reductions` помогают отличить CPU-работу внутри BEAM от wall time, потраченного на файловую систему или внешние ожидания.

### `SimpleMediaServer.Application`

Назначение: запускает верхнеуровневое supervision tree.

Функции:

- `start/2`: запускает общие OTP children, опционально runtime workers, и верхний supervisor.
- `runtime_children/0` (private): условно добавляет runtime-процессы, если включён `:start_runtime`; это удобно для тестов, которым нужны не все сервисы.

### `SimpleMediaServer.Boot`

Назначение: boot-time worker, который создаёт DVR-директории и запускает по одному camera subtree на каждую настроенную камеру.

Функции:

- `start_link/1`: запускает boot GenServer.
- `init/1`: планирует асинхронную boot-работу, отправляя самому себе сообщение `:boot`.
- `handle_info/2` для `:boot`: создаёт DVR root directory, создаёт директории камер, запускает каждый camera supervisor через `Camera.Manager` и пишет completion log.

### `SimpleMediaServer.Names`

Назначение: централизует registry-based имена для процессов камеры.

Функции:

- `camera_supervisor/1`: возвращает `Registry` via-tuple для supervisor процесса камеры.
- `ffmpeg_runner/1`: возвращает `Registry` via-tuple для `FFmpegRunner` конкретной камеры.
- `srs_stream_monitor/1`: возвращает `Registry` via-tuple для SRS stream monitor конкретной камеры.
- `segment_index/1`: возвращает `Registry` via-tuple для `SegmentIndex` конкретной камеры.

### `SimpleMediaServer.Config`

Назначение: определяет runtime config struct и helper-функции доступа.

Важные структуры:

- `SimpleMediaServer.Config`: глобальные runtime-настройки, такие как DVR root, segment duration, live window, интервалы планировщиков, опциональные настройки SRS watchdog и список камер.
- `SimpleMediaServer.Config.Camera`: настройки конкретной камеры, такие как source URL, флаг записи `enabled`, retention policy, поведение аудио, дополнительные ffmpeg args и опциональный RTMP push target.

Функции:

- `fetch_camera/2`: ищет камеру по имени внутри загруженной config struct.
- `camera_names/1`: извлекает список имён настроенных камер.

### `SimpleMediaServer.Config.Loader`

Назначение: читает `config.json`, валидирует и нормализует значения, строит `Config` structs.

Функции:

- `load/1`: читает JSON с диска, декодирует, валидирует и возвращает `{:ok, config}` или `{:error, reason}`.
- `load!/1`: то же, что `load/1`, но выбрасывает exception при ошибке.
- `build_config/1` (private): превращает декодированный JSON object в `%Config{}` с подстановкой defaults.
- `build_cameras/1` (private): валидирует массив `cameras`, строит каждую камеру и аннотирует ошибки индексом сломанного элемента.
- `build_camera/1`: преобразует один raw camera map в `%Config.Camera{}` и требует обязательные `name` и `source`; используется management API для валидации add/modify.
- `source_value/1` (private): поддерживает и ключ `source`, и legacy-ключ `rtsp`.
- `required_string/2` (private): возвращает обязательную строку или `nil` после trim.
- `optional_string/2` (private): возвращает непустую обрезанную строку или `nil`.
- `string_value/3` (private): возвращает строку из конфига или переданный default.
- `string_list_value/2` (private): нормализует массив строковых аргументов, обрезая пробелы и выбрасывая пустые элементы.
- `integer_value/3` (private): читает integer-like setting и при необходимости truncates float.
- `boolean_value/3` (private): читает boolean feature flags, например `srsStreamMonitorEnabled`.
- `float_value/3` (private): читает numeric settings, которые семантически должны быть float.
- `number_value/3` (private): читает integer или float без принудительного приведения к одному формату.
- `optional_number/2` (private): читает optional numeric settings вроде `retentionDays`.

### `SimpleMediaServer.Config.Writer`

Назначение: сериализует runtime config обратно в нормализованный JSON после изменений через управление потоками.

Функции:

- `write/2`: пишет `%Config{}` по настроенному пути через temporary file в той же директории и rename.
- `to_map/1`: преобразует `%Config{}` в JSON map shape для `config.json`.
- `camera_to_map/1`: преобразует `%Config.Camera{}` в поля камеры JSON, включая `enabled`.
- `put_optional/3` (private): пропускает optional nil-поля вроде `retentionDays` и `rtmpPushUrl`.

### `SimpleMediaServer.Config.Store`

Назначение: хранит runtime config в памяти за GenServer API и сохраняет изменения потоков на диск.

Функции:

- `start_link/1`: запускает config store.
- `get/0`: возвращает полный снимок конфига.
- `cameras/0`: возвращает список настроенных камер.
- `fetch_camera/1`: ищет одну камеру по имени в сохранённом снимке конфига.
- `add_camera/1`: добавляет новую камеру, отклоняет duplicate names, сохраняет конфиг и обновляет state.
- `update_camera/1`: заменяет существующую камеру по имени, сохраняет конфиг и обновляет state.
- `delete_camera/1`: удаляет камеру по имени, сохраняет конфиг и обновляет state.
- `set_camera_enabled/2`: переключает per-camera флаг `enabled`, сохраняет конфиг и обновляет state.
- `init/1`: загружает конфиг с диска при старте процесса через `Loader.load!/1`.
- `handle_call/3` для `:get`: отвечает полным конфигом.
- `handle_call/3` для `:cameras`: отвечает значением `config.cameras`.
- `handle_call/3` для `{:fetch_camera, name}`: отвечает результатом `Config.fetch_camera/2`.
- `handle_call/3` для stream mutation messages: проверяет existence/duplicates, пишет следующий конфиг через `Config.Writer` и меняет state только после успешной записи.
- `persist_and_reply/3` (private): общий helper для write-and-state-swap.

### `SimpleMediaServer.Streams`

Назначение: оркестрирует runtime-управление потоками между config storage и camera supervision. Это общий domain API для `Web.StreamController` и Mix CLI.

Функции:

- `list/0`: возвращает status maps всех настроенных потоков.
- `fetch/1`: возвращает status map одного потока или `:not_found`.
- `ffprobe/1`: возвращает последнюю сохранённую информацию `ffprobe` для потока или `nil`, если probe ещё не запускался.
- `add/1`: валидирует полный camera payload, сохраняет его и запускает camera subtree.
- `modify/2`: объединяет partial patch с существующей камерой, запрещает rename, сохраняет и перезапускает camera subtree.
- `delete/1`: удаляет поток из конфига и останавливает camera subtree.
- `start/1`: выставляет `enabled: true` и перезапускает camera subtree.
- `stop/1`: выставляет `enabled: false` и перезапускает camera subtree без запуска `ffmpeg`.
- `stream_status/1`: объединяет статический camera config с runtime status supervisor/ffmpeg, SRS status и кратким `ffprobeSummary`.

### `SimpleMediaServer.Camera.Manager`

Назначение: helper для запуска, остановки, перезапуска и инспекции dynamic camera subtree.

Функции:

- `ensure_started/1`: запускает `Camera.Supervisor` под общим `DynamicSupervisor` и считает already-started/already-present успешным случаем.
- `restart/1`: останавливает текущее camera subtree, если оно есть, и запускает его с переданным camera config.
- `stop/1`: завершает одно camera subtree под `CameraDynamicSupervisor`.
- `supervisor_running?/1`: проверяет registry state supervisor процесса камеры.
- `runtime_status/1`: возвращает status supervisor и ffmpeg process для API-ответов.
- `ensure_camera_dir/1` (private): создаёт `<dvr_root>/<camera>` перед запуском subtree.

### `SimpleMediaServer.Camera.Supervisor`

Назначение: supervisor одной камеры, владеющий ingest и indexing.

Функции:

- `start_link/1`: запускает per-camera supervisor под registry-based именем.
- `init/1`: объявляет children для этой камеры: `SegmentIndex`, `SegmentWatcher`, `FFmpegRunner` и опциональный `SRS.StreamMonitor`, именно в таком порядке, чтобы индекс и watcher были готовы до старта записи, а watchdog стартовал после ingest.

### `SimpleMediaServer.Camera.FFmpegArgs`

Назначение: переводит конфиг в конкретную `ffmpeg` CLI-команду для ingest.

Функции:

- `build/3`: строит полный список аргументов `ffmpeg` для одной камеры и одного init filename.
- `maybe_add_rtsp_transport/2` (private): добавляет `-rtsp_transport tcp` для RTSP/RTSPS source.
- `add_audio_args/2` (private, custom audio clause): подставляет явные `audioArgs`, если они сконфигурированы.
- `add_audio_args/2` (private, disabled audio clause): подставляет `-an`, если аудио выключено.
- `add_audio_args/2` (private, default clause): копирует аудио через `-c:a copy`, если специальных настроек нет.
- `add_output_args/6` (private): добавляет либо обычные HLS output args, либо tee output, который одновременно пишет HLS и RTMP.
- `rtsp_source?/1` (private): определяет RTSP-подобные URL.
- `number_to_string/1` (private, integer clause): превращает integer duration в строку.
- `number_to_string/1` (private, float clause): превращает float duration в строку без scientific notation.

Операционная заметка:

- Текущая реализация всегда использует fragmented MP4 HLS и подставляет `-hls_fmp4_init_filename <epoch-init-file>`.
- Если задан `rtmp_push_url`, вывод переключается на `tee`, чтобы один и тот же процесс `ffmpeg` одновременно писал DVR HLS и пушил RTMP.

### `SimpleMediaServer.Camera.FFmpegRunner`

Назначение: долгоживущий GenServer, который владеет одним `ffmpeg` OS process, перезапускает его при сбое и выполняет корректное завершение.

Поля state:

- `camera`: конфиг камеры.
- `config`: текущий снимок конфига из `Store`.
- `recording_enabled`: эффективный runtime-флаг из текущего конфига камеры.
- `port`: Elixir `Port` для процесса `ffmpeg`.
- `os_pid`: OS pid для прямой отправки сигналов.
- `restart_timer`: ссылка на pending restart timer.
- `last_args`: последние command-line args, с которыми был запущен `ffmpeg`.

Функции:

- `start_link/1`: запускает runner под его registry-именем.
- `status/1`: возвращает, включён ли runner, запущен ли сейчас `ffmpeg`, ждёт ли он restart, и какие OS pid/args использовались последними.
- `restart/2`: ищет runner по имени камеры и просит его перезапустить ffmpeg process.
- `init/1`: включает `trap_exit`, планирует `:start_ffmpeg` только для enabled-камер и инициализирует state.
- `handle_call/3` для `:status`: возвращает status map runner'а для `Camera.Manager`.
- `handle_info/2` для `:start_ffmpeg`: обновляет конфиг, ничего не делает при disabled-записи, проверяет наличие `ffmpeg`, открывает новую init-эпоху через `InitMap.start_epoch/3`, строит args, открывает port, сохраняет port/pid metadata и асинхронно запускает `ffprobe`, сохраняя результат через `FFprobeStore`. Ошибка `ffprobe` не блокирует запуск `ffmpeg`; при ошибке подготовки ffmpeg планируется restart.
- `handle_info/2` для `{port, {:data, _data}}`: отбрасывает stdout/stderr от `ffmpeg`, сохраняя port живым.
- `handle_info/2` для `{port, {:exit_status, status}}`: логирует выход, очищает состояние port и планирует restart.
- `handle_info/2` для `{:EXIT, port, reason}`: обрабатывает linked port exit notification, очищает состояние port и тоже планирует restart.
- `handle_info/2` для stale port exit messages: игнорирует поздние exit-сообщения от уже заменённого port.
- `handle_cast/2` для `{:restart, reason}`: останавливает текущий ffmpeg process и сразу запускает новый, если запись включена; disabled-потоки игнорируют restart requests.
- `terminate/2`: останавливает `ffmpeg`, когда GenServer завершается.
- `schedule_restart/1` (private): отменяет существующий restart timer, если он был, и планирует новый `:start_ffmpeg`.
- `restart_after_exit/2` (private): общий путь обработки завершения ffmpeg для `exit_status` и linked `EXIT`.
- `stop_ffmpeg/1` (private, nil-port clause): ничего не делает, если процесс не запущен.
- `stop_ffmpeg/1` (private, active-port clause): отправляет `SIGTERM`, ждёт завершения, при необходимости эскалирует до `SIGKILL` и закрывает port.
- `wait_for_exit/2` (private, timeout exhausted clause): прекращает polling, когда timeout дошёл до нуля.
- `wait_for_exit/2` (private, polling clause): спит и опрашивает состояние, пока port не исчезнет или пока не истечёт timeout.
- `close_port/1` (private): безопасно закрывает port, если он всё ещё существует.
- `port_alive?/1` (private): проверяет, валиден ли ещё `Port`, с защитой от `:badarg`.
- `refresh_runtime_state/1` (private): перечитывает актуальный camera config из `Config.Store` перед start/restart.

### `SimpleMediaServer.SRS.Client`

Назначение: минимальный HTTP API клиент SRS для stream watchdog.

Функции:

- `stream_present?/3`: читает `/api/v1/streams/` из `srsApiUrl`, декодирует JSON, проверяет код ответа SRS и ищет нужный stream name.
- `stream_present_in_response?/2`: чистый helper, который проверяет уже декодированный SRS streams response.
- `stream_name_from_rtmp_url/1`: извлекает имя stream из стандартного `rtmp://host/app/stream` URL.

### `SimpleMediaServer.SRS.StreamMonitor`

Назначение: опциональный per-camera watchdog для SRS/WebRTC инсталляций, где `ffmpeg` пишет HLS и RTMP через один `tee` output.

Поведение:

- запускается только когда `srsStreamMonitorEnabled` равен true и у камеры есть `rtmpPushUrl`
- ждёт `srsStreamMonitorInitialDelayMs` перед первой проверкой, затем опрашивает SRS каждые `srsStreamMonitorIntervalMs`
- ошибки SRS API считает инфраструктурной проблемой и не перезапускает ffmpeg на этих проверках
- после `srsStreamMonitorMissingThreshold` последовательных проверок без stream вызывает `FFmpegRunner.restart/2`
- после запроса restart ждёт `srsStreamMonitorRestartGraceMs` перед следующей проверкой

Это закрывает конкретный сценарий: SRS перезапустился, RTMP slave внутри ffmpeg `tee` умер, HLS-запись продолжается, но в SRS больше нет publisher.

### `SimpleMediaServer.DVR.RangeBuilder`

Назначение: преобразует упорядоченный список записей сегментов в непрерывные диапазоны записи.

Функции:

- `from_entries/2` для `[]`: возвращает `nil`, когда сегментов нет.
- `from_entries/2` для списка записей: группирует соседние сегменты в диапазоны и начинает новый диапазон, когда разрыв превышает `segment_duration * 1.5`.

### `SimpleMediaServer.DVR.SegmentIndex`

Назначение: GenServer уровня одной камеры, который индексирует DVR-сегменты из файловой системы и предоставляет быстрые in-memory query API для hot HTTP paths.

Что он хранит:

- полный упорядоченный список сегментов
- tuple-копию упорядоченного списка для эффективного slicing и binary search
- общее количество сегментов
- последний сегмент
- непрерывные диапазоны записи
- разделение данных на historical part и recent hour buckets
- metadata hour-директорий, по которой определяется, какие часы архива изменились после последнего persisted snapshot

Как он обновляется:

- при старте сначала загружается `<dvr_root>/<camera>/.segment_index.term`, поэтому после restart можно сразу отдавать предыдущий in-memory index без скана каждого segment file
- reconciliation refresh листит day/hour directories, сравнивает сохранённую metadata и сканирует только изменённые или исчезнувшие hour-директории
- reconciliation выполняется по одной hour-директории за раз в low-priority tasks, с настраиваемой паузой между задачами
- обычная работа event-driven: `SegmentWatcher` сообщает индексу об одном новом `.m4s` файле за раз
- если watcher backend недоступен, индекс возвращается к старому recent-hour polling fallback

Функции:

- `start_link/1`: запускает index server для камеры.
- `live_entries/2`: возвращает `%{entries, total_count}` для requested live window, не раскрывая наружу весь список сегментов.
- `entries_in_range/3`: возвращает только те индексированные entries, чьи Unix timestamp попадают во включительный archive interval `[from, to]`.
- `latest_entry/1`: возвращает последний индексированный сегмент или `nil`.
- `ranges/1`: возвращает текущие непрерывные диапазоны записи без копирования полного segment list.
- `segment_created/2`: event API, через который `SegmentWatcher` добавляет один новый segment path без рескана hour directories.
- `watcher_available/1`: выключает polling fallback, когда filesystem watcher активен.
- `watcher_unavailable/2`: включает polling fallback, если watcher не смог стартовать или остановился.
- `init/1`: собирает начальный state, вычисляет camera path и настройки refresh, затем планирует первый refresh.
- `handle_call/3` для `{:live_entries, window}`: вырезает последние `window` entries из tuple-backed in-memory index и возвращает их вместе с `total_count`.
- `handle_call/3` для `{:entries_in_range, from, to}`: использует binary-search bounds поверх tuple-backed index и возвращает только matching range.
- `handle_call/3` для `:latest_entry`: возвращает `state.latest_entry`.
- `handle_call/3` для `:ranges`: возвращает `state.ranges`.
- `handle_info/2` для `:refresh`, когда `refresh_in_progress` равен true: отбрасывает дублирующие refresh-trigger сообщения, пока background task уже выполняется.
- `handle_info/2` для `:refresh`: запускает background task, который делает либо full refresh, либо incremental refresh, а затем присылает `{:refresh_complete, refresh}`.
- `handle_cast/2` для `{:segment_created, path}`: валидирует и индексирует один новый сегмент либо ставит событие в очередь, если refresh уже выполняется.
- `handle_cast/2` для сообщений о доступности watcher: переключает event-driven mode и polling fallback.
- `handle_info/2` для `{:refresh_complete, refresh}`: применяет обновлённые данные к state, применяет накопленные segment events, планирует следующий refresh и сбрасывает `refresh_in_progress`.
- `handle_info/2` для `:reconcile_tick`: запускает следующую low-priority задачу reconciliation по одному часу или завершает reconciliation и сохраняет snapshot.
- `handle_info/2` для `{:reconcile_work_complete, work, result}`: применяет один сверенный час, применяет накопленные segment events и планирует следующий reconciliation tick.
- `load_snapshot/1` (private): по возможности восстанавливает persisted segment list и hour metadata из `.segment_index.term`.
- `start_reconciliation/1` (private): строит очередь изменённых/исчезнувших часов и запускает фоновую сверку.
- `reconciliation_queue/1` (private): листит hour directories и сравнивает их metadata с состоянием snapshot.
- `apply_reconcile_result/3` (private): заменяет один hour bucket или удаляет его, если hour directory исчезла.
- `full_refresh_due?/2` (private, initial clause): заставляет первый refresh быть полным.
- `full_refresh_due?/2` (private, normal clause): проверяет, истёк ли интервал полного обновления.
- `perform_full_refresh/2` (private): сканирует всё дерево камеры, разделяет recent и historical hour buckets, строит historical ranges и упаковывает refresh data.
- `perform_incremental_refresh/2` (private): пересканирует только директории текущего и предыдущего часа.
- `apply_full_refresh/2` (private): полностью заменяет historical и recent state свежепросканированными данными и пересчитывает объединённые производные структуры.
- `apply_incremental_refresh/2` (private): перекладывает выпавшие recent-часы в historical storage, сливает ranges и применяет заново просканированные recent-часы.
- `apply_segment_path/2` (private): валидирует один path из события и добавляет сегмент, если он новый.
- `rotate_recent_hours/1` (private): переносит устаревшие recent buckets в historical state, когда событие приходит после смены часа.
- `combine_entries_and_ranges/4` (private): объединяет historical entries и recent hour entries в один упорядоченный snapshot, материализует и list-, и tuple-представление, затем вычисляет производные totals.
- `latest_entry/2` (private, recent clause): предпочитает последний recent entry, если recent data существует.
- `latest_entry/2` (private, historical clause): иначе берёт последний historical entry.
- `merge_ranges/3` (private, nil-base clause): вычисляет ranges с нуля, если базовых ranges ещё нет.
- `merge_ranges/3` (private, empty-recent clause): оставляет старые ranges без изменений, если новых entries нет.
- `merge_ranges/3` (private, merge clause): сливает historical ranges и recent ranges, а на границе соединяет их, если разрыв достаточно мал.
- `scan_all_hour_entries/2` (private): сканирует всё дерево `<camera>/<day>/<hour>` и индексирует все валидные segment files.
- `scan_recent_hour_entries/3` (private): сканирует только выбранные recent hour keys.
- `split_hour_entries/2` (private): разделяет hour map на выбранные recent buckets и оставшиеся historical buckets.
- `flatten_hour_entries/1` (private): преобразует `%{hour_key => entries}` map в один глобально упорядоченный список записей.
- `list_hour_dirs/1` (private): листит только валидные day/hour directories и снимает directory metadata.
- `persist_snapshot_async/1` (private): пишет `.segment_index.term` из low-priority task.
- `put_hour_entries/2` (private, empty clause): удаляет hour key, если в директории нет валидных сегментов.
- `put_hour_entries/2` (private, populated clause): сохраняет просканированные записи для одного hour key.

### `SimpleMediaServer.DVR.SegmentIndexSnapshot`

Назначение: сохраняет и восстанавливает индекс сегментов одной камеры, чтобы restart не требовал немедленного полного file scan.

Функции:

- `load/4`: читает `<camera_path>/.segment_index.term`, валидирует версию/schema и идентичность config, возвращает decoded entries и hour metadata.
- `save/6`: атомарно пишет текущие entries и hour metadata через temporary file.
- `path/1`: возвращает путь к snapshot для директории одной камеры.
- `decode/1` (private): безопасно декодирует Erlang external term.
- `validate/4` (private): отбрасывает snapshot от другой камеры, DVR root, segment duration или schema.
- `encode_entries/1` (private): сохраняет только стабильные relative paths и Unix timestamps.
- `decode_entries/2` (private): восстанавливает full paths из текущего camera path и сортирует entries.

### `SimpleMediaServer.DVR.SegmentWatcher`

Назначение: filesystem event watcher уровня одной камеры, который передаёт новые segment paths в `SegmentIndex`.

Функции:

- `start_link/1`: запускает watcher для одной камеры.
- `init/1`: вычисляет DVR path камеры и планирует старт watcher.
- `handle_info/2` для `:start_watcher`: запускает `FileSystem` рекурсивно на DVR path камеры, подписывается на события и сообщает `SegmentIndex`, что watcher доступен.
- `handle_info/2` для file events: фильтрует изменения `.m4s`, игнорирует delete/move-away events и debounce'ит повторные уведомления для одного path.
- `handle_info/2` для `{:segment_ready, path}`: вызывает `SegmentIndex.segment_created/2`.
- `start_file_system/1` (private): запускает backend `file_system` и превращает `:ignore`/ошибки в состояние unavailable.

Важное поведение:

- На Linux `file_system` использует inotify backend и требует executable `inotifywait` из пакета `inotify-tools`.
- Если watcher не стартует или останавливается, `SegmentIndex` включает polling fallback, чтобы запись всё равно становилась видимой.
- `scan_hour_dir/3` (private): сканирует одну hour directory, парсит имена `.m4s` в Unix-time и возвращает `{hour_key, entries}`.
- `scan_hour_entries/3` (private): сканирует и сортирует валидные segment entries внутри одной hour directory.
- `recent_hour_keys/0` (private): возвращает ключи текущего и предыдущего локального часа, которые используются при incremental scanning.
- `hour_key/1` (private): форматирует `NaiveDateTime` как `YYYY-MM-DD/HH`.
- `safe_ls/1` (private): безопасно читает и сортирует содержимое директории.
- `take_last_entries/3` (private): вырезает последние `N` entries из tuple-backed index.
- `entries_in_range/4` (private): вычисляет archive slice через lower/upper binary-search bounds.
- `tuple_slice/3` (private): превращает slice tuple обратно в список.
- `do_tuple_slice/4` (private): итеративно собирает один tuple slice.
- `lower_bound/3` и `do_lower_bound/4` (private): находят первую запись, чей Unix timestamp больше либо равен target.
- `upper_bound/3` и `do_upper_bound/4` (private): находят первую запись, чей Unix timestamp строго больше target.
- `schedule_refresh/1` (private): планирует следующее сообщение `:refresh`.

Важное поведение:

- Генерация live playlist больше не копирует в controller весь индекс только ради хвостового окна.
- Генерация archive playlist больше не делает линейный filter по всему segment list на каждый request; вместо этого используются binary-search bounds поверх уже отсортированного tuple в памяти.
- `SegmentIndex` теперь намеренно не раскрывает публичный API, который возвращает полный segment list; request handlers используют специализированные API, чтобы не копировать длинные архивы между процессами.

### `SimpleMediaServer.DVR.Timestamps`

Назначение: центральный модуль для парсинга timestamp и преобразований local/UTC, которые используются индексацией DVR, поиском превью и archive-запросами.

Функции:

- `parse_segment_filename/1`: парсит имена файлов вида `YYYYMMDD_HHMMSS.m4s` и переводит локальное wall-clock time в Unix-time.
- `parse_request_time/1`: парсит либо ISO8601 datetime с timezone offset, либо naive local datetime string, и переводит результат в Unix-time.
- `local_naive_to_unix/1`: интерпретирует naive datetime как локальное время хоста и переводит его в Unix-time с учётом правил timezone.
- `preview_local_from_utc_parts/6`: переводит UTC date/time parts в локальные preview directory components и minute key.
- `parse_offset_datetime/1` (private): парсит ISO8601 datetime с явным timezone offset.
- `parse_local_naive_datetime/1` (private): парсит ISO8601 naive datetime и трактует его как локальное время.
- `naive_from_compact/2` (private): парсит компактные строки `YYYYMMDD` + `HHMMSS` в `NaiveDateTime`.
- `universal_to_unix/1` (private): преобразует Erlang UTC datetime tuples в Unix seconds.
- `pad/2` (private): добавляет ведущие нули к числовым компонентам даты и времени.

### `SimpleMediaServer.DVR.PlaylistBuilder`

Назначение: строит live и VOD HLS-плейлисты из заранее подготовленных segment entries через линейную iodata-сборку.

Функции:

- `build/5`: convenience wrapper, который принимает имя камеры и относительные пути сегментов и предполагает один default `init.mp4`.
- `build_entries/4`: строит плейлист из записей, в которых уже есть и `segment_uri`, и `init_uri`.
- `mode_line/2` (private, live clause): формирует `#EXT-X-MEDIA-SEQUENCE` для live-плейлистов.
- `mode_line/2` (private, vod/default clause): формирует `#EXT-X-PLAYLIST-TYPE:VOD`.
- `endlist_line/1` (private, live clause): не добавляет `#EXT-X-ENDLIST` для live-плейлистов.
- `endlist_line/1` (private, vod/default clause): формирует `#EXT-X-ENDLIST`.
- `build_entry_lines/2` (private, empty clause): не создаёт body lines, если entries нет.
- `build_entry_lines/2` (private, populated clause): собирает chunks через prepend-and-reverse вместо повторной конкатенации списков.
- `prepend_init_chunks/3` (private): формирует первый `#EXT-X-MAP` либо пару `#EXT-X-DISCONTINUITY` + новый `#EXT-X-MAP`, если init-file сменился.
- `prepend_entry_chunks/3` (private): формирует `#EXTINF` и URI сегмента для одной записи.
- `map_line/1` (private): форматирует одну строку `#EXT-X-MAP`.
- `target_duration/1` (private, integer clause): превращает integer target duration в строку.
- `target_duration/1` (private, float clause): превращает float target duration в строку.
- `extinf_duration/1` (private): форматирует duration сегмента с тремя знаками после запятой для `#EXTINF`.

Важное поведение:

- `build_entries/4` собирает плейлист как iodata и превращает его в binary только один раз в самом конце, избегая квадратичного роста списков на длинных archive playlists.
- Когда соседние сегменты используют разные `init_uri`, `build_entries/4` вставляет `#EXT-X-DISCONTINUITY` перед новым `#EXT-X-MAP`.
- Именно этот механизм сохраняет работоспособность archive playback после рестартов `ffmpeg`.

### `SimpleMediaServer.DVR.InitMap`

Назначение: управляет epoch-based init segments для DVR playback при рестартах.

Постоянный контракт:

- `init.mp4` всегда указывает на текущий init-file.
- `init-<from>.mp4` является immutable и привязан к одной recording epoch.
- `init_map.json` хранит ranges:
  - `from`: включительная начальная Unix-секунда
  - `to`: включительная конечная Unix-секунда или отсутствует для активной эпохи
  - `init`: имя init-файла для этой эпохи

Функции:

- `resolver/2`: возвращает request-scoped resolver, который заранее загружает persisted ranges для одной камеры.
- `init_uri_for_segment/2`: определяет корректный HTTP init URI для времени сегмента, используя уже загруженный resolver.
- `init_uri_for_segment/3`: определяет корректный HTTP init URI для времени сегмента, а если map недоступен, fallback-ится к `/dvr/<camera>/init.mp4`.
- `init_path_for_segment/2`: определяет корректный filesystem init path для времени сегмента, используя уже загруженный resolver.
- `init_path_for_segment/3`: определяет корректный filesystem init path для времени сегмента, с тем же fallback-поведением.
- `default_init_uri/1`: возвращает URI текущего init-файла `/dvr/<camera>/init.mp4`.
- `default_init_path/2`: возвращает filesystem path текущего `init.mp4`.
- `epoch_filename/1`: форматирует Unix start time в `init-<from>.mp4`.
- `load/2`: загружает и декорирует `init_map.json` производными URI/path fields.
- `bootstrap_legacy_epoch/2`: мигрирует legacy camera directory с одним init-файлом, копируя `init.mp4` в versioned init file, связанный с самым ранним известным сегментом.
- `start_epoch/3`: создаёт или продвигает активную эпоху, сохраняет новый map и перепривязывает `init.mp4` к новому epoch file.
- `init_file_for_segment/2` (private): ищет, какой persisted init-file покрывает Unix-time конкретного сегмента внутри уже загруженного списка ranges.
- `load_or_default/2` (private): загружает persisted ranges или возвращает `[]`, если map ещё не существует.
- `load_persisted_ranges/2` (private): читает и валидирует `init_map.json`, но сначала проверяет ETS-cache по пути файла и version metadata.
- `load_persisted_ranges_from_disk/1` (private): читает и декодирует JSON-файл, когда cache пуст или устарел.
- `decode_persisted_range/1` (private, valid-map clause): валидирует одну JSON range record и переводит её во внутренний формат.
- `decode_persisted_range/1` (private, fallback clause): отбрасывает невалидные range records.
- `decorate_range/3` (private): добавляет к persisted range поля `init_uri` и `init_path`.
- `next_epoch_from/2` (private, empty clause): использует запрошенное start time, если предыдущих эпох нет.
- `next_epoch_from/2` (private, existing clause): гарантирует монотонность epoch starts, при необходимости увеличивая timestamp.
- `roll_ranges_forward/3` (private): закрывает предыдущий открытый диапазон, убирает дублирующийся start, добавляет новую активную эпоху и сортирует ranges по убыванию.
- `write_persisted_ranges/3` (private): атомарно пишет `init_map.json` через временный файл.
- `point_current_init/3` (private): перепривязывает `init.mp4` к текущему epoch file через symlink.
- `earliest_segment_unix/1` (private): сканирует существующие segment files и находит самый ранний известный Unix timestamp.
- `copy_if_missing/2` (private): копирует файл только в том случае, если target ещё не существует.
- `matches_unix?/2` (private, open-range clause): проверяет попадание в активный диапазон без конца.
- `matches_unix?/2` (private, closed-range clause): проверяет попадание в закрытый persisted range.
- `decode_to/1` (private, integer clause): принимает integer `to` value.
- `decode_to/1` (private, fallback clause): нормализует отсутствующий или невалидный `to` в `nil`.
- `init_map_path/2` (private): возвращает путь к `init_map.json`.
- `camera_path/2` (private): возвращает базовую директорию камеры.
- `init_uri/2` (private): форматирует `/dvr/<camera>/<init-file>`.
- `init_path/3` (private): возвращает абсолютный filesystem path конкретного init-файла.
- `persisted_ranges_or_empty/2` (private): загружает persisted ranges и нормализует любые ошибки в `[]` для request-scoped resolver.
- `cache_persisted_ranges/2` (private): обновляет ETS-cache после успешной записи.
- `ensure_cache_table/0` (private): лениво создаёт ETS cache table с `read_concurrency`.
- `cache_version/1` (private): вычисляет cache version tuple из file metadata.
- `safe_init_filename?/1` (private): отклоняет небезопасные имена файлов с семантикой path traversal.

Важное поведение:

- Request handlers могут загрузить один resolver на всю обработку camera request и переиспользовать его для каждого сегмента в генерируемом playlist.
- `init_map.json` также кешируется в ETS между запросами, поэтому повторные lookup больше не перечитывают и не декодируют файл заново для каждого сегмента.
- Успешные записи сразу обновляют ETS-cache, поэтому смена epoch становится видна без ожидания следующего cache miss.

### `SimpleMediaServer.Archive.Export`

Назначение: экспортирует архивный интервал в downloadable MP4 через `ffmpeg`.

Функции:

- `create/4`: строит временный MP4-файл, указывая `ffmpeg` на archive HLS playlist URL самого приложения, выполняет remux с `-c copy` и возвращает путь к временному файлу.

Операционная заметка:

- Экспорт использует HTTP loopback к тому же серверу вместо того, чтобы собирать MP4 напрямую средствами Elixir.

### `SimpleMediaServer.Previews.Generator`

Назначение: генерирует небольшие MP4-превью из последнего сегмента камеры.

Функции:

- `generate/1`: находит последний индексированный сегмент, вычисляет имя и путь preview-файла, определяет корректный epoch init-file и запускает генерацию, если превью ещё не существует.
- `format_duration_arg/1` (integer clause): превращает integer preview duration в строку.
- `format_duration_arg/1` (float clause): превращает float preview duration в строку, удаляя лишние хвостовые нули.
- `preview_ffmpeg_args/4`: строит `ffmpeg` CLI, используемый для генерации preview MP4 из `concat:init|segment`.
- `run_preview_ffmpeg/4` (private): выполняет `ffmpeg`, логирует ошибки и возвращает `:ok` или `:error`.

Важное поведение:

- Генерация превью намеренно идемпотентна на уровне одной минуты, потому что работа пропускается, если preview-файл уже существует.
- Генерация также пропускается, если ожидаемый init-файл отсутствует, что предотвращает создание битых превью после рестартов.

### `SimpleMediaServer.Previews.Scheduler`

Назначение: периодический триггер для задач генерации превью.

Функции:

- `start_link/1`: запускает scheduler GenServer.
- `init/1`: читает конфиг и планирует первый preview tick.
- `handle_info/2` для `:tick`: запускает по одной background preview task на каждую enabled-камеру и планирует следующий tick.
- `schedule_tick/1` (private): планирует следующий tick в миллисекундах.

### `SimpleMediaServer.Retention.Cleaner`

Назначение: удаляет старые DVR-директории в соответствии с per-camera retention settings.

Функции:

- `cleanup/2`: проходит по списку камер и применяет cleanup для каждой валидной `%Camera{}`.
- `cleanup_camera/3` (private, guard clause): ничего не делает, если `retention_days` отсутствует, не является числом или отрицателен.
- `cleanup_camera/3` (private, normal clause): вычисляет retention window в миллисекундах и сканирует директорию камеры.
- `cleanup_day/4` (private): удаляет целую day directory, если её конец старше retention; иначе сканирует вложенные hour subdirectories.
- `cleanup_hour/5` (private): удаляет hour directory, если её конец старше retention.
- `day_end_ms/1` (private): преобразует `YYYY-MM-DD` в локальный timestamp конца дня в миллисекундах.
- `hour_end_ms/2` (private): преобразует `YYYY-MM-DD` + `HH` в локальный timestamp конца часа в миллисекундах.
- `safe_ls/1` (private): безопасно читает содержимое директории или возвращает `[]` при ошибке.

### `SimpleMediaServer.Retention.Scheduler`

Назначение: периодический триггер для cleanup по retention.

Функции:

- `start_link/1`: запускает scheduler GenServer.
- `init/1`: планирует первый cleanup tick, используя сохранённый конфиг.
- `handle_info/2` для `:tick`: по возможности перечитывает конфиг с диска, запускает cleanup и затем планирует следующий tick.
- `schedule_tick/1` (private): планирует следующий tick в минутах.

Операционная заметка:

- Этот модуль является единственным местом, где конфиг явно перечитывается в рантайме.

### `SimpleMediaServer.Web.Router`

Назначение: HTTP surface приложения, реализованный через `Plug.Router`.

Безопасность management API:

- `/api/streams*` защищён plug'ом `SimpleMediaServer.Web.ManagementAuth` до routing.
- По умолчанию принимаются только прямые loopback-запросы.
- Если запрос прошёл через proxy, `X-Forwarded-For` и `X-Real-IP` также должны указывать на loopback-клиентов, если remote-управление явно не включено.
- `SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN` требует валидный bearer/header token для всех management-запросов.
- Remote-управление требует одновременно `SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE=true` и валидный токен.
- Статический UI `/admin` намеренно отделён от management authorization; его API-вызовы всё равно защищены auth для `/api/streams*`.

Маршруты:

- `GET /admin`: отдаёт встроенную web-панель администрирования и мониторинга.
- `GET /admin/:asset`: отдаёт JavaScript и CSS assets панели.
- `GET /api/streams`: список stream config и runtime state.
- `GET /api/streams/:name`: один поток.
- `GET /api/streams/:name/ffprobe`: последняя сохранённая информация `ffprobe` выбранного потока.
- `POST /api/streams`: добавить поток и запустить его camera subtree.
- `PUT /api/streams/:name` и `PATCH /api/streams/:name`: изменить поток и перезапустить camera subtree.
- `POST /api/streams/:name/start`: выставить `enabled: true` и перезапустить поток.
- `POST /api/streams/:name/stop`: выставить `enabled: false` и остановить запись.
- `DELETE /api/streams/:name`: удалить поток из конфига и остановить его runtime subtree.
- `GET /dvr/*path_parts`: отдаёт сырые файлы из `dvr_root` с защитой от path traversal.
- `GET /:camera/dvr.m3u8`: archive playlist по query parameters.
- `GET /:camera/recording_status.json`: непрерывные диапазоны записи.
- `GET /:camera/preview.mp4`: последнее превью.
- `GET /:camera/:year/:month/:day/:hour/:minute/:resource`: превью по timestamp.
- `GET /:camera/:resource`: alias live playlist, archive playlist по resource-имени или archive MP4 export.

Функции:

- `maybe_log_request/2` (private): пропускает access logging для настроенных hot media paths и делегирует остальные запросы в `Plug.Logger`.
- `hot_media_request?/1` (private): распознаёт `/dvr/*`, alias live playlist и archive playlist resources, которые должны обходить request logging.
- `dvr_cache_control/1` (private): возвращает `immutable` cache headers для `.m4s` и versioned `init-<ts>.mp4`, оставляя mutable файлы вроде `init.mp4` без кеширования.
- `inside_root?/2` (private): гарантирует, что запрошенный статический DVR path остаётся внутри `dvr_root`.

Важное поведение:

- Hot media paths больше не проходят через `Plug.Logger`, что снижает объём access-log traffic для HLS и DVR.
- Само приложение помечает immutable segment files и versioned init-files как cacheable на год; если `/dvr/` напрямую отдаёт nginx, его headers по-прежнему имеют приоритет.

### `SimpleMediaServer.Web.ManagementAuth`

Назначение: Plug, защищающий runtime routes управления потоками.

Функции:

- `init/1`: возвращает plug options.
- `call/2`: применяет auth только к `/api/streams*`.
- `remote_allowed?/1` (private): разрешает запрос, если включено remote-управление или запрос локальный.
- `local_request?/1` (private): требует loopback `remote_ip` и loopback forwarded client headers.
- `forwarded_ips/1` (private): извлекает IP из `X-Forwarded-For` и `X-Real-IP`.
- `token_allowed?/1` (private): разрешает локальный доступ без токена только если токен не настроен; remote-доступ всегда требует настроенный валидный токен.
- `provided_tokens/1` (private): читает bearer token и `X-Management-Token`.
- `secure_equal?/2` (private): сравнивает token values без утечки prefix timing.

### `SimpleMediaServer.Web.AdminController`

Назначение: отдаёт статическую browser-панель администрирования из `priv/admin`.

Функции:

- `index/1`: отдаёт `priv/admin/index.html`.
- `asset/2`: отдаёт allowlisted assets, например `app.js` и `styles.css`.
- `serve_file/3` (private): разрешает assets через `Application.app_dir/2`, выставляет content type и `no-cache`, затем отправляет файл.

Панель использует:

- `/api/streams*` для управления потоками.
- `/:camera/recording_status.json` для диапазонов архива.
- `/:camera/live.m3u8` для live HLS.
- `/:camera/whep/` для live WebRTC, если настроен SRS/nginx WHEP proxy. Оператор может переопределить WHEP origin в браузере, когда сама admin-панель открыта через порт `3000`.
- `/:camera/dvr.m3u8?start=<ISO>&end=<ISO>` и `/:camera/archive-:from-:duration.mp4` для archive playback/export.

### `SimpleMediaServer.Web.StreamController`

Назначение: HTTP JSON controller для runtime-управления потоками.

Функции:

- `index/1`: возвращает status maps всех потоков.
- `show/2`: возвращает status map одного потока.
- `ffprobe/2`: возвращает последнюю сохранённую информацию `ffprobe` одного потока.
- `create/1`: читает JSON camera object и вызывает `Streams.add/1`.
- `update/2`: читает JSON patch object и вызывает `Streams.modify/2`.
- `delete/2`: вызывает `Streams.delete/1`.
- `start/2`: вызывает `Streams.start/1`.
- `stop/2`: вызывает `Streams.stop/1`.
- `read_json_object/1` (private): читает и декодирует ограниченный JSON request body.
- `read_body/2` (private): накапливает Plug request body до 1 MB.
- `send_error/2` (private): переводит domain errors в JSON HTTP responses.

### `SimpleMediaServer.Web.ControllerHelpers`

Назначение: небольшие общие HTTP helper-функции.

Функции:

- `fetch_camera/1`: валидирует существование камеры и возвращает `{config, camera}` context для controller-слоя.
- `send_json/3`: JSON-энкодит тело ответа, выставляет content type и отправляет response.

### `SimpleMediaServer.Web.LiveController`

Назначение: отдаёт синтетический live HLS playlist для камеры.

Функции:

- `show/2`: получает config камеры, запрашивает live window через `SegmentIndex.live_entries/2`, определяет per-segment init URI через один общий `InitMap` resolver, строит live playlist и возвращает его с `no-cache`.

### `SimpleMediaServer.Web.ArchiveController`

Назначение: отдаёт archive playlists и on-demand MP4 exports.

Функции:

- `playlist_from_query/3`: парсит `start` и `end` из query params и делегирует генерацию archive playlist.
- `playlist_from_resource/3`: парсит resource-имена вида `index-<from>-<duration>.fmp4.m3u8` и делегирует генерацию archive playlist.
- `export_mp4/3`: парсит resource-имена вида `archive-<from>-<duration>.mp4` и делегирует MP4 export.
- `playlist/4` (private): запрашивает точный archive interval через `SegmentIndex.entries_in_range/3`, определяет init URI через один общий `InitMap` resolver, строит VOD playlist и отправляет его клиенту.
- `do_export_mp4/4` (private): запускает `Archive.Export.create/4` в supervised async task, стримит результат клиенту и вскоре после этого удаляет временный файл.

Деталь реализации:

- Для archive selection используются включительные границы по Unix timestamp сегмента.
- Archive requests больше не запрашивают и не фильтруют линейно полный in-memory snapshot сегментов.
- Archive playlists могут пересекать несколько init-эпох, потому что каждый выбранный сегмент несёт свой `init_uri`.

### `SimpleMediaServer.Web.PreviewController`

Назначение: отдаёт preview MP4, включая byte-range responses для media players.

Функции:

- `show/8`: разрешает timestamped preview request, переводит UTC parts из запроса в локальные components preview directory и отдаёт точное либо ближайшее превью.
- `latest/2`: отдаёт самое свежее превью для камеры.
- `latest_preview_path/2` (private): предпочитает lookup по индексу и fallback-ится к сканированию файловой системы.
- `latest_preview_path_from_index/2` (private): сначала проверяет самый свежий индексированный сегмент и пытается определить соответствующий preview path.
- `latest_preview_path_from_filesystem/2` (private): сканирует day directories в обратном порядке, если lookup по индексу не нашёл превью.
- `latest_preview_in_day/1` (private): сканирует hour directories в обратном порядке внутри одного дня.
- `latest_preview_in_dir/1` (private): выбирает лексикографически самый поздний preview candidate внутри одной hour directory.
- `preview_parts_from_unix/1` (private): переводит Unix timestamp сегмента в preview day/hour/minute components.
- `resolve_preview_path/3` (private): сначала пытается найти точный preview path, затем fallback-ится к ближайшему превью в той же директории.
- `fetch_camera_config/1` (private): локальная обёртка над `ControllerHelpers.fetch_camera/1`.
- `parse_preview_resource/1` (private): парсит `<ss>-preview.mp4` и извлекает запрошенные секунды.
- `nearest_preview_path/2` (private): выбирает ближайшую минуту превью в пределах fallback window.
- `list_preview_candidates/1` (private): перечисляет preview-файлы и извлекает их minute keys.
- `descending_ls/1` (private): безопасно читает директорию и сортирует содержимое по убыванию.
- `requested_minute/1` (private): извлекает минутную часть из preview minute key.
- `serve_preview/2` (private): получает stat файла, выставляет headers и решает, отдавать ли весь файл или только диапазон.
- `send_preview_file/3` (private): отдаёт полный preview, byte range или возвращает `416` для невалидного диапазона.
- `preview_range/2` (private): читает request header `Range` и определяет, нужно ли отдавать полный или частичный контент.
- `parse_range_header/2` (private, bytes clause): парсит `Range: bytes=...`.
- `parse_range_header/2` (private, fallback clause): отклоняет неподдерживаемые range syntax.
- `build_range/3` (private, empty clause): отклоняет пустую range specification.
- `build_range/3` (private, suffix clause): обрабатывает запросы вида `bytes=-N`.
- `build_range/3` (private, open-ended clause): обрабатывает запросы вида `bytes=N-`.
- `build_range/3` (private, bounded clause): обрабатывает запросы вида `bytes=N-M`.

Важное поведение:

- Controller отдаёт `video/mp4` с `accept-ranges: bytes`.
- Lookup превью сделан устойчивым: ответ может быть найден либо через in-memory index, либо через прямое сканирование файловой системы.

### `SimpleMediaServer.Web.StatusController`

Назначение: возвращает диапазоны записи одной камеры в JSON-форме, которую ожидают клиенты.

Функции:

- `show/2`: валидирует камеру, получает ranges через `SegmentIndex.ranges/1`, возвращает `404`, если диапазонов нет, иначе отдаёт JSON со `stream` и `ranges`.

## Частые сценарии для разработчика

### Если нужно изменить ingest-поведение

Начинать отсюда:

- `SimpleMediaServer.Camera.FFmpegArgs`
- `SimpleMediaServer.Camera.FFmpegRunner`
- `SimpleMediaServer.DVR.InitMap`

Почему:

- `FFmpegArgs` определяет точную CLI-команду.
- `FFmpegRunner` определяет lifecycle процесса и поведение при рестарте.
- `InitMap` определяет, как рестарты влияют на долговременное воспроизведение DVR-архива.

### Если нужно изменить воспроизведение архива

Начинать отсюда:

- `SimpleMediaServer.DVR.SegmentIndex`
- `SimpleMediaServer.DVR.PlaylistBuilder`
- `SimpleMediaServer.DVR.InitMap`
- `SimpleMediaServer.Web.ArchiveController`

### Если нужно изменить превью

Начинать отсюда:

- `SimpleMediaServer.Previews.Generator`
- `SimpleMediaServer.Previews.Scheduler`
- `SimpleMediaServer.Web.PreviewController`

### Если нужно изменить политику retention

Начинать отсюда:

- `SimpleMediaServer.Retention.Cleaner`
- `SimpleMediaServer.Retention.Scheduler`
- `SimpleMediaServer.DVR.Timestamps`

## Известные ограничения

- Большая часть конфига не hot-reloadится. На практике изменение topology камер и большинства runtime-параметров по-прежнему требует перезапуска приложения.
- Timestamp сегмента извлекается из локального wall-clock time, зашитого в filename, поэтому timezone хоста имеет значение.
- И генерация превью, и воспроизведение архива зависят от корректного состояния `init_map.json`.
- HTTP-слой намеренно сделан тонким. Большая часть поведения сосредоточена в файловых соглашениях и состоянии GenServer, а не в отдельном domain layer.
