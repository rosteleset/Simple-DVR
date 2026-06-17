# `SesameDvr.Ingest.ArchiveTargetBroker`

Файл: `lib/sesame_dvr/ingest/archive_target_broker.ex`.

`ArchiveTargetBroker` — sharded GenServer между native FFmpeg ingest и storage layer. Он принимает request на следующий archive target, выбирает volume/path по runtime/config policy, отвечает native writer, принимает commit events, отдаёт их в commit/index queues, поддерживает live-buffer pruning, active-write accounting, volume picker cache и cursor persistence.

## Сводка по группам

- `GenServer lifecycle`: 9 clauses.
- `commit/index registration`: 17 clauses.
- `config context`: 6 clauses.
- `live buffer prune`: 35 clauses.
- `other helpers`: 26 clauses.
- `public API`: 5 clauses.
- `sharding`: 9 clauses.
- `target resolution`: 9 clauses.
- `volume selection`: 33 clauses.
- Всего: 149 `def/defp` clauses.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 41: `def start_link`
Сигнатура: `def start_link(opts \\ [])`.

Параметры: `opts \\ []`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 46: `def pid`
Сигнатура: `def pid`.

Параметры: `нет`.

Назначение: Public API: находит shard process, возвращает lightweight stats или синхронно рассчитывает archive target для camera/timestamp.

### line 50: `def pid`
Сигнатура: `def pid(camera_name) when is_binary(camera_name)`.

Параметры: `camera_name`.

Назначение: Public API: находит shard process, возвращает lightweight stats или синхронно рассчитывает archive target для camera/timestamp.

### line 61: `def pid`
Сигнатура: `def pid(_camera_name), do: pid()`.

Параметры: `_camera_name`.

Назначение: Public API: находит shard process, возвращает lightweight stats или синхронно рассчитывает archive target для camera/timestamp.

### line 63: `def stats`
Сигнатура: `def stats(_timeout \\ 5_000)`.

Параметры: `_timeout \\ 5_000`.

Назначение: Public API: находит shard process, возвращает lightweight stats или синхронно рассчитывает archive target для camera/timestamp.

### line 88: `def target_for`
Сигнатура: `def target_for(camera_name, unix_ms) when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0`.

Параметры: `camera_name, unix_ms`.

Назначение: Public API: находит shard process, возвращает lightweight stats или синхронно рассчитывает archive target для camera/timestamp.

### line 96: `def init`
Сигнатура: `def init(opts)`.

Параметры: `opts`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 123: `def handle_info`
Сигнатура: `def handle_info({:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}, state) when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms)`.

Параметры: `{:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 133: `def handle_info`
Сигнатура: `def handle_info( {:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms, output_mode}, state ) when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) and is_binary(output_mode)`.

Параметры: `{:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms, output_mode}, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 147: `def handle_info`
Сигнатура: `def handle_info( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration}, state ) when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms)`.

Параметры: `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration}, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 164: `def handle_info`
Сигнатура: `def handle_info( {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata}, state ) when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms)`.

Параметры: `{:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata}, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 181: `def handle_info`
Сигнатура: `def handle_info(:persist_volume_cursors, state)`.

Параметры: `:persist_volume_cursors, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 190: `def handle_info`
Сигнатура: `def handle_info({:EXIT, pid, reason}, state) when is_pid(pid)`.

Параметры: `{:EXIT, pid, reason}, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 194: `def handle_info`
Сигнатура: `def handle_info(message, state)`.

Параметры: `message, state`.

Назначение: GenServer lifecycle/callback: запускает broker shard, инициализирует state или обрабатывает async сообщения от native ingest/commit/cursor timers.

### line 199: `defp resolve_archive_target_request`
Сигнатура: `defp resolve_archive_target_request(state, request_id, camera_name, unix_ms, output_mode)`.

Параметры: `state, request_id, camera_name, unix_ms, output_mode`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 206: `defp drain_archive_target_requests`
Сигнатура: `defp drain_archive_target_requests(state, remaining \\ @target_request_drain_limit) defp drain_archive_target_requests(state, remaining) when remaining <= 0, do: state`.

Параметры: `state, remaining \\ @target_request_drain_limit`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 208: `defp drain_archive_target_requests`
Сигнатура: `defp drain_archive_target_requests(state, remaining) when remaining <= 0, do: state`.

