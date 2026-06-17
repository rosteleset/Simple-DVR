# `SesameDvr.DVR.SegmentIndex`

Файл: `lib/sesame_dvr/dvr/segment_index.ex`.

`SegmentIndex` - per-camera GenServer и фасад чтения, который держит быстрый
in-memory/hot-tail индекс сегментов камеры, строит live/archive HLS playlists,
отдаёт ranges/latest/entries для playback API и синхронизирует своё состояние с
catalog storage. В multi-volume/catalog режиме он совмещает данные `CatalogReader`
с горячими segment events, чтобы свежая запись была видна до полной
материализации индексов.

Модуль также обрабатывает retention notifications: удалённые часы/сегменты
выбрасываются из in-memory state, а при подозрении на рассинхронизацию
запускается reconciliation по hour directories. Для тяжёлых lookup-ов есть
native resource (`SesameDvr.Native.SegmentIndex`), но все paths имеют Elixir
fallback.

## Основные структуры данных

- `state.camera`, `state.camera_path`, `state.dvr_root` - контекст камеры и
  корня архива.
- `state.entries_array`, `state.total_count`, `state.latest_entry` - компактный
  отсортированный массив всех известных segment entries.
- `state.historical_entries`/`state.historical_ranges` - старые часы, которые
  редко меняются.
- `state.recent_hour_entries`/`state.recent_hour_keys` - горячая голова архива,
  где возможны append/reorder/commit события.
- `state.pending_segment_paths` - coalesced segment events, ожидающие применения.
- `state.hour_metadata` и `state.hour_metadata_dirty_keys` - snapshot metadata
  hour directories для обнаружения изменений/удалений.
- `state.live_sequence_by_identity` и `state.live_hls_timeline_*` - стабильность
  live HLS media sequence/tfdt timeline между запросами.
- `state.native_resource` - optional native index для быстрых range/playlist
  операций.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

## Публичный API и нормализация входных событий

### `start_link`
Параметры: `%Camera{} = camera`.
Назначение: Запускает per-camera `SegmentIndex` GenServer под именем из `Names.segment_index/1`; на вход получает struct камеры.
### `ensure_started`
Параметры: `%Camera{} = camera`.
Назначение: Делегирует старт/проверку shard-backed segment index через `SegmentIndexShard.ensure_started/1`.
### `stop`
Параметры: `camera_name when is_binary(camera_name)`.
Назначение: Останавливает segment index камеры через shard layer по техническому имени камеры.
### `live_entries`
Параметры: `camera_name, window when is_binary(camera_name) and is_integer(window) and window >= 0`.
Назначение: Возвращает последние `window` live entries; в catalog storage режиме предпочитает snapshot+hot overlay, иначе обращается к process state.
### `catalog_live_entries_snapshot_reply`
Параметры:
- `camera_name, window`
- `state, entries, total_count, window when is_list(entries) and is_integer(total_count)`
- `_state, _entries, _total_count, _window`
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `hot_live_entries_snapshot`
Параметры: `camera_name, window`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `call_segment_index`
Параметры: `camera_name, message`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `explicit_storage_mode?`
Параметры: ``.
Назначение: Проверяет, включён ли explicit/catalog storage mode через текущий `Config.Store`.
### `normalize_live_playlist_opts`
Параметры:
- `opts when is_list(opts)`
- `_opts`
Назначение: Готовит entries/options или ответ HLS playlist для live/archive playback path.
### `valid_live_hls_session_id`
Параметры:
- `value when is_binary(value)`
- `_value`
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `live_playlist`
Параметры: `camera_name, window, opts when is_binary(camera_name) and is_integer(window) and window >= 0 and is_list(opts)`.
Назначение: Строит live HLS playlist для окна сегментов; валидирует live HLS session id и выбирает catalog/hot/process path.
### `entries_in_range`
Параметры:
- `camera_name, from_unix, to_unix when is_binary(camera_name) and is_integer(from_unix) and from_unix >= 0 and is_integer(to_unix) and   to_unix >= 0`
- `_entries_array, 0, _from_unix, _to_unix`
- `entries_array, total_count, from_unix, to_unix`
Назначение: Возвращает segment entries в Unix-диапазоне `[from_unix, to_unix]`, используя catalog snapshot или GenServer call.
### `archive_playlist`
Параметры: `camera_name, from_unix, to_unix, mode \\ :vod when is_binary(camera_name) and is_integer(from_unix) and from_unix >= 0 and is_integer(to_unix) and   to_unix >= 0 and mode in [:vod, :event]`.
Назначение: Строит архивный HLS playlist для диапазона времени в режиме `:vod` или `:event`.
### `latest_entry`
Параметры:
- `camera_name when is_binary(camera_name)`
- `_historical_entries, recent_entries when recent_entries != []`
- `historical_entries, _recent_entries`
Назначение: Возвращает последний известный segment entry камеры, с catalog-aware fast path.
### `hot_latest_entry`
Параметры: `camera_name, timeout_ms \\ 500 when is_binary(camera_name)`.
Назначение: Читает последний entry только из hot in-memory process state с коротким timeout.
### `ranges`
Параметры: `camera_name when is_binary(camera_name)`.
Назначение: Возвращает merged ranges архива камеры, объединяя catalog ranges и hot overlay там, где это нужно.
### `hot_ranges`
Параметры: `camera_name, timeout_ms \\ 500 when is_binary(camera_name)`.
Назначение: Возвращает ranges только из локального hot state процесса.
### `pid`
Параметры: `camera_name when is_binary(camera_name)`.
Назначение: Возвращает pid зарегистрированного segment index процесса камеры или `nil`.
### `state_snapshot`
Параметры: `camera_name, timeout_ms \\ 500 when is_binary(camera_name)`.
Назначение: Снимает диагностический snapshot state процесса камеры с ограниченным timeout.
### `segment_created`
Параметры: `camera_name, full_path, metadata \\ %{} when is_binary(camera_name) and is_binary(full_path)`.
Назначение: Асинхронно сообщает segment index о созданном/закоммиченном сегменте и передаёт metadata writer-а.
### `segment_created_pid`
Параметры: `pid, full_path, metadata \\ %{} when is_pid(pid) and is_binary(full_path)`.
Назначение: Отправляет событие `segment_created` напрямую в известный pid без registry lookup.
### `archive_changed`
Параметры: `camera_name, reason \\ :external when is_binary(camera_name)`.
Назначение: Сигнализирует, что архив камеры поменялся внешним процессом или runtime событием, и инициирует refresh/reconciliation.
### `retention_deleted`
Параметры: `camera_name, details when is_binary(camera_name) and is_map(details)`.
Назначение: Передаёт в segment index информацию о сегментах/часах, удалённых retention, чтобы state не продолжал считать их доступными.
### `runtime_stopped`
Параметры: `camera_name when is_binary(camera_name)`.
Назначение: Помечает runtime камеры остановленным, отменяя дальнейшие активные refresh/reconcile scheduling decisions.
### `segment_index_call`
Параметры: `camera_name, message, timeout \\ 5000`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `segment_index_cast`
Параметры: `camera_name, message`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `lookup_segment_index`
Параметры: `camera_name`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `segment_metadata`
Параметры:
- `metadata when is_map(metadata)`
- `metadata when is_list(metadata)`
- `_metadata`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `normalize_segment_metadata`
Параметры:
- `metadata when is_map(metadata)`
- `_metadata`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `normalize_duration_metadata`
Параметры:
- `%{duration: duration} = metadata when is_number(duration) and duration > 0`
- `_metadata`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_duration_exact`
Параметры: `normalized, raw_metadata`.
Назначение: Условно добавляет поле в metadata/entry только если значение валидно для этого ключа.
### `maybe_put_storage_metadata`
Параметры: `normalized, raw_metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_writer_metadata`
Параметры: `normalized, raw_metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_entry_metadata`
Параметры: `normalized, raw_metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_integer_metadata`
Параметры:
- `metadata, key, value when is_integer(value)`
- `metadata, _key, _value`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_positive_integer_metadata`
Параметры:
- `metadata, key, value when is_integer(value) and value > 0`
- `metadata, _key, _value`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_binary_metadata`
Параметры:
- `metadata, key, value when is_binary(value)`
- `metadata, _key, _value`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_byterange_metadata`
Параметры:
- `metadata, key, %{offset: offset, length: length} when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0`
- `metadata, _key, _value`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `runtime_active?`
Параметры: `%Camera{} = camera`.
Назначение: Проверяет runtime state камеры через `Camera.RuntimeState`, чтобы не планировать лишние refresh при остановленной камере.
### `recent_reconciliation_enabled?`
Параметры: `%Config{}, %Camera{}`.
Назначение: Возвращает флаг включения recent-hour reconciliation; сейчас оставлен включённым для всех config/camera.
## GenServer lifecycle и callbacks

