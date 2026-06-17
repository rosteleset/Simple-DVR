# `SesameDvr.Storage.VolumeIndex`

Логическая модель VolumeIndex: per-volume camera summaries, rebuild/recovery и apply camera summary changes.

- Исходник: `lib/sesame_dvr/storage/volume_index.ex`
- Функций/клауза: 87

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Логическая модель VolumeIndex: per-volume camera summaries, rebuild/recovery и apply camera summary changes. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 22: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 24: `def path`

```elixir
def path(%Volume{root: root} = volume, opts \\ []) when is_binary(root) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 29: `def load`

```elixir
def load(%Volume{} = volume, opts \\ []) do
```

**Роль.** читает VolumeIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 45: `def load_logical`

```elixir
def load_logical(%Volume{} = volume, opts \\ []) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 49: `def concurrency_limits`

```elixir
def concurrency_limits(cameras_total \\ nil) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `cameras_total` - имя камеры, camera summary или camera-level delta.

### line 59: `def save`

```elixir
def save(%Volume{} = volume, index, opts \\ []) when is_map(index) do
```

**Роль.** пишет VolumeIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 87: `def build`

```elixir
def build(%Volume{} = volume, opts \\ []) do
```

**Роль.** строит VolumeIndex по CameraIndex на volume.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 133: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, opts \\ []) do
```

**Роль.** пересобирает VolumeIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 142: `def recover_camera`