Параметры: `state, remaining`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 210: `defp drain_archive_target_requests`
Сигнатура: `defp drain_archive_target_requests(state, remaining)`.

Параметры: `state, remaining`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 229: `defp archive_target`
Сигнатура: `defp archive_target(%{config: config} = context, camera_name, unix_ms, state, output_mode)`.

Параметры: `%{config: config} = context, camera_name, unix_ms, state, output_mode`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 257: `defp maybe_benchmark_archive_target`
Сигнатура: `defp maybe_benchmark_archive_target( %{volume: %Volume{} = volume, camera: camera, hour_key: hour_key, tmp_path: tmp_path} = target, "archive_fmp4_temp_only" ) when is_binary(camera) and is_binary(hour_key) and is_binary(tmp_path)`.

Параметры: `%{volume: %Volume{} = volume, camera: camera, hour_key: hour_key, tmp_path: tmp_path} = target, "archive_fmp4_temp_only"`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 275: `defp maybe_benchmark_archive_target`
Сигнатура: `defp maybe_benchmark_archive_target(target, _output_mode), do: target`.

Параметры: `target, _output_mode`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 277: `defp archive_target`
Сигнатура: `defp archive_target(%{config: config} = context, camera_name, unix_ms)`.

Параметры: `%{config: config} = context, camera_name, unix_ms`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 294: `defp archive_segment_target`
Сигнатура: `defp archive_segment_target(config, camera, unix_ms, state)`.

Параметры: `config, camera, unix_ms, state`.

Назначение: Target resolution path: обрабатывает request от native ingest, выбирает volume/path/output mode и возвращает target в FFmpeg NIF.

### line 308: `defp runtime_volume_selection`
Сигнатура: `defp runtime_volume_selection?(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 312: `defp fetch_camera`
Сигнатура: `defp fetch_camera(%{cameras_by_name: cameras_by_name}, camera_name)`.

Параметры: `%{cameras_by_name: cameras_by_name}, camera_name`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 320: `def register_committed_segment`
Сигнатура: `def register_committed_segment( context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration )`.

Параметры: `context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 344: `def register_committed_segment`
Сигнатура: `def register_committed_segment( context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata )`.

Параметры: `context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 373: `def register_committed_segment`
Сигнатура: `def register_committed_segment( context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata, live_buffer_segments ) when is_map(live_buffer_segments)`.

Параметры: `context, camera_name, volume_id, segment_path, relative, hour_key, unix_ms, duration, metadata, live_buffer_segments`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 443: `defp register_committed_segment_for_camera`
Сигнатура: `defp register_committed_segment_for_camera( %{config: config} = context, %Camera{} = camera, %Volume{} = volume, target, segment_metadata, segment_index_metadata, live_buffer_segments )`.

Параметры: `%{config: config} = context, %Camera{} = camera, %Volume{} = volume, target, segment_metadata, segment_index_metadata, live_buffer_segments`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 471: `defp segment_metadata`
Сигнатура: `defp segment_metadata(duration, metadata) when is_number(duration) and duration > 0`.

Параметры: `duration, metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 481: `defp segment_metadata`
Сигнатура: `defp segment_metadata(_duration, metadata)`.

Параметры: `_duration, metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 490: `defp normalize_mp4_metadata`
Сигнатура: `defp normalize_mp4_metadata(metadata) when is_map(metadata)`.

Параметры: `metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 502: `defp normalize_mp4_metadata`
Сигнатура: `defp normalize_mp4_metadata(_metadata), do: %{}`.

Параметры: `_metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 504: `defp maybe_put_byterange_metadata`
Сигнатура: `defp maybe_put_byterange_metadata(metadata, key, %{offset: offset, length: length}) when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0`.

Параметры: `metadata, key, %{offset: offset, length: length}`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 509: `defp maybe_put_byterange_metadata`
Сигнатура: `defp maybe_put_byterange_metadata(metadata, _key, _value), do: metadata`.

Параметры: `metadata, _key, _value`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 511: `defp maybe_put_binary_metadata`
Сигнатура: `defp maybe_put_binary_metadata(metadata, key, value) when is_binary(value) and byte_size(value) > 0`.

Параметры: `metadata, key, value`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 516: `defp maybe_put_binary_metadata`
Сигнатура: `defp maybe_put_binary_metadata(metadata, _key, _value), do: metadata`.

Параметры: `metadata, _key, _value`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 518: `defp maybe_put_positive_integer_metadata`
Сигнатура: `defp maybe_put_positive_integer_metadata(metadata, key, value) when is_integer(value) and value >= 0`.

Параметры: `metadata, key, value`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 523: `defp maybe_put_positive_integer_metadata`
Сигнатура: `defp maybe_put_positive_integer_metadata(metadata, _key, _value), do: metadata`.

Параметры: `metadata, _key, _value`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 525: `defp archive_write_metrics`
Сигнатура: `defp archive_write_metrics(metadata) when is_map(metadata)`.

Параметры: `metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 533: `defp archive_write_metrics`
Сигнатура: `defp archive_write_metrics(_metadata), do: %{files: 1, ops: 1}`.