### `init`
Параметры: `%Camera{} = camera`.
Назначение: Строит начальный state GenServer-а: config, paths, режим catalog storage, refresh intervals, pending queues, live sequence state и native resource.
### `handle_call`
Параметры:
- `{:live_entries, window}, _from, state`
- `{:catalog_live_entries_snapshot, entries, total_count, window}, _from, state`
- `{:hot_live_entries_snapshot, window}, _from, state`
- `{:hot_entries_in_range_snapshot, from_unix, to_unix}, _from, state`
- `{:live_playlist, window}, _from, state`
- `{:live_playlist, window, opts}, _from, state`
- `{:hot_live_playlist_snapshot, window}, _from, state`
- `{:hot_live_playlist_snapshot, window, opts}, _from, state`
- `{:catalog_live_playlist_snapshot, entries, total_count, window}, _from, state`
- `{:catalog_live_playlist_snapshot, entries, total_count, window, opts}, _from, state`
- `{:entries_in_range, from_unix, to_unix}, _from, state`
- `{:archive_playlist, from_unix, to_unix, mode}, _from, state`
- `:latest_entry, _from, state`
- `:hot_latest_entry, _from, state`
- `:ranges, _from, state`
- `:hot_ranges, _from, state`
Назначение: Обрабатывает синхронные запросы к process state: live/archive entries, playlists, snapshots, ranges и latest entry.
### `live_playlist_handle_call`
Параметры: `state, window, opts`.
Назначение: Готовит entries/options или ответ HLS playlist для live/archive playback path.
### `hot_live_playlist_snapshot_handle_call`
Параметры: `state, window, opts`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `catalog_live_playlist_snapshot_handle_call`
Параметры: `state, entries, total_count, window, opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `handle_cast`
Параметры:
- `:runtime_stopped, state`
- `{:retention_deleted, details}, %{catalog_storage_mode: true} = state`
- `{:retention_deleted, details}, %{refresh_in_progress: true} = state`
- `{:retention_deleted, details}, %{reconciliation_in_progress: true} = state`
- `{:retention_deleted, details}, state`
- `{:segment_created, full_path}, %{refresh_in_progress: true} = state`
- `{:segment_created, full_path, metadata}, %{refresh_in_progress: true} = state`
- `{:segment_created, full_path}, %{reconciliation_in_progress: true} = state`
- `{:segment_created, full_path, metadata}, %{reconciliation_in_progress: true} = state`
- `{:segment_created, full_path}, state`
- `{:segment_created, full_path, %{writer_committed: true} = metadata}, state`
- `{:segment_created, full_path, metadata}, state`
- `:archive_changed, %{catalog_storage_mode: true} = state`
- `:archive_changed, state`
- `{:archive_changed, _reason}, %{catalog_storage_mode: true} = state`
- `{:archive_changed, reason}, %{runtime_active: false} = state when is_binary(reason)`
- `{:archive_changed, reason}, %{refresh_in_progress: true} = state`
- `{:archive_changed, reason}, %{reconciliation_in_progress: true} = state`
- `{:archive_changed, reason}, state`
Назначение: Обрабатывает async события runtime: новые сегменты, retention delete, остановка runtime и archive changed notifications.
### `handle_info`
Параметры:
- `{:segment_index_message, camera_name, message}, %{camera: %{name: camera_name}} = state`
- `{:segment_index_message, _camera_name, _message}, state`
- `:refresh, %{catalog_storage_mode: true} = state`
- `:refresh, %{runtime_active: false} = state`
- `:refresh, %{refresh_in_progress: true} = state`
- `:refresh, %{reconciliation_in_progress: true} = state`
- `:refresh, %{polling_enabled: false} = state`
- `:refresh, state`
- `{:refresh_complete, refresh}, state`
- `:apply_pending_segment_paths, %{refresh_in_progress: true} = state`
- `:apply_pending_segment_paths, %{reconciliation_in_progress: true} = state`
- `:apply_pending_segment_paths, state`
- `:reconcile_tick, %{reconcile_current: nil, reconcile_queue: []} = state`
- `:reconcile_tick, %{reconcile_current: nil, reconcile_queue: [work | rest]} = state`
- `:reconcile_tick, state`
- `{:reconciliation_queue_complete, reason, queue}, %{reconciliation_in_progress: true, reconcile_current: :queue, reconcile_reason: reason} = state`
- `{:reconciliation_queue_complete, _reason, _queue}, state`
- `:reconcile_check, %{catalog_storage_mode: true} = state`
- `:reconcile_check, %{runtime_active: false} = state`
- `:reconcile_check, %{recent_reconciliation_enabled: false} = state`
- `:reconcile_check, %{refresh_in_progress: true} = state`
- `:reconcile_check, %{reconciliation_in_progress: true} = state`
- `:reconcile_check, state`
- `{:reconcile_work_complete, work, result}, %{reconcile_current: work} = state`
- `{:reconcile_work_complete, _work, _result}, state`
- `{:heap_shrink, token}, %{heap_shrink_token: token} = state`
- `{:heap_shrink, _token}, state`
Назначение: Обрабатывает внутренние delayed messages: refresh, reconciliation queue/work, pending segment apply и heap shrink.
## Read path, catalog snapshots, live HLS и hot overlay

### `maybe_schedule_heap_shrink`
Параметры: `state`.
Назначение: Выполняет условный side-effect или обновление state, если выполнены guard/конфигурационные условия.
### `reschedule_heap_shrink_timer`
Параметры: `state, after_ms`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `cancel_heap_shrink_timer`
Параметры:
- `%{heap_shrink_timer_ref: nil} = state`
- `%{heap_shrink_timer_ref: timer_ref} = state`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `heap_shrink_due?`
Параметры: ``.
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `process_memory_bytes`
Параметры: ``.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `live_entries_reply`
Параметры:
- `%{native_resource: resource} = state, window when not is_nil(resource)`
- `state, window`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `live_entries_reply_elixir`
Параметры: `state, window`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `live_playlist_reply_with_state`
Параметры:
- `%{native_resource: resource} = state, window, opts when not is_nil(resource)`
- `state, window, opts`
Назначение: Готовит entries/options или ответ HLS playlist для live/archive playback path.
### `hot_live_playlist_snapshot_reply_with_state`
Параметры:
- `%{catalog_storage_mode: true, total_count: total_count} = state, window, opts when total_count > 0`
- `state, _window, _opts`
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `catalog_live_playlist_snapshot_reply_with_state`
Параметры:
- `state, entries, total_count, window, opts when is_list(entries) and is_integer(total_count)`
- `state, _entries, _total_count, _window, _opts`
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `entries_in_range_reply`
Параметры:
- `%{native_resource: resource} = state, from_unix, to_unix when not is_nil(resource)`
- `state, from_unix, to_unix`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `entries_in_range_reply_elixir`
Параметры: `state, from_unix, to_unix`.
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `archive_playlist_reply`
Параметры:
- `%{native_resource: resource} = state, from_unix, to_unix, mode when not is_nil(resource)`
- `state, from_unix, to_unix, mode`
Назначение: Готовит entries/options или ответ HLS playlist для live/archive playback path.
### `native_archive_playlist_fallback`
Параметры:
- `resource, state, from_unix, to_unix, :vod`
- `_resource, _state, _from_unix, _to_unix, :event`
Назначение: Готовит entries/options или ответ HLS playlist для live/archive playback path.
### `latest_entry_reply`
Параметры:
- `%{native_resource: resource} = state when not is_nil(resource)`
- `state`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `ranges_reply`
Параметры:
- `%{native_resource: resource} = state when not is_nil(resource)`
- `state`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `catalog_entries_in_range`
Параметры: `state, from_unix, to_unix`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_live_entries`
Параметры: `state, window`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_live_playlist`
Параметры: `state, window, live_opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_archive_playlist`
Параметры: `state, from_unix, to_unix, mode`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_ranges`
Параметры: `state`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_latest_entry`
Параметры: `state`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_reader_opts`
Параметры: ``.
Назначение: Формирует options для `CatalogReader`: cache policy, overlay flags и другие параметры catalog read path.
### `catalog_entries_in_range_snapshot`
Параметры: `camera_name, from_unix, to_unix`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_entries_in_range_snapshot_reply`
Параметры: `camera_name, from_unix, to_unix`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `hot_entries_in_range_snapshot`
Параметры: `camera_name, from_unix, to_unix`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `catalog_archive_playlist_snapshot`
Параметры: `camera_name, from_unix, to_unix, mode`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_playlist_entries`
Параметры: `config, camera_name, entries`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_playlist_entry_opts`
Параметры: `entries`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `missing_self_initializing_metadata?`
Параметры: `entry`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `catalog_latest_entry_snapshot`
Параметры: `camera_name`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `hot_latest_entry_snapshot`
Параметры: `camera_name`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `catalog_ranges_snapshot`
Параметры: `camera_name`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_live_entries_snapshot`
Параметры: `camera_name, window`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `hot_live_playlist_snapshot`
Параметры: `camera_name, window, opts`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `catalog_live_playlist_snapshot`
Параметры: `camera_name, window, opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `build_live_playlist`
Параметры: `config, camera_name, entries, media_sequence, segment_duration, base_time_us, fragment_sequence, opts`.
Назначение: Собирает HLS playlist из подготовленных entries, media sequence и live fMP4 timeline параметров.
### `live_playlist_entries`
Параметры: `config, camera_name, entries, base_time_us, fragment_sequence, opts`.
Назначение: Преобразует segment entries в playlist entries и задаёт window-relative fMP4 timeline rewrite параметры для live HLS.
### `live_hls_fallback_base_time_us`
Параметры:
- `media_sequence, segment_duration when is_integer(media_sequence) and media_sequence > 0 and is_number(segment_duration) and   segment_duration > 0`
- `_media_sequence, _segment_duration`
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `overlay_live_entries`
Параметры:
- `%{entries: entries, total_count: total_count}, state, window`
- `%{entries: entries, total_count: total_count}, state, window, config, opts`
Назначение: Накладывает hot in-memory entries/ranges поверх catalog результата, чтобы свежие сегменты были видны сразу после записи.
### `overlay_range_entries`
Параметры: `entries, state, from_unix, to_unix`.
Назначение: Накладывает hot in-memory entries/ranges поверх catalog результата, чтобы свежие сегменты были видны сразу после записи.
### `overlay_ranges`
Параметры:
- `ranges, %{total_count: 0}`
- `ranges, state`
Назначение: Накладывает hot in-memory entries/ranges поверх catalog результата, чтобы свежие сегменты были видны сразу после записи.
### `count_missing_entries`
Параметры: `entries, existing_entries`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `snapshot_hot_missing_count`
Параметры:
- `[], _entries, _total_count, _state`
- `_hot_entries, [], total_count, %{total_count: hot_total_count} when is_integer(total_count) and is_integer(hot_total_count) and total_count >= hot_total_count`
- `hot_entries, entries, _total_count, _state`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `count_hot_entries_missing_from_catalog`
Параметры:
- `[], _visible_entries, _state, _config, _opts`
- `hot_entries, visible_entries, state, %Config{} = config, opts`
- `hot_entries, visible_entries, _state, _config, _opts`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `catalog_entries_for_hot_overlay`
Параметры: `hot_entries, state, %Config{} = config, opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_latest_covers_hot_entries?`
Параметры: `hot_entries, state, %Config{} = config, opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `catalog_latest_unix_ms`
Параметры: `config, camera_name, opts`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `hot_latest_unix_ms`
Параметры: `entries`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `hot_entries_range`
Параметры: `entries, segment_duration`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `hot_entry_duration`
Параметры: `entry, fallback_duration`.
Назначение: Работает только с горячим in-memory state процесса, не дожидаясь materialized catalog индексов.
### `merge_reply_entries`
Параметры:
- `entries, []`
- `[], entries`
- `entries, hot_entries`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `take_recent_entries`
Параметры:
- `_entries, 0`
- `entries, window`
Назначение: Выбирает ограниченный recent/window slice entries без изменения исходного state.
### `assign_live_media_sequence`
Параметры:
- `state, [], total_count`
- `state, entries, total_count`
Назначение: Назначает стабильный live media sequence видимым entries, переиспользуя sequence identity между запросами.
### `assign_live_hls_timeline`
Параметры: `state, entries, opts`.
Назначение: Выбирает base tfdt time и fragment sequence для live HLS window на основании предыдущего session timeline.
### `live_hls_previous_timeline`
Параметры:
- `state, nil`
- `state, session_id when is_binary(session_id)`
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `first_known_live_hls_timeline`
Параметры: `entries, previous_timeline`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `remember_live_hls_timeline`
Параметры: `state, playlist_entries, base_time_us, fragment_sequence, opts`.
Назначение: Сохраняет timeline identity для entries текущего live HLS ответа, глобально или в рамках конкретной session id.
### `prune_live_hls_timeline_sessions`
Параметры: `state`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `trim_live_hls_timeline_sessions`
Параметры:
- `sessions when is_map(sessions) and map_size(sessions) <= @live_hls_timeline_max_sessions`
- `sessions when is_map(sessions)`
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `live_hls_entries_duration_us`
Параметры: `entries, segment_duration`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `live_hls_entry_duration_us`
Параметры: `entry, segment_duration`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `live_hls_entries_fragment_count`
Параметры: `entries`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `live_hls_entry_fragment_count`
Параметры:
- `%{fragment_count: fragment_count} when is_integer(fragment_count) and fragment_count > 0`
- `_entry`
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `first_known_live_sequence`
Параметры: `entries, previous_sequences`.
Назначение: Поддерживает стабильность live HLS sequence/timeline между запросами и корректные duration/fragment расчёты.
### `reply_entry_identity`
Параметры:
- `%{relative: relative} when is_binary(relative)`
- `entry`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `reply_entry_sort_key`
Параметры: `entry`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `newer_entry`
Параметры:
- `entry, nil`
- `left, right`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `explicit_storage_config`
Параметры: ``.
Назначение: Читает `Config.Store` и возвращает config только если storage topology поддерживает catalog read path.
### `catalog_storage_mode?`
Параметры:
- `%Config{storage: %Config.Storage{}}`
- `_config`
Назначение: Определяет, работает ли config через `Config.Storage`, то есть через catalog/multi-volume storage mode.
## Retention и reconciliation