```elixir
def recover_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 163: `def recover_camera_index`

```elixir
def recover_camera_index(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 178: `def upsert_cameras`

```elixir
def upsert_cameras(%Volume{} = volume, camera_indexes, opts \\ []) when is_map(camera_indexes) do
```

**Роль.** применяет CameraIndex maps.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_indexes` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 216: `def upsert_camera_summaries`

```elixir
def upsert_camera_summaries(%Volume{} = volume, camera_summaries, opts \\ []) when is_map(camera_summaries) do
```

**Роль.** применяет camera summaries.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_summaries` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 259: `def apply_camera_summary_changes`

```elixir
def apply_camera_summary_changes( %Volume{} = volume, current_index, camera_summaries, deleted_camera_names, opts \\ [] ) when is_map(current_index) and is_map(camera_summaries) and is_list(deleted_camera_names) do
```

**Роль.** быстро применяет upsert/delete camera summary changes.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `current_index` - index map/path или durable index representation.
- `camera_summaries` - имя камеры, camera summary или camera-level delta.
- `deleted_camera_names` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 309: `def tombstone_cameras`

```elixir
def tombstone_cameras(%Volume{} = volume, camera_names, opts \\ []) when is_list(camera_names) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_names` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 342: `def delete_camera`

```elixir
def delete_camera(%Volume{} = volume, camera_name, opts \\ []) when is_binary(camera_name) do
```

**Роль.** удаляет camera из VolumeIndex.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 361: `defp camera_summary`

```elixir
defp camera_summary(%{camera: camera_name} = index) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `%{camera: camera_name}` - имя камеры, camera summary или camera-level delta.

### line 378: `defp normalize_camera_summary`

```elixir
defp normalize_camera_summary(camera_name, summary) when is_map(summary) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 395: `defp normalize_camera_summaries`

```elixir
defp normalize_camera_summaries(camera_summaries) when is_map(camera_summaries) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `camera_summaries` - имя камеры, camera summary или camera-level delta.

### line 405: `defp summary_value`

```elixir
defp summary_value(summary, key) when is_map(summary) and is_atom(key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `summary` - агрегированный summary камеры/часа без полного списка сегментов.
- `key` - key или список keys для cache/index lookup.

### line 409: `defp build_camera_index`

```elixir
defp build_camera_index(volume, camera_name, opts) do
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 421: `defp build_recovered_camera_index`

```elixir
defp build_recovered_camera_index(volume, camera_name, opts, reason) do
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `reason` - причина ошибки/fallback/retry.

### line 440: `defp recovered_camera_index_opts`

```elixir
defp recovered_camera_index_opts(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 448: `defp load_existing_camera_index?`

```elixir
defp load_existing_camera_index?(opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 455: `defp prefer_existing_hour_indexes_for_recovery?`

```elixir
defp prefer_existing_hour_indexes_for_recovery?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 460: `defp save_recovered_camera_index?`

```elixir
defp save_recovered_camera_index?(opts) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 464: `defp rebuild_missing_camera_index?`

```elixir
defp rebuild_missing_camera_index?(opts) do
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 468: `defp ignore_all_indexes?`

```elixir
defp ignore_all_indexes?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 472: `defp force_camera_index_rebuild?`

```elixir
defp force_camera_index_rebuild?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 477: `defp force_hour_index_rebuild?`

```elixir
defp force_hour_index_rebuild?(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 482: `defp maybe_rebuild_preview_index`

```elixir
defp maybe_rebuild_preview_index(volume, camera_name, opts) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 490: `defp filter_hour_index_rebuild_cameras`

```elixir
defp filter_hour_index_rebuild_cameras(camera_names, volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera_names` - имя камеры, camera summary или camera-level delta.
- `volume` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 498: `defp camera_has_existing_hour_index?`

```elixir
defp camera_has_existing_hour_index?(volume, camera_name) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.

### line 505: `defp build_camera_indexes`

```elixir
defp build_camera_indexes(_volume, [], _writer_id, _concurrency, _opts), do: %{}
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writer_id`.
- `concurrency` - аргумент функции; конкретный смысл задаётся pattern match/guard `_concurrency`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 507: `defp build_camera_indexes`

```elixir
defp build_camera_indexes(volume, camera_names, writer_id, concurrency, opts) do
```

**Роль.** строит индекс заново из lower-level источников.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_names` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `concurrency` - аргумент функции; конкретный смысл задаётся pattern match/guard `concurrency`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 527: `defp run_parallel_camera_indexes`

```elixir
defp run_parallel_camera_indexes( volume, pending, running, results, done, total, writer_id, progress, opts, concurrency_provider, fallback_concurrency ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `running`.
- `results` - аргумент функции; конкретный смысл задаётся pattern match/guard `results`.
- `done` - аргумент функции; конкретный смысл задаётся pattern match/guard `done`.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `total`.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `concurrency_provider` - аргумент функции; конкретный смысл задаётся pattern match/guard `concurrency_provider`.
- `fallback_concurrency` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback_concurrency`.

### line 706: `defp start_pending_camera_indexes`

```elixir
defp start_pending_camera_indexes( volume, pending, running, done, total, writer_id, progress, opts, concurrency_provider, fallback_concurrency ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `pending`.
- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `running`.
- `done` - аргумент функции; конкретный смысл задаётся pattern match/guard `done`.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `total`.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `opts` - keyword/options map с writer/cache/runtime flags.
- `concurrency_provider` - аргумент функции; конкретный смысл задаётся pattern match/guard `concurrency_provider`.
- `fallback_concurrency` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback_concurrency`.

### line 749: `defp start_camera_index_task`

```elixir
defp start_camera_index_task(volume, camera_name, writer_id, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 769: `defp running_task_by_pid`

```elixir
defp running_task_by_pid(running, pid) when is_map(running) and is_pid(pid) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `running`.
- `pid` - аргумент функции; конкретный смысл задаётся pattern match/guard `pid`.

### line 776: `defp running_task_by_pid`

```elixir
defp running_task_by_pid(_running, _pid), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `_running`.
- `pid` - аргумент функции; конкретный смысл задаётся pattern match/guard `_pid`.

### line 778: `defp new_camera_index_runner`

```elixir
defp new_camera_index_runner(%Task{} = task, camera_name, scheduler_index, phase) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Task{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%Task{} = task`.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `scheduler_index` - index map/path или durable index representation.
- `phase` - аргумент функции; конкретный смысл задаётся pattern match/guard `phase`.

### line 787: `defp update_camera_index_runner_progress`

```elixir
defp update_camera_index_runner_progress(runner, update) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `runner` - аргумент функции; конкретный смысл задаётся pattern match/guard `runner`.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `update`.

### line 799: `defp camera_index_runner_progress`

```elixir
defp camera_index_runner_progress(camera_name, scheduler_index, update) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `camera_name` - имя камеры, camera summary или camera-level delta.
- `scheduler_index` - index map/path или durable index representation.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `update`.

### line 812: `defp camera_index_scheduler_progress`

```elixir
defp camera_index_scheduler_progress(running) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `running`.

### line 819: `defp next_camera_index_scheduler`

```elixir
defp next_camera_index_scheduler(running) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `running` - аргумент функции; конкретный смысл задаётся pattern match/guard `running`.

### line 831: `defp emit_camera_index_progress`

```elixir
defp emit_camera_index_progress( progress, phase, volume_id, camera_name, done, total, target_concurrency, active_concurrency, extra ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `phase` - аргумент функции; конкретный смысл задаётся pattern match/guard `phase`.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level delta.
- `done` - аргумент функции; конкретный смысл задаётся pattern match/guard `done`.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `total`.
- `target_concurrency` - target key/tuple для materializer обработки.
- `active_concurrency` - аргумент функции; конкретный смысл задаётся pattern match/guard `active_concurrency`.
- `extra` - аргумент функции; конкретный смысл задаётся pattern match/guard `extra`.

### line 861: `defp empty_index`

```elixir
defp empty_index(%Volume{id: volume_id}, writer_id) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `%Volume{id: volume_id}` - storage volume, volume id/root или volume-level key.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 871: `defp index_for_rebuild_save`

```elixir
defp index_for_rebuild_save(index, _volume, [], _opts), do: index
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume` - storage volume, volume id/root или volume-level key.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 873: `defp index_for_rebuild_save`

```elixir
defp index_for_rebuild_save(index, %Volume{} = volume, camera_names, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `camera_names` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 890: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(volume, loaded_indexes, _opts) do
```

**Роль.** объединяет несколько index/update/stat structures.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `loaded_indexes` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 925: `defp deleted_cameras`

```elixir
defp deleted_cameras(indexes) when is_list(indexes) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `indexes` - index map/path или durable index representation.

### line 931: `defp deleted_cameras`

```elixir
defp deleted_cameras(%{deleted_cameras: camera_names}) when is_list(camera_names) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_cameras: camera_names}` - имя камеры, camera summary или camera-level delta.

### line 937: `defp deleted_cameras`

```elixir
defp deleted_cameras(%{deleted_cameras: %MapSet{} = camera_names}), do: camera_names
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_cameras: %MapSet{}` - имя камеры, camera summary или camera-level delta.

### line 938: `defp deleted_cameras`

```elixir
defp deleted_cameras(_index), do: MapSet.new()
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 940: `defp index_paths`

```elixir
defp index_paths(%Volume{} = volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 948: `defp write_tmp_index`

```elixir
defp write_tmp_index(index_path, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `tmp_path` - filesystem path/root для index или media files.
- `payload` - binary payload/bytes/CRC для durable формата или IO.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 960: `defp write_tmp_index_assuming_dir`

```elixir
defp write_tmp_index_assuming_dir(index_dir, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `index_dir` - index map/path или durable index representation.
- `tmp_path` - filesystem path/root для index или media files.
- `payload` - binary payload/bytes/CRC для durable формата или IO.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 975: `defp cached_index_paths`

```elixir
defp cached_index_paths(%Volume{root: root}, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{root: root}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 998: `defp drop_superseded_shard_index_paths`

```elixir
defp drop_superseded_shard_index_paths(paths) when is_list(paths) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `paths` - filesystem path/root для index или media files.

### line 1009: `defp compact_shard_volume_index_name`

```elixir
defp compact_shard_volume_index_name(name) when is_binary(name) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `name` - аргумент функции; конкретный смысл задаётся pattern match/guard `name`.

### line 1016: `defp volume_index_term_path?`

```elixir
defp volume_index_term_path?(path) do
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 1023: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 1030: `defp load_index_path`

```elixir
defp load_index_path(index_path, volume_id, opts) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `index_path` - index map/path или durable index representation.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1049: `defp validate`

```elixir
defp validate(%{cameras: cameras}, _volume_id) when is_map(cameras), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{cameras: cameras}` - имя камеры, camera summary или camera-level delta.
- `volume_id` - storage volume, volume id/root или volume-level key.

### line 1051: `defp validate`

```elixir
defp validate(_index, _volume_id), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `volume_id` - storage volume, volume id/root или volume-level key.

### line 1053: `defp writer_id`

```elixir
defp writer_id(%Volume{} = volume, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%Volume{}` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1057: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 1060: `defp encode`

```elixir
defp encode(index, compression_level) when is_integer(compression_level) and compression_level > 0, do: :erlang.term_to_binary(index, compressed: min(compression_level, 9))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `compression_level` - аргумент функции; конкретный смысл задаётся pattern match/guard `compression_level`.

### line 1064: `defp encode`

```elixir
defp encode(index, _compression_level), do: :erlang.term_to_binary(index)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `compression_level` - аргумент функции; конкретный смысл задаётся pattern match/guard `_compression_level`.

### line 1066: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.

### line 1075: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 1082: `defp emit_progress`

```elixir
defp emit_progress(progress, update) when is_function(progress, 1) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `progress`.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `update`.

### line 1090: `defp emit_progress`

```elixir
defp emit_progress(_progress, _update), do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `progress` - аргумент функции; конкретный смысл задаётся pattern match/guard `_progress`.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `_update`.

### line 1092: `defp progress_percent`

```elixir
defp progress_percent(done, total) when total > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `done` - аргумент функции; конкретный смысл задаётся pattern match/guard `done`.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `total`.

### line 1099: `defp progress_percent`

```elixir
defp progress_percent(_done, _total), do: 100
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `done` - аргумент функции; конкретный смысл задаётся pattern match/guard `_done`.
- `total` - аргумент функции; конкретный смысл задаётся pattern match/guard `_total`.

### line 1101: `defp catalog_concurrency_provider`

```elixir
defp catalog_concurrency_provider(opts, cameras_total, fallback) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level delta.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.

### line 1118: `defp current_catalog_concurrency`

```elixir
defp current_catalog_concurrency(provider, fallback) when is_function(provider, 0) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `provider` - аргумент функции; конкретный смысл задаётся pattern match/guard `provider`.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.

### line 1128: `defp camera_concurrency`

```elixir
defp camera_concurrency(_opts, cameras_total) when cameras_total <= 1, do: 1
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level delta.

### line 1130: `defp camera_concurrency`

```elixir
defp camera_concurrency(opts, cameras_total) do
```

**Роль.** работает с camera-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.
- `cameras_total` - имя камеры, camera summary или camera-level delta.

### line 1139: `defp max_camera_concurrency`

```elixir
defp max_camera_concurrency(cameras_total) when is_integer(cameras_total) and cameras_total > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cameras_total` - имя камеры, camera summary или camera-level delta.

### line 1147: `defp max_camera_concurrency`

```elixir
defp max_camera_concurrency(_cameras_total), do: max(System.schedulers_online(), 1)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cameras_total` - имя камеры, camera summary или camera-level delta.

### line 1149: `defp default_camera_concurrency`

```elixir
defp default_camera_concurrency do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1162: `defp ceil_div`

```elixir
defp ceil_div(value, divisor), do: div(value + divisor - 1, divisor)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `divisor` - аргумент функции; конкретный смысл задаётся pattern match/guard `divisor`.

### line 1164: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(value, _fallback) when is_integer(value), do: value
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `_fallback`.

### line 1166: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(value, fallback) when is_binary(value) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.

### line 1173: `defp normalize_concurrency`

```elixir
defp normalize_concurrency(_value, fallback), do: fallback
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.

### line 1175: `defp catalog_camera_names`

```elixir
defp catalog_camera_names(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1186: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