Параметры: `_metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 535: `defp byterange_length`
Сигнатура: `defp byterange_length(%{length: length}) when is_integer(length) and length > 0, do: length`.

Параметры: `%{length: length}`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 536: `defp byterange_length`
Сигнатура: `defp byterange_length(_byterange), do: 0`.

Параметры: `_byterange`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 538: `defp maybe_generate_timelapse`
Сигнатура: `defp maybe_generate_timelapse(config, camera, segment_index_metadata)`.

Параметры: `config, camera, segment_index_metadata`.

Назначение: Timelapse hook: при committed archive segment решает, нужно ли запускать timelapse generation/metrics path.

### line 563: `defp register_archive_segment_for_camera`
Сигнатура: `defp register_archive_segment_for_camera(config, camera, target, segment_metadata)`.

Параметры: `config, camera, target, segment_metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 583: `defp live_buffer_catalog_bypass`
Сигнатура: `defp live_buffer_catalog_bypass?(%Camera{archive_enabled: false} = camera)`.

Параметры: `%Camera{archive_enabled: false} = camera`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 587: `defp live_buffer_catalog_bypass`
Сигнатура: `defp live_buffer_catalog_bypass?(_camera), do: false`.

Параметры: `_camera`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 589: `defp live_buffer_segment_limit`
Сигнатура: `defp live_buffer_segment_limit(%Config{} = config, %Camera{archive_enabled: true} = camera)`.

Параметры: `%Config{} = config, %Camera{archive_enabled: true} = camera`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 593: `defp live_buffer_segment_limit`
Сигнатура: `defp live_buffer_segment_limit(%Config{} = config, %Camera{} = camera)`.

Параметры: `%Config{} = config, %Camera{} = camera`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 601: `defp live_buffer_limit`
Сигнатура: `defp live_buffer_limit(%Config{} = config), do: normalize_live_buffer_limit(config.live_window)`.

Параметры: `%Config{} = config`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 603: `defp normalize_live_buffer_limit`
Сигнатура: `defp normalize_live_buffer_limit(limit) when is_integer(limit) and limit > 0, do: limit`.

Параметры: `limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 604: `defp normalize_live_buffer_limit`
Сигнатура: `defp normalize_live_buffer_limit(_limit), do: 6`.

Параметры: `_limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 606: `defp static_image_live_buffer_limit`
Сигнатура: `defp static_image_live_buffer_limit(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 610: `defp prune_live_buffer_ring`
Сигнатура: `defp prune_live_buffer_ring(camera_name, target, limit, live_buffer_segments)`.

Параметры: `camera_name, target, limit, live_buffer_segments`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 634: `defp live_buffer_ring_entry`
Сигнатура: `defp live_buffer_ring_entry(target)`.

Параметры: `target`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 646: `defp compact_live_buffer_ring_entries`
Сигнатура: `defp compact_live_buffer_ring_entries(entries)`.

Параметры: `entries`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 652: `defp delete_live_buffer_ring_entries`
Сигнатура: `defp delete_live_buffer_ring_entries(entries)`.

Параметры: `entries`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 670: `defp new_live_buffer_ring_prune_result`
Сигнатура: `defp new_live_buffer_ring_prune_result`.

Параметры: `нет`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 679: `defp live_buffer_ring_io_volume_key`
Сигнатура: `defp live_buffer_ring_io_volume_key(%{volume_id: id}) when is_binary(id) and id != ""`.

Параметры: `%{volume_id: id}`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 683: `defp live_buffer_ring_io_volume_key`
Сигнатура: `defp live_buffer_ring_io_volume_key(_entry), do: nil`.

Параметры: `_entry`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 685: `defp maybe_prune_live_buffer_archive`
Сигнатура: `defp maybe_prune_live_buffer_archive(%{config: config} = context, %Camera{} = camera, target)`.

Параметры: `%{config: config} = context, %Camera{} = camera, target`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 705: `defp prune_live_buffer_archive`
Сигнатура: `defp prune_live_buffer_archive( %{volumes_by_id: volumes_by_id}, camera_name, keep_target, limit )`.

Параметры: `%{volumes_by_id: volumes_by_id}, camera_name, keep_target, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 724: `defp prune_live_buffer_volume`
Сигнатура: `defp prune_live_buffer_volume(%Volume{} = volume, camera_name, keep_target, limit)`.