### `start_reconciliation`
Параметры: `state, reason`.
Назначение: Запускает async построение reconciliation queue для камеры и переводит state в режим reconciliation.
### `perform_serial_reconciliation_queue`
Параметры: `camera_name, camera_path, hour_metadata`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `start_reconciliation_for_hour`
Параметры: `state, hour_key, reason`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `start_reconciliation_for_hours`
Параметры: `state, hour_keys, reason`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `reconcile_work_for_hour`
Параметры: `camera_path, hour_key`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `start_reconciliation_with_queue`
Параметры: `state, queue, reason`.
Назначение: Запускает выполнение готовой reconciliation queue или завершает reconciliation, если работы нет.
### `maybe_log_refresh_complete`
Параметры:
- `next_state, previous_state, :full`
- `next_state, _previous_state, _refresh_type`
Назначение: Планирует, выполняет или применяет full/incremental refresh segment index-а из storage layout.
### `log_archive_changed`
Параметры: `state, state_text, reason`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `queue_archive_change`
Параметры: `state, reason`.
Назначение: Коалесцирует отложенную работу в state, чтобы выполнить её после refresh/reconciliation или в следующем tick.
### `clear_archive_change`
Параметры: `state`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `apply_archive_change_reason`
Параметры:
- `state, :runtime_start`
- `state, _reason`
Назначение: Применяет подготовленное изменение к state segment index-а и возвращает обновлённый state.
### `pending_archive_change_reason`
Параметры: `state`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `archive_change_reason`
Параметры:
- `:runtime_start`
- `:retention_deleted`
- `:external`
- `reason when is_atom(reason)`
- `reason when is_binary(reason)`
- `reason`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `empty_retention_delete`
Параметры: ``.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `normalize_retention_delete`
Параметры:
- `details when is_map(details)`
- `_details`
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `first_present`
Параметры: `map, keys`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `normalize_hour_key_set`
Параметры: `value`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `normalize_binary_set`
Параметры: `value`.
Назначение: Нормализует входной payload в внутренний формат segment index-а с безопасными defaults.
### `normalize_list`
Параметры:
- `%MapSet{} = set`
- `list when is_list(list)`
- `value when is_binary(value)`
- `_value`
Назначение: Нормализует входной payload в внутренний формат segment index-а с безопасными defaults.
### `retention_delete_empty?`
Параметры: `%{hour_keys: hour_keys, segment_paths: segment_paths}`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `queue_retention_delete`
Параметры: `state, details`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `apply_pending_retention_deletes`
Параметры: `state`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `apply_retention_delete`
Параметры: `state, details`.
Назначение: Нормализует retention delete payload, удаляет matching entries из state, обновляет metadata и пишет event log при изменениях.
### `apply_retention_rebuild_delete`
Параметры: `state, hour_keys, segment_relatives`.
Назначение: Fallback: пересобирает state из entries после фильтрации удалённых часов/сегментов.
### `apply_retention_prefix_delete`
Параметры: `state, hour_keys, segment_relatives`.
Назначение: Пытается применить быстрый prefix-delete без полной пересборки, когда retention удалил старейшие сегменты.
### `retention_prefix_deleted_entries`
Параметры: `state, segment_relatives`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `do_retention_prefix_deleted_entries`
Параметры:
- `_entries_array, total_count, index, _segment_relatives, deleted_entries, seen_relatives when index >= total_count`
- `entries_array, total_count, index, segment_relatives, deleted_entries, seen_relatives`
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `historical_prefix_delete?`
Параметры:
- `_state, []`
- `state, deleted_entries`
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `drop_retention_prefix_entries`
Параметры: `state, removed_count`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `drop_entries_array_prefix`
Параметры:
- `entries_array, _total_count, removed_count when removed_count <= 0`
- `_entries_array, total_count, removed_count when removed_count >= total_count`
- `entries_array, total_count, removed_count`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `drop_historical_ranges_prefix`
Параметры:
- `_ranges, [], _segment_duration`
- `nil, historical_entries, segment_duration`
- `[], historical_entries, segment_duration`
- `ranges, [%{unix: first_unix} | _] = historical_entries, segment_duration`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `retention_segment_refs`
Параметры: `camera_path, segment_paths`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `retention_segment_ref`
Параметры:
- `camera_path, segment_path when is_binary(segment_path)`
- `_camera_path, _segment_path`
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `drop_retention_deleted_pending_segments`
Параметры: `state, hour_keys, segment_relatives`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `retention_deleted_entry?`
Параметры: `entry, hour_keys, segment_relatives`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `retention_ref_deleted?`
Параметры: `%{hour_key: hour_key, relative: relative}, hour_keys, segment_relatives`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `update_retention_hour_metadata`
Параметры: `state, deleted_hour_keys, segment_hour_keys`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `sync_retention_hour_metadata`
Параметры: `hour_metadata, camera_path, hour_keys`.
Назначение: Нормализует, проверяет или применяет retention delete information к entries/hour metadata segment index-а.
### `reconciliation_queue`
Параметры: `camera_path, hour_metadata`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `recent_reconciliation_reason`
Параметры: `state`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `maybe_start_recent_reconciliation`
Параметры: `state, reason`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `recent_reconciliation_hours`
Параметры: `%{added_hours: added_hours, changed_hours: changed_hours, removed_hours: removed_hours}`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `reconciliation_metadata_reason`
Параметры: `previous_metadata, current_metadata`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `recent_metadata_grace_active?`
Параметры:
- `%{recent_mtime_grace_ms: grace_ms}, %{   added_hours: added_hours,   removed_hours: [],   changed_hours: [_first_changed | _rest_changed] = changed_hours,   current_metadata: current_metadata } when is_integer(grace_ms) and grace_ms > 0`
- `_state, _reason`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `log_recent_reconciliation_needed`
Параметры: `state, reason`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `recent_hour_added_only?`
Параметры:
- `%{added_hours: [_first | _rest], removed_hours: [], changed_hours: []}`
- `_reason`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `metadata_diff_summary`
Параметры: `previous_metadata, current_metadata, added_hours, removed_hours, changed_hours`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `diff_part`
Параметры:
- `_label, []`
- `label, hours`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `changed_diff_part`
Параметры:
- `_previous_metadata, _current_metadata, []`
- `previous_metadata, current_metadata, changed_hours`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `metadata_change_summary`
Параметры: `previous, current`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `metadata_size_change`
Параметры:
- `%{size: size}, %{size: size}`
- `previous, current`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `metadata_mtime_change`
Параметры:
- `%{mtime: mtime}, %{mtime: mtime}`
- `previous, current`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `metadata_mtime_fresh?`
Параметры:
- `%{mtime: mtime}, now_ms, grace_ms`
- `_metadata, _now_ms, _grace_ms`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `mtime_to_unix_ms`
Параметры:
- `{{year, month, day}, {hour, minute, second}}`
- `_value`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `format_mtime`
Параметры:
- `{{year, month, day}, {hour, minute, second}}`
- `value`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `pad_int`
Параметры: `value, size \\ 2`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `limited_join`
Параметры: `items, limit \\ 4`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `reconcile_work_metadata`
Параметры:
- `camera_name, {:scan, %{hour_key: hour_key, path: path}}`
- `camera_name, {:missing, hour_key}`
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `reconcile_work_stage`
Параметры:
- `{:scan, _hour_dir}`
- `{:missing, _hour_key}`
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `reconcile_apply_stage`
Параметры:
- `{:scan, _hour_dir}`
- `{:missing, _hour_key}`
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `reconciliation_work_summary`
Параметры: `queue`.
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `work_part`
Параметры:
- `_label, []`
- `label, hours`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `scan_work_hours`
Параметры: `queue`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `missing_work_hours`
Параметры: `queue`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `reconcile_reason_suffix`
Параметры:
- `nil`
- `""`
- `reason`
Назначение: Строит, описывает или применяет reconciliation работу для приведения in-memory state к фактическим hour directories.
### `perform_serial_reconcile_work`
Параметры: `camera_name, camera_path, work`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `perform_reconcile_work`
Параметры:
- `camera_name, camera_path, {:scan, hour_dir}`
- `_camera_name, _camera_path, {:missing, hour_key}`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `apply_reconcile_result_profiled`
Параметры: `state, work, result`.
Назначение: Применяет подготовленное изменение к state segment index-а и возвращает обновлённый state.
### `apply_reconcile_result`
Параметры:
- `state, _work, {:ok, hour_key, entries, metadata}`
- `state, _work, {:missing, hour_key}`
- `state, _work, _unexpected`
Назначение: Применяет подготовленное изменение к state segment index-а и возвращает обновлённый state.
## Refresh, pending segment apply и обновление in-memory state