Параметры: `%Volume{} = volume, camera_name, keep_target, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 740: `defp prune_live_buffer_current_target_hour`
Сигнатура: `defp prune_live_buffer_current_target_hour( %Volume{} = volume, camera_name, keep_target, limit )`.

Параметры: `%Volume{} = volume, camera_name, keep_target, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 759: `defp finish_live_buffer_prune`
Сигнатура: `defp finish_live_buffer_prune(volume, camera_name, result)`.

Параметры: `volume, camera_name, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 766: `defp prune_live_buffer_hours`
Сигнатура: `defp prune_live_buffer_hours(volume, camera_name, camera_hours, keep_target, limit) when is_map(camera_hours)`.

Параметры: `volume, camera_name, camera_hours, keep_target, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 787: `defp new_prune_result`
Сигнатура: `defp new_prune_result(%Volume{id: id}) when is_binary(id) and id != ""`.

Параметры: `%Volume{id: id}`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 796: `defp new_prune_result`
Сигнатура: `defp new_prune_result(_volume)`.

Параметры: `_volume`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 805: `defp prune_live_buffer_current_hour`
Сигнатура: `defp prune_live_buffer_current_hour( volume, camera_name, hour_key, placements, keep_target, limit, result )`.

Параметры: `volume, camera_name, hour_key, placements, keep_target, limit, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 904: `defp live_buffer_keep_filenames`
Сигнатура: `defp live_buffer_keep_filenames(segments, keep_filename, limit)`.

Параметры: `segments, keep_filename, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 917: `defp live_buffer_keep_filenames_from_dir`
Сигнатура: `defp live_buffer_keep_filenames_from_dir(filenames, keep_filename, limit)`.

Параметры: `filenames, keep_filename, limit`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 926: `defp delete_live_buffer_hour`
Сигнатура: `defp delete_live_buffer_hour(volume, _camera_name, hour_key, placements, keep_target, result)`.

Параметры: `volume, _camera_name, hour_key, placements, keep_target, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 962: `defp maybe_deleted_hour_segment_paths`
Сигнатура: `defp maybe_deleted_hour_segment_paths(hour_path, hour_key, keep_target)`.

Параметры: `hour_path, hour_key, keep_target`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 974: `defp maybe_put_deleted_hour_key`
Сигнатура: `defp maybe_put_deleted_hour_key(result, hour_key, keep_target)`.

Параметры: `result, hour_key, keep_target`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 982: `defp delete_live_buffer_segments`
Сигнатура: `defp delete_live_buffer_segments(hour_path, filenames, result)`.

Параметры: `hour_path, filenames, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 991: `defp delete_live_buffer_file`
Сигнатура: `defp delete_live_buffer_file(path, result)`.

Параметры: `path, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1007: `defp delete_live_buffer_adjacent_previews`
Сигнатура: `defp delete_live_buffer_adjacent_previews(hour_path, filename, result)`.

Параметры: `hour_path, filename, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1021: `defp delete_live_buffer_preview_file`
Сигнатура: `defp delete_live_buffer_preview_file(path, result)`.

Параметры: `path, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1031: `defp put_live_buffer_hour_update`
Сигнатура: `defp put_live_buffer_hour_update( result, volume_id, camera_name, hour_key, hour_path, hour_index, opts )`.

Параметры: `result, volume_id, camera_name, hour_key, hour_path, hour_index, opts`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1055: `defp apply_live_buffer_prune_catalog_changes`
Сигнатура: `defp apply_live_buffer_prune_catalog_changes(volume, camera_name, result)`.

Параметры: `volume, camera_name, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1075: `defp notify_live_buffer_pruned`
Сигнатура: `defp notify_live_buffer_pruned(camera_name, result)`.

Параметры: `camera_name, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1094: `defp placement_hour_path`
Сигнатура: `defp placement_hour_path(%Volume{root: root}, %{hour_path: hour_path}) when is_binary(hour_path), do: Path.expand(Path.join(root, hour_path))`.

Параметры: `%Volume{root: root}, %{hour_path: hour_path}`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1098: `defp same_path`
Сигнатура: `defp same_path?(left, right), do: Path.expand(left) == Path.expand(right)`.

Параметры: `left, right`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1100: `defp safe_under_root`
Сигнатура: `defp safe_under_root?(path, root)`.

Параметры: `path, root`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1106: `defp safe_ls`
Сигнатура: `defp safe_ls(path)`.

Параметры: `path`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1113: `defp path_bytes`
Сигнатура: `defp path_bytes(path)`.

Параметры: `path`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1128: `defp regular_file_bytes`
Сигнатура: `defp regular_file_bytes(path)`.

Параметры: `path`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1136: `defp record_deleted_bytes`
Сигнатура: `defp record_deleted_bytes(bytes) when is_integer(bytes) and bytes > 0, do: DiskFlowMetrics.record_deleted_bytes(bytes)`.

Параметры: `bytes`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1139: `defp record_deleted_bytes`
Сигнатура: `defp record_deleted_bytes(_bytes), do: :ok`.

Параметры: `_bytes`.

Назначение: Filesystem safety/metrics helper для live-buffer delete/prune операций.

### line 1141: `defp live_buffer_delete_io_opts`
Сигнатура: `defp live_buffer_delete_io_opts(lane, path, result)`.

Параметры: `lane, path, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1150: `defp remove_empty_dir`
Сигнатура: `defp remove_empty_dir(path, result)`.

Параметры: `path, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1164: `defp prune_empty_parent_dirs`
Сигнатура: `defp prune_empty_parent_dirs(path, stop_dir, result)`.

Параметры: `path, stop_dir, result`.

Назначение: Live-buffer prune path: ограничивает live-only archive window, удаляет лишние files/dirs/previews и формирует catalog/index changes.

### line 1181: `defp fetch_volume`
Сигнатура: `defp fetch_volume(%{volumes_by_id: volumes_by_id}, volume_id)`.

Параметры: `%{volumes_by_id: volumes_by_id}, volume_id`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1188: `defp notify_segment_index`
Сигнатура: `defp notify_segment_index( %{segment_index_pids_by_name: pids_by_name}, camera_name, path, metadata )`.

Параметры: `%{segment_index_pids_by_name: pids_by_name}, camera_name, path, metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 1207: `defp notify_segment_index`
Сигнатура: `defp notify_segment_index(_context, camera_name, path, metadata)`.

Параметры: `_context, camera_name, path, metadata`.

Назначение: Commit/index registration path: нормализует metadata завершённого segment, обновляет metrics, SegmentIndex/HourIndex queue и downstream catalog handoff.

### line 1211: `defp config_context`
Сигнатура: `defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state) when is_integer(cached_at_ms)`.