### `refresh_context`
Параметры: `state`.
Назначение: Планирует, выполняет или применяет full/incremental refresh segment index-а из storage layout.
### `full_refresh_due?`
Параметры:
- `%{last_full_refresh_ms: 0}, _now_ms`
- `state, now_ms`
Назначение: Планирует, выполняет или применяет full/incremental refresh segment index-а из storage layout.
### `perform_full_refresh`
Параметры: `context, now_ms`.
Назначение: Сканирует все hour directories, разделяет recent/historical entries и строит historical ranges.
### `perform_incremental_refresh`
Параметры: `context, now_ms`.
Назначение: Сканирует только recent hour keys для лёгкого периодического обновления hot head.
### `apply_full_refresh`
Параметры: `state, data`.
Назначение: Применяет результат full refresh к state, заменяя entries/ranges/hour metadata и native resource.
### `apply_incremental_refresh`
Параметры: `state, data`.
Назначение: Применяет recent-hour refresh, перенося выпавшие из recent часы в historical слой.
### `rebuild_from_entries`
Параметры: `state, entries`.
Назначение: Полностью пересобирает recent/historical slices, ranges, latest entry, entries array и native resource из списка entries.
### `replace_hour_entries`
Параметры: `state, hour_key, entries`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `apply_pending_segment_paths`
Параметры: `%{pending_segment_paths: pending_segment_paths} = state`.
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `apply_pending_segment_path_batch`
Параметры: `%{pending_segment_paths: pending_segment_paths} = state`.
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `enqueue_segment_path`
Параметры: `state, full_path, metadata`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `put_pending_segment_path`
Параметры: `state, full_path, metadata`.
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `merge_segment_metadata`
Параметры: `existing, metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `schedule_segment_apply`
Параметры:
- `%{segment_apply_scheduled: true} = state`
- `state`
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `schedule_segment_apply_message`
Параметры:
- `state, delay_ms when is_integer(delay_ms) and delay_ms > 0`
- `state, _delay_ms`
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `segment_apply_reply`
Параметры:
- `%{pending_segment_paths: pending_segment_paths} = state when map_size(pending_segment_paths) > 0`
- `%{catalog_storage_mode: true, runtime_active: true} = state`
- `state`
Назначение: Управляет coalesced очередью segment-created событий и delayed/batched применением этих событий к state.
### `apply_segment_path`
Параметры: `state, full_path, metadata`.
Назначение: Превращает событие о файле сегмента в canonical entry, проверяет валидность и добавляет entry в state.
### `apply_segment_metadata`
Параметры: `entry, state, full_path, metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `segment_entry_from_path`
Параметры:
- `_state, full_path, %{writer_committed: true, relative: relative, unix: unix, hour_key: hour_key} = metadata when is_binary(relative) and is_integer(unix) and is_binary(hour_key)`
- `_state, full_path, %{writer_committed: true, relative: relative} = metadata when is_binary(relative)`
- `state, full_path, metadata`
- `camera_path, full_path`
Назначение: Создаёт или извлекает canonical segment entry из path/metadata, включая storage layout и MP4 metadata.
### `segment_entry_from_metadata`
Параметры: `full_path, metadata`.
Назначение: Создаёт или извлекает canonical segment entry из path/metadata, включая storage layout и MP4 metadata.
### `apply_storage_metadata`
Параметры: `entry, metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `apply_mp4_metadata`
Параметры: `entry, metadata`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_entry_string`
Параметры:
- `entry, key, value when is_binary(value)`
- `entry, _key, _value`
Назначение: Условно добавляет поле в metadata/entry только если значение валидно для этого ключа.
### `maybe_put_entry_integer`
Параметры:
- `entry, key, value when is_integer(value)`
- `entry, _key, _value`
Назначение: Условно добавляет поле в metadata/entry только если значение валидно для этого ключа.
### `maybe_put_entry_byterange`
Параметры:
- `entry, key, %{offset: offset, length: length} when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0`
- `entry, _key, _value`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `maybe_put_entry_layout`
Параметры:
- `entry, value when is_atom(value) and not is_nil(value)`
- `entry, _value`
Назначение: Условно добавляет поле в metadata/entry только если значение валидно для этого ключа.
### `maybe_mark_exact_metadata`
Параметры:
- `entry, %{duration_exact: true}`
- `entry, _metadata`
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_put_mp4_duration`
Параметры:
- `%{layout: :archive_fmp4} = entry, _state, full_path`
- `entry, _state, _full_path`
Назначение: Условно добавляет поле в metadata/entry только если значение валидно для этого ключа.
### `add_segment_entry`
Параметры:
- `%{catalog_storage_mode: true} = state, entry`
- `state, entry`
Назначение: Добавляет новый entry в catalog hot overlay или обычный state, предпочитая fast append и fallback replacement/rebuild при reorder.
### `trim_catalog_hot_overlay`
Параметры: `entries, state when is_list(entries)`.
Назначение: Ограничивает размер cache/overlay/session state и удаляет устаревшие элементы.
### `maybe_trim_catalog_hot_overlay`
Параметры: `state`.
Назначение: Выполняет условный side-effect или обновление state, если выполнены guard/конфигурационные условия.
### `catalog_hot_overlay_limit`
Параметры: `state`.
Назначение: Реализует catalog-storage ветку read path: читает данные из материализованных индексов и готовит ответ или snapshot для hot overlay.
### `rotate_recent_hours`
Параметры: `state`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `put_segment_entry`
Параметры: `state, hour_key, entry`.
Назначение: Создаёт или извлекает canonical segment entry из path/metadata, включая storage layout и MP4 metadata.
### `finalize_segment_entry`
Параметры:
- `%{catalog_storage_mode: true} = state, entry`
- `state, entry`
Назначение: Создаёт или извлекает canonical segment entry из path/metadata, включая storage layout и MP4 metadata.
### `fast_append_segment_entry`
Параметры: `state, hour_key, entry`.
Назначение: Оптимизированный путь монотонного append в recent hour без полной пересборки массива/ranges.
### `put_recent_segment_entry`
Параметры: `state, hour_key, entry`.
Назначение: Обновляет entries конкретного recent hour и пытается заменить соответствующий slice в общем entries array.
### `put_historical_segment_entry`
Параметры: `state, hour_key`.
Назначение: Для segment event в историческом часу запускает reconciliation этого часа вместо прямого hot append.
### `rebuild_recent_views`
Параметры: `state, recent_hour_entries, entries_array, total_count`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `replace_recent_hour_entries_in_array`
Параметры: `state, old_entries, new_entries`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `recent_hour_slice_start`
Параметры:
- `state, [], [first_entry | _rest]`
- `state, [first_old | _rest], _new_entries`
- `_state, [], []`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `entries_array_slice_matches?`
Параметры:
- `_entries_array, _start_index, []`
- `entries_array, start_index, old_entries`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `entries_array_entry_matches?`
Параметры: `entries_array, index, old_entry`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `replace_entries_array_slice`
Параметры: `entries_array, total_count, start_index, old_count, new_entries`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `shift_entries_right`
Параметры:
- `entries_array, first_index, last_index, _delta when first_index > last_index`
- `entries_array, first_index, last_index, delta`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `shift_entries_left`
Параметры:
- `entries_array, first_index, last_index, _delta when first_index > last_index`
- `entries_array, first_index, last_index, delta`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `set_entries`
Параметры: `entries_array, start_index, entries`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `same_entry_identity?`
Параметры: `left, right`.
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `entry_identity`
Параметры: `entry`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `rebuild_recent_entries`
Параметры: `state, historical_entries, historical_ranges, recent_hour_entries`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `sync_recent_hour_entries`
Параметры:
- `%{recent_hour_entries_dirty: true} = state`
- `state`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `collect_recent_entries_from_array`
Параметры:
- `_entries_array, 0, _recent_hour_keys`
- `entries_array, total_count, recent_hour_keys`
- `_entries_array, index, _recent_hour_keys, acc when index < 0`
- `entries_array, index, recent_hour_keys, acc`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `recent_hour_entry?`
Параметры: `state, entry`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `normal_append_delta?`
Параметры: `previous_entry, entry, segment_duration`.
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `entry_with_inferred_duration`
Параметры: `previous_entry, entry`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `previous_entry_for_monotonic_append`
Параметры: `previous_entry, entry, segment_duration`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `entry_with_default_duration`
Параметры: `entry, segment_duration`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `exact_duration?`
Параметры:
- `%{duration: duration} when is_float(duration) and duration > 0`
- `_entry`
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `append_ranges_for_monotonic`
Параметры:
- `nil, _latest_entry, _previous_entry, _entry, _segment_duration`
- `[], _latest_entry, _previous_entry, _entry, _segment_duration`
- `[last_range], latest_entry, previous_entry, entry, segment_duration`
- `[range | ranges], latest_entry, previous_entry, entry, segment_duration`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `entry_in_range?`
Параметры: `range, entry`.
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `ranges_for_monotonic_append`
Параметры: `last_range, previous_entry, entry, segment_duration`.
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `continuous_append?`
Параметры: `previous_entry, entry, segment_duration`.
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `extend_range_for_append`
Параметры: `range, previous_entry, entry`.
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `entry_hour_key`
Параметры:
- `%{hour_key: hour_key} when is_binary(hour_key)`
- `%{relative: relative}`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `update_hour_metadata_for_entry`
Параметры: `state, entry`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_sync_dirty_hour_metadata`
Параметры: `%{dirty_segment_count: count} = state`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `sync_dirty_hour_metadata`
Параметры: `%{hour_metadata_dirty_keys: dirty_keys} = state`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
## Native resource, merge helpers, scanning и array helpers