Параметры: `%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 1222: `defp config_context`
Сигнатура: `defp config_context(state), do: refresh_config_context(state, System.monotonic_time(:millisecond))`.

Параметры: `state`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 1225: `defp refresh_config_context`
Сигнатура: `defp refresh_config_context(state, now_ms)`.

Параметры: `state, now_ms`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 1234: `defp build_target_context`
Сигнатура: `defp build_target_context(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 1242: `def build_config_context`
Сигнатура: `def build_config_context(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Config/context helper: читает config snapshot, normalizes cameras/volumes lookup maps и подготавливает context для target/register операций.

### line 1256: `defp segment_index_pids_by_name`
Сигнатура: `defp segment_index_pids_by_name(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 1266: `defp select_write_volume`
Сигнатура: `defp select_write_volume(%Config{} = config, camera_name, state)`.

Параметры: `%Config{} = config, camera_name, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1280: `defp pick_write_volume`
Сигнатура: `defp pick_write_volume(%Config{} = config, snapshot, camera_name, state)`.

Параметры: `%Config{} = config, snapshot, camera_name, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1296: `defp sticky_camera_write_volume`
Сигнатура: `defp sticky_camera_write_volume(%Config{} = config, snapshot, camera_name) when is_binary(camera_name)`.

Параметры: `%Config{} = config, snapshot, camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1313: `defp sticky_camera_write_volume`
Сигнатура: `defp sticky_camera_write_volume(_config, _snapshot, _camera_name), do: :pass`.

Параметры: `_config, _snapshot, _camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1315: `defp sticky_candidate_ids`
Сигнатура: `defp sticky_candidate_ids(candidates, %WritePolicy{type: "weighted_round_robin"})`.

Параметры: `candidates, %WritePolicy{type: "weighted_round_robin"}`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1321: `defp sticky_candidate_ids`
Сигнатура: `defp sticky_candidate_ids(candidates, _policy)`.

Параметры: `candidates, _policy`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1325: `defp sticky_candidate`
Сигнатура: `defp sticky_candidate(_candidates, [], _camera_name), do: nil`.

Параметры: `_candidates, [], _camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1327: `defp sticky_candidate`
Сигнатура: `defp sticky_candidate(candidates, ids, camera_name)`.

Параметры: `candidates, ids, camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1336: `defp normalized_weight`
Сигнатура: `defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight`.

Параметры: `weight`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 1337: `defp normalized_weight`
Сигнатура: `defp normalized_weight(_weight), do: 1`.

Параметры: `_weight`.

Назначение: Внутренний helper `ArchiveTargetBroker`, используемый соседними target/commit/live-buffer/volume-selection ветками.

### line 1339: `defp volume_snapshot`
Сигнатура: `defp volume_snapshot(%Config{} = config, state)`.

Параметры: `%Config{} = config, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1369: `defp volume_picker`
Сигнатура: `defp volume_picker(%Config{} = config, snapshot, state)`.

Параметры: `%Config{} = config, snapshot, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1394: `defp build_volume_picker`
Сигнатура: `defp build_volume_picker(%Config{} = config, snapshot)`.

Параметры: `%Config{} = config, snapshot`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1421: `defp weighted_round_robin_entries`
Сигнатура: `defp weighted_round_robin_entries(%Config{} = config, snapshot)`.

Параметры: `%Config{} = config, snapshot`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1429: `defp pick_weighted_round_robin_volume`
Сигнатура: `defp pick_weighted_round_robin_volume(%{weighted: weighted, scope: scope}, camera_name, state) when is_tuple(weighted)`.

Параметры: `%{weighted: weighted, scope: scope}, camera_name, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1449: `defp picker_cursor_key`
Сигнатура: `defp picker_cursor_key(scope, camera_name) when scope in ["camera", "camera_segment"] and is_binary(camera_name)`.

Параметры: `scope, camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1454: `defp picker_cursor_key`
Сигнатура: `defp picker_cursor_key(_scope, _camera_name), do: :global`.

Параметры: `_scope, _camera_name`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1456: `defp remember_volume_cursor`
Сигнатура: `defp remember_volume_cursor(state, nil, _value), do: state`.

Параметры: `state, nil, _value`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1458: `defp remember_volume_cursor`
Сигнатура: `defp remember_volume_cursor(state, key, value)`.

Параметры: `state, key, value`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1475: `defp cached_or_configured_volume_snapshot`
Сигнатура: `defp cached_or_configured_volume_snapshot(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1482: `defp volume_snapshot_cache_key`
Сигнатура: `defp volume_snapshot_cache_key(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1486: `defp fresh_volume_snapshot`
Сигнатура: `defp fresh_volume_snapshot?(cached_at_ms, now_ms) when is_integer(cached_at_ms) and is_integer(now_ms)`.

Параметры: `cached_at_ms, now_ms`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1491: `defp fresh_volume_snapshot`
Сигнатура: `defp fresh_volume_snapshot?(_cached_at_ms, _now_ms), do: false`.

Параметры: `_cached_at_ms, _now_ms`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1493: `defp volume_snapshot_ttl_ms`
Сигнатура: `defp volume_snapshot_ttl_ms`.

Параметры: `нет`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1499: `defp volume_snapshot_max_stale_ms`
Сигнатура: `defp volume_snapshot_max_stale_ms`.

Параметры: `нет`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1508: `defp maybe_load_volume_cursors`
Сигнатура: `defp maybe_load_volume_cursors(%Config{}, %{volume_cursors_loaded?: true} = state), do: state`.

Параметры: `%Config{}, %{volume_cursors_loaded?: true} = state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1510: `defp maybe_load_volume_cursors`
Сигнатура: `defp maybe_load_volume_cursors(%Config{} = config, state)`.

Параметры: `%Config{} = config, state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1520: `defp maybe_schedule_volume_cursor_persist`
Сигнатура: `defp maybe_schedule_volume_cursor_persist(state, cursors) when is_map(cursors)`.

Параметры: `state, cursors`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1536: `defp schedule_volume_cursor_persist`
Сигнатура: `defp schedule_volume_cursor_persist(state)`.

Параметры: `state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1556: `defp flush_volume_cursor_persist`
Сигнатура: `defp flush_volume_cursor_persist(%{volume_cursors_dirty?: true} = state)`.

Параметры: `%{volume_cursors_dirty?: true} = state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1564: `defp flush_volume_cursor_persist`
Сигнатура: `defp flush_volume_cursor_persist(state), do: state`.

Параметры: `state`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1566: `defp changed_cursors`
Сигнатура: `defp changed_cursors(old_cursors, new_cursors) when is_map(old_cursors) and is_map(new_cursors)`.

Параметры: `old_cursors, new_cursors`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1577: `defp cursor_persist_interval_ms`
Сигнатура: `defp cursor_persist_interval_ms`.

Параметры: `нет`.

Назначение: Volume selection/cache path: строит snapshot/picker, применяет write policy, ведёт sticky/weighted cursors и persist-ит cursor state.

### line 1586: `defp maybe_start_auxiliary_shards`
Сигнатура: `defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1`.

Параметры: `opts, 0, shard_count`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1607: `defp maybe_start_auxiliary_shards`
Сигнатура: `defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}`.

Параметры: `_opts, _shard_index, _shard_count`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1609: `defp start_auxiliary_shard`
Сигнатура: `defp start_auxiliary_shard(index, shard_count, opts)`.

Параметры: `index, shard_count, opts`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1624: `defp maybe_restart_auxiliary_shard`
Сигнатура: `defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason)`.

Параметры: `%{auxiliary_shards: shards} = state, pid, reason`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1650: `defp shard_count`
Сигнатура: `defp shard_count`.

Параметры: `нет`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1656: `defp shard_index`
Сигнатура: `defp shard_index(camera_name, shard_count) when is_binary(camera_name) and shard_count > 1`.

Параметры: `camera_name, shard_count`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1660: `defp shard_index`
Сигнатура: `defp shard_index(_camera_name, _shard_count), do: 0`.

Параметры: `_camera_name, _shard_count`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1662: `defp shard_name`
Сигнатура: `defp shard_name(0), do: __MODULE__`.

Параметры: `0`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1664: `defp shard_name`
Сигнатура: `defp shard_name(index) when is_integer(index) and index > 0`.

Параметры: `index`.

Назначение: Sharding helper: рассчитывает shard count/index/name и обслуживает auxiliary ArchiveTargetBroker shards.

### line 1668: `defp option_ms`
Сигнатура: `defp option_ms(opts, key, default, min)`.

Параметры: `opts, key, default, min`.

Назначение: Small normalization/introspection helper для opts/env/process stats.

### line 1674: `defp option_int`
Сигнатура: `defp option_int(opts, key, default, min)`.

Параметры: `opts, key, default, min`.

Назначение: Small normalization/introspection helper для opts/env/process stats.

### line 1680: `defp normalize_int`
Сигнатура: `defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)`.

Параметры: `value, _default, min`.

Назначение: Small normalization/introspection helper для opts/env/process stats.

### line 1681: `defp normalize_int`
Сигнатура: `defp normalize_int(_value, default, _min), do: default`.

Параметры: `_value, default, _min`.

Назначение: Small normalization/introspection helper для opts/env/process stats.

### line 1683: `defp process_info_value`
Сигнатура: `defp process_info_value(pid, key, default) when is_pid(pid)`.

Параметры: `pid, key, default`.

Назначение: Small normalization/introspection helper для opts/env/process stats.

### line 1690: `defp process_info_value`
Сигнатура: `defp process_info_value(_pid, _key, default), do: default`.

Параметры: `_pid, _key, default`.

Назначение: Small normalization/introspection helper для opts/env/process stats.