### `maybe_rebuild_native_resource`
Параметры:
- `%{catalog_storage_mode: true} = state`
- `state`
Назначение: Пересоздаёт native `SegmentIndex` resource из entries, если native backend включён и режим не catalog-only.
### `maybe_upsert_native_entries`
Параметры:
- `%{catalog_storage_mode: true} = state, _entries`
- `%{native_resource: nil} = state, _entries`
- `%{native_resource: resource} = state, entries when is_list(entries)`
Назначение: Патчит native resource новыми/обновлёнными entries; при ошибке пересобирает весь resource.
### `maybe_replace_native_hour_entries`
Параметры:
- `%{catalog_storage_mode: true} = state, _hour_key, _entries`
- `%{native_resource: nil} = state, _hour_key, _entries`
- `%{native_resource: resource} = state, hour_key, entries when is_binary(hour_key) and is_list(entries)`
Назначение: Заменяет entries одного hour key в native resource; при ошибке делает rebuild.
### `combine_entries_and_ranges`
Параметры: `historical_entries, historical_ranges, recent_hour_entries, segment_duration`.
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `merge_ranges`
Параметры:
- `nil, entries, segment_duration`
- `ranges, [], _segment_duration`
- `ranges, entries, segment_duration`
Назначение: Строит, объединяет или корректирует ranges на основании entries и segment duration.
### `merge_sorted_entries`
Параметры:
- `entries, []`
- `[], new_entries`
- `entries, new_entries`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `merge_canonical_entries`
Параметры:
- `[], entries`
- `entries, []`
- `left_entries, right_entries`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `do_merge_canonical_entries`
Параметры:
- `[], right_entries, acc`
- `left_entries, [], acc`
- `[left | left_tail] = left_entries, [right | right_tail] = right_entries, acc`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `finish_merge_entries`
Параметры:
- `[], acc`
- `[entry | rest], acc`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `prepend_merged_entry`
Параметры:
- `%{unix: unix} = entry, [%{unix: unix} = existing | rest] when is_integer(unix)`
- `entry, acc`
Назначение: Объединяет отсортированные списки entries, устраняя дубли и сохраняя canonical ordering.
### `same_entry_unix?`
Параметры:
- `%{unix: unix}, %{unix: unix} when is_integer(unix)`
- `_left, _right`
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `insert_sorted_entry`
Параметры:
- `[], entry`
- `entries, entry`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `do_insert_sorted_entry`
Параметры:
- `[], entry, acc`
- `[head | tail], entry, acc`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `scan_all_hour_entries`
Параметры: `camera_name, camera_path`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `scan_recent_hour_entries`
Параметры: `camera_name, camera_path, recent_hour_keys`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `split_hour_entries`
Параметры: `hour_entries, selected_keys`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `group_entries_by_hour`
Параметры: `entries`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `flatten_hour_entries`
Параметры: `hour_entries`.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `put_hour_entries`
Параметры:
- `acc, {hour_key, []}`
- `acc, {hour_key, entries}`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `current_hour_metadata`
Параметры: `camera_path`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `recent_hour_metadata`
Параметры: `camera_path, recent_hour_keys`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `hour_metadata_for_key`
Параметры: `camera_path, hour_key`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `scan_hour_dir`
Параметры:
- `camera_name, camera_path, %{hour_key: hour_key, path: hour_path}`
- `camera_name, camera_path, hour_key when is_binary(hour_key)`
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `scan_hour_entries`
Параметры: `camera_name, camera_path, hour_key, hour_path`.
Назначение: Сканирует один hour directory через native helper, с fallback на Elixir файловый обход.
### `scan_hour_entries_elixir`
Параметры: `camera_path, hour_path`.
Назначение: Fallback-сканер hour directory через `RawFileIO.ls_optional/1` и `StorageLayout.segment_entry_from_path/2`.
### `recent_hour_keys`
Параметры: ``.
Назначение: Работает с hour-level группировкой entries/metadata: выбирает recent часы, группирует записи или обновляет данные часа.
### `safe_ls`
Параметры: `path`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `compact_entry`
Параметры:
- `%{volume_id: volume_id} = entry when is_binary(volume_id)`
- `entry when is_map(entry)`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `valid_segment_entry?`
Параметры:
- `%{layout: :archive_fmp4}, _camera_path, %{writer_committed: true}`
- `%{layout: :archive_fmp4} = entry, camera_path, _metadata`
- `_entry, _camera_path, _metadata`
Назначение: Создаёт или извлекает canonical segment entry из path/metadata, включая storage layout и MP4 metadata.
### `full_path_for_entry`
Параметры:
- `%{full_path: full_path}, _camera_path when is_binary(full_path)`
- `%{relative: relative}, camera_path when is_binary(relative) and is_binary(camera_path)`
- `_entry, _camera_path`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `hydrate_entries`
Параметры: `entries, state`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `hydrate_entry`
Параметры:
- `nil, _state`
- `%{full_path: _full_path} = entry, _state`
- `%{relative: relative} = entry, %{camera_path: camera_path} when is_binary(relative)`
- `entry, _state`
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `entries_array_to_list`
Параметры: `entries_array`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `take_last_entries`
Параметры:
- `_entries_array, _total_count, 0`
- `_entries_array, 0, _window`
- `entries_array, total_count, window`
Назначение: Выбирает ограниченный recent/window slice entries без изменения исходного state.
### `array_slice`
Параметры:
- `_entries_array, _start_index, count when count <= 0`
- `entries_array, start_index, count`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `do_array_slice`
Параметры:
- `_entries_array, index, last_index, acc when index > last_index`
- `entries_array, index, last_index, acc`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `lower_bound`
Параметры: `entries_array, total_count, target_unix`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `do_lower_bound`
Параметры:
- `_entries_array, left, right, _target_unix when left >= right`
- `entries_array, left, right, target_unix`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `upper_bound`
Параметры: `entries_array, total_count, target_unix`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `do_upper_bound`
Параметры:
- `_entries_array, left, right, _target_unix when left >= right`
- `entries_array, left, right, target_unix`
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `schedule_next_refresh`
Параметры:
- `%{runtime_active: false}`
- `%{polling_enabled: true} = state`
- `state`
Назначение: Планирует, выполняет или применяет full/incremental refresh segment index-а из storage layout.
### `schedule_refresh`
Параметры: `state, interval_ms`.
Назначение: Планирует, выполняет или применяет full/incremental refresh segment index-а из storage layout.
### `schedule_reconcile_check`
Параметры:
- `%{runtime_active: true, recent_reconciliation_enabled: true} = state`
- `_state`
Назначение: Планирует или отправляет внутреннее `:segment_index_message` сообщение с защитой от устаревших сообщений другой камеры.
### `send_segment_index_message`
Параметры:
- `%{camera: %{name: camera_name}}, message`
- `pid, camera_name, message when is_pid(pid) and is_binary(camera_name)`
Назначение: Планирует или отправляет внутреннее `:segment_index_message` сообщение с защитой от устаревших сообщений другой камеры.
### `schedule_segment_index_message`
Параметры:
- `%{camera: %{name: camera_name}}, message, delay_ms`
- `camera_name, message, delay_ms when is_binary(camera_name) and is_integer(delay_ms) and delay_ms > 0`
- `camera_name, message, _delay_ms when is_binary(camera_name)`
Назначение: Планирует или отправляет внутреннее `:segment_index_message` сообщение с защитой от устаревших сообщений другой камеры.
### `preferred_existing_entry?`
Параметры:
- `state, %{unix: unix} = entry when is_integer(unix)`
- `_state, _entry`
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `replace_same_unix_entry`
Параметры:
- `state, %{unix: unix} = entry when is_integer(unix)`
- `_state, _entry`
Назначение: Заменяет часть entries/hour state, сохраняя сортировку, latest entry, ranges и native resource consistency.
### `entry_for_unix`
Параметры: `%{entries_array: entries_array, total_count: total_count}, unix`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `entry_for_unix_with_index`
Параметры: `%{entries_array: entries_array, total_count: total_count}, unix`.
Назначение: Внутренний helper `SegmentIndex`, поддерживающий согласованность entries, ranges, metadata и scheduling state.
### `historical_replacement?`
Параметры: `state, existing, replacement`.
Назначение: Predicate-helper, проверяющий условие, нужное для выбора fast path, fallback или корректности entry/state.
### `carry_replacement_metadata`
Параметры: `existing, replacement`.
Назначение: Нормализует, переносит или сравнивает metadata сегмента/hour directory для дальнейшей индексации и диагностики.
### `maybe_carry_duration_exact`
Параметры:
- `replacement, %{duration_exact: true}`
- `replacement, _existing`
Назначение: Выполняет условный side-effect или обновление state, если выполнены guard/конфигурационные условия.
### `replace_historical_entry`
Параметры: `state, index, existing, replacement`.
Назначение: Заменяет часть entries/hour state, сохраняя сортировку, latest entry, ranges и native resource consistency.
### `canonical_entries`
Параметры: `entries`.
Назначение: Дедуплицирует entries по Unix-времени, выбирает предпочтительную запись и сортирует по storage sort key.
### `preferred_entry`
Параметры: `left, right`.
Назначение: Выбирает более качественный entry между конфликтующими: fMP4/точная duration имеют приоритет.
### `entry_priority`
Параметры:
- `%{layout: :archive_fmp4}`
- `%{relative: relative} when is_binary(relative)`
- `_entry`
Назначение: Возвращает численный приоритет entry layout/relative path для выбора между дублями.
### `array_resize`
Параметры: `entries_array, size`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `array_set`
Параметры: `entries_array, index, value`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.
### `array_get`
Параметры: `entries_array, index`.
Назначение: Работает с отсортированным `:array` entries: slice, binary search, resize, get/set или replacement.